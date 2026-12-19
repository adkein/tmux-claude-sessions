# tmux-claude-sessions

A tmux popup showing every running [Claude Code](https://claude.com/claude-code) session at a glance (project, branch, title, state), and a keypress to jump to the one you pick.

A companion to [tmux-claude-notify](https://github.com/adkein/tmux-claude-notify): notify tells you when one session needs you, and this shows all of them at once.

```
STATE      AGE  WINDOW  PROJECT     BRANCH         TITLE
waiting    2m   api     my-project  fix-login-bug  Fix login redirect loop  (input needed)
idle       9m   docs    handbook    update-readme  Update install section  (+1 suspended)
working    14s  web     frontend    main           Refactor nav component
suspended  1d   work:4  scratch     main           Old experiment
```

- **Sorted by urgency:** `waiting` (needs your answer or approval), then `idle` (finished responding), `working`, and `suspended`. Within each group, oldest first.
- **WINDOW** is the tmux window the session runs in. A window tmux named on its own is named after the `claude` binary (a version number), so those show `session:index` instead.
- **AGE** is the time since the session started.
- **working** includes a session whose shell command is still running, even if Claude itself is waiting. A row stuck on `working` may be holding a command that hung.
- **suspended** marks a session stopped with Ctrl-Z. Its process is still around. If you then resumed the same session (`claude --resume`), the suspended copy is folded into the live row as `(+1 suspended)`. Bring it back with `fg` in that pane, or end it with `kill <pid>`. `--json` lists those pids as `suspended_pids`.

## How it works

There are no hooks and nothing runs in the background. Each time you open it, it asks Claude Code for its running sessions with `claude agents --json`, which gives their status and title. Then it adds:

- the tmux pane, by walking up from each session's process to the pane's shell (`tmux list-panes`),
- the git branch of each session's folder,
- whether the process is suspended (`ps`).

All of that takes about a tenth of a second.

## Requirements

- macOS (Linux may well work, but it isn't tested)
- A recent Claude Code that has `claude agents --json`
- `jq`: `brew install jq`
- Optional:
  - `tmux`, for the window column and for jumping to a session
  - `fzf`, for a fuzzy-searchable picker: `brew install fzf`. Without it, the picker is a numbered list.

## Install

### With TPM

If you use the [tmux plugin manager](https://github.com/tmux-plugins/tpm), add this to `~/.tmux.conf`:

```
set -g @plugin 'adkein/tmux-claude-sessions'
```

Then press `prefix + I` to install it. That sets up the popup key. To also use `claude-sessions` from a shell, link it onto your PATH:

```sh
ln -s ~/.tmux/plugins/tmux-claude-sessions/claude-sessions ~/.local/bin/
```

Options go in `~/.tmux.conf` above the `run '~/.tmux/plugins/tpm/tpm'` line:

| Option | Default | |
|---|---|---|
| `@claude-sessions-key` | `S` | The key after your prefix |
| `@claude-sessions-width` | `90%` | Popup width |
| `@claude-sessions-height` | `50%` | Popup height |

```
set -g @claude-sessions-key 'g'
```

### Without TPM

```sh
git clone https://github.com/adkein/tmux-claude-sessions.git
cd tmux-claude-sessions
./install.sh
```

This copies `claude-sessions` to `~/.local/bin` and prints a line to add to `~/.tmux.conf`:

```
bind-key S display-popup -E -w 90% -h 50% "/Users/you/.local/bin/claude-sessions --popup"
```

Then reload tmux's config: `tmux source-file ~/.tmux.conf`. The installer doesn't edit your tmux config or your Claude Code settings.

To use another key, run `./install.sh --key g`. The installer checks your running tmux and warns you if the key is already bound. To install somewhere other than `~/.local/bin`, run `./install.sh --prefix /some/dir`.

### Choosing the key

The default is `prefix + S`. Keys are case-sensitive, so that's Shift+S. Lowercase `prefix + s` is tmux's own session list. Some keys tmux binds by default include `c`, `C`, `s`, `w`, `j`, and the arrow keys, so avoid those unless you mean to replace them.

## Use

Press `prefix + S`. In the picker:

| Key | Action |
|---|---|
| type | filter the list (with fzf) |
| Enter | jump to the session's tmux window and pane |
| ctrl-r | refresh |
| Esc | close |

From a shell:

```sh
claude-sessions               # print the table
claude-sessions --json        # the same data as JSON, for other tools
claude-sessions jump <id>     # focus a session's pane; <id> is a pid, a session id, or its prefix
claude-sessions --summary     # a short count, e.g. "⚠1 ✓2 …1"
```

Colors follow [`NO_COLOR`](https://no-color.org).

### Status line count

`--summary` prints the number of sessions that are waiting (⚠), idle (✓) and working (…), and prints nothing when there are none. To show it in tmux, add it to `status-right` in `~/.tmux.conf`, e.g.:

```
set -g status-right '#(~/.local/bin/claude-sessions --summary) %H:%M'
```

tmux runs it every `status-interval` seconds (15 by default) in the background, so it doesn't slow tmux down.

## Limitations

- `waiting` doesn't say which tool needs approval. Claude Code only reports "input needed". [tmux-claude-notify](https://github.com/adkein/tmux-claude-notify)'s notification names the tool.
- AGE is the time since the session started, not the time it has spent in its current state. Claude Code doesn't report the latter.
- Sessions outside tmux are listed, but there's no pane to jump to.
- Jumping a suspended session's row takes you to its pane, where you'll see whatever is running in the foreground. Use `fg` there to bring it back, or end it.
- With several tmux clients attached, a jump switches the one used most recently.

## Tests

For development you also need `git`, for the test repos, and [shellcheck](https://www.shellcheck.net), for linting: `brew install shellcheck`.

```sh
./test/run.sh                                        # tests
shellcheck claude-sessions claude-sessions.tmux install.sh test/run.sh    # lint
```

The tests run the script against stand-in `claude`, `ps` and `tmux` commands and real temporary git repos. Neither Claude Code nor tmux has to be running.

## Uninstall

With TPM, remove the `@plugin` line from `~/.tmux.conf` and press `prefix + alt-u`.

Without TPM, run `./install.sh --uninstall`, then remove the `claude-sessions` lines from `~/.tmux.conf`.

## License

[MIT](LICENSE)
