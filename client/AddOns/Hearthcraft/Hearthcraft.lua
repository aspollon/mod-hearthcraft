-- Hearthcraft: the window over the hearth. This file holds the pictures, the layout and the talk with the realm;
-- Cooking.lua is the pot over the fire, Book.lua the cookbook beside it.
Hearthcraft = {}
local H = Hearthcraft
local PREFIX = "HCR"
local MEDIA = "Interface\\AddOns\\Hearthcraft\\Media\\"
local SCALE = 0.58                       -- the picture is 814 x 970
H.scale, H.MEDIA = SCALE, MEDIA

function H.Ask(text) SendAddonMessage(PREFIX, "Q~" .. text, "WHISPER", UnitName("player")) end

-- where each picture is in Sprites.blp: x, y, width, height of 1024
local ART = {
  pot0 = { 1, 1, 254, 211 },
  fire0 = { 1, 216, 254, 273 },
  dish0 = { 1, 494, 254, 223 },
  front0 = { 1, 724, 254, 137 },
  pot1 = { 257, 1, 254, 211 },
  fire1 = { 257, 216, 254, 273 },
  dish1 = { 257, 494, 254, 223 },
  front1 = { 257, 724, 254, 137 },
  pot2 = { 513, 1, 254, 211 },
  fire2 = { 513, 216, 254, 273 },
  dish2 = { 513, 494, 254, 223 },
  front2 = { 513, 724, 254, 137 },
  pot3 = { 769, 1, 254, 211 },
  fire3 = { 769, 216, 254, 273 },
  dish3 = { 769, 494, 254, 223 },
  front3 = { 769, 724, 254, 137 },
  rim = { 1, 864, 190, 158 },
  bellows = { 210, 864, 150, 150 },
  ladle = { 370, 864, 150, 150 },
  pointer = { 530, 864, 150, 46 },
  ring = { 690, 864, 150, 150 },
  puff = { 850, 864, 70, 70 },
  tick = { 930, 864, 64, 64 },
  dot = { 850, 940, 60, 60 },
}
H.ART = ART

local f = CreateFrame("Frame", "HearthcraftFrame", UIParent)
H.frame = f
f:SetSize(814 * SCALE, 970 * SCALE)
f:SetPoint("CENTER", -170, 70)
f:SetFrameStrata("HIGH")
f:SetToplevel(true)
f:EnableMouse(true)
f:SetMovable(true)
f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:Hide()
tinsert(UISpecialFrames, "HearthcraftFrame")

local bg = f:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetTexture(MEDIA .. "Window")
bg:SetTexCoord(0, 814 / 1024, 0, 970 / 1024)

local function At(region, x, y) region:ClearAllPoints() region:SetPoint("CENTER", f, "TOPLEFT", x * SCALE, -y * SCALE) end
H.At = At

local function Text(parent, size, r, g, b)
  local t = parent:CreateFontString(nil, "OVERLAY")
  t:SetFont("Fonts\\MORPHEUS.TTF", size)
  t:SetTextColor(r or 1, g or 0.87, b or 0.56)
  t:SetShadowOffset(1, -1)
  t:SetShadowColor(0.1, 0.05, 0.02, 1)
  return t
end
H.Text = Text

-- the picture is painted in layers, each a frame of its own
H.layer = {}
for i = 1, 7 do
  local l = CreateFrame("Frame", nil, f)
  l:SetAllPoints()
  l:SetFrameLevel(f:GetFrameLevel() + i)
  H.layer[i] = l
end

-- a picture from the sheet, `w` wide in the window's own measure
local function Sprite(layer, name, w, x, y)
  local t = H.layer[layer]:CreateTexture(nil, "ARTWORK")
  t:SetTexture(MEDIA .. "Sprites")
  function t:Art(art)
    local c = ART[art]
    self.w, self.h = w, w * c[4] / c[3]
    self:SetTexCoord(c[1] / 1024, (c[1] + c[3]) / 1024, c[2] / 1024, (c[2] + c[4]) / 1024)
    self:SetSize(self.w * SCALE, self.h * SCALE)
  end
  function t:Go(px, py) At(self, px, py) end
  t:Art(name)
  if x then At(t, x, y) end
  return t
end
H.Sprite = Sprite

H.title = Text(H.layer[6], 19)
At(H.title, 407, 113)
H.title:SetText("Cooking")

local close = CreateFrame("Button", nil, H.layer[7], "UIPanelCloseButton")
close:SetSize(28, 28)
At(close, 776, 60)
close:SetScript("OnClick", function() f:Hide() end)

-- ---- the wooden tray below the window ------------------------------------------------------------------------------
local tray = CreateFrame("Frame", nil, f)
H.tray = tray
tray:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 10, 12)
tray:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -10, 12)
tray:SetHeight(134)
tray:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
tray:EnableMouse(true)
tray:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
  tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
tray:SetBackdropColor(0.45, 0.3, 0.2, 1)

H.say = Text(tray, 16)
H.say:SetPoint("TOP", 0, -18)
H.say:SetWidth(430)
H.sub = tray:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
H.sub:SetPoint("TOP", 0, -37)
H.sub:SetWidth(430)
function H.Say(a, b)
  if H.said ~= a then H.said = a H.say:SetText(a) end
  if H.subbed ~= b then H.subbed = b H.sub:SetText(b or "") end
end

-- ---- what the realm says -------------------------------------------------------------------------------------------
local on = {}
H.on = on
H.things, H.portions = {}, 20
function on.HELLO(open, skilled, invent, portions)
  H.open, H.skilled, H.invent = open == "1", skilled == "1", invent == "1"
  H.portions = tonumber(portions) or 20
end
function on.THINGS(list)
  for id in (list or ""):gmatch("%d+") do H.things[tonumber(id)] = true end
  if f:IsShown() and H.S and H.S.mode == "mix" then H.Redraw() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(self, event, prefix, text)
  if event == "CHAT_MSG_ADDON" then
    if prefix ~= PREFIX or text:sub(1, 2) == "Q~" then return end
    local t = { strsplit("\t", text) }
    if on[t[1]] then on[t[1]](unpack(t, 2)) end
  elseif not self.asked then
    self.asked, self.wait = true, 3.5
    self:SetScript("OnUpdate", function(s, dt)
      s.wait = s.wait - dt
      if s.wait <= 0 then s:SetScript("OnUpdate", nil) H.Ask("HELLO") end
    end)
  end
end)

function H.Toggle()
  if f:IsShown() then f:Hide() return end
  if H.open == false then DEFAULT_CHAT_FRAME:AddMessage("|cffffc864Hearthcraft:|r the hearth is cold on this realm.") return end
  f:Show()
end
SLASH_HEARTHCRAFT1, SLASH_HEARTHCRAFT2 = "/hearthcraft", "/cook"
SlashCmdList.HEARTHCRAFT = H.Toggle

-- ---- the button on the minimap -------------------------------------------------------------------------------------
local b = CreateFrame("Button", "HearthcraftMinimapButton", Minimap)
b:SetSize(31, 31)
b:SetFrameStrata("MEDIUM")
b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
b:RegisterForDrag("LeftButton")
local icon = b:CreateTexture("$parentIcon", "ARTWORK")
b.icon = icon
icon:SetTexture(MEDIA .. "Icon")
icon:SetSize(20, 20)
icon:SetPoint("TOPLEFT", 7, -6)
local ring = b:CreateTexture(nil, "OVERLAY")
ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
ring:SetSize(53, 53)
ring:SetPoint("TOPLEFT")
b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
local function Place()
  local a = math.rad(HearthcraftDB and HearthcraftDB.angle or 245)
  local r = Minimap:GetWidth() / 2 + 8
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
b:RegisterEvent("PLAYER_LOGIN")
b:SetScript("OnEvent", Place)
b:SetScript("OnClick", H.Toggle)
b:SetScript("OnDragStart", function(self)
  if not IsShiftKeyDown() then return end
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    HearthcraftDB = HearthcraftDB or {}
    HearthcraftDB.angle = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
    Place()
  end)
end)
b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
b:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine("Hearthcraft")
  GameTooltip:AddLine("Cook what you have learned, or invent something new.", 1, 1, 1)
  GameTooltip:AddLine("Shift-drag to slide it round the map.", 0.7, 0.7, 0.7)
  GameTooltip:Show()
end)
b:SetScript("OnLeave", function() GameTooltip:Hide() end)
Place()

-- ---- in place of the ordinary cooking window --------------------------------------------------------------------------
-- Cooking opens this window, unless the hero would rather have the game's own. Everything a trainer taught is in the
-- cookbook here as well.
local door
local function Cooking() return GetTradeSkillLine and GetTradeSkillLine() == (GetSpellInfo(2550)) and not (IsTradeSkillLinked and IsTradeSkillLinked()) end
local function Settings() HearthcraftDB = HearthcraftDB or {} return HearthcraftDB end
local function Shut()
  if CloseTradeSkill then CloseTradeSkill() end
  if TradeSkillFrame and TradeSkillFrame:IsShown() then HideUIPanel(TradeSkillFrame) end
end
-- to the game's own window, and it stays that way
function H.Standard()
  Settings().standard = true
  f:Hide()
  CastSpellByName((GetSpellInfo(2550)))
end
local function Door()
  if TradeSkillFrame and not door then
    door = CreateFrame("Button", "HearthcraftDoor", TradeSkillFrame, "UIPanelButtonTemplate")
    door:SetSize(110, 22)
    door:SetPoint("BOTTOMRIGHT", TradeSkillFrame, "TOPRIGHT", -40, -13)
    door:SetText("Hearthcraft")
    door:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:AddLine("Cook over the hearth") GameTooltip:AddLine("Cooking opens the hearth again from now on.", 1, 1, 1, true) GameTooltip:Show() end)
    door:SetScript("OnLeave", function() GameTooltip:Hide() end)
    door:SetScript("OnClick", function() Settings().standard = nil Shut() f:Show() end)
  end
  if door then if Cooking() and H.open then door:Show() else door:Hide() end end
end
local trade = CreateFrame("Frame")
trade:RegisterEvent("TRADE_SKILL_SHOW")
trade:RegisterEvent("TRADE_SKILL_UPDATE")
trade:SetScript("OnEvent", function(self, event)
  if event == "TRADE_SKILL_SHOW" and H.open and not Settings().standard and Cooking() then
    Shut()
    if f:IsShown() then f:Hide() else f:Show() end      -- the same key opens and closes
    -- the game's window may only come up after this
    self:SetScript("OnUpdate", function(s) s:SetScript("OnUpdate", nil) if TradeSkillFrame and TradeSkillFrame:IsShown() and Cooking() then Shut() end end)
    return
  end
  Door()
end)
