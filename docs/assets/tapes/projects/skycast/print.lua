-- Prints the forecast, one line for each day.
local json = require("skycast.json")
local units = require("skycast.units")

local M = {}

local ICONS = { sun = "☀", cloud = "☁", rain = "☂", snow = "❄" }

local function row(day, options)
  local low = units.temperature(day.low, options.unit)
  local high = units.temperature(day.high, options.unit)
  return ("%s  %s  %5s %5s"):format(day.name, ICONS[day.sky] or " ", low, high)
end

function M.table(forecast, options)
  local lines = { forecast.city, "" }
  for _, day in ipairs(forecast.days) do
    lines[#lines + 1] = row(day, options)
  end
  return table.concat(lines, "\n")
end

function M.print(forecast, options)
  print(M.table(forecast, options))
end

-- The five days around noon, for a prompt or a status line.
function M.short(forecast, options)
  local parts = {}
  for i = 1, math.min(5, #forecast.days) do
    local day = forecast.days[i]
    parts[i] = ICONS[day.sky] .. units.temperature(day.high, options.unit)
  end
  return table.concat(parts, " ")
end

return M
