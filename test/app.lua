-- The real app, start to finish, in a pretend game.
local T, WORLD, F = require('check'), require('world'), require('format')
local function fresh(opt)
  for _, m in ipairs({ 'draw', 'widgets', 'voice', 'spotter', 'engineer', 'fuel', 'race', 'laps', 'layout' }) do package.loaded[m] = nil end
  local w = WORLD.new(opt); w.load(); return w
end
local shots = {}
local function shot(w, name) shots[name] = { calls = w.frame(), w = w.screen.x, h = w.screen.y } end
local function clean(w, what) T.eq(what .. ': no errors', #w.logs, 0); if w.logs[1] then print('    ' .. w.logs[1]) end end

-- ---------------------------------------------------------------- qualifying: laps, delta, coach, saving
local files = {}
do
  local w = fresh({ type = 2, minutes = 20, files = files, cars = 8 })
  local me = w.me
  me.corner = { 0.96, 0.97, 0.95, 1, 0.98, 0.97 }
  w.run(5)
  T.eq('qualifying picks the qualifying layout', w.cfg.preset, 'Qualifying')
  T.ok('first laps', w.untilLap(1))
  local first = me.state.previousLapTimeMs
  local saved = files['/state/laps/demo-ring__demo_gt3.json']
  T.ok('best lap is saved', saved ~= nil)
  me.corner = {}
  me.corner[3] = 0.8                      -- quicker everywhere but slow in the hairpin
  w.run(20)
  local f = w.frame()
  T.ok('shows a predicted lap', w.has(f, '^1:%d%d%.%d%d%d$') ~= nil, w.texts(f))
  T.ok('second lap', w.untilLap(2))
  local second = me.state.previousLapTimeMs
  T.ok('coach names the slow corner', w.has(w.frame(), 'Hairpin') ~= nil, w.texts(w.frame()))
  shot(w, 'qualifying')
  me.corner = {}
  T.ok('third lap', w.untilLap(3))
  local third = me.state.previousLapTimeMs
  T.ok('laps get quicker', third < second and third < first, first .. ' ' .. second .. ' ' .. third)
  T.ok('says best lap', w.said('best_lap') >= 1)
  w.run(8)
  local g = w.frame()
  T.ok('best lap on screen', w.has(g, F.lap(third)) ~= nil, w.texts(g))
  -- a lap that doesn't count
  me.skill = 1.03
  w.run(10); me.state.isLapValid = false; w.run(0.5)
  T.ok('warns that the lap will not count', w.has(w.frame(), 'will not count') ~= nil)
  T.eq('and says so', w.said('lap_invalid'), 1)
  T.ok('fourth lap', w.untilLap(4))
  T.ok('it was quicker', me.state.previousLapTimeMs < third)
  local o = JSON.parse(files['/state/laps/demo-ring__demo_gt3.json'])
  T.eq('but is not saved as the best', o.ms, third)
  -- the settings window: press everything
  w.window()
  T.ok('settings window has its controls', #w.controls > 40, #w.controls)
  local all = w.controls
  for _, c in ipairs(all) do w.window(c); w.run(0.05); w.frame() end
  for _, c in ipairs(all) do if c:sub(1, 2) == '##' then w.window(nil, { c, 60 }); w.frame() end end
  T.eq('settings: no problem shown', w.problem, nil)
  clean(w, 'qualifying')
end

-- ---------------------------------------------------------------- next day: the saved lap is the reference from the first lap
do
  local w = fresh({ type = 1, files = files, cars = 1 })
  w.run(1)
  T.ok('through the line', (function() while w.me.d < 900 do w.run(0.5) end return true end)())
  T.ok('delta on the first lap', w.has(w.frame(), '^[+-]%d%.%d%d$') ~= nil, w.texts(w.frame()))
  T.ok('against the best ever', w.has(w.frame(), 'BEST EVER') ~= nil)
  clean(w, 'saved lap')
end

-- ---------------------------------------------------------------- a race
do
  local w = fresh({ type = 3, laps = 8, fuel = 14, cars = 14, files = files })
  local me = w.me
  me.skill = 0.985
  w.run(2)
  T.eq('race picks the race layout', w.cfg.preset, 'Race')
  local grid = w.frame()
  T.ok('nobody is a lap down on the grid', not w.has(grid, '^[+-]%d L$'), w.texts(grid))
  shot(w, 'grid')
  w.run(30)
  T.ok('lap counter', w.has(w.frame(), 'LAP 1/8') ~= nil)
  T.ok('tyres come up to temperature', (function() w.run(25) return w.said('tyres_ready') == 1 end)())
  T.ok('lap 2', w.untilLap(2))
  w.run(20)
  local f = w.frame()
  T.ok('litres per lap from real laps', w.has(f, '^2%.9 L$') ~= nil, w.texts(f))
  T.ok('says how much to add', w.has(f, '^%+%d+%.0 L$') ~= nil, w.texts(f))
  shot(w, 'race')

  -- a car on each side
  local a, b = w.cars[5], w.cars[6]
  local ad, bd = a.d, b.d
  local n = #w.spoken
  local function beside(c, side, ahead) c.d, c.side, c.pace, c.v = me.d + ahead, side, me.v, me.v end
  me.side = 0
  w.run(1, 1 / 60, function() beside(a, -2.6, 1) end)          -- side < 0 is left of the driving direction
  T.eq('car on the left is called left', w.spoken[n + 1] and w.spoken[n + 1].id, 'left')
  w.run(1.7, 1 / 60, function() beside(a, -2.6, 1); beside(b, 2.7, -1.5) end)
  T.eq('then three wide', w.spoken[n + 2] and w.spoken[n + 2].id, 'both')
  shot(w, 'three_wide')
  w.run(1.5, 1 / 60, function() beside(a, -2.6, 1) end)
  a.pace, b.pace, a.d, b.d, a.side, b.side = nil, nil, ad, bd, 0, 0
  w.run(2)
  T.ok('clear in the end', w.said('clear') >= 1)

  -- a stopped car ahead, and a leader coming to lap me
  local s = w.cars[9]
  s.frozen, s.d = true, me.d + 900
  w.run(16, 1 / 60)
  T.ok('warns of the stopped car', w.said('slow_car') >= 1)
  s.frozen = nil
  local fast = w.cars[1]
  local keep = fast.d
  fast.d, fast.state.lapCount = me.d + 4000 - 45, me.state.lapCount + 1
  w.run(3)
  T.ok('blue flag for a car lapping me', w.said('blue_flag') >= 1)
  fast.d = keep; fast.state.lapCount = math.max(0, math.floor(keep / 4000))

  -- fuel runs down: three, two, one
  T.ok('lap 4', w.untilLap(4))
  T.ok('fuel warnings', w.said('fuel_1') == 1 and w.said('fuel_2') == 1, w.said('fuel_3') .. w.said('fuel_2') .. w.said('fuel_1'))
  w.press = 'egt3.driver/Set pit fuel'
  w.run(0.1)
  T.ok('fuel goes into the pit menu', w.fuelSet and w.fuelSet > 5 and w.fuelSet < 40, w.fuelSet)

  -- pit stop
  local want = me.state.fuel
  me.state.isInPitlane, me.pace = true, 85
  w.run(4)
  T.eq('too fast in the pit lane', w.said('pit_limiter'), 1)
  me.pace = 79; w.run(2); me.pace, me.v = 0, 0; w.run(6)
  me.state.fuel = me.state.fuel + w.fuelSet
  shot(w, 'pit')
  T.ok('stop time on screen', w.has(w.frame(), '^%d%.%d s$') ~= nil)
  me.pace = 79; w.run(4); me.state.isInPitlane, me.pace = false, nil
  w.run(1)
  T.ok('learned what the stop cost', w.cfg.pitLoss ~= 25 and w.cfg.pitLoss > 8 and w.cfg.pitLoss < 25, w.cfg.pitLoss)
  T.ok('to the end', w.untilLap(7))
  T.ok('last lap is called', w.said('last_lap') == 1, w.said('last_lap'))
  T.ok('enough fuel after the stop', me.state.fuel > 2.9 and w.has(w.frame(), 'Enough to finish') ~= nil, w.texts(w.frame()))

  -- damage, a puncture, wet, triple screens, ultrawide
  me.state.damage[0], me.state.wheels[1].suspensionDamage, me.state.wheels[0].isBlown = 40, 0.5, true
  w.sim.rainIntensity = 0.4
  w.run(1)
  T.ok('damage is called', w.said('puncture') == 1)
  w.window('Damage'); if not w.has(w.frame(), 'DAMAGE') then w.window('Damage') end
  T.ok('damage on screen', w.has(w.frame(), '^DAMAGE$') ~= nil and w.has(w.frame(), 'BLOWN') ~= nil)
  shot(w, 'damage')
  w.screen = { x = 5760, y = 1080 }
  local lo, hi = 1e9, 0
  for _, c in ipairs(w.frame()) do if c[1] == 'fill' then lo, hi = math.min(lo, c[2]), math.max(hi, c[4]) end end
  T.ok('triple screens: stays on the middle one', lo >= 1919 and hi <= 3841, lo .. ' ' .. hi)
  w.screen = { x = 3440, y = 1440 }; w.frame()
  w.screen = { x = 1920, y = 1080 }

  -- moving a widget
  w.window('Move widgets')
  shot(w, 'moving')
  local before = JSON.parse(w.cfg.layoutRace ~= '' and w.cfg.layoutRace or '{"fuel":{"x":0.01,"y":0.985,"s":1}}').fuel
  w.mouse.x, w.mouse.y, w.mouse.down, w.mouse.clicked = 100, 980, true, true
  w.frame(); w.mouse.x, w.mouse.y = 700, 700; w.frame(); w.mouse.down = false; w.frame()
  local after = JSON.parse(w.cfg.layoutRace).fuel
  T.ok('a dragged widget moves and is saved', after.x > before.x + 0.2 and after.y < before.y - 0.1, after.x .. ' ' .. after.y)
  w.window('Done moving')
  w.press = 'egt3.driver/Hide or show the HUD'; w.run(0.1)
  T.eq('hidden by the button', #w.frame(), 0)
  w.press = 'egt3.driver/Hide or show the HUD'; w.run(0.1)
  w.sim.isReplayActive = true; w.run(1); T.eq('hidden in replays', #w.frame(), 0); w.sim.isReplayActive = false
  w.sim.isInMainMenu = true; T.eq('hidden in the menu', #w.frame(), 0); w.sim.isInMainMenu = false
  w.newSession(2); w.run(2); w.frame()
  T.eq('new session: old laps are gone', w.has(w.frame(), 'LAST LAP LOST'), nil)
  clean(w, 'race')
end
if OUT then py_write(OUT, py_stringify(shots)) end
return T.n, T.bad
