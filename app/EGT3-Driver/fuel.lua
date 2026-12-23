-- Fuel: litres per lap from the laps you really drove, and what it takes to finish. No game calls.

local M = {}
local Fuel = {}
Fuel.__index = Fuel

function M.new() return setmetatable({ laps = {} }, Fuel) end

--- A finished lap. Laps through the pits and laps where fuel went up say nothing about consumption.
function Fuel:lap(used, ms, clean)
  if not clean or used <= 0.01 or ms <= 0 then return end
  table.insert(self.laps, 1, { used = used, ms = ms })
  self.laps[6] = nil
end

--- Litres per lap: average of the last five laps, or the game's own estimate until there is one.
function Fuel:perLap(estimate)
  if #self.laps == 0 then return estimate and estimate > 0 and estimate or nil end
  local sum = 0
  for _, l in ipairs(self.laps) do sum = sum + l.used end
  return sum / #self.laps
end

function Fuel:pace(fallback)
  if #self.laps == 0 then return fallback and fallback > 0 and fallback or nil end
  local sum = 0
  for _, l in ipairs(self.laps) do sum = sum + l.ms end
  return sum / #self.laps
end

--- Laps still to drive, counting the rest of this one. p: how far round the lap the car is.
---   lap race:   { laps = total, done = laps completed }
---   timed race: { left = ms on the clock, pace = ms per lap, extra = one more lap after time }
function M.lapsLeft(race, p)
  if race.laps and race.laps > 0 then return math.max(0, race.laps - race.done - p) end
  if not race.left or not race.pace then return nil end
  local rest = (1 - p) * race.pace                   -- to the line
  local whole = race.left > rest and math.ceil((race.left - rest) / race.pace) or 0
  return (1 - p) + whole + (race.extra and 1 or 0)
end

--- fuel in the tank, litres per lap, laps left, reserve in laps.
function M.plan(fuel, perLap, left, reserve)
  if not perLap then return { fuel = fuel } end
  local out = { fuel = fuel, perLap = perLap, range = fuel / perLap, left = left }
  if left then
    out.need = (left + reserve) * perLap
    out.add = math.max(0, out.need - fuel)
    out.spare = fuel - left * perLap
    out.save = out.spare < 0 and left > 0.5 and fuel / left or nil -- litres per lap to get there without a stop
  end
  return out
end

return M
