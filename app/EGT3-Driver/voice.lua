-- Plays the voice lines in voice/. The spotter always goes first; the engineer waits for a gap.
local M = { volume = 0.9 }
-- seconds, from the files
local LENGTH = { left = 0.73, right = 0.7, both = 1.59, still_left = 0.77, still_right = 0.67, still_both = 0.97, clear = 0.47,
  clear_left = 0.7, clear_right = 0.67, blue_flag = 2.09, yellow_flag = 1.47, slow_car = 1.05, puncture = 1.32, damage = 1.19,
  penalty = 0.96, lap_invalid = 1.28, pit_limiter = 0.98, fuel_1 = 2.15, fuel_2 = 1.13, fuel_3 = 1.17, tyres_hot = 1.23,
  tyres_ready = 0.93, last_lap = 0.7, five_laps = 1.12, within_one = 1.66, car_behind = 1.25, best_lap = 1.29, test = 1.51 }
M.LENGTH = LENGTH

local players, queue, clock, busy, now = {}, {}, 0, 0, nil

local function player(id)
  if players[id] == nil then
    local ok, made = pcall(function()
      return ui.MediaPlayer():setAutoPlay(false):setSource(ac.getFolder(ac.FolderID.ScriptOrigin) .. '/voice/' .. id .. '.wav')
    end)
    players[id] = ok and made or false
  end
  return players[id]
end

local function start(id)
  local pl = player(id)
  if not pl then return end
  if now and players[now] then pcall(function() players[now]:pause() end) end
  pcall(function() pl:setVolume(M.volume):setCurrentTime(0):play() end)
  now, busy = id, clock + LENGTH[id] + 0.15
end

--- Loads the spotter calls early, so the first one isn't late.
function M.preload() for _, id in ipairs({ 'left', 'right', 'both', 'clear', 'still_left', 'still_right', 'clear_left', 'clear_right', 'still_both' }) do player(id) end end
function M.spot(id) start(id) end
function M.say(id)
  if not LENGTH[id] or #queue >= 3 then return end
  queue[#queue + 1] = { id = id, at = clock }
end
function M.update(dt)
  clock = clock + dt
  if clock < busy then return end
  while queue[1] do
    local q = table.remove(queue, 1)
    if clock - q.at < 6 then start(q.id) return end   -- older news is no news
  end
end
return M
