package.path = "lua/?.lua;" .. package.path

local function cells(s)
	return select(2, s:gsub("[^\128-\191]", ""))
end
rex = {
	tui = {
		style = function(look)
			return function(s)
				return look.fg == 11 and "<" .. s .. ">" or s
			end
		end,
	},
	text = {
		width = cells,
		truncate = function(s, width)
			local result = ""
			for char in s:gmatch("[^\128-\191][\128-\191]*") do
				if cells(result) < width then
					result = result .. char
				end
			end
			return result
		end,
	},
}

local icons = require("things.icons")
local paint = require("things.paint")

-- {todo} in the expected text is the icon of that role.
local function eq(got, want, what)
	want = want:gsub("{([%w_]+)}", icons)
	assert(got == want, (what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

eq((paint.cut("Größe", 5)), "Größe")
eq((paint.cut("Größe", 4)), "Grö…")
eq((paint.cut("one two", 5)), "one…", "no space before the dots")
eq((paint.cut("a\tb", 5)), "a b")
eq((paint.cut("ab", 0)), "")

local function marked(text, width, ranges)
	return table.concat(paint.marked(text, width, ranges))
end
eq(marked("Sort the cellar", 20, { { 1, 2 }, { 10, 12 } }), "<So>rt the <cel>lar")
eq(marked("Sort the cellar", 11, { { 10, 12 } }), "Sort the <c>…", "a match up to the cut")
eq(marked("Sort the cellar", 6, { { 10, 12 } }), "Sort…", "a match behind it")

-- One line of a list, with the row of 40 cells it takes.
local function item(row, width, opts)
	row.icon, row.kind = icons.todo, row.kind or "todo"
	local line = paint.item(row, width, opts or {})
	local left, right = table.concat(line.left), line.right and table.concat(line.right) or ""
	assert(cells((left:gsub("[<>]", ""))) + line.right_width + 2 <= width, "too wide: " .. left .. "|" .. right)
	return left:gsub("^< > ", "") .. "|" .. right
end
local deadline = { text = "2 days left", short = "2 d", flag = true }
eq(
	item({ text = "Soil", notes = true, checklist = "1/4", tags = { "x" }, right = deadline }, 40),
	"{todo}  Soil {notes}  1/4 #x|{deadline}  2 days left"
)
eq(item({ text = "Soil", tags = { "x" }, right = deadline }, 40, { compact = true }), "{todo}  Soil|{deadline}  2 d")
eq(item({ text = "Soil", star = "today", repeating = true }, 40), "{todo}  <{today}  >{repeating}  Soil|")
eq(item({ text = "Soil", star = "evening" }, 40), "{todo}  {evening}  Soil|")
eq(
	item({ text = "Soil", right = { text = "Garden" } }, 40, { compact = true }),
	"{todo}  Soil|",
	"no project in the pane"
)
eq(
	item({ text = "Order a lot of soil", notes = true, tags = { "x" }, right = deadline }, 33),
	"{todo}  Order… {notes} |{deadline}  2 days left"
)

print("paint ok")
