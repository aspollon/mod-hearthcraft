-- The round at the fire. S is everything about it; Step moves it on, Draw paints it.
local H = Hearthcraft
local f, At, Text, Sprite, SCALE = H.frame, H.At, H.Text, H.Sprite, H.scale
local SOCKET, SLOTX, SY = { 246, 407, 569 }, { 166, 327, 487, 648 }, 779
local WID = 0.095                         -- half the golden field
local WORD = { [0] = "Burnt", "Simple", "Fine", "Masterful" }
local S = { mode = "mix", pot = {} }
H.S = S
local T, show, pumpA, spin, ladle = 0, 0.5, 0, 0, 0
local min, max, sin, cos, floor, abs, random = math.min, math.max, math.sin, math.cos, math.floor, math.abs, math.random
local function Clamp(v, a, b) return max(a or 0, min(b or 1, v)) end

-- every ingredient wants its own heat, always the same
local function Wants(id) return 0.36 + (id * 7 % 37) / 100 end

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

-- a dish counts as itself however well it was cooked; the realm says which are the same (KIN)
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
local function Seconds() return H.base + H.perThing * #S.pot + H.perPortion * (S.n - 1) end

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
  p.tick = Sprite(7, "tick", 58, x, 267)
  p.tick:SetVertexColor(0.56, 0.9, 0.48)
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
local WHITE = "Interface\\Buttons\\WHITE8X8"
local glow = Sprite(1, "puff", 520, 407, 620)
glow:SetBlendMode("ADD")
glow:SetVertexColor(1, 0.5, 0.18)
local fire, front, pots = {}, {}, {}
for i = 0, 3 do
  fire[i] = Sprite(1, "fire" .. i, 250, 407, 694 - 250 * 273 / 254 / 2)
  front[i] = Sprite(5, "front" .. i, 250, 407, 694 - 250 * 137 / 254 / 2)
  pots[i] = Sprite(2, "pot" .. i, 262, 411, 512)
end
local spoon = Sprite(3, "ladle", 165, 411, 440)
local rim = Sprite(4, "rim", 262, 411, 512)
local dish = Sprite(4, "dish1", 290, 407, 555)
local shine = H.layer[2]:CreateTexture(nil, "ARTWORK")
shine:SetTexture("Interface\\Cooldown\\starburst")
shine:SetBlendMode("ADD")
At(shine, 407, 550)
local fall = H.layer[4]:CreateTexture(nil, "OVERLAY")
fall:SetTexCoord(0.07, 0.93, 0.07, 0.93)
fall:SetSize(60 * SCALE, 60 * SCALE)
fall:Hide()

-- the gauges: 25 wide, from 668 up to 421; both ends are round, so the colours keep clear of them
local function Bar(x, layer, blend)
  local t = H.layer[1]:CreateTexture(nil, layer or "ARTWORK")
  t:SetTexture(WHITE)
  t.x = x
  function t:Span(a, b)      -- from a to b, 0 at the bottom and 1 at the top
    a, b = Clamp(a), Clamp(b)
    if b - a < 0.003 then self:Hide() return end
    self:ClearAllPoints()
    self:SetPoint("BOTTOM", f, "TOPLEFT", self.x * SCALE, -(663 - a * 237) * SCALE)
    self:SetSize(23 * SCALE, (b - a) * 237 * SCALE)
    self:Show()
  end
  if blend then t:SetBlendMode(blend) end
  return t
end
local function GY(v) return 663 - Clamp(v) * 237 end
local cold, warm = Bar(130, "BORDER"), Bar(130, "BORDER")
cold:Span(0.02, 0.5) cold:SetGradient("VERTICAL", 0.12, 0.17, 0.22, 0.4, 0.24, 0.09)
warm:Span(0.5, 0.98) warm:SetGradient("VERTICAL", 0.4, 0.24, 0.09, 0.42, 0.05, 0.04)
local field, ready, done = Bar(130), Bar(684, "BORDER"), Bar(684)
field:SetVertexColor(1, 0.84, 0.37)
ready:SetVertexColor(0.75, 0.62, 0.28)
local needle, needle2 = Sprite(6, "pointer", 92, 94, 663), Sprite(6, "pointer", 92, 720, 663)
do
  local l, t, _, bo, r = needle2:GetTexCoord()
  if r then needle2:SetTexCoord(r, l, t, bo) end
end

-- the three rings
local rings, socket = {}, {}
for i, name in ipairs({ "Heat", "Add", "Stir" }) do
  local b = CreateFrame("Button", "Hearthcraft" .. name, H.layer[6])
  b:SetSize(112 * SCALE, 112 * SCALE)
  At(b, SOCKET[i], SY)
  b:RegisterForClicks("LeftButtonDown")
  b.glow = Sprite(5, "dot", 92, SOCKET[i], SY)
  b.glow:SetVertexColor(1, 0.8, 0.37)
  b.label = Text(H.layer[7], 15)
  At(b.label, SOCKET[i], 850)
  b.label:SetText(name)
  socket[i] = b
end
local bellows, spoonIcon = Sprite(6, "bellows", 78, SOCKET[1], SY), Sprite(6, "ladle", 76, SOCKET[3], SY)
local nextIcon = H.layer[6]:CreateTexture(nil, "ARTWORK")
nextIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
nextIcon:SetSize(66 * SCALE, 66 * SCALE)
At(nextIcon, SOCKET[2], SY)
local ring = Sprite(7, "ring", 120, SOCKET[2], SY)
local beads = {}
for i = 1, 24 do
  local a = math.pi / 2 - (i - 0.5) / 24 * 2 * math.pi
  beads[i] = Sprite(6, "dot", 13, SOCKET[3] + cos(a) * 52, SY - sin(a) * 52)
end

local puffs = {}
for i = 1, 22 do
  puffs[i] = Sprite(5, "puff", 60)
  puffs[i]:Hide()
end
local function Puff(x, y, a)
  for _, p in ipairs(puffs) do
    if not p.life then p.life, p.x, p.y, p.a, p.s = 0, x, y, a or 1, random() p:Show() return end
  end
end

local flash = Text(H.layer[7], 24)
flash:Hide()
local function Flash(text, good) flash:SetText(text) flash.left = 1.1 if good then flash:SetTextColor(1, 0.91, 0.54) else flash:SetTextColor(1, 0.62, 0.48) end flash:Show() end

local go = CreateFrame("Button", nil, H.layer[6])
go:SetSize(262 * SCALE, 66 * SCALE)
At(go, 407, 912)
go.text = Text(go, 18)
go.text:SetPoint("CENTER")
local function Go(text, enabled)
  go.text:SetText(text)
  if enabled then go:Enable() go.text:SetTextColor(1, 0.87, 0.56) else go:Disable() go.text:SetTextColor(0.62, 0.51, 0.36) end
end

-- ---- the first time -------------------------------------------------------------------------------------------------------
-- the kitchen waits and says what to do, once for each thing and never again
local COACH = {
  bel = { "The fire is too low", "Click the bellows until the left pointer stands in the golden field." },
  add = { "In with it!", "The ring touches the rim. Click the ingredient in the middle." },
  stir = { "Now stir it in", "Click the spoon on the right. It stirs once around and its ring turns green." },
  off = { "It is done", "Click the button below to take the pot off the fire." },
}
local coach = CreateFrame("Frame", nil, H.layer[7])
coach:SetSize(660 * SCALE, 118 * SCALE)
At(coach, 407, 262)
coach:SetFrameLevel(f:GetFrameLevel() + 12)
coach:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 20,
  insets = { left = 5, right = 5, top = 5, bottom = 5 } })
coach.a = Text(coach, 18)
coach.a:SetPoint("TOP", 0, -14)
coach.b = coach:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
coach.b:SetPoint("TOP", 0, -36)
coach.b:SetWidth(620 * SCALE)
coach:Hide()
local wait
local function Learned() HearthcraftDB = HearthcraftDB or {} HearthcraftDB.learned = HearthcraftDB.learned or {} return HearthcraftDB.learned end
local function Teach(w)
  if wait or Learned()[w] then return end
  wait = w
  coach.a:SetText(COACH[w][1])
  coach.b:SetText(COACH[w][2])
  coach:Show()
end
local function Did(w)
  Learned()[w] = true
  if wait == w then wait = nil coach:Hide() end
end

-- ---- hands ----------------------------------------------------------------------------------------------------------------
local function Pump()
  if S.mode ~= "cook" or (wait and wait ~= "bel") then return end
  if S.heat + S.push + 0.13 > S.zone - WID * 0.5 then Did("bel") end
  S.push, pumpA = S.push + 0.13, 1
end
local function Into(v, word)
  local id = S.pot[S.cue.i]
  tinsert(S.marks, v)
  S.cue, S.mix, S.zone = nil, min(S.mix, 0.42), Wants(id)
  Flash(word, v > 0.5)
  fall:SetTexture(GetItemIcon(id))
  fall.t = 0
  fall:Show()
end
local function Add()
  if S.mode ~= "cook" or not S.cue or (wait and wait ~= "add") then return end
  local d = abs(S.cue.t - 1)
  local v = d < 0.09 and 1 or d < 0.2 and 0.7 or d < 0.36 and 0.4 or 0.15
  if v > 0.5 then Did("add") end
  PlaySound("igMainMenuOptionCheckBoxOn")
  Into(v, v == 1 and "Perfect!" or v == 0.7 and "Good" or S.cue.t < 1 and "Too early" or "Late")
end
local function Stir()
  if S.mode ~= "cook" or (wait and wait ~= "stir") or ladle > 0.3 then return end
  ladle = 1.15
end
socket[1]:SetScript("OnClick", Pump)
socket[2]:SetScript("OnClick", Add)
socket[3]:SetScript("OnClick", Stir)
local TIPS = { "Bellows: each push makes the fire hotter. It cools down by itself.", "The next ingredient goes in when the ring touches the rim.", "Stir, before the green ring runs out: unstirred food cooks slowly, then it burns." }
for i, b in ipairs(socket) do
  b:SetScript("OnEnter", function(self) if S.mode == "cook" then return end GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:AddLine(TIPS[i] .. " Key " .. i .. ".", 1, 1, 1, true) GameTooltip:Show() end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
local pot = CreateFrame("Button", nil, H.layer[6])
pot:SetSize(250 * SCALE, 200 * SCALE)
At(pot, 411, 512)
pot:RegisterForClicks("LeftButtonDown")
pot:SetScript("OnClick", Stir)
pot:SetScript("OnEnter", function(self)
  if S.mode ~= "done" or not S.entry then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetHyperlink("item:" .. S.entry)
  GameTooltip:Show()
end)
pot:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- 1, 2 and 3 belong to the kitchen while something is on the fire
local function Keys(mine)
  if InCombatLockdown() then return end
  ClearOverrideBindings(f)
  if mine then for i, name in ipairs({ "Heat", "Add", "Stir" }) do SetOverrideBindingClick(f, true, tostring(i), "Hearthcraft" .. name) end end
end

-- ---- from one part to the next ------------------------------------------------------------------------------------------------
function H.Fresh()
  wipe(S)
  S.mode, S.pot, S.n = "mix", {}, 1
  wait = nil
  coach:Hide()
  GameTooltip:Hide()
  Redraw()
end

function H.on.COOKING(secs)
  if S.mode ~= "ask" then return end
  S.mode, S.secs = "cook", tonumber(secs) or 16
  S.heat, S.push, S.done, S.burn, S.boil, S.mix, S.good, S.smooth, S.time, S.body = 0.18, 0, 0, 0, 0, 1, 0, 0, 0, 0
  S.marks, S.cues, S.cue = {}, {}, nil
  S.zone = Wants(S.pot[1])
  show = S.zone
  local n = #S.pot
  for i = 1, n do S.cues[i] = { i = i, at = i == 1 and 0.02 or 0.02 + (i - 1) * 0.62 / (n - 1) * (n == 2 and 0.6 or 1) + random() * 0.04 } end
  Keys(true)
  PlaySoundFile("Sound\\Spells\\FireNova.wav")
  Redraw()
end

local function Serve()
  local t = max(1, S.time)
  local heat, smooth, add = S.good / t, S.smooth / t, 0
  for _, v in ipairs(S.marks) do add = add + v end
  add = add / #S.pot
  local d = S.done
  local off = S.burn >= 1 and 0 or d < 0.8 and Clamp((d - 0.4) / 0.4) * 0.7 or d <= 0.95 and 1 or Clamp(1 - (d - 0.95) * 9)
  local score = heat * 0.35 + add * 0.3 + smooth * 0.2 + off * 0.15 - S.burn * 0.25
  local grade = (S.burn >= 1 or d >= 1.08) and 0 or score > 0.82 and 3 or score > 0.58 and 2 or 1
  Did("off")
  S.score = { heat, add, smooth, off }
  S.mode = "wait"
  Keys(false)
  H.Ask("SERVE " .. grade)
  H.Say("Off the fire.", "")
  Redraw()
end
H.Serve = Serve

function H.on.KIN(list)
  for id, base in list:gmatch("(%d+):(%d+)") do kin[tonumber(id)] = tonumber(base) end
  if f:IsShown() and S.mode == "mix" then Redraw() end
end

function H.on.WAIT() if S.mode == "wait" then H.Say("It still simmers...", "Nobody has a name for this dish yet.") end end

function H.on.FAIL(why)
  local before = S.mode
  if before == "cook" or before == "wait" or before == "ask" then
    Keys(false)
    S.mode, S.score = "mix", nil
    wait = nil
    coach:Hide()
  end
  S.word, S.trouble = why, true
  if not f:IsShown() then UIErrorsFrame:AddMessage(why, 1, 0.5, 0.3) end
  Redraw()
end

function H.on.DONE(entry, count, grade, saved, fresh, word)
  if S.mode == "cook" then Keys(false) end
  S.mode, S.entry, S.count, S.grade, S.saved, S.fresh, S.word = "done", tonumber(entry), tonumber(count) or 1, tonumber(grade) or 0, tonumber(saved) or 0, fresh == "1", word
  S.pop = 0
  wait = nil
  coach:Hide()
  PlaySound(S.grade == 0 and "igQuestFailed" or S.grade == 3 and "LEVELUPSOUND" or "igQuestLogOpen")
  dish:Art("dish" .. S.grade)
  Redraw()
end

go:SetScript("OnClick", function()
  if S.mode == "mix" then
    S.mode, S.word, S.trouble = "ask", nil, nil
    H.Ask("COOK " .. (S.dish and S.dish.key or "-") .. " " .. S.n .. (S.dish and "" or " " .. table.concat(S.pot, " ")))
    Redraw()
  elseif S.mode == "cook" then
    if not wait or wait == "off" then Serve() end
  elseif S.mode == "done" then
    PlaySound("igBackPackClose")
    H.Fresh()
  end
end)
go:SetScript("OnEnter", function(self) if self:IsEnabled() == 1 then self.text:SetTextColor(1, 1, 0.85) end end)
go:SetScript("OnLeave", function(self) if self:IsEnabled() == 1 then self.text:SetTextColor(1, 0.87, 0.56) end end)

-- how it went, in the tray
local bars = {}
for i, name in ipairs({ "Heat", "Adding", "Stirring", "Off in time" }) do
  local b = CreateFrame("StatusBar", nil, H.tray)
  b:SetSize(120, 11)
  b:SetPoint("BOTTOMLEFT", 100 + (i - 1) % 2 * 215, 36 - floor((i - 1) / 2) * 17)
  b:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  b:SetStatusBarColor(0.85, 0.6, 0.2)
  b:SetMinMaxValues(0, 1)
  local back = b:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  back:SetTexture(0.1, 0.05, 0.03, 0.9)
  local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t:SetPoint("RIGHT", b, "LEFT", -6, 0)
  t:SetText(name)
  bars[i] = b
end

-- ---- what stands still between two moments ----------------------------------------------------------------------------------------
function Redraw()
  local mode = S.mode
  local mix = mode == "mix" or mode == "ask"
  S.n = Clamp(S.n or 1, 1, max(1, Most()))
  for i, p in ipairs(places) do
    local id, inside = S.pot[i], mode == "done" or mode == "wait" or (S.marks and i <= #S.marks and mode == "cook")
    p.icon:SetTexture(id and GetItemIcon(id) or nil)
    p.icon:SetVertexColor(inside and 0.4 or 1, inside and 0.4 or 1, inside and 0.4 or 1)
    if id and inside then p.tick:Show() else p.tick:Hide() end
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
  for i, b in ipairs(bars) do if mode == "done" and S.score then b:Show() b:SetValue(S.score[i]) else b:Hide() end end
  H.title:SetText(mode == "done" and WORD[S.grade] or "Cooking")
  if mix then
    many:SetText(S.n)
    local m = Most()
    if S.n > 1 then less:Enable() else less:Disable() end
    if S.n < m then more:Enable() most:Enable() else more:Disable() most:Disable() end
    if S.dish then why:SetText(m < 1 and "|cffff8060not enough of it|r" or "portions, " .. Seconds() .. " sec.")
    elseif New() then why:SetText(H.invent and "a new dish, one portion" or "") else why:SetText("") end
    local fine = mode == "mix" and ((S.dish and m >= 1) or (not S.dish and New() and H.invent))
    Go(mode == "ask" and "..." or "Light the fire", fine)
    if S.word then H.Say(S.trouble and "|cffff9070" .. S.word .. "|r" or S.word, S.trouble and "" or "One after another they go in. Click a place to take something out.")
    elseif H.skilled == false then H.Say("You have never learned to cook.", "A cooking trainer in any city will show you.")
    elseif #bagList == 0 then H.Say("No ingredients in your bags.", "Anything one can eat or drink, spices, and dishes somebody cooked before.")
    elseif #S.pot == 0 then H.Say("What goes in the pot tonight?", "Choose ingredients below, or a recipe from your cookbook.")
    elseif S.dish then H.Say(S.dish.name, "One after another they go in. Click a place to take something out.")
    elseif not New() then H.Say("This is a finished dish already.", "Add something to it, and it may become something new.")
    elseif #S.pot == 1 then H.Say("Nobody taught you a dish of only that.", "Light the fire and find out, or add up to three more.")
    else H.Say("Nobody has cooked this before.", "Or nobody told you. Light the fire and find out.") end
  elseif mode == "cook" then
    Go("Off the fire", false)
  elseif mode == "wait" then
    Go("...", false)
  elseif mode == "done" then
    Go(S.grade > 0 and "Into the bag" or "Clean the pot", true)
    local name = GetItemInfo(S.entry)
    S.named = name ~= nil
    local color = S.grade == 3 and "|cffc77dff" or S.grade == 2 and "|cff4be36a" or S.grade == 1 and "|cffffffff" or "|cffb3aaa2"
    H.Say(color .. (name or "...") .. (S.count > 1 and " x " .. S.count or "") .. "|r",
      S.word and S.word ~= "" and S.word or S.saved > 0 and "You could save " .. S.saved .. ", plain ones." or S.fresh and "|cffffff00A new recipe for your cookbook!|r" or
      S.grade == 3 and "They will talk about this one." or S.grade == 0 and "It was something, once." or "")
  end
  -- the picture: pot and fire, or the bowl
  local bowl = mode == "done"
  for i = 0, 3 do
    if bowl then pots[i]:Hide() fire[i]:Hide() front[i]:Hide() else pots[i]:Show() fire[i]:Show() front[i]:Show() end
  end
  if bowl then dish:Show() shine:Show() pot:SetFrameLevel(f:GetFrameLevel() + 8) else dish:Hide() shine:Hide() end
end
H.Redraw = Redraw

-- ---- time -------------------------------------------------------------------------------------------------------------------------------
local function Step(dt)
  if wait and wait ~= "stir" then ladle = 0 end
  if ladle > 0 then
    ladle, spin = ladle - dt, spin + dt * 9
    S.mix, S.boil, S.heat = Clamp(S.mix + dt), Clamp(S.boil - dt * 1.8), Clamp(S.heat - dt * 0.02)
    if S.mix > 0.96 then Did("stir") end
    if random() < dt * 8 then Puff(340 + random() * 140, 480) end
  end
  if S.heat < S.zone - WID and not S.cue then Teach("bel") end
  if wait and wait ~= "bel" then return end
  local p = S.push * min(1, dt * 5)
  S.push = S.push - p
  if wait then S.heat = Clamp(S.heat + p, 0.03, 1) return end
  S.time = S.time + dt
  -- while a ring closes nothing else needs a hand
  S.heat = Clamp(S.heat + p - dt * (0.03 + S.heat * 0.05) * (S.cue and 0.3 or 1) + sin(T * 1.7) * dt * 0.02, 0.03, 1)
  local high = S.zone + WID
  local fine, hot, dry, marks = S.heat > S.zone - WID and S.heat < high, S.heat >= high, S.mix <= 0.03, #S.marks
  if fine then S.good = S.good + dt end
  if S.mix > 0.2 then S.smooth = S.smooth + dt end
  S.done = S.done + dt / S.secs * 0.87 * (fine and 1 or hot and 1.12 or 0.42) * (S.mix > 0.2 and 1 or 0.45)
  if S.cue then S.done = min(S.done, 0.74) end       -- not done before everything is in it
  S.body = S.body + (marks / #S.pot - S.body) * min(1, dt * 2)
  S.boil = Clamp(S.boil + dt * (S.heat > high + 0.05 and 0.8 or -0.7))
  if S.boil >= 1 then S.burn = S.burn + dt * 0.16 end
  if marks > 0 and not S.cue then S.mix = Clamp(S.mix - dt / 10) end
  if dry then S.burn = S.burn + dt * 0.075 end
  if S.done > 0.97 then S.burn = S.burn + dt * 0.22 end
  if marks > 0 and not S.cue and S.mix < 0.4 then Teach("stir") end
  if S.cue then
    S.cue.t = S.cue.t + dt / 1.8
    if S.cue.t >= 0.97 then Teach("add") end
    if S.cue.t > 1.4 then Into(0, "Too late") end
  elseif S.cues[1] and S.done >= S.cues[1].at then
    S.cue = tremove(S.cues, 1)
    S.cue.t = 0
    PlaySound("igMiniMapZoomIn")
  end
  if S.done >= 0.85 and not S.cue then Teach("off") end
  if #S.marks ~= S.shown then
    S.shown = #S.marks
    for i, pl in ipairs(places) do if i <= S.shown then pl.tick:Show() pl.icon:SetVertexColor(0.4, 0.4, 0.4) end end
  end
  local can = S.done >= 0.5 and not S.cue and #S.cues == 0
  if can ~= S.can then S.can = can Go("Off the fire", can) end
  H.Say(S.boil >= 1 and "It boils over! Stir!" or dry and "It sticks and burns! Stir!" or S.cue and "Next: " .. (GetItemInfo(S.pot[S.cue.i]) or "this") or
    S.done >= 0.97 and "Off the fire, quick!" or S.done >= 0.8 and "Done! Take it off the fire." or S.mix < 0.22 and "Lumpy. It needs stirring." or
    hot and "Too hot. Let the fire settle." or fine and "Smells good." or "The fire is too low.",
    S.cue and "Click it when the ring touches the rim. (Key 2)" or "In the pot: " .. #S.marks .. " of " .. #S.pot .. (S.n > 1 and ", " .. S.n .. " portions" or ""))
  if S.burn >= 1 or S.done >= 1.12 then Serve() end
end

local function Draw(dt)
  local mode = S.mode
  local cook, bowl = mode == "cook", mode == "done"
  local heat = cook and S.heat or (mode == "wait" or bowl) and 0.25 or 0.06
  glow:SetAlpha(Clamp(0.2 + heat * 0.55 + sin(T * 9) * 0.03))
  if not bowl then
    local v = Clamp(heat * 3.4 - 0.2, 0, 3)
    local a = floor(v)
    local grow = 1 + sin(T * 11) * 0.012 + sin(T * 17) * 0.01
    for i = 0, 3 do
      local al = i == a and 1 or i == a + 1 and v - a or 0
      fire[i]:SetAlpha(al)
      front[i]:SetAlpha(al)
      if al > 0 then
        local h = fire[i].h * grow
        fire[i]:SetHeight(h * SCALE)
        fire[i]:Go(407, 694 - h / 2)
      end
    end
    local shake = cook and S.boil > 0.5 and sin(T * 40) * 1.6 or 0
    local boil, burn, body = cook and S.boil or 0, (cook or mode == "wait") and S.burn or 0, (cook or mode == "wait") and S.body or 0
    pots[1]:SetAlpha(body)
    pots[2]:SetAlpha(Clamp(boil * 1.4 - 0.3) * body)
    pots[3]:SetAlpha(Clamp(burn * 1.1 - 0.15))
    for i = 0, 3 do pots[i]:Go(411 + shake, 512) end
  else
    S.pop = min(1, (S.pop or 0) + dt * 3)
    local w = 290 * (0.7 + 0.3 * sin(S.pop * 1.9) / 0.946) * SCALE
    dish:SetSize(w, w * 223 / 254)
    local s = (S.grade >= 2 and 520 + 50 * sin(T * 2) or 1) * SCALE
    shine:SetSize(s, s)
    shine:SetAlpha(S.grade == 3 and 0.7 or S.grade == 2 and 0.35 or 0)
    if S.grade == 3 then shine:SetVertexColor(1, 0.82, 0.45) else shine:SetVertexColor(0.7, 1, 0.6) end
    if not S.named and GetItemInfo(S.entry) then Redraw() end
  end
  if cook and ladle > 0 then
    spoon:Go(455 + cos(spin) * 44, 438 + sin(spin) * 20)
    spoon:Show()
    rim:Show()
  else
    spoon:Hide()
    rim:Hide()
  end
  if fall.t then
    fall.t = fall.t + dt * 2.6
    if fall.t >= 1 then fall.t = nil fall:Hide() for _ = 1, 4 do Puff(360 + random() * 100, 475) end
    else
      local e = fall.t * fall.t
      At(fall, 408, 340 + e * 130)
      fall:SetAlpha(fall.t > 0.85 and (1 - fall.t) / 0.15 or 1)
    end
  end
  -- gauges
  show = show + ((S.zone or 0.5) - show) * min(1, dt * 2)
  if cook then field:Span(show - WID, show + WID) else field:Hide() end
  needle:Go(94, GY(cook and S.heat or 0))
  ready:Span(0.8, 0.95)
  local d = (cook or mode == "wait") and S.done or 0
  done:Span(0.015, min(d, 0.985))
  if d > 0.95 then done:SetVertexColor(0.55, 0.08, 0.06) else done:SetVertexColor(0.8, 0.52, 0.16) end
  needle2:Go(720, GY(d))
  -- the rings
  local cue, pulse = cook and S.cue, 0.55 + 0.45 * sin(T * 8)
  local low = cook and S.heat < S.zone - WID and (not wait or wait == "bel")
  local thick = cook and (S.mix < 0.22 or S.boil > 0.6 or wait == "stir") and (not wait or wait == "stir")
  socket[1].glow:SetAlpha(low and 0.6 * pulse or 0)
  socket[2].glow:SetAlpha(cue and 0.45 or 0)
  socket[3].glow:SetAlpha(thick and 0.6 * pulse or 0)
  pumpA = max(0, pumpA - dt * 3.2)
  bellows:SetHeight(78 * SCALE * (1 - 0.25 * sin(pumpA * 3.14)))
  bellows:SetAlpha(cook and 1 or 0.6)
  spoonIcon:SetAlpha(cook and ladle > 0 and 0 or cook and 1 or 0.6)
  local id = mode == "mix" and S.pot[1] or cook and S.pot[cue and cue.i or #S.marks + 1]
  if id then
    if nextIcon.id ~= id then nextIcon.id = id nextIcon:SetTexture(GetItemIcon(id)) end
    nextIcon:SetAlpha(cue and 1 or 0.45)
    nextIcon:Show()
  else
    nextIcon:Hide()
  end
  if cue then
    local r = 60 + max(-14, (1 - cue.t) * 85)
    local near = abs(cue.t - 1) < 0.09
    ring:SetSize(r * 2.1 * SCALE, r * 2.1 * SCALE)
    if near then ring:SetVertexColor(1, 1, 1) else ring:SetVertexColor(1, 0.81, 0.3) end
    ring:Show()
  else
    ring:Hide()
  end
  local lit = cook and S.mix * 24 or 0
  local r, g, b = 0.49, 0.88, 0.42
  if cook and S.mix <= 0.22 then r, g, b = 1, 0.35, 0.23 elseif cook and S.mix <= 0.5 then r, g, b = 0.94, 0.75, 0.25 end
  for i, x in ipairs(beads) do
    if i - 0.5 <= lit then x:SetVertexColor(r, g, b) x:SetAlpha(1) else x:SetVertexColor(0.1, 0.05, 0.03) x:SetAlpha(cook and 0.8 or 0) end
  end
  if cook and S.done >= 0.8 and S.can then go.text:SetTextColor(1, 0.8 + 0.2 * pulse, 0.4 + 0.5 * pulse) end
  -- steam and words
  if (cook and random() < dt * (3 + S.heat * 12)) or (bowl and S.grade > 0 and random() < dt * 4) then Puff(345 + random() * 120, bowl and 500 or 470) end
  for _, x in ipairs(puffs) do
    if x.life then
      x.life = x.life + dt * 0.7
      if x.life >= 1 then x.life = nil x:Hide()
      else
        x:Go(x.x + sin(x.life * 5 + x.s * 6) * 10, x.y - x.life * 120)
        local w = (26 + x.life * 74) * SCALE
        x:SetSize(w, w)
        if cook and S.burn > 0.4 then x:SetVertexColor(0.2, 0.16, 0.15) x:SetAlpha(0.6 * (1 - x.life)) else x:SetVertexColor(1, 0.97, 0.92) x:SetAlpha(0.32 * (1 - x.life) * x.a) end
      end
    end
  end
  if flash.left then
    flash.left = flash.left - dt
    if flash.left <= 0 then flash.left = nil flash:Hide() else At(flash, 407, 700 - (1.1 - flash.left) * 40) flash:SetAlpha(min(1, flash.left * 2)) end
  end
end

f:SetScript("OnUpdate", function(_, dt)
  dt = min(dt, 0.1)
  T = T + dt
  if S.mode == "cook" then Step(dt) end
  Draw(dt)
end)

-- ---- coming and going ----------------------------------------------------------------------------------------------------------------------
f:SetScript("OnShow", function()
  PlaySound("igCharacterInfoOpen")
  H.Ask("HELLO")
  H.Ask("BOOK")
  if S.mode ~= "wait" then H.Fresh() end
end)
f:SetScript("OnHide", function()
  PlaySound("igCharacterInfoClose")
  if S.mode == "cook" then
    Keys(false)
    H.Ask("LEAVE " .. (#S.marks > 0 and 1 or 0))
    S.mode = #S.marks > 0 and "wait" or "mix"     -- what was in the pot burns; the realm says what is left
  elseif S.mode == "ask" then
    H.Ask("LEAVE 0")
    S.mode = "mix"
  end
end)
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("BAG_UPDATE")
ev:SetScript("OnEvent", function(_, event)
  if event == "BAG_UPDATE" then
    if f:IsShown() and S.mode == "mix" then Redraw() end
  elseif S.mode == "cook" then       -- a fight comes first; the pot can wait
    ClearOverrideBindings(f)
    H.Ask("FLEE")
    S.mode = "mix"
    f:Hide()
  end
end)
S.n = 1
