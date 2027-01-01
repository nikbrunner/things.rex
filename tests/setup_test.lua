package.path = "lua/?.lua;lua/?/init.lua;" .. package.path

local FLAVOR = "nikbrunner.things.app"
local actions, plugins, bindings, calls, tab, columns, rows, warning, label
local function session(method)
	return function(args)
		calls[#calls + 1] = { method, args }
		if method == "view" then
			return {
				session_id = "s",
				label = label,
				active_window_id = "w2",
				windows = { { window_id = "w1", layers = {} }, tab },
			}
		elseif method == tab.refuses then
			return nil, "refused"
		end
		return { layer_id = "popup" }
	end
end
local methods = {}
for _, method in ipairs({
	"view",
	"close_layer",
	"set_layer_state",
	"resize_layer",
	"new_layer",
	"focus_block",
	"new_split",
}) do
	methods[method] = session(method)
end
local function plugin(entry)
	plugins[#plugins + 1] = entry
end
rex = {
	plugin = plugin,
	session = methods,
	call = function(method, args)
		calls[#calls + 1] = { method, args }
		return {}
	end,
	bindings = function()
		return {}
	end,
	bind = function(key, action)
		bindings[key] = action
	end,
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
	actions, plugins, bindings, warning = {}, {}, {}, nil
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
assert(actions.things and bindings["cmd+n"])
setup({ keys = false })
assert(actions.things and not next(bindings), "keys = false leaves the keys alone")

-- Popup: open, hide with the focus, bring back without it
tab = { window_id = "w2", focused_block_id = "a", layers = { tiled("a", "b") } }
setup({ popup = { size = { width = 0.5 } } })
local method, args = run()
eq(method, "new_layer")
near(args.bounds[1], 0.25)
near(args.bounds[2], 0.075)
near(args.bounds[3], 0.5)
near(args.bounds[4], 0.85)
eq(args.focus, true)
eq(args.layout.flavor, FLAVOR)
eq(args.layout.options.mode, "popup")
near(select(2, run({ size = { width = 0.6 } })).bounds[3], 0.6)

-- Popup in cells: "a" has the left half of a window with 200 columns and 50 rows
tab.layers[1].layout = {
	rect = { 0, 0, 1, 1 },
	split = {
		before = { rect = { 0, 0, 0.5, 1 }, block_id = "a" },
		after = { rect = { 0.5, 0, 0.5, 1 }, block_id = "b" },
	},
}
columns, rows = 94, 48
args = select(2, run({ size = { width = 94, height = 23 } }))
near(args.bounds[1], 0.25)
near(args.bounds[2], 0.25)
near(args.bounds[3], 0.5)
near(args.bounds[4], 0.5)
near(select(2, run({ size = { width = 94 } })).bounds[4], 0.85)
near(select(2, run({ size = { width = 500 } })).bounds[3], 1)
tab.tiled_zoomed_block_id = "a"
near(select(2, run({ size = { width = 44 } })).bounds[3], 0.5)
tab.tiled_zoomed_block_id = nil

-- Where the popup goes: x and y of one that takes half the width and half the height
local function at(placement, margin, x, y)
	local size = { width = 94, height = 23 }
	local bounds = select(2, run({ type = "popup", placement = placement, margin = margin, size = size })).bounds
	near(bounds[1], x)
	near(bounds[2], y)
end
at("center", { x = 20, y = 5 }, 0.25, 0.25)
at("top_left", { x = 20, y = 5 }, 0.1, 0.1)
at("bottom_right", { x = 20, y = 5 }, 0.4, 0.4)
at("bottom_right", nil, 0.49, 0.48)
at("bottom_right", { x = 0, y = 0 }, 0.5, 0.5)
at("bottom_right", { x = 0.2, y = 1 }, 0.3, 0.48)
at("right", { x = 20, y = 5 }, 0.4, 0.25)
at("top", { x = 20, y = 5 }, 0.25, 0.1)
at("top_right", { x = 500, y = 500 }, 0, 0.5)
columns, rows = nil, nil
near(select(2, run({ size = { width = 94 } })).bounds[3], 0.8)
at("top_left", { x = 20, y = 0.1 }, 0, 0.1)

tab.layers = { tiled("a", "b"), popup }
method, args = run()
eq(method .. args.layer_id .. args.state .. tostring(args.focus), "set_layer_statepopupnormaltrue")
tab.focused_block_id = "things"
method, args = run(nil, "things")
eq(method .. args.layer_id, "close_layerpopup")

-- The demo opens beside the real popup and never takes it for its own
method, args = run({ demo = true })
eq(method .. args.layout.flavor, "new_layernikbrunner.things.demo")
popup.blocks[1].flavor = "nikbrunner.things.demo"
eq(run({ demo = true }, "things"), "close_layer")
eq(select(2, run()).layout.flavor, FLAVOR)
popup.blocks[1].flavor = FLAVOR

-- A key with other options changes the open popup, with and without the focus
local function press(size)
	run({ size = { width = size } }, "things")
	local made = {}
	for _, entry in ipairs(calls) do
		made[#made + 1] = entry[1] ~= "view" and entry[1] or nil
	end
	return table.concat(made, " "), calls[#calls - 1][2].bounds
end
tab.layers = { tiled("a", "b") }
eq(press(0.3), "new_layer")
tab.layers = { tiled("a", "b"), popup }
local made, bounds = press(0.7)
eq(made, "resize_layer set_layer_state")
near(bounds[3], 0.7)
eq(press(0.7), "close_layer", "the same key again")
tab.layers = { tiled("a", "b") }
eq(press(0.3), "new_layer")
tab.layers, tab.focused_block_id = { tiled("a", "b"), popup }, "a"
eq(press(0.7), "resize_layer set_layer_state")
eq(press(0.7), "set_layer_state")
setup()
eq(press(0.3), "resize_layer set_layer_state", "one popup, whatever its size")
setup({ single = false })
eq(press(0.7), "new_layer", "a popup of its own for each size")
eq(press(0.7), "set_layer_state")
tab.focused_block_id = "things"
eq(press(0.7), "close_layer")
setup()

-- Pane: beside the focused pane, or the first one when the popup has the focus
columns = 194
method, args = run({ type = "pane" }, "things")
eq(method, "new_split")
eq(args.anchor_id, "a")
eq(args.side, "after")
near(args.ratio, 1 - 54 / 200)
eq(args.layout.options.mode, "pane")
tab.layers = { tiled("a", "b") }
eq(select(2, run({ type = "pane" }, "b")).anchor_id, "b")
setup({ pane = { placement = "left", size = { width = 54 } } })
args = select(2, run({ type = "pane" }))
eq(args.side, "before")
near(args.ratio, 0.3)
args = select(2, run({ type = "pane", placement = "right", size = { width = 0.25 } }))
eq(args.side, "after")
near(args.ratio, 0.75)
columns = 100
near(select(2, run({ type = "pane" })).ratio, 0.5)
columns = nil
near(select(2, run({ type = "pane" })).ratio, 0.5)
tab.layers = { tiled("a", "things") }
method, args = run({ type = "pane" })
eq(method .. args.block_id, "focus_blockthings")

-- A popup closes the pane of its tab, unless that is the last one or single allows both
tab.focused_block_id = "a"
setup({ single = "all" })
method, args = run()
eq(method .. args.session_id .. args.block_id, "block.closesthings")
eq(calls[#calls - 1][1], "new_layer", "the popup comes first")
tab.layers = { tiled("things") }
eq(run(), "new_layer")
tab.layers = { tiled("a", "b"), popup }
eq(run({ type = "pane" }), "close_layer", "the popup makes room")
eq(calls[#calls - 1][1], "new_split")
for _, options in ipairs({ {}, { single = "popup" }, { single = false } }) do
	setup(options)
	tab.layers = { tiled("a", "things") }
	eq(run(), "new_layer")
	tab.layers = { tiled("a", "b"), popup }
	eq(run({ type = "pane" }), "new_split")
end

-- The project a block opens with
tab = { window_id = "w2", focused_block_id = "a", layers = { tiled("a") } }
local function project(detection)
	setup({ list_detection = detection })
	local options = select(2, run()).layout.options
	eq(options.session, "s")
	return options.project
end
eq(project(nil), nil, "a session without a name")
label = "shop"
eq(project(nil), label)
eq(project(true), label)
eq(project(false), nil)
eq(project({ shop = "Web shop" }), "Web shop")
eq(project({ dots = "Dotfiles" }), label)
eq(project({ shop = false }), nil)
eq(
	project(function(ctx)
		return { shop = "from " .. ctx.block_id }
	end),
	"from a"
)
eq(project(function() end), label)
eq(select(2, run({ type = "pane" })).layout.options.project, label)

-- What goes wrong
setup({
	list_detection = function()
		return "shop"
	end,
})
fails("list_detection must return a table, not shop", run)
fails("list_detection must be a boolean, a table or a function, not shop", setup, { list_detection = "shop" })
setup()
tab = { window_id = "w2", focused_block_id = "a", layers = { tiled("a") }, refuses = "new_layer" }
fails("refused", run)
fails('type must be "popup" or "pane", not "tab"', run, { type = "tab" })
fails('placement says where Things opens, use type = "pane"', run, { placement = "pane" })
fails('popup has no option "side", use placement', run, { side = "left" })
local where = 'popup.placement must be "center", a side such as "right" or a corner such as "bottom_right", not '
fails(where .. "right_bottom", run, { placement = "right_bottom" })
local cells = "popup.margin.x must be 0 or more cells, or a fraction of the window below 1, not -1"
fails(cells, run, { margin = { x = -1 } })
fails('pane has no option "margin"', run, { type = "pane", margin = { x = 1 } })
fails('popup has no option "width", use size.width', setup, { popup = { width = 100 } })
fails('popup.size has no option "side"', setup, { popup = { size = { side = 1 } } })
fails("popup.size must be a table, not 100", setup, { popup = { size = 100 } })
local columns_rule = "popup.size.width must be a number of columns, or a fraction of the window up to 1, not 0"
fails(columns_rule, setup, { popup = { size = { width = 0 } } })
local rows_rule = "popup.size.height must be a number of rows, or a fraction of the window up to 1, not 0"
fails(rows_rule, setup, { popup = { size = { height = 0 } } })
fails('pane.placement must be "left" or "right", not top', setup, { pane = { placement = "top" } })
local pane_rule = "pane.size.width must be a number of columns, or a fraction below 1, not 1"
fails(pane_rule, setup, { pane = { size = { width = 1 } } })
fails('pane.size has no option "height"', setup, { pane = { size = { height = 1 } } })
fails('setup has no option "popups"', setup, { popups = {} })
fails("pane must be a table, not 48", setup, { pane = 48 })
fails("keys must be a boolean, not no", setup, { keys = "no" })
fails('single must be "all", "popup" or false, not true', setup, { single = true })

-- A Rex without block plugins
rex.plugin = nil
setup()
assert(warning:find("update Rex server to 1.1.0-preview.5", 1, true))
assert(not next(bindings), "its keys stay as they are")
fails("update Rex server to 1.1.0-preview.5 or newer", run)

print("setup ok")
