-- Xiscripts v10 — aim + esp + freecam + toggle run
-- Place 125299131646017 · Xeno
-- Keys: Insert menu · Q aim on/off · RMB drag in freecam
-- v10: aim por CFrame:Lerp (sem Euler), yield so pausa a escrita e vem off,
--      team check off, fallback de parte do alvo, debug ao vivo, erros separados.

local STAGE = "boot"
local function mark(s)
    STAGE = s
    print("[xiscripts] stage: " .. s)
end

mark("services")

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")
local TweenService     = game:GetService("TweenService")

local LP = Players.LocalPlayer
if not LP then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LP = Players.LocalPlayer
end

local PlayerGui = LP:WaitForChild("PlayerGui", 15) or LP:FindFirstChildOfClass("PlayerGui")
if not PlayerGui then
    mark("no PlayerGui, abort")
    return
end

local Camera = Workspace.CurrentCamera
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    Camera = Workspace.CurrentCamera
end)

for _, name in ipairs({ "anim", "cursorfx", "xiscripts" }) do
    local old = PlayerGui:FindFirstChild(name)
    if old then pcall(function() old:Destroy() end) end
end

-- ═══ theme ══════════════════════════════════════════════════════════════════
local T = {
    window   = Color3.fromRGB(10, 10, 12),
    header   = Color3.fromRGB(15, 15, 18),
    sidebar  = Color3.fromRGB(12, 12, 15),
    content  = Color3.fromRGB(10, 10, 12),
    group    = Color3.fromRGB(19, 19, 23),
    groupTop = Color3.fromRGB(24, 24, 29),
    row      = Color3.fromRGB(26, 26, 31),
    track    = Color3.fromRGB(40, 40, 47),
    red      = Color3.fromRGB(224, 32, 48),
    text     = Color3.fromRGB(232, 232, 236),
    textDim  = Color3.fromRGB(122, 122, 132),
    textMute = Color3.fromRGB(86, 86, 95),
    border   = Color3.fromRGB(34, 34, 40),
    mate     = Color3.fromRGB(96, 176, 255),
}

local FONT   = Enum.Font.Gotham
local FONT_B = Enum.Font.GothamBold

-- ═══ config ═════════════════════════════════════════════════════════════════
local cfg = {
    aimEnabled = true,
    aimKey     = Enum.KeyCode.Q,
    menuKey    = Enum.KeyCode.Insert,
    aimMode    = 1,
    priority   = 1,
    fov        = 160,
    showFov    = true,
    smooth     = 12,
    prediction = 0.12,
    reacquire  = 0.10,
    deadzone   = 1.5,
    yieldTime  = 0.35,
    mouseYield = false,
    visCheck   = false,
    keepCustom = true,
    teamCheck  = false,
    maxPitch   = math.rad(85),

    espEnabled = true,
    boxes      = true,
    tracers    = true,
    skeleton   = false,
    names      = true,
    health     = true,
    boxPad     = 4,
    outlinePx  = 1,
    tracerPx   = 1,
    bonePx     = 1,
    maxEsp     = 14,
    espRange   = 600,
    boneRange  = 320,

    freecam      = false,
    freecamSpeed = 60,
    runEnabled   = false,
    runSpeed     = 26,
}

local AIM_MODES  = { "smooth", "snap", "curve" }
local PRIORITIES = { "crosshair", "distance", "health" }

local stats = { targets = 0, md = 0, state = "idle" }

local ui = {
    capturing = false,
    menuOpen  = true,
    collapsed = false,
    dragWin   = false,
    dragStart = nil,
    dragPos   = nil,
    frameErr  = 0,
    espErr    = 0,
    dbgAt     = 0,
}

local aim = {
    player     = nil,
    pos        = Vector3.zero,
    vel        = Vector3.zero,
    releaseAt  = 0,
    yieldUntil = 0,
}
local freecam = { active = false, cf = CFrame.new() }
local run = { base = nil }

-- ═══ helpers ═════════════════════════════════════════════════════════════════
local function alive(plr)
    local ok, char = pcall(function() return plr.Character end)
    if not ok or not char then return false end
    local hum
    ok = pcall(function() hum = char:FindFirstChildOfClass("Humanoid") end)
    if not ok or not hum then return false end
    local vOk, hp = pcall(function() return hum.Health end)
    return vOk and hp and hp > 0
end

local function healthOf(plr)
    local ok, char = pcall(function() return plr.Character end)
    if not ok or not char then return 1 end
    local hum
    ok = pcall(function() hum = char:FindFirstChildOfClass("Humanoid") end)
    if not ok or not hum then return 1 end
    local hOk, hp = pcall(function()
        return hum.Health / math.max(hum.MaxHealth, 1)
    end)
    return hOk and math.clamp(hp, 0, 1) or 1
end

local function project(pos)
    if not Camera then return nil end
    local ok, sp = pcall(function() return Camera:WorldToViewportPoint(pos) end)
    if not ok or not sp or sp.Z <= 0 then return nil end
    return Vector2.new(sp.X, sp.Y)
end

local function viewportCenter()
    local vs = Camera and Camera.ViewportSize or Vector2.new(1280, 720)
    return Vector2.new(vs.X * 0.5, vs.Y * 0.5)
end

local function camPos()
    if not Camera then return Vector3.zero end
    return Camera.CFrame.Position
end

local function bonePos(char, name)
    local p = char:FindFirstChild(name)
    if p and p:IsA("BasePart") then return p.Position end
    return nil
end

local function humanoidOf(plr)
    local char = plr and plr.Character
    if not char then return nil end
    return char:FindFirstChildOfClass("Humanoid")
end

local function fovValue()
    local v = tonumber(cfg.fov) or 160
    return math.clamp(v, 20, 900)
end

local function smoothValue()
    local v = tonumber(cfg.smooth) or 12
    return math.clamp(v, 1, 30)
end

-- ═══ UI shell ═══════════════════════════════════════════════════════════════
mark("ui build")

local gui = Instance.new("ScreenGui")
gui.Name           = "xiscripts"
gui.ResetOnSpawn   = false
gui.IgnoreGuiInset = true
gui.DisplayOrder   = 10
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent         = PlayerGui

local WIN_W, WIN_H, HEAD_H, SIDE_W = 600, 386, 38, 148

local win = Instance.new("Frame")
win.Size             = UDim2.fromOffset(WIN_W, WIN_H)
win.Position         = UDim2.new(0.5, -WIN_W / 2, 0.5, -WIN_H / 2)
win.BackgroundColor3 = T.window
win.BorderSizePixel  = 0
win.Active           = true
win.ClipsDescendants = false
win.Parent           = gui

local winCorner = Instance.new("UICorner")
winCorner.CornerRadius = UDim.new(0, 10)
winCorner.Parent = win

local winStroke = Instance.new("UIStroke")
winStroke.Color = T.border
winStroke.Thickness = 1
winStroke.Parent = win

local sh = Instance.new("Frame")
sh.Size             = UDim2.new(1, 16, 1, 16)
sh.Position         = UDim2.new(0, -8, 0, -6)
sh.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
sh.BackgroundTransparency = 0.5
sh.BorderSizePixel  = 0
sh.ZIndex           = -1
sh.Parent           = win
local shCorner = Instance.new("UICorner")
shCorner.CornerRadius = UDim.new(0, 16)
shCorner.Parent = sh

local head = Instance.new("Frame")
head.Size             = UDim2.new(1, 0, 0, HEAD_H)
head.BackgroundColor3 = T.header
head.BorderSizePixel  = 0
head.Active           = true
head.Parent           = win
local headCorner = Instance.new("UICorner")
headCorner.CornerRadius = UDim.new(0, 10)
headCorner.Parent = head

local headLine = Instance.new("Frame")
headLine.Size             = UDim2.new(1, 0, 0, 1)
headLine.Position         = UDim2.new(0, 0, 1, -1)
headLine.BackgroundColor3 = T.red
headLine.BackgroundTransparency = 0.35
headLine.BorderSizePixel  = 0
headLine.Parent           = head

local logo = Instance.new("Frame")
logo.Size             = UDim2.fromOffset(14, 14)
logo.Position         = UDim2.new(0, 16, 0.5, -7)
logo.BackgroundColor3 = T.red
logo.BorderSizePixel  = 0
logo.Rotation         = 45
logo.Parent           = head
local logoCorner = Instance.new("UICorner")
logoCorner.CornerRadius = UDim.new(0, 3)
logoCorner.Parent = logo

local brand = Instance.new("TextLabel")
brand.Size                   = UDim2.new(0, 200, 1, 0)
brand.Position               = UDim2.new(0, 38, 0, 0)
brand.BackgroundTransparency = 1
brand.Text                   = "Xiscripts"
brand.TextColor3             = T.text
brand.TextXAlignment         = Enum.TextXAlignment.Left
brand.Font                   = FONT_B
brand.TextSize               = 15
brand.Parent                 = head

local brandTag = Instance.new("TextLabel")
brandTag.Size                   = UDim2.new(0, 120, 1, 0)
brandTag.Position               = UDim2.new(0, 128, 0, 0)
brandTag.BackgroundTransparency = 1
brandTag.Text                   = "· sintonia"
brandTag.TextColor3             = T.textMute
brandTag.TextXAlignment         = Enum.TextXAlignment.Left
brandTag.Font                   = FONT
brandTag.TextSize               = 11
brandTag.Parent                 = head

local statusTag = Instance.new("TextLabel")
statusTag.Size                   = UDim2.new(0, 90, 1, 0)
statusTag.Position               = UDim2.new(1, -170, 0, 0)
statusTag.BackgroundTransparency = 1
statusTag.Text                   = ""
statusTag.TextColor3             = T.red
statusTag.TextXAlignment         = Enum.TextXAlignment.Right
statusTag.Font                   = FONT_B
statusTag.TextSize               = 10
statusTag.Parent                 = head

local function headBtn(text, xOff, cb)
    local b = Instance.new("TextButton")
    b.Size             = UDim2.fromOffset(22, 22)
    b.Position         = UDim2.new(1, xOff, 0.5, -11)
    b.BackgroundColor3 = Color3.fromRGB(26, 26, 31)
    b.Text             = text
    b.TextColor3       = T.textDim
    b.Font             = FONT_B
    b.TextSize         = 14
    b.AutoButtonColor  = false
    b.Parent           = head
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 5)
    c.Parent = b
    b.MouseEnter:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.1), {
            BackgroundColor3 = Color3.fromRGB(38, 38, 45), TextColor3 = T.text,
        }):Play()
    end)
    b.MouseLeave:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.1), {
            BackgroundColor3 = Color3.fromRGB(26, 26, 31), TextColor3 = T.textDim,
        }):Play()
    end)
    b.MouseButton1Click:Connect(cb)
    return b
end

local side = Instance.new("Frame")
side.Size             = UDim2.new(0, SIDE_W, 1, -HEAD_H)
side.Position         = UDim2.new(0, 0, 0, HEAD_H)
side.BackgroundColor3 = T.sidebar
side.BorderSizePixel  = 0
side.Parent           = win

local sideLine = Instance.new("Frame")
sideLine.Size             = UDim2.new(0, 1, 1, 0)
sideLine.Position         = UDim2.new(1, -1, 0, 0)
sideLine.BackgroundColor3 = T.border
sideLine.BorderSizePixel  = 0
sideLine.Parent           = side

local sideLabel = Instance.new("TextLabel")
sideLabel.Size                   = UDim2.new(1, -24, 0, 16)
sideLabel.Position               = UDim2.new(0, 14, 0, 12)
sideLabel.BackgroundTransparency = 1
sideLabel.Text                   = "MENU"
sideLabel.TextColor3             = T.textMute
sideLabel.TextXAlignment         = Enum.TextXAlignment.Left
sideLabel.Font                   = FONT_B
sideLabel.TextSize               = 9
sideLabel.Parent                 = side

local content = Instance.new("Frame")
content.Size             = UDim2.new(1, -SIDE_W, 1, -HEAD_H)
content.Position         = UDim2.new(0, SIDE_W, 0, HEAD_H)
content.BackgroundColor3 = T.content
content.BorderSizePixel  = 0
content.ClipsDescendants = true
content.Parent           = win

-- minimizar de verdade: colapsa para o header
local minBtn = headBtn("-", -60, function()
    ui.collapsed = not ui.collapsed
    side.Visible = not ui.collapsed
    content.Visible = not ui.collapsed
    minBtn.Text = ui.collapsed and "+" or "-"
    TweenService:Create(win, TweenInfo.new(0.15), {
        Size = ui.collapsed
            and UDim2.fromOffset(WIN_W, HEAD_H)
            or  UDim2.fromOffset(WIN_W, WIN_H),
    }):Play()
end)

local hideBtn = headBtn("x", -34, function()
    ui.menuOpen = false
    gui.Enabled = false
end)

-- tabs
local tabFrames, tabButtons = {}, {}

local function selectTab(name)
    for key, frame in pairs(tabFrames) do
        frame.Visible = (key == name)
    end
    for key, parts in pairs(tabButtons) do
        local active = (key == name)
        parts.bar.Visible = active
        parts.dot.BackgroundColor3 = active and T.red or T.textMute
        parts.lbl.TextColor3 = active and T.text or T.textDim
        TweenService:Create(parts.btn, TweenInfo.new(0.12), {
            BackgroundColor3 = active and Color3.fromRGB(26, 26, 32) or T.sidebar,
            BackgroundTransparency = active and 0 or 1,
        }):Play()
    end
end

local function makeTab(index, title, frameName)
    local btn = Instance.new("TextButton")
    btn.Size             = UDim2.new(1, -16, 0, 30)
    btn.Position         = UDim2.new(0, 8, 0, 36 + (index - 1) * 33)
    btn.BackgroundColor3 = T.sidebar
    btn.BackgroundTransparency = 1
    btn.Text             = ""
    btn.AutoButtonColor  = false
    btn.BorderSizePixel  = 0
    btn.Parent           = side
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 5)
    c.Parent = btn

    local bar = Instance.new("Frame")
    bar.Size             = UDim2.new(0, 2, 0, 14)
    bar.Position         = UDim2.new(0, 0, 0.5, -7)
    bar.BackgroundColor3 = T.red
    bar.BorderSizePixel  = 0
    bar.Visible          = false
    bar.Parent           = btn

    local dot = Instance.new("Frame")
    dot.Size             = UDim2.fromOffset(5, 5)
    dot.Position         = UDim2.new(0, 14, 0.5, -2.5)
    dot.BackgroundColor3 = T.textMute
    dot.BorderSizePixel  = 0
    dot.Parent           = btn
    local dc = Instance.new("UICorner")
    dc.CornerRadius = UDim.new(1, 0)
    dc.Parent = dot

    local lbl = Instance.new("TextLabel")
    lbl.Size                   = UDim2.new(1, -30, 1, 0)
    lbl.Position               = UDim2.new(0, 28, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text                   = title
    lbl.TextColor3             = T.textDim
    lbl.TextXAlignment         = Enum.TextXAlignment.Left
    lbl.Font                   = FONT
    lbl.TextSize               = 12
    lbl.Parent                 = btn

    btn.MouseButton1Click:Connect(function() selectTab(frameName) end)

    local frame = Instance.new("Frame")
    frame.Name = frameName
    frame.Size = UDim2.fromScale(1, 1)
    frame.BackgroundTransparency = 1
    frame.Visible = false
    frame.Parent = content

    tabFrames[frameName] = frame
    tabButtons[frameName] = { btn = btn, bar = bar, dot = dot, lbl = lbl }
end

-- ═══ group / rows ═══════════════════════════════════════════════════════════
local ROW_H, ROW_GAP, SLIDER_H, HEAD_PAD = 24, 3, 30, 28

local function makeGroup(parent, px, py, pw, title, titleToggle)
    local box = Instance.new("Frame")
    box.Position         = UDim2.fromOffset(px, py)
    box.Size             = UDim2.fromOffset(pw, 70)
    box.BackgroundColor3 = T.group
    box.BorderSizePixel  = 0
    box.Parent           = parent
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 6)
    c.Parent = box
    local s = Instance.new("UIStroke")
    s.Color = T.border
    s.Thickness = 1
    s.Parent = box

    local top = Instance.new("Frame")
    top.Size             = UDim2.new(1, 0, 0, 24)
    top.BackgroundColor3 = T.groupTop
    top.BorderSizePixel  = 0
    top.Parent           = box
    local tc = Instance.new("UICorner")
    tc.CornerRadius = UDim.new(0, 6)
    tc.Parent = top

    local hDot = Instance.new("Frame")
    hDot.Size             = UDim2.fromOffset(5, 5)
    hDot.Position         = UDim2.new(0, 10, 0.5, -2.5)
    hDot.BackgroundColor3 = T.red
    hDot.BorderSizePixel  = 0
    hDot.Parent           = top
    local hdc = Instance.new("UICorner")
    hdc.CornerRadius = UDim.new(1, 0)
    hdc.Parent = hDot

    local hTitle = Instance.new("TextLabel")
    hTitle.Size                   = UDim2.new(1, -80, 1, 0)
    hTitle.Position               = UDim2.new(0, 22, 0, 0)
    hTitle.BackgroundTransparency = 1
    hTitle.Text                   = string.upper(title)
    hTitle.TextColor3             = T.text
    hTitle.TextXAlignment         = Enum.TextXAlignment.Left
    hTitle.Font                   = FONT_B
    hTitle.TextSize               = 10
    hTitle.Parent                 = top

    local setter = nil

    if titleToggle then
        local on = titleToggle.initial

        local trackBtn = Instance.new("TextButton")
        trackBtn.Size             = UDim2.fromOffset(28, 14)
        trackBtn.Position         = UDim2.new(1, -38, 0.5, -7)
        trackBtn.BackgroundColor3 = on and T.red or T.track
        trackBtn.Text             = ""
        trackBtn.AutoButtonColor  = false
        trackBtn.BorderSizePixel  = 0
        trackBtn.Parent           = top
        local tb = Instance.new("UICorner")
        tb.CornerRadius = UDim.new(1, 0)
        tb.Parent = trackBtn

        local knob = Instance.new("Frame")
        knob.Size             = UDim2.fromOffset(10, 10)
        knob.Position         = on and UDim2.new(1, -12, 0.5, -5) or UDim2.new(0, 2, 0.5, -5)
        knob.BackgroundColor3 = Color3.fromRGB(245, 245, 250)
        knob.BorderSizePixel  = 0
        knob.Parent           = trackBtn
        local kc = Instance.new("UICorner")
        kc.CornerRadius = UDim.new(1, 0)
        kc.Parent = knob

        local function render(v)
            TweenService:Create(trackBtn, TweenInfo.new(0.12), {
                BackgroundColor3 = v and T.red or T.track,
            }):Play()
            TweenService:Create(knob, TweenInfo.new(0.12), {
                Position = v and UDim2.new(1, -12, 0.5, -5) or UDim2.new(0, 2, 0.5, -5),
            }):Play()
        end

        trackBtn.MouseButton1Click:Connect(function()
            on = not on
            render(on)
            if titleToggle.onChange then titleToggle.onChange(on) end
        end)

        setter = function(v)
            if on == v then return end
            on = v
            render(v)
        end
    end

    local body = Instance.new("Frame")
    body.Position = UDim2.new(0, 7, 0, HEAD_PAD)
    body.Size     = UDim2.new(1, -14, 0, 0)
    body.BackgroundTransparency = 1
    body.Parent   = box

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, ROW_GAP)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = body

    local n, totalH = 0, 0

    local function add(h)
        n = n + 1
        totalH = totalH + (h or ROW_H)
    end

    local function finish()
        local bodyH = totalH + math.max(n - 1, 0) * ROW_GAP
        body.Size = UDim2.new(1, -14, 0, bodyH)
        box.Size = UDim2.fromOffset(pw, HEAD_PAD + bodyH + 8)
    end

    return { box = box, body = body, add = add, finish = finish, setter = setter }
end

local function rowShell(parent, h)
    local b = Instance.new("TextButton")
    b.Size             = UDim2.new(1, 0, 0, h or ROW_H)
    b.BackgroundColor3 = T.row
    b.BackgroundTransparency = 1
    b.Text             = ""
    b.AutoButtonColor  = false
    b.BorderSizePixel  = 0
    b.Parent           = parent
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 4)
    c.Parent = b
    b.MouseEnter:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.1), { BackgroundTransparency = 0.55 }):Play()
    end)
    b.MouseLeave:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.1), { BackgroundTransparency = 1 }):Play()
    end)
    return b
end

local function rowLabel(parent, text, width)
    local l = Instance.new("TextLabel")
    l.Size                   = UDim2.new(width or 0.6, -4, 1, 0)
    l.Position               = UDim2.new(0, 6, 0, 0)
    l.BackgroundTransparency = 1
    l.Text                   = text
    l.TextColor3             = T.textDim
    l.TextXAlignment         = Enum.TextXAlignment.Left
    l.Font                   = FONT
    l.TextSize               = 11
    l.Parent                 = parent
    return l
end

local function uiToggle(parent, label, initial, onChange)
    local b = rowShell(parent, ROW_H)
    rowLabel(b, label, 0.66)

    local on = initial

    local track = Instance.new("Frame")
    track.Size             = UDim2.fromOffset(28, 14)
    track.Position         = UDim2.new(1, -34, 0.5, -7)
    track.BackgroundColor3 = on and T.red or T.track
    track.BorderSizePixel  = 0
    track.Parent           = b
    local tc = Instance.new("UICorner")
    tc.CornerRadius = UDim.new(1, 0)
    tc.Parent = track

    local knob = Instance.new("Frame")
    knob.Size             = UDim2.fromOffset(10, 10)
    knob.Position         = on and UDim2.new(1, -12, 0.5, -5) or UDim2.new(0, 2, 0.5, -5)
    knob.BackgroundColor3 = Color3.fromRGB(245, 245, 250)
    knob.BorderSizePixel  = 0
    knob.Parent           = track
    local kc = Instance.new("UICorner")
    kc.CornerRadius = UDim.new(1, 0)
    kc.Parent = knob

    local function render(v)
        TweenService:Create(track, TweenInfo.new(0.12), {
            BackgroundColor3 = v and T.red or T.track,
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.12), {
            Position = v and UDim2.new(1, -12, 0.5, -5) or UDim2.new(0, 2, 0.5, -5),
        }):Play()
    end

    b.MouseButton1Click:Connect(function()
        on = not on
        render(on)
        if onChange then onChange(on) end
    end)

    return b, function(v)
        if on == v then return end
        on = v
        render(v)
    end
end

local activeSlider = nil

local function uiSlider(parent, label, minV, maxV, step, get, set, fmt)
    local b = rowShell(parent, SLIDER_H)

    local lbl = Instance.new("TextLabel")
    lbl.Size                   = UDim2.new(0.55, -4, 0, 14)
    lbl.Position               = UDim2.new(0, 6, 0, 1)
    lbl.BackgroundTransparency = 1
    lbl.Text                   = label
    lbl.TextColor3             = T.textDim
    lbl.TextXAlignment         = Enum.TextXAlignment.Left
    lbl.Font                   = FONT
    lbl.TextSize               = 11
    lbl.Parent                 = b

    local val = Instance.new("TextLabel")
    val.Size                   = UDim2.new(0.4, 0, 0, 14)
    val.Position               = UDim2.new(0.6, -6, 0, 1)
    val.BackgroundTransparency = 1
    val.TextColor3             = T.red
    val.TextXAlignment         = Enum.TextXAlignment.Right
    val.Font                   = FONT_B
    val.TextSize               = 10
    val.Parent                 = b

    local trackBtn = Instance.new("TextButton")
    trackBtn.Size             = UDim2.new(1, -12, 0, 4)
    trackBtn.Position         = UDim2.new(0, 6, 0, 21)
    trackBtn.BackgroundColor3 = T.track
    trackBtn.Text             = ""
    trackBtn.AutoButtonColor  = false
    trackBtn.BorderSizePixel  = 0
    trackBtn.Parent           = b
    local tc = Instance.new("UICorner")
    tc.CornerRadius = UDim.new(1, 0)
    tc.Parent = trackBtn

    local fill = Instance.new("Frame")
    fill.Size             = UDim2.fromScale(0, 1)
    fill.BackgroundColor3 = T.red
    fill.BorderSizePixel  = 0
    fill.Parent           = trackBtn
    local fc = Instance.new("UICorner")
    fc.CornerRadius = UDim.new(1, 0)
    fc.Parent = fill

    local knob = Instance.new("Frame")
    knob.Size             = UDim2.fromOffset(9, 9)
    knob.AnchorPoint      = Vector2.new(0.5, 0.5)
    knob.Position         = UDim2.new(0, 0, 0.5, 0)
    knob.BackgroundColor3 = Color3.fromRGB(240, 240, 245)
    knob.BorderSizePixel  = 0
    knob.Parent           = trackBtn
    local kc = Instance.new("UICorner")
    kc.CornerRadius = UDim.new(1, 0)
    kc.Parent = knob

    local function refresh()
        local v = math.clamp(get(), minV, maxV)
        local alpha = (maxV > minV) and (v - minV) / (maxV - minV) or 0
        fill.Size = UDim2.fromScale(alpha, 1)
        knob.Position = UDim2.new(alpha, 0, 0.5, 0)
        val.Text = fmt and fmt(v) or tostring(v)
    end

    local function applyFromX(x)
        local abs = trackBtn.AbsolutePosition
        local size = math.max(trackBtn.AbsoluteSize.X, 1)
        local rel = math.clamp((x - abs.X) / size, 0, 1)
        local raw = minV + (maxV - minV) * rel
        if step and step > 0 then
            raw = math.floor(raw / step + 0.5) * step
        end
        raw = math.clamp(raw, minV, maxV)
        set(raw)
        refresh()
    end

    trackBtn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            activeSlider = applyFromX
            applyFromX(input.Position.X)
        end
    end)

    refresh()
    return b, refresh
end

local function uiCycle(parent, label, listOf, get, set)
    local b = rowShell(parent, ROW_H)
    rowLabel(b, label, 0.55)

    local val = Instance.new("TextLabel")
    val.Size                   = UDim2.new(0.4, -8, 1, 0)
    val.Position               = UDim2.new(0.6, 0, 0, 0)
    val.BackgroundTransparency = 1
    val.TextColor3             = T.red
    val.TextXAlignment         = Enum.TextXAlignment.Right
    val.Font                   = FONT_B
    val.TextSize               = 10
    val.Parent                 = b

    local function refresh()
        val.Text = listOf[get()] or tostring(get())
    end

    b.MouseButton1Click:Connect(function()
        local v = get() + 1
        if v > #listOf then v = 1 end
        set(v)
        refresh()
    end)

    refresh()
    return b
end

local function uiKey(parent, label, get, onCapture)
    local b = rowShell(parent, ROW_H)
    rowLabel(b, label, 0.55)

    local val = Instance.new("TextLabel")
    val.Size                   = UDim2.new(0.4, -8, 1, 0)
    val.Position               = UDim2.new(0.6, 0, 0, 0)
    val.BackgroundTransparency = 1
    val.Text                   = get()
    val.TextColor3             = T.red
    val.TextXAlignment         = Enum.TextXAlignment.Right
    val.Font                   = FONT_B
    val.TextSize               = 10
    val.Parent                 = b

    b.MouseButton1Click:Connect(onCapture)

    return b, function(t) val.Text = t end
end

local function uiNote(parent, text, h)
    local b = Instance.new("Frame")
    b.Size = UDim2.new(1, 0, 0, h or 40)
    b.BackgroundTransparency = 1
    b.Parent = parent

    local l = Instance.new("TextLabel")
    l.Size                   = UDim2.new(1, -12, 1, 0)
    l.Position               = UDim2.new(0, 6, 0, 0)
    l.BackgroundTransparency = 1
    l.Text                   = text
    l.TextColor3             = T.textMute
    l.TextXAlignment         = Enum.TextXAlignment.Left
    l.TextYAlignment         = Enum.TextYAlignment.Top
    l.Font                   = FONT
    l.TextSize               = 10
    l.TextWrapped            = true
    l.Parent                 = b

    return b, l
end

-- drag global de slider e janela
UserInputService.InputChanged:Connect(function(input)
    if activeSlider then
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            activeSlider(input.Position.X)
        end
    end

    if ui.dragWin and input.UserInputType == Enum.UserInputType.MouseMovement then
        local d = input.Position - ui.dragStart
        win.Position = UDim2.new(
            ui.dragPos.X.Scale, ui.dragPos.X.Offset + d.X,
            ui.dragPos.Y.Scale, ui.dragPos.Y.Offset + d.Y
        )
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        activeSlider = nil
        ui.dragWin = false
    end
end)

head.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        ui.dragWin   = true
        ui.dragStart = input.Position
        ui.dragPos   = win.Position
    end
end)

-- ═══ tabs e conteúdo ════════════════════════════════════════════════════════
makeTab(1, "Aimbot", "tabAim")
makeTab(2, "Visuals", "tabVis")
makeTab(3, "Miscellaneous", "tabMisc")

local aimTab  = tabFrames.tabAim
local visTab  = tabFrames.tabVis
local miscTab = tabFrames.tabMisc
local COL = 211

-- Aimbot
local gAim = makeGroup(aimTab, 10, 10, COL, "Aimbot", {
    initial = cfg.aimEnabled,
    onChange = function(v) cfg.aimEnabled = v end,
})

local setAimKeyText = select(2, uiKey(gAim.body, "hotkey",
    function() return cfg.aimKey.Name end,
    function() ui.capturing = true end))
gAim.add(ROW_H)

uiCycle(gAim.body, "mode", AIM_MODES,
    function() return cfg.aimMode end,
    function(v) cfg.aimMode = v end)
gAim.add(ROW_H)

uiCycle(gAim.body, "target", PRIORITIES,
    function() return cfg.priority end,
    function(v) cfg.priority = v end)
gAim.add(ROW_H)

local aimDbg = select(2, uiNote(gAim.body, "scan 0 · idle", 22))
gAim.add(22)
gAim.finish()

local gCam = makeGroup(aimTab, 10, 10 + gAim.box.Size.Y.Offset + 12, COL, "Camera")
uiToggle(gCam.body, "keep custom camera", cfg.keepCustom, function(v) cfg.keepCustom = v end)
gCam.add(ROW_H)
uiToggle(gCam.body, "fov ring", cfg.showFov, function(v) cfg.showFov = v end)
gCam.add(ROW_H)
gCam.finish()

local gSet = makeGroup(aimTab, 10 + COL + 10, 10, COL, "Aim settings")

uiSlider(gSet.body, "fov", 20, 900, 10,
    function() return cfg.fov end,
    function(v) cfg.fov = v end,
    function(v) return (math.floor(v) .. " px") end)
gSet.add(SLIDER_H)

uiSlider(gSet.body, "smooth", 1, 30, 1,
    function() return cfg.smooth end,
    function(v) cfg.smooth = v end,
    function(v) return tostring(math.floor(v)) end)
gSet.add(SLIDER_H)

uiSlider(gSet.body, "prediction", 0, 0.6, 0.02,
    function() return cfg.prediction end,
    function(v) cfg.prediction = v end,
    function(v) return string.format("%.2f", v) end)
gSet.add(SLIDER_H)

uiSlider(gSet.body, "reacquire", 0, 0.6, 0.02,
    function() return cfg.reacquire end,
    function(v) cfg.reacquire = v end,
    function(v) return (string.format("%d ms", math.floor(v * 1000))) end)
gSet.add(SLIDER_H)

uiSlider(gSet.body, "deadzone", 0, 6, 0.25,
    function() return cfg.deadzone end,
    function(v) cfg.deadzone = v end,
    function(v) return string.format("%.2f", v) end)
gSet.add(SLIDER_H)

uiSlider(gSet.body, "mouse yield", 0, 1.2, 0.05,
    function() return cfg.yieldTime end,
    function(v) cfg.yieldTime = v end,
    function(v) return (string.format("%d ms", math.floor(v * 1000))) end)
gSet.add(SLIDER_H)

uiToggle(gSet.body, "yield on mouse move", cfg.mouseYield, function(v) cfg.mouseYield = v end)
gSet.add(ROW_H)

uiToggle(gSet.body, "visibility check", cfg.visCheck, function(v) cfg.visCheck = v end)
gSet.add(ROW_H)
gSet.finish()

-- Visuals
local gEsp = makeGroup(visTab, 10, 10, COL, "Esp", {
    initial = cfg.espEnabled,
    onChange = function(v) cfg.espEnabled = v end,
})

uiToggle(gEsp.body, "boxes", cfg.boxes, function(v) cfg.boxes = v end); gEsp.add(ROW_H)
uiToggle(gEsp.body, "tracers", cfg.tracers, function(v) cfg.tracers = v end); gEsp.add(ROW_H)
uiToggle(gEsp.body, "skeleton", cfg.skeleton, function(v) cfg.skeleton = v end); gEsp.add(ROW_H)
uiToggle(gEsp.body, "names", cfg.names, function(v) cfg.names = v end); gEsp.add(ROW_H)
uiToggle(gEsp.body, "health bar", cfg.health, function(v) cfg.health = v end); gEsp.add(ROW_H)
gEsp.finish()

local gFilter = makeGroup(visTab, 10, 10 + gEsp.box.Size.Y.Offset + 12, COL, "Filters")
uiToggle(gFilter.body, "team check", cfg.teamCheck, function(v) cfg.teamCheck = v end)
gFilter.add(ROW_H)
uiSlider(gFilter.body, "max players", 4, 40, 1,
    function() return cfg.maxEsp end,
    function(v) cfg.maxEsp = v end,
    function(v) return tostring(math.floor(v)) end)
gFilter.add(SLIDER_H)
uiSlider(gFilter.body, "esp range", 100, 2000, 50,
    function() return cfg.espRange end,
    function(v) cfg.espRange = v end,
    function(v) return (math.floor(v) .. " st") end)
gFilter.add(SLIDER_H)
gFilter.finish()

local gStyle = makeGroup(visTab, 10 + COL + 10, 10, COL, "Style")
uiSlider(gStyle.body, "box padding", 0, 30, 2,
    function() return cfg.boxPad end,
    function(v) cfg.boxPad = v end,
    function(v) return (math.floor(v) .. " px") end)
gStyle.add(SLIDER_H)
uiSlider(gStyle.body, "outline", 1, 4, 1,
    function() return cfg.outlinePx end,
    function(v) cfg.outlinePx = v end,
    function(v) return (math.floor(v) .. " px") end)
gStyle.add(SLIDER_H)
uiSlider(gStyle.body, "tracer", 1, 5, 1,
    function() return cfg.tracerPx end,
    function(v) cfg.tracerPx = v end,
    function(v) return (math.floor(v) .. " px") end)
gStyle.add(SLIDER_H)
uiSlider(gStyle.body, "bone", 1, 4, 1,
    function() return cfg.bonePx end,
    function(v) cfg.bonePx = v end,
    function(v) return (math.floor(v) .. " px") end)
gStyle.add(SLIDER_H)
uiSlider(gStyle.body, "bone range", 100, 800, 20,
    function() return cfg.boneRange end,
    function(v) cfg.boneRange = v end,
    function(v) return (math.floor(v) .. " st") end)
gStyle.add(SLIDER_H)
gStyle.finish()

-- Misc
local gFree = makeGroup(miscTab, 10, 10, COL, "Freecam", {
    initial = cfg.freecam,
    onChange = function(v) cfg.freecam = v end,
})
uiSlider(gFree.body, "speed", 10, 300, 5,
    function() return cfg.freecamSpeed end,
    function(v) cfg.freecamSpeed = v end,
    function(v) return (math.floor(v) .. " st/s") end)
gFree.add(SLIDER_H)
uiNote(gFree.body, "RMB arrasta · WASD move\nspace sobe · ctrl desce", 40)
gFree.add(40)
gFree.finish()

local gRun = makeGroup(miscTab, 10, 10 + gFree.box.Size.Y.Offset + 12, COL, "Toggle Run", {
    initial = cfg.runEnabled,
    onChange = function(v)
        cfg.runEnabled = v
        if not v and run.base then
            local hum = humanoidOf(LP)
            if hum then pcall(function() hum.WalkSpeed = run.base end) end
            run.base = nil
        end
    end,
})

uiToggle(gRun.body, "auto run", cfg.runEnabled, function(v)
    cfg.runEnabled = v
    if not v and run.base then
        local hum = humanoidOf(LP)
        if hum then pcall(function() hum.WalkSpeed = run.base end) end
        run.base = nil
    end
end)
gRun.add(ROW_H)

uiSlider(gRun.body, "run speed", 16, 80, 1,
    function() return cfg.runSpeed end,
    function(v) cfg.runSpeed = v end,
    function(v) return (math.floor(v) .. " st/s") end)
gRun.add(SLIDER_H)

uiNote(gRun.body, "corre sozinho quando MoveDirection > 0", 28)
gRun.add(28)
gRun.finish()

local gInfo = makeGroup(miscTab, 10 + COL + 10, 10, COL, "Session")
uiNote(gInfo.body, "Xiscripts v10 · sintonia\ninsert abre e fecha\nf9 mostra o log", 52)
gInfo.add(52)
gInfo.finish()

selectTab("tabAim")
mark("ui wired")

-- ═══ esp ════════════════════════════════════════════════════════════════════
mark("esp build")

local espGui = Instance.new("ScreenGui")
espGui.Name           = "cursorfx"
espGui.ResetOnSpawn   = false
espGui.IgnoreGuiInset = true
espGui.DisplayOrder   = 0
espGui.Parent         = PlayerGui

local esp = {}

local SKELETON_R15 = {
    { "Head", "UpperTorso" },        { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" },{ "LeftUpperArm", "LeftLowerArm" },
    { "LeftLowerArm", "LeftHand" },  { "UpperTorso", "RightUpperArm" },
    { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" },{ "LeftUpperLeg", "LeftLowerLeg" },
    { "LeftLowerLeg", "LeftFoot" },  { "LowerTorso", "RightUpperLeg" },
    { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}

local SKELETON_R6 = {
    { "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
    { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}

local BONE_MAX = #SKELETON_R15

local function makeLine(parent, z)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Size = UDim2.fromOffset(0, 1)
    f.BackgroundColor3 = T.red
    f.BorderSizePixel = 0
    f.ZIndex = z or 3
    f.Visible = false
    f.Parent = parent
    return f
end

local function drawLine(f, a, b, thickness, color, transparency)
    local dx, dy = b.X - a.X, b.Y - a.Y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 3 or len > 4000 then
        f.Visible = false
        return
    end
    f.Visible = true
    f.Size = UDim2.fromOffset(math.floor(len), thickness)
    f.Position = UDim2.fromOffset(a.X + dx * 0.5, a.Y + dy * 0.5)
    f.Rotation = math.deg(math.atan2(dy, dx))
    f.BackgroundColor3 = color
    f.BackgroundTransparency = transparency or 0
end

local function makeEsp(plr)
    local e = {}

    e.holder = Instance.new("Frame")
    e.holder.BackgroundTransparency = 1
    e.holder.BorderSizePixel = 0
    e.holder.Visible = false
    e.holder.Parent = espGui

    e.shadow = Instance.new("Frame")
    e.shadow.Size = UDim2.fromScale(1, 1)
    e.shadow.BackgroundTransparency = 1
    e.shadow.Parent = e.holder
    e.shadowStroke = Instance.new("UIStroke")
    e.shadowStroke.Color = Color3.fromRGB(0, 0, 0)
    e.shadowStroke.Thickness = 3
    e.shadowStroke.Transparency = 0.1
    e.shadowStroke.Parent = e.shadow

    e.box = Instance.new("Frame")
    e.box.Size = UDim2.fromScale(1, 1)
    e.box.BackgroundTransparency = 1
    e.box.Parent = e.holder
    e.boxStroke = Instance.new("UIStroke")
    e.boxStroke.Thickness = 1
    e.boxStroke.Color = T.red
    e.boxStroke.Transparency = 0.05
    e.boxStroke.Parent = e.box

    e.hpBack = Instance.new("Frame")
    e.hpBack.Size = UDim2.new(0, 2, 1, 0)
    e.hpBack.Position = UDim2.new(0, -7, 0, 0)
    e.hpBack.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    e.hpBack.BackgroundTransparency = 0.25
    e.hpBack.BorderSizePixel = 0
    e.hpBack.Parent = e.holder

    e.hpFill = Instance.new("Frame")
    e.hpFill.Size = UDim2.new(1, 0, 1, 0)
    e.hpFill.Position = UDim2.new(0, 0, 1, 0)
    e.hpFill.AnchorPoint = Vector2.new(0, 1)
    e.hpFill.BorderSizePixel = 0
    e.hpFill.Parent = e.hpBack

    e.name = Instance.new("TextLabel")
    e.name.Size = UDim2.new(0, 240, 0, 13)
    e.name.Position = UDim2.new(0.5, 0, 0, -16)
    e.name.AnchorPoint = Vector2.new(0.5, 0)
    e.name.BackgroundTransparency = 1
    e.name.TextColor3 = Color3.fromRGB(255, 255, 255)
    e.name.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    e.name.TextStrokeTransparency = 0
    e.name.Font = FONT_B
    e.name.TextSize = 12
    e.name.Parent = e.holder

    e.dist = Instance.new("TextLabel")
    e.dist.Size = UDim2.new(0, 120, 0, 12)
    e.dist.Position = UDim2.new(0.5, 0, 1, 3)
    e.dist.AnchorPoint = Vector2.new(0.5, 0)
    e.dist.BackgroundTransparency = 1
    e.dist.TextColor3 = Color3.fromRGB(215, 220, 230)
    e.dist.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    e.dist.TextStrokeTransparency = 0
    e.dist.Font = FONT
    e.dist.TextSize = 10
    e.dist.Parent = e.holder

    e.tracer = makeLine(espGui, 2)
    e.tracer.BackgroundTransparency = 0.45

    e.bones = nil

    esp[plr] = e
    return e
end

local function ensureBones(e)
    if e.bones then return end
    e.bones = {}
    for i = 1, BONE_MAX do
        e.bones[i] = makeLine(espGui, 3)
    end
end

local function hideEsp(e)
    e.holder.Visible = false
    e.tracer.Visible = false
    if e.bones then
        for i = 1, BONE_MAX do e.bones[i].Visible = false end
    end
end

local function destroyEsp(plr)
    local e = esp[plr]
    if not e then return end
    local function kill(o)
        if typeof(o) == "Instance" then
            pcall(function() o:Destroy() end)
        end
    end
    kill(e.holder)
    kill(e.tracer)
    if e.bones then
        for _, bone in pairs(e.bones) do kill(bone) end
    end
    esp[plr] = nil
end

Players.PlayerRemoving:Connect(destroyEsp)

local function screenBounds(char)
    local ok, cf, size = pcall(function() return char:GetBoundingBox() end)
    if not ok or not cf or not size then return nil end

    local minX, minY = math.huge, math.huge
    local maxX, maxY = -math.huge, -math.huge
    local any = false

    for ix = -0.5, 0.5, 1 do
        for iy = -0.5, 0.5, 1 do
            for iz = -0.5, 0.5, 1 do
                local wp = cf * Vector3.new(size.X * ix, size.Y * iy, size.Z * iz)
                local sp, onScreen = Camera:WorldToViewportPoint(wp)
                if onScreen and sp.Z > 0 then
                    any = true
                    if sp.X < minX then minX = sp.X end
                    if sp.Y < minY then minY = sp.Y end
                    if sp.X > maxX then maxX = sp.X end
                    if sp.Y > maxY then maxY = sp.Y end
                end
            end
        end
    end

    if not any then return nil end

    local w = maxX - minX
    local h = maxY - minY
    if w < 2 or h < 2 or w > 1400 or h > 1400 then return nil end
    return minX, minY, w, h
end

local fovRing = Instance.new("Frame")
fovRing.AnchorPoint = Vector2.new(0.5, 0.5)
fovRing.Position = UDim2.fromScale(0.5, 0.5)
fovRing.BackgroundTransparency = 1
fovRing.Visible = false
fovRing.Parent = espGui
local ringStroke = Instance.new("UIStroke")
ringStroke.Color = T.red
ringStroke.Thickness = 1
ringStroke.Transparency = 0.5
ringStroke.Parent = fovRing
local ringCorner = Instance.new("UICorner")
ringCorner.CornerRadius = UDim.new(1, 0)
ringCorner.Parent = fovRing

local function drawSkeleton(e, char, color)
    ensureBones(e)
    local isR15 = char:FindFirstChild("UpperTorso") ~= nil
    local pairsList = isR15 and SKELETON_R15 or SKELETON_R6

    for i = 1, BONE_MAX do
        local f = e.bones[i]
        local pair = pairsList[i]
        if not pair then
            f.Visible = false
        else
            local aPos = bonePos(char, pair[1])
            local bPos = bonePos(char, pair[2])
            local a = aPos and project(aPos)
            local b = bPos and project(bPos)
            if a and b then
                drawLine(f, a, b, cfg.bonePx, color, 0.15)
            else
                f.Visible = false
            end
        end
    end
end

local function espOne(plr, e, vs, lpTeam, origin)
    if not cfg.espEnabled or not alive(plr) then
        hideEsp(e)
        return
    end

    local char
    local cOk = pcall(function() char = plr.Character end)
    if not cOk or not char then
        hideEsp(e)
        return
    end

    local pivot
    local pOk = pcall(function() pivot = char:GetPivot().Position end)
    if not pOk or not pivot then
        hideEsp(e)
        return
    end

    if (pivot - origin).Magnitude > cfg.espRange then
        hideEsp(e)
        return
    end

    local x, yy, w, h = screenBounds(char)
    if not x then
        hideEsp(e)
        return
    end

    local isMate = cfg.teamCheck and lpTeam ~= nil and plr.Team == lpTeam
    local color = isMate and T.mate or T.red

    local padHalf = math.floor(cfg.boxPad * 0.5)
    local bx = math.floor(x) - padHalf
    local by = math.floor(yy) - padHalf
    local bw = math.floor(w) + cfg.boxPad
    local bh = math.floor(h) + cfg.boxPad

    e.holder.Position = UDim2.fromOffset(bx, by)
    e.holder.Size     = UDim2.fromOffset(bw, bh)
    e.holder.Visible  = cfg.boxes or cfg.names or cfg.health

    e.box.Visible    = cfg.boxes
    e.shadow.Visible = cfg.boxes
    e.boxStroke.Color = color
    e.boxStroke.Thickness = cfg.outlinePx
    e.shadowStroke.Thickness = cfg.outlinePx + 2

    if cfg.health then
        local ratio = healthOf(plr)
        e.hpBack.Visible = true
        e.hpFill.Visible = true
        e.hpFill.Size = UDim2.new(1, 0, ratio, 0)
        e.hpFill.BackgroundColor3 = Color3.fromRGB(
            math.floor(255 * (1 - ratio)),
            math.floor(90 + 165 * ratio),
            70
        )
    else
        e.hpBack.Visible = false
        e.hpFill.Visible = false
    end

    if cfg.names then
        e.name.Visible = true
        e.name.Text = plr.DisplayName
        e.name.TextColor3 = color
        e.dist.Visible = true
        e.dist.Text = ("%d st"):format(math.floor((origin - pivot).Magnitude))
    else
        e.name.Visible = false
        e.dist.Visible = false
    end

    if cfg.tracers then
        local a = Vector2.new(vs.X * 0.5, vs.Y)
        local b = Vector2.new(bx + bw * 0.5, by + bh)
        drawLine(e.tracer, a, b, cfg.tracerPx, color, 0.45)
    else
        e.tracer.Visible = false
    end

    if cfg.skeleton and (origin - pivot).Magnitude <= cfg.boneRange then
        drawSkeleton(e, char, color)
    elseif e.bones then
        for i = 1, BONE_MAX do e.bones[i].Visible = false end
    end
end

local function espStep()
    local players = Players:GetPlayers()
    local vs = Camera and Camera.ViewportSize or Vector2.new(1280, 720)
    local lpTeam = LP.Team
    local origin = camPos()
    local drawn = 0
    local limit = math.max(1, math.floor(tonumber(cfg.maxEsp) or 14))

    for _, plr in ipairs(players) do
        if plr == LP then continue end
        if drawn >= limit then break end
        drawn = drawn + 1

        local e = esp[plr] or makeEsp(plr)
        local ok, err = pcall(espOne, plr, e, vs, lpTeam, origin)
        if not ok then
            hideEsp(e)
            ui.espErr = ui.espErr + 1
            if ui.espErr <= 3 then
                print("[xiscripts] espOne error: " .. tostring(err))
            end
        end
    end
end

-- ═══ aim ════════════════════════════════════════════════════════════════════
mark("aim build")

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function rayClear(plr, pos, origin)
    if not cfg.visCheck then return true end
    local lpChar = LP.Character
    if not lpChar then return true end

    local list = {}
    for _, d in ipairs(lpChar:GetDescendants()) do
        if d:IsA("BasePart") then list[#list + 1] = d end
    end
    local rChar = plr.Character
    if rChar then
        for _, d in ipairs(rChar:GetDescendants()) do
            if d:IsA("BasePart") then list[#list + 1] = d end
        end
    end
    rayParams.FilterDescendantsInstances = list

    local dir = pos - origin
    if dir.Magnitude < 0.5 then return true end

    local ok, hit = pcall(function() return Workspace:Raycast(origin, dir, rayParams) end)
    if not ok then return true end
    return hit == nil
end

local function inFov(sp, fov)
    if not sp then return false end
    local center = viewportCenter()
    return (sp - center).Magnitude <= fov
end

local function ensureCustomCamera()
    if not cfg.keepCustom or not Camera then return end
    if Camera.CameraType ~= Enum.CameraType.Custom then
        pcall(function() Camera.CameraType = Enum.CameraType.Custom end)
    end
end

-- Head -> HumanoidRootPart -> RootPart -> PrimaryPart -> bounding box.
-- Cobre rig padrao e rig custom de RP.
local function resolvePoint(plr)
    local ok, char = pcall(function() return plr.Character end)
    if not ok or typeof(char) ~= "Instance" then return nil end

    local part = char:FindFirstChild("Head")
    if not (part and part:IsA("BasePart")) then
        part = char:FindFirstChild("HumanoidRootPart")
    end
    if not (part and part:IsA("BasePart")) then
        local hum = char:FindFirstChildOfClass("Humanoid")
        part = hum and hum.RootPart or char.PrimaryPart
    end

    if part and part:IsA("BasePart") then
        local vOk, vel = pcall(function() return part.AssemblyLinearVelocity end)
        if not vOk or typeof(vel) ~= "Vector3" then vel = Vector3.zero end
        return part.Position, vel
    end

    local bbOk, cf = pcall(function() return char:GetBoundingBox() end)
    if bbOk and typeof(cf) == "CFrame" then
        return cf.Position, Vector3.zero
    end
    return nil
end

local function release()
    if aim.player then
        aim.releaseAt = os.clock() + math.max(tonumber(cfg.reacquire) or 0.10, 0)
    end
    aim.player = nil
    aim.vel = Vector3.zero
    stats.state = "scan"
    statusTag.Text = ""
end

local function lockValid(lpTeam, fov)
    local plr = aim.player
    if not plr or not plr.Parent then return false end
    if not alive(plr) then return false end
    if cfg.teamCheck and lpTeam and plr.Team == lpTeam then return false end

    local pos, vel = resolvePoint(plr)
    if not pos then return false end
    if not inFov(project(pos), fov) then return false end
    if not rayClear(plr, pos, camPos()) then return false end

    aim.pos = pos
    aim.vel = vel
    return true
end

local function scan(fov)
    local list = {}
    local center = viewportCenter()
    local fov2 = fov * fov
    local lpTeam = LP.Team
    local origin = camPos()

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr == LP then continue end
        if not alive(plr) then continue end
        if cfg.teamCheck and lpTeam and plr.Team == lpTeam then continue end

        local pos, vel = resolvePoint(plr)
        if not pos then continue end

        local sp = project(pos)
        if not sp then continue end

        local dx, dy = sp.X - center.X, sp.Y - center.Y
        local d2 = dx * dx + dy * dy
        if d2 > fov2 then continue end
        if not rayClear(plr, pos, origin) then continue end

        list[#list + 1] = {
            plr = plr,
            pos = pos,
            vel = vel,
            d2 = d2,
            world = (pos - origin).Magnitude,
            hp = healthOf(plr),
        }
    end

    if cfg.priority == 2 then
        table.sort(list, function(a, b) return a.world < b.world end)
    elseif cfg.priority == 3 then
        table.sort(list, function(a, b) return a.hp < b.hp end)
    else
        table.sort(list, function(a, b) return a.d2 < b.d2 end)
    end

    return list
end

-- Rotacao PURA: want parte da posicao da camera e o Lerp so gira.
-- Nada de Euler, nada de sobrescrever posicao. O mouse continua
-- rotacionando a base e a mira soma por cima.
local function aimAt(dt)
    if not Camera then return end
    local base = Camera.CFrame
    local goal = aim.pos + aim.vel * (tonumber(cfg.prediction) or 0)
    local delta = goal - base.Position
    if delta.Magnitude < 0.3 then return end

    local nd = delta.Unit
    local pitch = math.asin(math.clamp(nd.Y, -1, 1))
    local horiz = Vector3.new(nd.X, 0, nd.Z)
    local h = (horiz.Magnitude > 0.001) and horiz.Unit or Vector3.new(0, 0, -1)
    local maxPitch = tonumber(cfg.maxPitch) or math.rad(85)
    local cp = math.clamp(pitch, -maxPitch, maxPitch)
    local dir = h * math.cos(cp) + Vector3.new(0, math.sin(cp), 0)

    local want = CFrame.lookAt(base.Position, base.Position + dir)

    local alpha
    if cfg.aimMode == 2 then
        alpha = math.clamp(dt * 26, 0, 1)
    elseif cfg.aimMode == 3 then
        local wob = 0.65 + 0.35 * math.sin(os.clock() * 5.5)
        alpha = math.clamp(dt * smoothValue() * wob, 0, 0.6)
    else
        alpha = math.clamp(dt * smoothValue(), 0, 0.6)
    end

    Camera.CFrame = base:Lerp(want, alpha)
end

local function aimStep(dt)
    local lpTeam = LP.Team
    local fov = fovValue()
    local now = os.clock()

    if not cfg.aimEnabled then
        if aim.player then release() end
        stats.state = "off"
        return
    end

    -- yield: so PAUSA a escrita da camera. Alvo continua travado.
    if cfg.mouseYield then
        local ok, md = pcall(function() return UserInputService:GetMouseDelta() end)
        stats.md = (ok and md) and md.Magnitude or 0
        if stats.md > 6 then
            aim.yieldUntil = now + (tonumber(cfg.yieldTime) or 0.35)
        end
    else
        stats.md = 0
    end

    if not lockValid(lpTeam, fov) then
        if aim.player then release() end
        if now >= aim.releaseAt then
            local list = scan(fov)
            stats.targets = #list
            local best = list[1]
            if best then
                aim.player = best.plr
                aim.pos = best.pos
                aim.vel = best.vel
                print("[xiscripts] lock -> " .. best.plr.Name)
            end
        end
    end

    if not aim.player then
        stats.state = "scan"
        statusTag.Text = stats.targets > 0 and ("SEEK " .. stats.targets) or ""
        return
    end

    statusTag.Text = "LOCK"

    if now < aim.yieldUntil then
        stats.state = "yield"
        return
    end

    ensureCustomCamera()

    local sp = project(aim.pos)
    local center = viewportCenter()
    if sp and (sp - center).Magnitude <= math.max(tonumber(cfg.deadzone) or 0, 0.5) then
        stats.state = "hold"
        return
    end

    aimAt(dt)
    stats.state = "lock"
end

-- ═══ freecam ════════════════════════════════════════════════════════════════
mark("freecam")

local function freecamStart()
    if not Camera then return end
    freecam.active = true
    freecam.cf = Camera.CFrame
    pcall(function() Camera.CameraType = Enum.CameraType.Scriptable end)
end

local function freecamStop()
    freecam.active = false
    if Camera then
        pcall(function() Camera.CameraType = Enum.CameraType.Custom end)
    end
end

local function freecamStep(dt)
    if not Camera then return end

    if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
        local d = UserInputService:GetMouseDelta()
        freecam.cf = freecam.cf * CFrame.fromEulerAnglesYXZ(
            -d.Y * 0.005, -d.X * 0.005, 0
        )
    end

    local move = Vector3.zero
    if UserInputService:IsKeyDown(Enum.KeyCode.W) then move += Vector3.new(0, 0, -1) end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then move += Vector3.new(0, 0,  1) end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then move += Vector3.new(-1, 0, 0) end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then move += Vector3.new( 1, 0, 0) end
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then move += Vector3.new(0, 1, 0) end
    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then move -= Vector3.new(0, 1, 0) end

    if move.Magnitude > 0 then
        freecam.cf = freecam.cf
            + freecam.cf:VectorToWorldSpace(move.Unit)
            * (tonumber(cfg.freecamSpeed) or 60) * dt
    end

    Camera.CFrame = freecam.cf
end

local function syncFreecam()
    if cfg.freecam and not freecam.active then
        freecamStart()
    elseif not cfg.freecam and freecam.active then
        freecamStop()
    end
end

-- ═══ toggle run ═════════════════════════════════════════════════════════════
mark("run")

local function runStep()
    local hum = humanoidOf(LP)
    if not hum then
        run.base = nil
        return
    end

    if not cfg.runEnabled then
        if run.base then
            pcall(function() hum.WalkSpeed = run.base end)
            run.base = nil
        end
        return
    end

    if not run.base then
        run.base = hum.WalkSpeed
    end

    local target = math.clamp(tonumber(cfg.runSpeed) or 26, 16, 80)
    local moving = hum.MoveDirection.Magnitude > 0.1

    if moving then
        if math.abs(hum.WalkSpeed - target) > 0.05 then
            pcall(function() hum.WalkSpeed = target end)
        end
    else
        if run.base and math.abs(hum.WalkSpeed - target) < 0.05 then
            pcall(function() hum.WalkSpeed = run.base end)
        end
    end
end

LP.CharacterAdded:Connect(function()
    run.base = nil
end)

-- ═══ input ══════════════════════════════════════════════════════════════════
mark("input")

UserInputService.InputBegan:Connect(function(input, processed)
    if ui.capturing then
        if input.KeyCode == Enum.KeyCode.Escape then
            ui.capturing = false
            setAimKeyText(cfg.aimKey.Name)
        elseif input.KeyCode ~= Enum.KeyCode.Unknown
            and input.KeyCode ~= cfg.menuKey then
            ui.capturing = false
            cfg.aimKey = input.KeyCode
            setAimKeyText(cfg.aimKey.Name)
        end
        return
    end

    if processed then return end

    if input.KeyCode == cfg.aimKey then
        cfg.aimEnabled = not cfg.aimEnabled
        gAim.setter(cfg.aimEnabled)
        if not cfg.aimEnabled then release() end
        print("[xiscripts] aim " .. (cfg.aimEnabled and "on" or "off"))
    elseif input.KeyCode == cfg.menuKey then
        ui.menuOpen = not ui.menuOpen
        gui.Enabled = ui.menuOpen
    end
end)

-- ═══ loop ═══════════════════════════════════════════════════════════════════
mark("loop start")

local function updateDebug()
    if not aimDbg then return end
    local now = os.clock()
    if now - ui.dbgAt < 0.2 then return end
    ui.dbgAt = now
    aimDbg.Text = string.format("scan %d · %s · md %d",
        stats.targets, stats.state, math.floor(stats.md))
end

local function frameBody(dt)
    if Workspace.CurrentCamera ~= Camera then
        Camera = Workspace.CurrentCamera
    end
    if not Camera then return end

    syncFreecam()
    runStep()

    if freecam.active then
        freecamStep(dt)
        if aim.player then release() end
        statusTag.Text = "FREE"
        fovRing.Visible = false
        espStep()
        updateDebug()
        return
    end

    espStep()

    if not LP.Character or not alive(LP) then
        if aim.player then release() end
        fovRing.Visible = false
        stats.state = "dead"
        updateDebug()
        return
    end

    if cfg.aimEnabled then
        local fov = fovValue()
        if cfg.showFov then
            fovRing.Visible = true
            fovRing.Size = UDim2.fromOffset(fov * 2, fov * 2)
        else
            fovRing.Visible = false
        end

        local focused = false
        pcall(function() focused = UserInputService:GetFocusedTextBox() ~= nil end)
        if focused then
            stats.state = "chat"
        else
            aimStep(dt)
        end
    else
        fovRing.Visible = false
        stats.state = "off"
        if aim.player then release() end
    end

    updateDebug()
end

local function guardedFrame(dt)
    local ok, err = pcall(frameBody, dt)
    if not ok then
        ui.frameErr = ui.frameErr + 1
        if ui.frameErr <= 5 then
            print("[xiscripts] frame error: " .. tostring(err))
        end
        if ui.frameErr == 12 then
            pcall(function() RunService:UnbindFromRenderStep("xiscripts_lock") end)
            print("[xiscripts] loop stopped after repeated errors")
        end
    end
end

pcall(function()
    RunService:UnbindFromRenderStep("xiscripts_lock")
end)
RunService:BindToRenderStep("xiscripts_lock",
    Enum.RenderPriority.Last.Value, guardedFrame)

mark("ready")
print(("[xiscripts] ready · aim=%s fov=%d smooth=%d team=%s yield=%s"):format(
    tostring(cfg.aimEnabled), math.floor(cfg.fov), math.floor(cfg.smooth),
    tostring(cfg.teamCheck), tostring(cfg.mouseYield)))
