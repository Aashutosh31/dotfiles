#!/usr/bin/env bash
# Shared, strict process identity contract for listing and termination.
# Output is only: agent-id<TAB>start-time<TAB>identity-digest.

guard_agent_identity() {
  local pid=$1 proc_root=${2:-/proc}
  local proc_dir="$proc_root/$pid" exe_path exe_name comm stat_line
  local start_time entry agent=""
  local -a argv=()

  [[ $pid =~ ^[0-9]+$ && -r $proc_dir/cmdline && -r $proc_dir/stat ]] || return 1
  while IFS= read -r -d '' entry; do argv+=("$entry"); done <"$proc_dir/cmdline"
  ((${#argv[@]} > 0)) || return 1

  exe_path=$(readlink "$proc_dir/exe" 2>/dev/null) || return 1
  exe_name=${exe_path##*/}
  comm=$(cat "$proc_dir/comm" 2>/dev/null) || return 1
  stat_line=$(cat "$proc_dir/stat" 2>/dev/null) || return 1
  stat_line=${stat_line##*) }
  local -a stat_fields=()
  read -r -a stat_fields <<<"$stat_line"
  ((${#stat_fields[@]} > 19)) || return 1
  start_time=${stat_fields[19]}
  [[ $start_time =~ ^[0-9]+$ ]] || return 1

  # Native executable contracts. The executable, comm and argv[0] must agree;
  # words elsewhere in argv never qualify a process.
  case $exe_name in
    claude | claude.exe | codex | codex.exe | opencode | opencode.exe | gemini | gemini.exe | ollama | ollama.exe)
      [[ ${argv[0]##*/} == "$exe_name" && $comm == "$exe_name" ]] || return 1
      agent=${exe_name%.exe}
      ;;
    node | nodejs)
      # Reviewed npm entrypoint forms only: Node must execute this exact
      # package entrypoint as argv[1]. Arbitrary scripts mentioning a product
      # name, including codex-report.py, do not match.
      ((${#argv[@]} >= 2)) || return 1
      [[ ${argv[0]##*/} == "$exe_name" && $comm == "$exe_name" ]] || return 1
      case ${argv[1]} in
        */node_modules/@anthropic-ai/claude-code/cli.js) agent=claude ;;
        */node_modules/@openai/codex/bin/codex.js) agent=codex ;;
        */node_modules/@google/gemini-cli/dist/index.js) agent=gemini ;;
        *) return 1 ;;
      esac
      ;;
    *)
      return 1
      ;;
  esac

  local identity
  identity=$(printf '%s\0%s\0%s\0%s' "$agent" "$start_time" "$exe_path" "${argv[1]:-}" |
    sha256sum | cut -d' ' -f1) || return 1
  [[ $identity =~ ^[0-9a-f]{64}$ ]] || return 1
  printf '%s\t%s\t%s\n' "$agent" "$start_time" "$identity"
}
