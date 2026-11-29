-- Fling Things And People - Throw / WalkSpeed / Kill Grab
-- by iwakewar team
-- GUI: gui-lib/PrimordialUI.luau (fallback WindUI)
-- PlaceId 6961824067
--
-- Everything below was read off the LIVE client (saiko decompile + remote spy),
-- not guessed. The grab/throw physics is CLIENT-authoritative:
--
-- GRAB / THROW (Workspace.<player>.GrabbingScript, decompiled ~28k chars)
--   On grab the client fires ReplicatedStorage.GrabEvents.SetNetworkOwner(part, camCFrame)
--   so the SERVER hands us network ownership of the grabbed part; the grabbed object is
--   then welded to our own Workspace.<player>.GrabParts.GrabPart (WeldConstraint.Part1).
--   Release ("Throw" CAS action, func_4) computes velocity purely on the client:
--       vec3 = LookVector*750/mass + LookVector*15
--       if vec3.Magnitude > 100 then vec3 = LookVector*100 end   -- THIS CAP kills distance
--       Instance.Velocity = vec3
--   The server never recomputes throw velocity -> we lift the cap after release.
--
-- KILL GRAB (verified live on self): while we hold a target it is in OUR network owner,
--   so repeatedly teleporting its HumanoidRootPart into the void at CFrame(-1000,-99.5,0)
--   makes the server register a fall-death almost instantly (-200 did NOT work: the server
--   corrects shallow drops; -1000 is past the kill-Y threshold). Rule: keep pushing until
--   the grab drops on its own - grab gone == target dead.
--
-- WALKSPEED: there is no anti-cheat, only a plain server reset of Humanoid.WalkSpeed back
--   to 16 within ~0.3 s. A per-frame re-apply (classic loop-ws) holds any value.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local isPhone = UIS.TouchEnabled and not UIS.KeyboardEnabled

local genv0 = getgenv()

-- one live instance only: a stale Heartbeat from a previous copy would fight the new one
genv0.__flingGen = (genv0.__flingGen or 0) + 1
local myGen = genv0.__flingGen

if genv0.__flingUI and type(genv0.__flingUI.Destroy) == "function" then
    pcall(function() genv0.__flingUI:Destroy() end)
end

-- GUI loader: our own gui-lib/PrimordialUI.luau, silent WindUI fallback
local LIB_URL = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/gui-lib/PrimordialUI.luau?v=3.3.6"
local WINDUI_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"
local GUI
do
    local ok, res = pcall(function()
        return loadstring(game:HttpGet(LIB_URL))()
    end)
    if ok and type(res) == "table" and type(res.CreateWindow) == "function" then
        GUI = res
    else
        warn("[Fling] PrimordialUI failed to load (" .. tostring(res) .. "), falling back to WindUI")
        GUI = loadstring(game:HttpGet(WINDUI_URL))()
        GUI.__fallback = true
    end
end
genv0.__flingUI = GUI

-- loader integration: main.luau registers __iwClean before running us
local STATE = STATE or {}
local running = true
if STATE.onCleanup then STATE.onCleanup(function() running = false end) end
if type(genv0.__iwClean) == "function" then
    pcall(genv0.__iwClean, function()
        running = false
        genv0.__flingGen = (genv0.__flingGen or 0) + 1
    end)
end

local function alive()
    if genv0.__flingGen ~= myGen then return false end
    if not running then return false end
    if STATE.alive then return STATE.alive() end
    return true
end

-- ================================================================= config
local cfg = {
    throwPower = false,     -- write our own huge .Velocity on release (bypasses 750/mass cap)
    throwSpeed = 800,       -- magnitude of the manual throw velocity (>100 legit cap)
    walkSpeed = false,
    walkSpeedValue = 60,
    killAim = false,        -- Kill Aim: teleport whoever you're aiming at into the void
    killGrab = false,       -- Kill Grab: same, but only while actually holding a grab
    voidDepth = -1000,      -- verified kill-Y depth (from live test)
    antiAfk = true,
    noNotifications = false,
}

local VOID_X, VOID_Z = 0, 0

-- ================================================================ helpers
local function notify(title, content, duration)
    if cfg.noNotifications then return end
    pcall(function()
        GUI:Notify({ Title = title, Content = content, Duration = duration or 3 })
    end)
end

local function getChar()
    return LP.Character or workspace:FindFirstChild(LP.Name)
end

-- ================================================================= target source
-- Saiko has no setscriptbytecode, so we can't patch the game's GrabbingScript upvalue
-- directly. Instead we wrap RaycastModule.RaycastFromCam (a plain table field on a
-- required ModuleScript - verified replaceable at runtime). The game calls it every frame
-- while you aim, returning (RaycastResult, offset); result.Instance is exactly what your
-- crosshair is over = the grab/throw target. We capture it for Kill Aim / Throw boost.
local RaycastModule
do
    local ps = LP:FindFirstChild("PlayerScripts")
    local mod = ps and ps:FindFirstChild("RaycastModule")
    if mod then
        local ok, m = pcall(require, mod)
        if ok then RaycastModule = m end
    end
end

genv0.__flingAimTarget = nil
if RaycastModule and type(RaycastModule.RaycastFromCam) == "function" and not genv0.__flingRayWrapped then
    local orig = RaycastModule.RaycastFromCam
    genv0.__flingRayOrig = orig
    RaycastModule.RaycastFromCam = function(...)
        local res, off = orig(...)
        if res and res.Instance then
            genv0.__flingAimTarget = res.Instance
        else
            genv0.__flingAimTarget = nil
        end
        return res, off
    end
    genv0.__flingRayWrapped = true
end

local function getAimTarget()
    -- fresh from our hook; drop stale targets that were destroyed/left workspace
    local t = genv0.__flingAimTarget
    if t and t.Parent and t:IsDescendantOf(workspace) then
        return t
    end
    return nil
end

-- the object WE are actually holding via a grab-line (welded to our own GrabParts clone)
local function getGrabbed()
    local ch = getChar()
    if not ch then return nil end
    local gp = ch:FindFirstChild("GrabParts")
    if not gp then return nil end
    local grabPart = gp:FindFirstChild("GrabPart")
    if not grabPart then return nil end
    local w = grabPart:FindFirstChildOfClass("WeldConstraint") or grabPart:FindFirstChildOfClass("Weld")
    local victim = w and w.Part1
    if victim and victim ~= grabPart and victim.Name ~= "LowQualityGrabPartBall"
        and victim:IsA("BasePart") and victim:IsDescendantOf(workspace) then
        return victim
    end
    return nil
end

-- top-level model that owns a basepart (players/props), else the part itself
local function rootModelOf(inst)
    if not inst then return nil end
    return inst:FindFirstAncestorOfClass("Model") or inst
end

-- HumanoidRootPart of a target (teleport whole body); falls back to the part itself
local function hrpOf(target)
    if not target then return nil end
    local model = target:FindFirstAncestorOfClass("Model")
    if model then
        local hrp = model:FindFirstChild("HumanoidRootPart")
        if hrp then return hrp end
    end
    return target:IsA("BasePart") and target or nil
end

local function isPlayerModel(model)
    return model ~= nil and model:FindFirstChildOfClass("Humanoid") ~= nil
end

-- write a big manual velocity into every BasePart of the target, bypassing the game's
-- 750/mass formula and its magnitude-100 cap entirely (game writes legacy .Velocity too)
local function throwBoost(target)
    if not target then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    local vel = cam.CFrame.LookVector * cfg.throwSpeed
    local parts = {}
    if target:IsA("BasePart") then
        parts[#parts + 1] = target
    elseif target:IsA("Model") then
        for _, d in ipairs(target:GetDescendants()) do
            if d:IsA("BasePart") then parts[#parts + 1] = d end
        end
    end
    for _, p in ipairs(parts) do
        pcall(function() p.Velocity = vel end)
        pcall(function() p.AssemblyLinearVelocity = vel end)
    end
end

-- =============================================================== cleanup
genv0.__flingCleanup = function()
    if genv0.__flingGen ~= myGen then return end
    running = false
    genv0.__flingGen = genv0.__flingGen + 1
    -- restore the wrapped RaycastFromCam so we leave no hook behind
    if genv0.__flingRayWrapped and RaycastModule and genv0.__flingRayOrig then
        pcall(function() RaycastModule.RaycastFromCam = genv0.__flingRayOrig end)
        genv0.__flingRayWrapped = nil
        genv0.__flingRayOrig = nil
    end
    genv0.__flingAimTarget = nil
    local rc = genv0.__flingRunConns
    if rc then
        for _, c in ipairs(rc) do pcall(function() c:Disconnect() end) end
        genv0.__flingRunConns = nil
    end
    if GUI and type(GUI.Destroy) == "function" then
        pcall(function() GUI:Destroy() end)
    end
end

-- ==================================================================== GUI
local Window = GUI:CreateWindow({
    Title = "iwakewar: Fling",
    Subtitle = "by iwakewar team",
    Footer = "by iwakewar team",
    Version = "v1.0.0",
    Folder = "iwakewar-fling",
    Icon = "hammer",
    Theme = "Crimson",
    Size = isPhone and UDim2.fromOffset(507, 325) or UDim2.fromOffset(760, 500),
    ToggleKey = Enum.KeyCode.RightShift,
    Topbar = { Height = 40, ButtonsType = "Default" },
    OpenButton = { Enabled = true, Draggable = true, OnlyMobile = true, Scale = 1.1, CornerRadius = UDim.new(0, 6) },
})
GUI._selfUrl = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/FlingThingsAndPeople.luau"

local Tabs = {
    Info = Window:Tab({ Title = "Info", Subtitle = "About the script", Icon = "sfsymbols:info.circle", Border = true }),
    Main = Window:Tab({ Title = "Controls", Subtitle = "Fling settings", Icon = "sfsymbols:gamecontroller", Border = true }),
}
pcall(function() Window:SelectTab(1) end)

-- mobile floating toggle
if isPhone then
    pcall(function() game:GetService("CoreGui").FlingToggle:Destroy() end)
    local sg = Instance.new("ScreenGui")
    sg.Name = "FlingToggle"; sg.ResetOnSpawn = false
    pcall(function() sg.Parent = game:GetService("CoreGui") end)
    if sg.Parent == nil then sg.Parent = PG end
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(40, 40)
    b.Position = UDim2.new(0.5, -20, 0.5, -260)
    b.Text = "F"; b.TextSize = 18
    b.BackgroundColor3 = Color3.fromRGB(30, 32, 40); b.TextColor3 = Color3.new(1, 1, 1)
    b.Parent = sg
    local cc = Instance.new("UICorner"); cc.CornerRadius = UDim.new(0, 8); cc.Parent = b
    local glow = Instance.new("UIStroke")
    glow.Thickness = 2; glow.Color = Color3.fromRGB(255, 60, 60); glow.Transparency = 0.2
    glow.Parent = b
    task.spawn(function()
        while b.Parent do
            pcall(function()
                TweenService:Create(glow, TweenInfo.new(0.8), { Transparency = 0.7 }):Play()
                task.wait(0.85)
                TweenService:Create(glow, TweenInfo.new(0.8), { Transparency = 0.2 }):Play()
                task.wait(0.85)
            end)
        end
    end)
    local drag, ds, sp, moved = false, nil, nil, 0
    b.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            drag, ds, sp, moved = true, i.Position, b.Position, 0
        end
    end)
    b.InputEnded:Connect(function() drag = false end)
    UIS.InputChanged:Connect(function(i)
        if drag and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = i.Position - ds; moved = d.Magnitude
            b.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
        end
    end)
    b.Activated:Connect(function()
        if moved < 12 then pcall(function() Window:Toggle() end) end
    end)
end

-- ---------------------------------------------------------------- Controls
Tabs.Main:Section({ Title = "Main Functions" })

local Status = Tabs.Main:Paragraph({
    Title = "Status",
    Content = "Idle - grab something with E...",
})
local Live = Tabs.Main:Paragraph({
    Title = "Live",
    Content = "holding: none | ws: 16 | throws: 0 | kills: 0",
})

Tabs.Main:Toggle({
    Title = "Throw Power",
    Description = "Writes our own huge velocity on release, bypassing the 750/mass + cap-100 formula",
    Default = false,
    Callback = function(v)
        cfg.throwPower = v
        notify("Fling", v and "Throw Power enabled" or "Throw Power disabled", 2)
    end,
})

Tabs.Main:Slider({
    Title = "Throw speed",
    Description = "Velocity magnitude written on release (legit cap is ~100)",
    Min = 100, Max = 3000, Value = 800, Format = "%.0f",
    Callback = function(v) cfg.throwSpeed = v end,
})

Tabs.Main:Toggle({
    Title = "WalkSpeed",
    Description = "Holds your speed against the server's periodic reset",
    Default = false,
    Callback = function(v)
        cfg.walkSpeed = v
        if not v then
            local hum = getChar() and getChar():FindFirstChildOfClass("Humanoid")
            if hum then pcall(function() hum.WalkSpeed = 16 end) end
        end
        notify("Fling", v and "WalkSpeed enabled" or "WalkSpeed disabled", 2)
    end,
})

Tabs.Main:Slider({
    Title = "WalkSpeed value",
    Description = "Target WalkSpeed (default is 16)",
    Min = 16, Max = 200, Value = 60, Format = "%.0f",
    Callback = function(v) cfg.walkSpeedValue = v end,
})

Tabs.Main:Toggle({
    Title = "Kill Grab",
    Description = "While holding a target, dumps it into the void until the grab drops",
    Default = false,
    Callback = function(v)
        cfg.killGrab = v
        notify("Fling", v and "Kill Grab armed" or "Kill Grab disarmed", 2)
    end,
})

Tabs.Main:Toggle({
    Title = "Kill Aim",
    Description = "Teleport any player you aim at into the void (no grab needed)",
    Default = false,
    Callback = function(v)
        cfg.killAim = v
        notify("Fling", v and "Kill Aim armed" or "Kill Aim disarmed", 2)
    end,
})

Tabs.Main:Section({ Title = "Misc" })

Tabs.Main:Toggle({
    Title = "Anti-AFK",
    Description = "Resets the idle timer so the server never kicks you",
    Default = true,
    Callback = function(v) cfg.antiAfk = v end,
})

Tabs.Main:Toggle({
    Title = "Do not send notifications",
    Description = "Hide all notifications",
    Default = false,
    Callback = function(v) cfg.noNotifications = v end,
})

Tabs.Main:Button({
    Title = "Hide menu",
    Description = "Close the window",
    Callback = function() pcall(function() Window:Hide() end) end,
})

-- ------------------------------------------------------------------- Info
Tabs.Info:Paragraph({
    Title = "Fling Things And People",
    Content = "Throw / WalkSpeed / Kill Grab / Kill Aim\nby iwakewar team\n\n"
        .. "- Throw Power: the game computes throw velocity on the client (750/mass,\n"
        .. "  capped at magnitude 100). We overwrite it with our own .Velocity on release.\n"
        .. "- WalkSpeed: the server just resets WalkSpeed to 16 periodically, so we\n"
        .. "  re-apply every frame (loop-ws).\n"
        .. "- Kill Grab: while you hold a target it's in your network ownership, so we\n"
        .. "  teleport its HumanoidRootPart into the void at Y=-1000 until the grab drops.\n"
        .. "- Kill Aim: uses a hook on RaycastModule.RaycastFromCam to know who you're\n"
        .. "  aiming at and yeets that player into the void - no grab required.\n\n"
        .. "Grab with E for Kill Grab, or just aim + Kill Aim. RightShift opens / closes.",
})

-- =========================================================== status thread
local stats = { throws = 0, kills = 0 }
local lastWasHolding = false
local lastHeld = nil

task.spawn(function()
    while true do
        task.wait(0.5)
        if not alive() then break end
        if GUI.Unloaded then break end
        local hum = getChar() and getChar():FindFirstChildOfClass("Humanoid")
        local ws = hum and hum.WalkSpeed or 0
        local held = getGrabbed()
        local aim = getAimTarget()
        local heldName = "none"
        if held then
            local rm = rootModelOf(held)
            heldName = (rm and rm.Name) or held.Name
        end
        local aimName = "-"
        if aim then
            local am = rootModelOf(aim)
            aimName = (am and am.Name) or aim.Name
        end
        pcall(function()
            Status:SetContent(string.format("%s  |  aim: %s  |  throw: %s  |  killAim: %s  |  ws: %s",
                held and ("holding " .. heldName) or "Idle - grab something with E...",
                aimName,
                cfg.throwPower and ("ON v" .. tostring(cfg.throwSpeed)) or "off",
                cfg.killAim and "ARMED" or "off",
                cfg.walkSpeed and ("ON " .. tostring(cfg.walkSpeedValue)) or ("off (" .. string.format("%.0f", ws) .. ")")))
        end)
        pcall(function()
            Live:SetContent(string.format(
                "holding: %s  |  aim: %s  |  ws now: %.0f  |  throws: %d  |  kills: %d",
                heldName, aimName, ws, stats.throws, stats.kills))
        end)
    end
end)

-- =============================================================== main loop
local runConns = {}
genv0.__flingRunConns = runConns
local lastAfk = os.clock()

runConns[#runConns + 1] = RunService.Heartbeat:Connect(function()
    if not alive() then return end

    local ch = getChar()
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")

    -- walkspeed re-apply every frame
    if cfg.walkSpeed and hum and hum.Health > 0 then
        if hum.WalkSpeed ~= cfg.walkSpeedValue then
            hum.WalkSpeed = cfg.walkSpeedValue
        end
    end

    local held = getGrabbed()

    -- kill grab: while actually holding a target, dump it into the void each frame
    if cfg.killGrab and held then
        local dropTo = hrpOf(held)
        if dropTo then
            pcall(function()
                dropTo.CFrame = CFrame.new(VOID_X, cfg.voidDepth, VOID_Z)
            end)
        end
    end

    -- kill aim: teleport whoever our crosshair is on into the void (no grab needed).
    -- only fires on player models so we don't yeet random props by accident.
    if cfg.killAim then
        local aim = getAimTarget()
        if aim then
            local am = rootModelOf(aim)
            if isPlayerModel(am) then
                local dropTo = hrpOf(aim)
                if dropTo then
                    pcall(function()
                        dropTo.CFrame = CFrame.new(VOID_X, cfg.voidDepth, VOID_Z)
                    end)
                    stats.kills = stats.kills + 1
                end
            end
        end
    end

    -- throw power: remember what we were holding; the instant the grab drops (release),
    -- overwrite the game's capped velocity with our own huge .Velocity for a short window
    -- so the object flies far past the legit 750/mass + cap-100 limit.
    if held then
        lastHeld = held
        lastWasHolding = true
    elseif lastWasHolding and lastHeld and cfg.throwPower then
        throwBoost(rootModelOf(lastHeld))
        stats.throws = stats.throws + 1
        task.spawn(function()
            local t0 = os.clock()
            local tgt = rootModelOf(lastHeld)
            while alive() and os.clock() - t0 < 0.2 do
                throwBoost(tgt)
                task.wait(0.03)
            end
        end)
        lastHeld = nil
        lastWasHolding = false
    else
        lastWasHolding = false
        lastHeld = nil
    end

    -- anti-afk
    if cfg.antiAfk and os.clock() - lastAfk >= 10 then
        lastAfk = os.clock()
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end)

if LP.Idled then
    pcall(function()
        genv0.__flingIdled = LP.Idled:Connect(function()
            if not alive() or not cfg.antiAfk then return end
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end)
        runConns[#runConns + 1] = genv0.__flingIdled
    end)
end

notify("Fling", "Loaded. Grab with E. Toggle with RightShift.", 4)
pcall(function() Window:SetToggleKey(Enum.KeyCode.RightShift) end)
print("[Fling] loaded (Primordial UI)")
