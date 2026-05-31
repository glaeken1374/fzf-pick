#!/usr/bin/env bash
# fzf-pick.sh — reusable debounced fzf drop-down with static + dynamic sources
#
# Usage (standalone):
#   ./fzf-pick.sh [--prompt TEXT] [--header TEXT] [--debounce MS]
#                 [--height PCT] [--multi] [--source CMD]
#
# Usage (sourced):
#   source ./fzf-pick.sh
#   choice=$(fzf_pick --prompt "Pick a branch: " --source "git branch --format='%(refname:short)'")

# ── dependency check ──────────────────────────────────────────────────────────

_fzf_check() {
  if ! command -v fzf &>/dev/null; then
    echo "fzf-pick: fzf is not installed." >&2
    echo "  Debian/Ubuntu: sudo apt install fzf" >&2
    echo "  macOS:         brew install fzf" >&2
    return 1
  fi
}

# ── core picker ───────────────────────────────────────────────────────────────

# fzf_pick [options]
#
# Options:
#   --prompt   TEXT      Input prompt text          (default: "Pick > ")
#   --header   TEXT      Header line above list     (default: none)
#   --debounce MS        Keystroke debounce in ms   (default: 200)
#   --height   PCT       Drop-down height %         (default: 40%)
#   --multi              Allow multiple selections  (default: off)
#   --preview  CMD       Preview command ({} = item, {q} = query)
#   --source   CMD       Shell command that emits options, one per line.
#                        Receives the current query as $1.
#                        If omitted, reads from stdin.
#
# Prints the selected line(s) to stdout.
# Returns 0 on selection, 1 on cancel (Ctrl-C / Esc).

fzf_pick() {
  _fzf_check || return 1

  # ── defaults ────────────────────────────────────────────────────────────────
  local prompt="Pick > "
  local header=""
  local debounce_ms=200
  local height="40%"
  local multi=false
  local preview_cmd=""
  local source_cmd=""

  # ── parse args ──────────────────────────────────────────────────────────────
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --prompt)   prompt="$2";      shift 2 ;;
      --header)   header="$2";      shift 2 ;;
      --debounce) debounce_ms="$2"; shift 2 ;;
      --height)   height="$2";      shift 2 ;;
      --multi)    multi=true;       shift   ;;
      --preview)  preview_cmd="$2"; shift 2 ;;
      --source)   source_cmd="$2";  shift 2 ;;
      *) echo "fzf_pick: unknown option '$1'" >&2; return 1 ;;
    esac
  done

  local debounce_s
  debounce_s=$(awk "BEGIN {printf \"%.3f\", $debounce_ms/1000}")

  # ── build fzf flags ─────────────────────────────────────────────────────────
  local fzf_args=(
    --prompt  "$prompt"
    --height  "$height"
    --border
    --ansi
    --info    inline
  )

  [[ -n "$header"      ]] && fzf_args+=(--header "$header")
  [[ "$multi" == true  ]] && fzf_args+=(--multi)
  [[ -n "$preview_cmd" ]] && fzf_args+=(--preview "$preview_cmd" --preview-window "right:50%:wrap")

  # ── static stdin mode (no --source) ─────────────────────────────────────────
  if [[ -z "$source_cmd" ]]; then
    fzf "${fzf_args[@]}"
    return $?
  fi

  # ── dynamic mode (--source provided) ────────────────────────────────────────
  # Export the source command so reload subshells can reach it.
  export _FZF_PICK_SOURCE="$source_cmd"
  export _FZF_PICK_DEBOUNCE="$debounce_s"

  fzf "${fzf_args[@]}" \
    --disabled \
    --bind "start:reload($_FZF_PICK_SOURCE {q})" \
    --bind "change:reload:sleep $_FZF_PICK_DEBOUNCE; $_FZF_PICK_SOURCE {q}" \
    < /dev/null

  local exit_code=$?
  unset _FZF_PICK_SOURCE _FZF_PICK_DEBOUNCE
  return $exit_code
}

# ── demo / standalone entry point ─────────────────────────────────────────────

_demo() {
  echo "=== fzf-pick demo ==="
  echo

  local in_git=false
  git rev-parse --is-inside-work-tree &>/dev/null && in_git=true

  # Example source function — mix of static + dynamic
  _demo_source() {
    local query="${1:-}"
    # Static options always present
    printf '%s\n' "-- create new --" "-- open config --"

    if [[ "$_FZF_PICK_IN_GIT" == true ]]; then
      # Dynamic: git branches filtered by query
      git branch --sort=-committerdate --format='%(refname:short)' 2>/dev/null \
        | grep -i "$query" 2>/dev/null || true
      # Dynamic: modified files filtered by query
      git diff --name-only 2>/dev/null \
        | grep -i "$query" 2>/dev/null || true
    else
      # Fallback: files in current directory filtered by query
      find . -maxdepth 2 \( -name ".git" -o -name "node_modules" \) -prune \
        -o -type f -print 2>/dev/null \
        | sed 's|^\./||' \
        | grep -i "$query" 2>/dev/null || true
    fi
  }
  export -f _demo_source
  export _FZF_PICK_IN_GIT="$in_git"

  # Preview: git log for branches, file contents for files, fallback message
  local preview='
    item="{}"
    if [[ "$_FZF_PICK_IN_GIT" == true ]] && git show-ref --verify --quiet "refs/heads/$item" 2>/dev/null; then
      git log --oneline --color=always -8 "$item"
    elif [[ -f "$item" ]]; then
      head -40 "$item"
    else
      echo "(no preview for $item)"
    fi
  '

  local choice
  choice=$(fzf_pick \
    --prompt   "Action > " \
    --header   "ENTER to confirm  |  Ctrl-C to cancel  |  type to filter" \
    --debounce 200 \
    --height   50% \
    --source   "_demo_source" \
    --preview  "$preview")

  local status=$?

  unset _FZF_PICK_IN_GIT

  if [[ $status -ne 0 || -z "$choice" ]]; then
    echo "Cancelled."
    return
  fi

  case "$choice" in
    "-- create new --")    echo "Action: create new" ;;
    "-- open config --")   echo "Action: open config (${EDITOR:-vi})" ;;
    *)                     echo "Selected: $choice" ;;
  esac

  # ── multi-select demo ──────────────────────────────────────────────────────
  echo
  echo "=== multi-select demo (Tab to select, ENTER to confirm) ==="
  echo

  local selections
  selections=$(fzf_pick \
    --prompt  "Files > " \
    --header  "TAB to select  |  ENTER to confirm  |  Ctrl-C to cancel" \
    --height  40% \
    --multi \
    --source  "_demo_source" \
    --preview "$preview")

  local mstatus=$?
  unset _FZF_PICK_IN_GIT

  if [[ $mstatus -ne 0 || -z "$selections" ]]; then
    echo "Cancelled."
    return
  fi

  echo "Selected items:"
  while IFS= read -r item; do
    echo "  • $item"
  done <<< "$selections"
}

# Run demo when executed directly, not when sourced
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  _fzf_check || exit 1
  _demo "$@"
fi
