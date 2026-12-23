local M = { n = 0, bad = 0 }
function M.ok(what, x, more)
  M.n = M.n + 1
  if not x then M.bad = M.bad + 1; print('  FAILED  ' .. what .. (more ~= nil and '  (' .. tostring(more) .. ')' or '')) end
end
function M.eq(what, a, b) M.ok(what, a == b, tostring(a) .. ' instead of ' .. tostring(b)) end
function M.near(what, a, b, e) M.ok(what, a ~= nil and math.abs(a - b) <= e, tostring(a) .. ' instead of ' .. tostring(b)) end
return M
