local T, LAPS, FUEL, RACE = require('check'), require('laps'), require('fuel'), require('race')
local SPOTTER, ENGINEER, LAYOUT, F, VOICE = require('spotter'), require('engineer'), require('layout'), require('format'), nil

-- a made-up lap: speed (km/h) along a 4 km track, driven frame by frame
local L, N = 4000, LAPS.points(4000)
local function speedAt(p, slow)
  local v = 220
  for _, c in ipairs({ { 0.2, 90 }, { 0.5, 140 }, { 0.8, 70 } }) do
    local d = math.abs(p - c[1])
    local low = c[2] - (slow and c[1] == 0.5 and 25 or 0)
    if d < 0.06 then v = math.min(v, low + (220 - low) * d / 0.06) end
  end
  return v
end
local function drive(rec, slow, dt, opt)
  opt = opt or {}
  local s, t, done, last = (opt.from or 0) * L, (opt.t or 0), nil, 0
  while s < L do
    local v = speedAt(s / L, slow)
    local dv = speedAt(math.min(1, s / L + 0.002), slow) - v
    if not (opt.jump and s / L > 0.4 and s / L < 0.55) then rec:add(s / L, t * 1000, v, dv >= 0 and 1 or 0, dv < 0 and 0.8 or 0, 0) end
    s, t = s + v / 3.6 * dt, t + dt
  end
  last = (t - (s - L) / (speedAt(1) / 3.6)) * 1000
  done = rec:add(0.0005, 5, 220, 1, 0, last)
  return done, last
end

for _, fps in ipairs({ 30, 60, 144 }) do
  local rec = LAPS.recorder(N)
  local done, ms = drive(rec, false, 1 / fps)
  T.ok(fps .. ' fps: lap is complete', done and done.complete)
  T.near(fps .. ' fps: lap time', done.ms, ms, 0.01)
  T.near(fps .. ' fps: speed at the slowest corner', LAPS.at(done.trace, 'v', 0.8), 70, 2)
  T.near(fps .. ' fps: no delta against itself', LAPS.delta(done.trace, 0.5, LAPS.at(done.trace, 't', 0.5)), 0, 1e-6)
  T.near('time at the end of the trace', done.trace.t[N], ms, 0.01)
  local rising = true
  for k = 1, N do if done.trace.t[k] < done.trace.t[k - 1] then rising = false end end
  T.ok(fps .. ' fps: time never goes backwards', rising)
end
do
  local rec = LAPS.recorder(N)
  local fast = drive(rec, false, 1 / 60).trace
  local slow = drive(rec, true, 1 / 60).trace
  T.ok('second lap in a row is complete too', slow ~= nil)
  T.near('delta before the slow corner', LAPS.delta(fast, 0.4, LAPS.at(slow, 't', 0.4)), 0, 0.02)
  T.near('delta at the line = lap time difference', LAPS.delta(fast, 1, slow.ms), (slow.ms - fast.ms) / 1000, 1e-6)
  local cs = LAPS.corners(fast)
  T.eq('finds three corners', #cs, 3)
  T.near('second corner is at 50 %', cs[2].apex / N, 0.5, 0.005)
  T.ok('corners cover the lap', cs[1].from == 0 and cs[1].to == cs[2].from and cs[3].to == N)
  local rows = LAPS.coach(slow, fast, cs, L)
  T.eq('coach finds the slow corner', rows[1].corner, 2)
  T.near('its loss is the whole difference', rows[1].loss, (slow.ms - fast.ms) / 1000, 0.03)
  T.ok('and says why', rows[1].reasons[1]:find('km/h slower') or rows[1].reasons[2] and rows[1].reasons[2]:find('km/h slower'), rows[1].reasons[1])
  T.near('nothing lost elsewhere', rows[2].loss, 0, 0.03)
  local back = LAPS.fromTable(LAPS.toTable(fast, { driver = 'A B' }), N)
  T.near('saved lap reads back', LAPS.at(back, 't', 0.37), LAPS.at(fast, 't', 0.37), 1)
  T.eq('with its driver', back.driver, 'A B')
  T.ok('lap from another track length is refused', LAPS.fromTable(LAPS.toTable(fast), N + 5) == nil)
  local broken = LAPS.toTable(fast); broken.v[10] = nil
  T.ok('damaged lap is refused', LAPS.fromTable(broken, N) == nil and LAPS.fromTable({}, N) == nil and LAPS.fromTable('x', N) == nil)
end
T.ok('a lap started half way round is not a reference', not drive(LAPS.recorder(N), false, 1 / 60, { from = 0.5 }).complete)
T.ok('a lap with a teleport is not a reference', not drive(LAPS.recorder(N), false, 1 / 60, { jump = true }).complete)

-- fuel
do
  local f = FUEL.new()
  T.eq('no guess without data', f:perLap(0), nil)
  T.eq("the game's estimate at first", f:perLap(2.5), 2.5)
  f:lap(3, 90000, true); f:lap(2.8, 92000, true); f:lap(30, 90000, false)
  T.near('average of clean laps', f:perLap(2.5), 2.9, 1e-9)
  T.near('laps left, lap race', FUEL.lapsLeft({ laps = 20, done = 5 }, 0.25), 14.75, 1e-9)
  T.near('timed race: 10 min at 100 s, at the line', FUEL.lapsLeft({ left = 600000, pace = 100000 }, 0), 1 + 5, 1e-9)
  T.near('timed race: time runs out this lap', FUEL.lapsLeft({ left = 10000, pace = 100000 }, 0.5), 0.5, 1e-9)
  T.near('timed race: one more after time', FUEL.lapsLeft({ left = 10000, pace = 100000, extra = true }, 0.5), 1.5, 1e-9)
  T.near('timed race: 1 s too long for this lap', FUEL.lapsLeft({ left = 51000, pace = 100000 }, 0.5), 1.5, 1e-9)
  local p = FUEL.plan(10, 2.5, 8, 1)
  T.near('add 12.5 L', p.add, 12.5, 1e-9); T.near('lasts 4 laps', p.range, 4, 1e-9)
  T.near('nothing to add', FUEL.plan(40, 2.5, 8, 1).add, 0, 1e-9)
  T.near('saving target', p.save, 1.25, 1e-9); T.eq('no target when there is enough', FUEL.plan(40, 2.5, 8, 1).save, nil)
  T.eq('no plan without consumption', FUEL.plan(10, nil, 8, 1).add, nil)
end

-- gaps
do
  local rec = LAPS.recorder(N)
  local tr = drive(rec, false, 1 / 60).trace
  local function car(i, lap, spl, pos, best) return { i = i, lap = lap, spl = spl, pos = pos, best = best or 0, on = true, far = true, name = 'c' .. i } end
  local me = car(0, 5, 0.02, 2)
  local cars = { me, car(1, 5, 0.05, 1), car(2, 4, 0.98, 3), car(3, 3, 0.04, 4), car(4, 6, 0.01, 5) }
  local rel = RACE.relative(cars, me, tr, tr.ms, true, 4)
  local by = {}
  for _, r in ipairs(rel) do by[r.car.i] = r end
  T.near('gap across the line', by[2].gap, -RACE.time(tr, tr.ms, 0.98, 0.02), 1e-9)
  T.ok('gap across the line is a few seconds', by[2].gap < -2 and by[2].gap > -4, by[2].gap)
  T.eq('same lap across the line', by[2].laps, 0)
  T.eq('two laps down', by[3].laps, -2); T.eq('a lap up', by[4].laps, 1)
  T.ok('furthest ahead first', rel[1].car.i == 1 and rel[#rel].car.i == 2)
  local st = RACE.standings(cars, tr, tr.ms, true)
  T.eq('leader first', st[1].car.i, 1); T.ok('gap to leader', st[2].gap > 0 and st[2].gap < 3, st[2].gap); T.eq('lapped car in laps', st[4].gapLaps, 2)
  local grid = { car(0, 0, 0.97, 2), car(1, 0, 0.98, 1), car(2, 0, 0.01, 3) }
  grid[1].far, grid[2].far, grid[3].far = false, false, false
  for _, r in ipairs(RACE.relative(grid, grid[1], tr, tr.ms, true, 4)) do T.eq('nobody is lapped on the grid', r.laps, 0) end
  local q = RACE.standings({ car(0, 1, 0, 1, 0), car(1, 1, 0, 2, 91000), car(2, 1, 0, 3, 90000) }, tr, tr.ms, false)
  T.eq('qualifying: best lap first', q[1].car.i, 2); T.near('gap by best lap', q[2].gap, 1, 1e-9); T.eq('no lap goes last', q[3].car.i, 0)
  local out = RACE.rejoin(cars, me, tr.ms, 5)
  T.eq('pit stop: places', out.place, 4)
end

-- spotter
do
  local s = SPOTTER.new()
  local function step(list, dt) return s:update(dt or 0.1, 4.6, list) end
  local function c(dx, dz) return { dx = dx, dz = dz, len = 4.6 } end
  T.eq('nobody', step({}), nil)
  T.eq('right behind is not beside', step({ c(0.3, -5) }), nil)
  T.eq('car left', step({ c(-2.2, -3) }), 'left')
  T.eq('says it once', step({ c(-2.2, 0) }), nil)
  T.eq('then right too', step({ c(-2.2, 0), c(2.4, 1) }), 'both')
  for _ = 1, 3 do step({ c(-2.2, 0) }) end
  T.eq('right is gone', step({ c(-2.2, 0) }), 'clear_right')
  T.eq('a flicker is not clear', step({}), nil)
  T.eq('still beside', step({ c(-2.2, 0) }), nil)
  local said
  for _ = 1, 45 do said = said or step({ c(-2.2, 0) }) end
  T.eq('reminds', said, 'still_left')
  said = nil
  for _ = 1, 6 do said = said or step({}) end
  T.eq('clear', said, 'clear')
  T.eq('a car on another bit of track', step({ c(9, 0) }), nil)
end

-- engineer
do
  local e = ENGINEER.new()
  local function step(c, dt) c.speed = c.speed or 150; c.pitLimit = c.pitLimit or 0; return e:update(dt or 0.1, c) end
  local function voices(list) local o = {} for _, m in ipairs(list) do o[#o + 1] = tostring(m.voice) end return table.concat(o, ',') end
  T.eq('quiet', #step({}), 0)
  T.eq('blue flag', voices(step({ blue = true })), 'blue_flag'); T.eq('only once', #step({ blue = true }), 0)
  T.eq('three laps of fuel', voices(step({ range = 3, left = 10 })), 'fuel_3'); T.eq('once', #step({ range = 2.9, left = 10 }), 0)
  T.eq('two laps', voices(step({ range = 2, left = 9 })), 'fuel_2'); T.eq('one lap', voices(step({ range = 1, left = 8 })), 'fuel_1')
  T.eq('joining with one lap of fuel says one thing', (function() local x = ENGINEER.new(); return voices(x:update(0.1, { speed = 150, pitLimit = 0, range = 0.9 })) end)(), 'fuel_1')
  T.eq('enough to finish: silence', #ENGINEER.new():update(0.1, { speed = 150, pitLimit = 0, range = 2, left = 1.5 }), 0)
  T.eq('pit speeding', voices(step({ pit = true, speed = 90, pitLimit = 80 })), 'pit_limiter')
  step({ tyres = 'cold' }); T.eq('tyres ready', voices(step({ tyres = 'ready' })), 'tyres_ready')
  T.eq('last lap', voices(step({ race = true, started = true, left = 0.95 })), 'last_lap')
  T.eq('best lap', step({ lap = { ms = 90123, valid = true, best = true } })[1].text, 'Best lap: 1:30.123')
  T.eq('coach line', step({ lap = { ms = 90500, valid = true, coach = { { name = 'Paddock Hill', loss = 0.31, reasons = { 'braked 12 m early' } } } } })[1].text,
    'Paddock Hill cost 0.31 s: braked 12 m early')
end

-- layout
do
  for _, name in ipairs(LAYOUT.presetNames) do
    for _, screen in ipairs({ { 1920, 1080 }, { 2560, 1440 }, { 3440, 1440 }, { 5760, 1080 }, { 3840, 2160 }, { 1280, 1024 } }) do
      local ax, ay, aw, ah = LAYOUT.area(screen[1], screen[2], false)
      local boxes = {}
      for id, p in pairs(LAYOUT.fromPreset(name)) do
        local x, y, s = LAYOUT.place(id, p, ax, ay, aw, ah, 1)
        local w = LAYOUT.byId[id]
        T.ok(id .. ' on screen', x >= ax - 0.01 and y >= ay - 0.01 and x + w.w * s <= ax + aw + 0.01 and y + w.h * s <= ay + ah + 0.01)
        local q = { x = p.x, y = p.y, s = p.s }
        LAYOUT.unplace(id, q, x, y, ax, ay, aw, ah, 1)
        T.ok('drag maths goes both ways', math.abs(q.x - p.x) + math.abs(q.y - p.y) < 1e-6)
        boxes[#boxes + 1] = { id = id, x = x, y = y, w = w.w * s, h = w.h * s }
      end
      for i = 1, #boxes do for j = i + 1, #boxes do
        local a, b = boxes[i], boxes[j]
        T.ok(name .. ' ' .. screen[1] .. 'x' .. screen[2] .. ': ' .. a.id .. ' covers ' .. b.id,
          a.x + a.w <= b.x + 0.5 or b.x + b.w <= a.x + 0.5 or a.y + a.h <= b.y + 0.5 or b.y + b.h <= a.y + 0.5)
      end end
    end
  end
  T.eq('damaged layout is dropped', LAYOUT.clean({ dash = 'x', nope = { x = 1, y = 1 } }), nil)
  T.eq('values are kept in range', LAYOUT.clean({ dash = { x = 9, y = -1, s = 50 } }).dash.x, 1)
end

-- text
T.eq('lap', F.lap(83456), '1:23.456'); T.eq('rounds up properly', F.lap(59999.6), '1:00.000'); T.eq('no lap', F.lap(0), '-:--.---')
T.eq('name', F.name('Ana Maria Costa'), 'A. Costa'); T.eq('one name', F.name('Speedy'), 'Speedy'); T.eq('accent', F.name('Élan Vital'), 'É. Vital')
T.eq('clock', F.clock(3723000), '1:02:03')
return T.n, T.bad
