# taomarchy-agent-workspaces

A coding agent works in the workspace of its terminal: every window it opens
appears there and never takes the keyboard, so several agents can work at
once while you work somewhere else.

- Without it, a window an agent opens (the app it is building, a dialog, a
  preview from `omarchy agent look`) appears on the workspace you are looking
  at, and can take the keyboard while you type.
- With it, the window opens on the workspace of the agent's terminal. You
  stay where you are, and so does the keyboard. An agent in the Quake console
  works the same way.
- An agent's terminal gets half the processor share of other apps when the
  machine is busy, and at most 4096 processes. Idle, nothing is held back.
- When the terminal closes, the windows its agent left open close too.
- An app an agent starts for you to keep (a launcher it just installed, an
  app it restarts) opens on the agent's workspace as well, without the
  keyboard, and stays open after the terminal closes. Without this it opened
  on whatever workspace you had moved to in the meantime.
- A link you click (in a chat app, a terminal, anywhere) opens in the
  browser on the workspace you are on: in the browser window there, or in a
  new browser window when there is none. Without this it opened in the
  browser window used last, also one an agent had opened on another
  workspace, and took you there.
- A link you click in a web app (WhatsApp, any site started as an app)
  opens the same way, on the workspace of the web app. A web app is a window
  of the browser, so without this the browser kept the link to itself, gave
  it to its window used last and took you there. Chromium and Brave.
- A link an agent opens (a login page, a preview) opens in a browser window
  on the agent's workspace, without the keyboard. Without this it took you
  to the browser, wherever you were.
- An agent can screenshot its own windows one by one, also while their
  workspace is not in view, so it has no reason to capture your screen.
- Agents get a test desktop: a second Hyprland with your configuration and
  bar, as one window on their workspace, in a sandbox that cannot reach your
  real desktop. A Hyprland script or a bar widget is tried there, and
  installed on your desktop only as the last step.
- Terminals without an agent, and every other app, behave as before.
- Made and tested on Omarchy 4.6.1, Hyprland 0.57.2.

## How

Omarchy starts every terminal in a systemd scope of its own, and everything
started in that terminal stays in the scope. When a window opens, the script
reads the scope of its process; when the terminal of that scope runs an agent
(Claude Code, Codex, OpenCode and the others Omarchy knows, or the Omarchy
agent terminal), the window is moved to the terminal's workspace before it is
shown, and is not given the keyboard.

`omarchy agent look` starts its windows through `hyprctl`, so they do not
belong to the terminal. `bin/hyprctl`, linked into `~/.local/bin` ahead of
the real one, passes on who asked; every other `hyprctl` call goes straight
through.

An app meant to stay is started with `uwsm-app` (or `uwsm app`), as Omarchy
starts every app, and gets a scope of its own. `bin/uwsm-app`, linked into
`~/.local/bin` under both names, gives that scope a name and tells the script
which terminal asked when the caller is an agent's terminal; the app's
windows then go to that terminal's workspace for the next two minutes. An
app that moves itself to a scope of its own making (Electron apps and
Chromium do) is found by the name of its program instead. After
that the app is yours and its windows open where they are asked for. Calls
from anywhere else go straight through.

Links reach the browser through Omarchy's entry `omarchy-browser.desktop`.
`install.sh` points the copy in `~/.local/share/applications` at
`bin/agent-workspace-link`, and a hook does so again after an Omarchy update.
That command looks at who asks: with an agent among its parents the link is
the agent's, else yours. It then hands the link to the browser window on the
right workspace, or asks the browser for a new window; for an agent, the
script puts that window on the agent's workspace. Anything but one link goes
to Omarchy's own command as before. Programs that read `$BROWSER` get the
same command, from the next login on.

A link clicked in a web app never leaves the browser, so the browser gets
an extension (`extension/`): `install.sh` adds it to the `--load-extension`
line of the browser's flags file and makes `agent-workspace-link` known to
the browser as the extension's helper. When a web app opens a tab in a
tabbed window, the extension asks the helper where it belongs; the helper
puts the browser window on the web app's workspace in use, and the extension
moves the tab there, or to a new window when there is none. The page is not
loaded twice. While a web app is the window in use, the script keeps the
other windows of its browser from coming forward by asking, so the view
does not jump to another workspace in between. The extension reads the
address and title of the tab a web app opens, and nothing else.

The test desktop (`agent-workspace desktop`) runs your whole configuration
and bar a second time, so it is closed off with bubblewrap: it has its own
processes only, no session or system bus, no network unless asked for, a
read-only home folder with copies of `~/.config/hypr`, `~/.config/omarchy`
and Omarchy's state, and a runtime folder of its own. Without that, a bar
plugin that acts on the system would act on yours: one that quits apps
without a window would find no window in the test desktop and quit them all.

The rules for agents are a skill (`skill/agent-workspace`), linked into the
skill folders of the agents you have. The `agent-workspace` command gives
them `where`, `shot`, `desktop` and `release`; run it without arguments for the list.

## Install

```bash
git clone https://github.com/praxis-dev/taomarchy-agent-workspaces ~/.local/share/taomarchy-agent-workspaces
~/.local/share/taomarchy-agent-workspaces/install.sh
```

Add the line below to `~/.config/hypr/bindings.lua`:

```lua
dofile(os.getenv("HOME") .. "/.local/share/taomarchy-agent-workspaces/agent-workspaces.lua")
```

Then apply and check:

```bash
hyprctl reload && hyprctl configerrors
```

Links clicked in web apps follow from the next start of the browser: close
all its windows and web apps, then start it again.

## Settings

Set them on the table the file returns, in the line that loads it:

```lua
local agent_workspaces = dofile(os.getenv("HOME") .. "/.local/share/taomarchy-agent-workspaces/agent-workspaces.lua")
agent_workspaces.cpu_weight = 30      -- share of the processor under load; other apps have 100; nil for no change
agent_workspaces.memory_high = "8G"   -- slow the agent's terminal down above this much memory; nil (the default) for no limit
agent_workspaces.tasks_max = nil      -- most processes and threads; default 4096; nil for no limit
agent_workspaces.adopt_seconds = 300  -- how long the windows of an app an agent started still go to its workspace; default 120
agent_workspaces.link_seconds = 20    -- how long the browser window for an agent's link is waited for; default 10
table.insert(agent_workspaces.agents, "my-agent")  -- one more program that counts as an agent
```

## Limits

- It keeps agents out of your way; it does not lock them in. An agent that
  ignores the skill can still change your live configuration, switch your
  workspace with `hyprctl`, or screenshot your screen. Files are not
  protected.
- A window an agent opens in an app that is already running elsewhere
  belongs to that app, not to the terminal, and opens where the app decides
  (links in the browser are the exception, see above). The same goes for an app that the
  session starts itself when asked (D-Bus activation), and for one started
  with `systemd-run` directly instead of `uwsm-app`.
- A tab an agent opens through a browser extension or a debugging port, not
  as a link, opens where the browser decides.
- An agent's link opens a new browser window unless the browser window used
  last is on the agent's workspace: a tab cannot be given to another window
  without bringing that window forward.
- Links from web apps need Chromium or Brave. Google Chrome does not load
  an extension from its flags file, so there they open as before.
- While a web app is the window in use, a notification of a site that you
  click does not bring its browser tab forward; the browser window is marked
  as wanting attention instead.
- A password dialog an agent's command brings up opens where you are: it is
  yours to answer.
- The limits stay on a terminal after its agent exits, until the terminal
  closes.
- The test desktop needs the package `bubblewrap`. Each one takes about
  220 MB of memory, and some 50 MB more for the copies, while it runs.
- A command an agent runs with `agent-workspace desktop run` shows in the
  test desktop but runs outside the sandbox.
- The test desktop is ended with a kill signal: Hyprland 0.57 crashes when
  asked to exit while running as a window. Closing the test desktop's window
  by hand can show a crash notification for the same reason.
- If an Omarchy update stops starting terminals in scopes of their own,
  windows open where they are started again, as without this.

## Uninstall

```bash
~/.local/share/taomarchy-agent-workspaces/install.sh --remove
```

Remove the line from `bindings.lua` and run `hyprctl reload`.

## Tests

```bash
bash tests/run.sh
```
