package.path = "lua/?.lua;" .. package.path
local Store = require("things.store")

local TODAY = "2026-12-23"
local CHECKLIST = "checklist-items"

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

-- A small Things, with the behaviour recorded from version 3.26: atomic writes, assigned ids,
-- ten effects at most, no way back into the Inbox, restored and moved items at the end.
local function new_things()
	local things = { items = {}, page = 3, calls = {}, sessions = 0 }
	local next_id, cursors = 0, {}
	local assigned, effects

	local function find(id)
		for i, item in ipairs(things.items) do
			if item.id == id then
				return item, i
			end
		end
	end
	things.find = find

	local function clean(attributes)
		for key, value in pairs(attributes) do
			if value == false or value == "" or (type(value) == "table" and next(value) == nil) then
				attributes[key] = nil
			end
		end
	end

	local function to_end(item)
		local _, i = find(item.id)
		table.remove(things.items, i)
		table.insert(things.items, item)
	end

	local function done(item)
		return item.attributes.completed or item.attributes.canceled
	end
	local function day(item)
		local when = item.attributes.when or ""
		return when:match("^%d+%-%d+%-%d+")
	end
	local function in_today(item)
		return (day(item) and day(item) <= TODAY) or (item.attributes.when or ""):sub(1, 7) == "evening"
	end
	local function later(item)
		return item.attributes.when == "someday" or (day(item) and day(item) > TODAY)
	end
	local function in_trash(item)
		local parent = find(item.attributes["list-id"])
		return item.attributes.trashed or (parent and parent.attributes.trashed)
	end

	local function each(test)
		local result = {}
		for _, item in ipairs(things.items) do
			if test(item) then
				result[#result + 1] = item
			end
		end
		return result
	end
	local function live(kind, test)
		return each(function(item)
			return (item.type == kind or kind == nil)
				and not in_trash(item)
				and not item.attributes.logged
				and test(item)
		end)
	end

	local lists = {
		inbox = function()
			return live("to-do", function(item)
				return not item.attributes.when and not item.attributes["list-id"]
			end)
		end,
		anytime = function()
			return live("to-do", function(item)
				local parent = find(item.attributes["list-id"])
				return (item.attributes.when == "anytime" or in_today(item)) and not (parent and later(parent))
			end)
		end,
		someday = function()
			return live(nil, function(item)
				return item.attributes.when == "someday"
			end)
		end,
		upcoming = function()
			return live(nil, function(item)
				return day(item) and day(item) > TODAY
			end)
		end,
		deadlines = function()
			return live(nil, function(item)
				return item.attributes.deadline
			end)
		end,
		logbook = function()
			return each(function(item)
				return done(item) and not in_trash(item)
			end)
		end,
		trash = function()
			return each(function(item)
				return item.attributes.trashed
			end)
		end,
		tags = function()
			return live("tag", function()
				return true
			end)
		end,
		["all-projects"] = function()
			return live("project", function(item)
				return not done(item)
			end)
		end,
		sidebar = function()
			local result = live("project", function(item)
				return not item.attributes["area-id"] and not later(item) and not done(item)
			end)
			for _, area in
				ipairs(live("area", function()
					return true
				end))
			do
				result[#result + 1] = area
			end
			return result
		end,
	}
	function lists.today()
		local result = {}
		for _, evening in ipairs({ false, true }) do
			for _, item in ipairs(live(nil, in_today)) do
				if ((item.attributes.when):sub(1, 7) == "evening") == evening then
					result[#result + 1] = item
				end
			end
		end
		return result
	end
	local function project(id)
		local result = live("to-do", function(item)
			return item.attributes["list-id"] == id and not item.attributes["heading-id"]
		end)
		for _, heading in
			ipairs(live("heading", function(item)
				return item.attributes["list-id"] == id
			end))
		do
			result[#result + 1] = heading
			for _, item in
				ipairs(live("to-do", function(item)
					return item.attributes["heading-id"] == heading.id
				end))
			do
				result[#result + 1] = item
			end
		end
		return result
	end

	local function contents(list)
		if type(list) == "string" then
			return assert(lists[list], "unknown list " .. list)()
		elseif list.type == "project" then
			return project(list.id)
		end
		return live(nil, function(item)
			return item.attributes["list-id"] == list.id or item.attributes["area-id"] == list.id
		end)
	end

	local function paged(items)
		local function page(from)
			local result = { items = {} }
			for i = from, math.min(#items, from + things.page - 1) do
				result.items[#result.items + 1] = copy(items[i])
			end
			if from + things.page <= #items then
				result.nextCursor = "cursor" .. #cursors + 1
				cursors[#cursors + 1] = function()
					return page(from + things.page)
				end
			end
			return result
		end
		return page(1)
	end

	local function new_id(wanted)
		next_id = next_id + 1
		local id = "id" .. next_id
		if wanted then
			assigned[wanted] = id
		end
		return id
	end

	local function effect(operation, item, attributes)
		effects[#effects + 1] = { type = item.type, id = item.id, operation = operation, attributes = attributes }
	end

	local function set_checklist(item, rows, creating)
		local old, result, seen = {}, {}, {}
		for _, row in ipairs(item.attributes[CHECKLIST] or {}) do
			old[row.id] = row
		end
		for _, row in ipairs(rows) do
			local new
			if row.operation == "update" then
				if creating or not old[row.id] or seen[row.id] then
					return 'Cannot update checklist item with ID "' .. row.id .. '"'
				end
				seen[row.id] = true
				new = old[row.id]
			else
				new = { type = "checklist-item", id = new_id(row.id), attributes = {} }
			end
			for key, value in pairs(row.attributes) do
				new.attributes[key] = value
			end
			clean(new.attributes)
			result[#result + 1] = new
		end
		item.attributes[CHECKLIST] = result
	end

	local function set(item, attributes, creating)
		attributes = copy(attributes)
		local old = item.attributes
		attributes.title = attributes.title and attributes.title:gsub("\n", " ")
		if
			attributes.when
			and not (
				attributes.when:match("^%d%d%d%d%-%d%d%-%d%d")
				or attributes.when:match("^evening")
				or attributes.when == "anytime"
				or attributes.when == "someday"
			)
		then
			return "Invalid arguments: when"
		end
		if item.type == "heading" and attributes.trashed ~= nil then
			return "Invalid arguments: trashed isn't allowed"
		end
		if old["repeat"] and (attributes.completed or attributes.canceled) then
			return "Cannot update field for a repeating task"
		end
		for _, title in ipairs(attributes.tags or {}) do
			local known = false
			for _, tag in ipairs(lists.tags()) do
				known = known or tag.attributes.title:lower() == title:lower()
			end
			if not known then
				return 'Cannot find tag "' .. title .. '"'
			end
		end
		for _, key in ipairs({ "list-id", "heading-id", "area-id" }) do
			local id = attributes[key]
			if id and id ~= "" then
				attributes[key] = assigned[id] or id
				if not find(attributes[key]) then
					return "Cannot find list " .. id
				end
			end
		end
		if attributes[CHECKLIST] then
			local err = set_checklist(item, attributes[CHECKLIST], creating)
			if err then
				return err
			end
			attributes[CHECKLIST] = nil
		end
		local closing = (attributes.completed or attributes.canceled) and not done(item)
		local reopening = done(item)
			and attributes.completed ~= true
			and attributes.canceled ~= true
			and (attributes.completed == false or attributes.canceled == false)
		local moved = attributes["list-id"] or attributes["heading-id"]
		if attributes["heading-id"] and attributes["heading-id"] ~= "" then
			attributes["list-id"] = find(attributes["heading-id"]).attributes["list-id"]
		elseif attributes["list-id"] then
			attributes["heading-id"] = ""
		end
		if attributes["list-id"] and attributes["list-id"] ~= "" and item.type == "to-do" and not old.when then
			attributes.when = attributes.when or "anytime"
		end
		local restored = old.trashed and attributes.trashed == false
		if attributes.completed then
			old.canceled = nil
		elseif attributes.canceled then
			old.completed = nil
		end
		for key, value in pairs(attributes) do
			old[key] = value
		end
		if closing then
			old["completion-date"] = attributes["completion-date"] or TODAY .. "T10:00:00Z"
			if item.type == "project" then
				for _, child in ipairs(project(item.id)) do
					local change = {
						[attributes.canceled and "canceled" or "completed"] = true,
						["completion-date"] = old["completion-date"],
					}
					if child.type == "heading" then
						child.attributes.archived = true
						effect("update", child, { archived = true })
					elseif child.attributes["repeat"] then
						local _, i = find(child.id)
						table.remove(things.items, i)
						effect("delete", child)
					elseif not done(child) then
						for key, value in pairs(change) do
							child.attributes[key] = value
						end
						effect("update", child, change)
					end
				end
			end
		elseif reopening then
			old.completed, old.canceled, old["completion-date"] = nil, nil, nil
			local parent = find(old["list-id"])
			if parent and done(parent) then
				parent.attributes.completed, parent.attributes.canceled, parent.attributes["completion-date"] =
					nil, nil, nil
				effect("update", parent, { completed = false })
			end
		end
		clean(old)
		if not creating and (moved or restored) then
			to_end(item)
		end
	end

	local tools = {}

	function tools.GetSettings()
		return { groupTodayByList = things.group_today }
	end

	function tools.GetListContents(args)
		if args.cursor then
			return cursors[tonumber(args.cursor:match("%d+"))]()
		end
		return paged(contents(args.list))
	end

	function tools.FindItems(args)
		if args.cursor then
			return cursors[tonumber(args.cursor:match("%d+"))]()
		end
		local function has(values, value)
			for _, candidate in ipairs(values) do
				if candidate == value then
					return true
				end
			end
			return false
		end
		local function contains(text, part)
			return (text or ""):lower():find(part:lower(), 1, true) ~= nil
		end
		return paged(each(function(item)
			local a = item.attributes
			local status = a.completed and "completed" or a.canceled and "canceled" or "open"
			local actionable = item.type == "to-do" or item.type == "project"
			if args.ids and not has(args.ids, item.id) then
				return false
			elseif args.types and not has(args.types, item.type) then
				return false
			elseif actionable and not has(args.status or { "open" }, status) then
				return false
			elseif not actionable and args.status then
				return false
			elseif args.parent and a["list-id"] ~= args.parent.id and a["heading-id"] ~= args.parent.id then
				return false
			elseif args.archived ~= nil and (a.archived or false) ~= args.archived then
				return false
			elseif args.title and not contains(a.title, args.title) then
				return false
			elseif args.notes and not contains(a.notes, args.notes) then
				return false
			elseif args["creation-date"] and (a["creation-date"] or "") < args["creation-date"].from then
				return false
			end
			if args.checklistItems then
				local hit = false
				for _, row in ipairs(a[CHECKLIST] or {}) do
					hit = hit or contains(row.attributes.title, args.checklistItems)
				end
				return hit
			end
			return true
		end))
	end

	function tools.CreateOrUpdateItems(args)
		assigned, effects = {}, {}
		local result = { items = {} }
		for _, change in ipairs(args.items) do
			local item
			if change.operation == "update" then
				item = find(change.id)
				if not item then
					return nil, 'Cannot update with ID "' .. tostring(change.id) .. '" because it does not exist.'
				end
				local err = set(item, change.attributes, false)
				if err then
					return nil, err
				end
			else
				item = { type = change.type, id = new_id(change.id), attributes = {} }
				if change.type == "heading" then
					table.insert(things.items, 1, item)
				else
					table.insert(things.items, item)
				end
				local err = set(item, change.attributes, true)
				if err then
					return nil, err
				end
				if item.type == "project" and not item.attributes.when then
					item.attributes.when = "anytime"
				end
			end
			result.items[#result.items + 1] = copy(item)
		end
		if next(assigned) then
			result.assignedIDs = assigned
		end
		if #effects > 0 then
			result.effects = {}
			for i = 1, math.min(10, #effects) do
				result.effects[i] = copy(effects[i])
			end
			for i = 11, #effects do
				local e = effects[i]
				result.moreEffects = result.moreEffects or {}
				local more = result.moreEffects
				more[e.operation] = more[e.operation] or {}
				more[e.operation][e.type] = (more[e.operation][e.type] or 0) + 1
			end
		end
		return result
	end

	function tools.ReorderItems(args)
		local function section(item)
			local a = item.attributes
			if args.list == "today" then
				local evening = (a.when or ""):sub(1, 7) == "evening"
				return item.type .. tostring(evening) .. (things.group_today and not evening and a["list-id"] or "")
			end
			return item.type
				.. (a["list-id"] or a["area-id"] or "")
				.. (a["heading-id"] or "")
				.. (a.when == "someday" and "someday" or "")
		end
		local listed = {}
		for _, item in ipairs(contents(args.list)) do
			listed[item.id] = not (type(args.list) == "table" and day(item) and day(item) > TODAY)
		end
		local first = find(args.items[1].id)
		local anchor = type(args.position) == "table" and find((args.position.before or args.position.after).id)
		for _, wanted in ipairs(args.items) do
			local item = find(wanted.id)
			if not item or not listed[wanted.id] then
				return nil, "isn't ordered in the given list."
			elseif section(item) ~= section(first) or (anchor and section(anchor) ~= section(first)) then
				return nil, "aren't ordered together"
			end
		end
		local moving, result = {}, { items = {} }
		for i, wanted in ipairs(args.items) do
			local item, at = find(wanted.id)
			moving[i] = item
			table.remove(things.items, at)
			result.items[i] = copy(item)
		end
		local at
		if anchor then
			local _, i = find(anchor.id)
			at = args.position.before and i or i + 1
		else
			for i, item in ipairs(things.items) do
				if section(item) == section(first) then
					if args.position == "top" then
						at = at or i
					else
						at = i + 1
					end
				end
			end
		end
		for i, item in ipairs(moving) do
			table.insert(things.items, (at or #things.items + 1) + i - 1, item)
		end
		return result
	end

	function tools.DuplicateItems(args)
		local result = { items = {}, duplicatedIDs = {} }
		assigned = {}
		local function duplicate(item, heading)
			local new = copy(item)
			new.id = new_id()
			new.attributes["heading-id"] = heading or new.attributes["heading-id"]
			result.duplicatedIDs[item.id] = new.id
			local _, i = find(item.id)
			table.insert(things.items, i + 1, new)
			return new
		end
		for _, wanted in ipairs(args.items) do
			local item = find(wanted.id)
			local children = item.type == "heading"
					and each(function(child)
						return child.attributes["heading-id"] == item.id
					end)
				or {}
			local new = duplicate(item)
			for _, child in ipairs(children) do
				duplicate(child, new.id)
			end
			result.items[#result.items + 1] = copy(new)
		end
		return result
	end

	function tools.DeleteItems(args)
		effects = {}
		local result = { items = {}, effects = {} }
		for _, wanted in ipairs(args.items) do
			local item, i = find(wanted.id)
			if not item then
				return nil, "does not exist"
			end
			result.items[#result.items + 1] = copy(item)
			if item.type == "area" then
				for _, child in ipairs(contents(item)) do
					result.effects[#result.effects + 1] = { type = child.type, id = child.id, operation = "delete" }
				end
				result.moreEffects = things.more_effects
			end
			if not args.dryRun then
				table.remove(things.items, i)
				for _, child in ipairs(things.items) do
					if child.attributes["heading-id"] == item.id then
						child.attributes["heading-id"] = nil
					end
				end
			end
		end
		return result
	end

	function tools.CreateNextCopiesOfRepeatingItems(args)
		local result = { items = {} }
		assigned = {}
		for _, wanted in ipairs(args.items) do
			local item = find(wanted.id)
			local new = copy(item)
			new.id = new_id()
			new.attributes["repeat"], new.attributes["repeating-id"] = nil, item.id
			table.insert(things.items, new)
			item.attributes["repeat"].next = "2027-03-08"
			result.items[#result.items + 1] = copy(new)
		end
		return result
	end

	local WRITES = {
		CreateOrUpdateItems = true,
		ReorderItems = true,
		DuplicateItems = true,
		DeleteItems = true,
		CreateNextCopiesOfRepeatingItems = true,
	}

	function things.session(fn)
		things.sessions = things.sessions + 1
		if things.missing then
			return nil, "Things for Mac is missing", true
		end
		local dead
		local value, session_error = fn(function(tool, args)
			if dead then
				return nil, dead
			end
			things.calls[#things.calls + 1] = { tool = tool, args = copy(args) }
			if things.hangs then
				dead = "Things did not answer"
				things.timeouts = (things.timeouts or 0) + 1
				return nil, dead, true
			end
			if things.fail == tool then
				things.fail = nil
				return nil, "refused"
			end
			local before = copy(things.items)
			local result, err = tools[tool](copy(args))
			if not result and WRITES[tool] then
				things.items = before
			end
			if result and things.lose == tool then
				things.lose = nil
				dead = "Things did not answer"
				return nil, dead, true
			end
			return result, err
		end)
		return value, session_error, dead ~= nil
	end

	function things.add(kind, title, attributes)
		assigned = {}
		local item = { type = kind, id = title, attributes = attributes or {} }
		item.attributes.title = title
		things.items[#things.items + 1] = item
		return item
	end

	function things.titles(view)
		local result = {}
		for i, item in ipairs(contents(view)) do
			result[i] = item.attributes.title or "-"
		end
		return table.concat(result, " ")
	end

	function things.rows(id)
		local result = {}
		for i, row in ipairs(find(id).attributes[CHECKLIST] or {}) do
			result[i] = (row.attributes.title or "-") .. (row.attributes.completed and "*" or "")
		end
		return table.concat(result, " ")
	end

	return things
end

local GARDEN = { type = "project", id = "garden" }

local function setup()
	local things = new_things()
	things.add("area", "home")
	things.add("project", "garden", { when = "anytime" })
	things.add("project", "house", { when = "anytime", ["area-id"] = "home" })
	things.add("project", "attic", { when = "someday", ["area-id"] = "home" })
	things.add("tag", "errand")
	things.add("to-do", "idea")
	things.add("to-do", "a", { when = "anytime", ["list-id"] = "garden" })
	things.add("to-do", "b", { when = "anytime", ["list-id"] = "garden" })
	things.add("to-do", "c", { when = "anytime", ["list-id"] = "garden" })
	things.add("heading", "h", { ["list-id"] = "garden" })
	things.add("to-do", "h1", { when = TODAY, ["list-id"] = "garden", ["heading-id"] = "h" })
	things.add("to-do", "h2", { when = "evening@20:00", ["list-id"] = "garden", ["heading-id"] = "h" })
	things.add("to-do", "old", {
		when = "anytime",
		["list-id"] = "garden",
		completed = true,
		["completion-date"] = "2026-12-01T08:00:00Z",
	})
	things.add("to-do", "box", { when = "anytime", ["list-id"] = "attic" })
	local clock = { time = 1000000 }
	local store = Store.new({
		session = things.session,
		today = function()
			return TODAY
		end,
		now = function()
			return clock.time
		end,
	})
	return store, things, clock
end

local function item(things, id)
	return copy(things.find(id))
end

local function with_checklist(things)
	things.find("a").attributes[CHECKLIST] = {
		{ type = "checklist-item", id = "r1", attributes = { title = "one" } },
		{ type = "checklist-item", id = "r2", attributes = { title = "two", completed = true } },
		{ type = "checklist-item", id = "r3", attributes = { title = "three" } },
	}
end

local function rows(edit)
	local result = {}
	for i, row in ipairs(edit.attributes[CHECKLIST] or {}) do
		result[i] = (row.attributes.title or "-") .. (row.attributes.completed and "*" or "")
	end
	return table.concat(result, " ")
end

local function eq(actual, expected)
	if actual ~= expected then
		error(("expected %s, got %s"):format(tostring(expected), tostring(actual)), 2)
	end
end

local function same(actual, expected)
	local function text(value)
		if type(value) ~= "table" then
			return tostring(value)
		end
		local keys, parts = {}, {}
		for key in pairs(value) do
			keys[#keys + 1] = key
		end
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		for i, key in ipairs(keys) do
			parts[i] = tostring(key) .. "=" .. text(value[key])
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	if text(actual) ~= text(expected) then
		error("expected " .. text(expected) .. "\n     got " .. text(actual), 2)
	end
end

local function by_id(items)
	local result = {}
	for _, entry in ipairs(items) do
		result[entry.id] = copy(entry)
	end
	return result
end

local tests, names = {}, {}
local test = setmetatable({}, {
	__newindex = function(_, name, fn)
		names[#names + 1] = name
		tests[name] = fn
	end,
})

-- Reads

test["a project snapshot has its rows, headings, progress and logged to-dos"] = function()
	local store, things = setup()
	things.find("old").attributes.logged = true
	local snapshot = assert(store:load(GARDEN))
	eq(#snapshot.items, 6)
	eq(snapshot.headings.h.attributes.title, "h")
	eq(#snapshot.logged, 1)
	eq(snapshot.logged[1].id, "old")
	eq(snapshot.progress.garden, 1 / 6)
	eq(snapshot.counts.inbox, 1)
	eq(snapshot.counts.today, 2)
	eq(snapshot.today.h1 and snapshot.today.h2, true)
	eq(snapshot.projects.attic.attributes.title, "attic")
	eq(#snapshot.sidebar, 2)
	eq(snapshot.sidebar[2].id, "home")
	eq(#snapshot.sidebar[2].items, 1)
	eq(snapshot.sidebar[2].items[1].id, "house")
end

test["done to-dos leave the counts"] = function()
	local store, things = setup()
	things.find("h1").attributes.completed = true
	eq(store:load("today").counts.today, 1)
end

test["a done to-do that is still listed is not logged as well"] = function()
	local store = setup()
	eq(#store:load(GARDEN).logged, 0)
end

test["a tag view knows its tag"] = function()
	local store = setup()
	eq(store:load({ type = "tag", id = "errand" }).tag.attributes.title, "errand")
end

test["the trash costs no progress reads for its projects"] = function()
	local store, things = setup()
	for i = 1, 5 do
		things.add("project", "bin" .. i, { trashed = true })
	end
	store:load("trash")
	for _, call in ipairs(things.calls) do
		local parent = call.args.parent
		assert(not (parent and parent.id:find("bin", 1, true)))
	end
end

test["a finished project is full"] = function()
	local store, things = setup()
	things.add("project", "done", { completed = true })
	eq(store:load("logbook", 99).progress.done, 1)
end

test["the logbook loads by the page and asks for more"] = function()
	local store, things = setup()
	for i = 1, 7 do
		things.add("to-do", "log" .. i, { completed = true })
	end
	local snapshot = store:load("logbook")
	eq(#snapshot.items, 3)
	assert(snapshot.more)
	snapshot = store:load("logbook", 4)
	eq(#snapshot.items, 6)
	snapshot = store:load("logbook", 7)
	eq(#snapshot.items, 8)
	eq(snapshot.more, nil)
end

test["upcoming brings the deadlines"] = function()
	local store, things = setup()
	things.find("a").attributes.deadline = "2026-12-25"
	eq(store:load("upcoming").deadlines[1].id, "a")
	eq(store:load("today").deadlines, nil)
end

test["progress is cached, and a write refreshes it"] = function()
	local store, things, clock = setup()
	store:load(GARDEN)
	things.find("a").attributes.completed = true
	eq(store:load(GARDEN).progress.garden, 1 / 6)
	clock.time = clock.time + 60
	eq(store:load(GARDEN).progress.garden, 2 / 6)
	store:complete({ item(things, "b") })
	eq(store:load(GARDEN).progress.garden, 3 / 6)
end

test["a failed page fails the whole read"] = function()
	local store, things = setup()
	things.fail = "FindItems"
	local snapshot, err = store:load(GARDEN)
	eq(snapshot, nil)
	eq(err, "refused")
	things.missing = true
	snapshot, err = store:load(GARDEN)
	eq(err, "Things for Mac is missing")
end

test["search finds to-dos everywhere, also in a someday project, but nothing trashed or logged"] = function()
	local store, things = setup()
	things.add("project", "bin", { trashed = true, when = "anytime" })
	things.add("to-do", "binned", { ["list-id"] = "bin", when = "anytime" })
	things.add("heading", "bin heading", { ["list-id"] = "bin" })
	things.add("to-do", "logged", { ["list-id"] = "garden", when = "anytime", completed = true, logged = true })
	local found = assert(store:search())
	local ids = by_id(found.todos)
	assert(ids.idea and ids.a and ids.h1 and ids.h2 and ids.box)
	eq(ids.old.attributes.completed, true)
	eq(ids.logged or ids.binned, nil)
	eq(found.progress.garden, 2 / 7)
	eq(found.progress.attic, 0)
	eq(#found.headings, 1)
	eq(#found.areas, 1)
	eq(#found.tags, 1)
	eq(#found.projects, 3)
end

test["continue search looks into notes, checklists and the logbook"] = function()
	local store, things = setup()
	with_checklist(things)
	things.find("b").attributes.notes = "Two bags"
	things.add("to-do", "two done", { completed = true })
	things.add("project", "bin", { trashed = true })
	things.add("to-do", "two binned", { completed = true, ["list-id"] = "bin" })
	local ids = by_id(store:continue_search("two").items)
	assert(ids.a and ids.b and ids["two done"])
	eq(ids["two binned"], nil)
	eq(#store:continue_search(" ").items, 0)
end

-- Writes

test["completing and undoing keeps what was done before"] = function()
	local store, things = setup()
	store:load(GARDEN)
	local before = copy(things.items)
	assert(store:complete({ item(things, "a"), item(things, "old") }))
	eq(things.find("a").attributes.completed, true)
	eq(things.find("old").attributes["completion-date"], "2026-12-01T08:00:00Z")
	assert(store:undo())
	same(things.items, before)
end

test["without a change there is nothing to undo"] = function()
	local store = setup()
	local undone, err = store:undo()
	eq(undone, nil)
	eq(err, "Nothing to undo")
end

test["undoing a completed project reopens exactly its open to-dos, beyond ten"] = function()
	local store, things = setup()
	for i = 1, 14 do
		things.add("to-do", "more" .. i, { when = "anytime", ["list-id"] = "garden" })
	end
	things.add("heading", "archived", { ["list-id"] = "garden", archived = true })
	store:load(GARDEN)
	local before = copy(things.items)
	for _, action in ipairs({ "complete", "cancel" }) do
		assert(store[action](store, { item(things, "garden") }))
		eq(things.find("more14").attributes[action == "complete" and "completed" or "canceled"], true)
		assert(store:undo())
		same(things.items, before)
	end
end

test["undoing a reopened to-do restores its date and its project"] = function()
	local store, things = setup()
	store:complete({ item(things, "garden") })
	local before = copy(things.items)
	assert(store:reopen({ item(things, "old") }))
	eq(things.find("garden").attributes.completed, nil)
	assert(store:undo())
	same(things.items, before)
end

test["a project whose repeating to-do ended says that it cannot be undone"] = function()
	local store, things = setup()
	things.add(
		"to-do",
		"rep",
		{ ["list-id"] = "garden", ["repeat"] = { every = 1, unit = "day", next = "2027-03-01" } }
	)
	assert(store:complete({ item(things, "garden") }))
	local undone, err = store:undo()
	eq(undone, nil)
	assert(err:find("can’t be undone", 1, true))
end

test["completing a repeating to-do completes its next copy"] = function()
	local store, things = setup()
	things.add("to-do", "rep", { when = "2027-03-01", ["repeat"] = { every = 1, unit = "week", next = "2027-03-01" } })
	local done = assert(store:complete({ item(things, "rep") }))
	eq(done[1].attributes["repeating-id"], "rep")
	eq(done[1].attributes.completed, true)
	assert(store:undo())
	eq(things.find("rep").attributes["repeat"].next, "2027-03-01")
	eq(things.find(done[1].id).attributes.trashed, true)
end

test["a repeating to-do keeps its dates, and so does the selection around it"] = function()
	local store, things = setup()
	things.add("to-do", "rep", { when = "2027-03-01", ["repeat"] = { every = 1, unit = "week", next = "2027-03-01" } })
	local before = copy(things.items)
	local selection = { item(things, "a"), item(things, "rep") }
	for _, try in ipairs({
		{ "set_when", "someday" },
		{ "set_deadline", "2027-01-01" },
		{ "shift_when", 1 },
		{ "shift_deadline", 1 },
		{ "update", { when = "someday" } },
	}) do
		local result, err = store[try[1]](store, selection, try[2])
		eq(result, nil)
		assert(err:find("repeats", 1, true))
	end
	same(things.items, before)
end

test["when, deadline and shifting, each with undo"] = function()
	local store, things = setup()
	store:load(GARDEN)
	local before = copy(things.items)
	local a, h2 = { item(things, "a") }, { item(things, "h2") }
	local function check(id, field, expected)
		eq(things.find(id).attributes[field], expected)
		assert(store:undo())
		same(things.items, before)
	end
	assert(store:set_when(a, "today"))
	check("a", "when", TODAY)
	assert(store:set_when(a, "2027-01-04@08:00"))
	check("a", "when", "2027-01-04@08:00")
	assert(store:set_deadline(a, "2027-01-04"))
	check("a", "deadline", "2027-01-04")
	assert(store:shift_when(h2, 10))
	check("h2", "when", "2027-01-02@20:00")
	assert(store:shift_when(a, 1))
	check("a", "when", "2026-12-24")
	assert(store:shift_deadline(a, -1))
	check("a", "deadline", TODAY)
	assert(store:shift_deadline(a, 7))
	check("a", "deadline", "2026-12-30")
	things.find("a").attributes.deadline = "2026-12-20"
	before = copy(things.items)
	assert(store:shift_deadline(a, -1))
	check("a", "deadline", "2026-12-19")
	things.find("a").attributes.when = "2026-12-24"
	before = copy(things.items)
	assert(store:shift_when(a, -3))
	check("a", "when", TODAY)
	things.find("a").attributes.when = "2026-12-01"
	before = copy(things.items)
	assert(store:shift_when(a, 1))
	check("a", "when", "2026-12-24")
	local last = store.last
	assert(store:shift_when(a, -1))
	eq(store.last, last)
end

test["scheduling an Inbox to-do is undone with a new one in the Inbox"] = function()
	local store, things = setup()
	things.find("idea").attributes.notes = "keep"
	things.find("idea").attributes[CHECKLIST] =
		{ { type = "checklist-item", id = "x", attributes = { title = "row" } } }
	things.add("to-do", "second")
	store:load("inbox")
	assert(store:set_when({ item(things, "idea") }, "today"))
	local back = assert(store:undo())
	eq(things.titles("inbox"), "idea second")
	local again = things.find(back[1].id)
	assert(again.id ~= "idea")
	eq(again.attributes.notes, "keep")
	eq(things.rows(again.id), "row")
	eq(things.find("idea").attributes.trashed, true)
end

test["tags change per item, and a new one is created in the same call"] = function()
	local store, things = setup()
	things.find("a").attributes.tags = { "errand" }
	local both = { item(things, "a"), item(things, "b") }
	local calls = #things.calls
	assert(store:change_tags(both, { "Errand", "calm" }))
	same(things.find("a").attributes.tags, { "errand", "calm" })
	same(things.find("b").attributes.tags, { "Errand", "calm" })
	local writes = 0
	for i = calls + 1, #things.calls do
		writes = writes + (things.calls[i].tool == "CreateOrUpdateItems" and 1 or 0)
	end
	eq(writes, 1)
	assert(store:undo())
	same(things.find("a").attributes.tags, { "errand" })
	eq(things.find("b").attributes.tags, nil)
	assert(store:change_tags(both, {}, { "ERRAND" }))
	eq(things.find("a").attributes.tags, nil)
end

test["moving goes to a project, a heading, an area or a new project, and back to its place"] = function()
	local store, things = setup()
	store:load(GARDEN)
	local before = things.titles(GARDEN)
	local pair = { item(things, "a"), item(things, "h1") }
	for _, target in ipairs({
		{ type = "project", id = "house" },
		{ type = "area", id = "home" },
		{ type = "none" },
	}) do
		assert(store:move(pair, target))
		eq(things.find("h1").attributes["list-id"], target.id)
		eq(things.find("h1").attributes["heading-id"], nil)
		assert(store:undo())
		eq(things.titles(GARDEN), before)
		eq(things.find("h1").attributes["heading-id"], "h")
	end
	assert(store:move({ item(things, "a") }, { type = "heading", id = "h" }))
	eq(things.find("a").attributes["heading-id"], "h")
	assert(store:undo())
	eq(things.titles(GARDEN), before)

	assert(store:move(pair, { type = "project", title = "shed" }))
	local shed = things.find(things.find("a").attributes["list-id"])
	eq(shed.attributes.title, "shed")
	assert(store:undo())
	eq(things.titles(GARDEN), before)
	eq(shed.attributes.trashed or things.find(shed.id).attributes.trashed, true)

	local _, err = store:move({ item(things, "house") }, GARDEN)
	eq(err, "A project can only move into an area")
	assert(store:move({ item(things, "garden") }, { type = "area", id = "home" }))
	eq(things.find("garden").attributes["area-id"], "home")
	assert(store:undo())
	eq(things.find("garden").attributes["area-id"], nil)
end

test["trash and undo keep the order"] = function()
	local store, things = setup()
	store:load(GARDEN)
	local before = things.titles(GARDEN)
	assert(store:trash({ item(things, "a"), item(things, "b"), item(things, "h1") }))
	eq(things.titles(GARDEN), "c old h h2")
	assert(store:undo())
	eq(things.titles(GARDEN), before)
	local _, err = store:trash({ item(things, "h") })
	eq(err, "Only to-dos and projects go to the Trash")
end

test["duplicates go to the Trash on undo, a heading with its to-dos"] = function()
	local store, things = setup()
	local before = things.titles(GARDEN)
	assert(store:duplicate({ item(things, "a") }))
	eq(things.titles(GARDEN), "a a b c old h h1 h2")
	assert(store:undo())
	eq(things.titles(GARDEN), before)
	assert(store:duplicate({ item(things, "h") }))
	assert(store:undo())
	eq(things.titles(GARDEN), before)
end

test["reordering one or more items, with undo"] = function()
	local store, things = setup()
	store:load(GARDEN)
	local function check(ids, position, expected)
		local items = {}
		for i, id in ipairs(ids) do
			items[i] = item(things, id)
		end
		local before = things.titles(GARDEN)
		assert(store:reorder(items, position))
		eq(things.titles(GARDEN), expected)
		if before ~= expected then
			assert(store:undo())
			eq(things.titles(GARDEN), before)
		end
	end
	check({ "b" }, "up", "b a c old h h1 h2")
	check({ "b" }, "down", "a c b old h h1 h2")
	check({ "c" }, "top", "c a b old h h1 h2")
	check({ "a" }, "bottom", "b c old a h h1 h2")
	check({ "c", "a" }, "down", "b old a c h h1 h2")
	check({ "a" }, "up", "a b c old h h1 h2")
	check({ "h2" }, "up", "a b c old h h2 h1")
	local _, err = store:reorder({ item(things, "a"), item(things, "h1") }, "down")
	eq(err, "Only items of the same section can move together")
end

test["this evening has one order across projects, also when today is grouped"] = function()
	local store, things = setup()
	things.group_today = true
	things.add("to-do", "e", { when = "evening" })
	store:load("today")
	assert(store:reorder({ item(things, "e") }, "up"))
	eq(things.titles("today"), "h1 e h2")
	assert(store:undo())
	eq(things.titles("today"), "h1 h2 e")
end

test["today reorders its own list, evening apart"] = function()
	local store, things = setup()
	things.add("to-do", "t", { when = TODAY })
	store:load("today")
	assert(store:reorder({ item(things, "t") }, "up"))
	eq(things.titles("today"), "t h1 h2")
	eq(things.calls[#things.calls].args.list, "today")
	things.group_today = true
	store:load("today")
	local moves = #things.calls
	assert(store:reorder({ item(things, "t") }, "down"))
	assert(things.calls[#things.calls].tool ~= "ReorderItems" and #things.calls > moves)
end

test["the sidebar orders projects, areas and the projects inside an area"] = function()
	local store, things = setup()
	things.add("project", "zoo", { when = "anytime" })
	things.add("project", "hall", { when = "anytime", ["area-id"] = "home" })
	store:load("today")
	assert(store:reorder({ item(things, "zoo") }, "up", "sidebar"))
	eq(things.titles("sidebar"), "zoo garden home")
	assert(store:undo())
	eq(things.titles("sidebar"), "garden zoo home")
	assert(store:reorder({ item(things, "hall") }, "up", "sidebar"))
	eq(things.titles({ type = "area", id = "home" }), "hall house attic")
end

test["projects and headings are created and taken back"] = function()
	local store, things = setup()
	local project = assert(store:create_project({ title = "shed", ["area-id"] = "home" }))
	eq(things.find(project.id).attributes["area-id"], "home")
	assert(store:undo())
	eq(things.find(project.id).attributes.trashed, true)
	local heading = assert(store:create_heading("garden", "later", item(things, "h")))
	eq(things.titles(GARDEN), "a b c old h h1 h2 later")
	assert(store:undo())
	eq(things.find(heading.id), nil)
end

test["deleting an area is announced and final"] = function()
	local store, things = setup()
	things.more_effects = { delete = { project = 1, ["to-do"] = 20 }, update = { ["to-do"] = 5 } }
	local preview = assert(store:preview_area_deletion("home"))
	eq(preview.projects, 3)
	eq(preview.todos, 20)
	assert(things.find("home"))
	assert(store:delete_area("home"))
	eq(things.find("home"), nil)
	local undone, err = store:undo()
	eq(undone, nil)
	eq(err, "Deleting an area can’t be undone")
end

test["deleting a heading keeps its to-dos and is final"] = function()
	local store, things = setup()
	assert(store:delete_heading(item(things, "h")))
	eq(things.find("h"), nil)
	eq(item(things, "h1").attributes["list-id"], "garden")
	eq(item(things, "h1").attributes["heading-id"], nil)
	local undone, err = store:undo()
	eq(undone, nil)
	eq(err, "The heading is deleted, which can’t be undone")
end

test["a refused write changes nothing and keeps the previous undo"] = function()
	local store, things = setup()
	assert(store:complete({ item(things, "a") }))
	local before = copy(things.items)
	things.fail = "CreateOrUpdateItems"
	local result, err = store:set_when({ item(things, "b") }, "someday")
	eq(result, nil)
	eq(err, "refused")
	same(things.items, before)
	things.fail = "CreateOrUpdateItems"
	eq(store:undo(), nil)
	assert(store:undo())
	eq(things.find("a").attributes.completed, nil)
end

test["an item that is gone is named"] = function()
	local store = setup()
	local result, err = store:complete({ { type = "to-do", id = "gone", attributes = { title = "Ghost" } } })
	eq(result, nil)
	eq(err, "“Ghost” is no longer in Things")
end

-- Edit buffer

test["a flush writes only the dirty fields"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	things.find("a").attributes.notes = "from the phone"
	edit:set("title", "a!")
	assert(store:flush(edit))
	eq(things.find("a").attributes.title, "a!")
	eq(things.find("a").attributes.notes, "from the phone")
	same(things.calls[#things.calls].args.items[1].attributes, { title = "a!" })
	local sessions = things.sessions
	assert(store:flush(edit))
	eq(things.sessions, sessions)
end

test["a poll updates clean fields and leaves typed ones"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "typing")
	things.find("a").attributes.title = "phone title"
	things.find("a").attributes.notes = "phone notes"
	things.find("a").attributes.deadline = "2027-01-01"
	store:load("inbox")
	eq(edit.attributes.title, "typing")
	eq(edit.attributes.notes, "phone notes")
	eq(edit.attributes.deadline, "2027-01-01")
	assert(store:flush(edit))
	eq(things.find("a").attributes.title, "typing")
end

test["clearing a field is an edit too"] = function()
	local store, things = setup()
	things.find("a").attributes.notes = "old notes"
	local edit = store:open(item(things, "a"))
	edit:set("notes", "")
	store:load(GARDEN)
	eq(edit.attributes.notes, "")
	assert(store:close(edit))
	eq(things.find("a").attributes.notes, nil)
	assert(store:undo())
	eq(things.find("a").attributes.notes, "old notes")
end

test["a failed flush keeps everything typed, and the next one writes it"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	edit:set("title", "typed")
	edit:set_check(edit.attributes[CHECKLIST][1], "uno")
	edit:add_check("four")
	for _, tool in ipairs({ "FindItems", "CreateOrUpdateItems" }) do
		things.fail = tool
		local ok, err = store:flush(edit)
		eq(ok, nil)
		eq(err, "refused")
		store:load(GARDEN)
		eq(edit.attributes.title, "typed")
		eq(rows(edit), "uno two* three four")
	end
	assert(store:flush(edit))
	eq(things.find("a").attributes.title, "typed")
	eq(things.rows("a"), "uno two* three four")
	eq(next(edit.dirty), nil)
end

test["a new checklist row gains its id once"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	local row = edit:add_check("milk")
	assert(store:flush(edit))
	assert(row.id)
	edit:set_check(row, "oat milk")
	local second = edit:add_check("bread", row)
	assert(store:flush(edit))
	eq(things.rows("a"), "oat milk bread")
	store:load(GARDEN)
	eq(edit.attributes[CHECKLIST][1], row)
	eq(edit.attributes[CHECKLIST][2], second)
end

test["an empty row stays local until something is typed"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local row = edit:add_check("", edit.attributes[CHECKLIST][1])
	assert(store:flush(edit))
	eq(things.rows("a"), "one two* three")
	store:load(GARDEN)
	eq(edit.attributes[CHECKLIST][2], row)
	edit:set_check(row, "and a half")
	assert(store:flush(edit))
	eq(things.rows("a"), "one and a half two* three")
end

test["ticking, moving and removing rows"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local list = edit.attributes[CHECKLIST]
	local one, two, three = list[1], list[2], list[3]
	edit:tick_check(one)
	edit:tick_check(two)
	edit:move_check(three, "top")
	assert(store:flush(edit))
	eq(things.rows("a"), "three one* two")
	edit:remove_check(one)
	assert(store:flush(edit))
	store:load(GARDEN)
	eq(rows(edit), "three two")
	edit:move_check(three, "up")
	eq(next(edit.dirty), nil)
end

test["the checklist takes the changes of the phone while it is edited here"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local list = edit.attributes[CHECKLIST]
	edit:set_check(list[3], "tres")
	edit:remove_check(list[1])
	local stored = things.find("a").attributes[CHECKLIST]
	stored[2].attributes.completed = nil
	table.insert(stored, { type = "checklist-item", id = "p1", attributes = { title = "phone" } })
	assert(store:flush(edit))
	eq(things.rows("a"), "two tres phone")
	eq(rows(edit), "two tres phone")
end

test["a row deleted on the phone goes away, unless it was edited here"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local three = edit.attributes[CHECKLIST][3]
	edit:set_check(three, "tres")
	things.find("a").attributes[CHECKLIST] = { { type = "checklist-item", id = "r1", attributes = { title = "one" } } }
	assert(store:flush(edit))
	eq(things.rows("a"), "one tres")
	assert(three.id and three.id ~= "r3")
end

test["a clean checklist follows the order of the phone"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local one = edit.attributes[CHECKLIST][1]
	local stored = things.find("a").attributes[CHECKLIST]
	stored[1], stored[3] = stored[3], stored[1]
	store:load(GARDEN)
	eq(rows(edit), "three two* one")
	eq(edit.attributes[CHECKLIST][3], one)
end

test["an edit session is one undo step"] = function()
	local store, things = setup()
	with_checklist(things)
	store:load(GARDEN)
	local edit = store:open(item(things, "a"))
	local list = edit.attributes[CHECKLIST]
	edit:set("title", "x")
	assert(store:flush(edit))
	edit:set("title", "xy")
	edit:set("notes", "n")
	edit:remove_check(list[2])
	assert(store:flush(edit))
	edit:tick_check(edit.attributes[CHECKLIST][1])
	edit:add_check("four")
	edit:add_check("")
	assert(store:close(edit))
	eq(things.rows("a"), "one* three four")
	assert(store:undo())
	eq(things.find("a").attributes.title, "a")
	eq(things.find("a").attributes.notes, nil)
	eq(things.rows("a"), "one two* three")
end

test["undo while the to-do is open brings the buffer back as well"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "x")
	assert(store:undo())
	eq(edit.attributes.title, "a")
	edit:set("title", "y")
	assert(store:close(edit))
	assert(store:undo())
	eq(things.find("a").attributes.title, "a")
end

test["an open Inbox to-do follows its undo to the new id"] = function()
	local store, things = setup()
	store:load("inbox")
	local edit = store:open(item(things, "idea"))
	assert(store:set_when({ edit }, "today"))
	assert(store:undo())
	assert(edit.id ~= "idea")
	edit:set("title", "better idea")
	assert(store:close(edit))
	eq(things.titles("inbox"), "better idea")
end

test["a new to-do is created once, with its first content"] = function()
	local store, things = setup()
	store:load(GARDEN)
	local count = #things.items
	local edit = store:new_todo(GARDEN, item(things, "a"))
	edit:set("title", " ")
	assert(store:flush(edit))
	eq(#things.items, count)
	edit:set("title", "n")
	edit:add_check("row")
	assert(store:flush(edit))
	edit:set("title", "new")
	assert(store:close(edit))
	eq(#things.items, count + 1)
	eq(things.titles(GARDEN), "a new b c old h h1 h2")
	eq(things.rows(edit.id), "row")
	assert(store:undo())
	eq(things.find(edit.id).attributes.trashed, true)
end

test["an empty new to-do leaves no trace"] = function()
	local store, things = setup()
	local sessions = things.sessions
	local edit = store:new_todo("today")
	assert(store:set_when({ edit }, "someday"))
	assert(store:set_deadline({ edit }, "2027-01-01"))
	assert(store:close(edit))
	eq(things.sessions, sessions)
	eq(store.edit, nil)
	edit = store:new_todo("today")
	assert(store:trash({ edit }))
	eq(store.edit, nil)
	eq(things.sessions, sessions)
end

test["pickers work on a new to-do before and after its first save"] = function()
	local store, things = setup()
	local edit = store:new_todo("inbox")
	assert(store:set_when({ edit }, "today"))
	assert(store:change_tags({ edit }, { "brand new" }))
	assert(store:move({ edit }, { type = "project", title = "shed" }))
	edit:set("title", "n")
	assert(store:set_deadline({ edit }, "2027-01-01"))
	local attributes = things.find(edit.id).attributes
	eq(attributes.when, TODAY)
	eq(attributes.deadline, "2027-01-01")
	same(attributes.tags, { "brand new" })
	eq(things.find(attributes["list-id"]).attributes.title, "shed")
end

test["moving an empty new to-do leaves its heading behind"] = function()
	local store, things = setup()
	for _, target in ipairs({ { type = "project", id = "house" }, { type = "none" } }) do
		local edit = store:new_todo(GARDEN, item(things, "h1"))
		assert(store:move({ edit }, target))
		edit:set("title", "n")
		assert(store:flush(edit))
		eq(things.find(edit.id).attributes["list-id"], target.id)
		eq(things.find(edit.id).attributes["heading-id"], nil)
	end
end

test["the open to-do shows a picker change right away"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	assert(store:set_when({ edit }, "today"))
	eq(edit.attributes.when, TODAY)
end

-- Undo next to changes made elsewhere

test["undoing an edit keeps the checklist items the phone added, before and after the last save"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local list = edit.attributes[CHECKLIST]
	edit:set_check(list[1], "uno")
	edit:add_check("mine")
	table.insert(
		things.find("a").attributes[CHECKLIST],
		1,
		{ type = "checklist-item", id = "p1", attributes = { title = "phone" } }
	)
	assert(store:flush(edit))
	edit:remove_check(list[2])
	assert(store:close(edit))
	table.insert(
		things.find("a").attributes[CHECKLIST],
		{ type = "checklist-item", id = "p2", attributes = { title = "late" } }
	)
	eq(things.rows("a"), "phone uno three mine late")
	local undone, note = store:undo()
	assert(undone)
	eq(note, nil)
	eq(things.rows("a"), "phone one two* three late")
end

test["undoing a deletion restores checklist items up to 100"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	edit:remove_check(edit.attributes[CHECKLIST][3])
	edit:remove_check(edit.attributes[CHECKLIST][1])
	assert(store:close(edit))
	local stored = things.find("a").attributes[CHECKLIST]
	for i = 1, 98 do
		stored[#stored + 1] = { type = "checklist-item", id = "p" .. i, attributes = { title = "phone" } }
	end
	local undone, note = store:undo()
	assert(undone)
	eq(#things.find("a").attributes[CHECKLIST], 100)
	eq(things.rows("a"):sub(1, 14), "one two* phone")
	eq(note, "A checklist holds 100 items, left out: 1")
end

test["undoing an edit keeps rows that were changed or deleted elsewhere since"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local list = edit.attributes[CHECKLIST]
	edit:set_check(list[1], "uno")
	edit:tick_check(list[1])
	edit:set_check(list[3], "tres")
	assert(store:close(edit))
	local stored = things.find("a").attributes[CHECKLIST]
	stored[1].attributes.title = "phone one"
	table.remove(stored, 3)
	local undone, note = store:undo()
	assert(undone)
	eq(things.rows("a"), "phone one two*")
	eq(note, "Kept newer changes: checklist")
end

test["undoing an edit keeps newer text and says so"] = function()
	local store, things = setup()
	things.find("a").attributes.notes = "old"
	local edit = store:open(item(things, "a"))
	edit:set("title", "x")
	edit:set("notes", "mine")
	assert(store:close(edit))
	things.find("a").attributes.notes = "mine, and more from the phone"
	things.find("a").attributes.deadline = "2027-01-01"
	local undone, note = store:undo()
	assert(undone)
	eq(note, "Kept newer changes: notes")
	eq(things.find("a").attributes.title, "a")
	eq(things.find("a").attributes.notes, "mine, and more from the phone")
	eq(things.find("a").attributes.deadline, "2027-01-01")
end

test["a later save of another field does not claim the phone's title"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "x")
	assert(store:flush(edit))
	things.find("a").attributes.title = "phone"
	edit:set("notes", "n")
	assert(store:close(edit))
	local _, note = store:undo()
	eq(note, "Kept newer changes: title")
	eq(things.find("a").attributes.title, "phone")
	eq(things.find("a").attributes.notes, nil)
end

test["back in the Inbox a to-do has its newest content"] = function()
	local store, things = setup()
	store:load("inbox")
	assert(store:set_when({ item(things, "idea") }, "today"))
	local stored = things.find("idea").attributes
	stored.notes, stored.deadline = "newer", "2027-01-01"
	stored[CHECKLIST] = { { type = "checklist-item", id = "x", attributes = { title = "row" } } }
	local back = assert(store:undo())
	local again = things.find(back[1].id).attributes
	eq(again.notes, "newer")
	eq(again.deadline, "2027-01-01")
	eq(again.when, nil)
	eq(things.rows(back[1].id), "row")
	eq(things.titles("inbox"), "idea")
end

test["a to-do that got another place since stays there"] = function()
	local store, things = setup()
	assert(store:set_when({ item(things, "idea") }, "today"))
	things.find("idea").attributes["list-id"] = "garden"
	local undone, err = store:undo()
	eq(undone, nil)
	eq(err, "Changed elsewhere since, so nothing was undone")
	eq(things.find("idea").attributes.trashed, nil)

	assert(store:move({ item(things, "b") }, { type = "project", id = "house" }))
	things.find("b").attributes["list-id"] = "attic"
	eq(store:undo(), nil)
	eq(things.find("b").attributes["list-id"], "attic")
	eq(select(2, store:undo()), "Nothing to undo")
end

test["undoing tags takes back only its own"] = function()
	local store, things = setup()
	things.add("tag", "phone")
	things.find("a").attributes.tags = { "errand" }
	assert(store:change_tags({ item(things, "a") }, { "calm" }, { "errand" }))
	things.find("a").attributes.tags = { "calm", "phone" }
	assert(store:undo())
	same(things.find("a").attributes.tags, { "phone", "errand" })
end

test["a status set elsewhere since stays"] = function()
	local store, things = setup()
	assert(store:complete({ item(things, "a"), item(things, "b") }))
	things.find("a").attributes.completed, things.find("a").attributes.canceled = nil, true
	local undone, note = store:undo()
	assert(undone)
	eq(note, "Kept newer changes: status")
	eq(things.find("a").attributes.canceled, true)
	eq(things.find("b").attributes.completed, nil)
end

test["an item that is gone does not stop the undo of the others"] = function()
	local store, things = setup()
	assert(store:set_when({ item(things, "a"), item(things, "b") }, "someday"))
	local _, at = things.find("a")
	table.remove(things.items, at)
	local undone, note = store:undo()
	assert(undone)
	eq(note, "“a” is no longer in Things")
	eq(things.find("b").attributes.when, "anytime")
end

test["undo leaves alone what the phone did to the checklist while it was open here"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local stored = things.find("a").attributes[CHECKLIST]
	stored[1].attributes.title = "phone one"
	table.remove(stored, 3)
	edit:tick_check(edit.attributes[CHECKLIST][1])
	assert(store:close(edit))
	eq(things.rows("a"), "phone one* two*")
	assert(store:undo())
	eq(things.rows("a"), "phone one two*")
end

test["undo restores the row order only when it was changed here"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	edit:move_check(edit.attributes[CHECKLIST][3], "top")
	assert(store:close(edit))
	eq(things.rows("a"), "three one two*")
	assert(store:undo())
	eq(things.rows("a"), "one two* three")

	edit = store:open(item(things, "a"))
	edit:set_check(edit.attributes[CHECKLIST][1], "uno")
	assert(store:close(edit))
	local stored = things.find("a").attributes[CHECKLIST]
	stored[1], stored[3] = stored[3], stored[1]
	assert(store:undo())
	eq(things.rows("a"), "three two* one")
end

test["undoing a new to-do that is open closes it"] = function()
	local store, things = setup()
	local edit = store:new_todo("inbox")
	edit:set("title", "n")
	assert(store:undo())
	eq(store.edit, nil)
	eq(things.find(edit.id).attributes.trashed, true)
	assert(store:undo())
	eq(things.find(edit.id).attributes.trashed, nil)
end

test["text typed back to what it was leaves nothing to undo"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "ab")
	assert(store:flush(edit))
	edit:set("title", "a")
	assert(store:close(edit))
	things.find("a").attributes.title = "phone"
	local undone, err = store:undo()
	eq(undone, nil)
	eq(err, "Nothing to undo")
	eq(things.find("a").attributes.title, "phone")
end

test["a change to what is already so writes nothing"] = function()
	local store, things = setup()
	store:load(GARDEN)
	assert(store:complete({ item(things, "b") }))
	local last, before = store.last, copy(things.items)
	assert(store:set_when({ item(things, "h1") }, "today"))
	assert(store:move({ item(things, "a") }, GARDEN))
	assert(store:move({ item(things, "h1") }, { type = "heading", id = "h" }))
	assert(store:set_deadline({ item(things, "a") }, nil))
	assert(store:change_tags({ item(things, "a") }, {}, { "errand" }))
	same(things.items, before)
	eq(store.last, last)
	assert(store:move({ item(things, "h1") }, GARDEN))
	eq(things.find("h1").attributes["heading-id"], nil)
end

test["undo goes back to what the phone wrote in the middle of an edit"] = function()
	local store, things = setup()
	things.find("a").attributes.notes = "original"
	local edit = store:open(item(things, "a"))
	edit:set("title", "x")
	edit:set("notes", "")
	assert(store:flush(edit))
	things.find("a").attributes.title = "phone"
	assert(store:load(GARDEN))
	edit:set("title", "phone!")
	edit:set("notes", "again")
	assert(store:close(edit))
	assert(store:undo())
	eq(things.find("a").attributes.title, "phone")
	eq(things.find("a").attributes.notes, "original")
end

test["undo goes back to the start, however often a field was typed in and saved"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "x")
	edit:set("title", "x\ny")
	things.fail = "CreateOrUpdateItems"
	eq(store:flush(edit), nil)
	edit:set("title", "x\nyz")
	assert(store:flush(edit))
	eq(edit.attributes.title, "x yz")
	edit:set("title", "x\nyz!")
	assert(store:close(edit))
	assert(store:undo())
	eq(things.find("a").attributes.title, "a")
end

test["undo restores rows of the phone that were removed or edited here"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	edit:tick_check(edit.attributes[CHECKLIST][1])
	assert(store:flush(edit))
	local stored = things.find("a").attributes[CHECKLIST]
	table.insert(stored, 2, { type = "checklist-item", id = "p1", attributes = { title = "phone1" } })
	table.insert(stored, { type = "checklist-item", id = "p2", attributes = { title = "phone2" } })
	stored[1].attributes.title = "phone one"
	assert(store:load(GARDEN))
	local list = edit.attributes[CHECKLIST]
	edit:set_check(list[1], "mine")
	edit:set_check(list[5], "mine too")
	edit:remove_check(list[2])
	assert(store:close(edit))
	eq(things.rows("a"), "mine* two* three mine too")
	local undone, note = store:undo()
	assert(undone)
	eq(note, nil)
	eq(things.rows("a"), "phone one phone1 two* three phone2")
end

-- There and back

test["a second undo brings an edit back, and a third takes it away again"] = function()
	local store, things = setup()
	with_checklist(things)
	local edit = store:open(item(things, "a"))
	local list = edit.attributes[CHECKLIST]
	edit:set("title", "new title")
	edit:set("notes", "long text")
	edit:set_check(list[1], "uno")
	edit:remove_check(list[2])
	edit:add_check("four")
	edit:move_check(edit.attributes[CHECKLIST][3], "top")
	assert(store:close(edit))
	for _ = 1, 2 do
		eq(things.rows("a"), "four uno three")
		eq(things.find("a").attributes.notes, "long text")
		assert(store:undo())
		eq(store.last.redo, true)
		eq(things.rows("a"), "one two* three")
		eq(things.find("a").attributes.title, "a")
		eq(things.find("a").attributes.notes, nil)
		assert(store:undo())
		eq(store.last.redo, false)
		eq(things.find("a").attributes.title, "new title")
	end
end

test["an open edit follows undo and its way back"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("notes", "long text")
	assert(store:undo())
	eq(edit.attributes.notes, nil)
	assert(store:undo())
	eq(edit.attributes.notes, "long text")
	edit:set("notes", "long text!")
	assert(store:close(edit))
	assert(store:undo())
	eq(things.find("a").attributes.notes, "long text")
end

test["undo goes back and forth for the other changes too"] = function()
	for name, change in pairs({
		when = function(store, things)
			return store:set_when({ item(things, "a") }, "2027-01-04@08:00")
		end,
		tags = function(store, things)
			return store:change_tags({ item(things, "a") }, { "errand" })
		end,
		move = function(store, things)
			return store:move({ item(things, "a"), item(things, "h1") }, { type = "project", id = "house" })
		end,
		new_project = function(store, things)
			return store:move({ item(things, "a") }, { type = "project", title = "shed" })
		end,
		trash = function(store, things)
			return store:trash({ item(things, "a"), item(things, "h1") })
		end,
		complete = function(store, things)
			return store:complete({ item(things, "garden") })
		end,
		reorder = function(store, things)
			return store:reorder({ item(things, "b") }, "down")
		end,
		duplicate = function(store, things)
			return store:duplicate({ item(things, "a") })
		end,
	}) do
		local store, things = setup()
		store:load(GARDEN)
		local function live()
			local result = { titles = things.titles(GARDEN), house = things.titles({ type = "project", id = "house" }) }
			for _, id in ipairs({ "a", "b", "h1", "h", "garden" }) do
				result[id] = copy(things.find(id).attributes)
			end
			return result
		end
		local before = live()
		assert(change(store, things), name)
		local after = live()
		assert(store:undo(), name)
		same(live(), before)
		assert(store:undo(), name)
		same(live(), after)
		assert(store:undo(), name)
		same(live(), before)
	end
end

test["a to-do back in the Inbox can go to Today again"] = function()
	local store, things = setup()
	store:load("inbox")
	assert(store:set_when({ item(things, "idea") }, "today"))
	local back = assert(store:undo())
	assert(store:undo())
	eq(things.find(back[1].id).attributes.when, TODAY)
	eq(things.titles("inbox"), "")
end

-- Things that doesn't answer

test["opening reads the to-do again"] = function()
	local store, things = setup()
	local loaded = item(things, "a")
	things.find("a").attributes.notes = "from the phone"
	local edit, err = store:open(loaded)
	eq(err, nil)
	eq(edit.attributes.notes, "from the phone")
	store:discard(edit)
	things.hangs = true
	edit, err = store:open(loaded)
	eq(err, "Things did not answer")
	eq(edit.attributes.title, "a")
	eq(store.edit, edit)
	store:discard(edit)
	things.hangs = nil
	edit, err = store:open({ type = "to-do", id = "gone", attributes = { title = "Ghost" } })
	eq(edit, nil)
	eq(err, "“Ghost” is no longer in Things")
	eq(store.edit, nil)
end

test["a write whose answer got lost leaves nothing to undo"] = function()
	local store, things = setup()
	assert(store:complete({ item(things, "a") }))
	things.lose = "CreateOrUpdateItems"
	eq(store:set_when({ item(things, "b") }, "someday"), nil)
	local undone, err = store:undo()
	eq(undone, nil)
	eq(err, "Things did not answer the last change, so it can’t be undone")
	eq(things.find("a").attributes.completed, true)
end

test["a read that gets no answer keeps the last change"] = function()
	local store, things = setup()
	assert(store:complete({ item(things, "a") }))
	things.hangs = true
	eq(store:load("today"), nil)
	eq(store:set_when({ item(things, "b") }, "someday"), nil)
	things.hangs = nil
	assert(store:undo())
	eq(things.find("a").attributes.completed, nil)
end

test["a Things that hangs costs one timeout and shows in down"] = function()
	local store, things = setup()
	assert(store:load("today"))
	eq(store.down, false)
	for _, view in ipairs({ "today", GARDEN, { type = "area", id = "home" } }) do
		things.hangs, things.timeouts = true, 0
		local snapshot, err = store:load(view)
		eq(snapshot, nil)
		eq(err, "Things did not answer")
		eq(things.timeouts, 1)
		eq(store.down, true)
		things.hangs = nil
		assert(store:load(view))
		eq(store.down, false)
	end
	things.fail = "GetSettings"
	eq(store:load("today"), nil)
	eq(store.down, false)
	things.missing = true
	eq(store:load("today"), nil)
	eq(store.down, true)
end

test["a project that repeats after completion stays out of the sidebar"] = function()
	local store, things = setup()
	things.add(
		"project",
		"weekly",
		{ ["area-id"] = "home", ["repeat"] = { every = 1, unit = "week", ["after-completion"] = true } }
	)
	local group = store:load("today").sidebar[2]
	eq(#group.items, 1)
	eq(group.items[1].id, "house")
end

test["done to-dos keep their section, as in Things"] = function()
	local store, things = setup()
	things.add("to-do", "s", { when = "someday", ["list-id"] = "garden", completed = true })
	things.add("to-do", "s2", { when = "someday", ["list-id"] = "garden" })
	eq(store:is_later(item(things, "s")), true)
	store:load(GARDEN)
	assert(store:reorder({ item(things, "s2") }, "up"))
	eq(things.titles(GARDEN), "a b c old s2 s h h1 h2")
end

test["an edit that can no longer be saved is kept until it is discarded"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "typed")
	local _, at = things.find("a")
	table.remove(things.items, at)
	eq(store:complete({ item(things, "b") }), nil)
	eq(store:close(edit), nil)
	eq(edit.attributes.title, "typed")
	store:discard(edit)
	assert(store:complete({ item(things, "b") }))
end

test["a refused placement keeps the new to-do"] = function()
	local store, things = setup()
	local edit = store:new_todo(GARDEN, item(things, "a"))
	edit:set("title", "n")
	things.fail = "ReorderItems"
	assert(store:flush(edit))
	assert(edit.id and things.find(edit.id))
end

test["a save whose answer got lost creates nothing twice"] = function()
	local store, things = setup()
	local count = #things.items
	local edit = store:new_todo("inbox")
	edit:set("title", "n")
	edit:add_check("row")
	things.lose = "CreateOrUpdateItems"
	local ok, err = store:flush(edit)
	eq(ok, nil)
	eq(err, "Things did not answer")
	edit:set("title", "new")
	assert(store:flush(edit))
	eq(#things.items, count + 1)
	eq(things.find(edit.id).attributes.title, "new")
	eq(things.rows(edit.id), "row")
	edit:add_check("second")
	things.lose = "CreateOrUpdateItems"
	eq(store:flush(edit), nil)
	assert(store:flush(edit))
	eq(things.rows(edit.id), "row second")
end

test["a failed close keeps the edit open"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "typed")
	things.fail = "CreateOrUpdateItems"
	eq(store:close(edit), nil)
	eq(store.edit, edit)
	things.fail = "CreateOrUpdateItems"
	eq(store:open(item(things, "b")), nil)
	things.fail = "CreateOrUpdateItems"
	eq(store:complete({ item(things, "b") }), nil)
	eq(things.find("b").attributes.completed, nil)
	eq(edit.attributes.title, "typed")
	assert(store:close(edit))
	eq(things.find("a").attributes.title, "typed")
end

test["a write saves the open to-do first, as its own step"] = function()
	local store, things = setup()
	local edit = store:open(item(things, "a"))
	edit:set("title", "typed")
	assert(store:complete({ item(things, "b") }))
	eq(things.find("a").attributes.title, "typed")
	assert(store:undo())
	eq(things.find("b").attributes.completed, nil)
	eq(things.find("a").attributes.title, "typed")
end

test["new to-dos take what the list and the row above say"] = function()
	local store, things = setup()
	things.group_today = true
	store:load("today")
	local function defaults(view, after)
		local attributes = copy(store:new_todo(view, after and item(things, after)).attributes)
		return attributes
	end
	same(defaults("inbox"), {})
	same(defaults("today"), { when = TODAY })
	same(defaults("today", "h2"), { when = "evening", ["list-id"] = "garden", ["heading-id"] = "h" })
	same(defaults("someday"), { when = "someday" })
	same(defaults("anytime", "a"), { when = "anytime", ["list-id"] = "garden" })
	same(defaults("anytime", "garden"), { when = "anytime", ["list-id"] = "garden" })
	same(defaults("upcoming"), { when = "2026-12-24" })
	same(defaults(GARDEN), { ["list-id"] = "garden" })
	same(defaults(GARDEN, "h"), { ["list-id"] = "garden", ["heading-id"] = "h" })
	same(defaults(GARDEN, "h1"), { ["list-id"] = "garden", ["heading-id"] = "h" })
	same(defaults({ type = "area", id = "home" }), { ["list-id"] = "home" })
end

local failed = 0
for _, name in ipairs(names) do
	local ok, err = xpcall(tests[name], debug.traceback)
	if not ok then
		failed = failed + 1
		print("FAIL " .. name .. "\n" .. err)
	end
end
print(("store: %d of %d passed"):format(#names - failed, #names))
os.exit(failed == 0 and 0 or 1)
