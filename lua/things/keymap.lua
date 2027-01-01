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

local function hint(key, label, priority)
	return { key = key, label = label, priority = priority }
end

-- Drop the typing example before the actions in a narrow popup.
local SET = hint("↩", "set", 100)
local CANCEL = hint("esc", "cancel", 100)
local CLOSE = hint("⌘↩", "close", 100)
local NEXT_FIELD = hint("tab", "next field")

local OVERLAYS = {
	when = { hint("type", "fri, 4 jan, tues 8am, 17d"), SET, CANCEL },
	deadline = { hint("type", "fri, 4 jan, 17d"), SET, CANCEL },
	tags = { hint("type", "a tag"), SET, hint("tab", "set, then more"), CANCEL },
	move = { hint("type", "project, area or heading"), hint("↩", "move", 100), CANCEL },
	prompt = { hint("type", "a name"), hint("↩", "done", 100), CANCEL },
}

function M.hints(app)
	local overlay, editor = app.overlay, app.editor
	if overlay and overlay.kind == "find" then
		return {
			hint("type", "to narrow down"),
			hint("↑↓", "choose", 100),
			hint("↩", "go there", 100),
			hint("esc", "back to " .. app.rows[1].text),
		}
	elseif overlay and overlay.kind == "confirm" then
		return { hint("↩", overlay.verb), hint("esc", "keep") }
	elseif overlay and overlay.kind == "help" then
		return overlay.scrolls and { hint("↑↓", "scroll"), hint("esc", "close") } or { hint("esc", "close") }
	elseif overlay and overlay.base then
		return { hint("type", "8am, 20:00"), SET, CANCEL }
	elseif overlay then
		return OVERLAYS[overlay.kind]
	elseif editor and type(editor.field) == "table" then
		return editor.typing and { hint("↩", "next item"), hint("⌘K", "tick"), NEXT_FIELD, CLOSE }
			or { hint("⌘K", "tick"), hint("⌘↑ ⌘↓", "reorder"), NEXT_FIELD, CLOSE }
	elseif editor then
		return {
			CLOSE,
			hint("⌘S", "when"),
			hint("⇧⌘T", "tags"),
			hint("⇧⌘C", "checklist"),
			hint("⇧⌘D", "deadline"),
			hint("⇧⌘M", "move"),
		}
	elseif app.state.focus == "sidebar" and not app:sidebar_visible() then
		return { hint("↩", "open"), hint("⌥⌘N", "project"), hint("⌘/", "to-dos") }
	elseif app.state.focus == "sidebar" then
		return {
			hint("↑↓", "move"),
			hint("↩", "to-dos"),
			hint("⌥⌘N", "project"),
			hint("⌘↑ ⌘↓", "reorder"),
			hint("type", "to search"),
			hint("F1", "keys"),
		}
	elseif not app.wide then
		return { hint("↩", "open"), hint("⌘N", "new"), hint("⌘/", "lists"), hint("F1", "keys") }
	elseif app.state.view == "upcoming" then
		return {
			hint("⌃[ ⌃]", "day earlier, later"),
			hint("⌘S", "when"),
			hint("⌘T", "today"),
			hint("type", "to search"),
			hint("F1", "keys"),
		}
	end
	return {
		hint("↑↓", "move"),
		hint("↩", "open"),
		hint("⌘K", "done"),
		hint("⌘N", "new"),
		hint("⌘S", "when"),
		hint("type", "to search"),
		hint("F1", "keys"),
	}
end

return M
