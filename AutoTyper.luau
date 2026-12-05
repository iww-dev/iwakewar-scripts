-- Spelling Race solver (learn audioId->word, auto-type known words at random 200-700 WPM)
-- by iwakewar team (Primordial UI)  |  Game: Spelling Race (Team Ry), place 17664585395
-- GUI: gui-lib/PrimordialUI.luau
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer
local isPhone = UIS.TouchEnabled and not UIS.KeyboardEnabled

local cfg = {
    enabled = true,
    minWpm = 200,
    maxWpm = 700,
    jitter = true,
    learn = true,          -- запоминать слова из раскрытий
}

local SAVE_FILE = "SpellingRace_words.txt"

local LIB_URL = "https://raw.githubusercontent.com/iww-dev/iwakewar-scripts/refs/heads/main/gui-lib/PrimordialUI.luau"

local genv0 = getgenv()
if genv0.__typeUI and type(genv0.__typeUI.Destroy) == "function" then
    pcall(function() genv0.__typeUI:Destroy() end)
end

local GUI = loadstring(game:HttpGet(LIB_URL))()
genv0.__typeUI = GUI

local Window = GUI:CreateWindow({
    Title = "Spelling Race Solver",
    Subtitle = "by iwakewar team",
    Footer = "by iwakewar team",
    Version = "v3 (learn+type)",
    Size = isPhone and UDim2.fromOffset(507, 340) or UDim2.fromOffset(780, 480),
    ToggleKey = Enum.KeyCode.RightShift,
})

local Tabs = {
    Main = Window:Tab({ Title = "Main", Subtitle = "Auto typing" }),
    Info = Window:Tab({ Title = "Info", Subtitle = "About the script" }),
}
Window:SelectTab(1)

-- word database (audioId -> word), persisted to disk when possible
local wordMap = genv0.__srWordMap or {}
genv0.__srWordMap = wordMap
local function loadMap()
    pcall(function()
        if isfile and isfile(SAVE_FILE) then
            for line in string.split(readfile(SAVE_FILE), "\n") do
                local a, w = line:match("^(.-)\t(.+)$")
                if a and w and w ~= "" then wordMap[a] = w end
            end
        end
    end)
end
local function saveMap()
    pcall(function()
        if writefile then
            local out = {}
            for a, w in pairs(wordMap) do out[#out + 1] = a .. "\t" .. w end
            writefile(SAVE_FILE, table.concat(out, "\n"))
        end
    end)
end
loadMap()

local function mapCount()
    local n = 0
    for _ in pairs(wordMap) do n = n + 1 end
    return n
end

-- Main ------------------------------------------------------------------
Tabs.Main:Section({ Title = "Automation" })
Tabs.Main:Toggle({
    Title = "Auto-type",
    Description = "Type any word the solver has already learned",
    Default = cfg.enabled,
    Callback = function(v) cfg.enabled = v end,
})
Tabs.Main:Slider({
    Title = "Min WPM", Min = 50, Max = 700, Value = 200, Format = "%d",
    Callback = function(v) cfg.minWpm = math.floor(v) end,
})
Tabs.Main:Slider({
    Title = "Max WPM", Min = 100, Max = 1000, Value = 700, Format = "%d",
    Callback = function(v) cfg.maxWpm = math.floor(v) end,
})
Tabs.Main:Toggle({
    Title = "Learn words",
    Description = "Remember audioId->word from each round reveal",
    Default = true,
    Callback = function(v) cfg.learn = v end,
})
Tabs.Main:Toggle({
    Title = "Humanize",
    Description = "Random pause jitter between letters",
    Default = true,
    Callback = function(v) cfg.jitter = v end,
})
local statusPara = Tabs.Main:Paragraph({ Title = "Status", Content = "idle" })
Tabs.Main:Button({
    Title = "Clear learned words",
    Callback = function()
        for k in pairs(wordMap) do wordMap[k] = nil end
        saveMap()
        pcall(function() statusPara:SetContent("word list cleared") end)
    end,
})

-- Info ------------------------------------------------------------------
Tabs.Info:Section({ Title = "About" })
Tabs.Info:Paragraph({
    Title = "How it works",
    Content = "Spelling Race is a dictation game: the word is only spoken (audio), and the client does not have the word text during the round. This solver learns audioId->word from every round reveal and saves it to disk. When a known word comes up again, it types it at a random WPM and submits.\n\nThe very first time a brand-new word appears, it cannot be known yet (it is revealed only at round end) - after that it is auto-typed forever.",
})

-- ===== core =====
local genv = getgenv()
genv.__typeGen = (genv.__typeGen or 0) + 1
local myGen = genv.__typeGen
local STATE = STATE or {}
local running = true
if STATE.onCleanup then STATE.onCleanup(function() running = false end) end
local function alive()
    if genv.__typeGen ~= myGen then return false end
    if not running then return false end
    if STATE.alive then return STATE.alive() end
    return true
end

local function getTopicControl()
    local RCF = RS:FindFirstChild("RoundControlFolder")
    return RCF and RCF:FindFirstChild("TopicControl")
end

local function getAnswerGui()
    local gp = LP:FindFirstChild("PlayerGui")
    local G = gp and gp:FindFirstChild("Gameplay")
    return G and G:FindFirstChild("AnswerInputGui")
end

local function audioId()
    local TC = getTopicControl()
    local v = TC and TC:FindFirstChild("TopicAudioId")
    return v and v.Value or nil
end

local function resultWord()
    local A = getAnswerGui()
    if not A then return nil end
    for _, d in ipairs(A:GetDescendants()) do
        if d.Name == "ResultLabel" then
            local w = (d.Text or ""):gsub("<[^>]*>", ""):gsub("^%s+", ""):gsub("%s+$", "")
            if w ~= "" then return w end
            return nil
        end
    end
    return nil
end

local function answerBox()
    local A = getAnswerGui()
    if not A then return nil end
    for _, d in ipairs(A:GetDescendants()) do
        if d:IsA("TextBox") and d.PlaceholderText == "Type Answer Here" then return d end
    end
    return nil
end

local function setStatus(s) pcall(function() statusPara:SetContent(s) end) end

local function typeAndSubmit(word)
    local tb = answerBox()
    if not tb then return false, "no box" end
    local lo = math.min(cfg.minWpm, cfg.maxWpm)
    local hi = math.max(cfg.minWpm, cfg.maxWpm)
    local wpm = math.random(lo, hi)
    local base = 12 / wpm
    pcall(function() tb:CaptureFocus() end)
    if not pcall(function() tb.Text = "" end) then return false, "locked" end
    for i = 1, #word do
        if not alive() or not cfg.enabled then return false, "cancelled" end
        local delay = base
        if cfg.jitter then delay = base * (0.75 + math.random() * 0.5) end
        tb.Text = word:sub(1, i)
        task.wait(delay)
    end
    pcall(function()
        VIM:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
        VIM:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
    end)
    for _, c in ipairs(getconnections(tb.FocusLost)) do
        pcall(function() c.Function(true) end)
    end
    return true, wpm
end

task.spawn(function()
    print("[SpellingRace] ready; learned=" .. mapCount())
    local curAudio = nil
    local typedForAudio = nil
    while alive() do
        if cfg.enabled then
            local a = audioId()
            local rw = resultWord()
            if a and a ~= "" then
                if a ~= curAudio then
                    curAudio = a
                    typedForAudio = nil
                end
                if rw then
                    -- reveal of round `a`: learn the word
                    if cfg.learn and wordMap[a] ~= rw then
                        wordMap[a] = rw
                        saveMap()
                        setStatus(string.format("learned %q (%d words)", rw, mapCount()))
                    end
                elseif wordMap[a] and typedForAudio ~= a then
                    -- active round with a known word -> type it
                    typedForAudio = a
                    local ok, info = typeAndSubmit(wordMap[a])
                    if ok then
                        print(string.format("[SpellingRace] typed %q @ ~%d WPM", wordMap[a], info))
                        setStatus(string.format("typed %q @ ~%d WPM | %d known", wordMap[a], info, mapCount()))
                    end
                end
            end
            task.wait(0.1)
        else
            task.wait(0.3)
        end
    end
end)

print("[SpellingRace] loaded (Primordial UI)")
