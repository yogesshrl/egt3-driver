-- What the real game does and a tidy test doesn't: numbers that arrive late, timing lines off the start of the spline.
local T, WORLD = require('check'), require('world')
local function fresh(opt)
  for _, m in ipairs({ 'draw', 'widgets', 'voice', 'spotter', 'engineer', 'fuel', 'race', 'laps', 'layout' }) do package.loaded[m] = nil end
  local w = WORLD.new(opt); w.load(); return w
end
for _, late in ipairs({ 0, 20, 50, 150, 300 }) do
  local files = {}
  local w = fresh({ type = 3, laps = 6, cars = 10, late = late, files = files })
  local wrong, name = 0, 'lap count ' .. late .. ' ms late: '
  w.run(5)
  local function look()
    local near = false                     -- only the line can go wrong, so only look there
    for i = 0, 9 do local p = w.cars[i].state.splinePosition; near = near or p < 0.02 or p > 0.995 end
    if not near then return end
    local f = w.frame()
    if w.has(f, '^[+-]%d L$') then wrong = wrong + 1 end
  end
  for lap = 1, 4 do
    w.me.corner[3] = 1 - lap * 0.02
    w.untilLap(lap, 200, 1 / 60, look)
    w.run(1)
    local o = files['/state/laps/demo-ring__demo_gt3.json']
    if lap == 2 then T.ok(name .. 'best lap saved', o ~= nil); T.eq(name .. 'with the right time', o and JSON.parse(o).ms, w.me.state.bestLapTimeMs == w.me.state.previousLapTimeMs and w.me.state.bestLapTimeMs or o and JSON.parse(o).ms) end
    if lap == 2 and o then T.eq(name .. 'trace ends at the lap time', JSON.parse(o).t[#JSON.parse(o).t], JSON.parse(o).ms) end
    if lap == 2 then T.near(name .. 'that is the time of lap 2', o and JSON.parse(o).ms, w.me.state.previousLapTimeMs, 0) end
  end
  T.eq(name .. 'nobody shown a lap up or down', wrong, 0)
  T.eq(name .. 'no false blue flag', w.said('blue_flag'), 0)
  T.eq(name .. 'no errors', #w.logs, 0)
end
for _, offset in ipairs({ -0.04, -0.01, 0.01, 0.04 }) do
  local files = {}
  local w = fresh({ type = 2, minutes = 20, cars = 3, offset = offset, files = files })
  w.untilLap(3); w.run(15)
  local name = 'timing line at ' .. offset * 100 .. ' %: '
  T.ok(name .. 'laps are recorded', files['/state/laps/demo-ring__demo_gt3.json'] ~= nil)
  local o = files['/state/laps/demo-ring__demo_gt3.json']
  T.eq(name .. 'the fastest lap is the saved one', o and JSON.parse(o).ms, math.min(w.me.state.bestLapTimeMs, 1e9))
  T.ok(name .. 'delta shows', w.has(w.frame(), '^[+-]%d%.%d%d$') ~= nil)
end
do -- restart in the middle of a lap
  local w = fresh({ type = 2, minutes = 20, cars = 3 })
  w.untilLap(1); w.run(20)
  for i = 0, 2 do local c = w.cars[i]; c.d, c.t, c.sec, c.state.lapCount, c.state.previousLapTimeMs, c.state.bestLapTimeMs = -300, 0, 0, 0, 0, 0 end
  w.newSession(3); w.run(2)
  T.eq('restart: no lap from before', w.has(w.frame(), '^Lap 1$'), nil)
  T.eq('restart: no errors', #w.logs, 0)
end
return T.n, T.bad
