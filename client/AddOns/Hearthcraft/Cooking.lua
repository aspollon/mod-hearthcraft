-- The pot over the fire: four places above it, what the bags hold below. S is everything about it; Draw paints it. What
-- comes out, and how good it is, the realm decides.
local H = Hearthcraft
local f, At, Text, Sprite, SCALE = H.frame, H.At, H.Text, H.Sprite, H.scale
local SLOTX = { 166, 327, 487, 648 }
local S = { mode = "mix", pot = {}, n = 1 }
H.S = S
local T, heat, flare = 0, 0.5, 0
local min, max, sin, cos, floor, random = math.min, math.max, math.sin, math.cos, math.floor, math.random
local function Clamp(v, a, b) return max(a or 0, min(b or 1, v)) end

-- ---- which dish lies there ------------------------------------------------------------------------------------------
-- a trainer's recipe is known by what it takes, an own one by exactly what was laid in
local function Match()
  local seen, kinds = {}, 0
  for _, id in ipairs(S.pot) do if not seen[id] then seen[id] = true kinds = kinds + 1 end end
  if kinds == 0 then return end
  if kinds == #S.pot then
    for _, r in pairs(H.recipes) do
      if r.taught and #r.parts == kinds then
        local all = true
        for _, p in ipairs(r.parts) do all = all and seen[p.id] end
        if all then return r end
      end
    end
  end
  local s = {}
  for i, id in ipairs(S.pot) do s[i] = id end
  table.sort(s)
  return H.recipes[table.concat(s, "+")]
end

-- of a dish found long ago there may be several qualities; the realm says which are the same (KIN)
local kin, asked = {}, {}
local function Own(id) return id >= 4940000 and id <= 4949999 end
local function Base(id) if Own(id) then return kin[id] end return id end
local function Count(id)
  local n = GetItemCount(id)
  for x, base in pairs(kin) do if base == id and x ~= id then n = n + GetItemCount(x) end end
  return n
end
H.Count = Count
local function Fits(id) return id and id > 0 and (H.things[id] or Own(id)) end

local function Used(id) local n = 0 for _, x in ipairs(S.pot) do if x == id then n = n + 1 end end return n end
local function Most()
  local r = S.dish
  if not r then return 1 end
  local n = H.portions
  for _, p in ipairs(r.parts) do n = min(n, floor(Count(p.id) / p.count)) end
  return n
end

-- an own dish needs one ingredient at least; a finished dish alone needs something added
local function New() return #S.pot >= 2 or #S.pot == 1 and not Own(S.pot[1]) end

-- ---- the four places --------------------------------------------------------------------------------------------------
local Redraw
local places = {}
for i, x in ipairs(SLOTX) do
  local p = CreateFrame("Button", nil, H.layer[6])
  p:SetSize(92 * SCALE, 92 * SCALE)
  At(p, x, 267)
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetAllPoints()
  p.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  p:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  p:SetScript("OnClick", function()
    if S.mode ~= "mix" or not S.pot[i] then return end
    tremove(S.pot, i)
    S.dish, S.n, S.word = Match(), 1, nil
    PlaySound("igMainMenuOptionCheckBoxOff")
    Redraw()
  end)
  p:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if S.pot[i] then
      GameTooltip:SetHyperlink("item:" .. S.pot[i])
      if S.mode == "mix" then GameTooltip:AddLine("Click to take it out.", 0.7, 0.7, 0.7) end
    else
      GameTooltip:AddLine("Choose from the tray below, drag it here, or Alt-click it in your bags. One ingredient is enough, four are the most.", 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  p:SetScript("OnLeave", function() GameTooltip:Hide() end)
  p.x = x
  places[i] = p
end

local function LayIn(id)
  if S.mode ~= "mix" then return end
  id = Base(id) or 0
  if not Fits(id) then UIErrorsFrame:AddMessage("No cook would put that into a pot.", 1, 0.5, 0.3) return end
  if #S.pot >= 4 then UIErrorsFrame:AddMessage("All four places are taken.", 1, 0.5, 0.3) return end
  if Used(id) >= Count(id) then UIErrorsFrame:AddMessage("You have no more of that.", 1, 0.5, 0.3) return end
  tinsert(S.pot, id)
  S.dish, S.n, S.word = Match(), 1, nil
  PlaySound("igMainMenuOptionCheckBoxOn")
  Redraw()
end
-- dragged from the bags onto a place
for _, p in ipairs(places) do
  local click = p:GetScript("OnClick")
  local function Drop()
    local kind, id = GetCursorInfo()
    if kind ~= "item" then return end
    ClearCursor()
    LayIn(id)
    return true
  end
  p:SetScript("OnReceiveDrag", Drop)
  p:SetScript("OnClick", function(...) if not Drop() then click(...) end end)
end
hooksecurefunc("ContainerFrameItemButton_OnModifiedClick", function(self)
  if IsAltKeyDown() and f:IsShown() then
    local link = GetContainerItemLink(self:GetParent():GetID(), self:GetID())
    if link then LayIn(tonumber(link:match("item:(%d+)"))) end
  end
end)

function H.Choose(r)
  if S.mode == "done" then H.Fresh() end
  if S.mode ~= "mix" then return end
  wipe(S.pot)
  if r.taught then
    for i = 1, min(4, #r.parts) do S.pot[i] = r.parts[i].id end
  else
    for id in r.key:gmatch("%d+") do tinsert(S.pot, tonumber(id)) end
  end
  S.dish, S.n, S.word = r, 1, r.name
  PlaySound("igMainMenuOptionCheckBoxOn")
  Redraw()
end

-- ---- the tray: what the bags hold, and how many -------------------------------------------------------------------------
local bag, bagFrom, bagList = {}, 0, {}
local shelf = CreateFrame("Frame", nil, H.tray)
shelf:SetPoint("TOP", 0, -50)
shelf:SetSize(11 * 38, 36)
for i = 1, 11 do
  local b = CreateFrame("Button", nil, shelf)
  b:SetSize(34, 34)
  b:SetPoint("LEFT", (i - 1) * 38 + 2, 0)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  b.count:SetPoint("BOTTOMRIGHT", -1, 1)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("OnClick", function(self) if self.id then LayIn(self.id) end end)
  b:SetScript("OnEnter", function(self) if self.id then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:SetHyperlink("item:" .. self.id) GameTooltip:Show() end end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  bag[i] = b
end
shelf:EnableMouseWheel(true)
shelf:SetScript("OnMouseWheel", function(_, d) bagFrom = Clamp(bagFrom - d, 0, max(0, #bagList - 11)) Redraw() end)

local function Bags()
  wipe(bagList)
  local seen, ask, fit = {}, {}, {}
  for b = 0, 4 do
    for s = 1, GetContainerNumSlots(b) or 0 do
      local link = GetContainerItemLink(b, s)
      local id = link and tonumber(link:match("item:(%d+)"))
      if id and Own(id) and not kin[id] and not asked[id] and #ask < 15 then asked[id] = true tinsert(ask, id) end
      if id and not Own(id) and not H.things[id] and not asked[id] and #fit < 25 then asked[id] = true tinsert(fit, id) end
      id = id and Base(id)
      if Fits(id) and not seen[id] then seen[id] = true tinsert(bagList, id) end
    end
  end
  if #fit > 0 then H.Ask("FIT " .. table.concat(fit, " ")) end
  if #ask > 0 then H.Ask("KIN " .. table.concat(ask, " ")) end
  bagFrom = Clamp(bagFrom, 0, max(0, #bagList - 11))
end

local function Small(label, x, w, tip)
  local b = CreateFrame("Button", nil, H.tray, "UIPanelButtonTemplate")
  b:SetSize(w, 24)
  b:SetPoint("BOTTOMLEFT", x, 16)
  b:SetText(label)
  if tip then
    b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:AddLine(tip, 1, 1, 1, true) GameTooltip:Show() end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  return b
end
local less, more, most = Small("-", 18, 28), Small("+", 96, 28), Small("Max", 126, 48)
local many = Text(H.tray, 18, 1, 1, 1)
many:SetPoint("CENTER", H.tray, "BOTTOMLEFT", 71, 28)
local why = H.tray:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
why:SetPoint("LEFT", H.tray, "BOTTOMLEFT", 180, 28)
why:SetWidth(240)
why:SetJustifyH("LEFT")
local function Change(n) S.n = Clamp(n, 1, max(1, Most())) Redraw() end
less:SetScript("OnClick", function() Change(S.n - (IsShiftKeyDown() and 5 or 1)) end)
more:SetScript("OnClick", function() Change(S.n + (IsShiftKeyDown() and 5 or 1)) end)
most:SetScript("OnClick", function() Change(Most()) end)

-- ---- the picture --------------------------------------------------------------------------------------------------------
-- the pot stands at 412, 579 and is 367 wide; its opening is round 412, 537; the logs lie on 834
local OX, OY, RX, RY, BASE = 412, 537, 121, 62, 834
local glow = Sprite(1, "puff", 520, 412, 700)
glow:SetBlendMode("ADD")
glow:SetVertexColor(1, 0.5, 0.18)

-- A fire in four sizes. The logs lie still; the flames are cut into strips that sway, higher up more, and leap from one size
-- to the next.
local STRIPS, CUT, WIDE = 12, 0.56, 350
local TALL = WIDE * 273 / 254
local fire, front = {}, {}
for i = 0, 3 do
  local c = H.ART["fire" .. i]
  local function Cut(a, b)
    local t = H.layer[1]:CreateTexture(nil, "ARTWORK")
    t:SetTexture(H.MEDIA .. "Sprites")
    t:SetTexCoord(c[1] / 1024, (c[1] + c[3]) / 1024, (c[2] + c[4] * a) / 1024, (c[2] + c[4] * b) / 1024)
    t:SetSize(WIDE * SCALE, TALL * (b - a) * SCALE)
    return t
  end
  local logs = Cut(CUT, 1)
  At(logs, OX, BASE - TALL * (1 - CUT) / 2)
  fire[i] = { logs = logs }
  for s = 1, STRIPS do fire[i][s] = Cut(CUT * (s - 1) / STRIPS, CUT * s / STRIPS) end
  front[i] = Sprite(5, "front" .. i, WIDE, OX, BASE - WIDE * 137 / 254 / 2)
end
local function Noise(t) return sin(t * 2.3) * 0.5 + sin(t * 5.1 + 1.3) * 0.3 + sin(t * 9.7 + 4) * 0.2 end
local function Burn(on)
  local v = on and Clamp(heat + Noise(T * 1.5) * 0.42 * min(1, heat), 0, 3) or -2
  local a = floor(v)
  for i = 0, 3 do
    local alpha = i == a and (a < 3 and 1 - (v - a) * 0.35 or 1) or i == a + 1 and v - a or 0
    local x = fire[i]
    front[i]:SetAlpha(alpha)
    x.logs:SetAlpha(alpha)
    for s = 1, STRIPS do
      local t = x[s]
      t:SetAlpha(alpha)
      if alpha > 0 then
        local u = 1 - (s - 1) / STRIPS
        local lift = 1 + u * 0.06 * Noise(T * 2.1 + i)
        local tall = TALL * CUT / STRIPS * lift
        t:SetHeight((tall + 1) * SCALE)
        At(t, OX + u * u * (sin(T * 6.3 - u * 5.5 + i) * 13 + sin(T * 10.7 - u * 9) * 6), BASE - TALL * (1 - CUT) - TALL * CUT * u * lift + tall / 2)
      end
    end
  end
end

local pots = { [0] = Sprite(2, "pot0", 367, OX, 579), Sprite(2, "pot1", 367, OX, 579), Sprite(2, "pot3", 367, OX, 579) }
-- what swims in it: round pieces, four of each thing
local bits = {}
for i = 1, 16 do
  local t = H.layer[3]:CreateTexture(nil, "ARTWORK")
  t:SetSize(46 * SCALE, 46 * SCALE)
  t:Hide()
  bits[i] = t
end
local function Round(t, icon) if not SetPortraitToTexture or not pcall(SetPortraitToTexture, t, icon) then t:SetTexture(icon) end end
local bubbles = {}
for i = 1, 9 do bubbles[i] = Sprite(3, "ring", 16) bubbles[i]:Hide() end
local spoon = H.layer[3]:CreateTexture(nil, "OVERLAY")
do
  local c = H.ART.ladle
  spoon:SetTexture(H.MEDIA .. "Sprites")
  spoon:SetTexCoord(c[1] / 1024, (c[1] + c[3]) / 1024, c[2] / 1024, (c[2] + c[4]) / 1024)
  spoon:SetSize(230 * SCALE, 230 * SCALE)
  spoon:Hide()
end
local rim = Sprite(4, "rim", 367, OX, 579)
-- a new dish: the hearth breathes
local breath = Sprite(4, "puff", 600, OX, OY)
breath:SetBlendMode("ADD")
breath:SetVertexColor(1, 0.8, 0.42)
local shine = H.layer[2]:CreateTexture(nil, "ARTWORK")
shine:SetTexture("Interface\\Cooldown\\starburst")
shine:SetBlendMode("ADD")
At(shine, OX, 610)
local dish = Sprite(4, "dish1", 350, OX, 615)
local flash = Sprite(6, "puff", 760, OX, 600)
flash:SetBlendMode("ADD")
flash:SetAlpha(0)
local fly = {}
for i = 1, 4 do
  local t = H.layer[7]:CreateTexture(nil, "ARTWORK")
  t:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  t:Hide()
  fly[i] = t
end

local puffs, sparks = {}, {}
for i = 1, 24 do puffs[i] = Sprite(5, "puff", 60) puffs[i]:Hide() end
for i = 1, 14 do sparks[i] = Sprite(5, "dot", 5) sparks[i]:SetBlendMode("ADD") sparks[i]:Hide() end
local function Free(list) for _, p in ipairs(list) do if not p.life then p.life, p.s = 0, random() p:Show() return p end end end
local function Puff(x, y, dark) local p = Free(puffs) if p then p.x, p.y, p.dark = x, y, dark end end

local go = CreateFrame("Button", nil, H.layer[6])
go:SetSize(262 * SCALE, 66 * SCALE)
At(go, 407, 912)
go.text = Text(go, 18)
go.text:SetPoint("CENTER")
local function Go(text, enabled)
  go.text:SetText(text)
  if enabled then go:Enable() go.text:SetTextColor(1, 0.87, 0.56) else go:Disable() go.text:SetTextColor(0.62, 0.51, 0.36) end
end

-- what came out tells about itself
local bowl = CreateFrame("Button", nil, H.layer[6])
bowl:SetSize(340 * SCALE, 290 * SCALE)
At(bowl, OX, 615)
bowl:SetScript("OnEnter", function(self)
  if not S.entry then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetHyperlink("item:" .. S.entry)
  GameTooltip:Show()
end)
bowl:SetScript("OnLeave", function() GameTooltip:Hide() end)
bowl:SetScript("OnClick", function()
  local _, link = GetItemInfo(S.entry or 0)
  if link and IsShiftKeyDown() then ChatEdit_InsertLink(link) end
end)

-- ---- from one part to the next ------------------------------------------------------------------------------------------------
function H.Fresh()
  wipe(S)
  S.mode, S.pot, S.n = "mix", {}, 1
  GameTooltip:Hide()
  Redraw()
end

function H.on.COOKING(_, _, new, burnt)
  if S.mode ~= "ask" then return end
  S.mode, S.t, S.spin, S.body, S.char, S.new, S.burnt = "cook", 0, 0, 0, 0, new == "1", burnt == "1"
  S.inside = {}
  for i = 1, 4 do fly[i].t = nil fly[i]:Hide() end
  for i, t in ipairs(bits) do
    local id = S.pot[floor((i - 1) / 4) + 1]
    t:Hide()
    if id then Round(t, GetItemIcon(id)) end
  end
  PlaySoundFile("Sound\\Spells\\FireNova.wav")
  Redraw()
end

function H.on.KIN(list)
  for id, base in list:gmatch("(%d+):(%d+)") do kin[tonumber(id)] = tonumber(base) end
  if f:IsShown() and S.mode == "mix" then Redraw() end
end

function H.on.FAIL(why)
  if S.mode ~= "done" then S.mode = "mix" end
  S.word, S.trouble = why, true
  if not f:IsShown() then UIErrorsFrame:AddMessage(why, 1, 0.5, 0.3) end
  Redraw()
end

function H.on.DONE(entry, count, quality, fresh, word)
  S.mode, S.entry, S.count, S.quality, S.fresh, S.word = "done", tonumber(entry), tonumber(count) or 1, tonumber(quality) or 0, fresh == "1", word
  S.pop, flare = 0, 1
  PlaySound(S.quality == 0 and "igQuestFailed" or S.quality >= 4 and "LEVELUPSOUND" or "igQuestLogOpen")
  dish:Art("dish" .. min(S.quality, 3))
  Redraw()
end

go:SetScript("OnClick", function()
  if S.mode == "mix" then
    S.mode, S.word, S.trouble, S.t = "ask", nil, nil, 0
    H.Ask("COOK " .. (S.dish and S.dish.key or "-") .. " " .. S.n .. (S.dish and "" or " " .. table.concat(S.pot, " ")))
    Redraw()
  elseif S.mode == "done" then
    PlaySound("igMainMenuOptionCheckBoxOn")
    H.Fresh()
  end
end)

-- ---- what stands still between two moments ----------------------------------------------------------------------------------------
local WORD = { [0] = "Burnt", "Common", "Uncommon", "Rare", "Epic", "Legendary" }
function Redraw()
  local mode = S.mode
  local mix = mode == "mix" or mode == "ask"
  S.n = Clamp(S.n or 1, 1, max(1, Most()))
  for i, p in ipairs(places) do
    local id, inside = S.pot[i], mode == "done" or mode == "cook" and S.inside[i]
    p.icon:SetTexture(id and GetItemIcon(id) or nil)
    p.icon:SetAlpha(inside and 0.25 or 1)
  end
  Bags()
  for i, b in ipairs(bag) do
    local id = bagList[bagFrom + i]
    b.id = id
    if id and mix then
      b.icon:SetTexture(GetItemIcon(id))
      b.count:SetText(Count(id))
      b.icon:SetAlpha(Used(id) > 0 and 0.55 or 1)
      b:Show()
    else
      b:Hide()
    end
  end
  for _, x in ipairs({ less, more, most, many, why }) do if mix then x:Show() else x:Hide() end end
  local color = mode == "done" and (S.quality == 0 and { 0.7, 0.67, 0.63 } or { GetItemQualityColor(S.quality) })
  H.title:SetText(mode == "done" and WORD[S.quality] or "Cooking")
  if color then H.title:SetTextColor(color[1], color[2], color[3]) else H.title:SetTextColor(1, 0.87, 0.56) end
  if mix then
    many:SetText(S.n)
    local m = Most()
    if S.n > 1 then less:Enable() else less:Disable() end
    if S.n < m then more:Enable() most:Enable() else more:Disable() most:Disable() end
    if S.dish then why:SetText(m < 1 and "|cffff8060not enough of it|r" or S.n == 1 and "portion" or "portions")
    elseif New() then why:SetText(H.invent and "a new dish, one portion" or "") else why:SetText("") end
    Go(mode == "ask" and "..." or "Prepare", mode == "mix" and ((S.dish and m >= 1) or (not S.dish and New() and H.invent)))
    if S.word then H.Say(S.trouble and "|cffff9070" .. S.word .. "|r" or S.word, "")
    elseif H.skilled == false then H.Say("You have never learned to cook.", "A cooking trainer in any city will show you.")
    elseif #bagList == 0 then H.Say("No ingredients in your bags.", "Anything one can eat or drink, spices, and dishes somebody cooked before.")
    elseif #S.pot == 0 then H.Say("What shall we cook?", "Choose one to four things below, or a recipe from your cookbook.")
    elseif S.dish then H.Say(S.dish.name, "You know this recipe.")
    elseif not New() then H.Say("This is a finished dish already.", "Add something to it, and it may become something new.")
    else H.Say("Nobody has told you what comes of this.", "Prepare it and find out.") end
  elseif mode == "cook" then
    Go("...", false)
    H.Say(S.new and "Something new is simmering..." or S.dish and S.dish.name or "It simmers.",
      S.new and "Nobody has cooked this before." or S.n > 1 and S.n .. " portions" or "")
  elseif mode == "done" then
    Go(S.quality > 0 and "Into the bag" or "Clean the pot", true)
    local name = GetItemInfo(S.entry)
    S.named = name ~= nil
    H.Say(string.format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255) .. (name or "...") .. (S.count > 1 and " x " .. S.count or "") .. "|r",
      S.word and S.word ~= "" and S.word or S.fresh and "|cffffff00A new recipe for your cookbook!|r" or S.quality >= 4 and "They will talk about this one." or "")
  end
  if mode == "done" then dish:Show() shine:Show() bowl:Show() else dish:Hide() shine:Hide() bowl:Hide() end
  for i = 0, 2 do if mode == "done" then pots[i]:Hide() else pots[i]:Show() end end
  if mode ~= "cook" then
    for _, t in ipairs(bits) do t:Hide() end
    for _, t in ipairs(bubbles) do t:Hide() end
    for _, t in ipairs(fly) do t.t = nil t:Hide() end
    spoon:Hide()
    rim:Hide()
  else
    rim:Show()
  end
end
H.Redraw = Redraw

-- ---- time -------------------------------------------------------------------------------------------------------------------------------
local function Simmer(dt)
  S.t = S.t + dt
  for i, id in ipairs(S.pot) do
    local t = fly[i]
    if not S.inside[i] and S.t > 0.2 + (i - 1) * 0.42 then
      S.inside[i], t.t = true, 0
      places[i].icon:SetAlpha(0.25)
      t:SetTexture(GetItemIcon(id))
      t:Show()
    end
    if t.t then
      t.t = t.t + dt * 2
      if t.t >= 1 then
        t.t = nil
        t:Hide()
        for k = i * 4 - 3, i * 4 do bits[k]:Show() end
        for _ = 1, 4 do Puff(OX - 50 + random() * 100, OY - 10) end
        PlaySound("igMiniMapZoomIn")
      else
        At(t, places[i].x + (OX - places[i].x) * t.t, 267 + (OY - 267) * t.t - sin(t.t * 3.14) * 40)
        t:SetSize((86 - t.t * 30) * SCALE, (86 - t.t * 30) * SCALE)
      end
    end
  end
  if S.t > #S.pot * 0.42 + 0.5 then
    S.spin, S.body = S.spin + dt * 2.1, Clamp(S.body + dt * 0.4)
    if not spoon:IsShown() then spoon:Show() end
    spoon:SetAlpha(Clamp(S.spin * 1.5))
    At(spoon, OX + cos(S.spin) * 58 + 62, OY + sin(S.spin) * 26 - 64)
  end
  if S.burnt and S.t > 2.4 then S.char = Clamp(S.char + dt * 0.6) end
  for k, t in ipairs(bits) do
    if t:IsShown() then
      local i, n = floor((k - 1) / 4) + 1, (k - 1) % 4
      local a, r = n * 1.57 + i * 0.5 + S.spin * (1 - 0.08 * n), 0.4 + 0.34 * ((n * 37 + i * 23) % 10) / 10
      At(t, OX + cos(a) * RX * r, OY + 6 + sin(a) * RY * r + sin(T * 3 + n * 2 + i) * 2)
      local c = S.body * 0.5
      if S.char > 0 then t:SetVertexColor(1 - S.char * 0.7, 1 - S.char * 0.78, 1 - S.char * 0.82) else t:SetVertexColor(1, 1 - c * 0.24, 1 - c * 0.7) end
    end
  end
  for i, t in ipairs(bubbles) do
    local q = (T * (0.9 + i % 3 * 0.3) + i * 0.37) % 1
    local a, r = i * 2.4, 0.8 * (i * 7 % 10) / 10
    t:Show()
    t:SetAlpha(0.5 * (1 - q))
    t:SetSize((6 + q * 18) * SCALE, (6 + q * 18) * SCALE)
    t:Go(OX + cos(a) * RX * r, OY + 4 + sin(a) * RY * r)
  end
end

local function Draw(dt)
  local mode = S.mode
  local cook, done = mode == "cook", mode == "done"
  heat = heat + ((cook and 2.3 or 0.55) - heat) * min(1, dt * 2)
  glow:SetAlpha(Clamp(0.16 + heat * 0.2 + sin(T * 9) * 0.03))
  Burn(not done)
  if cook then Simmer(dt) elseif mode == "ask" then
    S.t = (S.t or 0) + dt
    if S.t > 12 then S.mode, S.word, S.trouble = "mix", "The realm does not answer.", true Redraw() end
  end
  pots[1]:SetAlpha(cook and S.body * 0.85 or 0)
  pots[2]:SetAlpha(cook and S.char or 0)
  breath:SetAlpha(cook and S.new and S.t > #S.pot * 0.42 + 1 and 0.12 + 0.3 * (0.5 + 0.5 * sin(T * 3.2)) or 0)
  if done then
    S.pop = min(1, S.pop + dt * 3)
    local w = 350 * (0.7 + 0.3 * sin(S.pop * 1.9) / 0.946) * SCALE
    dish:SetSize(w, w * 223 / 254)
    local q = S.quality
    local s = (q >= 2 and 600 + 50 * sin(T * 2) or 1) * SCALE
    shine:SetSize(s, s)
    shine:SetAlpha(q >= 2 and 0.3 + q * 0.11 or 0)
    if q >= 2 then shine:SetVertexColor(GetItemQualityColor(q)) end
    if not S.named and GetItemInfo(S.entry) then Redraw() end
  end
  if flare > 0 then
    flare = max(0, flare - dt * 1.8)
    if S.quality and S.quality > 0 then flash:SetVertexColor(GetItemQualityColor(S.quality)) else flash:SetVertexColor(0.3, 0.2, 0.15) end
    flash:SetAlpha(flare * 0.9)
  end
  -- steam, smoke and sparks
  if random() < dt * (cook and 12 or done and S.quality > 0 and 4 or mode == "mix" and 1.5 or 0) then Puff(OX - 90 + random() * 180, OY - 14) end
  if (cook and S.char > 0.1 or done and S.quality == 0) and random() < dt * 8 then Puff(OX - 90 + random() * 180, OY, true) end
  for _, x in ipairs(puffs) do
    if x.life then
      x.life = x.life + dt * 0.65
      if x.life >= 1 then x.life = nil x:Hide()
      else
        x:Go(x.x + sin(x.life * 5 + x.s * 6) * 12, x.y - x.life * 145)
        local w = (30 + x.life * 80) * SCALE
        x:SetSize(w, w)
        if x.dark then x:SetVertexColor(0.2, 0.16, 0.15) x:SetAlpha(0.6 * (1 - x.life)) else x:SetVertexColor(1, 0.97, 0.92) x:SetAlpha(0.32 * (1 - x.life)) end
      end
    end
  end
  if not done and random() < dt * heat * 6 then
    local x = Free(sparks)
    if x then x.x, x.y, x.up = OX - 95 + random() * 190, 735 + random() * 50, 110 + random() * 150 x:SetVertexColor(1, 0.45 + random() * 0.3, 0.2) end
  end
  for _, x in ipairs(sparks) do
    if x.life then
      x.life = x.life + dt * 1.3
      if x.life >= 1 then x.life = nil x:Hide() else x:Go(x.x + sin(T * 7 + x.s * 9) * 9, x.y - x.life * x.up) x:SetAlpha(1 - x.life) end
    end
  end
end

f:SetScript("OnUpdate", function(_, dt)
  dt = min(dt, 0.1)
  T = T + dt
  Draw(dt)
end)

-- ---- coming and going ----------------------------------------------------------------------------------------------------------------------
f:SetScript("OnShow", function()
  PlaySound("igCharacterInfoOpen")
  H.Ask("HELLO")
  H.Ask("BOOK")
  if S.mode ~= "cook" and S.mode ~= "ask" then H.Fresh() end   -- a pot on the fire simmers on while nobody looks
  if not (HearthcraftDB and HearthcraftDB.nobook) then H.ShowBook() end
end)
f:SetScript("OnHide", function() PlaySound("igCharacterInfoClose") end)
local ev = CreateFrame("Frame")
ev:RegisterEvent("BAG_UPDATE")
ev:SetScript("OnEvent", function() if f:IsShown() and S.mode == "mix" then Redraw() end end)
