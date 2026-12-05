# shellcheck shell=bash
# Shared helpers for the bats suite. Every test runs the script against a
# temporary HOME, with the system Git config disabled, so the developer's
# own configuration is never read or changed.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/script/setup-git-configs.sh"
STUB_DIR="$REPO_ROOT/test/stub"

# Bash used to run the script. CI on macOS sets it to /bin/bash (3.2).
SCRIPT_BASH="$(command -v "${SCRIPT_BASH:-bash}")"

DEFAULT_NAME="Default User"
DEFAULT_EMAIL="default@example.com"

setup_env() {
  TEST_HOME="$(mktemp -d "${BATS_TEST_TMPDIR:-${TMPDIR:-/tmp}}/home.XXXXXX")"
  # Resolve symlinks (macOS /var -> /private/var) so gitdir: rules match.
  TEST_HOME="$(cd "$TEST_HOME" && pwd -P)"
  export HOME="$TEST_HOME"
  export XDG_CONFIG_HOME="$HOME/.config"
  export GIT_CONFIG_NOSYSTEM=1
  unset GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG GIT_DIR GIT_WORK_TREE
  unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  unset EMAIL
  REAL_GIT="$(command -v git)"
  export REAL_GIT
  PROFILES_DIR="$XDG_CONFIG_HOME/git/profiles"
  GLOBAL_CONFIG="$HOME/.gitconfig"
}

# Write the default identity to the global config (creates ~/.gitconfig).
set_default_identity() {
  git config --global user.name "$DEFAULT_NAME"
  git config --global user.email "$DEFAULT_EMAIL"
}

# Run the script with stdin not a terminal.
run_script() {
  run "$SCRIPT_BASH" "$SCRIPT" "$@" </dev/null
}

# Run the script with the stub git (reports version 2.35) first on PATH.
run_script_old_git() {
  PATH="$STUB_DIR:$PATH" run "$SCRIPT_BASH" "$SCRIPT" "$@" </dev/null
}

# Print every path and the checksum of every file below HOME.
snapshot_home() {
  (
    cd "$HOME" || exit 1
    find . -print | LC_ALL=C sort
    find . -type f -exec cksum {} + | LC_ALL=C sort
  )
}

# Create an empty Git repository at the given path.
make_repo() {
  mkdir -p "$1"
  git init -q "$1"
}

# Print the effective user.email inside a repository.
email_in() {
  git -C "$1" config user.email
}

# Count backup files next to the global config.
count_backups() {
  find "$HOME" -maxdepth 1 -name '.gitconfig.bak.*' | wc -l | tr -d ' '
}

# Print the global config keys and values, one per line, sorted.
global_entries() {
  git config --global --list 2>/dev/null | LC_ALL=C sort
}
