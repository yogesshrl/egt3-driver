-- eGT3 Driver. Reads the game, builds V (what is going on now) and draws the widgets the driver switched on.
local VERSION = '0.1.1'
local LAPS, FUEL, RACE = require('laps'), require('fuel'), require('race')
local SPOTTER, ENGINEER, LAYOUT = require('spotter'), require('engineer'), require('layout')
local G, F, VOICE, W = require('draw'), require('format'), require('voice'), require('widgets')

local cfg = ac.storage{
  enabled = true, preset = 'Race', auto = true, size = 1, opacity = 0.82, wide = false, replay = false, imperial = false,
  spotter = true, engineer = true, messages = true, volume = 0.9, reference = 'ever', friend = '',
  reserve = 1, pitLoss = 25,
  layoutRace = '', layoutQualifying = '', layoutEndurance = '', layoutMinimal = '',
}
local REFERENCES = { { 'ever', 'My best lap ever' }, { 'session', 'My best lap this session' }, { 'last', 'My last lap' }, { 'friend', "A friend's lap" } }

local sim, me = ac.getSim(), ac.getCar(0)
local lastError = ''
local function try(what, f, ...)
  local ok, err = pcall(f, ...)
  if not ok then
    local text = what .. ': ' .. tostring(err)
    if text ~= lastError then ac.log('eGT3 Driver: ' .. text) end
    lastError = text
  end
  return ok
end

-- ---------------------------------------------------------------- layouts

local layouts = {}
for _, name in ipairs(LAYOUT.presetNames) do
  local ok, saved = pcall(function() return cfg['layout' .. name] ~= '' and JSON.parse(cfg['layout' .. name]) or nil end)
  layouts[name] = ok and LAYOUT.clean(saved) or LAYOUT.fromPreset(name)
end
if not layouts[cfg.preset] then cfg.preset = 'Race' end
local function layout() return layouts[cfg.preset] end
local function saveLayout() cfg['layout' .. cfg.preset] = JSON.stringify(layout()) end
local editing, dragging, windowRect = false, nil, nil

-- ---------------------------------------------------------------- the track, once

local trackLength = sim.trackLengthM > 100 and sim.trackLengthM or 4000
local points = LAPS.points(trackLength)

local function buildTrack()
  if not ac.hasTrackSpline() then return nil end
  local n, xs, zs = 280, {}, {}
  local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
  for k = 0, n - 1 do
    local v = ac.trackProgressToWorldCoordinate(k / n)
    xs[k + 1], zs[k + 1] = v.x, v.z
    x0, x1, z0, z1 = math.min(x0, v.x), math.max(x1, v.x), math.min(z0, v.z), math.max(z1, v.z)
  end
  if x1 - x0 < 10 and z1 - z0 < 10 then return nil end
  local k = 234 / math.max(x1 - x0, z1 - z0)
  local t = { x0 = x0, z0 = z0, k = k, ox = 135 - (x1 - x0) * k / 2, oy = 135 - (z1 - z0) * k / 2, points = {}, marks = {}, closed = not sim.isTrackOpen }
  for i = 1, n do
    t.points[#t.points + 1] = (xs[i] - x0) * k + t.ox
    t.points[#t.points + 1] = (zs[i] - z0) * k + t.oy
  end
  local at = { 0 }
  for i = 0, #sim.lapSplits - 1 do if sim.lapSplits[i] > 0.001 and sim.lapSplits[i] < 0.999 then at[#at + 1] = sim.lapSplits[i] end end
  for _, p in ipairs(at) do
    local i = math.floor(p * n) % n + 1
    local j = i % n + 1
    local dx, dz = xs[j] - xs[i], zs[j] - zs[i]
    local d = math.max(0.01, math.sqrt(dx * dx + dz * dz))
    local x, y = (xs[i] - x0) * k + t.ox, (zs[i] - z0) * k + t.oy
    t.marks[#t.marks + 1] = { x - dz / d * 8, y + dx / d * 8, x + dz / d * 8, y - dx / d * 8 }
  end
  return t
end

-- Where the timing line is on the game's track spline. Usually 0, but on some tracks it's a few percent away. Learned at the
-- first crossing and remembered. From here on, 0 is always the timing line.
local line = ac.storage({ at = 0 }, ac.getTrackFullID('-') .. '_line_')
local function lapPos(p) return (p - line.at) % 1 end

-- ---------------------------------------------------------------- state

local V = {
  clock = 0, cars = {}, close = {}, relative = {}, standings = {}, trace = {}, sectors = {}, lapList = {}, sectorCount = 3,
  fuel = { fuel = 0 }, gx = 0, gz = 0, lapValid = true, sessionName = '', sessionLeft = '', air = 0, road = 0, wet = 0,
  me = { wheels = { {}, {}, {}, {} }, rpmTop = 0, len = 4.6, wid = 2, lapMs = 0, speed = 0 },
}
local recorder = LAPS.recorder(points)
local fuel, spotter, engineer = FUEL.new(), SPOTTER.new(), ENGINEER.new()
local laps = { ever = nil, session = nil, last = nil, friend = nil }
local corners, cornersOf = {}, nil
local bestSectors, bestLapSectors = {}, nil
local lapFuel, lapPit, lapRefuel, lastFuel = nil, false, false, nil
local pending, freshLap = nil, nil
local driven = {}                 -- cars that are properly on their way, not waiting on the grid
local messages = {}
local names = {}
local acc = { slow = 0, trace = 0, names = 99 }
local lapBase, lastTimer = 0, 0
local pitIn, look0, speed0 = nil, nil, 0
local sessionIndex = -1

local function resetSession()
  lapBase, lastTimer = me.lapCount, 0
  recorder:reset(); fuel = FUEL.new(); spotter:reset(); engineer:reset()
  laps.session, laps.last, V.lapList, V.sectors, V.sessionBest, V.coach, V.possible = nil, nil, {}, {}, nil, nil, nil
  bestSectors, bestLapSectors, lapFuel, lapPit, lapRefuel, pending, driven, messages = {}, nil, nil, false, false, nil, {}, {}
  pitIn, V.pit = nil, nil
  if cfg.auto then cfg.preset = sim.raceSessionType == ac.SessionType.Race and 'Race' or 'Qualifying' end
end

-- ---------------------------------------------------------------- saved laps

local lapDir = ac.getFolder(ac.FolderID.ScriptConfig) .. '/laps'
local friendDir = lapDir .. '/friends'
local function clean(s) return (tostring(s):gsub('[^%w%-_%.]', '_')) end
local track = clean(ac.getTrackFullID('-'))
local myFile = lapDir .. '/' .. track .. '__' .. clean(ac.getCarID(0) or 'car') .. '.json'
local friends = {}

local function loadLap(file)
  local raw = io.load(file)
  if not raw then return nil end
  local ok, o = pcall(JSON.parse, raw)
  if not ok or type(o) ~= 'table' or o.track ~= track then return nil end
  return LAPS.fromTable(o, points)
end
local function saveBest(trace)
  io.createDir(lapDir)
  io.save(myFile, JSON.stringify(LAPS.toTable(trace, { track = track, car = ac.getCarID(0), driver = ac.getDriverName(0) })), true)
end
local function scanFriends()
  io.createDir(friendDir)
  friends = {}
  for _, f in ipairs(io.scanDir(friendDir, '*.json') or {}) do
    if f:sub(1, #track + 2) == track .. '__' then friends[#friends + 1] = f end
  end
  laps.friend = cfg.friend ~= '' and loadLap(friendDir .. '/' .. cfg.friend) or nil
end

local function chooseReference()
  local r = laps[cfg.reference]
  local name = cfg.reference == 'friend' and r and r.driver and string.upper(F.name(r.driver)) or
    ({ ever = 'BEST EVER', session = 'SESSION BEST', last = 'LAST LAP', friend = "FRIEND'S LAP" })[cfg.reference]
  if not r then r, name = laps.ever, 'BEST EVER' end
  V.ref, V.refName = r, r and name or nil
  if r and cornersOf ~= r then corners, cornersOf = LAPS.corners(r), r end
end

-- ---------------------------------------------------------------- messages

local function post(text, kind, seconds)
  if not cfg.messages then return end
  messages[#messages + 1] = { text = text, kind = kind, left = seconds or 4.5 }
  if #messages > 4 then table.remove(messages, 1) end
end

local PENALTY = { [ac.PenaltyType.MandatoryPits] = 'Penalty: go to the pits', [ac.PenaltyType.SlowDown] = 'Penalty: lift off now',
  [ac.PenaltyType.BlackFlag] = 'Black flag: you are out', [ac.PenaltyType.TeleportToPits] = 'Penalty: held in the pits' }

local function cornerName(i, p)
  local ok, s = pcall(ac.getTrackSectorName, (p + line.at) % 1)
  return ok and s and s ~= '' and s or 'Corner ' .. i
end

-- ---------------------------------------------------------------- a lap is done

local function finishLap(done)
  local valid = me.isLastLapValid and not done.pit
  table.insert(V.lapList, 1, { n = done.n, ms = done.ms, valid = valid, pit = done.pit })
  V.lapList[9] = nil
  if done.used then fuel:lap(done.used, done.ms, not done.pit and not done.refuel) end
  freshLap = { ms = done.ms, valid = valid }
  if not valid then return end

  local newBest = not V.sessionBest or done.ms < V.sessionBest
  freshLap.best = newBest and #V.lapList > 1
  if newBest then V.sessionBest = done.ms; bestLapSectors = done.splits end
  local sum, all = 0, #done.splits == V.sectorCount
  for k = 1, V.sectorCount do
    local s = done.splits[k]
    if s and s > 0 and (not bestSectors[k] or s < bestSectors[k]) then bestSectors[k] = s end
    if bestSectors[k] then sum = sum + bestSectors[k] else all = false end
  end
  V.possible = all and sum or V.possible

  local trace = done.trace
  if not trace then return end
  LAPS.retime(trace, done.ms)
  if V.ref and #corners > 0 then
    local rows = {}
    for _, r in ipairs(LAPS.coach(trace, V.ref, corners, trackLength)) do
      if r.loss >= 0.03 and #rows < 3 then r.name = cornerName(r.corner, r.p); rows[#rows + 1] = r end
    end
    V.coach = { total = (trace.ms - V.ref.ms) / 1000, rows = rows }
    freshLap.coach = rows
  end
  laps.last = trace
  if not laps.session or trace.ms < laps.session.ms then laps.session = trace end
  if not laps.ever or trace.ms < laps.ever.ms then
    laps.ever = trace
    V.everBest = trace.ms
    try('saving your best lap', saveBest, trace)
  end
  chooseReference()
end

local function splitsOf(list)
  local out = {}
  for i = 0, #list - 1 do out[i + 1] = list[i] end
  return out
end

-- ---------------------------------------------------------------- every frame

local function readMe()
  local m = V.me
  m.speed, m.rpm, m.gear, m.rpmLimiter, m.lapMs = me.speedKmh, me.rpm, me.gear, me.rpmLimiter, me.lapTimeMs
  m.rpmTop = math.max(m.rpmTop, me.rpm)
  m.gas, m.brake, m.clutch, m.steer, m.steerLock = me.gas, me.brake, 1 - me.clutch, me.steer, me.steerLock
  m.physics = me.physicsAvailable
  m.fuel, m.maxFuel = me.fuel, me.maxFuel
  m.len, m.wid = me.aabbSize.z, me.aabbSize.x
  if m.physics then
    m.tcModes, m.tc, m.tcOn = me.tractionControlModes, me.tractionControlMode, me.tractionControlInAction
    m.absModes, m.abs, m.absOn = me.absModes, me.absMode, me.absInAction
    m.bias, m.limiter = me.brakeBias, me.manualPitsSpeedLimiterEnabled or me.speedLimiterInAction
    m.ersPresent, m.ers = me.kersPresent, me.kersCharge
    m.drsPresent, m.drsReady, m.drsOn = me.drsPresent, me.drsAvailable, me.drsActive
    m.ffb = math.abs(me.ffbFinal)
    for i = 0, 3 do
      local w, o = me.wheels[i], m.wheels[i + 1]
      o.core, o.inner, o.mid, o.outer = w.tyreCoreTemperature, w.tyreInsideTemperature, w.tyreMiddleTemperature, w.tyreOutsideTemperature
      o.best, o.psi, o.wear, o.blown = w.tyreOptimumTemperature, w.tyrePressure, math.max(0, math.min(1, w.tyreWear)), w.isBlown
      o.brake, o.susp = w.brakeTemperature, w.suspensionDamage
    end
  else m.limiter, m.tcOn, m.absOn, m.ffb = false, false, false, 0 end
end

local function readCars()
  for i = 0, sim.carsCount - 1 do
    local c = ac.getCar(i)
    if c then
      local o = V.cars[i + 1] or { i = i }
      V.cars[i + 1] = o
      o.on = c.isConnected and c.isActive ~= false
      local spl = lapPos(c.splinePosition)
      if spl > 0.05 and spl < 0.5 then driven[i] = true end
      o.lap = RACE.steady(o, spl, c.lapCount, driven[i])
      o.spl, o.pos, o.best, o.last = spl, c.racePosition, c.bestLapTimeMs, c.previousLapTimeMs
      o.pit, o.speed, o.x, o.z, o.name = c.isInPitlane, c.speedKmh, c.position.x, c.position.z, names[i] or ''
      o.far = driven[i] or false
      o.slow = V.race and sim.isSessionStarted and V.started and c.speedKmh < 40 and not c.isInPitlane and i ~= 0
    end
  end
end

-- cars within 25 m, in my own frame. Right is worked out from the heading: x is east and z is south on AC maps.
local function readClose()
  local out = {}
  local p, l = me.position, me.look
  local h = math.sqrt(l.x * l.x + l.z * l.z)
  if h > 0.01 and not me.isInPitlane then
    local fx, fz = l.x / h, l.z / h
    for i = 1, sim.carsCount - 1 do
      local c = ac.getCar(i)
      if c and c.isConnected and c.isActive ~= false and not c.isInPitlane then
        local dx, dz = c.position.x - p.x, c.position.z - p.z
        if dx * dx + dz * dz < 625 and math.abs(c.position.y - p.y) < 4 then
          local ox, oz = c.look.x, c.look.z
          out[#out + 1] = { dx = -dx * fz + dz * fx, dz = dx * fx + dz * fz, len = c.aabbSize.z, wid = c.aabbSize.x,
            turn = math.atan2(-ox * fz + oz * fx, ox * fx + oz * fz) }
        end
      end
    end
  end
  V.close = out
end

local function readG(dt)
  -- sizes from the game, directions from how the car really moves: into the corner is to the inside, and so on
  local l = me.look
  local turn = look0 and (look0.x * l.z - look0.z * l.x) or 0
  local dv = me.speedKmh - speed0
  look0, speed0 = { x = l.x, z = l.z }, me.speedKmh
  local gx = math.abs(me.acceleration.x) * (turn > 0 and -1 or 1)
  local gz = math.abs(me.acceleration.z) * (dv > 0 and 1 or -1)
  local k = math.min(1, dt * 8)
  V.gx, V.gz = V.gx + (gx - V.gx) * k, V.gz + (gz - V.gz) * k
end

local function readLap()
  local pitting = me.isInPitlane
  if pitting then lapPit = true end
  if lastFuel and me.fuel > lastFuel + 0.05 then lapRefuel = true end
  lastFuel = me.fuel
  lapFuel = lapFuel or me.fuel
  if lastTimer > 20000 and me.lapTimeMs < 1000 and not pitting and me.speedKmh > 30 then
    local off = (me.splinePosition - line.at + 0.5) % 1 - 0.5
    if math.abs(off) > 0.004 and math.abs(off) < 0.15 then
      line.at = me.splinePosition
      recorder:reset()            -- this lap was measured from the wrong place
    end
  end
  lastTimer = me.lapTimeMs
  local pos = lapPos(me.splinePosition)
  local done = recorder:add(pos, me.lapTimeMs, me.speedKmh, me.gas, me.brake)
  if done then
    done.at, done.pit, done.refuel, done.used = V.clock, lapPit, lapRefuel, lapFuel - me.fuel
    pending = done
    lapFuel, lapPit, lapRefuel = me.fuel, pitting, false
  end
  -- the lap counter, the lap time and "does it count" all follow a moment after the line, so wait for them
  if me.lapCount < lapBase then lapBase = me.lapCount end
  if pending and me.lapCount > lapBase and not pending.counted then pending.counted = V.clock end
  if pending and not pending.counted and V.clock - pending.at > 2 then pending = nil end   -- not a lap: back to the pits
  if pending and pending.counted and V.clock - pending.counted >= 0.4 then
    local p = pending
    pending, lapBase = nil, me.lapCount
    p.n = me.lapCount
    p.ms = me.previousLapTimeMs > 0 and me.previousLapTimeMs or p.ms
    p.splits = splitsOf(me.lastSplits)
    finishLap(p)
  end

  local cur = recorder.cur
  V.delta, V.predicted = nil, nil
  if V.ref and not cur.broken and cur.first and cur.first <= 0.015 and not pitting and me.lapTimeMs > 300 then
    V.delta = LAPS.delta(V.ref, pos, me.lapTimeMs)
    if math.abs(V.delta) > 60 then V.delta = nil else V.predicted = V.ref.ms + V.delta * 1000 end
  end
  V.lapValid = not me.physicsAvailable or me.isLapValid
  local cs = me.currentSplits
  for k = 1, V.sectorCount do
    local ms = k <= #cs and cs[k - 1] or nil
    if ms and ms <= 0 then ms = nil end
    local base = bestLapSectors and bestLapSectors[k]
    V.sectors[k] = { ms = ms, d = ms and base and ms - base or nil, best = ms and bestSectors[k] and ms < bestSectors[k] or false }
  end
end

local function readPit(dt)
  if not me.isInPitlane or not me.physicsAvailable then
    if pitIn and pitIn.moved and V.race and V.ref and pitIn.lane > 5 then      -- learn what a stop here costs
      local loss = pitIn.lane - RACE.time(V.ref, V.ref.ms, pitIn.spl, lapPos(me.splinePosition))
      if loss > 5 and loss < 180 then cfg.pitLoss = math.floor(loss * 10 + 0.5) / 10 end
    end
    pitIn, V.pit = nil, nil
    return
  end
  if not pitIn then pitIn = { lane = 0, still = 0, spl = lapPos(me.splinePosition), moved = me.speedKmh > 20 } end
  pitIn.lane = pitIn.lane + dt
  if me.speedKmh < 1 then pitIn.still = pitIn.still + dt end
  if pitIn.moved then
    pitIn.limit = sim.pitsSpeedLimit > 0 and sim.pitsSpeedLimit or sim.speedLimitKmh
    V.pit = pitIn
  end
end

-- ---------------------------------------------------------------- ten times a second

local function sectorCount()        -- works whether or not the list starts with the start line
  local n = 1
  for i = 0, #sim.lapSplits - 1 do if sim.lapSplits[i] > 0.001 and sim.lapSplits[i] < 0.999 then n = n + 1 end end
  return n
end

local SESSION = { [ac.SessionType.Practice] = 'PRACTICE', [ac.SessionType.Qualify] = 'QUALIFYING', [ac.SessionType.Race] = 'RACE',
  [ac.SessionType.Hotlap] = 'HOTLAP', [ac.SessionType.TimeAttack] = 'TIME ATTACK', [ac.SessionType.Drift] = 'DRIFT', [ac.SessionType.Drag] = 'DRAG' }

local function slowTick()
  local s = ac.getSession(sim.currentSessionIndex)
  V.race = sim.raceSessionType == ac.SessionType.Race
  V.started = sim.isSessionStarted and sim.currentSessionTime > 15000
  V.sectorCount = sectorCount()
  readCars()
  local mine = V.cars[1]
  if not mine then return end
  local pace = V.sessionBest or V.ref and V.ref.ms or trackLength / 45 * 1000
  V.standings = RACE.standings(V.cars, V.ref, pace, V.race)
  V.place = nil
  for _, r in ipairs(V.standings) do
    r.car.place = r.place
    if r.car.i == 0 then V.place = r.place end
  end
  V.relative = RACE.relative(V.cars, mine, V.ref, pace, V.race, 4)

  local left = nil
  if V.race and s then
    if s.isTimedRace then left = FUEL.lapsLeft({ left = math.max(0, sim.sessionTimeLeft), pace = fuel:pace(pace), extra = s.hasAdditionalLap }, mine.spl)
    else left = FUEL.lapsLeft({ laps = s.laps, done = mine.lap }, (mine.lap > 0 or mine.far or mine.spl < 0.5) and mine.spl or mine.spl - 1) end
    if sim.isSessionFinished then left = nil end
  end
  V.left = left
  V.fuelOff = me.physicsAvailable and sim.fuelConsumptionRate <= 0
  V.fuel = FUEL.plan(me.fuel, not V.fuelOff and fuel:perLap(me.fuelPerLap) or nil, left, cfg.reserve)
  V.rejoin = V.race and V.started and (V.pit and { loss = 0 } or { loss = cfg.pitLoss }) or nil
  if V.rejoin then V.rejoin = RACE.rejoin(V.cars, mine, fuel:pace(pace), V.rejoin.loss) end

  V.sessionName = SESSION[sim.raceSessionType] or ''
  if V.race and s and not s.isTimedRace and s.laps > 0 then V.sessionLeft = string.format('LAP %d/%d', math.min(s.laps, mine.lap + 1), s.laps)
  else V.sessionLeft = sim.sessionTimeLeft > 0 and F.clock(sim.sessionTimeLeft) or V.race and 'LAST LAP' or '' end
  V.air, V.road, V.wet = sim.ambientTemperature, sim.roadTemperature, math.max(sim.rainIntensity, sim.rainWetness)

  V.damage = nil
  if me.physicsAvailable then
    local d = { front = me.damage[0] / 60, rear = me.damage[1] / 60, left = me.damage[2] / 60, right = me.damage[3] / 60,
      engine = 1 - math.max(0, math.min(1, me.engineLifeLeft / 1000)), gearbox = me.gearboxDamage, susp = {} }
    local worst = math.max(d.front, d.rear, d.left, d.right, d.engine, d.gearbox)
    for k = 1, 4 do d.susp[k] = V.me.wheels[k].susp or 0; worst = math.max(worst, d.susp[k]) end
    if worst > 0.05 then V.damage = d end
    V.worst = worst
  end
end

local function engineerView()
  local c = { race = V.race, started = V.started, speed = me.speedKmh, pit = me.isInPitlane, invalid = not V.lapValid,
    pitLimit = V.pit and V.pit.limit or 0, damage = (V.worst or 0) > 0.25, left = V.left }
  c.blue = sim.raceFlagType == ac.FlagType.FasterCar
  c.yellow = sim.raceFlagType == ac.FlagType.Caution
  local mine = V.cars[1]
  for _, r in ipairs(V.relative) do
    if V.race and V.started and r.gap < 0 and r.gap > -1.2 and r.laps > 0 and not r.car.pit then c.blue = true end
    if r.gap > 0 and not r.car.pit and r.car.speed < 45 and me.speedKmh > 90 then
      local metres = ((r.car.spl - mine.spl) % 1) * trackLength
      if metres > 40 and metres < 350 and (not c.slowAhead or metres < c.slowAhead) then c.slowAhead = metres end
    end
  end
  if V.race then
    for k, r in ipairs(V.standings) do
      if r.car.i == 0 then
        local front, back = V.standings[k - 1], V.standings[k + 1]
        if front and not front.car.pit and not r.intLaps then c.ahead, c.aheadName = r.int, F.name(front.car.name) end
        if back and not back.car.pit and not back.intLaps then c.behind, c.behindName = back.int, F.name(back.car.name) end
      end
    end
  end
  c.penalty = PENALTY[me.currentPenaltyType]
  if me.physicsAvailable then
    if #fuel.laps > 0 then c.range = V.fuel.range end
    local sum, n = 0, 0
    for _, w in ipairs(V.me.wheels) do
      if w.blown then c.puncture = true end
      if w.best and w.best > 0 then sum, n = sum + w.core - w.best, n + 1 end
    end
    if n > 0 then sum = sum / n; c.tyres = sum < -15 and 'cold' or sum > 14 and 'hot' or 'ready' end
  end
  c.lap, freshLap = freshLap, nil
  return c
end

-- ---------------------------------------------------------------- main loop

local started = false
local buttons = {
  hide = ac.ControlButton('egt3.driver/Hide or show the HUD'),
  preset = ac.ControlButton('egt3.driver/Next layout'),
  fuel = ac.ControlButton('egt3.driver/Set pit fuel'),
}

--- Puts the litres needed to finish into the game's own pit menu.
local function setPitFuel()
  if not V.fuel.add then post('Not enough laps yet to work out the fuel', 'info') return end
  for _, s in ipairs(ac.getPitstopSpinners() or {}) do
    if s.type == 'fuel' and not s.readOnly then
      local litres = math.max(s.min, math.min(s.max, math.ceil(V.fuel.add)))
      if ac.setPitstopSpinnerValue(s.name, litres) then post(string.format('Pit menu set to %d L', litres), 'green') return end
    end
  end
  post('The pit menu can not be changed here', 'yellow')
end

local function nextPreset()
  for k, name in ipairs(LAYOUT.presetNames) do
    if name == cfg.preset then cfg.preset, cfg.auto = LAYOUT.presetNames[k % #LAYOUT.presetNames + 1], false break end
  end
  post('Layout: ' .. cfg.preset, 'info', 2)
end

local function start()
  started = true
  V.track = buildTrack()
  laps.ever = loadLap(myFile)
  V.everBest = laps.ever and laps.ever.ms
  try("friends' laps", scanFriends)
  chooseReference()
  if cfg.spotter then VOICE.preload() end
end

local function live() return not sim.isReplayActive and not sim.isReplayOnlyMode end

function script.update(dt)
  try('update', function()
    if not started then start() end
    if buttons.hide:pressed() then cfg.enabled = not cfg.enabled end
    if buttons.preset:pressed() then nextPreset() end
    if buttons.fuel:pressed() then setPitFuel() end
    if sim.currentSessionIndex ~= sessionIndex then sessionIndex = sim.currentSessionIndex; resetSession() end
    if sim.isPaused or not live() then return end
    V.clock = V.clock + dt
    acc.names = acc.names + dt
    if acc.names > 3 then acc.names = 0; for i = 0, sim.carsCount - 1 do names[i] = ac.getDriverName(i) or '' end end

    readMe(); readLap(); readPit(dt); readG(dt); readClose()
    acc.trace = acc.trace + dt
    if acc.trace >= 1 / 30 then
      acc.trace = 0
      V.trace[#V.trace + 1] = { g = me.gas, b = me.brake }
      if #V.trace > 120 then table.remove(V.trace, 1) end
    end
    local say = spotter:update(dt, V.me.len, V.close)
    V.spotL, V.spotR = spotter.left, spotter.right
    VOICE.volume = cfg.volume
    if say and cfg.spotter and me.speedKmh > 40 then VOICE.spot(say) end

    acc.slow = acc.slow + dt
    if acc.slow >= 0.1 then
      slowTick()
      for _, m in ipairs(engineer:update(acc.slow, engineerView())) do
        post(m.text, m.kind)
        if m.voice and cfg.engineer then VOICE.say(m.voice) end
      end
      acc.slow = 0
    end
    VOICE.update(dt)
    if messages[1] then
      messages[1].left = messages[1].left - dt
      if messages[1].left <= 0 then table.remove(messages, 1) end
    end
    V.message = messages[1]
  end)
end

ac.onSessionStart(function() try('new session', resetSession) end)

-- ---------------------------------------------------------------- drawing

local function area()
  local size = ac.getUI().windowSize
  return LAYOUT.area(size.x, size.y, cfg.wide)
end

local function edit(ax, ay, aw, ah)
  local mouse = ui.mouseLocalPos()
  local r = windowRect
  local overWindow = r and V.clock2 - r.at < 0.3 and mouse.x >= r.x and mouse.x <= r.x + r.w and mouse.y >= r.y and mouse.y <= r.y + r.h
  if not ui.mouseDown() then
    if dragging then dragging = nil; saveLayout() end
  elseif ui.mouseClicked() and not overWindow then
    for k = #LAYOUT.widgets, 1, -1 do
      local w = LAYOUT.widgets[k]
      local p = layout()[w.id]
      if p then
        local x, y, s = LAYOUT.place(w.id, p, ax, ay, aw, ah, cfg.size)
        if mouse.x >= x and mouse.x <= x + w.w * s and mouse.y >= y and mouse.y <= y + w.h * s then
          dragging = { id = w.id, dx = mouse.x - x, dy = mouse.y - y }
          break
        end
      end
    end
  end
  if dragging and layout()[dragging.id] then
    LAYOUT.unplace(dragging.id, layout()[dragging.id], mouse.x - dragging.dx, mouse.y - dragging.dy, ax, ay, aw, ah, cfg.size)
    ui.captureMouse()
  end
end

function drawHud(dt)
  V.clock2 = (V.clock2 or 0) + (dt or 0.016)
  if not started or not cfg.enabled and not editing then return end
  if not editing and (sim.isInMainMenu or ac.getUI().appsHidden or not live() and not cfg.replay) then return end
  local ax, ay, aw, ah = area()
  if editing then try('editing', edit, ax, ay, aw, ah) end
  G.opacity = cfg.opacity
  for _, w in ipairs(LAYOUT.widgets) do
    local p = layout()[w.id]
    if p then
      local x, y, s = LAYOUT.place(w.id, p, ax, ay, aw, ah, cfg.size)
      G.begin(x, y, s)
      local shown = true
      if V.me.gas and V.sessionName ~= '' then try(w.name, function() shown = W[w.id](V, cfg) ~= false end) else shown = false end
      if editing then
        G.begin(x, y, s)
        if not shown then G.panel(w.w, w.h); G.text(w.name, 20, 0, 0, w.w, w.h, 'c', G.C.dim, 'bold') end
        G.frame(0, 0, w.w, w.h, G.C.accent, 6, dragging and dragging.id == w.id and 4 or 2)
      end
    end
  end
end

-- ---------------------------------------------------------------- settings window

local function check(text, key, hint)
  if ui.checkbox(text, cfg[key]) then cfg[key] = not cfg[key] end
  if hint and ui.itemHovered() then ui.setTooltip(hint) end
end
local function slide(id, key, lo, hi, format, scale)
  ui.setNextItemWidth(ui.availableSpaceX())
  local v, changed = ui.slider('##' .. id, cfg[key] * (scale or 1), lo, hi, format)
  if changed then cfg[key] = v / (scale or 1) end
end

local function tabWidgets()
  ui.setNextItemWidth(200)
  ui.combo('Layout', cfg.preset, ui.ComboFlags.None, function()
    for _, name in ipairs(LAYOUT.presetNames) do
      if ui.selectable(name, name == cfg.preset) then cfg.preset, cfg.auto = name, false end
    end
  end)
  check('Pick the layout by session', 'auto', 'Qualifying layout in practice and qualifying, Race layout in the race')
  if ui.button(editing and 'Done moving' or 'Move widgets', vec2(150, 0)) then editing = not editing end
  ui.sameLine()
  if ui.button('Reset this layout', vec2(150, 0)) then layouts[cfg.preset] = LAYOUT.fromPreset(cfg.preset); saveLayout() end
  if editing then ui.textColored('Drag the orange boxes on the screen.', G.C.accent) end
  ui.separator()
  for _, w in ipairs(LAYOUT.widgets) do
    local p = layout()[w.id]
    if ui.checkbox(w.name, p ~= nil) then
      if p then layout()[w.id] = nil
      else
        local d = nil
        for _, name in ipairs(LAYOUT.presetNames) do d = d or LAYOUT.presets[name][w.id] end
        layout()[w.id] = { x = d and d[1] or 0.5, y = d and d[2] or 0.4, s = 1 }
      end
      saveLayout()
    end
    if ui.itemHovered() then ui.setTooltip(w.about) end
    p = layout()[w.id]
    if p then
      ui.sameLine(190)
      ui.setNextItemWidth(ui.availableSpaceX())
      local v, changed = ui.slider('##size' .. w.id, p.s * 100, 50, 200, 'Size: %.0f%%')
      if changed then p.s = v / 100; saveLayout() end
    end
  end
end

local function tabLook()
  check('Show the HUD', 'enabled')
  slide('all', 'size', 50, 200, 'Size of everything: %.0f%%', 100)
  slide('opacity', 'opacity', 20, 100, 'Background: %.0f%%', 100)
  check('Miles, Fahrenheit and gallons', 'imperial')
  check('Use all three screens', 'wide', 'Off: on triple screens everything stays on the middle one')
  check('Show during replays', 'replay', 'The numbers stay as they were when you stopped driving')
  ui.separator()
  ui.text('Buttons (keyboard, wheel or gamepad)')
  for _, b in ipairs({ { 'Hide or show the HUD', 'hide' }, { 'Next layout', 'preset' }, { 'Put the fuel I need in the pit menu', 'fuel' } }) do
    buttons[b[2]]:control(vec2(150, 0)); ui.sameLine(); ui.text(b[1])
  end
end

local function tabSound()
  check('Spotter: says when a car is beside you', 'spotter')
  check('Race engineer: speaks', 'engineer', 'Fuel, flags, penalties, tyres, damage, last lap')
  check('Race engineer: messages on the screen', 'messages')
  slide('volume', 'volume', 0, 100, 'Volume: %.0f%%', 100)
  if ui.button('Radio check', vec2(150, 0)) then VOICE.volume = cfg.volume; VOICE.spot('test') end
end

local function tabRace()
  ui.text('Compare my laps with')
  for _, r in ipairs(REFERENCES) do
    if ui.selectable(r[2], cfg.reference == r[1]) then cfg.reference = r[1]; chooseReference() end
  end
  if cfg.reference == 'friend' then
    ui.setNextItemWidth(ui.availableSpaceX())
    ui.combo('##friend', cfg.friend ~= '' and cfg.friend or 'Pick a lap', ui.ComboFlags.None, function()
      for _, f in ipairs(friends) do
        if ui.selectable(f, f == cfg.friend) then cfg.friend = f; laps.friend = loadLap(friendDir .. '/' .. f); chooseReference() end
      end
    end)
    if #friends == 0 then ui.textWrapped("No laps for this track yet. Put your friend's file in the friends folder, then press Look again.") end
    if ui.button('Look again', vec2(150, 0)) then try("friends' laps", scanFriends); chooseReference() end
  end
  if ui.button('Open my laps folder', vec2(150, 0)) then io.createDir(friendDir); os.openInExplorer(lapDir) end
  if ui.itemHovered() then ui.setTooltip('Your best lap for each track and car. Send the file to a friend to share it.') end
  ui.separator()
  ui.text('Fuel')
  slide('reserve', 'reserve', 0, 3, 'Spare fuel: %.1f laps')
  slide('pitloss', 'pitLoss', 5, 120, 'A pit stop costs: %.0f s')
  ui.textWrapped('The pit stop time corrects itself after each stop you make in a race.')
end

function windowMain(dt)
  local p, s = ui.windowPos(), ui.windowSize()
  windowRect = { x = p.x, y = p.y, w = s.x, h = s.y, at = V.clock2 or 0 }
  local ok = try('settings', function()
    ui.tabBar('tabs', function()
      ui.tabItem('Widgets', tabWidgets)
      ui.tabItem('Look and buttons', tabLook)
      ui.tabItem('Sound', tabSound)
      ui.tabItem('Laps and fuel', tabRace)
    end)
  end)
  if lastError ~= '' then ui.separator(); ui.textColored('Problem: ' .. lastError, G.C.red) end
  ui.separator()
  ui.textColored('eGT3 Driver ' .. VERSION, G.C.dim)
end
