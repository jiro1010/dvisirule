#!/usr/bin/env texlua
-- dvidump.lua: dump a DVI file as a canonical list of drawing events.
--
-- Usage: texlua dvidump.lua file.dvi
--
-- Output, one event per line, in drawing (stream) order:
--   page <n>
--   c <font>@<size> <code> <h> <v> <color>      character
--   r <h> <v> <height> <width> <color>          rule (only if visible)
--   x <h> <v> <special>                         non-color, non-empty special
-- <color> is the top of the color stack ("-" = default).  The color stack
-- is carried across pages (dvips semantics).  Byte offsets, font numbers,
-- NOPs, empty specials and the encoding of movements are deliberately not
-- part of the output, so two DVI files that draw the same thing in the
-- same order produce the same dump.

kpse.set_program_name("texlua")
local unpack = string.unpack

local function slurp(path)
  local f, e = io.open(path, "rb")
  if not f then error(e, 0) end
  local s = f:read("a"); f:close(); return s
end

-- exact TeX/dvitype scaling of a fix_word by the font size z
local function scaler(z)
  local alpha = 16
  while z >= 0x800000 do z = z // 2; alpha = alpha + alpha end
  local beta = 256 // alpha
  alpha = alpha * z
  return function(b0, b1, b2, b3)
    local sw = (((b3 * z) // 256 + b2 * z) // 256 + b1 * z) // beta
    if b0 == 255 then sw = sw - alpha end
    return sw
  end
end

local function load_tfm(name, size)
  local path = kpse.find_file(name, "tfm")
  if not path then error("TFM not found: " .. name, 0) end
  local t, sc, w = slurp(path), scaler(size), {}
  local id = unpack(">I2", t, 1)
  if id == 11 or id == 9 then -- JFM (pTeX/upTeX); not yet verified
    local nt, _, lh, bc, ec = unpack(">I2I2I2I2I2", t, 3)
    local ct, p = {}, 28 + 4 * lh
    for i = 0, nt - 1 do
      local b0, b1, b2, b3 = unpack("BBBB", t, p + 4 * i + 1)
      ct[b0 * 256 + b1 + b2 * 65536] = b3
    end
    local ci = p + 4 * nt
    local wt = ci + 4 * (ec - bc + 1)
    local tw = {}
    for ty = bc, ec do
      tw[ty] = sc(unpack("BBBB", t, wt + 4 * t:byte(ci + 4 * (ty - bc) + 1) + 1))
    end
    return setmetatable({}, { __index = function(_, c) return tw[ct[c] or 0] end })
  end
  local _, lh, bc, ec = unpack(">I2I2I2I2", t, 1)
  local ci = 24 + 4 * lh
  local wt = ci + 4 * (ec - bc + 1)
  for c = bc, ec do
    local wi = t:byte(ci + 4 * (c - bc) + 1)
    if wi > 0 then w[c] = sc(unpack("BBBB", t, wt + 4 * wi + 1)) end
  end
  return w
end

local d = slurp(assert(arg[1], "usage: texlua dvidump.lua file.dvi"))
if d:byte(1) ~= 247 then error("not a DVI file: " .. arg[1], 0) end

local out = {}
local function emit(s) out[#out + 1] = s end

local fonts = {}
local colors = {}
local function color() return colors[#colors] or "-" end

local function fntdef(p, k)
  local num, q = unpack(">I" .. k, d, p)
  local _, s, _, a, l, q2 = unpack(">I4I4I4BB", d, q)
  local name = d:sub(q2 + a, q2 + a + l - 1)
  if not fonts[num] then
    fonts[num] = { w = load_tfm(name, s), id = name .. "@" .. s }
  end
  return q2 + a + l
end

local function special(s, h, v)
  local t = s:gsub("^%s+", "")
  if t == "" then
    -- an empty special does nothing, and its presence depends on the
    -- LaTeX version (e.g. TeX Live 2026 emits one in the longtable case)
    return
  elseif t:match("^color push") or t:match("^pdf:bcolor") then
    colors[#colors + 1] = t:gsub("%s+", " ")
  elseif t:match("^color pop") or t:match("^pdf:ecolor") then
    colors[#colors] = nil
  else
    emit(("x %d %d %s"):format(h, v, t))
  end
end

local pos = 15 + d:byte(15) + 1
local h, v, w, x, y, z, f = 0, 0, 0, 0, 0, 0, nil
local stack, page = {}, 0
local function sarg(k, p) return unpack(">i" .. k, d, p) end

local function char(c, move)
  emit(("c %s %d %d %d %s"):format(f.id, c, h, v, color()))
  if move then h = h + (f.w[c] or 0) end
end

while true do
  local op = d:byte(pos)
  local p = pos + 1
  if op < 128 then char(op, true); pos = p
  elseif op <= 131 then local c; c, pos = unpack(">I" .. (op - 127), d, p); char(c, true)
  elseif op == 132 or op == 137 then
    local a, b, q = unpack(">i4i4", d, p)
    if a > 0 and b > 0 then emit(("r %d %d %d %d %s"):format(h, v, a, b, color())) end
    if op == 132 then h = h + b end
    pos = q
  elseif op <= 136 then local c; c, pos = unpack(">I" .. (op - 132), d, p); char(c, false)
  elseif op == 138 then pos = p
  elseif op == 139 then
    page = page + 1; emit("page " .. page)
    h, v, w, x, y, z, stack = 0, 0, 0, 0, 0, 0, {}
    pos = p + 44
  elseif op == 140 then pos = p
  elseif op == 141 then stack[#stack + 1] = { h, v, w, x, y, z }; pos = p
  elseif op == 142 then
    local s = table.remove(stack) or error("stack underflow in page " .. page, 0)
    h, v, w, x, y, z = table.unpack(s); pos = p
  elseif op <= 146 then local b; b, pos = sarg(op - 142, p); h = h + b
  elseif op == 147 then h = h + w; pos = p
  elseif op <= 151 then w, pos = sarg(op - 147, p); h = h + w
  elseif op == 152 then h = h + x; pos = p
  elseif op <= 156 then x, pos = sarg(op - 152, p); h = h + x
  elseif op <= 160 then local b; b, pos = sarg(op - 156, p); v = v + b
  elseif op == 161 then v = v + y; pos = p
  elseif op <= 165 then y, pos = sarg(op - 161, p); v = v + y
  elseif op == 166 then v = v + z; pos = p
  elseif op <= 170 then z, pos = sarg(op - 166, p); v = v + z
  elseif op <= 234 then f = fonts[op - 171]; pos = p
  elseif op <= 238 then local k; k, pos = unpack(">I" .. (op - 234), d, p); f = fonts[k]
  elseif op <= 242 then
    local k, q = unpack(">I" .. (op - 238), d, p)
    special(d:sub(q, q + k - 1), h, v); pos = q + k
  elseif op <= 246 then pos = fntdef(p, op - 242)
  elseif op == 248 then break
  else error(("unsupported opcode %d at offset %d"):format(op, pos - 1), 0) end
end

io.write(table.concat(out, "\n"), "\n")
