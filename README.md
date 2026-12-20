# Inlay

A terminal that lives in your desktop. It sits in the top left of the main screen (80x24 by default), above the wallpaper and behind every normal window.

```bash
./install.sh     # build, install, start (and start at login)
./uninstall.sh   # the only real way to close it
```

Click it and type. Triple click it, or hit `ctrl+opt+space`, to pop it over everything. Click elsewhere and it sinks back.

## Changing stuff

Edit `Config` at the top of `Sources/Inlay/main.swift`, then rerun `./install.sh`. That restarts the app, so your shell restarts too (unless you've got tmux).

If tmux is installed, the shell runs in a session called `inlay`, so whatever's running survives a restart. No tmux, no problem, you just get a plain login shell.

## Good to know

- While it's in the background the mouse belongs to the desktop, so you can click and drag icons under it. Triple click to bring it forward when you want to select text or scroll.
- Hold `ctrl` after you start dragging a file to drop its path into the terminal.
- Windows cover it like anything else on the desktop. That's what the hotkey is for.
- macOS will ask for folder access as "Inlay" the first time you touch places like `~/Documents`. It's signed with your Apple Development cert so it should only ask once. Got a different cert? Run `SIGN_ID="name" ./install.sh`.
- It only uses the primary display.
