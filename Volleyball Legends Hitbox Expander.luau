-- Volleyball Legends — Ball Hitbox Expander + Hitbox Visualizer
-- by iwakewar team
--
-- REVERSED FINDINGS (Saiko decompile of THIS game, not guesses):
--   * Real ball hitbox != Cube.001.Size. ReplicatedStorage.Common.Physics uses
--       radius = Game.Physics.Radius * State.get(RS, State.Id.Modifier, "BallSizeMultiplier", 1)
--     Game.Physics.Radius = 1.2835 (Cube.001 ~2.567 == 2*Radius). CanCollide/CanTouch + BounceVelocity apply.
--   * Ball model CLIENT_BALL_* is :ScaleTo(GetScale() * BallSizeMultiplier) by BallController.Ball.
--   * Proper expander = State.set(RS, State.Id.Modifier, "BallSizeMultiplier", mult) + ball:ScaleTo(orig*mult).
--     Scaling raw Cube.001.Size does NOT enlarge the real hitbox and fights the game (it resets) -> not used.
--   * State API: get/set; State.Id.Modifier="Modifier". State.set(...BallSizeMultiplier,mult) verified.
--   * Engine = ECS Jecs + Physics + BallLib; server is authoritative on a real match; own place recommended.
--
-- Only the BALL is touched (workspace.CLIENT_BALL_*.Cube.001). Player + other Cube.001 parts are NOT touched.
-- Hitbox Visualizer: red anchored cube inside the ball, Transparency 0.4, size == REAL hitbox diameter.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local State = require(ReplicatedStorage.Common.State)
local GameConfig = require(ReplicatedStorage.Configuration.Game)

-- ============ GUI loader (same as Funky Friday) ============
local LIB_URL = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/gui-lib/PrimordialUI.luau"
local WINDUI_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"
local GUI
do
  local ok, res = pcall(function() return loadstring(game:HttpGet(LIB_URL))() end)
  if ok and type(res) == "table" and type(res.CreateWindow) == "function" then GUI = res
  else
    warn("[VolleyballLegends] PrimordialUI failed, falling back to WindUI")
    GUI = loadstring(game:HttpGet(WINDUI_URL))(); GUI.__fallback = true
  end
end

local Window = GUI:CreateWindow({
  Title = "iwakewar: Volleyball Legends", Subtitle = "by iwakewar team", Footer = "by iwakewar team",
  Version = "v1.2", Folder = "iwakewar-volleyballlegends", Icon = "volleyball", Theme = "Rose",
  Size = UDim2.fromOffset(520, 320),
})
local Tab = Window:Tab({ Title = "Ball Hitbox", Subtitle = "Expand + visualize" })
Tab:Section({ Title = "Hitbox" })

-- ============ state ============
local BALL_PREFIX = "CLIENT_BALL"
local BALL_PART = "Cube.001"
local VIZ_NAME = "iwakewar_HitboxViz"
local RADIUS = (GameConfig.Physics and GameConfig.Physics.Radius) or 1.2835

local ExpandEnabled = false
local Visualize = false
local Multiplier = 1
local originalScale = setmetatable({}, { __mode = "k" })   -- [ballModel]=original GetScale
local originalMultiplier = State.get(ReplicatedStorage, State.Id.Modifier, "BallSizeMultiplier", 1) or 1

local function effectiveMultiplier()
  return ExpandEnabled and Multiplier or originalMultiplier
end

local function findBalls()
  local out = {}
  for _, c in ipairs(workspace:GetChildren()) do
    if c:IsA("Model") and string.sub(c.Name, 1, #BALL_PREFIX) == BALL_PREFIX then out[#out + 1] = c end
  end
  return out
end

local function realHitboxDiameter()
  return 2 * RADIUS * (State.get(ReplicatedStorage, State.Id.Modifier, "BallSizeMultiplier", 1) or 1)
end

local function clearStaleViz()
  for _, d in ipairs(workspace:GetDescendants()) do
    if d.Name == VIZ_NAME and d:IsA("BasePart") then d:Destroy() end
  end
end

local function apply()
  local mult = effectiveMultiplier()

  -- 1) REAL hitbox via the game's own modifier (+ restore original on disable)
  pcall(function() State.set(ReplicatedStorage, State.Id.Modifier, "BallSizeMultiplier", mult) end)

  for _, ball in ipairs(findBalls()) do
    if originalScale[ball] == nil then originalScale[ball] = ball:GetScale() end
    local base = originalScale[ball]
    pcall(function() ball:ScaleTo(base * mult) end)   -- visual scale to match (game does this itself)

    local part = ball:FindFirstChild(BALL_PART, true)
    if part and part:IsA("BasePart") then
      -- 2) visualizer: exactly ONE red cube, sized to REAL hitbox, anchored inside ball
      local viz = ball:FindFirstChild(VIZ_NAME, true)
      if Visualize then
        if viz and viz:IsA("BasePart") then
          -- reuse; remove any accidental duplicates
          for _, d in ipairs(ball:GetDescendants()) do
            if d.Name == VIZ_NAME and d ~= viz and d:IsA("BasePart") then d:Destroy() end
          end
        else
          clearStaleViz()
          viz = Instance.new("Part")
          viz.Name = VIZ_NAME
          viz.Parent = part
          viz.Material = Enum.Material.SmoothPlastic
          viz.CastShadow = false
        end
        local dia = realHitboxDiameter()
        viz.Size = Vector3.new(dia, dia, dia)
        viz.Color = Color3.new(1, 0, 0)          -- red
        viz.Transparency = 0.4
        viz.Anchored = true
        viz.CanCollide = false
        viz.CanTouch = false
        viz.CanQuery = false
        viz.Massless = true
        viz.CFrame = ball:GetPivot()              -- centered on ball
      elseif viz then
        viz:Destroy()
      end
    end
  end
end

-- ============ GUI ============
Tab:Toggle({ Title = "Enable Hitbox Expander", Default = false, Callback = function(v) ExpandEnabled = v; apply() end })
Tab:Slider({
  Title = "Hitbox Multiplier", Default = 1, Min = 1, Max = 10, Step = 0.5,
  Callback = function(v) Multiplier = tonumber(v) or 1; apply() end,
})
Tab:Toggle({ Title = "Hitbox Visualizer", Default = false, Callback = function(v) Visualize = v; if not v then clearStaleViz() end; apply() end })
Tab:Button({ Title = "Restore Original Size", Callback = function()
  ExpandEnabled = false; Multiplier = originalMultiplier
  pcall(function() State.set(ReplicatedStorage, State.Id.Modifier, "BallSizeMultiplier", originalMultiplier) end)
  for ball, sc in pairs(originalScale) do if ball and ball.Parent then pcall(function() ball:ScaleTo(sc) end) end end
  apply()
end })

-- ============ re-apply on HEARTBEAT (game resets size; we win) + new balls ============
RunService.Heartbeat:Connect(apply)                 -- re-apply every frame
RunService.RenderStepped:Connect(function()         -- keep viz glued to ball
  if Visualize then
    for _, ball in ipairs(findBalls()) do
      local viz = ball:FindFirstChild(VIZ_NAME, true)
      if viz and viz:IsA("BasePart") then viz.CFrame = ball:GetPivot() end
    end
  end
end)
workspace.ChildAdded:Connect(function(c)
  if c:IsA("Model") and string.sub(c.Name, 1, #BALL_PREFIX) == BALL_PREFIX then task.defer(apply) end
end)

clearStaleViz()
if GUI.Notify then GUI:Notify({ Title = "Loaded", Content = "Ball Hitbox Expander", Duration = 4 }) end
print("[VolleyballLegends] loaded (iwakewar team)")
