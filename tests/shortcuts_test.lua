package.path = "lua/?.lua;lua/?/init.lua;" .. package.path

local bindings, blocks = {}, {}
local function bind(key, target, args)
	local mode, plain = key:match("^(%w+)/(.+)$")
	bindings[#bindings + 1] = {
		key = plain or key,
		mode = mode,
		action = type(target) == "string" and target or nil,
		fn = type(target) == "function" and target or nil,
		args = args,
	}
end

rex = {
	bind = bind,
	bindings = function()
		return bindings
	end,
	plugin = function(plugin)
		assert(plugin.name == "nikbrunner.things")
	end,
	action = function(action)
		assert(action.name == "things", "unexpected global action: " .. action.name)
	end,
}

-- setup leaves the user's bindings alone.
local function mine() end
rex.bind("cmd+t", "things", { type = "pane" })
rex.bind("cmd+n", mine)
rex.bind("cmd+n", "pane.zoom")
rex.bind("cmd+[Digit1]", "session.new")
rex.bind("alt+cmd+[ArrowUp]", mine)
rex.bind("shift+cmd+[KeyD]", "session.new")
rex.bind("ctrl+[BracketLeft]", mine)
rex.bind("cmd+k>s", "session.switch")
rex.bind("cmd+[KeyS]>a", mine)
rex.bind("ctrl+>>s", mine)
rex.bind("cmd+e>a", mine)
rex.bind("cmd+e", "session.new")
rex.bind("resize/cmd+d>a", mine)
local before = #bindings
require("things").setup()
local count = #bindings
require("things.shortcuts").bind()
assert(#bindings == count, "no duplicate shortcuts")
assert(rex.bind == bind)
assert(bindings[1].action == "things" and bindings[1].args.type == "pane")
assert(bindings[2].fn == mine and bindings[3].action == "pane.zoom")

local scoped = {}
for i = before + 1, count do
	local binding = bindings[i]
	assert(not scoped[binding.key], binding.key)
	scoped[binding.key] = binding
end
for _, key in ipairs({ "cmd+t", "cmd+e", "cmd+n", "cmd+c", "cmd+d", "cmd+down", "cmd+backspace", "shift+tab" }) do
	assert(scoped[key].args.key == key, key)
end
for _, key in ipairs({ "cmd+k", "cmd+s", "cmd+[KeyS]", "ctrl+>", "ctrl+shift+.", "ctrl+h", "?", "a" }) do
	assert(not scoped[key], key)
end
for i = 1, 6 do
	local key = "cmd+" .. i
	assert(scoped[key].args.key == key and scoped["cmd+[Digit" .. i .. "]"].args.key == key)
end
assert(scoped["alt+cmd+[ArrowUp]"].args.key == "alt+cmd+up")
assert(scoped["shift+cmd+[KeyD]"].args.key == "shift+cmd+d")
assert(scoped["ctrl+[BracketLeft]"].args.key == "ctrl+[")
assert(scoped["ctrl+{"].args.key == "ctrl+shift+[")

-- The config has no drawing API. Only the block loads the UI.
rex.tui = { style = function() end }
rex.text = { width = string.len }
rex.time = {
	monotonic = function()
		return 1
	end,
}
rex.block_type = function(block)
	blocks[block.name] = block
end
require("things.block")

for _, flavor in ipairs({ "nikbrunner.things.app", "nikbrunner.things.demo" }) do
	local block = assert(blocks[flavor])
	local function method(binding)
		local name = assert(binding.action:match("^nikbrunner%.things%.(%w+)$"), binding.action)
		return assert(block.methods[name], name)
	end
	for _, binding in pairs(scoped) do
		local action = method(binding)
		assert(action.title and action.palette == false and not action.keys, binding.key)
	end
	assert(not method(scoped["cmd+n"]).repeats)
	assert(method(scoped["cmd+down"]).repeats and method(scoped["cmd+backspace"]).repeats)

	local calls = {}
	local function note(_, what)
		calls[#calls + 1] = what or "new"
	end
	local app = {
		state = { focus = "list" },
		settle = function() end,
		keep = function() end,
		new_todo = note,
		finish = note,
		reorder = note,
		go = note,
	}
	local self = { cache = { app = app }, redraw = function() end }
	assert(block.key(self, { key = "f5" }) == false)
	assert(block.key(self, { key = "cmd+n" }) == true)
	assert(block.key(self, { key = "cmd+n", held = true }))
	assert(block.key(self, { key = "cmd+k" }))
	assert(block.key(self, { key = "cmd+k", held = true }))
	assert(block.key(self, { key = "cmd+down", held = true }))
	app.overlay = { kind = "find" }
	assert(block.key(self, { key = "cmd+n" }), "Quick Find consumes the inactive shortcut")
	assert(block.key(self, { key = "cmd+x" }) == false)
	app.overlay = nil
	assert(table.concat(calls, " ") == "new complete down")

	-- The bound method can also receive a shortcut directly, including a physical key.
	for _, key in ipairs({ "cmd+n", "cmd+[Digit1]", "alt+cmd+[ArrowUp]" }) do
		method(scoped[key]).run(self, scoped[key].args)
	end
	assert(table.concat(calls, " ") == "new complete down new inbox top")
end

print("shortcuts ok")
