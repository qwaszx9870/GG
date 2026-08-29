-- ===================================================================
--  MegaFish AutoFarm - 全功能手机端钓鱼脚本
--  ===================================================================
--  数据来源: Remote Spy 抓包分析 (7个RemoteEvent全覆盖)
--  游戏引擎: Roblox (Fishing Game)
--  UI框架:  Velvet UI Library (github.com/DexCodeSX/Velvet)
--  适配平台: 手机端 (Mobile Executor / Arceus X / Delta / CodeX)
--  ===================================================================
--  抓包时间: 2026-08-29 05:04:44 UTC
--  抓包工具: Cobalt Remote Spy
--  分析事件: CatchFish, Click, Sell, ToggleBoat, ReturnTo,
--             ReplicaSet, Notify
--  ===================================================================

-- ==================== [1] 加载 Velvet UI 库 ====================
-- Velvet 是一个轻量级、高性能的 Roblox 脚本 UI 库
-- 仓库地址: github.com/DexCodeSX/Velvet
-- 文档: https://dexcodesx.gitbook.io/Velvet
local VELVET_REPO = "https://raw.githubusercontent.com/DexCodeSX/Velvet/main/"

local Velvet, Icons
local uiLoadSuccess = false

-- 尝试加载 Velvet 主库
local success, err = pcall(function()
    Velvet = loadstring(game:HttpGet(VELVET_REPO .. "Library.lua"))()
end)
if not success then
    warn("[MegaFish] Velvet 库加载失败: " .. tostring(err))
    error("Velvet UI 库加载失败，请检查网络连接后重试")
end

-- 尝试加载图标包
success, err = pcall(function()
    Icons = loadstring(game:HttpGet(VELVET_REPO .. "addons/Icons.lua"))()
end)
if success and Icons then
    Velvet:SetIcons(Icons)
    uiLoadSuccess = true
else
    warn("[MegaFish] 图标包加载失败，将使用默认图标: " .. tostring(err))
    uiLoadSuccess = true -- 图标不是必需的，UI 仍可正常使用
end

-- ==================== [2] 服务引用与初始化 ====================
-- Roblox 核心服务
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local TweenService = game:GetService("TweenService")
local TeleportService = game:GetService("TeleportService")
local StarterGui = game:GetService("StarterGui")

-- 获取本地玩家
local LP = Players.LocalPlayer
if not LP then
    error("[MegaFish] 无法获取本地玩家，请确保已进入游戏")
end

-- ==================== [3] RemoteEvent 路径映射 ====================
-- 以下路径均来自 Remote Spy 日志，已逐一校验
-- 日志路径格式: game:GetService("ReplicatedStorage").Events.XXX
-- 日志路径格式: game:GetService("ReplicatedStorage").RemoteEvents.XXX
-- 使用带超时的 WaitForChild，防止在不适配的游戏里无限等待

local WAIT_TIMEOUT = 10  -- 超时秒数

local Events = RS:FindFirstChild("Events")
if not Events then
    local start = tick()
    repeat
        Events = RS:FindFirstChild("Events")
        task.wait(0.5)
    until Events or (tick() - start > WAIT_TIMEOUT)
end
if not Events then
    error("[MegaFish] 未找到 RS.Events，请确认正在正确的钓鱼游戏中运行此脚本")
end

local RemoteEvents = RS:FindFirstChild("RemoteEvents")
if not RemoteEvents then
    local start = tick()
    repeat
        RemoteEvents = RS:FindFirstChild("RemoteEvents")
        task.wait(0.5)
    until RemoteEvents or (tick() - start > WAIT_TIMEOUT)
end
if not RemoteEvents then
    error("[MegaFish] 未找到 RS.RemoteEvents，请确认正在正确的钓鱼游戏中运行此脚本")
end

-- 具体事件引用（使用 FindFirstChild 安全获取，不存在则跳过）
local CatchFishEvent = Events:FindFirstChild("CatchFish")
local ClickEvent = Events:FindFirstChild("Click")
local SellEvent = Events:FindFirstChild("Sell")
local ToggleBoatEvent = Events:FindFirstChild("ToggleBoat")
local ReturnToEvent = Events:FindFirstChild("ReturnTo")
local NotifyEvent = Events:FindFirstChild("Notify")
local ReplicaSetEvent = RemoteEvents:FindFirstChild("ReplicaSet")

-- 核心事件校验
if not CatchFishEvent then
    error("[MegaFish] 未找到 CatchFish 事件，请确认游戏正确")
end

-- ==================== [4] 全局配置与状态 ====================
local Settings = {
    -- 功能开关（全部默认关闭，需手动在UI中开启）
    AutoFish = false,           -- 自动钓鱼
    AutoSell = false,           -- 自动卖鱼
    AutoClick = false,          -- 自动点击（小游戏辅助）
    AntiAFK = false,            -- 防挂机踢出
    SmartTP = false,            -- 智能传送（自动寻找最近钓鱼点）
    AutoBoat = false,           -- 自动开船
    AutoReturn = false,         -- 自动返回大厅（背包满时）
    ZoneRotation = false,       -- 区域轮换钓鱼
    CatchNotify = false,        -- 钓鱼结果通知

    -- 时间参数
    FishDelay = 0.35,           -- 钓鱼间隔(秒)，默认0.35
    SellThreshold = 15,         -- 背包阈值(条)，达到后自动卖鱼
    ClickDelay = 0.08,          -- 点击间隔(秒)，默认0.08
    SellDelay = 1.5,            -- 卖鱼后冷却(秒)
    BoatDelay = 5.0,            -- 开船间隔(秒)
    ReturnDelay = 3.0,          -- 返回大厅后等待(秒)
    RotationDelay = 30.0,       -- 区域轮换间隔(秒)
    ReconnectDelay = 3.0,       -- 重连等待(秒)

    -- 区域配置
    CurrentZone = "8",          -- 当前区域编号
    CurrentSpot = "fl7",        -- 当前钓点编号

    -- 统计数据
    CatchCount = 0,             -- 当前背包鱼数
    TotalCatch = 0,             -- 总钓鱼次数
    TotalSell = 0,              -- 总卖鱼次数
    TotalFishCaught = 0,        -- 实际钓到鱼的数量
    TotalExpGained = 0,         -- 累计获得经验
    TotalGoldEarned = 0,        -- 累计获得金币
    SessionStart = tick(),      -- 会话开始时间戳
    LastFishTime = 0,           -- 上次钓鱼时间
    LastSellTime = 0,           -- 上次卖鱼时间
    LastNotify = "",            -- 最后收到的通知
    LastError = "",             -- 最后错误信息
    CurrentFishRarity = "未知", -- 当前鱼稀有度
    CurrentFishName = "未知",   -- 当前鱼名称
    WallDamage = 0,             -- 墙体伤害（来自ReplicaSet）
    ZoneRotationIndex = 1,      -- 区域轮换索引
    FishPerMinute = 0,          -- 每分钟钓鱼速率
    SellPerMinute = 0,          -- 每分钟卖鱼次数
}

-- ==================== [5] 钓鱼区域数据 ====================
-- 基于日志中 workspace.Zones.world1["8"].fl7 的结构推断
-- world1 下有编号 1-8 的Zone，每个Zone下有 fl1-fl7 共7个钓点
local FishingZones = {
    ["1"] = { name = "新手区",  desc = "适合新手玩家",    spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["2"] = { name = "浅海区",  desc = "浅水区域",        spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["3"] = { name = "珊瑚区",  desc = "珊瑚礁附近",      spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["4"] = { name = "深海区",  desc = "深海区域",        spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["5"] = { name = "暗礁区",  desc = "暗礁密集区域",    spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["6"] = { name = "漩涡区",  desc = "有漩涡的水域",    spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["7"] = { name = "深渊区",  desc = "深海深渊",        spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
    ["8"] = { name = "传说区",  desc = "传说级钓鱼点",    spots = {"fl1","fl2","fl3","fl4","fl5","fl6","fl7"} },
}

-- 按顺序排列的区域列表（用于轮换）
local ZoneOrderList = {"1","2","3","4","5","6","7","8"}

-- 动态发现的额外区域（运行时扫描）
local DiscoveredZones = {}

-- ==================== [6] 工具函数 ====================

-- 安全调用包装器
local function SafeCall(func, ...)
    local args = {...}
    local success, result = pcall(func, table.unpack(args))
    if not success then
        Settings.LastError = tostring(result)
        warn("[MegaFish] 错误: " .. tostring(result))
    end
    return success, result
end

-- 格式化时间
local function FormatTime(seconds)
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = math.floor(seconds % 60)
    return string.format("%02d:%02d:%02d", h, m, s)
end

-- 格式化数字
local function FormatNumber(n)
    if n >= 1000000 then
        return string.format("%.1fM", n / 1000000)
    elseif n >= 1000 then
        return string.format("%.1fK", n / 1000)
    end
    return tostring(n)
end

-- 获取角色 HumanoidRootPart
local function GetHRP()
    local char = LP.Character
    if not char then return nil end
    return char:FindFirstChild("HumanoidRootPart")
end

-- 检查角色是否存活
local function IsCharacterAlive()
    local char = LP.Character
    if not char then return false end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not humanoid then return false end
    return humanoid.Health > 0
end

-- ==================== [7] 核心功能函数 ====================

-- 获取当前钓鱼点对象
-- 路径: workspace.Zones.world1[zone][spot]
local function GetFishingSpot()
    local zoneId = Settings.CurrentZone
    local spotId = Settings.CurrentSpot

    -- 主路径: workspace.Zones.world1
    local world = workspace:FindFirstChild("Zones")
    if not world then return nil end

    local w1 = world:FindFirstChild("world1")
    if not w1 then return nil end

    local zone = w1:FindFirstChild(zoneId)
    if not zone then return nil end

    return zone:FindFirstChild(spotId)
end

-- 扫描工作区所有可用的钓鱼点
local function ScanAllFishingSpots()
    local spots = {}
    local world = workspace:FindFirstChild("Zones")
    if not world then return spots end

    -- 遍历所有 world (world1, world2, ...)
    for _, worldChild in ipairs(world:GetChildren()) do
        if worldChild:IsA("Folder") or worldChild:IsA("Model") then
            for _, zoneChild in ipairs(worldChild:GetChildren()) do
                if zoneChild:IsA("Folder") or zoneChild:IsA("Model") then
                    for _, spotChild in ipairs(zoneChild:GetChildren()) do
                        if spotChild:IsA("BasePart") or (spotChild:IsA("Model") and spotChild.PrimaryPart) then
                            local primary = spotChild:IsA("Model") and spotChild.PrimaryPart or spotChild
                            if primary then
                                table.insert(spots, {
                                    obj = spotChild,
                                    worldName = worldChild.Name,
                                    zoneName = zoneChild.Name,
                                    spotName = spotChild.Name,
                                    position = primary.Position,
                                })
                            end
                        end
                    end
                end
            end
        end
    end
    return spots
end

-- 传送到指定钓鱼点
local function TeleportToSpot(spotObj)
    if not spotObj then return false end
    local hrp = GetHRP()
    if not hrp then return false end

    -- 获取目标位置
    local targetPos
    if spotObj:IsA("Model") then
        local primary = spotObj.PrimaryPart
        targetPos = primary and primary.Position
    else
        targetPos = spotObj.Position
    end
    if not targetPos then return false end

    -- 平滑传送动画
    local tweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local goalCFrame = CFrame.new(targetPos + Vector3.new(0, 3, 0))
    local tween = TweenService:Create(hrp, tweenInfo, {CFrame = goalCFrame})
    tween:Play()
    tween.Completed:Wait()

    return true
end

-- 传送到指定坐标
local function TeleportToPosition(pos)
    local hrp = GetHRP()
    if not hrp then return false end
    hrp.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
    return true
end

-- 寻找最近钓鱼点
local function FindNearestSpot()
    local bestSpot = nil
    local hrp = GetHRP()
    local myPos = hrp and hrp.Position or Vector3.zero

    for _, spot in ipairs(ScanAllFishingSpots()) do
        local dist = (spot.position - myPos).Magnitude
        if not bestSpot or dist < bestSpot.dist then
            bestSpot = {
                obj = spot.obj,
                worldName = spot.worldName,
                zone = spot.zoneName,
                spotName = spot.spotName,
                dist = dist,
            }
        end
    end
    return bestSpot
end

-- 寻找最佳钓鱼点（按距离排序，优先高质量区域）
local function FindBestSpot()
    local hrp = GetHRP()
    if not hrp then return FindNearestSpot() end

    local myPos = hrp.Position
    local allSpots = ScanAllFishingSpots()

    if #allSpots == 0 then return nil end

    -- 按距离排序
    table.sort(allSpots, function(a, b)
        return (a.position - myPos).Magnitude < (b.position - myPos).Magnitude
    end)

    -- 优先选择当前区域或高编号区域
    for _, spot in ipairs(allSpots) do
        if spot.zoneName == Settings.CurrentZone then
            return {
                obj = spot.obj,
                worldName = spot.worldName,
                zone = spot.zoneName,
                spotName = spot.spotName,
                dist = (spot.position - myPos).Magnitude,
            }
        end
    end

    -- 回退到最近的
    return {
        obj = allSpots[1].obj,
        worldName = allSpots[1].worldName,
        zone = allSpots[1].zoneName,
        spotName = allSpots[1].spotName,
        dist = (allSpots[1].position - myPos).Magnitude,
    }
end

-- ==================== [8] RemoteEvent 操作函数 ====================
-- 所有参数均来自 Remote Spy 日志，已逐一校验

-- 发送钓鱼请求
-- 日志: Events.CatchFish:FireServer(workspace.Zones.world1["8"].fl7)
local function DoFish()
    local spot = GetFishingSpot()
    if not spot then return false end
    SafeCall(function()
        CatchFishEvent:FireServer(spot)
    end)
    Settings.LastFishTime = tick()
    return true
end

-- 发送点击事件
-- 日志: Events.Click:FireServer()
local function DoClick()
    SafeCall(function()
        ClickEvent:FireServer()
    end)
end

-- 发送卖鱼请求
-- 日志: Events.Sell:FireServer("all")
local function DoSell()
    SafeCall(function()
        SellEvent:FireServer("all")
    end)
    Settings.TotalSell = Settings.TotalSell + 1
    Settings.LastSellTime = tick()
    Settings.CatchCount = 0
end

-- 切换船只状态
-- 日志: Events.ToggleBoat:FireServer(true)
local function DoToggleBoat()
    SafeCall(function()
        ToggleBoatEvent:FireServer(true)
    end)
end

-- 返回大厅
-- 日志: Events.ReturnTo:FireServer("lobby")
local function DoReturnTo()
    SafeCall(function()
        ReturnToEvent:FireServer("lobby")
    end)
end

-- ==================== [9] 自动钓鱼循环 ====================
local FishLoop
local function StartFishLoop()
    if FishLoop then FishLoop:Disconnect() end

    FishLoop = RunService.Heartbeat:Connect(function()
        -- 快速退出条件检查
        if not Settings.AutoFish then return end
        if not IsCharacterAlive() then return end

        -- 智能传送：如果当前钓鱼点不存在，自动寻找
        local spot = GetFishingSpot()
        if not spot and Settings.SmartTP then
            local best = FindBestSpot()
            if best then
                Settings.CurrentZone = best.zone
                Settings.CurrentSpot = best.spotName
                SafeCall(TeleportToSpot, best.obj)
            end
        end

        -- 执行钓鱼
        local fished = DoFish()
        if fished then
            Settings.CatchCount = Settings.CatchCount + 1
            Settings.TotalCatch = Settings.TotalCatch + 1
        end

        -- 自动卖鱼检查
        if Settings.AutoSell and Settings.CatchCount >= Settings.SellThreshold then
            task.wait(Settings.SellDelay)
            DoSell()
        end

        task.wait(Settings.FishDelay)
    end)
end

-- ==================== [10] 自动点击循环 ====================
local ClickLoop
local function StartClickLoop()
    if ClickLoop then ClickLoop:Disconnect() end

    ClickLoop = RunService.Heartbeat:Connect(function()
        if not Settings.AutoClick then return end
        DoClick()
        task.wait(Settings.ClickDelay)
    end)
end

-- ==================== [11] 自动开船循环 ====================
local BoatLoop
local function StartBoatLoop()
    if BoatLoop then BoatLoop:Disconnect() end

    BoatLoop = RunService.Heartbeat:Connect(function()
        if not Settings.AutoBoat then return end
        if not IsCharacterAlive() then return end

        DoToggleBoat()
        task.wait(Settings.BoatDelay)
    end)
end

-- ==================== [12] 区域轮换循环 ====================
local RotationLoop
local function StartRotationLoop()
    if RotationLoop then RotationLoop:Disconnect() end

    RotationLoop = RunService.Heartbeat:Connect(function()
        if not Settings.ZoneRotation then return end
        if not IsCharacterAlive() then return end

        -- 轮换到下一个区域
        Settings.ZoneRotationIndex = Settings.ZoneRotationIndex + 1
        if Settings.ZoneRotationIndex > #ZoneOrderList then
            Settings.ZoneRotationIndex = 1
        end

        local newZone = ZoneOrderList[Settings.ZoneRotationIndex]
        Settings.CurrentZone = newZone
        Settings.CurrentSpot = "fl1" -- 每个区域从fl1开始

        -- 传送到新区域
        local spot = GetFishingSpot()
        if spot then
            TeleportToSpot(spot)
        end

        Velvet:Notify({
            Title = "区域轮换",
            Content = "已切换到 Zone " .. newZone .. " - " .. (FishingZones[newZone] and FishingZones[newZone].name or "未知"),
            Duration = 2,
            Type = "info",
        })

        task.wait(Settings.RotationDelay)
    end)
end

-- ==================== [13] 防AFK循环 ====================
local AntiAFKLoop
local function StartAntiAFK()
    if AntiAFKLoop then AntiAFKLoop:Disconnect() end

    AntiAFKLoop = RunService.Heartbeat:Connect(function()
        if not Settings.AntiAFK then return end

        -- 方式1: 虚拟输入
        if VirtualInputManager then
            SafeCall(function()
                VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 0)
            end)
        end

        -- 方式2: 模拟角色微动
        local hrp = GetHRP()
        if hrp then
            SafeCall(function()
                hrp.Velocity = Vector3.new(0, 0.1, 0)
            end)
        end

        task.wait(60)
    end)
end

-- ==================== [14] 角色重生监听 ====================
local CharacterConnection
local function StartCharacterListener()
    if CharacterConnection then CharacterConnection:Disconnect() end

    CharacterConnection = LP.CharacterAdded:Connect(function(char)
        Velvet:Notify({
            Title = "角色重生",
            Content = "检测到角色重生，正在恢复钓鱼...",
            Duration = 3,
            Type = "warning",
        })

        -- 等待角色完全加载
        task.wait(1)

        -- 重新传送到钓鱼点
        if Settings.SmartTP then
            local best = FindBestSpot()
            if best then
                Settings.CurrentZone = best.zone
                Settings.CurrentSpot = best.spotName
                TeleportToSpot(best.obj)
            end
        end
    end)
end

-- ==================== [15] 服务端事件监听 ====================

-- 通知监听
-- 日志: firesignal(Event.OnClientEvent, "No fish to sell!")
local NotifyConnection
local function StartNotifyListener()
    if NotifyConnection then NotifyConnection:Disconnect() end

    NotifyConnection = NotifyEvent.OnClientEvent:Connect(function(msg)
        Settings.LastNotify = tostring(msg)
        local lower = msg:lower()

        if string.find(lower, "no fish") then
            -- 没有鱼可卖
            Settings.CatchCount = 0
        elseif string.find(lower, "sold") then
            -- 卖出成功
            Velvet:Notify({
                Title = "卖鱼成功",
                Content = msg,
                Duration = 3,
                Type = "success",
            })
        elseif string.find(lower, "error") or string.find(lower, "fail") then
            -- 错误通知
            Velvet:Notify({
                Title = "服务器通知",
                Content = msg,
                Duration = 3,
                Type = "error",
            })
        end
    end)
end

-- 钓鱼结果监听
-- 日志: firesignal(Event.OnClientEvent, ...)  -- 钓鱼结果数据
local CatchResultConnection
local function StartCatchListener()
    if CatchResultConnection then CatchResultConnection:Disconnect() end

    CatchResultConnection = CatchFishEvent.OnClientEvent:Connect(function(...)
        local args = {...}
        Settings.TotalFishCaught = Settings.TotalFishCaught + 1

        -- 尝试解析钓鱼结果
        if #args >= 1 then
            -- 尝试提取鱼名和稀有度
            if type(args[1]) == "string" then
                Settings.CurrentFishName = args[1]
            elseif type(args[1]) == "table" then
                Settings.CurrentFishName = tostring(args[1].Name or args[1].name or args[1][1] or "未知")
                Settings.CurrentFishRarity = tostring(args[1].Rarity or args[1].rarity or "未知")
            end

            -- 提取金币
            for i, v in ipairs(args) do
                if type(v) == "number" and v > 0 and i >= 2 then
                    Settings.TotalGoldEarned = Settings.TotalGoldEarned + v
                    break
                end
            end
        end

        -- 钓鱼结果通知
        if Settings.CatchNotify then
            local fishName = Settings.CurrentFishName ~= "未知" and Settings.CurrentFishName or ""
            Velvet:Notify({
                Title = "钓到鱼了!",
                Content = fishName .. " (稀有度: " .. Settings.CurrentFishRarity .. ")",
                Duration = 2,
                Type = "success",
            })
        end
    end)
end

-- 数据同步监听
-- 日志: firesignal(Event.OnClientEvent, 114, {"stats","exp"}, 76658400)
-- 日志: firesignal(Event.OnClientEvent, 114, {"wallDamage"}, 0)
local ReplicaConnection
local function StartReplicaListener()
    if ReplicaConnection then ReplicaConnection:Disconnect() end

    ReplicaConnection = ReplicaSetEvent.OnClientEvent:Connect(function(playerId, key, value)
        -- playerId: 玩家ID (数字)
        -- key: 数据键 (table, 如 {"stats","exp"} 或 {"wallDamage"})
        -- value: 数据值

        if type(key) == "table" and #key >= 1 then
            local dataKey = key[1]

            if dataKey == "exp" or dataKey == "stats" then
                -- 经验更新
                local expVal = tonumber(value)
                if expVal then
                    Settings.TotalExpGained = Settings.TotalExpGained + expVal
                end
            elseif dataKey == "wallDamage" then
                -- 墙体伤害
                Settings.WallDamage = tonumber(value) or 0
            end
        end
    end)
end

-- ==================== [16] 统计信息生成 ====================
local function GetDetailedStats()
    local elapsed = tick() - Settings.SessionStart
    local timeStr = FormatTime(elapsed)

    -- 计算速率
    local minutes = elapsed / 60
    Settings.FishPerMinute = minutes > 0 and math.floor(Settings.TotalCatch / minutes) or 0
    Settings.SellPerMinute = minutes > 0 and math.floor(Settings.TotalSell / minutes) or 0

    return string.format([[
⏱ 运行时间: %s
🎣 总钓鱼次数: %s 次
🐟 实际钓到: %s 条 (背包: %d)
💨 钓鱼速率: %d 条/分钟
💰 卖鱼次数: %s 次 (%d 次/分钟)
⭐ 累计经验: %s
🪙 累计金币: %s
🏷 最近钓到: %s (%s)
🗺 当前区域: Zone %s (%s) / %s
🛡 墙体伤害: %d
    ]],
        timeStr,
        FormatNumber(Settings.TotalCatch),
        FormatNumber(Settings.TotalFishCaught), Settings.CatchCount,
        Settings.FishPerMinute,
        FormatNumber(Settings.TotalSell), Settings.SellPerMinute,
        FormatNumber(Settings.TotalExpGained),
        FormatNumber(Settings.TotalGoldEarned),
        Settings.CurrentFishName, Settings.CurrentFishRarity,
        Settings.CurrentZone,
        FishingZones[Settings.CurrentZone] and FishingZones[Settings.CurrentZone].name or "未知",
        Settings.CurrentSpot,
        Settings.WallDamage
    )
end

local function GetCompactStats()
    local elapsed = tick() - Settings.SessionStart
    local timeStr = FormatTime(elapsed)
    local minutes = elapsed / 60
    local fpm = minutes > 0 and math.floor(Settings.TotalCatch / minutes) or 0

    return string.format(
        "运行: %s | 钓鱼: %s | 速率: %d/分 | 卖鱼: %s | 经验: %s | Zone %s/%s",
        timeStr,
        FormatNumber(Settings.TotalCatch),
        fpm,
        FormatNumber(Settings.TotalSell),
        FormatNumber(Settings.TotalExpGained),
        Settings.CurrentZone,
        Settings.CurrentSpot
    )
end

-- ==================== [17] Velvet UI 构建 ====================
-- 创建主窗口
local Window = Velvet:CreateWindow({
    Title = "MegaFish",
    SubTitle = "AutoFarm v2.0",
    ToggleKey = Enum.KeyCode.RightShift,
})

-- ==================== 钓鱼 Tab ====================
local FishTab = Window:AddTab("钓鱼", "fish")

-- 功能开关区
local ToggleSection = FishTab:AddSection("功能开关")

ToggleSection:AddToggle("AutoFish", {
    Text = "自动钓鱼",
    Default = false,
    Callback = function(v)
        Settings.AutoFish = v
        if v then StartFishLoop() end
    end,
})

ToggleSection:AddToggle("AutoSell", {
    Text = "自动卖鱼",
    Default = false,
    Callback = function(v) Settings.AutoSell = v end,
})

ToggleSection:AddToggle("AutoClick", {
    Text = "自动点击",
    Default = false,
    Callback = function(v)
        Settings.AutoClick = v
        if v then StartClickLoop() end
    end,
})

ToggleSection:AddToggle("AntiAFK", {
    Text = "防挂机AFK",
    Default = false,
    Callback = function(v)
        Settings.AntiAFK = v
        if v then StartAntiAFK() end
    end,
})

ToggleSection:AddToggle("SmartTP", {
    Text = "智能传送",
    Default = false,
    Callback = function(v) Settings.SmartTP = v end,
})

ToggleSection:AddToggle("AutoBoat", {
    Text = "自动开船",
    Default = false,
    Callback = function(v)
        Settings.AutoBoat = v
        if v then StartBoatLoop() end
    end,
})

ToggleSection:AddToggle("ZoneRotation", {
    Text = "区域轮换",
    Default = false,
    Callback = function(v)
        Settings.ZoneRotation = v
        if v then StartRotationLoop() end
    end,
})

ToggleSection:AddToggle("CatchNotify", {
    Text = "钓鱼通知",
    Default = false,
    Callback = function(v) Settings.CatchNotify = v end,
})

ToggleSection:AddDivider()

-- 区域选择区
local ZoneSection = FishTab:AddSection("区域选择")

ZoneSection:AddDropdown("ZoneSelect", {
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
                Content = "Zone " .. zoneNum .. " - " .. FishingZones[zoneNum].name,
                Duration = 2,
                Type = "info",
            })
        end
    end,
})

ZoneSection:AddDropdown("SpotSelect", {
    Text = "钓鱼点",
    Values = {"fl1", "fl2", "fl3", "fl4", "fl5", "fl6", "fl7"},
    Default = "fl7",
    Callback = function(v)
        Settings.CurrentSpot = v
        Velvet:Notify({
            Title = "钓点切换",
            Content = "已切换到钓点 " .. v,
            Duration = 2,
            Type = "info",
        })
    end,
})

ZoneSection:AddDivider()

-- 快捷操作区
local ActionSection = FishTab:AddSection("快捷操作")

ActionSection:AddButton({
    Text = "手动钓鱼一次",
    Callback = function()
        if DoFish() then
            Velvet:Notify({Title = "钓鱼", Content = "已发送钓鱼请求", Duration = 2, Type = "success"})
        else
            Velvet:Notify({Title = "错误", Content = "钓鱼点不存在，请检查区域设置", Duration = 3, Type = "error"})
        end
    end,
})

ActionSection:AddButton({
    Text = "一键卖出所有鱼",
    Callback = function()
        DoSell()
        Velvet:Notify({Title = "卖鱼", Content = "已卖出所有鱼 (累计: " .. Settings.TotalSell .. "次)", Duration = 2, Type = "success"})
    end,
})

ActionSection:AddButton({
    Text = "切换船只状态",
    Callback = function()
        DoToggleBoat()
        Velvet:Notify({Title = "船只", Content = "已发送切换船只请求", Duration = 2, Type = "info"})
    end,
})

ActionSection:AddButton({
    Text = "返回大厅",
    Callback = function()
        DoReturnTo()
        Velvet:Notify({Title = "传送", Content = "正在返回大厅...", Duration = 2, Type = "info"})
    end,
})

ActionSection:AddButton({
    Text = "传送到最近钓鱼点",
    Callback = function()
        local best = FindBestSpot()
        if best then
            Settings.CurrentZone = best.zone
            Settings.CurrentSpot = best.spotName
            TeleportToSpot(best.obj)
            Velvet:Notify({
                Title = "智能传送",
                Content = "已传送到 Zone " .. best.zone .. " " .. best.spotName .. " (距离: " .. string.format("%.1f", best.dist) .. ")",
                Duration = 3,
                Type = "success",
            })
        else
            Velvet:Notify({Title = "错误", Content = "未找到任何可用钓鱼点!", Duration = 3, Type = "error"})
        end
    end,
})

ActionSection:AddButton({
    Text = "扫描所有钓鱼点",
    Callback = function()
        local spots = ScanAllFishingSpots()
        Velvet:Notify({
            Title = "扫描完成",
            Content = "共发现 " .. #spots .. " 个钓鱼点，分布在 " .. #DiscoveredZones .. " 个区域",
            Duration = 3,
            Type = "info",
        })
    end,
})

-- ==================== 设置 Tab ====================
local SettingsTab = Window:AddTab("设置", "cog")

-- 时间参数区
local TimeSection = SettingsTab:AddSection("时间参数")

TimeSection:AddSlider("FishDelay", {
    Text = "钓鱼间隔",
    Min = 0.1,
    Max = 2.0,
    Default = Settings.FishDelay,
    Suffix = "秒",
    Callback = function(v) Settings.FishDelay = v end,
})

TimeSection:AddSlider("SellThreshold", {
    Text = "卖鱼阈值",
    Min = 5,
    Max = 50,
    Default = Settings.SellThreshold,
    Suffix = "条",
    Callback = function(v) Settings.SellThreshold = math.floor(v) end,
})

TimeSection:AddSlider("ClickDelay", {
    Text = "点击间隔",
    Min = 0.01,
    Max = 0.5,
    Default = Settings.ClickDelay,
    Suffix = "秒",
    Callback = function(v) Settings.ClickDelay = v end,
})

TimeSection:AddSlider("SellDelay", {
    Text = "卖鱼冷却",
    Min = 0.5,
    Max = 5.0,
    Default = Settings.SellDelay,
    Suffix = "秒",
    Callback = function(v) Settings.SellDelay = v end,
})

TimeSection:AddSlider("RotationDelay", {
    Text = "轮换间隔",
    Min = 10,
    Max = 120,
    Default = Settings.RotationDelay,
    Suffix = "秒",
    Callback = function(v) Settings.RotationDelay = v end,
})

TimeSection:AddDivider()

-- 系统操作区
local SysSection = SettingsTab:AddSection("系统操作")

SysSection:AddButton({
    Text = "重置统计数据",
    Callback = function()
        Settings.TotalCatch = 0
        Settings.CatchCount = 0
        Settings.TotalFishCaught = 0
        Settings.TotalSell = 0
        Settings.TotalExpGained = 0
        Settings.TotalGoldEarned = 0
        Settings.SessionStart = tick()
        Velvet:Notify({Title = "统计", Content = "所有统计数据已重置为零", Duration = 2, Type = "info"})
    end,
})

SysSection:AddButton({
    Text = "一键开启核心功能",
    Callback = function()
        Settings.AutoFish = true
        Settings.AutoClick = true
        Settings.AutoSell = true
        Settings.AntiAFK = true
        StartFishLoop()
        StartClickLoop()
        StartAntiAFK()
        Velvet:Notify({Title = "开启", Content = "自动钓鱼、自动点击、自动卖鱼、防AFK 已全部开启", Duration = 2, Type = "success"})
    end,
})

SysSection:AddButton({
    Text = "关闭所有功能",
    Callback = function()
        Settings.AutoFish = false
        Settings.AutoClick = false
        Settings.AutoSell = false
        Settings.AutoBoat = false
        Settings.ZoneRotation = false
        Settings.AntiAFK = false
        Velvet:Notify({Title = "关闭", Content = "所有自动功能已关闭", Duration = 2, Type = "warning"})
    end,
})

SysSection:AddButton({
    Text = "关闭脚本",
    Callback = function()
        -- 断开所有循环
        if FishLoop then FishLoop:Disconnect() end
        if ClickLoop then ClickLoop:Disconnect() end
        if AntiAFKLoop then AntiAFKLoop:Disconnect() end
        if BoatLoop then BoatLoop:Disconnect() end
        if RotationLoop then RotationLoop:Disconnect() end
        -- 断开所有监听
        if NotifyConnection then NotifyConnection:Disconnect() end
        if CatchResultConnection then CatchResultConnection:Disconnect() end
        if ReplicaConnection then ReplicaConnection:Disconnect() end
        if CharacterConnection then CharacterConnection:Disconnect() end
        -- 销毁UI
        Window:Destroy()
        Velvet:Notify({Title = "关闭", Content = "MegaFish 已安全关闭，感谢使用!", Duration = 3, Type = "info"})
    end,
})

-- 统计 Tab
local StatsTab = Window:AddTab("统计", "chart")
local StatsSection = StatsTab:AddSection("实时数据")

local DetailedStatsParagraph = StatsSection:AddParagraph({
    Title = "详细统计",
    Content = GetDetailedStats(),
})

StatsSection:AddDivider()

local CompactStatsParagraph = StatsSection:AddParagraph({
    Title = "快速概览",
    Content = GetCompactStats(),
})

StatsSection:AddDivider()

StatsSection:AddParagraph({
    Title = "Remote Spy 信息",
    Content = string.format([[
数据来源: Cobalt Remote Spy
抓包时间: 2026-08-29 05:04 UTC
已识别事件: CatchFish, Click, Sell, ToggleBoat, ReturnTo, ReplicaSet, Notify
当前区域: Zone %s (%s)
当前钓点: %s
    ]], Settings.CurrentZone,
        FishingZones[Settings.CurrentZone] and FishingZones[Settings.CurrentZone].name or "未知",
        Settings.CurrentSpot),
})

-- 关于 Tab
local AboutTab = Window:AddTab("关于", "info")
local AboutSection = AboutTab:AddSection("脚本信息")

AboutSection:AddParagraph({
    Title = "MegaFish AutoFarm v2.0",
    Content = [[
基于 Remote Spy 抓包分析开发的 Roblox 钓鱼游戏全自动脚本。

技术栈:
- UI框架: Velvet UI Library
- 数据来源: Cobalt Remote Spy
- 运行平台: Roblox Mobile Executor

核心功能:
- 自动钓鱼 (CatchFish RemoteEvent)
- 自动卖鱼 (Sell RemoteEvent)
- 自动点击 (Click RemoteEvent)
- 智能传送 (自动寻找最近钓鱼点)
- 区域轮换 (自动切换钓鱼区域)
- 防AFK (防止挂机被踢)
- 实时统计 (钓鱼数/经验/金币/速率)
- 钓鱼结果通知 (CatchFish OnClientEvent)
- 数据同步监听 (ReplicaSet OnClientEvent)

RemoteEvent 验证 (7/7):
✅ CatchFish  - FireServer(spot)
✅ Click      - FireServer()
✅ Sell       - FireServer("all")
✅ ToggleBoat - FireServer(true)
✅ ReturnTo   - FireServer("lobby")
✅ Notify     - OnClientEvent(msg)
✅ ReplicaSet - OnClientEvent(pid, key, val)
    ]],
})

AboutSection:AddDivider()

AboutSection:AddParagraph({
    Title = "使用说明",
    Content = [[
1. 在手机注入器中执行此脚本
2. 按 RightShift 打开/关闭界面
3. 在"钓鱼"标签页配置功能和区域
4. 在"设置"标签页调整参数
5. 在"统计"标签页查看实时数据
6. 所有功能默认关闭，需手动在UI中开启开关
    ]],
})

-- ==================== [18] 初始化（不自动启动功能） ====================
local function StartAll()
    -- 注意：所有功能循环默认不启动，需用户在UI中手动开启开关

    -- 启动服务端事件监听（静默运行，不影响游戏）
    SafeCall(StartNotifyListener)
    SafeCall(StartCatchListener)
    SafeCall(StartReplicaListener)
    SafeCall(StartCharacterListener)

    -- 实时统计更新
    spawn(function()
        while task.wait(1) do
            SafeCall(function()
                DetailedStatsParagraph:Set({
                    Title = "详细统计",
                    Content = GetDetailedStats(),
                })
                CompactStatsParagraph:Set({
                    Title = "快速概览",
                    Content = GetCompactStats(),
                })
            end)
        end
    end)

    -- 加载完成通知
    local zoneInfo = FishingZones[Settings.CurrentZone]
    Velvet:Notify({
        Title = "MegaFish 已加载",
        Content = "脚本已就绪，所有功能默认关闭。请在UI中手动开启需要的功能。当前区域: Zone " .. Settings.CurrentZone .. " (" .. (zoneInfo and zoneInfo.name or "未知") .. ") " .. Settings.CurrentSpot,
        Duration = 5,
        Type = "info",
    })
end

-- ==================== [19] 安全启动与错误恢复 ====================
local function SafeStart()
    local success, err = pcall(StartAll)
    if not success then
        warn("[MegaFish] 启动失败: " .. tostring(err))
        Settings.LastError = tostring(err)

        Velvet:Notify({
            Title = "加载失败",
            Content = "脚本初始化失败: " .. tostring(err) .. "，请检查后重试",
            Duration = 5,
            Type = "error",
        })
    end
end

-- 延迟启动，确保游戏完全加载
spawn(function()
    task.wait(2)
    SafeStart()
end)

-- ==================== [20] 全局清理 ====================
-- 当脚本被停止时清理所有资源
local function Cleanup()
    if FishLoop then FishLoop:Disconnect() end
    if ClickLoop then ClickLoop:Disconnect() end
    if AntiAFKLoop then AntiAFKLoop:Disconnect() end
    if BoatLoop then BoatLoop:Disconnect() end
    if RotationLoop then RotationLoop:Disconnect() end
    if NotifyConnection then NotifyConnection:Disconnect() end
    if CatchResultConnection then CatchResultConnection:Disconnect() end
    if ReplicaConnection then ReplicaConnection:Disconnect() end
    if CharacterConnection then CharacterConnection:Disconnect() end
    pcall(function() Window:Destroy() end)
end

-- 返回窗口引用供外部使用
return Window, Cleanup