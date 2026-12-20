<div align="center">
  <h1>Inlay</h1>
  <p>A real macOS terminal that lives in your desktop</p>
</div>

Inlay pins a terminal to your wallpaper. It sits behind all your windows and it's always there when you need it.
  - **Out of the way**: See-through, behind every normal window, and not in the Dock or `cmd+tab`.
  - **Quick to reach**: Triple click it or hit `ctrl+opt+space` to pop it to the front. Click away and it sinks back.
  - **Still a desktop**: Click and drag the files under it like it isn't there.
  - **Always on**: Starts at login, shows up on every Space, and comes back if it crashes or you type `exit`.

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
| Triple click an empty spot | Bring it to the front |
| `ctrl+opt+space` | Bring it to the front, or send it back |
| Click another window | Send it back |
| Drag a file onto it | The file lands on your desktop |
| Hold `ctrl` while dragging a file | The file's path gets typed into the terminal |

Start dragging before you hold `ctrl`, since macOS treats `ctrl+click` as a right click.

Want to select text or scroll? Bring it to the front first. In the background, the mouse belongs to your desktop.

## Make It Yours

Settings are at the top of [`main.swift`](./Sources/Inlay/main.swift). Change them, then run `./install.sh` again.

| Setting | Default | What it does |
|-|-|-|
| `columns`, `rows` | `80`, `24` | Terminal size |
| `backgroundOpacity` | `0.5` | `0` is invisible, `1` is solid |
| `useBlur` | `false` | Frosted glass background |
| `fontSize` | `13` | Text size |
| `padding` | `10` | Space around the text |
| `shell` | `nil` | Uses your login shell, or set a path like `"/bin/zsh"` |
| `useTmux` | `true` | Uses tmux if you have it |
| `tmuxSession` | `"inlay"` | Name of the tmux session |
| `hotKeyEnabled` | `true` | Turns `ctrl+opt+space` on or off |

Reinstalling restarts your shell. With tmux installed, whatever you're running should survive that.

## How It Works

```mermaid
graph TD
    A("launchd agent"):::system -->|"starts and restarts"| B("Inlay.app"):::app
    B --> C("Desktop window"):::app
    B --> D("Hotkey and mouse watcher"):::app
    C -->|"hosts"| E("SwiftTerm view"):::term
    D -->|"raises and lowers"| C
    E -->|"runs"| F("Your shell, or tmux"):::term

    classDef system fill:#e8e8e8,stroke:#666,color:#111
    classDef app fill:#cfe3ff,stroke:#2f6fbf,color:#111
    classDef term fill:#d3f2d8,stroke:#2f8f46,color:#111
```

The window sits one level above Finder's desktop icons. It only uses public macOS APIs, so you don't need to turn off SIP or grant Accessibility access.

## Good to Know

- It only shows on your primary display.
- macOS asks for folder access as "Inlay" the first time you open places like `~/Documents`.

## Credits

Terminal emulation is all [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza.
