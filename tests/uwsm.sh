#!/bin/bash
# Tests of bin/uwsm-app against stand-ins for uwsm-app, uwsm and hyprctl.
# Usage: bash tests/run.sh
dir=${TEST_DIR:?}
failed=0
check() {
  if [[ $2 == $3 ]]; then echo "ok   $1"; else echo "FAIL $1"; echo "  got:    $2"; echo "  wanted: $3"; failed=$(( failed + 1 )); fi
}
mkdir -p "$dir/uwsm" "$dir/shim"
for name in uwsm-app uwsm; do
  printf '#!/bin/bash\necho "%s $*"\n' "$name" >"$dir/uwsm/$name"
  ln -sfn "$PWD/bin/uwsm-app" "$dir/shim/$name"
done
# The stand-in hyprctl answers what $ANSWER holds and records the question.
cat >"$dir/hyprctl" <<'REAL'
#!/bin/bash
printf '%s\n' "$*" >"$TEST_DIR/asked"
echo "${ANSWER:-nil}"
REAL
chmod +x "$dir"/uwsm/* "$dir/hyprctl"
export AGENT_WORKSPACES_UWSM_DIR=$dir/uwsm AGENT_WORKSPACES_HYPRCTL=$dir/hyprctl TEST_DIR=$dir

read -r line </proc/self/cgroup
if [[ ! ${line#0::} =~ /app-[A-Za-z0-9@_.:\\-]+\.scope$ ]]; then
  check "outside an app scope a start is passed on as it is" "$(ANSWER=4 "$dir/shim/uwsm-app" -- viewer)" "uwsm-app -- viewer"
  echo "$(( failed )) failed"
  exit $(( failed > 0 ))
fi

check "an agent's app gets a named scope" "$(ANSWER=4 "$dir/shim/uwsm-app" -- viewer a b)" "uwsm-app -u app-Hyprland-agent-????????.scope -- viewer a b"
check "the script is asked with that name" "$(cat "$dir/asked")" "repl return *agent_workspaces.adopt(\"app-Hyprland-agent-????????.scope\", \"/*.scope\", \"viewer\")"
check "options before the command are kept" "$(ANSWER=4 "$dir/shim/uwsm-app" -p A=b -T -- viewer)" "uwsm-app -u app-Hyprland-agent-????????.scope -p A=b -T -- viewer"
check "uwsm app is handled the same way" "$(ANSWER=4 "$dir/shim/uwsm" app viewer.desktop)" "uwsm app -u app-Hyprland-agent-????????.scope viewer.desktop"
check "a terminal without an agent starts apps as before" "$(ANSWER=nil "$dir/shim/uwsm-app" -- viewer)" "uwsm-app -- viewer"
check "no answer from Hyprland starts apps as before" "$(ANSWER= "$dir/shim/uwsm-app" -- viewer)" "uwsm-app -- viewer"
rm -f "$dir/asked"
check "a unit name of its own is kept" "$(ANSWER=4 "$dir/shim/uwsm-app" -u mine.scope -- viewer)" "uwsm-app -u mine.scope -- viewer"
check "a service is left alone" "$(ANSWER=4 "$dir/shim/uwsm-app" -t service -- viewer)" "uwsm-app -t service -- viewer"
check "the daemon's own words are passed on" "$(ANSWER=4 "$dir/shim/uwsm-app" ping)" "uwsm-app ping"
check "other uwsm commands are passed on" "$(ANSWER=4 "$dir/shim/uwsm" check may-start)" "uwsm check may-start"
check "none of those asked Hyprland" "$([[ -e $dir/asked ]] && echo asked || echo quiet)" "quiet"

echo "$(( failed )) failed"
exit $(( failed > 0 ))
