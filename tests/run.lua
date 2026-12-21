-- Runs the script against a stand-in for Hyprland's `hl` and a made-up /proc.
-- Usage: bash tests/run.sh
local dir = os.getenv("TEST_DIR")
local failed = 0
local function check(what, ok)
  print((ok and "ok   " or "FAIL ") .. what)
  if not ok then failed = failed + 1 end
end
local function write(path, text)
  os.execute("mkdir -p '" .. path:gsub("/[^/]*$", "") .. "'")
  local f = assert(io.open(path, "w")); f:write(text); f:close()
end

local SLICE = "/user.slice/user-1000.slice/user@1000.service/app.slice/app-graphical.slice/"
local function scope_path(name) return SLICE .. "app-Hyprland-" .. name .. ".scope" end

-- A process: its control group, name, command line and start time. It runs
-- in a terminal unless `terminal` is false.
local function process(pid, scope, name, cmdline, started, terminal)
  write(dir .. "/proc/" .. pid .. "/cgroup", "0::" .. scope .. "\n")
  write(dir .. "/proc/" .. pid .. "/comm", name .. "\n")
  write(dir .. "/proc/" .. pid .. "/cmdline", cmdline or (name .. "\0"))
  local fields = {}
  for i = 3, 52 do fields[#fields + 1] = (i == 22) and tostring(started or pid) or (i == 7 and terminal ~= false) and "34816" or "0" end
  write(dir .. "/proc/" .. pid .. "/stat", pid .. " (" .. name .. ") " .. table.concat(fields, " ") .. "\n")
  local procs = io.open(dir .. "/cgroup" .. scope .. "/cgroup.procs", "r")
  local old = procs and procs:read("a") or ""
  if procs then procs:close() end
  write(dir .. "/cgroup" .. scope .. "/cgroup.procs", old .. pid .. "\n")
end

-- A fresh Hyprland: windows, the handlers the script registers, what it did.
local function start()
  local world = { windows = {}, handlers = {}, dispatched = {}, executed = {}, rules = {}, active = "1", started = {} }
  local function dsp(kind)
    return function(args) return { kind = kind, args = args } end
  end
  hl = {
    on = function(event, fn) world.handlers[event] = fn end,
    get_windows = function() return world.windows end,
    get_active_workspace = function() return { name = world.active } end,
    dispatch = function(d)
      world.dispatched[#world.dispatched + 1] = d
      if d.kind == "move" then
        for _, w in ipairs(world.windows) do
          if "address:" .. w.address == d.args.window then w.workspace = { name = d.args.workspace } end
        end
      end
    end,
    exec_cmd = function(command) world.executed[#world.executed + 1] = command end,
    window_rule = function(rule) world.rules[#world.rules + 1] = rule end,
    dsp = {
      exec_cmd = function(command, rules) world.started[#world.started + 1] = { command = command, rules = rules } end,
      window = { set_prop = dsp("set_prop"), tag = dsp("tag"), move = dsp("move"), pin = dsp("pin"), close = dsp("close") },
    },
  }
  __agent_workspaces_caller = nil
  local M = dofile("agent-workspaces.lua")
  M.proc = dir .. "/proc"
  M.cgroups = dir .. "/cgroup"
  world.M = M
  function world.window(address, class, pid, workspace)
    local w = { address = address, class = class, pid = pid, workspace = { name = workspace } }
    world.windows[#world.windows + 1] = w
    return w
  end
  function world.open(w)
    world.handlers["window.open_early"](w)
    world.handlers["window.open"](w)
  end
  function world.did(kind, address)
    for _, d in ipairs(world.dispatched) do
      if d.kind == kind and d.args.window == "address:" .. address then return d.args end
    end
  end
  return world
end

local AGENT, PLAIN, CONSOLE, NODE = scope_path("foot-aaaa"), scope_path("foot-bbbb"), scope_path("foot-cccc"), scope_path("foot-dddd")
process(100, AGENT, "foot"); process(101, AGENT, "bash"); process(102, AGENT, "claude"); process(103, AGENT, "my app")
process(200, PLAIN, "foot"); process(201, PLAIN, "bash"); process(202, PLAIN, "viewer")
process(300, CONSOLE, "foot"); process(301, CONSOLE, "viewer")
process(400, NODE, "foot"); process(401, NODE, "node", "node\0/usr/lib/node_modules/x/bin/copilot\0"); process(402, NODE, "viewer")
write(dir .. "/proc/500/cgroup", "0::/user.slice/user-1000.slice/user@1000.service/session.slice/wayland-wm@hyprland.desktop.service\n")

do -- A browser whose extension runs a helper named like an agent is no agent's terminal.
  local BROWSER = SLICE .. "app-org.chromium.Chromium-900.scope"
  process(900, BROWSER, "chromium", nil, nil, false)
  process(901, BROWSER, "claude", "/usr/lib/claude-code/claude\0--chrome-native-host\0", nil, false)
  local world = start()
  world.open(world.window("0x90", "chromium", 900, "6"))
  world.open(world.window("0x91", "chrome-web.whatsapp.com__-Default", 900, "4"))
  check("a browser's web app window stays where it was opened", #world.dispatched == 0 and #world.executed == 0)
end
do -- An agent's window goes to the workspace of its terminal and takes no focus.
  local world = start()
  local terminal = world.window("0xa", "foot", 100, "4")
  world.open(terminal)
  check("the terminal itself is left alone", #world.dispatched == 0)
  local app = world.window("0xb", "my-app", 103, "1")
  world.handlers["window.open_early"](app)
  local move = world.did("move", "0xb")
  check("the agent's window is moved to the terminal's workspace", move and move.workspace == "4" and move.follow == false)
  check("it cannot be focused while it opens", world.did("set_prop", "0xb").value == "1")
  check("it is tagged", world.did("tag", "0xb").tag == "+agent-workspace")
  world.dispatched = {}
  world.handlers["window.open"](app)
  check("it can be focused once it is open", world.did("set_prop", "0xb").value == "0")
  check("the terminal's share of the machine is set once",
    #world.executed == 1 and world.executed[1]:find("set-property --runtime 'app-Hyprland-foot-aaaa.scope' 'CPUWeight=50' 'TasksMax=4096'", 1, true) ~= nil)

  -- The terminal moved: the next window follows it.
  terminal.workspace = { name = "7" }
  local second = world.window("0xc", "my-app", 103, "1")
  world.open(second)
  check("a later window follows the terminal to its new workspace", world.did("move", "0xc").workspace == "7")
  check("the limits are not set a second time", #world.executed == 1)

  -- A window already on the right workspace is not moved.
  world.dispatched = {}
  local third = world.window("0xd", "my-app", 103, "7")
  world.open(third)
  check("a window already there is not moved", world.did("move", "0xd") == nil and world.did("set_prop", "0xd") ~= nil)

  -- Another terminal window from the same scope is the user's.
  world.dispatched = {}
  world.open(world.window("0xe", "foot", 101, "1"))
  check("another window of the terminal program is left alone", #world.dispatched == 0)

  -- Pinning is undone.
  world.dispatched = {}
  third.pinned = true
  world.handlers["window.pin"](third)
  check("an agent's window is unpinned", world.did("pin", "0xd") ~= nil)

  -- The terminal closes: the agent's windows close with it.
  world.dispatched = {}
  world.handlers["window.destroy"](terminal)
  check("closing the terminal closes the agent's windows",
    world.did("close", "0xb") and world.did("close", "0xc") and world.did("close", "0xd") and not world.did("close", "0xe"))
end

do -- A terminal without an agent.
  local world = start()
  world.open(world.window("0xa", "foot", 200, "4"))
  world.open(world.window("0xb", "viewer", 202, "1"))
  check("a window from a terminal without an agent is left alone", #world.dispatched == 0 and #world.executed == 0)
end

do -- A window that is no terminal's.
  local world = start()
  world.open(world.window("0xa", "foot", 100, "4"))
  world.open(world.window("0xb", "viewer", 500, "1"))
  world.open(world.window("0xc", "viewer", 999, "1"))
  check("a window outside any terminal is left alone", #world.dispatched == 0)
end

do -- The console.
  local world = start()
  local console = world.window("0xa", "org.omarchy.agent", 300, "special:qconsole-3")
  world.open(console)
  check("an agent terminal gets its limits when it opens", #world.executed == 1)
  world.open(world.window("0xb", "viewer", 301, "1"))
  check("the console of workspace 3 works on workspace 3", world.did("move", "0xb").workspace == "3")

  console.workspace = { name = "special:qconsole" }
  world.active = "2"
  world.handlers["workspace.created"]({ name = "special:qconsole" })
  world.active = "5"
  world.open(world.window("0xc", "viewer", 301, "5"))
  check("the shared console works on the workspace it was opened on", world.did("move", "0xc").workspace == "2")
end

do -- An agent that runs under an interpreter.
  local world = start()
  world.open(world.window("0xa", "foot", 400, "6"))
  world.open(world.window("0xb", "viewer", 402, "1"))
  check("an agent started through node is recognized", world.did("move", "0xb") and world.did("move", "0xb").workspace == "6")
  world.handlers["window.title"](world.windows[1])
  check("a new title does not set the limits twice", #world.executed == 1)
end

do -- A terminal where an agent is started by hand gets limits on a new title.
  local world = start()
  local terminal = world.window("0xa", "foot", 100, "4")
  world.open(terminal)
  check("no limits before the title changes", #world.executed == 0)
  world.handlers["window.title"](terminal)
  check("limits when the title changes and an agent runs", #world.executed == 1)
end

do -- Commands started through hyprctl.
  local world = start()
  world.open(world.window("0xa", "foot", 100, "4"))
  world.open(world.window("0xz", "foot", 200, "9"))
  __agent_workspaces_caller = AGENT
  hl.dsp.exec_cmd("viewer", { float = true })
  check("a command an agent starts through hyprctl gets the terminal's workspace",
    world.started[1].rules.workspace == "4 silent" and world.started[1].rules.float == true)
  hl.dsp.exec_cmd("viewer", { workspace = "2" })
  check("a command with a workspace of its own keeps it", world.started[2].rules.workspace == "2")
  hl.dsp.exec_cmd("viewer")
  check("a command without rules gets them", world.started[3].rules.workspace == "4 silent")
  __agent_workspaces_caller = PLAIN
  hl.dsp.exec_cmd("viewer", { float = true })
  check("a command from a terminal without an agent is unchanged", world.started[4].rules.workspace == nil)
  __agent_workspaces_caller = nil
  hl.dsp.exec_cmd("viewer")
  check("a command from anywhere else is unchanged", world.started[5].rules == nil)
  __agent_workspaces_caller = "/nonsense'; os.exit() --"
  hl.dsp.exec_cmd("viewer")
  check("a caller that is no scope is ignored", world.started[6].rules == nil)
  __agent_workspaces_caller = nil
end

do -- An app an agent starts for the user, in a scope of its own.
  local world = start()
  local clock = 1000
  world.M.now = function() return clock end
  local APP, OTHER = scope_path("agent-1111"), scope_path("agent-2222")
  process(600, APP, "game"); process(601, OTHER, "game")
  local terminal = world.window("0xa", "foot", 100, "4")
  world.open(terminal)
  world.open(world.window("0xz", "foot", 200, "9"))
  check("an agent's terminal may adopt an app", world.M.adopt("app-Hyprland-agent-1111.scope", AGENT) == "4")
  check("a terminal without an agent may not", world.M.adopt("app-Hyprland-agent-2222.scope", PLAIN) == nil)
  check("a name that is no app scope is refused", world.M.adopt("x'; os.exit() --", AGENT) == nil)
  world.dispatched = {}
  local game = world.window("0xb", "game", 600, "1")
  world.handlers["window.open_early"](game)
  check("the app's window goes to the agent's workspace", world.did("move", "0xb") and world.did("move", "0xb").workspace == "4")
  check("it takes no focus while it opens", world.did("set_prop", "0xb").value == "1")
  check("it is not tagged as the agent's window", world.did("tag", "0xb") == nil)
  world.dispatched = {}
  world.handlers["window.open"](game)
  check("it can be focused once it is open", world.did("set_prop", "0xb").value == "0")
  check("it is listed with the agent's windows", world.M.windows_of(AGENT) == "0xb")
  world.dispatched = {}
  world.open(world.window("0xc", "game", 601, "1"))
  check("an app that was not adopted is left alone", #world.dispatched == 0)
  clock = clock + 121
  world.open(world.window("0xd", "game", 600, "1"))
  check("after the time the app's new windows open where they are asked for", #world.dispatched == 0)
  world.handlers["window.destroy"](terminal)
  check("the app stays when the terminal closes", world.did("close", "0xb") == nil)
end

do -- An app that moves itself to a scope of its own making.
  local world = start()
  local OWN = SLICE:gsub("app%-graphical%.slice/$", "") .. "app-launcher-700.scope"
  process(700, OWN, "launcher"); process(701, scope_path("agent-4444"), "viewer")
  world.open(world.window("0xa", "foot", 100, "4"))
  world.M.adopt("app-Hyprland-agent-3333.scope", AGENT, "launcher")
  world.dispatched = {}
  world.open(world.window("0xc", "viewer", 202, "1"))
  check("another program's window is left alone meanwhile", #world.dispatched == 0)
  world.open(world.window("0xb", "launcher", 700, "1"))
  check("it is found by the name of its program", world.did("move", "0xb") and world.did("move", "0xb").workspace == "4")
  check("a name that is no program name is not kept", world.M.adopt("app-Hyprland-agent-4444.scope", AGENT, "x y") == "4")
  world.dispatched = {}
  world.open(world.window("0xd", "viewer", 701, "1"))
  check("its scope still names it", world.did("move", "0xd") ~= nil)
end

do -- A link an agent opens in the running browser.
  local world = start()
  local clock = 1000
  world.M.now = function() return clock end
  world.open(world.window("0xa", "foot", 100, "4"))
  world.open(world.window("0xz", "foot", 200, "9"))
  check("a link opened below an agent is the agent's", world.M.link(AGENT, "103 102 101 100 ") == "4")
  check("a link the terminal itself opens is the user's", world.M.link(AGENT, "100 ") == nil)
  check("a link from a terminal without an agent is the user's", world.M.link(PLAIN, "202 201 200 ") == nil)
  check("a caller that is no scope is the user", world.M.link("x'; os.exit() --", "102") == nil)
  check("a terminal without an agent may not await a window", world.M.await(PLAIN, "Chromium", "chromium") == nil)
  check("an agent's terminal may", world.M.await(AGENT, "Chromium", "chromium") == "4")
  world.dispatched = {}
  world.open(world.window("0xb", "viewer", 500, "1"))
  check("another app's window is left alone meanwhile", #world.dispatched == 0)
  local browser = world.window("0xc", "chromium", 500, "1")
  world.handlers["window.open_early"](browser)
  check("the browser's new window goes to the agent's workspace", world.did("move", "0xc") and world.did("move", "0xc").workspace == "4")
  check("it takes no focus while it opens", world.did("set_prop", "0xc").value == "1")
  check("it is not tagged as the agent's window", world.did("tag", "0xc") == nil)
  world.dispatched = {}
  world.handlers["window.open"](browser)
  check("it can be focused once it is open", world.did("set_prop", "0xc").value == "0")
  world.dispatched = {}
  world.open(world.window("0xd", "chromium", 500, "1"))
  check("only one window is awaited", #world.dispatched == 0)
  world.M.await(AGENT, "", "google-chrome")
  world.open(world.window("0xe", "Google-chrome-beta", 500, "1"))
  check("the class may only begin with the browser's name", world.did("move", "0xe") ~= nil)
  world.dispatched = {}
  world.M.await(AGENT, "Chromium", "chromium")
  clock = clock + 11
  world.open(world.window("0xf", "chromium", 500, "1"))
  check("a window that comes too late is left alone", #world.dispatched == 0)
  world.handlers["window.destroy"](world.windows[1])
  check("the browser's window stays when the terminal closes", world.did("close", "0xc") == nil)
end

do -- Settings.
  local world = start()
  world.M.cpu_weight, world.M.tasks_max, world.M.memory_high = nil, nil, "8G"
  world.open(world.window("0xa", "org.omarchy.agent", 300, "4"))
  check("only the limits that are set are applied", world.executed[1]:find("'MemoryHigh=8G'", 1, true) and not world.executed[1]:find("CPUWeight"))
  local quiet = start()
  quiet.M.cpu_weight, quiet.M.tasks_max = nil, nil
  quiet.open(quiet.window("0xa", "org.omarchy.agent", 300, "4"))
  check("no limits, no command", #quiet.executed == 0)
end

do -- A web app in use holds back the other windows of its browser.
  local world = start()
  local tabs = world.window("0x1", "chromium", 500, "8")
  local app = world.window("0x2", "chrome-chat.example.org__-Default", 500, "7")
  local other = world.window("0x3", "foot", 600, "7")
  check("a class that names a site is a web app", world.M.is_web_app("chrome-chat.example.org__-Default") and world.M.is_web_app("brave-example.org__app-Profile_1"))
  check("a browser's own class is not", not world.M.is_web_app("chromium") and not world.M.is_web_app("brave-browser") and not world.M.is_web_app("foot"))
  world.handlers["window.active"](app)
  local held = world.did("tag", "0x1")
  check("the browser's tabbed window is held back while its web app is in use", held and held.tag == "+agent-workspace-quiet")
  check("the web app and other programs are not", not world.did("tag", "0x2") and not world.did("tag", "0x3"))
  world.dispatched = {}
  world.handlers["window.active"](app)
  check("it is held back once", #world.dispatched == 0)
  world.handlers["window.active"](other)
  local freed = world.did("tag", "0x1")
  check("it is let go when another window is in use", freed and freed.tag == "-agent-workspace-quiet")
  world.dispatched = {}
  world.handlers["window.active"](app)
  world.handlers["window.destroy"](tabs)
  world.dispatched = {}
  world.handlers["window.active"](nil)
  check("a closed window is forgotten", #world.dispatched == 0)
  local rule
  for _, r in ipairs(world.rules) do if r.match.tag == "agent-workspace-quiet" then rule = r end end
  check("a held back window does not come forward by asking", rule and rule.focus_on_activate == false)
end

print(failed == 0 and "all passed" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
