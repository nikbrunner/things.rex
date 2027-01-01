-- What each key does, one table per context. A key looks in the box that is open, or else
-- in the open to-do or the list, then in the shared commands. What is left and has a text
-- is typed: into the box or the to-do, or it starts Quick Find.
local pickers = require("things.pickers")
local quickfind = require("things.quickfind")

-- Longer than a key takes to start repeating. Rex sends a repeat like any other press.
local REPEAT_SECONDS = 0.4
local SLOW_SECONDS = 1

local M = {}

local function toggle_help(app)
	if app.overlay and app.overlay.kind == "help" then
		app.overlay = nil
	else
		app.overlay = { kind = "help", top = 0 }
	end
end

local function open(picker)
	return function(app)
		local items = app:targets()
		if items[1] then
			app.overlay = picker(app, items)
		end
	end
end

local function when(value, note)
	return function(app)
		app:each(function(store, items)
			return store:set_when(items, value)
		end, note)
	end
end

local function shift(method, days)
	return function(app)
		app:each(function(store, items)
			return store[method](store, items, days)
		end)
	end
end

-- From everywhere, also with a box open, which they close.
M.everywhere = {
	["cmd+f"] = function(app)
		quickfind(app, "")
	end,
	["cmd+left"] = function(app)
		app:back()
	end,
	f1 = toggle_help,
}
for i, view in ipairs({ "inbox", "today", "upcoming", "anytime", "someday", "logbook" }) do
	M.everywhere["cmd+" .. i] = function(app)
		app:go(view)
	end
end

-- On the selection, the list in the sidebar or the open to-do.
M.commands = {
	["cmd+n"] = function(app)
		app:new_todo()
	end,
	["cmd+c"] = function(app)
		app:copy()
	end,
	["alt+cmd+c"] = function(app)
		app:copy(true)
	end,
	["shift+cmd+c"] = function(app)
		app:checklist()
	end,
	["alt+cmd+n"] = function(app)
		app:new_project()
	end,
	["shift+cmd+n"] = function(app)
		app:new_heading()
	end,
	["cmd+d"] = function(app)
		app:duplicate()
	end,
	["cmd+enter"] = function(app)
		app:close_todo()
	end,
	["cmd+k"] = function(app)
		app:finish("complete")
	end,
	["alt+cmd+k"] = function(app)
		app:finish("cancel")
	end,
	["cmd+s"] = open(pickers.when),
	["shift+cmd+d"] = open(pickers.deadline),
	["shift+cmd+t"] = open(pickers.tags),
	["shift+cmd+m"] = open(pickers.move),
	["cmd+t"] = when("today", "When: Today"),
	["cmd+e"] = when("evening", "When: This Evening"),
	["cmd+r"] = when("anytime", "When: Anytime"),
	["cmd+o"] = when("someday", "When: Someday"),
	["ctrl+["] = shift("shift_when", -1),
	["ctrl+]"] = shift("shift_when", 1),
	["ctrl+shift+["] = shift("shift_when", -7),
	["ctrl+shift+]"] = shift("shift_when", 7),
	["ctrl+,"] = shift("shift_deadline", -1),
	["ctrl+."] = shift("shift_deadline", 1),
	["ctrl+shift+,"] = shift("shift_deadline", -7),
	["ctrl+shift+."] = shift("shift_deadline", 7),
	["cmd+l"] = function(app)
		app:reveal_selected()
	end,
	["cmd+/"] = function(app)
		app:toggle_lists()
	end,
	["shift+cmd+e"] = function(app)
		app:toggle_later()
	end,
	["ctrl+alt+cmd+up"] = function(app)
		app:walk(-1)
	end,
	["ctrl+alt+cmd+down"] = function(app)
		app:walk(1)
	end,
	["cmd+z"] = function(app)
		app:turn("undo")
	end,
	["shift+cmd+z"] = function(app)
		app:turn("redo")
	end,
	esc = function(app)
		app:escape()
	end,
}

local function new_below(app)
	app:new_todo()
end

local function delete(app)
	app:delete()
end

local function reorder(position)
	return function(app)
		app:reorder(position)
	end
end

M.list = {
	up = function(app)
		app:move(-1)
	end,
	down = function(app)
		app:move(1)
	end,
	["alt+up"] = function(app)
		app:edge(1)
	end,
	["alt+down"] = function(app)
		app:edge(-1)
	end,
	["shift+up"] = function(app)
		app:extend(-1)
	end,
	["shift+down"] = function(app)
		app:extend(1)
	end,
	["cmd+a"] = function(app)
		app:select_all()
	end,
	enter = function(app)
		app:open_row()
	end,
	["cmd+right"] = function(app)
		app:into_project()
	end,
	["cmd+up"] = reorder("up"),
	["cmd+down"] = reorder("down"),
	["alt+cmd+up"] = reorder("top"),
	["alt+cmd+down"] = reorder("bottom"),
	backspace = delete,
	delete = delete,
	space = new_below,
}

local function enter_list(app)
	app:enter_list()
end

M.sidebar = {
	up = function(app)
		app:walk(-1)
	end,
	down = function(app)
		app:walk(1)
	end,
	left = function(app)
		app:fold(true)
	end,
	right = function(app)
		app:fold(false)
	end,
	enter = enter_list,
	["cmd+right"] = enter_list,
	["cmd+up"] = reorder("up"),
	["cmd+down"] = reorder("down"),
	["alt+cmd+up"] = reorder("top"),
	["alt+cmd+down"] = reorder("bottom"),
	backspace = delete,
	delete = delete,
	space = new_below,
}

local function edit(method, ...)
	local args = { ... }
	return function(app)
		app.editor[method](app.editor, unpack(args))
	end
end

M.editor = {
	up = edit("vertical", -1),
	down = edit("vertical", 1),
	left = edit("move", "left"),
	right = edit("move", "right"),
	["alt+left"] = edit("move", "word_left"),
	["alt+right"] = edit("move", "word_right"),
	home = edit("move", "line_start"),
	["end"] = edit("move", "line_end"),
	["ctrl+a"] = edit("move", "line_start"),
	["ctrl+e"] = edit("move", "line_end"),
	["cmd+right"] = edit("move", "line_end"),
	-- To the start of the line, and from there back to the list before.
	["cmd+left"] = function(app)
		local buffer = app.editor:buffer()
		local cursor = buffer.cursor
		buffer:line_start()
		if buffer.cursor == cursor then
			app:back()
		end
	end,
	tab = edit("tab", 1),
	["shift+tab"] = edit("tab", -1),
	enter = edit("enter"),
	["shift+enter"] = edit("enter"),
	backspace = edit("backspace"),
	["shift+backspace"] = edit("backspace"),
	["alt+backspace"] = edit("change", "delete_word"),
	["cmd+backspace"] = edit("delete_line"),
	delete = edit("change", "delete"),
	["cmd+up"] = edit("shift", "up"),
	["cmd+down"] = edit("shift", "down"),
	["alt+cmd+up"] = edit("shift", "top"),
	["alt+cmd+down"] = edit("shift", "bottom"),
	["cmd+z"] = edit("turn", "undo"),
	["shift+cmd+z"] = edit("turn", "redo"),
	["cmd+k"] = function(app)
		if type(app.editor.field) == "table" then
			app.editor:tick()
		else
			app:finish("complete")
		end
	end,
}

local function box(method, ...)
	local args = { ... }
	return function(app)
		app.overlay[method](app.overlay, unpack(args))
	end
end

local function close_box(app)
	app.overlay = nil
end

-- Quick Find, the pickers and the names to type.
M.box = {
	up = box("vertical", -1),
	down = box("vertical", 1),
	left = box("horizontal", -1),
	right = box("horizontal", 1),
	backspace = box("change", "backspace"),
	["shift+backspace"] = box("change", "backspace"),
	["alt+backspace"] = box("change", "delete_word"),
	["cmd+backspace"] = box("change", "delete_to_line_start"),
	delete = box("change", "delete"),
	["cmd+z"] = box("turn", "undo"),
	["shift+cmd+z"] = box("turn", "redo"),
	enter = box("enter"),
	tab = function(app)
		if app.overlay.kind == "tags" then
			app.overlay:enter(true)
		end
	end,
	esc = close_box,
}

M.confirm = { enter = box("enter"), esc = close_box }

local function scroll(lines)
	return function(app)
		app.overlay.top = app.overlay.top + lines
	end
end

M.help = {
	up = scroll(-1),
	down = scroll(1),
	pageup = scroll(-10),
	pagedown = scroll(10),
	esc = close_box,
}

local MOVES = { ["cmd+up"] = true, ["cmd+down"] = true }
local WALKS = { up = true, down = true, ["ctrl+alt+cmd+up"] = true, ["ctrl+alt+cmd+down"] = true }

local function typed(event)
	local text = event.text
	if event.key == "space" or event.key == "shift+space" then
		return " "
	end
	local command = event.key:find("cmd+", 1, true) or event.key:find("ctrl+", 1, true)
	return text and text ~= "" and not command and not text:find("%c") and text or nil
end

local function type_text(app, text, pasted)
	local overlay, editor = app.overlay, app.editor
	if overlay then
		if overlay.insert and overlay.kind ~= "confirm" then
			overlay[pasted and "paste" or "insert"](overlay, text)
		end
	elseif editor then
		editor[pasted and "paste" or "insert"](editor, text)
	elseif not pasted and text:find("%S") then
		quickfind(app, text)
	end
end

local UNSHIFTED = { ["{"] = "[", ["}"] = "]", ["<"] = ",", [">"] = "." }

-- Rex 1.1.0-preview.4 names the character that shift gives, as in cmd+D, and earlier ones the key,
-- as in shift+cmd+d. The tables here have the second form.
local function with_shift(key)
	local mods, char = key:match("^(.*%+)(.)$")
	local plain = mods and (UNSHIFTED[char] or char:match("%u") and char:lower())
	if not plain then
		return key
	end
	mods = mods:gsub("shift%+", "")
	return (mods == "ctrl+" and "ctrl+shift+" or "shift+" .. mods) .. plain
end

local function run_key(app, event)
	local name = with_shift(event.key)
	if app.moving and not MOVES[name] then
		if name == "cmd+z" then
			return app:cancel_move()
		elseif not app:finish_move() then
			return
		end
	end
	if app.overlay then
		local kind = app.overlay.kind
		local run = (M[kind] or M.box)[name]
		if run then
			return run(app)
		elseif M.everywhere[name] then
			if name ~= "f1" then
				app.overlay = nil
			end
			return M.everywhere[name](app)
		end
	else
		local context = app.editor and "editor" or app.state.focus
		if context ~= "sidebar" or not WALKS[name] then
			app:settle()
		end
		local run = M[context][name] or M.commands[name] or M.everywhere[name]
		if run then
			return run(app)
		end
	end
	local text = typed(event)
	if text then
		type_text(app, text)
	end
end

function M.press(app, event)
	local now, deletes = rex.time.monotonic(), event.key:find("backspace$") or event.key:find("delete$")
	app.last_key, app.follow = now, true
	-- A held key would go on with the to-do that got selected when the one before left the list.
	local landed = app.landed
	local held = landed and landed.key == event.key and now - landed.at < REPEAT_SECONDS
	-- In a list a held key would delete one to-do after another.
	if not held and (not deletes or app.overlay or app.editor or now - app.last_delete >= REPEAT_SECONDS) then
		app.landed = nil
		run_key(app, event)
	end
	local done = rex.time.monotonic()
	if app.landed then
		app.landed.key, app.landed.at = event.key, done
	end
	if deletes then
		-- The repeats that waited for this one come right after it.
		app.last_delete = done
	end
	if done - now >= SLOW_SECONDS and app.editor and app.editor.failed then
		-- So does an esc, from before anyone could read the warning.
		app.editor.failed = done
	end
	app:keep()
end

function M.paste(app, text)
	app.last_key, app.follow = rex.time.monotonic(), true
	if app:finish_move() then
		type_text(app, text, true)
	end
	app:keep()
end

return M
