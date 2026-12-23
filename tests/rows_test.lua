package.path = "lua/?.lua;" .. package.path

local rows = require("things.rows")

local function eq(got, want, what)
	assert(got == want, (what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function todo(id)
	return { kind = "todo", item = { id = id }, selectable = true }
end

local function list()
	return rows.number({
		{ kind = "title", text = "Today", view = "today" },
		{ kind = "blank" },
		todo("a"),
		todo("b"),
		{ kind = "blank" },
		{ kind = "heading", item = { id = "h" }, selectable = true },
		{ kind = "rule" },
		todo("c"),
		todo("a"),
		{ kind = "more", action = "logged", selectable = true },
	})
end

-- keys
local shown = list()
eq(shown[3].key, "a")
eq(shown[9].key, "a#2", "the same to-do on its deadline")
eq(shown[10].key, "logged")
eq(shown[1].key, nil, "a title can't be selected")
eq(rows.view_key({ type = "area", id = "x" }), "area:x")
eq(rows.view_key("today"), "today")

-- step
eq(rows.step(shown, 0, 1), 3, "from above the list")
eq(rows.step(shown, 4, 1), 6, "over a blank")
eq(rows.step(shown, 6, -1), 4)
eq(rows.step(shown, 3, -1), nil, "nothing above")
eq(rows.step(shown, 11, -1), 10)

-- same, first
eq(rows.same(shown, "c"), "c", "still there")
eq(rows.same(shown, "c#2"), "c", "one of two is gone")
eq(rows.same(shown, "gone"), nil)
eq(rows.same(shown, false), nil, "nothing selected")
eq(rows.first(shown), "a", "the first to-do")
eq(rows.first(rows.number({ { kind = "heading", item = { id = "h" }, selectable = true } })), "h")
eq(rows.first({}), nil)

-- ordinal, beside
eq(rows.ordinal(shown, "c"), 4)
eq(rows.beside(shown, 2, 1), 4, "the row that took the place")
eq(rows.beside(shown, 2, -1), 3, "the one above")
eq(rows.beside(shown, 1, -1), 3, "never above the first")
eq(rows.beside(shown, 99, 1), 10, "or below the last")
eq(rows.beside({}, 1, 1), nil)

-- range
eq(table.concat(rows.range(shown, "b", "a#2"), " "), "b c a#2", "headings stay out")
eq(table.concat(rows.range(shown, "c", "a"), " "), "a b c", "upwards")
eq(#rows.range(shown, "a", "gone"), 0)

-- home
local index = { areas = { area = {} }, headings = { head = { attributes = { ["list-id"] = "p" } } } }
local function home(attributes, kind, logged)
	local view = rows.home({ type = kind or "to-do", attributes = attributes }, index, "2026-12-23", logged)
	return rows.view_key(view)
end
eq(home({}), "inbox")
eq(home({ when = "2026-12-23" }), "today")
eq(home({ when = "2026-12-01" }), "today", "overdue")
eq(home({ when = "evening@20:00" }), "today")
eq(home({ when = "2026-12-24@08:00" }), "upcoming")
eq(home({ when = "someday" }), "someday")
eq(home({ ["repeat"] = {} }), "upcoming")
eq(home({ when = "2026-12-23", ["list-id"] = "p" }), "project:p")
eq(home({ ["heading-id"] = "head" }), "project:p")
eq(home({ when = "anytime", ["list-id"] = "area" }), "area:area")
eq(home({ completed = true, ["list-id"] = "area" }), "area:area", "done, and not logged yet")
eq(home({ completed = true, ["list-id"] = "area" }, nil, true), "logbook")
eq(home({ completed = true, ["list-id"] = "p" }, nil, true), "project:p")
eq(home({ canceled = true }), "inbox")
eq(home({ completed = true, when = "2026-12-23" }), "today")
eq(home({ completed = true, when = "2026-12-23" }, nil, true), "logbook")
eq(home({ trashed = true, ["list-id"] = "p" }), "trash")
eq(home({ ["area-id"] = "area" }, "project"), "area:area")

-- scroll
eq(rows.scroll(0, 5, 5, 20, 40), 0, "in view")
eq(rows.scroll(0, 19, 19, 20, 40), 1, "two lines of air below")
eq(rows.scroll(20, 10, 10, 20, 40), 7, "and above")
eq(rows.scroll(0, 40, 40, 20, 40), 20, "the end")
eq(rows.scroll(9, 1, 1, 20, 10), 0, "a short list never scrolls")
eq(rows.scroll(0, 5, 5, 1, 9), 4, "one line")

-- fit
local function fit(width)
	local kept, gap = rows.fit({ { "a", "one" }, { "b", "three" }, { "c", "two" } }, width, function(s)
		return #s
	end)
	local labels = {}
	for i, hint in ipairs(kept) do
		labels[i] = hint[2]
	end
	return table.concat(labels, " ") .. " " .. gap
end
eq(fit(40), "one three two 2")
eq(fit(20), "one three two 1", "closer together first")
eq(fit(19), "one two 2", "then the longest goes")
eq(fit(3), "one 1", "one always stays")

print("rows ok")
