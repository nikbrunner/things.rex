-- What F1 shows, and the hints of the status line.
local M = {}

M.columns = {
	{
		{
			"Create",
			{ "⌘N", "to-do" },
			{ "space", "to-do" },
			{ "⇧⌘C", "checklist" },
			{ "⌥⌘N", "project" },
			{ "⇧⌘N", "heading" },
			{ "⌘D", "duplicate" },
		},
		{
			"Open and finish",
			{ "↩", "open" },
			{ "⌘↩", "close" },
			{ "⌘K", "complete, tick item" },
			{ "⌥⌘K", "cancel" },
			{ "⌫", "delete" },
			{ "⌘⌫", "delete checklist item" },
			{ "⌘Z", "undo last change" },
			{ "⇧⌘Z", "redo" },
		},
	},
	{
		{
			"Dates",
			{ "⌘S", "when" },
			{ "⌘T", "today" },
			{ "⌘E", "this evening" },
			{ "⌘R", "anytime" },
			{ "⌘O", "someday" },
			{ "⌃[ ⌃]", "start ∓ 1 day, ⇧ week" },
			{ "⇧⌘D", "deadline" },
			{ "⌃, ⌃.", "deadline ∓ 1, ⇧ week" },
		},
		{
			"Tags and order",
			{ "⇧⌘T", "tags" },
			{ "⇧⌘M", "move to list" },
			{ "⌘↑ ⌘↓", "move up, down" },
			{ "⌥⌘↑ ⌥⌘↓", "to top, bottom" },
		},
	},
	{
		{
			"Go to",
			{ "type, ⌘F", "search" },
			{ "⌘1 – ⌘6", "Inbox … Logbook" },
			{ "⌘L", "show in its list" },
			{ "⌘→ ⌘←", "into project, back" },
			{ "⌃⌥⌘↑ ↓", "list above, below" },
			{ "⌘/", "show, hide lists" },
			{ "⇧⌘E", "later items" },
		},
		{
			"Select",
			{ "↑ ↓", "up, down" },
			{ "⌥↑ ⌥↓", "first, last" },
			{ "⇧↑ ⇧↓", "select several" },
			{ "⌘A", "all" },
		},
		{
			"Only here",
			{ "⌘C", "copy as Markdown" },
			{ "⌥⌘C", "copy Markdown link" },
			{ "F1", "these keys" },
			{ "esc", "close the popup" },
			own = true,
		},
	},
}

local CHOOSE = { "↑↓", "choose" }
local CANCEL = { "esc", "cancel" }
local CLOSE = { "⌘↩", "close" }
local NEXT_FIELD = { "tab", "next field" }

local OVERLAYS = {
	when = { { "type", "fri, 4 jan, tues 8am, 17d" }, { "↩", "set" }, CANCEL },
	deadline = { { "type", "fri, 4 jan, 17d" }, { "↩", "set" }, CANCEL },
	tags = { { "type", "a tag" }, { "↩", "set" }, { "tab", "set, then more" }, CANCEL },
	move = { { "type", "project, area or heading" }, { "↩", "move" }, CANCEL },
	prompt = { { "type", "a name" }, { "↩", "done" }, CANCEL },
}

function M.hints(app)
	local overlay, editor = app.overlay, app.editor
	if overlay and overlay.kind == "find" then
		return {
			{ "type", "to narrow down" },
			CHOOSE,
			{ "↩", "go there" },
			{ "esc", "back to " .. app.rows[1].text },
		}
	elseif overlay and overlay.kind == "confirm" then
		return { { "↩", overlay.verb }, { "esc", "keep" } }
	elseif overlay and overlay.kind == "help" then
		return overlay.scrolls and { { "↑↓", "scroll" }, { "esc", "close" } } or { { "esc", "close" } }
	elseif overlay and overlay.base then
		return { { "type", "8am, 20:00" }, { "↩", "set" }, CANCEL }
	elseif overlay then
		return OVERLAYS[overlay.kind]
	elseif editor and type(editor.field) == "table" then
		return editor.typing and { { "↩", "next item" }, { "⌘K", "tick" }, NEXT_FIELD, CLOSE }
			or { { "⌘K", "tick" }, { "⌘↑ ⌘↓", "reorder" }, NEXT_FIELD, CLOSE }
	elseif editor then
		return {
			CLOSE,
			{ "⌘S", "when" },
			{ "⇧⌘T", "tags" },
			{ "⇧⌘C", "checklist" },
			{ "⇧⌘D", "deadline" },
			{ "⇧⌘M", "move" },
		}
	elseif app.state.focus == "sidebar" and not app:sidebar_visible() then
		return { { "↩", "open" }, { "⌥⌘N", "project" }, { "⌘/", "to-dos" } }
	elseif app.state.focus == "sidebar" then
		return {
			{ "↑↓", "move" },
			{ "↩", "to-dos" },
			{ "⌥⌘N", "project" },
			{ "⌘↑ ⌘↓", "reorder" },
			{ "type", "to search" },
			{ "F1", "keys" },
		}
	elseif not app.wide then
		return { { "↩", "open" }, { "⌘N", "new" }, { "⌘/", "lists" }, { "F1", "keys" } }
	elseif app.state.view == "upcoming" then
		return {
			{ "⌃[ ⌃]", "day earlier, later" },
			{ "⌘S", "when" },
			{ "⌘T", "today" },
			{ "type", "to search" },
			{ "F1", "keys" },
		}
	end
	return {
		{ "↑↓", "move" },
		{ "↩", "open" },
		{ "⌘K", "done" },
		{ "⌘N", "new" },
		{ "⌘S", "when" },
		{ "type", "to search" },
		{ "F1", "keys" },
	}
end

return M
