package.path = "lua/?.lua;" .. package.path
local find = require("things.find")
local icons = require("things.icons")

-- {todo} in an expected text is the icon of that role.
local function eq(got, want, what)
	want = type(want) == "string" and want:gsub("{([%w_]+)}", icons) or want
	assert(got == want, "\n" .. (what or "") .. "\n--- got\n" .. tostring(got) .. "\n--- want\n" .. tostring(want))
end

local function item(kind, id, title, attributes)
	attributes = attributes or {}
	attributes.title = title
	return { type = kind, id = id, attributes = attributes }
end

local garden = item("project", "garden", "Balcony garden", { ["area-id"] = "home" })
local cellar = item("project", "cellar", "Sort the cellar", { ["area-id"] = "home" })
local photos = item("project", "photos", "Photo archive")
local home = item("area", "home", "Home")
local data = {
	projects = { photos, garden, cellar },
	areas = { home },
	headings = {
		item("heading", "planting", "Planting", { ["list-id"] = "garden" }),
		item("heading", "later", "Later", { ["list-id"] = "garden" }),
		item("heading", "gone", "Latest of a trashed project", { ["list-id"] = "trashed" }),
	},
	progress = { garden = 0.25, cellar = 0.5, photos = 0.75 },
	tags = { item("tag", "social", "social"), item("tag", "errand", "errand") },
	todos = {
		item("to-do", "1", "Ring the soil shop", { completed = true, ["list-id"] = "garden" }),
		item("to-do", "2", "Order soil and planters", { ["heading-id"] = "planting" }),
		item("to-do", "3", "Sow basil and chives", { ["list-id"] = "garden" }),
		item("to-do", "4", "Export the 2019 photos", { ["list-id"] = "photos" }),
		item("to-do", "5", "Find the old garden hose", { ["list-id"] = "cellar" }),
		item("to-do", "6", "Größe messen"),
		item("to-do", "7", nil),
	},
}

local function mark(s, ranges)
	local out, at = "", 1
	for _, range in ipairs(ranges or {}) do
		out = out .. s:sub(at, range[1] - 1) .. "<" .. s:sub(range[1], range[2]) .. ">"
		at = range[2] + 1
	end
	return out .. s:sub(at)
end

local function draw(rows)
	local out = {}
	for i, row in ipairs(rows) do
		out[i] = row.kind == "blank" and ""
			or (row.icon and row.icon .. " " or "")
				.. mark(row.text, row.ranges)
				.. (row.right and " | " .. mark(row.right.text, row.right.ranges) or "")
	end
	return table.concat(out, "\n")
end

local function search(query, places, todos)
	local result = find.search(query, data)
	eq(draw(result.places), places, query)
	eq(draw(result.todos), todos, query)
end

search(
	"so",
	"{someday} <So>meday\n{project_half} <So>rt the cellar\n# <so>cial",
	[[
{todo} <So>w basil and chives | Balcony garden
{done} Ring the <so>il shop | Balcony garden
{todo} Order <so>il and planters | Balcony garden]]
)
search(
	"ho",
	"{area} <Ho>me\n{project_most} P<ho>to archive",
	[[
{todo} Find the old garden <ho>se | Sort the cellar
{done} Ring the soil s<ho>p | Balcony garden
{todo} Export the 2019 p<ho>tos | Photo archive]]
)
search("GARDEN hose", "", "{todo} Find the old <garden> <hose> | Sort the cellar")
search(
	"il so",
	"",
	[[
{done} Ring the <soil> shop | Balcony garden
{todo} Order <soil> and planters | Balcony garden
{todo} <So>w bas<il> and chives | Balcony garden]]
)
search("grosse", "", "{todo} <Größe> messen")
search("Größe", "", "{todo} <Größe> messen")
search(
	"ö",
	"{inbox} Inb<o>x\n{today} T<o>day\n{date} Upc<o>ming\n{someday} S<o>meday\n{logbook} L<o>gbook\n{date} T<o>morrow\n{projects} All Pr<o>jects\n{logbook} L<o>gged Projects",
	draw(find.search("o", data).todos)
)
search("plant", "<Plant>ing | Balcony garden", "{todo} Order soil and <plant>ers | Balcony garden")
search("tomor", "{date} <Tomor>row", "")
search("a.c", "", "")
search("%", "", "")

local first = find.search("plant", data).places[1]
eq(first.view.id .. " " .. first.item.id, "garden planting", "a heading opens its project")
eq(find.search("tomor", data).places[1].view, "tomorrow")

-- An empty query shows the lists viewed last.
local recent =
	{ "today", { type = "project", id = "photos" }, { type = "project", id = "gone" }, { type = "tag", id = "errand" } }
local result = find.search(" ", data, { recent = recent })
eq(draw(result.places), "{today} Today\n{project_most} Photo archive\n# errand")
eq(#result.todos, 0)
eq(#find.search("", data).places, 0)

-- Continue Search
data.found = {
	items = {
		data.todos[3],
		item("to-do", "8", "Buy a pot", { notes = "basil", ["list-id"] = "logged" }),
	},
	projects = { logged = item("project", "logged", "Old garden", { completed = true }) },
}
search("basil", "", "{todo} Sow <basil> and chives | Balcony garden\n{todo} Buy a pot | Old garden")
data.found.items = { item("to-do", "9", "Basil soup", { completed = true }) }
eq(find.search("basil", data).todos[2].logged, true, "done, and in no list")
eq(find.search("ring", data).todos[1].logged, nil, "done, and still in its list")
data.found.items = { data.todos[1] }
eq(find.search("bags", data).todos[1].logged, false, "also when its notes match")
data.found.items = { garden }
search("garden", "{project_quarter} Balcony <garden>", "{todo} Find the old <garden> hose | Sort the cellar")
data.found = nil

-- Limits
local many = { projects = {}, areas = {}, headings = {}, tags = {}, todos = {} }
for i = 1, 40 do
	many.todos[i] = item("to-do", "t" .. i, "Same " .. i)
end
result = find.search("same", many)
eq(#result.todos, 12)
eq(result.todos[12].text, "Same 12", "equal names keep their order")

-- Move: pickers.html
eq(
	draw(find.move("la", data)),
	[[
{project_half} Sort the cel<la>r
{project_quarter} Balcony garden | <La>ter
{project_quarter} Balcony garden | P<la>nting

{add} New Project “la”]]
)
eq(
	draw(find.move("", data)),
	"{project_most} Photo archive\n{area} Home\n{project_quarter} Balcony garden\n{project_half} Sort the cellar"
)
eq(draw(find.move(" Zoo ", data)), "{add} New Project “Zoo”")
eq(find.move("Zoo", data)[1].title, "Zoo")
eq(#find.move("", { projects = {}, areas = {}, headings = {} }), 0)

-- Tags
eq(draw(find.tags("", data.tags)), "# social\n# errand")
eq(draw(find.tags("er", data.tags)), "# <er>rand\n\n{add} New Tag “er”")
eq(draw(find.tags("Errand", data.tags)), "# <errand>")
eq(draw(find.tags("sociäl", data.tags)), "# <social>\n\n{add} New Tag “sociäl”")
eq(draw(find.tags("x", {})), "{add} New Tag “x”")

print("find ok")
