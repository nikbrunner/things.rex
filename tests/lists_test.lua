package.path = "lua/?.lua;" .. package.path
-- The expected rows of Today, Upcoming, a project and the sidebar are the ones
-- drawn in design/frames.
local icons = require("things.icons")
local lists = require("things.lists")

local TODAY = "2026-12-23"

local next_id = 0
local function item(kind, title, attributes)
	next_id = next_id + 1
	attributes = attributes or {}
	attributes.title = title
	return { type = kind, id = attributes.id or "id" .. next_id, attributes = attributes }
end
local function todo(title, attributes)
	return item("to-do", title, attributes)
end

local function by_id(items)
	local map = {}
	for _, entry in ipairs(items) do
		map[entry.id] = entry
	end
	return map
end

local dentist = item("project", "Book dentist", { id = "dentist", when = "anytime" })
local garden = item("project", "Balcony garden", {
	id = "garden",
	["area-id"] = "home",
	when = "anytime",
	notes = "Everything that has to happen before the first warm week.",
})
local cellar = item("project", "Sort the cellar", { id = "cellar", ["area-id"] = "home", when = "anytime" })
local photos = item("project", "Photo archive", { id = "photos", ["area-id"] = "side", when = "anytime" })
local synth = item("project", "Synth patches", { id = "synth", ["area-id"] = "side", when = TODAY })
local run = item("project", "Run 10 km", { id = "run", ["area-id"] = "health", when = "anytime" })
local boat = item("project", "Build a boat", { id = "boat", ["area-id"] = "home", when = "someday" })
local trip = item("project", "Spring trip", { id = "trip", when = "2027-03-01" })
local home = item("area", "Home", { id = "home" })
local side = item("area", "Side projects", { id = "side" })
local health = item("area", "Health", { id = "health" })

local function snapshot(view, items, more)
	local s = {
		view = view,
		items = items,
		projects = by_id({ dentist, garden, cellar, photos, synth, run, boat, trip }),
		areas = by_id({ home, side, health }),
		sidebar = {
			{ type = "project", id = "dentist" },
			{ type = "area", id = "home", items = { garden, cellar, boat } },
			{ type = "area", id = "side", items = { photos, synth } },
			{ type = "area", id = "health", items = { run } },
		},
		headings = {},
		progress = { garden = 0.25, cellar = 0.6, photos = 1, run = 0.49 },
		today = {},
		counts = { inbox = 3, today = 5 },
		group_today = true,
	}
	for key, value in pairs(more or {}) do
		s[key] = value
	end
	return s
end

-- One line per row, close to what the frames show.
local function draw(rows)
	local out = {}
	for i, row in ipairs(rows) do
		local parts = {}
		local function add(value)
			parts[#parts + 1] = value or nil
		end
		if row.kind == "todo" or row.kind == "project" or row.kind == "area" or row.kind == "list" then
			add(row.icon)
		else
			add("[" .. row.kind .. "]")
			add(row.icon)
		end
		add(row.repeating and icons.repeating)
		add(row.date)
		add(row.text)
		add(row.notes and icons.notes)
		add(row.checklist)
		for _, tag in ipairs(row.tags or {}) do
			add("#" .. tag)
		end
		add(row.star and icons[row.star])
		if row.right then
			add(
				"|"
					.. (row.right.flag and icons.deadline .. " " or "")
					.. row.right.text
					.. (row.right.urgent and "!" or "")
			)
		end
		add(row.dim and "(dim)")
		out[i] = table.concat(parts, " ")
	end
	return table.concat(out, "\n")
end

-- {todo} in the expected text is the icon of that role.
local function check(got, want, what)
	want = want:gsub("{([%w_]+)}", icons):gsub("^\n", ""):gsub("\n%s*$", ""):gsub("\n%s+", "\n"):gsub("^%s+", "")
	assert(got == want, "\n" .. (what or "") .. "\n--- got\n" .. got .. "\n--- want\n" .. want)
end

local function build(s, opts)
	opts = opts or {}
	opts.today = TODAY
	return lists.build(s, opts)
end

local four_items = { todo("a", { completed = true }), todo(nil), todo("c"), todo("d") }
local soil = todo("Order soil and planters", {
	when = TODAY,
	deadline = "2026-12-25",
	notes = "Peat-free",
	["checklist-items"] = four_items,
	["list-id"] = "garden",
	["heading-id"] = "planting",
})
local card = todo("Renew library card", { when = TODAY })
local bike = todo("Pay the bike workshop", { when = "2026-12-20", deadline = TODAY })
local export = todo("Export the 2019 photos", { when = TODAY, ["list-id"] = "photos" })
local stretch = todo("Stretch for ten minutes", { when = "evening@20:00", tags = { "health" }, ["list-id"] = "run" })
local seedlings = todo("Water the seedlings", {
	when = "evening",
	completed = true,
	["completion-date"] = "2026-12-23T10:00:00Z",
	["list-id"] = "garden",
})

-- Today, grouped: today.html
local today_items = { export, card, stretch, soil, bike, seedlings }
local grouped = [[
	[title] {today} Today
	[blank]
	{todo} Renew library card
	{todo} Pay the bike workshop |{deadline} today!
	[blank]
	[group] {project_quarter} Balcony garden
	[rule]
	{todo} Order soil and planters {notes} 1/4 |{deadline} 2 days left
	[blank]
	[group] {project_most} Photo archive
	[rule]
	{todo} Export the 2019 photos
	[blank]
	[evening] {evening} This Evening
	[rule]
	{todo} Stretch for ten minutes #health |Run 10 km
	{done} Water the seedlings |Balcony garden (dim)
]]
check(draw(build(snapshot("today", today_items))), grouped, "Today grouped")
check(
	draw(build(snapshot("today", today_items, { group_today = false }))),
	[[
	[title] {today} Today
	[blank]
	{todo} Export the 2019 photos |Photo archive
	{todo} Renew library card
	{todo} Order soil and planters {notes} 1/4 |{deadline} 2 days left
	{todo} Pay the bike workshop |{deadline} today!
	[blank]
	[evening] {evening} This Evening
	[rule]
	{todo} Stretch for ten minutes #health |Run 10 km
	{done} Water the seedlings |Balcony garden (dim)
]],
	"Today ungrouped"
)
check(
	draw(build(snapshot("today", { stretch }))),
	[[
	[title] {today} Today
	[blank]
	[evening] {evening} This Evening
	[rule]
	{todo} Stretch for ten minutes #health |Run 10 km
]],
	"only This Evening"
)

local rows = build(snapshot("today", today_items))
assert(rows[3].item == card and rows[3].selectable and rows[3].color == 8)
assert(rows[8].right.short == "2 d" and rows[8].right.urgent == false)
assert(rows[16].right.short == nil, "a project has no text for the narrow pane")
assert(rows[6].view.type == "project" and rows[6].view.id == "garden" and not rows[6].selectable)

-- Upcoming: 1d-upcoming-popup.html
local basil = todo("Sow basil and chives", { when = "2027-01-04", ["list-id"] = "garden", ["heading-id"] = "planting" })
local upcoming = {
	todo("Water the plants", { when = "2026-12-24", ["repeat"] = { unit = "day", every = 1 } }),
	todo("Bring back the big drill", { when = "2026-12-27" }),
	todo("Easy long run", { when = "2026-12-27@08:00", ["list-id"] = "run" }),
	todo("Send the workshop invoice", { when = "2026-12-30" }),
	basil,
	todo("Collect the new prints", { when = "2027-01-14", ["list-id"] = "photos" }),
}
check(
	draw(build(snapshot("upcoming", upcoming, { deadlines = { bike, soil } }))),
	[[
	[title] {date} Upcoming
	[blank]
	[day] 24 Tomorrow
	{todo} {repeating} Water the plants
	[blank]
	[day] 25 Friday
	{todo} Order soil and planters {notes} 1/4 |{deadline} deadline!
	[blank]
	[day] 26 Saturday
	[blank]
	[day] 27 Sunday
	{todo} Bring back the big drill
	{todo} Easy long run |Run 10 km
	[blank]
	[day] 28 Monday
	[blank]
	[day] 29 Tuesday
	[blank]
	[day] 30 Wednesday
	{todo} Send the workshop invoice
	[blank]
	[month] January
	{todo} Mon 4 Sow basil and chives |Balcony garden
	{todo} Thu 14 Collect the new prints |Photo archive
]],
	"Upcoming"
)
local taxes = todo("Taxes", { when = "2026-12-31", deadline = "2027-12-31" })
local both = todo("Both on one day", { when = "2026-12-25", deadline = "2026-12-25" })
rows = build(snapshot("upcoming", {
	taxes,
	both,
	todo("After completion", { ["repeat"] = { unit = "day", every = 1 } }),
}, { deadlines = { both, taxes } }))
check(
	draw(rows),
	[[
	[title] {date} Upcoming
	[blank]
	[day] 24 Tomorrow
	[blank]
	[day] 25 Friday
	{todo} Both on one day |{deadline} 2 days left
	[blank]
	[day] 26 Saturday
	[blank]
	[day] 27 Sunday
	[blank]
	[day] 28 Monday
	[blank]
	[day] 29 Tuesday
	[blank]
	[day] 30 Wednesday
	[blank]
	[month] December
	{todo} Thu 31 Taxes |{deadline} 373 days left
	[blank]
	[month] December 2027
	{todo} Fri 31 Taxes |{deadline} deadline!
	[blank]
	[group] {repeating} Repeating To-Dos
	[rule]
	{todo} {repeating} After completion
]],
	"Upcoming, edges"
)
assert(rows[5].day == "2026-12-25")

-- Anytime and Someday
local anytime = {
	todo("Loose", { when = "anytime" }),
	soil,
	todo("In the area", { when = "anytime", ["list-id"] = "home" }),
	todo("Call", { when = "anytime", ["list-id"] = "dentist" }),
	todo("", { when = "anytime", ["list-id"] = "photos" }),
}
check(
	draw(build(snapshot("anytime", anytime, { today = { [soil.id] = true } }))),
	[[
	[title] {anytime} Anytime
	[blank]
	{todo} Loose
	[blank]
	[group] {project_empty} Book dentist
	[rule]
	{todo} Call
	[blank]
	[group] {area} Home
	[rule]
	{todo} In the area
	[blank]
	[group] {project_quarter} Balcony garden
	[rule]
	{todo} Order soil and planters {notes} 1/4 {today} |{deadline} 2 days left
	[blank]
	[group] {project_most} Photo archive
	[rule]
	{todo} New To-Do
]],
	"Anytime"
)
check(
	draw(build(snapshot("someday", {
		boat,
		todo("Buy wood", { when = "someday", ["list-id"] = "boat" }),
		todo("Pack", { when = "someday", ["list-id"] = "trip" }),
		todo("Learn to juggle", { when = "someday" }),
	}))),
	[[
	[title] {someday} Someday
	[blank]
	{todo} Learn to juggle
	[blank]
	[group] {project_empty} Spring trip
	[rule]
	{todo} Pack
	[blank]
	[group] {area} Home
	[rule]
	{project_empty} Build a boat
	[blank]
	[group] {project_empty} Build a boat
	[rule]
	{todo} Buy wood
]],
	"Someday, with projects outside the sidebar"
)

-- Project: project.html, all to-dos closed
local planting = item("heading", "Planting", { id = "planting", ["list-id"] = "garden" })
local later = item("heading", "Later", { id = "later", ["list-id"] = "garden" })
local project_items = {
	todo("Ask the neighbours about the drain", { when = "anytime", ["list-id"] = "garden" }),
	planting,
	basil,
	soil,
	todo("Repot the lemon tree", { when = "anytime", notes = "Pot", ["heading-id"] = "planting" }),
	later,
	todo("Grow a palm", { when = "someday", ["heading-id"] = "later" }),
	todo("Build a small bench", { when = "anytime", tags = { "weekend" }, ["heading-id"] = "later" }),
}
local project = snapshot({ type = "project", id = "garden" }, project_items, { logged = 1 })
check(
	draw(build(project)),
	[[
	[title] {project_quarter} Balcony garden
	[note] Everything that has to happen before the first warm week.
	[blank]
	{todo} Ask the neighbours about the drain
	[blank]
	[heading] Planting
	[rule]
	{todo} Order soil and planters {notes} 1/4 |{deadline} 2 days left
	{todo} Repot the lemon tree {notes}
	{todo} 4 Jan Sow basil and chives
	[blank]
	[heading] Later
	[rule]
	{todo} Build a small bench #weekend
	{todo} Grow a palm (dim)
	[blank]
	[more] Show 1 logged item
]],
	"Project"
)
rows = build(
	snapshot(
		{ type = "project", id = "garden" },
		{ soil, seedlings, basil },
		{ today = { [soil.id] = true, [seedlings.id] = true } }
	)
)
assert(rows[4].star == "today" and rows[5].star == "evening" and rows[6].star == false, "Today and This Evening")
rows = build(snapshot("today", { soil, seedlings }, { today = { [soil.id] = true, [seedlings.id] = true } }))
for _, row in ipairs(rows) do
	assert(not row.star, "Today itself has no stars")
end
project.logged, project.items =
	nil, { todo("Repeats", { ["repeat"] = { unit = "day", every = 1 } }), todo("Now", { when = "anytime" }) }
rows = build(project)
assert(rows[4].text == "Now" and rows[5].text == "Repeats" and rows[5].dim, "waiting for its next date")
project.logged = { seedlings, todo("Old", { canceled = true, ["completion-date"] = "2026-11-04T10:00:00Z" }) }
project.items = { planting, basil }
check(
	draw(build(project, { show_logged = true, show_later = false })),
	[[
	[title] {project_quarter} Balcony garden
	[note] Everything that has to happen before the first warm week.
	[blank]
	[heading] Planting
	[rule]
	[blank]
	[more] Show 1 later item
	[blank]
	[more] Hide logged items
	{done} 23 Dec Water the seedlings (dim)
	{canceled} 4 Nov Old (dim)
]],
	"Project, logged shown and later hidden"
)
check(
	draw(build(snapshot({ type = "project", id = "gone" }, {}))),
	[[
	[title] 
	[blank]
]],
	"a project that is gone"
)

-- Area, tag and the flat lists
check(
	draw(build(snapshot({ type = "area", id = "home" }, {
		boat,
		garden,
		todo("Fix the door", { when = "anytime", deadline = "2026-12-22", ["list-id"] = "home" }),
	}))),
	[[
	[title] {area} Home
	[blank]
	{project_quarter} Balcony garden {notes}
	{project_empty} Build a boat (dim)
	[blank]
	{todo} Fix the door |{deadline} 1 day ago!
]],
	"Area"
)
check(
	draw(build(snapshot({ type = "tag", id = "t" }, { garden, stretch }, { tag = item("tag", "health") }))),
	[[
	[title] # health
	[blank]
	{project_quarter} Balcony garden {notes} |Home
	{todo} Stretch for ten minutes #health |Run 10 km
]],
	"Tag"
)
check(draw(build(snapshot("inbox", {}))), "[title] {inbox} Inbox\n[blank]", "an empty Inbox")
check(
	draw(build(snapshot("repeating", { upcoming[1] }))),
	"[title] {repeating} Repeating\n[blank]\n{todo} {repeating} 24 Dec Water the plants",
	"Repeating"
)
check(
	draw(build(snapshot("deadlines", { bike, soil }))),
	"[title] {deadline} Deadlines\n[blank]\n{todo} Pay the bike workshop |{deadline} today!\n{todo} Order soil and planters {notes} 1/4 |{deadline} 2 days left",
	"Deadlines"
)
check(
	draw(build(snapshot("trash", { todo("", { trashed = true, when = TODAY }), item("project", "") }, { more = "x" }))),
	"[title] {trash} Trash\n[blank]\n{todo} New To-Do\n{project_empty} New Project\n[blank]\n[more] Show more",
	"Trash"
)
check(
	draw(build(snapshot("all-projects", { trip, garden, dentist, boat }))),
	[[
	[title] {projects} All Projects
	[blank]
	{project_empty} Spring trip
	{project_empty} Book dentist
	[blank]
	[group] {area} Home
	[rule]
	{project_quarter} Balcony garden {notes}
	{project_empty} Build a boat
]],
	"All Projects"
)

-- Logbook. `when` says nothing there: Things reports today for old to-dos too.
local function logged(title, done, attributes)
	attributes = attributes or {}
	attributes.when, attributes.completed, attributes["completion-date"] = TODAY, true, done
	return todo(title, attributes)
end
check(
	draw(build(snapshot("logbook", {
		logged("One", "2026-12-23T10:00:00Z", { ["list-id"] = "garden", deadline = "2026-12-01" }),
		logged("Two", "2026-12-22T10:00:00Z"),
		logged("Three", "2026-12-04T10:00:00Z"),
		logged("Four", "2026-11-25T10:00:00Z"),
		logged("Five", "2025-11-25T10:00:00Z"),
	}))),
	[[
	[title] {logbook} Logbook
	[blank]
	[month] Today
	{done} One |Balcony garden
	[blank]
	[month] Yesterday
	{done} Two
	[blank]
	[month] December
	{done} 4 Dec Three
	[blank]
	[month] November
	{done} 25 Nov Four
	[blank]
	[month] November 2025
	{done} 25 Nov 2025 Five
]],
	"Logbook"
)

-- Sidebar: today.html, plus the projects that stay out of it
local bar = snapshot("today", {})
table.insert(bar.sidebar, 2, { type = "project", id = "trip" })
check(
	draw(lists.sidebar(bar, {}, TODAY)),
	[[
	{inbox} Inbox |3
	[blank]
	{today} Today |5
	{date} Upcoming
	{anytime} Anytime
	{someday} Someday
	[blank]
	{logbook} Logbook
	{trash} Trash
	[blank]
	{project_empty} Book dentist
	[blank]
	{area} Home
	{project_quarter} Balcony garden
	{project_half} Sort the cellar
	[blank]
	{area} Side projects
	{project_most} Photo archive
	{project_empty} Synth patches
	[blank]
	{area} Health
	{project_quarter} Run 10 km
]],
	"Sidebar"
)
bar.counts = { inbox = 0, today = 0 }
bar.sidebar = { { type = "area", id = "home", items = { garden } }, { type = "area", id = "health", items = {} } }
check(
	draw(lists.sidebar(bar, { home = true }, TODAY)),
	[[
	{inbox} Inbox
	[blank]
	{today} Today
	{date} Upcoming
	{anytime} Anytime
	{someday} Someday
	[blank]
	{logbook} Logbook
	{trash} Trash
	[blank]
	{area_folded} Home
	[blank]
	{area} Health
]],
	"Sidebar, folded and without counts"
)
local weekly = item("project", "Weekly review", { ["repeat"] = { unit = "week", every = 1 } })
bar.projects[weekly.id] = weekly
bar.sidebar = { { type = "project", id = weekly.id } }
rows = lists.sidebar(bar, nil, TODAY)
assert(rows[#rows].view == "trash", "no blank row at the end")

-- No view loses an item.
for _, view in ipairs(lists.views) do
	local items = {
		todo("a", { when = "2026-11-01", ["list-id"] = "unknown" }),
		todo("b", { when = "evening" }),
		todo("c", { when = "2027-05-01", ["heading-id"] = "unknown" }),
		todo("d"),
		item("project", "e", { when = "someday", ["area-id"] = "side" }),
	}
	local seen = 0
	for _, row in ipairs(build(snapshot(view.id, items))) do
		seen = seen + ((row.kind == "todo" or row.kind == "project") and 1 or 0)
	end
	assert(seen == #items, view.id .. " shows " .. seen)
end

print("lists ok")
