-- Agent workspaces: what a coding agent opens appears on the workspace of the
-- terminal the agent runs in, and never takes the keyboard.
--
-- Loaded by a dofile line in ~/.config/hypr/bindings.lua.
--
-- How it works: Omarchy starts every terminal in a systemd scope of its own,
-- and everything started inside that terminal stays in the scope. So the
-- control group of a new window's process names the terminal it came from,
-- with no help from the agent. When that terminal runs an agent, the window
-- is moved to the terminal's workspace before it is shown. Windows of a
-- terminal without an agent, and of everything else, are left alone.
--
-- `omarchy agent look` starts its windows through hyprctl, so Hyprland and
-- not the terminal is their parent. The hyprctl command of this project
-- (bin/hyprctl) tells this script which terminal asked, and the window is
-- started on that terminal's workspace.
--
-- An app that an agent starts for the user to keep (uwsm-app, the way Omarchy
-- starts every app) gets a scope of its own, so that it outlives the
-- terminal. The uwsm-app command of this project (bin/uwsm-app) names that
-- scope and tells this script which terminal asked: the app's windows open
-- on that terminal's workspace too, without the keyboard, and stay when the
-- terminal closes.
--
-- A link (bin/agent-workspace-link, the handler of http links) opens in the
-- browser on the workspace it was asked from: the user's when the user
-- clicked it, the terminal's when an agent opened it. The browser is running
-- already, so its new window is no terminal's: the command says which
-- terminal asked just before it asks the browser for the window.
--
-- A link clicked in a web app (a browser window without tabs) is kept by the
-- browser, which gives it to its tabbed window used last and asks for that
-- window to come forward. While a web app is the window in use, the other
-- windows of its browser may not come forward by asking; the extension of
-- this project (extension/) then has the link opened on the workspace of
-- the web app.

local M = {}

-- Programs that count as an agent. A terminal of class org.omarchy.agent
-- (the Quake console, the Agent key) always counts.
M.agents = {
  "claude", "codex", "opencode", "agy", "copilot", "crush", "grok", "openclaw",
  "cursor-agent", "hermes", "muse", "omp", "ori", "pi", "kimi", "qwen", "dsh",
  "mcode", "freebuff", "kilo", "devin", "amp", "aider", "gemini", "goose",
}
M.agent_classes = { "org.omarchy.agent" }

-- The share of the processor an agent's terminal gets when the machine is
-- busy. Other apps have 100. nil leaves it alone.
M.cpu_weight = 50
-- Memory above which the agent's terminal is slowed down, in systemd's
-- spelling ("8G", "50%"). nil sets no limit.
M.memory_high = nil
-- The most processes and threads an agent's terminal may hold. nil sets no
-- limit.
M.tasks_max = 4096
-- For how many seconds after an agent started an app for the user its new
-- windows still go to the agent's workspace. After that the app is the
-- user's: its windows open where they are asked for.
M.adopt_seconds = 120
-- For how many seconds the browser window an agent asked for is waited for.
M.link_seconds = 10

M.now = os.time

-- Where the files of the system are read from; the tests point these at a
-- folder of their own.
M.proc = "/proc"
M.cgroups = "/sys/fs/cgroup"

local TAG = "agent-workspace"
local QUIET = "agent-workspace-quiet"
local CONSOLE = "special:qconsole"

local scope_of_window = {} -- window address -> control group path
local placed = {} -- window address -> true, for windows this script placed
local home_of_scope = {} -- control group path -> address of the terminal
local limited = {} -- control group path -> true, once the limits are set
local console_workspace = nil -- the workspace the shared console belongs to
local adopted = {} -- scope name of an app an agent started -> { unit, scope, command, deadline }
local kept = {} -- window address of such an app -> scope of the agent's terminal
local awaited = nil -- the browser window an agent asked for: { scope, class, prefix, deadline }
local quiet = {} -- window address -> true, for browser windows held back while a web app is in use

local function read(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("a")
  file:close()
  return text
end

local function basename(path)
  return (path:gsub("^.*/", ""))
end

-- The control group of a process, when it is an app scope: the kind Omarchy
-- gives a terminal. Everything else (Hyprland's own children, services)
-- answers nil.
function M.scope_of_pid(pid)
  if not pid or pid <= 0 then
    return nil
  end
  local text = read(M.proc .. "/" .. pid .. "/cgroup")
  local path = text and text:match("0::([^\n]+)")
  if path and path:match("/app%-[^/]*%.scope$") then
    return path
  end
  return nil
end

local function is_agent_name(name)
  if not name or name == "" then
    return false
  end
  for _, agent in ipairs(M.agents) do
    if name == agent or (#agent >= 15 and name == agent:sub(1, 15)) then
      return true
    end
  end
  return false
end

-- Whether a process is an agent: by its name, or, for agents that run under
-- an interpreter, by the name of the program or script it was started with.
local function is_agent_pid(pid)
  local comm = read(M.proc .. "/" .. pid .. "/comm")
  if comm and is_agent_name(comm:gsub("%s+$", "")) then
    return true
  end
  local cmdline = read(M.proc .. "/" .. pid .. "/cmdline")
  if not cmdline then
    return false
  end
  local count = 0
  for arg in cmdline:gmatch("([^%z]+)") do
    count = count + 1
    if count > 2 then
      break
    end
    if is_agent_name(basename(arg)) then
      return true
    end
  end
  return false
end

-- A numbered field of /proc/<pid>/stat. The program name may hold spaces and
-- brackets; the fields are counted from the last closing bracket.
local function stat_field(pid, number)
  local stat = read(M.proc .. "/" .. pid .. "/stat")
  local rest = stat and stat:match("^.*%)%s+(.*)$")
  if not rest then
    return nil
  end
  local index = 2
  for field in rest:gmatch("%S+") do
    index = index + 1
    if index == number then
      return tonumber(field)
    end
  end
  return nil
end

-- The start time is the 22nd field.
local function start_time(pid)
  return stat_field(pid, 22) or math.huge
end

-- Whether a process runs in a terminal: the 7th field is its terminal, 0
-- when it has none.
local function has_terminal(pid)
  local terminal = stat_field(pid, 7)
  return terminal ~= nil and terminal ~= 0
end

-- Whether an agent runs in the terminal of a scope. A program with an
-- agent's name but no terminal is not one: a browser starts such a helper
-- for its extension (claude --chrome-native-host), and the browser is no
-- agent's terminal.
function M.scope_has_agent(scope)
  local procs = read(M.cgroups .. scope .. "/cgroup.procs")
  if not procs then
    return false
  end
  for pid in procs:gmatch("%d+") do
    if has_terminal(pid) and is_agent_pid(pid) then
      return true
    end
  end
  return false
end

local function scope_of(window)
  local address = window.address
  local scope = scope_of_window[address]
  if scope == nil then
    scope = M.scope_of_pid(window.pid) or false
    scope_of_window[address] = scope
  end
  return scope or nil
end

local function is_agent_class(class)
  for _, name in ipairs(M.agent_classes) do
    if class == name then
      return true
    end
  end
  return false
end

-- The terminal of a scope: the window this script did not place whose
-- process is the oldest. Remembered, so that it stays the same window while
-- that one lives.
local function home_window(scope, except)
  local known = home_of_scope[scope]
  local best, best_time = nil, nil
  for _, window in ipairs(hl.get_windows()) do
    if window.address ~= except and not placed[window.address] and scope_of(window) == scope then
      if window.address == known then
        return window
      end
      local time = start_time(window.pid)
      if not best or time < best_time then
        best, best_time = window, time
      end
    end
  end
  home_of_scope[scope] = best and best.address or nil
  return best
end

-- The workspace an agent's windows go to: the one its terminal is on. A
-- console of one workspace (special:qconsole-3, from the "console per
-- workspace" project) works for that workspace; the shared console works for
-- the workspace it was first opened on.
function M.target_of(workspace_name)
  if not workspace_name then
    return nil
  end
  local owner = workspace_name:match("^" .. CONSOLE:gsub("%-", "%%-") .. "%-(.+)$")
  if owner then
    return owner
  end
  if workspace_name == CONSOLE then
    if not console_workspace then
      local active = hl.get_active_workspace()
      console_workspace = active and active.name
    end
    return console_workspace
  end
  return workspace_name
end

-- The workspace of the terminal of a scope, when that terminal runs an
-- agent. Also sets the scope's limits the first time.
local function shell_quote(text)
  return "'" .. tostring(text):gsub("'", "'\\''") .. "'"
end

local function limit(scope)
  if limited[scope] then
    return
  end
  limited[scope] = true
  local properties = {}
  if M.cpu_weight then
    properties[#properties + 1] = "CPUWeight=" .. M.cpu_weight
  end
  if M.memory_high then
    properties[#properties + 1] = "MemoryHigh=" .. M.memory_high
  end
  if M.tasks_max then
    properties[#properties + 1] = "TasksMax=" .. M.tasks_max
  end
  if #properties == 0 then
    return
  end
  local command = "systemctl --user set-property --runtime " .. shell_quote(basename(scope))
  for _, property in ipairs(properties) do
    command = command .. " " .. shell_quote(property)
  end
  M.exec(command)
end

local function session(scope, except)
  local home = home_window(scope, except)
  if not home then
    return nil
  end
  if not is_agent_class(home.class) and not M.scope_has_agent(scope) then
    return nil
  end
  limit(scope)
  local workspace = home.workspace
  return home, M.target_of(workspace and workspace.name)
end

-- The workspace for a command that the scope `scope` asked Hyprland to
-- start; nil when that scope is no agent's.
function M.workspace_for_scope(scope)
  if type(scope) ~= "string" or not scope:match("/app%-[^/]*%.scope$") then
    return nil
  end
  local _, target = session(scope, nil)
  return target
end

-- An agent's terminal (`scope`) is about to start an app in a scope of its
-- own, named `unit`. Returns the workspace its windows will go to; nil when
-- that terminal runs no agent, and the app then opens as any other.
-- `command` is the name of the program: some apps (Electron ones) move
-- themselves to a scope of their own making, app-<name>-<pid>.scope, and are
-- then known by that name only.
function M.adopt(unit, scope, command)
  if type(unit) ~= "string" or not unit:match("^app%-[%w@_.:\\-]+%.scope$") then
    return nil
  end
  local target = M.workspace_for_scope(scope)
  if not target then
    return nil
  end
  local now = M.now()
  for name, claim in pairs(adopted) do
    if now > claim.deadline then
      adopted[name] = nil
    end
  end
  if type(command) ~= "string" or not command:match("^[%w_.+-]+$") then
    command = nil
  end
  adopted[unit] = { unit = unit, scope = scope, command = command, deadline = now + M.adopt_seconds }
  return target
end

-- The claim on a window whose app left the scope it was started in: found
-- by the name of its program.
local function claim_by_command(window, scope)
  local comm = read(M.proc .. "/" .. tostring(window.pid) .. "/comm")
  comm = comm and comm:gsub("%s+$", "") or ""
  local named = scope and basename(scope):match("^app%-(.+)%-%d+%.scope$")
  for _, claim in pairs(adopted) do
    local command = claim.command
    if command and (command == named or (comm ~= "" and comm == command:sub(1, 15))) then
      return claim
    end
  end
  return nil
end

-- Who opens a link. `pids` are the process that opens it and its parents,
-- separated by spaces. When one of them is an agent in the terminal of
-- `scope`, returns the workspace of that terminal; nil when the user opened
-- it (also by clicking it in an agent's terminal: the terminal is then the
-- parent, not the agent).
function M.link(scope, pids)
  local target = M.workspace_for_scope(scope)
  if not target or type(pids) ~= "string" then
    return nil
  end
  for pid in pids:gmatch("%d+") do
    if is_agent_pid(pid) then
      return target
    end
  end
  return nil
end

-- The agent of the terminal `scope` is about to ask the running browser for
-- a new window. The next window whose class is `class`, or starts with
-- `prefix`, goes to that terminal's workspace. Returns the workspace.
function M.await(scope, class, prefix)
  local target = M.workspace_for_scope(scope)
  if not target or type(class) ~= "string" or type(prefix) ~= "string" or (class == "" and prefix == "") then
    return nil
  end
  awaited = { scope = scope, class = class:lower(), prefix = prefix:lower(), deadline = M.now() + M.link_seconds }
  return target
end

local function is_awaited(window)
  if not awaited then
    return false
  end
  if M.now() > awaited.deadline then
    awaited = nil
    return false
  end
  local class = (window.class or ""):lower()
  if class == "" then
    return false
  end
  return class == awaited.class or (awaited.prefix ~= "" and class:sub(1, #awaited.prefix) == awaited.prefix)
end

-- The windows a terminal's agent has open: its own and those of the apps it
-- started for the user. Addresses, one per line. For `agent-workspace shot`.
function M.windows_of(scope)
  local list = {}
  for _, window in ipairs(hl.get_windows()) do
    local address = window.address
    if (placed[address] and scope_of_window[address] == scope) or kept[address] == scope then
      list[#list + 1] = address
    end
  end
  return table.concat(list, "\n")
end

local function selector(window)
  return "address:" .. window.address
end

local function set_no_focus(window, on)
  hl.dispatch(hl.dsp.window.set_prop({ window = selector(window), prop = "no_focus", value = on and "1" or "0" }))
end

hl.on("window.open_early", function(window)
  if not window then
    return
  end
  -- The browser window an agent asked for: like an app it started for the
  -- user, on the agent's workspace and without the keyboard.
  if is_awaited(window) then
    local from = awaited.scope
    awaited = nil
    local to = M.workspace_for_scope(from)
    if to then
      kept[window.address] = from
      set_no_focus(window, true)
      local workspace = window.workspace
      if not workspace or workspace.name ~= to then
        hl.dispatch(hl.dsp.window.move({ workspace = to, follow = false, window = selector(window) }))
      end
      return
    end
  end
  local scope = scope_of(window)
  -- An app an agent started for the user: to the agent's workspace, without
  -- the keyboard, but not the agent's window: it stays when the terminal
  -- closes and may come forward when it asks to.
  local claim = scope and adopted[basename(scope)]
  if not claim and next(adopted) then
    claim = claim_by_command(window, scope)
  end
  if not scope and not claim then
    return
  end
  if claim then
    local to = M.now() <= claim.deadline and M.workspace_for_scope(claim.scope)
    if not to then
      adopted[claim.unit] = nil
      return
    end
    kept[window.address] = claim.scope
    set_no_focus(window, true)
    local workspace = window.workspace
    if not workspace or workspace.name ~= to then
      hl.dispatch(hl.dsp.window.move({ workspace = to, follow = false, window = selector(window) }))
    end
    return
  end
  local home, target = session(scope, window.address)
  if not home or not target then
    return
  end
  -- Another window of the terminal program itself is the user's doing (a
  -- new terminal window), not the agent's.
  if window.class == home.class then
    return
  end
  placed[window.address] = true
  -- A window that cannot be focused is not given the keyboard when it
  -- opens; window.open below makes it a normal window again.
  set_no_focus(window, true)
  hl.dispatch(hl.dsp.window.tag({ window = selector(window), tag = "+" .. TAG }))
  local workspace = window.workspace
  if not workspace or workspace.name ~= target then
    hl.dispatch(hl.dsp.window.move({ workspace = target, follow = false, window = selector(window) }))
  end
end)

hl.on("window.open", function(window)
  if not window then
    return
  end
  if placed[window.address] or kept[window.address] then
    set_no_focus(window, false)
    return
  end
  -- A terminal that opens with an agent in it (the console, the Agent key)
  -- gets its limits now, not when its first window appears.
  if is_agent_class(window.class) then
    local scope = scope_of(window)
    if scope then
      limit(scope)
    end
  end
end)

-- A terminal in which an agent was started by hand: terminals put the
-- running program in their title, so a new title is the moment to look.
hl.on("window.title", function(window)
  if not window or placed[window.address] then
    return
  end
  local scope = scope_of(window)
  if scope and not limited[scope] and M.scope_has_agent(scope) then
    limit(scope)
  end
end)

-- A pinned window shows on every workspace: not for an agent's window.
hl.on("window.pin", function(window)
  if window and placed[window.address] and window.pinned then
    hl.dispatch(hl.dsp.window.pin({ window = selector(window), action = "off" }))
  end
end)

-- When the terminal goes, so do the windows its agent left open.
hl.on("window.destroy", function(window)
  if not window then
    return
  end
  local address = window.address
  local scope = scope_of_window[address]
  scope_of_window[address] = nil
  placed[address] = nil
  kept[address] = nil
  quiet[address] = nil
  if not scope or home_of_scope[scope] ~= address then
    return
  end
  home_of_scope[scope] = nil
  limited[scope] = nil
  for _, other in ipairs(hl.get_windows()) do
    if placed[other.address] and scope_of_window[other.address] == scope then
      hl.dispatch(hl.dsp.window.close({ window = selector(other) }))
    end
  end
end)

hl.on("workspace.created", function(workspace)
  if workspace and workspace.name == CONSOLE then
    local active = hl.get_active_workspace()
    console_workspace = active and active.name ~= CONSOLE and active.name or console_workspace
  end
end)

hl.on("workspace.removed", function(workspace)
  if workspace and workspace.name == CONSOLE then
    console_workspace = nil
  end
end)

-- Closes the windows that the agent of a scope opened; its terminal stays.
-- Returns how many. Used by `agent-workspace release`.
function M.close_session(scope)
  local count = 0
  for _, window in ipairs(hl.get_windows()) do
    if placed[window.address] and scope_of_window[window.address] == scope then
      hl.dispatch(hl.dsp.window.close({ window = selector(window) }))
      count = count + 1
    end
  end
  return count
end

-- An agent's window does not come forward by asking for it either.
hl.window_rule({
  name = "agent-workspaces",
  match = { tag = TAG },
  focus_on_activate = false,
})

-- A web app is a browser window whose class names a site:
-- chrome-<site>__<path>-<profile>.
function M.is_web_app(class)
  return type(class) == "string" and class:match("^%a[%w]*%-.*__.*%-.+$") ~= nil
end

local function set_quiet(address, on)
  hl.dispatch(hl.dsp.window.tag({ window = "address:" .. address, tag = (on and "+" or "-") .. QUIET }))
end

-- While a web app is the window in use, the other windows of its browser
-- are held back: a link clicked in the web app must not take the view to
-- the browser window on another workspace.
hl.on("window.active", function(window)
  local browser = window and M.is_web_app(window.class) and window.pid or nil
  local now = {}
  if browser then
    for _, other in ipairs(hl.get_windows()) do
      if other.pid == browser and not M.is_web_app(other.class) then
        now[other.address] = true
      end
    end
  end
  for address in pairs(quiet) do
    if not now[address] then
      quiet[address] = nil
      set_quiet(address, false)
    end
  end
  for address in pairs(now) do
    if not quiet[address] then
      quiet[address] = true
      set_quiet(address, true)
    end
  end
end)

hl.window_rule({
  name = "agent-workspaces-web-app",
  match = { tag = QUIET },
  focus_on_activate = false,
})

-- Programs that open a link by themselves read $BROWSER; Omarchy's shells
-- keep a value that is already set. Hyprland takes it at its start.
do
  local source = debug.getinfo(1, "S").source
  local folder = source:sub(1, 1) == "@" and source:match("^@(.*)/[^/]*$") or nil
  local command = folder and folder .. "/bin/agent-workspace-link"
  local file = command and io.open(command, "r")
  if file then
    file:close()
    if hl.env then
      hl.env("BROWSER", command)
    end
  end
end

-- Commands started through hyprctl. bin/hyprctl sets
-- __agent_workspaces_caller to the caller's scope for the length of one
-- call; a command without a workspace of its own then starts on the
-- workspace of that scope's terminal.
M.exec = hl.exec_cmd
-- For the agent-workspace command, which asks through `hyprctl repl`.
agent_workspaces = M
local dsp_exec_cmd = hl.dsp.exec_cmd

hl.dsp.exec_cmd = function(command, rules, ...)
  local target = M.workspace_for_scope(rawget(_G, "__agent_workspaces_caller"))
  if target and (type(rules) ~= "table" or rules.workspace == nil) then
    local with = {}
    if type(rules) == "table" then
      for key, value in pairs(rules) do
        with[key] = value
      end
    end
    with.workspace = target .. " silent"
    rules = with
  end
  return dsp_exec_cmd(command, rules, ...)
end

return M
