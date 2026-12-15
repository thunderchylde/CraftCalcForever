-- CraftCalcForever_Leveling.lua: the cheapest way from your skill to a target skill.
--
-- How the plan is worked out (same model as the better Forever planners):
--   * chance of a skill-up at skill s: 100% below the yellow level, then
--     (grey - s) / (grey - yellow) until grey, where it is 0
--   * Working Overtime (legacy talent, 5 ranks, 4% each) gives a chance of an extra point,
--     so each skill-up is worth 1 + 0.04 * rank points on average
--   * a craft's cost is its raw materials (vendor price when an NPC sells it, else TSM /
--     Auctionator), minus what the crafted item vendors for
--   * walk the skill point by point, picking the recipe with the lowest cost per expected
--     point; stay on the current recipe unless another is more than 10% cheaper, so the
--     plan doesn't hop between recipes for pennies
--   * recipes: ones the character knows (read when the profession window opens) plus
--     trainer recipes once the skill allows; recipes taught by a recipe item only once known;
--     cooldown crafts (transmutes, Mooncloth...) never
local ADDON, ns = ...
local Looks = ns.Looks

local OVERTIME_SPELL   = 1225451   -- Working Overtime
local OVERTIME_PER_RANK = 0.04
local OVERTIME_MAX     = 5
local STICKY           = 0.10
local FLAG_FROM_ITEM, FLAG_COOLDOWN = 1, 2
local TRAINER_CAPS     = { { 75, "Journeyman" }, { 150, "Expert" }, { 225, "Artisan" } }
local PW, PH           = 380, 560

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- ── per-character profession snapshots ────────────────────────────────────────
local function profDB()
    local core = ns.Core
    local key = core and core.charKey()
    if not (CraftCalcForeverDB and key) then return nil end
    CraftCalcForeverDB.profs = type(CraftCalcForeverDB.profs) == "table" and CraftCalcForeverDB.profs or {}
    CraftCalcForeverDB.profs[key] = CraftCalcForeverDB.profs[key] or {}
    return CraftCalcForeverDB.profs[key]
end

-- skill, max, modifier for a profession from the character's skill list (no window needed)
local function liveSkill(prof)
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e, g = pcall(GetProfessions)
        if ok then
            for _, idx in ipairs({ a, b, c, d, e, g }) do
                if idx then
                    local ok2, name, _, rank, maxRank, _, _, _, modifier = pcall(GetProfessionInfo, idx)
                    if ok2 and name == prof then return rank, maxRank, modifier or 0 end
                end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local ok, n = pcall(GetNumSkillLines)
        for i = 1, (ok and n or 0) do
            local name, header, _, rank, _, modifier, maxRank = GetSkillLineInfo(i)
            if name == prof and not header then return rank, maxRank, modifier or 0 end
        end
    end
end

-- When the profession window opens: save skill and the recipes this character knows
local function scanTradeSkill()
    local db = profDB()
    if not db then return end
    local core = ns.Core
    local name, skill, maxSkill, modifier
    local known = {}
    if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and info then
            name, skill, maxSkill, modifier = info.professionName, info.skillLevel, info.maxSkillLevel, info.skillModifier
        end
        if C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
            local ok2, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
            for _, id in ipairs(ok2 and ids or {}) do
                local ok3, ri = pcall(C_TradeSkillUI.GetRecipeInfo, id)
                if ok3 and ri and ri.learned then known[id] = true end
            end
        end
    end
    if not name and GetTradeSkillLine then
        local ok, n, r, m = pcall(GetTradeSkillLine)
        if ok and n and n ~= "UNKNOWN" then name, skill, maxSkill = n, r, m end
    end
    if not next(known) and name and GetNumTradeSkills and GetTradeSkillInfo then
        local byName = {}
        for _, r in ipairs(core.recipesByProf[name] or {}) do byName[r.name] = r.spellId end
        for i = 1, GetNumTradeSkills() or 0 do
            local rn, kind = GetTradeSkillInfo(i)
            if rn and kind ~= "header" and byName[rn] then known[byName[rn]] = true end
        end
    end
    if not (name and core.recipesByProf[name]) then return end
    local entry = { skill = skill, max = maxSkill, mod = modifier or 0, t = time and time() or 0 }
    if next(known) then entry.known = known
    elseif db[name] then entry.known = db[name].known end
    db[name] = entry
end

local function skillFor(prof)
    local rank, maxRank, modifier = liveSkill(prof)
    local db = profDB()
    local saved = db and db[prof]
    if not rank and saved then rank, maxRank, modifier = saved.skill, saved.max, saved.mod end
    return rank, maxRank, modifier or 0, saved and saved.known
end

-- Working Overtime rank: what the player set, else 5 if the talent is known, else 0
local function overtimeRank()
    local db = CraftCalcForeverDB
    if db and type(db.overtime) == "number" then return db.overtime end
    local known = (IsPlayerSpell and IsPlayerSpell(OVERTIME_SPELL)) or (IsSpellKnown and IsSpellKnown(OVERTIME_SPELL))
    return known and OVERTIME_MAX or 0
end

-- ── the planner ──────────────────────────────────────────────────────────────
local function chance(skill, yellow, grey)
    if skill >= grey then return 0 end
    if skill < yellow then return 1 end
    return (grey - skill) / (grey - yellow)
end

local function sellPrice(outputId)
    if outputId <= 0 then return 0 end
    local d = CraftCalcForeverItems[outputId]
    if d and d[6] then return d[6] end
    local p = select(11, GetItemInfo(outputId))
    return p or 0
end

-- raw-material cost of one craft (nil if a material has no price), and the list of unpriced mats
local function craftCost(r)
    local core = ns.Core
    local totals = {}
    for _, rg in ipairs(r.reagents) do core.flatten(rg[1], rg[2], { [r.outputId] = true }, totals) end
    local cost, missing = 0, nil
    for id, n in pairs(totals) do
        local p = core.getPrice(id)
        if p then cost = cost + p * n
        else missing = missing or {}; missing[#missing + 1] = id end
    end
    return (not missing) and cost or nil, missing
end

local function isCooldown(r)
    return (r.flags % 4) >= FLAG_COOLDOWN or r.name:sub(1, 9) == "Transmute"
end

local function fromItem(r) return r.flags % 2 == FLAG_FROM_ITEM end

-- opts: prof, from, to, modifier, overtime (rank), known (set of spell IDs or nil)
local function buildPlan(opts)
    local core = ns.Core
    local bonus = 1 + OVERTIME_PER_RANK * (opts.overtime or 0)
    local candidates, skippedItem = {}, 0
    for _, r in ipairs(core.recipesByProf[opts.prof] or {}) do
        local yellow, grey = r.levels[2] or 0, r.levels[4] or 0
        if grey > opts.from + opts.modifier and yellow > 0 and not isCooldown(r) then
            local knows = opts.known and opts.known[r.spellId]
            if knows or not fromItem(r) or opts.buyRecipes then
                local learnAt = knows and 0 or ((r.levels[1] or 0) > 0 and r.levels[1] or yellow)
                local cost, missing = craftCost(r)
                local net = cost and math.max(0, cost - sellPrice(r.outputId) * r.makes)
                candidates[#candidates + 1] = { r = r, yellow = yellow, grey = grey, learnAt = learnAt,
                    cost = cost, net = net, missing = missing, knows = knows,
                    needsRecipe = (not knows) and fromItem(r) }
            else
                skippedItem = skippedItem + 1
            end
        end
    end

    -- expected cost per skill point; unpriced recipes only when nothing priced works
    local function score(c, ch)
        if c.net then return c.net / (ch * bonus) end
    end
    local function better(a, as, ach, b, bs, bch)
        if as and bs then
            if as ~= bs then return as < bs end
            return (a.cost or 0) < (b.cost or 0)
        elseif as or bs then return as ~= nil end
        return ach > bch
    end

    local steps, step = {}, nil
    local reach = opts.from
    for s = opts.from, opts.to - 1 do
        local eff = s + opts.modifier
        local best, bs, bch
        for _, c in ipairs(candidates) do
            if c.learnAt <= s then
                local ch = chance(eff, c.yellow, c.grey)
                if ch > 0 then
                    local sc = score(c, ch)
                    if not best or better(c, sc, ch, best, bs, bch) then best, bs, bch = c, sc, ch end
                end
            end
        end
        -- stay on the current recipe while it's within 10% of the best
        if step and best and step.c ~= best then
            local cur = step.c
            local ch = chance(eff, cur.yellow, cur.grey)
            local sc = ch > 0 and score(cur, ch)
            if ch > 0 and ((sc and bs and sc - bs <= math.abs(bs) * STICKY) or (not sc and not bs and ch >= bch * (1 - STICKY))) then
                best, bs, bch = cur, sc, ch
            end
        end
        if not best then break end
        if not step or step.c ~= best then
            step = { c = best, from = s, expected = 0 }
            steps[#steps + 1] = step
        end
        step.expected = step.expected + 1 / (bch * bonus)
        step.to = s + 1
        reach = s + 1
    end

    local total, priced, crafts = 0, true, 0
    for _, st in ipairs(steps) do
        st.count = math.max(1, math.ceil(st.expected - 1e-9))
        st.qty = st.count * st.c.r.makes
        crafts = crafts + st.count
        if st.c.cost then total = total + st.c.cost * st.count else priced = false end
    end
    return { steps = steps, reach = reach, total = total, priced = priced, crafts = crafts,
             skippedItem = skippedItem, from = opts.from, to = opts.to }
end
ns.BuildLevelPlan = buildPlan   -- for tests

-- ── window ───────────────────────────────────────────────────────────────────
local core = ns.Core
local pw = core.makeWindow("CraftCalcForeverLevelFrame", PW, PH)
pw:SetPoint("TOPRIGHT", core.mainFrame, "TOPLEFT", -12, 0)
core.setWindowTitle(pw, "Level Up")
pw:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local pt, _, rpt, x, y = self:GetPoint()
    CraftCalcForeverDB = CraftCalcForeverDB or {}
    CraftCalcForeverDB.levelPos = { pt, rpt, x, y }
end)

local function label(text, template)
    local fs = Looks.Text(pw, template or "GameFontNormalSmall")
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

local function numBox(name, w, maxLetters)
    local eb = CreateFrame("EditBox", name, pw, "InputBoxTemplate")
    eb:SetSize(w, 20)
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(maxLetters or 3)
    eb:SetJustifyH("CENTER")
    eb:SetScript("OnEnterPressed", eb.ClearFocus)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    Looks.EditBox(eb)
    return eb
end

local profLabel = label(nil, "GameFontNormal")
profLabel:SetPoint("TOPLEFT", pw, "TOPLEFT", 62, -34)

local fromLbl = label("Current skill")
fromLbl:SetPoint("TOPLEFT", pw, "TOPLEFT", 18, -66)
local fromBox = numBox("CraftCalcForeverLevelFrom", 40)
fromBox:SetPoint("LEFT", fromLbl, "RIGHT", 10, 0)
local toLbl = label("Target")
toLbl:SetPoint("LEFT", fromBox, "RIGHT", 16, 0)
local toBox = numBox("CraftCalcForeverLevelTo", 40)
toBox:SetPoint("LEFT", toLbl, "RIGHT", 10, 0)

local otLbl = label("Working Overtime rank (0-5)")
otLbl:SetPoint("TOPLEFT", fromLbl, "BOTTOMLEFT", 0, -16)
local otBox = numBox("CraftCalcForeverLevelOvertime", 28, 1)
otBox:SetPoint("LEFT", otLbl, "RIGHT", 10, 0)
local otHint = label(nil, "GameFontDisableSmall")
otHint:SetPoint("LEFT", otBox, "RIGHT", 8, 0)
local function updateOtHint()
    local rank = math.min(OVERTIME_MAX, tonumber(otBox:GetText()) or 0)
    otHint:SetText(string.format("+%d%% extra skill-ups", rank * OVERTIME_PER_RANK * 100))
end
otBox:SetScript("OnTextChanged", function(self, user)
    updateOtHint()
    if user then
        CraftCalcForeverDB = CraftCalcForeverDB or {}
        CraftCalcForeverDB.overtime = math.min(OVERTIME_MAX, tonumber(self:GetText()) or 0)
    end
end)

-- recipes taught by recipe items (vendor / AH / drops): left out unless known, or ticked here
local okCb, buyCb = pcall(CreateFrame, "CheckButton", "CraftCalcForeverLevelBuy", pw, "UICheckButtonTemplate")
if not okCb then buyCb = CreateFrame("CheckButton", "CraftCalcForeverLevelBuy", pw) end
buyCb:SetSize(22, 22)
buyCb:SetPoint("TOPLEFT", otLbl, "BOTTOMLEFT", -4, -8)
local buyLbl = label("Also use recipes I'd have to buy (recipe items)")
buyLbl:SetPoint("LEFT", buyCb, "RIGHT", 2, 0)
buyCb:SetScript("OnClick", function(self)
    CraftCalcForeverDB = CraftCalcForeverDB or {}
    CraftCalcForeverDB.levelBuyRecipes = self:GetChecked() and true or false
end)

local scanTip = label(nil, "GameFontHighlightSmall")
scanTip:SetPoint("TOPLEFT", pw, "TOPLEFT", 18, -146)
scanTip:SetWidth(PW - 36)
scanTip:SetWordWrap(true)

local planBtn = CreateFrame("Button", nil, pw, "UIPanelButtonTemplate")
planBtn:SetSize(170, 24)
planBtn:SetPoint("TOPLEFT", pw, "TOPLEFT", (PW - 170) / 2, -236)
planBtn:SetText("Plan & fill cart")
Looks.Button(planBtn)

local resInset = core.makeInset(pw)
resInset:SetPoint("TOPLEFT", pw, "TOPLEFT", 10, -270)
resInset:SetPoint("BOTTOMRIGHT", pw, "BOTTOMRIGHT", -10, 36)

local resScroll = CreateFrame("ScrollFrame", "CraftCalcForeverLevelScroll", resInset, "UIPanelScrollFrameTemplate")
resScroll:SetPoint("TOPLEFT", resInset, "TOPLEFT", 6, -6)
resScroll:SetPoint("BOTTOMRIGHT", resInset, "BOTTOMRIGHT", -26, 6)
local resContent = CreateFrame("Frame", nil, resScroll)
resContent:SetSize(PW - 62, 1)
Looks.ScrollFrame(resScroll)
resScroll:SetScrollChild(resContent)

local resText = Looks.Text(resContent, "GameFontHighlightSmall")
resText:SetPoint("TOPLEFT", resContent, "TOPLEFT", 2, -2)
resText:SetWidth(PW - 66)
resText:SetJustifyH("LEFT")
resText:SetJustifyV("TOP")
resText:SetWordWrap(true)
resText:SetSpacing(3)

local totalLbl = label(nil, "GameFontNormalSmall")
totalLbl:SetPoint("BOTTOMLEFT", pw, "BOTTOMLEFT", 16, 14)

local function setResult(text)
    resText:SetText(text)
    resContent:SetHeight(math.max((resText:GetStringHeight() or 0) + 8, 1))
    resScroll:SetVerticalScroll(0)
end

local BAND = { "|cffff8040", "|cffffff00", "|cff40bf40" }
local function bandColor(c, s)
    if s < c.yellow then return BAND[1] end
    if s < math.floor((c.yellow + c.grey) / 2) then return BAND[2] end
    return BAND[3]
end

local function refreshInputs()
    local prof = core.currentProf()
    profLabel:SetText(prof or "")
    core.setWindowPortrait(pw, core.PROF_ICONS[prof] or "Interface/Icons/INV_Misc_QuestionMark")
    local rank, maxRank, _, known = skillFor(prof)
    fromBox:SetText(tostring(rank or 1))
    local target = maxRank and maxRank > (rank or 0) and maxRank or 300
    toBox:SetText(tostring(target))
    otBox:SetText(tostring(overtimeRank()))
    buyCb:SetChecked(CraftCalcForeverDB and CraftCalcForeverDB.levelBuyRecipes or false)
    updateOtHint()
    local lines = {}
    if core.hasAHAddon() then
        lines[#lines + 1] = "|cffffd100Tip:|r do a full scan at the Auction House first (Auctionator: Full Scan; TSM: its scan) so every material has a current price."
    else
        lines[#lines + 1] = "|cffff6060No TSM or Auctionator found.|r Only recipes made entirely from vendor materials can be priced. Install one and do a full AH scan for a real plan."
    end
    if not rank then
        lines[#lines + 1] = "Couldn't read your skill: open the profession window once, or type it in."
    end
    if not known then
        lines[#lines + 1] = "Open this profession's window once so recipes you learned from recipe items count too."
    end
    scanTip:SetText(table.concat(lines, "\n"))
    setResult("|cff8c8c8cSet your current and target skill, then press Plan & fill cart. Your cart is replaced with the plan.|r")
    totalLbl:SetText("")
end

local function runPlan()
    local prof = core.currentProf()
    if not prof then return end
    local from = tonumber(fromBox:GetText()) or 1
    local to = math.min(tonumber(toBox:GetText()) or 300, 300)
    if to <= from then setResult("|cffff6060Target must be above your current skill.|r") return end
    local _, maxRank, modifier, known = skillFor(prof)
    local rank = math.min(OVERTIME_MAX, tonumber(otBox:GetText()) or 0)
    local plan = buildPlan({ prof = prof, from = from, to = to, modifier = modifier or 0,
                             overtime = rank, known = known, buyRecipes = buyCb:GetChecked() and true or false })
    local out = {}
    for _, st in ipairs(plan.steps) do
        local c = st.c
        local line = string.format("%s%d-%d|r  %dx %s", bandColor(c, st.from + (modifier or 0)), st.from, st.to, st.count, c.r.name)
        if c.r.makes > 1 then line = line .. string.format(" |cff8c8c8c(makes %d)|r", st.qty) end
        if c.needsRecipe then line = line .. "  |cffff80ffneeds recipe|r"
        elseif not c.knows and c.learnAt > 0 and known then line = line .. "  |cff80c0fftrainer|r" end
        if not c.cost then line = line .. "  |cffff6060no price|r" end
        out[#out + 1] = line
    end
    for _, cap in ipairs(TRAINER_CAPS) do
        if from < cap[1] and to > cap[1] and (not maxRank or maxRank <= cap[1]) then
            out[#out + 1] = string.format("|cff80c0ffTrain %s at %d to go past it.|r", cap[2], cap[1])
        end
    end
    if plan.reach < to then
        out[#out + 1] = string.format("|cffff6060Stops at %d: no usable recipe after that (missing recipes or prices).|r", plan.reach)
    end
    if not plan.priced then
        out[#out + 1] = "|cffff6060Some steps have no AH price yet; scan the AH and plan again.|r"
    end
    if plan.skippedItem > 0 and not known then
        out[#out + 1] = string.format("|cff8c8c8c%d recipes from recipe items left out; open the profession window so known ones count.|r", plan.skippedItem)
    end
    if rank > 0 then
        out[#out + 1] = string.format("|cff8c8c8cCounts on Working Overtime rank %d (+%d%% skill-ups). Craft counts are averages.|r", rank, rank * OVERTIME_PER_RANK * 100)
    else
        out[#out + 1] = "|cff8c8c8cCraft counts are averages; buy a few spares for the green stretches.|r"
    end
    setResult(#plan.steps > 0 and table.concat(out, "\n") or "|cffff6060No recipe gives skill-ups at this skill.|r")
    totalLbl:SetText(string.format("%d crafts  ·  %s", plan.crafts, plan.priced and ((core.formatPrice(plan.total) or "0c")) or "price incomplete"))

    local entries = {}
    for _, st in ipairs(plan.steps) do
        entries[#entries + 1] = { spellId = st.c.r.spellId, qty = st.qty, note = st.from .. "-" .. st.to }
    end
    if #entries > 0 then core.setCart(entries) end
end
planBtn:SetScript("OnClick", runPlan)

function ns.OpenLeveling()
    if pw:IsShown() then pw:Hide() return end
    if CraftCalcForeverDB and CraftCalcForeverDB.levelPos then
        local p = CraftCalcForeverDB.levelPos
        pw:ClearAllPoints()
        pw:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    end
    refreshInputs()
    pw:Show()
end

-- ── events ────────────────────────────────────────────────────────────────────
local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "SKILL_LINES_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
local pending = false
ev:SetScript("OnEvent", function(self, event)
    if event == "SKILL_LINES_CHANGED" then
        if pw:IsShown() then
            local rank = skillFor(core.currentProf())
            if rank and not fromBox:HasFocus() then fromBox:SetText(tostring(rank)) end
        end
        return
    end
    -- the recipe list fills in over several events; scan once it settles
    if pending then return end
    pending = true
    local function go() pending = false; scanTradeSkill() end
    if C_Timer and C_Timer.After then C_Timer.After(0.3, go) else go() end
end)
