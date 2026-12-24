-- The icons by role. Those in GLYPHS are from the Material Design set of the Nerd Fonts, with
-- their name there and their code point.
local GLYPHS = {
	inbox = { "inbox", 0xF0687 },
	today = { "star", 0xF04CE },
	evening = { "weather_night", 0xF0594 },
	date = { "calendar_month", 0xF0E17 },
	anytime = { "layers", 0xF0328 },
	someday = { "archive", 0xF003C },
	logbook = { "book_check", 0xF14F3 },
	trash = { "trash_can", 0xF0A79 },
	projects = { "circle_multiple_outline", 0xF0695 },

	project_empty = { "checkbox_blank_circle_outline", 0xF0766 },
	project_quarter = { "circle_slice_2", 0xF0A9F },
	project_half = { "circle_slice_4", 0xF0AA1 },
	project_most = { "circle_slice_6", 0xF0AA3 },
	area = { "chevron_down", 0xF0140 },
	area_folded = { "chevron_right", 0xF0142 },
	todo = { "checkbox_blank_outline", 0xF0131 },
	done = { "checkbox_marked", 0xF0132 },
	canceled = { "close_box", 0xF0157 },

	deadline = { "flag", 0xF023B },
	repeating = { "repeat", 0xF0456 },
	notes = { "text", 0xF09A8 },

	no_date = { "calendar_month_outline", 0xF0E18 },
	no_tags = { "tag_outline", 0xF04FC },
	no_checklist = { "format_list_checks", 0xF0756 },
	no_deadline = { "flag_outline", 0xF023D },

	search = { "magnify", 0xF0349 },
	add = { "plus", 0xF0415 },
	clear = { "close", 0xF0156 },
	chosen = { "check", 0xF012C },
}

local M = {
	tag = "#",
	-- The checklist of an open to-do is quieter, with signs that are one cell wide.
	item = "○",
	item_done = "✓",
	item_canceled = "×",
	-- Goes between an icon and its text. rex.text.width counts an icon as one cell, but the Mac
	-- app draws it over the empty one after it too.
	gap = "  ",
}
for role, glyph in pairs(GLYPHS) do
	local code = glyph[2]
	M[role] = string.char(
		240 + math.floor(code / 262144),
		128 + math.floor(code / 4096) % 64,
		128 + math.floor(code / 64) % 64,
		128 + code % 64
	)
end
return M
