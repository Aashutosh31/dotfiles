#!/usr/bin/env bash
# Review Cleaner backend.
#
# Usage:
#   cleaner-backend.sh scan  <pacman|journal|trash|cache>
#   cleaner-backend.sh clean <pacman|journal|trash|cache>
#
# `scan` is read-only. It reports what a cleanup would remove.
# `clean` is only called after the QML side has shown the candidate paths and
# the user has confirmed. It never uses sudo and never touches a path outside
# the category it owns.
#
# stdout is one JSON object:
#   {"category":"...","size_bytes":N,"items":[{"path":"...","size":N},...]}
# stderr carries diagnostics. A non-zero exit means the operation failed.

set -u
set -o pipefail

HOME_DIR="${HOME:-}"
if [[ -z "$HOME_DIR" || "$HOME_DIR" == "/" ]]; then
  printf 'HOME is not set to a user directory; refusing to run.\n' >&2
  exit 1
fi
HOME_DIR="${HOME_DIR%/}"

readonly TRASH_FILES="$HOME_DIR/.local/share/Trash/files"
readonly TRASH_INFO="$HOME_DIR/.local/share/Trash/info"
readonly CACHE_ROOT="$HOME_DIR/.cache"
readonly JOURNAL_TARGET_BYTES=$((50 * 1024 * 1024))

TOTAL=0
ITEMS_JSON=""

usage() {
  cat >&2 <<'EOF'
Usage: cleaner-backend.sh scan  <pacman|journal|trash|cache>
       cleaner-backend.sh clean <pacman|journal|trash|cache>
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
  if [[ -n "$ITEMS_JSON" ]]; then
    ITEMS_JSON+=","
  fi
  ITEMS_JSON+="{\"path\":\"$(json_escape "$path")\",\"size\":$size}"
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
  size=$(du -s --block-size=1 -- "$path" 2>/dev/null | awk '{print $1; exit}') || size=0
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
  local path size
  if [[ -d "$TRASH_FILES" ]]; then
    while IFS= read -r -d '' path; do
      size=$(path_size "$path")
      add_item "$path" "$size"
    done < <(find "$TRASH_FILES" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi
  emit_result "trash" "$TOTAL" "$ITEMS_JSON"
}

scan_cache() {
  local path name size
  if [[ -d "$CACHE_ROOT" ]]; then
    while IFS= read -r -d '' path; do
      name=${path##*/}
      case "$name" in
        omarchy|quickshell) continue ;;
      esac
      size=$(path_size "$path")
      add_item "$path" "$size"
    done < <(find "$CACHE_ROOT" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi
  emit_result "cache" "$TOTAL" "$ITEMS_JSON"
}

clean_trash() {
  local path info size freed=0
  if [[ -d "$TRASH_FILES" ]]; then
    while IFS= read -r -d '' path; do
      [[ "$path" == "$TRASH_FILES"/* ]] || continue
      [[ "${path##*/}" != "" ]] || continue
      size=$(path_size "$path")
      if rm -rf -- "$path" && [[ ! -e "$path" && ! -L "$path" ]]; then
        freed=$((freed + size))
      else
        printf 'Could not remove %s\n' "$path" >&2
      fi
      info="$TRASH_INFO/${path##*/}.trashinfo"
      if [[ -f "$info" && "$info" == "$TRASH_INFO"/* ]]; then
        rm -f -- "$info" || printf 'Could not remove %s\n' "$info" >&2
      fi
    done < <(find "$TRASH_FILES" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi
  emit_result "trash" "$freed" ""
}

clean_cache() {
  local path name size freed=0
  if [[ -d "$CACHE_ROOT" ]]; then
    while IFS= read -r -d '' path; do
      [[ "$path" == "$CACHE_ROOT"/* ]] || continue
      name=${path##*/}
      case "$name" in
        omarchy|quickshell) continue ;;
      esac
      size=$(path_size "$path")
      if rm -rf -- "$path" && [[ ! -e "$path" && ! -L "$path" ]]; then
        freed=$((freed + size))
      else
        printf 'Could not remove %s\n' "$path" >&2
      fi
    done < <(find "$CACHE_ROOT" -mindepth 1 -maxdepth 1 -print0 2>/dev/null)
  fi
  emit_result "cache" "$freed" ""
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

if (( $# != 2 )); then
  usage
  exit 2
fi

mode=$1
category=$2

case "$mode:$category" in
  scan:pacman) scan_pacman ;;
  scan:journal) scan_journal ;;
  scan:trash) scan_trash ;;
  scan:cache) scan_cache ;;
  clean:pacman) clean_pacman ;;
  clean:journal) clean_journal ;;
  clean:trash) clean_trash ;;
  clean:cache) clean_cache ;;
  *)
    usage
    exit 2
    ;;
esac
