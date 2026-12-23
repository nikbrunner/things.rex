local M = {}

local COMMAND = { "/Applications/Things3.app/Contents/MacOS/thingscli", "mcp" }
local TIMEOUT = 5

function M.start(on_output)
	return rex.exec.start(COMMAND, { stdin = true, stdout = on_output })
end

local LISTS = { tags = true, ["checklist-items"] = true }

-- An empty Lua table encodes as an object, and Things expects a list here.
local function mark_empty_lists(value)
	for key, child in pairs(value) do
		if type(child) == "table" then
			if LISTS[key] and next(child) == nil then
				value[key] = rex.json.array()
			else
				mark_empty_lists(child)
			end
		end
	end
	return value
end

local function decode(text)
	local ok, value = pcall(rex.json.decode, text)
	return ok and type(value) == "table" and value or nil
end

-- Runs fn(call) and returns its two values, then whether Things is missing or gave no answer.
-- After one timeout every other call fails at once. `call` returns a table, or nil, the error,
-- and true for the one request that got no answer and may still have been carried out.
function M.session(fn)
	local buffer, id, dead = "", 0, nil
	local process, start_error = M.start(function(data)
		buffer = buffer .. data
	end)
	if not process then
		return nil, "Things for Mac is missing: " .. tostring(start_error), true
	end

	local function send(message)
		message.jsonrpc = "2.0"
		process:write(rex.json.encode(message) .. "\n")
	end

	local function answer()
		local give_up, exited = rex.time.monotonic() + TIMEOUT, false
		while true do
			local line_end = buffer:find("\n", 1, true)
			if line_end then
				local message = decode(buffer:sub(1, line_end - 1))
				buffer = buffer:sub(line_end + 1)
				if message and message.id == id and (message.result or message.error) then
					return message
				end
			elseif exited then
				return nil, "Things closed the connection"
			elseif rex.time.monotonic() > give_up then
				return nil, "Things did not answer"
			else
				-- One more round after the exit, for output that is still on its way.
				exited = not process:running()
				rex.sleep(exited and 0.02 or 0.002)
			end
		end
	end

	local function request(method, params)
		if dead then
			return nil, dead
		end
		id = id + 1
		send({ id = id, method = method, params = params })
		local message, err = answer()
		if not message then
			dead = err
			return nil, err, true
		end
		if message.error then
			return nil, message.error.message or "Things reported an error"
		end
		return message.result
	end

	local function call(tool, args)
		local result, err, unanswered = request("tools/call", { name = tool, arguments = mark_empty_lists(args) })
		if not result then
			return nil, err, unanswered
		end
		local text = result.content and result.content[1] and result.content[1].text or ""
		if result.isError then
			return nil, text
		end
		local value = decode(text)
		if not value then
			return nil, "Things sent an answer that is not JSON"
		end
		return value
	end

	local ready, handshake_error = request("initialize", {
		protocolVersion = "2025-06-18",
		capabilities = {},
		clientInfo = { name = "rex", version = "1" },
	})
	if not ready then
		process:close_stdin()
		return nil, handshake_error, dead ~= nil
	end
	send({ method = "notifications/initialized" })
	local value, err = fn(call)
	process:close_stdin()
	return value, err, dead ~= nil
end

return M
