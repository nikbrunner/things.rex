-- The demo: every list loads, changes last until the next one opens, and the real Things stays out.
package.path = "lua/?.lua;" .. package.path

package.preload["things.mcp"] = function()
	error("the demo reached for the real Things")
end
local Store = require("things.store")
local demo = require("things.demo")
local lists = require("things.lists")

local function open()
	return Store.new({ session = demo.new() })
end
local function titles(store, view)
	local snapshot = assert(store:load(view))
	local result = {}
	for _, item in ipairs(snapshot.items) do
		result[item.attributes.title or ""] = item
	end
	return result
end

local store = open()
for _, view in ipairs(lists.views) do
	titles(store, view.id)
end
local garden = { type = "project", id = "garden" }
assert(titles(store, garden)["Repot the basil"])

local soil = assert(titles(store, garden)["Buy fresh soil"])
assert(store:trash({ soil }))
assert(not titles(store, garden)["Buy fresh soil"])
assert(titles(store, "trash")["Buy fresh soil"])

local skycast = { type = "project", id = "skycast" }
assert(store:delete_heading(assert(titles(store, skycast)["Later"])))
assert(not titles(store, skycast)["Later"])
assert(titles(store, skycast)["Publish to Homebrew"], "its to-dos stay")

assert(titles(open(), skycast)["Later"], "the next one starts over")

print("demo ok")
