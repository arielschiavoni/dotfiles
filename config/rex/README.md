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

References: [Configuration file](https://www.superlogical.com/rex/docs/customize/config),
[Keyboard shortcuts](https://www.superlogical.com/rex/docs/customize/keyboard-shortcuts),
[Custom actions](https://www.superlogical.com/rex/docs/customize/actions),
[Lua API](https://www.superlogical.com/rex/docs/reference/lua).
