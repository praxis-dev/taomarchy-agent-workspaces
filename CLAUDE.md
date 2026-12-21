# taomarchy-agent-workspaces

Public, open source, part of taomarchy (interface tweaks for Omarchy). Keep
every detail of a real setup out of code, tests, commits and the README: no
user or host names, no paths of a real home folder, no device or monitor
models, no accounts, no lists of what one person has installed.

- `agent-workspaces.lua` runs inside Hyprland (dofile line in
  `~/.config/hypr/bindings.lua`); `bin/hyprctl`, `bin/agent-workspace`,
  `bin/agent-workspace-link` and `bin/uwsm-app` (as `uwsm-app` and `uwsm`)
  are linked into `~/.local/bin` by `install.sh`, the skill into the agents'
  skill folders. `install.sh` also points the `Exec` line of
  `~/.local/share/applications/omarchy-browser.desktop` at
  `agent-workspace-link` and writes the hook
  `~/.config/omarchy/hooks/post-update.d/agent-workspaces`, which does it
  again after an update. For links from web apps it adds `extension/` to
  the `--load-extension` line of `~/.config/chromium-flags.conf` and
  `brave-flags.conf` and writes `dev.taomarchy.agent_workspaces.json` into
  the browser's `NativeMessagingHosts` folder; the hook repeats that too.
- Never edit `/usr/share/omarchy`.
- What it stands on, to recheck after an Omarchy or Hyprland update:
  terminals start in `app-*.scope` (`uwsm-app` in `omarchy-launch-terminal`);
  `window.open_early` comes before the window is focused; the window
  property `no_focus` stops the first focus; `hyprctl dispatch` takes any Lua
  expression; `omarchy agent look` still starts windows with
  `hl.dsp.exec_cmd`; `hyprctl repl` prints a returned value.
- Links stand on: `~/.config/hyprland-mimeapps.list` naming
  `omarchy-browser.desktop` for http and https; `omarchy-cmd-default-browser`
  and `omarchy-cmd-browser-handoff` (a failed handoff means the browser is
  not running); the browser giving a new tab to its window focused last; and
  `--new-window`. `omarchy-launch-browser` is not used for one link: it
  focuses the browser window used last, on any workspace. The handler's
  entry must keep the name `omarchy-browser.desktop`: any other name in the
  mime list is taken by Omarchy for the browser itself. `hl.env` (for
  `BROWSER`) is read at Hyprland's start only.
- Links from web apps stand on: the web app's window class naming a site
  (`<browser>-<site>__<path>-<profile>`, `is_web_app`); the event
  `webNavigation.onCreatedNavigationTarget` firing for a tab a web app opens
  in another window, with window type `app` for the web app and `normal`
  for the tabbed window; `windows.getLastFocused` following the window
  Hyprland focuses; `--load-extension` in the flags file (Chromium, Brave;
  Chrome ignores it) and the helper file in
  `<profile folder>/NativeMessagingHosts`; the extension's address
  (`nooiljmapiajdiknlommonhadalldbfk`) following from the `key` in its
  manifest. The helper is `agent-workspace-link` itself, started by the
  browser with `chrome-extension://...` as its argument; it only focuses and
  answers `keep`, `here` or `new`, the extension moves the tab (a handoff
  to the browser after a fixed wait lost the tab to the far window when the
  window here had not been shown yet). A browser loads a changed extension
  at its next start, and its service worker only under a new file name
  (`background-<n>.js`).
- Live check of web app links, never in the user's browser: a second
  Chromium with `CHROME_USER_DATA_DIR` set to an empty folder holding the
  helper file, `--load-extension` and `--remote-debugging-port`, shown in
  the test desktop; a page with a `target="_blank"` link started with
  `--app=`; the click sent through the debugging port
  (`Input.dispatchMouseEvent`). The tab must end on the web app's workspace
  and `hyprctl activeworkspace` must not change.
- Whose link it is, is decided by the parents of the process and not by the
  scope alone: a link clicked in an agent's terminal is started by the
  terminal and is the user's.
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
  `app-Hyprland-agent-*`, and `agent-workspace shot` must capture it;
  `agent-workspace-link https://example.org` must open a browser window on
  the terminal's workspace, again with `hyprctl activewindow` unchanged.
- The README is the user's page: what changes for them, install, uninstall.
