<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
  <img alt="things.rex: a checkbox with a cursor in it that has grown into a small rex" src="docs/assets/banner-light.svg" width="600">
</picture>

# things.rex

[Things 3](https://culturedcode.com/things/) for Mac inside [Rex](https://www.superlogical.com/rex), as a popup or a narrow pane.

Press `⌘N` in things.rex and you get a new to-do. Press `⌘N` in the pane next to it and Rex opens a new session, as it always does. The shortcuts are the ones from Things, and each goes to the pane that has the focus.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/popup-dark.webp">
  <img alt="things.rex opens in a popup over Neovim. A new to-do gets the title “Pick up the parcel” and moves to Monday, where Upcoming shows it. Another one moves down and is completed. Typing “soil” finds a to-do in another project, and esc closes the popup." src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/popup-light.webp">
</picture>

> [!NOTE]
> Until 1.0 the options can still change. The [changelog](CHANGELOG.md) says when, and what to change in your config.

Two very new things sit underneath. Rex calls its Lua API for blocks experimental and hasn't documented it yet, and the MCP server in Things is a [public beta](https://culturedcode.com/things/support/articles/1100684/). An update to either can break this plugin.

things.rex is unofficial. It is not made by Cultured Code, who make Things, or by Superlogical, who make Rex.

## What it can do

It shows your lists, projects, areas and headings, and you create, edit, schedule, tag, move, reorder and complete to-dos in them. With the mouse you can select a to-do, tick its box and scroll.

| An open to-do                                                                                                                                                                                                                                                                                                                 | When                                                                                                                                                                                                                                                                                        |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/open-to-do-dark.webp"><img alt="An open to-do with notes, a checklist, a tag and a deadline" src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/open-to-do-light.webp"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/when-dark.webp"><img alt="The When picker with a small calendar" src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/when-light.webp"></picture> |

| Quick Find                                                                                                                                                                                                                                                                                                     | Upcoming                                                                                                                                                                                                                                                                                                              |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/quick-find-dark.webp"><img alt="Quick Find with three to-dos that match “wa”" src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/quick-find-light.webp"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/upcoming-dark.webp"><img alt="Upcoming with the to-dos and deadlines of the next days" src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/upcoming-light.webp"></picture> |

The to-dos in the pictures are invented. The colors come from your terminal theme.

## A floating list for your project

Keep the to-dos of a project in the corner while you work on it, and tick them off as you go. Every Rex session has its own list. Switch to another project and its list is there, switch back and the first one is still open, just as you left it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/floating-dark.webp">
  <img alt="A long narrow list floats over Neovim in the session skycast. After a line of code is written, its to-do is ticked off. The session inkwell has a list of its own, which gets a new to-do. Back in skycast the list is still open with the ticked to-do, and so is the one in inkwell." src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/floating-light.webp">
</picture>

This binding opens it in the bottom right corner:

```lua
rex.bind("ctrl+t", "things", {
	type = "popup",
	placement = "bottom_right",
	margin = { x = 11, y = 5 },
	size = { width = 40, height = 30 },
})
```

[Options](#options) explains the placement, the margin and the numbers.

The popup opens on the project that has the name of your Rex session. For other names see [Which list opens](#which-list-opens). Click back into your terminal, and the popup stays open. The same key brings the focus back to it, and closes it when it has the focus.

It shows changes from elsewhere within a few seconds: from Things on your iPhone, or from an agent that uses the MCP server in Things.

The binding takes `⌃T` away from the programs in your panes. Claude Code shows its task list with it, so pick another key if you need that.

## Share the list with your agent

The [`things-rex`](skills/things-rex/SKILL.md) skill lets a coding agent work with the same list. It finds the project of your Rex session, adds to-dos and ticks off what is done. When there is no project with that name, it asks once whether to create one.

```sh
npx skills add nikbrunner/things.rex --skill things-rex
```

The agent also needs the [MCP server](https://culturedcode.com/things/support/articles/8842121/) of Things.

If you say no to a project, the agent adds the session name to `~/.local/state/things.rex/no-project`, one name per line, and uses the Inbox from then on. Delete the line, and it asks again. You can also decide up front with [`list_detection`](#which-list-opens): `{ scratch = false }` means no project for the session `scratch`, and `list_detection = false` means none for any.

## How the keys work

things.rex and Rex share 29 shortcuts, including `⌘C`, `⌘N`, `⌘K`, `⌘T`, `⌘D` and `⌘1` to `⌘6`. `setup()` binds each of them once and looks at the focus when you press it:

- With the focus in things.rex, the key goes to things.rex.
- Everywhere else it does what your Rex config bound to it, or what Rex does by default.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/pane-dark.webp">
  <img alt="things.rex in a pane beside a shell. A to-do is completed, a new one is added, and ⌘F opens Quick Find. Then the shell gets the focus, and there ⌘F opens the search bar of Rex." src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/pane-light.webp">
</picture>

So nothing moves to a prefix or a second layer, and the keys in your other panes stay as they are.

The same goes for every other shortcut of things.rex that you bound to something yourself, such as `⌘E`, and for the key that opens things.rex. If you open it with `⌘T`, then `⌘T` still means Today inside it, and `esc` closes the popup.

The order in `init.lua` counts. `setup()` reads the bindings that are there when it runs:

- Your own bindings come first, then `setup()`.
- A binding after `setup()` takes its key everywhere, inside things.rex too. Only a key that opens things.rex can come before or after.
- `rex.unbind` for a shared key goes after `setup()` as well, and takes the key away in both places.
- A shortcut you set in Rex under Settings → Shortcuts wins over `init.lua`, so things.rex never gets that key.

`rex keymap` lists the shared keys as `things_key` and `things_key_held`. To leave all of them alone, set `keys = false`.

## Requirements

- A Mac. Things for Mac 3.26 needs [macOS 13.3](https://culturedcode.com/things/support/articles/1100684/) or newer.
- Things for Mac 3.26 or newer. That version brought the [MCP server](https://culturedcode.com/things/support/articles/8842121/) things.rex talks to. The server is off by default. When something first uses it, Things asks whether an AI app may use it, and here that is things.rex. Choose Allow. This opens your to-dos to every AI app on this Mac that uses the local server, and you can change it later in Things → Settings → Advanced.
- Rex for Mac 1.0.2 or newer. It comes with Rex server 1.1.0-preview.2, the first with blocks written in Lua. `rex version` prints the version of your server.

## Install

### With the script

```sh
curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh
```

Then choose Reload Config in Rex's command palette, or run `rex config reload`, and press `⌥⌘T`.

The script puts a checkout of the latest release into `~/.local/share/rex/things.rex`, links it into your Rex config folder and adds two lines to the end of `init.lua`. When `init.lua` is a symlink or already mentions things, it prints the lines and you add them yourself. Run it again to update.

To remove what it added:

```sh
curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh -s -- --uninstall
```

### With your agent

Paste this into your coding agent:

```text
Set up things.rex for me. It shows Things 3 for Mac inside the Rex terminal multiplexer.

Read https://raw.githubusercontent.com/nikbrunner/things.rex/main/README.md first. Change nothing before my yes in step 4.

1. Check the versions of macOS, Things.app and Rex.app. If one is missing or too old, tell me and stop.
2. Read install.sh and my init.lua. "rex config --help" says where it is. If I use Amber or clutch.rex, follow that README section instead of install.sh.
3. Ask me which views I want: the popup, the pane, the floating list, or several of them. Suggest a key for each that is free in my init.lua and in the defaults: https://www.superlogical.com/rex/docs/reference/mac-actions.md
4. Show me the lines for init.lua and tell me what install.sh does. After my yes, add the lines below my own bindings. Then run install.sh, which leaves them alone. If it fails, take them out again.
5. Run "rex config check". If it finds no error, run "rex config reload".
6. Tell me to press the keys and to choose Allow when Things asks. Say which apps that lets in. Ask me whether my to-dos show up.
7. Offer me the things-rex skill, so you can work with my to-dos. It needs the MCP server of Things.
```

### By hand

```sh
mkdir -p ~/.config/rex
git clone --single-branch https://github.com/nikbrunner/things.rex ~/.local/share/rex/things.rex
ln -s ~/.local/share/rex/things.rex/lua/things ~/.config/rex/things
```

This follows `main`. For a [release](https://github.com/nikbrunner/things.rex/releases), add `--branch` and its tag to `git clone`.

Add this to `~/.config/rex/init.lua`, after your own bindings, and reload the config:

```lua
require("things").setup()
-- Any key works. One that Things uses too, such as cmd+t, keeps its meaning inside things.rex.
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

A popup with a fixed size in the middle, a pane on the left, a second key that opens a wider pane, and a third for the [floating list](#a-floating-list-for-your-project):

```lua
require("things").setup({
	popup = { placement = "center", size = { width = 100, height = 30 } },
	pane = { placement = "left", size = { width = 48 } },
})
rex.bind("alt+cmd+t", "things")
rex.bind("alt+shift+cmd+t", "things", { type = "pane", size = { width = 60 } })
rex.bind("ctrl+t", "things", {
	type = "popup",
	placement = "bottom_right",
	margin = { x = 11, y = 5 },
	size = { width = 40, height = 30 },
})
```

`setup()` takes these:

| Option              | What it takes                                                                     | Default    |
| ------------------- | --------------------------------------------------------------------------------- | ---------- |
| `popup.placement`   | `"center"`, a side such as `"right"` or a corner such as `"top_left"`             | `"center"` |
| `popup.margin.x`    | The space to the left or right edge of the window, in columns                     | `2`        |
| `popup.margin.y`    | The space to the top or bottom edge of the window, in rows                        | `1`        |
| `popup.size.width`  | Columns, or a fraction of the window                                              | `0.8`      |
| `popup.size.height` | Rows, or a fraction of the window                                                 | `0.85`     |
| `pane.placement`    | `"left"` or `"right"`                                                             | `"right"`  |
| `pane.size.width`   | Columns, or a fraction of the pane it splits                                      | `48`       |
| `keys`              | `false` leaves every shared key alone                                             | `true`     |
| `list_detection`    | `true`, `false`, a table or a function, see [Which list opens](#which-list-opens) | `true`     |
| `single`            | `"all"`, `"popup"` or `false`, see [One or several](#one-or-several)              | `"popup"`  |

A key takes `type` (`"popup"`, the default, or `"pane"`) and the options of that type: `placement`, `size` and, for a popup, `margin`. They win over `setup()` for that key, and what you leave out comes from there. `single` says what happens when a popup or a pane is already open, see [One or several](#one-or-several).

By default Rex for Mac has `⌥⌘T` on Reveal Toolbar, and `⌥⇧⌘T` is taken as well, for the pane header. Pick other keys if you use those.

### Which list opens

things.rex opens on the Things project that has exactly the name of your Rex session: in a session called `skycast`, that is the project `skycast`.

Without such a project you get the list you viewed last in that session, and Today the first time. A restart of Rex, or a reload of its config, can forget that list.

`list_detection` in `setup()` changes how the project is found:

```lua
-- only the list viewed last
list_detection = false

-- session names and their projects
list_detection = { dots = "Dotfiles", ["web-shop"] = "Shop" }

-- no project for the session scratch
list_detection = { scratch = false }

-- the same from a function, which gets the context of the Rex action and runs on every opening
list_detection = function(ctx)
	return { dots = "Dotfiles" }
end
```

A session that isn't in the table still looks for a project of its own name.

### One or several

`single` in `setup()` says how much of things.rex can be open in one tab:

| `single`  | Open at the same time                                                                                    |
| --------- | -------------------------------------------------------------------------------------------------------- |
| `"popup"` | One popup, and a pane beside it. This is the default                                                     |
| `"all"`   | One popup or one pane. A popup key closes the pane, and a pane key the popup                             |
| `false`   | A pane and several popups, one for each combination of placement, margin and size that you have keys for |

With `"popup"` and `"all"`, a key with another placement, margin or size changes the popup that is open and keeps the list you are in. Pressing the key of the popup that has the focus closes it.

It only counts for the tab you are in. Other tabs and sessions keep what they have open.

### Placement and margin

The placement pins the popup to the edges it names: `"top"`, `"bottom"`, `"left"`, `"right"`, `"top_left"`, `"top_right"`, `"bottom_left"` or `"bottom_right"`. The margin is the space it keeps to those edges. So a corner uses `x` and `y`, `"right"` uses only `x`, and `"center"` uses neither.

### Numbers

A small number is a fraction and a bigger one counts cells, which are columns or rows. Where the line is depends on the option:

| Option         | Fraction                                                   | Cells       | Exactly `1`       |
| -------------- | ---------------------------------------------------------- | ----------- | ----------------- |
| `popup.size`   | Up to `1`: `0.5` is half the window                        | Above `1`   | The whole window  |
| `popup.margin` | Below `1`: `0.1` is a tenth of the window, `0` is no space | From `1` up | One column or row |
| `pane.size`    | Below `1`: `0.25` is a quarter of the pane it splits       | Above `1`   | Not allowed       |

- A popup is never bigger than the window, and a pane given in columns takes half of the pane it splits at most.
- Columns and rows can be off by one or two, depending on the padding you set in Rex.
- A popup needs a terminal pane in the same tab to work out cells. Without one, a size in cells falls back to its default and a margin in cells to `0`.
- For `pane.size` to hold, turn off Autobalance splits in Rex, under Settings → Interface → Splits & Focus. While it is on, Rex evens out all panes of a tab whenever one opens or closes, and the width is lost.

## Keys

`F1` shows this list inside things.rex.

| Key                    | What it does                                                 |
| ---------------------- | ------------------------------------------------------------ |
| `⌘N`, `space`          | New to-do below the selected one, in its section             |
| `⌥⌘N`, `⇧⌘N`           | New project, new heading                                     |
| `⇧⌘C`                  | Checklist                                                    |
| `⌘C`                   | Copy the selected or open to-do as Markdown                  |
| `⌥⌘C`                  | Copy a link to the to-do in Things                           |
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

`⌘C` copies the title, notes and checklist, including which items you checked. It includes the project, tags and dates when set. In an open to-do, it copies your latest edits even before Things saves them.

## Something broken?

When things.rex shows no to-dos, the line at the bottom says why. If Things doesn't answer or refuses, look in Things → Settings → Advanced, where you allow AI apps to use it.

To see whether the problem is in things.rex or between it and Things, open the demo. It has invented to-dos and never talks to Things:

```sh
rex do things demo=true
```

Then [report the bug](https://github.com/nikbrunner/things.rex/issues/new?template=bug.yml). The form asks for what I need to reproduce it.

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

## Development

`make check` runs the tests, StyLua and ShellCheck, the same as CI. The tests run on LuaJIT with a fake Rex and a fake Things, so they never touch your to-dos.

`tests/install_test.sh` runs the installer in throwaway home folders. It needs a Mac with Things and Rex.

To work on the plugin in Rex, link `lua/things` from your checkout into `~/.config/rex` and run `rex config reload` after a change. This opens it with invented to-dos, which start over each time and never reach Things:

```sh
rex do things demo=true
```

The clips and screenshots above are recorded with it. `design/` has the drafts the block follows, and [`docs/releases.md`](docs/releases.md) says how a release is made.

## License

[MIT](LICENSE)
