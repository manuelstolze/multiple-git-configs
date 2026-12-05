# Multiple Git configs

Use a different Git identity (`user.name` and `user.email`) per client,
employer, or community on one machine, chosen automatically by the folder a
repository lives in or by its remote URL.

## The problem

Git has one global identity. If you commit to repositories for several
organizations from the same machine, commits easily go out under the wrong
name or email. Setting `user.email` in every clone by hand is easy to forget.

Git solves this with conditional includes (`includeIf`): the global config
includes a small extra config file only for repositories that match a rule.
This repository explains that setup and ships a script,
`script/setup-git-configs.sh`, that manages it for you safely:

- It changes the global config only through `git config` and only adds or
  removes its own `includeIf` entries. Every other setting stays as it is.
- It writes a timestamped backup of the global config before its first change.
- It is idempotent: running the same `add` twice changes nothing.
- It never installs software, never uses `sudo`, and never sets anything
  except `user.name`, `user.email`, and the include paths. In particular it
  does not set `http.sslVerify`, credentials, or SSH keys.

## Requirements

- Git on your `PATH`. Folder rules need any current Git; remote rules
  (`--remote`) need Git 2.36 or newer.
- bash 3.2 or newer (the macOS default is fine).
- Linux or macOS.

## Quick start

```bash
git clone https://github.com/manuelstolze/multiple-git-configs.git
cd multiple-git-configs

# 1. Set your default identity once (used where no profile matches).
git config --global user.name "Jane Doe"
git config --global user.email "jane@example.com"

# 2. Add a profile per organization.
./script/setup-git-configs.sh add acme \
  --name "Jane Doe" --email "jane@acme.example" \
  --dir ~/src/acme --remote 'git@github.com:acme/**'

./script/setup-git-configs.sh add oss \
  --name "Jane Doe" --email "jane@oss.example" \
  --dir ~/src/oss

# 3. Check the result.
./script/setup-git-configs.sh list
```

Quote `~/...` folders (`--dir '~/src/acme'`) if you want the global config to
keep the `~` form; unquoted, your shell expands it to an absolute path. Both
match the same repositories.

## Commands and flags

```text
setup-git-configs.sh add <profile> [--name <name>] [--email <email>]
                    [--dir <folder>]... [--remote <pattern>]... [--dry-run]
setup-git-configs.sh list
setup-git-configs.sh remove <profile> [--dry-run]
setup-git-configs.sh help | -h | --help
```

Running the script without arguments prints the help.

### `add <profile>`

Creates or updates a profile and includes it for each rule. The profile file
is `${XDG_CONFIG_HOME:-~/.config}/git/profiles/<profile>.gitconfig` and holds
only `user.name` and `user.email`. The global config gets one
`includeIf "<rule>".path` entry per rule, pointing to that file.

| Flag | Meaning |
| --- | --- |
| `--name <name>` | `user.name` for the profile. |
| `--email <email>` | `user.email` for the profile; must contain `@`. |
| `--dir <folder>` | Use the profile in every repository below `<folder>` (`includeIf "gitdir:<folder>/"`). The folder must be absolute or start with `~/`; a trailing `/` is added so that all repositories below it match. Repeatable. |
| `--remote <pattern>` | Use the profile in every repository that has a remote URL matching `<pattern>`, for example `git@github.com:acme/**` or `https://github.com/acme/**` (`includeIf "hasconfig:remote.*.url:<pattern>"`). Needs Git 2.36 or newer. Repeatable. |
| `--dry-run` | Print the planned changes and write nothing. |
| `-h`, `--help` | Show the help. |

A profile needs at least one `--dir` or `--remote` rule. Profile names are
lowercase kebab-case, such as `acme` or `my-org`.

When stdin is a terminal, `add` prompts for any missing value. Without a
terminal (in scripts or CI), a missing value is an error and nothing is
written. All input is checked before the first write.

### `list`

Shows every managed profile with its name, email, and rules:

```text
acme
  name:  Jane Doe
  email: jane@acme.example
  rule:  folder ~/src/acme/
  rule:  remote git@github.com:acme/**
```

### `remove <profile>`

Deletes the profile's `includeIf` entries from the global config (and the
section, if it is then empty) and deletes the profile file. Nothing else is
touched. `--dry-run` prints the planned changes and writes nothing.

### `help`

`help`, `-h`, and `--help` print the usage.

## Manual setup without the script

1. Create one file per profile, for example
   `~/.config/git/profiles/acme.gitconfig`:

   ```ini
   [user]
   	name = Jane Doe
   	email = jane@acme.example
   ```

2. Include it from your global config (`~/.gitconfig`):

   ```ini
   [user]
   	name = Jane Doe
   	email = jane@example.com

   [includeIf "gitdir:~/src/acme/"]
   	path = ~/.config/git/profiles/acme.gitconfig
   [includeIf "hasconfig:remote.*.url:git@github.com:acme/**"]
   	path = ~/.config/git/profiles/acme.gitconfig
   [includeIf "gitdir:~/src/oss/"]
   	path = ~/.config/git/profiles/oss.gitconfig
   ```

   Or with commands:

   ```bash
   git config --global --add 'includeIf.gitdir:~/src/acme/.path' ~/.config/git/profiles/acme.gitconfig
   ```

Keep the trailing `/` on `gitdir:` folders: `gitdir:~/src/acme/` matches every
repository below `~/src/acme`, while without it Git matches only that exact
folder.

The [`examples/`](examples/) folder stands for a home folder with such a
global config and the `acme` and `oss` profile files.

## Include precedence

Git reads the global config from top to bottom. An included file is read at
the place of its `includeIf` entry, and a later value overrides an earlier
one. So:

- A profile overrides the default identity set above it.
- When several rules match one repository (for example a folder rule and a
  remote rule), the include listed **later** in the global config wins.
  `add` appends new rules at the end, so the most recently added rule wins.
- A `user.email` set in the repository itself (`git config user.email ...`
  without `--global`) overrides every profile.

To change the order, edit the order of the `includeIf` sections in your
global config, or `remove` and `add` a profile again.

## Verify

Inside a repository, ask Git which identity it uses and where it comes from:

```bash
git config --show-origin user.email
git config --show-origin user.name
```

The output names the profile file when a profile applies, for example
`file:/home/jane/.config/git/profiles/acme.gitconfig  jane@acme.example`.
Remote rules apply once the repository has a matching remote; check with
`git remote -v`.

## Uninstall

1. Remove each profile:

   ```bash
   ./script/setup-git-configs.sh list
   ./script/setup-git-configs.sh remove acme
   ./script/setup-git-configs.sh remove oss
   ```

2. Optionally delete the backups next to your global config
   (`~/.gitconfig.bak.*`) and the empty folder `~/.config/git/profiles`.

The script keeps no other state.

## Troubleshooting

- **The profile is not used in a repository.** Run
  `git config --show-origin user.email` inside it. Check that the folder rule
  ends with `/`, that the repository really lies below that folder (symbolic
  links count by their resolved path), and that no repository-level
  `user.email` overrides the profile.
- **A remote rule does nothing.** Remote rules need Git 2.36 or newer
  (`git --version`), and the pattern must match the remote URL exactly as
  `git remote -v` shows it; `**` matches across `/`.
- **The wrong profile wins.** See [Include precedence](#include-precedence):
  the include listed later wins.
- **No default identity is set.** Set it once with
  `git config --global user.name "Jane Doe"` and
  `git config --global user.email "jane@example.com"`. The script never
  changes the global identity. For GitHub you may use your noreply address,
  which follows the pattern `<id>+<user>@users.noreply.github.com`.
- **Entries from the old version of this script.** Earlier versions of
  `setup-git-configs.sh` replaced `~/.gitconfig` and wrote two fixed profile
  files next to it. The new script does not touch those entries. To clean
  them up by hand, list the includes and remove the old ones:

  ```bash
  git config --global --get-regexp '^includeif\.'
  git config --global --remove-section 'includeIf.gitdir:<old folder>/'
  ```

  Then delete the old `~/.gitconfig-*` files they pointed to. One of them
  turned off TLS certificate checks; deleting it restores the default.
- **I want to see what would change.** Add `--dry-run` to `add` or `remove`.
- **Something went wrong.** Restore the backup the script printed, for
  example `cp ~/.gitconfig.bak.20260101-120000 ~/.gitconfig`.

## Development

- Lint: `shellcheck script/setup-git-configs.sh test/stub/git`
- Test: `bats test` (needs [bats-core](https://github.com/bats-core/bats-core))

The tests run the script against a temporary `HOME` and never touch your own
Git config. See [`AGENTS.md`](AGENTS.md) for the layout and rules.

## License

[MIT](LICENSE)
