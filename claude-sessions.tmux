#!/usr/bin/env bash
# TPM entry point: binds the session picker popup.
# Options (set before TPM runs): @claude-sessions-key (S), @claude-sessions-width (90%), @claude-sessions-height (50%)

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

option() {
  local value
  value=$(tmux show-option -gqv "$1")
  echo "${value:-$2}"
}

key=$(option @claude-sessions-key S)
width=$(option @claude-sessions-width 90%)
height=$(option @claude-sessions-height 50%)

tmux bind-key "$key" display-popup -E -w "$width" -h "$height" "$(printf '%q' "$dir/claude-sessions") --popup"
