#!/usr/bin/env bash
# Install or remove agent workspaces for the current user.
#   ./install.sh            install
#   ./install.sh --remove   remove
#   ./install.sh --entry    only point the handler of links at this project
#                           and give the browser its extension again (run by
#                           the hook after an Omarchy update)
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
bin="$HOME/.local/bin"
bindings="$HOME/.config/hypr/bindings.lua"
line="dofile(\"$here/agent-workspaces.lua\")"

# Every agent harness reads skills from a folder of its own; the skill is
# linked into the ones this user has.
skill_dirs=(~/.agents/skills ~/.claude/skills ~/.codex/skills ~/.pi/agent/skills ~/.gemini/config/skills ~/.hermes/skills)

# Links reach the browser through Omarchy's entry omarchy-browser.desktop.
# Its copy in the user's folder is pointed at agent-workspace-link, which
# passes on to Omarchy's command whatever is not one link.
entry="${XDG_DATA_HOME:-$HOME/.local/share}/applications/omarchy-browser.desktop"
hook="$HOME/.config/omarchy/hooks/post-update.d/agent-workspaces"
theirs="Exec=omarchy-launch-browser %U"
ours="Exec=$bin/agent-workspace-link %U"

# A link clicked in a web app never leaves the browser, so the browser gets
# an extension (extension/) that asks agent-workspace-link where the tab
# belongs. Chromium and Brave load it from their flags file; the helper is
# made known to them by a file in their profile folder.
config="${XDG_CONFIG_HOME:-$HOME/.config}"
extension="$here/extension"
host=dev.taomarchy.agent_workspaces
browsers=("chromium chromium-flags.conf" "BraveSoftware/Brave-Browser brave-flags.conf")

add_extension() {
  local browser profile flags text
  for browser in "${browsers[@]}"; do
    read -r profile flags <<<"$browser"
    [[ -d $config/$profile ]] || continue
    mkdir -p "$config/$profile/NativeMessagingHosts"
    cat >"$config/$profile/NativeMessagingHosts/$host.json" <<JSON
{
  "name": "$host",
  "description": "Where a link clicked in a web app opens",
  "path": "$bin/agent-workspace-link",
  "type": "stdio",
  "allowed_origins": ["chrome-extension://nooiljmapiajdiknlommonhadalldbfk/"]
}
JSON
    flags=$config/$flags
    grep -qF -- "$extension" "$flags" 2>/dev/null && continue
    if grep -q '^--load-extension=' "$flags" 2>/dev/null; then
      sed -i "0,/^--load-extension=/s|^--load-extension=.*|&,$extension|" "$flags"
    else
      printf '%s\n' "--load-extension=$extension" >>"$flags"
    fi
    echo "Note: links clicked in web apps follow from the next start of the browser ($profile)."
  done
}

remove_extension() {
  local browser profile flags
  for browser in "${browsers[@]}"; do
    read -r profile flags <<<"$browser"
    rm -f "$config/$profile/NativeMessagingHosts/$host.json"
    flags=$config/$flags
    grep -qF -- "$extension" "$flags" 2>/dev/null || continue
    sed -i -e "\|^--load-extension=$extension\$|d" -e "s|,$extension||" -e "s|=$extension,|=|" "$flags"
  done
}

point_entry() {
  if [[ ! -f $entry ]]; then
    local source="${OMARCHY_PATH:-/usr/share/omarchy}/applications/omarchy-browser.desktop"
    if [[ ! -f $source ]]; then
      echo "Note: Omarchy's browser entry was not found; links open as before."
      return
    fi
    mkdir -p "$(dirname "$entry")"
    cp "$source" "$entry"
  fi
  if grep -qxF "$ours" "$entry"; then
    return
  fi
  if ! grep -qxF "$theirs" "$entry"; then
    echo "Note: $entry starts something else than Omarchy's command; left as it is, links open as before."
    return
  fi
  local text
  text=$(<"$entry")
  printf '%s\n' "${text//"$theirs"/"$ours"}" >"$entry"
}

if [[ "${1:-}" == "--entry" ]]; then
  point_entry
  add_extension
  exit 0
fi

if [[ "${1:-}" == "--remove" ]]; then
  if [[ -f $entry ]] && grep -qxF "$ours" "$entry"; then
    text=$(<"$entry")
    printf '%s\n' "${text//"$ours"/"$theirs"}" >"$entry"
  fi
  [[ -f $hook ]] && grep -qF "$here/install.sh" "$hook" && rm -f "$hook"
  remove_extension
  for name in agent-workspace agent-workspace-link hyprctl uwsm-app uwsm; do
    target=$name
    [[ $name == uwsm ]] && target=uwsm-app
    [[ $(readlink "$bin/$name" 2>/dev/null) == "$here/bin/$target" ]] && rm -f "$bin/$name"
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
ln -sfn "$here/bin/agent-workspace-link" "$bin/agent-workspace-link"
point_entry
add_extension
# An Omarchy update may write its own entry and the browser's flags again.
mkdir -p "$(dirname "$hook")"
printf '#!/bin/bash\nexec %q --entry\n' "$here/install.sh" >"$hook"
chmod +x "$hook"
for name in uwsm-app uwsm; do
  if [[ -e "$bin/$name" && $(readlink "$bin/$name" 2>/dev/null) != "$here/bin/uwsm-app" ]]; then
    echo "Note: $bin/$name exists and is not from this project; apps an agent starts with $name will open where you are."
  else
    ln -sfn "$here/bin/uwsm-app" "$bin/$name"
  fi
done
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
