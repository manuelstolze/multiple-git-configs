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

# --- validation and non-interactive input (R6, R7) ------------------------

@test "add with all values succeeds when stdin is not a terminal" {
  set_default_identity
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ -f "$PROFILES_DIR/acme.gitconfig" ]
}

@test "add with a missing email and no terminal fails and writes nothing" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add acme --name "Jane Doe" --dir "$HOME/src/acme"
  [ "$status" -ne 0 ]
  [[ "$output" == *"--email"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "add without any rule fails and writes nothing" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add acme --name "Jane Doe" --email jane@acme.example
  [ "$status" -ne 0 ]
  [[ "$output" == *"--dir/--remote"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "an invalid profile name fails, names the value, and writes nothing" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add Acme_Corp --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Acme_Corp"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "an email without @ fails, names the value, and writes nothing" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add acme --name "Jane Doe" --email jane.acme.example --dir "$HOME/src/acme"
  [ "$status" -ne 0 ]
  [[ "$output" == *"jane.acme.example"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "a relative folder fails, names the value, and writes nothing" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir src/acme
  [ "$status" -ne 0 ]
  [[ "$output" == *"src/acme"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "a later invalid value still prevents every write" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --dir relative/folder
  [ "$status" -ne 0 ]
  [[ "$output" == *"relative/folder"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "a folder without a trailing slash is stored with one" {
  set_default_identity
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "~/src/acme"
  [ "$status" -eq 0 ]
  run git config --global --get-all 'includeIf.gitdir:~/src/acme/.path'
  [ "$status" -eq 0 ]
  [ "$output" = "$PROFILES_DIR/acme.gitconfig" ]
  run git config --global --get-all 'includeIf.gitdir:~/src/acme.path'
  [ "$status" -ne 0 ]
}
