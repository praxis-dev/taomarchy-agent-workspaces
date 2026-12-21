#!/bin/bash
# Tests of bin/agent-workspace-link against stand-ins for Hyprland, the
# browser and Omarchy's commands. Usage: bash tests/run.sh
dir=${TEST_DIR:?}/link
failed=0
check() {
  if [[ $2 == $3 ]]; then echo "ok   $1"; else echo "FAIL $1"; echo "  got:    $2"; echo "  wanted: $3"; failed=$(( failed + 1 )); fi
}
mkdir -p "$dir/bin" "$dir/data/applications"
printf '[Desktop Entry]\nExec=/usr/bin/browser %%U\nStartupWMClass=Browser\n' >"$dir/data/applications/browser.desktop"
log=$dir/log
# Each stand-in writes what it was asked to the log.
cat >"$dir/bin/omarchy-cmd-default-browser" <<'FAKE'
#!/bin/bash
echo browser.desktop
FAKE
cat >"$dir/bin/omarchy-launch-browser" <<'FAKE'
#!/bin/bash
echo "launch $*" >>"$LOG"
FAKE
cat >"$dir/bin/omarchy-cmd-browser-handoff" <<'FAKE'
#!/bin/bash
echo "handoff $*" >>"$LOG"
[[ $RUNNING == true ]]
FAKE
cat >"$dir/bin/uwsm-app" <<'FAKE'
#!/bin/bash
echo "start $*" >>"$LOG"
FAKE
cat >"$dir/hyprctl" <<'FAKE'
#!/bin/bash
case $1 in
  repl)
    case $2 in
      *agent_workspaces.link\(*) echo "link" >>"$LOG"; echo "${AGENT:-nil}" ;;
      *agent_workspaces.await\(*) echo "await ${2##*await(}" >>"$LOG"; echo "${AGENT:-nil}" ;;
    esac ;;
  activeworkspace) echo '{"name":"3"}' ;;
  clients) echo "$CLIENTS" ;;
  dispatch) echo "dispatch $2" >>"$LOG" ;;
esac
FAKE
chmod +x "$dir"/bin/* "$dir/hyprctl"
export PATH=$dir/bin:$PATH LOG=$log AGENT_WORKSPACES_HYPRCTL=$dir/hyprctl XDG_DATA_HOME=$dir/data XDG_DATA_DIRS=$dir/none
export HYPRLAND_INSTANCE_SIGNATURE=test

# Runs the command and prints the log on one line. A start of the browser is
# written from the background: wait for it when one is expected.
run() {
  rm -f "$log"
  bin/agent-workspace-link "$@"
  local tries=0
  while [[ ${WAIT:-} == start ]] && ! grep -q '^start' "$log" 2>/dev/null && (( tries++ < 50 )); do sleep 0.02; done
  tr '\n' '|' <"$log" 2>/dev/null
}
read -r line </proc/self/cgroup
in_scope=false
[[ ${line#0::} =~ /app-[A-Za-z0-9@_.:\\-]+\.scope$ ]] && in_scope=true
link=""
[[ $in_scope == true ]] && link="link|"

other='{"address":"0x6","class":"Browser","focusHistoryID":1,"workspace":{"name":"6"}}'
mine='{"address":"0x3","class":"browser","focusHistoryID":4,"workspace":{"name":"3"}}'
app='{"address":"0x9","class":"chrome-app-Default","focusHistoryID":0,"workspace":{"name":"3"}}'
url=https://example.org/a

export RUNNING=true
check "more than one link is passed on to Omarchy" "$(run "$url" "$url")" "launch $url $url|"
check "an option is passed on to Omarchy" "$(run --private)" "launch --private|"
check "no link is passed on to Omarchy" "$(run)" "launch |"

unset AGENT
check "your link, no browser window on your workspace: a new window" \
  "$(CLIENTS="[$other,$app]" run "$url")" "${link}handoff /usr/bin/browser --new-window $url|"
check "your link, a browser window on your workspace: that window, then the link" \
  "$(CLIENTS="[$other,$mine]" run "$url")" "${link}dispatch hl.dsp.focus({ window = \"address:0x3\" })|handoff /usr/bin/browser $url|"
check "your link, the browser is not running: it is started" \
  "$(RUNNING=false WAIT=start CLIENTS="[]" run "$url")" "${link}handoff /usr/bin/browser --new-window $url|start -- /usr/bin/browser --new-window $url|"

if [[ $in_scope == true ]]; then
  export AGENT=6
  check "an agent's link, its browser window was used last: a tab there, no focus" \
    "$(CLIENTS="[$other,$mine]" run "$url")" "link|handoff /usr/bin/browser $url|"
  export AGENT=3
  check "an agent's link, another browser window was used last: a new window, awaited" \
    "$(CLIENTS="[$other,$mine]" run "$url")" "link|await \"/*.scope\", \"Browser\", \"browser\")|handoff /usr/bin/browser --new-window $url|"
  export AGENT=5
  check "an agent's link, no browser window on its workspace: a new window, awaited" \
    "$(CLIENTS="[$other,$mine]" run "$url")" "link|await \"/*.scope\", \"Browser\", \"browser\")|handoff /usr/bin/browser --new-window $url|"
fi

# The extension's helper: the message is the link and the title of the web
# app, the answer says where the tab belongs.
host() {
  rm -f "$log"
  local message=$1 answer
  answer=$(printf "\\x$(printf %02x ${#message})\\x00\\x00\\x00%s" "$message" | bin/agent-workspace-link chrome-extension://test/ | tail -c +5)
  local tries=0
  while [[ ${WAIT:-} == start ]] && ! grep -q '^start' "$log" 2>/dev/null && (( tries++ < 50 )); do sleep 0.02; done
  printf '%s ' "$answer"
  [[ -f $log ]] && tr '\n' '|' <"$log"
}
export AGENT_WORKSPACES_BROWSER_PID=50
chat='{"address":"0x9","class":"chrome-chat.example.org__-Default","title":"Chat","pid":50,"focusHistoryID":1,"workspace":{"name":"7"}}'
mail='{"address":"0x8","class":"chrome-mail.example.org__-Default","title":"Mail","pid":50,"focusHistoryID":0,"workspace":{"name":"3"}}'
far='{"address":"0x6","class":"Browser","pid":50,"focusHistoryID":2,"workspace":{"name":"6"}}'
near='{"address":"0x7","class":"Browser","pid":50,"focusHistoryID":5,"workspace":{"name":"7"}}'
message="{\"url\":\"$url\",\"title\":\"Chat\"}"
check "a web app's link, no browser window on its workspace: back to the web app, a new window" \
  "$(CLIENTS="[$far,$chat,$mail]" host "$message")" "{\"to\":\"new\"} dispatch hl.dsp.focus({ window = \"address:0x9\" })|"
check "a web app's link, a browser window on its workspace: that window" \
  "$(CLIENTS="[$far,$near,$chat,$mail]" host "$message")" "{\"to\":\"here\"} dispatch hl.dsp.focus({ window = \"address:0x7\" })|"
check "a web app's link, the browser window used last is on its workspace: the tab stays" \
  "$(CLIENTS="[$near,$chat,$mail]" host "$message")" "{\"to\":\"keep\"} dispatch hl.dsp.focus({ window = \"address:0x7\" })|"
check "a web app's link without a title: the web app used last, which is in view" \
  "$(CLIENTS="[$far,$near,$chat,$mail]" host "{\"url\":\"$url\"}")" "{\"to\":\"new\"} "
check "no web app window: the tab stays" \
  "$(CLIENTS="[$far]" host "$message")" "{\"to\":\"keep\"} "
check "not a link: the tab stays" \
  "$(CLIENTS="[$far,$chat]" host '{"url":"file:///etc/passwd","title":"Chat"}')" "{\"to\":\"keep\"} "
check "a web app is not taken for the browser's window" \
  "$(CLIENTS="[$chat,{\"address\":\"0x5\",\"class\":\"browser-site.example.org__-Default\",\"pid\":50,\"focusHistoryID\":3,\"workspace\":{\"name\":\"7\"}}]" host "$message")" "{\"to\":\"new\"} dispatch hl.dsp.focus({ window = \"address:0x9\" })|"

echo "$(( failed )) failed"
exit $(( failed > 0 ))
