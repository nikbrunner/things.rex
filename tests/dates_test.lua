package.path = "lua/?.lua;" .. package.path
local dates = require("things.dates")
local icons = require("things.icons")

local function eq(got, want, what)
	assert(got == want, (what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local WED = "2026-12-23"

-- arithmetic
eq(dates.add("2026-12-31", 1), "2027-01-01")
eq(dates.add("2027-01-01", -1), "2026-12-31")
eq(dates.add("2028-02-28", 1), "2028-02-29", "leap day")
eq(dates.add("2027-02-28", 1), "2027-03-01")
eq(dates.add("2026-12-23", 365), "2027-12-23")
eq(dates.diff("2027-01-04", WED), 12)
eq(dates.weekday(WED), 3)
eq(dates.weekday("2028-02-29"), 2)
eq(dates.weekday("2026-12-27"), 7)
eq(dates.weekday("1969-12-28"), 7)
eq(dates.add_months("2027-01-31", 1), "2027-02-28")
eq(dates.add_months("2026-12-23", -12), "2025-12-23")

-- parse: every suggestion's `when`, joined
local function parse(input, want, today, deadline)
	local got = {}
	for i, s in ipairs(dates.parse(input, today or WED, deadline)) do
		got[i] = s.when
	end
	eq(table.concat(got, " "), want, input)
end

parse("", "")
parse("  ", "")
parse("xyz", "")
parse("today", WED)
parse("Heute", WED .. " evening") -- "heute abend"
parse("tomorrow", "2026-12-24")
parse("tom", "2026-12-24")
parse("morgen", "2026-12-24")
parse("übermorgen", "2026-12-25")
parse("day after tomorrow", "2026-12-25")
parse("evening", "evening")
parse("this evening", "evening")
parse("heute Abend", "evening")
parse("tonight", "evening")
parse("someday", "someday")
parse("irgendwann", "someday")
parse("fri", "2026-12-25")
parse("Freitag", "2026-12-25")
parse("wed", "2026-12-30") -- the same weekday as today
parse("Mittwoch", "2026-12-30")
parse("am Mo.", "2026-12-28 2026-12-24")
parse("sat", "2026-12-26")
parse("so", "2026-12-27 someday")
parse("to", "2026-12-23 2026-12-24 evening")
parse("di", "2026-12-29")
parse("next week", "2026-12-28")
parse("nächste Woche", "2026-12-28")
parse("next month", "2027-01-01")
parse("next year", "2027-01-01")
parse("next fri", "2027-01-01 2026-12-25")
parse("nächsten Montag", "2026-12-28")
parse("diesen Freitag", "2026-12-25")

parse("17d", "2027-01-09")
parse("in 3 days", "2026-12-26")
parse("in 3 Tagen", "2026-12-26")
parse("in a week", "2026-12-30")
parse("in einer Woche", "2026-12-30")
parse("2w", "2027-01-06")
parse("2 wochen", "2027-01-06")
parse("2mo", "2027-02-23")
parse("1y", "2027-12-23")
parse("0d", WED)
parse("jul9 + 17d", "2027-07-26")
parse("17d from jul9", "2027-07-26")

parse("4 jan", "2027-01-04")
parse("jan 4", "2027-01-04")
parse("jan4", "2027-01-04")
parse("January 4th", "2027-01-04")
parse("jan 4, 2028", "2028-01-04")
parse("4. Januar 2028", "2028-01-04")
parse("4. März", "2027-03-04")
parse("25 dez", "2026-12-25")
parse("23 dec", WED) -- today by its date
parse("22 dec", "2027-12-22")
parse("4.1.", "2027-01-04")
parse("4.1", "2027-01-04")
parse("24.12.", "2026-12-24")
parse("4.1.28", "2028-01-04")
parse("4.1.2028", "2028-01-04")
parse("10-3", "2027-03-10 2027-10-03")
parse("25/12", "2026-12-25")
parse("12/25", "2026-12-25")
parse("2027-01-04", "2027-01-04")
parse("2026-01-04", "") -- gone
parse("29 feb", "2028-02-29")
parse("29.2.", "2028-02-29")
parse("31 feb", "")
parse("4", "2027-01-04")
parse("31", "2027-01-31", "2027-01-31")
parse("31", "2027-03-31", "2027-02-01")
parse("4 ma", "2027-03-04 2027-05-04")
parse("jan", "2027-01-01")
parse("jan 2028", "2028-01-01")
parse("Fri 25 Dec", "2026-12-25")
parse("Fr, 25.12.", "2026-12-25")
parse("wed jul", "2027-07-07 2027-07-14 2027-07-21 2027-07-28")
parse("3rd wed jul", "2027-07-21")
parse("3rd wed jul 2028", "2028-07-19")
parse("last fri jul", "2027-07-30")
parse("letzter Fr im Juli", "2027-07-30")

-- parse: times
parse("tues 8am", "2026-12-29@08:00")
parse("fri 20:00", "2026-12-25@20:00")
parse("Fr um 20 Uhr", "2026-12-25@20:00")
parse("Fr 8.30 Uhr", "2026-12-25@08:30")
parse("8:15pm tomorrow", "2026-12-24@20:15")
parse("4.1. 9:00", "2027-01-04@09:00")
parse("fri 12am", "2026-12-25@00:00")
parse("fri 12pm", "2026-12-25@12:00")
parse("2p", "2026-12-23@14:00 2026-12-24@14:00")
parse("10-3 9", "2027-03-10@09:00 2027-03-10@21:00 2027-10-03@09:00 2027-10-03@21:00")
parse("fri 20", "2026-12-25@20:00")
parse("evening 8", "evening@20:00")
parse("evening 20:00", "evening@20:00")
parse("someday 8am", "someday")
parse("fri 25:00", "")
parse("fri 13pm", "")
parse("8 apr", "2027-04-08")

-- parse: deadlines have no time, evening or someday
parse("tues 8am", "2026-12-29", WED, true)
parse("to", "2026-12-23 2026-12-24", WED, true)
parse("someday", "", WED, true)
parse("8am", "", WED, true)

local s = dates.parse("tues 8am", WED)[1]
eq(s.reminder, "08:00")
eq(s.label, "Tue 29 Dec 08:00")
eq(dates.parse("fri", WED)[1].reminder, nil)
eq(dates.parse("tod", WED)[1].label, "Today")
eq(dates.parse("tom", WED)[1].label, "Tomorrow")
eq(dates.parse("evening 20:00", WED)[1].label, "This Evening 20:00")
eq(dates.parse("someday", WED)[1].label, "Someday")

-- calendar
local function calendar(today, first, weeks)
	local lines = {}
	for i, week in ipairs(dates.calendar(today, first, weeks)) do
		local cells = {}
		for k, cell in ipairs(week) do
			cells[k] = cell.text == "" and "." or cell.text
		end
		lines[i] = table.concat(cells, " ")
	end
	return table.concat(lines, "\n")
end
eq(calendar(WED), ". . " .. icons.today .. "  24 25 26 27\n28 29 30 31 Jan 2 3\n4 5 6 7 8 9 10", "as in pickers.html")
eq(calendar(WED, "2027-02-28", 2), "22 23 24 25 26 27 28\nMar 2 3 4 5 6 7")
eq(dates.calendar(WED)[2][5].date, "2027-01-01")
eq(dates.calendar(WED)[1][1].past, true)

-- labels
eq(dates.short("2027-01-04", WED), "4 Jan")
eq(dates.short("2027-12-23", WED), "23 Dec 2027")
eq(dates.short("2025-11-25", WED), "25 Nov 2025")
eq(dates.long("2026-12-25", WED), "Fri 25 Dec")
eq(dates.relative(WED, WED), "Today")
eq(dates.relative("2026-12-24", WED), "Tomorrow")
eq(dates.relative("2026-12-29", WED), "Tue")
eq(dates.relative("2026-12-30", WED), "30 Dec")
eq(dates.when_label("2026-12-20", WED), "Today", "an overdue start is in Today")
eq(dates.when_label("evening@20:00", WED), "This Evening 20:00")
eq(dates.when_label("2026-12-25@08:00", WED), "Fri 08:00")
eq(dates.when_label("anytime", WED), "Anytime")
eq(dates.when_label(nil, WED), nil)
eq(dates.weekday_name("2026-12-25"), "Friday")
eq(dates.month_label("2027-01-04", WED), "January")
eq(dates.month_label("2027-12-01", WED), "December 2027")
eq(dates.month_label("2025-12-31", WED), "December 2025")

local function deadline(date, text, short, urgent)
	local label = dates.deadline(date, WED)
	eq(
		label.text .. "|" .. label.short .. "|" .. tostring(label.urgent),
		text .. "|" .. short .. "|" .. tostring(urgent)
	)
end
deadline(WED, "today", "today", true)
deadline("2026-12-24", "1 day left", "1 d", false)
deadline("2026-12-25", "2 days left", "2 d", false)
deadline("2026-12-22", "1 day ago", "1 d ago", true)
deadline("2026-12-20", "3 days ago", "3 d ago", true)

-- The day a UTC timestamp falls on here, whatever the time zone of the test.
local noon = os.time({ year = 2026, month = 7, day = 1, hour = 0, min = 30 })
eq(dates.local_day(os.date("!%Y-%m-%dT%H:%M:%SZ", noon)), "2026-07-01")
noon = os.time({ year = 2026, month = 12, day = 31, hour = 23, min = 30 })
eq(dates.local_day(os.date("!%Y-%m-%dT%H:%M:%SZ", noon)), "2026-12-31")

print("dates ok")
