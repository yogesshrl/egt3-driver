-- Spotter: is there a car next to me? No game calls.
--   others: { { dx = metres to my right, dz = metres ahead, len = car length }, ... }
local M = {}
local Spotter = {}
Spotter.__index = Spotter

local SIDE = 5.5       -- m sideways: further away is another part of the track
local BESIDE = 0.9     -- m sideways: less than this is in front or behind, not beside
local CLEAR = 1.0      -- m of daylight needed before a side is called clear
local HOLD = 0.35      -- s a side must be clear before saying so
local STILL = 4.0      -- s between "still there" calls

function M.new() return setmetatable({ left = false, right = false, offL = 0, offR = 0, since = 0 }, Spotter) end

function Spotter:reset() self.left, self.right, self.offL, self.offR, self.since = false, false, 0, 0, 0 end

--- Returns what to say, or nil: left, right, both, still_left, still_right, still_both, clear, clear_left, clear_right.
function Spotter:update(dt, len, others)
  local l, r = false, false
  for _, o in ipairs(others) do
    local side = o.dx < 0 and 'left' or 'right'
    local reach = (len + o.len) / 2 + (self[side] and CLEAR or 0)
    if math.abs(o.dz) < reach and math.abs(o.dx) < SIDE and math.abs(o.dx) > BESIDE then
      if side == 'left' then l = true else r = true end
    end
  end
  local wasL, wasR = self.left, self.right
  self.offL = l and 0 or self.offL + dt
  self.offR = r and 0 or self.offR + dt
  self.left = l or (wasL and self.offL < HOLD)
  self.right = r or (wasR and self.offR < HOLD)
  self.since = self.since + dt

  local say = nil
  local newL, newR = self.left and not wasL, self.right and not wasR
  if newL or newR then say = self.left and self.right and 'both' or newL and 'left' or 'right'
  elseif (wasL and not self.left) or (wasR and not self.right) then
    if not self.left and not self.right then say = 'clear' else say = self.left and 'clear_right' or 'clear_left' end
  elseif (self.left or self.right) and self.since >= STILL then
    say = self.left and self.right and 'still_both' or self.left and 'still_left' or 'still_right'
  end
  if say then self.since = 0 end
  return say
end

return M
