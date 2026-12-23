package.path = "lua/?.lua;" .. package.path
local text = require("things.text")

local function eq(got, want, what)
	assert(got == want, (what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

-- The text with | at the cursor.
local function show(buffer)
	return buffer.text:sub(1, buffer.cursor) .. "|" .. buffer.text:sub(buffer.cursor + 1)
end

local function at(marked, multiline)
	local cursor = marked:find("|", 1, true) - 1
	local buffer = text.new(marked:gsub("|", "", 1), multiline)
	buffer.cursor = cursor
	return buffer
end

local function wide(s)
	return s == "" and 0 or select(2, s:gsub("[^\128-\191]", "")) + select(2, s:gsub("日", ""))
end

-- fold
eq((text.fold("Übermäßig ØRE Œuvre")), "ubermassig ore oeuvre", "fold")
local folded, starts, stops = text.fold("aö̱b")
eq(folded, "aob")
eq(starts[2] .. "-" .. stops[2], "2-5", "a folded letter spans its combining marks")
eq((text.fold("o\204\136")), "o", "decomposed umlaut")
eq((text.fold("")), "")

-- insert
local buffer = text.new("")
eq(buffer:insert("Müll"), true)
eq(show(buffer), "Müll|")
eq(buffer:insert(""), false)
eq(show(at("a|d", true)), "a|d")
buffer = at("a|d", true)
buffer:insert("b\r\nc\27")
eq(show(buffer), "ab\nc|d", "pasted newlines, no control characters")
buffer = at("a |d")
buffer:insert("b\n  c\n")
eq(show(buffer), "a b c|d", "a title stays one line")

-- delete, by unit
local function edits(marked, method, want, changed)
	local b = at(marked, true)
	eq(b[method](b), changed ~= false, method .. " " .. marked)
	eq(show(b), want, method .. " " .. marked)
end
edits("ü|", "backspace", "|")
edits("ae\204\129|", "backspace", "a|")
edits("a👩‍👧|b", "backspace", "a|b")
edits("👍🏽|", "backspace", "|")
edits("🇩🇪🇦🇹|", "backspace", "🇩🇪|")
edits("a\n|b", "backspace", "a|b")
edits("|ab", "backspace", "|ab", false)
edits("|🇩🇪b", "delete", "|b")
edits("a|\nb", "delete", "a|b")
edits("ab|", "delete", "ab|", false)
edits("eins zwei |", "delete_word", "eins |")
edits("für|", "delete_word", "|")
edits("|x", "delete_word", "|x", false)
edits("a\nbc|d", "delete_to_line_start", "a\n|d")
edits("a\n|d", "delete_to_line_start", "a|d")
edits("a|bc", "delete_to_end", "a|")
edits("a|", "delete_to_end", "a|", false)

-- move
local function moves(marked, method, want)
	local b = at(marked, true)
	b[method](b)
	eq(show(b), want, method .. " " .. marked)
end
moves("ä|b", "left", "|äb")
moves("|äb", "left", "|äb")
moves("a\n|b", "left", "a|\nb")
moves("|👩‍👧b", "right", "👩‍👧|b")
moves("b|", "right", "b|")
moves("a|\nb", "right", "a\n|b")
moves("eins, zwei|", "word_left", "eins, |zwei")
moves("eins, |zwei", "word_left", "|eins, zwei")
moves("|eins, zwei", "word_right", "eins|, zwei")
moves("eins|, zwei", "word_right", "eins, zwei|")
moves("a\nb|c\nd", "line_start", "a\n|bc\nd")
moves("a\nb|c\nd", "line_end", "a\nbc|\nd")

-- layout
local function layout(marked, width, want, width_fn)
	local lines, row, col = at(marked, true):layout(width, width_fn)
	eq(table.concat(lines, "/") .. " " .. row .. ":" .. col, want, marked)
end
layout("|", 10, " 1:1")
layout("one two three|", 8, "one two/three 2:6")
layout("one two |three", 8, "one two/three 2:1")
layout("abcdefgh|", 3, "abc/def/gh 3:3")
layout("abc|", 3, "abc 1:4")
layout("abc|def", 3, "abc/def 2:1")
layout("x abcdef|", 3, "x/abc/def 3:4")
layout("abc |", 3, "abc 1:4")
layout("a\n\nb|", 9, "a//b 3:2")
layout("a\n|", 9, "a/ 2:1")
layout("日日日|", 4, "日日/日 2:3", wide)

-- up and down
local b = at("abcd\nx\nefgh|", true)
eq(b:up(10), true)
eq(show(b), "abcd\nx|\nefgh")
b:up(10)
eq(show(b), "abcd|\nx\nefgh", "the column is remembered")
eq(b:up(10), false, "nothing above")
b:left()
b:down(10)
b:down(10)
eq(show(b), "abcd\nx\nefg|h", "moving sideways sets the column anew")
eq(b:down(10), false)
b = at("one two three fo|ur", true)
b:up(9)
eq(show(b), "one two th|ree four", "through soft wraps")
b = at("abcdef|\n", true)
b:up(3)
eq(show(b), "ab|cdef\n", "stays on the wrapped line, whose end belongs to the next")

-- undo
local clock = 0
local history, one, two = text.history(), text.new(""), text.new("two")
local function type_into(buffer, s, seconds)
	for letter in s:gmatch(".") do
		clock = clock + (seconds or 0.1)
		history:edit(buffer, clock, "insert", letter)
	end
end
local function delete(buffer)
	clock = clock + 0.1
	return history:edit(buffer, clock, "backspace")
end
local function state()
	return one.text .. "|" .. two.text
end
eq(history:undo(text.apply), false, "nothing to undo")
type_into(one, "abc")
delete(one)
delete(one)
type_into(one, "d", 0.1)
type_into(one, "e", 3)
type_into(two, "!")
eq(state(), "ade|two!")
local steps = {}
while history:undo(text.apply) do
	steps[#steps + 1] = state()
end
eq(table.concat(steps, " "), "ade|two ad|two a|two abc|two |two")
steps = {}
while history:redo(text.apply) do
	steps[#steps + 1] = state()
end
eq(table.concat(steps, " "), "abc|two a|two ad|two ade|two ade|two!")
eq(two.cursor, 4)
history:undo(text.apply)
type_into(two, "?")
eq(history:redo(text.apply), false, "typing ends the redo")
one:line_start()
type_into(one, "x")
one:line_end()
type_into(one, "y")
history:undo(text.apply)
eq(one.text, "xade", "a moved cursor starts a new step")
history:together(function()
	type_into(one, "1")
	type_into(two, "2")
end)
type_into(two, "3")
history:undo(text.apply)
history:undo(text.apply)
eq(state(), "xade|two?", "one step together")
type_into(one, "z")
one.text = "changed elsewhere"
history:undo(text.apply)
eq(state(), "changed elsewhere|two", "goes on to a text that is still the same")
eq(delete(text.new("")), false)

print("text ok")
