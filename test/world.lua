-- A pretend Assetto Corsa: enough of CSP's API to run the real app, plus cars that drive a race.
-- Reading a field or calling a function that isn't here is an error, so typos don't pass.
local M = {}
local function strict(name, t)
  return setmetatable(t, { __index = function(_, k) error(name .. ' has no "' .. tostring(k) .. '"', 2) end })
end
local V3 = {}
V3.__index = V3
function vec3(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, V3) end
function vec2(x, y) return { x = x or 0, y = y or 0 } end
function rgbm(r, g, b, a) return { r = r, g = g, b = b, mult = a } end
local function list0(t) -- CSP lists start at 0; # gives the count
  local o = newproxy(true)
  local mt = getmetatable(o)
  mt.__index = function(_, k) return t[k + 1] end
  mt.__len = function() return #t end
  return o
end

-- ---------------------------------------------------------------- the track

local L = 4000
local function shape(p)
  local a = p * 2 * math.pi
  local r = 420 + 130 * math.sin(2 * a + 0.4) + 75 * math.cos(3 * a) + 40 * math.sin(5 * a + 1)
  return math.cos(a) * r * 1.35, math.sin(a) * r
end
local spline = {}
do
  local n, d, px, pz = 4000, { 0 }, shape(0)
  local xs, zs = { px }, { pz }
  for k = 1, n do
    local x, z = shape(k / n)
    d[k + 1] = d[k] + math.sqrt((x - px) ^ 2 + (z - pz) ^ 2); xs[k + 1], zs[k + 1] = x, z; px, pz = x, z
  end
  local k = 1
  for i = 0, 1000 do
    local want = d[n + 1] * i / 1000
    while k < n and d[k + 1] < want do k = k + 1 end
    local f = (want - d[k]) / (d[k + 1] - d[k])
    spline[i] = { xs[k] + (xs[k + 1] - xs[k]) * f, zs[k] + (zs[k + 1] - zs[k]) * f }
  end
end
local function at(p, side)
  p = p % 1
  local x = p * 1000
  local i = math.min(999, math.floor(x))
  local a, b = spline[i], spline[i + 1]
  local f, dx, dz = x - i, b[1] - a[1], b[2] - a[2]
  local d = math.sqrt(dx * dx + dz * dz)
  dx, dz = dx / d, dz / d
  side = side or 0
  return vec3(a[1] + (b[1] - a[1]) * f - dz * side, 0, a[2] + (b[2] - a[2]) * f + dx * side), vec3(dx, 0, dz)
end
M.at = at
local CORNERS = { { 0.12, 92 }, { 0.27, 150 }, { 0.41, 74 }, { 0.58, 128 }, { 0.72, 105 }, { 0.9, 84 } }
local function target(p, c)
  local v = 236
  for k, n in ipairs(CORNERS) do
    local low = n[2] * (c.corner[k] or 1)
    local d = (p - n[1] + 0.5) % 1 - 0.5
    local w = d < 0 and 0.035 or 0.07
    if math.abs(d) < w then v = math.min(v, low + (236 - low) * math.abs(d) / w) end
  end
  return v * c.skill
end

-- ---------------------------------------------------------------- game state

local NAMES = { 'Alex Morgan', 'Bruno Keller', 'Chiara Rossi', 'Dmitri Volkov', 'Emil Lindqvist', 'Farah Haddad', 'Goran Petrov', 'Hana Sato',
  'Ivan Moreau', 'Jonas Weber', 'Kofi Mensah', 'Lucia Ortega', 'Marek Nowak', 'Nina Bauer', 'Oscar Dahl', 'Pedro Alves' }

function M.new(opt)
  opt = opt or {}
  local w = { cars = {}, files = opt.files or {}, spoken = {}, calls = {}, logs = {}, windows = {}, fuelSet = nil }
  local race = opt.type == 3
  local sim = { trackLengthM = L, lapSplits = list0(opt.splits or { 0, 0.33, 0.67 }), isTrackOpen = false, raceSessionType = opt.type or 1,
    currentSessionIndex = 0, isSessionStarted = false, isSessionFinished = false, currentSessionTime = 0, sessionTimeLeft = opt.minutes and opt.minutes * 60000 or 0,
    fuelConsumptionRate = opt.fuelRate or 1, carsCount = opt.cars or 12, isPaused = false, isInMainMenu = false, isReplayActive = false, isReplayOnlyMode = false,
    raceFlagType = race and 1 or 0, raceFlagCause = -1, pitsSpeedLimit = 80, speedLimitKmh = 80, ambientTemperature = 24, roadTemperature = 33, rainIntensity = 0, rainWetness = 0, time = 0 }
  w.sim = strict('sim', sim)
  local session = strict('session', { laps = opt.laps or 0, isTimedRace = opt.minutes ~= nil, hasAdditionalLap = false, type = opt.type or 1 })
  for i = 0, sim.carsCount - 1 do
    local wheels = {}
    for k = 0, 3 do
      wheels[k] = strict('wheel', { tyreCoreTemperature = 55, tyreInsideTemperature = 55, tyreMiddleTemperature = 55, tyreOutsideTemperature = 55,
        tyreOptimumTemperature = 85, tyrePressure = 24.5, tyreWear = 0, isBlown = false, brakeTemperature = 300, suspensionDamage = 0 })
    end
    local c = { index = i, isConnected = true, isActive = true, speedKmh = 0, rpm = 1000, rpmLimiter = 7500, gear = 1, gas = 0, brake = 0, clutch = 1, steer = 0, steerLock = 450,
      lapTimeMs = 0, previousLapTimeMs = 0, bestLapTimeMs = 0, lapCount = 0, racePosition = i + 1, splinePosition = 0, isInPitlane = false, isInPit = false,
      isLapValid = true, isLastLapValid = true, currentSplits = list0({}), lastSplits = list0({}), physicsAvailable = i == 0, fuel = opt.fuel or 40, maxFuel = 104, fuelPerLap = 0,
      aabbSize = vec3(2, 1.2, 4.6), position = vec3(), look = vec3(0, 0, 1), side = vec3(1, 0, 0), acceleration = vec3(), damage = { [0] = 0, 0, 0, 0, 0 }, engineLifeLeft = 1000, gearboxDamage = 0,
      tractionControlModes = 11, tractionControlMode = 4, tractionControlInAction = false, absModes = 11, absMode = 3, absInAction = false, brakeBias = 0.565,
      manualPitsSpeedLimiterEnabled = false, speedLimiterInAction = false, kersPresent = false, kersCharge = 0, drsPresent = false, drsAvailable = false, drsActive = false,
      ffbFinal = 0.4, currentPenaltyType = 0, wheels = wheels }
    -- d = metres driven since the start line, side = metres off the line, skill = how quick
    w.cars[i] = { state = strict('car', c), d = race and -10 - i * 9 or -300 - i * 220, skill = 1 - i * 0.0035, corner = {}, side = race and (i % 2 == 0 and -2 or 2) or 0,
      start = race and 0 or nil, splits = {}, t = 0, v = 0, secAt = 0, sec = 0, used = 2.9 }
  end
  w.me = w.cars[0]

  local callbacks = {}
  local MP = {}
  MP.__index = MP
  function MP:setAutoPlay() return self end
  function MP:setSource(s) self.src = s; return self end
  function MP:setVolume(v) self.vol = v; return self end
  function MP:setCurrentTime() return self end
  function MP:play() w.spoken[#w.spoken + 1] = { at = sim.time / 1000, id = self.src:match('([^/]+)%.wav$'), vol = self.vol } return self end
  function MP:pause() return self end

  ac = strict('ac', { getSim = function() return w.sim end, getCar = function(i) return w.cars[i] and w.cars[i].state end, log = function(s) w.logs[#w.logs + 1] = s end,
    storage = function(t, prefix) if prefix then return t end for k, v in pairs(opt.cfg or {}) do t[k] = v end w.cfg = t return t end, getSession = function() return session end,
    getUI = function() return { windowSize = w.screen, appsHidden = w.hidden or false } end, getDriverName = function(i) return NAMES[i + 1] end, getCarID = function() return 'demo_gt3' end,
    getTrackFullID = function() return 'demo-ring' end, getFolder = function(id) return id == 1024 and '/app' or '/state' end, hasTrackSpline = function() return opt.noSpline ~= true end,
    trackProgressToWorldCoordinate = function(p) return (at(p)) end, onSessionStart = function(f) callbacks.session = f end,
    getTrackSectorName = function(p) return p > 0.38 and p < 0.45 and 'Hairpin' or '' end, FolderID = { ScriptOrigin = 1024, ScriptConfig = 1025 },
    ControlButton = function(id) return { pressed = function() local b = w.press == id; if b then w.press = nil end return b end, control = function() end } end,
    getPitstopSpinners = function() return { { name = 'FUEL', type = 'fuel', min = 0, max = 104, readOnly = false } } end,
    setPitstopSpinnerValue = function(n, v) w.fuelSet = v return true end,
    SessionType = { Practice = 1, Qualify = 2, Race = 3, Hotlap = 4, TimeAttack = 5, Drift = 6, Drag = 7 },
    FlagType = { Caution = 2, FasterCar = 12 }, PenaltyType = { None = 0, MandatoryPits = 1, TeleportToPits = 2, SlowDown = 3, BlackFlag = 4 } })
  io = strict('io', { load = function(f) return w.files[f] end, save = function(f, s) w.files[f] = s return true end, createDir = function() return true end,
    scanDir = function(d) local o = {} for f in pairs(w.files) do if f:sub(1, #d + 1) == d .. '/' then o[#o + 1] = f:sub(#d + 2) end end return o end })
  JSON = { stringify = py_stringify, parse = py_parse }
  script = {}

  -- drawing: every call is kept, so a frame can be drawn elsewhere and looked at
  local fontStack, path = {}, {}
  local function add(kind, ...) if w.record then w.calls[#w.calls + 1] = { kind, ... } end end
  local function num(...) for _, v in ipairs({ ... }) do if type(v) ~= 'number' or v ~= v or math.abs(v) == math.huge then error('not a usable number: ' .. tostring(v), 3) end end end
  local function col(c) if type(c) ~= 'table' or not c.mult then error('not a colour', 3) end return { c.r, c.g, c.b, c.mult } end
  local mouse = { x = -1, y = -1, down = false, clicked = false }
  w.mouse = mouse
  local U = { DWriteFont = function(n) return n end, pushDWriteFont = function(f) fontStack[#fontStack + 1] = f end, popDWriteFont = function() fontStack[#fontStack] = nil end,
    dwriteDrawTextClipped = function(s, size, a, b, ha, va, _, c)
      if type(s) ~= 'string' or not fontStack[1] then error('text without a string or font', 2) end
      num(size, a.x, a.y, b.x, b.y); add('text', s, size, a.x, a.y, b.x, b.y, ha, col(c), fontStack[#fontStack]) end,
    measureDWriteText = function(s, size) return vec2(#s * size * 0.45, size) end,
    drawRectFilled = function(a, b, c, r) num(a.x, a.y, b.x, b.y, r); add('fill', a.x, a.y, b.x, b.y, col(c), r) end,
    drawRect = function(a, b, c, r, _, t) num(a.x, a.y, b.x, b.y, r, t); add('box', a.x, a.y, b.x, b.y, col(c), r, t) end,
    drawLine = function(a, b, c, t) num(a.x, a.y, b.x, b.y, t); add('path', { a.x, a.y, b.x, b.y }, col(c), false, t) end,
    drawCircleFilled = function(a, r, c) num(a.x, a.y, r); add('disc', a.x, a.y, r, col(c)) end, drawCircle = function(a, r, c, _, t) num(a.x, a.y, r, t); add('ring', a.x, a.y, r, col(c), t) end,
    drawTriangleFilled = function(a, b, c, k) add('poly', { a.x, a.y, b.x, b.y, c.x, c.y }, col(k)) end,
    pathLineTo = function(a) num(a.x, a.y); path[#path + 1] = a.x; path[#path + 1] = a.y end, pathStroke = function(c, closed, t) add('path', path, col(c), closed, t); path = {} end,
    pathFillConvex = function(c) add('poly', path, col(c)); path = {} end, MediaPlayer = function() if opt.noAudio then error('no Media Foundation') end return setmetatable({}, MP) end,
    mouseLocalPos = function() return vec2(mouse.x, mouse.y) end, mouseDown = function() return mouse.down end, mouseClicked = function() local c = mouse.clicked; mouse.clicked = false; return c end,
    captureMouse = function() w.captured = true end, windowPos = function() return vec2(0, 0) end, windowSize = function() return vec2(440, 560) end, availableSpaceX = function() return 400 end, ComboFlags = { None = 0 },
    checkbox = function(l) w.controls[#w.controls + 1] = l; return w.click == l end, slider = function(l, v) w.controls[#w.controls + 1] = l; if w.slide and w.slide[1] == l then return w.slide[2], true end return v, false end,
    button = function(l) w.controls[#w.controls + 1] = l; return w.click == l end, selectable = function(l) w.controls[#w.controls + 1] = l; return w.click == l end, combo = function(l, p, _, f) f() end, tabBar = function(_, f) f() end,
    tabItem = function(_, f) f() end, setNextItemWidth = function() end, sameLine = function() end, separator = function() end, text = function() end, textColored = function(s) if s:find('Problem') then w.problem = s end end,
    textWrapped = function() end, itemHovered = function() return true end, setTooltip = function() end }
  ui = strict('ui', U)
  os = strict('os', { openInExplorer = function() end })
  w.screen = vec2(1920, 1080)
  w.controls = {}

  function w.load() dofile(APP .. '/EGT3-Driver.lua') end
  function w.frame(name) w.record, w.calls = true, {}; drawHud(1 / 60); w.record = false; return w.calls end
  function w.window(click, slide) w.click, w.slide, w.controls = click, slide, {}; windowMain(1 / 60); w.click, w.slide = nil, nil end
  function w.newSession(kind) sim.raceSessionType = kind; sim.currentSessionIndex = sim.currentSessionIndex + 1; if callbacks.session then callbacks.session(sim.currentSessionIndex, false) end end

  -- ---------------------------------------------------------------- driving

  function w.step(dt)
    sim.time = sim.time + dt * 1000
    sim.currentSessionTime = sim.currentSessionTime + dt * 1000
    if sim.sessionTimeLeft > 0 then sim.sessionTimeLeft = math.max(0, sim.sessionTimeLeft - dt * 1000) end
    sim.isSessionStarted = not race or sim.currentSessionTime > 3000
    for i = 0, sim.carsCount - 1 do
      local c, s = w.cars[i], w.cars[i].state
      if sim.isSessionStarted and not c.frozen then
        local p = c.d / L % 1
        local want = c.pace or target(p, c)
        local v0 = c.v
        if c.v < want then c.v = math.min(want, c.v + 45 * dt) else c.v = math.max(want, c.v - 140 * dt) end
        s.gas, s.brake = c.v >= v0 and (c.v < 230 and 1 or 0.7) or 0, c.v < v0 and math.min(1, (v0 - c.v) / dt / 130) or 0
        local lap0 = math.floor(c.d / L)
        c.d, c.t = c.d + c.v / 3.6 * dt, c.t + dt
        local p1 = c.d / L % 1
        if math.floor(c.d / L) == lap0 then
          for k = c.sec + 1, #sim.lapSplits - 1 do
            if p1 >= sim.lapSplits[k] and lap0 >= 0 then c.splits[k] = math.floor((c.t - c.secAt) * 1000); c.secAt, c.sec = c.t, k; s.currentSplits = list0(c.splits) end
          end
        else
          local over = p1 * L / (c.v / 3.6)
          local ms = math.floor((c.t - over) * 1000)
          if lap0 >= 0 then
            c.splits[#sim.lapSplits] = math.floor((c.t - over - c.secAt) * 1000)
            c.late = { at = sim.time + (opt.late or 0), splits = list0(c.splits), ms = ms }
            c.judge = sim.time + (opt.late or 0) + 200                       -- like the game: "does it count" follows a little later
            c.was = s.isLapValid
            if s.isLapValid and (s.bestLapTimeMs == 0 or ms < s.bestLapTimeMs) then s.bestLapTimeMs = ms end
          end
          c.t, c.secAt, c.sec, c.splits = over, 0, 0, {}
          s.currentSplits, s.isLapValid = list0({}), true
          
        end
        if c.late and sim.time >= c.late.at then s.lastSplits, s.previousLapTimeMs, s.lapCount, c.late = c.late.splits, c.late.ms, s.lapCount + 1, nil end
        if c.judge and sim.time >= c.judge then s.isLastLapValid = c.was; c.judge = nil end
        s.fuel = math.max(0, s.fuel - c.used * c.v / 3.6 * dt / L * (sim.fuelConsumptionRate > 0 and 1 or 0))
        local k = math.min(1, dt / 25)
        for q = 0, 3 do
          local wh = s.wheels[q]
          local hot = 85 + (q % 2 == 0 and 5 or -3) + (c.heat or 0)
          wh.tyreCoreTemperature = wh.tyreCoreTemperature + (hot - wh.tyreCoreTemperature) * k
          wh.tyreInsideTemperature, wh.tyreMiddleTemperature, wh.tyreOutsideTemperature = wh.tyreCoreTemperature + 7, wh.tyreCoreTemperature + 1, wh.tyreCoreTemperature - 6
          wh.tyreWear = wh.tyreWear + dt / 9000
          wh.brakeTemperature = 380 + s.brake * 260
        end
      elseif c.frozen then c.v = 0 end
      s.speedKmh = c.v
      s.splinePosition, s.lapTimeMs = (c.d / L + (opt.offset or 0)) % 1, math.floor(c.t * 1000)
      local look
      s.position, look = at(c.d / L, c.side)
      s.look = c.angle and vec3(look.x * math.cos(c.angle) - look.z * math.sin(c.angle), 0, look.x * math.sin(c.angle) + look.z * math.cos(c.angle)) or look
      s.gear = math.min(6, math.max(1, math.floor(c.v / 40) + 1))
      s.rpm = 3500 + (c.v % 40) / 40 * 4000
      s.acceleration = vec3(1.1, 0, s.brake > 0 and -1.4 or 0.5)
    end
    if race then
      local order = {}
      for i = 0, sim.carsCount - 1 do order[#order + 1] = w.cars[i] end
      table.sort(order, function(a, b) return a.d > b.d end)
      for k, c in ipairs(order) do c.state.racePosition = k end
    end
  end
  function w.run(seconds, dt, each)
    dt = dt or 1 / 60
    for _ = 1, math.floor(seconds / dt) do
      w.step(dt)
      script.update(dt)
      if each then each() end
    end
  end
  function w.untilLap(n, limit, dt, each)
    local t = 0
    while w.me.state.lapCount < n and t < (limit or 400) do w.run(0.5, dt, each); t = t + 0.5 end
    w.run(1, dt, each)
    return w.me.state.lapCount >= n
  end
  function w.said(id) local n = 0 for _, s in ipairs(w.spoken) do if s.id == id then n = n + 1 end end return n end
  --- Finds text in a drawn frame.
  function w.has(frame, pattern) for _, c in ipairs(frame) do if c[1] == 'text' and c[2]:find(pattern) then return c[2] end end return nil end
  function w.texts(frame) local o = {} for _, c in ipairs(frame) do if c[1] == 'text' then o[#o + 1] = c[2] end end return table.concat(o, ' | ') end
  return w
end
return M
