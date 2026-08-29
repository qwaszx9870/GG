--════════════════════════════════════════════════════════════════════════
--  FisherHub · 渔场全能助手  v1.2   多镜像加固版 (手机端优先)
--──────────────────────────────────────────────────────────────────────────
--  ▸ v1.2 修复说明 (针对"不能用"):
--      1. 界面库从 GitHub 单一源下载, 国内网络经常连不上导致整个脚本没反应。
--         现已内置 6 个镜像源 (jsDelivr × 3 / ghfast / gh-proxy / GitHub), 自动逐个尝试,
--         并记住可用的那个; 全部失败时会弹出游戏原生通知告诉你原因。
--      2. 整个脚本包在错误捕获里, 任何一步出错都会弹出原生通知 + 控制台
--         打印详细错误, 不再"无声失败"。
--      3. 新增设置页"运行自检" (测试通知 / 测试点击远程 / 测试远程寻址)。
--
--  ▸ 依据 Remote Spy 抓包 (999.log) 逆向出的游戏远程接口:
--      发送  Events.Click       :FireServer()            → 点击 / 获取经验
--      发送  Events.CatchFish   :FireServer(鱼实例)       → 捕鱼
--      接收  Events.HitWall     (bool)                   → 撞墙反馈
--      接收  Events.Notify      (文本)                    → 游戏提示(背包满等)
--      接收  RemoteEvents.ReplicaSet(编号, 路径, 值)      → 数据同步
--            已观测键: stats.exp / zone / wallDamage
--
--  ▸ 适配执行器: Delta / Codex / Fluxus / Arceus X / Solara 等 (手机·PC 通用)
--  ▸ UI 库: Velvet UI · 自动适配手机屏幕 · 悬浮圆钮开/关 · 手势滑动切页
--  ▸ 用法: 整段粘贴进执行器运行。窗口自动弹出; 关闭后屏幕保留悬浮圆钮,
--          点圆钮重开; 手机端也支持手势滑页。
--════════════════════════════════════════════════════════════════════════

--═══════════════ 0. 服务与基础工具 ═══════════════
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local TeleportService   = game:GetService("TeleportService")
local VirtualUser       = game:GetService("VirtualUser")
local StarterGui        = game:GetService("StarterGui")
local Workspace         = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local isMobile   = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

local executorName = "未知"
pcall(function() executorName = identifyexecutor() or "未知" end)

local PHASE = "[FisherHub] "
local function log(...)      print(PHASE .. string.format(...)) end
local function logWarn(...)  warn(PHASE .. string.format(...)) end

-- 游戏原生通知 (不依赖任何 UI 库, 库加载失败时也能弹出来)
local function rawNotify(title, text, dur)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title    = title,
            Text     = text,
            Duration = dur or 8,
        })
    end)
end

local function truncStr(s, max)
    s = tostring(s)
    if #s > (max or 60) then return s:sub(1, max) .. "…" end
    return s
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

local function fmtTime(sec)
    sec = math.floor(sec or 0)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format("%d时%02d分%02d秒", h, m, s) end
    return string.format("%02d分%02d秒", m, s)
end

-- 任意值 → 紧凑文本 (用于日志)
local function serialize(v, depth)
    depth = depth or 0
    local t = typeof(v)
    if t == "string" then
        return '"' .. truncStr(v, 48) .. '"'
    elseif t == "number" then
        if math.abs(v) >= 1e6 then return string.format("%.3g", v) end
        return tostring(v)
    elseif t == "boolean" then
        return tostring(v)
    elseif t == "nil" then
        return "nil"
    elseif t == "Instance" then
        local ok, path = pcall(function() return v:GetFullName() end)
        return (ok and path) or t
    elseif t == "Vector3" then
        return string.format("V3(%.1f, %.1f, %.1f)", v.X, v.Y, v.Z)
    elseif t == "CFrame" then
        return "CFrame"
    elseif t == "Color3" then
        return string.format("RGB(%d, %d, %d)",
            math.floor(v.R * 255), math.floor(v.G * 255), math.floor(v.B * 255))
    elseif t == "EnumItem" then
        return tostring(v)
    elseif t == "table" then
        if depth >= 2 then return "{…}" end
        local parts, count = {}, 0
        for k, val in pairs(v) do
            count = count + 1
            if count > 6 then
                table.insert(parts, "…")
                break
            end
            local key = (type(k) == "string") and (k .. "=") or ""
            table.insert(parts, key .. serialize(val, depth + 1))
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return t
end

local function serializeArgs(n, ...)
    local parts = {}
    for i = 1, n do
        parts[#parts + 1] = serialize((select(i, ...)))
    end
    return table.concat(parts, ", ")
end

local function deepCopy(v, depth)
    depth = depth or 0
    if typeof(v) == "table" and depth < 6 then
        local out = {}
        for k, val in pairs(v) do
            out[k] = deepCopy(val, depth + 1)
        end
        return out
    end
    return v
end

--═══════════════ 1. 多镜像加载 Velvet UI ═══════════════
local MIRRORS = {
    { name = "jsDelivr",      url = "https://cdn.jsdelivr.net/gh/DexCodeSX/Velvet@main/%s" },
    { name = "jsDelivr备用",  url = "https://fastly.jsdelivr.net/gh/DexCodeSX/Velvet@main/%s" },
    { name = "jsDelivr备用2", url = "https://testingcf.jsdelivr.net/gh/DexCodeSX/Velvet@main/%s" },
    { name = "ghfast镜像",    url = "https://ghfast.top/https://raw.githubusercontent.com/DexCodeSX/Velvet/main/%s" },
    { name = "gh-proxy镜像",  url = "https://gh-proxy.com/raw.githubusercontent.com/DexCodeSX/Velvet/main/%s" },
    { name = "GitHub直连",    url = "https://raw.githubusercontent.com/DexCodeSX/Velvet/main/%s" },
}

local mirrorIdx = nil   -- 记住成功的镜像, 后续插件复用

local function httpFetch(url)
    local ok, res = pcall(function() return game:HttpGet(url, true) end)
    if not ok then
        return nil, truncStr(res, 70)
    end
    if type(res) ~= "string" or #res < 800 then
        return nil, "返回内容异常 (" .. tostring(res and #res or 0) .. " 字节)"
    end
    if res:sub(1, 1) == "<" then
        return nil, "返回了网页而非脚本 (被墙/被劫持)"
    end
    if res:find("404: Not Found", 1, true) then
        return nil, "404 文件不存在"
    end
    return res, nil
end

local function fetchFile(fileName)
    -- 优先用已验证可用的镜像, 再按顺序尝试其余镜像
    local order = {}
    if mirrorIdx then table.insert(order, mirrorIdx) end
    for i = 1, #MIRRORS do
        if i ~= mirrorIdx then table.insert(order, i) end
    end
    local lastErr = "未知错误"
    for _, idx in ipairs(order) do
        local m = MIRRORS[idx]
        local content, err = httpFetch(m.url:format(fileName))
        if content then
            mirrorIdx = idx
            return content, m.name
        end
        lastErr = m.name .. ": " .. tostring(err)
        logWarn("镜像[%s] 拉取 %s 失败: %s", m.name, fileName, tostring(err))
    end
    return nil, lastErr
end

local function loadChunk(content, label)
    content = content:gsub("^\239\187\191", "")          -- 去 UTF-8 BOM
    local fn, syntaxErr = loadstring(content, "=" .. label)
    if not fn then
        return nil, "脚本解析失败: " .. truncStr(syntaxErr, 90)
    end
    local ok, res = pcall(fn)
    if not ok then
        return nil, "脚本执行失败: " .. truncStr(res, 90)
    end
    if type(res) ~= "table" then
        return nil, "返回值不是库表"
    end
    return res, nil
end

log("启动 · 执行器: %s · 设备: %s", executorName, isMobile and "手机" or "电脑")
log("正在下载界面库 (6 个镜像自动切换)…")

local Velvet, loadErr
do
    local content, srcName = fetchFile("Library.lua")
    if not content then
        loadErr = "界面库下载失败: " .. tostring(srcName)
    else
        if not content:find("CreateWindow", 1, true) then
            loadErr = "下载到的内容不是 Velvet 库"
        else
            Velvet, loadErr = loadChunk(content, "VelvetLibrary")
            if Velvet then
                log("界面库加载成功 (来源: %s)", srcName or "?")
            end
        end
    end
end

if not Velvet then
    logWarn("致命错误: %s", tostring(loadErr))
    rawNotify("FisherHub 无法启动",
        "界面库下载失败: " .. truncStr(tostring(loadErr), 90) ..
        " | 解决: 开VPN/换网络后重试, 或截图控制台红字发给开发者", 15)
    return
end

-- 图标包 (可选, 失败只是图标不显示, 不影响功能)
local iconsOk = false
pcall(function()
    local content = fetchFile("addons/Icons.lua")
    if content then
        local Icons = loadstring(content:gsub("^\239\187\191", ""), "=VelvetIcons")()
        if type(Icons) == "table" then
            Velvet:SetIcons(Icons)
            iconsOk = true
            log("图标包加载成功")
        end
    end
end)

--═══════════════ 2. 抓包接口绑定 ═══════════════
local function resolveRS(pathList)
    local cur = ReplicatedStorage
    for _, seg in ipairs(pathList) do
        if not cur then return nil end
        cur = cur:FindFirstChild(seg)
    end
    return cur
end

-- 等待式查找: 远程可能进入游戏后才同步出现, 找不到就短暂等待重试
local function resolveRSWait(pathList, timeout)
    timeout = timeout or 10
    local deadline = os.clock() + timeout
    local r = resolveRS(pathList)
    while not r and os.clock() < deadline do
        task.wait(0.15)
        r = resolveRS(pathList)
    end
    return r
end

local Remote = {
    Click      = function() return resolveRSWait({ "Events", "Click" }) end,
    CatchFish  = function() return resolveRSWait({ "Events", "CatchFish" }) end,
    HitWall    = function() return resolveRSWait({ "Events", "HitWall" }) end,
    Notify     = function() return resolveRSWait({ "Events", "Notify" }) end,
    ReplicaSet = function() return resolveRSWait({ "RemoteEvents", "ReplicaSet" }) end,
}

--═══════════════ 3. 运行状态 ═══════════════
local state = {
    destroyed = false,
    -- 自动点击
    autoClick = false, cps = 10, clickJitter = true,
    -- 自动捕鱼
    autoCatch = false, catchDelay = 0.25, catchPattern = "",
    catchZone = "全部区域", catchDeep = false, zoneRotate = "关闭",
    -- 远程实验室
    logOut = true, logInc = false, logPaused = false, logFilter = "",
    -- 视觉
    fishESP = false, espColor = Color3.fromRGB(124, 92, 252),
    watermark = true, watermarkPos = "左上",
    -- 玩家
    infJump = false, noclip = false, antiAfk = true, autoRejoin = false,
    wsSet = false, jpSet = false, walkSpeed = 16, jumpPower = 50,
    -- 数据
    statStream = false,
}

local session = {
    start = os.clock(),
    clicks = 0, catches = 0,
    expBase = nil, expLast = nil, expGain = 0,
    lastFishAt = os.clock(),
}

local live = { exp = "—", zone = "—", wallDamage = "—" }

local ui = {}        -- 界面元素引用
local conns = {}     -- 全部连接 (卸载时断开)
local function track(conn)
    table.insert(conns, conn)
    return conn
end

local function notify(title, content, ntype, dur)
    pcall(function()
        Velvet:Notify({
            Title    = title,
            Content  = content,
            Duration = dur or 4,
            Type     = ntype or "info",
        })
    end)
end

--═══════════════ 4. 功能核心 ═══════════════

-- —— 区域与鱼类扫描 ——
local function getZoneList()
    local zones = {}
    local root = Workspace:FindFirstChild("Zones")
    if root then
        for _, world in ipairs(root:GetChildren()) do
            for _, zone in ipairs(world:GetChildren()) do
                table.insert(zones, world.Name .. "/" .. zone.Name)
            end
        end
    end
    table.sort(zones)
    return zones
end

local function safeMatch(name, pattern)
    if pattern == nil or pattern == "" then return true end
    local ok, res = pcall(string.match, name, pattern)
    return ok and (res ~= nil)
end

local function collectFish()
    local list = {}
    local root = Workspace:FindFirstChild("Zones")
    if not root then return list end
    for _, world in ipairs(root:GetChildren()) do
        for _, zone in ipairs(world:GetChildren()) do
            local zoneId = world.Name .. "/" .. zone.Name
            if state.catchZone == "全部区域" or state.catchZone == zoneId then
                if state.catchDeep then
                    for _, inst in ipairs(zone:GetDescendants()) do
                        if safeMatch(inst.Name, state.catchPattern) then
                            table.insert(list, inst)
                        end
                    end
                else
                    for _, inst in ipairs(zone:GetChildren()) do
                        if safeMatch(inst.Name, state.catchPattern) then
                            table.insert(list, inst)
                        end
                    end
                end
            end
        end
    end
    return list
end

local function catchSweep()
    local remote = Remote.CatchFish()
    if not remote then
        notify("手动捕捉", "未找到 CatchFish 远程 (游戏可能已更新)", "error", 4)
        return
    end
    local fish = collectFish()
    local count = 0
    for _, f in ipairs(fish) do
        if f.Parent then
            pcall(function() remote:FireServer(f) end)
            session.catches = session.catches + 1
            count = count + 1
        end
    end
    notify("手动捕捉", string.format("已尝试捕捉 %d 条鱼", count),
        count > 0 and "success" or "warning", 4)
end

-- —— 传送 ——
local function teleportZone(zoneId)
    if not zoneId or zoneId == "" or zoneId == "(未发现区域)" then return false end
    local worldName, zoneName = zoneId:match("^([^/]+)/(.+)$")
    local root = Workspace:FindFirstChild("Zones")
    local world = root and root:FindFirstChild(worldName)
    local zone = world and world:FindFirstChild(zoneName)
    local target = zone and zone:FindFirstChildWhichIsA("BasePart", true)
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if target and hrp then
        hrp.CFrame = target.CFrame + Vector3.new(0, 10, 0)
        return true
    end
    return false
end

local function nextZone(current)
    local zones = getZoneList()
    if #zones == 0 then return nil end
    for i, z in ipairs(zones) do
        if z == current then
            return zones[(i % #zones) + 1]
        end
    end
    return zones[1]
end

local function rejoinSameServer()
    pcall(function() TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId) end)
end

local function rejoinNewServer()
    pcall(function() TeleportService:Teleport(game.PlaceId) end)
end

-- —— 玩家属性 ——
local function getHumanoid()
    local char = LocalPlayer.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end

local function applyMovement()
    local hum = getHumanoid()
    if not hum then return end
    pcall(function()
        if state.wsSet then hum.WalkSpeed = state.walkSpeed end
        if state.jpSet then
            if hum.UseJumpPower then
                hum.JumpPower = state.jumpPower
            else
                hum.JumpHeight = math.max(7.2, state.jumpPower / 7)
            end
        end
    end)
end

-- —— ESP ——
local espHighlights = {}
local function clearESP()
    for _, h in ipairs(espHighlights) do
        pcall(function() h:Destroy() end)
    end
    espHighlights = {}
end

-- —— 远程发现 ——
local discovered = {}     -- 显示路径 -> 实例
local remoteKeys = {}     -- 排序后的显示路径
local lastFired = {}      -- 显示路径 -> {args, n, ts}
local incomingConns = {}

local function getRemotePath(inst)
    local ok, fullName = pcall(function() return inst:GetFullName() end)
    if not ok then return tostring(inst) end
    local p = fullName or "?"
    if p:sub(1, 18) == "ReplicatedStorage." then p = "RS" .. p:sub(18) end
    return p
end

local function resolveDisplayPath(pathStr)
    if not pathStr or pathStr == "" then return nil end
    local real = pathStr:gsub("^RS%.", "ReplicatedStorage.")
    local cur = game
    for seg in real:gmatch("[^.]+") do
        if not cur then return nil end
        cur = cur:FindFirstChild(seg)
    end
    return cur
end

local function scanRemotes(includeWorkspace)
    discovered = {}
    local containers = { ReplicatedStorage }
    if includeWorkspace then table.insert(containers, Workspace) end
    for _, container in ipairs(containers) do
        pcall(function()
            for _, inst in ipairs(container:GetDescendants()) do
                if inst:IsA("RemoteEvent") or inst:IsA("RemoteFunction")
                    or inst:IsA("UnreliableRemoteEvent") then
                    discovered[getRemotePath(inst)] = inst
                end
            end
        end)
    end
    remoteKeys = {}
    for path in pairs(discovered) do
        table.insert(remoteKeys, path)
    end
    table.sort(remoteKeys)
    return remoteKeys
end

-- —— 远程日志 ——
local lastLogLine = ""

local function logRemote(direction, remote, n, ...)
    if state.destroyed or state.logPaused then return end
    local filter = state.logFilter
    if filter ~= "" then
        local ok, found = pcall(string.find, remote.Name:lower(), filter:lower(), 1, true)
        if not ok or not found then return end
    end
    local line = string.format("%s %s(%s)", direction, remote.Name, serializeArgs(n, ...))
    lastLogLine = line
    if ui.remoteLog then
        pcall(function() ui.remoteLog:Print(line) end)
    end
end

local function rememberCall(remote, n, ...)
    if state.destroyed then return end
    local path = getRemotePath(remote)
    local args = {}
    for i = 1, n do
        args[i] = deepCopy((select(i, ...)))
    end
    lastFired[path] = { args = args, n = n, ts = os.clock() }
    if not discovered[path] then
        discovered[path] = remote
        table.insert(remoteKeys, path)
        table.sort(remoteKeys)
    end
end

local function setIncomingLogging(enabled)
    for _, c in ipairs(incomingConns) do
        pcall(function() c:Disconnect() end)
    end
    incomingConns = {}
    if not enabled then return 0 end
    if #remoteKeys == 0 then scanRemotes(false) end
    for _, path in ipairs(remoteKeys) do
        local remote = discovered[path] or resolveDisplayPath(path)
        if remote and remote:IsA("RemoteEvent") then
            pcall(function()
                local c = remote.OnClientEvent:Connect(function(...)
                    logRemote("«", remote, select("#", ...), ...)
                end)
                table.insert(incomingConns, c)
            end)
        end
    end
    return #incomingConns
end

local hookInstalled = false
local function installOutgoingHook()
    if hookInstalled then return true end
    local old
    local handler = function(self, ...)
        local method = getnamecallmethod()
        if method == "FireServer" or method == "InvokeServer" then
            local isRemote = false
            pcall(function()
                isRemote = self:IsA("RemoteEvent") or self:IsA("RemoteFunction")
                    or self:IsA("UnreliableRemoteEvent")
            end)
            if isRemote then
                local n = select("#", ...)
                rememberCall(self, n, ...)
                if state.logOut then
                    logRemote("»", self, n, ...)
                end
            end
        end
        return old(self, ...)
    end
    local ok = pcall(function()
        old = hookmetamethod(game, "__namecall", newcclosure(handler))
    end)
    if not ok then
        ok = pcall(function()
            old = hookmetamethod(game, "__namecall", handler)
        end)
    end
    if not ok then
        logWarn("当前执行器不支持 hookmetamethod, 远程监视/重放功能不可用 (其余功能不受影响)")
    end
    hookInstalled = ok
    return ok
end

local function copyLastLog()
    if lastLogLine == "" then
        notify("剪贴板", "暂无日志", "warning", 3)
        return
    end
    local ok = pcall(function() setclipboard(lastLogLine) end)
    if ok then
        notify("剪贴板", "已复制: " .. truncStr(lastLogLine, 40), "success", 3)
    else
        notify("剪贴板", "当前执行器不支持复制", "warning", 3)
    end
end

-- —— 发射台 ——
local function parseArgText(text)
    if not text or text:gsub("%s", "") == "" then return {}, 0 end
    local fn, err = loadstring("return " .. text, "=fireArgs")
    if not fn then return nil, (err or "语法错误") end
    local ok, packed = pcall(function() return table.pack(fn()) end)
    if not ok then return nil, tostring(packed) end
    local args = {}
    for i = 1, packed.n do
        args[i] = packed[i]
    end
    return args, packed.n
end

local function fireSelected(useReplay)
    local pathStr = Velvet.Flags["FireRemote"]
    local mode = Velvet.Flags["FireMode"] or "FireServer (RemoteEvent)"
    if not pathStr or pathStr == "" or pathStr == "(未发现远程)" then
        notify("发射台", "请先选择远程对象", "warning", 3)
        return
    end
    local remote = resolveDisplayPath(pathStr)
    if not remote or not (remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction")) then
        notify("发射台", "远程对象不存在: " .. pathStr, "error", 4)
        return
    end
    local args, n
    if useReplay then
        local rec = lastFired[pathStr]
        if not rec then
            notify("发射台", "该远程还没有历史调用记录", "warning", 3)
            return
        end
        args, n = rec.args, rec.n
    else
        local err
        args, n, err = parseArgText(Velvet.Flags["FireArgs"])
        if args == nil then
            notify("发射台", "参数错误: " .. truncStr(err, 80), "error", 5)
            return
        end
    end
    task.spawn(function()
        if mode:find("^Invoke") then
            local ok, res = pcall(function()
                return { remote:InvokeServer(table.unpack(args, 1, n)) }
            end)
            if ok then
                local shown = (#res > 0) and serialize(res[1]) or "无返回值"
                notify("发射台 · 返回值", shown, "success", 5)
                if ui.remoteLog then
                    pcall(function() ui.remoteLog:Print("[R] " .. shown) end)
                end
            else
                notify("发射台", "调用失败: " .. truncStr(res, 80), "error", 5)
            end
        else
            local ok, err = pcall(function()
                remote:FireServer(table.unpack(args, 1, n))
            end)
            if ok then
                notify("发射台", string.format("已发射 %s(%s)",
                    remote.Name, serializeArgs(n, table.unpack(args, 1, n))), "success", 4)
            else
                notify("发射台", "发射失败: " .. truncStr(err, 80), "error", 5)
            end
        end
    end)
end

-- —— 水印 ——
local function removeWatermark()
    if ui.watermark then
        pcall(function() ui.watermark:Destroy() end)
    end
    ui.watermark = nil
end

local function createWatermark()
    if not state.watermark then return end
    local ok, wm = pcall(function()
        return Velvet:CreateWatermark({
            Text = "FisherHub | {user} | {fps}fps | {ping}ms | 经验 {flag:ExpLive}",
            Position = UDim2.new(0, 12, 0, 12),
        })
    end)
    if not ok then return end
    local pos, anchor = UDim2.new(0, 12, 0, 12), Vector2.new(0, 0)
    if state.watermarkPos == "右上" then
        pos, anchor = UDim2.new(1, -12, 0, 12), Vector2.new(1, 0)
    elseif state.watermarkPos == "左下" then
        pos, anchor = UDim2.new(0, 12, 1, -40), Vector2.new(0, 1)
    elseif state.watermarkPos == "右下" then
        pos, anchor = UDim2.new(1, -12, 1, -40), Vector2.new(1, 1)
    end
    pcall(function()
        local frame = Velvet._watermark
        if frame then
            frame.AnchorPoint = anchor
            frame.Position = pos
        end
    end)
    ui.watermark = wm
end

--═══════════════ 5. 主界面与主逻辑 ═══════════════
local function main()
    local windowScale = isMobile and 0.92 or 1
    local Window = Velvet:CreateWindow({
        Title      = "FisherHub",
        SubTitle   = "v1.2 · 多镜像加固版",
        ToggleKey  = Enum.KeyCode.RightControl,
        ToggleIcon = "fish",
        ToggleText = "FisherHub",
        Scale      = windowScale,
        Gestures   = true,
    })

    pcall(function()
        Velvet:OnError(function(err)
            logWarn("UI 回调错误: %s", tostring(err))
        end)
    end)

    -- ── 标签页: 自动 ──
    local autoTab = Window:AddTab("自动", "zap")

    local clickSec = autoTab:AddSection("自动点击 · Events.Click")
    clickSec:AddToggle("AutoClick", {
        Text = "自动点击",
        Default = false,
        Tooltip = "持续发送 Click 远程 (无参数)",
        Callback = function(v) state.autoClick = v end,
    })
    clickSec:AddSlider("ClickCPS", {
        Text = "点击频率", Min = 1, Max = 30, Default = 10, Suffix = " 次/秒",
        Tooltip = "过高可能被服务器限速",
        Callback = function(v) state.cps = v end,
    })
    clickSec:AddToggle("ClickJitter", {
        Text = "拟人随机延迟",
        Default = true,
        Tooltip = "固定间隔上加微小抖动, 降低检测风险",
        Callback = function(v) state.clickJitter = v end,
    })

    local catchSec = autoTab:AddSection("自动捕鱼 · Events.CatchFish")
    catchSec:AddToggle("AutoCatch", {
        Text = "自动捕鱼",
        Default = false,
        Tooltip = "扫描区域内鱼实例并自动发送 CatchFish",
        Callback = function(v) state.autoCatch = v end,
    })
    catchSec:AddSlider("CatchDelay", {
        Text = "捕鱼间隔", Min = 0.05, Max = 2, Default = 0.25,
        Increment = 0.05, Suffix = " 秒",
        Callback = function(v) state.catchDelay = v end,
    })
    catchSec:AddInput("CatchPattern", {
        Text = "鱼名筛选 (Lua 匹配)",
        Placeholder = "留空=全部, 例如 fa / fl / ^f",
        Callback = function(v) state.catchPattern = v end,
    })
    local zoneValues = { "全部区域" }
    for _, z in ipairs(getZoneList()) do
        table.insert(zoneValues, z)
    end
    ui.catchZoneDropdown = catchSec:AddDropdown("CatchZone", {
        Text = "目标区域",
        Values = zoneValues,
        Default = "全部区域",
        Callback = function(v) state.catchZone = v end,
    })
    catchSec:AddToggle("CatchDeep", {
        Text = "深度扫描 (含嵌套子实例)",
        Default = false,
        Callback = function(v) state.catchDeep = v end,
    })
    catchSec:AddDropdown("ZoneRotate", {
        Text = "空区自动换区",
        Values = { "关闭", "顺序循环" },
        Default = "关闭",
        Tooltip = "目标区域 6 秒无鱼时, 自动传送到下一区继续",
        Callback = function(v) state.zoneRotate = v end,
    })
    catchSec:AddButton({
        Text = "立即全捕一波 (按当前设置)",
        Callback = function() catchSweep() end,
    })
    catchSec:AddToggle("AutoRejoin", {
        Text = "背包满时自动换新服",
        Default = false,
        Tooltip = "收到\"背包已满\"通知 1.5 秒后换服务器",
        Callback = function(v) state.autoRejoin = v end,
    })

    -- ── 标签页: 数据 ──
    local statTab = Window:AddTab("数据", "activity")

    local liveSec = statTab:AddSection("实时数据 · ReplicaSet")
    ui.expLabel  = liveSec:AddLabel("经验: —")
    ui.zoneLabel = liveSec:AddLabel("区域: —")
    ui.wallLabel = liveSec:AddLabel("墙体伤害: —")

    local sessSec = statTab:AddSection("会话统计")
    ui.runtimeLabel = sessSec:AddLabel("运行时长: 00分00秒")
    ui.clickLabel   = sessSec:AddLabel("自动点击: 0 次")
    ui.catchLabel   = sessSec:AddLabel("捕鱼数量: 0 条")
    ui.expGainLabel = sessSec:AddLabel("经验增量: +0")
    ui.rateLabel    = sessSec:AddLabel("经验效率: 0 /小时")
    ui.expBar = sessSec:AddProgressBar("ExpBar", {
        Text = "本会话经验进度", Max = 1000, Default = 0,
    })

    local streamSec = statTab:AddSection("数据流监听")
    streamSec:AddToggle("StatStream", {
        Text = "输出 ReplicaSet 数据流到控制台",
        Default = false,
        Callback = function(v) state.statStream = v end,
    })
    ui.statLog = streamSec:AddLog({ Height = 140, MaxLines = 100 })

    -- ── 标签页: 远程 ──
    local remoteTab = Window:AddTab("远程", "terminal")

    local spySec = remoteTab:AddSection("远程监视器")
    spySec:AddToggle("LogOut", {
        Text = "记录发送 (FireServer / InvokeServer)",
        Default = true,
        Tooltip = "通过 __namecall 钩子拦截",
        Callback = function(v)
            state.logOut = v
            if v then installOutgoingHook() end
        end,
    })
    spySec:AddToggle("LogInc", {
        Text = "记录接收 (OnClientEvent)",
        Default = false,
        Tooltip = "为所有已发现的 RemoteEvent 挂接监听",
        Callback = function(v)
            state.logInc = v
            local n = setIncomingLogging(v)
            if v then
                notify("远程监视", "已挂接 " .. tostring(n) .. " 个接收监听", "success", 4)
            end
        end,
    })
    spySec:AddInput("LogFilter", {
        Text = "按名称过滤 (子串)",
        Placeholder = "例如 CatchFish, 留空=全部",
        Callback = function(v) state.logFilter = v end,
    })
    spySec:AddToggle("LogPaused", {
        Text = "暂停记录",
        Default = false,
        Callback = function(v) state.logPaused = v end,
    })
    spySec:AddButton({
        Text = "清空日志",
        Callback = function()
            if ui.remoteLog then pcall(function() ui.remoteLog:Clear() end) end
        end,
    })
    spySec:AddButton({
        Text = "复制最近一条日志",
        Callback = function() copyLastLog() end,
    })
    ui.remoteLog = spySec:AddLog({ Height = 170, MaxLines = 150 })

    local fireSec = remoteTab:AddSection("远程发射台")
    scanRemotes(false)
    local fireValues = (#remoteKeys > 0) and remoteKeys or { "(未发现远程)" }
    ui.fireDropdown = fireSec:AddDropdown("FireRemote", {
        Text = "选择远程对象",
        Values = fireValues,
        Default = fireValues[1],
    })
    fireSec:AddDropdown("FireMode", {
        Text = "调用方式",
        Values = { "FireServer (RemoteEvent)", "InvokeServer (RemoteFunction)" },
        Default = "FireServer (RemoteEvent)",
    })
    fireSec:AddInput("FireArgs", {
        Text = "参数 (Lua 表达式, 逗号分隔)",
        Placeholder = '例: workspace.Zones.world1["3"].fa2 或 1, "你好", true',
    })
    fireSec:AddButton({
        Text = "立即发射",
        Callback = function() fireSelected(false) end,
    })
    fireSec:AddButton({
        Text = "重放上次记录的参数",
        Callback = function() fireSelected(true) end,
    })
    fireSec:AddButton({
        Text = "重新扫描远程 (含工作区)",
        Callback = function()
            scanRemotes(true)
            pcall(function() ui.fireDropdown:Refresh(remoteKeys) end)
            notify("发射台", "共发现 " .. tostring(#remoteKeys) .. " 个远程", "success", 4)
        end,
    })

    -- ── 标签页: 玩家 ──
    local playerTab = Window:AddTab("玩家", "user")

    local moveSec = playerTab:AddSection("移动")
    local defaultWS, defaultJP = 16, 50
    do
        local hum = getHumanoid()
        if hum then
            defaultWS = hum.WalkSpeed or 16
            if hum.UseJumpPower then defaultJP = hum.JumpPower or 50 end
        end
    end
    state.walkSpeed, state.jumpPower = defaultWS, defaultJP
    moveSec:AddSlider("WalkSpeed", {
        Text = "移动速度", Min = 1, Max = 300, Default = defaultWS,
        Callback = function(v)
            state.walkSpeed = v
            state.wsSet = true
            applyMovement()
        end,
    })
    moveSec:AddSlider("JumpPower", {
        Text = "跳跃力度", Min = 10, Max = 500, Default = defaultJP,
        Callback = function(v)
            state.jumpPower = v
            state.jpSet = true
            applyMovement()
        end,
    })
    moveSec:AddToggle("InfJump", {
        Text = "无限跳跃",
        Default = false,
        Callback = function(v) state.infJump = v end,
    })
    moveSec:AddToggle("Noclip", {
        Text = "穿墙 (Noclip)",
        Default = false,
        Callback = function(v) state.noclip = v end,
    })

    local utilSec = playerTab:AddSection("实用功能")
    utilSec:AddToggle("AntiAfk", {
        Text = "防挂机踢出",
        Default = true,
        Callback = function(v) state.antiAfk = v end,
    })
    utilSec:AddButton({
        Text = "重进本服务器",
        Callback = function()
            notify("传送", "正在重进本服…", "info", 3)
            rejoinSameServer()
        end,
    })
    utilSec:AddButton({
        Text = "换一个新服务器",
        Callback = function()
            notify("传送", "正在换新服…", "info", 3)
            rejoinNewServer()
        end,
    })

    local tpSec = playerTab:AddSection("区域传送")
    local tpValues = getZoneList()
    ui.tpZoneDropdown = tpSec:AddDropdown("TpZone", {
        Text = "目标区域",
        Values = (#tpValues > 0) and tpValues or { "(未发现区域)" },
        Default = tpValues[1] or "(未发现区域)",
    })
    tpSec:AddButton({
        Text = "传送到所选区域",
        Callback = function()
            local target = Velvet.Flags["TpZone"]
            local ok = teleportZone(target)
            notify("传送", ok and ("已传送: " .. target) or "传送失败 (区域无可用部件)",
                ok and "success" or "error", 4)
        end,
    })
    tpSec:AddButton({
        Text = "刷新区域列表",
        Callback = function()
            local zones = getZoneList()
            local catchValues = { "全部区域" }
            for _, z in ipairs(zones) do
                table.insert(catchValues, z)
            end
            pcall(function()
                ui.tpZoneDropdown:Refresh(zones)
                ui.catchZoneDropdown:Refresh(catchValues)
            end)
            notify("区域", "已刷新 " .. tostring(#zones) .. " 个区域", "success", 3)
        end,
    })

    -- ── 标签页: 视觉 ──
    local visualTab = Window:AddTab("视觉", "eye")

    local espSec = visualTab:AddSection("鱼类高亮 ESP")
    espSec:AddToggle("FishESP", {
        Text = "开启鱼类高亮",
        Default = false,
        Tooltip = "每 2 秒刷新, 对区域下的鱼实例加 Highlight",
        Callback = function(v)
            state.fishESP = v
            if not v then clearESP() end
        end,
    })
    espSec:AddColorPicker("ESPColor", {
        Text = "高亮颜色",
        Default = Color3.fromRGB(124, 92, 252),
        Callback = function(c) state.espColor = c end,
    })

    local wmSec = visualTab:AddSection("性能水印")
    wmSec:AddToggle("Watermark", {
        Text = "显示性能水印",
        Default = true,
        Callback = function(v)
            state.watermark = v
            if v then
                createWatermark()
            else
                removeWatermark()
            end
        end,
    })
    wmSec:AddDropdown("WmPos", {
        Text = "水印位置",
        Values = { "左上", "右上", "左下", "右下" },
        Default = "左上",
        Callback = function(v)
            state.watermarkPos = v
            if state.watermark then createWatermark() end
        end,
    })

    -- ── 标签页: 设置 ──
    local settingsTab = Window:AddTab("设置", "settings")

    local uiSec = settingsTab:AddSection("界面")
    uiSec:AddDropdown("Theme", {
        Text = "主题",
        Values = { "Midnight", "Catppuccin", "TokyoNight", "Dracula", "Nord", "Rose", "Cyberpunk", "Monochrome" },
        Default = "Midnight",
        Callback = function(v)
            pcall(function() Velvet:SetTheme(Velvet.Themes[v]) end)
        end,
    })
    uiSec:AddSlider("UIScale", {
        Text = "界面缩放", Min = 0.6, Max = 1.6, Default = windowScale,
        Increment = 0.05,
        Callback = function(v)
            pcall(function() Window:SetScale(v) end)
        end,
    })

    -- 运行自检 (v1.2 新增: 快速定位问题)
    local testSec = settingsTab:AddSection("运行自检 · 排查问题用")
    testSec:AddLabel("界面库: 已加载 (" .. (mirrorIdx and MIRRORS[mirrorIdx].name or "?") .. ")")
    testSec:AddLabel("图标包: " .. (iconsOk and "正常" or "未加载(不影响功能)"))
    testSec:AddButton({
        Text = "测试: 弹出通知",
        Callback = function()
            notify("自检", "通知系统正常, 若你看不到此通知请反馈", "success", 5)
            rawNotify("FisherHub 自检", "原生通知通道正常", 5)
        end,
    })
    testSec:AddButton({
        Text = "测试: 寻址 Click 远程",
        Callback = function()
            local r = Remote.Click()
            if r then
                notify("自检", "已找到 Click 远程: " .. getRemotePath(r), "success", 5)
            else
                notify("自检", "未找到 ReplicatedStorage.Events.Click, 游戏可能已更新", "error", 6)
            end
        end,
    })
    testSec:AddButton({
        Text = "测试: 发送一次 Click",
        Callback = function()
            local r = Remote.Click()
            if not r then
                notify("自检", "未找到 Click 远程", "error", 5)
                return
            end
            local ok = pcall(function() r:FireServer() end)
            notify("自检", ok and "Click 已发送成功" or "Click 发送失败",
                ok and "success" or "error", 5)
        end,
    })

    local infoSec = settingsTab:AddSection("环境信息")
    infoSec:AddLabel("执行器: " .. executorName)
    infoSec:AddLabel("设备: " .. (isMobile and "手机 / 平板" or "电脑"))
    infoSec:AddLabel("玩家: " .. LocalPlayer.Name)
    infoSec:AddLabel("PlaceId: " .. tostring(game.PlaceId))

    local aboutSec = settingsTab:AddSection("关于")
    aboutSec:AddParagraph({
        Title = "抓包分析结果",
        Content = "Click(发送·无参) / CatchFish(发送·鱼实例) / HitWall(接收·布尔) / Notify(接收·文本) / ReplicaSet(接收·经验·区域·墙体数据)。鱼位于 workspace.Zones.<世界>.<区域> 下, 例如 world1 的 3 区里有 fa2。",
    })
    aboutSec:AddButton({
        Text = "完全卸载脚本",
        Callback = function()
            state.destroyed = true
            clearESP()
            for _, c in ipairs(conns) do
                pcall(function() c:Disconnect() end)
            end
            for _, c in ipairs(incomingConns) do
                pcall(function() c:Disconnect() end)
            end
            removeWatermark()
            pcall(function() Velvet:Destroy() end)
        end,
    })

    -- ── 快捷栏 (悬浮迷你开关) ──
    pcall(function()
        local content = fetchFile("addons/QuickBar.lua")
        if not content then return end
        local QuickBar = loadstring(content:gsub("^\239\187\191", ""), "=VelvetQuickBar")()
        if type(QuickBar) ~= "table" then return end
        QuickBar:Bind(Velvet, Window, { MaxPins = 4 })
        QuickBar:Pin("AutoClick")
        QuickBar:Pin("AutoCatch")
        QuickBar:Pin("FishESP")
    end)

    --═══════════════ 6. 后台循环与监听 ═══════════════
    local function updateStats()
        local elapsed = os.clock() - session.start
        local rate = 0
        if elapsed > 5 and session.expGain > 0 then
            rate = session.expGain / (elapsed / 3600)
        end
        if ui.runtimeLabel then ui.runtimeLabel:Set(fmtTime(elapsed)) end
        if ui.clickLabel then ui.clickLabel:Set(fmtNum(session.clicks) .. " 次") end
        if ui.catchLabel then ui.catchLabel:Set(fmtNum(session.catches) .. " 条") end
        if ui.expGainLabel then ui.expGainLabel:Set("+" .. fmtNum(session.expGain)) end
        if ui.rateLabel then ui.rateLabel:Set(fmtNum(rate) .. " /小时") end
        if ui.expLabel then ui.expLabel:Set(tostring(live.exp)) end
        if ui.zoneLabel then ui.zoneLabel:Set(tostring(live.zone)) end
        if ui.wallLabel then ui.wallLabel:Set(tostring(live.wallDamage)) end
        if ui.expBar then
            pcall(function()
                local target = math.max(1000, math.ceil((session.expGain + 1) / 1000) * 1000)
                ui.expBar:SetMax(target)
                ui.expBar:Set(session.expGain)
            end)
        end
    end

    -- 自动点击循环
    task.spawn(function()
        while not state.destroyed do
            if state.autoClick then
                local remote = Remote.Click()
                if remote then
                    local ok = pcall(function() remote:FireServer() end)
                    if ok then session.clicks = session.clicks + 1 end
                end
                local jitter = state.clickJitter and (math.random() * 0.06) or 0
                task.wait(math.max(0.03, (1 / state.cps) + jitter - 0.03))
            else
                task.wait(0.2)
            end
        end
    end)

    -- 自动捕鱼循环
    task.spawn(function()
        while not state.destroyed do
            if state.autoCatch then
                local remote = Remote.CatchFish()
                local fish = collectFish()
                if #fish > 0 and remote then
                    session.lastFishAt = os.clock()
                    for _, f in ipairs(fish) do
                        if state.destroyed or not state.autoCatch then break end
                        if f.Parent then
                            pcall(function() remote:FireServer(f) end)
                            session.catches = session.catches + 1
                            task.wait(state.catchDelay)
                        end
                    end
                    task.wait(0.15)
                else
                    if remote and state.zoneRotate ~= "关闭" and os.clock() - session.lastFishAt > 6 then
                        local cur = (state.catchZone ~= "全部区域") and state.catchZone or getZoneList()[1]
                        local nxt = nextZone(cur)
                        if nxt then
                            state.catchZone = nxt
                            if ui.catchZoneDropdown then
                                pcall(function() ui.catchZoneDropdown:Set(nxt) end)
                            end
                            teleportZone(nxt)
                            session.lastFishAt = os.clock()
                        end
                    end
                    task.wait(0.5)
                end
            else
                task.wait(0.25)
            end
        end
    end)

    -- 统计刷新循环
    task.spawn(function()
        while not state.destroyed do
            pcall(updateStats)
            task.wait(1)
        end
    end)

    -- ESP 刷新循环
    task.spawn(function()
        while not state.destroyed do
            if state.fishESP then
                clearESP()
                local root = Workspace:FindFirstChild("Zones")
                if root then
                    for _, world in ipairs(root:GetChildren()) do
                        for _, zone in ipairs(world:GetChildren()) do
                            for _, inst in ipairs(zone:GetChildren()) do
                                if safeMatch(inst.Name, state.catchPattern) then
                                    pcall(function()
                                        local hl = Instance.new("Highlight")
                                        hl.Name = "FisherHubESP"
                                        hl.FillColor = state.espColor
                                        hl.FillTransparency = 0.55
                                        hl.OutlineColor = state.espColor
                                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                                        hl.Parent = inst
                                        table.insert(espHighlights, hl)
                                    end)
                                end
                            end
                        end
                    end
                end
            end
            task.wait(2)
        end
    end)

    -- 穿墙
    track(RunService.Stepped:Connect(function()
        if state.noclip and not state.destroyed then
            local char = LocalPlayer.Character
            if char then
                for _, part in ipairs(char:GetDescendants()) do
                    if part:IsA("BasePart") and part.CanCollide then
                        part.CanCollide = false
                    end
                end
            end
        end
    end))

    -- 无限跳跃
    track(UserInputService.JumpRequest:Connect(function()
        if state.infJump and not state.destroyed then
            local hum = getHumanoid()
            if hum then
                pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
            end
        end
    end))

    -- 防挂机
    track(LocalPlayer.Idled:Connect(function()
        if state.antiAfk and not state.destroyed then
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end
    end))

    -- 重生后重新应用移动属性
    track(LocalPlayer.CharacterAdded:Connect(function()
        task.wait(0.6)
        applyMovement()
    end))

    -- ReplicaSet 实时数据监听
    task.spawn(function()
        local remote
        while not state.destroyed and not remote do
            remote = Remote.ReplicaSet()
            if not remote then task.wait(1) end
        end
        if not remote then return end
        track(remote.OnClientEvent:Connect(function(id, path, value)
            if type(path) ~= "table" then return end
            local key = table.concat(path, ".")
            if key == "stats.exp" then
                local v = tonumber(value)
                if v then
                    live.exp = fmtNum(v)
                    if session.expBase == nil or v < (session.expLast or v) then
                        session.expBase = v
                    end
                    session.expLast = v
                    session.expGain = math.max(0, v - (session.expBase or v))
                    pcall(function() Velvet.Flags["ExpLive"] = fmtNum(v) end)
                end
            elseif key == "zone" then
                live.zone = tostring(value)
            elseif key == "wallDamage" then
                live.wallDamage = (type(value) == "number") and fmtNum(value) or tostring(value)
            end
            if state.statStream and ui.statLog then
                pcall(function()
                    ui.statLog:Print(key .. " = " .. serialize(value))
                end)
            end
        end))
    end)

    -- 游戏通知监听 (含背包满)
    task.spawn(function()
        local remote
        while not state.destroyed and not remote do
            remote = Remote.Notify()
            if not remote then task.wait(1) end
        end
        if not remote then return end
        track(remote.OnClientEvent:Connect(function(msg)
            if state.destroyed then return end
            local text = tostring(msg)
            notify("游戏通知", truncStr(text, 90), "info", 5)
            if state.statStream and ui.statLog then
                pcall(function() ui.statLog:Warn("Notify: " .. text) end)
            end
            local lower = text:lower()
            if lower:find("backpack") and lower:find("full") then
                notify("背包已满", "背包满了, 请回大厅出售后再回来", "warning", 6)
                if state.autoRejoin then
                    task.delay(1.5, function()
                        if not state.destroyed then rejoinNewServer() end
                    end)
                end
            end
        end))
    end)

    --═══════════════ 7. 启动 ═══════════════
    installOutgoingHook()
    pcall(function() Velvet.Flags["ExpLive"] = "—" end)
    createWatermark()

    notify("FisherHub 已加载",
        string.format("执行器: %s | 设备: %s", executorName, isMobile and "手机" or "电脑"),
        "success", 5)

    if not Remote.Click() or not Remote.CatchFish() then
        notify("注意", "部分游戏远程未找到, 自动功能可能不可用 (游戏可能已更新)", "warning", 6)
    end

    log("全部就绪 · 自动点击 / 捕鱼 / 远程监视 / 发射台 已加载")
end

--═══════════════ 8. 错误捕获总控 ═══════════════
local ok, err = xpcall(main, function(e)
    local tb = ""
    pcall(function() tb = "\n" .. tostring(debug.traceback("", 2)) end)
    return tostring(e) .. tb
end)

if not ok then
    logWarn("运行出错, 详细信息:\n%s", tostring(err))
    rawNotify("FisherHub 运行出错",
        "错误: " .. truncStr(tostring(err):gsub("\n.*$", ""), 120) ..
        " | 请打开控制台查看红字详情并截图反馈", 15)
end
