-- The cookbook beside the hearth, a tree like the reliquary's: where a dish comes from, its main ingredient, the recipe,
-- and below it, further in, every recipe that takes the same things and one or two more.
local H = Hearthcraft
H.recipes = {}
local recipes, coming, open = H.recipes, nil, {}
local ROWS, HEIGHT = 22, 22

local b = CreateFrame("Frame", "HearthcraftBook", H.frame)
b:SetSize(370, 550)            -- as large as the Book of Embers: the two belong on one shelf
b:SetPoint("TOPLEFT", H.frame, "TOPRIGHT", -4, -30)
b:EnableMouse(true)
b:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
  tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
b:SetBackdropColor(0.45, 0.3, 0.2, 1)
b:Hide()

local head = H.Text(b, 18)
head:SetPoint("TOP", 0, -16)
head:SetText("Cookbook")
local none = H.Text(b, 14, 0.9, 0.8, 0.65)
none:SetPoint("CENTER")
none:SetWidth(280)

local search = CreateFrame("EditBox", "HearthcraftSearch", b, "InputBoxTemplate")
search:SetSize(300, 20)
search:SetPoint("TOP", 4, -42)
search:SetAutoFocus(false)
search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
local hint = search:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
hint:SetPoint("LEFT", 2, 0)
hint:SetText("Search a dish or an ingredient")

local scroll = CreateFrame("ScrollFrame", "HearthcraftBookScroll", b, "FauxScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 14, -68)
scroll:SetPoint("BOTTOMRIGHT", -36, 16)

-- whether everything a dish takes is also in the other one, and the other has more
local function Within(a, c)
  if #a >= #c then return false end
  local left = {}
  for _, x in ipairs(c) do left[x.id] = (left[x.id] or 0) + 1 end
  for _, x in ipairs(a) do
    if (left[x.id] or 0) == 0 then return false end
    left[x.id] = left[x.id] - 1
  end
  return true
end

local lines = {}
-- a list of recipes as branches: the shorter first, each below the longest one it grew out of; and below a dish
-- whatever it went into itself
local function Hang(list, depth, above, grown)
  table.sort(list, function(x, y) if #x.parts ~= #y.parts then return #x.parts < #y.parts end return x.name < y.name end)
  local children, roots = {}, {}
  for i, r in ipairs(list) do
    local parent
    for k = i - 1, 1, -1 do if Within(list[k].parts, r.parts) then parent = list[k] break end end
    if parent then children[parent] = children[parent] or {} tinsert(children[parent], r) else roots[#roots + 1] = r end
  end
  local function Add(r, d, parent)
    lines[#lines + 1] = { depth = math.min(d, 9), recipe = r, parent = parent }
    for _, c in ipairs(children[r] or {}) do Add(c, d + 1, r) end
    if grown[r] then Hang(grown[r], d + 1, r, grown) end
  end
  for _, r in ipairs(roots) do Add(r, depth, above) end
end

local function Build()
  wipe(lines)
  local want = search:GetText():lower()
  local tree, tops, hit, made, grown = {}, {}, {}, {}, {}
  for _, r in pairs(recipes) do
    if want == "" or r.name:lower():find(want, 1, true) or r.text:lower():find(want, 1, true) then hit[r] = true end
    if not made[r.entry] or r.key < made[r.entry].key then made[r.entry] = r end
  end
  -- what a finished dish went into hangs below that dish
  for r in pairs(hit) do
    r.from = nil
    if not r.taught then
      for _, x in ipairs(r.parts) do
        local from = made[x.id]
        if from and from ~= r and hit[from] then
          r.from = from
          grown[from] = grown[from] or {}
          tinsert(grown[from], r)
          break
        end
      end
    end
  end
  for r in pairs(hit) do
    if not r.from then
      local top = r.taught and "Learned from a trainer" or "Own discoveries"
      if not tree[top] then tree[top] = {} tops[#tops + 1] = top end
      tree[top][r.main] = tree[top][r.main] or {}
      tinsert(tree[top][r.main], r)
    end
  end
  table.sort(tops)
  for _, top in ipairs(tops) do
    local twigs, n = {}, 0
    for name, list in pairs(tree[top]) do twigs[#twigs + 1] = name n = n + #list end
    table.sort(twigs)
    local shut = open[top] == false and want == ""
    lines[#lines + 1] = { depth = 0, label = top .. " |cffb09a78(" .. n .. ")|r", key = top, shut = shut }
    if not shut then
      for _, twig in ipairs(twigs) do
        local list, key = tree[top][twig], top .. "/" .. twig
        local closed = open[key] == false and want == ""
        lines[#lines + 1] = { depth = 1, label = twig .. " |cffb09a78(" .. #list .. ")|r", key = key, shut = closed }
        if not closed then
          Hang(list, 2, nil, grown)
        end
      end
    end
  end
end

-- what a grown recipe has that the one above it has not
local function More(r, parent)
  local left, out = {}, {}
  if r.from == parent then left[parent.entry] = 1 else
  for _, x in ipairs(parent.parts) do left[x.id] = (left[x.id] or 0) + 1 end
  end
  for _, x in ipairs(r.parts) do
    if (left[x.id] or 0) > 0 then left[x.id] = left[x.id] - 1 else out[#out + 1] = x.name end
  end
  return "+ " .. table.concat(out, " + ")
end

local function Color(q) local _, _, _, c = GetItemQualityColor(q) return c and (c:sub(1, 2) == "|c" and c or "|c" .. c) or "|cffffffff" end
local rows = {}
local function Draw()
  local from = FauxScrollFrame_GetOffset(scroll)
  FauxScrollFrame_Update(scroll, #lines, ROWS, HEIGHT)
  for i, row in ipairs(rows) do
    local l = lines[from + i]
    row.line = l
    if l then
      local x = 4 + l.depth * 14
      row.icon:ClearAllPoints()
      row.icon:SetPoint("LEFT", x, 0)
      if l.recipe then
        local r = l.recipe
        row.icon:SetTexture(GetItemIcon(r.entry) or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.text:SetText(Color(r.quality) .. r.name .. "|r |cffd8c39a" .. (l.parent and More(r, l.parent) or r.text) .. "|r")
      else
        row.icon:SetTexture(l.shut and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
        row.text:SetText("|cffffdf8e" .. l.label .. "|r")
      end
      row.text:SetWidth(row:GetWidth() - x - 24)
      row:Show()
    else
      row:Hide()
    end
  end
  none:SetText(next(recipes) == nil and "Still empty.\n\nA cooking trainer teaches the first dishes. Whatever you invent yourself is written down here, too."
    or #lines == 0 and "Nothing in the book sounds like that." or "")
end
local function Fresh() Build() Draw() end
scroll:SetScript("OnVerticalScroll", function(self, offset) FauxScrollFrame_OnVerticalScroll(self, offset, HEIGHT, Draw) end)
search:SetScript("OnTextChanged", function(self) if self:GetText() == "" then hint:Show() else hint:Hide() end Fresh() end)

for i = 1, ROWS do
  local row = CreateFrame("Button", nil, b)
  row:SetSize(316, HEIGHT)
  row:SetPoint("TOPLEFT", 14, -68 - (i - 1) * HEIGHT)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
  row.text:SetJustifyH("LEFT")
  row.text:SetHeight(HEIGHT)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row:SetScript("OnClick", function(self)
    local l = self.line
    if not l then return end
    if l.recipe then
      if IsShiftKeyDown() then
        local _, link = GetItemInfo(l.recipe.entry)
        if link then ChatEdit_InsertLink(link) end
      else
        H.Choose(l.recipe)
      end
    else
      open[l.key] = l.shut and true or false
      Fresh()
    end
  end)
  row:SetScript("OnEnter", function(self)
    local r = self.line and self.line.recipe
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. r.entry)
    GameTooltip:AddLine(" ")
    for _, x in ipairs(r.parts) do
      local have = H.Count(x.id)
      GameTooltip:AddLine(x.count .. " x " .. x.name .. " (" .. have .. ")", have >= x.count and 0.85 or 1, have >= x.count and 0.76 or 0.4, have >= x.count and 0.6 or 0.3)
    end
    if r.by ~= "" then GameTooltip:AddLine("First cooked by " .. r.by, 1, 0.6, 0.25) end
    GameTooltip:AddLine("Click to cook it. Shift-click to link it.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  rows[i] = row
end

-- the realm sends the whole book when the window opens, and single dishes as they change
function H.on.CLEAR() coming = {} end
function H.on.DISH(key, entry, quality, from, main, name, by, list)
  local r = { key = key, entry = tonumber(entry), quality = tonumber(quality) or 1, taught = from == "T", main = main, name = name, by = by or "", parts = {} }
  local names = {}
  for id, count, what in (list or ""):gmatch("(%d+):(%d+):([^;]*)") do
    -- an own dish may take the same thing twice; a trainer's says how many
    if r.taught then
      tinsert(r.parts, { id = tonumber(id), count = tonumber(count), name = what })
      names[#names + 1] = (count ~= "1" and count .. " " or "") .. what
    else
      tinsert(r.parts, { id = tonumber(id), count = tonumber(count), name = count ~= "1" and count .. " " .. what or what })
      names[#names + 1] = r.parts[#r.parts].name
    end
  end
  r.text = table.concat(names, " + ")
  if coming then coming[key] = r else recipes[key] = r if b:IsShown() then Fresh() end end
end
function H.on.READY()
  if coming then
    wipe(recipes)
    for k, r in pairs(coming) do recipes[k] = r end
    coming = nil
  end
  if b:IsShown() then Fresh() end
  if H.frame:IsShown() then H.Redraw() end
end
function H.ShowBook() b:Show() Fresh() end
function H.ToggleBook()
  HearthcraftDB = HearthcraftDB or {}
  if b:IsShown() then b:Hide() HearthcraftDB.nobook = true else H.ShowBook() HearthcraftDB.nobook = nil end
  PlaySound("igSpellBookOpen")
end

-- the same book in the window as at the reliquary, and the same question mark
local tab = CreateFrame("Button", nil, H.layer[6])
tab:SetSize(34, 34)
H.At(tab, 712, 395)
tab:SetNormalTexture("Interface\\Icons\\INV_Misc_Book_09")
tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
tab:SetScript("OnClick", H.ToggleBook)
tab:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:AddLine("Cookbook") GameTooltip:AddLine("Every dish you can cook.", 1, 1, 1) GameTooltip:Show() end)
tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
local ask = CreateFrame("Button", nil, H.layer[6])
ask:SetSize(24, 24)
H.At(ask, 102, 395)
ask:SetNormalTexture("Interface\\GossipFrame\\ActiveQuestIcon")
ask:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
ask:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine("How does this work?")
  GameTooltip:AddLine("Lay one to four things into the places above the pot and press Prepare. Order makes no difference.", 1, 1, 1, true)
  GameTooltip:AddLine("What a trainer taught you is in the cookbook. Anything else you lay in becomes a dish of your own, and it is written down there, too.", 1, 1, 1, true)
  GameTooltip:AddLine("The colour of a new dish is found out once and stays. More and better ingredients help.", 1, 0.82, 0, true)
  GameTooltip:AddLine("A new dish may burn at the first try. What you know never fails.", 1, 0.82, 0, true)
  GameTooltip:Show()
end)
ask:SetScript("OnLeave", function() GameTooltip:Hide() end)
-- whoever likes the game's own window better
local plain = CreateFrame("Button", nil, H.layer[6])
plain:SetSize(26, 26)
H.At(plain, 712, 462)
plain:SetNormalTexture("Interface\\Icons\\INV_Misc_Note_01")
plain:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
plain:SetScript("OnClick", function() H.Standard() end)
plain:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:AddLine("Standard view") GameTooltip:AddLine("Cooking opens the game's own window from now on. A button there leads back.", 1, 1, 1, true) GameTooltip:Show() end)
plain:SetScript("OnLeave", function() GameTooltip:Hide() end)
H.Lines = function() Build() return lines end   -- for the tests
