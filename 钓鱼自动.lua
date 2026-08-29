-- ============================================================
--  MegaFish AutoFarm - 全功能手机端钓鱼脚本
--  基于 Remote Spy 抓包分析生成
--  游戏: Roblox Fishing Game
--  适配: 手机端 (Mobile Executor)
-- ============================================================

-- ==================== 服务引用 ====================
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local CoreGui = game:GetService("CoreGui")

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

-- ==================== 通知系统 ====================
local function Notify(title, text, duration)
    duration = duration or 3
    local notif = Drawing.new("Text")
    notif.Text = "[ " .. tostring(title) .. " ] " .. tostring(text)
    notif.Size = 18
    notif.Color = Color3.fromRGB(255, 255, 255)
    notif.Outline = true
    notif.OutlineColor = Color3.fromRGB(0, 0, 0)
    notif.Center = true
    notif.Position = Vector2.new(180, 80)
    notif.Font = 3
    notif.Visible = true
    
    spawn(function()
        for i = 0, 1, 0.05 do
            notif.Transparency = i
            task.wait(0.02)
        end
        task.wait(duration)
        for i = 1, 0, -0.05 do
            notif.Transparency = i
            task.wait(0.02)
        end
        notif:Remove()
    end)
end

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

-- 获取所有可用钓鱼点
local function GetAllFishingSpots()
    local spots = {}
    local world = workspace:FindFirstChild("Zones")
    if world then
        local w1 = world:FindFirstChild("world1")
        if w1 then
            for _, zoneChild in ipairs(w1:GetChildren()) do
                if zoneChild:IsA("Model") or zoneChild:IsA("Folder") then
                    for _, spotChild in ipairs(zoneChild:GetChildren()) do
                        if spotChild:IsA("BasePart") or spotChild:IsA("Model") then
                            table.insert(spots, {zone = zoneChild.Name, spot = spotChild, spotName = spotChild.Name})
                        end
                    end
                end
            end
        end
    end
    return spots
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
    
    -- 平滑传送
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
                                if not bestSpot or primary.Position.Magnitude < bestSpot.dist then
                                    bestSpot = {
                                        obj = spotChild,
                                        zone = zoneChild.Name,
                                        spotName = spotChild.Name,
                                        dist = (LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")) 
                                            and (LP.Character.HumanoidRootPart.Position - primary.Position).Magnitude 
                                            or 99999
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
        
        -- 获取钓鱼点，如果不存在则尝试自动寻找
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
        
        -- 自动卖鱼检查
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
        -- 模拟虚拟输入防止AFK
        if VirtualInputManager then
            pcall(function()
                VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 0)
            end)
        end
        task.wait(60) -- 每60秒触发一次
    end)
end

-- ==================== 通知监听 ====================
local NotifyConnection
local function StartNotifyListener()
    NotifyConnection = Events.Notify.OnClientEvent:Connect(function(msg)
        Settings.LastNotify = tostring(msg)
        if string.find(msg:lower(), "no fish") then
            -- 没鱼可卖，重置计数
            Settings.CatchCount = 0
        elseif string.find(msg:lower(), "sold") then
            Notify("卖鱼", msg, 2)
        end
    end)
end

-- ==================== 钓鱼结果监听 ====================
local CatchResultConnection
local function StartCatchListener()
    CatchResultConnection = Events.CatchFish.OnClientEvent:Connect(function(...)
        local args = {...}
        -- 尝试解析钓鱼结果
        if #args > 0 then
            local success = pcall(function()
                local data = HttpService:JSONEncode(args)
            end)
        end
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

-- ==================== 统计信息更新 ====================
local function UpdateStats()
    if not StatsLabel then return end
    local elapsed = tick() - Settings.SessionStart
    local hours = math.floor(elapsed / 3600)
    local mins = math.floor((elapsed % 3600) / 60)
    local secs = math.floor(elapsed % 60)
    local timeStr = string.format("%02d:%02d:%02d", hours, mins, secs)
    
    local fishPerMin = elapsed > 0 and math.floor(Settings.TotalCatch / (elapsed / 60)) or 0
    
    StatsLabel.Text = string.format([[
🕐 运行: %s
🎣 钓鱼: %d (背包: %d)
💨 速率: %d条/分
💰 卖鱼: %d次
⭐ 经验: %d
🔢 区域: Zone %s
📍 钓点: %s
    ]], timeStr, Settings.TotalCatch, Settings.CatchCount, fishPerMin, 
        Settings.TotalSell, Settings.ExpGained, Settings.CurrentZone, Settings.CurrentSpot)
end

-- ==================== UI 创建 ====================
-- 手机端适配的UI库
local UILib = {}
local UIConnections = {}

function UILib:CreateWindow(title)
    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = "MegaFishUI"
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    
    -- 尝试放入CoreGui
    pcall(function()
        ScreenGui.Parent = CoreGui
    end)
    if not ScreenGui.Parent then
        ScreenGui.Parent = LP:WaitForChild("PlayerGui")
    end
    
    -- 主框架
    local MainFrame = Instance.new("Frame")
    MainFrame.Name = "MainFrame"
    MainFrame.Size = UDim2.new(0, 310, 0, 420)
    MainFrame.Position = UDim2.new(0.5, -155, 0.5, -210)
    MainFrame.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
    MainFrame.BackgroundTransparency = 0.05
    MainFrame.BorderSizePixel = 0
    MainFrame.Active = true
    MainFrame.Draggable = true
    
    -- 圆角效果
    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 12)
    Corner.Parent = MainFrame
    
    -- 阴影效果
    local Shadow = Instance.new("ImageLabel")
    Shadow.Name = "Shadow"
    Shadow.Size = UDim2.new(1, 20, 1, 20)
    Shadow.Position = UDim2.new(0, -10, 0, -10)
    Shadow.BackgroundTransparency = 1
    Shadow.Image = "rbxassetid://6015897843"
    Shadow.ImageColor3 = Color3.fromRGB(0, 0, 0)
    Shadow.ImageTransparency = 0.5
    Shadow.ScaleType = Enum.ScaleType.Slice
    Shadow.SliceCenter = Rect.new(49, 49, 49, 49)
    Shadow.ZIndex = 0
    Shadow.Parent = MainFrame
    
    MainFrame.Parent = ScreenGui
    
    -- 标题栏
    local TitleBar = Instance.new("Frame")
    TitleBar.Name = "TitleBar"
    TitleBar.Size = UDim2.new(1, 0, 0, 45)
    TitleBar.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
    TitleBar.BackgroundTransparency = 0.5
    TitleBar.BorderSizePixel = 0
    
    local TitleCorner = Instance.new("UICorner")
    TitleCorner.CornerRadius = UDim.new(0, 12)
    TitleCorner.Parent = TitleBar
    
    local TitleLabel = Instance.new("TextLabel")
    TitleLabel.Name = "Title"
    TitleLabel.Size = UDim2.new(1, -20, 1, 0)
    TitleLabel.Position = UDim2.new(0, 10, 0, 0)
    TitleLabel.BackgroundTransparency = 1
    TitleLabel.Text = title or "MegaFish AutoFarm"
    TitleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
    TitleLabel.TextSize = 18
    TitleLabel.Font = Enum.Font.GothamBold
    TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
    TitleLabel.Parent = TitleBar
    
    -- 标题栏渐变线
    local GradientLine = Instance.new("Frame")
    GradientLine.Name = "GradientLine"
    GradientLine.Size = UDim2.new(1, 0, 0, 3)
    GradientLine.Position = UDim2.new(0, 0, 1, 0)
    GradientLine.BackgroundColor3 = Color3.fromRGB(0, 170, 255)
    GradientLine.BorderSizePixel = 0
    GradientLine.Parent = TitleBar
    
    TitleBar.Parent = MainFrame
    
    -- 内容区域
    local ContentFrame = Instance.new("ScrollingFrame")
    ContentFrame.Name = "Content"
    ContentFrame.Size = UDim2.new(1, -10, 1, -55)
    ContentFrame.Position = UDim2.new(0, 5, 0, 50)
    ContentFrame.BackgroundTransparency = 1
    ContentFrame.BorderSizePixel = 0
    ContentFrame.ScrollBarThickness = 4
    ContentFrame.ScrollBarImageColor3 = Color3.fromRGB(0, 170, 255)
    ContentFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
    ContentFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
    ContentFrame.Parent = MainFrame
    
    -- 布局
    local UIListLayout = Instance.new("UIListLayout")
    UIListLayout.Padding = UDim.new(0, 6)
    UIListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    UIListLayout.SortOrder = Enum.SortOrder.LayoutOrder
    UIListLayout.Parent = ContentFrame
    
    local Padding = Instance.new("UIPadding")
    Padding.PaddingTop = UDim.new(0, 8)
    Padding.PaddingBottom = UDim.new(0, 8)
    Padding.Parent = ContentFrame
    
    return {
        ScreenGui = ScreenGui,
        MainFrame = MainFrame,
        ContentFrame = ContentFrame,
        TitleBar = TitleBar,
        TitleLabel = TitleLabel,
        Layout = UIListLayout,
    }
end

function UILib:CreateSection(parent, title)
    local Section = Instance.new("Frame")
    Section.Name = "Section_" .. title
    Section.Size = UDim2.new(1, -16, 0, 30)
    Section.BackgroundTransparency = 1
    Section.BorderSizePixel = 0
    
    local SectionLabel = Instance.new("TextLabel")
    SectionLabel.Size = UDim2.new(1, 0, 1, 0)
    SectionLabel.BackgroundTransparency = 1
    SectionLabel.Text = title
    SectionLabel.TextColor3 = Color3.fromRGB(180, 180, 200)
    SectionLabel.TextSize = 13
    SectionLabel.Font = Enum.Font.GothamSemibold
    SectionLabel.TextXAlignment = Enum.TextXAlignment.Left
    SectionLabel.Parent = Section
    
    Section.Parent = parent.ContentFrame
    return Section
end

function UILib:CreateToggle(parent, title, default, callback)
    local ToggleFrame = Instance.new("Frame")
    ToggleFrame.Name = "Toggle_" .. title
    ToggleFrame.Size = UDim2.new(1, -16, 0, 42)
    ToggleFrame.BackgroundColor3 = Color3.fromRGB(35, 35, 50)
    ToggleFrame.BackgroundTransparency = 0.3
    ToggleFrame.BorderSizePixel = 0
    
    local ToggleCorner = Instance.new("UICorner")
    ToggleCorner.CornerRadius = UDim.new(0, 8)
    ToggleCorner.Parent = ToggleFrame
    
    local ToggleLabel = Instance.new("TextLabel")
    ToggleLabel.Size = UDim2.new(0.7, 0, 1, 0)
    ToggleLabel.Position = UDim2.new(0, 12, 0, 0)
    ToggleLabel.BackgroundTransparency = 1
    ToggleLabel.Text = title
    ToggleLabel.TextColor3 = Color3.fromRGB(220, 220, 230)
    ToggleLabel.TextSize = 14
    ToggleLabel.Font = Enum.Font.GothamMedium
    ToggleLabel.TextXAlignment = Enum.TextXAlignment.Left
    ToggleLabel.Parent = ToggleFrame
    
    local ToggleButton = Instance.new("TextButton")
    ToggleButton.Name = "ToggleBtn"
    ToggleButton.Size = UDim2.new(0, 44, 0, 24)
    ToggleButton.Position = UDim2.new(1, -56, 0.5, -12)
    ToggleButton.BackgroundColor3 = default and Color3.fromRGB(0, 170, 255) or Color3.fromRGB(60, 60, 75)
    ToggleButton.BorderSizePixel = 0
    ToggleButton.Text = ""
    ToggleButton.AutoButtonColor = false
    
    local ToggleBtnCorner = Instance.new("UICorner")
    ToggleBtnCorner.CornerRadius = UDim.new(0, 12)
    ToggleBtnCorner.Parent = ToggleButton
    
    local ToggleDot = Instance.new("Frame")
    ToggleDot.Name = "Dot"
    ToggleDot.Size = UDim2.new(0, 18, 0, 18)
    ToggleDot.Position = default and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
    ToggleDot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    ToggleDot.BorderSizePixel = 0
    
    local DotCorner = Instance.new("UICorner")
    DotCorner.CornerRadius = UDim.new(1, 0)
    DotCorner.Parent = ToggleDot
    
    ToggleDot.Parent = ToggleButton
    ToggleButton.Parent = ToggleFrame
    
    local isOn = default
    local function UpdateState()
        isOn = not isOn
        if isOn then
            TweenService:Create(ToggleButton, TweenInfo.new(0.2), {BackgroundColor3 = Color3.fromRGB(0, 170, 255)}):Play()
            TweenService:Create(ToggleDot, TweenInfo.new(0.2), {Position = UDim2.new(1, -21, 0.5, -9)}):Play()
        else
            TweenService:Create(ToggleButton, TweenInfo.new(0.2), {BackgroundColor3 = Color3.fromRGB(60, 60, 75)}):Play()
            TweenService:Create(ToggleDot, TweenInfo.new(0.2), {Position = UDim2.new(0, 3, 0.5, -9)}):Play()
        end
        if callback then
            callback(isOn)
        end
    end
    
    ToggleButton.MouseButton1Click:Connect(UpdateState)
    
    ToggleFrame.Parent = parent.ContentFrame
    return {
        Frame = ToggleFrame,
        Button = ToggleButton,
        Update = function(state)
            if state ~= isOn then
                UpdateState()
            end
        end,
        GetState = function() return isOn end
    }
end

function UILib:CreateSlider(parent, title, min, max, default, callback)
    local SliderFrame = Instance.new("Frame")
    SliderFrame.Name = "Slider_" .. title
    SliderFrame.Size = UDim2.new(1, -16, 0, 60)
    SliderFrame.BackgroundColor3 = Color3.fromRGB(35, 35, 50)
    SliderFrame.BackgroundTransparency = 0.3
    SliderFrame.BorderSizePixel = 0
    
    local SliderCorner = Instance.new("UICorner")
    SliderCorner.CornerRadius = UDim.new(0, 8)
    SliderCorner.Parent = SliderFrame
    
    local SliderLabel = Instance.new("TextLabel")
    SliderLabel.Size = UDim2.new(1, -24, 0, 20)
    SliderLabel.Position = UDim2.new(0, 12, 0, 6)
    SliderLabel.BackgroundTransparency = 1
    SliderLabel.Text = title .. ": " .. tostring(default)
    SliderLabel.TextColor3 = Color3.fromRGB(220, 220, 230)
    SliderLabel.TextSize = 13
    SliderLabel.Font = Enum.Font.GothamMedium
    SliderLabel.TextXAlignment = Enum.TextXAlignment.Left
    SliderLabel.Parent = SliderFrame
    
    local SliderBar = Instance.new("Frame")
    SliderBar.Name = "Bar"
    SliderBar.Size = UDim2.new(1, -24, 0, 6)
    SliderBar.Position = UDim2.new(0, 12, 0, 34)
    SliderBar.BackgroundColor3 = Color3.fromRGB(60, 60, 75)
    SliderBar.BorderSizePixel = 0
    
    local BarCorner = Instance.new("UICorner")
    BarCorner.CornerRadius = UDim.new(0, 3)
    BarCorner.Parent = SliderBar
    
    local Fill = Instance.new("Frame")
    Fill.Name = "Fill"
    Fill.Size = UDim2.new((default - min) / (max - min), 0, 1, 0)
    Fill.BackgroundColor3 = Color3.fromRGB(0, 170, 255)
    Fill.BorderSizePixel = 0
    
    local FillCorner = Instance.new("UICorner")
    FillCorner.CornerRadius = UDim.new(0, 3)
    FillCorner.Parent = Fill
    
    Fill.Parent = SliderBar
    
    local SliderBtn = Instance.new("TextButton")
    SliderBtn.Size = UDim2.new(1, 0, 1, 0)
    SliderBtn.BackgroundTransparency = 1
    SliderBtn.Text = ""
    SliderBtn.Parent = SliderBar
    
    SliderBar.Parent = SliderFrame
    
    local currentValue = default
    
    local function UpdateSlider(input)
        local pos = math.clamp((input.Position.X - SliderBar.AbsolutePosition.X) / SliderBar.AbsoluteSize.X, 0, 1)
        currentValue = min + (max - min) * pos
        currentValue = math.floor(currentValue * 100 + 0.5) / 100
        Fill.Size = UDim2.new(pos, 0, 1, 0)
        SliderLabel.Text = title .. ": " .. tostring(currentValue)
        if callback then
            callback(currentValue)
        end
    end
    
    SliderBtn.MouseButton1Down:Connect(function()
        local connection
        connection = RunService.RenderStepped:Connect(function()
            if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
                connection:Disconnect()
                return
            end
            UpdateSlider({Position = Vector2.new(UserInputService:GetMouseLocation().X, 0)})
        end)
    end)
    
    SliderBtn.TouchTap:Connect(function(input)
        UpdateSlider({Position = input.Position})
    end)
    
    SliderFrame.Parent = parent.ContentFrame
    return {
        Frame = SliderFrame,
        SetValue = function(val)
            currentValue = math.clamp(val, min, max)
            local pos = (currentValue - min) / (max - min)
            Fill.Size = UDim2.new(pos, 0, 1, 0)
            SliderLabel.Text = title .. ": " .. tostring(currentValue)
            if callback then callback(currentValue) end
        end,
        GetValue = function() return currentValue end
    }
end

function UILib:CreateButton(parent, title, callback)
    local Button = Instance.new("TextButton")
    Button.Name = "Btn_" .. title
    Button.Size = UDim2.new(1, -16, 0, 38)
    Button.BackgroundColor3 = Color3.fromRGB(0, 170, 255)
    Button.BorderSizePixel = 0
    Button.Text = title
    Button.TextColor3 = Color3.fromRGB(255, 255, 255)
    Button.TextSize = 14
    Button.Font = Enum.Font.GothamBold
    
    local BtnCorner = Instance.new("UICorner")
    BtnCorner.CornerRadius = UDim.new(0, 8)
    BtnCorner.Parent = Button
    
    -- 按下效果
    Button.MouseButton1Down:Connect(function()
        TweenService:Create(Button, TweenInfo.new(0.1), {BackgroundColor3 = Color3.fromRGB(0, 130, 200)}):Play()
    end)
    Button.MouseButton1Up:Connect(function()
        TweenService:Create(Button, TweenInfo.new(0.1), {BackgroundColor3 = Color3.fromRGB(0, 170, 255)}):Play()
    end)
    
    Button.MouseButton1Click:Connect(function()
        if callback then
            callback()
        end
    end)
    
    Button.Parent = parent.ContentFrame
    return Button
end

function UILib:CreateDropdown(parent, title, options, default, callback)
    local DropFrame = Instance.new("Frame")
    DropFrame.Name = "Drop_" .. title
    DropFrame.Size = UDim2.new(1, -16, 0, 42)
    DropFrame.BackgroundColor3 = Color3.fromRGB(35, 35, 50)
    DropFrame.BackgroundTransparency = 0.3
    DropFrame.BorderSizePixel = 0
    DropFrame.ClipsDescendants = true
    
    local DropCorner = Instance.new("UICorner")
    DropCorner.CornerRadius = UDim.new(0, 8)
    DropCorner.Parent = DropFrame
    
    local DropLabel = Instance.new("TextLabel")
    DropLabel.Size = UDim2.new(0.5, 0, 1, 0)
    DropLabel.Position = UDim2.new(0, 12, 0, 0)
    DropLabel.BackgroundTransparency = 1
    DropLabel.Text = title
    DropLabel.TextColor3 = Color3.fromRGB(220, 220, 230)
    DropLabel.TextSize = 14
    DropLabel.Font = Enum.Font.GothamMedium
    DropLabel.TextXAlignment = Enum.TextXAlignment.Left
    DropLabel.Parent = DropFrame
    
    local SelectedText = Instance.new("TextLabel")
    SelectedText.Size = UDim2.new(0.4, 0, 1, 0)
    SelectedText.Position = UDim2.new(0.5, 0, 0, 0)
    SelectedText.BackgroundTransparency = 1
    SelectedText.Text = default or options[1]
    SelectedText.TextColor3 = Color3.fromRGB(0, 170, 255)
    SelectedText.TextSize = 14
    SelectedText.Font = Enum.Font.GothamBold
    SelectedText.TextXAlignment = Enum.TextXAlignment.Right
    SelectedText.Parent = DropFrame
    
    local DropButton = Instance.new("TextButton")
    DropButton.Size = UDim2.new(1, 0, 1, 0)
    DropButton.BackgroundTransparency = 1
    DropButton.Text = ""
    DropButton.Parent = DropFrame
    
    local isOpen = false
    local OptionButtons = {}
    
    DropButton.MouseButton1Click:Connect(function()
        isOpen = not isOpen
        if isOpen then
            DropFrame.Size = UDim2.new(1, -16, 0, 42 + #options * 32)
            for i, opt in ipairs(options) do
                local OptBtn = Instance.new("TextButton")
                OptBtn.Size = UDim2.new(1, 0, 0, 30)
                OptBtn.Position = UDim2.new(0, 0, 0, 42 + (i-1) * 32)
                OptBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 60)
                OptBtn.BorderSizePixel = 0
                OptBtn.Text = opt
                OptBtn.TextColor3 = Color3.fromRGB(200, 200, 210)
                OptBtn.TextSize = 13
                OptBtn.Font = Enum.Font.GothamMedium
                OptBtn.Parent = DropFrame
                
                OptBtn.MouseButton1Click:Connect(function()
                    SelectedText.Text = opt
                    isOpen = false
                    DropFrame.Size = UDim2.new(1, -16, 0, 42)
                    for _, b in ipairs(OptionButtons) do
                        b:Destroy()
                    end
                    OptionButtons = {}
                    if callback then callback(opt) end
                end)
                
                table.insert(OptionButtons, OptBtn)
            end
        else
            DropFrame.Size = UDim2.new(1, -16, 0, 42)
            for _, b in ipairs(OptionButtons) do
                b:Destroy()
            end
            OptionButtons = {}
        end
    end)
    
    DropFrame.Parent = parent.ContentFrame
    return {
        Frame = DropFrame,
        GetValue = function() return SelectedText.Text end
    }
end

-- ==================== 构建UI ====================
local Window = UILib:CreateWindow("MegaFish AutoFarm v2.0")

-- 统计信息标签
StatsLabel = Instance.new("TextLabel")
StatsLabel.Size = UDim2.new(1, -16, 0, 110)
StatsLabel.BackgroundColor3 = Color3.fromRGB(30, 30, 45)
StatsLabel.BackgroundTransparency = 0.2
StatsLabel.BorderSizePixel = 0
StatsLabel.Text = "加载中..."
StatsLabel.TextColor3 = Color3.fromRGB(200, 200, 220)
StatsLabel.TextSize = 12
StatsLabel.Font = Enum.Font.GothamMedium
StatsLabel.TextXAlignment = Enum.TextXAlignment.Left
StatsLabel.RichText = true

local StatsCorner = Instance.new("UICorner")
StatsCorner.CornerRadius = UDim.new(0, 8)
StatsCorner.Parent = StatsLabel

local StatsPadding = Instance.new("UIPadding")
StatsPadding.PaddingLeft = UDim.new(0, 10)
StatsPadding.PaddingTop = UDim.new(0, 8)
StatsPadding.Parent = StatsLabel

StatsLabel.Parent = Window.ContentFrame

-- 功能开关
UILib:CreateSection(Window, "⚙️ 功能开关")

local ToggleAutoFish = UILib:CreateToggle(Window, "自动钓鱼", true, function(state)
    Settings.AutoFish = state
end)

local ToggleAutoSell = UILib:CreateToggle(Window, "自动卖鱼", true, function(state)
    Settings.AutoSell = state
end)

local ToggleAutoClick = UILib:CreateToggle(Window, "自动点击", true, function(state)
    Settings.AutoClick = state
end)

local ToggleAntiAFK = UILib:CreateToggle(Window, "防挂机AFK", true, function(state)
    Settings.AntiAFK = state
end)

local ToggleSmartTP = UILib:CreateToggle(Window, "智能传送", true, function(state)
    Settings.SmartTP = state
end)

local ToggleBoat = UILib:CreateToggle(Window, "自动开船", false, function(state)
    Settings.AutoToggleBoat = state
end)

-- 参数调节
UILib:CreateSection(Window, "🎛️ 参数调节")

local SliderFishDelay = UILib:CreateSlider(Window, "钓鱼间隔", 0.1, 2.0, Settings.FishDelay, function(val)
    Settings.FishDelay = val
end)

local SliderSellThreshold = UILib:CreateSlider(Window, "卖鱼阈值", 5, 50, Settings.SellThreshold, function(val)
    Settings.SellThreshold = math.floor(val)
end)

local SliderClickDelay = UILib:CreateSlider(Window, "点击间隔", 0.01, 0.5, Settings.ClickDelay, function(val)
    Settings.ClickDelay = val
end)

-- 区域选择
UILib:CreateSection(Window, "🗺️ 钓鱼区域")

local zoneNames = {}
for _, z in ipairs({"1","2","3","4","5","6","7","8"}) do
    table.insert(zoneNames, "Zone " .. z .. " - " .. FishingZones[z].name)
end

local DropZone = UILib:CreateDropdown(Window, "选择区域", zoneNames, "Zone 8 - 传说区", function(selected)
    local zoneNum = string.match(selected, "Zone (%d+)")
    if zoneNum then
        Settings.CurrentZone = zoneNum
        Notify("区域切换", "已切换到 Zone " .. zoneNum .. " - " .. FishingZones[zoneNum].name)
    end
end)

local spotNames = {}
for _, s in ipairs(FishingZones["8"].spots) do
    table.insert(spotNames, s)
end

local DropSpot = UILib:CreateDropdown(Window, "选择钓点", spotNames, "fl7", function(selected)
    Settings.CurrentSpot = selected
    Notify("钓点切换", "已切换到 " .. selected)
end)

-- 快捷操作
UILib:CreateSection(Window, "🎯 快捷操作")

UILib:CreateButton(Window, "🎣 手动钓鱼", function()
    if DoFish() then
        Notify("钓鱼", "已发送钓鱼请求")
    else
        Notify("错误", "钓鱼点不存在!")
    end
end)

UILib:CreateButton(Window, "💰 一键卖鱼", function()
    DoSell()
    Settings.CatchCount = 0
    Notify("卖鱼", "已卖出所有鱼")
end)

UILib:CreateButton(Window, "🚢 开/关船", function()
    DoToggleBoat()
    Notify("船只", "已切换船只状态")
end)

UILib:CreateButton(Window, "🏠 返回大厅", function()
    DoReturnTo()
    Notify("传送", "正在返回大厅...")
end)

UILib:CreateButton(Window, "📍 传送至最近点", function()
    local best = FindBestSpot()
    if best then
        Settings.CurrentZone = best.zone
        Settings.CurrentSpot = best.spotName
        TeleportToSpot(best.obj)
        Notify("传送", "已传送到 Zone " .. best.zone .. " " .. best.spotName)
    else
        Notify("错误", "未找到可用钓鱼点!")
    end
end)

UILib:CreateButton(Window, "🔄 重置统计", function()
    Settings.TotalCatch = 0
    Settings.CatchCount = 0
    Settings.TotalSell = 0
    Settings.ExpGained = 0
    Settings.SessionStart = tick()
    Notify("统计", "统计数据已重置")
end)

UILib:CreateButton(Window, "❌ 关闭脚本", function()
    if FishLoop then FishLoop:Disconnect() end
    if ClickLoop then ClickLoop:Disconnect() end
    if AntiAFKLoop then AntiAFKLoop:Disconnect() end
    if NotifyConnection then NotifyConnection:Disconnect() end
    if CatchResultConnection then CatchResultConnection:Disconnect() end
    if ReplicaConnection then ReplicaConnection:Disconnect() end
    Window.ScreenGui:Destroy()
    Notify("关闭", "MegaFish 已关闭, 感谢使用!")
end)

-- 底部信息
local Footer = Instance.new("TextLabel")
Footer.Size = UDim2.new(1, -16, 0, 25)
Footer.BackgroundTransparency = 1
Footer.Text = "MegaFish v2.0 | Made with Remote Spy"
Footer.TextColor3 = Color3.fromRGB(120, 120, 140)
Footer.TextSize = 11
Footer.Font = Enum.Font.Gotham
Footer.Parent = Window.ContentFrame

-- ==================== 启动所有功能 ====================
local function StartAll()
    -- 启动核心循环
    StartFishLoop()
    StartClickLoop()
    StartAntiAFK()
    
    -- 启动监听器
    pcall(StartNotifyListener)
    pcall(StartCatchListener)
    pcall(StartReplicaListener)
    
    -- 启动统计更新
    spawn(function()
        while task.wait(1) do
            pcall(UpdateStats)
        end
    end)
    
    -- 初始化通知
    Notify("MegaFish", "全功能脚本已启动!", 3)
    Notify("提示", "当前区域: Zone " .. Settings.CurrentZone .. " " .. Settings.CurrentSpot, 2)
end

-- ==================== 错误处理 ====================
local function SafeStart()
    local success, err = pcall(StartAll)
    if not success then
        warn("MegaFish 启动失败: " .. tostring(err))
        Notify("错误", "启动失败: " .. tostring(err), 5)
    end
end

-- 延迟启动确保所有对象加载
spawn(function()
    task.wait(1)
    SafeStart()
end)

-- 手机端触摸优化
if UserInputService.TouchEnabled then
    -- 设置UI为触摸友好模式
    Window.MainFrame.Size = UDim2.new(0, 330, 0, 480)
    Window.MainFrame.Position = UDim2.new(0.5, -165, 0.5, -240)
end

-- 返回UI引用
return Window