-- Turns the snapshots of the store into rows to draw. The palette numbers and
-- symbols are those of design/brand.md.
local dates = require("things.dates")
local icons = require("things.icons")

local M = {}

-- Things refuses the whole to-do with more checklist items.
M.MAX_CHECKLIST = 100

-- The built-in lists, the ones in the sidebar first.
M.views = {
	{ id = "inbox", title = "Inbox", icon = icons.inbox, color = 4 },
	{ id = "today", title = "Today", icon = icons.today, color = 11 },
	{ id = "upcoming", title = "Upcoming", icon = icons.date, color = 1 },
	{ id = "anytime", title = "Anytime", icon = icons.anytime, color = 6 },
	{ id = "someday", title = "Someday", icon = icons.someday, color = 3 },
	{ id = "logbook", title = "Logbook", icon = icons.logbook, color = 2 },
	{ id = "trash", title = "Trash", icon = icons.trash, color = 8 },
	{ id = "tomorrow", title = "Tomorrow", icon = icons.date, color = 1 },
	{ id = "deadlines", title = "Deadlines", icon = icons.deadline, color = 9 },
	{ id = "repeating", title = "Repeating", icon = icons.repeating, color = 6 },
	{ id = "all-projects", title = "All Projects", icon = icons.projects, color = 4 },
	{ id = "logged-projects", title = "Logged Projects", icon = icons.logbook, color = 2 },
}
for _, view in ipairs(M.views) do
	M.views[view.id] = view
end

local UNTITLED = { ["to-do"] = "New To-Do", project = "New Project", area = "New Area", heading = "New Heading" }

local function title(item)
	local text = item.attributes.title
	return text and text ~= "" and text or UNTITLED[item.type] or ""
end
M.title = title

function M.is_done(item)
	return item.attributes.completed or item.attributes.canceled or false
end

-- The day a to-do is scheduled for, without its reminder.
local function start_day(item)
	return (item.attributes.when or ""):match("^%d+-%d+-%d+")
end

local function is_evening(item)
	return (item.attributes.when or ""):find("^evening") ~= nil
end

-- Whether a scheduled or someday item is out of the way for now. Things leaves a done one
-- there too, until it goes to the Logbook.
function M.is_later(item, today)
	local day = start_day(item)
	if day then
		return day > today
	end
	-- A repeating item without a date waits for its last copy to be completed.
	return item.attributes.when == "someday" or item.attributes["repeat"] ~= nil
end

local PROGRESS = { icons.project_empty, icons.project_quarter, icons.project_half, icons.project_most }

local function icon(snapshot, item)
	if item.attributes.canceled then
		return icons.canceled, 8
	elseif item.attributes.completed then
		return icons.done, 8
	elseif item.type == "project" then
		local progress = (snapshot.progress or {})[item.id] or 0
		return PROGRESS[math.min(math.floor(progress * 4), 3) + 1], 4
	elseif item.type == "area" then
		return icons.area, 7
	end
	return icons.todo, 8
end

-- The project or area an item is in.
function M.place(snapshot, item)
	local a = item.attributes
	local heading = a["heading-id"] and (snapshot.headings or {})[a["heading-id"]]
	local id = a["list-id"] or a["area-id"] or heading and heading.attributes["list-id"]
	return id and (snapshot.projects[id] or snapshot.areas[id]) or nil
end

local function checklist(item)
	local items = item.attributes["checklist-items"]
	if not items or #items == 0 then
		return nil
	end
	local done = 0
	for _, entry in ipairs(items) do
		done = done + (M.is_done(entry) and 1 or 0)
	end
	return done .. "/" .. #items
end

-- A row for a to-do, project, area or heading. It leaves out the right column.
function M.entry(snapshot, item)
	local a = item.attributes
	local symbol, color = icon(snapshot, item)
	local row = {
		kind = item.type == "to-do" and "todo" or item.type,
		item = item,
		text = title(item),
		selectable = true,
		dim = M.is_done(item),
	}
	if item.type ~= "heading" then
		row.icon, row.color = symbol, color
	end
	if item.type == "project" or item.type == "area" then
		row.view = { type = item.type, id = item.id }
	end
	if item.type == "to-do" or item.type == "project" then
		row.notes = a.notes ~= nil and a.notes ~= "" or nil
		row.checklist = checklist(item)
		row.tags = a.tags and #a.tags > 0 and a.tags or nil
		row.repeating = a["repeat"] ~= nil or nil
	end
	return row
end

-- The ids of all projects and areas in sidebar order. Projects that stay out of
-- the sidebar follow the ones they belong with.
function M.order(snapshot)
	local listed, others = {}, {}
	for _, entry in ipairs(snapshot.sidebar) do
		listed[entry.id] = true
		for _, project in ipairs(entry.items or {}) do
			listed[project.id] = true
		end
	end
	for id, project in pairs(snapshot.projects) do
		if not listed[id] then
			others[#others + 1] = project
		end
	end
	table.sort(others, function(a, b)
		local x, y = title(a), title(b)
		return x < y or x == y and a.id < b.id
	end)

	local ids = {}
	local function push_others(area_id)
		for _, project in ipairs(others) do
			if project.attributes["area-id"] == area_id then
				ids[#ids + 1] = project.id
			end
		end
	end
	for _, entry in ipairs(snapshot.sidebar) do
		if entry.type == "project" then
			ids[#ids + 1] = entry.id
		end
	end
	push_others(nil)
	for _, entry in ipairs(snapshot.sidebar) do
		if entry.type == "area" then
			ids[#ids + 1] = entry.id
			for _, project in ipairs(entry.items or {}) do
				ids[#ids + 1] = project.id
			end
			push_others(entry.id)
		end
	end
	return ids
end

function M.build(snapshot, opts)
	local today, view = opts.today, snapshot.view
	local rows = {}

	local function push(row)
		row.dim, row.star, row.selectable = row.dim or false, row.star or false, row.selectable or false
		rows[#rows + 1] = row
		return row
	end

	local function blank()
		if rows[#rows].kind ~= "blank" then
			push({ kind = "blank" })
		end
	end

	-- A deadline wins the right column, unless the item is done. The project
	-- shows where the list isn't grouped by it.
	local function push_item(item, grouped)
		local row = push(M.entry(snapshot, item))
		local place = not grouped and M.place(snapshot, item)
		if item.attributes.deadline and not row.dim then
			row.right = dates.deadline(item.attributes.deadline, today)
			row.right.flag = true
		elseif place then
			row.right = { text = title(place) }
		end
		return row
	end

	local function push_all(items, grouped)
		for _, item in ipairs(items) do
			push_item(item, grouped)
		end
	end

	local function push_header(row)
		blank()
		push(row)
		push({ kind = "rule" })
	end

	-- Loose items first, then a section per project and area in sidebar order.
	local function push_grouped(items)
		local loose, groups, ids = {}, {}, M.order(snapshot)
		for _, id in ipairs(ids) do
			ids[id] = true
		end
		for _, item in ipairs(items) do
			local place = M.place(snapshot, item)
			if not place then
				loose[#loose + 1] = item
			else
				if not ids[place.id] then
					ids[#ids + 1], ids[place.id] = place.id, true
				end
				groups[place.id] = groups[place.id] or { place = place }
				table.insert(groups[place.id], item)
			end
		end
		push_all(loose, true)
		for _, id in ipairs(ids) do
			local group = groups[id]
			if group then
				local header = M.entry(snapshot, group.place)
				push_header({
					kind = "group",
					item = group.place,
					text = header.text,
					icon = header.icon,
					color = header.color,
					view = header.view,
				})
				push_all(group, true)
			end
		end
	end

	-- Active to-dos, then the scheduled ones by date, then someday. Returns how
	-- many it hid.
	local function push_section(items)
		local active, scheduled, someday = {}, {}, {}
		for i, item in ipairs(items) do
			if not M.is_later(item, today) then
				active[#active + 1] = item
			elseif start_day(item) then
				scheduled[#scheduled + 1] = { item = item, day = start_day(item), i = i }
			else
				someday[#someday + 1] = item
			end
		end
		push_all(active, true)
		if opts.show_later == false then
			return #scheduled + #someday
		end
		table.sort(scheduled, function(a, b)
			return a.day < b.day or a.day == b.day and a.i < b.i
		end)
		for _, entry in ipairs(scheduled) do
			push_item(entry.item, true).date = dates.short(entry.day, today)
		end
		for _, item in ipairs(someday) do
			push_item(item, true).dim = true
		end
		return 0
	end

	local function push_more(verb, count, what, action)
		push({
			kind = "more",
			text = verb .. what .. (count == 1 and " item" or " items"),
			action = action,
			selectable = true,
		})
	end

	local function push_hidden(later)
		if later > 0 then
			blank()
			push_more("Show " .. later, later, " later", "later")
		end
		local logged = snapshot.logged or 0
		local items = type(logged) == "table" and logged or {}
		local count = type(logged) == "table" and #logged or logged
		if count == 0 then
			return
		end
		blank()
		if not opts.show_logged then
			push_more("Show " .. count, count, " logged", "logged")
			return
		end
		push_more("Hide", count, " logged", "logged")
		for _, item in ipairs(items) do
			local row = push_item(item, true)
			local done = item.attributes["completion-date"]
			row.date = done and dates.short(dates.local_day(done), today)
		end
	end

	local function push_title(row)
		row.kind, row.view = "title", view
		push(row)
	end

	local lists = {}

	function lists.today()
		local day, evening = {}, {}
		for _, item in ipairs(snapshot.items) do
			table.insert(is_evening(item) and evening or day, item)
		end
		if snapshot.group_today then
			push_grouped(day)
		else
			push_all(day)
		end
		if #evening > 0 then
			push_header({ kind = "evening", text = "This Evening", icon = icons.evening, color = 13 })
			push_all(evening)
		end
	end

	function lists.upcoming()
		-- What happens on each day, a deadline after the to-dos that start then.
		local days, later, undated = {}, {}, {}
		local week_end = dates.add(today, 7)
		local function add(item, day, is_deadline)
			local entry = { item = item, day = day, is_deadline = is_deadline }
			if day > week_end then
				entry.i = #later + 1
				later[entry.i] = entry
			else
				days[day] = days[day] or {}
				table.insert(days[day], entry)
			end
		end
		local starts = {}
		for _, item in ipairs(snapshot.items) do
			local day = start_day(item)
			if day and day > today then
				starts[item.id] = day
				add(item, day)
			else
				undated[#undated + 1] = item
			end
		end
		for _, item in ipairs(snapshot.deadlines or {}) do
			local day = item.attributes.deadline
			if day and day > today and starts[item.id] ~= day and not M.is_done(item) then
				add(item, day, true)
			end
		end
		table.sort(later, function(a, b)
			return a.day < b.day or a.day == b.day and a.i < b.i
		end)

		local function push_entry(entry)
			local row = push_item(entry.item)
			row.day = entry.day
			if entry.is_deadline then
				row.right = { text = "deadline", short = "deadline", urgent = true, flag = true }
			end
			return row
		end
		for ahead = 1, 7 do
			local day = dates.add(today, ahead)
			blank()
			push({
				kind = "day",
				date = tostring(tonumber(day:sub(9))),
				text = ahead == 1 and "Tomorrow" or dates.weekday_name(day),
				day = day,
			})
			for _, entry in ipairs(days[day] or {}) do
				push_entry(entry)
			end
		end
		local month
		for _, entry in ipairs(later) do
			local label = dates.month_label(entry.day, today)
			if label ~= month then
				month = label
				blank()
				push({ kind = "month", text = label })
			end
			push_entry(entry).date = dates.weekday_day(entry.day)
		end
		-- A to-do that repeats after completion can wait without a next date.
		if #undated > 0 then
			push_header({ kind = "group", text = "Repeating To-Dos", icon = icons.repeating, color = 6 })
			push_all(undated)
		end
	end

	function lists.anytime()
		push_grouped(snapshot.items)
	end
	lists.someday = lists.anytime
	lists["all-projects"] = lists.anytime

	function lists.logbook()
		local section
		for _, item in ipairs(snapshot.items) do
			local done = item.attributes["completion-date"]
			local day = done and dates.local_day(done)
			local ago = day and dates.diff(today, day)
			local label = day and (ago == 0 and "Today" or ago == 1 and "Yesterday" or dates.month_label(day, today))
			if label and label ~= section then
				section = label
				blank()
				push({ kind = "month", text = label })
			end
			local row = push_item(item)
			row.dim = false
			row.date = day and ago > 1 and dates.short(day, today) or nil
		end
	end
	lists["logged-projects"] = lists.logbook

	function lists.repeating()
		for _, item in ipairs(snapshot.items) do
			local day = start_day(item)
			push_item(item).date = day and dates.short(day, today)
		end
	end

	function lists.project()
		local loose, headings, sections = {}, {}, {}
		for _, item in ipairs(snapshot.items) do
			if item.type == "heading" then
				headings[#headings + 1] = item
				sections[item.id] = {}
			end
		end
		for _, item in ipairs(snapshot.items) do
			if item.type ~= "heading" then
				table.insert(sections[item.attributes["heading-id"]] or loose, item)
			end
		end
		local later = push_section(loose)
		for _, heading in ipairs(headings) do
			push_header(M.entry(snapshot, heading))
			later = later + push_section(sections[heading.id])
		end
		push_hidden(later)
	end

	function lists.area()
		local projects, todos = {}, {}
		for _, item in ipairs(snapshot.items) do
			table.insert(item.type == "project" and projects or todos, item)
		end
		local later = push_section(projects)
		blank()
		push_hidden(later + push_section(todos))
	end

	if type(view) == "string" then
		local list = M.views[view]
		push_title({ text = list.title, icon = list.icon, color = list.color })
	elseif view.type == "tag" then
		push_title({
			text = snapshot.tag and title(snapshot.tag) or "Tag",
			icon = icons.tag,
			color = 6,
			item = snapshot.tag,
		})
	else
		local item = (view.type == "project" and snapshot.projects or snapshot.areas)[view.id]
		if item then
			local entry = M.entry(snapshot, item)
			push_title({ text = entry.text, icon = entry.icon, color = entry.color, item = item })
			for line in ((item.attributes.notes or "") .. "\n"):gmatch("(.-)\n") do
				if item.attributes.notes and item.attributes.notes ~= "" then
					push({ kind = "note", text = line, item = item })
				end
			end
		else
			push_title({ text = "" })
		end
	end
	push({ kind = "blank" })

	local build = lists[type(view) == "string" and view or view.type]
	if build then
		build()
	else
		push_all(snapshot.items)
	end
	if view ~= "today" then
		for _, row in ipairs(rows) do
			if row.kind == "todo" and (snapshot.today or {})[row.item.id] then
				row.star = is_evening(row.item) and "evening" or "today"
			end
		end
	end
	if snapshot.more then
		blank()
		push({ kind = "more", text = "Show more", action = "page", selectable = true })
	end
	return rows
end

-- `folded` maps the ids of folded areas to true.
function M.sidebar(snapshot, folded, today)
	local rows = {}
	local function push(row)
		row.selectable = row.kind ~= "blank"
		row.dim, row.star = false, false
		rows[#rows + 1] = row
		return row
	end
	local function push_project(item)
		if item and not M.is_later(item, today) then
			local entry = M.entry(snapshot, item)
			push({
				kind = "project",
				item = item,
				view = entry.view,
				text = entry.text,
				icon = entry.icon,
				color = entry.color,
			})
		end
	end

	for i = 1, 7 do
		local view = M.views[i]
		if view.id == "today" or view.id == "logbook" then
			push({ kind = "blank" })
		end
		local count = (snapshot.counts or {})[view.id] or 0
		push({
			kind = "list",
			view = view.id,
			text = view.title,
			icon = view.icon,
			color = view.color,
			right = count > 0 and { text = tostring(count), short = tostring(count) } or nil,
		})
	end

	push({ kind = "blank" })
	for _, entry in ipairs(snapshot.sidebar) do
		if entry.type == "project" then
			push_project(snapshot.projects[entry.id])
		end
	end
	for _, entry in ipairs(snapshot.sidebar) do
		local area = entry.type == "area" and snapshot.areas[entry.id]
		if area then
			if rows[#rows].kind ~= "blank" then
				push({ kind = "blank" })
			end
			local is_folded = (folded or {})[entry.id] or false
			push({
				kind = "area",
				item = area,
				view = { type = "area", id = area.id },
				text = title(area),
				icon = is_folded and icons.area_folded or icons.area,
				color = 7,
				folded = is_folded,
			})
			for _, project in ipairs(is_folded and {} or entry.items or {}) do
				push_project(project)
			end
		end
	end
	if rows[#rows].kind == "blank" then
		rows[#rows] = nil
	end
	return rows
end

return M
