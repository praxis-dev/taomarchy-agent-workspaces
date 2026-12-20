#!/bin/bash
# Runs the tests: bash tests/run.sh
cd "$(dirname "$0")/.." || exit 1
dir=$(mktemp -d) || exit 1
trap 'rm -rf "$dir"' EXIT
TEST_DIR="$dir" lua tests/run.lua && TEST_DIR="$dir" bash tests/hyprctl.sh && TEST_DIR="$dir" bash tests/uwsm.sh && TEST_DIR="$dir" bash tests/link.sh && bash tests/sandbox.sh
