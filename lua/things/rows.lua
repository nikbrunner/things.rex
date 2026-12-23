-- What the interface works out about a list of rows: which one is which, where the
-- selection goes, which list an item is in, and what fits on the screen.
local M = {}

function M.view_key(view)
	return type(view) == "table" and view.type .. ":" .. view.id or view
end

-- Upcoming can show a to-do twice, so the second one gets a key of its own.
function M.number(rows)
	local seen = {}
	for _, row in ipairs(rows) do
		if row.selectable then
			local key = row.item and row.item.id or row.action or M.view_key(row.view)
			seen[key] = (seen[key] or 0) + 1
			row.key = seen[key] == 1 and key or key .. "#" .. seen[key]
		end
	end
	return rows
end

function M.index(rows, key)
	for i, row in ipairs(rows) do
		if key and row.key == key then
			return i
		end
	end
end

function M.is_item(row)
	return row.kind == "todo" or row.kind == "project" or row.kind == "open"
end

-- The next row to select from index `from`, or nil at the end.
function M.step(rows, from, delta)
	local i = from + delta
	while rows[i] and not rows[i].selectable do
		i = i + delta
	end
	return rows[i] and i or nil
end

-- How many rows can be selected up to and with this one.
function M.ordinal(rows, key)
	local count = 0
	for _, row in ipairs(rows) do
		if row.selectable then
			count = count + 1
			if row.key == key then
				return count
			end
		end
	end
end

-- The key this row has now, which loses its number when the other one is gone.
function M.same(rows, key)
	local plain = key and key:gsub("#%d+$", "")
	return M.index(rows, key) and key or M.index(rows, plain) and plain or nil
end

-- The key to start with: the first to-do or project.
function M.first(rows)
	local first
	for _, row in ipairs(rows) do
		if M.is_item(row) then
			return row.key
		end
		first = first or row.key
	end
	return first
end

-- The index of the row above or below the place of one that is gone.
function M.beside(rows, ordinal, delta)
	local found = {}
	for i, row in ipairs(rows) do
		found[#found + 1] = row.selectable and i or nil
	end
	return found[math.max(1, math.min(delta > 0 and ordinal or ordinal - 1, #found))]
end

-- The keys of the to-dos and projects from one row to another.
function M.range(rows, a, b)
	local from, to = M.index(rows, a), M.index(rows, b)
	if not from or not to then
		return {}
	end
	local keys = {}
	for i = math.min(from, to), math.max(from, to) do
		if M.is_item(rows[i]) then
			keys[#keys + 1] = rows[i].key
		end
	end
	return keys
end

-- The list an item is in. `index` maps the ids of areas and headings to them. A done item
-- stays in its list until it is logged.
function M.home(item, index, today, logged)
	local a = item.attributes
	local heading = index.headings[a["heading-id"]]
	local parent = a["list-id"] or a["area-id"] or heading and heading.attributes["list-id"]
	if a.trashed then
		return "trash"
	elseif parent and index.areas[parent] then
		return logged and "logbook" or { type = "area", id = parent }
	elseif parent then
		return { type = "project", id = parent }
	elseif logged then
		return "logbook"
	elseif a["repeat"] then
		return "upcoming"
	elseif not a.when then
		return item.type == "to-do" and "inbox" or "anytime"
	elseif a.when == "anytime" or a.when == "someday" then
		return a.when
	end
	return a.when:sub(1, 7) ~= "evening" and a.when:sub(1, 10) > today and "upcoming" or "today"
end

-- How many lines to hide above so that the lines first to last show, with some air.
function M.scroll(top, first, last, height, total)
	local air = math.max(0, math.min(2, math.floor((height - (last - first + 1)) / 2)))
	top = math.max(top, last + air - height)
	top = math.min(top, first - 1 - air)
	return math.max(0, math.min(top, total - height))
end

-- The hints of the status line that fit, and the gap between them. The longest go first.
function M.fit(hints, width, width_of)
	local kept = {}
	for i, hint in ipairs(hints) do
		kept[i] = hint
	end
	while true do
		local cells, longest = 0, 1
		for i, hint in ipairs(kept) do
			cells = cells + width_of(hint[1]) + width_of(hint[2]) + 1
			if #hint[1] + #hint[2] >= #kept[longest][1] + #kept[longest][2] then
				longest = i
			end
		end
		for gap = 2, 1, -1 do
			if cells + #kept * gap <= width then
				return kept, gap
			end
		end
		if #kept <= 1 then
			return kept, 1
		end
		table.remove(kept, longest)
	end
end

return M
