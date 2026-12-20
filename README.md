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
- Agents get a test desktop: a second Hyprland with your configuration and
  bar, as one window on their workspace. A Hyprland script or a bar widget is
  tried there, and installed on your desktop only as the last step.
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

The rules for agents are a skill (`skill/agent-workspace`), linked into the
skill folders of the agents you have. The `agent-workspace` command gives
them `where`, `desktop` and `release`; run it without arguments for the list.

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

## Settings

Set them on the table the file returns, in the line that loads it:

```lua
local agent_workspaces = dofile(os.getenv("HOME") .. "/.local/share/taomarchy-agent-workspaces/agent-workspaces.lua")
agent_workspaces.cpu_weight = 30      -- share of the processor under load; other apps have 100; nil for no change
agent_workspaces.memory_high = "8G"   -- slow the agent's terminal down above this much memory; nil (the default) for no limit
agent_workspaces.tasks_max = nil      -- most processes and threads; default 4096; nil for no limit
table.insert(agent_workspaces.agents, "my-agent")  -- one more program that counts as an agent
```

## Limits

- It keeps agents out of your way; it does not lock them in. An agent that
  ignores the skill can still change your live configuration, switch your
  workspace with `hyprctl`, or screenshot your screen. Files are not
  protected.
- A window an agent opens in an app that is already running elsewhere (a new
  tab or window of your browser) belongs to that app, not to the terminal,
  and opens where the app decides.
- The limits stay on a terminal after its agent exits, until the terminal
  closes.
- In the test desktop only `~/.config/hypr` and `~/.config/omarchy` are
  copies; the rest of the home folder is the real one.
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
