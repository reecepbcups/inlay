<div align="center">
  <h1>Inlay</h1>
  <p>A real macOS terminal that lives in your desktop</p>
</div>

Inlay pins a terminal to your wallpaper. It sits behind all your windows and it's always there when you need it.

![Inlay on the desktop, with its menu bar showing](docs/screenshot.png)

## Getting Started

  - **Type in it**: Click it and type. It stays behind your other windows.
  - **Bring it forward**: Triple click an empty spot, or hit `ctrl+opt+space`. Click anywhere else and it sinks back.
  - **Drag files around it**: Files you drag over it land on the desktop, and you can drag the ones under it out.
  - **Drop a file's path in**: Start dragging a file, then hold `ctrl` and drop it on Inlay. Its path gets typed at the prompt.
  - **Menu bar**: While it's expanded in front, the menu bar at the top of the screen is Inlay's. Use it for settings, quitting, or uninstalling.

## Installation

Inlay needs a Mac with Apple Silicon and macOS 13 or newer.

### Homebrew

```bash
brew install reecepbcups/tap/inlay && brew services start inlay
```

That starts it now and at every login.

### Download

1. Grab `Inlay-<version>-macos-arm64.zip` from [Releases](https://github.com/reecepbcups/inlay/releases) and unzip it.
2. Drag `Inlay.app` into your Applications folder.
3. Open it. macOS blocks it the first time since it isn't notarized, so go to System Settings > Privacy & Security and click Open Anyway.

After that it starts on its own at every login.

### Build from Source

You'll need Swift 6.2+, which comes with Xcode 26 or its Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/reecepbcups/inlay.git --depth=1
cd inlay

# Build, install, and start it
./install.sh

# No Apple Development certificate? Use this one instead
SIGN_ID=- ./install.sh
```

It works fine without a certificate, but macOS might ask for folder permissions again after each rebuild.

### Uninstall

Bring Inlay to the front, then pick Inlay > Uninstall Inlay in the menu bar. That works however you installed it. With Homebrew it gives you the command to run instead:

```bash
brew services stop inlay && brew uninstall inlay
```

Built it from source? `./uninstall.sh` does the same thing.

Just want it gone for now? Inlay > Quit Inlay stops it until your next login.

## Using It

| Do this | Get this |
|-|-|
| Click it | Type in place, still behind your windows |
| Triple click an empty spot | Bring it to the front, at its expanded size |
| `ctrl+opt+space` | Bring it to the front, or send it back |
| Click `Default` or `Expanded` in the corner bar | Pick which size you're changing. Default is how big it sits on your desktop, Expanded is how big it gets in front. The border turns orange for Default |
| Drag an edge or the corner handle while it's in front | Resize whichever one you picked, and it remembers |
| Click another window | Send it back |
| Drag a file onto it | The file lands on your desktop |
| Hold `ctrl` while dragging a file | The file's path gets typed into the terminal |

Start dragging before you hold `ctrl`, since macOS treats `ctrl+click` as a right click.

Want to select text or scroll? Bring it to the front first. In the background, the mouse belongs to your desktop.

## Settings

Bring Inlay to the front and you get a normal menu bar at the top of the screen. From there you can change how it looks, how big it is, where it sits, and what shell it runs. Your changes are saved.

Pick a corner with View > Position, and a monitor with View > Display.

## Good to Know

- It shows on one display at a time. Unplug that one and it moves to your primary display until you plug it back in.
- macOS asks for folder access as "Inlay" the first time you open places like `~/Documents`.

## Credits

Terminal emulation is all [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza.
