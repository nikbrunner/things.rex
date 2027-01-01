-- Keys pressed in the whole block, on a clock and a small Things of its own.
package.path = "lua/?.lua;" .. package.path

local TODAY = "2026-12-23"
local CHECKLIST = "checklist-items"
local clock = 0

local function plain(s)
	return s
end
rex = {
	tui = {
		style = function()
			return plain
		end,
	},
	text = {
		width = function(s)
			return select(2, s:gsub("[^\128-\191]", ""))
		end,
		wrap = function(s)
			return { s }
		end,
		truncate = function(s, cells)
			assert(cells >= 0, cells)
			return s:sub(1, cells)
		end,
		truncate_left = function(s, cells)
			assert(cells >= 0, cells)
			return s:sub(-cells)
		end,
	},
	time = {
		monotonic = function()
			return clock
		end,
	},
}
local date = os.date
os.date = function(format, time)
	return format == "%Y-%m-%d" and TODAY or date(format, time)
end

local function eq(got, want, what)
	if got ~= want then
		error((what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2)
	end
end

local function copy(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for key, child in pairs(value) do
		result[key] = copy(child)
	end
	return result
end

-- Drawing, which Rex also does while a key waits for Things

local size = { 96, 28 }
local draw

local Frame = {}
Frame.__index = Frame

local function frame(width, height)
	return setmetatable({ width = width, height = height }, Frame)
end

function Frame:cut_left(cells)
	return frame(math.min(cells, self.width), self.height), frame(math.max(0, self.width - cells), self.height)
end

function Frame:cut_right(cells)
	return frame(math.max(0, self.width - cells), self.height), frame(math.min(cells, self.width), self.height)
end

function Frame:cut_top(cells)
	return frame(self.width, math.min(cells, self.height)), frame(self.width, math.max(0, self.height - cells))
end

function Frame:cut_bottom(cells)
	return frame(self.width, math.max(0, self.height - cells)), frame(self.width, math.min(cells, self.height))
end

function Frame:row(y)
	local row = frame(self.width, 1)
	if y == self.height then
		self.last_row = row
	end
	return row
end

function Frame:hints(hints)
	assert(hints and hints[1], "missing footer hints")
	self.shortcuts = hints
end

function Frame:apply() end

function Frame:print(x, y, ...)
	assert(type(x) == "number" and type(y) == "number")
	for i = 1, select("#", ...) do
		assert(type(select(i, ...)) == "string")
	end
	self.text = ...
end

-- Things

local things

local function find(id)
	for i, item in ipairs(things.items) do
		if item.id == id then
			return item, i
		end
	end
end

local function in_list(item, list)
	local a = item.attributes
	local when = a.when or ""
	local day = when:match("^%d+-%d+-%d+")
	if list == "all-projects" then
		return item.type == "project" and not a.trashed
	elseif type(list) == "table" then
		return a["list-id"] == list.id and not a.trashed
	elseif item.type ~= "to-do" or a.trashed then
		return false
	elseif list == "today" then
		return when:find("^evening") or day and day <= TODAY
	elseif list == "upcoming" then
		return day and day > TODAY
	elseif list == "deadlines" then
		return a.deadline ~= nil
	elseif list == "inbox" then
		return when == "" and not a["list-id"]
	end
	return list == when
end

local tools = {}

function tools.GetSettings()
	return {}
end

function tools.GetListContents(args)
	local result = {}
	for _, item in ipairs(things.items) do
		if in_list(item, args.list == "sidebar" and "all-projects" or args.list) then
			result[#result + 1] = item
		end
	end
	return { items = result }
end

function tools.FindItems(args)
	local result = {}
	for _, item in ipairs(things.items) do
		local wanted = args.parent and item.attributes["list-id"] == args.parent.id
		for _, id in ipairs(args.ids or {}) do
			wanted = wanted or id == item.id
		end
		for _, kind in ipairs(not (args.ids or args.parent) and args.types or {}) do
			wanted = wanted or kind == item.type
		end
		result[#result + 1] = wanted and item or nil
	end
	return { items = result }
end

local function new_id()
	things.ids = things.ids + 1
	return "new" .. things.ids
end

function tools.CreateOrUpdateItems(args)
	local result = { items = {}, assignedIDs = {} }
	for i, change in ipairs(args.items) do
		local item = find(change.id)
		if change.operation ~= "update" then
			item = { type = change.type, id = new_id(), attributes = {} }
			result.assignedIDs[change.id or i] = item.id
			table.insert(things.items, 1, item)
		elseif not item then
			return nil, "does not exist"
		end
		local stored = {}
		for _, row in ipairs(item.attributes[CHECKLIST] or {}) do
			stored[row.id] = row
		end
		for key, value in pairs(change.attributes) do
			item.attributes[key] = value ~= "" and value or nil
			if key == CHECKLIST then
				assert(#value <= 100, "Things takes 100 checklist items")
				for j, row in ipairs(value) do
					local before = row.operation and stored[row.id]
					if before then
						for name, changed in pairs(row.attributes) do
							before.attributes[name] = changed
						end
						value[j] = before
					else
						local id = new_id()
						result.assignedIDs[row.id or id], row.id = id, id
					end
				end
			end
		end
		result.items[i] = item
	end
	return result
end

function tools.DuplicateItems(args)
	local result = { items = {}, duplicatedIDs = {} }
	for i, wanted in ipairs(args.items) do
		local item, at = find(wanted.id)
		result.items[i] = { type = item.type, id = new_id(), attributes = copy(item.attributes) }
		table.insert(things.items, at + 1, result.items[i])
	end
	return result
end

function tools.DeleteItems(args)
	local item, at = find(args.items[1].id)
	table.remove(things.items, at)
	for _, child in ipairs(things.items) do
		if child.attributes["heading-id"] == item.id then
			child.attributes["heading-id"] = nil
		end
	end
	return { items = { item } }
end

-- Every list here has the order of things.items.
function tools.ReorderItems(args)
	things.moves = (things.moves or 0) + 1
	local block = {}
	for i, wanted in ipairs(args.items) do
		local item, at = find(wanted.id)
		block[i] = item
		table.remove(things.items, at)
	end
	local anchor, at = args.position.before or args.position.after, args.position == "top" and 1 or #things.items + 1
	if anchor then
		at = select(2, find(anchor.id)) + (args.position.after and 1 or 0)
	end
	for i, item in ipairs(block) do
		table.insert(things.items, at + i - 1, item)
	end
	return { items = block }
end

package.loaded["things.mcp"] = {
	session = function(fn)
		draw()
		things.sessions = things.sessions + 1
		if things.hangs then
			clock = clock + 5
			return nil, "Things did not answer", true
		end
		return fn(function(tool, args)
			if tool == things.refuses then
				return nil, "refused"
			end
			local result, err = tools[tool](copy(args))
			return copy(result), err
		end)
	end,
}

local App = require("things.app")
local rows = require("things.rows")
local keys = require("things.keys")
local painter = require("things.draw")

-- The block

local block, timers

function draw()
	local screen = frame(size[1], size[2])
	painter.draw(App.of(block), screen)
	return screen.last_row
end

local function start(state, options)
	timers = {}
	block = { cache = {}, state = state or {}, options = options or {}, redraw = plain }
	function block:after(seconds, fn)
		timers[#timers + 1] = { at = clock + seconds, fn = fn }
	end
	function block:every(seconds, fn)
		local function again()
			block:after(seconds, again)
			fn()
		end
		block:after(seconds, again)
	end
	draw()
	return App.of(block)
end

local function wait(seconds)
	local stop = clock + seconds
	while true do
		local first
		for i, timer in ipairs(timers) do
			if timer.at <= stop and (not first or timer.at < timers[first].at) then
				first = i
			end
		end
		if not first then
			break
		end
		local timer = table.remove(timers, first)
		clock = math.max(clock, timer.at)
		timer.fn()
		draw()
	end
	clock = math.max(clock, stop)
end

local function press(...)
	for _, key in ipairs({ ... }) do
		keys.press(block.cache.app, { key = key })
		draw()
	end
end

local function write(s)
	for letter in s:gmatch(".") do
		keys.press(block.cache.app, { key = letter == " " and "space" or letter, text = letter })
		draw()
	end
end

local function check(id)
	return { type = "checklist-item", id = id, attributes = { title = id } }
end

-- a to d are in Today and e is in the Inbox.
local function open_block(more, options)
	things = { items = {}, ids = 0, sessions = 0 }
	for id in ("a b c d"):gmatch("%a") do
		things.items[#things.items + 1] = { type = "to-do", id = id, attributes = { title = id, when = TODAY } }
	end
	things.items[#things.items + 1] = { type = "to-do", id = "e", attributes = { title = "e" } }
	for _, item in ipairs(more or {}) do
		things.items[#things.items + 1] = item
	end
	local app = start(nil, options)
	wait(2)
	return app
end

local function get(id)
	local item = find(id)
	return item and item.attributes
end

local function status(app)
	local notice = app:notice()
	return notice and notice.text
end

local function rows_of(id)
	local titles = {}
	for i, row in ipairs(get(id)[CHECKLIST] or {}) do
		titles[i] = row.attributes.title
	end
	return table.concat(titles, " ")
end

-- What is left after a plugin restart: the state, saved as plain data.
local function restart()
	local function plain_copy(value, path)
		assert(type(value) ~= "function" and type(value) ~= "userdata", path)
		if type(value) ~= "table" then
			return value
		end
		local result = {}
		for key, child in pairs(value) do
			assert(type(key) ~= "table", path)
			result[key] = plain_copy(child, path .. "." .. key)
		end
		return result
	end
	return start(plain_copy(block.state, "state"))
end

local tests = {}
local function test(name, fn)
	tests[#tests + 1] = { name = name, fn = fn }
end

-- Copy

local clipboard, start_error, exit_code
function rex.exec(argv, options)
	eq(#argv, 1)
	eq(argv[1], "/usr/bin/pbcopy")
	if start_error then
		return nil, start_error
	elseif exit_code then
		return { ok = false, code = exit_code }
	end
	clipboard = options.stdin
	return { ok = true, code = 0 }
end

test("cmd+c reads the whole to-do, including checklist order and dates", function()
	local app = open_block({ { type = "project", id = "p", attributes = { title = "Kitchen" } } })
	local a = get("a")
	a.title, a.notes = "Café", "First line\n$(echo 'second')"
	a["list-id"], a.tags = "p", { "Home", "Errand" }
	a.when, a.deadline = TODAY .. "@09:30", "2026-12-25"
	a[CHECKLIST] = { check("beans"), check("milk"), check("cups") }
	a[CHECKLIST][2].attributes.completed = true
	press("cmd+c")
	eq(
		clipboard,
		[[# Café

First line
$(echo 'second')

- [ ] beans
- [x] milk
- [ ] cups

- Project: Kitchen
- Tags: Home, Errand
- When: 2026-12-23@09:30
- Deadline: 2026-12-25]]
	)
	eq(app.editor, nil)
	press("cmd+1", "cmd+c")
	eq(clipboard, "# e")
end)

test("copy includes unsaved edits and leaves the cursor and save alone", function()
	local app = open_block()
	press("enter")
	write("bc")
	press("tab")
	write("note")
	press("shift+cmd+c")
	write("one")
	press("cmd+k", "enter")
	write("two")
	local sessions, field = things.sessions, app.editor.field
	press("cmd+c")
	eq(clipboard, "# abc\n\nnote\n\n- [x] one\n- [ ] two\n\n- When: " .. TODAY)
	press("alt+cmd+c")
	eq(clipboard, "[abc](things:///show?id=a)")
	eq(status(app), "Copied Things link")
	eq(things.sessions, sessions)
	eq(app.editor.field, field)
	write("!")
	wait(1)
	eq(rows_of("a"), "one two!")
end)

test("a Markdown link uses the fallback title and escapes brackets and backslashes", function()
	open_block()
	press("enter", "backspace", "alt+cmd+c")
	eq(clipboard, "[New To-Do](things:///show?id=a)")
	write([[Check [a\b] now]])
	press("alt+cmd+c")
	eq(clipboard, [[[Check \[a\\b\] now](things:///show?id=a)]])
end)

test("a new to-do has no link until Things saves it", function()
	local app = open_block()
	press("cmd+1", "cmd+n")
	write("draft")
	press("cmd+c", "alt+cmd+c")
	eq(clipboard, "# draft")
	eq(status(app), "Things hasn’t saved this to-do yet")
	wait(1)
	press("alt+cmd+c")
	eq(clipboard, "[draft](things:///show?id=new1)")
end)

test("copy needs one to-do and only looks it up for the full text", function()
	local app = open_block()
	things.refuses = "FindItems"
	press("alt+cmd+c")
	eq(clipboard, "[a](things:///show?id=a)")
	press("cmd+c")
	eq(status(app), "refused")
	press("shift+down", "alt+cmd+c")
	eq(status(app), "Select one to-do to copy")
	eq(clipboard, "[a](things:///show?id=a)")
end)

test("copy reports both a missing pbcopy and a failed exit", function()
	local app = open_block()
	start_error = "missing"
	press("cmd+c")
	start_error = nil
	eq(status(app), "Could not copy: missing")
	exit_code = 1
	press("alt+cmd+c")
	exit_code = nil
	eq(status(app), "Could not copy: pbcopy exited with 1")
	assert(app:notice().is_error)
end)

-- Undo

test("cmd+z in an open to-do takes back text, and shift+cmd+z brings it again", function()
	local app = open_block()
	press("enter")
	write("bc")
	wait(2)
	press("tab")
	write("note")
	wait(2)
	press("cmd+z")
	eq(app.editor.notes.text, "")
	press("cmd+z")
	eq(app.editor.title.text, "a")
	eq(app.editor.field, "title", "the cursor goes along")
	press("cmd+z")
	eq(status(app), "Nothing to undo")
	press("shift+cmd+z", "shift+cmd+z")
	eq(app.editor.notes.text, "note")
	press("shift+cmd+z")
	eq(status(app), "Nothing to redo")
	press("cmd+enter")
	eq(get("a").title .. " " .. get("a").notes, "abc note")
end)

test("cmd+z never trashes a new to-do while it is open", function()
	local app = open_block()
	press("cmd+n")
	write("New")
	wait(2)
	press("cmd+z", "cmd+z")
	assert(app.editor)
	eq(app.editor.title.text, "")
	press("shift+cmd+z", "cmd+enter")
	eq(get("new1").title, "New")
	eq(get("new1").trashed, nil)
end)

test("cmd+z in a list takes back the last change, and shift+cmd+z brings it again", function()
	local app = open_block()
	press("shift+cmd+z")
	eq(status(app), "Nothing to redo")
	press("cmd+o", "cmd+z")
	eq(get("a").when, TODAY)
	eq(status(app), "Undone: When")
	press("cmd+z")
	eq(get("a").when, TODAY, "only an undo")
	eq(status(app), "Nothing to undo")
	press("shift+cmd+z")
	eq(get("a").when, "someday")
	eq(status(app), "Redone: When")
	press("shift+cmd+z")
	eq(get("a").when, "someday", "only a redo")
	press("cmd+z")
	eq(get("a").when, TODAY)
end)

test("cmd+z in a box is about its input", function()
	local app = open_block()
	press("cmd+o", "cmd+f")
	write("ab")
	press("cmd+z")
	eq(app.overlay.buffer.text, "")
	press("cmd+z")
	eq(status(app), "Nothing to undo")
	press("shift+cmd+z")
	eq(app.overlay.buffer.text, "ab")
	eq(get("a").when, "someday")
	press("esc")
	write("ab")
	press("cmd+z")
	eq(app.overlay.buffer.text, "", "also the letters that opened it")
end)

test("? opens help only in the list and sidebar", function()
	local app = open_block()
	write("?")
	eq(app.overlay.kind, "help")
	press("f1")
	eq(app.overlay, nil)
	press("ctrl+alt+cmd+down", "?")
	eq(app.state.focus, "sidebar")
	eq(app.overlay.kind, "help")
	press("esc", "f1")
	eq(app.overlay.kind, "help")
end)

test("? is text in the editor, Quick Find and a picker", function()
	local app = open_block()
	press("enter")
	write("?")
	eq(app.editor.title.text, "a?")
	for _, key in ipairs({ "cmd+f", "shift+cmd+t" }) do
		press("esc", key)
		write("?")
		eq(app.overlay.buffer.text, "?", key)
	end
end)

-- Deleting

test("a held backspace trashes one to-do", function()
	open_block()
	for _ = 1, 40 do
		press("backspace")
		wait(0.09)
	end
	eq(get("a").trashed, true)
	eq(get("b").trashed, nil)
	wait(0.5)
	press("backspace")
	eq(get("b").trashed, true, "the next one, on purpose")
end)

test("a held backspace still spares the next to-do after a pause", function()
	local app = open_block()
	press("backspace")
	eq(get("a").trashed, true)
	wait(0.5)
	eq(keys.press(app, { key = "backspace", held = true }), true)
	eq(get("b").trashed, nil)
end)

test("backspaces that waited behind a slow answer are held ones", function()
	open_block()
	local trash = tools.CreateOrUpdateItems
	tools.CreateOrUpdateItems = function(args)
		clock = clock + 2
		return trash(args)
	end
	press("backspace", "backspace", "backspace")
	tools.CreateOrUpdateItems = trash
	eq(get("a").trashed, true)
	eq(get("b").trashed, nil)
end)

test("a backspace held in a box or a to-do goes no further", function()
	open_block()
	press("cmd+f", "backspace", "esc", "backspace")
	eq(get("a").trashed, nil)
end)

test("a repeating to-do says where to delete and duplicate it", function()
	local app = open_block()
	get("a")["repeat"] = {}
	wait(6)
	press("backspace")
	eq(status(app), "“a” repeats. Delete it in Things.")
	eq(get("a").trashed, nil)
	press("cmd+d")
	eq(status(app), "“a” repeats. Duplicate it in Things.")
	press("enter", "cmd+d")
	eq(status(app), "“a” repeats. Duplicate it in Things.")
	eq(find("new1"), nil)
end)

-- Restart

test("a restart keeps the open to-do, its field and its cursor", function()
	open_block({
		{ type = "to-do", id = "f", attributes = { title = "f", when = TODAY, [CHECKLIST] = { check("one") } } },
	})
	press("alt+down", "enter", "tab", "tab", "left")
	local app = restart()
	write("X")
	press("backspace")
	write("Y")
	eq(app.editor:buffer().text, "onYe", "before the first load")
	wait(2)
	press("cmd+enter")
	eq(rows_of("f"), "onYe")
	eq(get("f").trashed, nil)
end)

test("a restart keeps what is not saved", function()
	open_block()
	press("cmd+n")
	write("New")
	press("tab")
	write("note")
	local app = restart()
	eq(app.editor.title.text, "New")
	write("s")
	wait(2)
	press("cmd+enter")
	eq(get("new1").notes, "notes")
	eq(find("new2"), nil, "made once")
	eq(block.state.open, nil)
	app = restart()
	eq(app.editor, nil)
end)

test("the list undo after a restart goes back to the text from before", function()
	open_block()
	press("enter")
	write("bc")
	restart()
	wait(2)
	press("cmd+enter", "cmd+z")
	eq(get("a").title, "a")
end)

-- A command never works on a neighbour

test("duplicate and show in list work on the to-do that was open", function()
	local app = open_block()
	press("enter", "cmd+o", "cmd+d")
	eq(get("new1").title, "a")
	press("down", "enter", "cmd+r", "cmd+l")
	eq(app.state.view, "anytime")
	eq(app.state.cursor, "b")
	press("cmd+2", "cmd+n", "cmd+d")
	eq(find("new2"), nil)
	eq(status(app), "This to-do is still empty")
	eq(app.state.cursor, "c", "back where it was")
end)

test("Quick Find selects nothing in place of a to-do that is gone", function()
	local app = open_block({ { type = "to-do", id = "f", attributes = { title = "Zebra", when = TODAY } } })
	press("cmd+1", "cmd+f")
	write("zeb")
	get("f").trashed = true
	press("enter")
	eq(app.state.view, "today")
	eq(app.state.cursor, false)
	eq(status(app), "“Zebra” is not in this list")
	press("cmd+k")
	eq(get("a").completed, nil)
end)

test("a poll that takes the selected to-do away selects nothing", function()
	local app = open_block()
	press("down")
	get("b").trashed = true
	wait(6)
	press("cmd+k", "backspace", "enter")
	eq(get("a").completed, nil)
	eq(get("c").completed, nil)
	eq(get("c").trashed, nil)
	eq(app.editor, nil)
	press("down")
	eq(app.state.cursor, "c", "on from there")
	get("c").trashed = true
	wait(6)
	press("up")
	eq(app.state.cursor, "a")
end)

test("a selection of several loses only the one that is gone", function()
	open_block()
	press("shift+down", "shift+down")
	get("c").trashed = true
	wait(6)
	press("cmd+k")
	eq(get("a").completed and get("b").completed, true)
	eq(get("d").completed, nil)
end)

test("a held command stops after the to-do it was for", function()
	local app = open_block()
	press("ctrl+]", "ctrl+]")
	eq(get("a").when, "2026-12-24")
	eq(get("b").when, TODAY)
	eq(app.state.cursor, "b", "the next to-do is selected")
	wait(0.5)
	press("ctrl+]")
	eq(get("b").when, "2026-12-24")
end)

test("a to-do that leaves the list leaves the next one selected", function()
	local function open()
		local app = open_block({ { type = "project", id = "p", attributes = { title = "plan" } } })
		press("cmd+1")
		wait(1)
		return app
	end
	local app = open()
	things.items[#things.items + 1] = { type = "to-do", id = "i", attributes = { title = "i" } }
	things.items[#things.items + 1] = { type = "to-do", id = "j", attributes = { title = "j" } }
	things.items[#things.items + 1] = { type = "to-do", id = "k", attributes = { title = "k" } }
	wait(6)
	app:select("i")
	press("shift+cmd+m")
	write("plan")
	wait(1)
	press("enter", "enter")
	eq(get("i")["list-id"], "p")
	eq(app.state.cursor, "j")
	eq(app.editor, nil, "a held enter opens nothing")
	wait(0.5)
	press("alt+down", "cmd+o")
	eq(app.state.cursor, "j", "the one above at the end of the list")
end)

test("a list that is gone leaves nothing selected in the next one", function()
	local app = open_block({
		{ type = "project", id = "p", attributes = { title = "p", when = "anytime" } },
		{ type = "to-do", id = "f", attributes = { title = "f", when = "anytime", ["list-id"] = "p" } },
	})
	app:go({ type = "project", id = "p" })
	eq(app.state.cursor, "f", "the first to-do of a list")
	get("p").trashed = true
	wait(6)
	eq(app.state.view, "today")
	wait(1)
	press("backspace")
	eq(get("a").trashed, nil)
end)

test("a heading of a list that was not loaded yet comes into view", function()
	local app = open_block({
		{ type = "project", id = "p", attributes = { title = "p", when = "anytime" } },
		{ type = "heading", id = "h", attributes = { title = "h", ["list-id"] = "p" } },
	})
	local during = tools.GetSettings
	tools.GetSettings = function()
		app.follow = false
		return {}
	end
	app:go({ type = "project", id = "p" }, "h")
	tools.GetSettings = during
	eq(app.state.cursor, "h")
	eq(app.follow, true)
end)

-- Saving

test("a save that fails comes again, and says so until it worked", function()
	local app = open_block()
	press("enter")
	things.refuses = "CreateOrUpdateItems"
	write("b")
	wait(1)
	eq(status(app), "Not saved: refused")
	wait(20)
	eq(status(app), "Not saved: refused")
	things.refuses = nil
	wait(120)
	eq(get("a").title, "ab")
	eq(status(app), nil)
end)

test("closing a to-do that can't be saved keeps trying", function()
	local app = open_block()
	press("enter")
	write("b")
	things.refuses = "CreateOrUpdateItems"
	press("cmd+enter")
	eq(status(app), "Not saved, esc discards it: refused")
	things.refuses = nil
	wait(20)
	eq(get("a").title, "ab")
	things.refuses = "CreateOrUpdateItems"
	write("c")
	press("esc")
	wait(1)
	press("esc")
	eq(app.editor, nil)
	eq(status(app), nil)
end)

test("the reason stays for as long as nothing loads", function()
	local app = open_block()
	things.hangs = true
	wait(20)
	for _ = 1, 60 do
		wait(1)
		eq(status(app), "Things did not answer")
	end
	things.hangs = false
	wait(130)
	eq(status(app), nil)
end)

test("discarding while Things hangs costs one more try", function()
	local app = open_block()
	press("cmd+n")
	write("b")
	things.hangs = true
	press("esc")
	local sessions = things.sessions
	wait(2)
	press("esc")
	eq(things.sessions - sessions, 1)
	eq(app.editor, nil)
	eq(block.state.open, nil)
end)

test("an esc that waited behind a slow save discards nothing", function()
	local app = open_block()
	press("enter")
	write("b")
	things.hangs = true
	local sessions = things.sessions
	press("esc", "esc", "esc")
	eq(things.sessions - sessions, 1, "nor does it ask Things again")
	eq(app.editor.title.text, "ab")
	eq(status(app), "Not saved, esc discards it: Things did not answer")
	wait(2)
	press("esc")
	eq(app.editor, nil)
end)

test("an esc that waited behind another slow key discards nothing", function()
	local app = open_block()
	press("enter")
	write("b")
	things.hangs = true
	press("esc", "cmd+t", "esc")
	eq(app.editor and app.editor.title.text, "ab")
	wait(2)
	press("esc")
	eq(app.editor, nil)
end)

test("a warning ends with the save that worked", function()
	local app = open_block({
		{ type = "to-do", id = "f", attributes = { title = "f", when = TODAY, [CHECKLIST] = { check("one") } } },
	})
	press("alt+down", "enter")
	write("b")
	things.refuses = "CreateOrUpdateItems"
	press("esc")
	things.refuses = nil
	wait(20)
	eq(get("f").title, "fb")
	press("tab", "tab", "cmd+k")
	things.refuses = "CreateOrUpdateItems"
	press("esc")
	eq(status(app), "Not saved, esc discards it: refused")
	assert(app.editor)
end)

test("a save shows in the state for a restart", function()
	open_block()
	press("cmd+n")
	write("b")
	local kept = 0
	local keep = App.keep
	App.keep = function(self)
		kept = kept + 1
		keep(self)
	end
	wait(1)
	App.keep = keep
	eq(kept, 1)
	eq(block.state.open.edit.id, "new1")
end)

test("typing while Things hangs waits for the next try", function()
	open_block()
	press("enter")
	things.hangs = true
	write("b")
	wait(1)
	local sessions = things.sessions
	for _ = 1, 4 do
		write("c")
		wait(1)
	end
	eq(things.sessions, sessions)
	things.hangs = nil
	wait(120)
	eq(get("a").title, "abcccc")
end)

test("polls come later after each failure, and at once after a success", function()
	local app = open_block()
	things.hangs = true
	local sessions = things.sessions
	wait(300)
	assert(things.sessions - sessions <= 7, things.sessions - sessions .. " tries in five minutes")
	sessions = things.sessions
	press("cmd+1")
	eq(things.sessions - sessions, 1, "a list costs one timeout")
	press("cmd+2", "cmd+k")
	eq(things.sessions - sessions, 3, "and so does a change")
	things.hangs = nil
	press("cmd+2")
	sessions = things.sessions
	wait(20)
	assert(things.sessions - sessions >= 3)
	eq(status(app), nil)
end)

-- Checklists

test("a checklist takes 100 items", function()
	local app = open_block()
	press("shift+cmd+c")
	keys.paste(app, ("line\n"):rep(120))
	eq(#app.editor:checklist(), 100)
	eq(status(app), "A checklist holds 100 items, left out: 20")
	press("enter")
	eq(#app.editor:checklist(), 100)
	press("left", "left", "enter")
	eq(app.editor:buffer().text, "line", "an item is not split either")
	press("cmd+enter")
	eq(#get("a")[CHECKLIST], 100)
end)

test("Quick Find finds a to-do that is done but not logged", function()
	local app = open_block({
		{ type = "to-do", id = "f", attributes = { title = "Zebra", when = TODAY, completed = true } },
		{ type = "to-do", id = "g", attributes = { title = "Yak", completed = true } },
	})
	for name, place in pairs({ zeb = { "today", "f" }, yak = { "inbox", "g" } }) do
		press("cmd+f")
		write(name)
		press("enter")
		eq(app.state.view, place[1])
		eq(app.state.cursor, place[2])
	end
end)

test("a logged to-do is in the Logbook", function()
	local app =
		open_block({ { type = "to-do", id = "f", attributes = { title = "f", when = "old", completed = true } } })
	local list = in_list
	in_list = function(item, name)
		return list(item, name) or name == "logbook" and item.id == "f"
	end
	press("cmd+6", "cmd+l")
	in_list = list
	eq(app.state.view, "logbook")
	eq(app.state.cursor, "f")
end)

test("a checklist item that is deleted elsewhere", function()
	local app = open_block({
		{
			type = "to-do",
			id = "f",
			attributes = {
				title = "f",
				when = TODAY,
				notes = "note",
				[CHECKLIST] = { check("one"), check("two"), check("three") },
			},
		},
	})
	press("alt+down", "enter", "tab", "tab", "down")
	eq(app.editor:buffer().text, "two")
	table.remove(get("f")[CHECKLIST], 2)
	press("cmd+up")
	wait(1)
	press("cmd+backspace")
	wait(1)
	eq(rows_of("f"), "one three")
	press("cmd+enter")
	eq(rows_of("f"), "one three")
	eq(get("f").notes, "note")
end)

-- Dates and questions

test("a reminder keeps the day of each to-do", function()
	open_block({ { type = "to-do", id = "f", attributes = { title = "f", when = "2026-12-28" } } })
	get("b").when = "2026-12-29"
	get("c").when = "evening"
	press("cmd+3")
	press("cmd+a", "cmd+s")
	local app = block.cache.app
	app.overlay.stop = "reminder"
	press("enter")
	write("20:00")
	press("enter")
	eq(get("b").when, "2026-12-29@20:00")
	eq(get("f").when, "2026-12-28@20:00")
	press("cmd+z")
	eq(get("b").when .. " " .. get("f").when, "2026-12-29 2026-12-28", "one step")
	press("cmd+2", "cmd+a", "cmd+s")
	app.overlay.stop = "reminder"
	press("enter")
	write("8am")
	press("enter")
	eq(get("a").when, TODAY .. "@08:00")
	eq(get("c").when, TODAY .. "@08:00", "this evening has no 8am")
	get("c").when = "evening"
	wait(6)
	press("cmd+a", "cmd+s")
	app.overlay.stop = "reminder"
	press("enter")
	write("8pm")
	press("enter")
	eq(get("a").when .. " " .. get("c").when, TODAY .. "@20:00 evening@20:00")
end)

test("a deadline starts today", function()
	open_block()
	press("ctrl+,")
	eq(get("a").deadline, TODAY)
	press("ctrl+shift+.", "ctrl+,")
	eq(get("a").deadline, "2026-12-29")
end)

test("a question counts to-dos and projects", function()
	local app = open_block({
		{ type = "project", id = "p", attributes = { title = "p", when = "someday" } },
		{ type = "to-do", id = "f", attributes = { title = "f", when = "someday" } },
		{ type = "to-do", id = "g", attributes = { title = "g", when = "someday" } },
	})
	local list = in_list
	in_list = function(item, name)
		return list(item, name) or name == "someday" and item.id == "p"
	end
	press("cmd+5", "cmd+a", "backspace")
	eq(app.overlay.label, "Delete 2 to-dos and 1 project?")
	press("esc", "cmd+k")
	eq(app.overlay.label, "Complete 2 to-dos and 1 project?")
	in_list = list
end)

test("a click beside or on an icon ticks, and one on the title only selects", function()
	local app = open_block()
	local function click(column, row)
		app:mouse({ kind = "press", button = "left", x = app.list_x + column, y = row })
		draw()
	end
	local first
	for y, row in pairs(app.hits.list) do
		first = row.key == "a" and y or first
	end
	click(6, first + 1)
	eq(app.state.cursor, "b")
	eq(get("b").completed, nil)
	click(5, first)
	eq(get("a").completed, true)
	click(2, first + 2)
	eq(get("c").completed, true)
end)

test("a new block opens on its project, or on the list viewed last in its session", function()
	local function project(id, title, attributes)
		attributes = attributes or {}
		attributes.title = title
		return { type = "project", id = id, attributes = attributes }
	end
	local projects = {
		project("done", "shop", { completed = true }),
		project("shop", "shop"),
	}
	local function opens(options)
		local view = open_block(projects, options).state.view
		return type(view) == "table" and view.id or view
	end
	eq(opens({ session = "s1", project = "shop" }), "shop")
	eq(opens({ session = "s4", project = "Shop" }), "today", "only the exact name")
	eq(opens({ session = "s2", project = "nothing" }), "today")
	press("cmd+1")
	eq(opens({ session = "s2", project = "nothing" }), "inbox", "viewed last")
	eq(opens({ session = "s2" }), "inbox")
	eq(opens({ session = "s3" }), "today", "another session")
	eq(opens({ session = "s2", project = "shop" }), "shop", "the project wins")
	local app = start({ view = "someday" }, { session = "s2", project = "shop" })
	wait(2)
	eq(app.state.view, "someday", "a plugin restart keeps the list")
end)

test("a change shows after one session, and a pause after several loads the rest once", function()
	local app = open_block()
	local sessions = things.sessions
	press("cmd+k")
	eq(things.sessions - sessions, 1)
	eq(app.rows[rows.index(app.rows, "a")].dim, true)
	press("down", "cmd+k", "down", "cmd+k")
	eq(things.sessions - sessions, 3)
	eq(get("b").completed and get("c").completed, true)
	wait(0.9)
	eq(things.sessions - sessions, 4, "one full load")
end)

test("a to-do that leaves the list is gone before the next key", function()
	local app = open_block()
	press("cmd+r", "cmd+r")
	eq(get("a").when, "anytime")
	eq(rows.index(app.rows, "a"), nil)
	eq(get("b").when .. get("c").when, TODAY .. TODAY, "the second key changes nothing")
	press("backspace")
	eq(rows.index(app.rows, "b"), nil)
	eq(app.state.cursor, "c")
	press("cmd+z")
	eq(app.state.cursor, "b", "undo follows at once")
end)

test("a star comes and goes with the change", function()
	local app = open_block({
		{ type = "project", id = "p", attributes = { title = "p" } },
		{ type = "to-do", id = "f", attributes = { title = "f", when = "anytime", ["list-id"] = "p" } },
	}, { project = "p" })
	local function star()
		return app.rows[rows.index(app.rows, "f")].star
	end
	eq(star(), false)
	press("cmd+t")
	eq(star(), "today")
	press("cmd+e")
	eq(star(), "evening")
	press("cmd+r")
	eq(star(), false)
end)

test("a change is saved, also when the list can't be read after it", function()
	local app = open_block()
	local save = tools.CreateOrUpdateItems
	tools.CreateOrUpdateItems = function(args)
		things.refuses = "GetListContents"
		return save(args)
	end
	press("cmd+e")
	tools.CreateOrUpdateItems, things.refuses = save, nil
	eq(get("a").when, "evening")
	wait(9)
	eq(app.snapshot.items[1].attributes.when, "evening")
	press("cmd+z")
	eq(get("a").when, TODAY)
end)

local function shown(app)
	local ids = {}
	for _, row in ipairs(app.rows) do
		ids[#ids + 1] = row.item and row.item.id
	end
	return table.concat(ids)
end

local function stored()
	local ids = {}
	for _, item in ipairs(things.items) do
		ids[#ids + 1] = in_list(item, "today") and item.id or nil
	end
	return table.concat(ids)
end

test("a held cmd+down moves at once and is saved once", function()
	local app = open_block()
	local sessions = things.sessions
	for i = 1, 40 do
		press("cmd+down")
		eq(shown(app), ({ "bacd", "bcad", "bcda" })[math.min(i, 3)])
	end
	press("cmd+up")
	eq(shown(app) .. stored(), "bcadabcd")
	eq(app.state.cursor, "a")
	eq(things.sessions, sessions)
	wait(0.4)
	eq(shown(app) .. stored(), "bcadbcad")
	eq(things.sessions - sessions .. " " .. things.moves, "1 1")
	press("cmd+z")
	eq(shown(app) .. stored(), "abcdabcd", "one undo for the whole way")
end)

test("a move back to the start saves nothing", function()
	local app = open_block()
	press("cmd+down", "cmd+up")
	wait(0.4)
	eq(shown(app), "abcd")
	eq(things.moves, nil)
end)

test("several to-dos move as one", function()
	local app = open_block()
	press("shift+down", "cmd+down")
	eq(shown(app), "cabd")
	wait(0.4)
	eq(stored(), "cabd")
end)

test("cmd+z during a move takes back only the move", function()
	local app = open_block()
	press("cmd+e")
	wait(2)
	press("up", "cmd+up")
	eq(shown(app), "bdca")
	eq(keys.press(app, { key = "cmd+z" }), true)
	eq(things.moves, nil)
	eq(get("a").when, "evening")
	eq(shown(app), "bcda")
	press("cmd+z")
	eq(get("a").when, TODAY)
end)

test("another key, a click and closing save a move first", function()
	open_block()
	press("cmd+down", "cmd+k")
	eq(stored(), "bacd")
	eq(get("a").completed, true)
	local app = open_block()
	press("cmd+down", "down")
	eq(stored() .. app.state.cursor, "bacdc")
	app = open_block()
	press("cmd+down")
	app:close()
	eq(stored(), "bacd")
end)

test("a to-do that is added during a move keeps its place", function()
	open_block()
	press("cmd+down")
	table.insert(things.items, 3, { type = "to-do", id = "x", attributes = { title = "x", when = TODAY } })
	wait(0.4)
	eq(stored(), "baxcd")
end)

test("a refused move consumes cmd+k without completing the to-do", function()
	local app = open_block()
	things.refuses = "ReorderItems"
	press("cmd+down")
	eq(keys.press(app, { key = "cmd+k" }), true)
	eq(status(app), "refused")
	eq(get("a").completed, nil)
end)

test("a move that Things refuses goes back", function()
	local app = open_block()
	things.refuses = "ReorderItems"
	press("cmd+down", "backspace")
	eq(shown(app), "abcd")
	eq(status(app), "refused")
	eq(get("a").trashed, nil, "the key behind it does nothing")
	things.refuses = nil
	things.hangs = true
	press("cmd+down")
	eq(shown(app), "bacd")
	wait(0.4)
	eq(shown(app), "abcd")
end)

test("cmd+n and space make a to-do in the section of the selected one", function()
	local settings = tools.GetSettings
	tools.GetSettings = function()
		return { groupTodayByList = true }
	end
	local function made(view, cursor, key)
		local app = open_block({
			{ type = "project", id = "p", attributes = { title = "p" } },
			{ type = "to-do", id = "f", attributes = { title = "f", when = TODAY, ["list-id"] = "p" } },
			{ type = "to-do", id = "u", attributes = { title = "u", when = "2026-12-26" } },
			{ type = "to-do", id = "s", attributes = { title = "s", when = "someday", ["list-id"] = "p" } },
			{ type = "to-do", id = "l", attributes = { title = "l", when = "anytime", deadline = "2026-12-28" } },
		})
		press(view)
		wait(1)
		app:select(cursor)
		press(key)
		write("n")
		press("esc")
		local new = get("new1")
		eq(new.title, "n")
		return new.when .. " " .. (new["list-id"] or "-")
	end
	for _, key in ipairs({ "cmd+n", "space" }) do
		eq(made("cmd+2", "f", key), TODAY .. " p")
		eq(made("cmd+2", "a", key), TODAY .. " -")
		eq(made("cmd+3", "u", key), "2026-12-26 -")
		eq(made("cmd+3", "l", key), "2026-12-28 -", "the day of a deadline")
		eq(made("cmd+5", "s", key), "someday p")
	end
	tools.GetSettings = settings
end)

test("an empty heading is deleted at once, and one with to-dos asks", function()
	local app = open_block({
		{ type = "project", id = "p", attributes = { title = "p" } },
		{ type = "to-do", id = "f", attributes = { title = "f", when = "anytime", ["list-id"] = "p" } },
		{ type = "heading", id = "h", attributes = { title = "empty", ["list-id"] = "p" } },
		{ type = "heading", id = "g", attributes = { title = "full", ["list-id"] = "p" } },
		{
			type = "to-do",
			id = "i",
			attributes = { title = "i", when = "anytime", ["list-id"] = "p", ["heading-id"] = "g" },
		},
	}, { project = "p" })
	app:select("h")
	press("backspace")
	eq(app.overlay, nil)
	eq(find("h"), nil)
	eq(rows.index(app.rows, "h"), nil)
	eq(status(app), "The heading is deleted, which can’t be undone")
	wait(0.5)
	app:select("g")
	press("backspace")
	eq(app.overlay.text, "Its to-do stays in the project. This cannot be undone.")
	press("esc")
	eq(find("g") ~= nil, true)
	wait(0.5)
	press("backspace", "enter")
	eq(find("g"), nil)
	eq(get("i")["list-id"], "p")
	eq(rows.index(app.rows, "i") ~= nil, true)
end)

test("the full load waits for a box to close", function()
	local app = open_block()
	press("cmd+e", "cmd+s")
	local snapshot = app.snapshot
	wait(0.9)
	eq(app.snapshot, snapshot)
	press("esc")
	wait(0.9)
	assert(app.snapshot ~= snapshot)
end)

test("the footer follows the open box and gives errors the whole row", function()
	local app = open_block()
	eq(draw().shortcuts[2].label, "open")
	press("cmd+s")
	local hints = draw().shortcuts
	eq(hints[1].key, "type")
	eq(hints[2].label, "set")
	eq(hints[3].label, "cancel")
	local example = hints[1].priority or 0
	assert(hints[2].priority > example and hints[3].priority > example)
	app:say("Not saved", true)
	local footer = draw()
	eq(footer.text, "Not saved")
	eq(footer.shortcuts, nil)
end)

test("every size can be drawn", function()
	open_block({
		{
			type = "to-do",
			id = "f",
			attributes = { title = "f", when = TODAY, notes = "n", [CHECKLIST] = { check("one") } },
		},
	})
	for _, columns in ipairs({ 1, 4, 8, 12, 20, 48, 59, 80, 200 }) do
		for _, lines in ipairs({ 1, 2, 5, 19, 28 }) do
			size = { columns, lines }
			wait(6)
			press("alt+down", "enter", "tab", "tab", "cmd+s", "esc", "shift+cmd+t", "esc", "esc", "f1", "esc")
			press("ctrl+alt+cmd+down", "cmd+s", "esc", "cmd+2")
			write("ab long text")
			press("esc")
		end
	end
	size = { 96, 28 }
end)

test("a shortcut with shift works by its character too", function()
	local app = open_block()
	for key, kind in pairs({ ["cmd+D"] = "shift+cmd+d", ["cmd+T"] = "shift+cmd+t", ["shift+cmd+M"] = "shift+cmd+m" }) do
		press(kind)
		local title = assert(app.overlay, kind).title
		press("esc", key)
		eq(assert(app.overlay, key).title, title, key)
		press("esc")
	end
	press("ctrl+,", "ctrl+>")
	eq(get("a").deadline, "2026-12-30")
	press("ctrl+shift+<")
	eq(get("a").deadline, TODAY)
	press("ctrl+}")
	eq(get("a").when, "2026-12-30")
end)

local failed = 0
for _, case in ipairs(tests) do
	local ok, err = xpcall(case.fn, debug.traceback)
	if not ok then
		failed = failed + 1
		print("FAILED " .. case.name .. "\n  " .. err)
	end
end
print("app: " .. #tests - failed .. " of " .. #tests .. " passed")
assert(failed == 0)
