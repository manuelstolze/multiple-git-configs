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

# --- folder rules (R1, R2, R9) --------------------------------------------

@test "a folder rule sets the profile email below the folder only" {
  set_default_identity
  make_repo "$HOME/src/acme/project"
  make_repo "$HOME/src/other/project"
  make_repo "$HOME/src/acme-like/project"
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ "$(email_in "$HOME/src/acme/project")" = "jane@acme.example" ]
  [ "$(git -C "$HOME/src/acme/project" config user.name)" = "Jane Doe" ]
  [ "$(email_in "$HOME/src/other/project")" = "$DEFAULT_EMAIL" ]
  [ "$(email_in "$HOME/src/acme-like/project")" = "$DEFAULT_EMAIL" ]
}

@test "a folder rule given with ~/ matches below HOME" {
  set_default_identity
  make_repo "$HOME/src/oss/tool"
  run_script add oss --name "Jane Doe" --email jane@oss.example --dir "~/src/oss"
  [ "$status" -eq 0 ]
  [ "$(email_in "$HOME/src/oss/tool")" = "jane@oss.example" ]
}

@test "the profile file holds only user.name and user.email" {
  set_default_identity
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  run git config --file "$PROFILES_DIR/acme.gitconfig" --list
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "user.name=Jane Doe" ]
  [ "${lines[1]}" = "user.email=jane@acme.example" ]
}

@test "add changes the global config only by adding includeIf paths" {
  set_default_identity
  git config --global core.hooksPath "$HOME/.githooks"
  before="$(global_entries)"
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --dir "~/clients/acme"
  [ "$status" -eq 0 ]
  added="$(LC_ALL=C comm -13 <(printf '%s\n' "$before") <(global_entries))"
  removed="$(LC_ALL=C comm -23 <(printf '%s\n' "$before") <(global_entries))"
  [ -z "$removed" ]
  [ "$(printf '%s\n' "$added" | wc -l | tr -d ' ')" -eq 2 ]
  run grep -cvE '^includeif\..*\.path=' <<<"$added"
  [ "$output" = "0" ]
}

@test "an unrelated global setting stays byte-identical after add" {
  set_default_identity
  printf '[core]\n\thooksPath = ~/.githooks\n' >>"$GLOBAL_CONFIG"
  hooks_before="$(grep -n 'hooksPath' "$GLOBAL_CONFIG")"
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ "$(grep -n 'hooksPath' "$GLOBAL_CONFIG")" = "$hooks_before" ]
  [ "$(git config --global core.hooksPath)" = "~/.githooks" ]
}

@test "the profile file honors XDG_CONFIG_HOME" {
  set_default_identity
  export XDG_CONFIG_HOME="$HOME/xdg"
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ -f "$HOME/xdg/git/profiles/acme.gitconfig" ]
  [ ! -e "$HOME/.config/git/profiles/acme.gitconfig" ]
}

@test "without XDG_CONFIG_HOME the profile file goes to ~/.config" {
  set_default_identity
  unset XDG_CONFIG_HOME
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ -f "$HOME/.config/git/profiles/acme.gitconfig" ]
}

# --- remote rules and precedence (R1, R8) ---------------------------------

@test "a remote rule sets the profile email for a matching origin anywhere" {
  set_default_identity
  make_repo "$HOME/elsewhere/lib"
  git -C "$HOME/elsewhere/lib" remote add origin git@github.com:acme/lib.git
  make_repo "$HOME/elsewhere/other"
  git -C "$HOME/elsewhere/other" remote add origin git@github.com:someone/other.git
  run_script add acme --name "Jane Doe" --email jane@acme.example --remote 'git@github.com:acme/**'
  [ "$status" -eq 0 ]
  run git config --global --get-all 'includeIf.hasconfig:remote.*.url:git@github.com:acme/**.path'
  [ "$output" = "$PROFILES_DIR/acme.gitconfig" ]
  [ "$(email_in "$HOME/elsewhere/lib")" = "jane@acme.example" ]
  [ "$(email_in "$HOME/elsewhere/other")" = "$DEFAULT_EMAIL" ]
}

@test "when several rules match, the include added later wins" {
  set_default_identity
  make_repo "$HOME/src/acme/fork"
  git -C "$HOME/src/acme/fork" remote add origin git@github.com:oss/fork.git
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  run_script add oss --name "Jane Doe" --email jane@oss.example --remote 'git@github.com:oss/**'
  [ "$status" -eq 0 ]
  [ "$(email_in "$HOME/src/acme/fork")" = "jane@oss.example" ]
}

@test "the earlier include loses also when the folder rule comes last" {
  set_default_identity
  make_repo "$HOME/src/acme/fork"
  git -C "$HOME/src/acme/fork" remote add origin git@github.com:oss/fork.git
  run_script add oss --name "Jane Doe" --email jane@oss.example --remote 'git@github.com:oss/**'
  [ "$status" -eq 0 ]
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ "$(email_in "$HOME/src/acme/fork")" = "jane@acme.example" ]
}

@test "remote rules on Git 2.35 fail naming 2.36 and write nothing" {
  set_default_identity
  before="$(snapshot_home)"
  run_script_old_git add acme --name "Jane Doe" --email jane@acme.example --remote 'git@github.com:acme/**'
  [ "$status" -ne 0 ]
  [[ "$output" == *"2.36"* ]]
  [ "$(snapshot_home)" = "$before" ]
}

@test "folder rules are still accepted on Git 2.35" {
  set_default_identity
  run_script_old_git add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
}

# --- backups and idempotency (R3, R4) -------------------------------------

@test "the first add against an existing global config writes one backup" {
  set_default_identity
  original="$(cksum <"$GLOBAL_CONFIG")"
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --remote 'git@github.com:acme/**'
  [ "$status" -eq 0 ]
  [ "$(count_backups)" -eq 1 ]
  backup="$(find "$HOME" -maxdepth 1 -name '.gitconfig.bak.*')"
  [[ "$output" == *"Backup: $backup"* ]]
  [ "$(cksum <"$backup")" = "$original" ]
}

@test "add without an existing global config writes no backup" {
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  [ "$(count_backups)" -eq 0 ]
  [ -f "$GLOBAL_CONFIG" ]
}

@test "a second identical add changes nothing" {
  set_default_identity
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --remote 'git@github.com:acme/**'
  [ "$status" -eq 0 ]
  global_sum="$(cksum <"$GLOBAL_CONFIG")"
  profile_sum="$(cksum <"$PROFILES_DIR/acme.gitconfig")"
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --remote 'git@github.com:acme/**'
  [ "$status" -eq 0 ]
  [ "$(cksum <"$GLOBAL_CONFIG")" = "$global_sum" ]
  [ "$(cksum <"$PROFILES_DIR/acme.gitconfig")" = "$profile_sum" ]
  [ "$(count_backups)" -eq 1 ]
  run git config --global --get-all "includeIf.gitdir:$HOME/src/acme/.path"
  [ "${#lines[@]}" -eq 1 ]
  run git config --global --get-all 'includeIf.hasconfig:remote.*.url:git@github.com:acme/**.path'
  [ "${#lines[@]}" -eq 1 ]
}

# --- dry run (R6) ---------------------------------------------------------

@test "add --dry-run prints the plan and leaves HOME unchanged" {
  set_default_identity
  before="$(snapshot_home)"
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --remote 'git@github.com:acme/**' --dry-run
  [ "$status" -eq 0 ]
  [ "$(snapshot_home)" = "$before" ]
  [ "$(count_backups)" -eq 0 ]
  [ ! -e "$PROFILES_DIR/acme.gitconfig" ]
  [[ "$output" == *"Would back up"* ]]
  [[ "$output" == *"Would add rule: gitdir:$HOME/src/acme/"* ]]
  [[ "$output" == *"Would add rule: hasconfig:remote.*.url:git@github.com:acme/**"* ]]
  [[ "$output" == *"user.email"*"jane@acme.example"* ]]
  [[ "$output" == *"nothing was written"* ]]
  run git config --global --get-regexp '^includeif\.'
  [ "$status" -ne 0 ]
}

# --- list and remove (R5, R2) ---------------------------------------------

add_two_profiles() {
  run_script add acme --name "Jane Doe" --email jane@acme.example \
    --dir "$HOME/src/acme" --remote 'git@github.com:acme/**'
  [ "$status" -eq 0 ]
  run_script add oss --name "Jane Doe" --email jane@oss.example --dir "~/src/oss"
  [ "$status" -eq 0 ]
}

@test "list shows every profile with name, email, and rules" {
  set_default_identity
  add_two_profiles
  run_script list
  [ "$status" -eq 0 ]
  [[ "$output" == *"acme"*"name:  Jane Doe"*"email: jane@acme.example"* ]]
  [[ "$output" == *"rule:  folder $HOME/src/acme/"* ]]
  [[ "$output" == *"rule:  remote git@github.com:acme/**"* ]]
  [[ "$output" == *"oss"*"email: jane@oss.example"*"rule:  folder ~/src/oss/"* ]]
}

@test "list without profiles says so" {
  run_script list
  [ "$status" -eq 0 ]
  [[ "$output" == *"No profiles"* ]]
}

@test "remove deletes only that profile's includes and file" {
  set_default_identity
  printf '[core]\n\thooksPath = ~/.githooks\n' >>"$GLOBAL_CONFIG"
  hooks_before="$(grep 'hooksPath' "$GLOBAL_CONFIG")"
  add_two_profiles
  make_repo "$HOME/src/acme/project"
  make_repo "$HOME/src/oss/tool"
  rm -f "$HOME"/.gitconfig.bak.*

  run_script remove acme
  [ "$status" -eq 0 ]
  [ "$(count_backups)" -eq 1 ]
  [ ! -e "$PROFILES_DIR/acme.gitconfig" ]
  run git config --global --get-regexp '^includeif\.'
  [[ "$output" != *"acme.gitconfig"* ]]
  [[ "$output" == *"oss.gitconfig"* ]]
  run grep -c 'includeIf' "$GLOBAL_CONFIG"
  [ "$output" = "1" ]
  [ "$(grep 'hooksPath' "$GLOBAL_CONFIG")" = "$hooks_before" ]
  [ "$(git config --global user.email)" = "$DEFAULT_EMAIL" ]
  [ "$(email_in "$HOME/src/acme/project")" = "$DEFAULT_EMAIL" ]
  [ "$(email_in "$HOME/src/oss/tool")" = "jane@oss.example" ]
  [ -f "$PROFILES_DIR/oss.gitconfig" ]

  run_script list
  [[ "$output" != *"acme"* ]]
  [[ "$output" == *"oss"* ]]
}

@test "remove keeps other keys that share the include section" {
  set_default_identity
  run_script add acme --name "Jane Doe" --email jane@acme.example --dir "$HOME/src/acme"
  [ "$status" -eq 0 ]
  git config --global --add "includeIf.gitdir:$HOME/src/acme/.path" "$HOME/extra.gitconfig"
  run_script remove acme
  [ "$status" -eq 0 ]
  run git config --global --get-all "includeIf.gitdir:$HOME/src/acme/.path"
  [ "$output" = "$HOME/extra.gitconfig" ]
}

@test "remove of an unknown profile fails" {
  set_default_identity
  run_script remove nobody
  [ "$status" -ne 0 ]
  [[ "$output" == *"nobody"* ]]
}

@test "remove --dry-run prints the plan and leaves HOME unchanged" {
  set_default_identity
  add_two_profiles
  before="$(snapshot_home)"
  run_script remove acme --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would remove rule"* ]]
  [ "$(snapshot_home)" = "$before" ]
}
