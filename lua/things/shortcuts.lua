local keys = require("things.keys")
local M = {}

local PHYSICAL = {
	["/"] = "Slash",
	["["] = "BracketLeft",
	["]"] = "BracketRight",
	[","] = "Comma",
	["."] = "Period",
	up = "ArrowUp",
	down = "ArrowDown",
	left = "ArrowLeft",
	right = "ArrowRight",
}

local function by_place(mods, name)
	local code = PHYSICAL[name] or name:gsub("^%l", string.upper):gsub("^%u$", "Key%0"):gsub("^%d$", "Digit%0")
	return mods .. "[" .. code .. "]"
end

function M.bind()
	local prefixes, bound = {}, {}
	for _, binding in ipairs(rex.bindings()) do
		if not binding.mode then
			-- A newer single key can replace a prefix. The > in ctrl+> isn't a separator.
			local first = binding.key:match("^(.-[^+])>.")
			prefixes[first or binding.key] = first ~= nil
			bound[binding.key] = binding.action or binding.fn
		end
	end

	for key, repeats in pairs(keys.modified) do
		local mods, name = key:match("^(.+%+)(.+)$")
		local place = by_place(mods, name)
		local shifted = mods == "ctrl+shift+" and keys.shifted[name] and "ctrl+" .. keys.shifted[name]
		if not (prefixes[key] or prefixes[place] or prefixes[shifted]) then
			local action = repeats and "nikbrunner.things.held" or "nikbrunner.things.shortcut"
			local function bind(spelling)
				if spelling and bound[spelling] ~= action then
					rex.bind(spelling, action, { key = key })
				end
			end
			bind(key)
			bind(shifted)
			-- Mac tab shortcuts use the physical digits, regardless of keyboard layout.
			if bound[place] or name:match("^%d$") then
				bind(place)
			end
		end
	end
end

return M
