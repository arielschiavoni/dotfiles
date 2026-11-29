# Rex

`config/rex/.config/rex/init.lua` is the Rex server config: keybindings
(`rex.bind`), key modes, custom actions (`rex.action`) and settings
(`rex.set`). It is stowed to `~/.config/rex/init.lua` on the Mac and on the
devbox (see `STOW_PACKAGES` in `devbox/provision/20-user.sh`), so both servers
behave the same.

Each server reads the file on its own machine: the devbox's copy applies to
devbox sessions in Rex for Mac, the Mac's copy to local sessions. The app's Remote Hosts list is
stored in the app; see "Rex over SSH" in the devbox README for the connection.

The server loads the file when it starts. After an edit, on each machine:

```sh
rex config check    # report mistakes without applying
rex config reload   # apply; connected clients pick it up at once
rex keymap          # merged bindings, as the running server sees them
```

`rex config reload` is refused over a remote connection, so run it on the
machine itself. The devbox has its own clone of these dotfiles: commit and pull
there before reloading.

## tmux parity

The config mirrors `config/tmux/.config/tmux/tmux.conf` key for key, so tmux
and Rex can be used side by side while moving over:

| File          | Holds                                                              |
| ------------- | ------------------------------------------------------------------ |
| `init.lua`    | Entry point; loads the two below                                   |
| `helpers.lua` | Popups, splits and tabs in the pane's directory, send-keys         |
| `actions.lua` | Custom actions (palette category `Custom`), also run with `rex do` |
| `keys.lua`    | The bindings, in tmux.conf's order                                 |

| tmux                         | Rex                                                               |
| ---------------------------- | ----------------------------------------------------------------- |
| prefix `C-a` + key           | sequence `ctrl+a>KEY`                                             |
| key table (`prefix g` + `w`) | longer sequence `ctrl+a>g>w`; Escape cancels                      |
| `display-popup -E` / `-EE`   | `popup` action: a floating layer; `hold` keeps it open on failure |
| `#{pane_current_path}`       | the focused block's foreground process cwd                        |
| `send-keys 'cmd' Enter`      | `send_line` action                                                |
| `bind -r H` (repeat)         | first press resizes, then the exclusive `resize` mode             |
| vim-tmux-navigator           | `ctrl+h/j/k/l` in `keys.lua` + the nvim plugin spec               |
| sesh `prefix s`              | built-in `session.switch` (Change Session…)                       |
| sesh `prefix a`              | custom `session_from_directory`: zoxide directory → session       |
| `` M-` `` devbox hop         | `client.host.switch`: the devbox is a remote host                 |
| tmux-resurrect / continuum   | built in: the server keeps sessions                               |

The fish functions behind the popups are shared. `_rex_active` (in Rex and
not inside tmux) makes them use the rex CLI in place of tmux:

| Function                         | In Rex                                      |
| -------------------------------- | ------------------------------------------- |
| `fclone`, `fclone_url`           | `_clone_session` → `_rex_clone_session`     |
| `fworktree`                      | `_rex_worktree_session`: nvim and fish tabs |
| `git_pr_cleanup`                 | kills the Rex session with `rex kill`       |
| `gh_pr_review` (gh-dash `d`/`c`) | `rex new … env … _rex_gh_pr_review_window`  |
| `agent_mention`                  | `rex send` to the `block:` ID it is given   |
| `find_password`, lazygit copy    | OSC 52 to the terminal on the devbox        |

`_rex_session_id` finds a session by label (tmux `has-session`), `_rex_switch`
shows it in the app (tmux `switch-client`).

### One-time app setup

- **Remote Control on** (Settings > General): `_rex_switch` runs
  `rex do session.select`, an app action. The popups pass the app that pressed
  the key in `REX_CLIENT`.
- **Show Key Sequence Hints** on: a which-key list after `ctrl+a` or
  `ctrl+a>g`.
- **Option Key** sends Alt, for `` alt+` ``.
- Theme: Import Theme File with Ghostty's tokyonight.

### Rebuilt for Rex

- pi-send.nvim (`<leader>i…`) only knows tmux panes. In Rex,
  `nvim/lua/ariel/pi_send_rex.lua` finds the pi blocks and pastes into them.
- `` C-` `` runs `last_session`: back through focus history to the latest
  session other than this one.
- tmux-thumbs (`prefix Space`) is
  [rex-thumbs](https://github.com/chaosteil/rex-thumbs), copied into
  `thumbs/` at 9ce3232. Shift and a hint opens the text, as
  `@thumbs-upcase-command` did; `thumbs/patterns.lua` holds the
  `@thumbs-regexp-N` patterns. Tests: `rex do thumbs/test/patterns_test.lua`
  (and `matcher_test.lua`), run from `~/.config/rex`.

References: [Configuration file](https://www.superlogical.com/rex/docs/customize/config),
[Keyboard shortcuts](https://www.superlogical.com/rex/docs/customize/keyboard-shortcuts),
[Custom actions](https://www.superlogical.com/rex/docs/customize/actions),
[Lua API](https://www.superlogical.com/rex/docs/reference/lua).
