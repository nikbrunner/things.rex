-- Spans and lines. A line is { left = spans, right = spans, rule = { from, to },
-- selected =, chosen = { x, cells }, cursor = { x, text } }, and paint puts it on a row of
-- a frame. Colours are the numbers of the terminal palette, by the roles in
-- design/brand.md.
local icons = require("things.icons")

local M = {}

local style, width = rex.tui.style, rex.text.width

-- Color 0 is dark in a light theme too, and the text on it would be as dark.
local SELECTED = style({ bg = { light = 15, dark = 0 } })
local CURSOR = style({ fg = 0, bg = 11 })
local MARGIN = 2
-- Where a title needs the room, a box this narrow leaves out the project beside it.
local NARROW = 60

-- In a light theme 7 is too pale to read, and 0 is as dark as the text. So text in 7 becomes
-- secondary, and the lines in 0 become pale.
local FOREGROUND = { [0] = { light = 7, dark = 0 }, [7] = { light = 8, dark = 7 } }

local styles = {}

function M.span(text, fg, bold)
	local key = (fg or 16) * 2 + (bold and 1 or 0)
	styles[key] = styles[key] or style({ fg = FOREGROUND[fg] or fg, bold = bold or nil })
	return styles[key](text)
end
local span = M.span

-- The text in at most `cells`, and how many bytes of it are the text itself.
function M.cut(text, cells)
	text = text:gsub("%c", " ")
	if width(text) <= cells then
		return text, #text
	elseif cells < 1 then
		return "", 0
	end
	local kept = rex.text.truncate(text, cells - 1):gsub("%s+$", "")
	return kept .. "…", #kept
end

-- Spans for a text, cut to `cells`, with the matched byte ranges in the accent colour.
function M.marked(whole, cells, ranges, fg, bold)
	local text, shown = M.cut(whole, cells)
	local spans, from = {}, 1
	for _, range in ipairs(ranges or {}) do
		local first, last = range[1], math.min(range[2], shown)
		if first <= last then
			spans[#spans + 1] = span(text:sub(from, first - 1), fg, bold)
			spans[#spans + 1] = span(text:sub(first, last), 11, true)
			from = last + 1
		end
	end
	spans[#spans + 1] = span(text:sub(from), fg, bold)
	return spans
end

local function right_of(row, line_width, compact)
	local right = row.right
	local text = right and (compact and right.short or not compact and right.text)
	if not text then
		return nil, 0
	end
	local cells = line_width
	if right.flag then
		text = icons.deadline .. icons.gap .. text
	else
		local room = line_width - 9 - width(row.text)
		if line_width < NARROW and not right.ranges and width(text) > room then
			return nil, 0
		end
		cells = math.max(math.floor(line_width / 3), room)
	end
	local color = right.urgent and 9 or 8
	local spans = M.marked(text, cells, right.ranges, color, right.urgent and right.text ~= "deadline")
	return spans, width((M.cut(text, cells)))
end

-- A to-do, project, list or match. `compact` is for the narrow pane: short deadlines, no
-- tags and no project. The title gives way before the deadline does.
function M.item(row, line_width, opts)
	local color = row.color
	if opts.selected and row.kind == "todo" and not row.dim then
		color = nil
	end
	-- The marker and the icon that every row starts with; its text begins at column 6.
	local left = { span(opts.marked and "▌" or " ", 11), " ", span(row.icon or " ", color), icons.gap }
	local right, right_width = right_of(row, line_width, opts.compact)
	local room = line_width - 5 - MARGIN - (right and right_width + 2 or 0)

	local function push(text, fg)
		left[#left + 1] = span(text, fg)
		room = room - width(text)
	end
	if row.star then
		push(icons[row.star] .. icons.gap, row.star == "evening" and 13 or 11)
	end
	if row.repeating then
		push(icons.repeating .. icons.gap, 6)
	end
	if row.date then
		push(row.date .. " ", 8)
	end

	local after = {}
	local after_width = 0
	local function push_after(text, fg)
		after[#after + 1] = span(text, fg)
		after_width = after_width + width(text)
	end
	if row.notes then
		push_after(" " .. icons.notes .. " ", 8)
	end
	if row.checklist then
		push_after(" " .. row.checklist, 8)
	end
	local title_width = width(row.text)
	for _, tag in ipairs(not opts.compact and row.tags or {}) do
		local text = " " .. icons.tag .. tag
		if title_width + after_width + width(text) <= room then
			push_after(text, 6)
		end
	end
	local fg = row.dim and 8 or row.kind == "area" and not opts.selected and 7 or nil
	local bold = opts.selected or row.kind == "area"
	for _, part in ipairs(M.marked(row.text, room - after_width, row.ranges, fg, bold)) do
		left[#left + 1] = part
	end
	for _, part in ipairs(after) do
		left[#left + 1] = part
	end
	return { left = left, right = right, right_width = right_width, selected = opts.selected }
end

function M.paint(frame, y, line)
	if line.rule then
		frame:print(line.rule[1], y, span(("─"):rep(line.rule[2] - line.rule[1] + 1), 0))
	end
	if line.left then
		frame:print(1, y, unpack(line.left))
	end
	if line.right then
		frame:print(frame.width - MARGIN - line.right_width + 1, y, unpack(line.right))
	end
	-- After the text, whose spans have no background, and before the cursor, which has one.
	if line.selected then
		frame:row(y):apply(SELECTED)
	end
	if line.chosen then
		local x, cells = line.chosen[1], line.chosen[2]
		frame:print(x, y, span("▌", 11))
		M.part(frame, x, y, cells, 1):apply(SELECTED)
	end
	if line.cursor then
		frame:print(line.cursor[1], y, CURSOR(line.cursor[2]))
	end
end

function M.part(frame, x, y, columns, lines)
	local _, part = frame:cut_left(math.max(0, x - 1))
	_, part = part:cut_top(math.max(0, y - 1))
	part = part:cut_right(math.max(0, part.width - columns))
	return (part:cut_bottom(math.max(0, part.height - lines)))
end

-- The line of a one-line input after its label, with the text cut from the left when it
-- is longer than the line.
function M.input(label, buffer, line_width)
	local before, after = buffer.text:sub(1, buffer.cursor), buffer.text:sub(buffer.cursor + 1)
	local x = 2 + (label and width(label) + 2 or 0)
	local room = line_width - x - 1
	if width(before) > room then
		before = "…" .. rex.text.truncate_left(before, math.max(0, room - 1))
	end
	local cursor = x + width(before)
	local shown = M.cut(before .. after, room + 1)
	local left = { " " }
	if label then
		left[2], left[3] = span(label, nil, true), "  "
	end
	left[#left + 1] = shown
	return { left = left, cursor = { cursor, M.under(buffer) } }
end

-- The character under the cursor.
function M.under(buffer, placeholder)
	local text, at = buffer.text, buffer.cursor + 1
	if text == "" and placeholder then
		text, at = placeholder, 1
	end
	local char = text:match("^[^\128-\191][\128-\191]*", at)
	return char and not char:find("%c") and char or " "
end

return M
