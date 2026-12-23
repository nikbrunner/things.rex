-- An editor buffer for titles, checklist items and notes, and the UTF-8 it needs.
-- It runs in plain Lua 5.1, so display widths come from the caller.
local M = {}

-- Letters that fold to a base letter, for matching.
local BASES = {
	a = "àáâãäåāăąǎÀÁÂÃÄÅĀĂĄǍ",
	ae = "æÆ",
	c = "çćĉċčÇĆĈĊČ",
	d = "ďđðĎĐÐ",
	e = "èéêëēĕėęěÈÉÊËĒĔĖĘĚ",
	g = "ĝğġģĜĞĠĢ",
	h = "ĥħĤĦ",
	i = "ìíîïĩīĭįıǐÌÍÎÏĨĪĬĮİǏ",
	j = "ĵĴ",
	k = "ķĶ",
	l = "ĺļľŀłĹĻĽĿŁ",
	n = "ñńņňÑŃŅŇ",
	o = "òóôõöøōŏőǒÒÓÔÕÖØŌŎŐǑ",
	oe = "œŒ",
	r = "ŕŗřŔŖŘ",
	s = "śŝşšșŚŜŞŠȘ",
	ss = "ßẞ",
	t = "ţťŧțŢŤŦȚ",
	th = "þÞ",
	u = "ùúûüũūŭůűųǔÙÚÛÜŨŪŬŮŰŲǓ",
	w = "ŵŴ",
	y = "ýÿŷÝŶŸ",
	z = "źżžŹŻŽ",
	["'"] = "‘’",
	['"'] = "“”„",
}
local FOLD = {}
for base, letters in pairs(BASES) do
	for letter in letters:gmatch("[\192-\255][\128-\191]+") do
		FOLD[letter] = base
	end
end

-- Code points that belong to the character before them.
local EXTENDERS = {
	{ 0x300, 0x36F },
	{ 0x1AB0, 0x1AFF },
	{ 0x1DC0, 0x1DFF },
	{ 0x200D, 0x200D },
	{ 0x20D0, 0x20FF },
	{ 0xFE00, 0xFE0F },
	{ 0xFE20, 0xFE2F },
	{ 0x1F3FB, 0x1F3FF },
	{ 0xE0020, 0xE007F },
}
local JOINER = 0x200D

local function extends(code)
	for _, range in ipairs(EXTENDERS) do
		if code >= range[1] and code <= range[2] then
			return true
		end
	end
	return false
end

local function is_flag(code)
	return code >= 0x1F1E6 and code <= 0x1F1FF
end

-- The code point at byte i and where the next one starts. A broken byte counts
-- as a character of its own.
local function decode(s, i)
	local byte = s:byte(i)
	local size = byte >= 240 and 4 or byte >= 224 and 3 or byte >= 192 and 2 or 1
	if size == 1 then
		return byte, i + 1
	end
	local code = byte % 2 ^ (7 - size)
	for k = i + 1, i + size - 1 do
		local rest = s:byte(k)
		if not rest or rest < 128 or rest > 191 then
			return byte, i + 1
		end
		code = code * 64 + rest - 128
	end
	return code, i + size
end

-- Where the unit after byte offset `pos` ends: a character with its combining
-- marks, a joined emoji, a flag.
local function unit_end(s, pos)
	local code, i = decode(s, pos + 1)
	local flag = is_flag(code)
	while code ~= 10 and i <= #s do
		local after, k = decode(s, i)
		local pair = flag and is_flag(after)
		if after == 10 or not (pair or extends(after) or code == JOINER) then
			break
		end
		flag = flag and not pair
		code, i = after, k
	end
	return i - 1
end

local function line_start(s, pos)
	return (s:sub(1, pos):match("^.*\n()") or 1) - 1
end

local function line_end(s, pos)
	return (s:find("\n", pos + 1, true) or #s + 1) - 1
end

-- The unit boundaries before `pos` and at or after it.
local function around(s, pos)
	local at = line_start(s, pos)
	local before = math.max(at - 1, 0)
	while at < pos do
		before, at = at, unit_end(s, at)
	end
	return before, at
end

local function next_unit(s, pos)
	return pos < #s and unit_end(s, pos) or pos
end

local function previous_unit(s, pos)
	return (around(s, pos))
end

-- Lower case without accents, plus the first and last byte in `s` behind each
-- byte of the result.
function M.fold(s)
	local parts, starts, stops = {}, {}, {}
	local i = 1
	while i <= #s do
		local code, after = decode(s, i)
		if code >= 0x300 and code <= 0x36F then
			if #stops > 0 then
				stops[#stops] = after - 1
			end
		else
			local char = s:sub(i, after - 1)
			local base = FOLD[char] or #char == 1 and char:lower() or char
			parts[#parts + 1] = base
			for _ = 1, #base do
				starts[#starts + 1] = i
				stops[#stops + 1] = after - 1
			end
		end
		i = after
	end
	return table.concat(parts), starts, stops
end

local Buffer = {}
Buffer.__index = Buffer

-- `cursor` is the number of bytes before it. It starts at the end.
function M.new(text, multiline)
	return setmetatable({ text = text, cursor = #text, multiline = multiline }, Buffer)
end

local function move(self, pos)
	self.cursor = pos
	self.column = nil
end

local function remove(self, from, to)
	move(self, from)
	if from == to then
		return false
	end
	self.text = self.text:sub(1, from) .. self.text:sub(to + 1)
	return true
end

-- The edits return whether the text changed.
function Buffer:insert(s)
	s = s:gsub("\r\n?", "\n")
	if not self.multiline then
		s = s:gsub("%s*\n%s*$", ""):gsub("%s*\n%s*", " "):gsub("\t", " ")
	end
	s = s:gsub("%c", function(char)
		return (char == "\n" or char == "\t") and char or ""
	end)
	local pos = self.cursor
	self.text = self.text:sub(1, pos) .. s .. self.text:sub(pos + 1)
	move(self, select(2, around(self.text, pos + #s)))
	return s ~= ""
end

function Buffer:backspace()
	return remove(self, previous_unit(self.text, self.cursor), self.cursor)
end

function Buffer:delete()
	return remove(self, self.cursor, next_unit(self.text, self.cursor))
end

function Buffer:delete_to_end()
	return remove(self, self.cursor, #self.text)
end

function Buffer:left()
	move(self, previous_unit(self.text, self.cursor))
end

function Buffer:right()
	move(self, next_unit(self.text, self.cursor))
end

local function word_edge(self, step)
	local pos, inside = self.cursor, false
	while true do
		local after = step(self.text, pos)
		if after == pos then
			return pos
		end
		local is_word = self.text:find("^[%w_\128-\255]", math.min(after, pos) + 1) ~= nil
		if inside and not is_word then
			return pos
		end
		inside = inside or is_word
		pos = after
	end
end

function Buffer:word_left()
	move(self, word_edge(self, previous_unit))
end

function Buffer:word_right()
	move(self, word_edge(self, next_unit))
end

function Buffer:line_start()
	move(self, line_start(self.text, self.cursor))
end

function Buffer:line_end()
	move(self, line_end(self.text, self.cursor))
end

function Buffer:delete_word()
	return remove(self, word_edge(self, previous_unit), self.cursor)
end

function Buffer:delete_to_line_start()
	local from = line_start(self.text, self.cursor)
	if from == self.cursor then
		return self:backspace()
	end
	return remove(self, from, self.cursor)
end

local function count_units(s)
	local pos, count = 0, 0
	while pos < #s do
		pos, count = unit_end(s, pos), count + 1
	end
	return count
end

-- The wrapped lines as byte offsets. Spaces hang at the end of a line, so every
-- byte belongs to a line.
local function wrap(s, width, width_fn)
	local lines, from = {}, 0
	while true do
		local stop = line_end(s, from)
		local pos, cells, gap = from, 0, nil
		while pos < stop do
			local after = unit_end(s, pos)
			local unit = s:sub(pos + 1, after)
			local space = unit == " " or unit == "\t"
			cells = cells + width_fn(unit)
			if cells > width and not space and pos > from then
				pos = gap or pos
				lines[#lines + 1] = { from = from, to = pos, soft = true }
				from, cells, gap = pos, 0, nil
			else
				pos = after
				gap = space and pos or gap
			end
		end
		lines[#lines + 1] = { from = from, to = stop }
		if stop >= #s then
			return lines
		end
		from = stop + 1
	end
end

-- A cursor at a soft wrap stands at the start of the lower line.
local function locate(self, lines, width, width_fn)
	local row = #lines
	while lines[row].from > self.cursor do
		row = row - 1
	end
	local cells = width_fn(self.text:sub(lines[row].from + 1, self.cursor))
	return row, math.min(cells, width) + 1
end

-- The wrapped lines, then the cursor's row and column. The column goes up to
-- width + 1, after a line that is full. `width_fn(s)` returns the cells of a
-- string; without it every character is one cell.
function Buffer:layout(width, width_fn)
	width_fn = width_fn or count_units
	local lines = wrap(self.text, width, width_fn)
	local row, column = locate(self, lines, width, width_fn)
	local texts = {}
	for i, line in ipairs(lines) do
		texts[i] = self.text:sub(line.from + 1, line.to):gsub("%s+$", "")
	end
	return texts, row, column
end

local function vertical(self, delta, width, width_fn)
	width_fn = width_fn or count_units
	local lines = wrap(self.text, width, width_fn)
	local row, column = locate(self, lines, width, width_fn)
	local line = lines[row + delta]
	if not line then
		return false
	end
	column = self.column or column
	local pos = line.from
	while pos < line.to do
		local after = unit_end(self.text, pos)
		if width_fn(self.text:sub(line.from + 1, after)) >= column or line.soft and after == line.to then
			break
		end
		pos = after
	end
	self.cursor, self.column = pos, column
	return true
end

-- Both return false on the first or last line, where the caller moves on to the
-- next field.
function Buffer:up(width, width_fn)
	return vertical(self, -1, width, width_fn)
end

function Buffer:down(width, width_fn)
	return vertical(self, 1, width, width_fn)
end

-- Undo

local PAUSE_SECONDS = 1

local History = {}
History.__index = History

-- The steps to undo and to redo, for one text or for several that share a cmd+Z. A step is
-- a list of changes: { buffer, from, to } here, and the owner can add kinds of its own.
function M.history()
	return setmetatable({ done = {}, undone = {} }, History)
end

function History:add(change)
	local step = self.step
	if not step or #step == 0 then
		step = step or {}
		self.done[#self.done + 1] = step
	end
	step[#step + 1] = change
	self.undone, self.typing = {}, nil
end

-- Runs an edit of a buffer. Typing goes on in the last step, and so does deleting, until a
-- pause or until the cursor went somewhere else.
function History:edit(buffer, now, method, ...)
	local from = { text = buffer.text, cursor = buffer.cursor }
	if not buffer[method](buffer, ...) then
		return false
	end
	local to = { text = buffer.text, cursor = buffer.cursor }
	local typing, inserts = self.typing, method == "insert"
	if
		typing
		and typing.buffer == buffer
		and typing.inserts == inserts
		and now - typing.at < PAUSE_SECONDS
		and typing.to.text == from.text
		and typing.to.cursor == from.cursor
	then
		typing.to, typing.at = to, now
		return true
	end
	local change = { buffer = buffer, inserts = inserts, at = now, from = from, to = to }
	self:add(change)
	self.typing = change
	return true
end

-- Everything fn changes is one step.
function History:together(fn)
	self.step, self.typing = {}, nil
	fn()
	self.step, self.typing = nil, nil
end

-- Takes a change back with "from" and brings it again with "to". A text that became another
-- one since then stays as it is.
function M.apply(change, side)
	local buffer = change.buffer
	if buffer.text ~= change[side == "from" and "to" or "from"].text then
		return false
	end
	buffer.text = change[side].text
	move(buffer, change[side].cursor)
	return true
end

-- apply(change, side) returns whether it did something. A step that did nothing is dropped.
local function turn(self, steps, others, side, apply)
	self.typing = nil
	while #steps > 0 do
		local step, done = table.remove(steps), false
		for i = 1, #step do
			done = apply(step[side == "from" and #step + 1 - i or i], side) or done
		end
		if done then
			others[#others + 1] = step
			return true
		end
	end
	return false
end

function History:undo(apply)
	return turn(self, self.done, self.undone, "from", apply)
end

function History:redo(apply)
	return turn(self, self.undone, self.done, "to", apply)
end

return M
