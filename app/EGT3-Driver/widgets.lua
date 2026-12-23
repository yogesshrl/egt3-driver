-- The widgets. Each draws into its own box from V (what is going on now, built in EGT3-Driver.lua).
-- Returning false means there is nothing to show.
local G, F = require('draw'), require('format')
local C = G.C
local W = {}

local function label(s, x, y, w, align) G.text(s, 13, x, y, w, 16, align or 'l', C.dim, 'semi') end
local function gapText(gap, laps)
  if laps then return string.format('+%d L', laps) end
  return gap and string.format('%.1f', math.abs(gap)) or '-'
end
local function deltaColor(d) return math.abs(d) < 0.005 and C.text or d < 0 and C.green or C.red end

-- ---------------------------------------------------------------- dash

function W.dash(V, cfg)
  local me = V.me
  G.panel(460, 150)
  local lim = me.rpmLimiter > 0 and me.rpmLimiter or me.rpmTop
  local k = lim > 0 and me.rpm / lim or 0
  local flash = k > 0.975 and V.clock % 0.12 < 0.06
  for i = 1, 14 do
    local on = k >= 0.80 + (i - 1) * 0.0125
    local c = i <= 5 and C.green or i <= 10 and C.yellow or C.red
    if flash then c = C.blue end
    G.rect(12 + (i - 1) * 31.3, 10, 28, 10, (on or flash) and c or C.track, 2)
  end
  local gear = me.gear < 0 and 'R' or me.gear == 0 and 'N' or tostring(me.gear)
  G.text(gear, 84, 180, 24, 100, 86, 'c', k > 0.975 and C.red or C.text, 'num')
  G.text(tostring(F.speed(me.speed, cfg.imperial)), 46, 24, 28, 140, 50, 'l', C.text, 'num')
  label(cfg.imperial and 'mph' or 'km/h', 24, 78, 60)
  G.text(string.format('%d', math.floor(me.rpm / 10 + 0.5) * 10), 24, 330, 32, 106, 28, 'r', C.text, 'num')
  label('rpm', 330, 58, 106, 'r')
  local cells = {}
  if me.physics then
    if me.tcModes > 0 then cells[#cells + 1] = { 'TC', me.tc == 0 and 'OFF' or tostring(me.tc), me.tcOn } end
    if me.absModes > 0 then cells[#cells + 1] = { 'ABS', me.abs == 0 and 'OFF' or tostring(me.abs), me.absOn } end
    cells[#cells + 1] = { 'BIAS', string.format('%.1f', me.bias * 100) }
    if me.ersPresent then cells[#cells + 1] = { 'ERS', string.format('%d%%', me.ers * 100) } end
    if me.drsPresent then cells[#cells + 1] = { 'DRS', me.drsOn and 'ON' or me.drsReady and 'READY' or '-', me.drsOn, C.green } end
    cells[#cells + 1] = { cfg.imperial and 'FUEL gal' or 'FUEL L', F.fuel(me.fuel, cfg.imperial) }
  end
  local n = math.max(1, #cells)
  local w = (460 - 24 - (n - 1) * 6) / n
  for i, cell in ipairs(cells) do
    local x = 12 + (i - 1) * (w + 6)
    G.rect(x, 108, w, 34, cell[3] and (cell[4] or C.accent) or C.row, 4)
    G.text(cell[1], 13, x + 7, 108, w - 14, 34, 'l', cell[3] and C.dark or C.dim, 'semi')
    G.text(cell[2], 18, x + 7, 108, w - 14, 34, 'r', cell[3] and C.dark or C.text, 'num')
  end
  if me.limiter then
    G.rect(12, 84, 160, 20, V.clock % 0.6 < 0.4 and C.yellow or C.row, 3)
    G.text('PIT LIMITER', 14, 12, 84, 160, 20, 'c', V.clock % 0.6 < 0.4 and C.dark or C.text, 'bold')
  end
end

-- ---------------------------------------------------------------- delta

function W.delta(V)
  G.panel(420, 78)
  local d = V.delta
  if d and math.abs(d) < 0.005 then d = 0 end
  G.rect(14, 12, 392, 12, C.track, 3)
  if d then
    local k = math.max(-1, math.min(1, d / 1.0))
    if k < 0 then G.rect(210 + k * 196, 12, -k * 196, 12, C.green, 3) else G.rect(210, 12, k * 196, 12, C.red, 3) end
  end
  G.rect(209, 9, 2, 18, C.text)
  G.text(d and F.signed(d) or '-.--', 34, 135, 30, 150, 44, 'c', d and deltaColor(d) or C.dim, 'num')
  label('LAP ON COURSE FOR', 14, 34, 130)
  G.text(F.lap(V.predicted), 20, 14, 50, 130, 22, 'l', C.text, 'num')
  label(V.refName or 'NO REFERENCE YET', 276, 34, 130, 'r')
  G.text(V.ref and F.lap(V.ref.ms) or '-:--.---', 20, 276, 50, 130, 22, 'r', C.text, 'num')
end

-- ---------------------------------------------------------------- relative and standings

local function tag(text, x, y, bg, fg) G.rect(x, y, 34, 20, bg, 3); G.text(text, 14, x, y, 34, 20, 'c', fg, 'num') end

function W.relative(V, cfg)
  G.panel(400, 252)
  local rows, at = V.relative, 1
  for k, r in ipairs(rows) do if r.me then at = k end end
  local side = 4
  for slot = -side, side do
    local r = rows[at + slot]
    local y = 7 + (slot + side) * 26.6
    if r then
      local c = r.car
      G.rect(6, y, 388, 25, r.me and C.me or C.row, 3)
      if V.race or c.best > 0 then tag(tostring(c.place or c.pos), 10, y + 2.5, r.me and C.accent or C.track, r.me and C.dark or C.text) end
      -- lapping you: they are faster and get by; lapped by you: they should let you by
      local col = r.me and C.text or c.pit and C.dim or r.laps > 0 and C.red or r.laps < 0 and C.blue or C.text
      G.text(F.name(c.name), 18, 52, y, 200, 25, 'l', col, 'semi')
      if c.pit then G.rect(258, y + 4, 34, 17, C.track, 3); G.text('PIT', 13, 258, y + 4, 34, 17, 'c', C.dim, 'bold')
      elseif r.laps ~= 0 and not r.me then G.text(string.format('%+d L', r.laps), 14, 248, y, 50, 25, 'r', col, 'semi') end
      if not r.me then G.text(F.signed(-r.gap, 1), 19, 300, y, 86, 25, 'r', col, 'num') end
    end
  end
end

function W.standings(V)
  G.panel(380, 348)
  local list = V.standings
  local mine = 1
  for k, r in ipairs(list) do if r.car.i == 0 then mine = k end end
  local max, show = 12, {}
  if #list <= max then for k = 1, #list do show[k] = k end
  else
    for k = 1, 3 do show[k] = k end
    local from = math.max(4, math.min(#list - (max - 4), mine - 4))
    for k = from, from + max - 4 do show[#show + 1] = k end
  end
  label(V.race and 'RACE' or 'BEST LAPS', 12, 8, 160)
  label(V.race and 'GAP TO LEADER' or 'BEST', 150, 8, 146, 'r')
  label(V.race and 'NEXT' or 'GAP', 300, 8, 68, 'r')
  local y = 28
  for n, k in ipairs(show) do
    local r = list[k]
    local c, me = r.car, r.car.i == 0
    if n == 4 and k > 4 then G.rect(12, y - 1, 356, 1, C.accent) end
    G.rect(6, y, 368, 24.5, me and C.me or C.row, 3)
    tag(tostring(k), 10, y + 2.2, me and C.accent or C.track, me and C.dark or C.text)
    G.text(F.name(c.name), 18, 52, y, 140, 24.5, 'l', c.pit and C.dim or C.text, 'semi')
    if c.pit then G.text('PIT', 13, 184, y, 34, 24.5, 'r', C.dim, 'bold') end
    if V.race then
      G.text(k == 1 and 'LEADER' or gapText(r.gap, r.gapLaps), 17, 216, y, 80, 24.5, 'r', C.text, 'num')
      G.text(k == 1 and '' or gapText(r.int, r.intLaps), 17, 300, y, 68, 24.5, 'r', C.dim, 'num')
    else
      G.text(F.lap(c.best), 17, 206, y, 90, 24.5, 'r', k == 1 and c.best > 0 and C.purple or C.text, 'num')
      G.text(r.gap and '+' .. string.format('%.2f', r.gap) or '', 17, 300, y, 68, 24.5, 'r', C.dim, 'num')
    end
    y = y + 26.3
  end
end

-- ---------------------------------------------------------------- fuel

function W.fuel(V, cfg)
  G.panel(260, 196)
  local f, unit = V.fuel, cfg.imperial and ' gal' or ' L'
  local function row(name, value, y, c)
    G.text(name, 16, 12, y, 130, 22, 'l', C.dim, 'semi')
    G.text(value, 18, 110, y, 138, 22, 'r', c or C.text, 'num')
  end
  label('FUEL', 12, 8, 100)
  G.text(F.fuel(f.fuel, cfg.imperial) .. unit, 26, 90, 6, 158, 30, 'r', C.text, 'num')
  if V.fuelOff then G.text('Fuel use is switched off here', 16, 12, 70, 236, 40, 'c', C.dim, 'semi') return end
  row('Per lap', f.perLap and F.fuel(f.perLap, cfg.imperial) .. unit or 'after 1 lap', 40, not f.perLap and C.dim or nil)
  local short = f.range and f.left and f.range < f.left
  row('Tank lasts', f.range and string.format('%.1f laps', f.range) or '-', 62, (short or f.range and f.range < 2) and C.red or nil)
  row('Still to drive', f.left and string.format('%.1f laps', f.left) or '-', 84)
  if f.add then
    if f.add > 0.05 then
      G.rect(6, 110, 248, 28, G.alpha(C.accent, 0.22), 4)
      G.text('Add at the stop', 16, 14, 110, 130, 28, 'l', C.text, 'semi')
      G.text('+' .. F.fuel(math.ceil(f.add), cfg.imperial) .. unit, 20, 110, 110, 136, 28, 'r', C.accent, 'num')
    else
      G.rect(6, 110, 248, 28, G.alpha(C.green, 0.16), 4)
      G.text('Enough to finish', 16, 14, 110, 150, 28, 'l', C.text, 'semi')
      G.text('+' .. F.fuel(math.max(0, f.spare), cfg.imperial) .. unit, 18, 130, 110, 116, 28, 'r', C.green, 'num')
    end
  end
  if f.save and f.save > f.perLap * 0.75 then     -- less than that isn't saving, it's coasting
    G.text('To skip the stop, use', 15, 12, 142, 170, 22, 'l', C.dim, 'semi')
    G.text(string.format('%.2f', cfg.imperial and f.save * 0.264172 or f.save) .. unit .. ' a lap', 15, 130, 142, 118, 22, 'r', C.yellow, 'semi')
  end
  if V.rejoin then
    local r = V.rejoin
    G.text(string.format('Pit now: back out P%d', r.place), 15, 12, 166, 160, 22, 'l', C.dim, 'semi')
    if r.aheadGap and r.aheadGap < 99 then G.text(string.format('next car %.1f s', r.aheadGap), 15, 150, 166, 98, 22, 'r', C.dim, 'semi') end
  end
end

-- ---------------------------------------------------------------- tyres

--- blue = cold, green = right, red = hot
local function heat(t, best)
  if not best or best <= 0 or t <= 0 then return C.dim end
  local d = t - best
  if d < 0 then return G.mix(C.green, C.blue, (-d - 6) / 22) end
  return G.mix(G.mix(C.green, C.yellow, (d - 6) / 10), C.red, (d - 14) / 14)
end

function W.tyres(V, cfg)
  local me = V.me
  if not me.physics then return false end
  G.panel(260, 262)
  for i = 0, 3 do
    local w = me.wheels[i + 1]
    local left = i % 2 == 0
    local x, y = left and 8 or 134, i < 2 and 8 or 135
    G.rect(x, y, 118, 119, C.row, 4)
    if w.blown then
      G.rect(x, y, 118, 119, C.red, 4)
      G.text('BLOWN', 22, x, y, 118, 119, 'c', C.dark, 'bold')
    else
      -- the three bands of the tread, inside edge towards the car
      local bands = left and { w.outer, w.mid, w.inner } or { w.inner, w.mid, w.outer }
      for b = 1, 3 do G.rect(x + 8 + (b - 1) * 14, y + 8, 12.5, 52, heat(bands[b], w.best), 3) end
      G.text(F.temp(w.core, cfg.imperial), 25, x + 50, y + 6, 62, 30, 'r', heat(w.core, w.best), 'num')
      G.text(string.format('%.1f psi', w.psi), 16, x + 50, y + 36, 62, 22, 'r', C.text, 'semi')
      G.text('Tread', 14, x + 8, y + 66, 50, 18, 'l', C.dim, 'semi')
      local live = math.max(0, 1 - w.wear)
      G.text(string.format('%d%%', math.floor(live * 100 + 0.5)), 16, x + 50, y + 66, 60, 18, 'r', live < 0.6 and C.red or live < 0.8 and C.yellow or C.text, 'num')
      G.rect(x + 8, y + 86, 102, 4, C.track, 2)
      G.rect(x + 8, y + 86, 102 * live, 4, live < 0.6 and C.red or live < 0.8 and C.yellow or C.green, 2)
      if w.brake > 0 then
        G.text('Brake', 14, x + 8, y + 95, 50, 18, 'l', C.dim, 'semi')
        G.text(F.temp(w.brake, cfg.imperial), 16, x + 50, y + 95, 60, 18, 'r', w.brake > 750 and C.red or C.text, 'num')
      end
    end
  end
end

-- ---------------------------------------------------------------- radar

function W.radar(V)
  local near = nil
  for _, o in ipairs(V.close) do
    local d = math.sqrt(o.dx * o.dx + o.dz * o.dz)
    if not near or d < near then near = d end
  end
  if not near or near > 14 then return false end
  local fade = math.min(1, (14 - near) / 4)
  local cx, cy, m = 95, 115, 9.5
  G.rect(0, 0, 190, 230, G.alpha(C.bg, 0.55 * fade), 95)
  G.ring(cx, cy, 5 * m, G.alpha(C.text, 0.12 * fade), 1)
  if V.spotL then G.rect(0, 40, 12, 150, G.alpha(C.red, 0.9), 5) end
  if V.spotR then G.rect(178, 40, 12, 150, G.alpha(C.red, 0.9), 5) end
  for _, o in ipairs(V.close) do
    local x, y = cx + o.dx * m, cy - o.dz * m
    if x > 12 and x < 178 and y > 12 and y < 218 then
      local beside = math.abs(o.dz) < (o.len + V.me.len) / 2
      local col = G.alpha(beside and C.red or C.yellow, fade)
      local s, c = math.sin(o.turn), math.cos(o.turn)
      local hw, hl = o.wid * m / 2, o.len * m / 2
      local function q(a, b) return G.p(x + a * c + b * s, y + a * s - b * c) end
      ui.pathLineTo(q(-hw, -hl)); ui.pathLineTo(q(hw, -hl)); ui.pathLineTo(q(hw, hl)); ui.pathLineTo(q(-hw, hl))
      ui.pathFillConvex(col)
    end
  end
  G.rect(cx - V.me.wid * m / 2, cy - V.me.len * m / 2, V.me.wid * m, V.me.len * m, G.alpha(C.text, fade), 3)
end

-- ---------------------------------------------------------------- map

function W.map(V)
  local t = V.track
  if not t then return false end
  G.rect(0, 0, 270, 270, G.alpha(C.bg, G.opacity * 0.6), 6)
  G.path(t.points, G.alpha(C.dark, 0.9), 9, t.closed)
  G.path(t.points, rgbm(0.78, 0.81, 0.86, 1), 4, t.closed)
  for k, s in ipairs(t.marks) do G.line(s[1], s[2], s[3], s[4], k == 1 and C.accent or C.dim, 3) end
  for pass = 1, 2 do
    for _, c in ipairs(V.cars) do
      if c.on and (c.i == 0) == (pass == 2) then
        local x, y = (c.x - t.x0) * t.k + t.ox, (c.z - t.z0) * t.k + t.oy
        if pass == 2 then G.dot(x, y, 10, C.dark); G.dot(x, y, 8, C.accent)
        else
          local col = c.pit and C.dim or c.slow and C.yellow or c.pos == 1 and V.race and C.purple or C.blue
          G.dot(x, y, 7.5, C.dark); G.dot(x, y, 6.5, col)
          if V.race then G.text(tostring(c.pos), 10, x - 9, y - 7, 18, 14, 'c', C.dark, 'bold') end
        end
      end
    end
  end
end

-- ---------------------------------------------------------------- pedals

function W.inputs(V)
  G.panel(400, 112)
  local h, n = V.trace, 120
  G.rect(10, 10, 262, 92, C.row, 3)
  G.line(10, 56, 272, 56, C.line, 1)
  for _, ch in ipairs({ { 'g', C.green }, { 'b', C.red } }) do
    local pts, count = {}, #h
    for k = 1, count do
      pts[#pts + 1] = 10 + (n - count + k - 1) * 262 / (n - 1)
      pts[#pts + 1] = 100 - h[k][ch[1]] * 88
    end
    if count > 1 then G.path(pts, ch[2], 2.5) end
  end
  local me = V.me
  local function bar(x, v, c, name)
    G.rect(x, 10, 16, 74, C.track, 3)
    G.rect(x, 10 + 74 * (1 - v), 16, 74 * v, c, 3)
    G.text(name, 12, x - 6, 86, 28, 16, 'c', C.dim, 'semi')
  end
  bar(284, me.clutch, C.blue, 'CL'); bar(308, me.brake, me.absOn and C.yellow or C.red, 'BR'); bar(332, me.gas, me.tcOn and C.yellow or C.green, 'TH')
  local clip = me.ffb >= 1
  bar(356, math.min(1, me.ffb), clip and C.red or C.text, clip and 'CLIP' or 'FFB')
  G.rect(380, 10, 10, 92, C.track, 3)
  local k = math.max(-1, math.min(1, me.steer / math.max(90, me.steerLock)))
  local y = 56 + k * 43
  G.rect(380, y - 3, 10, 6, C.accent, 2)
end

-- ---------------------------------------------------------------- lap times

function W.laps(V)
  G.panel(330, 252)
  label('THIS LAP', 12, 8, 100)
  if not V.lapValid then G.rect(76, 8, 66, 16, C.red, 3); G.text('NO TIME', 12, 76, 8, 66, 16, 'c', C.dark, 'bold') end
  G.text(F.lap(V.me.lapMs), 28, 150, 4, 168, 32, 'r', C.text, 'num')
  local n = math.max(1, V.sectorCount)
  local w = (330 - 24 - (n - 1) * 5) / n
  for k = 1, n do
    local s = V.sectors[k]
    local x = 12 + (k - 1) * (w + 5)
    local c = s and s.ms and (s.best and C.purple or s.d and (s.d <= 0 and C.green or C.yellow)) or nil
    G.rect(x, 40, w, 38, C.row, 3)
    G.rect(x, 40, w, 3, c or C.track, 1)
    G.text('S' .. k, 12, x + 5, 44, 30, 14, 'l', C.dim, 'semi')
    if n <= 4 then G.text(s and s.d and F.signed(s.d / 1000) or '', 13, x + 5, 44, w - 10, 14, 'r', c or C.dim, 'semi') end
    G.text(F.sector(s and s.ms), n > 4 and 13 or 17, x + 3, 58, w - 6, 18, 'c', c or C.dim, 'num')
  end
  local function row(name, ms, y, c)
    G.text(name, 16, 12, y, 180, 22, 'l', C.dim, 'semi'); G.text(F.lap(ms), 18, 180, y, 138, 22, 'r', c or C.text, 'num')
  end
  row('Best this session', V.sessionBest, 86, C.purple)
  row('Best ever', V.everBest, 108)
  row('Possible (best sectors)', V.possible, 130, C.green)
  G.rect(12, 157, 306, 1, C.line)
  for k = 1, 4 do
    local l = V.lapList[k]
    local y = 162 + (k - 1) * 21
    if l then
      G.text('Lap ' .. l.n, 15, 12, y, 60, 20, 'l', C.dim, 'semi')
      G.text(l.pit and 'pit' or not l.valid and 'no time' or '', 14, 70, y, 70, 20, 'l', l.pit and C.dim or C.red, 'semi')
      G.text(V.sessionBest and l.ms > V.sessionBest and F.signed((l.ms - V.sessionBest) / 1000) or '', 15, 130, y, 86, 20, 'r', C.dim, 'num')
      G.text(F.lap(l.ms), 17, 216, y, 102, 20, 'r', l.valid and C.text or C.dim, 'num')
    end
  end
end

-- ---------------------------------------------------------------- coach

function W.coach(V)
  local c = V.coach
  if not c then return false end
  G.panel(420, 168)
  label('WHERE THE LAST LAP LOST TIME', 12, 8, 240)
  G.text(F.signed(c.total, 2) .. ' s', 20, 260, 4, 148, 24, 'r', deltaColor(c.total), 'num')
  if #c.rows == 0 then G.text('Nothing to fix: as quick as your reference everywhere', 17, 12, 60, 396, 40, 'c', C.green, 'semi') return end
  for k, r in ipairs(c.rows) do
    local y = 34 + (k - 1) * 43
    G.rect(6, y, 408, 40, C.row, 4)
    G.text(r.name, 17, 14, y + 1, 280, 20, 'l', C.text, 'bold')
    G.text(table.concat(r.reasons, ', '), 15, 14, y + 19, 316, 19, 'l', C.dim, 'semi')
    G.text(F.signed(r.loss), 21, 320, y, 86, 40, 'r', C.red, 'num')
  end
end

-- ---------------------------------------------------------------- messages and session

local KIND = { blue = C.blue, yellow = C.yellow, red = C.red, green = C.green, purple = C.purple, info = C.text }
function W.messages(V)
  local m = V.message
  if not m then return false end
  local a = math.min(1, m.left / 0.4)
  local c = KIND[m.kind] or C.text
  G.rect(0, 0, 620, 64, G.alpha(C.bg, 0.94 * a), 6)
  G.rect(0, 0, 10, 64, G.alpha(c, a), 5)
  local size = 26
  local w = G.width(m.text, size, 'bold')
  if w > 580 then size = size * 580 / w end
  G.text(m.text, size, 24, 0, 584, 64, 'c', G.alpha(m.kind == 'info' and C.text or c, a), 'bold')
end

function W.session(V, cfg)
  G.panel(560, 44)
  G.text(V.sessionName, 17, 14, 0, 120, 44, 'l', C.accent, 'bold')
  G.text(V.sessionLeft, 21, 120, 0, 150, 44, 'c', C.text, 'num')
  local place = V.place and string.format('P%d/%d', V.place, #V.standings) or ''
  G.text(place, 21, 276, 0, 90, 44, 'c', C.text, 'num')
  G.text(string.format('Air %s  Track %s', F.temp(V.air, cfg.imperial), F.temp(V.road, cfg.imperial)), 16, 366, 0, 180, 44, 'r', C.dim, 'semi')
  if V.wet > 0.05 then G.rect(0, 40, 560, 4, C.blue, 2) end
end

-- ---------------------------------------------------------------- pit stop

function W.pit(V, cfg)
  local pit = V.pit
  if not pit then return false end
  local me = V.me
  G.panel(320, 172)
  local over = pit.limit > 0 and me.speed > pit.limit + 1
  label('PIT LANE', 12, 8, 100)
  G.text(string.format('%d', F.speed(me.speed, cfg.imperial)), 44, 12, 26, 100, 48, 'l', over and C.red or C.green, 'num')
  G.text(pit.limit > 0 and string.format('limit %d', F.speed(pit.limit, cfg.imperial)) or '', 17, 112, 38, 90, 30, 'l', C.dim, 'semi')
  G.text(string.format('%.1f', pit.lane), 30, 200, 6, 108, 32, 'r', C.text, 'num'); label('s in the lane', 200, 38, 108, 'r')
  G.rect(12, 80, 296, 1, C.line)
  G.text('Standing still', 16, 12, 86, 150, 24, 'l', C.dim, 'semi')
  G.text(string.format('%.1f s', pit.still), 20, 180, 86, 128, 24, 'r', C.text, 'num')
  local add = V.fuel.add
  G.text('Fuel to finish', 16, 12, 112, 150, 24, 'l', C.dim, 'semi')
  G.text(not add and '-' or add > 0.05 and '+' .. F.fuel(math.ceil(add), cfg.imperial) .. (cfg.imperial and ' gal' or ' L') or 'enough', 20, 160, 112, 148, 24, 'r', add and add > 0.05 and C.accent or C.green, 'num')
  G.text(V.rejoin and string.format('Out in P%d%s', V.rejoin.place, V.rejoin.ahead and ', behind ' .. F.name(V.rejoin.ahead.name) or '') or '', 16, 12, 140, 296, 24, 'l', C.text, 'semi')
end

-- ---------------------------------------------------------------- damage and g-force

function W.damage(V)
  local d = V.damage
  if not d then return false end
  G.panel(180, 170)
  label('DAMAGE', 12, 8, 100)
  local function col(v) return v < 0.02 and C.track or G.mix(C.yellow, C.red, v * 1.6) end
  G.rect(64, 30, 52, 14, col(d.front), 4); G.rect(64, 146, 52, 14, col(d.rear), 4)
  G.rect(50, 48, 10, 94, col(d.left), 4); G.rect(120, 48, 10, 94, col(d.right), 4)
  for k = 1, 4 do G.rect(k % 2 == 1 and 26 or 136, k < 3 and 44 or 116, 18, 30, col(d.susp[k]), 4) end
  G.rect(66, 50, 48, 40, col(d.engine), 4); G.text('ENG', 12, 66, 50, 48, 40, 'c', C.text, 'bold')
  G.rect(66, 100, 48, 40, col(d.gearbox), 4); G.text('GBX', 12, 66, 100, 48, 40, 'c', C.text, 'bold')
end

function W.gforce(V)
  G.rect(0, 0, 150, 150, G.alpha(C.bg, G.opacity), 75)
  for r = 1, 3 do G.ring(75, 75, r * 21, C.line, 1) end
  G.line(8, 75, 142, 75, C.line, 1); G.line(75, 8, 75, 142, C.line, 1)
  local x, y = V.gx * 21, V.gz * 21
  local d = math.sqrt(x * x + y * y)
  if d > 64 then x, y = x * 64 / d, y * 64 / d end
  G.dot(75 + x, 75 + y, 8, C.accent)
  G.text(string.format('%.1f g', math.sqrt(V.gx * V.gx + V.gz * V.gz)), 15, 90, 126, 56, 18, 'r', C.text, 'num')
end

return W
