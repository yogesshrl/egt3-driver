-- Lap traces: recording, delta to a reference lap, and the lap coach. No game calls here, so test/ can run it as is.
--
-- A trace holds time, speed, throttle and brake at n + 1 evenly spaced points of the lap (0 = start line, n = finish).

local M = {}

local GAP = 0.05        -- of a lap between two frames: the car was moved, the lap can't be used
local EDGE = 0.015      -- a lap must be seen this close to the line at both ends

function M.points(trackLength)
  return math.max(200, math.min(1500, math.floor((trackLength or 4000) / 5)))
end

local function newLap(n) return { n = n, t = {}, v = {}, g = {}, b = {}, last = -1, first = nil, broken = false } end

-- ---------------------------------------------------------------- recording

local Recorder = {}
Recorder.__index = Recorder

function M.recorder(n) return setmetatable({ n = n, cur = newLap(n), prev = nil }, Recorder) end

function Recorder:reset() self.cur = newLap(self.n); self.prev = nil end

local function put(lap, k, a, b, f)
  lap.t[k] = a.t + (b.t - a.t) * f
  lap.v[k] = a.v + (b.v - a.v) * f
  lap.g[k] = a.g + (b.g - a.g) * f
  lap.b[k] = a.b + (b.b - a.b) * f
end

--- One frame: p 0..1 along the lap, t lap timer in ms, v km/h, g and b pedals 0..1, last = time of the last lap in ms.
--- Returns a finished lap when the timer has just restarted: { ms, complete, trace }.
function Recorder:add(p, t, v, g, b, last)
  local n, done = self.n, nil
  local prev = self.prev
  if prev and t < prev.t - 500 then
    done = self:finish(prev, last)
    self.cur, prev = newLap(n), nil
  end
  local cur = self.cur
  if t < 5000 and p > 0.9 then p = 0 end                              -- the timer restarts a moment before the position does
  if t > 5000 and p < 0.1 and cur.last > n * 0.9 then                 -- or a moment after
    self.prev = { p = prev and prev.p or 1, t = t, v = v, g = g, b = b }
    return done
  end
  local now = { p = p, t = t, v = v, g = g, b = b }
  if not prev then
    cur.first = p
    cur.last = math.ceil(p * n - 1e-9) - 1
    if p <= EDGE then
      local zero = { p = 0, t = 0, v = v, g = g, b = b }
      for k = 0, math.floor(p * n) do put(cur, k, zero, now, p > 0 and k / n / p or 1) end
      cur.last = math.floor(p * n)
    end
  elseif p - prev.p > GAP or p - prev.p < -0.002 then
    cur.broken = true
  elseif p > prev.p then
    for k = cur.last + 1, math.floor(p * n) do
      if k >= 0 and k / n >= prev.p then put(cur, k, prev, now, (k / n - prev.p) / (p - prev.p)) end
    end
    cur.last = math.max(cur.last, math.floor(p * n))
  else
    now.p = prev.p
  end
  self.prev = now
  return done
end

function Recorder:finish(prev, last)
  local cur, n = self.cur, self.n
  local ms = prev.t
  if last and last > 0 and math.abs(last - prev.t) < 2000 then ms = last end
  local complete = not cur.broken and cur.first ~= nil and cur.first <= EDGE and cur.last >= n * (1 - EDGE)
  if complete then
    local a = { t = cur.t[cur.last], v = cur.v[cur.last], g = cur.g[cur.last], b = cur.b[cur.last] }
    if a.t and ms > a.t then
      local z = { t = ms, v = prev.v, g = prev.g, b = prev.b }
      for k = cur.last + 1, n do put(cur, k, a, z, (k - cur.last) / (n - cur.last)) end
    end
    cur.t[n] = ms
    for k = 0, n do if not cur.t[k] then complete = false break end end
  end
  return { ms = ms, complete = complete, trace = complete and { n = n, ms = ms, t = cur.t, v = cur.v, g = cur.g, b = cur.b } or nil }
end

--- Sets the official lap time, which the game may give a moment after the line.
function M.retime(trace, ms)
  trace.ms = ms
  trace.t[trace.n] = ms
  for k = trace.n - 1, 0, -1 do
    if trace.t[k] <= ms then break end
    trace.t[k] = ms
  end
end

-- ---------------------------------------------------------------- reading a trace

--- Value of a channel at p, 0..1 along the lap.
function M.at(trace, channel, p)
  local list = trace[channel]
  local x = math.max(0, math.min(1, p)) * trace.n
  local k = math.min(trace.n - 1, math.floor(x))
  return list[k] + (list[k + 1] - list[k]) * (x - k)
end

--- Seconds behind (+) or ahead (-) of the reference at this point of the lap.
function M.delta(trace, p, t)
  if t < 5000 and p > 0.9 then p = 0 end
  return (t - M.at(trace, 't', p)) / 1000
end

-- ---------------------------------------------------------------- corners

--- Corners of a lap: places where the car slows by at least `drop` km/h and speeds up again. Each has a from, apex and
--- to point; together they cover the lap.
function M.corners(trace, drop)
  drop = drop or 12
  local v, n = trace.v, trace.n
  local out = {}
  local hi, hiAt, lo, loAt, down = v[0], 0, v[0], 0, false
  for k = 1, n do
    if not down then
      if v[k] > hi then hi, hiAt = v[k], k end
      if v[k] < hi - drop then down, lo, loAt = true, v[k], k end
    else
      if v[k] < lo then lo, loAt = v[k], k end
      if v[k] > lo + drop then
        out[#out + 1] = { from = hiAt, apex = loAt }
        down, hi, hiAt = false, v[k], k
      end
    end
  end
  for i, c in ipairs(out) do c.to = out[i + 1] and out[i + 1].from or n end
  if out[1] then out[1].from = 0 end
  return out
end

local function apexOf(trace, c)
  local at, low = c.from, math.huge
  for k = c.from, c.to do if trace.v[k] < low then at, low = k, trace.v[k] end end
  return at, low
end

local function brakeAt(trace, c, apex)
  -- the braking that leads to the apex: walk back from it to where the pedal was last off
  local k = apex
  while k > c.from and trace.b[k] < 0.15 do k = k - 1 end
  if trace.b[k] < 0.15 then return nil end
  while k > c.from and trace.b[k - 1] >= 0.15 do k = k - 1 end
  return k
end

local function throttleAt(trace, c, apex)
  for k = apex, c.to do if trace.g[k] >= 0.6 then return k end end
  return nil
end

--- What each corner cost against the reference, worst first: { corner, loss (s), reasons, p }.
function M.coach(lap, ref, corners, trackLength)
  local m = trackLength / ref.n
  local out = {}
  for i, c in ipairs(corners) do
    local loss = ((lap.t[c.to] - lap.t[c.from]) - (ref.t[c.to] - ref.t[c.from])) / 1000
    local la, lv = apexOf(lap, c)
    local ra, rv = apexOf(ref, c)
    local lb, rb = brakeAt(lap, c, la), brakeAt(ref, c, ra)
    local lg, rg = throttleAt(lap, c, la), throttleAt(ref, c, ra)
    local why = {}
    if lb and rb then
      local early = (rb - lb) * m
      if early >= 8 then why[#why + 1] = string.format('braked %d m early', math.floor(early + 0.5))
      elseif early <= -8 and rv - lv > 2 then why[#why + 1] = string.format('braked %d m late', math.floor(0.5 - early)) end
    end
    if rv - lv >= 3 then why[#why + 1] = string.format('%d km/h slower at the apex', math.floor(rv - lv + 0.5)) end
    if lg and rg and (lg - rg) * m >= 10 then why[#why + 1] = string.format('%d m later on throttle', math.floor((lg - rg) * m + 0.5)) end
    if #why == 0 then why[1] = 'slower through the exit' end
    out[#out + 1] = { corner = i, loss = loss, reasons = why, p = ra / ref.n }
  end
  table.sort(out, function(x, y) return x.loss > y.loss end)
  return out
end

-- ---------------------------------------------------------------- saving

local function pack(list, n, scale)
  local out = {}
  for k = 0, n do out[k + 1] = math.floor(list[k] * scale + 0.5) end
  return out
end

function M.toTable(trace, info)
  local o = { version = 1, n = trace.n, ms = trace.ms, t = pack(trace.t, trace.n, 1), v = pack(trace.v, trace.n, 10),
    g = pack(trace.g, trace.n, 100), b = pack(trace.b, trace.n, 100) }
  for k, x in pairs(info or {}) do o[k] = x end
  return o
end

--- Reads a saved lap. Returns nil when it is damaged or was made for another track length.
function M.fromTable(o, n)
  if type(o) ~= 'table' or o.version ~= 1 or o.n ~= n or type(o.ms) ~= 'number' then return nil end
  local out = { n = n, ms = o.ms, t = {}, v = {}, g = {}, b = {}, driver = type(o.driver) == 'string' and o.driver or nil }
  for channel, scale in pairs({ t = 1, v = 10, g = 100, b = 100 }) do
    local list = o[channel]
    if type(list) ~= 'table' then return nil end
    for k = 0, n do
      if type(list[k + 1]) ~= 'number' then return nil end
      out[channel][k] = list[k + 1] / scale
    end
  end
  return out
end

return M
