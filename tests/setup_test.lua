package.path = "lua/?.lua;lua/?/init.lua;" .. package.path

local FLAVOR = "nikbrunner.things.app"
local actions, plugins, calls, tab, columns, rows, warning
local function session(method)
	return function(args)
		calls[#calls + 1] = { method, args }
		if method == "view" then
			return { active_window_id = "w2", windows = { { window_id = "w1", layers = {} }, tab } }
		elseif method == tab.refuses then
			return nil, "refused"
		end
		return {}
	end
end
local methods = {}
for _, method in ipairs({ "view", "close_layer", "set_layer_state", "new_layer", "focus_block", "new_split" }) do
	methods[method] = session(method)
end
local function plugin(entry)
	plugins[#plugins + 1] = entry
end
rex = {
	plugin = plugin,
	session = methods,
	bindings = function()
		return {}
	end,
	bind = function() end,
	action = function(action)
		actions[action.name] = action
	end,
	log = function(_, message)
		warning = message
	end,
	layout = {
		block = function(block)
			return block
		end,
	},
	block = {
		call = function(_, method, args)
			assert(method == "size" and args.block_id)
			return columns and { columns = columns, rows = rows }
		end,
	},
}

local things = require("things")

local function eq(got, want, what)
	if got ~= want then
		error((what or "") .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2)
	end
end
local function setup(opts)
	actions, plugins, warning = {}, {}, nil
	things.setup(opts)
end
-- Runs the action and returns the last call it makes.
local function run(args, block)
	calls = {}
	actions.things.run({ session_id = "s", block_id = block or "a" }, args or {})
	return unpack(calls[#calls])
end
local function fails(want, fn, ...)
	local ok, err = pcall(fn, ...)
	eq(ok, false, want)
	eq(err, "things: " .. want)
end
local function tiled(...)
	local layer = { layer_id = "tiles", kind = "tiled", blocks = {} }
	for i, id in ipairs({ ... }) do
		layer.blocks[i] = { block_id = id, flavor = id == "things" and FLAVOR or "shell" }
	end
	return layer
end
local popup = { layer_id = "popup", kind = "floating", blocks = { { block_id = "things", flavor = FLAVOR } } }
local function near(got, want)
	assert(math.abs(got - want) < 1e-9, "got " .. got .. ", want " .. want)
end

-- What setup registers
setup()
eq(#plugins, 1)
eq(plugins[1].name, "nikbrunner.things")
eq(plugins[1].module, "things.block")
assert(actions.things and actions.things_key and actions.things_key_held)
setup({ keys = false })
assert(actions.things and not actions.things_key, "keys = false leaves the keys alone")

-- Popup: open, hide with the focus, bring back without it
tab = { window_id = "w2", focused_block_id = "a", layers = { tiled("a", "b") } }
setup({ popup = { width = 0.5 } })
local method, args = run()
eq(method, "new_layer")
near(args.bounds[1], 0.25)
near(args.bounds[2], 0.075)
near(args.bounds[3], 0.5)
near(args.bounds[4], 0.85)
eq(args.focus, true)
eq(args.layout.flavor, FLAVOR)
eq(args.layout.options.mode, "popup")
near(select(2, run({ width = 0.6 })).bounds[3], 0.6)

-- Popup in cells: "a" has the left half of a window with 200 columns and 50 rows
tab.layers[1].layout = {
	rect = { 0, 0, 1, 1 },
	split = {
		before = { rect = { 0, 0, 0.5, 1 }, block_id = "a" },
		after = { rect = { 0.5, 0, 0.5, 1 }, block_id = "b" },
	},
}
columns, rows = 94, 48
args = select(2, run({ width = 94, height = 23 }))
near(args.bounds[1], 0.25)
near(args.bounds[2], 0.25)
near(args.bounds[3], 0.5)
near(args.bounds[4], 0.5)
near(select(2, run({ width = 94 })).bounds[4], 0.85)
near(select(2, run({ width = 500 })).bounds[3], 1)
tab.tiled_zoomed_block_id = "a"
near(select(2, run({ width = 44 })).bounds[3], 0.5)
tab.tiled_zoomed_block_id = nil
columns, rows = nil, nil
near(select(2, run({ width = 94 })).bounds[3], 0.8)

tab.layers = { tiled("a", "b"), popup }
method, args = run()
eq(method .. args.layer_id .. args.state .. tostring(args.focus), "set_layer_statepopupnormaltrue")
tab.focused_block_id = "things"
method, args = run(nil, "things")
eq(method .. args.layer_id, "close_layerpopup")

-- Pane: beside the focused pane, or the first one when the popup has the focus
columns = 200
method, args = run({ placement = "pane" }, "things")
eq(method, "new_split")
eq(args.anchor_id, "a")
eq(args.side, "after")
near(args.ratio, 1 - 48 / 200)
eq(args.layout.options.mode, "pane")
tab.layers = { tiled("a", "b") }
eq(select(2, run({ placement = "pane" }, "b")).anchor_id, "b")
setup({ pane = { side = "left", width = 60 } })
args = select(2, run({ placement = "pane" }))
eq(args.side, "before")
near(args.ratio, 0.3)
args = select(2, run({ placement = "pane", side = "right", width = 0.25 }))
eq(args.side, "after")
near(args.ratio, 0.75)
columns = 100
near(select(2, run({ placement = "pane" })).ratio, 0.5)
columns = nil
near(select(2, run({ placement = "pane" })).ratio, 0.5)
tab.layers = { tiled("a", "things") }
method, args = run({ placement = "pane" })
eq(method .. args.block_id, "focus_blockthings")

-- What goes wrong
tab = { window_id = "w2", focused_block_id = "a", layers = { tiled("a") }, refuses = "new_layer" }
fails("refused", run)
fails('placement must be "popup" or "pane", not "tab"', run, { placement = "tab" })
fails('popup has no option "side"', run, { side = "left" })
fails(
	"popup.width must be a number of columns, or a fraction of the window up to 1, not 0",
	setup,
	{ popup = { width = 0 } }
)
fails(
	"popup.height must be a number of rows, or a fraction of the window up to 1, not 0",
	setup,
	{ popup = { height = 0 } }
)
fails('pane.side must be "left" or "right", not top', setup, { pane = { side = "top" } })
fails("pane.width must be a number of columns, or a fraction below 1, not 1", setup, { pane = { width = 1 } })
fails('pane has no option "height"', setup, { pane = { height = 1 } })
fails('setup has no option "popups"', setup, { popups = {} })
fails("pane must be a table, not 48", setup, { pane = 48 })
fails("keys must be a boolean, not no", setup, { keys = "no" })

-- A Rex without block plugins
rex.plugin = nil
setup()
assert(warning:find("update to Rex 1.1", 1, true))
assert(not actions.things_key, "its keys stay as they are")
fails("this Rex cannot run block plugins, update to Rex 1.1 or newer", run)

print("setup ok")
