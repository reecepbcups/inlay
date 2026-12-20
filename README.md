<div align="center">
  <h1>Inlay</h1>
  <p>A real macOS terminal that lives in your desktop</p>
</div>

Inlay pins a terminal to your wallpaper. It sits behind all your windows and it's always there when you need it.

## Getting Started

  - **Type in it**: Click it and type. It stays behind your other windows.
  - **Bring it forward**: Triple click an empty spot, or hit `ctrl+opt+space`. Click anywhere else and it sinks back.
  - **Drag files around it**: Files you drag over it land on the desktop, and you can drag the ones under it out.
  - **Drop a file's path in**: Start dragging a file, then hold `ctrl` and drop it on Inlay. Its path gets typed at the prompt.
  - **Settings**: While it's in front, use the View and Shell menus in the menu bar at the top of the screen.

## Installation

### Prerequisite Setup

You need macOS 13+ and Swift 6.2+, which comes with Xcode 26 or its Command Line Tools.

```bash
xcode-select --install
```

### Install Inlay

```bash
# Download the Inlay repository
git clone https://github.com/reecepbcups/inlay.git --depth=1
cd inlay

# Build, install, and start it
./install.sh

# No Apple Development certificate? Use this one instead
SIGN_ID=- ./install.sh
```

It works fine without a certificate, but macOS might ask for folder permissions again after each rebuild.

### Uninstall

There's no quit button on purpose. This is how you close it for good.

```bash
./uninstall.sh
```

## Using It

| Do this | Get this |
|-|-|
| Click it | Type in place, still behind your windows |
| Triple click an empty spot | Bring it to the front, at its expanded size |
| `ctrl+opt+space` | Bring it to the front, or send it back |
| Click `Default` or `Expanded` in the corner bar | Pick which size you're changing. Default is how big it sits on your desktop, Expanded is how big it gets in front. The border turns orange for Default |
| Drag an edge or the corner while it's in front | Resize whichever one you picked, and it remembers |
| Click another window | Send it back |
| Drag a file onto it | The file lands on your desktop |
| Hold `ctrl` while dragging a file | The file's path gets typed into the terminal |

Start dragging before you hold `ctrl`, since macOS treats `ctrl+click` as a right click.

Want to select text or scroll? Bring it to the front first. In the background, the mouse belongs to your desktop.

## Settings

Bring Inlay to the front and you get a normal menu bar at the top of the screen. From there you can change how it looks, how big it is, and what shell it runs. Your changes are saved.

## Good to Know

- It only shows on your primary display.
- macOS asks for folder access as "Inlay" the first time you open places like `~/Documents`.

## Credits

Terminal emulation is all [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza.
