package.path = "lua/?.lua;" .. package.path

-- Encoding keeps the tables and hands out one-line tokens, enough to follow the protocol.
local values, clock = {}, 0
local on_sleep
rex = {
	json = {
		encode = function(value)
			values[#values + 1] = value
			return "#" .. #values
		end,
		decode = function(text)
			return values[tonumber(text:match("^#(%d+)$"))] or error("not JSON")
		end,
		array = function()
			return { is_array = true }
		end,
	},
	time = {
		monotonic = function()
			return clock
		end,
	},
	sleep = function(seconds)
		clock = clock + seconds
		if on_sleep then
			on_sleep()
		end
	end,
}

local mcp = require("things.mcp")
local encode, decode = rex.json.encode, rex.json.decode

-- Starts a fake process: reply(request) returns the lines to print, or nothing.
local function serve(reply)
	local process = { requests = {}, open = true, alive = true }
	mcp.start = function(on_output)
		process.output = on_output
		return process
	end
	function process.write(_, line)
		assert(line:sub(-1) == "\n")
		local request = decode(line:sub(1, -2))
		process.requests[#process.requests + 1] = request
		if request.method == "initialize" then
			process.output(encode({ id = request.id, result = {} }) .. "\n")
		elseif request.id then
			process.output(reply(request, process) or "")
		end
	end
	function process.close_stdin()
		process.open = false
	end
	function process.running()
		return process.alive
	end
	return process
end

local function answer(id, value)
	return encode({ id = id, result = { content = { { text = encode(value) } } } }) .. "\n"
end

local process = serve(function(request)
	return answer(request.id, { items = { request.params.name } })
end)
local result = mcp.session(function(call)
	return { call("One", {}).items[1], call("Two", {}).items[1] }
end)
assert(result[1] == "One" and result[2] == "Two")
assert(process.requests[2].method == "notifications/initialized" and process.requests[2].id == nil)
assert(not process.open, "stdin is closed at the end")

-- An answer in pieces, after a notification, an answer to an older request and a broken line.
serve(function(request, running)
	local text = encode({ method = "notifications/progress" })
		.. "\n"
		.. answer(request.id - 1, { items = "stale" })
		.. "broken\n"
		.. answer(request.id, { items = "right" })
	on_sleep = function()
		running.output(text:sub(1, 3))
		text = text:sub(4)
	end
end)
assert(mcp.session(function(call)
	return call("Slow", {}).items
end) == "right")
on_sleep = nil

-- Errors of the tool and of the protocol leave the session usable.
serve(function(request)
	if request.params.name == "Tool" then
		return encode({ id = request.id, result = { isError = true, content = { { text = "no such tag" } } } }) .. "\n"
	elseif request.params.name == "Protocol" then
		return encode({ id = request.id, error = { code = -1, message = "bad request" } }) .. "\n"
	end
	return answer(request.id, { items = "fine" })
end)
local _, _, reachable = mcp.session(function(call)
	local value, err = call("Tool", {})
	assert(value == nil and err == "no such tag")
	value, err = call("Protocol", {})
	assert(value == nil and err == "bad request")
	assert(call("Other", {}).items == "fine")
end)
assert(reachable == false)

-- A Things that hangs costs one timeout, however many calls follow.
process = serve(function() end)
clock = 0
local value, err, down = mcp.session(function(call)
	local _, _, unanswered = call("One", {})
	assert(unanswered)
	_, _, unanswered = call("Two", {})
	assert(not unanswered, "the second request is never sent")
	return call("Three", {})
end)
assert(value == nil and err == "Things did not answer" and down)
assert(clock > 4 and clock < 6)
assert(not process.open)

-- The last output of a process that ends still counts.
serve(function(request, running)
	if request.params.name == "Two" then
		return
	end
	running.alive = false
	on_sleep = function()
		on_sleep = nil
		running.output(answer(request.id, { items = "last words" }))
	end
end)
mcp.session(function(call)
	assert(call("One", {}).items == "last words")
	local gone, reason = call("Two", {})
	assert(gone == nil and reason == "Things closed the connection")
end)

mcp.start = function()
	return nil, "no such file or directory"
end
value, err, down = mcp.session(function()
	error("runs without a process")
end)
assert(down and value == nil and err == "Things for Mac is missing: no such file or directory")

process = serve(function(request)
	return answer(request.id, { items = {} })
end)
mcp.session(function(call)
	return call("Write", { items = { { attributes = { tags = {}, ["checklist-items"] = {} } }, { attributes = {} } } })
end)
local items = process.requests[3].params.arguments.items
assert(items[1].attributes.tags.is_array and items[1].attributes["checklist-items"].is_array)
assert(not items[2].attributes.is_array)

print("mcp: ok")
