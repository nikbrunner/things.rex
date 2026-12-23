-- Quick Find and the filters of the Move and Tags pickers. Results are rows like
-- those of lists.lua. `data` is what store:search() returns, { projects, areas,
-- headings, tags, todos } with each a list, and may add
--   progress = as in a snapshot, for the symbols of the projects
--   found = what store:continue_search() returns, { items, projects by id }
local icons = require("things.icons")
local lists = require("things.lists")
local text = require("things.text")

local M = {}

local MAX_PLACES = 8
local MAX_TODOS = 12

local function name_of(item)
	return item.attributes.title or ""
end

local function words_of(query)
	local words = {}
	for word in text.fold(query):gmatch("%S+") do
		words[#words + 1] = word
	end
	return words
end

-- How well a name fits, 1 to 3, and the byte ranges that match; nil unless every
-- word is in it.
local function match(name, words)
	local folded, starts, stops = text.fold(name)
	local rank, found = 2, {}
	for _, word in ipairs(words) do
		local first = folded:find(word, 1, true)
		if not first then
			return nil
		end
		local from = first
		while from and from > 1 and folded:find("^[%w\128-\255]", from - 1) do
			from = folded:find(word, from + 1, true)
		end
		if not from then
			rank, from = 3, first
		end
		found[#found + 1] = { starts[from], stops[from + #word - 1] }
	end
	local query = table.concat(words, " ")
	if folded:sub(1, #query) == query then
		rank = 1
	end
	table.sort(found, function(a, b)
		return a[1] < b[1]
	end)
	local ranges = {}
	for _, range in ipairs(found) do
		local last = ranges[#ranges]
		if last and range[1] <= last[2] + 1 then
			last[2] = math.max(last[2], range[2])
		else
			ranges[#ranges + 1] = range
		end
	end
	return rank, ranges
end

-- The matching rows, best first and otherwise in their order. `name` is what a
-- row is matched by, and `mark` stores the ranges.
local function filter(rows, words, name, mark)
	local hits = {}
	for i, row in ipairs(rows) do
		local rank, ranges = match(name(row), words)
		if rank then
			mark(row, ranges)
			hits[#hits + 1] = { row = row, rank = rank, i = i }
		end
	end
	table.sort(hits, function(a, b)
		return a.rank < b.rank or a.rank == b.rank and a.i < b.i
	end)
	local found = {}
	for i, hit in ipairs(hits) do
		found[i] = hit.row
	end
	return found
end

local function by_text(rows, words)
	return filter(rows, words, function(row)
		return row.text
	end, function(row, ranges)
		row.ranges = ranges
	end)
end

local function take(rows, count)
	for i = #rows, count + 1, -1 do
		rows[i] = nil
	end
	return rows
end

local function list_row(view)
	return {
		kind = "list",
		view = view.id,
		text = view.title,
		icon = view.icon,
		color = view.color,
		selectable = true,
	}
end

local function item_row(index, item)
	local entry = lists.entry(index, item)
	return {
		kind = entry.kind,
		item = item,
		view = entry.view,
		text = entry.text,
		icon = entry.icon,
		color = entry.color,
		dim = entry.dim,
		selectable = true,
	}
end

local function tag_row(tag)
	return {
		kind = "tag",
		item = tag,
		view = { type = "tag", id = tag.id },
		text = name_of(tag),
		icon = icons.tag,
		color = 6,
		selectable = true,
	}
end

local function new_row(what, name)
	return {
		kind = "new",
		text = "New " .. what .. " “" .. name .. "”",
		title = name,
		icon = icons.add,
		color = 8,
		selectable = true,
	}
end

-- The data by id, as lists.lua reads it. It knows the logged projects too.
local function index_of(data)
	local index = { projects = {}, areas = {}, headings = {}, progress = data.progress }
	for id, project in pairs(data.found and data.found.projects or {}) do
		index.projects[id] = project
	end
	for _, name in ipairs({ "projects", "areas", "headings" }) do
		for _, item in ipairs(data[name]) do
			index[name][item.id] = item
		end
	end
	return index
end

-- Projects without an area, then each area with its projects.
local function place_rows(data, index)
	local rows = {}
	local function push_projects(area_id)
		for _, project in ipairs(data.projects) do
			if project.attributes["area-id"] == area_id then
				rows[#rows + 1] = item_row(index, project)
			end
		end
	end
	push_projects(nil)
	for _, area in ipairs(data.areas) do
		rows[#rows + 1] = item_row(index, area)
		push_projects(area.id)
	end
	return rows
end

-- Headings with their project, in the order of `places`.
local function headings(data, places)
	local found = {}
	for _, row in ipairs(places) do
		for _, heading in ipairs(row.kind == "project" and data.headings or {}) do
			if heading.attributes["list-id"] == row.item.id then
				found[#found + 1] = { heading = heading, project = row.item }
			end
		end
	end
	return found
end

local function recent_rows(data, index, recent)
	local rows = {}
	for _, view in ipairs(recent or {}) do
		if type(view) == "string" then
			rows[#rows + 1] = list_row(lists.views[view])
		elseif view.type == "tag" then
			for _, tag in ipairs(data.tags) do
				if tag.id == view.id then
					rows[#rows + 1] = tag_row(tag)
				end
			end
		else
			local item = index.projects[view.id] or index.areas[view.id]
			rows[#rows + 1] = item and item_row(index, item)
		end
	end
	return rows
end

-- Returns { places = rows, todos = rows }. An empty query gives the places of
-- opts.recent, a list of views with the last one first. What Continue Search found
-- stays even when its title doesn't match.
function M.search(query, data, opts)
	local words, index = words_of(query), index_of(data)
	if #words == 0 then
		return { places = take(recent_rows(data, index, opts and opts.recent), MAX_PLACES), todos = {} }
	end

	local rows = {}
	for _, view in ipairs(lists.views) do
		rows[#rows + 1] = list_row(view)
	end
	-- Projects come before areas here, unlike in the sidebar.
	local places, areas = place_rows(data, index), {}
	for _, row in ipairs(places) do
		table.insert(row.kind == "area" and areas or rows, row)
	end
	for _, row in ipairs(areas) do
		rows[#rows + 1] = row
	end
	for _, entry in ipairs(headings(data, places)) do
		local row = item_row(index, entry.heading)
		row.view = { type = "project", id = entry.project.id }
		row.right = { text = name_of(entry.project) }
		rows[#rows + 1] = row
	end
	for _, tag in ipairs(data.tags) do
		rows[#rows + 1] = tag_row(tag)
	end
	rows = take(by_text(rows, words), MAX_PLACES)

	local function todo_row(item)
		local row = item_row(index, item)
		local place = lists.place(index, item)
		row.right = place and { text = lists.entry(index, place).text }
		return row
	end
	local todos, listed = {}, {}
	for _, item in ipairs(data.todos) do
		todos[#todos + 1], listed[item.id] = todo_row(item), true
	end
	todos = by_text(todos, words)
	if data.found then
		local shown = {}
		for _, group in ipairs({ rows, todos }) do
			for _, row in ipairs(group) do
				shown[row.item and row.item.id or row.view] = true
			end
		end
		for _, item in ipairs(data.found.items) do
			if not shown[item.id] then
				shown[item.id] = true
				local row = todo_row(item)
				local _, ranges = match(row.text, words)
				row.ranges, row.logged = ranges, lists.is_done(item) and not listed[item.id]
				todos[#todos + 1] = row
			end
		end
	else
		take(todos, MAX_TODOS)
	end
	return { places = rows, todos = todos }
end

local function with_new(rows, what, name)
	if #rows > 0 then
		rows[#rows + 1] = { kind = "blank", selectable = false }
	end
	rows[#rows + 1] = new_row(what, name)
	return rows
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- The rows of the Move picker. A heading shows its project, and its own name on
-- the right, where it matches.
function M.move(query, data)
	local words, index = words_of(query), index_of(data)
	local places = place_rows(data, index)
	if #words == 0 then
		return places
	end
	local rows = by_text(places, words)
	local others = {}
	for _, entry in ipairs(headings(data, places)) do
		local row = item_row(index, entry.project)
		row.kind, row.item = "heading", entry.heading
		row.right = { text = name_of(entry.heading) }
		others[#others + 1] = row
	end
	others = filter(others, words, function(row)
		return row.right.text
	end, function(row, ranges)
		row.right.ranges = ranges
	end)
	for _, row in ipairs(others) do
		rows[#rows + 1] = row
	end
	return with_new(rows, "Project", trim(query))
end

-- The rows of the Tags picker. A name no tag has, upper or lower case, can be
-- created.
function M.tags(query, tags)
	local words, rows, name = words_of(query), {}, trim(query)
	local exists = false
	for i, tag in ipairs(tags) do
		rows[i] = tag_row(tag)
		exists = exists or rows[i].text:lower() == name:lower()
	end
	if #words == 0 then
		return rows
	end
	rows = by_text(rows, words)
	return exists and rows or with_new(rows, "Tag", name)
end

return M
