#!/usr/bin/env bats
# Tests for script/setup-git-configs.sh. Run with: bats test

load helpers

setup() {
  setup_env
}

# --- help -----------------------------------------------------------------

@test "help prints usage" {
  run_script help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "a run without arguments prints usage" {
  run_script
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "-h and --help print usage" {
  run_script -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
  run_script --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "an unknown command exits non-zero and names it" {
  run_script frobnicate
  [ "$status" -ne 0 ]
  [[ "$output" == *"frobnicate"* ]]
}

@test "git missing from PATH gives a clear error" {
  empty_bin="$BATS_TEST_TMPDIR/empty-bin"
  mkdir -p "$empty_bin"
  PATH="$empty_bin" run "$SCRIPT_BASH" "$SCRIPT" list </dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"git was not found on PATH"* ]]
}

@test "the script installs nothing and never uses sudo" {
  run grep -nE 'sudo|apt-get|yum|brew' "$SCRIPT"
  [ "$status" -eq 1 ]
}
