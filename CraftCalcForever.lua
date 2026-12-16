-- CraftCalcForever: standalone crafting raw-material calculator for WoW: Forever.
-- Uses embedded Forever recipe data — no profession needs to be open.
-- The window mirrors classiccraft.app and the game's own profession window: profession tabs,
-- a recipe list grouped under red category bars, and a detail pane with reagents and raw materials.
-- Four looks (Modern, WoW Forever, Retail, Classic) live in CraftCalcForever_Looks.lua.
-- Toggle with /ccf, /cc or /craftcalc; /ccf theme <name> switches the look

local ADDON, ns = ...
local Looks = ns.Looks

-- Forever runs on the modern client; prefer C_Item, fall back to the old globals
local GetItemInfo  = (C_Item and C_Item.GetItemInfo)  or GetItemInfo
local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount

local PROF_ICONS = {
    ["Alchemy"]        = "Interface/Icons/Trade_Alchemy",
    ["Blacksmithing"]  = "Interface/Icons/Trade_BlackSmithing",
    ["Cooking"]        = "Interface/Icons/INV_Misc_Food_15",
    ["Enchanting"]     = "Interface/Icons/Trade_Engraving",
    ["Engineering"]    = "Interface/Icons/Trade_Engineering",
    ["First Aid"]      = "Interface/Icons/Spell_Holy_SealOfSacrifice",
    ["Fishing"]        = "Interface/Icons/Trade_Fishing",
    ["Herbalism"]      = "Interface/Icons/Trade_Herbalism",
    ["Leatherworking"] = "Interface/Icons/INV_Misc_ArmorKit_17",
    ["Mining"]         = "Interface/Icons/Trade_Mining",
    ["Skinning"]       = "Interface/Icons/INV_Misc_Pelt_Wolf_01",
    ["Tailoring"]      = "Interface/Icons/Trade_Tailoring",
}
local CART_ICON     = "Interface/Icons/INV_Misc_Bag_10"
local FALLBACK_ICON = "Interface/Icons/INV_Misc_QuestionMark"

-- ── runtime state ─────────────────────────────────────────────────────────────
local recipeByOutputId = {}   -- first recipe per output item, used when flattening sub-crafts
local recipeBySpell    = {}
local recipesByProf    = {}   -- prof name -> recipes sorted by skill (high first), then name
local profList         = {}   -- { name, count } sorted by name
local dataReady        = false
local currentProf      = nil
local currentRecipe    = nil
local currentQty       = 1
local searchQuery      = ""
local cart             = {}   -- array of {spellId, qty, name, prof}
local DB
local aceDB
local activeProfile

local DB_DEFAULTS = {
    profile = {
        bank = {},
        cart = {},
        collapsed = {},
        deconstructed = true,
        lists = {},
        profs = {},
        theme = "forever",
    },
}

-- ── forward declarations ──────────────────────────────────────────────────────
local renderCart, renderCartMats, updateCartBtn, renderList, renderDetail, selectProfession

-- ── data init ─────────────────────────────────────────────────────────────────
local function initData()
    if dataReady then return end
    local cats = CraftCalcForeverCategories or {}
    for _, r in ipairs(CraftCalcForeverRecipes) do
        local cat    = cats[r[7]] or { "Miscellaneous", 1e6 }
        local levels = r[8] or {}
        local recipe = {
            outputId = r[1],
            makes    = r[2],
            prof     = r[3],
            name     = r[4],
            namelow  = r[4]:lower(),
            reagents = r[5],
            spellId  = r[6],
            cat      = cat[1],
            catOrder = cat[2],
            levels   = levels,
            -- same key the site sorts by: learn level, else the yellow level
            skill    = (levels[1] and levels[1] > 0) and levels[1] or (levels[2] or 0),
            flags    = r[9] or 0,   -- 1 = taught by a recipe item, 2 = has a cooldown
        }
        recipeBySpell[recipe.spellId] = recipe
        if not recipeByOutputId[recipe.outputId] then
            recipeByOutputId[recipe.outputId] = recipe
        end
        local list = recipesByProf[recipe.prof]
        if not list then
            list = {}
            recipesByProf[recipe.prof] = list
            profList[#profList + 1] = { name = recipe.prof }
        end
        list[#list + 1] = recipe
    end
    for _, list in pairs(recipesByProf) do
        table.sort(list, function(a, b)
            if a.skill ~= b.skill then return a.skill > b.skill end
            return a.namelow < b.namelow
        end)
    end
    for _, p in ipairs(profList) do p.count = #recipesByProf[p.name] end
    table.sort(profList, function(a, b) return a.name < b.name end)
    dataReady = true
end

-- ── helpers ───────────────────────────────────────────────────────────────────
local function getItemName(id)
    local d = CraftCalcForeverItems[id]
    if d and d[1] ~= "" then return d[1] end
    return GetItemInfo(id) or ("Item #" .. id)
end

local function getItemIcon(id)
    local d = CraftCalcForeverItems[id]
    if d and d[2] ~= "" then return "Interface/Icons/" .. d[2] end
    local _, _, _, _, _, _, _, _, _, tex = GetItemInfo(id)
    return tex or FALLBACK_ICON
end

local QUALITY_FALLBACK = {
    [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 },
    [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 },
}

local function qualityRGB(itemId)
    local d = CraftCalcForeverItems[itemId]
    local q = d and d[4] or 1
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c and c.r then return c.r, c.g, c.b end
    c = QUALITY_FALLBACK[q] or QUALITY_FALLBACK[1]
    return c[1], c[2], c[3]
end

local function isRawMat(itemId, recipeName)
    if recipeName:sub(1, 9) == "Transmute" then return true end
    if getItemName(itemId):sub(1, 8) == "Mote of " then return true end
    local d = CraftCalcForeverItems[itemId]
    if d and d[3] then return true end  -- gathered, disenchanted or a conversion pair; don't expand
    return false
end

local function showRecipeTooltip(owner, outputId)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if outputId > 0 then
        GameTooltip:SetHyperlink("item:" .. outputId)
    else
        GameTooltip:SetSpellByID(-outputId)
    end
    GameTooltip:Show()
end

local function hideTooltip() GameTooltip:Hide() end

-- ── bags + bank ──────────────────────────────────────────────────────────────
-- The bank can only be read while it is open, so each visit saves a per-character
-- snapshot of the bank counts for every item the calculator knows about.
local bankOpen = false
local charKey
local function bankSnapshot()
    local db = DB
    if not (db and charKey) then return nil end
    if type(db.bank) ~= "table" then db.bank = {} end
    return db.bank[charKey]
end

local function scanBank()
    if not (DB and charKey) then return end
    local snap = {}
    for id in pairs(CraftCalcForeverItems) do
        if id > 0 then
            local n = (GetItemCount(id, true) or 0) - (GetItemCount(id) or 0)
            if n > 0 then snap[id] = n end
        end
    end
    if type(DB.bank) ~= "table" then DB.bank = {} end
    DB.bank[charKey] = snap
end

-- items in bags plus the bank (live while it is open, the last snapshot otherwise)
local function countHave(id)
    local bags = GetItemCount(id) or 0
    if bankOpen then return GetItemCount(id, true) or bags end
    local snap = bankSnapshot()
    local banked = snap and snap[id] or 0
    -- the client may also know the bank count on its own; take whichever is higher
    return math.max(bags + banked, GetItemCount(id, true) or 0)
end

-- ── pricing ──────────────────────────────────────────────────────────────────
-- Reagents NPCs keep in stock (vials, thread, flux...) use the vendor price, never the AH
local function vendorPrice(itemId)
    local d = CraftCalcForeverItems[itemId]
    local p = d and d[5]
    if p and p > 0 then return p end
    return nil
end

local function hasAHAddon()
    return TSM_API ~= nil or (Auctionator and Auctionator.API and Auctionator.API.v1) ~= nil
end

-- returns price in copper, and true when it is a vendor price
local function getPrice(itemId)
    local v = vendorPrice(itemId)
    if v then return v, true end
    if TSM_API then
        local s = "i:" .. itemId
        local ok, p = pcall(TSM_API.GetCustomPriceValue, "DBMarket",    s)
        if ok and p and p > 0 then return p end
        ok, p = pcall(TSM_API.GetCustomPriceValue,    "DBMinBuyout",    s)
        if ok and p and p > 0 then return p end
    end
    if Auctionator and Auctionator.API and Auctionator.API.v1 then
        local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ADDON, itemId)
        if ok and p and p > 0 then return p end
    end
    return nil
end

-- Current AH price for a crafted item. Deliberately excludes vendor prices.
local function getAuctionPrice(itemId)
    if not itemId or itemId <= 0 then return nil end
    if TSM_API then
        local s = "i:" .. itemId
        local ok, p = pcall(TSM_API.GetCustomPriceValue, "DBMarket", s)
        if ok and p and p > 0 then return p end
        ok, p = pcall(TSM_API.GetCustomPriceValue, "DBMinBuyout", s)
        if ok and p and p > 0 then return p end
    end
    if Auctionator and Auctionator.API and Auctionator.API.v1 then
        local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ADDON, itemId)
        if ok and p and p > 0 then return p end
    end
    return nil
end

local function formatPrice(copper)
    if not copper or copper <= 0 then return nil end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts+1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 or (g > 0 and c >= 0) then parts[#parts+1] = "|cffc0c0c0" .. s .. "s|r" end
    if g == 0 and s == 0 then parts[#parts+1] = "|cffb87333" .. c .. "c|r" end
    return table.concat(parts, " ")
end

local function flatten(itemId, qty, stack, out)
    local recipe = recipeByOutputId[itemId]
    if not recipe or stack[itemId] or isRawMat(itemId, recipe.name) then
        out[itemId] = (out[itemId] or 0) + qty
        return
    end
    local batches = math.ceil(qty / recipe.makes)
    stack[itemId] = true
    for _, r in ipairs(recipe.reagents) do
        flatten(r[1], r[2] * batches, stack, out)
    end
    stack[itemId] = nil
end

-- Deconstructed toggle (same as the site). On (default): crafted reagents are broken down
-- into raw materials. Off: the recipe's own reagents, sub-crafted items left whole.
local function isDeconstructed()
    return not (DB and DB.deconstructed == false)
end

local function addRecipeMats(recipe, batches, totals)
    local decon = isDeconstructed()
    for _, rg in ipairs(recipe.reagents) do
        if decon then
            flatten(rg[1], rg[2] * batches, { [recipe.outputId] = true }, totals)
        else
            totals[rg[1]] = (totals[rg[1]] or 0) + rg[2] * batches
        end
    end
end

local function getCartMatTotals()
    local totals = {}
    for _, item in ipairs(cart) do
        local recipe = recipeBySpell[item.spellId]
        if recipe then
            addRecipeMats(recipe, math.ceil(item.qty / recipe.makes), totals)
        end
    end
    return totals
end

-- ── frame constants ───────────────────────────────────────────────────────────
local FW, FH          = 720, 540
local LIST_W          = 280
local INSET_TOP       = -62
local INSET_BOTTOM    = 36
local DETAIL_W        = FW - LIST_W - 32
local LIST_CONTENT_W  = LIST_W - 34
local BODY_W          = DETAIL_W - 36
local HEADER_H        = 20
local ROW_H           = 18
local REAG_ROW_H      = 26
local MAT_ROW_H       = 20
local CW, CH          = 400, 520
local CART_ROW_H      = 22

local GOLD   = { 1, 0.82, 0 }
local BRONZE = { 0.79, 0.64, 0.36 }

-- ── frame building blocks ─────────────────────────────────────────────────────
-- The game's own frame (stone-and-leather border, round portrait, title bar, close button).
-- Falls back to a dialog backdrop if the template is missing from this client.
-- The other looks draw their own chrome over it (Looks.Window).
local function makeWindow(name, w, h)
    local ok, frame = pcall(CreateFrame, "Frame", name, UIParent, "PortraitFrameTemplate")
    local close = ok and frame and frame.CloseButton
    if not ok or not frame then
        frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
        frame:SetBackdrop({
            bgFile   = "Interface/DialogFrame/UI-DialogBox-Background-Dark",
            edgeFile = "Interface/DialogFrame/UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
        frame.fallbackTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.fallbackTitle:SetPoint("TOP", frame, "TOP", 0, -14)
        frame.fallbackPortrait = frame:CreateTexture(nil, "OVERLAY")
        frame.fallbackPortrait:SetSize(54, 54)
        frame.fallbackPortrait:SetPoint("TOPLEFT", frame, "TOPLEFT", -8, 8)
        close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    end
    frame:SetSize(w, h)
    Looks.Window(frame, w, h, close)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, name) end   -- Escape closes it
    return frame
end

local function setWindowTitle(frame, text)
    if frame.fallbackTitle then frame.fallbackTitle:SetText(text)
    elseif frame.SetTitle then frame:SetTitle(text)
    elseif frame.TitleText then frame.TitleText:SetText(text) end
    Looks.SetTitle(frame, text)
end

local function setWindowPortrait(frame, tex)
    if frame.fallbackPortrait then
        SetPortraitToTexture(frame.fallbackPortrait, tex)
    elseif frame.SetPortraitToAsset then
        frame:SetPortraitToAsset(tex)
    elseif type(frame.PortraitContainer) == "table" and frame.PortraitContainer.portrait then
        SetPortraitToTexture(frame.PortraitContainer.portrait, tex)
    elseif frame.portrait then
        SetPortraitToTexture(frame.portrait, tex)
    end
    Looks.SetPortrait(frame, tex)
end

-- Recessed dark panel, like the game's list and detail panes
local function makeInset(parent)
    local ok, inset = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
    if not ok or not inset then
        inset = CreateFrame("Frame", nil, parent, "BackdropTemplate")
        inset:SetBackdrop({
            bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        inset:SetBackdropColor(0.04, 0.03, 0.02, 0.9)
        inset:SetBackdropBorderColor(BRONZE[1], BRONZE[2], BRONZE[3], 0.8)
    end
    local shade = inset:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetPoint("TOPLEFT", 3, -3)
    shade:SetPoint("BOTTOMRIGHT", -3, 3)
    shade:SetColorTexture(0.03, 0.02, 0.015, 0.75)
    Looks.Inset(inset)
    return inset
end

-- vertical gradient, tolerating both the modern (ColorMixin) and the old (r,g,b) signatures
local function setGradient(tex, top, bottom)
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and pcall(tex.SetGradient, tex, "VERTICAL",
            CreateColor(bottom[1], bottom[2], bottom[3], 1), CreateColor(top[1], top[2], top[3], 1)) then
        return
    end
    if not pcall(tex.SetGradient, tex, "VERTICAL", bottom[1], bottom[2], bottom[3], top[1], top[2], top[3]) then
        tex:SetColorTexture(top[1], top[2], top[3], 1)
    end
end

local function makeLine(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer)
    t:SetHeight(1)
    t:SetColorTexture(r, g, b, a)
    return t
end

local makeIcon = Looks.Icon
local makeText = Looks.Text

-- ── main frame ────────────────────────────────────────────────────────────────
local f = makeWindow("CraftCalcForeverFrame", FW, FH)
f:SetPoint("CENTER")
setWindowTitle(f, "CraftCalc: Forever")
setWindowPortrait(f, PROF_ICONS["Blacksmithing"])
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local pt, _, rpt, x, y = self:GetPoint()
    DB = DB or {}
    DB.pos = { pt, rpt, x, y }
end)

-- search box (the template brings its own magnifier, hint and clear button)
local okSearch, searchBox = pcall(CreateFrame, "EditBox", "CraftCalcForeverSearch", f, "SearchBoxTemplate")
local searchHint
if not okSearch or not searchBox then
    searchBox = CreateFrame("EditBox", "CraftCalcForeverSearch", f, "InputBoxTemplate")
    searchBox:SetFontObject(ChatFontNormal)
    searchHint = makeText(searchBox, "GameFontDisable")
    searchHint:SetPoint("LEFT", searchBox, "LEFT", 4, 0)
    searchHint:SetText(SEARCH or "Search")
end
searchBox:SetHeight(20)   -- placed per look (layoutForLook): the round portraits sit top left
searchBox:SetAutoFocus(false)
searchBox:SetMaxLetters(64)
Looks.EditBox(searchBox)

local countText = makeText(f, "GameFontDisableSmall")
countText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -40)

-- recipe list pane
local listInset = makeInset(f)
listInset:SetPoint("TOPLEFT", f, "TOPLEFT", 10, INSET_TOP)
listInset:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, INSET_BOTTOM)
listInset:SetWidth(LIST_W)

local listScroll = CreateFrame("ScrollFrame", "CraftCalcForeverListScroll", listInset, "UIPanelScrollFrameTemplate")
listScroll:SetPoint("TOPLEFT", listInset, "TOPLEFT", 6, -6)
listScroll:SetPoint("BOTTOMRIGHT", listInset, "BOTTOMRIGHT", -26, 6)

local listContent = CreateFrame("Frame", nil, listScroll)
listContent:SetSize(LIST_CONTENT_W, 1)
Looks.ScrollFrame(listScroll)
listScroll:SetScrollChild(listContent)

local listEmpty = makeText(listInset, "GameFontDisable")
listEmpty:SetPoint("TOP", listInset, "TOP", 0, -40)
listEmpty:SetText("No recipes match")
listEmpty:Hide()

-- detail pane
local detailInset = makeInset(f)
detailInset:SetPoint("TOPLEFT", listInset, "TOPRIGHT", 8, 0)
detailInset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, INSET_BOTTOM)

-- faded profession art behind the recipe, like the game's backdrop illustration
local detailArt = detailInset:CreateTexture(nil, "BACKGROUND", nil, 2)
detailArt:SetSize(200, 200)
detailArt:SetPoint("BOTTOMRIGHT", detailInset, "BOTTOMRIGHT", -16, 16)
detailArt:SetDesaturated(true)
detailArt:SetAlpha(0.07)

local detailIcon = detailInset:CreateTexture(nil, "ARTWORK")
detailIcon:SetSize(44, 44)
detailIcon:SetPoint("TOPLEFT", detailInset, "TOPLEFT", 16, -14)

-- item icons are square, so the recipe's icon gets a square 1px gold frame in every look
local detailIconSquare = detailInset:CreateTexture(nil, "BORDER")
detailIconSquare:SetPoint("TOPLEFT", detailIcon, "TOPLEFT", -1, 1)
detailIconSquare:SetPoint("BOTTOMRIGHT", detailIcon, "BOTTOMRIGHT", 1, -1)
detailIconSquare:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
detailIconSquare:Hide()

local detailName = makeText(detailInset, "GameFontNormalLarge")
detailName:SetPoint("TOPLEFT", detailIcon, "TOPRIGHT", 14, -2)
detailName:SetPoint("RIGHT", detailInset, "RIGHT", -16, 0)
detailName:SetJustifyH("LEFT")
detailName:SetWordWrap(false)

local detailMeta = makeText(detailInset, "GameFontDisableSmall")
detailMeta:SetPoint("TOPLEFT", detailName, "BOTTOMLEFT", 0, -4)
detailMeta:SetJustifyH("LEFT")

local detailLevels = makeText(detailInset, "GameFontNormalSmall")
detailLevels:SetPoint("LEFT", detailMeta, "RIGHT", 10, 0)

-- hover the name for the item tooltip
local detailHover = CreateFrame("Button", nil, detailInset)
detailHover:SetPoint("TOPLEFT", detailIcon, "TOPLEFT")
detailHover:SetPoint("BOTTOMRIGHT", detailMeta, "BOTTOMRIGHT", 0, -2)
detailHover:SetScript("OnEnter", function(self)
    if currentRecipe then showRecipeTooltip(self, currentRecipe.outputId) end
end)
detailHover:SetScript("OnLeave", hideTooltip)

local detailEmpty = makeText(detailInset, "GameFontDisable")
detailEmpty:SetPoint("CENTER")
detailEmpty:SetText("Select a recipe")

local bodyScroll = CreateFrame("ScrollFrame", "CraftCalcForeverMatScroll", detailInset, "UIPanelScrollFrameTemplate")
bodyScroll:SetPoint("TOPLEFT", detailInset, "TOPLEFT", 10, -72)
bodyScroll:SetPoint("BOTTOMRIGHT", detailInset, "BOTTOMRIGHT", -26, 6)

local body = CreateFrame("Frame", nil, bodyScroll)
body:SetSize(BODY_W, 1)
Looks.ScrollFrame(bodyScroll)
bodyScroll:SetScrollChild(body)

local ruleLines = {}   -- recoloured per look

local function makeSectionHeader(parent, text)
    local h = makeText(parent, "GameFontNormal")
    h:SetText(text)
    local line = makeLine(parent, "ARTWORK", BRONZE[1], BRONZE[2], BRONZE[3], 0.25)
    ruleLines[#ruleLines + 1] = line
    line:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -3)
    line:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
    return h
end

local reagHdr = makeSectionHeader(body, "Reagents:")
local rawHdr  = makeSectionHeader(body, "Raw materials:")

-- "Deconstructed" checkbox next to a materials header; the header reads onText / offText
local deconChecks = {}
local function syncDeconChecks()
    local on = isDeconstructed()
    for _, d in ipairs(deconChecks) do
        d.cb:SetChecked(on)
        d.hdr:SetText(on and d.onText or d.offText)
    end
end
local function makeDeconCheck(parent, hdr, onText, offText)
    local ok, cb = pcall(CreateFrame, "CheckButton", nil, parent, "UICheckButtonTemplate")
    if not ok then cb = CreateFrame("CheckButton", nil, parent) end
    cb:SetSize(20, 20)
    cb:SetPoint("LEFT", hdr, "RIGHT", 6, 0)
    local lbl = makeText(parent, "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 1, 0)
    lbl:SetText("Deconstructed")
    if cb.SetHitRectInsets then cb:SetHitRectInsets(0, -80, 0, 0) end   -- label is clickable too
    cb:SetScript("OnClick", function(self)
        DB = DB or {}
        DB.deconstructed = self:GetChecked() and true or false
        syncDeconChecks()
        if currentRecipe then renderDetail() end
        if CraftCalcForeverCartFrame and CraftCalcForeverCartFrame:IsShown() then renderCartMats() end
    end)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Deconstructed")
        GameTooltip:AddLine("On: break crafted reagents down into raw materials.", 1, 1, 1, true)
        GameTooltip:AddLine("Off: show the reagents as the recipe lists them.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    deconChecks[#deconChecks + 1] = { cb = cb, hdr = hdr, onText = onText, offText = offText }
    syncDeconChecks()
end
makeDeconCheck(body, rawHdr, "Raw materials:", "Materials:")

-- "AH Cost" and "Have/Need" over the material rows' columns; rowsRight = the frame whose
-- right edge the rows end at, rowsInset = how far inside it they end
local function makeColumnLabels(parent, anchor, rowsRight, rowsInset)
    rowsRight, rowsInset = rowsRight or parent, rowsInset or 0
    local cost = makeText(parent, "GameFontDisableSmall")
    cost:SetPoint("BOTTOM", anchor, "BOTTOM", 0, 0)
    cost:SetPoint("RIGHT", rowsRight, "RIGHT", -(78 + rowsInset), 0)
    cost:SetText("Cost")
    local counts = makeText(parent, "GameFontDisableSmall")
    counts:SetPoint("BOTTOM", anchor, "BOTTOM", 0, 0)
    counts:SetPoint("RIGHT", rowsRight, "RIGHT", -(4 + rowsInset), 0)
    counts:SetText("Have/Need")
end
makeColumnLabels(body, rawHdr)

-- bottom bar: cart, total cost, quantity, add to cart
local cartBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
cartBtn:SetSize(96, 22)
cartBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
cartBtn:SetText("Cart (0)")
Looks.Button(cartBtn)

-- opens the skill-up planner (CraftCalcForever_Leveling.lua)
local levelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
levelBtn:SetSize(84, 22)
levelBtn:SetPoint("LEFT", cartBtn, "RIGHT", 6, 0)
levelBtn:SetText("Level Up")
Looks.Button(levelBtn)
levelBtn:SetScript("OnClick", function() if ns.OpenLeveling then ns.OpenLeveling() end end)
levelBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Level Up")
    GameTooltip:AddLine("Cheapest way from your skill to a target skill; fills the cart with it.", 1, 1, 1, true)
    GameTooltip:Show()
end)
levelBtn:SetScript("OnLeave", hideTooltip)

local totalCostLabel = makeText(f, "GameFontNormalSmall")
totalCostLabel:SetPoint("LEFT", levelBtn, "RIGHT", 12, 0)
totalCostLabel:SetJustifyH("LEFT")

local addToCartBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
addToCartBtn:SetSize(110, 22)
addToCartBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 8)
addToCartBtn:SetText("Add to Cart")
addToCartBtn:Disable()
Looks.Button(addToCartBtn)

local qtyNext = CreateFrame("Button", nil, f)
qtyNext:SetSize(24, 24)
qtyNext:SetPoint("RIGHT", addToCartBtn, "LEFT", -12, 0)
qtyNext:SetNormalTexture("Interface/Buttons/UI-SpellbookIcon-NextPage-Up")
qtyNext:SetPushedTexture("Interface/Buttons/UI-SpellbookIcon-NextPage-Down")
qtyNext:SetHighlightTexture("Interface/Buttons/UI-Common-MouseHilight", "ADD")

local qtyBox = CreateFrame("EditBox", "CraftCalcForeverQty", f, "InputBoxTemplate")
qtyBox:SetSize(34, 20)
qtyBox:SetPoint("RIGHT", qtyNext, "LEFT", -2, 0)
qtyBox:SetAutoFocus(false)
qtyBox:SetNumeric(true)
qtyBox:SetMaxLetters(4)
qtyBox:SetJustifyH("CENTER")
qtyBox:SetText("1")
Looks.EditBox(qtyBox)

local qtyPrev = CreateFrame("Button", nil, f)
qtyPrev:SetSize(24, 24)
qtyPrev:SetPoint("RIGHT", qtyBox, "LEFT", -6, 0)
qtyPrev:SetNormalTexture("Interface/Buttons/UI-SpellbookIcon-PrevPage-Up")
qtyPrev:SetPushedTexture("Interface/Buttons/UI-SpellbookIcon-PrevPage-Down")
qtyPrev:SetHighlightTexture("Interface/Buttons/UI-Common-MouseHilight", "ADD")

-- the modern look draws the page arrows as plain chevrons on a flat square
local function skinArrow(btn, glyph)
    local stock = { btn:GetNormalTexture(), btn:GetPushedTexture(), btn:GetHighlightTexture() }
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    bg:SetColorTexture(0.08, 0.08, 0.08, 0.92)
    local border = Looks.Lines(btn, bg, "BORDER", 0.2, 0.2, 0.2, 1)
    local hover = btn:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(bg)
    hover:SetColorTexture(1, 1, 1, 0.1)
    local label = makeText(btn, "GameFontHighlight")
    label:SetPoint("CENTER", 0, 1)
    label:SetText(glyph)
    Looks.Register(function(look)
        local own = look == "modern"
        for _, t in ipairs(stock) do t:SetAlpha(own and 0 or 1) end
        bg:SetShown(own); border:SetShown(own); hover:SetShown(own); label:SetShown(own)
    end)
end
skinArrow(qtyPrev, "<")
skinArrow(qtyNext, ">")

-- ── profession tabs (right edge, like the game's side tabs) ───────────────────
local profTabs = {}

-- spellbook side tab for the art looks; for modern a flat square, its icon framed in gold
-- when picked. The client draws its own art for the stock checked/highlight files over the
-- icon, so modern clears those files rather than just fading them.
local TAB_CHECKED, TAB_HILITE = "Interface/Buttons/CheckButtonHilight", "Interface/Buttons/ButtonHilight-Square"
local function styleTab(tab)
    local flat = Looks.current == "modern"
    tab.bg:SetShown(not flat)
    tab:GetHighlightTexture():SetTexture(not flat and TAB_HILITE or nil)
    tab:GetCheckedTexture():SetTexture(not flat and TAB_CHECKED or nil)
    -- the glow files are black-backed: drawn normally they cover the icon in a black square.
    -- SetCheckedTexture takes no blend mode on this client, so set it on the texture
    tab:GetHighlightTexture():SetBlendMode("ADD")
    tab:GetCheckedTexture():SetBlendMode("ADD")
    tab:GetHighlightTexture():SetAlpha(flat and 0 or 1)
    tab:GetCheckedTexture():SetAlpha(flat and 0 or 1)
    tab.flatBg:SetShown(flat)
    tab.flatHover:SetShown(flat)
    tab.frame:SetShown(flat)
    local gold = flat and tab:GetChecked()
    tab.goldIn:SetShown(gold)
    tab.goldOut:SetShown(gold)
    if flat then tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else tab.icon:SetTexCoord(0, 1, 0, 1) end
end

local function makeProfTab(i)
    local tab = CreateFrame("CheckButton", nil, f)
    tab:SetSize(32, 32)
    tab.bg = tab:CreateTexture(nil, "BACKGROUND")
    tab.bg:SetTexture("Interface/SpellBook/SpellBook-SkillLineTab")
    tab.bg:SetSize(64, 64)
    tab.bg:SetPoint("TOPLEFT", tab, "TOPLEFT", -3, 11)
    tab.icon = tab:CreateTexture(nil, "ARTWORK")
    tab.icon:SetAllPoints()
    tab:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")
    tab:SetCheckedTexture("Interface/Buttons/CheckButtonHilight")
    tab.flatBg = tab:CreateTexture(nil, "BACKGROUND")
    tab.flatBg:SetPoint("TOPLEFT", -3, 3)
    tab.flatBg:SetPoint("BOTTOMRIGHT", 3, -3)
    tab.flatBg:SetColorTexture(0.06, 0.06, 0.06, 0.95)
    tab.frame = Looks.Lines(tab, tab.flatBg, "BORDER", 0.2, 0.2, 0.2, 1)
    -- 2px gold square on the picked tab's icon: one line on its edge, one just outside
    local goldAnchor = tab:CreateTexture(nil, "OVERLAY")
    goldAnchor:SetPoint("TOPLEFT", tab.icon, "TOPLEFT", -1, 1)
    goldAnchor:SetPoint("BOTTOMRIGHT", tab.icon, "BOTTOMRIGHT", 1, -1)
    tab.goldIn = Looks.Lines(tab, tab.icon, "OVERLAY", GOLD[1], GOLD[2], GOLD[3], 1)
    tab.goldOut = Looks.Lines(tab, goldAnchor, "OVERLAY", GOLD[1], GOLD[2], GOLD[3], 1)
    tab.flatHover = tab:CreateTexture(nil, "HIGHLIGHT")
    tab.flatHover:SetAllPoints()
    tab.flatHover:SetColorTexture(1, 1, 1, 0.12)
    tab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.profName)
        GameTooltip:AddLine(self.profCount .. " recipes", 1, 1, 1)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", hideTooltip)
    tab:SetScript("OnClick", function(self) selectProfession(self.profName) end)
    profTabs[i] = tab
    return tab
end

local function renderTabs()
    -- 46px apart, tighter when there are too many tabs to fit the window height
    local step = 46
    if #profList > 1 then step = math.min(46, math.floor((FH - 44 - 32) / (#profList - 1))) end
    for i, p in ipairs(profList) do
        local tab = profTabs[i] or makeProfTab(i)
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -44 - (i - 1) * step)
        tab.profName, tab.profCount = p.name, p.count
        tab.icon:SetTexture(PROF_ICONS[p.name] or FALLBACK_ICON)
        tab:SetChecked(p.name == currentProf)
        styleTab(tab)
        tab:Show()
    end
end

-- ── recipe list rows (pooled) ─────────────────────────────────────────────────
local headerPool, rowPool = {}, {}

-- Category bars per look:
--   forever   red leather with a thin bronze edge, as in the game's category headers
--   blizzard  dark slate with a faint gold edge
--   classic   no bar: the vanilla +/- button and gold text
--   modern    a flat dark bar with an accent stripe, white text
local HEADER_FILL = {
    forever  = { { 0.37, 0.07, 0.035 }, { 0.17, 0.02, 0.01 }, { 0.79, 0.64, 0.36, 0.45 } },
    blizzard = { { 0.2, 0.19, 0.18 },   { 0.09, 0.085, 0.08 }, { 1, 0.82, 0, 0.25 } },
}

local function styleHeader(h)
    local look = Looks.current
    local fill = HEADER_FILL[look]
    h.bg:SetShown(fill ~= nil or look == "modern")
    h.top:SetShown(fill ~= nil)
    h.bottom:SetShown(fill ~= nil)
    if fill then
        setGradient(h.bg, fill[1], fill[2])
        h.top:SetColorTexture(unpack(fill[3]))
    elseif look == "modern" then
        h.bg:SetColorTexture(0.12, 0.12, 0.12, 0.9)
    end
    h.stripe:SetShown(look == "modern")
    h.stripe:SetColorTexture(Looks.Accent())
    h.toggle:SetShown(look == "classic")
    h.sign:SetShown(look ~= "classic")
    h.label:SetPoint("LEFT", h, "LEFT", look == "classic" and 22 or 8, 0)
    h:GetHighlightTexture():SetAlpha(look == "classic" and 0.3 or 0.12)
    if look == "modern" then
        h.count:SetTextColor(1, 1, 1, 0.45)
    else
        h.count:SetTextColor(GOLD[1], GOLD[2], GOLD[3], 0.55)
    end
end

local function getHeader(i)
    local h = headerPool[i]
    if h then return h end
    h = CreateFrame("Button", nil, listContent)
    h:SetHeight(HEADER_H)
    h.bg = h:CreateTexture(nil, "BACKGROUND")
    h.bg:SetAllPoints()
    h.top = makeLine(h, "BORDER", BRONZE[1], BRONZE[2], BRONZE[3], 0.45)
    h.top:SetPoint("TOPLEFT"); h.top:SetPoint("TOPRIGHT")
    h.bottom = makeLine(h, "BORDER", 0, 0, 0, 0.9)
    h.bottom:SetPoint("BOTTOMLEFT"); h.bottom:SetPoint("BOTTOMRIGHT")
    h.stripe = h:CreateTexture(nil, "BORDER")
    h.stripe:SetPoint("TOPLEFT"); h.stripe:SetPoint("BOTTOMLEFT")
    h.stripe:SetWidth(2)
    h.toggle = h:CreateTexture(nil, "ARTWORK")   -- classic's +/- (set in renderList)
    h.toggle:SetSize(16, 16)
    h.toggle:SetPoint("LEFT", h, "LEFT", 2, 0)
    h:SetHighlightTexture("Interface/Buttons/UI-Listbox-Highlight2", "ADD")
    h.label = makeText(h, "GameFontNormal")
    h.sign = makeText(h, "GameFontNormal")
    h.sign:SetPoint("RIGHT", h, "RIGHT", -8, 0)
    h.count = makeText(h, "GameFontNormalSmall")
    h.count:SetPoint("RIGHT", h.sign, "LEFT", -6, 0)
    h.label:SetPoint("RIGHT", h.count, "LEFT", -6, 0)
    h.label:SetJustifyH("LEFT")
    h.label:SetWordWrap(false)
    h:SetScript("OnClick", function(self)
        local collapsed = DB.collapsed
        collapsed[self.catName] = not collapsed[self.catName] or nil
        renderList()
    end)
    styleHeader(h)
    headerPool[i] = h
    return h
end

local function styleRow(row)
    local p = Looks.Palette()
    local flat = Looks.current == "modern"
    row.hl:SetColorTexture(unpack(p.hover))
    row.selected:SetColorTexture(p.sel[1], p.sel[2], p.sel[3], flat and 0.15 or 0.2)
    row.selectedLine:SetColorTexture(p.sel[1], p.sel[2], p.sel[3], flat and 0.9 or 0.6)
end

local function getRow(i)
    local row = rowPool[i]
    if row then return row end
    row = CreateFrame("Button", nil, listContent)
    row:SetHeight(ROW_H)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selectedLine = makeLine(row, "BORDER", 1, 0.82, 0, 0.6)
    row.selectedLine:SetPoint("BOTTOMLEFT"); row.selectedLine:SetPoint("BOTTOMRIGHT")
    row.icon = makeIcon(row, 14)
    row.icon:SetPoint("LEFT", row, "LEFT", 10, 0)
    row.makes = makeText(row, "GameFontDisableSmall")
    row.makes:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.label = makeText(row, "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.label:SetPoint("RIGHT", row.makes, "LEFT", -4, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetScript("OnEnter", function(self) showRecipeTooltip(self, self.recipe.outputId) end)
    row:SetScript("OnLeave", hideTooltip)
    row:SetScript("OnClick", function(self)
        searchBox:ClearFocus()
        currentRecipe = self.recipe
        currentQty = 1
        qtyBox:SetText("1")
        renderList()
        renderDetail()
    end)
    styleRow(row)
    rowPool[i] = row
    return row
end

local function place(widget, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, -y)
    widget:SetPoint("RIGHT", listContent, "RIGHT", 0, 0)
    widget:Show()
end

-- recipes of the current profession matching the search, grouped and ordered like the site
local function buildGroups()
    local groups, byCat = {}, {}
    for _, r in ipairs(recipesByProf[currentProf] or {}) do
        if searchQuery == "" or r.namelow:find(searchQuery, 1, true) then
            local g = byCat[r.cat]
            if not g then
                g = { name = r.cat, order = r.catOrder, recipes = {} }
                byCat[r.cat] = g
                groups[#groups + 1] = g
            end
            g.recipes[#g.recipes + 1] = r
        end
    end
    table.sort(groups, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        local am, bm = a.name == "Miscellaneous", b.name == "Miscellaneous"
        if am ~= bm then return bm end
        return a.name < b.name
    end)
    return groups
end

local function firstRecipe()
    local g = buildGroups()[1]
    return g and g.recipes[1] or nil
end

renderList = function()
    local groups = buildGroups()
    local collapsed = DB.collapsed
    local palette = Looks.Palette()
    local y, hi, ri, total = 0, 0, 0, 0
    for _, g in ipairs(groups) do
        hi = hi + 1
        local h = getHeader(hi)
        local isOpen = searchQuery ~= "" or not collapsed[g.name]
        h.catName = g.name
        h.label:SetText(g.name)
        h.count:SetText(#g.recipes)
        h.sign:SetText(isOpen and "-" or "+")
        h.toggle:SetTexture(isOpen and "Interface/Buttons/UI-MinusButton-Up" or "Interface/Buttons/UI-PlusButton-Up")
        place(h, y)
        y = y + HEADER_H + 2
        if isOpen then
            for _, r in ipairs(g.recipes) do
                ri = ri + 1
                local row = getRow(ri)
                row.recipe = r
                row.icon:SetTexture(getItemIcon(r.outputId))
                row.label:SetText(r.name)
                row.label:SetTextColor(unpack(r == currentRecipe and palette.rowTextSel or palette.rowText))
                row.makes:SetText(r.makes > 1 and ("x" .. r.makes) or "")
                row.selected:SetShown(r == currentRecipe)
                row.selectedLine:SetShown(r == currentRecipe)
                place(row, y)
                y = y + ROW_H
            end
        end
        total = total + #g.recipes
        y = y + 6
    end
    for i = hi + 1, #headerPool do headerPool[i]:Hide() end
    for i = ri + 1, #rowPool do rowPool[i]:Hide() end
    listContent:SetHeight(math.max(y, 1))
    listEmpty:SetShown(#groups == 0)
    countText:SetText(total .. (total == 1 and " recipe" or " recipes"))
end

-- ── detail pane rows (pooled) ─────────────────────────────────────────────────
local function makeMatRow(parent, width)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(width, MAT_ROW_H)
    row.icon = makeIcon(row, MAT_ROW_H - 4)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.counts = makeText(row, "GameFontNormalSmall")
    row.counts:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.counts:SetWidth(66)
    row.counts:SetJustifyH("RIGHT")
    row.cost = makeText(row, "GameFontNormalSmall")
    row.cost:SetPoint("RIGHT", row, "RIGHT", -74, 0)
    row.cost:SetWidth(68)
    row.cost:SetJustifyH("RIGHT")
    row.matName = makeText(row, "GameFontHighlightSmall")
    row.matName:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.matName:SetPoint("RIGHT", row.cost, "LEFT", -4, 0)
    row.matName:SetJustifyH("LEFT")
    row.matName:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.itemId)
        if self.isVendor then GameTooltip:AddLine("CraftCalc: priced at the vendor (NPC) price", 0.55, 0.8, 1) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", hideTooltip)
    return row
end

local function countColor(have, need)
    if have >= need then return 0.2, 1, 0.2 end
    if have > 0 then return 1, 0.8, 0.1 end
    return 1, 0.3, 0.3
end

-- Lays out the flattened material totals from y downwards; returns the total AH cost (or nil) and the end y
local function renderMatList(totals, pool, parent, width, y)
    local sorted = {}
    for matId, count in pairs(totals) do
        sorted[#sorted + 1] = { id = matId, count = count, name = getItemName(matId) }
    end
    table.sort(sorted, function(a, b) return a.name < b.name end)
    local totalCost, anyPrice = 0, false
    for i, mat in ipairs(sorted) do
        local row = pool[i]
        if not row then
            row = makeMatRow(parent, width)
            pool[i] = row
        end
        local have, need = countHave(mat.id), mat.count
        row.itemId = mat.id
        row.icon:SetTexture(getItemIcon(mat.id))
        row.matName:SetText(mat.name)
        row.matName:SetTextColor(qualityRGB(mat.id))
        row.counts:SetText(have .. " / " .. need)
        row.counts:SetTextColor(countColor(have, need))
        local unitPrice, isVendor = getPrice(mat.id)
        row.isVendor = isVendor
        if unitPrice then
            totalCost = totalCost + unitPrice * need
            anyPrice  = true
            row.cost:SetText(formatPrice(unitPrice * need))
            if isVendor then row.cost:SetTextColor(0.55, 0.8, 1) else row.cost:SetTextColor(1, 1, 1) end
        else
            row.cost:SetText("—")
            row.cost:SetTextColor(0.35, 0.35, 0.35)
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
        row:Show()
        y = y + MAT_ROW_H
    end
    for i = #sorted + 1, #pool do pool[i]:Hide() end
    return anyPrice and totalCost or nil, y
end

local reagPool, rawPool = {}, {}

local function getReagRow(i)
    local row = reagPool[i]
    if row then return row end
    row = CreateFrame("Button", nil, body)
    row:SetSize(BODY_W, REAG_ROW_H)
    row.icon = makeIcon(row, 22)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.craftedBy = makeText(row, "GameFontDisableSmall")
    row.craftedBy:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.label = makeText(row, "GameFontHighlight")
    row.label:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.label:SetPoint("RIGHT", row.craftedBy, "LEFT", -6, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.itemId)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", hideTooltip)
    reagPool[i] = row
    return row
end

local function levelText(levels)
    local parts = {}
    if levels[1] and levels[1] > 0 then parts[#parts + 1] = "|cffff8040" .. levels[1] .. "|r" end
    if levels[2] and levels[2] > 0 then parts[#parts + 1] = "|cffffff00" .. levels[2] .. "|r" end
    if levels[3] and levels[3] > 0 then parts[#parts + 1] = "|cff40bf40" .. levels[3] .. "|r" end
    if levels[4] and levels[4] > 0 then parts[#parts + 1] = "|cff808080" .. levels[4] .. "|r" end
    return table.concat(parts, "  ")
end

local function setDetailShown(shown)
    detailIcon:SetShown(shown)
    detailIconSquare:SetShown(shown)
    detailName:SetShown(shown)
    detailMeta:SetShown(shown)
    detailLevels:SetShown(shown)
    bodyScroll:SetShown(shown)
    detailEmpty:SetShown(not shown)
end

renderDetail = function()
    local r = currentRecipe
    addToCartBtn:SetEnabled(r ~= nil)
    if not r then
        setDetailShown(false)
        totalCostLabel:SetText("")
        return
    end
    setDetailShown(true)

    Looks.PaintPortrait(detailIcon, getItemIcon(r.outputId), true)
    detailName:SetText(r.name)
    if r.outputId > 0 then detailName:SetTextColor(qualityRGB(r.outputId)) else detailName:SetTextColor(1, 1, 1) end
    detailMeta:SetText(r.prof .. "  ·  " .. r.cat .. (r.makes > 1 and ("  ·  makes " .. r.makes) or ""))
    detailLevels:SetText(levelText(r.levels))

    local batches = math.ceil(currentQty / r.makes)
    local y = 0
    reagHdr:ClearAllPoints()
    reagHdr:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -y)
    y = y + 22
    for i, rg in ipairs(r.reagents) do
        local row = getReagRow(i)
        local id, need = rg[1], rg[2] * batches
        local have = countHave(id)
        local cr, cg, cb = countColor(have, need)
        row.itemId = id
        row.icon:SetTexture(getItemIcon(id))
        row.label:SetText(string.format("|cff%02x%02x%02x%d/%d|r  %s", math.floor(cr * 255), math.floor(cg * 255), math.floor(cb * 255), have, need, getItemName(id)))
        local sub = recipeByOutputId[id]
        row.craftedBy:SetText((sub and not isRawMat(id, sub.name)) and sub.prof or "")
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -y)
        row:Show()
        y = y + REAG_ROW_H
    end
    for i = #r.reagents + 1, #reagPool do reagPool[i]:Hide() end

    y = y + 14
    rawHdr:ClearAllPoints()
    rawHdr:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -y)
    y = y + 22
    local totals = {}
    addRecipeMats(r, batches, totals)
    local total
    total, y = renderMatList(totals, rawPool, body, BODY_W, y)
    body:SetHeight(math.max(y + 6, 1))

    if total and hasAHAddon() then
        local text = "Crafting cost: " .. (formatPrice(total) or "—")
        local auctionPrice = getAuctionPrice(r.outputId)
        if auctionPrice then
            local outputCount = batches * r.makes
            text = text .. " (" .. (formatPrice(auctionPrice * outputCount) or "—") .. " AH)"
        end
        totalCostLabel:SetText(text)
        totalCostLabel:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    elseif total then
        totalCostLabel:SetText("AH cost: " .. (formatPrice(total) or "—") .. "  |cff737373(TSM/Auctionator for AH)|r")
        totalCostLabel:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
        totalCostLabel:SetText("Install TSM or Auctionator for AH prices")
        totalCostLabel:SetTextColor(0.45, 0.45, 0.45)
    end
end

-- ── profession switching ──────────────────────────────────────────────────────
selectProfession = function(name)
    if not recipesByProf[name] then name = profList[1] and profList[1].name end
    currentProf = name
    DB.prof = name
    setWindowTitle(f, name or "CraftCalc: Forever")
    setWindowPortrait(f, PROF_ICONS[name] or FALLBACK_ICON)
    detailArt:SetTexture(PROF_ICONS[name] or FALLBACK_ICON)
    if not currentRecipe or currentRecipe.prof ~= name then
        currentRecipe = firstRecipe()
        currentQty = 1
        qtyBox:SetText("1")
    end
    listScroll:SetVerticalScroll(0)
    renderTabs()
    renderList()
    renderDetail()
end

-- ── cart window ───────────────────────────────────────────────────────────────
local cw = makeWindow("CraftCalcForeverCartFrame", CW, CH)
cw:SetPoint("TOPLEFT", UIParent, "CENTER", FW / 2 + 50, FH / 2)
setWindowTitle(cw, "Shopping Cart")
setWindowPortrait(cw, CART_ICON)
cw:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local pt, _, rpt, x, y = self:GetPoint()
    DB = DB or {}
    DB.cartPos = { pt, rpt, x, y }
end)

local cartInset = makeInset(cw)
cartInset:SetPoint("TOPLEFT", cw, "TOPLEFT", 10, -62)
cartInset:SetPoint("TOPRIGHT", cw, "TOPRIGHT", -10, -62)
cartInset:SetHeight(170)

local cartItemsHdr = makeText(cw, "GameFontNormal")
cartItemsHdr:SetPoint("BOTTOMLEFT", cartInset, "TOPLEFT", 6, 6)
cartItemsHdr:SetText("Crafts")

local copyCraftListBtn = CreateFrame("Button", nil, cw, "UIPanelButtonTemplate")
copyCraftListBtn:SetSize(76, 20)
copyCraftListBtn:SetPoint("BOTTOMRIGHT", cartInset, "TOPRIGHT", -4, 4)
copyCraftListBtn:SetText("Copy list")
Looks.Button(copyCraftListBtn)

local craftListFrame = makeWindow("CraftCalcForeverCraftListFrame", CW, 400)
craftListFrame:SetPoint("CENTER", cw, "CENTER")
setWindowTitle(craftListFrame, "Copy Craft List")
setWindowPortrait(craftListFrame, CART_ICON)

local craftListHint = makeText(craftListFrame, "GameFontHighlightSmall")
craftListHint:SetPoint("TOPLEFT", craftListFrame, "TOPLEFT", 18, -48)
craftListHint:SetText("Click the list, then press Ctrl+A and Ctrl+C to copy.")

local craftListInset = makeInset(craftListFrame)
craftListInset:SetPoint("TOPLEFT", craftListFrame, "TOPLEFT", 10, -70)
craftListInset:SetPoint("BOTTOMRIGHT", craftListFrame, "BOTTOMRIGHT", -10, 36)

local craftListScroll = CreateFrame("ScrollFrame", "CraftCalcForeverCraftListScroll", craftListInset, "UIPanelScrollFrameTemplate")
craftListScroll:SetPoint("TOPLEFT", craftListInset, "TOPLEFT", 6, -6)
craftListScroll:SetPoint("BOTTOMRIGHT", craftListInset, "BOTTOMRIGHT", -26, 6)
Looks.ScrollFrame(craftListScroll)

local craftListEditBox = CreateFrame("EditBox", nil, craftListScroll)
craftListEditBox:SetMultiLine(true)
craftListEditBox:SetAutoFocus(false)
craftListEditBox:SetFontObject("ChatFontNormal")
craftListEditBox:SetTextInsets(6, 6, 6, 6)
craftListEditBox:SetJustifyH("LEFT")
craftListEditBox:SetJustifyV("TOP")
craftListEditBox:SetWidth(CW - 58)
craftListEditBox:SetHeight(24)
craftListEditBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
craftListScroll:SetScrollChild(craftListEditBox)
craftListFrame:SetScript("OnHide", function() craftListEditBox:ClearFocus() end)

local function refreshCraftList()
    local lines = {}
    for _, item in ipairs(cart) do
        lines[#lines + 1] = string.format("%dx %s", item.qty, item.name)
    end
    craftListHint:SetText(#lines > 0
        and "Click the list, then press Ctrl+A and Ctrl+C to copy."
        or "Your cart is empty.")
    craftListEditBox:SetText(table.concat(lines, "\n"))
    craftListEditBox:SetHeight(math.max(24, #lines * 18 + 12))
    craftListScroll:SetVerticalScroll(0)
end

copyCraftListBtn:SetScript("OnClick", function()
    refreshCraftList()
    craftListFrame:Show()
    craftListEditBox:SetFocus()
    craftListEditBox:HighlightText()
end)
copyCraftListBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Copy craft list")
    GameTooltip:AddLine("Open a plain-text list of the crafts in your cart.", 1, 1, 1, true)
    GameTooltip:Show()
end)
copyCraftListBtn:SetScript("OnLeave", hideTooltip)

local cartScroll = CreateFrame("ScrollFrame", "CraftCalcForeverCartScroll", cartInset, "UIPanelScrollFrameTemplate")
cartScroll:SetPoint("TOPLEFT", cartInset, "TOPLEFT", 6, -6)
cartScroll:SetPoint("BOTTOMRIGHT", cartInset, "BOTTOMRIGHT", -26, 6)

local cartContent = CreateFrame("Frame", nil, cartScroll)
cartContent:SetSize(CW - 58, 1)
Looks.ScrollFrame(cartScroll)
cartScroll:SetScrollChild(cartContent)

local cartEmpty = makeText(cartInset, "GameFontDisable")
cartEmpty:SetPoint("CENTER")
cartEmpty:SetText("Your cart is empty")

local cartMatInset = makeInset(cw)
cartMatInset:SetPoint("TOPLEFT", cartInset, "BOTTOMLEFT", 0, -30)
cartMatInset:SetPoint("BOTTOMRIGHT", cw, "BOTTOMRIGHT", -10, INSET_BOTTOM)

local cwMatsHdr = makeText(cw, "GameFontNormal")
cwMatsHdr:SetPoint("BOTTOMLEFT", cartMatInset, "TOPLEFT", 6, 6)
cwMatsHdr:SetText("Total raw materials")
makeDeconCheck(cw, cwMatsHdr, "Total raw materials", "Total materials")

local cartMatScroll = CreateFrame("ScrollFrame", "CraftCalcForeverCartMatScroll", cartMatInset, "UIPanelScrollFrameTemplate")
cartMatScroll:SetPoint("TOPLEFT", cartMatInset, "TOPLEFT", 6, -6)
cartMatScroll:SetPoint("BOTTOMRIGHT", cartMatInset, "BOTTOMRIGHT", -26, 6)

local cartMatContent = CreateFrame("Frame", nil, cartMatScroll)
cartMatContent:SetSize(CW - 58, 1)
-- rows are CW - 58 wide from the scroll's left edge, i.e. they stop 6 short of its right edge
makeColumnLabels(cw, cwMatsHdr, cartMatScroll, 6)
Looks.ScrollFrame(cartMatScroll)
cartMatScroll:SetScrollChild(cartMatContent)

local clearCartBtn = CreateFrame("Button", nil, cw, "UIPanelButtonTemplate")
clearCartBtn:SetSize(96, 22)
clearCartBtn:SetPoint("BOTTOMLEFT", cw, "BOTTOMLEFT", 12, 8)
clearCartBtn:SetText("Clear Cart")
Looks.Button(clearCartBtn)

local auctionSearchBtn = CreateFrame("Button", nil, cw, "UIPanelButtonTemplate")
auctionSearchBtn:SetSize(96, 22)
auctionSearchBtn:SetPoint("LEFT", clearCartBtn, "RIGHT", 6, 0)
auctionSearchBtn:SetText("Search AH")
Looks.Button(auctionSearchBtn)
auctionSearchBtn:SetScript("OnClick", function()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.MultiSearch then
        print("|cffff6060CraftCalcForever: Auctionator is not available.|r")
        return
    end
    local auctionHouseOpen = (AuctionHouseFrame and AuctionHouseFrame:IsShown())
        or (AuctionFrame and AuctionFrame:IsShown())
    if not auctionHouseOpen then
        print("|cffff6060CraftCalcForever: Open the Auction House before searching.|r")
        return
    end

    local totals = getCartMatTotals()
    local sorted = {}
    for itemId in pairs(totals) do
        sorted[#sorted + 1] = { id = itemId, name = getItemName(itemId) }
    end
    table.sort(sorted, function(a, b) return a.name < b.name end)
    local terms = {}
    for _, item in ipairs(sorted) do
        terms[#terms + 1] = item.name
    end
    if #terms == 0 then return end

    local ok, err = pcall(api.MultiSearchExact, ADDON, terms)
    if not ok then
        print("|cffff6060CraftCalcForever: Auctionator search failed: " .. tostring(err) .. "|r")
    end
end)
auctionSearchBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Search cart materials")
    GameTooltip:AddLine("Search for the cart's materials in Auctionator. The Auction House must be open.", 1, 1, 1, true)
    GameTooltip:Show()
end)
auctionSearchBtn:SetScript("OnLeave", hideTooltip)

local cartTotalCostLabel = makeText(cw, "GameFontNormalSmall")
cartTotalCostLabel:SetPoint("LEFT", auctionSearchBtn, "RIGHT", 8, 0)
cartTotalCostLabel:SetPoint("RIGHT", cw, "RIGHT", -16, 0)
cartTotalCostLabel:SetJustifyH("LEFT")
cartTotalCostLabel:SetWordWrap(false)

local cartRows, cartMatRows = {}, {}

local function adjustCartItemQty(row, delta)
    local item = cart[row.index]
    if not item then return end
    item.qty = math.max(1, item.qty + delta)
    updateCartBtn()
    renderCart()
end

local function openCartRecipe(row)
    local item = cart[row.index]
    local recipe = item and recipeBySpell[item.spellId]
    if not recipe then return end
    currentRecipe = recipe
    if recipe.prof ~= currentProf then selectProfession(recipe.prof) else renderList(); renderDetail() end
    f:Show()
end

local function getCartRow(i)
    local row = cartRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, cartContent)
    row:SetSize(CW - 58, CART_ROW_H)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Looks.Register(function() hl:SetColorTexture(unpack(Looks.Palette().hover)) end)
    row.icon = makeIcon(row, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.iconButton = CreateFrame("Button", nil, row)
    row.iconButton:SetSize(16, 16)
    row.iconButton:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.iconButton:SetFrameLevel(row:GetFrameLevel() + 1)
    row.iconButton:SetScript("OnEnter", function(self)
        local item = cart[row.index]
        local recipe = item and recipeBySpell[item.spellId]
        if recipe then showRecipeTooltip(self, recipe.outputId) end
    end)
    row.iconButton:SetScript("OnLeave", hideTooltip)
    row.iconButton:SetScript("OnClick", function() openCartRecipe(row) end)
    Looks.Close(row, { forever = 22, classic = 22, blizzard = 16, modern = 12 }, { "RIGHT", row, "RIGHT", -3, 0 }, function()
        table.remove(cart, row.index)
        updateCartBtn()
        renderCart()
    end)
    row.minusBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.minusBtn:SetSize(20, 18)
    row.minusBtn:SetPoint("RIGHT", row, "RIGHT", -88, 0)
    row.minusBtn:SetText("-")
    Looks.Button(row.minusBtn)
    row.minusBtn:SetScript("OnClick", function() adjustCartItemQty(row, -1) end)
    row.plusBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.plusBtn:SetSize(20, 18)
    row.plusBtn:SetPoint("RIGHT", row, "RIGHT", -28, 0)
    row.plusBtn:SetText("+")
    Looks.Button(row.plusBtn)
    row.plusBtn:SetScript("OnClick", function() adjustCartItemQty(row, 1) end)
    row.qtyTxt = makeText(row, "GameFontNormalSmall")
    row.qtyTxt:SetSize(30, CART_ROW_H)
    row.qtyTxt:SetPoint("RIGHT", row.plusBtn, "LEFT", -4, 0)
    row.qtyTxt:SetJustifyH("CENTER")
    row.nameTxt = makeText(row, "GameFontHighlightSmall")
    row.nameTxt:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.nameTxt:SetPoint("RIGHT", row.minusBtn, "LEFT", -6, 0)
    row.nameTxt:SetJustifyH("LEFT")
    row.nameTxt:SetWordWrap(false)
    -- clicking a cart line opens that recipe in the main window
    row:SetScript("OnClick", openCartRecipe)
    cartRows[i] = row
    return row
end

updateCartBtn = function()
    cartBtn:SetText("Cart (" .. #cart .. ")")
    if craftListFrame:IsShown() then refreshCraftList() end
    if ns.Lists and ns.Lists.UpdateCartButton then ns.Lists.UpdateCartButton() end
end

renderCartMats = function()
    local totals = getCartMatTotals()
    local auctionTotal = 0
    local hasAuctionTotal = false
    for _, item in ipairs(cart) do
        local recipe = recipeBySpell[item.spellId]
        if recipe then
            local batches = math.ceil(item.qty / recipe.makes)
            local auctionPrice = getAuctionPrice(recipe.outputId)
            if auctionPrice then
                auctionTotal = auctionTotal + auctionPrice * batches * recipe.makes
                hasAuctionTotal = true
            end
        end
    end
    auctionSearchBtn:SetEnabled(next(totals) ~= nil)
    local total, y = renderMatList(totals, cartMatRows, cartMatContent, CW - 58, 0)
    cartMatContent:SetHeight(math.max(y, 1))
    if total then
        local text = (hasAHAddon() and "Crafting cost: " or "AH cost: ") .. (formatPrice(total) or "—")
        if hasAuctionTotal then
            text = text .. " (" .. (formatPrice(auctionTotal) or "—") .. " AH)"
        end
        cartTotalCostLabel:SetText(text)
        cartTotalCostLabel:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
        cartTotalCostLabel:SetText("")
    end
end

renderCart = function()
    for i, item in ipairs(cart) do
        local row = getCartRow(i)
        local recipe = recipeBySpell[item.spellId]
        row.index = i
        row.icon:SetTexture(recipe and getItemIcon(recipe.outputId) or FALLBACK_ICON)
        row.nameTxt:SetText(item.note and (item.name .. "  |cff8c8c8c" .. item.note .. "|r") or item.name)
        row.qtyTxt:SetText("x" .. item.qty)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", cartContent, "TOPLEFT", 0, -(i - 1) * CART_ROW_H)
        row:Show()
    end
    for i = #cart + 1, #cartRows do cartRows[i]:Hide() end
    cartContent:SetHeight(math.max(#cart * CART_ROW_H, 1))
    cartEmpty:SetShown(#cart == 0)
    renderCartMats()
end

-- ── add to cart ───────────────────────────────────────────────────────────────
local function addToCart(recipe, qty, deferRefresh)
    recipe = recipe or currentRecipe
    qty = qty or currentQty
    if not recipe then return false end
    for _, item in ipairs(cart) do
        if item.spellId == recipe.spellId then
            item.qty = item.qty + qty
            if not deferRefresh then
                updateCartBtn()
                if cw:IsShown() then renderCart() end
            end
            return true
        end
    end
    cart[#cart + 1] = {
        spellId  = recipe.spellId,
        qty      = qty,
        name     = recipe.name,
        prof     = recipe.prof,
    }
    if not deferRefresh then
        updateCartBtn()
        if cw:IsShown() then renderCart() end
    end
    return true
end

local function addRecipesToCart(entries)
    local changed = false
    for _, entry in ipairs(entries) do
        if addToCart(entry.recipe, entry.qty, true) then changed = true end
    end
    if changed then
        updateCartBtn()
        if cw:IsShown() then renderCart() end
    end
end

addToCartBtn:SetScript("OnClick", function() addToCart() end)

-- ── shared with CraftCalcForever_Leveling.lua ─────────────────────────────────
ns.Core = {
    recipesByProf = recipesByProf,
    recipeBySpell = recipeBySpell,
    cart          = cart,
    flatten       = flatten,
    getPrice      = getPrice,
    getAuctionPrice = getAuctionPrice,
    hasAHAddon    = hasAHAddon,
    formatPrice   = formatPrice,
    getItemIcon   = getItemIcon,
    showRecipeTooltip = showRecipeTooltip,
    hideTooltip   = hideTooltip,
    makeWindow    = makeWindow,
    makeInset     = makeInset,
    setWindowTitle    = setWindowTitle,
    setWindowPortrait = setWindowPortrait,
    PROF_ICONS    = PROF_ICONS,
    mainFrame     = f,
    cartButton    = cartBtn,
    copyCraftListButton = copyCraftListBtn,
    cartFrame     = cw,
    openRecipe    = function(recipe, qty)
        currentRecipe = recipe
        currentQty = qty or 1
        qtyBox:SetText(tostring(currentQty))
        selectProfession(recipe.prof)
        f:Show()
    end,
    addRecipeToCart = addToCart,
    addRecipesToCart = addRecipesToCart,
    currentProf   = function() return currentProf end,
    charKey       = function() return charKey end,
    -- replace the cart with a list of {spellId, qty, note}
    setCart = function(entries)
        for i = #cart, 1, -1 do cart[i] = nil end
        for _, e in ipairs(entries) do
            local r = recipeBySpell[e.spellId]
            if r then cart[#cart + 1] = { spellId = e.spellId, qty = e.qty, name = r.name, prof = r.prof, note = e.note } end
        end
        updateCartBtn()
        renderCart()
        cw:Show()
    end,
}

-- ── search ────────────────────────────────────────────────────────────────────
searchBox:HookScript("OnTextChanged", function(self)
    local text = self:GetText()
    if searchHint then searchHint:SetShown(text == "") end
    searchQuery = text:lower()
    listScroll:SetVerticalScroll(0)
    renderList()
end)

searchBox:HookScript("OnEnterPressed", function(self)
    -- Enter picks the first match
    local first = firstRecipe()
    if first then
        currentRecipe = first
        currentQty = 1
        qtyBox:SetText("1")
        renderList()
        renderDetail()
    end
    self:ClearFocus()
end)

searchBox:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)

f:SetScript("OnMouseDown", function()
    GameTooltip:Hide()
    searchBox:ClearFocus()
    qtyBox:ClearFocus()
end)

-- transparent full-screen frame: shown while an edit box has focus so clicks outside the addon clear it
local focusCapture = CreateFrame("Frame", nil, UIParent)
focusCapture:SetAllPoints(UIParent)
focusCapture:SetFrameStrata("LOW")
focusCapture:EnableMouse(true)
-- full-screen and mouse-enabled, so it must never outlive its job: it swallows the
-- world clicks that turn the camera
focusCapture:SetScript("OnMouseDown", function(self)
    searchBox:ClearFocus()
    qtyBox:ClearFocus()
    craftListEditBox:ClearFocus()
    GameTooltip:Hide()
    self:Hide()
end)
focusCapture:Hide()
ns.Core.focusCapture = focusCapture

for _, box in ipairs({ searchBox, qtyBox, craftListEditBox }) do
    box:HookScript("OnEditFocusGained", function() focusCapture:Show() end)
    box:HookScript("OnEditFocusLost",   function() focusCapture:Hide() end)
end

-- ── quantity ──────────────────────────────────────────────────────────────────
local function setQty(n)
    currentQty = math.max(1, math.min(9999, n))
    if qtyBox:GetText() ~= tostring(currentQty) then qtyBox:SetText(currentQty) end
    renderDetail()
end

qtyPrev:SetScript("OnClick", function() setQty(currentQty - 1) end)
qtyNext:SetScript("OnClick", function() setQty(currentQty + 1) end)

qtyBox:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    local n = tonumber(self:GetText())
    if n and n >= 1 then
        currentQty = math.min(9999, n)
        renderDetail()
    end
end)
qtyBox:SetScript("OnEditFocusLost", function(self)
    self:SetText(currentQty)
    focusCapture:Hide()
end)
qtyBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
qtyBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

-- ── cart toggle ───────────────────────────────────────────────────────────────
cartBtn:SetScript("OnClick", function()
    if cw:IsShown() then
        cw:Hide()
    else
        renderCart()
        cw:Show()
    end
end)

-- ── clear cart ────────────────────────────────────────────────────────────────
clearCartBtn:SetScript("OnClick", function()
    wipe(cart)
    updateCartBtn()
    renderCart()
end)

-- ── looks: layout, picker, switching ──────────────────────────────────────────
-- Per look: where the search box and the cart's "Crafts" label start (the round portraits sit top left), the theme button's
-- spot left of the close button, and the bottom bar's inset from the frame edge.
local LAYOUT = {
    modern   = { cartHdrX = 6,  searchX = 16, menu = { -26, -4 },  side = 12, bottom = 8 },
    forever  = { cartHdrX = 52, searchX = 60, menu = { -30, -4 },  side = 12, bottom = 8 },
    blizzard = { cartHdrX = 6,  searchX = 16, menu = { -26, -3 },  side = 12, bottom = 8 },
    classic  = { cartHdrX = 6,  searchX = 20, menu = { -40, -12 }, side = 16, bottom = 14 },
}

local themeBtn = CreateFrame("Button", nil, f)
themeBtn:SetSize(16, 16)
local themeIcon = themeBtn:CreateTexture(nil, "ARTWORK")
themeIcon:SetAllPoints()
themeIcon:SetTexture("Interface/Icons/INV_Misc_Gear_01")
themeIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
themeBtn:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")

-- The template's border, title and close button sit on fixed high frame levels, so in the
-- forever look they'd cover the cog; keep it above them whenever the window shows
local function raiseThemeBtn()
    local top = f:GetFrameLevel()
    for _, k in ipairs({ "NineSlice", "TitleContainer", "PortraitContainer", "CloseButton" }) do
        local child = f[k]
        if type(child) == "table" and child.GetFrameLevel then top = math.max(top, child:GetFrameLevel()) end
    end
    themeBtn:SetFrameLevel(top + 5)
end

local function layoutForLook(look)
    local l = LAYOUT[look]
    searchBox:ClearAllPoints()
    searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", l.searchX, -34)
    searchBox:SetWidth(LIST_W + 4 - l.searchX)
    themeBtn:ClearAllPoints()
    themeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", l.menu[1], l.menu[2])
    cartBtn:ClearAllPoints()
    cartBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", l.side, l.bottom)
    levelBtn:ClearAllPoints()
    local listsButton = ns.Lists and ns.Lists.button
    levelBtn:SetPoint("LEFT", listsButton or cartBtn, "RIGHT", 6, 0)
    addToCartBtn:ClearAllPoints()
    addToCartBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -l.side, l.bottom)
    raiseThemeBtn()
    cartItemsHdr:ClearAllPoints()
    cartItemsHdr:SetPoint("BOTTOMLEFT", cartInset, "TOPLEFT", l.cartHdrX, 6)
    clearCartBtn:ClearAllPoints()
    clearCartBtn:SetPoint("BOTTOMLEFT", cw, "BOTTOMLEFT", l.side, l.bottom)
    cartTotalCostLabel:ClearAllPoints()
    cartTotalCostLabel:SetPoint("BOTTOMRIGHT", cw, "BOTTOMRIGHT", -(l.side + 4), l.bottom + 6)
end

ns.Core.layoutForLook = layoutForLook
layoutForLook(Looks.current)

-- the picker: the four looks
local themeMenu = CreateFrame("Frame", nil, f, "BackdropTemplate")
themeMenu:SetFrameStrata("DIALOG")
themeMenu:SetBackdrop({
    bgFile   = "Interface/Tooltips/UI-Tooltip-Background",
    edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
themeMenu:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
themeMenu:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
themeMenu:SetPoint("TOPRIGHT", themeBtn, "BOTTOMRIGHT", 0, -4)
themeMenu:Hide()

local menuHdr = makeText(themeMenu, "GameFontNormalSmall")
menuHdr:SetPoint("TOPLEFT", 10, -8)
menuHdr:SetText("Theme")

local THEME_CHOICES = Looks.ORDER
local menuItems = {}

local function choiceLabel(key)
    if key == "forever" then return Looks.NAMES[key] .. " (default)" end
    return Looks.NAMES[key]
end

local function refreshMenu()
    local choice = DB and DB.theme or "forever"
    for _, item in ipairs(menuItems) do item.check:SetShown(item.key == choice) end
end

local function setLookChoice(choice)
    DB.theme = choice
    Looks.Apply(Looks.Resolve(choice))
    refreshMenu()
end

for i, key in ipairs(THEME_CHOICES) do
    local item = CreateFrame("Button", nil, themeMenu)
    item:SetSize(176, 18)
    item:SetPoint("TOPLEFT", 6, -22 - (i - 1) * 18)
    item.key = key
    item.check = item:CreateTexture(nil, "ARTWORK")
    item.check:SetSize(14, 14)
    item.check:SetPoint("LEFT", 2, 0)
    item.check:SetTexture("Interface/Buttons/UI-CheckBox-Check")
    local hl = item:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.1)
    local label = makeText(item, "GameFontHighlightSmall")
    label:SetPoint("LEFT", 20, 0)
    label:SetText(choiceLabel(key))
    item:SetScript("OnClick", function(self)
        themeMenu:Hide()
        setLookChoice(self.key)
    end)
    menuItems[i] = item
end
themeMenu:SetSize(188, 30 + #THEME_CHOICES * 18)

themeBtn:SetScript("OnClick", function()
    if themeMenu:IsShown() then
        themeMenu:Hide()
    else
        refreshMenu()
        themeMenu:Show()
        focusCapture:Show()   -- a click anywhere else closes it
    end
end)
themeBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Theme: " .. Looks.NAMES[Looks.current])
    GameTooltip:AddLine("Click to change", 1, 1, 1)
    GameTooltip:Show()
end)
themeBtn:SetScript("OnLeave", hideTooltip)
focusCapture:HookScript("OnMouseDown", function() themeMenu:Hide() end)
f:HookScript("OnMouseDown", function() themeMenu:Hide() end)
-- however the menu closes (a pick, the cog, a click outside), release the screen
-- unless a text box still wants it
themeMenu:SetScript("OnHide", function()
    if not (searchBox:HasFocus() or qtyBox:HasFocus() or craftListEditBox:HasFocus()) then focusCapture:Hide() end
end)
f:HookScript("OnHide", function()
    themeMenu:Hide()
    if not craftListEditBox:HasFocus() then focusCapture:Hide() end
end)

Looks.OnApply(function(look)
    layoutForLook(look)
    local rule = Looks.Palette().rule
    for _, line in ipairs(ruleLines) do line:SetColorTexture(unpack(rule)) end
    for _, h in ipairs(headerPool) do styleHeader(h) end
    for _, row in ipairs(rowPool) do styleRow(row) end
    if currentProf then
        renderTabs()
        renderList()
        renderDetail()
    end
    if cw:IsShown() then renderCart() end
end)

f:HookScript("OnShow", raiseThemeBtn)

-- ── events ────────────────────────────────────────────────────────────────────
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("BAG_UPDATE_DELAYED")
-- bank open/close: the old events and the newer interaction manager ones; skip any this client lacks
for _, e in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
                     "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
    pcall(events.RegisterEvent, events, e)
end

local function isBankerInteraction(kind)
    local T = Enum and Enum.PlayerInteractionType
    return T and (kind == T.Banker or kind == T.CharacterBanker)
end

local function refreshCounts()
    if f:IsShown() and currentRecipe then renderDetail() end
    if cw:IsShown() then renderCartMats() end
end

local function onBankOpened()
    bankOpen = true
    scanBank()
    refreshCounts()
end

local function onBankClosed()
    if not bankOpen then return end
    scanBank()   -- last look before it goes out of reach
    bankOpen = false
    refreshCounts()
end

events:SetScript("OnEvent", function(self, event, arg1)
    if event == "BANKFRAME_OPENED" then onBankOpened() return end
    if event == "BANKFRAME_CLOSED" then onBankClosed() return end
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if isBankerInteraction(arg1) then onBankOpened() end
        return
    end
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if isBankerInteraction(arg1) then onBankClosed() end
        return
    end
    if event == "PLAYERBANKSLOTS_CHANGED" then
        if bankOpen then scanBank(); refreshCounts() end
        return
    end
    if event == "ADDON_LOADED" and arg1 == ADDON then
        initData()
        -- the Forever beta's SavedVariables loader is unreliable, so a missing DB is normal
        CraftCalcForeverDB = type(CraftCalcForeverDB) == "table" and CraftCalcForeverDB or {}
        local legacySettings = {}
        local hasAceDBData = type(CraftCalcForeverDB.profiles) == "table"
            and type(CraftCalcForeverDB.profileKeys) == "table"
        if not hasAceDBData then
            for key, value in pairs(CraftCalcForeverDB) do
                legacySettings[key] = value
            end
        end
        aceDB = LibStub("AceDB-3.0"):New("CraftCalcForeverDB", DB_DEFAULTS, true)
        DB = aceDB.profile
        for key, value in pairs(legacySettings) do DB[key] = value end
        ns.DB = DB
        ns.Core.db = aceDB

        local function activateProfile(_, changedDB)
            if changedDB and changedDB ~= aceDB then return end
            if activeProfile and activeProfile ~= aceDB.profile then
                local previousCart = {}
                for i, item in ipairs(cart) do previousCart[i] = item end
                activeProfile.cart = previousCart
            end

            DB = aceDB.profile
            activeProfile = DB
            ns.DB = DB
            if type(DB.bank) ~= "table" then DB.bank = {} end
            if type(DB.cart) ~= "table" then DB.cart = {} end
            if type(DB.collapsed) ~= "table" then DB.collapsed = {} end
            if type(DB.lists) ~= "table" then DB.lists = {} end
            if type(DB.profs) ~= "table" then DB.profs = {} end
            for i = #cart, 1, -1 do cart[i] = nil end
            for _, item in ipairs(DB.cart) do
                if type(item) == "table" and recipeBySpell[item.spellId] then
                    cart[#cart + 1] = item
                end
            end
            DB.cart = cart
            updateCartBtn()
            syncDeconChecks()

            f:ClearAllPoints()
            if DB.pos then
                local p = DB.pos
                f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
            else
                f:SetPoint("CENTER")
            end
            cw:ClearAllPoints()
            if DB.cartPos then
                local p = DB.cartPos
                cw:SetPoint(p[1], UIParent, p[2], p[3], p[4])
            else
                cw:SetPoint("TOPLEFT", UIParent, "CENTER", FW / 2 + 50, FH / 2)
            end

            DB.theme = Looks.Resolve(DB.theme)
            Looks.Apply(DB.theme)
            selectProfession(DB.prof)
            if cw:IsShown() then renderCart() end
            ns.Lists.OnProfileChanged()
        end

        aceDB.RegisterCallback(ADDON, "OnProfileChanged", activateProfile)
        aceDB.RegisterCallback(ADDON, "OnProfileCopied", activateProfile)
        aceDB.RegisterCallback(ADDON, "OnProfileReset", activateProfile)
        activateProfile(nil, aceDB)
    elseif event == "PLAYER_LOGIN" then
        local name, realm = UnitName("player"), GetRealmName and GetRealmName()
        charKey = (name or "?") .. "-" .. (realm or "?")
        raiseThemeBtn()
        refreshCounts()
    elseif event == "BAG_UPDATE_DELAYED" then
        if bankOpen then scanBank() end   -- bank tabs are bags too
        refreshCounts()
    end
end)

-- ── slash commands ────────────────────────────────────────────────────────────
SLASH_CRAFTCALCFOREVER1 = "/ccf"
SLASH_CRAFTCALCFOREVER2 = "/cc"
SLASH_CRAFTCALCFOREVER3 = "/craftcalc"
local THEME_ALIASES = {
    modern = "modern", flat = "modern", eui = "modern",
    forever = "forever", retail = "blizzard", blizzard = "blizzard", classic = "classic", vanilla = "classic",
}

-- /ccf debug: snapshot of everything drawn in the main window (and its tabs) into
-- DB.debug, readable from SavedVariables after a /reload
local function dumpWindow()
    local out, fl, ft = {}, f:GetLeft() or 0, f:GetTop() or 0
    local function keyOf(obj, parent)
        if not parent then return "" end
        for k, v in pairs(parent) do
            if v == obj and type(k) == "string" then return k end
        end
        return ""
    end
    local function where(o)
        local l, t = o:GetLeft(), o:GetTop()
        if not l then return "unplaced" end
        return string.format("x=%.0f y=%.0f w=%.0f h=%.0f", l - fl, t - ft, o:GetWidth() or 0, o:GetHeight() or 0)
    end
    local function walk(frame, path, alpha, depth)
        if depth > 8 then return end
        alpha = alpha * (frame:GetAlpha() or 1)
        out[#out + 1] = string.format("%sFRAME %s lvl=%d shown=%s vis=%s a=%.2f %s", string.rep("  ", depth), path,
            frame:GetFrameLevel(), tostring(frame:IsShown()), tostring(frame:IsVisible()), alpha, where(frame))
        for _, r in ipairs({ frame:GetRegions() }) do
            if r:IsVisible() and alpha * (r:GetAlpha() or 1) > 0.01 then
                local layer, sub = r:GetDrawLayer()
                local desc = r:GetObjectType()
                if r:IsObjectType("Texture") then
                    desc = desc .. " tex=" .. tostring(r:GetTexture()) .. " atlas=" .. tostring(r.GetAtlas and r:GetAtlas())
                        .. " masks=" .. tostring(r.GetNumMaskTextures and r:GetNumMaskTextures())
                elseif r:IsObjectType("FontString") then
                    desc = desc .. " text=" .. tostring(r:GetText())
                end
                out[#out + 1] = string.format("%s  %s.%s %s/%s a=%.2f %s", string.rep("  ", depth), path, keyOf(r, frame),
                    tostring(layer), tostring(sub), alpha * (r:GetAlpha() or 1), desc .. " " .. where(r))
            end
        end
        for i, c in ipairs({ frame:GetChildren() }) do
            local k = keyOf(c, frame)
            walk(c, path .. "." .. (k ~= "" and k or ("#" .. i)), alpha, depth + 1)
        end
    end
    out[#out + 1] = "look=" .. Looks.current .. " prof=" .. tostring(currentProf)
    walk(f, "f", 1, 0)
    for i, tab in ipairs(profTabs) do
        local ct, ht = tab:GetCheckedTexture(), tab:GetHighlightTexture()
        out[#out + 1] = string.format("TAB %d %s checked=%s icon(shown=%s vis=%s a=%.2f tex=%s layer=%s) checkedTex(%s a=%.2f vis=%s layer=%s) hiTex(%s)",
            i, tostring(tab.profName), tostring(tab:GetChecked()), tostring(tab.icon:IsShown()), tostring(tab.icon:IsVisible()),
            tab.icon:GetAlpha(), tostring(tab.icon:GetTexture()), tostring(tab.icon:GetDrawLayer()),
            ct and tostring(ct:GetTexture()) or "none", ct and ct:GetAlpha() or -1, ct and tostring(ct:IsVisible()) or "-",
            ct and tostring(ct:GetDrawLayer()) or "-", ht and tostring(ht:GetTexture()) or "none")
    end
    DB.debug = out
    print("|cffdca77fCraftCalc:|r window snapshot saved (" .. #out .. " lines). Type /reload so it's written to disk.")
end

SlashCmdList["CRAFTCALCFOREVER"] = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "debug" then
        if not f:IsShown() then f:Show() end
        dumpWindow()
        return
    end
    if cmd == "cart" then
        renderCart()
        cw:Show()
        return
    end
    if cmd == "lists" then
        ns.Lists.Open()
        return
    end
    if cmd == "theme" or cmd == "look" then
        local key = THEME_ALIASES[arg]
        if key then
            setLookChoice(key)
            print("|cffdca77fCraftCalc:|r theme set to " .. choiceLabel(key))
        else
            print("|cffdca77fCraftCalc:|r /ccf theme forever | retail | classic | modern")
        end
        return
    end
    if f:IsShown() then
        f:Hide()
        cw:Hide()
        if ns.Lists.frame then ns.Lists.frame:Hide() end
    else
        renderDetail()
        f:Show()
    end
end
