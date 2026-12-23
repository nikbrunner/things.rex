-- Dates as "yyyy-mm-dd" strings, which compare like the days they name. Weeks
-- start on Monday. Today is always an argument.
local icons = require("things.icons")
local text = require("things.text")

local M = {}

-- As typed, English and German, folded: the exact abbreviations come before
-- anything they are only a prefix of.
local DAYS = {
	{ "mo", "mon", "monday", "montag" },
	{ "di", "tue", "tues", "tuesday", "dienstag" },
	{ "mi", "wed", "wednesday", "mittwoch" },
	{ "do", "thu", "thurs", "thursday", "donnerstag" },
	{ "fr", "fri", "friday", "freitag" },
	{ "sa", "sat", "saturday", "samstag" },
	{ "so", "sun", "sunday", "sonntag" },
}
local MONTHS = {
	{ "jan", "january", "januar" },
	{ "feb", "february", "februar" },
	{ "mar", "march", "marz", "mrz" },
	{ "apr", "april" },
	{ "may", "mai" },
	{ "jun", "june", "juni" },
	{ "jul", "july", "juli" },
	{ "aug", "august" },
	{ "sep", "sept", "september" },
	{ "oct", "october", "okt", "oktober" },
	{ "nov", "november" },
	{ "dec", "december", "dez", "dezember" },
}
local UNITS = {
	{ "d", "day", "days", "tag", "tage", "tagen" },
	{ "w", "week", "weeks", "woche", "wochen" },
	{ "mo", "month", "months", "monat", "monate", "monaten" },
	{ "y", "year", "years", "jahr", "jahre", "jahren" },
}
local PHRASES = {
	{ "today", "heute" },
	{ "tomorrow", "morgen" },
	{ "day after tomorrow", "ubermorgen" },
	{ "evening", "this evening", "tonight", "abend", "heute abend" },
	{ "next week", "nachste woche" },
	{ "next month", "nachster monat", "nachsten monat" },
	{ "next year", "nachstes jahr" },
	{ "someday", "irgendwann" },
}
local FILLERS = {}
for word in ("on at of the am um im der den dem gegen"):gmatch("%a+") do
	FILLERS[word] = ""
end
local ORDINALS = { st = true, nd = true, rd = true, th = true }
local ONE = { a = true, an = true, ein = true, eine = true, einem = true, einer = true }

local DAY_NAMES = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
local MONTH_NAMES = {
	"January",
	"February",
	"March",
	"April",
	"May",
	"June",
	"July",
	"August",
	"September",
	"October",
	"November",
	"December",
}

local MAX_SUGGESTIONS = 5

local function split(date)
	local y, m, d = date:match("^(%d+)-(%d+)-(%d+)")
	return tonumber(y), tonumber(m), tonumber(d)
end

local function join(y, m, d)
	return ("%04d-%02d-%02d"):format(y, m, d)
end

-- Days since 1970-01-01, by the usual civil calendar arithmetic, which counts
-- years from March.
local function to_days(date)
	local y, m, d = split(date)
	if m <= 2 then
		y, m = y - 1, m + 12
	end
	return 365 * y
		+ math.floor(y / 4)
		- math.floor(y / 100)
		+ math.floor(y / 400)
		+ math.floor((153 * (m - 3) + 2) / 5)
		+ d
		- 719469
end

local function from_days(days)
	days = days + 719468
	local era = math.floor(days / 146097)
	local doe = days - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local m = mp < 10 and mp + 3 or mp - 9
	return join(yoe + era * 400 + (m <= 2 and 1 or 0), m, doy - math.floor((153 * mp + 2) / 5) + 1)
end

function M.add(date, days)
	return from_days(to_days(date) + days)
end

function M.diff(a, b)
	return to_days(a) - to_days(b)
end

-- 1 is Monday.
function M.weekday(date)
	return (to_days(date) + 3) % 7 + 1
end

local function month_length(y, m)
	return m == 2 and ((y % 4 == 0 and y % 100 ~= 0 or y % 400 == 0) and 29 or 28)
		or (m == 4 or m == 6 or m == 9 or m == 11) and 30
		or 31
end

-- A day the target month lacks becomes its last one.
function M.add_months(date, months)
	local y, m, d = split(date)
	local index = y * 12 + m - 1 + months
	y, m = math.floor(index / 12), index % 12 + 1
	return join(y, m, math.min(d, month_length(y, m)))
end

-- The day here of a UTC timestamp such as "2026-12-23T09:05:19Z".
function M.local_day(timestamp)
	local h, min, s = timestamp:match("T(%d+):(%d+):(%d+)")
	return os.date("%Y-%m-%d", to_days(timestamp) * 86400 + h * 3600 + min * 60 + s)
end

-- The indices of the names a word is, and of those it begins.
local function lookup(names, word)
	local exact, prefix = {}, {}
	for i, aliases in ipairs(names) do
		local begins, is = false, false
		for _, name in ipairs(aliases) do
			is = is or name == word
			begins = begins or name:sub(1, #word) == word
		end
		if is then
			exact[#exact + 1] = i
		elseif begins then
			prefix[#prefix + 1] = i
		end
	end
	return exact, prefix
end

local function best(names, word)
	local exact, prefix = lookup(names, word)
	return exact[1] and exact or prefix
end

local function valid(y, m, d)
	return m >= 1 and m <= 12 and d >= 1 and d <= month_length(y, m) and join(y, m, d) or nil
end

-- The next time a day of a month comes, up to eight years ahead for 29 February.
local function next_date(today, m, d)
	local year = split(today)
	for y = year, year + 8 do
		local date = valid(y, m, d)
		if date and date >= today then
			return date
		end
	end
end

-- With a typed year, that day and no other.
local function dated(today, y, m, d)
	m, d = tonumber(m), tonumber(d)
	if y == "" then
		return next_date(today, m, d)
	end
	if #y == 2 or #y == 4 then
		return valid(#y == 2 and 2000 + y or tonumber(y), m, d)
	end
end

local function next_weekday(today, weekday)
	return M.add(today, (weekday - M.weekday(today) - 1) % 7 + 1)
end

local function next_week(today)
	return M.add(today, 8 - M.weekday(today))
end

local function next_month(today)
	return M.add_months(today:sub(1, 8) .. "01", 1)
end

local function offset(date, count, unit)
	count = tonumber(count)
	if unit <= 2 then
		return M.add(date, count * (unit == 1 and 1 or 7))
	end
	return M.add_months(date, count * (unit == 3 and 1 or 12))
end

local function phrase(today, index)
	return ({
		today,
		M.add(today, 1),
		M.add(today, 2),
		"evening",
		next_week(today),
		next_month(today),
		next_month(today:sub(1, 5) .. "12-01"),
		"someday",
	})[index]
end

-- Weekdays of a month: all of them, the nth, or the last (-1).
local function month_weekdays(today, weekday, month, year, nth)
	local this_year = split(today)
	for y = year or this_year, year or this_year + 1 do
		local dates = {}
		for d = 1, month_length(y, month) do
			local date = join(y, month, d)
			if M.weekday(date) == weekday then
				dates[#dates + 1] = date
			end
		end
		if nth then
			dates = { dates[nth == -1 and #dates or nth] }
		end
		if dates[1] and dates[#dates] >= today then
			return dates
		end
	end
	return {}
end

-- What a text without a time can mean, best first: dates, "evening", "someday".
local function resolve(s, today)
	local found = {}
	local function add(when)
		if when and not found[when] and (when >= today or when:find("^%a")) and #when <= 10 then
			found[when] = true
			found[#found + 1] = when
		end
	end

	-- jul 9 + 17d, 17d from jul 9
	local base, count, unit = s:match("^(.-) ?%+ ?(%d%d?%d?%d?) ?(%a+)$")
	if not base then
		count, unit, base = s:match("^(%d%d?%d?%d?) ?(%a+) from (.+)$")
	end
	if base then
		for _, when in ipairs(resolve(base, today)) do
			for _, index in ipairs(best(UNITS, unit)) do
				add(when:find("^%d") and offset(when, count, index))
			end
		end
		return found
	end

	-- 2027-01-04
	local y, m, d = s:match("^(%d%d%d%d)-(%d%d?)-(%d%d?)$")
	if y then
		add(dated(today, y, m, d))
		return found
	end
	-- 4.1.
	d, m, y = s:match("^(%d%d?)%. ?(%d%d?)%.? ?(%d*)$")
	if d then
		add(dated(today, y, m, d))
		return found
	end
	-- 10-3, the day first and then the American way
	d, m, y = s:match("^(%d%d?)[-/](%d%d?)[-/]?(%d*)$")
	if d then
		add(dated(today, y, m, d))
		add(dated(today, y, d, m))
		return found
	end

	-- A weekday in front of a date adds nothing.
	local word, rest = s:match("^(%a+)[., ]+(.*%d.*)$")
	if word and rest:find("[%a./-]") and best(DAYS, word)[1] then
		return resolve(rest, today)
	end

	s = s:gsub("(%d)(%a%a)%f[%A]", function(digit, suffix)
		return ORDINALS[suffix] and digit or nil
	end)
	s = s:gsub("(%d)(%a)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("[., ]+", " "):gsub(" $", "")
	s = s:gsub("^in (%a+) ", function(one)
		return ONE[one] and "1 " or nil
	end)
	s = s:gsub("^in ", "")

	-- 4
	if s:find("^%d%d?$") then
		local first = today:sub(1, 8) .. "01"
		for ahead = 0, 12 do
			y, m = split(M.add_months(first, ahead))
			local date = valid(y, m, tonumber(s))
			if date and date >= today then
				add(date)
				break
			end
		end
		return found
	end

	-- 17 d, 4 jan
	count, word, y = (s .. " "):match("^(%d%d?%d?%d?) (%a+) (%d*) ?$")
	if count then
		local exact, prefix = lookup(UNITS, word)
		if not exact[1] and #count <= 2 then
			for _, month in ipairs(best(MONTHS, word)) do
				add(dated(today, y, month, count))
			end
		end
		if y == "" then
			for _, index in ipairs(exact[1] and exact or prefix) do
				add(offset(today, count, index))
			end
		end
		return found
	end

	-- jan 4, jan 2028
	word, d, y = (s .. " "):match("^(%a+) (%d%d?) (%d*) ?$")
	if not word then
		word, y = s:match("^(%a+) (%d%d%d%d)$")
		d = 1
	end
	if word then
		for _, month in ipairs(best(MONTHS, word)) do
			add(dated(today, y, month, d))
		end
		return found
	end

	-- wed jul, 3 wed jul, last fri jul 2028
	local which, day, month = s:match("^(%w+) (%a+) (%a+)")
	local nth = which and (tonumber(which) or (which == "last" or which:find("^letzte[nrs]?$")) and -1)
	if not nth then
		day, month = s:match("^(%a+) (%a+)")
	end
	if day then
		y = tonumber(s:match(" (%d%d%d%d)$"))
		for _, weekday in ipairs(best(DAYS, day)) do
			for _, index in ipairs(best(MONTHS, month)) do
				for _, date in ipairs(month_weekdays(today, weekday, index, y, nth)) do
					add(date)
				end
			end
		end
	end

	word = s:match("^next (%a+)$") or s:match("^nachste[nrs]? (%a+)$")
	if word then
		for _, index in ipairs(best(DAYS, word)) do
			add(M.add(next_week(today), index - 1))
			add(next_weekday(today, index))
		end
	end

	word = s:match("^this (%a+)$") or s:match("^diese[nrs]? (%a+)$") or s
	local phrases, more_phrases = lookup(PHRASES, s)
	local days, more_days = lookup(DAYS, word)
	local months, more_months = lookup(MONTHS, word)
	for _, set in ipairs({ { phrases, days, months }, { more_phrases, more_days, more_months } }) do
		for _, index in ipairs(set[1]) do
			add(phrase(today, index))
		end
		for _, index in ipairs(set[2]) do
			add(next_weekday(today, index))
		end
		for _, index in ipairs(set[3]) do
			add(next_date(today, index, 1))
		end
	end
	return found
end

-- "hh:mm", or nil when no clock shows it.
local function clock(h, m, half)
	h, m = tonumber(h), tonumber(m == "" and 0 or m)
	if half ~= "" then
		if h < 1 or h > 12 then
			return nil
		end
		h = h % 12 + (half == "p" and 12 or 0)
	end
	return h < 24 and m < 60 and ("%02d:%02d"):format(h, m) or nil
end

-- The text without its time, whether it had one, and the time.
local function take_time(s)
	local from, to, h, m, half = s:find("%f[%d](%d%d?):(%d%d) ?([ap]?)m?%f[%W]")
	if not from then
		from, to, h, half = s:find("%f[%d](%d%d?) ?([ap])m?%f[%W]")
		m = ""
	end
	if not from then
		from, to, h, m = s:find("%f[%d](%d%d?)[.:]?(%d*) ?uhr%f[%W]")
		half = ""
	end
	if not from then
		return s, false
	end
	return s:sub(1, from - 1) .. " " .. s:sub(to + 1), true, clock(h, m, half)
end

local function tidy(s)
	return (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function label(when, time, today)
	local name = when == "evening" and "This Evening"
		or when == "someday" and "Someday"
		or when == today and "Today"
		or when == M.add(today, 1) and "Tomorrow"
		or M.long(when, today)
	return time and name .. " " .. time or name
end

-- What the input may mean, best first: { when = the value Things takes, reminder =
-- "hh:mm" or nil, label = }. With `deadline` only dates count.
function M.parse(input, today, deadline)
	local s, timed, time = take_time(tidy((text.fold(input))))
	if timed and not time then
		return {}
	end
	s = tidy((s:gsub("%a+", FILLERS)))
	local times = { time }
	local whens
	if s == "" then
		whens = timed and not deadline and { today, M.add(today, 1) } or {}
	else
		whens = resolve(s, today)
		-- fri 8: morning or evening
		local before, hour = s:match("^(.+) (%d%d?)$")
		if not whens[1] and not timed and before and tonumber(hour) < 24 then
			whens = resolve(before, today)
			hour = tonumber(hour)
			times = { clock(hour, 0, "") }
			if hour > 0 and hour < 12 then
				times[2] = clock(hour + 12, 0, "")
			end
		end
	end

	local suggestions = {}
	local function suggest(when, reminder)
		if #suggestions < MAX_SUGGESTIONS then
			suggestions[#suggestions + 1] = {
				when = reminder and when .. "@" .. reminder or when,
				reminder = reminder,
				label = label(when, reminder, today),
			}
		end
	end
	for _, when in ipairs(whens) do
		if when:find("^%d") and (deadline or not times[1]) then
			suggest(when)
		elseif not deadline then
			if when == "someday" or not times[1] then
				suggest(when)
			else
				for _, reminder in ipairs(times) do
					if when ~= "evening" or reminder >= "12:00" then
						suggest(when, reminder)
					end
				end
			end
		end
	end
	return suggestions
end

-- Weeks of seven cells { date, text, today, past } for the small calendar, from
-- the week of `first` (today without it). Past days are empty.
function M.calendar(today, first, weeks)
	first = first or today
	local monday = M.add(first, 1 - M.weekday(first))
	local rows = {}
	for week = 1, weeks or 3 do
		rows[week] = {}
		for weekday = 1, 7 do
			local date = M.add(monday, (week - 1) * 7 + weekday - 1)
			local _, m, d = split(date)
			rows[week][weekday] = {
				date = date,
				today = date == today,
				past = date < today,
				text = date < today and "" or date == today and icons.today .. " " or d == 1 and MONTH_NAMES[m]:sub(
					1,
					3
				) or tostring(d),
			}
		end
	end
	return rows
end

function M.weekday_name(date)
	return DAY_NAMES[M.weekday(date)]
end

-- "January", with its year when that is not the nearest one.
function M.month_label(date, today)
	local y, m = split(date)
	local this_year, this_month = split(today)
	local far = math.abs((y - this_year) * 12 + m - this_month) >= 12
	return MONTH_NAMES[m] .. (far and " " .. y or "")
end

-- "4 Jan", with its year from twelve months away.
function M.short(date, today)
	local y, m, d = split(date)
	local far = date >= M.add_months(today, 12) or date <= M.add_months(today, -12)
	return d .. " " .. MONTH_NAMES[m]:sub(1, 3) .. (far and " " .. y or "")
end

-- "Fri 25 Dec"
function M.long(date, today)
	return M.weekday_name(date):sub(1, 3) .. " " .. M.short(date, today)
end

-- "Mon 4"
function M.weekday_day(date)
	local _, _, d = split(date)
	return M.weekday_name(date):sub(1, 3) .. " " .. d
end

-- "Today", "Tomorrow", "Fri" within the week, then "4 Jan".
function M.relative(date, today)
	local days = M.diff(date, today)
	return days == 0 and "Today"
		or days == 1 and "Tomorrow"
		or days > 1 and days < 7 and M.weekday_name(date):sub(1, 3)
		or M.short(date, today)
end

-- The value of a to-do's `when`, for the line of an open one.
function M.when_label(when, today)
	if not when then
		return nil
	end
	local day, time = when:match("^([^@]+)@?(.*)$")
	local name = day == "evening" and "This Evening"
		or day == "anytime" and "Anytime"
		or day == "someday" and "Someday"
		or day <= today and "Today"
		or M.relative(day, today)
	return time ~= "" and name .. " " .. time or name
end

-- { text = "2 days left", short = "2 d" for the narrow pane, urgent = }
function M.deadline(date, today)
	local days = M.diff(date, today)
	if days == 0 then
		return { text = "today", short = "today", urgent = true }
	end
	local count = math.abs(days)
	local plural = count == 1 and " day" or " days"
	if days < 0 then
		return { text = count .. plural .. " ago", short = count .. " d ago", urgent = true }
	end
	return { text = count .. plural .. " left", short = count .. " d", urgent = false }
end

return M
