-- RakNet Spy (read-only) — lower-level remote spy on Saiko's `raknet`
-- by iwakewar team
--
-- raknet (lowercase, table): is_enabled(), add_send_hook(fn)/remove_send_hook(fn),
--   add_receive_hook(fn)/remove_receive_hook(fn), send(payload[, number]).
--   `RakNet` (capital) is nil. send arg1 = buffer | string | {number}; arg2 = number.
--   NOTE: hook callback SIGNATURE is not documented; this spy captures varargs robustly.
--   Requires RakNet connection ready + real traffic; in lobby you'll see 0 packets.
--
-- Read-only: it never blocks or replays anything.

local M = {}
M.log = { send = {}, recv = {} }
M.max = 500          -- ring buffer size per direction
M.filter = nil       -- case-insensitive substring on the rendered line
M.print = true       -- echo to console
M.running = false

local function render(v, depth)
  local t = typeof(v)
  if t == "string" then return string.format("%q", v)
  elseif t == "buffer" then
    local ok, s = pcall(buffer.tostring, v)
    return ("buffer(%d)[%s]"):format(buffer.len(v), ok and s or "?")
  elseif t == "table" then
    if depth >= 2 then return "{...}" end
    local parts, n = {}, 0
    for k, val in pairs(v) do
      n += 1
      if n > 12 then parts[#parts + 1] = "..." break end
      parts[#parts + 1] = tostring(k) .. "=" .. render(val, depth + 1)
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return t .. ":" .. string.sub(tostring(v), 1, 120)
end

local function pack(tag, ...)
  local n = select("#", ...)
  local parts = { ("n=%d"):format(n) }
  for i = 1, n do parts[#parts + 1] = ("[%d]%s"):format(i, render(select(i, ...), 0)) end
  local line = ("[%s %s] %s"):format(tag, os.clock(), table.concat(parts, " "))
  if M.filter and not string.find(string.lower(line), string.lower(M.filter), 1, true) then return end
  local store = M.log[tag]
  store[#store + 1] = line
  if #store > M.max then table.remove(store, 1) end
  if M.print then print(line) end
end

function M.isEnabled()
  local ok, v = pcall(function() return raknet.is_enabled() end)
  return ok and v or false
end

function M.start()
  if M.running then return M end
  M.running = true
  M._sh = function(...) pack("send", ...) end
  M._rh = function(...) pack("recv", ...) end
  raknet.add_send_hook(M._sh)
  raknet.add_receive_hook(M._rh)
  return M
end

function M.stop()
  if not M.running then return M end
  pcall(raknet.remove_send_hook, M._sh)
  pcall(raknet.remove_receive_hook, M._rh)
  M.running = false
  return M
end

function M.clear() M.log.send = {}; M.log.recv = {}; return M end
function M.counts() return { send = #M.log.send, recv = #M.log.recv } end
function M.dump(tag, n)
  local store = M.log[tag or "send"]
  for i = 1, math.min(n or 20, #store) do print(store[#store - i + 1]) end
end

-- Saiko execute usage (single call, so globals/locals persist):
--   local Spy = (loadstring(readfile("RakNet Spy.luau")))()
--   print("raknet enabled?", Spy.isEnabled())
--   Spy.print = true; Spy.start(); task.wait(5); Spy.stop()
--   print(Spy.counts().send, Spy.counts().recv); Spy.dump("send", 10)

print(("[RakNetSpy] loaded; raknet enabled=%s (read-only)"):format(tostring(M.isEnabled())))
return M
