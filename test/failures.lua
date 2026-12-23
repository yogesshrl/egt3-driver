-- Odd games: things missing, broken files, no sound. The app must stay up and quiet.
local T, WORLD = require('check'), require('world')
local function fresh(opt)
  for _, m in ipairs({ 'draw', 'widgets', 'voice', 'spotter', 'engineer', 'fuel', 'race', 'laps', 'layout' }) do package.loaded[m] = nil end
  local w = WORLD.new(opt); w.load(); return w
end
local function drive(what, opt, before)
  local w = fresh(opt)
  if before then before(w) end
  for _ = 1, 100 do w.run(1); w.frame() end
  w.window()
  T.eq(what .. ': no errors', #w.logs, 0)
  if w.logs[1] then print('    ' .. w.logs[1]) end
  return w
end
drive('no track spline', { type = 3, laps = 5, noSpline = true })
local w = drive('no sound on this PC', { type = 3, laps = 5, noAudio = true })
T.eq('silent then', #w.spoken, 0)
drive('damaged files', { type = 1, files = { ['/state/laps/demo-ring__demo_gt3.json'] = 'not json{', ['/state/laps/friends/demo-ring__x__y.json'] = '[1,2' },
  cfg = { layoutQualifying = '{"dash":', reference = 'friend', friend = 'demo-ring__x__y.json', preset = 'Gone' } })
drive('fuel use off', { type = 3, laps = 5, fuelRate = 0 })
drive('timed race', { type = 3, minutes = 1 })
drive('one car', { type = 4, cars = 1 })
drive('sectors listed without the start line', { type = 2, splits = { 0.33, 0.67 } })
drive('car with nothing: no TC, no ABS, no limiter, no temperatures', { type = 3, laps = 5 }, function(x)
  local s = x.me.state
  s.tractionControlModes, s.absModes, s.rpmLimiter, s.steerLock = 0, 0, 0, 0
  for k = 0, 3 do s.wheels[k].tyreOptimumTemperature, s.wheels[k].brakeTemperature = 0, 0 end
end)
drive('hybrid with DRS', { type = 3, laps = 5 }, function(x) x.me.state.kersPresent, x.me.state.drsPresent, x.me.state.drsActive, x.me.state.kersCharge = true, true, true, 0.63 end)
drive('watching a replay file', { type = 3, laps = 5 }, function(x) x.sim.isReplayOnlyMode = true; x.me.state.physicsAvailable = false; x.window('Show during replays') end)
drive('cars leaving', { type = 3, laps = 5 }, function(x) for i = 3, 9 do x.cars[i].state.isConnected = false end x.cars[2].state.isActive = false end)
return T.n, T.bad
