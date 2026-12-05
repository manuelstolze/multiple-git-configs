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
