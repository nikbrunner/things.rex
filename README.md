<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
  <img alt="things.rex: a checkbox with a cursor in it that has grown into a small rex" src="docs/assets/banner-light.svg" width="600">
</picture>

# things.rex

[Things 3](https://culturedcode.com/things/) for Mac inside [Rex](https://www.superlogical.com/rex), as a popup or a narrow pane. Short arms, real shortcuts.

Press `⌘N` in things.rex and you get a new to-do. Press `⌘N` in the pane next to it and Rex opens a new session, as it always does. The shortcuts are the ones from Things, and each goes to the pane that has the focus.

![things.rex in a pane beside a shell. ⌘N makes a to-do, ⌘S and "fri" move it to Friday, ⌘K completes another one, and typing opens Quick Find. Then the shell gets the focus, and ⌘N opens a new Rex session.](docs/assets/readme/clip.webp)

Two very new things sit underneath. Rex calls its Lua API for blocks experimental and hasn't documented it yet, and the MCP server in Things is a [public beta](https://culturedcode.com/things/support/articles/1100684/). An update to either can break this plugin.

things.rex is unofficial. It is not made by Cultured Code, who make Things, or by Superlogical, who make Rex.

## What it can do

![Today in the popup, with the lists on the left](docs/assets/readme/today.png)

It shows your lists, projects, areas and headings, and you create, edit, schedule, tag, move, reorder and complete to-dos in them. With the mouse you can select a to-do, tick its box and scroll.

| An open to-do                                                                                     | When                                                                  |
| ------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| ![An open to-do with notes, a checklist, a tag and a deadline](docs/assets/readme/open-to-do.png) | ![The When picker with a small calendar](docs/assets/readme/when.png) |

| Quick Find                                                                                   | The narrow pane                                                 |
| -------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| ![Quick Find with a project and a to-do that match "gar"](docs/assets/readme/quick-find.png) | ![Today in a pane 48 columns wide](docs/assets/readme/pane.png) |

The to-dos in the pictures are invented. The colors come from your terminal theme.

## How the keys work

Things and Rex use many of the same shortcuts: `⌘N`, `⌘K`, `⌘T`, `⌘D`, `⌘1` to `⌘6` and more, 28 in all. `setup()` binds each of them once and looks at the focus when you press it:

- With the focus in things.rex, the key goes to things.rex.
- Everywhere else it does what your Rex config bound to it, or what Rex does by default.

So nothing moves to a prefix or a second layer, and the keys in your other panes stay as they are.

The order in `init.lua` counts. `setup()` reads the bindings that are there when it runs:

- Your own bindings come first, then `setup()`.
- A binding after `setup()` takes its key everywhere, inside things.rex too.
- `rex.unbind` for a shared key goes after `setup()` as well, and takes the key away in both places.
- A shortcut you set in Rex under Settings → Shortcuts wins over `init.lua`, so things.rex never gets that key.

`rex keymap` lists the shared keys as `things_key` and `things_key_held`. To leave all of them alone, set `keys = false`.

## Requirements

- A Mac. Things for Mac 3.26 needs [macOS 13.3](https://culturedcode.com/things/support/articles/1100684/) or newer.
- Things for Mac 3.26 or newer. That version brought the [MCP server](https://culturedcode.com/things/support/articles/8842121/) things.rex talks to. The server is off by default. When something first uses it, Things asks whether an AI app may use it, and here that is things.rex. Choose Allow. This opens your to-dos to every AI app on this Mac that uses the local server, and you can change it later in Things → Settings → Advanced.
- Rex server 1.1.0-preview.2 or newer, the first with blocks written in Lua. `rex version` prints yours.
- Rex for Mac 1.0.2-preview.1 or newer, the first that shows such blocks. It comes with that server.

## Install

### With the script

```sh
curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh
```

Then choose Reload Config in Rex's command palette, or run `rex config reload`, and press `⌥⌘T`.

The script puts a checkout into `~/.local/share/rex/things.rex`, links it into your Rex config folder and adds two lines to the end of `init.lua`. When `init.lua` is a symlink or already mentions things, it prints the lines and you add them yourself. Run it again to update.

To remove what it added:

```sh
curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh -s -- --uninstall
```

### By hand

```sh
git clone https://github.com/nikbrunner/things.rex ~/.local/share/rex/things.rex
ln -s ~/.local/share/rex/things.rex/lua/things ~/.config/rex/things
```

Add this to `~/.config/rex/init.lua`, after your own bindings, and reload the config:

```lua
require("things").setup()
rex.bind("alt+cmd+t", "things")
```

### With Amber

In your [Amber](https://github.com/rawnly/amber) setup:

```lua
-- your own bindings go above this
amber.setup({
	plugins = {
		{ "nikbrunner/things.rex", opts = {} },
	},
})
rex.bind("alt+cmd+t", "things")
```

Reload the config, then run `amber install nikbrunner/things.rex`.

### With clutch.rex

As `plugins/things.lua` next to your `init.lua`, for [clutch.rex](https://github.com/kevinswiber/clutch.rex):

```lua
return { "nikbrunner/things.rex", opts = {} }
```

Keep the clutch block in `init.lua` below your own bindings, and bind the key there too: `rex.bind("alt+cmd+t", "things")`. Reload the config and run Plugins: Install from the command palette.

I haven't run things.rex with either plugin manager yet. Both specs follow their docs.

## Options

A popup of 100 columns and 30 rows, a pane on the left, and a second key that opens a wider pane:

```lua
require("things").setup({
	popup = { width = 100, height = 30 },
	pane = { side = "left", width = 48 },
})
rex.bind("alt+cmd+t", "things")
rex.bind("alt+shift+cmd+t", "things", { placement = "pane", width = 60 })
```

| Option         | What it takes                                                    | Default   |
| -------------- | ---------------------------------------------------------------- | --------- |
| `popup.width`  | A number of columns, or a fraction of the window up to 1         | `0.8`     |
| `popup.height` | A number of rows, or a fraction of the window up to 1            | `0.85`    |
| `pane.side`    | `"left"` or `"right"`                                            | `"right"` |
| `pane.width`   | A number of columns, or a fraction below 1 of the pane it splits | `48`      |
| `keys`         | `false` leaves every shared key alone                            | `true`    |

For `pane.width` to hold, turn off Autobalance splits in Rex, under Settings → Interface → Splits & Focus. While it is on, Rex evens out all panes of a tab whenever one opens or closes, and the width is lost.

Columns and rows can be off by one or two, depending on the padding you set in Rex. The popup needs a terminal pane in the same tab to work them out, and opens at its default size without one.

The action `things` takes `placement` (`"popup"` or `"pane"`), `width`, `height` and `side`. They win over `setup()` for that key.

By default Rex for Mac has `⌥⌘T` on Reveal Toolbar, and `⌥⇧⌘T` is taken as well, for the pane header. Pick other keys if you use those.

## Keys

`F1` shows this list inside things.rex.

| Key                    | What it does                                                 |
| ---------------------- | ------------------------------------------------------------ |
| `⌘N`, `space`          | New to-do, new to-do below the selected one                  |
| `⌥⌘N`, `⇧⌘N`           | New project, new heading                                     |
| `⇧⌘C`                  | Checklist                                                    |
| `⌘D`                   | Duplicate                                                    |
| `↩`, `⌘↩`              | Open a to-do, close it                                       |
| `⌘K`, `⌥⌘K`            | Complete (or tick a checklist item), cancel                  |
| `⌫`                    | Delete                                                       |
| `⌘Z`, `⇧⌘Z`            | Undo, redo                                                   |
| `⌘S`                   | When: type `fri`, `4 jan`, `tues 8am` or `17d`               |
| `⌘T`, `⌘E`, `⌘R`, `⌘O` | Today, This Evening, Anytime, Someday                        |
| `⌃[`, `⌃]`             | Start a day earlier or later, with `⇧` a week                |
| `⇧⌘D`                  | Deadline                                                     |
| `⌃,`, `⌃.`             | Deadline a day earlier or later, with `⇧` a week             |
| `⇧⌘T`, `⇧⌘M`           | Tags, move to a list                                         |
| `⌘↑`, `⌘↓`             | Move up or down, with `⌥` to the top or bottom               |
| any letter, `⌘F`       | Quick Find                                                   |
| `⌘1` to `⌘6`           | Inbox, Today, Upcoming, Anytime, Someday, Logbook            |
| `⌘L`                   | Show the to-do in its list                                   |
| `⌘→`, `⌘←`             | Into a project, and back                                     |
| `⌃⌥⌘↑`, `⌃⌥⌘↓`         | The list above or below                                      |
| `⌘/`                   | Show or hide the lists                                       |
| `⇧⌘E`                  | Show or hide later items                                     |
| `↑`, `↓`               | Move, with `⌥` to the first or last, with `⇧` select several |
| `⌘A`                   | Select all                                                   |
| `esc`                  | Close the box, the to-do or the popup                        |

## Limits

- Undo takes back one change at a time. It can't bring back a repeating to-do that ended because you completed its project.
- You set up repeating to-dos in Things itself.
- Calendar events don't show up.
- If Things refuses to save a text and you then close things.rex, that text is lost.
- You can't select text in the open to-do.
- Some keys, `⇧⌘Z` among them, I have only tested with simulated key presses.
- In a light theme the selected row has color 15 as its background. Where that is the background color of the theme too, only the bar on the left and the bold title mark it.
- An action from your config that asks something in the command palette can't show its question when it runs from a shared key.
- Your own action on a shared key runs once per press and doesn't repeat while you hold the key.

## How it works

things.rex is a Rex block written in Lua, so no terminal program runs in the pane. For every read and every change it starts `thingscli mcp`, which comes inside the Things app, and lets it exit afterwards. They talk over the Model Context Protocol. While you aren't typing it reads again every five seconds, so a change you make in Things shows up here.

It never opens the Things database, and no AI is involved: the MCP server is only the official way in.

## Roadmap

- A dedicated Vim mode that you turn on, with `j` and `k` in the lists
- A shortcut that copies the content of a to-do

## Development

The tests run on LuaJIT or Lua 5.1, with a fake Rex and a fake Things, so they never touch your to-dos:

```sh
for t in tests/*_test.lua; do luajit $t || break; done
```

`tests/install_test.sh` runs the installer in throwaway home folders. It needs a Mac with Things and Rex.

To work on the plugin in Rex, link `lua/things` from your checkout into `~/.config/rex` and run `rex config reload` after a change. `design/` has the drafts the block follows.

## License

[MIT](LICENSE)
