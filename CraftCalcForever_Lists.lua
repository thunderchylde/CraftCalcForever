local ADDON, ns = ...
local Core = ns.Core
local Looks = ns.Looks

if not Core then
    error(ADDON .. ": CraftCalcForever_Lists.lua requires CraftCalcForever.lua")
end

local GOLD = { 1, 0.82, 0 }
local CART_ICON = "Interface/Icons/INV_Misc_Bag_10"
local allRecipes = {}

local function rebuildRecipeCatalog()
    for i = #allRecipes, 1, -1 do allRecipes[i] = nil end
    for _, recipe in pairs(Core.recipeBySpell) do
        allRecipes[#allRecipes + 1] = recipe
    end
    table.sort(allRecipes, function(a, b)
        if a.prof ~= b.prof then return a.prof < b.prof end
        return a.namelow < b.namelow
    end)
end

local selectedList
local function getSavedLists()
    local db = ns.DB
    if not db then return nil end
    if type(db.lists) ~= "table" then db.lists = {} end
    return db.lists
end

local listFrame = Core.makeWindow("CraftCalcForeverListsFrame", 520, 460)
listFrame:SetPoint("CENTER")
Core.setWindowTitle(listFrame, "Recipe Lists")
Core.setWindowPortrait(listFrame, CART_ICON)

local function getListItemCount(item)
    local count = tonumber(item.count)
    if not count or count < 1 or count > 20 or count % 1 ~= 0 then return 1 end
    return count
end

local selectedListItem
local renderSavedLists
local countFrame = Core.makeWindow("CraftCalcForeverListCountFrame", 300, 180)
countFrame:SetPoint("CENTER")
countFrame:SetFrameStrata("DIALOG")
Core.setWindowTitle(countFrame, "Set Count")
Core.setWindowPortrait(countFrame, CART_ICON)

local countPrompt = Looks.Text(countFrame, "GameFontHighlightSmall")
countPrompt:SetPoint("TOPLEFT", countFrame, "TOPLEFT", 20, -48)
countPrompt:SetText("Choose a count from 1 to 20:")

local countInput = CreateFrame("EditBox", nil, countFrame, "InputBoxTemplate")
countInput:SetSize(64, 22)
countInput:SetPoint("TOPLEFT", countFrame, "TOPLEFT", 48, -76)
countInput:SetAutoFocus(false)
countInput:SetNumeric(true)
countInput:SetMaxLetters(2)
countInput:SetTextInsets(6, 6, 0, 0)
Looks.EditBox(countInput)

local countError = Looks.Text(countFrame, "GameFontDisableSmall")
countError:SetPoint("TOPLEFT", countFrame, "TOPLEFT", 20, -108)

local function adjustCount(delta)
    local count = tonumber(countInput:GetText()) or 1
    count = math.max(1, math.min(20, math.floor(count) + delta))
    countInput:SetText(tostring(count))
    countInput:SetFocus()
    countInput:HighlightText()
    countError:SetText("")
end

local minusCountBtn = CreateFrame("Button", nil, countFrame, "UIPanelButtonTemplate")
minusCountBtn:SetSize(22, 22)
minusCountBtn:SetPoint("TOPLEFT", countFrame, "TOPLEFT", 20, -76)
minusCountBtn:SetText("-")
Looks.Button(minusCountBtn)
minusCountBtn:SetScript("OnClick", function() adjustCount(-1) end)

local plusCountBtn = CreateFrame("Button", nil, countFrame, "UIPanelButtonTemplate")
plusCountBtn:SetSize(22, 22)
plusCountBtn:SetPoint("LEFT", countInput, "RIGHT", 6, 0)
plusCountBtn:SetText("+")
Looks.Button(plusCountBtn)
plusCountBtn:SetScript("OnClick", function() adjustCount(1) end)

local function saveListItemCount()
    local count = tonumber(countInput:GetText())
    if not count or count < 1 or count > 20 or count % 1 ~= 0 then
        countError:SetText("Enter a whole number from 1 to 20.")
        return
    end
    if not selectedListItem then return end
    selectedListItem.count = count
    selectedListItem = nil
    countInput:ClearFocus()
    countFrame:Hide()
    if renderSavedLists then renderSavedLists() end
end

local function cancelListItemCount()
    selectedListItem = nil
    countInput:ClearFocus()
    countFrame:Hide()
end

local function openCountDialog(item)
    selectedListItem = item
    countInput:SetText(tostring(getListItemCount(item)))
    countError:SetText("")
    countFrame:Show()
    countInput:SetFocus()
    countInput:HighlightText()
end

local saveCountBtn = CreateFrame("Button", nil, countFrame, "UIPanelButtonTemplate")
saveCountBtn:SetSize(80, 22)
saveCountBtn:SetPoint("BOTTOMLEFT", countFrame, "BOTTOMLEFT", 52, 12)
saveCountBtn:SetText("Save")
Looks.Button(saveCountBtn)
saveCountBtn:SetScript("OnClick", saveListItemCount)

local cancelCountBtn = CreateFrame("Button", nil, countFrame, "UIPanelButtonTemplate")
cancelCountBtn:SetSize(80, 22)
cancelCountBtn:SetPoint("BOTTOMRIGHT", countFrame, "BOTTOMRIGHT", -52, 12)
cancelCountBtn:SetText("Cancel")
Looks.Button(cancelCountBtn)
cancelCountBtn:SetScript("OnClick", cancelListItemCount)

countInput:SetScript("OnEnterPressed", saveListItemCount)
countInput:SetScript("OnEscapePressed", cancelListItemCount)
countFrame:SetScript("OnHide", function()
    selectedListItem = nil
    countInput:ClearFocus()
end)

local recipeItemMenu = CreateFrame("Frame", "CraftCalcForeverListItemMenu", UIParent, "UIDropDownMenuTemplate")
UIDropDownMenu_Initialize(recipeItemMenu, function(_, level)
    if level ~= 1 or not selectedListItem then return end

    local info = UIDropDownMenu_CreateInfo()
    info.text = "Set count"
    info.notCheckable = true
    info.func = function()
        if selectedListItem then openCountDialog(selectedListItem) end
    end
    UIDropDownMenu_AddButton(info, level)

    info = UIDropDownMenu_CreateInfo()
    info.text = "Add to cart"
    info.notCheckable = true
    local recipe = Core.recipeBySpell[selectedListItem.spellId]
    info.disabled = recipe == nil
    info.func = function()
        local item = selectedListItem
        local savedRecipe = item and Core.recipeBySpell[item.spellId]
        if savedRecipe then Core.addRecipeToCart(savedRecipe, getListItemCount(item)) end
    end
    UIDropDownMenu_AddButton(info, level)
end, "MENU")

local listNameBox = CreateFrame("EditBox", nil, listFrame, "InputBoxTemplate")
listNameBox:SetSize(250, 22)
listNameBox:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 18, -35)
listNameBox:SetAutoFocus(false)
listNameBox:SetMaxLetters(48)
listNameBox:SetTextInsets(6, 6, 0, 0)
Looks.EditBox(listNameBox)

local createListBtn = CreateFrame("Button", nil, listFrame, "UIPanelButtonTemplate")
createListBtn:SetSize(90, 22)
createListBtn:SetPoint("LEFT", listNameBox, "RIGHT", 8, 0)
createListBtn:SetText("Create List")
Looks.Button(createListBtn)

local listsInset = Core.makeInset(listFrame)
listsInset:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 10, -82)
listsInset:SetPoint("BOTTOMLEFT", listFrame, "BOTTOMLEFT", 10, 40)
listsInset:SetWidth(164)

local listRowsHdr = Looks.Text(listFrame, "GameFontNormal")
listRowsHdr:SetPoint("BOTTOMLEFT", listsInset, "TOPLEFT", 6, 6)
listRowsHdr:SetText("Available lists")

local listsScroll = CreateFrame("ScrollFrame", nil, listsInset, "UIPanelScrollFrameTemplate")
listsScroll:SetPoint("TOPLEFT", listsInset, "TOPLEFT", 6, -6)
listsScroll:SetPoint("BOTTOMRIGHT", listsInset, "BOTTOMRIGHT", -26, 6)
local listsContent = CreateFrame("Frame", nil, listsScroll)
listsContent:SetSize(126, 1)
Looks.ScrollFrame(listsScroll)
listsScroll:SetScrollChild(listsContent)

local listContentsInset = Core.makeInset(listFrame)
listContentsInset:SetPoint("TOPLEFT", listsInset, "TOPRIGHT", 8, 0)
listContentsInset:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", -10, 40)

local listContentsHdr = Looks.Text(listFrame, "GameFontNormal")
listContentsHdr:SetPoint("BOTTOMLEFT", listContentsInset, "TOPLEFT", 6, 6)

local listContentsScroll = CreateFrame("ScrollFrame", nil, listContentsInset, "UIPanelScrollFrameTemplate")
listContentsScroll:SetPoint("TOPLEFT", listContentsInset, "TOPLEFT", 6, -6)
listContentsScroll:SetPoint("BOTTOMRIGHT", listContentsInset, "BOTTOMRIGHT", -26, 6)
local listContents = CreateFrame("Frame", nil, listContentsScroll)
listContents:SetSize(302, 1)
Looks.ScrollFrame(listContentsScroll)
listContentsScroll:SetScrollChild(listContents)

local listsEmpty = Looks.Text(listsInset, "GameFontDisable")
listsEmpty:SetPoint("CENTER")
listsEmpty:SetText("Create a list to get started")

local listContentsEmpty = Looks.Text(listContentsInset, "GameFontDisable")
listContentsEmpty:SetPoint("CENTER")

local addListRecipesBtn = CreateFrame("Button", nil, listFrame, "UIPanelButtonTemplate")
addListRecipesBtn:SetSize(110, 22)
addListRecipesBtn:SetPoint("BOTTOMLEFT", listFrame, "BOTTOMLEFT", 12, 8)
addListRecipesBtn:SetText("Add Recipes")
Looks.Button(addListRecipesBtn)

local addListToCartBtn = CreateFrame("Button", nil, listFrame, "UIPanelButtonTemplate")
addListToCartBtn:SetSize(120, 22)
addListToCartBtn:SetPoint("BOTTOM", listFrame, "BOTTOM", 0, 8)
addListToCartBtn:SetText("Add List to Cart")
Looks.Button(addListToCartBtn)

local deleteListBtn = CreateFrame("Button", nil, listFrame, "UIPanelButtonTemplate")
deleteListBtn:SetSize(96, 22)
deleteListBtn:SetPoint("BOTTOMRIGHT", listFrame, "BOTTOMRIGHT", -12, 8)
deleteListBtn:SetText("Delete List")
Looks.Button(deleteListBtn)

local listRows, listRecipeRows = {}, {}

renderSavedLists = function()
    local savedLists = getSavedLists()
    if not savedLists then return end

    for i, entry in ipairs(savedLists) do
        local row = listRows[i]
        if not row then
            row = CreateFrame("Button", nil, listsContent)
            row:SetSize(126, 22)
            row.selected = row:CreateTexture(nil, "BACKGROUND")
            row.selected:SetAllPoints()
            row.selected:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
            row.name = Looks.Text(row, "GameFontHighlightSmall")
            row.name:SetPoint("LEFT", row, "LEFT", 5, 0)
            row.name:SetPoint("RIGHT", row, "RIGHT", -30, 0)
            row.name:SetJustifyH("LEFT")
            row.count = Looks.Text(row, "GameFontDisableSmall")
            row.count:SetPoint("RIGHT", row, "RIGHT", -4, 0)
            row:SetScript("OnClick", function(self)
                selectedList = self.entry
                renderSavedLists()
            end)
            listRows[i] = row
        end
        row.entry = entry
        row.name:SetText(entry.name)
        row.count:SetText(#entry.recipes)
        row.selected:SetShown(entry == selectedList)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", listsContent, "TOPLEFT", 0, -(i - 1) * 22)
        row:Show()
    end
    for i = #savedLists + 1, #listRows do listRows[i]:Hide() end
    listsContent:SetHeight(math.max(#savedLists * 22, 1))
    listsEmpty:SetShown(#savedLists == 0)

    local entries = selectedList and selectedList.recipes or {}
    listContentsHdr:SetText(selectedList and ("Recipes: " .. selectedList.name) or "Recipes")
    for i, item in ipairs(entries) do
        local row = listRecipeRows[i]
        if not row then
            row = CreateFrame("Button", nil, listContents)
            row:SetSize(302, 22)
            row.icon = Looks.Icon(row, 16)
            row.icon:SetPoint("LEFT", row, "LEFT", 3, 0)
            row.label = Looks.Text(row, "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.label:SetPoint("RIGHT", row, "RIGHT", -58, 0)
            row.label:SetJustifyH("LEFT")
            row.label:SetWordWrap(false)
            row.count = Looks.Text(row, "GameFontDisableSmall")
            row.count:SetWidth(28)
            row.count:SetPoint("RIGHT", row, "RIGHT", -28, 0)
            row.count:SetJustifyH("RIGHT")
            row:SetHighlightTexture("Interface/Buttons/UI-Listbox-Highlight2", "ADD")
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row:SetScript("OnClick", function(self, mouseButton)
                if mouseButton == "RightButton" then
                    selectedListItem = self.item
                    ToggleDropDownMenu(1, nil, recipeItemMenu, "cursor", 0, 0)
                    return
                end
                local recipe = Core.recipeBySpell[self.spellId]
                if not recipe then return end
                local count = getListItemCount(self.item)
                self.item.count = count
                Core.openRecipe(recipe, count)
            end)
            Looks.Close(row, { forever = 20, classic = 20, blizzard = 16, modern = 12 },
                { "RIGHT", row, "RIGHT", -2, 0 }, function()
                    table.remove(selectedList.recipes, row.index)
                    renderSavedLists()
                end)
            listRecipeRows[i] = row
        end
        local recipe = Core.recipeBySpell[item.spellId]
        row.index = i
        row.item = item
        row.spellId = item.spellId
        row.icon:SetTexture(recipe and Core.getItemIcon(recipe.outputId) or "Interface/Icons/INV_Misc_QuestionMark")
        row.label:SetText(recipe and (recipe.name .. "  |cff888888(" .. recipe.prof .. ")|r") or "Unknown recipe")
        row.count:SetText("x" .. getListItemCount(item))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", listContents, "TOPLEFT", 0, -(i - 1) * 22)
        row:Show()
    end
    for i = #entries + 1, #listRecipeRows do listRecipeRows[i]:Hide() end
    listContents:SetHeight(math.max(#entries * 22, 1))
    listContentsEmpty:SetShown(#entries == 0)
    if #entries == 0 then
        listContentsEmpty:SetText(selectedList and "This list is empty" or "Select a list to view its recipes")
    end
    addListRecipesBtn:SetEnabled(selectedList ~= nil)
    addListToCartBtn:SetEnabled(selectedList ~= nil and #selectedList.recipes > 0)
    deleteListBtn:SetEnabled(selectedList ~= nil)
end

local function addSavedList(name, recipes)
    name = name:match("^%s*(.-)%s*$")
    if name == "" then
        return nil, "Enter a name for the list."
    end
    local savedLists = getSavedLists()
    if not savedLists then return nil, "Saved list storage is not ready." end
    for _, entry in ipairs(savedLists) do
        if entry.name:lower() == name:lower() then
            return nil, "A list with that name already exists."
        end
    end
    local entry = { name = name, recipes = recipes }
    savedLists[#savedLists + 1] = entry
    selectedList = entry
    return entry
end

local function createSavedList()
    local entry, err = addSavedList(listNameBox:GetText(), {})
    if not entry then
        print("|cffff6060CraftCalc:|r " .. err)
        return
    end
    listNameBox:SetText("")
    listNameBox:ClearFocus()
    renderSavedLists()
end

createListBtn:SetScript("OnClick", createSavedList)
listNameBox:SetScript("OnEnterPressed", createSavedList)
listNameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

local saveCartFrame = Core.makeWindow("CraftCalcForeverSaveCartListFrame", 320, 190)
saveCartFrame:SetPoint("CENTER", Core.cartFrame, "CENTER")
saveCartFrame:SetFrameStrata("DIALOG")
Core.setWindowTitle(saveCartFrame, "Save as New List")
Core.setWindowPortrait(saveCartFrame, CART_ICON)

local saveCartPrompt = Looks.Text(saveCartFrame, "GameFontHighlightSmall")
saveCartPrompt:SetPoint("TOPLEFT", saveCartFrame, "TOPLEFT", 20, -48)
saveCartPrompt:SetText("Enter a name for this list:")

local saveCartNameBox = CreateFrame("EditBox", nil, saveCartFrame, "InputBoxTemplate")
saveCartNameBox:SetSize(270, 22)
saveCartNameBox:SetPoint("TOPLEFT", saveCartFrame, "TOPLEFT", 20, -74)
saveCartNameBox:SetAutoFocus(false)
saveCartNameBox:SetMaxLetters(48)
saveCartNameBox:SetTextInsets(6, 6, 0, 0)
Looks.EditBox(saveCartNameBox)

local saveCartStatus = Looks.Text(saveCartFrame, "GameFontDisableSmall")
saveCartStatus:SetPoint("TOPLEFT", saveCartFrame, "TOPLEFT", 20, -104)

local function saveCartAsList()
    local recipes, skipped, capped = {}, 0, 0
    for _, item in ipairs(Core.cart) do
        local recipe = Core.recipeBySpell[item.spellId]
        if recipe then
            local cartQty = tonumber(item.qty) or 1
            local qty = math.max(1, math.min(20, math.floor(cartQty)))
            if cartQty > 20 then capped = capped + 1 end
            recipes[#recipes + 1] = { spellId = item.spellId, count = qty }
        else
            skipped = skipped + 1
        end
    end
    if #recipes == 0 then
        saveCartStatus:SetText("There are no available recipes in the cart.")
        return
    end

    local entry, err = addSavedList(saveCartNameBox:GetText(), recipes)
    if not entry then
        saveCartStatus:SetText(err)
        return
    end

    saveCartNameBox:SetText("")
    saveCartNameBox:ClearFocus()
    saveCartFrame:Hide()
    renderSavedLists()
    listFrame:Show()
    if capped > 0 then
        print("|cffff6060CraftCalc:|r List counts are limited to 20; capped " .. capped .. " cart item(s).")
    end
    if skipped > 0 then
        print("|cffff6060CraftCalc:|r Skipped " .. skipped .. " unavailable cart recipe(s).")
    end
end

local saveCartBtn = CreateFrame("Button", nil, Core.cartFrame, "UIPanelButtonTemplate")
saveCartBtn:SetSize(126, 20)
saveCartBtn:SetPoint("RIGHT", Core.copyCraftListButton, "LEFT", -6, 0)
saveCartBtn:SetText("Save as New List")
Looks.Button(saveCartBtn)
saveCartBtn:SetEnabled(#Core.cart > 0)
saveCartBtn:SetScript("OnClick", function()
    saveCartNameBox:SetText("")
    saveCartStatus:SetText("")
    saveCartFrame:Show()
    saveCartNameBox:SetFocus()
    saveCartNameBox:HighlightText()
end)
saveCartBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Save as New List")
    GameTooltip:AddLine("Save the cart's recipes and counts to a new list.", 1, 1, 1, true)
    GameTooltip:Show()
end)
saveCartBtn:SetScript("OnLeave", Core.hideTooltip)

local saveCartDialogBtn = CreateFrame("Button", nil, saveCartFrame, "UIPanelButtonTemplate")
saveCartDialogBtn:SetSize(80, 22)
saveCartDialogBtn:SetPoint("BOTTOMLEFT", saveCartFrame, "BOTTOMLEFT", 52, 12)
saveCartDialogBtn:SetText("Save")
Looks.Button(saveCartDialogBtn)
saveCartDialogBtn:SetScript("OnClick", saveCartAsList)

local cancelSaveCartBtn = CreateFrame("Button", nil, saveCartFrame, "UIPanelButtonTemplate")
cancelSaveCartBtn:SetSize(80, 22)
cancelSaveCartBtn:SetPoint("BOTTOMRIGHT", saveCartFrame, "BOTTOMRIGHT", -52, 12)
cancelSaveCartBtn:SetText("Cancel")
Looks.Button(cancelSaveCartBtn)
cancelSaveCartBtn:SetScript("OnClick", function() saveCartFrame:Hide() end)

saveCartNameBox:SetScript("OnEnterPressed", saveCartAsList)
saveCartNameBox:SetScript("OnEscapePressed", function() saveCartFrame:Hide() end)
saveCartFrame:SetScript("OnHide", function() saveCartNameBox:ClearFocus() end)

local recipePicker = Core.makeWindow("CraftCalcForeverRecipePickerFrame", 560, 500)
recipePicker:SetPoint("CENTER", listFrame, "CENTER")
recipePicker:SetFrameStrata("DIALOG")
Core.setWindowTitle(recipePicker, "Add Recipes")
Core.setWindowPortrait(recipePicker, CART_ICON)

local recipeSearch = CreateFrame("EditBox", nil, recipePicker, "InputBoxTemplate")
recipeSearch:SetSize(330, 22)
recipeSearch:SetPoint("TOPLEFT", recipePicker, "TOPLEFT", 18, -48)
recipeSearch:SetAutoFocus(false)
recipeSearch:SetMaxLetters(64)
recipeSearch:SetTextInsets(6, 6, 0, 0)
Looks.EditBox(recipeSearch)

local recipeCount = Looks.Text(recipePicker, "GameFontDisableSmall")
recipeCount:SetPoint("TOPRIGHT", recipePicker, "TOPRIGHT", -18, -52)

local recipePickerInset = Core.makeInset(recipePicker)
recipePickerInset:SetPoint("TOPLEFT", recipePicker, "TOPLEFT", 10, -78)
recipePickerInset:SetPoint("BOTTOMRIGHT", recipePicker, "BOTTOMRIGHT", -10, 40)

local recipePickerScroll = CreateFrame("ScrollFrame", nil, recipePickerInset, "UIPanelScrollFrameTemplate")
recipePickerScroll:SetPoint("TOPLEFT", recipePickerInset, "TOPLEFT", 6, -6)
recipePickerScroll:SetPoint("BOTTOMRIGHT", recipePickerInset, "BOTTOMRIGHT", -26, 6)
local recipePickerContent = CreateFrame("Frame", nil, recipePickerScroll)
recipePickerContent:SetSize(502, 1)
Looks.ScrollFrame(recipePickerScroll)
recipePickerScroll:SetScrollChild(recipePickerContent)

local recipePickerEmpty = Looks.Text(recipePickerInset, "GameFontDisable")
recipePickerEmpty:SetPoint("CENTER")

local recipePickerStatus = Looks.Text(recipePicker, "GameFontDisableSmall")
recipePickerStatus:SetPoint("BOTTOMLEFT", recipePicker, "BOTTOMLEFT", 18, 12)

local recipePickerRows = {}
local function renderRecipePicker()
    local query = recipeSearch:GetText():lower()
    local visible = 0
    if query ~= "" then
        for _, recipe in ipairs(allRecipes) do
            if recipe.namelow:find(query, 1, true) or recipe.prof:lower():find(query, 1, true) then
                visible = visible + 1
                local row = recipePickerRows[visible]
                if not row then
                    row = CreateFrame("Button", nil, recipePickerContent)
                    row:SetSize(502, 22)
                    row.icon = Looks.Icon(row, 16)
                    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
                    row.iconButton = CreateFrame("Button", nil, row)
                    row.iconButton:SetSize(16, 16)
                    row.iconButton:SetPoint("LEFT", row, "LEFT", 4, 0)
                    row.iconButton:SetFrameLevel(row:GetFrameLevel() + 1)
                    row.iconButton:SetScript("OnEnter", function(self)
                        if row.recipe then Core.showRecipeTooltip(self, row.recipe.outputId) end
                    end)
                    row.iconButton:SetScript("OnLeave", Core.hideTooltip)
                    row.iconButton:SetScript("OnClick", function(self, ...)
                        local onClick = row:GetScript("OnClick")
                        if onClick then onClick(row, ...) end
                    end)
                    row.label = Looks.Text(row, "GameFontHighlightSmall")
                    row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
                    row.label:SetPoint("RIGHT", row, "RIGHT", -4, 0)
                    row.label:SetJustifyH("LEFT")
                    row.label:SetWordWrap(false)
                    row:SetHighlightTexture("Interface/Buttons/UI-Listbox-Highlight2", "ADD")
                    row:SetScript("OnClick", function(self)
                        if not selectedList then return end
                        for _, saved in ipairs(selectedList.recipes) do
                            if saved.spellId == self.recipe.spellId then
                                recipePickerStatus:SetText("That recipe is already in this list.")
                                return
                            end
                        end
                        selectedList.recipes[#selectedList.recipes + 1] = { spellId = self.recipe.spellId, count = 1 }
                        recipePickerStatus:SetText("Added " .. self.recipe.name .. " to " .. selectedList.name .. ".")
                        renderSavedLists()
                    end)
                    recipePickerRows[visible] = row
                end
                row.recipe = recipe
                row.icon:SetTexture(Core.getItemIcon(recipe.outputId))
                row.label:SetText(recipe.name .. "  |cff888888(" .. recipe.prof .. ")|r")
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", recipePickerContent, "TOPLEFT", 0, -(visible - 1) * 22)
                row:Show()
            end
        end
    end
    for i = visible + 1, #recipePickerRows do recipePickerRows[i]:Hide() end
    recipePickerContent:SetHeight(math.max(visible * 22, 1))
    recipePickerScroll:SetVerticalScroll(0)
    recipeCount:SetText(visible .. (visible == 1 and " recipe" or " recipes"))
    recipePickerEmpty:SetShown(visible == 0)
    recipePickerEmpty:SetText(query == "" and "Search recipes from any profession" or "No recipes match")
end

recipeSearch:SetScript("OnTextChanged", renderRecipePicker)
recipeSearch:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
recipePicker:SetScript("OnHide", function() recipeSearch:ClearFocus() end)
listFrame:HookScript("OnHide", function()
    recipePicker:Hide()
    listNameBox:ClearFocus()
end)

for _, box in ipairs({ listNameBox, recipeSearch, countInput, saveCartNameBox }) do
    box:HookScript("OnEditFocusGained", function() Core.focusCapture:Show() end)
    box:HookScript("OnEditFocusLost", function() Core.focusCapture:Hide() end)
end
Core.focusCapture:HookScript("OnMouseDown", function()
    listNameBox:ClearFocus()
    recipeSearch:ClearFocus()
    countInput:ClearFocus()
    saveCartNameBox:ClearFocus()
end)

addListRecipesBtn:SetScript("OnClick", function()
    if not selectedList then return end
    recipePickerStatus:SetText("Click a recipe to add it to " .. selectedList.name .. ".")
    renderRecipePicker()
    recipePicker:Show()
end)

addListToCartBtn:SetScript("OnClick", function()
    if not selectedList then return end
    local entries, skipped = {}, 0
    for _, item in ipairs(selectedList.recipes) do
        local recipe = Core.recipeBySpell[item.spellId]
        if recipe then
            local count = getListItemCount(item)
            item.count = count
            entries[#entries + 1] = { recipe = recipe, qty = count }
        else
            skipped = skipped + 1
        end
    end
    Core.addRecipesToCart(entries)
    if skipped > 0 then
        print("|cffff6060CraftCalc:|r Skipped " .. skipped .. " unavailable recipe(s).")
    end
end)

deleteListBtn:SetScript("OnClick", function()
    if not selectedList then return end
    local savedLists = getSavedLists()
    if not savedLists then return end
    for i, entry in ipairs(savedLists) do
        if entry == selectedList then
            table.remove(savedLists, i)
            break
        end
    end
    selectedList = nil
    renderSavedLists()
end)

local button = CreateFrame("Button", nil, Core.mainFrame, "UIPanelButtonTemplate")
button:SetSize(64, 22)
button:SetPoint("LEFT", Core.cartButton, "RIGHT", 6, 0)
button:SetText("Lists")
Looks.Button(button)
button:SetScript("OnClick", function()
    if listFrame:IsShown() then
        listFrame:Hide()
    else
        renderSavedLists()
        listFrame:Show()
    end
end)
button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Recipe Lists")
    GameTooltip:AddLine("Create lists and add recipes from any profession.", 1, 1, 1, true)
    GameTooltip:Show()
end)
button:SetScript("OnLeave", Core.hideTooltip)

ns.Lists = {
    button = button,
    frame = listFrame,
    Open = function()
        renderSavedLists()
        listFrame:Show()
    end,
    UpdateCartButton = function() saveCartBtn:SetEnabled(#Core.cart > 0) end,
    OnProfileChanged = function()
        rebuildRecipeCatalog()
        if recipePicker:IsShown() then recipePicker:Hide() end
        if countFrame:IsShown() then countFrame:Hide() end
        if saveCartFrame:IsShown() then saveCartFrame:Hide() end
        selectedListItem = nil
        selectedList = nil
        if listFrame:IsShown() then renderSavedLists() end
    end,
}

Core.layoutForLook(Looks.current)
