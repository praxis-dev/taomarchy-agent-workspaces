#!/usr/bin/env bash
# Install or remove agent workspaces for the current user.
#   ./install.sh            install
#   ./install.sh --remove   remove
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
bin="$HOME/.local/bin"
bindings="$HOME/.config/hypr/bindings.lua"
line="dofile(\"$here/agent-workspaces.lua\")"

# Every agent harness reads skills from a folder of its own; the skill is
# linked into the ones this user has.
skill_dirs=(~/.agents/skills ~/.claude/skills ~/.codex/skills ~/.pi/agent/skills ~/.gemini/config/skills ~/.hermes/skills)

if [[ "${1:-}" == "--remove" ]]; then
  for name in agent-workspace hyprctl; do
    [[ $(readlink "$bin/$name" 2>/dev/null) == "$here/bin/$name" ]] && rm -f "$bin/$name"
  done
  for dir in "${skill_dirs[@]}"; do
    [[ $(readlink "$dir/agent-workspace" 2>/dev/null) == "$here/skill/agent-workspace" ]] && rm -f "$dir/agent-workspace"
  done
  echo "Removed. Now take the agent-workspaces line out of $bindings and run: hyprctl reload"
  exit 0
fi

mkdir -p "$bin"
ln -sfn "$here/bin/agent-workspace" "$bin/agent-workspace"
ln -sfn "$here/bin/hyprctl" "$bin/hyprctl"
for dir in "${skill_dirs[@]}"; do
  [[ -d $dir ]] && ln -sfn "$here/skill/agent-workspace" "$dir/agent-workspace"
done

case ":$PATH:" in
  *":$bin:"*) ;;
  *) echo "Note: $bin is not on your PATH; windows of 'omarchy agent look' will open where you are." ;;
esac
if [[ $(type -P hyprctl) != "$bin/hyprctl" ]]; then
  echo "Note: another hyprctl comes before $bin on your PATH; windows of 'omarchy agent look' will open where you are."
fi

if grep -qF "agent-workspaces.lua" "$bindings" 2>/dev/null; then
  echo "Installed."
else
  echo "Installed. Now add this line to $bindings and run: hyprctl reload"
  echo "  $line"
fi
