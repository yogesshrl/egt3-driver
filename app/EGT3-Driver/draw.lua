-- Drawing in widget units (1 unit = 1 px at 1080p), so widgets don't care about screen size or scale.
local M = { x = 0, y = 0, s = 1, opacity = 0.82 }

local function font(name, weight) return ui.DWriteFont(name .. ':/fonts;Weight=' .. weight) end
M.fonts = {
  text = font('Barlow Semi Condensed', 'Medium'),
  semi = font('Barlow Semi Condensed', 'SemiBold'),
  bold = font('Barlow Semi Condensed', 'Bold'),
  num = font('Chakra Petch', 'Bold'),
}

M.C = {
  bg = rgbm(0.035, 0.043, 0.06, 1), row = rgbm(1, 1, 1, 0.05), line = rgbm(1, 1, 1, 0.1), track = rgbm(1, 1, 1, 0.14),
  text = rgbm(0.96, 0.97, 0.98, 1), dim = rgbm(0.66, 0.7, 0.77, 1), dark = rgbm(0.03, 0.035, 0.05, 1),
  accent = rgbm(1, 0.416, 0.075, 1), green = rgbm(0.16, 0.86, 0.45, 1), red = rgbm(1, 0.27, 0.27, 1),
  yellow = rgbm(1, 0.82, 0.16, 1), blue = rgbm(0.27, 0.58, 1, 1), purple = rgbm(0.75, 0.45, 1, 1), me = rgbm(1, 0.416, 0.075, 0.24),
}
local C = M.C

function M.begin(x, y, s) M.x, M.y, M.s = x, y, s end
local function p(x, y) return vec2(M.x + x * M.s, M.y + y * M.s) end
M.p = p

function M.alpha(c, a) return rgbm(c.r, c.g, c.b, a) end
function M.mix(a, b, k) k = math.max(0, math.min(1, k)); return rgbm(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, a.mult + (b.mult - a.mult) * k) end

function M.rect(x, y, w, h, c, r)
  if w <= 0 or h <= 0 then return end
  ui.drawRectFilled(p(x, y), p(x + w, y + h), c, (r or 0) * M.s)
end
function M.frame(x, y, w, h, c, r, t) ui.drawRect(p(x, y), p(x + w, y + h), c, (r or 0) * M.s, 15, (t or 1) * M.s) end
function M.panel(w, h) M.rect(0, 0, w, h, M.alpha(C.bg, M.opacity), 6) end
function M.line(x1, y1, x2, y2, c, t) ui.drawLine(p(x1, y1), p(x2, y2), c, (t or 1) * M.s) end
function M.dot(x, y, r, c) ui.drawCircleFilled(p(x, y), r * M.s, c, 20) end
function M.ring(x, y, r, c, t) ui.drawCircle(p(x, y), r * M.s, c, 40, (t or 1) * M.s) end
function M.tri(x1, y1, x2, y2, x3, y3, c) ui.drawTriangleFilled(p(x1, y1), p(x2, y2), p(x3, y3), c) end
function M.path(points, c, t, closed)
  for k = 1, #points, 2 do ui.pathLineTo(p(points[k], points[k + 1])) end
  ui.pathStroke(c, closed or false, (t or 1) * M.s)
end

local ALIGN = { l = -1, c = 0, r = 1 }
--- Text inside a box, centred vertically. align: l, c or r.
function M.text(str, size, x, y, w, h, align, c, f)
  ui.pushDWriteFont(M.fonts[f or 'text'])
  ui.dwriteDrawTextClipped(str, size * M.s, p(x, y), p(x + w, y + h), ALIGN[align or 'l'], 0, false, c or C.text)
  ui.popDWriteFont()
end
function M.width(str, size, f)
  ui.pushDWriteFont(M.fonts[f or 'text'])
  local w = ui.measureDWriteText(str, size * M.s).x / M.s
  ui.popDWriteFont()
  return w
end

return M
