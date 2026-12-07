#!/usr/bin/env bash
# Review Cleaner backend.
#
# Usage:
#   cleaner-backend.sh scan  <pacman|journal|trash|cache>
#   cleaner-backend.sh clean <pacman|journal>
#   cleaner-backend.sh clean <trash|cache> <path> <size> <inode> <tree> [...]
#
# `scan` is read-only. It reports what a cleanup would remove.
# `clean` is only called after the QML side has shown the candidate paths and
# the user has confirmed. For trash and cache it receives the exact reviewed
# snapshot (path, size, inode, and a fingerprint of the whole reviewed tree)
# and refuses anything that no longer matches. Directories are deleted from a
# verified manifest instead of with `rm -rf`, so entries added after the review
# are never removed.
# It never uses sudo and never touches a path outside the category it owns.
#
# stdout is one JSON object:
#   {"category":"...","size_bytes":N,"items":[{"path":"...","size":N,"ino":"N","tree":"..."},...]}
# stderr carries diagnostics. A non-zero exit means the operation failed.

set -u
set -o pipefail

HOME_DIR="${HOME:-}"
if [[ -z "$HOME_DIR" || "$HOME_DIR" == "/" ]]; then
  printf 'HOME is not set to a user directory; refusing to run.\n' >&2
  exit 1
fi
HOME_DIR="${HOME_DIR%/}"

# The reviewed-tree fingerprint needs these; fail loudly rather than silently
# producing an empty fingerprint that could never be confirmed.
for tool in find sort stat sha256sum xargs mktemp; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    printf '%s is required but was not found.\n' "$tool" >&2
    exit 1
  fi
done

readonly TRASH_FILES="$HOME_DIR/.local/share/Trash/files"
readonly TRASH_INFO="$HOME_DIR/.local/share/Trash/info"
readonly CACHE_ROOT="$HOME_DIR/.cache"
readonly JOURNAL_TARGET_BYTES=$((50 * 1024 * 1024))
# A reviewed list larger than this is almost certainly a mistake or an attempt
# to overflow the argument vector; refuse it rather than deleting at scale.
readonly MAX_REVIEWED_ITEMS=4096

TOTAL=0
ITEMS_JSON=""

usage() {
  cat >&2 <<'EOF'
Usage: cleaner-backend.sh scan  <pacman|journal|trash|cache>
       cleaner-backend.sh clean <pacman|journal>
       cleaner-backend.sh clean <trash|cache> <path> <size> <inode> <tree> [...]
EOF
}

# JSON-escape a path without requiring jq or python. Paths are byte strings on
# Linux, so iterate bytes under the C locale; valid UTF-8 passes through and
# control bytes are escaped.
json_escape() {
  local value=$1
  local out=""
  local char i
  local LC_ALL=C
  for ((i = 0; i < ${#value}; i++)); do
    char=${value:i:1}
    case "$char" in
      '\') out+='\\' ;;
      '"') out+='\"' ;;
      $'\n') out+='\n' ;;
      $'\r') out+='\r' ;;
      $'\t') out+='\t' ;;
      $'\b') out+='\b' ;;
      $'\f') out+='\f' ;;
      *)
        if [[ "$char" < $'\x20' ]]; then
          printf -v char '\\u%04x' "'$char"
        fi
        out+="$char"
        ;;
    esac
  done
  printf '%s' "$out"
}

emit_result() {
  local category=$1
  local total=$2
  local items=$3
  printf '{"category":"%s","size_bytes":%d,"items":[%s]}\n' "$category" "$total" "$items"
}

add_item() {
  local path=$1
  local size=$2
  local ino=${3:-0}
  local tree=${4:-}
  if [[ ! "$tree" =~ ^[0-9a-f]{64}$ ]]; then
    tree=""
  fi
  if [[ -n "$ITEMS_JSON" ]]; then
    ITEMS_JSON+=","
  fi
  ITEMS_JSON+="{\"path\":\"$(json_escape "$path")\",\"size\":$size,\"ino\":\"$ino\",\"tree\":\"$tree\"}"
  TOTAL=$((TOTAL + size))
}

file_size() {
  local path=$1
  local size
  size=$(stat -c %s -- "$path" 2>/dev/null) || size=0
  printf '%s' "${size:-0}"
}

du_size() {
  local path=$1
  local size
  size=$(du -s -x --block-size=1 -- "$path" 2>/dev/null | awk '{print $1; exit}') || size=0
  printf '%s' "${size:-0}"
}

path_size() {
  local path=$1
  if [[ -L "$path" || -f "$path" ]]; then
    file_size "$path"
  else
    du_size "$path"
  fi
}

path_inode() {
  local path=$1
  local ino
  ino=$(stat -c %i -- "$path" 2>/dev/null) || ino=0
  printf '%s' "${ino:-0}"
}

# One stat record per entry, as NUL-separated fields:
#   type, device, inode, size, mtime, ctime, path
# Feeding paths in reverse lexicographic order puts every child before its
# parent, so the same record stream drives both the fingerprint and
# children-first deletion.
stat_records() {
  LC_ALL=C TZ=UTC xargs -0 -r stat \
    --printf='%F\0%d\0%i\0%s\0%y\0%z\0%n\0' -- 2>/dev/null
}

# Hash every descendant's path, type, device, inode, size, mtime, and ctime in
# a deterministic order. This catches changes that leave the top-level inode
# and aggregate size unchanged (replaced children, add/remove swaps, in-place
# writes). `-xdev` keeps the fingerprint and the later deletion on the same
# filesystem as the reviewed entry.
tree_fingerprint_once() {
  local path=$1
  local out
  if ! out=$(
    find "$path" -xdev -mindepth 0 -print0 2>/dev/null \
      | LC_ALL=C TZ=UTC sort -zr \
      | stat_records \
      | sha256sum
  ); then
    return 1
  fi
  out=${out%% *}
  [[ "$out" =~ ^[0-9a-f]{64}$ ]] || return 1
  printf '%s' "$out"
}

# The tree can change between `find` and `stat`, which makes the attempt fail.
# Retry a few times so a stable tree is not left unverifiable because a single
# cache file vanished mid-scan. If it keeps changing, the entry gets no
# fingerprint and cleanup will refuse it.
tree_fingerprint() {
  local path=$1
  local attempt out
  for attempt in 1 2 3; do
    if out=$(tree_fingerprint_once "$path"); then
      printf '%s' "$out"
      return 0
    fi
  done
  return 1
}

parse_journal_usage() {
  local usage=$1
  local match number unit
  match=$(printf '%s\n' "$usage" | grep -oE '[0-9]+([.][0-9]+)?[KMGTPE]' | head -n 1)
  if [[ -z "$match" ]]; then
    printf '0\n'
    return 0
  fi
  number=${match%?}
  unit=${match: -1}
  awk -v n="$number" -v u="$unit" 'BEGIN {
    multiplier = 1
    if (u == "K") multiplier = 1024
    else if (u == "M") multiplier = 1024 * 1024
    else if (u == "G") multiplier = 1024 * 1024 * 1024
    else if (u == "T") multiplier = 1024 * 1024 * 1024 * 1024
    else if (u == "P") multiplier = 1024 * 1024 * 1024 * 1024 * 1024
    else if (u == "E") multiplier = 1024 * 1024 * 1024 * 1024 * 1024 * 1024
    printf "%.0f", n * multiplier
  }'
}

journal_total_bytes() {
  local usage
  usage=$(LC_ALL=C journalctl --disk-usage 2>/dev/null) || return 1
  parse_journal_usage "$usage"
}

scan_pacman() {
  if ! command -v paccache >/dev/null 2>&1; then
    printf 'paccache is not installed; install pacman-contrib.\n' >&2
    return 1
  fi

  local output line path size
  if ! output=$(paccache -d -vv --nocolor 2>/dev/null); then
    printf 'paccache dry-run failed.\n' >&2
    return 1
  fi

  while IFS= read -r line; do
    [[ "$line" == /* ]] || continue
    path=$line
    [[ -f "$path" ]] || continue
    case "$path" in
      *.pkg.tar*) ;;
      *) continue ;;
    esac
    size=$(file_size "$path")
    add_item "$path" "$size"
  done <<< "$output"

  emit_result "pacman" "$TOTAL" "$ITEMS_JSON"
}

scan_journal() {
  if ! command -v journalctl >/dev/null 2>&1; then
    printf 'journalctl is not installed.\n' >&2
    return 1
  fi

  local usage total excess row size path accumulated=0
  if ! usage=$(LC_ALL=C journalctl --disk-usage 2>/dev/null); then
    printf 'journalctl --disk-usage failed.\n' >&2
    return 1
  fi
  total=$(parse_journal_usage "$usage")

  if (( total <= JOURNAL_TARGET_BYTES )); then
    emit_result "journal" 0 ""
    return 0
  fi

  excess=$((total - JOURNAL_TARGET_BYTES))

  # journalctl has no dry-run mode for --vacuum-size. Preview the archived
  # journal files it would remove, oldest first, until the target is reached.
  # Only rotated files (those with an @ in the name) are eligible; active
  # system.journal / user-UID.journal files are not.
  while IFS= read -r -d '' row; do
    row=${row#* }
    size=${row%% *}
    path=${row#* }
    case "${path##*/}" in
      *@*.journal|*@*.journal~) ;;
      *) continue ;;
    esac
    (( accumulated >= excess )) && break
    add_item "$path" "$size"
    accumulated=$((accumulated + size))
  done < <(find /run/log/journal /var/log/journal -type f \
    \( -name '*.journal' -o -name '*.journal~' \) \
    -printf '%T@ %s %p\0' 2>/dev/null | sort -z -n)

  emit_result "journal" "$TOTAL" "$ITEMS_JSON"
}

scan_trash() {
  local path size ino tree
  if [[ -d "$TRASH_FILES" ]]; then
    while IFS= read -r -d '' path; do
      size=$(path_size "$path")
      ino=$(path_inode "$path")
      tree=$(tree_fingerprint "$path") || tree=""
      add_item "$path" "$size" "$ino" "$tree"
    done < <(find "$TRASH_FILES" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi
  emit_result "trash" "$TOTAL" "$ITEMS_JSON"
}

scan_cache() {
  local path name size ino tree
  if [[ -d "$CACHE_ROOT" ]]; then
    while IFS= read -r -d '' path; do
      name=${path##*/}
      case "$name" in
        omarchy|quickshell) continue ;;
      esac
      size=$(path_size "$path")
      ino=$(path_inode "$path")
      tree=$(tree_fingerprint "$path") || tree=""
      add_item "$path" "$size" "$ino" "$tree"
    done < <(find "$CACHE_ROOT" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi
  emit_result "cache" "$TOTAL" "$ITEMS_JSON"
}

# True when every ancestor of `entry` between `root` and the entry is still a
# real directory (not a symlink). This keeps path-based deletion inside the
# reviewed tree if a parent was swapped for a symlink after enumeration. The
# root entry itself is checked by its own recorded identity instead.
ancestors_are_real_dirs() {
  local root=$1
  local entry=$2
  local parent

  [[ "$entry" == "$root" ]] && return 0
  [[ -d "$root" && ! -L "$root" ]] || return 1
  parent=${entry%/*}
  while [[ "$parent" != "$root" ]]; do
    [[ -d "$parent" && ! -L "$parent" ]] || return 1
    parent=${parent%/*}
    [[ -n "$parent" ]] || return 1
  done
  return 0
}

# Remove the private enumeration directory. It contains only the manifest and
# record files, so no recursive deletion is needed even for the temporary state.
cleanup_manifest_tmp() {
  local dir=$1
  rm -f -- "$dir/manifest" "$dir/records" 2>/dev/null
  rmdir -- "$dir" 2>/dev/null
}

# Remove one reviewed entry. Prints the number of bytes freed on stdout.
# Returns 0 when the entry was fully or partially cleaned, 1 when it was
# refused.
#
# The tree is enumerated once. That enumeration is fingerprinted and compared
# with the reviewed fingerprint, then every entry is re-checked against the
# identity recorded in that same enumeration immediately before it is removed.
# A file or symlink replaced at a reviewed path is therefore preserved, and
# content added after enumeration is never in the record list at all.
remove_reviewed_entry() {
  local path=$1
  local expected_size=$2
  local expected_fp=$3
  local tmp manifest records fp entry remaining freed=0 skipped=0
  local type dev ino size mtime ctime expected current

  if [[ ! "$expected_fp" =~ ^[0-9a-f]{64}$ ]]; then
    printf 'Refusing %s: no reviewed tree fingerprint is available\n' "$path" >&2
    return 1
  fi

  tmp=$(mktemp -d "${TMPDIR:-/tmp}/reviewcleaner.XXXXXXXX") || {
    printf 'Could not create a temporary directory for %s\n' "$path" >&2
    return 1
  }
  manifest="$tmp/manifest"
  records="$tmp/records"

  if ! find "$path" -xdev -mindepth 0 -print0 > "$manifest" 2>/dev/null; then
    printf 'Refusing %s: could not read the reviewed tree\n' "$path" >&2
    cleanup_manifest_tmp "$tmp"
    return 1
  fi

  # One stat per enumerated path. `sort -zr` orders children before parents,
  # which is also the deletion order. Any path that disappears between
  # enumeration and stat makes xargs fail, and the entry is refused.
  if ! LC_ALL=C TZ=UTC sort -zr -- "$manifest" 2>/dev/null \
    | stat_records > "$records"; then
    printf 'Refusing %s: could not verify the reviewed tree\n' "$path" >&2
    cleanup_manifest_tmp "$tmp"
    return 1
  fi

  if ! fp=$(sha256sum < "$records" 2>/dev/null); then
    printf 'Refusing %s: could not verify the reviewed tree\n' "$path" >&2
    cleanup_manifest_tmp "$tmp"
    return 1
  fi
  fp=${fp%% *}
  if [[ "$fp" != "$expected_fp" ]]; then
    printf 'Refusing %s: its contents changed after the review\n' "$path" >&2
    cleanup_manifest_tmp "$tmp"
    return 1
  fi

  # Delete exactly the recorded entries, children before parents, and only
  # while each one still has the identity that was just fingerprinted.
  while IFS= read -r -d '' type \
    && IFS= read -r -d '' dev \
    && IFS= read -r -d '' ino \
    && IFS= read -r -d '' size \
    && IFS= read -r -d '' mtime \
    && IFS= read -r -d '' ctime \
    && IFS= read -r -d '' entry; do
    # Never traverse a parent that changed into a symlink after enumeration.
    if ! ancestors_are_real_dirs "$path" "$entry"; then
      skipped=1
      continue
    fi

    if [[ "$type" == "directory" ]]; then
      # A directory's size, mtime, and ctime legitimately change as its
      # reviewed children are removed; its identity must not.
      expected=$type$'\n'$dev$'\n'$ino
      current=$(TZ=UTC LC_ALL=C stat --printf='%F\n%d\n%i' -- "$entry" 2>/dev/null) || current=""
      if [[ "$current" != "$expected" ]]; then
        skipped=1
        continue
      fi
      rmdir -- "$entry" 2>/dev/null || skipped=1
    else
      expected=$type$'\n'$dev$'\n'$ino$'\n'$size$'\n'$mtime$'\n'$ctime
      current=$(TZ=UTC LC_ALL=C stat --printf='%F\n%d\n%i\n%s\n%y\n%z' -- "$entry" 2>/dev/null) || current=""
      if [[ "$current" != "$expected" ]]; then
        skipped=1
        continue
      fi
      rm -f -- "$entry" 2>/dev/null || skipped=1
    fi
  done < "$records"

  cleanup_manifest_tmp "$tmp"

  if [[ -e "$path" || -L "$path" ]]; then
    remaining=$(path_size "$path")
    if (( expected_size > remaining )); then
      freed=$((expected_size - remaining))
    fi
    if (( skipped )); then
      printf 'Partially cleaned %s: content that was added or replaced after enumeration was left in place.\n' "$path" >&2
    else
      printf 'Partially cleaned %s: some reviewed entries could not be removed.\n' "$path" >&2
    fi
  else
    freed=$expected_size
  fi

  printf '%s' "$freed"
  return 0
}

# Delete only the entries the user reviewed. The QML side passes the reviewed
# snapshot as path/size/inode/tree quadruplets. An entry is removed only when
# it is a direct child of the category root and still matches the full tree
# fingerprint captured at scan time. Anything else is skipped with a
# diagnostic, so items that appeared (or changed) after the confirmation list
# was built are left alone.
clean_reviewed() {
  local category=$1
  local root=$2
  shift 2

  local path expected_size expected_ino expected_fp name info freed_entry
  local freed=0 removed=0 refused=0

  if (( $# == 0 )); then
    emit_result "$category" 0 ""
    return 0
  fi

  if (( $# % 4 != 0 )); then
    printf 'Malformed cleanup request: expected path/size/inode/tree quadruplets.\n' >&2
    return 2
  fi

  if (( $# / 4 > MAX_REVIEWED_ITEMS )); then
    printf 'Cleanup request has too many entries (limit %d).\n' "$MAX_REVIEWED_ITEMS" >&2
    return 2
  fi

  while (( $# >= 4 )); do
    path=$1
    expected_size=$2
    expected_ino=$3
    expected_fp=$4
    shift 4

    if [[ "$path" != "$root"/* || "${path#"$root"/}" == */* || -z "${path#"$root"/}" ]]; then
      printf 'Refusing %s: not a direct child of %s\n' "$path" "$root" >&2
      refused=$((refused + 1))
      continue
    fi

    name=${path##*/}
    case "$name" in
      .|..)
        printf 'Refusing %s: invalid entry name\n' "$path" >&2
        refused=$((refused + 1))
        continue
        ;;
    esac
    if [[ "$category" == "cache" ]]; then
      case "$name" in
        omarchy|quickshell)
          printf 'Refusing %s: excluded cache directory\n' "$path" >&2
          refused=$((refused + 1))
          continue
          ;;
      esac
    fi

    if [[ ! -e "$path" && ! -L "$path" ]]; then
      printf 'Skipping %s: it no longer exists\n' "$path" >&2
      refused=$((refused + 1))
      continue
    fi

    if [[ ! "$expected_size" =~ ^[0-9]+$ || ! "$expected_ino" =~ ^[0-9]+$ ]]; then
      printf 'Refusing %s: malformed review snapshot\n' "$path" >&2
      refused=$((refused + 1))
      continue
    fi

    if [[ $(path_inode "$path") != "$expected_ino" ]]; then
      printf 'Refusing %s: it was replaced after the review\n' "$path" >&2
      refused=$((refused + 1))
      continue
    fi

    if freed_entry=$(remove_reviewed_entry "$path" "$expected_size" "$expected_fp"); then
      freed=$((freed + freed_entry))
      removed=$((removed + 1))
      if [[ "$category" == "trash" && ! -e "$path" && ! -L "$path" ]]; then
        info="$TRASH_INFO/$name.trashinfo"
        if [[ -f "$info" && "$info" == "$TRASH_INFO"/* ]]; then
          rm -f -- "$info" || printf 'Could not remove %s\n' "$info" >&2
        fi
      fi
    else
      refused=$((refused + 1))
    fi
  done

  if (( removed == 0 && refused > 0 )); then
    printf 'No reviewed entries were removed; nothing was changed.\n' >&2
  fi

  emit_result "$category" "$freed" ""
}

clean_journal() {
  local before after freed output
  before=$(journal_total_bytes) || before=0
  if ! command -v pkexec >/dev/null 2>&1; then
    printf 'PolicyKit authentication (pkexec) is unavailable; journal cleanup was not run.\n' >&2
    return 1
  fi
  if [[ ! -x /usr/bin/journalctl ]]; then
    printf '/usr/bin/journalctl is unavailable; journal cleanup was not run.\n' >&2
    return 1
  fi

  # Journal files are normally owned by root. Request PolicyKit authorization
  # only after the UI's explicit confirmation; never silently escalate or use
  # sudo. Keep the command and arguments fixed, and pass failures back to the
  # UI so a denied/cancelled authorization is not reported as a successful
  # cleanup.
  if ! output=$(pkexec /usr/bin/journalctl --vacuum-size=50M 2>&1); then
    if [[ -n "$output" ]]; then
      printf '%s\n' "$output" >&2
    else
      printf 'PolicyKit authorization failed; journal cleanup was not run.\n' >&2
    fi
    return 1
  fi
  after=$(journal_total_bytes) || after=0
  if (( before > after )); then
    freed=$((before - after))
  else
    freed=0
  fi
  emit_result "journal" "$freed" ""
}

clean_pacman() {
  printf 'Pacman cleanup is report-only in v1; no files were deleted.\n' >&2
  emit_result "pacman" 0 ""
}

if (( $# < 2 )); then
  usage
  exit 2
fi

mode=$1
category=$2
shift 2

case "$mode:$category" in
  scan:pacman|scan:journal|scan:trash|scan:cache|clean:pacman|clean:journal)
    if (( $# != 0 )); then
      usage
      exit 2
    fi
    ;;
  clean:trash|clean:cache) ;;
  *)
    usage
    exit 2
    ;;
esac

case "$mode:$category" in
  scan:pacman) scan_pacman ;;
  scan:journal) scan_journal ;;
  scan:trash) scan_trash ;;
  scan:cache) scan_cache ;;
  clean:pacman) clean_pacman ;;
  clean:journal) clean_journal ;;
  clean:trash) clean_reviewed trash "$TRASH_FILES" "$@" ;;
  clean:cache) clean_reviewed cache "$CACHE_ROOT" "$@" ;;
esac
