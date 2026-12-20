#!/bin/bash
# Tests of bin/hyprctl against a stand-in for the real hyprctl.
# Usage: bash tests/run.sh
dir=${TEST_DIR:?}
failed=0
check() {
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1"; echo "  got:    $2"; echo "  wanted: $3"; failed=$(( failed + 1 )); fi
}
cat >"$dir/real" <<'REAL'
#!/bin/bash
printf '%s\n' "$@"
REAL
chmod +x "$dir/real"
export AGENT_WORKSPACES_HYPRCTL=$dir/real

check "a query is passed on as it is" "$(bin/hyprctl clients -j)" $'clients\n-j'
check "another dispatch is passed on as it is" "$(bin/hyprctl dispatch 'hl.dsp.focus({ workspace = "4" })')" $'dispatch\nhl.dsp.focus({ workspace = "4" })'

read -r line </proc/self/cgroup
scope=${line#0::}
out=$(bin/hyprctl dispatch 'hl.dsp.exec_cmd("viewer", { float = true })')
if [[ $scope =~ /app-[A-Za-z0-9@_.:\\-]+\.scope$ ]]; then
  check "a started command names the caller's scope" "$out" "dispatch
(function() __agent_workspaces_caller = \"${scope//\\/\\\\}\"; local ok, result = pcall(function() return hl.dsp.exec_cmd(\"viewer\", { float = true }) end); __agent_workspaces_caller = nil; if not ok then error(result, 0) end; return result end)()"
else
  check "outside an app scope a started command is passed on as it is" "$out" $'dispatch\nhl.dsp.exec_cmd("viewer", { float = true })'
fi

echo "$(( failed )) failed"
exit $(( failed > 0 ))
