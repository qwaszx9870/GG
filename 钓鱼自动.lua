-- ============================================================
--  MegaFish AutoFarm - 全功能手机端钓鱼脚本
--  基于 Remote Spy 抓包分析生成
--  游戏: Roblox Fishing Game
--  UI: Velvet UI Library (github.com/DexCodeSX/Velvet)
--  适配: 手机端 (Mobile Executor)
-- ============================================================

-- ==================== 加载 Velvet UI 库 ====================
local repo = "https://raw.githubusercontent.com/DexCodeSX/Velvet/main/"
local Velvet = loadstring(game:HttpGet(repo .. "Library.lua"))()
local Icons = loadstring(game:HttpGet(repo .. "addons/Icons.lua"))()

Velvet:SetIcons(Icons)

-- ==================== 服务引用 ====================
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local TweenService = game:GetService("TweenService")

local LP = Players.LocalPlayer
local Events = RS.Events
local RemoteEvents = RS.RemoteEvents

-- ==================== 全局变量 ====================
local Settings = {
    AutoFish = true,
    AutoSell = true,
    AutoClick = true,
    AutoToggleBoat = false,
    AntiAFK = true,
    SmartTP = true,

    FishDelay = 0.35,       -- 钓鱼间隔(秒)
    SellThreshold = 15,     -- 背包满多少条时自动卖鱼
    ClickDelay = 0.08,      -- 点击间隔(秒)
    SellDelay = 1.5,        -- 卖鱼后延迟

    CurrentZone = "8",      -- 当前钓鱼区域
    CurrentSpot = "fl7",    -- 当前钓鱼点

    CatchCount = 0,
    TotalCatch = 0,
    TotalSell = 0,
    SessionStart = tick(),
    ExpGained = 0,
    LastNotify = "",
}

-- ==================== 钓鱼区域数据 ====================
local FishingZones = {
    ["1"] = { name = "新手区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["2"] = { name = "浅海区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["3"] = { name = "珊瑚区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["4"] = { name = "深海区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["5"] = { name = "暗礁区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["6"] = { name = "漩涡区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["7"] = { name = "深渊区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
    ["8"] = { name = "传说区", spots = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"} },
}

-- ==================== 核心功能函数 ====================

-- 获取钓鱼点对象
local function GetFishingSpot()
    local zone = Settings.CurrentZone
    local spot = Settings.CurrentSpot
    local world = workspace:FindFirstChild("Zones")
    if world then
        local w1 = world:FindFirstChild("world1")
        if w1 then
            local z = w1:FindFirstChild(zone)
            if z then
                return z:FindFirstChild(spot)
            end
        end
    end
    return nil
end

-- 传送至钓鱼点
local function TeleportToSpot(spotObj)
    if not spotObj then return false end
    local char = LP.Character
    if not char then return false end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end

    local pos = spotObj.Position
    if spotObj:IsA("Model") then
        local primary = spotObj.PrimaryPart
        if primary then
            pos = primary.Position
        end
    end

    local tweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local tween = TweenService:Create(hrp, tweenInfo, {CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))})
    tween:Play()
    tween.Completed:Wait()
    return true
end

-- 钓鱼函数
local function DoFish()
    local spot = GetFishingSpot()
    if spot then
        Events.CatchFish:FireServer(spot)
        return true
    end
    return false
end

-- 点击函数
local function DoClick()
    Events.Click:FireServer()
end

-- 卖鱼函数
local function DoSell()
    Events.Sell:FireServer("all")
    Settings.TotalSell = Settings.TotalSell + 1
end

-- 切换船
local function DoToggleBoat()
    Events.ToggleBoat:FireServer(true)
end

-- 返回大厅
local function DoReturnTo()
    Events.ReturnTo:FireServer("lobby")
end

-- 自动寻找最佳钓鱼点
local function FindBestSpot()
    local bestSpot = nil
    local world = workspace:FindFirstChild("Zones")
    if world then
        local w1 = world:FindFirstChild("world1")
        if w1 then
            for _, zoneChild in ipairs(w1:GetChildren()) do
                if zoneChild:IsA("Model") or zoneChild:IsA("Folder") then
                    for _, spotChild in ipairs(zoneChild:GetChildren()) do
                        if spotChild:IsA("BasePart") or spotChild:IsA("Model") then
                            local primary = spotChild
                            if spotChild:IsA("Model") then
                                primary = spotChild.PrimaryPart
                            end
                            if primary then
                                local hrp = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
                                local dist = hrp and (hrp.Position - primary.Position).Magnitude or 99999
                                if not bestSpot or dist < bestSpot.dist then
                                    bestSpot = {
                                        obj = spotChild,
                                        zone = zoneChild.Name,
                                        spotName = spotChild.Name,
                                        dist = dist,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return bestSpot
end

-- ==================== 自动钓鱼循环 ====================
local FishLoop
local function StartFishLoop()
    FishLoop = RunService.Heartbeat:Connect(function()
        if not Settings.AutoFish then return end

        local spot = GetFishingSpot()
        if not spot and Settings.SmartTP then
            local best = FindBestSpot()
            if best then
                Settings.CurrentZone = best.zone
                Settings.CurrentSpot = best.spotName
                TeleportToSpot(best.obj)
            end
        end

        DoFish()
        Settings.CatchCount = Settings.CatchCount + 1
        Settings.TotalCatch = Settings.TotalCatch + 1

        if Settings.AutoSell and Settings.CatchCount >= Settings.SellThreshold then
            task.wait(Settings.SellDelay)
            DoSell()
            Settings.CatchCount = 0
        end

        task.wait(Settings.FishDelay)
    end)
end

-- ==================== 自动点击循环 ====================
local ClickLoop
local function StartClickLoop()
    ClickLoop = RunService.Heartbeat:Connect(function()
        if not Settings.AutoClick then return end
        DoClick()
        task.wait(Settings.ClickDelay)
    end)
end

-- ==================== 防AFK ====================
local AntiAFKLoop
local function StartAntiAFK()
    AntiAFKLoop = RunService.Heartbeat:Connect(function()
        if not Settings.AntiAFK then return end
        if VirtualInputManager then
            pcall(function()
                VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 0)
            end)
        end
        task.wait(60)
    end)
end

-- ==================== 通知监听 ====================
local NotifyConnection
local function StartNotifyListener()
    NotifyConnection = Events.Notify.OnClientEvent:Connect(function(msg)
        Settings.LastNotify = tostring(msg)
        local lower = msg:lower()
        if string.find(lower, "no fish") then
            Settings.CatchCount = 0
        elseif string.find(lower, "sold") then
            Velvet:Notify({
                Title = "卖鱼",
                Content = msg,
                Duration = 3,
                Type = "success",
            })
        end
    end)
end

-- ==================== 钓鱼结果监听 ====================
local CatchResultConnection
local function StartCatchListener()
    CatchResultConnection = Events.CatchFish.OnClientEvent:Connect(function(...)
        -- 钓鱼结果回调（可扩展解析）
    end)
end

-- ==================== 统计数据监听 ====================
local ReplicaConnection
local function StartReplicaListener()
    ReplicaConnection = RemoteEvents.ReplicaSet.OnClientEvent:Connect(function(playerId, key, value)
        if type(key) == "table" and key[1] == "exp" then
            Settings.ExpGained = Settings.ExpGained + (tonumber(value) or 0)
        end
    end)
end

-- ==================== 统计信息格式化 ====================
local function GetStatsText()
    local elapsed = tick() - Settings.SessionStart
    local hours = math.floor(elapsed / 3600)
    local mins = math.floor((elapsed % 3600) / 60)
    local secs = math.floor(elapsed % 60)
    local timeStr = string.format("%02d:%02d:%02d", hours, mins, secs)
    local fishPerMin = elapsed > 0 and math.floor(Settings.TotalCatch / (elapsed / 60)) or 0

    return string.format(
        "运行: %s | 钓鱼: %d (背包: %d) | 速率: %d条/分 | 卖鱼: %d次 | 经验: %d | 区域: Zone %s %s",
        timeStr, Settings.TotalCatch, Settings.CatchCount, fishPerMin,
        Settings.TotalSell, Settings.ExpGained, Settings.CurrentZone, Settings.CurrentSpot
    )
end

-- ==================== Velvet UI 构建 ====================
local Window = Velvet:CreateWindow({
    Title = "MegaFish",
    SubTitle = "AutoFarm v2.0",
    ToggleKey = Enum.KeyCode.RightShift,
})

-- 钓鱼 Tab
local FishTab = Window:AddTab("钓鱼", "fish")
local FishSection = FishTab:AddSection("功能开关")

FishSection:AddToggle("AutoFish", {
    Text = "自动钓鱼",
    Default = true,
    Callback = function(v) Settings.AutoFish = v end,
})

FishSection:AddToggle("AutoSell", {
    Text = "自动卖鱼",
    Default = true,
    Callback = function(v) Settings.AutoSell = v end,
})

FishSection:AddToggle("AutoClick", {
    Text = "自动点击",
    Default = true,
    Callback = function(v) Settings.AutoClick = v end,
})

FishSection:AddToggle("AntiAFK", {
    Text = "防挂机AFK",
    Default = true,
    Callback = function(v) Settings.AntiAFK = v end,
})

FishSection:AddToggle("SmartTP", {
    Text = "智能传送",
    Default = true,
    Callback = function(v) Settings.SmartTP = v end,
})

FishSection:AddToggle("AutoBoat", {
    Text = "自动开船",
    Default = false,
    Callback = function(v) Settings.AutoToggleBoat = v end,
})

FishSection:AddDivider()

-- 区域选择
FishSection:AddDropdown("ZoneSelect", {
    Text = "钓鱼区域",
    Values = {
        "Zone 1 - 新手区",
        "Zone 2 - 浅海区",
        "Zone 3 - 珊瑚区",
        "Zone 4 - 深海区",
        "Zone 5 - 暗礁区",
        "Zone 6 - 漩涡区",
        "Zone 7 - 深渊区",
        "Zone 8 - 传说区",
    },
    Default = "Zone 8 - 传说区",
    Callback = function(v)
        local zoneNum = string.match(v, "Zone (%d+)")
        if zoneNum then
            Settings.CurrentZone = zoneNum
            Velvet:Notify({
                Title = "区域切换",
                Content = "已切换到 Zone " .. zoneNum .. " - " .. FishingZones[zoneNum].name,
                Duration = 2,
                Type = "info",
            })
        end
    end,
})

FishSection:AddDropdown("SpotSelect", {
    Text = "钓鱼点",
    Values = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"},
    Default = "fl7",
    Callback = function(v)
        Settings.CurrentSpot = v
        Velvet:Notify({
            Title = "钓点切换",
            Content = "已切换到 " .. v,
            Duration = 2,
            Type = "info",
        })
    end,
})

FishSection:AddDivider()

-- 快捷操作
FishSection:AddButton({
    Text = "手动钓鱼",
    Callback = function()
        if DoFish() then
            Velvet:Notify({Title = "钓鱼", Content = "已发送钓鱼请求", Duration = 2, Type = "success"})
        else
            Velvet:Notify({Title = "错误", Content = "钓鱼点不存在!", Duration = 3, Type = "error"})
        end
    end,
})

FishSection:AddButton({
    Text = "一键卖鱼",
    Callback = function()
        DoSell()
        Settings.CatchCount = 0
        Velvet:Notify({Title = "卖鱼", Content = "已卖出所有鱼", Duration = 2, Type = "success"})
    end,
})

FishSection:AddButton({
    Text = "开/关船",
    Callback = function()
        DoToggleBoat()
        Velvet:Notify({Title = "船只", Content = "已切换船只状态", Duration = 2, Type = "info"})
    end,
})

FishSection:AddButton({
    Text = "返回大厅",
    Callback = function()
        DoReturnTo()
        Velvet:Notify({Title = "传送", Content = "正在返回大厅...", Duration = 2, Type = "info"})
    end,
})

FishSection:AddButton({
    Text = "传送到最近钓鱼点",
    Callback = function()
        local best = FindBestSpot()
        if best then
            Settings.CurrentZone = best.zone
            Settings.CurrentSpot = best.spotName
            TeleportToSpot(best.obj)
            Velvet:Notify({
                Title = "传送",
                Content = "已传送到 Zone " .. best.zone .. " " .. best.spotName,
                Duration = 2,
                Type = "success",
            })
        else
            Velvet:Notify({Title = "错误", Content = "未找到可用钓鱼点!", Duration = 3, Type = "error"})
        end
    end,
})

-- 设置 Tab
local SettingsTab = Window:AddTab("设置", "cog")
local SettingsSection = SettingsTab:AddSection("参数调节")

SettingsSection:AddSlider("FishDelay", {
    Text = "钓鱼间隔",
    Min = 0.1,
    Max = 2.0,
    Default = Settings.FishDelay,
    Suffix = "秒",
    Callback = function(v) Settings.FishDelay = v end,
})

SettingsSection:AddSlider("SellThreshold", {
    Text = "卖鱼阈值",
    Min = 5,
    Max = 50,
    Default = Settings.SellThreshold,
    Suffix = "条",
    Callback = function(v) Settings.SellThreshold = math.floor(v) end,
})

SettingsSection:AddSlider("ClickDelay", {
    Text = "点击间隔",
    Min = 0.01,
    Max = 0.5,
    Default = Settings.ClickDelay,
    Suffix = "秒",
    Callback = function(v) Settings.ClickDelay = v end,
})

SettingsSection:AddDivider()

SettingsSection:AddButton({
    Text = "重置统计数据",
    Callback = function()
        Settings.TotalCatch = 0
        Settings.CatchCount = 0
        Settings.TotalSell = 0
        Settings.ExpGained = 0
        Settings.SessionStart = tick()
        Velvet:Notify({Title = "统计", Content = "统计数据已重置", Duration = 2, Type = "info"})
    end,
})

SettingsSection:AddButton({
    Text = "关闭脚本",
    Callback = function()
        if FishLoop then FishLoop:Disconnect() end
        if ClickLoop then ClickLoop:Disconnect() end
        if AntiAFKLoop then AntiAFKLoop:Disconnect() end
        if NotifyConnection then NotifyConnection:Disconnect() end
        if CatchResultConnection then CatchResultConnection:Disconnect() end
        if ReplicaConnection then ReplicaConnection:Disconnect() end
        Window:Destroy()
        Velvet:Notify({Title = "关闭", Content = "MegaFish 已关闭, 感谢使用!", Duration = 3, Type = "info"})
    end,
})

-- 统计 Tab
local StatsTab = Window:AddTab("统计", "chart")
local StatsSection = StatsTab:AddSection("实时数据")

local StatsParagraph = StatsSection:AddParagraph({
    Title = "运行状态",
    Content = GetStatsText(),
})

-- ==================== 启动所有功能 ====================
local function StartAll()
    StartFishLoop()
    StartClickLoop()
    StartAntiAFK()

    pcall(StartNotifyListener)
    pcall(StartCatchListener)
    pcall(StartReplicaListener)

    -- 统计更新
    spawn(function()
        while task.wait(1) do
            pcall(function()
                StatsParagraph:Set({
                    Title = "运行状态",
                    Content = GetStatsText(),
                })
            end)
        end
    end)

    Velvet:Notify({
        Title = "MegaFish",
        Content = "全功能脚本已启动! 当前区域: Zone " .. Settings.CurrentZone .. " " .. Settings.CurrentSpot,
        Duration = 4,
        Type = "success",
    })
end

local function SafeStart()
    local success, err = pcall(StartAll)
    if not success then
        warn("MegaFish 启动失败: " .. tostring(err))
        Velvet:Notify({
            Title = "启动失败",
            Content = tostring(err),
            Duration = 5,
            Type = "error",
        })
    end
end

spawn(function()
    task.wait(1)
    SafeStart()
end)

return Window