# Rex

`config/rex/.config/rex/init.lua` is the Rex server config: keybindings
(`rex.bind`), key modes, custom actions (`rex.action`) and settings
(`rex.set`). It is stowed to `~/.config/rex/init.lua` on the Mac and on the
devbox (see `STOW_PACKAGES` in `devbox/provision/20-user.sh`), so both servers
behave the same.

Each server reads the file on its own machine. Rex for Mac takes its
bindings and custom actions from its own local server, so the Mac's copy
applies to every session in the app, devbox sessions included. Its actions
run on the Mac: `rex.session` and `rex.block` calls reach the devbox, but
`rex.exec`, `io` and `os.getenv` stay on the Mac. `helpers.lua` therefore
takes the directory, fish and home from the pane's terminal, and runs
commands with `rex.exec.session`, which starts them on the session's machine.
The devbox's copy serves clients without a server of their own, such as Rex
for iOS. The app's Remote Hosts list is stored in the app; see "Rex over SSH"
in the devbox README for the connection.

### Local server on the managed Mac

Rex for Mac is installed by dragging it from the DMG to `/Applications`, and
updates itself.

Without the app's local server, `ctrl+a` sequences and the palette's Custom
actions do nothing: the app still gets the devbox keymap, but never sends it
an action. The app starts the server from a copy of the bundled one, at
`~/Library/Application Support/com.superlogical.rex/RexServer/Versions/BUILD/Rex Server.app`.
This Mac kills binaries run from outside `/Applications` with SIGKILL
(exit 137): the bundled
`/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex`
runs, while the same file copied anywhere else is killed. The `rex` CLI links
to the bundled binary, so `rex server start` worked while the app's start
failed.

A path through a symlink runs the binary it points to, so replacing the copy
with a symlink to the bundled server lets the app start it. An app update
copies the new build to a new directory, so the keys stop working again. Then
run the fish function `rex_server_link`, which links the installed build's
copy and checks that the server runs. `--restart` also quits and reopens Rex:

```fish
rex_server_link --restart
```

`rex client ls` (without `-S`) lists the app once it is connected.

The server loads the file when it starts. After an edit, on each machine:

```sh
rex config check    # report mistakes without applying
rex config reload   # apply; connected clients pick it up at once
rex keymap          # merged bindings, as the running server sees them
```

`rex config reload` is refused over a remote connection, so run it on the
machine itself. The devbox has its own clone of these dotfiles: commit and pull
there before reloading.

## Layout

| File          | Holds                                                              |
| ------------- | ------------------------------------------------------------------ |
| `init.lua`    | Entry point; loads the others                                      |
| `helpers.lua` | Popups, splits and tabs in the pane's directory, typing into panes |
| `actions.lua` | Custom actions (palette category `Custom`), also run with `rex do` |
| `git.lua`     | Git actions: worktree, clone and PR sessions, PR cleanup           |
| `keys.lua`    | The bindings                                                       |

| Keys             | Does                                                                         |
| ---------------- | ---------------------------------------------------------------------------- |
| `ctrl+a>KEY`     | the prefix; longer sequences such as `ctrl+a>g>w`, Escape cancels            |
| `ctrl+h/j/k/l`   | move between panes; nvim and fzf get the key (`nvim/lua/ariel/navigate.lua`) |
| `ctrl+a>H/J/K/L` | resize, then the exclusive `resize` mode keeps resizing                      |
| `ctrl+a>s`       | built-in `session.switch` (Change Session…)                                  |
| `ctrl+a>a`       | custom `session_from_directory`: zoxide directory → session                  |
| `ctrl+a>g>w`     | custom `worktree_session`: repo, base branch, name → worktree and session    |
| `ctrl+a>g>c`     | custom `clone_repo`: GitHub account, repo → a session that clones it         |
| `ctrl+a>g>C`     | custom `clone_url`: a GitHub URL → a session that clones it                  |
| `ctrl+a>g>x/X`   | custom `pr_cleanup`: remove the worktree and branch, kill the session        |
| gh-dash `d`/`c`  | custom `gh_pr_review` (`rex do`): a PR's worktree and session                |
| `` alt+` ``      | `client.host.switch`: between the Mac and the devbox                         |

Fish functions that work with Rex:

| Function                      | Does                                                        |
| ----------------------------- | ----------------------------------------------------------- |
| `_gh_pr_review_window`        | the first tab of a `gh_pr_review` session: worktree, nvim   |
| `git_clone_bare`              | the clone in a `clone_repo` or `clone_url` session          |
| `agent_mention`               | `rex send` to the `block:` ID it is given                   |
| `find_password`, lazygit copy | OSC 52 to the terminal on the devbox                        |
| `aws_login`, `github_token_*` | typed into the pane (`send_line`): they set shell variables |

### One-time app setup

- **Remote Control on** (Settings > General): actions show a session on
  another host, or one opened from gh-dash, by asking the app to perform
  `session.select` (`client.perform`). The popups pass the app that pressed
  the key in `REX_CLIENT`.
- **Show Key Sequence Hints** on: a which-key list after `ctrl+a` or
  `ctrl+a>g`.
- **Option Key** sends Alt, for `` alt+` ``.
- Theme: Import Theme File with `.config/rex/themes/tokyonight_night`, folke's
  [Ghostty theme](https://github.com/folke/tokyonight.nvim/blob/main/extras/ghostty/tokyonight_night)
  (the same colors as neovim and pi).

### Notes

- pi-send.nvim (`<leader>i…`) renders the context and finds the pi blocks;
  `nvim/lua/plugins/pi-send.lua` pastes into them and focuses the block.
- `` C-` `` runs `last_session`: back through focus history to the latest
  session other than this one.
- Links open on the Mac with `rex open` (`$BROWSER` is `rex-open`), and
  `cmd+v` pastes images from the Mac.

References: [Configuration file](https://www.superlogical.com/rex/docs/customize/config),
[Keyboard shortcuts](https://www.superlogical.com/rex/docs/customize/keyboard-shortcuts),
[Custom actions](https://www.superlogical.com/rex/docs/customize/actions),
[Lua API](https://www.superlogical.com/rex/docs/reference/lua).
