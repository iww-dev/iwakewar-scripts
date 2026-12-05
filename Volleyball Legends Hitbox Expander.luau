-- Volleyball Legends — Ball Hitbox Expander + Hitbox Visualizer
-- by iwakewar team
--
-- REVERSED (Saiko decompile of THIS game):
--   ReplicatedStorage.Common.Physics: radius = Game.Physics.Radius * State.get(RS, State.Id.Modifier, "BallSizeMultiplier", 1)
--   Game.Physics.Radius = 1.2835 (Cube.001 ~2.567 == 2*Radius). Ball model CLIENT_BALL_* is ScaleTo(GetScale()*mult).
--   Proper expander = State.set(... "BallSizeMultiplier", mult) + ball:ScaleTo(orig*mult). Cube.001.Size is NOT the hitbox.
--   State API: get/set; State.Id.Modifier="Modifier". Verified State.set(... ,2).
--   Engine = ECS Jecs + Physics; server authoritative on a real match -> own place recommended.
--
-- Only the BALL is touched (workspace.CLIENT_BALL_*). Visualizer = ONE red anchored cube inside ball, Transparency 0.4,
-- size == REAL hitbox diameter. Single-instance guard + pcall-protected Heartbeat (no error spam / no stacking windows).

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local State = require(ReplicatedStorage.Common.State)
local GameConfig = require(ReplicatedStorage.Configuration.Game)

-- ============ GUI (same pattern as BABFT.luau) ============
local LIB_URL = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/gui-lib/PrimordialUI.luau"
local genv0 = getgenv()
if genv0.__vlUI and type(genv0.__vlUI.Destroy) == "function" then
  pcall(function() genv0.__vlUI:Destroy() end)
end
local GUI = loadstring(game:HttpGet(LIB_URL))()
genv0.__vlUI = GUI

local Window = GUI:CreateWindow({
  Title = "iwakewar: Volleyball Legends", Subtitle = "by iwakewar team", Footer = "by iwakewar team",
  Version = "v1.3", Size = UDim2.fromOffset(520, 320),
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

local function effectiveMultiplier() return ExpandEnabled and Multiplier or originalMultiplier end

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
  for _, ball in ipairs(findBalls()) do
    for _, d in ipairs(ball:GetDescendants()) do
      if d.Name == VIZ_NAME and d:IsA("BasePart") then d:Destroy() end
    end
  end
end

local function apply()
  if ExpandEnabled then
    pcall(function() State.set(ReplicatedStorage, State.Id.Modifier, "BallSizeMultiplier", effectiveMultiplier()) end)
  end

  for _, ball in ipairs(findBalls()) do
    if originalScale[ball] == nil then originalScale[ball] = ball:GetScale() end
    local base = originalScale[ball]
    if ExpandEnabled then pcall(function() ball:ScaleTo(base * Multiplier) end) end

    local part = ball:FindFirstChild(BALL_PART, true)
    if part and part:IsA("BasePart") then
      local viz = ball:FindFirstChild(VIZ_NAME, true)
      if Visualize and viz == nil then
        viz = Instance.new("Part")
        viz.Name = VIZ_NAME
        viz.Material = Enum.Material.SmoothPlastic
        viz.CastShadow = false
        viz.Parent = part
      end
      if Visualize and viz and viz:IsA("BasePart") then
        local dia = realHitboxDiameter()
        viz.Size = Vector3.new(dia, dia, dia)
        viz.Color = Color3.new(1, 0, 0)
        viz.Transparency = 0.4
        viz.Anchored = true
        viz.CanCollide = false
        viz.CanTouch = false
        viz.CanQuery = false
        viz.Massless = true
        viz.CFrame = ball:GetPivot()
      elseif viz and not Visualize then
        viz:Destroy()
      end
    end
  end
end

-- ============ GUI elements ============
Tab:Toggle({ Title = "Enable Hitbox Expander", Default = false, Callback = function(v) ExpandEnabled = v; apply() end })
Tab:Slider({
  Title = "Hitbox Multiplier", Value = 1, Min = 1, Max = 10,
  Callback = function(v) Multiplier = tonumber(v) or 1; apply() end,
})
Tab:Toggle({ Title = "Hitbox Visualizer", Default = false, Callback = function(v) Visualize = v; if not v then clearStaleViz() end; apply() end })
Tab:Button({ Title = "Restore Original Size", Callback = function()
  ExpandEnabled = false; Multiplier = originalMultiplier
  pcall(function() State.set(ReplicatedStorage, State.Id.Modifier, "BallSizeMultiplier", originalMultiplier) end)
  for ball, sc in pairs(originalScale) do if ball and ball.Parent then pcall(function() ball:ScaleTo(sc) end) end end
  apply()
end })

Window:SelectTab(1)

-- ============ loops (pcall-protected: never spam errors / never kill render) ============
RunService.Heartbeat:Connect(function() pcall(apply) end)
RunService.RenderStepped:Connect(function()
  if not Visualize then return end
  pcall(function()
    for _, ball in ipairs(findBalls()) do
      local viz = ball:FindFirstChild(VIZ_NAME, true)
      if viz and viz:IsA("BasePart") then viz.CFrame = ball:GetPivot() end
    end
  end)
end)
workspace.ChildAdded:Connect(function(c)
  if c:IsA("Model") and string.sub(c.Name, 1, #BALL_PREFIX) == BALL_PREFIX then task.defer(function() pcall(apply) end) end
end)

clearStaleViz()
Window:Notify({ Title = "Loaded", Content = "Ball Hitbox Expander", Duration = 4 })
print("[VolleyballLegends] loaded (iwakewar team)")
