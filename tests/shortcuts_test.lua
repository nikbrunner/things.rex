package.path = "lua/?.lua;" .. package.path

local FLAVOR = "nikbrunner.things.app"

-- A Rex that keeps bindings the way the real one does, and a client that presses keys in it.
local bindings, actions, log, focused, ctx
local function note(...)
	log[#log + 1] = table.concat({ ... }, " ")
end

local function bind(key, target, args)
	local mode, plain = key:match("^(%w+)/(.+)$")
	for _, binding in ipairs(bindings) do
		local same = binding.key == (plain or key) and binding.mode == mode and binding.action == target
		if same and args and binding.args and binding.args.key == args.key and args.key then
			return
		end
	end
	bindings[#bindings + 1] = {
		key = plain or key,
		mode = mode,
		action = type(target) == "string" and target or nil,
		fn = type(target) == "function" and target or nil,
		args = args,
	}
end

rex = {
	bindings = function()
		return { unpack(bindings) }
	end,
	unbind = function(gone)
		for i, binding in ipairs(bindings) do
			if binding == gone then
				table.remove(bindings, i)
				return 1
			end
		end
		error("no such binding")
	end,
	action = function(action)
		actions[action.name] = action
	end,
	invoke = function(name, args)
		note("invoke", name, args and args.n or "")
		if name == "fails" then
			return nil, "it failed"
		end
		return { from = name }
	end,
	client = {
		queue = function(name, args)
			note("queue", name, args and (args.index or args.key) or "")
		end,
	},
	call = function(method, args)
		if method == "session.list_blocks" then
			return { blocks = { { block_id = "shell", flavor = "shell" }, { block_id = "things", flavor = FLAVOR } } }
		elseif method == "client.action" then
			note("block action", args.action, args.block_id, args.origin)
		elseif method == "block.event" then
			local key = args.event.payload
			note("to block", key.mods, key.key, key.unshifted_codepoint)
		end
		return {}
	end,
}

-- The newest binding of a key decides. A function hands over to the older functions until one
-- returns true, and after them the block gets the key. The result is what the client does.
local function press(key)
	log = {}
	ctx = { session_id = "s", block_id = focused }
	local newest
	for _, binding in ipairs(bindings) do
		if not binding.mode and (binding.key == key or binding.key:find(key .. ">", 1, true) == 1) then
			newest = binding
		end
	end
	if newest.key ~= key then
		note("sequence")
	elseif newest.action and actions[newest.action] then
		local ok, err = pcall(actions[newest.action].run, ctx, newest.args)
		if not ok then
			note("error", err)
		end
	elseif newest.action then
		note("bound", newest.action)
	else
		for i = #bindings, 1, -1 do
			local binding = bindings[i]
			if
				binding.key == key
				and binding.fn
				and not binding.mode
				and binding.fn(ctx, { keybinding = key }) == true
			then
				return table.concat(log, ", ")
			end
		end
		note("passed on")
	end
	return table.concat(log, ", ")
end

local function setup(before, after)
	bindings, actions, rex.bind = {}, {}, bind
	package.loaded["things.shortcuts"] = nil
	local shortcuts = require("things.shortcuts")
	before()
	shortcuts.bind({ [FLAVOR] = true }, "things")
	if after then
		after(shortcuts)
	end
end

local function eq(got, want, what)
	if got ~= want then
		error((what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2)
	end
end
local function outside(key, want)
	focused = "shell"
	eq(press(key), want, key .. " outside")
end
local function inside(key, want)
	focused = "things"
	eq(press(key), want, key .. " in the block")
end

-- Nothing bound: Rex's defaults
setup(function() end)
outside("cmd+t", "queue client.tab.new ")
inside("cmd+t", "to block super key_t 116")
outside("cmd+4", "queue client.tab.goto 4")
inside("cmd+4", "to block super digit_4 52")
outside("cmd+[Digit4]", "queue client.tab.goto 4")
inside("cmd+[Digit4]", "to block super digit_4 52")
outside("cmd+left", "queue pane.send_key ctrl+a")
inside("shift+cmd+d", "to block shift+super key_d 100")
inside("alt+cmd+up", "to block alt+super arrow_up 0")
inside("alt+left", "to block alt arrow_left 0")
inside("cmd+/", "to block super slash 47")
inside("cmd+enter", "to block super enter 0")
inside("cmd+backspace", "to block super backspace 0")
outside("cmd+c", "queue pane.copy ")
inside("cmd+c", "to block super key_c 99")
outside("shift+cmd+c", "queue pane.copy_mode.enter ")
inside("shift+cmd+c", "to block shift+super key_c 99")
eq(#bindings, 35, "29 keys, and the 6 digits by their place")
for _, binding in ipairs(bindings) do
	local repeats = binding.key:find("up$") or binding.key:find("down$") or binding.key:find("left$")
	repeats = repeats or binding.key:find("right$") or binding.key:find("backspace$")
	eq(actions[binding.action].repeats, repeats ~= nil, binding.key .. " repeats")
end

-- The user's actions, of the app, of the config and of a block
local ran
setup(function()
	rex.bind("cmd+t", "pane.zoom")
	rex.bind("cmd+k", "com.superlogical.terminal.clear")
	rex.bind("cmd+n", "older")
	rex.bind("cmd+n", "mine", { n = 7 })
	rex.bind("cmd+r", "fails")
	rex.bind("cmd+f", function()
		ran = true
		return true
	end)
	rex.bind("cmd+f", "mine")
	rex.bind("resize/cmd+d", "pane.resize")
end)
outside("cmd+t", "queue pane.zoom ")
outside("cmd+k", "block action com.superlogical.terminal.clear shell key")
outside("cmd+n", "invoke mine 7")
outside("cmd+r", "invoke fails , error it failed")
outside("cmd+f", "invoke mine ")
outside("cmd+d", "queue pane.split.right ")
for _, key in ipairs({ "cmd+t", "cmd+k", "cmd+n", "cmd+r", "cmd+f", "cmd+d" }) do
	inside(key, ("to block super key_%s %d"):format(key:sub(-1), key:byte(-1)))
end
eq(ran, nil, "a function under an action never ran and still does not")

-- The user's functions
local handled = true
setup(function()
	rex.bind("cmd+t", function(given, event)
		assert(given == ctx and event.keybinding == "cmd+t")
		note("older")
		return handled
	end)
	rex.bind("cmd+t", "pane.zoom")
	rex.bind("cmd+t", function()
		note("newer")
		return 1
	end)
end)
outside("cmd+t", "newer, older")
handled = false
outside("cmd+t", "newer, older, passed on")
inside("cmd+t", "passed on")

-- Bindings made afterwards
setup(function()
	rex.bind("cmd+t", function()
		note("before")
		return true
	end)
end, function()
	rex.bind("cmd+t", function()
		note("after")
		return false
	end)
	rex.bind("cmd+n", "pane.zoom")
end)
outside("cmd+t", "after, before")
inside("cmd+t", "after, passed on")
inside("cmd+n", "bound pane.zoom")

-- A sequence keeps its first key, unless a newer binding has switched it off already
setup(function()
	rex.bind("cmd+k>s", "session.switch")
	rex.bind("cmd+t>s", "session.switch")
	rex.bind("cmd+t", "pane.zoom")
end)
outside("cmd+k", "sequence")
inside("cmd+k", "sequence")
outside("cmd+t", "queue pane.zoom ")

-- Bound by its place on the keyboard
setup(function()
	rex.bind("cmd+[Digit1]", "mine", { n = 1 })
	rex.bind("alt+cmd+[ArrowUp]", function()
		note("place")
		return true
	end)
	rex.bind("cmd+[KeyK]>s", "session.switch")
end)
for _, key in ipairs({ "cmd+1", "cmd+[Digit1]" }) do
	outside(key, "invoke mine 1")
	inside(key, "to block super digit_1 49")
end
for _, key in ipairs({ "alt+cmd+up", "alt+cmd+[ArrowUp]" }) do
	outside(key, "place")
	inside(key, "passed on")
end
outside("cmd+[KeyK]", "sequence")

-- Twice
setup(function()
	rex.bind("cmd+t", "pane.zoom")
end, function(shortcuts)
	shortcuts.bind({ [FLAVOR] = true }, "things")
end)
eq(#bindings, 36)
outside("cmd+t", "queue pane.zoom ")
outside("cmd+n", "queue session.new ")
inside("cmd+n", "to block super key_n 110")

-- A key that opens things.rex, bound before setup or after it
local function launch()
	rex.bind("cmd+t", "things", { n = 1 })
	rex.bind("cmd+e", "things", { n = 2 })
	rex.bind("cmd+[Digit1]", "things", { n = 3 })
	rex.bind("alt+cmd+t", "things", { n = 4 })
	rex.bind("resize/cmd+d", "things")
end
for _, order in ipairs({ { launch }, { function() end, launch } }) do
	setup(order[1], order[2])
	outside("cmd+t", "invoke things 1")
	inside("cmd+t", "to block super key_t 116")
	outside("cmd+e", "invoke things 2")
	inside("cmd+e", "to block super key_e 101")
	outside("cmd+[Digit1]", "invoke things 3")
	inside("cmd+[Digit1]", "to block super digit_1 49")
	inside("alt+cmd+t", "bound things")
	outside("cmd+d", "queue pane.split.right ")
end

-- Keys of the block that Rex leaves free, bound by the user
setup(function()
	rex.bind("cmd+e", "pane.view_activity")
	rex.bind("alt+cmd+c", "pick_livery")
	rex.bind("ctrl+[", "mine")
	rex.bind("ctrl+shift+.", "mine")
	rex.bind("ctrl+h", "mine")
	rex.bind("cmd+s>a", "mine")
end)
outside("alt+cmd+c", "invoke pick_livery ")
inside("alt+cmd+c", "to block alt+super key_c 99")
outside("cmd+e", "queue pane.view_activity ")
inside("cmd+e", "to block super key_e 101")
inside("ctrl+[", "to block ctrl bracket_left 91")
inside("ctrl+shift+.", "to block ctrl+shift period 46")
inside("ctrl+h", "bound mine")
inside("cmd+s", "sequence")

print("shortcuts ok")
