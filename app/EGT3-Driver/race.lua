-- Who is where: gaps on track in seconds, the relative list and the running order. No game calls.
local LAPS = require('laps')
local M = {}

--- Laps done, without the hiccup at the line: the lap counter and the position never change in the same frame.
--- o: what we know of this car, from the last call.
function M.steady(o, spl, lap, far)
  if o.rawLap then
    if lap ~= o.rawLap then o.fix = lap > o.rawLap and spl > 0.9 and -1 or 0
    elseif o.spl > 0.9 and spl < 0.1 then o.fix = o.fix == -1 and 0 or far and 1 or 0
    elseif o.fix == 1 and spl > 0.2 then o.fix = 0 end
  end
  o.rawLap, o.fix = lap, o.fix or 0
  return lap + o.fix
end

--- Seconds to drive from p0 forward to p1. Uses the speed profile of a real lap, so gaps are right in slow corners too.
function M.time(trace, lapMs, p0, p1)
  if not trace then return ((p1 - p0) % 1) * lapMs / 1000 end
  local d = LAPS.at(trace, 't', p1) - LAPS.at(trace, 't', p0)
  if p1 < p0 then d = d + trace.ms end
  return d / 1000
end

local function progress(c, race)
  if race and c.lap == 0 and c.spl > 0.5 and not c.far then return c.spl - 1 end -- on the grid, behind the line
  return c.lap + c.spl
end

--- Cars around `me` on track, furthest ahead first: { car, gap (s, + ahead), laps (+ laps us), me }.
function M.relative(cars, me, trace, lapMs, race, side)
  local ahead, behind = {}, {}
  local mine = progress(me, race)
  for _, c in ipairs(cars) do
    if c.i ~= me.i and c.on then
      local d = (c.spl - me.spl + 0.5) % 1 - 0.5
      local row = { car = c, laps = 0 }
      if race then row.laps = math.floor(progress(c, race) - mine - d + 0.5) end
      if d >= 0 then row.gap = M.time(trace, lapMs, me.spl, c.spl); ahead[#ahead + 1] = row
      else row.gap = -M.time(trace, lapMs, c.spl, me.spl); behind[#behind + 1] = row end
    end
  end
  table.sort(ahead, function(a, b) return a.gap < b.gap end)
  table.sort(behind, function(a, b) return a.gap > b.gap end)
  local out = {}
  for k = math.min(side, #ahead), 1, -1 do out[#out + 1] = ahead[k] end
  out[#out + 1] = { car = me, gap = 0, laps = 0, me = true }
  for k = 1, math.min(side, #behind) do out[#out + 1] = behind[k] end
  return out
end

--- Running order with the gap to the leader and to the car in front (race: s or laps; otherwise best laps).
function M.standings(cars, trace, lapMs, race)
  local list = {}
  for _, c in ipairs(cars) do if c.on then list[#list + 1] = c end end
  table.sort(list, function(a, b)
    if race then return a.pos ~= b.pos and a.pos < b.pos or a.pos == b.pos and a.i < b.i end
    if (a.best > 0) ~= (b.best > 0) then return a.best > 0 end
    if a.best ~= b.best then return a.best < b.best end
    return a.i < b.i
  end)
  local out = {}
  for k, c in ipairs(list) do
    local row = { car = c, place = k }
    local function gapTo(o)
      if race then
        local d = progress(o, race) - progress(c, race)
        if d >= 1 then return nil, math.floor(d) end
        return d > 0 and M.time(trace, lapMs, c.spl, o.spl) or 0
      end
      if c.best > 0 and o.best > 0 then return (c.best - o.best) / 1000 end
    end
    if k > 1 then
      row.gap, row.gapLaps = gapTo(list[1])
      row.int, row.intLaps = gapTo(list[k - 1])
    end
    out[k] = row
  end
  return out
end

--- Where you would come out after a stop that costs `loss` seconds: { place, ahead, aheadGap, behind, behindGap }.
function M.rejoin(cars, me, lapMs, loss)
  local mine = progress(me, true) * lapMs / 1000 - loss
  local out = { place = 1 }
  for _, c in ipairs(cars) do
    if c.on and c.i ~= me.i then
      local gap = progress(c, true) * lapMs / 1000 - mine
      if gap > 0 then
        out.place = out.place + 1
        if not out.aheadGap or gap < out.aheadGap then out.ahead, out.aheadGap = c, gap end
      elseif not out.behindGap or -gap < out.behindGap then out.behind, out.behindGap = c, -gap end
    end
  end
  return out
end

return M
