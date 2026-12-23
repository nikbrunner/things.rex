package.path = "lua/?.lua;" .. package.path
local clock = 0
rex = {
	text = {
		width = function(s)
			return select(2, s:gsub("[^\128-\191]", ""))
		end,
	},
	time = {
		monotonic = function()
			return clock
		end,
	},
}

local Editor = require("things.editor")
local Store = require("things.store")
local rows = require("things.rows")

local function eq(got, want, what)
	if got ~= want then
		error((what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2)
	end
end

local saves, closed, said
local function open(attributes, id)
	saves, closed = 0, false
	local store = Store.new({ session = function() end })
	local edit = store:open({ type = "to-do", id = id or "x", attributes = attributes })
	return Editor.new({
		list_width = 28,
		snapshot = {},
		say = function(_, message)
			said = message
		end,
		save_soon = function()
			saves = saves + 1
		end,
		close_todo = function()
			closed = true
		end,
	}, edit, id or "x")
end

local function check(title, done)
	return { type = "checklist-item", id = title, attributes = { title = title, completed = done } }
end

local function field(editor)
	return type(editor.field) == "string" and editor.field or editor:buffer().text
end

local function titles(editor)
	local result = {}
	for i, row in ipairs(editor:checklist()) do
		result[i] = (row.attributes.title or "") .. (row.attributes.completed and "*" or "")
	end
	return table.concat(result, " ")
end

-- Tab goes through title, notes and checklist, and around.
local editor = open({ title = "T", notes = "N", ["checklist-items"] = { check("a"), check("b") } })
editor:tab(1)
eq(field(editor), "notes")
editor:tab(1)
eq(field(editor), "a")
editor:tab(1)
eq(field(editor), "title")
editor:tab(-1)
eq(field(editor), "b", "backwards into the end of the checklist")
editor:tab(-1)
eq(field(editor), "notes")
editor = open({ title = "T" })
editor:tab(1)
editor:tab(1)
eq(field(editor), "title", "without a checklist")

-- Up and down keep the column, also through wrapped lines.
editor = open({ title = "abcdef", notes = "one two three four five six", ["checklist-items"] = { check("xyz") } })
editor:buffer().cursor = 2
editor:vertical(1)
eq(field(editor), "notes")
eq(editor:buffer().cursor, 2)
editor:vertical(1)
eq(editor.field, "notes", "the second line of the notes")
editor:vertical(1)
eq(field(editor), "xyz")
eq(editor:buffer().cursor, 2)
editor:vertical(1)
eq(field(editor), "xyz", "stays at the end")
editor:vertical(-1)
eq(editor:buffer().cursor, #"one two three four " + 2, "the last line of the notes")
editor:vertical(-1)
editor:vertical(-1)
eq(field(editor), "title")
eq(editor:buffer().cursor, 2)

-- Typing goes into the edit, and asks for a save.
editor = open({ title = "Soil" })
editor:insert("!")
eq(editor.edit.attributes.title, "Soil!")
eq(saves, 1)
editor:enter()
eq(closed, true, "return in the title closes")

-- Checklist
editor = open({ title = "T" })
editor:start_checklist()
editor:insert("one")
editor:enter()
editor:insert("two")
eq(titles(editor), "one two")
editor:enter()
editor:enter()
eq(field(editor), "title", "return on an empty item ends the list")
eq(titles(editor), "one two")
editor:start_checklist()
editor:paste("three\r\nfour\n")
eq(titles(editor), "one two three four", "a line each")
editor:tick()
editor:shift("top")
eq(titles(editor), "four* one two three")
editor:delete_line()
eq(titles(editor), "one two three")
eq(field(editor), "one", "the item that follows")
editor:move("line_start")
editor:move("right")
editor:enter()
eq(titles(editor), "o ne two three", "return splits an item")
editor:change("delete")
editor:change("delete")
editor:backspace()
eq(titles(editor), "o two three", "backspace removes an empty item")
eq(field(editor), "o")

-- Undo in a checklist
local function undo(count, direction)
	for _ = 1, count or 1 do
		editor:turn(direction or "undo")
		clock = clock + 5
	end
	return titles(editor) .. "|" .. field(editor)
end
editor = open({ title = "T", ["checklist-items"] = { check("one"), check("two", true) } })
editor:tab(-1)
editor:shift("up")
editor:tick()
eq(titles(editor), "two one")
eq(undo(), "two* one|two")
eq(undo(), "one two*|two")
eq(undo(1, "redo"), "two* one|two")
undo()
editor:delete_line()
eq(titles(editor), "one")
eq(undo(), "one two*|two", "with its tick")
eq(undo(1, "redo"), "one|one")
undo()
editor:move("line_start")
editor:move("right")
editor:enter()
editor:insert("-")
eq(titles(editor), "one t* -wo", "the new item is open")
eq(undo(), "one t* wo|wo")
eq(undo(), "one two*|two", "a split is one step")
eq(undo(2, "redo"), "one t* -wo|-wo")
editor = open({ title = "T" })
editor:start_checklist()
editor:paste("a\nb\nc")
editor:enter()
editor:enter()
eq(field(editor), "title")
eq(undo(), "|", "a paste is one step, and the end of a checklist is none")
eq(undo(), "|notes")
said = nil
undo()
eq(said, "Nothing to undo")
eq(undo(2, "redo"), "a b c|c")
said = nil
undo(1, "redo")
eq(said, "Nothing to redo")
eq(undo(2), "|notes")
editor:start_checklist()
editor:insert("x")
editor.edit.attributes["checklist-items"] = {}
editor:refresh()
said = nil
undo()
eq(said, "Nothing to undo", "an item that is deleted elsewhere stays away")

-- An item that comes back finds room for 100.
editor = open({ title = "T" })
editor:start_checklist()
editor:paste(("a\n"):rep(100))
editor:delete_line()
editor.edit:add_check("from elsewhere")
said = nil
editor:turn("undo")
eq(#editor:checklist(), 100)
eq(said, "A checklist holds 100 items")

-- A load brings other values in, with the spaces at their end.
editor = open({ title = "Order " })
editor.edit.attributes = { title = "Order" }
editor:refresh()
eq(editor.title.text, "Order")
editor.edit.attributes = { title = "Größe" }
editor.title.cursor = 3
editor:refresh()
eq(editor.title.text, "Größe")
eq(editor.title.cursor, 4, "never inside a character")
editor = open({ title = "T", ["checklist-items"] = { check("a") } })
editor:tab(-1)
editor.edit.attributes = { title = "T" }
editor:refresh()
eq(field(editor), "notes", "the item with the cursor is gone")

-- Its place in the list
local function place(id, items, after)
	local list = { { kind = "title" }, { kind = "blank" } }
	for _, item in ipairs(items) do
		list[#list + 1] = item
	end
	local at_edit = open({ title = "T" }, id)
	at_edit.edit.id, at_edit.after = id, after
	at_edit:place(rows.number(list))
	local result = {}
	for i = 3, #list do
		result[#result + 1] = list[i].kind == "open" and "[]" or list[i].item and list[i].item.id or list[i].kind
	end
	return table.concat(result, " "), at_edit
end
local function todo(id)
	return { kind = "todo", item = { id = id }, selectable = true }
end
eq(place("b", { todo("a"), todo("b"), todo("c") }), "a [] c", "in its own row")
eq(place(nil, { todo("a"), todo("b") }), "[] a b", "a new one on top")
eq(place(nil, { todo("a"), todo("b") }, "a"), "a [] b", "or below another")
eq(place(nil, { { kind = "day" }, todo("a") }), "day [] a", "under the first day")
local heading = { kind = "heading", item = { id = "h" }, selectable = true }
eq(place(nil, { heading, { kind = "rule" }, todo("a") }, "h"), "h rule [] a", "below the line of a heading")
local _, moved = place("b", { todo("a"), todo("b"), todo("c") })
local without = rows.number({ { kind = "title" }, { kind = "blank" }, todo("a"), todo("c") })
moved:place(without)
eq(without[4].kind, "open", "where it was, when it left the list")

print("editor ok")
