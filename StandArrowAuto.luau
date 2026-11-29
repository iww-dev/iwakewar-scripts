-- Stand Upright Rebooted - Arrow Auto Opener
-- by iwakewar team
-- GUI: gui-lib/PrimordialUI.luau
-- PlaceId 8540168650

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local genv0 = getgenv()

genv0.__standArrowGen = (genv0.__standArrowGen or 0) + 1
local myGen = genv0.__standArrowGen

if genv0.__standArrowUI and type(genv0.__standArrowUI.Destroy) == "function" then
    pcall(function() genv0.__standArrowUI:Destroy() end)
end

local LIB_URL = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/gui-lib/PrimordialUI.luau"
local WINDUI_URL = "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"
local GUI
do
    local ok, res = pcall(function()
        return loadstring(game:HttpGet(LIB_URL))()
    end)
    if ok and type(res) == "table" and type(res.CreateWindow) == "function" then
        GUI = res
    else
        warn("[StandArrows] PrimordialUI failed to load (" .. tostring(res) .. "), falling back to WindUI")
        GUI = loadstring(game:HttpGet(WINDUI_URL))()
        GUI.__fallback = true
    end
end
genv0.__standArrowUI = GUI

local STATE = getgenv().STATE or {}
local running = true
if STATE.onCleanup then STATE.onCleanup(function() running = false end) end
if type(genv0.__iwClean) == "function" then
    pcall(genv0.__iwClean, function()
        running = false
        genv0.__standArrowGen = (genv0.__standArrowGen or 0) + 1
    end)
end

local function alive()
    if genv0.__standArrowGen ~= myGen then return false end
    if not running then return false end
    if STATE.alive then return STATE.alive() end
    return true
end

local ItemData = require(ReplicatedStorage.Modules.ItemData)
local StandNameConvert = ReplicatedStorage:WaitForChild("StandNameConvert")

local ARROW_NAMES = {
    ["Stand Arrow"] = true,
    ["Charged Arrow"] = true,
    ["Locked Stand Arrow"] = true,
    ["Beginner Arrow"] = true,
    ["Requiem Arrow"] = true,
    ["Color Requiem Arrow"] = true,
    ["Anniversary Arrow"] = true,
    ["Transcended Arrow"] = true,
    ["Divine Arrow"] = true,
    ["Locked Divine Arrow"] = true,
}

local ATTRIBUTE_NAMES = {
    "Any", "None", "Strong", "Powerful", "Tough", "Godly", "Manic", "Daemon",
    "Legendary", "Hacker", "Glass Cannon", "Scourge", "Invincible", "Tragic",
    "Enrage", "Lethargic", "Sloppy", "Fair", "Super Fair", "Unique", "Mysterious",
    "Supportive", "Pathetic", "Godmode", "Far", "Vanilla Ice", "Chub Cat",
}

local cfg = {
    autoOpen = false,
    keepStands = {},        -- internal stand IDs; empty = keep any
    keepAttributes = {},    -- empty = keep any attribute
    deleteUnwanted = true,  -- use Rokakaka when an unwanted stand is rolled
    delayBetween = 0.8,
    noNotifications = false,
}

local stats = { opened = 0, kept = 0, deleted = 0, errors = 0 }
local results = {}
local RESULT_PATH = "iwakewar/stand_arrow_results.json"

local function notify(title, content, duration)
    if cfg.noNotifications then return end
    pcall(function()
        GUI:Notify({ Title = title, Content = content, Duration = duration or 3 })
    end)
end

local function getChar()
    return LP.Character or workspace:FindFirstChild(LP.Name)
end

local function getHumanoid()
    local ch = getChar()
    return ch and ch:FindFirstChildOfClass("Humanoid")
end

local function dataValue(name)
    local data = LP:FindFirstChild("Data")
    local value = data and data:FindFirstChild(name)
    return value and value.Value or nil
end

local function snapshot()
    return {
        stand = dataValue("Stand"),
        attribute = dataValue("Attri"),
        guid = dataValue("GUID"),
    }
end

local function displayStand(internal)
    if not internal or internal == "None" then return "None" end
    local value = StandNameConvert:FindFirstChild(internal)
    return (value and value.Value) or internal
end

local function isArrow(tool)
    return tool and tool:IsA("Tool")
        and (ARROW_NAMES[tool.Name] or (tool.Name:find("Arrow", 1, true) and ItemData[tool.Name] ~= nil))
end

local function findArrow()
    for _, tool in ipairs(LP.Backpack:GetChildren()) do
        if isArrow(tool) then return tool end
    end
    local ch = getChar()
    if ch then
        for _, tool in ipairs(ch:GetChildren()) do
            if isArrow(tool) then return tool end
        end
    end
    return nil
end

local function findTool(name)
    local tool = LP.Backpack:FindFirstChild(name)
    if tool then return tool end
    local ch = getChar()
    return ch and ch:FindFirstChild(name)
end

local function clickPrompt(buttonName, delay)
    local prompt = PG:FindFirstChild("newPromptGUI")
    local frame = prompt and prompt:FindFirstChild("MainFrame")
    if not frame then return false end

    local t0 = os.clock()
    while alive() and not frame.Visible and os.clock() - t0 < 4 do
        task.wait(0.05)
    end
    if not frame.Visible then return false end

    task.wait(delay or 1)
    local button = frame:FindFirstChild(buttonName)
    if not button then return false end

    local ok, connections = pcall(getconnections, button.MouseButton1Click)
    if ok and connections then
        for _, connection in ipairs(connections) do
            pcall(function() connection.Function() end)
        end
    end
    return true
end

local function useTool(tool, promptDelay)
    if not tool or not alive() then return nil end
    local hum = getHumanoid()
    if not hum or hum.Health <= 0 then return nil end

    if tool.Parent ~= getChar() then
        hum:EquipTool(tool)
        task.wait(0.3)
    end
    if tool.Parent ~= getChar() then return nil end

    local before = snapshot()
    tool:Activate()

    -- SkipItemPrompt may bypass the GUI entirely, so a missing prompt is not fatal.
    clickPrompt("YesButton", promptDelay)

    local t0 = os.clock()
    while alive() and os.clock() - t0 < 20 do
        local current = snapshot()
        local consumed = tool.Parent ~= LP.Backpack and tool.Parent ~= getChar()
        local changed = current.stand ~= before.stand or current.attribute ~= before.attribute
        if consumed or (changed and os.clock() - t0 > 3.4) then
            task.wait(0.4)
            return snapshot()
        end
        task.wait(0.1)
    end

    return nil
end

local function matches(result)
    local standOk = #cfg.keepStands == 0 or table.find(cfg.keepStands, result.stand) ~= nil
    local attributeOk = #cfg.keepAttributes == 0 or table.find(cfg.keepAttributes, result.attribute) ~= nil
    return standOk and attributeOk
end

local function deleteCurrentStand()
    local tool = findTool("Rokakaka")
    if not tool then return false end
    local result = useTool(tool, 1)
    return result ~= nil and result.stand == "None"
end

local function loadResults()
    pcall(function()
        makefolder("iwakewar")
        if type(isfile) == "function" and isfile(RESULT_PATH) then
            local ok, decoded = pcall(function()
                return HttpService:JSONDecode(readfile(RESULT_PATH))
            end)
            if ok and type(decoded) == "table" then results = decoded end
        end
    end)
end

local function saveResults()
    pcall(function()
        makefolder("iwakewar")
        writefile(RESULT_PATH, HttpService:JSONEncode(results))
    end)
end

loadResults()

-- ==================================================================== GUI
local Window = GUI:CreateWindow({
    Title = "iwakewar: Stand Arrows",
    Subtitle = "by iwakewar team",
    Footer = "by iwakewar team",
    Version = "v1.0.0",
    Folder = "iwakewar-stand-arrows",
    Icon = "arrow",
    Theme = "Crimson",
    Size = isPhone and UDim2.fromOffset(507, 325) or UDim2.fromOffset(760, 500),
    ToggleKey = Enum.KeyCode.RightShift,
    Topbar = { Height = 40, ButtonsType = "Default" },
    OpenButton = { Enabled = true, Draggable = true, OnlyMobile = true, Scale = 1.1, CornerRadius = UDim.new(0, 6) },
})
GUI._selfUrl = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/StandArrowAuto.luau"

local Tabs = {
    Main = Window:Tab({ Title = "Arrows", Subtitle = "Auto-open and filter", Icon = "sfsymbols:arrow", Border = true }),
    Results = Window:Tab({ Title = "Results", Subtitle = "Collected drops", Icon = "sfsymbols:list", Border = true }),
    Info = Window:Tab({ Title = "Info", Subtitle = "How it works", Icon = "sfsymbols:info.circle", Border = true }),
}
pcall(function() Window:SelectTab(1) end)

local Status = Tabs.Main:Paragraph({ Title = "Status", Content = "Idle - add arrows to your Backpack." })
local LastResult = Tabs.Main:Paragraph({ Title = "Last result", Content = "none" })

local standValues = { "Any" }
local displayToInternal = {}
for _, value in ipairs(StandNameConvert:GetChildren()) do
    if value:IsA("StringValue") and value.Value ~= "" then
        table.insert(standValues, value.Value)
        displayToInternal[value.Value] = value.Name
    end
end
table.sort(standValues, function(a, b)
    if a == "Any" then return true end
    if b == "Any" then return false end
    return a < b
end)

Tabs.Main:Section({ Title = "Automation" })
Tabs.Main:Button({
    Title = "Open all arrows",
    Description = "Uses every arrow in your Backpack, then stops",
    Callback = function()
        if cfg.autoOpen then return end
        cfg.autoOpen = true
        notify("Stand Arrows", "Auto-open started", 2)
    end,
})
Tabs.Main:Button({
    Title = "Stop",
    Description = "Stop after the current arrow finishes",
    Callback = function()
        cfg.autoOpen = false
        notify("Stand Arrows", "Stopping after the current arrow", 2)
    end,
})

Tabs.Main:Section({ Title = "Filters" })
Tabs.Main:Dropdown({
    Title = "Keep stand",
    Description = "Any = keep every stand; otherwise keep only this stand",
    Values = standValues,
    Value = "Any",
    Callback = function(value)
        if value == "Any" then
            cfg.keepStands = {}
        else
            cfg.keepStands = { displayToInternal[value] or value }
        end
    end,
})
Tabs.Main:Dropdown({
    Title = "Keep attribute",
    Description = "Any = keep every rarity/attribute",
    Values = ATTRIBUTE_NAMES,
    Value = "Any",
    Callback = function(value)
        cfg.keepAttributes = (value == "Any") and {} or { value }
    end,
})
Tabs.Main:Toggle({
    Title = "Delete unwanted stands",
    Description = "Uses a Rokakaka from your Backpack when a roll does not match",
    Default = true,
    Callback = function(value) cfg.deleteUnwanted = value end,
})
Tabs.Main:Slider({
    Title = "Delay between arrows",
    Description = "Seconds to wait after each finished arrow",
    Min = 0.2, Max = 5, Value = 0.8, Format = "%.1f s",
    Callback = function(value) cfg.delayBetween = value end,
})
Tabs.Main:Toggle({
    Title = "Do not send notifications",
    Description = "Hide PrimordialUI notifications",
    Default = false,
    Callback = function(value) cfg.noNotifications = value end,
})

local Summary = Tabs.Results:Paragraph({
    Title = "Summary",
    Content = string.format("opened: %d | kept: %d | deleted: %d | errors: %d", stats.opened, stats.kept, stats.deleted, stats.errors),
})
Tabs.Results:Button({
    Title = "Copy results",
    Description = "Copy every recorded stand/attribute as JSON",
    Callback = function()
        local text = HttpService:JSONEncode(results)
        local copied = false
        for _, name in ipairs({ "setclipboard", "clipboard", "writeclipboard", "toclipboard" }) do
            local fn = getgenv()[name] or rawget(_G, name)
            if type(fn) == "function" and pcall(fn, text) then
                copied = true
                break
            end
        end
        notify("Stand Arrows", copied and "Results copied" or "Clipboard API unavailable", 2)
    end,
})
Tabs.Results:Button({
    Title = "Clear results",
    Description = "Clear the saved result history",
    Callback = function()
        results = {}
        saveResults()
        Summary:SetContent("opened: 0 | kept: 0 | deleted: 0 | errors: 0")
        notify("Stand Arrows", "Results cleared", 2)
    end,
})

Tabs.Info:Paragraph({
    Title = "Stand Arrow Auto Opener",
    Content = "Automatically uses existing arrows from your Backpack.\n\n"
        .. "The client fires ReplicatedStorage.Events.UseItem with no arguments.\n"
        .. "The server removes the current stand, plays the arrow animation and rolls a new one.\n"
        .. "The script confirms the normal item prompt, records Stand/Attri/GUID and optionally\n"
        .. "uses Rokakaka to delete unwanted stands.\n\n"
        .. "Results are saved to Saiko/workspace/iwakewar/stand_arrow_results.json.\n"
        .. "Press RightShift to open or close this menu.",
})

-- =============================================================== main loop
task.spawn(function()
    while alive() do
        if not cfg.autoOpen then
            task.wait(0.2)
        else
            local arrow = findArrow()
            if not arrow then
                cfg.autoOpen = false
                Status:SetContent("Finished - no arrows left in Backpack.")
                notify("Stand Arrows", string.format("Finished: %d opened, %d kept, %d deleted", stats.opened, stats.kept, stats.deleted), 5)
                break
            end

            local arrowName = arrow.Name
            local item = ItemData[arrowName]
            Status:SetContent("Using " .. arrowName .. "...")
            local result = useTool(arrow, item and item.PromptDelay or 1)

            if not result then
                stats.errors = stats.errors + 1
                Status:SetContent("Arrow use timed out - stopping to avoid a loop.")
                cfg.autoOpen = false
                notify("Stand Arrows", "Arrow use timed out", 4)
                break
            end

            stats.opened = stats.opened + 1
            local kept = matches(result)
            if kept then stats.kept = stats.kept + 1 end

            table.insert(results, {
                time = os.date("%Y-%m-%d %H:%M:%S"),
                arrow = arrowName,
                stand = result.stand,
                standName = displayStand(result.stand),
                attribute = result.attribute,
                guid = result.guid,
                kept = kept,
            })
            saveResults()

            if not kept and cfg.deleteUnwanted then
                Status:SetContent("Unwanted " .. displayStand(result.stand) .. " / " .. tostring(result.attribute) .. " - deleting...")
                if deleteCurrentStand() then
                    stats.deleted = stats.deleted + 1
                else
                    notify("Stand Arrows", "No Rokakaka - unwanted stand left for the next arrow", 3)
                end
            end

            LastResult:SetContent(string.format("%s / %s - %s", displayStand(result.stand), tostring(result.attribute), kept and "KEPT" or "unwanted"))
            Summary:SetContent(string.format("opened: %d | kept: %d | deleted: %d | errors: %d", stats.opened, stats.kept, stats.deleted, stats.errors))
            Status:SetContent("Waiting before the next arrow...")
            task.wait(cfg.delayBetween)
        end
    end
end)

genv0.__standArrowCleanup = function()
    if genv0.__standArrowGen ~= myGen then return end
    running = false
    genv0.__standArrowGen = genv0.__standArrowGen + 1
    cfg.autoOpen = false
    if GUI and type(GUI.Destroy) == "function" then
        pcall(function() GUI:Destroy() end)
    end
end

notify("Stand Arrows", "Loaded. Add arrows to your Backpack and press Open all arrows.", 4)
pcall(function() Window:SetToggleKey(Enum.KeyCode.RightShift) end)
print("[StandArrows] loaded (Primordial UI)")
