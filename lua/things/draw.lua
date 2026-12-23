-- Everything on the screen: the sidebar, the list with the open to-do, the boxes over it,
-- the key map and the status line.
local dates = require("things.dates")
local icons = require("things.icons")
local keymap = require("things.keymap")
local lists = require("things.lists")
local paint = require("things.paint")
local rows = require("things.rows")

local span, width_of = paint.span, rex.text.width

local WIDE = 80
local SIDEBAR = 27
-- Below this a list has the short deadlines of the narrow pane, and no tags or projects.
local COMPACT = 60
local TALL = 20
local BOX = 46

local M = {}

local BLANK = {}

-- The open to-do

-- `sign` stands before the first line, with `gap` up to the text at column x.
local function field_lines(editor, field, x, look, sign, gap, placeholder)
	local buffer = editor:buffer(field)
	local texts, line, column = buffer:layout(editor:width(field), width_of)
	local lines = {}
	for i, part in ipairs(texts) do
		local left = { span("▌", 11), (" "):rep(x - 2) }
		if i == 1 and sign then
			left = { span("▌", 11), (" "):rep(x - 3 - #gap), sign, gap }
		end
		left[#left + 1] = buffer.text == "" and placeholder and span(placeholder, 8) or span(part, look[1], look[2])
		lines[i] = { left = left, selected = true }
	end
	if editor.field == field and not editor.app.overlay then
		lines[line].cursor = { x + column - 1, paint.under(buffer, placeholder) }
	end
	return lines, line
end

local WHEN = {
	Today = { icons.today, 11 },
	["This Evening"] = { icons.evening, 13 },
	Someday = { icons.someday, 3 },
	Anytime = { icons.anytime, 6 },
}

local function place_name(app, attributes)
	local index = app:index()
	local view, heading = app.state.view, index.headings[attributes["heading-id"]]
	local id = attributes["list-id"] or heading and heading.attributes["list-id"]
	if heading and type(view) == "table" and view.id == id then
		return heading.attributes.title
	end
	local place = index.projects[id] or index.areas[id]
	return place and place.attributes.title or not (id or attributes.when) and "Inbox" or nil
end

local function attribute_lines(app, width)
	local attributes, today = app.editor.edit.attributes, app.store.today()
	local parts = {}
	local function push(key, value, color, empty)
		value = value and paint.cut(value, width - 7 - width_of(key))
		parts[#parts + 1] = {
			spans = { span(key, 12, true), " ", span(value or empty, value and color or 8) },
			width = width_of(key) + 1 + width_of(value or empty),
		}
	end
	local when = dates.when_label(attributes.when, today)
	local symbol = when and (WHEN[when:match("^(%D-) %d+:%d+$") or when] or { icons.date, 1 })
	push("⌘S", when and symbol[1] .. icons.gap .. when, symbol and symbol[2], "when")
	local tags = attributes.tags or {}
	push("⇧⌘T", tags[1] and icons.tag .. table.concat(tags, " " .. icons.tag), 6, "tags")
	push(
		"⇧⌘D",
		attributes.deadline and icons.deadline .. icons.gap .. dates.long(attributes.deadline, today),
		9,
		"deadline"
	)
	local done, items = 0, app.editor:checklist()
	for _, item in ipairs(items) do
		done = done + (lists.is_done(item) and 1 or 0)
	end
	push("⇧⌘C", items[1] and done .. "/" .. #items, 12, "checklist")
	push("⇧⌘M", place_name(app, attributes), 12, "move")

	local lines, left, used = {}, nil, 0
	for _, part in ipairs(parts) do
		if not left or used + 3 + part.width > width - 1 then
			left, used = { span("▌", 11), "    " }, 5
			lines[#lines + 1] = { left = left, selected = true }
		else
			left[#left + 1], used = "   ", used + 3
		end
		for _, piece in ipairs(part.spans) do
			left[#left + 1] = piece
		end
		used = used + part.width
	end
	return lines
end

-- The lines of the open to-do and the one with the cursor.
local function card(app, width)
	local editor = app.editor
	local lines, cursor = {}, 1
	local function push(more, line, field)
		if editor.field == field then
			cursor = #lines + line
		end
		for _, entry in ipairs(more) do
			lines[#lines + 1] = entry
		end
	end
	local function push_field(field, ...)
		local more, line = field_lines(editor, field, ...)
		push(more, line, field)
	end
	local edge = { left = { span("▌", 11) }, selected = true }

	local attributes = editor.edit.attributes
	local box = lists.is_done(editor.edit) and span(attributes.canceled and icons.canceled or icons.done, 8)
		or icons.todo
	push_field("title", 6, { nil, true }, box, icons.gap, "New To-Do")
	push_field("notes", 6, { 7 }, nil, nil, "Notes")
	lines[#lines + 1] = edge
	local checklist = editor:checklist()
	for _, item in ipairs(checklist) do
		local a = item.attributes
		local ticked = lists.is_done(item)
		local sign = ticked and span(a.canceled and icons.item_canceled or icons.item_done, 8) or span(icons.item, 12)
		push_field(item, 8, { ticked and 8 or nil }, sign, " ")
	end
	if checklist[1] then
		lines[#lines + 1] = edge
	end
	push(attribute_lines(app, width), 0)
	return lines, cursor
end

-- Lists

local function header(row, width)
	if row.kind == "title" then
		return {
			left = {
				"  ",
				span(row.icon or " ", row.color),
				icons.gap,
				span(paint.cut(row.text, width - 7), nil, true),
			},
		}
	elseif row.kind == "group" or row.kind == "evening" then
		local color = row.kind == "evening" and 13 or 12
		return {
			left = { "  ", span(row.icon, row.color), icons.gap, span(paint.cut(row.text, width - 7), color, true) },
		}
	elseif row.kind == "rule" then
		return { rule = { 3, width - 2 } }
	elseif row.kind == "day" or row.kind == "month" then
		local left = { "  ", span(row.date and row.date .. " " or row.text, nil, true) }
		local used = 2 + width_of(row.date and row.date .. " " .. row.text or row.text)
		if row.date then
			left[3] = span(row.text, 7)
		end
		return { left = left, rule = { math.max(math.min(17, width - 12), used + 2), width - 2 } }
	end
	return BLANK
end

local function row_line(app, row, width)
	-- Quick Find has a selection of its own, over this one.
	local selected = app:is_selected(row) and not (app.overlay and app.overlay.kind == "find")
	local marked = selected and app.state.focus == "list"
	if row.icon and row.selectable then
		return paint.item(row, width, { selected = selected, marked = marked, compact = width < COMPACT })
	elseif row.kind == "heading" or row.kind == "more" then
		local color = row.kind == "heading" and 12 or 8
		return {
			left = {
				span(marked and "▌" or " ", 11),
				" ",
				span(paint.cut(row.text, width - 4), color, row.kind == "heading"),
			},
			selected = selected,
		}
	end
	return header(row, width)
end

-- Every line of the list as { line = } or { row = }, and where the selection is.
local function list_lines(app, width)
	local lines, first, last = { { line = BLANK } }, 1, 1
	local function push(entry)
		lines[#lines + 1] = entry
	end
	for i, row in ipairs(app.rows) do
		if row.kind == "note" then
			for _, part in ipairs(rex.text.wrap(row.text, math.max(1, width - 8))) do
				push({ line = { left = { "     ", span(part, 7) } } })
			end
		elseif row.kind == "open" then
			local above, below = app.rows[i - 1], app.rows[i + 1]
			if above and rows.is_item(above) then
				push({ line = BLANK })
			end
			local lines_of_card, cursor = card(app, width)
			first, last = #lines + 1, #lines + #lines_of_card
			app.card_cursor = first + cursor - 1
			for _, line in ipairs(lines_of_card) do
				push({ line = line, row = row })
			end
			if below and below.kind ~= "blank" then
				push({ line = BLANK })
			end
		else
			push({ row = row })
			if row.key and row.key == app.state.cursor and not app.editor then
				first, last = #lines, #lines
			end
		end
	end
	return lines, first, last
end

local function draw_list(app, frame, x)
	app.list_width, app.list_x = frame.width, x
	local lines, first, last = list_lines(app, frame.width)
	local height, line = frame.height, app.editor and app.card_cursor or first
	if app.follow and (app.editor or app:row()) then
		if last - first + 1 > height then
			first, last = line, line
		elseif rows.ordinal(app.rows, app.state.cursor) == 1 then
			first = 1
		end
		if last - first + 1 > height then
			first = last
		end
		app.scroll = rows.scroll(app.scroll, first, last, height, #lines)
	elseif app.drawn_line and app.drawn == app.state.cursor then
		-- A load that adds rows above leaves the selection where it was on the screen.
		app.scroll = app.scroll + line - app.drawn_line
	end
	app.scroll = math.max(0, math.min(app.scroll, #lines - height))
	app.drawn_line, app.drawn = line, app.state.cursor
	for y = 1, height do
		local entry = lines[y + app.scroll]
		if not entry then
			break
		end
		paint.paint(frame, y, entry.line or row_line(app, entry.row, frame.width))
		app.hits.list[y] = entry.row
		if entry.row and entry.row.key == app.state.cursor and app.state.focus == "list" then
			app.anchor_first = app.anchor_first or y
			app.anchor = y
		end
	end
end

local function draw_sidebar(app, frame, hits)
	local _, at = app:side_row()
	local height = frame.height
	if app.follow and at then
		app.side_scroll = rows.scroll(app.side_scroll, at == 1 and 1 or at + 1, at + 1, height, #app.side + 1)
	end
	app.side_scroll = math.max(0, math.min(app.side_scroll, #app.side + 1 - height))
	local focused = app.state.focus == "sidebar"
	for y = 1, height do
		local i = y + app.side_scroll - 1
		local row = app.side[i]
		if row and row.selectable then
			paint.paint(frame, y, paint.item(row, frame.width, { selected = i == at, marked = i == at and focused }))
			hits[y] = row
			if i == at and focused then
				app.anchor_first, app.anchor = y, y
			end
		end
	end
end

-- Boxes

local function draw_box(app, frame, overlay, x, y, width, max_height)
	local inner = width - 2
	local body, focus = overlay:body(inner)
	local gap = #body > 0 and max_height >= #body + 4 and 1 or 0
	local shown = math.max(0, math.min(#body, max_height - 3 - gap))
	local height = shown + 3 + gap
	if y == nil then
		local first, last = app.anchor_first or 1, app.anchor or 1
		y = last + 1
		if y + height - 1 > max_height then
			y = first - height >= 1 and first - height or math.max(1, max_height - height + 1)
		end
	end
	overlay.top = rows.scroll(overlay.top or 0, focus, focus, shown, #body)

	local box = paint.part(frame, x, y, width, height)
	local edge = ("─"):rep(inner)
	box:print(1, 1, span("╭" .. edge .. "╮", 8))
	box:print(1, height, span("╰" .. edge .. "╯", 8))
	for line = 2, height - 1 do
		box:print(1, line, span("│", 8), (" "):rep(inner), span("│", 8))
	end
	local inside = paint.part(box, 2, 2, inner, height - 2)
	if overlay.kind == "confirm" then
		inside:print(2, 1, span(paint.cut(overlay.label, inner - 2), nil, true))
	else
		paint.paint(inside, 1, paint.input(overlay.label, overlay.buffer, inner))
	end
	for line = 1, shown do
		paint.paint(inside, line + 1 + gap, body[line + overlay.top])
	end
end

local function draw_overlay(app, frame, x)
	local overlay = app.overlay
	if overlay.kind == "find" then
		local y = frame.height >= TALL and 5 or 1
		local width = app.wide and app.list_width - 1 or frame.width
		draw_box(app, frame, overlay, x + 1, y, width, frame.height - y + 1)
		return
	end
	local width = math.min(BOX, frame.width)
	local left = app.state.focus == "sidebar" and 0 or x
	draw_box(app, frame, overlay, math.min(left + 9, frame.width - width + 1), nil, width, frame.height)
end

local function draw_help(app, frame)
	local width = frame.width
	local groups = width >= 106 and { { 1 }, { 2 }, { 3 } } or width >= 70 and { { 1 }, { 2, 3 } } or { { 1, 2, 3 } }
	local step = width >= 70 and 36 or 0
	local keys = width >= 70 and 12 or 9
	frame:print(3, 2, span("Keys", nil, true), "  ")
	frame:print(
		9,
		2,
		span(paint.cut("The same shortcuts as in Things for Mac. Red ones exist only here.", width - 10), 8)
	)

	local columns, total = {}, 0
	for i, group in ipairs(groups) do
		local lines = {}
		for _, column in ipairs(group) do
			for _, section in ipairs(keymap.columns[column]) do
				if lines[1] then
					lines[#lines + 1] = { "" }
				end
				lines[#lines + 1] = { section[1], title = true, own = section.own }
				for entry = 2, #section do
					lines[#lines + 1] = { section[entry][1], section[entry][2], own = section.own }
				end
			end
		end
		columns[i] = lines
		total = math.max(total, #lines)
	end
	local height = frame.height - 3
	local overlay = app.overlay
	overlay.scrolls = total > height
	overlay.top = math.max(0, math.min(overlay.top, total - height))
	for i, lines in ipairs(columns) do
		local x = 3 + (i - 1) * step + (i == 3 and 1 or 0)
		for y = 1, height do
			local line = lines[y + overlay.top]
			if line and line.title then
				frame:print(x, y + 3, span(line[1], line.own and 9 or 11, true))
			elseif line then
				frame:print(x, y + 3, span(line[1], line.own and 9 or 12, true))
				frame:print(x + keys, y + 3, span(line[2] or "", line.own and 9 or nil))
			end
		end
	end
end

local function draw_status(app, frame)
	local notice = app:notice()
	if notice then
		frame:print(3, 1, span(paint.cut(notice.text, frame.width - 3), notice.is_error and 9 or 12))
		return
	end
	local hints, gap = rows.fit(keymap.hints(app), frame.width, width_of)
	local x = 1 + gap
	for _, hint in ipairs(hints) do
		local label = paint.cut(hint[2], frame.width - x - width_of(hint[1]))
		frame:print(x, 1, span(hint[1], 12, true), " ", span(label, 8))
		x = x + width_of(hint[1]) + 1 + width_of(label) + gap
	end
end

function M.draw(app, frame)
	app.wide = frame.width >= WIDE
	app.hits = { list = {}, side = {} }
	app.anchor, app.anchor_first = nil, nil
	local body = frame:cut_bottom(frame.height >= TALL and 2 or 1)
	if app.overlay and app.overlay.kind == "help" then
		draw_help(app, body)
	elseif app:sidebar_visible() then
		app.side_width = SIDEBAR
		draw_list(app, select(2, body:cut_left(SIDEBAR + 2)), SIDEBAR + 2)
		draw_sidebar(app, paint.part(body, 1, 1, SIDEBAR, body.height), app.hits.side)
		for y = 1, frame.height - 1 do
			frame:print(SIDEBAR + 1, y, span("│", 0))
		end
	elseif app.state.focus == "sidebar" then
		draw_sidebar(app, body, app.hits.list)
		app.list_x = 0
	else
		draw_list(app, body, 0)
	end
	if app.overlay and app.overlay.kind ~= "help" then
		draw_overlay(app, body, app:sidebar_visible() and SIDEBAR + 2 or 0)
	end
	draw_status(app, frame:row(frame.height))
	app.follow = false
end

return M
