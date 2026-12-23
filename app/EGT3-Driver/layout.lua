-- Where every widget sits. Positions are fractions of the free space, so a layout fits any screen. No game calls.
local M = {}

-- id, name, size at 1080p, one line for the settings window
M.widgets = {
  { id = 'dash', name = 'Dashboard', w = 460, h = 150, about = 'Gear, speed, shift lights, TC, ABS, brake bias, fuel' },
  { id = 'delta', name = 'Delta bar', w = 420, h = 78, about = 'Time against your reference lap, and the lap it predicts' },
  { id = 'relative', name = 'Relative', w = 400, h = 252, about = 'The cars around you on track, with gaps in seconds' },
  { id = 'standings', name = 'Standings', w = 380, h = 348, about = 'Running order with gaps' },
  { id = 'fuel', name = 'Fuel', w = 260, h = 196, about = 'Litres per lap, laps left, how much to add, or how much to save' },
  { id = 'tyres', name = 'Tyres', w = 260, h = 262, about = 'Temperature, pressure, wear and brakes, per wheel' },
  { id = 'radar', name = 'Radar', w = 190, h = 230, about = 'Cars right next to you' },
  { id = 'map', name = 'Track map', w = 270, h = 270, about = 'Every car on the track' },
  { id = 'inputs', name = 'Pedals', w = 400, h = 112, about = 'Throttle and brake over time, steering, force feedback clipping' },
  { id = 'laps', name = 'Lap times', w = 330, h = 252, about = 'Sectors, last laps, and your best possible lap' },
  { id = 'coach', name = 'Lap coach', w = 420, h = 168, about = 'Where the last lap lost time, and why' },
  { id = 'messages', name = 'Messages', w = 620, h = 64, about = 'Flags, warnings and the race engineer' },
  { id = 'session', name = 'Session', w = 560, h = 44, about = 'Time or laps left, position, weather' },
  { id = 'pit', name = 'Pit stop', w = 320, h = 172, about = 'Shows itself in the pit lane: limit, stop time, fuel to add' },
  { id = 'damage', name = 'Damage', w = 180, h = 170, about = 'Shows itself when something is damaged' },
  { id = 'gforce', name = 'G-force', w = 150, h = 150, about = 'How much grip you are using' },
}
M.byId = {}
for _, w in ipairs(M.widgets) do M.byId[w.id] = w end

-- x, y: 0 = left / top, 1 = right / bottom
M.presets = {
  Race = {
    session = { 0.5, 0.012 }, messages = { 0.5, 0.085 }, standings = { 0.01, 0.02 }, map = { 0.99, 0.02 },
    relative = { 0.99, 0.985 }, dash = { 0.5, 0.985 }, delta = { 0.5, 0.155 }, fuel = { 0.01, 0.985 }, tyres = { 0.175, 0.985 },
    radar = { 0.5, 0.72 }, pit = { 0.5, 0.45 }, damage = { 0.74, 0.985 },
  },
  Qualifying = {
    session = { 0.5, 0.012 }, messages = { 0.5, 0.085 }, laps = { 0.01, 0.02 }, coach = { 0.01, 0.36 }, map = { 0.99, 0.02 },
    dash = { 0.5, 0.985 }, delta = { 0.5, 0.155 }, tyres = { 0.01, 0.985 }, inputs = { 0.99, 0.985 }, radar = { 0.5, 0.72 },
    pit = { 0.5, 0.45 }, damage = { 0.2, 0.985 }, relative = { 0.99, 0.78 },
  },
  Endurance = {
    session = { 0.5, 0.012 }, messages = { 0.5, 0.085 }, standings = { 0.01, 0.02 }, map = { 0.99, 0.02 }, laps = { 0.99, 0.35 },
    relative = { 0.99, 0.985 }, dash = { 0.5, 0.985 }, delta = { 0.5, 0.155 }, fuel = { 0.01, 0.985 }, tyres = { 0.175, 0.985 },
    radar = { 0.5, 0.72 }, pit = { 0.5, 0.45 }, damage = { 0.74, 0.985 },
  },
  Minimal = {
    messages = { 0.5, 0.03 }, delta = { 0.5, 0.115 }, dash = { 0.5, 0.985 }, relative = { 0.99, 0.985 }, radar = { 0.5, 0.72 },
    pit = { 0.5, 0.45 },
  },
}
M.presetNames = { 'Race', 'Qualifying', 'Endurance', 'Minimal' }

function M.fromPreset(name)
  local out = {}
  for id, p in pairs(M.presets[name] or M.presets.Race) do out[id] = { x = p[1], y = p[2], s = 1 } end
  return out
end

--- Saved text back to a layout. Anything damaged or unknown is dropped.
function M.clean(o)
  if type(o) ~= 'table' then return nil end
  local out, any = {}, false
  for id, p in pairs(o) do
    if M.byId[id] and type(p) == 'table' and type(p.x) == 'number' and type(p.y) == 'number' then
      out[id] = { x = math.max(0, math.min(1, p.x)), y = math.max(0, math.min(1, p.y)), s = math.max(0.5, math.min(2, tonumber(p.s) or 1)) }
      any = true
    end
  end
  return any and out or nil
end

--- The part of the screen to use. On triple screens that is the middle one, unless the driver wants all of it.
function M.area(w, h, wide)
  if not wide and w / h > 3.2 then return w / 3, 0, w / 3, h end
  return 0, 0, w, h
end

--- Top left corner and scale of a widget. all: the driver's size for the whole HUD.
function M.place(id, p, ax, ay, aw, ah, all)
  local w = M.byId[id]
  local s = math.min(aw / 1920, ah / 1080) * all * p.s
  if aw / ah < 1.6 then s = ah / 1080 * all * p.s * math.max(0.7, aw / ah / 1.78) end
  return ax + (aw - w.w * s) * p.x, ay + (ah - w.h * s) * p.y, s
end

--- The other way round, after dragging a widget to x, y.
function M.unplace(id, p, x, y, ax, ay, aw, ah, all)
  local w = M.byId[id]
  local _, _, s = M.place(id, p, ax, ay, aw, ah, all)
  local fx, fy = aw - w.w * s, ah - w.h * s
  p.x = fx > 1 and math.max(0, math.min(1, (x - ax) / fx)) or 0
  p.y = fy > 1 and math.max(0, math.min(1, (y - ay) / fy)) or 0
end

return M
