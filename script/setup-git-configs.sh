#!/usr/bin/env bash
# setup-git-configs.sh - manage profile-based Git identities.
#
# Each profile is a small Git config file holding user.name and user.email.
# The global Git config includes it with includeIf rules that match a folder
# (gitdir:) or a remote URL (hasconfig:remote.*.url:). All changes go through
# `git config`; the script never overwrites the global config, never installs
# software, and never sets anything but the identity and the include paths.
#
# Runs under bash 3.2 (macOS default) and bash 5.

set -euo pipefail

PROG="${0##*/}"
MIN_REMOTE_GIT_MAJOR=2
MIN_REMOTE_GIT_MINOR=36
DRY_RUN=0

usage() {
  cat <<EOF
Usage:
  $PROG add <profile> [--name <name>] [--email <email>]
                      [--dir <folder>]... [--remote <pattern>]... [--dry-run]
  $PROG list
  $PROG remove <profile> [--dry-run]
  $PROG help | -h | --help

Commands:
  add       Create or update a profile and include it for each rule.
  list      Show every managed profile with its identity and rules.
  remove    Delete a profile's include rules and its profile file.
  help      Show this help.

Options:
  --name <name>       user.name for the profile.
  --email <email>     user.email for the profile (must contain @).
  --dir <folder>      Use the profile in every repository below <folder>.
                      Absolute or starting with ~/; a trailing / is added.
                      Repeatable.
  --remote <pattern>  Use the profile in every repository with a remote URL
                      matching <pattern>, e.g. 'git@github.com:acme/**'.
                      Needs Git ${MIN_REMOTE_GIT_MAJOR}.${MIN_REMOTE_GIT_MINOR} or newer. Repeatable.
  --dry-run           Print the planned changes and write nothing.
  -h, --help          Show this help.

Profiles are stored in \${XDG_CONFIG_HOME:-~/.config}/git/profiles/<profile>.gitconfig.
Missing values are prompted for when stdin is a terminal; otherwise they
are an error.
EOF
}

die() {
  printf '%s: error: %s\n' "$PROG" "$*" >&2
  exit 1
}

usage_error() {
  printf '%s: error: %s\n' "$PROG" "$*" >&2
  printf "Run '%s help' for usage.\n" "$PROG" >&2
  exit 1
}

# Fail unless git is on PATH.
require_git() {
  command -v git >/dev/null 2>&1 ||
    die "git was not found on PATH. Install Git first; this script does not install software."
}

# Run a command that changes files, or only print it under --dry-run.
run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'would run:'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

cmd_add() {
  die "add is not implemented yet"
}

cmd_list() {
  die "list is not implemented yet"
}

cmd_remove() {
  die "remove is not implemented yet"
}

main() {
  if [ "$#" -eq 0 ]; then
    usage
    return 0
  fi

  local command="$1"
  shift
  case "$command" in
    help | -h | --help)
      usage
      ;;
    add)
      require_git
      cmd_add "$@"
      ;;
    list)
      require_git
      cmd_list "$@"
      ;;
    remove)
      require_git
      cmd_remove "$@"
      ;;
    *)
      usage_error "unknown command: $command"
      ;;
  esac
}

main "$@"
