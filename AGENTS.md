# Agent guide

Guidance for coding agents and contributors in this repository.

## Layout

- `script/setup-git-configs.sh` - the setup command (`add`, `list`,
  `remove`, `help`). Plain bash; must run under bash 3.2 and bash 5.
- `test/setup-git-configs.bats` - bats tests for the command.
- `test/helpers.bash` - test helpers: temporary `HOME`, `XDG_CONFIG_HOME`
  inside it, `GIT_CONFIG_NOSYSTEM=1`, snapshots, repository setup.
- `test/stub/git` - stub `git` that reports version 2.35 and passes every
  other call to the real Git (`REAL_GIT`); used for the version check.
- `examples/` - an example home folder: a global config and the `acme` and
  `oss` profile files under `.config/git/profiles/`.
- `.github/workflows/ci.yml` - ShellCheck and bats on Ubuntu and macOS.
- `README.md` - user documentation.

## Commands

- Lint: `shellcheck script/setup-git-configs.sh test/stub/git`
- Test: `bats test`
- Test with the macOS default bash: `SCRIPT_BASH=/bin/bash bats test`

Both must pass before a commit. Tests never touch the real Git config; keep
it that way by using the helpers in `test/helpers.bash`.

## Safety rules

The script must:

1. **Never overwrite the global Git config.** Change it only through
   `git config --global`, add or remove only the script's own `includeIf`
   entries, and back it up once per run before the first change.
2. **Never install software or use `sudo`.** Git is a precondition; if it
   is missing or too old, fail with a clear message.
3. **Never set settings other than identity and include paths.** Profile
   files hold only `user.name` and `user.email`; the global config gains
   only `includeIf.<rule>.path` entries. No TLS, credential, or SSH
   settings, and never the global `user.name`/`user.email`.

Also: validate all input before the first write, keep `add` idempotent, and
route every write through `run` so `--dry-run` stays correct.

## Decisions

- **D1 - All config is written with `git config`.** Use
  `git config --global` and `git config --file <profile file>`, never
  heredocs, `sed`, or other text editing of config files. Git handles
  quoting and the global file location and keeps unrelated settings.
- **D2 - Profile files live in `${XDG_CONFIG_HOME:-~/.config}/git/profiles/<profile>.gitconfig`.**
  The global config references them by absolute path. That path is how
  `list` and `remove` recognize managed `includeIf` entries.

## Style

- `set -euo pipefail`; quote every expansion.
- bash 3.2: no associative arrays, `mapfile`, `${var,,}`, or `"${arr[@]}"`
  on possibly empty arrays.
- Errors go to stderr and exit with status 1.
- Documentation uses placeholder identities (`Jane Doe`,
  `jane@example.com`) and the neutral profiles `acme` and `oss`.
