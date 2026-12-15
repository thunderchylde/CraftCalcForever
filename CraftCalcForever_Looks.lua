-- CraftCalcForever_Looks.lua: the window's four looks. Standalone: only the client's own files.
--   modern    flat dark panels, thin borders, a bronze accent and Arial Narrow
--   forever   the client's own art (WoW Forever's bronze frames and buttons)
--   blizzard  "Retail": retail's metal frame, inset and red buttons. The Forever client points those
--             atlas names at its own -c60 art, so they're drawn from the retail sheets it
--             still ships, by file ID and texture coordinates
--   classic   the vanilla dialog border, header plate and red-gold panel buttons
-- Every widget keeps its stock art. Any look but forever fades that art (alpha only) and shows
-- its own pieces, built the first time the look is used, so switching is live and reversible.

local ADDON, ns = ...
local Looks = {}
ns.Looks = Looks

Looks.ORDER = { "forever", "blizzard", "classic", "modern" }   -- forever first: the default
Looks.NAMES = { modern = "Modern", forever = "WoW Forever", blizzard = "Retail", classic = "Classic WoW" }
Looks.current = "forever"

-- retail sheets (file IDs from the Forever client's UiTextureAtlas table)
local METAL   = 2406979   -- framegeneral/uiframemetal2x            512x512
local METAL_V = 2406984   -- framegeneral/uiframemetalvertical2x    512x32
local METAL_H = 2406987   -- framegeneral/uiframemetalhorizontal2x  64x256
local INNER   = 1723831   -- framegeneral/uiframe                   128x128
local INNER_V = 1723832   -- framegeneral/uiframevertical           64x256
local INNER_H = 1723833   -- framegeneral/uiframehorizontal         256x128
local RED_BTN = 1536801   -- buttons/128redbutton                   512x2048
local RED_X   = 4698972   -- redbutton-exit-2x sheet                256x128
local ROCK    = 374155    -- framegeneral/ui-background-rock
local MARBLE  = 374154    -- framegeneral/ui-background-marble
-- the modern look's accent: soft bronze #DCA77F
function Looks.Accent()
    return 220 / 255, 167 / 255, 127 / 255
end

-- the modern look's font: Arial Narrow, which every client ships
local NARROW = "Fonts\\ARIALN.TTF"
function Looks.FontPath()
    return NARROW
end

-- a saved choice that's no longer a look (old "auto") falls back to the client's own art
function Looks.Resolve(choice)
    if choice == "eui" then return "modern" end
    if Looks.NAMES[choice] then return choice end
    return "forever"
end

-- ── palette for the list rows, rules and icon borders ─────────────────────────
local PALETTE = {
    forever  = { rowText = { 0.89, 0.83, 0.68 }, rowTextSel = { 1, 0.97, 0.85 }, sel = { 1, 0.82, 0 },
                 hover = { 1, 0.82, 0, 0.08 }, rule = { 0.79, 0.64, 0.36, 0.25 }, iconBorder = { 0.42, 0.39, 0.34, 1 } },
    blizzard = { rowText = { 0.92, 0.92, 0.92 }, rowTextSel = { 1, 1, 1 }, sel = { 1, 0.82, 0 },
                 hover = { 1, 1, 1, 0.07 }, rule = { 1, 0.82, 0, 0.2 }, iconBorder = { 0, 0, 0, 1 } },
    classic  = { rowText = { 1, 1, 1 }, rowTextSel = { 1, 0.82, 0 }, sel = { 1, 0.82, 0 },
                 hover = { 1, 0.82, 0, 0.1 }, rule = { 1, 0.82, 0, 0.3 }, iconBorder = { 0.3, 0.3, 0.3, 1 } },
    modern      = { rowText = { 0.82, 0.82, 0.82 }, rowTextSel = { 1, 1, 1 }, sel = "accent",
                 hover = { 1, 1, 1, 0.06 }, rule = "accent", iconBorder = { 0, 0, 0, 1 } },
}

function Looks.Palette()
    local p = PALETTE[Looks.current]
    if Looks.current ~= "modern" then return p end
    local r, g, b = Looks.Accent()
    p.sel  = { r, g, b }
    p.rule = { r, g, b, 0.5 }
    return p
end

-- ── registry ──────────────────────────────────────────────────────────────────
local skins, callbacks = {}, {}

local function safe(fn, look)
    local ok, err = pcall(fn, look)
    if not ok then geterrorhandler()(err) end
end

-- fn(look) restyles one widget; it runs now and on every look change
local function register(fn)
    skins[#skins + 1] = fn
    safe(fn, Looks.current)
end
Looks.Register = register

-- fn(look) runs after every widget has been restyled (re-render lists, move things)
function Looks.OnApply(fn) callbacks[#callbacks + 1] = fn end

-- ── small helpers ─────────────────────────────────────────────────────────────
local function sheet(tex, file, fw, fh, l, r, t, b, wrapH, wrapV)
    tex:SetTexture(file, wrapH, wrapV)
    tex:SetTexCoord(l / fw, r / fw, t / fh, b / fh)
end

local function holder(parent, levelOffset, template)
    local h = CreateFrame("Frame", nil, parent, template)
    h:SetAllPoints(parent)
    h:SetFrameLevel(parent:GetFrameLevel() + (levelOffset or 0))
    return h
end

local function tile(tex, file)
    tex:SetTexture(file, "REPEAT", "REPEAT")
    tex:SetHorizTile(true)
    tex:SetVertTile(true)
end

-- four 1px lines round `anchor`, drawn on `owner`
local function lines(owner, anchor, layer, r, g, b, a)
    local set = {}
    for i = 1, 4 do
        set[i] = owner:CreateTexture(nil, layer or "BORDER")
        set[i]:SetColorTexture(r, g, b, a)
    end
    set[1]:SetPoint("TOPLEFT", anchor, "TOPLEFT");         set[1]:SetPoint("TOPRIGHT", anchor, "TOPRIGHT");       set[1]:SetHeight(1)
    set[2]:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT");   set[2]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT"); set[2]:SetHeight(1)
    set[3]:SetPoint("TOPLEFT", anchor, "TOPLEFT");         set[3]:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT");   set[3]:SetWidth(1)
    set[4]:SetPoint("TOPRIGHT", anchor, "TOPRIGHT");       set[4]:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT"); set[4]:SetWidth(1)
    function set:SetColor(...) for i = 1, 4 do self[i]:SetColorTexture(...) end end
    function set:SetShown(shown) for i = 1, 4 do self[i]:SetShown(shown) end end
    return set
end
Looks.Lines = lines

local function setAlpha(list, a)
    for _, r in ipairs(list) do r:SetAlpha(a) end
end

-- the textures and art frames a template brought along (everything we fade)
local function collectArt(frame, keys)
    local list, seen = {}, {}
    local function add(r)
        if r and not seen[r] and r.SetAlpha then seen[r] = true; list[#list + 1] = r end
    end
    for _, r in ipairs({ frame:GetRegions() }) do
        if r:IsObjectType("Texture") then add(r) end
    end
    for _, k in ipairs(keys or {}) do
        local v = frame[k]
        if type(v) == "table" then add(v) end
    end
    return list
end

-- ── fonts ─────────────────────────────────────────────────────────────────────
-- the modern font at each template's size; gold "Normal" text turns white
local modernFonts = {}

local function modernFont(template)
    local obj = modernFonts[template]
    if not obj then
        obj = CreateFont(ADDON .. "Modern" .. template)
        obj:CopyFontObject(_G[template])
        if template:find("Normal") then obj:SetTextColor(1, 1, 1) end
        obj:SetShadowColor(0, 0, 0, 1)
        obj:SetShadowOffset(1, -1)
        modernFonts[template] = obj
    end
    local _, size = _G[template]:GetFont()
    obj:SetFont(Looks.FontPath(), size or 12, "")
    return obj
end

function Looks.Text(parent, template, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", template)
    register(function(look)
        fs:SetFontObject(look == "modern" and modernFont(template) or _G[template])
    end)
    return fs
end

-- ── close buttons ─────────────────────────────────────────────────────────────
local CLOSE = {}

CLOSE.modern = function(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    local bars = {}
    for i, deg in ipairs({ 45, -45 }) do
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetSize(size * 0.8, 1.5)
        t:SetPoint("CENTER")
        t:SetRotation(math.rad(deg))
        bars[i] = t
    end
    local function paint(hot)
        local r, g, bl = 1, 1, 1
        if hot then r, g, bl = Looks.Accent() end
        for _, t in ipairs(bars) do t:SetColorTexture(r, g, bl, hot and 1 or 0.7) end
    end
    b:SetScript("OnEnter", function() paint(true) end)
    b:SetScript("OnLeave", function() paint(false) end)
    paint(false)
    return b
end

CLOSE.blizzard = function(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b:SetNormalTexture(RED_X)
    b:GetNormalTexture():SetTexCoord(39 / 256, 75 / 256, 1 / 128, 39 / 128)
    b:SetPushedTexture(RED_X)
    b:GetPushedTexture():SetTexCoord(39 / 256, 75 / 256, 81 / 128, 119 / 128)
    b:SetHighlightTexture(RED_X, "ADD")
    b:GetHighlightTexture():SetTexCoord(39 / 256, 75 / 256, 1 / 128, 39 / 128)
    b:GetHighlightTexture():SetAlpha(0.35)
    return b
end

CLOSE.classic = function(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
    b:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
    return b
end

CLOSE.forever = function(parent, size)
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelCloseButton")
    if not ok or not b then b = CLOSE.classic(parent, size) end
    b:SetSize(size, size)
    return b
end

-- A close/remove button in every look: sizes per look, one shared click handler.
-- point = { "RIGHT", relativeTo, "RIGHT", x, y }
function Looks.Close(parent, sizes, point, onClick)
    local built = {}
    register(function(look)
        if not built[look] then
            local b = CLOSE[look](parent, sizes[look] or 20)
            b:SetPoint(unpack(point))
            b:SetScript("OnClick", function() onClick() end)
            built[look] = b
        end
        for k, b in pairs(built) do b:SetShown(k == look) end
    end)
end

-- ── windows ───────────────────────────────────────────────────────────────────
local WINDOW = {}

-- titles and portraits each look draws for itself; kept in step by SetTitle / SetPortrait
local function addTitle(frame, fs)
    frame.ccTitles[#frame.ccTitles + 1] = fs
    fs:SetText(frame.ccTitle or "")
end

local function addPortrait(frame, tex, square)
    frame.ccPortraits[#frame.ccPortraits + 1] = { tex = tex, square = square }
    if frame.ccPortrait then Looks.PaintPortrait(tex, frame.ccPortrait, square) end
end

function Looks.PaintPortrait(tex, file, square)
    if square then
        tex:SetTexture(file)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        return
    end
    tex:SetTexCoord(0, 1, 0, 1)
    if not pcall(SetPortraitToTexture, tex, file) then tex:SetTexture(file) end
end

function Looks.SetTitle(frame, text)
    frame.ccTitle = text
    for _, fs in ipairs(frame.ccTitles or {}) do fs:SetText(text) end
end

function Looks.SetPortrait(frame, file)
    frame.ccPortrait = file
    for _, p in ipairs(frame.ccPortraits or {}) do Looks.PaintPortrait(p.tex, file, p.square) end
end

-- modern: flat #111 shell, dark title
-- strip with the profession icon, centred white title, AdventureMap frame border, flat X
WINDOW.modern = function(frame, w, h, close)
    local bg = holder(frame, 0)
    local base = bg:CreateTexture(nil, "BACKGROUND", nil, -8)
    base:SetAllPoints()
    base:SetColorTexture(0.067, 0.067, 0.067, 0.97)
    local bar = bg:CreateTexture(nil, "BACKGROUND", nil, -5)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(25)
    bar:SetColorTexture(0, 0, 0, 0.5)
    local icon = bg:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("TOPLEFT", 6, -4)
    addPortrait(frame, icon, true)

    local top = holder(frame, 12)
    local edge = top:CreateTexture(nil, "OVERLAY", nil, 7)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("AdventureMap_TopBorder") then
        edge:SetAtlas("AdventureMap_TopBorder")
        edge:SetAllPoints()
    else
        edge:Hide()
        lines(top, top, "OVERLAY", 0.2, 0.2, 0.2, 1)
    end
    local title = Looks.Text(top, "GameFontNormal")
    title:SetPoint("TOP", 0, -6)
    addTitle(frame, title)
    local x = CLOSE.modern(top, 16)
    x:SetPoint("TOPRIGHT", -5, -4)
    x:SetScript("OnClick", close)
    return { bg, top }
end

-- Blizzard (shown as "Retail"): rock backdrop, title strip, no portrait (plain metal corner),
-- metal frame (75-unit corners, tiled edges), red X
WINDOW.blizzard = function(frame, w, h, close)
    local bg = holder(frame, 0)
    local fill = bg:CreateTexture(nil, "BACKGROUND", nil, -8)
    fill:SetPoint("TOPLEFT", 2, -21)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    fill:SetColorTexture(0.09, 0.09, 0.09, 1)
    local rock = bg:CreateTexture(nil, "BACKGROUND", nil, -7)
    rock:SetAllPoints(fill)
    tile(rock, ROCK)
    local titleBg = bg:CreateTexture(nil, "BACKGROUND", nil, -7)
    titleBg:SetPoint("TOPLEFT", 2, -3)
    titleBg:SetPoint("TOPRIGHT", -2, -3)
    titleBg:SetHeight(18)
    titleBg:SetTexture(INNER_H, "REPEAT", "CLAMP")
    titleBg:SetTexCoord(0, (w - 4) / 256, 76 / 128, 93 / 128)
    local top = holder(frame, 12)
    local function piece(l, r, t, b, pw, ph, point, x, y)
        local tex = top:CreateTexture(nil, "BORDER")
        sheet(tex, METAL, 512, 512, l, r, t, b)
        tex:SetSize(pw, ph)
        tex:SetPoint(point, frame, point, x, y)
        return tex
    end
    local tl = piece(1, 151, 1, 151, 75, 75, "TOPLEFT", -13, 16)
    local tr = piece(153, 303, 1, 151, 75, 75, "TOPRIGHT", 4, 16)
    local bl = piece(153, 217, 153, 217, 32, 32, "BOTTOMLEFT", -13, -3)
    local br = piece(219, 283, 153, 217, 32, 32, "BOTTOMRIGHT", 4, -3)
    -- edges repeat along their length: each strip spans its sheet's full width (or height)
    local topEdge = top:CreateTexture(nil, "BORDER")
    topEdge:SetTexture(METAL_H, "REPEAT", "CLAMP")
    topEdge:SetTexCoord(0, (w - 133) / 32, 1 / 256, 151 / 256)
    topEdge:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    topEdge:SetPoint("TOPRIGHT", tr, "TOPLEFT")
    topEdge:SetHeight(75)
    local bottomEdge = top:CreateTexture(nil, "BORDER")
    bottomEdge:SetTexture(METAL_H, "REPEAT", "CLAMP")
    bottomEdge:SetTexCoord(0, (w - 47) / 32, 153 / 256, 217 / 256)
    bottomEdge:SetPoint("BOTTOMLEFT", bl, "BOTTOMRIGHT")
    bottomEdge:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    bottomEdge:SetHeight(32)
    local leftEdge = top:CreateTexture(nil, "BORDER")
    leftEdge:SetTexture(METAL_V, "CLAMP", "REPEAT")
    leftEdge:SetTexCoord(1 / 512, 151 / 512, 0, (h - 88) / 16)
    leftEdge:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
    leftEdge:SetPoint("BOTTOMLEFT", bl, "TOPLEFT")
    leftEdge:SetWidth(75)
    local rightEdge = top:CreateTexture(nil, "BORDER")
    rightEdge:SetTexture(METAL_V, "CLAMP", "REPEAT")
    rightEdge:SetTexCoord(153 / 512, 303 / 512, 0, (h - 88) / 16)
    rightEdge:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT")
    rightEdge:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    rightEdge:SetWidth(75)

    local title = Looks.Text(top, "GameFontNormal")
    title:SetPoint("TOP", 0, -6)
    addTitle(frame, title)
    local x = CLOSE.blizzard(top, 22)
    x:SetPoint("TOPRIGHT", -1, 0)
    x:SetScript("OnClick", close)
    return { bg, top }
end

-- Classic: dark dialog backdrop, the gold-trimmed dialog border, header plate with the title
WINDOW.classic = function(frame, w, h, close)
    local bg = holder(frame, 0)
    local fill = bg:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", 11, -12)
    fill:SetPoint("BOTTOMRIGHT", -12, 11)
    tile(fill, "Interface\\DialogFrame\\UI-DialogBox-Background-Dark")

    local top = holder(frame, 12, "BackdropTemplate")
    top:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 32 })
    local plate = top:CreateTexture(nil, "ARTWORK")
    plate:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    plate:SetSize(300, 64)
    plate:SetPoint("TOP", 0, 12)
    local title = Looks.Text(top, "GameFontNormal")
    title:SetPoint("TOP", plate, "TOP", 0, -14)
    addTitle(frame, title)
    local x = CLOSE.classic(top, 32)
    x:SetPoint("TOPRIGHT", -5, -5)
    x:SetScript("OnClick", close)
    return { bg, top }
end

-- Call right after creating a window, before adding anything to it
function Looks.Window(frame, w, h, stockClose)
    local stock = collectArt(frame, { "NineSlice", "PortraitContainer", "TitleContainer", "TopTileStreaks", "Bg" })
    for _, r in ipairs({ frame:GetRegions() }) do
        if r:IsObjectType("FontString") then stock[#stock + 1] = r end   -- the template's title
    end
    frame.ccTitles, frame.ccPortraits = {}, {}
    local built = {}
    local close = function() frame:Hide() end
    register(function(look)
        local own = look ~= "forever"
        setAlpha(stock, own and 0 or 1)
        if stockClose then stockClose:SetShown(not own) end
        if own and not built[look] then built[look] = WINDOW[look](frame, w, h, close) end
        for k, parts in pairs(built) do
            for _, p in ipairs(parts) do p:SetShown(k == look) end
        end
    end)
end

-- ── insets (the recessed list and detail panes) ───────────────────────────────
local INSET = {}

INSET.modern = function(inset)
    local h = holder(inset, 0)
    local bg = h:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.04, 0.04, 0.85)
    lines(h, h, "BORDER", 0.2, 0.2, 0.2, 1)
    return h
end

-- retail InsetFrameTemplate: marble backdrop inside the thin inner frame (6px corners, 3px edges)
INSET.blizzard = function(inset)
    local h = holder(inset, 0)
    local bg = h:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    tile(bg, MARBLE)
    local shade = h:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetAllPoints(bg)
    shade:SetColorTexture(0, 0, 0, 0.45)
    local function corner(l, r, t, b, point)
        local tex = h:CreateTexture(nil, "BORDER")
        sheet(tex, INNER, 128, 128, l, r, t, b)
        tex:SetSize(6, 6)
        tex:SetPoint(point)
        return tex
    end
    local tl = corner(97, 103, 71, 77, "TOPLEFT")
    local tr = corner(105, 111, 71, 77, "TOPRIGHT")
    local bl = corner(81, 87, 71, 77, "BOTTOMLEFT")
    local br = corner(89, 95, 71, 77, "BOTTOMRIGHT")
    -- a 3px strip between two corners: a = { point, corner, relativePoint }
    local function edge(file, fw, fh, l, r, t, b, a, z, horizontal)
        local tex = h:CreateTexture(nil, "BORDER")
        sheet(tex, file, fw, fh, l, r, t, b)
        tex:SetPoint(unpack(a))
        tex:SetPoint(unpack(z))
        if horizontal then tex:SetHeight(3) else tex:SetWidth(3) end
    end
    edge(INNER_H, 256, 128, 0, 256, 116, 119, { "TOPLEFT", tl, "TOPRIGHT" }, { "TOPRIGHT", tr, "TOPLEFT" }, true)
    edge(INNER_H, 256, 128, 0, 256, 111, 114, { "BOTTOMLEFT", bl, "BOTTOMRIGHT" }, { "BOTTOMRIGHT", br, "BOTTOMLEFT" }, true)
    edge(INNER_V, 64, 256, 31, 34, 0, 256, { "TOPLEFT", tl, "BOTTOMLEFT" }, { "BOTTOMLEFT", bl, "TOPLEFT" }, false)
    edge(INNER_V, 64, 256, 36, 39, 0, 256, { "TOPRIGHT", tr, "BOTTOMRIGHT" }, { "BOTTOMRIGHT", br, "TOPRIGHT" }, false)
    return h
end

INSET.classic = function(inset)
    local h = holder(inset, 0, "BackdropTemplate")
    h:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    h:SetBackdropColor(0, 0, 0, 0.6)
    h:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    return h
end

-- extra = our own textures that belong to the stock look (the inset's shade)
function Looks.Inset(inset, extra)
    local stock = collectArt(inset, { "NineSlice" })
    for _, r in ipairs(extra or {}) do stock[#stock + 1] = r end
    local built = {}
    register(function(look)
        setAlpha(stock, look == "forever" and 1 or 0)
        if look ~= "forever" and not built[look] then built[look] = INSET[look](inset) end
        for k, h in pairs(built) do h:SetShown(k == look) end
    end)
end

-- ── panel buttons ─────────────────────────────────────────────────────────────
-- 128redbutton coordinates per state: left, centre, right
local RED = {
    normal   = { { 391, 505, 911, 1039 },  { 0, 64, 1, 129 },   { 1, 293, 521, 649 } },
    pushed   = { { 391, 505, 1171, 1299 }, { 0, 64, 261, 389 }, { 1, 293, 781, 909 } },
    disabled = { { 391, 505, 1041, 1169 }, { 0, 64, 131, 259 }, { 1, 293, 651, 779 } },
}
local CLASSIC_FILE = { normal = "Up", pushed = "Down", disabled = "Disabled" }

function Looks.Button(btn)
    local stock = {}
    for _, k in ipairs({ "Left", "Middle", "Right", "Center" }) do
        if type(btn[k]) == "table" then stock[#stock + 1] = btn[k] end
    end
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        local t = btn[getter] and btn[getter](btn)
        if t then stock[#stock + 1] = t end
    end
    local fontsStock = { btn:GetNormalFontObject(), btn:GetHighlightFontObject(), btn:GetDisabledFontObject() }

    local left  = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
    local mid   = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
    local right = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
    left:SetPoint("TOPLEFT");   left:SetPoint("BOTTOMLEFT")
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT")
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
    mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    local fill = btn:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetAllPoints()
    local border = lines(btn, btn, "BORDER", 0.2, 0.2, 0.2, 1)
    local glow = btn:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()

    local down = false
    local function paint()
        local look = Looks.current
        local state = not btn:IsEnabled() and "disabled" or (down and "pushed" or "normal")
        local threePart = look == "classic" or look == "blizzard"
        left:SetShown(threePart); mid:SetShown(threePart); right:SetShown(threePart)
        fill:SetShown(look == "modern"); border:SetShown(look == "modern")
        glow:SetShown(look ~= "forever")
        if look == "classic" then
            local file = "Interface\\Buttons\\UI-Panel-Button-" .. CLASSIC_FILE[state]
            left:SetTexture(file);  left:SetTexCoord(0, 0.09375, 0, 0.6875);       left:SetWidth(12)
            mid:SetTexture(file);   mid:SetTexCoord(0.09375, 0.53125, 0, 0.6875)
            right:SetTexture(file); right:SetTexCoord(0.53125, 0.625, 0, 0.6875);  right:SetWidth(12)
            glow:SetTexture("Interface\\Buttons\\UI-Panel-Button-Highlight")
            glow:SetTexCoord(0, 0.625, 0, 0.6875)
            glow:SetBlendMode("ADD")
        elseif look == "blizzard" then
            local c, bh = RED[state], btn:GetHeight()
            sheet(left, RED_BTN, 512, 2048, unpack(c[1]));  left:SetWidth(114 * bh / 128)
            sheet(mid, RED_BTN, 512, 2048, unpack(c[2]))
            sheet(right, RED_BTN, 512, 2048, unpack(c[3])); right:SetWidth(292 * bh / 128)
            sheet(glow, RED_BTN, 512, 2048, 1, 442, 391, 519)
            glow:SetBlendMode("ADD")
        elseif look == "modern" then
            fill:SetColorTexture(0.08, 0.08, 0.08, 0.92)
            glow:SetTexCoord(0, 1, 0, 1)
            glow:SetColorTexture(1, 1, 1, 0.1)
            glow:SetBlendMode("BLEND")
        end
    end
    btn:HookScript("OnMouseDown", function() if btn:IsEnabled() then down = true; paint() end end)
    btn:HookScript("OnMouseUp", function() down = false; paint() end)
    btn:HookScript("OnHide", function() down = false end)
    btn:HookScript("OnEnable", paint)
    btn:HookScript("OnDisable", paint)

    register(function(look)
        setAlpha(stock, look == "forever" and 1 or 0)
        if look == "modern" then
            btn:SetNormalFontObject(modernFont("GameFontHighlight"))
            btn:SetHighlightFontObject(modernFont("GameFontHighlight"))
            btn:SetDisabledFontObject(modernFont("GameFontDisable"))
        else
            if fontsStock[1] then btn:SetNormalFontObject(fontsStock[1]) end
            if fontsStock[2] then btn:SetHighlightFontObject(fontsStock[2]) end
            if fontsStock[3] then btn:SetDisabledFontObject(fontsStock[3]) end
        end
        paint()
    end)
end

-- ── edit boxes ────────────────────────────────────────────────────────────────
-- modern only: a near-black box with a border; the other looks keep the template art
function Looks.EditBox(eb)
    local stock, name = {}, eb:GetName()
    for _, k in ipairs({ "Left", "Middle", "Mid", "Right" }) do
        local t = eb[k] or (name and _G[name .. k])
        if type(t) == "table" then stock[#stock + 1] = t end
    end
    -- drawn on the box itself so its text stays on top
    local bg = eb:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", -5, 0)
    bg:SetPoint("BOTTOMRIGHT", 0, 0)
    bg:SetColorTexture(0.02, 0.02, 0.02, 0.9)
    local border = lines(eb, bg, "BACKGROUND", 0.2, 0.2, 0.2, 1)
    register(function(look)
        setAlpha(stock, look == "modern" and 0 or 1)
        bg:SetShown(look == "modern")
        border:SetShown(look == "modern")
    end)
end

-- ── scroll bars ───────────────────────────────────────────────────────────────
-- modern only: arrows and track faded, a thin white thumb strip
function Looks.ScrollFrame(scroll)
    local name = scroll:GetName()
    local sb = scroll.ScrollBar or (name and _G[name .. "ScrollBar"])
    if not sb then return end
    local sbName = sb:GetName()
    local stock = collectArt(sb)
    for _, k in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
        local b = sb[k] or (sbName and _G[sbName .. k])
        if b then stock[#stock + 1] = b end
    end
    local thumb = sb.GetThumbTexture and sb:GetThumbTexture()
    local track = sb:CreateTexture(nil, "BACKGROUND")
    track:SetWidth(4)
    track:SetPoint("TOP")
    track:SetPoint("BOTTOM")
    track:SetColorTexture(1, 1, 1, 0.05)
    local strip
    if thumb then
        strip = sb:CreateTexture(nil, "OVERLAY")
        strip:SetWidth(4)
        strip:SetPoint("TOP", thumb, "TOP", 0, -4)
        strip:SetPoint("BOTTOM", thumb, "BOTTOM", 0, 4)
        strip:SetColorTexture(1, 1, 1, 0.3)
    end
    register(function(look)
        local own = look == "modern"
        setAlpha(stock, own and 0 or 1)
        track:SetShown(own)
        if strip then strip:SetShown(own) end
    end)
end

-- ── item icons ────────────────────────────────────────────────────────────────
function Looks.Icon(parent, size)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = parent:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
    register(function() border:SetColorTexture(unpack(Looks.Palette().iconBorder)) end)
    return icon
end

-- ── switching ─────────────────────────────────────────────────────────────────
function Looks.Apply(look)
    if not Looks.NAMES[look] then look = "forever" end
    Looks.current = look
    for template, obj in pairs(modernFonts) do
        local _, size = _G[template]:GetFont()
        obj:SetFont(Looks.FontPath(), size or 12, "")
    end
    for _, fn in ipairs(skins) do safe(fn, look) end
    for _, fn in ipairs(callbacks) do safe(fn, look) end
end
