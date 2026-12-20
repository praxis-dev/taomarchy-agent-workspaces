---
name: agent-workspace
description: >
  REQUIRED before opening any window on this desktop, running or screenshotting a program with a GUI, trying a Hyprland script, key binding, bar widget or shell plugin, or installing what you built (a tweak, a plugin, an app) into the system. You work in the workspace of your own terminal: your windows open there by themselves, a test desktop is there for anything that would change the live desktop, and installing is the last step. Triggers: open a window, launch the app, run the GUI, test the tweak, try it, hyprctl, hyprctl reload, bindings.lua, shell.json, install.sh, install it, release, omarchy agent look, focus, workspace.
---

# Working in Your Own Workspace

Other work is going on at this desktop while you work: the user's, and other
agents'. Your terminal is on one workspace, and all you show or try stays
there until the work is done.

## What happens by itself

- A window that you start (your app, a dialog, a browser you launch, the
  windows of `omarchy agent look`) opens on the workspace of your terminal
  and does not take the keyboard. The user may be looking at another
  workspace and will not see it; that is intended.
- `agent-workspace where` prints that workspace.
- An app that is the user's to keep (one you installed for them, one of
  theirs you restart) is started with `setsid uwsm-app -- <command>` (or
  `uwsm-app -- gtk-launch <name>.desktop`): it opens on your workspace too
  and stays open after your terminal closes. Never start such an app with
  `systemd-run` or through `hyprctl`.
- A link you open (`xdg-open <url>`, a login page a tool opens) opens in a
  browser window on your workspace, without the keyboard. Tell the user
  which workspace it is on when they have to act on it.
- `agent-workspace shot` screenshots the windows you have open, each alone,
  also while your workspace is not in view.
- When your terminal closes, the windows you left open are closed.

## What you must not do

- Do not move focus, switch workspace, or move windows with `hyprctl`
  (`hl.dsp.focus`, `hl.dsp.window.move`, `workspace` dispatchers). The view
  and the keyboard are the user's.
- Do not stop or restart an app the user has open unless they asked for it.
- Do not start a window on another workspace than your own, do not pin a
  window, do not make one fullscreen.
- Do not look at the desktop with a screenshot of the screen: it shows the
  user's workspace, not yours. Capture your own window
  (`agent-workspace shot` for one that is open,
  `omarchy agent look app -- <command>` for a program you built).
- Do not change the live desktop to try something: no `hyprctl reload`, no
  `hyprctl eval` or `keyword`, no edit of `~/.config/hypr`,
  `~/.config/omarchy` or `shell.json`, no restart of the shell, until the
  release step below.

## Trying what changes the desktop: the test desktop

A Hyprland script, a key binding, a window rule, a bar widget or a shell
plugin cannot be tried without a desktop. Use a test desktop: a second
Hyprland with the user's configuration and bar, running as one window on
your workspace.

```bash
agent-workspace desktop                      # start it, with the bar
agent-workspace desktop --no-bar             # lighter, when the bar is not needed
agent-workspace desktop --lua ./my-tweak.lua # and load a script after the user's configuration
agent-workspace desktop run -- hyprctl configerrors
agent-workspace desktop run -- foot          # start an app inside it
agent-workspace desktop shot                 # screenshot; prints the file
agent-workspace desktop stop
```

- It runs in a sandbox: it sees no process, no session or system bus and
  no network of the real desktop (`--net` gives it the network), and the
  home folder is read-only in it. So what the user's bar and scripts do
  there cannot reach the real desktop. Expect the bar to show no network
  and no sound, and launchers that start apps through the session to do
  nothing.
- Its `~/.config/hypr` and `~/.config/omarchy` are copies, and
  `agent-workspace desktop` prints where they are. To try a change, edit the
  copy (a `dofile` line, `shell.json`, a link to your plugin's folder) and
  run `agent-workspace desktop run -- hyprctl reload`.
- `agent-workspace desktop run -- <command>` shows the command's window in
  the test desktop, but the command itself runs outside the sandbox, like
  everything else you run: it is as careful as you are.
- It is as large as its window. For a set size, start it and then check
  `agent-workspace desktop run -- hyprctl monitors`.
- Keys cannot be pressed in it from outside. Call what the key would call:
  `agent-workspace desktop run -- hyprctl dispatch '<expression>'`.
- Start it only when you need it and stop it when you are done: it takes
  about 200 MB while it runs.
- A plain bar widget is still quicker to check with
  `omarchy agent look plugin <dir>`.

## Release: the last step

While you work, what you build stays uninstalled: no link into
`~/.config/omarchy/plugins`, no line in `bindings.lua`, no package, no
launcher entry. When it is tested and the user's task calls for it to be
installed:

1. Run the project's own install step (its `install.sh`, its link, its
   line in the configuration), once.
2. Check the live desktop took it: `hyprctl configerrors` is empty, the
   widget is on the bar.
3. `agent-workspace release`: ends your test desktop and closes the windows
   you left open.

If a test needs the live desktop after all (hardware, the lock screen, a
second monitor), say so to the user before you touch it.
