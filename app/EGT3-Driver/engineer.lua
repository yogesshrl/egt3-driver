-- Race engineer: short messages when something needs the driver's attention. No game calls.
-- Every rule fires on a change, then stays quiet until it is news again.

local M = {}
local Engineer = {}
Engineer.__index = Engineer

function M.new() return setmetatable({ said = {}, was = {}, clock = 0 }, Engineer) end
function Engineer:reset() self.said, self.was = {}, {} end

local function clockText(ms)
  local m = math.floor(ms / 60000)
  return string.format('%d:%06.3f', m, (ms - m * 60000) / 1000)
end

--- c: what is going on now (see EGT3-Driver.lua: engineerView). Returns a list of { text, kind, voice }.
function Engineer:update(dt, c)
  self.clock = self.clock + dt
  local out = {}
  local function say(key, wait, text, kind, voice)
    local last = self.said[key]
    if last and self.clock - last < wait then return end
    self.said[key] = self.clock
    out[#out + 1] = { text = text, kind = kind, voice = voice }
  end
  local function once(key, on, ...)               -- when it becomes true
    if on and not self.was[key] then say(key, ...) end
    self.was[key] = on
  end
  local driving = not c.pit and c.speed > 30

  -- flags and dangers first
  once('blue', c.blue, 8, 'Blue flag: let the faster car by', 'blue', 'blue_flag')
  once('yellow', c.yellow, 8, 'Yellow flag: slow down, no overtaking', 'yellow', 'yellow_flag')
  once('slow', driving and c.slowAhead ~= nil, 6, string.format('Slow car %d m ahead', math.floor((c.slowAhead or 0) / 10 + 0.5) * 10), 'yellow', 'slow_car')
  once('puncture', c.puncture, 20, 'Tyre gone: box now', 'red', 'puncture')
  once('damage', c.damage, 15, 'Car damaged: check the handling', 'red', 'damage')
  once('penalty', c.penalty ~= nil, 5, c.penalty, 'red', 'penalty')
  once('invalid', driving and c.invalid and not c.race, 5, 'This lap will not count', 'red', 'lap_invalid')

  -- pit lane
  once('limiter', c.pit and c.pitLimit > 0 and c.speed > c.pitLimit + 1, 4, string.format('Pit limit %d km/h', c.pitLimit), 'red', 'pit_limiter')

  -- fuel, only when the numbers are real
  if c.range and driving then
    local short = not c.left or c.left > c.range
    for _, n in ipairs({ 1, 2, 3 }) do
      if c.range <= n + 0.05 and short then
        if not self.was['fuel' .. n] then
          for k = n, 3 do self.was['fuel' .. k] = true end
          say('fuel' .. n, 30, n == 1 and 'Fuel for one lap: box this lap' or string.format('Fuel for %d laps', n), 'red', 'fuel_' .. n)
        end
        break
      elseif c.range > n + 0.5 then self.was['fuel' .. n] = false end
    end
  end

  -- tyres
  if c.tyres then
    once('hot', driving and c.tyres == 'hot', 90, 'Tyres are overheating', 'yellow', 'tyres_hot')
    once('ready', driving and c.tyres == 'ready' and self.was.cold, 120, 'Tyres are up to temperature', 'green', 'tyres_ready')
    if c.tyres == 'cold' then self.was.cold = true elseif c.tyres == 'ready' then self.was.cold = false end
  end

  -- the race
  if c.race and c.started then
    if c.left then
      once('last', c.left <= 1 and c.left > 0, 60, 'Last lap', 'info', 'last_lap')
      once('five', c.left <= 5 and c.left > 4, 60, 'Five laps to go', 'info', 'five_laps')
    end
    if driving and c.ahead then
      once('attack', c.ahead < 1.0, 45, string.format('%s is %.1f s ahead', c.aheadName, c.ahead), 'green', 'within_one')
    else self.was.attack = false end
    if driving and c.behind then
      once('defend', c.behind < 0.8, 45, string.format('%s is %.1f s behind', c.behindName, c.behind), 'yellow', 'car_behind')
    else self.was.defend = false end
  end

  -- a lap just finished
  local lap = c.lap
  if lap then
    if lap.best then say('best', 0, 'Best lap: ' .. clockText(lap.ms), 'purple', 'best_lap')
    elseif lap.valid then
      local worst = lap.coach and lap.coach[1]
      if worst and worst.loss >= 0.1 then
        say('coach', 0, string.format('%s cost %.2f s: %s', worst.name, worst.loss, worst.reasons[1]), 'info')
      end
    end
  end
  return out
end

return M
