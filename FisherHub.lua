--════════════════════════════════════════════════════════════════════════
--  FisherHub · 渔场全能助手  v2.0  基于 RemoteSpy 抓包重制版
--──────────────────────────────────────────────────────────────────────────
--  ▸ 本版完全依据 RemoteSpy 抓到的真实远程协议重写，不再依赖旧版写死逻辑。
--
 --  ▸ 已确认的远程接口 (抓包 2026-08-29T04:20~05:05):
 --     发送  Events.Click       :FireServer()            → 点击 / 积累经验
 --     发送  Events.CatchFish   :FireServer()            → 收鱼
 --     发送  Events.Sell        :FireServer("all")       → 出售背包全部 (背包满清空)
 --     发送  Events.ToggleBoat  :FireServer()            → 切换船
 --     接收  Events.CatchFish   (字符串)                  → 钓到的鱼ID (如 "fl6")
 --     接收  Events.HitWall     (布尔)                    → 撞墙反馈
 --     接收  RemoteEvents.ReplicaSet(554, {路径}, 值)     → 数据同步
 --            已观测键: stats.exp / stats.lvl / zone / fishingPower /
 --                     wallDamage / tripBackpack(数组)
 --
 --  ▸ 功能:
 --     [自动点击] 循环 FireServer Click → 挂机积累经验
 --     [自动收鱼] 监听 CatchFish 回推 → 自动 FireServer CatchFish
 --     [自动出售] 背包满自动 FireServer Sell("all") 清空
 --     [自动切船] 可选开关 ToggleBoat
 --     [水池挂机] 在水池边全程点击/收鱼 (需手动走到水池, 协议无传送接口)
 --     [数据面板] exp / 等级 / 区域 / 钓鱼力 / 墙伤害 / 本次背包
 --
 --  ▸ 注: 抓包日志中未发现任何传送/传送区/Zones 切换类远程接口，
 --     故「一键传送去水池」无法直接实现，仅提供「手动走到水池后挂机」。
--
--  ▸ 适配执行器: Delta / Codex / Fluxus 等 (手机优先)
--  ▸ UI 库: Velvet v3.2.0 · 多镜像自动切换 · 悬浮圆钮
--  ▸ 用法: 整段粘贴进执行器运行，窗口自动弹出。
--════════════════════════════════════════════════════════════════════════

--═══════════════ 0. 服务与基础工具 ═══════════════
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local StarterGui        = game:GetService("StarterGui")
local LocalPlayer       = Players.LocalPlayer

local PHASE = "[FisherHub] "
local function log(...)      print(PHASE .. string.format(...)) end
local function logWarn(...)  warn(PHASE .. string.format(...)) end

local function rawNotify(title, text, dur)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = title, Text = text, Duration = dur or 8,
        })
    end)
end

local function fmtNum(n)
    if type(n) ~= "number" then return tostring(n) end
    local abs = math.abs(n)
    if abs >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if abs >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if abs >= 1e3 then return string.format("%.2fk", n / 1e3) end
    if abs >= 10  then return string.format("%.0f", n) end
    return (string.format("%.2f", n):gsub("%.?0+$", ""))
end

--═══════════════ 1. 等待式远程查找 (解决时序竞态) ═══════════════
-- 旧版故障根因: 脚本执行过早时 FindFirstChild 返回 nil。
-- 这里改为循环等待式查找，最多等 10 秒。
local function resolveRSWait(path, maxWait)
    local waitUntil = os.clock() + (maxWait or 10)
    local obj = ReplicatedStorage
    while os.clock() < waitUntil do
        local cur = obj
        local found = true
        for _, seg in ipairs(path) do
            cur = cur and cur:FindFirstChild(seg)
            if not cur then found = false break end
        end
        if found and cur then return cur end
        task.wait(0.15)
    end
    return nil
end

--═══════════════ 2. 远程接口解析 ═══════════════
local EVT = {}
local ready = false

local function resolveRemotes()
    EVT.Click      = resolveRSWait({ "Events", "Click" })
    EVT.CatchFish  = resolveRSWait({ "Events", "CatchFish" })
    EVT.Sell       = resolveRSWait({ "Events", "Sell" })
    EVT.ToggleBoat = resolveRSWait({ "Events", "ToggleBoat" })
    EVT.HitWall    = resolveRSWait({ "Events", "HitWall" })
    EVT.ReplicaSet = resolveRSWait({ "RemoteEvents", "ReplicaSet" })
    ready = EVT.Click and EVT.CatchFish and EVT.ReplicaSet
    return ready
end

--═══════════════ 3. 玩家数据状态 (由 ReplicaSet 同步) ═══════════════
local Data = {
    exp          = 0,
    lvl          = 0,
    zone         = 0,
    fishingPower = 0,
    wallDamage   = 0,
    backpack     = {},
    lastFish     = "",
}

local function applyReplicaSet(args)
    -- 协议: (554, {路径...}, 值)
    if type(args) ~= "table" then return end
    local path = args[2]
    local val  = args[3]
    if type(path) ~= "table" or #path == 0 then return end
    local k1, k2 = path[1], path[2]

    if k1 == "stats" then
        if k2 == "exp" then Data.exp = tonumber(val) or Data.exp end
        if k2 == "lvl" then Data.lvl = tonumber(val) or Data.lvl end
    elseif k1 == "zone" then
        Data.zone = tonumber(val) or Data.zone
    elseif k1 == "fishingPower" then
        Data.fishingPower = tonumber(val) or Data.fishingPower
    elseif k1 == "wallDamage" then
        Data.wallDamage = tonumber(val) or Data.wallDamage
    elseif k1 == "tripBackpack" then
        if type(val) == "table" then
            Data.backpack = {}
            for _, item in ipairs(val) do
                table.insert(Data.backpack, tostring(item))
            end
        end
    end
end

--═══════════════ 4. 多镜像加载 Velvet UI ═══════════════
local MIRRORS = {
    { name = "jsDelivr",      url = "https://cdn.jsdelivr.net/gh/DexCodeSX/Velvet@main/%s" },
    { name = "jsDelivr备用",  url = "https://fastly.jsdelivr.net/gh/DexCodeSX/Velvet@main/%s" },
    { name = "jsDelivr备用2", url = "https://testingcf.jsdelivr.net/gh/DexCodeSX/Velvet@main/%s" },
    { name = "ghfast镜像",    url = "https://ghfast.top/https://raw.githubusercontent.com/DexCodeSX/Velvet/main/%s" },
    { name = "gh-proxy镜像",  url = "https://gh-proxy.com/raw.githubusercontent.com/DexCodeSX/Velvet/main/%s" },
    { name = "GitHub直连",    url = "https://raw.githubusercontent.com/DexCodeSX/Velvet/main/%s" },
}

local mirrorIdx = nil
local function httpGet(url)
    return (syn and syn.request) and syn.request({ Url = url, Method = "GET" }).Body
        or game:HttpGet(url)
end

local function fetchFile(fileName)
    local order = {}
    if mirrorIdx then table.insert(order, mirrorIdx) end
    for i = 1, #MIRRORS do
        if i ~= mirrorIdx then table.insert(order, i) end
    end
    for _, idx in ipairs(order) do
        local m = MIRRORS[idx]
        local url = string.format(m.url, fileName)
        local ok, body = pcall(httpGet, url)
        if ok and type(body) == "string" and #body > 100 then
            mirrorIdx = idx
            return body
        end
    end
    return nil
end

local function loadChunk(content, label)
    if not content then return nil, "无内容" end
    content = content:gsub("^\239\187\191", "")
    local fn, err = loadstring(content, "=" .. label)
    if not fn then return nil, err end
    return fn()
end

log("正在下载界面库 (6 镜像自动切换)…")
local Velvet = loadChunk(fetchFile("Library.lua"), "VelvetLibrary")
if not Velvet then
    rawNotify("FisherHub", "界面库下载失败，请检查网络后重试", 10)
    error("Velvet UI 加载失败")
end
pcall(function()
    local icons = loadChunk(fetchFile("addons/Icons.lua"), "VelvetIcons")
    if icons then Velvet:SetIcons(icons) end
end)

--═══════════════ 5. 行为开关状态 ═══════════════
local Toggle = {
    autoClick  = false,
    autoCatch  = false,
    autoSell   = false,
    autoBoat   = false,
    autoPool   = false, -- 水池挂机：仅点击+收鱼循环（需手动走到水池）
}

local sellCount = 0

--═══════════════ 6. 核心自动化循环 ═══════════════
local lastClick = 0
local clickDelay = 0.28  -- 秒，可调
local clickCount = 0

local function doClick()
    if not (ready and Toggle.autoClick) then return end
    local now = os.clock()
    if now - lastClick < clickDelay then return end
    lastClick = now
    clickCount = clickCount + 1
    pcall(function() EVT.Click:FireServer() end)
end

local lastCatch = 0
local targetFish = "fs4" -- 优先收的目标鱼（可留空表示收任意鱼）

-- 递归枚举所有鱼实例，按优先级返回：先找精确匹配 targetFish 的，找不到再返回第一条任意鱼。
local function findAllFish()
    local zones = workspace and workspace:FindFirstChild("Zones")
    if not zones then return nil end

    local fishList = {}
    local function scan(node, depth)
        if depth > 4 then return end
        for _, child in ipairs(node:GetChildren()) do
            local n = tostring(child.Name or "")
            if n:match("^f[a-z]%d") then
                table.insert(fishList, child)
            end
        end
        for _, child in ipairs(node:GetChildren()) do
            scan(child, depth + 1)
        end
    end
    scan(zones, 0)
    return fishList
end

local function findCatchableFish()
    local fishList = findAllFish()
    if not fishList or #fishList == 0 then return nil end

    -- 优先返回目标鱼（如 fs4）
    if targetFish and targetFish ~= "" then
        for _, fish in ipairs(fishList) do
            if tostring(fish.Name or "") == targetFish then
                return fish
            end
        end
    end

    -- 找不到目标鱼，退回收第一条任意鱼
    return fishList[1]
end

local function doCatch()
    if not (ready and Toggle.autoCatch) then return end
    local now = os.clock()
    if now - lastCatch < 0.3 then return end
    lastCatch = now
    local fish = findCatchableFish()
    if not fish then return end
    pcall(function() EVT.CatchFish:FireServer(fish) end)
end

-- 自动出售：背包满自动触发 Sell:FireServer("all") 清空全部鱼。
-- 协议铁证(日志 3093-3115): ReplicatedStorage.Events.Sell, FireServer("all")。
local lastSell = 0
local sellCooldown = 3 -- 秒，出售后防抖，避免连续触发
local backpackLimit = 15 -- 鱼种类/条数达到此阈值即判定"满"(可按游戏实际容量调整)

local function doSell(force)
    if not (ready and Toggle.autoSell) then return end
    if not EVT.Sell then return end
    if not force and #Data.backpack < backpackLimit then return end
    local now = os.clock()
    if now - lastSell < sellCooldown then return end
    lastSell = now
    pcall(function() EVT.Sell:FireServer("all") end)
    sellCount = sellCount + 1
    log("背包已满 (%d)，已出售全部", #Data.backpack)
end

-- 自动切船：ToggleBoat 真实协议是 FireServer(true)（切换船），非撞墙。
-- 撞墙(HitWall)是纯回推事件，服务器检测到实际物理碰撞后才通知，客户端无法模拟。
local lastBoat = 0
local boatDelay = 5 -- 秒，切船间隔
local function doBoat()
    if not (ready and Toggle.autoBoat) then return end
    local now = os.clock()
    if now - lastBoat < boatDelay then return end
    lastBoat = now
    pcall(function() EVT.ToggleBoat:FireServer(true) end)
end

-- 主循环
RunService.Heartbeat:Connect(function()
    doClick()
    doCatch()
    doSell()
    if Toggle.autoBoat then doBoat() end
end)

--═══════════════ 7. 事件监听 ═══════════════
local function bindListeners()
    -- CatchFish 回推 → 记录鱼ID + 将鱼对象加入收鱼队列
    if EVT.CatchFish then
        -- 若之前已绑定则跳过，避免重复
        if not EVT._catBound then
            EVT._catBound = true
            EVT.CatchFish.OnClientEvent:Connect(function(fishId, value)
                -- 回推只给鱼ID字符串(如"fl6")和一个数字(经验/价值)，仅用于展示，
                -- 收鱼动作由 doCatch() 主动枚举鱼对象完成，无需在此反查。
                Data.lastFish = tostring(fishId or "")
                Data.lastCatchValue = tonumber(value) or nil
            end)
        end
    end

    -- HitWall 反馈
    if EVT.HitWall then
        if not EVT._wallBound then
            EVT._wallBound = true
            EVT.HitWall.OnClientEvent:Connect(function(...)
                Data.hitWallCount = (Data.hitWallCount or 0) + 1
            end)
        end
    end

    -- ReplicaSet 数据同步
    if EVT.ReplicaSet then
        if not EVT._rsBound then
            EVT._rsBound = true
            EVT.ReplicaSet.OnClientEvent:Connect(function(...)
                applyReplicaSet({ ... })
            end)
        end
    end
end

--═══════════════ 8. UI 构建 (对齐 Velvet v3.2.0 真实 API) ═══════════════
local Window = Velvet:CreateWindow({
    Title    = "FisherHub",
    SubTitle = "v2.0 · 抓包重制版",
})

-- 主标签页：自动化
local tabAuto = Window:AddTab("自动化", "zap")

local clickSec = tabAuto:AddSection("自动点击 · Events.Click")
clickSec:AddToggle("autoClick", {
    Text = "自动点击 (积累经验)",
    Default = false,
    Callback = function(v) Toggle.autoClick = v end,
})
clickSec:AddSlider("clickDelay", {
    Text = "点击间隔 (秒)",
    Min = 0.05, Max = 2, Default = 0.28, Increment = 0.01, Suffix = " 秒",
    Callback = function(v) clickDelay = v end,
})

local catchSec = tabAuto:AddSection("自动收鱼 · Events.CatchFish")
catchSec:AddToggle("autoCatch", {
    Text = "自动收鱼",
    Default = false,
    Callback = function(v) Toggle.autoCatch = v end,
})
catchSec:AddTextbox("targetFish", {
    Text = "优先目标鱼 (留空收任意)",
    Default = "fs4",
    Callback = function(v) targetFish = v end,
})

local boatSec = tabAuto:AddSection("自动切船 · Events.ToggleBoat")
boatSec:AddToggle("autoBoat", {
    Text = "自动切船 (FireServer true)",
    Default = false,
    Callback = function(v) Toggle.autoBoat = v end,
})
boatSec:AddSlider("boatDelay", {
    Text = "切船间隔 (秒)",
    Min = 1, Max = 30, Default = 5, Increment = 1, Suffix = " 秒",
    Callback = function(v) boatDelay = v end,
})

local sellSec = tabAuto:AddSection("自动出售 · Events.Sell")
sellSec:AddToggle("autoSell", {
    Text = "背包满自动出售 (Sell all)",
    Default = false,
    Callback = function(v) Toggle.autoSell = v end,
})
sellSec:AddSlider("backpackLimit", {
    Text = "背包满判定条数",
    Min = 1, Max = 50, Default = 15, Increment = 1, Suffix = " 条",
    Callback = function(v) backpackLimit = v end,
})

local poolSec = tabAuto:AddSection("水池挂机 · 无传送接口")
poolSec:AddButton("去水池挂机", function()
    -- 协议层面无传送接口，只能开启点击+收鱼循环；需手动走到水池。
    Toggle.autoClick = true
    Toggle.autoCatch = true
    rawNotify("FisherHub", "已开启水池挂机（点击+收鱼），请先手动走到水池", 6)
end)

-- 数据面板标签页
local tabData = Window:AddTab("数据", "activity")

local dataSec = tabData:AddSection("实时数据 · ReplicaSet")
local ui = {}
ui.expLabel  = dataSec:AddLabel("经验: 0")
ui.lvlLabel  = dataSec:AddLabel("等级: 0")
ui.zoneLabel = dataSec:AddLabel("区域: 0")
ui.fpLabel   = dataSec:AddLabel("钓鱼力: 0")
ui.wdLabel   = dataSec:AddLabel("墙伤害: 0")
ui.bpLabel   = dataSec:AddLabel("本次背包: ")
ui.fishLabel = dataSec:AddLabel("最后一条鱼: —")

local sessSec = tabData:AddSection("会话统计")
ui.clickLabel = sessSec:AddLabel("自动点击: 0 次")
ui.sellLabel  = sessSec:AddLabel("自动出售: 0 次")

local function refreshData()
    if ui.expLabel  then pcall(function() ui.expLabel:Set("经验: " .. fmtNum(Data.exp)) end) end
    if ui.lvlLabel  then pcall(function() ui.lvlLabel:Set("等级: " .. tostring(Data.lvl)) end) end
    if ui.zoneLabel then pcall(function() ui.zoneLabel:Set("区域: " .. tostring(Data.zone)) end) end
    if ui.fpLabel   then pcall(function() ui.fpLabel:Set("钓鱼力: " .. fmtNum(Data.fishingPower)) end) end
    if ui.wdLabel   then pcall(function() ui.wdLabel:Set("墙伤害: " .. fmtNum(Data.wallDamage)) end) end
    if ui.bpLabel   then pcall(function() ui.bpLabel:Set("本次背包: " .. table.concat(Data.backpack, ", ")) end) end
    if ui.fishLabel then pcall(function() ui.fishLabel:Set("最后一条鱼: " .. tostring(Data.lastFish)) end) end
    if ui.clickLabel then pcall(function() ui.clickLabel:Set("自动点击: " .. tostring(clickCount) .. " 次") end) end
    if ui.sellLabel  then pcall(function() ui.sellLabel:Set("自动出售: " .. tostring(sellCount) .. " 次") end) end
end

-- 水印
pcall(function()
    Velvet:CreateWatermark({
        Text     = "FisherHub v2.0",
        Position = UDim2.new(0, 12, 0, 12),
    })
end)

-- 定期刷新面板
task.spawn(function()
    while task.wait(0.5) do pcall(refreshData) end
end)

--═══════════════ 9. 启动 ═══════════════
local ok = resolveRemotes()
if ok then
    log("远程接口就绪: Click/CatchFish/Sell/ToggleBoat/HitWall/ReplicaSet")
    bindListeners()
    rawNotify("FisherHub", "v2.0 已就绪，勾选开关即可挂机", 6)
    refreshData()
else
    rawNotify("FisherHub", "远程接口未就绪，请进入游戏后重试", 10)
    logWarn("远程接口缺失: 请在进入渔场后再运行脚本")
end