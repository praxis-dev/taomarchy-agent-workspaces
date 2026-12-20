# taomarchy-agent-workspaces

Public, open source, part of taomarchy (interface tweaks for Omarchy). Keep
every detail of a real setup out of code, tests, commits and the README: no
user or host names, no paths of a real home folder, no device or monitor
models, no accounts, no lists of what one person has installed.

- `agent-workspaces.lua` runs inside Hyprland (dofile line in
  `~/.config/hypr/bindings.lua`); `bin/hyprctl`, `bin/agent-workspace` and
  `bin/uwsm-app` (as `uwsm-app` and `uwsm`) are linked into `~/.local/bin`
  by `install.sh`, the skill into the agents'
  skill folders.
- Never edit `/usr/share/omarchy`.
- What it stands on, to recheck after an Omarchy or Hyprland update:
  terminals start in `app-*.scope` (`uwsm-app` in `omarchy-launch-terminal`);
  `window.open_early` comes before the window is focused; the window
  property `no_focus` stops the first focus; `hyprctl dispatch` takes any Lua
  expression; `omarchy agent look` still starts windows with
  `hl.dsp.exec_cmd`; `hyprctl repl` prints a returned value.
- Hyprland loads a changed `agent-workspaces.lua` only on `hyprctl reload`.
- The test desktop must stay sandboxed (`sandbox_args` in
  `bin/agent-workspace`, checked by `tests/sandbox.sh`). The first version
  ran the second bar against the real system: a plugin that quits apps
  without a window (autokill on) found no window in the test desktop and
  quit every app of the real desktop. Never start the user's bar or
  configuration a second time outside the sandbox, also not to try something.
- bwrap without `--die-with-parent` (the command that starts it exits); the
  sandbox is ended by killing the process below bwrap, its first process.
- A command started with `uwsm-app` is not a child of the command that
  started it: a workspace given to `hl.dsp.exec_cmd` does not reach its
  window. `bin/uwsm-app` covers it: it stands on `uwsm-app -u <name>` naming
  the scope exactly, and on the scope's name being the last part of the
  control group path.
- Commands an agent's tool starts are ended with the tool call unless they
  are detached (`setsid`); a test that starts an app must detach it.
- Hyprland's sockets sit about 80 characters below the runtime folder and a
  socket path ends at 107: the test desktop's runtime folder must stay
  directly under `$XDG_RUNTIME_DIR` with a name of at most 8 characters.
- A nested Hyprland 0.57.2 segfaults on exit and on SIGTERM, and Omarchy
  shows a crash notification for it: end it with SIGKILL only.
- Tests: `bash tests/run.sh`. Live check from an agent's terminal while
  another workspace is in view: a dialog (`zenity --info`) and
  `omarchy agent look app -- zenity --info` must open on the terminal's
  workspace, with `hyprctl activewindow` unchanged; so must
  `setsid uwsm-app -- zenity --info`, in a scope named
  `app-Hyprland-agent-*`, and `agent-workspace shot` must capture it.
- The README is the user's page: what changes for them, install, uninstall.
