-- Stands in for mcp.lua in the demo: a Things in memory with invented to-dos. It never reaches the
-- real one, and every block that opens gets a new one.
local function day(ahead)
	return os.date("%Y-%m-%d", os.time() + ahead * 86400)
end

local M = {}

function M.new()
	local TODAY = day(0)
	local items = {}

	local function find(id)
		for i, item in ipairs(items) do
			if item.id == id then
				return item, i
			end
		end
	end

	local function add(kind, id, title, attributes)
		attributes.title = title
		items[#items + 1] = { type = kind, id = id, attributes = attributes }
	end

	local function todo(id, title, list, when, more)
		local attributes = { ["list-id"] = list, when = when or "anytime" }
		for key, value in pairs(more or {}) do
			attributes[key] = value
		end
		add("to-do", id, title, attributes)
	end

	add("project", "skycast", "skycast", { when = "anytime" })
	add("project", "inkwell", "inkwell", { when = "anytime" })
	add("area", "house", "Home", {})
	add("project", "office", "Home office", { when = "anytime", ["area-id"] = "house" })
	add("project", "garden", "Balcony garden", { when = "anytime", ["area-id"] = "house" })

	todo("library", "Renew the library card", nil, TODAY, { deadline = day(2) })
	todo("table", "Book a table for Friday", nil, TODAY, {
		notes = "The small Italian place by the river, for six",
		tags = { "Errand" },
		deadline = day(1),
		["checklist-items"] = {
			{
				id = "time",
				type = "checklist-item",
				attributes = { title = "Ask everyone about the time", completed = true },
			},
			{ id = "call", type = "checklist-item", attributes = { title = "Call before noon" } },
			{ id = "cake", type = "checklist-item", attributes = { title = "Mention the birthday cake" } },
		},
	})
	todo("install", "Test the install on a new Mac", "skycast", TODAY)
	todo("json", "Add a --json output flag", "skycast", TODAY)
	todo("retry", "Retry when the API times out", "skycast", TODAY)
	todo("cache", "Cache the last forecast", "skycast")
	todo("usage", "Write the usage section", "skycast", nil, { notes = "With one example per flag" })
	todo("wind", "Show the wind speed in knots", "skycast")
	todo("alerts", "Warn about storms", "skycast")
	todo("complete", "Complete city names with tab", "skycast")
	todo("help", "Shorten the --help text", "skycast")
	todo("moon", "Add the moon phase", "skycast")
	for i, title in ipairs({
		"Read the city from the config",
		"Show the forecast for five days",
		"Fix the crash without a network",
		"Color the temperatures",
		"Align the columns",
		"Write the first tests",
		"Set up the CI",
		"Pick a license",
	}) do
		todo(
			"done" .. i,
			title,
			"skycast",
			i > 6 and TODAY,
			{ completed = true, ["completion-date"] = TODAY .. "T08:00:00Z" }
		)
	end
	add("heading", "later", "Later", { ["list-id"] = "skycast" })
	todo("brew", "Publish to Homebrew", "skycast", nil, { ["heading-id"] = "later" })
	todo("units", "Add a Fahrenheit switch", "skycast", nil, { ["heading-id"] = "later" })
	for i, title in ipairs({
		"Keep the cursor in the middle",
		"Save after a short pause",
		"Count the words in the footer",
		"Continue a list on Return",
		"Paste a link over a selection",
		"Fold the headings",
		"Export to HTML",
		"Remember the last file",
		"Number the footnotes",
		"Print without the toolbar",
	}) do
		todo("ink" .. i, title, "inkwell")
	end
	for i, title in ipairs({
		"Open a file from the terminal",
		"Undo across saves",
		"Highlight code blocks",
		"Wrap long lines",
		"Read the theme from the system",
	}) do
		todo("inked" .. i, title, "inkwell", false, { completed = true, ["completion-date"] = TODAY .. "T08:00:00Z" })
	end
	add("heading", "someday", "Later", { ["list-id"] = "inkwell" })
	todo("sync", "Sync between two Macs", "inkwell", nil, { ["heading-id"] = "someday" })
	todo("guide", "Write a plugin guide", "inkwell", nil, { ["heading-id"] = "someday" })
	todo("lamp", "Order a desk lamp", "office", TODAY)
	todo("basil", "Repot the basil", "garden")
	todo("tomatoes", "Sow the tomatoes", "garden")
	todo("trellis", "Build a trellis for the beans", "garden")
	todo("can", "Find a smaller watering can", "garden")
	todo("soil", "Buy fresh soil", "garden", day(2))
	todo("dentist", "Call the dentist", nil, day(5))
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

	local function append(result, more)
		for _, item in ipairs(more) do
			result[#result + 1] = item
		end
	end

	local function contents(list)
		if type(list) == "table" then
			-- A project: its own to-dos, then each heading with its to-dos.
			local function under(heading)
				return all(function(item)
					local a = item.attributes
					return item.type == "to-do"
						and a["list-id"] == list.id
						and a["heading-id"] == heading
						and not a.trashed
				end)
			end
			local result = under(nil)
			for _, item in ipairs(items) do
				if item.type == "heading" and item.attributes["list-id"] == list.id then
					result[#result + 1] = item
					append(result, under(item.id))
				end
			end
			return result
		elseif list == "sidebar" then
			-- The projects of an area are not in it, as in Things.
			return all(function(item)
				return item.type == "area" or item.type == "project" and not item.attributes["area-id"]
			end)
		elseif list == "all-projects" then
			return all(function(item)
				return item.type == "project"
			end)
		end
		return all(function(item)
			local a = item.attributes
			local when = a.when or ""
			local date = when:match("^%d+%-%d+%-%d+")
			if item.type ~= "to-do" or a.trashed then
				return item.type == "to-do" and list == "trash"
			elseif list == "today" then
				return when == "evening" or date and date <= TODAY
			elseif list == "upcoming" then
				return date and date > TODAY
			elseif list == "deadlines" then
				return a.deadline
			elseif list == "logbook" then
				return a.completed
			elseif list == "inbox" then
				return when == "" and not a["list-id"]
			end
			return list == "anytime" and when ~= "someday" and not (date and date > TODAY) or list == when
		end)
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
					and (item.type == "heading" or item.type == "area" or not args.status or has(args.status, status))
					and (not args.parent or a["list-id"] == args.parent.id)
			end),
		}
	end

	local made = 0

	function tools.CreateOrUpdateItems(args)
		local result = { items = {}, assignedIDs = {} }
		for i, change in ipairs(args.items) do
			local item = find(change.id)
			if change.operation == "update" and not item then
				return nil, "The demo starts over each time, so this to-do is gone"
			elseif change.operation ~= "update" then
				made = made + 1
				item = { type = change.type, id = "new" .. made, attributes = {} }
				result.assignedIDs[change.id or i] = item.id
				items[#items + 1] = item
			end
			for key, value in pairs(change.attributes) do
				item.attributes[key] = value ~= "" and value or nil
			end
			if change.attributes.completed then
				item.attributes["completion-date"] = TODAY .. "T10:00:00Z"
			end
			result.items[i] = item
		end
		return result
	end

	function tools.ReorderItems(args)
		local block = {}
		for i, wanted in ipairs(args.items) do
			local item, at = find(wanted.id)
			block[i] = item
			table.remove(items, at)
		end
		local anchor = args.position.before or args.position.after
		local at = args.position == "top" and 1 or #items + 1
		if anchor then
			at = select(2, find(anchor.id)) + (args.position.after and 1 or 0)
		end
		for i, item in ipairs(block) do
			table.insert(items, at + i - 1, item)
		end
		return { items = block }
	end

	-- To-dos in a deleted heading or area stay.
	function tools.DeleteItems(args)
		local deleted = {}
		for i, wanted in ipairs(args.items) do
			local item, at = find(wanted.id)
			deleted[i] = item
			if item and not args.dryRun then
				table.remove(items, at)
				for _, other in ipairs(items) do
					local a = other.attributes
					a["heading-id"] = a["heading-id"] ~= item.id and a["heading-id"] or nil
					a["area-id"] = a["area-id"] ~= item.id and a["area-id"] or nil
				end
			end
		end
		return { items = deleted, effects = {} }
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

	-- The same shape as the session of mcp.lua.
	return function(fn)
		return fn(function(tool, args)
			if not tools[tool] then
				return nil, "The demo can't do this"
			end
			local result, err = tools[tool](copy(args))
			return copy(result), err
		end)
	end
end

return M
