# Things for Rex

Things 3 inside Rex, a terminal multiplexer: a block that opens as a popup or a narrow pane, so
to-dos never need a switch to another app. It looks and works like Things for Mac, with the same
shortcuts. The official Things MCP is the backend.

The canvas is the design. The block is written in Lua, in `lua/things/`. Where a frame and this file
leave something open, Things for Mac decides.

## Frames

One row per area, the main view on the left and its other states to the right.

| Row            | Frames                                                                                     |
| -------------- | ------------------------------------------------------------------------------------------ |
| 1 · Today      | `today`, `8-search-just-start-typing`, `pane`, `1d-upcoming-popup`                         |
| 2 · Project    | `project`, `2b-project-search-open`, `2c-project-narrow-pane`                              |
| 3 · Open to-do | `insert`, `4b-checklist-type-the-items-then-tick-them-off`, `3b-narrow-pane-an-open-to-do` |
| 4 · Pickers    | `pickers`                                                                                  |
| 5 · Keys       | `keys`, `flow`                                                                             |

## Buildable in Rex

- Everything sits on a character grid: one monospace font, one size, one glyph per cell. In the
  frames a cell is 1ch wide and 20px high.
- A cell has a text colour, a background colour, bold, dim, italic, underline or strikethrough.
  Borders are drawn with box characters.
- Rounded corners, shadows, images, gradients, font sizes and hover effects are only for the window
  around the grid.

## Colours

Use the `--c0` to `--c15` variables, the 16 terminal colours of the Black Atom theme, with `--bg`
and `--fg`. The block follows the active terminal theme, so a colour stands for a role:

- `--c0`: selected row, open to-do and separators; in a light theme the row and the to-do take `--c15`,
  and separators take `--c7`
- `--c7`: notes, areas and weekdays; in a light theme they take `--c8`, since `--c7` is too pale there
- `--c8`: secondary text
- `--c11`: Today, the cursor, the selection bar and matched letters
- `--c13`: This Evening
- `--c6`: tags
- `--c9`: overdue, due today and destructive actions

## Symbols

The icons are Material Design glyphs from the [Nerd Fonts](https://www.nerdfonts.com/), so the
terminal needs a font that has them. `lua/things/icons.lua` holds them by role. The frames show Unicode symbols
in their place.

- Lists: `inbox`, `star` Today, `calendar_month` Upcoming, Tomorrow and any date, `layers` Anytime,
  `archive` Someday, `book_check` Logbook and Logged Projects, `trash_can` Trash,
  `circle_multiple_outline` All Projects
- To-dos: `checkbox_blank_outline` open, `checkbox_marked` done, `close_box` canceled
- Projects, filled by progress: `checkbox_blank_circle_outline`, `circle_slice_2`, `circle_slice_4`,
  `circle_slice_6`
- Areas: `chevron_down` open, `chevron_right` folded
- Before a title: `star` in Today, `weather_night` in This Evening, `repeat` repeating
- After a title: `text` has notes, `1/4` checklist progress, `#tag`
- `flag` deadline
- In the boxes: `magnify` Continue Search, `plus` a new project, tag or reminder, `close` Clear,
  `check` a tag that is set
- The checklist of an open to-do is quieter, with the Unicode signs `○` open, `✓` done and `×`
  canceled.

An icon counts as one cell, and the Mac app draws it over the empty one after it too. So the text
follows after two spaces, and an icon at the right edge has a space behind it.

## Lists

- **Sidebar:** Inbox; Today, Upcoming, Anytime and Someday; Logbook and Trash; projects without an
  area; then each area with its projects. A blank row separates the groups. Only Inbox and Today
  show a count, of open to-dos. Projects that are scheduled or in Someday stay out of it.
- **Today:** follows the Things setting "group by project or area" (`groupTodayByList`). Grouped,
  loose to-dos come first and each list has its own header. This Evening is the last section. Done
  to-dos stay visible, dimmed, until Things logs them.
- **Upcoming:** the next seven days one by one, empty ones included, then the later months. To-dos
  with a deadline appear on that day too. Calendar events are not available through the MCP.
- **Anytime and Someday:** loose to-dos first, then grouped by project and area in sidebar order.
- **Every list but Today:** a to-do that is in Today carries the star, one in This Evening the moon.
- **Project:** title, notes, to-dos without a heading, then the headings. Scheduled to-dos sit at
  the end of their section with their date before the title. Logged ones are behind "Show 1 logged
  item" at the bottom.
- **Tags:** a to-do shows its own tags, never the ones it inherits from its project or area.

## Keys

- The keys are the
  [shortcuts of Things for Mac](https://culturedcode.com/things/support/articles/2785159/).
  `frames/keys.html` shows the key map. `F1` opens help, as does `?` in a list or the sidebar.
  `Esc` closes the popup.
  `Cmd+C` copies a to-do as Markdown and `Option+Cmd+C` copies its Things link.
- There are no modes. In a list, letters start Quick Find; in an open to-do, letters are text.
- Where Rex uses the same key, the block gets it while it has the focus. Everywhere else the key
  does what the user's config or Rex itself has on it. `lua/things/keys.lua` defines the shortcuts
  for each context. `lua/things/shortcuts.lua` binds them in Rex.
- `Ctrl+H/J/K/L` stay free, since many people move between panes with them.
- The status line at the bottom shows the next useful keys.

## Open to-do

- It opens in place, with the cursor in the title. `Tab` and the arrow keys move between title,
  notes and checklist.
- Notes are Markdown, several lines long. The syntax stays visible, as in Things.
- In a checklist, `Return` adds the next item, `Cmd+K` ticks the one with the cursor and
  `Cmd+Delete` removes it. `Return` on an empty item ends the list.
- The last line shows on the left what is set: when, tags and deadline. On the right it has a quiet
  icon for each of when, tags, checklist and deadline that isn't, as in Things. Their shortcuts are
  in the status line.
- `Cmd+Return` and `Esc` close it. Edits are stored as they are typed, so nothing in the interface
  says "save".

## Quick Find

- It opens over the current list as soon as a letter is typed, or with `Cmd+F`, and
  [works the same from everywhere](https://culturedcode.com/things/support/articles/2803584/).
  Opened with `Cmd+F` and still empty, it shows the lists viewed last.
- The first group holds places to go to: built-in lists, projects, areas, headings and tags. The
  second holds to-dos, each with its project. The groups have no labels.
- A match can sit anywhere in the name. Names that start with the typed letters come first.
- Tomorrow, Deadlines, Repeating, All Projects and Logged Projects have no place in the sidebar and
  are reached here.
- "Continue Search" at the end adds notes, checklists and the Logbook.

## Pickers

- **When** (`Cmd+S`): Today, This Evening, a small calendar, Someday, Add Reminder and Clear, which
  moves the to-do to Anytime. Typing takes
  [natural language](https://culturedcode.com/things/support/articles/9780167/): `fri`, `4 jan`,
  `17d`, `tues 8am` with a reminder.
- **Deadline** (`Shift+Cmd+D`): the same calendar and typing, without a time.
- **Move** (`Shift+Cmd+M`): projects and areas.
  [Headings](https://culturedcode.com/things/support/articles/2803577/) appear once their name is
  typed, and the last row creates a project from the typed name.
- **Tags** (`Shift+Cmd+T`): typing filters, and a name that is new creates the tag.
- The pickers work on a closed to-do, an open one and a selection.

## Data

- All reads and writes go through the Things MCP, never through the Things database.
- Changes from the app or the phone show up without a key press. The block reloads when it gets the
  focus and every few seconds.
- `Delete` moves to-dos and projects to the Trash. Projects and selections ask first. A heading is
  deleted for good and its to-dos stay in the project, so it asks only when it has some. An area is
  deleted for good, so it asks and names what goes with it.
- The MCP has no undo. The block remembers its last change and `Cmd+Z` reverses it.
- Repeating to-dos are set up in the Things app. The block shows and completes them.

## Content

To-dos, projects and names in the frames are invented.

## Sources

- [Lists in depth](https://culturedcode.com/things/support/articles/4001304/),
  [scheduling](https://culturedcode.com/things/support/articles/2803579/),
  [tags](https://culturedcode.com/things/support/articles/2803581/),
  [moving items](https://culturedcode.com/things/support/articles/9651894/),
  [notes](https://culturedcode.com/things/support/articles/4438545/)
- [Mac release notes](https://culturedcode.com/things/mac/help/releasenotes/) for keyboard details
- Things for Mac 3.26: its windows, and the labels in its `Localizable.strings`
