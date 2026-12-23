-- Numbers as text. No game calls.
local M = {}
function M.lap(ms)
  if not ms or ms <= 0 then return '-:--.---' end
  ms = math.floor(ms + 0.5)
  return string.format('%d:%02d.%03d', math.floor(ms / 60000), math.floor(ms / 1000) % 60, ms % 1000)
end
function M.sector(ms)
  if not ms or ms <= 0 then return '--.---' end
  if ms >= 60000 then return M.lap(ms) end
  return string.format('%.3f', ms / 1000)
end
function M.clock(ms)
  local s = math.max(0, math.floor(ms / 1000))
  if s >= 3600 then return string.format('%d:%02d:%02d', math.floor(s / 3600), math.floor(s / 60) % 60, s % 60) end
  return string.format('%d:%02d', math.floor(s / 60), s % 60)
end
function M.signed(x, digits) return string.format('%+.' .. (digits or 2) .. 'f', x) end
--- "Ana Maria Costa" -> "A. Costa"
function M.name(full)
  full = tostring(full or ''):gsub('^%s+', ''):gsub('%s+$', '')
  local first, last = full:match('^(%S+)%s+.-(%S+)$')
  if not first then return full end
  local letter = first:match('^[%z\1-\127\194-\244][\128-\191]*') or first
  return letter .. '. ' .. last
end
function M.temp(c, imperial) return string.format('%d°', math.floor((imperial and c * 1.8 + 32 or c) + 0.5)) end
function M.speed(kmh, imperial) return math.floor((imperial and kmh * 0.621371 or kmh) + 0.5) end
function M.fuel(l, imperial) return string.format('%.1f', imperial and l * 0.264172 or l) end
return M
