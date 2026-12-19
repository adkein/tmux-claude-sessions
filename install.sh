#!/bin/bash
# Installs claude-sessions and prints the tmux key binding to add.
#   ./install.sh [--key K] [--prefix DIR]    install (default key S, default DIR ~/.local/bin)
#   ./install.sh --uninstall [--prefix DIR]  remove it
set -euo pipefail

PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin"
here=$(cd "$(dirname "$0")" && pwd)
prefix="$HOME/.local/bin"
key=S
uninstall=0

while [[ $# -gt 0 ]]; do
  case $1 in
    --key) key=${2:?--key needs a key, e.g. --key g}; shift 2 ;;
    --prefix) prefix=${2:?--prefix needs a directory}; shift 2 ;;
    --uninstall) uninstall=1; shift ;;
    -h | --help) sed -n '2,4s/^# //p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

target="$prefix/claude-sessions"

if [[ $uninstall == 1 ]]; then
  rm -f "$target"
  echo "Removed $target"
  echo "If you added a claude-sessions line to ~/.tmux.conf, remove it too."
  exit 0
fi

command -v jq >/dev/null || { echo "Missing jq. Install it with: brew install jq" >&2; exit 1; }
if ! claude agents --json >/dev/null 2>&1; then
  echo "Warning: \`claude agents --json\` didn't work here. claude-sessions needs a recent Claude Code on your PATH." >&2
fi
command -v fzf >/dev/null || echo "Note: fzf not found, so the popup will use a numbered list. For fuzzy search: brew install fzf"
command -v tmux >/dev/null || echo "Note: tmux not found. The table works without it, but jumping to a session needs tmux."

mkdir -p "$prefix"
install -m 755 "$here/claude-sessions" "$target"
echo "Installed $target"
case ":$PATH:" in *":$prefix:"*) ;; *) echo "Note: $prefix isn't on your PATH; add it to use claude-sessions from a shell." ;; esac

binding="bind-key $key display-popup -E -w 90% -h 50% \"$target --popup\""
existing=""
command -v tmux >/dev/null && existing=$(tmux list-keys -T prefix "$key" 2>/dev/null | grep -v 'claude-sessions' || true)

echo
echo "To open the session picker with prefix + $key, add this line to ~/.tmux.conf:"
echo
echo "  $binding"
echo
if [[ -n $existing ]]; then
  echo "Warning: prefix + $key is already bound in your running tmux:"
  echo "  $existing"
  echo "The line above would replace it. To use another key, re-run with --key, e.g. ./install.sh --key g"
  echo
fi
echo "Then reload it with: tmux source-file ~/.tmux.conf"
echo
echo "Optional: for a count of sessions in the status line (⚠ waiting, ✓ idle, … working),"
echo "add this to your status-right setting in ~/.tmux.conf:"
echo "  #($target --summary)"
