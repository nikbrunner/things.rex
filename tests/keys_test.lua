package.path = "lua/?.lua;" .. package.path
rex = {
	tui = {
		style = function()
			return function(s)
				return s
			end
		end,
	},
	text = { width = string.len },
	time = {
		monotonic = function()
			return 0
		end,
	},
}

local keys = require("things.keys")

-- Every key of design/frames/keys.html, as Rex spells it.
local LIST = [[
cmd+n space shift+cmd+c alt+cmd+n shift+cmd+n cmd+d
enter cmd+enter cmd+k alt+cmd+k backspace cmd+z
cmd+s cmd+t cmd+e cmd+r cmd+o ctrl+[ ctrl+] ctrl+shift+[ ctrl+shift+] shift+cmd+d
ctrl+, ctrl+. ctrl+shift+, ctrl+shift+.
shift+cmd+t shift+cmd+m cmd+up cmd+down alt+cmd+up alt+cmd+down
cmd+f cmd+1 cmd+2 cmd+3 cmd+4 cmd+5 cmd+6 cmd+l cmd+right cmd+left
ctrl+alt+cmd+up ctrl+alt+cmd+down cmd+/ shift+cmd+e
up down alt+up alt+down shift+up shift+down cmd+a f1 esc
]]
for name in LIST:gmatch("%S+") do
	assert(keys.list[name] or keys.commands[name] or keys.everywhere[name], "nothing for " .. name)
end
assert(keys.editor["cmd+backspace"], "deletes a checklist item")

for context, bound in pairs(keys) do
	if type(bound) == "table" then
		for _, letter in ipairs({ "h", "j", "k", "l" }) do
			assert(not bound["ctrl+" .. letter], "ctrl+" .. letter .. " moves between panes, not in " .. context)
		end
	end
end

-- What is typed, and what only looks like it
local typed
local app = {
	last_delete = 0,
	keep = function() end,
	overlay = {
		kind = "prompt",
		insert = function(_, text)
			typed = text
		end,
	},
}
local function type_key(key, text)
	typed = nil
	keys.press(app, { key = key, text = text })
	return typed
end
assert(type_key("ü", "ü") == "ü")
assert(type_key("shift+a", "A") == "A")
assert(type_key("alt+l", "@") == "@", "a letter that needs alt")
assert(type_key("space") == " ")
assert(type_key("shift+space", " ") == " ")
assert(type_key("alt+shift+backspace") == nil)
assert(keys.editor["shift+backspace"] and keys.box["shift+backspace"])
assert(type_key("cmd+x", "x") == nil)
assert(type_key("ctrl+x", "\24") == nil)
assert(type_key("f5", "\27") == nil)

-- Every key with a modifier is one that things.rex takes back from the config, and the other way round.
do
	local shared, own = require("things.shortcuts").keys, {}
	for name, context in pairs(keys) do
		for key in pairs(type(context) == "table" and context or {}) do
			if key:find("+", 1, true) then
				own[key] = true
				assert(shared[key], key .. " of " .. name .. " is missing in shortcuts.lua")
			end
		end
	end
	for key in pairs(shared) do
		assert(own[key], key .. " in shortcuts.lua does nothing")
	end
end

print("keys ok")
