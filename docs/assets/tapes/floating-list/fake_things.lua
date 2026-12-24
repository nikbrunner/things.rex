-- Stands in for things/mcp.lua: a Things in memory with invented to-dos. Nothing here can start
-- or reach the real Things. Only the tools the clip needs are here.
-- record.mjs writes a file named "tick" to complete a to-do the way an agent does over MCP.
local DIR = "@DIR@/"
local TODAY = os.date("%Y-%m-%d")
local items, by_id = {}, {}

local function add(kind, id, title, attributes)
	attributes = attributes or {}
	attributes.title = title
	local item = { type = kind, id = id, attributes = attributes }
	items[#items + 1], by_id[id] = item, item
end

local function todo(id, title, list, when, heading)
	add("to-do", id, title, { ["list-id"] = list, when = when or "anytime", ["heading-id"] = heading })
end

add("project", "skycast", "skycast", { when = "anytime" })
add("project", "home", "Home office", { when = "anytime" })
todo("t1", "Renew the library card", nil, TODAY)
todo("t2", "Book a table for Friday", nil, TODAY)
todo("install", "Try the install on a fresh machine", "skycast", TODAY)
todo("json", "Add a --json output flag", "skycast", TODAY)
todo("retry", "Retry when the API times out", "skycast", TODAY)
todo("cache", "Cache the last forecast", "skycast")
todo("usage", "Write the usage section", "skycast")
todo("wind", "Show the wind speed in knots", "skycast")
add("heading", "later", "Later", { ["list-id"] = "skycast" })
todo("brew", "Publish to Homebrew", "skycast", nil, "later")
todo("units", "Add a Fahrenheit switch", "skycast", nil, "later")
todo("lamp", "Order a desk lamp", "home", TODAY)
todo("water", "Water the plants", nil, "evening")

local function all(test)
	local result = {}
	for _, item in ipairs(items) do
		if test(item) then
			result[#result + 1] = item
		end
	end
	return result
end

local function in_today(item)
	local when = item.attributes.when or ""
	return item.type == "to-do" and (when:sub(1, 10) == TODAY or when == "evening")
end

local function contents(list)
	if type(list) == "table" then
		-- A project: its own to-dos, then each heading with its to-dos.
		local result = all(function(item)
			return item.type == "to-do" and item.attributes["list-id"] == list.id and not item.attributes["heading-id"]
		end)
		for _, heading in
			ipairs(all(function(item)
				return item.type == "heading" and item.attributes["list-id"] == list.id
			end))
		do
			result[#result + 1] = heading
			for _, item in
				ipairs(all(function(item)
					return item.attributes["heading-id"] == heading.id
				end))
			do
				result[#result + 1] = item
			end
		end
		return result
	elseif list == "sidebar" or list == "all-projects" then
		return all(function(item)
			return item.type == "project"
		end)
	elseif list == "today" then
		return all(in_today)
	elseif list == "anytime" then
		return all(function(item)
			return item.type == "to-do" and item.attributes.when ~= "someday"
		end)
	end
	return {}
end

local function has(values, value)
	for _, candidate in ipairs(values) do
		if candidate == value then
			return true
		end
	end
	return false
end

local tools = {}

function tools.GetSettings()
	return { groupTodayByList = true }
end

function tools.GetListContents(args)
	return { items = contents(args.list) }
end

function tools.FindItems(args)
	return {
		items = all(function(item)
			local a = item.attributes
			local status = a.completed and "completed" or "open"
			return (not args.ids or has(args.ids, item.id))
				and (not args.types or has(args.types, item.type))
				and (item.type == "heading" or not args.status or has(args.status, status))
				and (not args.parent or a["list-id"] == args.parent.id)
		end),
	}
end

function tools.CreateOrUpdateItems(args)
	local result = {}
	for _, change in ipairs(args.items) do
		assert(change.operation == "update", "the fake only updates")
		local item = assert(by_id[change.id], change.id)
		for key, value in pairs(change.attributes) do
			item.attributes[key] = value or nil
		end
		if change.attributes.completed then
			item.attributes["completion-date"] = TODAY .. "T10:00:00Z"
		end
		result[#result + 1] = item
	end
	return { items = result }
end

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

io.open(DIR .. "loaded", "w"):close()

return {
	session = function(fn)
		if os.remove(DIR .. "tick") then
			tools.CreateOrUpdateItems({
				items = { { operation = "update", type = "to-do", id = "json", attributes = { completed = true } } },
			})
		end
		return fn(function(tool, args)
			return copy(assert(tools[tool], "the fake has no " .. tool)(args))
		end)
	end,
}
