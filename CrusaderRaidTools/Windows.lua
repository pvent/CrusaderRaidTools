-- What all windows share: the frame with its title bar, which one is in front, and the corner to resize them.
local _, ns = ...

local STRATA, STEP = "HIGH", 60 -- every window gets 60 frame levels of its own, so nothing of it shows through another one
local LOW, HIGH = 0.6, 2

---------------------------------------------------------------- front and back

local owner = {} -- [frame] = the window it belongs to
local stack = {} -- from back to front

local function relevel()
    for i, f in ipairs(stack) do
        if f:GetFrameLevel() ~= i * STEP then f:SetFrameLevel(i * STEP) end
    end
end

function ns.Front(f)
    f = owner[f]
    if not f or stack[#stack] == f then return end
    for i, other in ipairs(stack) do if other == f then table.remove(stack, i) break end end
    stack[#stack + 1] = f
    relevel()
end

-- For a frame that lies on a window without being a child of it.
function ns.PartOf(frame, window) owner[frame] = window end

-- A click anywhere on a window, also on its buttons, brings it to the front.
local function clicked()
    local f
    if GetMouseFoci then f = (GetMouseFoci() or {})[1] elseif GetMouseFocus then f = GetMouseFocus() end
    while f and not (f.IsForbidden and f:IsForbidden()) do
        if owner[f] then ns.Front(f) return end
        f = f.GetParent and f:GetParent()
    end
end
local mouse = CreateFrame("Frame")
mouse:SetScript("OnEvent", clicked)
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_DOWN")

---------------------------------------------------------------- size

-- Saved positions count in the scale of the frame, so they change with it and the corner stays where it is.
function ns.SetFrameScale(f, scale, key, up)
    local old = f:GetScale()
    if math.abs(old - scale) < 0.001 then return end
    local left, edge = f:GetLeft(), nil
    if up then edge = f:GetBottom() else edge = f:GetTop() end
    local pos = key and ns.db.pos[key]
    if pos then pos[3], pos[4] = pos[3] * old / scale, pos[4] * old / scale end
    f:SetScale(scale)
    if f:IsShown() and left and edge then
        f:ClearAllPoints()
        f:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, edge * old / scale)
    end
end

-- o: get(), set(value), done(), reset(), up() = the top corner is the one to drag, busy() = may not be changed now
local function addGrip(f, o)
    local g = CreateFrame("Button", nil, f)
    g:SetSize(14, 14)
    g:SetFrameLevel(f:GetFrameLevel() + 30)
    for i, dot in ipairs({ { 3, 3 }, { 7, 3 }, { 11, 3 }, { 3, 7 }, { 7, 7 }, { 3, 11 } }) do
        g[i] = ns.Fill(g, "OVERLAY", 0.31, 0.76, 0.97, 0.9)
        g[i]:SetSize(2, 2)
        g[i].x, g[i].y = dot[1], dot[2]
    end
    local function place()
        local up = o.up and o.up() and true or false
        if g.at == up then return end
        g.at = up
        g:ClearAllPoints()
        g:SetPoint(up and "TOPRIGHT" or "BOTTOMRIGHT", f, up and "TOPRIGHT" or "BOTTOMRIGHT", 3, up and 3 or -3)
        for i = 1, 6 do
            g[i]:ClearAllPoints()
            g[i]:SetPoint(up and "TOPRIGHT" or "BOTTOMRIGHT", -g[i].x, up and -g[i].y or g[i].y)
        end
    end
    g.Place = place
    place()

    -- How far the mouse is from the corner that stays.
    local function reach()
        local x, y = GetCursorPosition()
        local screen, scale = UIParent:GetEffectiveScale(), f:GetEffectiveScale()
        local left = f:GetLeft() * scale / screen
        local edge = (g.at and f:GetBottom() or f:GetTop()) * scale / screen
        x, y = x / screen, y / screen
        return math.max(20, (x - left) + (g.at and y - edge or edge - y))
    end
    local function stop()
        if not g.drag then return end
        g.drag = nil
        g:SetScript("OnUpdate", nil)
        if o.done then o.done() end
    end
    g:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or o.busy and o.busy() or not f:GetLeft() then return end
        g.drag = { from = reach(), value = o.get() }
        g:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") or o.busy and o.busy() then stop() return end
            o.set(g.drag.value * reach() / g.drag.from)
        end)
    end)
    g:SetScript("OnMouseUp", function(_, button)
        stop()
        if button == "RightButton" and not (o.busy and o.busy()) then o.reset() if o.done then o.done() end end
    end)
    g:SetScript("OnHide", stop)
    g:SetScript("OnEnter", function()
        GameTooltip:SetOwner(g, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Drag: make it bigger or smaller", 1, 1, 1)
        GameTooltip:AddLine("Right-click: standard size", 1, 1, 1)
        GameTooltip:Show()
    end)
    g:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return g
end

---------------------------------------------------------------- windows

local windows = {} -- every window with a size of its own

-- The size the user gave it, on top of the scale from the options, if it has one.
function ns.FitWindow(f)
    ns.SetFrameScale(f, (f.base and f.base() or 1) * (ns.db.scales[f.sizeKey] or 1), f.sizeKey)
end

-- Call it before the window gets its place. o.base(): scale from the options. o.fixed: no corner to resize.
function ns.Manage(f, key, o)
    o = o or {}
    owner[f], f.sizeKey, f.base = f, key, o.base
    f:SetFrameStrata(STRATA)
    f:SetScale((f.base and f.base() or 1) * (ns.db.scales[key] or 1))
    f:HookScript("OnShow", ns.Front)
    f:HookScript("OnMouseDown", ns.Front) -- for clients without the event above
    if o.fixed then return end
    windows[#windows + 1] = f
    local function set(value)
        ns.db.scales[key] = math.max(LOW, math.min(HIGH, value))
        ns.FitWindow(f)
    end
    f.grip = addGrip(f, {
        get = function() return ns.db.scales[key] or 1 end, set = set,
        reset = function() set(1) ns.db.scales[key] = nil end,
        done = function() if f.movable and f:IsShown() then ns.PinCorner(f, key) end end,
    })
end

function ns.ResetWindowSizes()
    wipe(ns.db.scales)
    for _, f in ipairs(windows) do ns.FitWindow(f) end
end

-- A floating window with the same title bar as the main one.
function ns.LootPanel(name, title, width, height, o)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f.bg = ns.Fill(f, "BACKGROUND", 0.06, 0.07, 0.09, 1)
    f.bg:SetAllPoints()
    f:Hide()
    ns.Manage(f, name, o)
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetPoint("TOPLEFT")
    f.head:SetPoint("TOPRIGHT")
    f.head:SetHeight(26)
    ns.Fill(f.head, "BACKGROUND", 0.11, 0.13, 0.17, 1):SetAllPoints()
    local accent = ns.Fill(f.head, "ARTWORK", 0.31, 0.76, 0.97, 1)
    accent:SetPoint("BOTTOMLEFT")
    accent:SetPoint("BOTTOMRIGHT")
    accent:SetHeight(1)
    f.title = ns.Text(f.head, 13)
    f.title:SetPoint("LEFT", 10, 0)
    f.title:SetText(title)
    f.x = ns.TextButton(f.head, "X", 20, function() f:Hide() end)
    f.x:SetPoint("RIGHT", -3, 0)
    return f
end

---------------------------------------------------------------- lists on the screen

-- Their corner changes the size setting they already have, and only shows while the mouse is on an unlocked list.
-- o: setting, low, high, step, locked(), up(), refresh(), secure = holds casting buttons
local lists = {}
function ns.ListGrip(f, o)
    local function set(value)
        value = math.max(o.low, math.min(o.high, math.floor(value / o.step + 0.5) * o.step))
        if ns.set[o.setting] == value then return end
        ns.set[o.setting] = value
        o.refresh()
    end
    local g = addGrip(f, {
        get = function() return ns.set[o.setting] end, set = set, up = o.up,
        reset = function() set(ns.DEFAULTS[o.setting]) end,
        busy = o.secure and InCombatLockdown or nil,
        done = function() ns.RefreshOptions() end,
    })
    g:Hide()
    lists[#lists + 1] = { f = f, grip = g, locked = o.locked }
end

local wait = 0
local watch = CreateFrame("Frame")
watch:SetScript("OnUpdate", function(_, elapsed)
    wait = wait + elapsed
    if wait < 0.15 then return end
    wait = 0
    for _, l in ipairs(lists) do
        if l.f:IsVisible() then
            l.grip.Place()
            l.grip:SetShown(l.grip.drag ~= nil or not l.locked() and l.f:IsMouseOver(4, -4, -4, 4))
        end
    end
end)
