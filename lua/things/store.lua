local dates = require("things.dates")
local lists = require("things.lists")

local ANY_STATUS = { "open", "completed", "canceled" }
local PROGRESS_SECONDS = 30
local SEARCH_LIMIT = 250
local CHECKLIST = "checklist-items"

local CLEARED = {
	title = "",
	notes = "",
	deadline = "",
	tags = {},
	["list-id"] = "",
	["heading-id"] = "",
	["area-id"] = "",
	completed = false,
	canceled = false,
	trashed = false,
	archived = false,
	[CHECKLIST] = {},
}

local CHANGES = {
	CreateOrUpdateItems = true,
	ReorderItems = true,
	DuplicateItems = true,
	DeleteItems = true,
	CreateNextCopiesOfRepeatingItems = true,
}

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

local function same(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in pairs(a) do
		if not same(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function append(list, more)
	for _, value in ipairs(more) do
		list[#list + 1] = value
	end
	return list
end

local function by_id(items)
	local map = {}
	for _, item in ipairs(items) do
		if item.id then
			map[item.id] = item
		end
	end
	return map
end

local function ids_of(items)
	local ids = {}
	for _, item in ipairs(items) do
		ids[item.id] = true
	end
	return ids
end

local function ref(item)
	return { type = item.type, id = item.id }
end

local function refs(items)
	local result = {}
	for i, item in ipairs(items) do
		result[i] = ref(item)
	end
	return result
end

local function name(item)
	return "“" .. (item.attributes.title or "Untitled") .. "”"
end

local function updated(item, attributes)
	return { type = item.type, operation = "update", id = item.id, attributes = attributes }
end

local function filled(text)
	return text ~= nil and text:find("%S") ~= nil
end

-- The day of a dated `when`, without its reminder.
local function day_of(when)
	return when and when:match("^%d%d%d%d%-%d%d%-%d%d")
end

local function read(call, tool, args, limit)
	local items = {}
	while true do
		local page, err = call(tool, args)
		if not page then
			return nil, err
		end
		append(items, page.items)
		if not page.nextCursor or (limit and #items >= limit) then
			return items, page.nextCursor
		end
		args = { cursor = page.nextCursor }
	end
end

local function list(call, view, limit)
	return read(call, "GetListContents", { list = type(view) == "table" and ref(view) or view }, limit)
end

local function save(call, items)
	return call("CreateOrUpdateItems", { items = items })
end

-- Things leaves headings out of a search with a status, and done items out of one without.
local function lookup(call, items)
	local with_status, without_status = {}, {}
	for _, item in ipairs(items) do
		local ids = (item.type == "to-do" or item.type == "project") and with_status or without_status
		ids[#ids + 1] = item.id
	end
	local found = {}
	if #with_status > 0 then
		local result, err = read(call, "FindItems", { ids = with_status, status = ANY_STATUS })
		if not result then
			return nil, err
		end
		append(found, result)
	end
	if #without_status > 0 then
		local result, err = read(call, "FindItems", { ids = without_status })
		if not result then
			return nil, err
		end
		append(found, result)
	end
	return by_id(found)
end

local function current(call, items)
	for _, item in ipairs(items) do
		if not item.id then
			return nil, "This to-do is still empty"
		end
	end
	local found, err = lookup(call, items)
	if not found then
		return nil, err
	end
	for _, item in ipairs(items) do
		if not found[item.id] then
			return nil, name(item) .. " is no longer in Things"
		end
	end
	return found
end

local function missing_tags(call, titles)
	local tags, err = list(call, "tags")
	if not tags then
		return nil, err
	end
	local known, new = {}, {}
	for _, tag in ipairs(tags) do
		known[tag.attributes.title:lower()] = true
	end
	for _, title in ipairs(titles) do
		if not known[title:lower()] then
			known[title:lower()] = true
			new[#new + 1] = { type = "tag", attributes = { title = title } }
		end
	end
	return new
end

local Store = {}
Store.__index = Store

function Store.new(options)
	options = options or {}
	return setmetatable({
		session = options.session or require("things.mcp").session,
		today = options.today or function()
			return os.date("%Y-%m-%d")
		end,
		now = options.now or os.time,
		stats = {},
	}, Store)
end

function Store:is_later(item)
	return lists.is_later(item, self.today())
end

-- One session. `down` tells whether Things was missing or gave no answer.
function Store:run(fn)
	local unsure
	local value, err, down = self.session(function(call)
		return fn(function(tool, args)
			local result, call_error, unanswered = call(tool, args)
			unsure = unsure or (unanswered and CHANGES[tool])
			return result, call_error
		end)
	end)
	self.down = down or false
	if unsure and not value then
		self:remember("Things did not answer the last change, so it can’t be undone")
	end
	return value, err
end

-- Reads

-- shortcut: changes made on another device reach the progress circles and the logged
-- to-dos of a project after PROGRESS_SECONDS, lower it if that ever feels stale.
function Store:project_stats(call, id)
	local stats = self.stats[id]
	if stats and self.now() - stats.at < PROGRESS_SECONDS then
		return stats
	end
	local todos, err =
		read(call, "FindItems", { parent = { type = "project", id = id }, types = { "to-do" }, status = ANY_STATUS })
	if not todos then
		return nil, err
	end
	local total, done = 0, {}
	for _, todo in ipairs(todos) do
		if not todo.attributes.trashed then
			total = total + 1
			if lists.is_done(todo) then
				done[#done + 1] = todo
			end
		end
	end
	table.sort(done, function(a, b)
		return (a.attributes["completion-date"] or "") > (b.attributes["completion-date"] or "")
	end)
	stats = { at = self.now(), done = done, progress = total > 0 and #done / total or 0 }
	self.stats[id] = stats
	return stats
end

function Store:progress(call, items)
	local progress = {}
	for _, item in ipairs(items) do
		if item.type == "project" and not item.attributes.trashed and not progress[item.id] then
			if not lists.is_done(item) then
				local stats, err = self:project_stats(call, item.id)
				if not stats then
					return nil, err
				end
				progress[item.id] = stats.progress
			else
				progress[item.id] = 1
			end
		end
	end
	return progress
end

function Store:sidebar(entries, projects)
	local sidebar = {}
	for _, entry in ipairs(entries) do
		local group = { type = entry.type, id = entry.id, items = {} }
		if entry.type == "area" then
			for _, project in ipairs(projects) do
				if project.attributes["area-id"] == entry.id and not self:is_later(project) then
					group.items[#group.items + 1] = project
				end
			end
		end
		sidebar[#sidebar + 1] = group
	end
	return sidebar
end

-- The open project of exactly that name.
function Store:find_project(name)
	return self:run(function(call)
		local projects, err = list(call, "all-projects")
		if not projects then
			return nil, err
		end
		for _, project in ipairs(projects) do
			if project.attributes.title == name and not lists.is_done(project) then
				return project
			end
		end
	end)
end

function Store:load(view, limit)
	return self:run(function(call)
		local settings, err = call("GetSettings", {})
		if not settings then
			return nil, err
		end
		local loaded = {}
		for _, id in ipairs({ "sidebar", "all-projects", "inbox", "today" }) do
			loaded[id], err = list(call, id)
			if not loaded[id] then
				return nil, err
			end
		end
		local items, more = loaded[view], nil
		if not items then
			items, more = list(call, view, view == "logbook" and (limit or 1) or nil)
			if not items then
				return nil, more
			end
		end

		local snapshot = {
			view = view,
			items = items,
			more = more,
			projects = by_id(loaded["all-projects"]),
			areas = {},
			sidebar = self:sidebar(loaded.sidebar, loaded["all-projects"]),
			headings = {},
			today = ids_of(loaded.today),
			counts = { inbox = 0, today = 0 },
			group_today = settings.groupTodayByList == true,
		}
		for _, entry in ipairs(loaded.sidebar) do
			if entry.type == "area" then
				snapshot.areas[entry.id] = entry
			end
		end
		for _, item in ipairs(items) do
			if item.type == "heading" then
				snapshot.headings[item.id] = item
			end
		end
		for id in pairs(snapshot.counts) do
			for _, item in ipairs(loaded[id]) do
				if item.type == "to-do" and not lists.is_done(item) then
					snapshot.counts[id] = snapshot.counts[id] + 1
				end
			end
		end
		if view == "upcoming" then
			snapshot.deadlines, err = list(call, "deadlines")
			if not snapshot.deadlines then
				return nil, err
			end
		end

		local unknown, seen = {}, {}
		local function need_project(id)
			if id and not (seen[id] or snapshot.projects[id] or snapshot.areas[id]) then
				seen[id] = true
				unknown[#unknown + 1] = { type = "project", id = id }
			end
		end
		if view.type == "project" then
			need_project(view.id)
		end
		for _, item in ipairs(items) do
			need_project(item.attributes["list-id"])
		end
		if #unknown > 0 then
			local found, lookup_error = lookup(call, unknown)
			if not found then
				return nil, lookup_error
			end
			for id, project in pairs(found) do
				if not project.attributes.trashed then
					snapshot.projects[id] = project
				end
			end
		end

		snapshot.progress, err = self:progress(call, append(append({}, loaded["all-projects"]), items))
		if not snapshot.progress then
			return nil, err
		end
		if view.type == "project" then
			local stats, stats_error = self:project_stats(call, view.id)
			if not stats then
				return nil, stats_error
			end
			snapshot.progress[view.id] = stats.progress
			local listed = by_id(items)
			snapshot.logged = {}
			for _, todo in ipairs(stats.done) do
				if not listed[todo.id] then
					snapshot.logged[#snapshot.logged + 1] = todo
				end
			end
		elseif view.type == "tag" then
			local tags, tags_error = list(call, "tags")
			if not tags then
				return nil, tags_error
			end
			snapshot.tag = by_id(tags)[view.id]
		end

		local edit = self.edit
		if edit and edit.id then
			local item = by_id(items)[edit.id]
			if not item then
				local found, lookup_error = lookup(call, { edit })
				if not found then
					return nil, lookup_error
				end
				item = found[edit.id]
			end
			if item then
				edit:sync(item)
			end
		end
		self.view = view
		self.group_today = snapshot.group_today
		return snapshot
	end)
end

function Store:search()
	return self:run(function(call)
		local loaded = {}
		for _, id in ipairs({ "all-projects", "sidebar", "tags", "inbox", "today", "anytime", "upcoming", "someday" }) do
			local items, err = list(call, id)
			if not items then
				return nil, err
			end
			loaded[id] = items
		end
		local headings, err = read(call, "FindItems", { types = { "heading" }, archived = false })
		if not headings then
			return nil, err
		end

		local result = { projects = loaded["all-projects"], areas = {}, headings = {}, tags = loaded.tags, todos = {} }
		for _, entry in ipairs(loaded.sidebar) do
			if entry.type == "area" then
				result.areas[#result.areas + 1] = entry
			end
		end
		local projects = by_id(result.projects)
		for _, heading in ipairs(headings) do
			if projects[heading.attributes["list-id"]] then
				result.headings[#result.headings + 1] = heading
			end
		end

		local sources = { loaded.inbox, loaded.today, loaded.anytime, loaded.upcoming, loaded.someday }
		-- No built-in list shows the to-dos of a project that is scheduled or in Someday.
		for _, project in ipairs(result.projects) do
			if self:is_later(project) then
				local items, list_error = list(call, project)
				if not items then
					return nil, list_error
				end
				sources[#sources + 1] = items
			end
		end
		local seen = {}
		for _, items in ipairs(sources) do
			for _, item in ipairs(items) do
				if item.type == "to-do" and not seen[item.id] then
					seen[item.id] = true
					result.todos[#result.todos + 1] = item
				end
			end
		end
		result.progress, err = self:progress(call, result.projects)
		if not result.progress then
			return nil, err
		end
		return result
	end)
end

-- shortcut: each kind of match stops after SEARCH_LIMIT hits, load the rest on scroll if
-- short queries ever need more.
function Store:continue_search(query)
	if not filled(query) then
		return { items = {}, projects = {} }
	end
	return self:run(function(call)
		local projects, err = read(call, "FindItems", { types = { "project" }, status = ANY_STATUS })
		if not projects then
			return nil, err
		end
		local result, trashed, seen = { items = {}, projects = {} }, {}, {}
		for _, project in ipairs(projects) do
			if project.attributes.trashed then
				trashed[project.id] = true
			else
				result.projects[project.id] = project
			end
		end
		local types = { "to-do", "project" }
		for _, filter in ipairs({
			{ types = types, status = ANY_STATUS, notes = query },
			{ types = types, status = ANY_STATUS, checklistItems = query },
			{ types = types, status = { "completed", "canceled" }, title = query },
		}) do
			local items, find_error = read(call, "FindItems", filter, SEARCH_LIMIT)
			if not items then
				return nil, find_error
			end
			for _, item in ipairs(items) do
				local attributes = item.attributes
				if not (seen[item.id] or attributes.trashed or trashed[attributes["list-id"]]) then
					seen[item.id] = true
					result.items[#result.items + 1] = item
				end
			end
		end
		return result
	end)
end

-- Order

local ORDERED =
	{ inbox = true, today = true, tomorrow = true, upcoming = true, anytime = true, someday = true, sidebar = true }

local function ordered_list(view)
	if type(view) == "table" then
		return (view.type == "project" or view.type == "area") and ref(view) or nil
	end
	return ORDERED[view] and view or nil
end

-- Things orders an item only among the ones that share this key, and a scheduled one only
-- within its day in Upcoming.
function Store:section(item, view)
	local attributes = item.attributes
	local when = attributes.when or ""
	local parent = attributes["list-id"] or attributes["area-id"] or ""
	if view == "today" then
		if when:sub(1, 7) == "evening" then
			return item.type .. "|evening"
		end
		return table.concat({ item.type, "day", self.group_today and parent or "" }, "|")
	elseif view == "upcoming" or view == "tomorrow" then
		return item.type .. "|" .. (day_of(when) or "")
	elseif self:is_later(item) and when ~= "someday" then
		return nil
	end
	local someday = when == "someday" and "someday" or ""
	return table.concat({ item.type, parent, attributes["heading-id"] or "", someday }, "|")
end

-- Where the items sit in the view: the way back to their place, top to bottom.
function Store:places(call, view, items)
	local target = ordered_list(view)
	if not target then
		return {}, {}
	end
	local entries, err = list(call, view)
	if not entries then
		return nil, err
	end
	local wanted, previous, places = by_id(items), {}, {}
	for _, entry in ipairs(entries) do
		local section = self:section(entry, view)
		if section then
			if wanted[entry.id] then
				places[#places + 1] = {
					items = { ref(entry) },
					position = previous[section] and { after = previous[section] } or "top",
					list = target,
				}
			end
			previous[section] = ref(entry)
		end
	end
	return places, entries
end

-- A place that is gone only costs the order, so most callers go on without it.
local function put_back(call, places)
	local moved, err = true, nil
	for _, place in ipairs(places) do
		local result, place_error = call("ReorderItems", place)
		moved, err = moved and result ~= nil, err or place_error
	end
	return moved or nil, err
end

function Store:all_places(call, items, views)
	local result = {}
	for _, view in ipairs(views) do
		local places, err = self:places(call, view, items)
		if not places then
			return nil, err
		end
		append(result, places)
	end
	return result
end

-- The lists whose order a change to the items can touch: the one on screen, and where the
-- projects are in the sidebar.
function Store:views_of(items)
	local views = { self.view }
	for _, item in ipairs(items) do
		if item.type == "project" then
			local area = item.attributes["area-id"]
			views[#views + 1] = area and { type = "area", id = area } or "sidebar"
		end
	end
	return views
end

-- Writes

function Store:write(fn)
	if self.edit then
		local ok, err = self:flush(self.edit)
		if not ok then
			return nil, err
		end
	end
	return self:run(function(call)
		self.stats = {}
		local value, err = fn(call)
		if value and self.peek then
			self.seen = self:visible(call, self.peek)
		end
		return value, err
	end)
end

-- What a list shows now, or nil when a read fails, which doesn't make the change a failure.
function Store:visible(call, view)
	local items = list(call, view)
	local today = view == "today" and items or items and list(call, "today")
	local deadlines = view == "upcoming" and today and list(call, "deadlines") or nil
	if not today or view == "upcoming" and not deadlines then
		return nil
	end
	return { view = view, items = items, today = ids_of(today), deadlines = deadlines }
end

-- Undo
--
-- A remembered change has steps, one per item: { type, id, was, is, fields }, with the
-- attributes before and after it. Undoing gives the steps that lead back again.

local NAMES = {
	when = "date",
	place = "list",
	trashed = "Trash",
	archived = "heading",
	["area-id"] = "area",
	[CHECKLIST] = "checklist",
}

local function status_of(attributes)
	return attributes.canceled and "canceled" or attributes.completed and "completed" or "open"
end

local function value_of(field, attributes)
	if field == "status" then
		return status_of(attributes)
	elseif field == "place" then
		return attributes["heading-id"] or attributes["list-id"] or ""
	end
	local value = attributes[field]
	return value ~= "" and value or nil
end

local function write_field(field, from, attributes)
	if field == "status" then
		local status = status_of(from)
		if status == "open" then
			attributes.completed, attributes.canceled = false, false
		else
			attributes[status], attributes["completion-date"] = true, from["completion-date"]
		end
	elseif field == "place" then
		-- The project alone clears the heading, and the heading alone sets the project.
		if from["heading-id"] then
			attributes["heading-id"] = from["heading-id"]
		else
			attributes["list-id"] = from["list-id"] or ""
		end
	elseif from[field] ~= nil then
		attributes[field] = copy(from[field])
	else
		attributes[field] = CLEARED[field]
	end
end

local function reversed_tags(was, is, now)
	local before, after, tags, has = {}, {}, {}, {}
	for _, title in ipairs(was) do
		before[title:lower()] = true
	end
	for _, title in ipairs(is) do
		after[title:lower()] = true
	end
	for _, title in ipairs(now) do
		if before[title:lower()] or not after[title:lower()] then
			has[title:lower()] = true
			tags[#tags + 1] = title
		end
	end
	for _, title in ipairs(was) do
		if not (after[title:lower()] or has[title:lower()]) then
			tags[#tags + 1] = title
		end
	end
	return tags
end

-- The ids of both lists: `base` in its order, the others after the one they follow.
local function woven(base, others)
	local ids, seen = {}, {}
	for _, row in ipairs(base) do
		if row.id then
			ids[#ids + 1] = row.id
			seen[row.id] = true
		end
	end
	local at = 0
	for _, row in ipairs(others) do
		if row.id and seen[row.id] then
			for i, id in ipairs(ids) do
				at = id == row.id and i or at
			end
		elseif row.id then
			at = at + 1
			table.insert(ids, at, row.id)
		end
	end
	return ids
end

local function same_order(a, b)
	local in_a, in_b, at = by_id(a), by_id(b), 0
	for _, row in ipairs(b) do
		if in_a[row.id] then
			repeat
				at = at + 1
			until not a[at] or in_b[a[at].id]
			if a[at].id ~= row.id then
				return false
			end
		end
	end
	return true
end

-- Only the rows that differ between `was` and `is` go back. Returns the rows to send, whether
-- a newer change stayed, and how many deleted rows found no room.
local function reversed_rows(was, is, now)
	local before, after, current = by_id(was), by_id(is), by_id(now)
	local moved = not same_order(was, is)
	local rows, kept = {}, false
	for _, id in ipairs(woven(moved and was or now, moved and now or was)) do
		local old, new, row = before[id], after[id], current[id]
		if not row then
			if old and not new then
				local attributes = { title = old.attributes.title }
				write_field("status", old.attributes, attributes)
				rows[#rows + 1] = { type = old.type, attributes = attributes }
			end
		else
			local attributes, touched = {}, false
			for _, field in ipairs({ "title", "status" }) do
				local theirs = value_of(field, row.attributes)
				if new and theirs ~= value_of(field, new.attributes) then
					touched = touched or not old or value_of(field, old.attributes) ~= value_of(field, new.attributes)
				elseif old and new and theirs ~= value_of(field, old.attributes) then
					write_field(field, old.attributes, attributes)
				end
			end
			kept = kept or touched
			if old or not new or touched then
				rows[#rows + 1] = updated(row, attributes)
			end
		end
	end
	local left = 0
	for i = #rows, 1, -1 do
		if #rows > lists.MAX_CHECKLIST and not rows[i].operation then
			table.remove(rows, i)
			left = left + 1
		end
	end
	return rows, kept, left
end

-- The attributes that take a step back, without the fields that changed again since. Also
-- returns those fields, and how many checklist items found no room.
local function reversed(step, now)
	local attributes, kept, left = {}, {}, 0
	for field in pairs(step.fields) do
		local was, is, theirs = value_of(field, step.was), value_of(field, step.is), value_of(field, now)
		if same(was, is) then
			-- Nothing to take back.
		elseif field == "tags" then
			attributes.tags = reversed_tags(was or {}, is or {}, theirs or {})
		elseif field == CHECKLIST then
			local rows, newer, without_room = reversed_rows(was or {}, is or {}, theirs or {})
			attributes[CHECKLIST], left = rows, without_room
			kept[#kept + 1] = newer and field or nil
		elseif same(theirs, is) then
			write_field(field, step.was, attributes)
		elseif not same(theirs, was) then
			kept[#kept + 1] = field
		end
	end
	return attributes, kept, left
end

local function came_from_inbox(step)
	local was = step.was
	return step.type == "to-do"
		and (step.fields.when or step.fields.place)
		and not (was.when or was["list-id"] or was["repeat"])
		and (step.is.when or step.is["list-id"])
end

-- Things has no way back into the Inbox, so the undo makes the to-do again there and
-- moves the other one to the Trash.
local function again_in_inbox(item, reverted)
	local attributes = copy(item.attributes)
	for key, value in pairs(reverted) do
		attributes[key] = value
	end
	for _, key in ipairs({
		"when",
		"list-id",
		"heading-id",
		"trashed",
		"new-in-today",
		"repeating-id",
		"modification-date",
	}) do
		attributes[key] = nil
	end
	for _, row in ipairs(attributes[CHECKLIST] or {}) do
		row.id = nil
	end
	return { type = "to-do", id = "again-" .. item.id, attributes = attributes }
end

-- `change` is { steps, places, views, items, headings }, all but the steps only where they
-- matter: the places to go back to, the lists they are in, the items that have them, and
-- headings the change made. Without a change the label says why there is no undo.
function Store:remember(label, change, redo)
	self.last = {
		label = label,
		redo = redo or false,
		run = change and function(call)
			return self:reverse(call, label, change, not redo)
		end,
	}
end

function Store:reverse(call, label, change, redo)
	local now, err = lookup(call, change.steps)
	if not now then
		return nil, err
	end
	local items = change.items or change.steps
	local places, places_error = self:all_places(call, items, change.views or {})
	if not places then
		return nil, places_error
	end
	local back, undone, kept, notes = {}, {}, {}, {}
	for _, step in ipairs(change.steps) do
		local item = now[step.id]
		if not item then
			notes[#notes + 1] = name({ attributes = step.was.title and step.was or step.is })
				.. " is no longer in Things"
		else
			local attributes, newer, left = reversed(step, item.attributes)
			if left > 0 then
				notes[#notes + 1] = "A checklist holds " .. lists.MAX_CHECKLIST .. " items, left out: " .. left
			end
			if came_from_inbox(step) then
				local moved = false
				for _, field in ipairs({ "when", "place" }) do
					moved = moved or not same(value_of(field, item.attributes), value_of(field, step.is))
				end
				if moved then
					attributes, newer = {}, { "place" }
				else
					back[#back + 1] = again_in_inbox(item, attributes)
					undone[#undone + 1] = { step = step, item = item, at = #back }
					back[#back + 1] = updated(item, { trashed = true })
					attributes = {}
				end
			end
			append(kept, newer)
			if next(attributes) then
				back[#back + 1] = updated(item, attributes)
				undone[#undone + 1] = { step = step, item = item, at = #back }
			end
		end
	end
	if #change.steps > 0 and #back == 0 and not change.headings then
		self.last = nil
		return nil, notes[1] or kept[1] and "Changed elsewhere since, so nothing was undone" or "Nothing to undo"
	end

	local result = { items = {} }
	if #back > 0 then
		result, err = save(call, back)
		if not result then
			return nil, err
		end
	end
	if change.headings then
		local deleted, delete_error = call("DeleteItems", { items = change.headings })
		if not deleted then
			return nil, delete_error
		end
	end
	local assigned = result.assignedIDs or {}
	local function follow(item)
		return { type = item.type, id = assigned["again-" .. item.id] or item.id }
	end
	local targets = {}
	for i, place in ipairs(change.places or {}) do
		targets[i] = {
			items = { follow(place.items[1]) },
			position = type(place.position) == "table" and { after = follow(place.position.after) } or place.position,
			list = place.list,
		}
	end
	local moved, move_error = put_back(call, targets)
	if #change.steps == 0 and not change.headings and not moved then
		return nil, move_error
	end

	local steps = {}
	for i, entry in ipairs(undone) do
		local after = result.items[entry.at]
		steps[i] = {
			type = after.type,
			id = after.id,
			was = entry.item.attributes,
			is = after.attributes,
			fields = entry.step.fields,
		}
	end
	if change.headings then
		self.last = nil
	else
		local followed = {}
		for i, item in ipairs(items) do
			followed[i] = follow(item)
		end
		self:remember(label, { steps = steps, places = places, views = change.views, items = followed }, redo)
	end

	local fields, seen = {}, {}
	for _, field in ipairs(kept) do
		if not seen[field] then
			seen[field] = true
			fields[#fields + 1] = NAMES[field] or field
		end
	end
	if #fields > 0 then
		table.sort(fields)
		table.insert(notes, 1, "Kept newer changes: " .. table.concat(fields, ", "))
	end
	local restored = {}
	for i, item in ipairs(#steps > 0 and steps or items) do
		restored[i] = ref(item)
	end
	return restored, notes[1] and table.concat(notes, ". ") or nil, assigned
end

function Store:undo()
	local edit = self.edit
	if edit then
		local ok, err = self:flush(edit)
		if not ok then
			return nil, err
		end
	end
	local last = self.last
	if not last then
		return nil, "Nothing to undo"
	elseif not last.run then
		return nil, last.label
	end
	return self:write(function(call)
		local items, note, assigned = last.run(call)
		if items and edit and edit.id then
			edit.id = assigned["again-" .. edit.id] or edit.id
			edit:begin()
			local found = lookup(call, { edit })
			local item = found and found[edit.id]
			if item and item.attributes.trashed and not edit.attributes.trashed then
				self.edit = nil
			elseif item then
				edit:sync(item)
			end
		end
		return items, note
	end)
end

local function made(item)
	return {
		type = item.type,
		id = item.id,
		was = { title = item.attributes and item.attributes.title, trashed = true },
		is = {},
		fields = { trashed = true },
	}
end

-- Changes

function Store:change(label, items, build, prepare)
	if self.edit and items[1] == self.edit and not self.edit.id then
		local ok, flush_error = self:flush(self.edit)
		if not ok then
			return nil, flush_error
		end
		if not self.edit.id then
			local attributes, build_error = build(self.edit)
			if not attributes then
				return nil, build_error
			end
			if attributes["list-id"] then
				self.edit:set("heading-id", "")
			end
			for key, value in pairs(attributes) do
				self.edit:set(key, value)
			end
			return items
		end
	end
	return self:write(function(call)
		local before, err = current(call, items)
		if not before then
			return nil, err
		end
		local changes, sent = {}, {}
		for _, item in ipairs(items) do
			local attributes, build_error = build(before[item.id])
			if not attributes then
				return nil, build_error
			end
			if before[item.id].attributes["repeat"] and (attributes.when or attributes.deadline) then
				return nil, name(before[item.id]) .. " repeats. Change its dates in Things."
			end
			for key, value in pairs(attributes) do
				local old = before[item.id].attributes
				local empty = value == "" or type(value) == "table" and next(value) == nil
				if same(not empty and value or nil, old[key]) and not (key == "list-id" and old["heading-id"]) then
					attributes[key] = nil
				end
			end
			if next(attributes) then
				changes[#changes + 1] = { before = before[item.id], attributes = attributes }
				sent[#sent + 1] = updated(item, attributes)
			end
		end
		if #sent == 0 then
			return items
		end
		local first, prepare_error = {}, nil
		if prepare then
			first, prepare_error = prepare(call)
			if not first then
				return nil, prepare_error
			end
		end
		local affected = {}
		for i, change in ipairs(changes) do
			affected[i] = change.before
		end
		local views = self:views_of(affected)
		local places, places_error = self:all_places(call, affected, views)
		if not places then
			return nil, places_error
		end
		local result, save_error = save(call, append(copy(first), sent))
		if not result then
			return nil, save_error
		end
		local returned, steps = {}, {}
		for _, item in ipairs(first) do
			if item.type == "project" then
				steps[#steps + 1] = made({ type = "project", id = result.assignedIDs[item.id] })
			end
		end
		for i, change in ipairs(changes) do
			local item, fields = result.items[#first + i], {}
			for key in pairs(change.attributes) do
				fields[(key == "list-id" or key == "heading-id") and "place" or key] = true
			end
			returned[i] = item
			steps[#steps + 1] = {
				type = item.type,
				id = item.id,
				was = change.before.attributes,
				is = item.attributes,
				fields = fields,
			}
		end
		local open = self.edit and by_id(returned)[self.edit.id]
		if open then
			self.edit:sync(open)
		end
		self:remember(label, { steps = steps, places = places, views = views })
		return returned
	end)
end

function Store:update(items, attributes)
	return self:change("Edit", items, function()
		return copy(attributes)
	end)
end

function Store:set_when(items, when)
	when = when == "today" and self.today() or when
	return self:change("When", items, function(item)
		return { when = when }
	end)
end

function Store:set_deadline(items, deadline)
	return self:change("Deadline", items, function(item)
		return { deadline = deadline or "" }
	end)
end

function Store:shift_when(items, days)
	return self:change("When", items, function(item)
		local when, today = item.attributes.when or "", self.today()
		local from = self:is_later(item) and day_of(when) or today
		local day = dates.add(from, days)
		if day <= today then
			if from == today then
				return {}
			end
			day = today
		end
		return { when = day .. (when:match("@.*") or "") }
	end)
end

function Store:shift_deadline(items, days)
	return self:change("Deadline", items, function(item)
		local deadline = item.attributes.deadline
		-- The first one is never overdue already.
		return { deadline = dates.add(deadline or self.today(), deadline and days or math.max(0, days)) }
	end)
end

function Store:change_tags(items, add, remove)
	local gone = {}
	for _, title in ipairs(remove or {}) do
		gone[title:lower()] = true
	end
	return self:change("Tags", items, function(item)
		local tags, has = {}, {}
		for _, titles in ipairs({ item.attributes.tags or {}, add or {} }) do
			for _, title in ipairs(titles) do
				if not (has[title:lower()] or gone[title:lower()]) then
					has[title:lower()] = true
					tags[#tags + 1] = title
				end
			end
		end
		return { tags = tags }
	end, function(call)
		return missing_tags(call, add or {})
	end)
end

function Store:move(items, target)
	local prepare
	if target.title and not target.id then
		if items[1] == self.edit and not self.edit.id then
			local project, err = self:create_project({ title = target.title })
			if not project then
				return nil, err
			end
			target = project
		else
			target = { type = "project", id = "new-project", title = target.title }
			prepare = function()
				return { { type = "project", id = target.id, attributes = { title = target.title } } }
			end
		end
	end
	return self:change("Move", items, function(item)
		if item.type == "project" then
			if target.type ~= "area" and target.type ~= "none" then
				return nil, "A project can only move into an area"
			end
			return { ["area-id"] = target.id or "" }
		elseif item.type ~= "to-do" then
			return nil, "Only to-dos and projects can move"
		elseif target.type == "heading" then
			return { ["heading-id"] = target.id }
		end
		return { ["list-id"] = target.id or "" }
	end, prepare)
end

function Store:trash(items)
	if items[1] == self.edit and not (self.edit.id or self.edit:has_content()) then
		self.edit = nil
		return items
	end
	return self:change("Delete", items, function(item)
		if item.type ~= "to-do" and item.type ~= "project" then
			return nil, "Only to-dos and projects go to the Trash"
		end
		return { trashed = true }
	end)
end

local STATUS_LABEL = { completed = "Complete", canceled = "Cancel", open = "Reopen" }

function Store:set_status(items, status)
	return self:write(function(call)
		local before, err = current(call, items)
		if not before then
			return nil, err
		end
		local changes, steps, repeating, lost = {}, {}, {}, nil
		local function step(item, is, fields)
			steps[#steps + 1] = { type = item.type, id = item.id, was = item.attributes, is = is, fields = fields }
		end
		for _, item in ipairs(items) do
			local now = before[item.id]
			if status == "open" and lists.is_done(now) then
				changes[#changes + 1] = updated(now, { completed = false, canceled = false })
				step(now, {}, { status = true })
				-- Reopening a to-do also reopens its project.
				local parent = now.attributes["list-id"]
				local found, lookup_error = lookup(call, parent and { { type = "project", id = parent } } or {})
				if not found then
					return nil, lookup_error
				end
				if found[parent] and lists.is_done(found[parent]) then
					step(found[parent], {}, { status = true })
				end
			elseif status ~= "open" and now.attributes["repeat"] then
				repeating[#repeating + 1] = now
			elseif status ~= "open" and not now.attributes[status] then
				changes[#changes + 1] = updated(now, { [status] = true })
				step(now, { [status] = true }, { status = true })
				if now.type == "project" and not lists.is_done(now) then
					-- Things names only the first ten effects, so the project is read before.
					local contents, list_error = list(call, now)
					if not contents then
						return nil, list_error
					end
					for _, child in ipairs(contents) do
						if child.type == "heading" and not child.attributes.archived then
							step(child, { archived = true }, { archived = true })
						elseif child.type == "to-do" and child.attributes["repeat"] then
							lost = name(now) .. " had a repeating to-do, which Things ended. This can’t be undone."
						elseif child.type == "to-do" and not lists.is_done(child) then
							step(child, { [status] = true }, { status = true })
						end
					end
				end
			end
		end
		if #repeating > 0 then
			local copies, copy_error = call("CreateNextCopiesOfRepeatingItems", { items = refs(repeating) })
			if not copies then
				return nil, copy_error
			end
			self:remember("The next copy was made but not finished. This can’t be undone.")
			local advanced, advanced_error = lookup(call, repeating)
			if not advanced then
				return nil, advanced_error
			end
			for _, item in ipairs(copies.items) do
				changes[#changes + 1] = updated(item, { [status] = true })
				steps[#steps + 1] = {
					type = item.type,
					id = item.id,
					was = { title = item.attributes.title, trashed = true },
					is = { [status] = true },
					fields = { status = true, trashed = true },
				}
			end
			for _, item in ipairs(repeating) do
				local rule = item.attributes["repeat"]
				if rule["after-completion"] or not rule.next or not advanced[item.id] then
					lost = name(item) .. " repeats after completion. This can’t be undone here."
				else
					step(item, advanced[item.id].attributes, { ["repeat"] = true })
				end
			end
		end
		if #changes == 0 then
			return items
		end
		local result, save_error = save(call, changes)
		if not result then
			return nil, save_error
		end
		self:remember(lost or STATUS_LABEL[status], not lost and { steps = steps } or nil)
		return result.items
	end)
end

function Store:complete(items)
	return self:set_status(items, "completed")
end

function Store:cancel(items)
	return self:set_status(items, "canceled")
end

function Store:reopen(items)
	return self:set_status(items, "open")
end

-- The entry that the items pass on their way up or down, nil at the end of their section, or
-- nil and why they can't move.
function Store:neighbour(view, entries, items, position)
	local wanted, section, siblings, first, last, count = by_id(items), nil, {}, nil, nil, 0
	for _, entry in ipairs(entries) do
		local own = wanted[entry.id] and self:section(entry, view)
		if own then
			if section and own ~= section then
				return nil, "Only items of the same section can move together"
			end
			section, count = own, count + 1
		end
	end
	if count < #items or not ordered_list(view) then
		return nil, "This list keeps its own order"
	end
	for _, entry in ipairs(entries) do
		if self:section(entry, view) == section then
			siblings[#siblings + 1] = entry
			if wanted[entry.id] then
				first, last = first or #siblings, #siblings
			end
		end
	end
	return siblings[position == "up" and first - 1 or last + 1]
end

-- The entries with the items one place up or down, without asking Things, and the position that
-- says so to `reorder`. It names the entry they passed, so one that is added elsewhere meanwhile
-- doesn't matter. At the end of the section there is nothing to return.
function Store:shifted(view, entries, items, position)
	local neighbour, err = self:neighbour(view, entries, items, position)
	if not neighbour then
		return nil, nil, err
	end
	local wanted, block, result = by_id(items), {}, {}
	for _, entry in ipairs(entries) do
		block[#block + 1] = wanted[entry.id] and entry or nil
	end
	for _, entry in ipairs(entries) do
		if entry.id == neighbour.id then
			append(result, position == "up" and block or { entry })
			append(result, position == "up" and { entry } or block)
		elseif not wanted[entry.id] then
			result[#result + 1] = entry
		end
	end
	return result, { [position == "up" and "before" or "after"] = ref(neighbour) }
end

function Store:reorder(items, position, view)
	view = view or self.view
	local area = items[1].attributes["area-id"]
	if view == "sidebar" and area then
		view = { type = "area", id = area }
	end
	return self:write(function(call)
		local places, entries = self:places(call, view, items)
		if not places then
			return nil, entries
		end
		local neighbour, neighbour_error = self:neighbour(view, entries, items, position)
		if neighbour_error then
			return nil, neighbour_error
		end
		local target = position
		if position == "up" or position == "down" then
			if not neighbour then
				return items
			end
			target = { [position == "up" and "before" or "after"] = ref(neighbour) }
		end
		local moved = {}
		for i, place in ipairs(places) do
			moved[i] = place.items[1]
		end
		local result, err = call("ReorderItems", { items = moved, position = target, list = ordered_list(view) })
		if not result then
			return nil, err
		end
		self:remember("Reorder", { steps = {}, places = places, views = { view }, items = moved })
		return result.items
	end)
end

function Store:duplicate(items)
	return self:write(function(call)
		local result, err = call("DuplicateItems", { items = refs(items) })
		if not result then
			return nil, err
		end
		local headings, others, is_result = {}, {}, by_id(result.items)
		for _, item in ipairs(result.items) do
			local kind = item.type == "heading" and headings or others
			kind[#kind + 1] = ref(item)
		end
		if #headings > 0 then
			for _, id in pairs(result.duplicatedIDs) do
				if not is_result[id] then
					others[#others + 1] = { type = "to-do", id = id }
				end
			end
		end
		local steps = {}
		for i, item in ipairs(others) do
			steps[i] = made(item)
		end
		self:remember("Duplicate", {
			steps = steps,
			views = { self.view },
			headings = headings[1] and headings or nil,
		})
		return result.items
	end)
end

function Store:create_project(attributes)
	return self:write(function(call)
		local result, err = save(call, { { type = "project", attributes = attributes } })
		if not result then
			return nil, err
		end
		self:remember("New project", { steps = { made(result.items[1]) } })
		return result.items[1]
	end)
end

function Store:create_heading(project_id, title, after)
	return self:write(function(call)
		local result, err =
			save(call, { { type = "heading", attributes = { title = title, ["list-id"] = project_id } } })
		if not result then
			return nil, err
		end
		local heading = result.items[1]
		if after then
			put_back(call, {
				{
					items = { ref(heading) },
					position = { after = ref(after) },
					list = { type = "project", id = project_id },
				},
			})
		end
		self:remember("New heading", { steps = {}, headings = { ref(heading) } })
		return heading
	end)
end

function Store:preview_area_deletion(area_id)
	return self:run(function(call)
		local result, err = call("DeleteItems", { items = { { type = "area", id = area_id } }, dryRun = true })
		if not result then
			return nil, err
		end
		local deleted = (result.moreEffects or {}).delete or {}
		local preview = { projects = deleted.project or 0, todos = deleted["to-do"] or 0 }
		for _, effect in ipairs(result.effects or {}) do
			if effect.operation == "delete" then
				local kind = effect.type == "project" and "projects" or effect.type == "to-do" and "todos"
				if kind then
					preview[kind] = preview[kind] + 1
				end
			end
		end
		return preview
	end)
end

local function delete_for_good(self, item, label)
	return self:write(function(call)
		local result, err = call("DeleteItems", { items = { item } })
		if not result then
			return nil, err
		end
		self:remember(label)
		return result.items
	end)
end

function Store:delete_area(area_id)
	return delete_for_good(self, { type = "area", id = area_id }, "Deleting an area can’t be undone")
end

function Store:delete_heading(heading)
	return delete_for_good(self, ref(heading), "The heading is deleted, which can’t be undone")
end

-- Edit buffer

local Edit = {}
Edit.__index = Edit

local function new_row(attributes, id)
	return { type = "checklist-item", id = id, attributes = attributes, dirty = {} }
end

local function new_edit(fields)
	fields.attributes = fields.attributes or {}
	fields.dirty, fields.removed = {}, {}
	local edit = setmetatable(fields, Edit)
	edit:begin()
	return edit
end

-- What the next undo step covers: the fields changed from here on, as they were and as the
-- last save left them.
function Edit:begin()
	self.fields, self.was, self.is = {}, {}, {}
end

function Edit:mark(field)
	-- A value that came from elsewhere since the last save is what undo goes back to.
	local newer = field ~= CHECKLIST
		and not self.dirty[field]
		and value_of(field, self.attributes) ~= value_of(field, self.is)
	if not self.fields[field] or newer then
		self.fields[field] = true
		self.was[field] = copy(self.attributes[field])
	end
	self.dirty[field] = true
end

function Edit:set(field, value)
	if self.id and field ~= "title" and field ~= "notes" then
		error("Change " .. field .. " of a stored item through the store")
	end
	if self.attributes[field] == value or (self.attributes[field] == nil and value == "") then
		return
	end
	self:mark(field)
	self.attributes[field] = value
end

function Edit:rows()
	local rows = self.attributes[CHECKLIST]
	if not rows then
		rows = {}
		self.attributes[CHECKLIST] = rows
	end
	return rows
end

local function index_of(rows, row)
	for i, candidate in ipairs(rows) do
		if candidate == row then
			return i
		end
	end
end

-- The same for a row: one that was added elsewhere, or changed there since the last save.
function Edit:mark_row(row)
	self:mark(CHECKLIST)
	local was, is = self.was[CHECKLIST], self.is[CHECKLIST]
	local before = by_id(was or {})[row.id]
	if row.id and not before and not row.sent then
		local rows = self:rows()
		for _, side in ipairs({ was, is }) do
			local known, at = by_id(side), 0
			for i = 1, index_of(rows, row) do
				at = known[rows[i].id] and index_of(side, known[rows[i].id]) or at
			end
			table.insert(side, at + 1, { type = row.type, id = row.id, attributes = copy(row.attributes) })
		end
	elseif before and is then
		local saved = by_id(is)[row.id]
		for key, field in pairs({ title = "title", completed = "status" }) do
			if
				saved
				and not row.dirty[key]
				and value_of(field, row.attributes) ~= value_of(field, saved.attributes)
			then
				before.attributes[key] = row.attributes[key]
				before.attributes.canceled = row.attributes.canceled
			end
		end
	end
end

function Edit:add_check(title, after)
	local rows = self:rows()
	self:mark(CHECKLIST)
	local row = new_row({ title = title or "" })
	table.insert(rows, after and index_of(rows, after) + 1 or #rows + 1, row)
	return row
end

function Edit:set_check(row, title)
	if (row.attributes.title or "") == title then
		return
	end
	self:mark_row(row)
	row.attributes.title = title
	row.dirty.title = true
end

function Edit:tick_check(row)
	self:mark_row(row)
	local open = not lists.is_done(row)
	row.attributes.completed, row.attributes.canceled = open, nil
	row.dirty.completed = true
end

function Edit:remove_check(row)
	local rows = self:rows()
	self:mark_row(row)
	table.remove(rows, index_of(rows, row))
	if row.id then
		self.removed[row.id] = true
	end
end

function Edit:move_check(row, position)
	local rows = self:rows()
	local from = index_of(rows, row)
	local to = ({ up = from - 1, down = from + 1, top = 1, bottom = #rows })[position]
	if to < 1 or to > #rows or to == from then
		return
	end
	self:mark(CHECKLIST)
	table.remove(rows, from)
	table.insert(rows, to, row)
end

function Edit:has_content()
	if filled(self.attributes.title) or filled(self.attributes.notes) then
		return true
	end
	for _, row in ipairs(self.attributes[CHECKLIST] or {}) do
		if filled(row.attributes.title) then
			return true
		end
	end
	return false
end

-- Brings the rows together with what Things has now. Rows stay the same tables, so a cursor
-- that holds one keeps its place.
function Edit:merge_checklist(remote)
	local theirs, rows, mine, unsaved = by_id(remote), {}, {}, false
	for _, row in ipairs(self:rows()) do
		local item = row.id and theirs[row.id]
		if row.id and not item and next(row.dirty) then
			row.id = nil
		end
		if item then
			mine[row.id] = row
			if not row.dirty.title then
				row.attributes.title = item.attributes.title
			end
			if not row.dirty.completed then
				row.attributes.completed = item.attributes.completed
				row.attributes.canceled = item.attributes.canceled
			end
		end
		if item or not row.id then
			rows[#rows + 1] = row
			unsaved = unsaved or not row.id
		end
	end
	local previous
	for _, item in ipairs(remote) do
		if not mine[item.id] and not self.removed[item.id] then
			local row
			for _, candidate in ipairs(rows) do
				-- Created by a save whose answer got lost.
				if not row and not candidate.id and candidate.sent and candidate.sent == item.attributes.title then
					row = candidate
				end
			end
			if row then
				row.id = item.id
			else
				row = new_row(copy(item.attributes), item.id)
				table.insert(rows, previous and index_of(rows, previous) + 1 or 1, row)
			end
			mine[item.id] = row
		end
		previous = mine[item.id] or previous
	end
	if not self.dirty[CHECKLIST] and not unsaved then
		rows = {}
		for _, item in ipairs(remote) do
			rows[#rows + 1] = mine[item.id]
		end
	end
	self.attributes[CHECKLIST] = rows
end

function Edit:sync(item)
	local rows = self.attributes[CHECKLIST]
	local fresh = copy(item.attributes)
	local remote = fresh[CHECKLIST] or {}
	for field in pairs(self.dirty) do
		fresh[field] = self.attributes[field]
	end
	fresh[CHECKLIST] = rows
	self.attributes = fresh
	if rows or #remote > 0 then
		self:merge_checklist(remote)
	end
end

function Edit:checklist_to_send()
	local items, new = {}, {}
	for i, row in ipairs(self:rows()) do
		if row.id then
			local attributes = {}
			if row.dirty.title then
				attributes.title = row.attributes.title
			end
			if row.dirty.completed then
				attributes.completed = row.attributes.completed
			end
			items[#items + 1] = { type = row.type, operation = "update", id = row.id, attributes = attributes }
		elseif filled(row.attributes.title) then
			local id = "row-" .. i
			new[id] = row
			row.sent = row.attributes.title
			items[#items + 1] = {
				type = row.type,
				id = id,
				attributes = { title = row.attributes.title, completed = row.attributes.completed },
			}
		end
	end
	return items, new
end

local function take_row_ids(new, result)
	for id, row in pairs(new) do
		row.id = (result.assignedIDs or {})[id]
	end
end

-- Keeps what this save left in Things, without the rows and row changes of others.
function Edit:saved(attributes)
	for field in pairs(self.dirty) do
		if field ~= CHECKLIST then
			self.is[field], self.attributes[field] = attributes[field], attributes[field]
		end
	end
	if not self.dirty[CHECKLIST] then
		return
	end
	local known, mine = by_id(self.is[CHECKLIST] or self.was[CHECKLIST] or {}), by_id(self:rows())
	local rows, stored = {}, by_id(attributes[CHECKLIST] or {})
	for _, item in ipairs(attributes[CHECKLIST] or {}) do
		local row, before = mine[item.id], known[item.id]
		if before then
			local now = copy(before)
			if row and row.dirty.title then
				now.attributes.title = item.attributes.title
			end
			if row and row.dirty.completed then
				now.attributes.completed, now.attributes.canceled = item.attributes.completed, item.attributes.canceled
			end
			rows[#rows + 1] = now
		elseif row and row.sent then
			rows[#rows + 1] = copy(item)
		end
	end
	for _, before in ipairs(self.is[CHECKLIST] or self.was[CHECKLIST] or {}) do
		if before.id and not stored[before.id] and not self.removed[before.id] then
			rows[#rows + 1] = before
		end
	end
	self.is[CHECKLIST] = rows
end

local function write_stored(call, edit)
	local attributes, new = {}, {}
	for field in pairs(edit.dirty) do
		attributes[field] = edit.attributes[field]
	end
	if edit.dirty[CHECKLIST] then
		local found, err = current(call, { edit })
		if not found then
			return nil, err
		end
		edit:merge_checklist(found[edit.id].attributes[CHECKLIST] or {})
		attributes[CHECKLIST], new = edit:checklist_to_send()
	end
	local result, err = save(call, { updated(edit, attributes) })
	if not result then
		return nil, err
	end
	take_row_ids(new, result)
	edit:saved(result.items[1].attributes)
	return true
end

-- A create whose answer got lost may still have reached Things: its creation date finds it.
local function created_before(call, edit)
	local items, err = read(call, "FindItems", {
		types = { "to-do" },
		status = ANY_STATUS,
		["creation-date"] = { from = dates.add(edit.sent_at:sub(1, 10), -1) },
	})
	if not items then
		return nil, err
	end
	for _, item in ipairs(items) do
		if item.attributes["creation-date"] == edit.sent_at and (item.attributes.title or "") == edit.sent_title then
			return item
		end
	end
	return false
end

local function write_new(call, edit, now)
	if edit.sent_at then
		local item, err = created_before(call, edit)
		if item == nil then
			return nil, err
		end
		if item then
			edit.id = item.id
			return write_stored(call, edit)
		end
	end
	local attributes = {}
	for field, value in pairs(edit.attributes) do
		if value ~= "" and field ~= CHECKLIST then
			attributes[field] = copy(value)
		end
	end
	edit.sent_at, edit.sent_title = os.date("!%Y-%m-%dT%H:%M:%SZ", now), attributes.title or ""
	attributes["creation-date"] = edit.sent_at
	local new
	attributes[CHECKLIST], new = edit:checklist_to_send()
	local items, err = {}, nil
	if attributes.tags then
		items, err = missing_tags(call, attributes.tags)
		if not items then
			return nil, err
		end
	end
	items[#items + 1] = { type = "to-do", id = "new-to-do", attributes = attributes }
	local result, save_error = save(call, items)
	if not result then
		return nil, save_error
	end
	edit.id = result.assignedIDs["new-to-do"]
	take_row_ids(new, result)
	if edit.after then
		local below_heading = edit.after.type == "heading"
		put_back(call, {
			{
				items = { ref(edit) },
				position = below_heading and "top" or { after = ref(edit.after) },
				list = ordered_list(edit.view),
			},
		})
	end
	return true
end

-- Read the to-do again, since the list can be seconds old. Without an answer the editor can
-- still open the listed copy and show the error alongside it.
function Store:detail(item)
	local found, err = self:run(function(call)
		return lookup(call, { item })
	end)
	if found and not found[item.id] then
		return nil, name(item) .. " is no longer in Things"
	end
	return found and found[item.id] or item, err
end

function Store:open(item)
	if self.edit then
		local ok, err = self:close(self.edit)
		if not ok then
			return nil, err
		end
	end
	local fresh, err = self:detail(item)
	if not fresh then
		return nil, err
	end
	local edit = new_edit({ type = item.type, id = item.id, attributes = copy(fresh.attributes) })
	for _, row in ipairs(edit.attributes[CHECKLIST] or {}) do
		row.dirty = {}
	end
	self.edit = edit
	return edit, err
end

-- `day` is the one that `after` is listed under in Upcoming.
function Store:new_todo(view, after, day)
	if self.edit then
		local ok, err = self:close(self.edit)
		if not ok then
			return nil, err
		end
	end
	local attributes = {}
	local near = after and after.attributes or {}
	if view == "today" then
		attributes.when = (near.when or ""):sub(1, 7) == "evening" and "evening" or self.today()
	elseif view == "anytime" or view == "someday" then
		attributes.when = view
	elseif view == "tomorrow" or view == "upcoming" then
		attributes.when = view == "upcoming" and day or dates.add(self.today(), 1)
	elseif type(view) == "table" and (view.type == "project" or view.type == "area") then
		attributes["list-id"] = view.id
	end
	local grouped = view == "anytime" or view == "someday" or (view == "today" and self.group_today)
	if after and (grouped or view.type == "project") then
		if after.type == "to-do" then
			attributes["list-id"] = near["list-id"] or attributes["list-id"]
			attributes["heading-id"] = near["heading-id"]
		elseif after.type == "heading" then
			attributes["heading-id"] = after.id
		else
			attributes["list-id"] = after.id
		end
	end
	self.edit = new_edit({ type = "to-do", created = true, attributes = attributes, view = view, after = after })
	return self.edit
end

function Store:flush(edit)
	if not next(edit.dirty) or not (edit.id or edit:has_content()) then
		return true
	end
	local ok, err = self:run(function(call)
		if edit.id then
			return write_stored(call, edit)
		end
		return write_new(call, edit, self.now())
	end)
	if not ok then
		return nil, err
	end
	edit.dirty = {}
	for _, row in ipairs(edit.attributes[CHECKLIST] or {}) do
		row.dirty = {}
	end
	self.stats = {}
	if edit.created then
		self:remember("New to-do", { steps = { made(edit) }, views = { edit.view } })
	else
		local step = { type = edit.type, id = edit.id, was = edit.was, is = edit.is, fields = edit.fields }
		self:remember("Edit", { steps = { step } })
	end
	return true
end

function Store:close(edit)
	local ok, err = self:flush(edit)
	if not ok then
		return nil, err
	end
	self:discard(edit)
	return true
end

-- Lets go of what is still unsaved.
function Store:discard(edit)
	if self.edit == edit then
		self.edit = nil
	end
end

return Store
