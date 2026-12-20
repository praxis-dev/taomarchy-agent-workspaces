#!/bin/bash
# The sandbox of the test desktop, tried with a harmless script in place of
# Hyprland: nothing of the real desktop may be reachable from inside.
# Usage: bash tests/run.sh
if ! type -P bwrap >/dev/null || [[ -z ${WAYLAND_DISPLAY:-} ]]; then
  echo "skip the sandbox tests: they need bubblewrap and a display"
  exit 0
fi
runtime=${XDG_RUNTIME_DIR:-/run/user/$UID}
state=$runtime/agent-workspaces/test-$$
run=$runtime/aw-t$$
eval "$(sed -n '/^sandbox_args() {/,/^}/p; /^make_copies() {/,/^}/p' bin/agent-workspace)"
trap 'rm -rf "$state" "$run"; rmdir "$runtime/agent-workspaces" 2>/dev/null' EXIT
make_copies || { echo "FAIL the copies could not be made"; exit 1; }
display=$WAYLAND_DISPLAY
[[ $display == /* ]] || display=$runtime/$display
mapfile -t args < <(sandbox_args false "$display")

out=$(bwrap "${args[@]}" bash -c '
  (( $(ps -e --no-headers | wc -l) < 10 )) && echo "ok   only its own processes are visible" || echo "FAIL processes of the system are visible"
  kill -0 '"$$"' 2>/dev/null && echo "FAIL a process outside can be signalled" || echo "ok   no process outside can be signalled"
  touch "$HOME/.agent-workspaces-test" 2>/dev/null && echo "FAIL the home folder can be written" || echo "ok   the home folder is read-only"
  touch "$HOME/.config/hypr/.agent-workspaces-test" 2>/dev/null && echo "ok   the Hyprland configuration is a writable copy" || echo "FAIL the Hyprland configuration cannot be written"
  touch "$HOME/.config/omarchy/.agent-workspaces-test" 2>/dev/null && echo "ok   the Omarchy configuration is a writable copy" || echo "FAIL the Omarchy configuration cannot be written"
  [[ -e $XDG_RUNTIME_DIR/bus || -n ${DBUS_SESSION_BUS_ADDRESS:-} ]] && echo "FAIL the session bus is reachable" || echo "ok   no session bus"
  [[ -e /run/dbus/system_bus_socket ]] && echo "FAIL the system bus is reachable" || echo "ok   no system bus"
  [[ -e $XDG_RUNTIME_DIR/systemd ]] && echo "FAIL the user service manager is reachable" || echo "ok   no user service manager"
  [[ $(awk "NR > 2" /proc/net/dev | wc -l) == 1 ]] && echo "ok   no network" || echo "FAIL the network is reachable"
  [[ -S $XDG_RUNTIME_DIR/wayland-host ]] && echo "ok   the display to open the window on is there" || echo "FAIL no display"
')
echo "$out"
failed=$(grep -c '^FAIL' <<<"$out")
[[ ! -e $HOME/.agent-workspaces-test && ! -e $HOME/.config/hypr/.agent-workspaces-test && ! -e $HOME/.config/omarchy/.agent-workspaces-test ]] \
  && echo "ok   nothing was written outside" || { echo "FAIL something was written outside"; failed=$(( failed + 1 )); }
echo "$failed failed"
exit $(( failed > 0 ))
