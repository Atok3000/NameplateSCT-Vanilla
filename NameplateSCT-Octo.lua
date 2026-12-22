-- NameplateSCT-Vanilla v3.2   (the folder and file names stay NameplateSCT-Octo on purpose, so updates just replace the folder)
-- Original addon: Nameplate Scrolling Combat Text by mpstark and Justwait
--   https://www.curseforge.com/wow/addons/nameplate-scrolling-combat-text
-- WotLK 3.3.5a version: NameplateSCT_WoTLK by bkader (MIT license)
-- First coder of this 1.12 version: Meta AI (meta.ai); rewritten and extended with Claude (AI).
-- See README.md and LICENSE.
-- Floating combat numbers over enemy nameplates for Vanilla 1.12 (tested on OctoWoW / Turtle WoW 1.12.1)
-- Standalone: no Ace, no Libs, no Locales. Written in Lua 5.0 style (no # operator, no string.match).
-- Best with: ClassicAPI (combat log event) and SuperWoW (nameplate GUIDs via frame:GetName(1)).

------------------------------------------------------------
-- SETTINGS
------------------------------------------------------------
local VERSION = "3.2"
local TITLE = "NameplateSCT-Vanilla"      -- name shown in game; ADDON below stays the folder name
local defaults = {
  fontSize=20, offTargetSize=15, offTargetAlpha=0.5, alpha=1,
  critScale=1.5, smallHitsScale=0.66, smallHits=true,
  showHeals=true, showOverkill=false, showDots=true, showMisses=true, showPet=false, showTotem=true, showIcon=true,
  personal=false, hideBlizzard=true, showAuras=true, showMana=true,
  personalScroll=true, area="left", inSize=20, noteSize=16,
  truncate=true, truncateLetter=true, commaSeparate=true,
  animSpeed=1, riseDist=75, debug=false,
  palette="default", showTags=true, mergeHits=true, mergeWindow=0.3, maxNumbers=40, minDamage=0,
  procScale=1.5, versionCheck=true,
  styleHit="fountain", styleCrit="up", styleIn="up", styleNote="up", styleProc="fountain",
  alertHP=true, alertMana=true, lowHealthPct=35, lowManaPct=20, alertRepeat=10,
  soundHP="RaidWarning", soundMana="TellMessage", soundProc="off",
  hiddenSpells={}, cdWatch={},
  procs={ ["clearcasting"]=true, ["shadow trance"]=true, ["backlash"]=true, ["elemental mastery"]=true,
          ["nature's swiftness"]=true, ["presence of mind"]=true, ["arcane power"]=true, ["innervate"]=true },
}
-- deep copy (settings contain small tables; every profile needs its own copy)
local function Copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k,x in pairs(v) do t[k] = Copy(x) end
  return t
end
-- ROOT = the whole saved file (profiles, which profile each character uses, learned icons, minimap angle).
-- DB   = the profile in use right now. Both are placeholders until VARIABLES_LOADED.
local ROOT = {}
local DB = {}
for k,v in pairs(defaults) do DB[k] = Copy(v) end
-- NS = this addon's internal table: lets the parts below call each other without a pile of locals
local NS = {}
-- counters for /nsct report, and the last chat lines that mention heals (for /nsct lines)
local STAT = { cl=0, chat=0 }
local lineLog = {}

local FONT = "Fonts\\FRIZQT__.TTF"
local function Msg(t) DEFAULT_CHAT_FRAME:AddMessage("|cffffff00NSCT:|r "..tostring(t)) end
local function Dbg(t) if DB.debug then DEFAULT_CHAT_FRAME:AddMessage("|cff888888NSCT DBG:|r "..tostring(t)) end end

------------------------------------------------------------
-- ERROR CATCHER
-- Records every Lua error in the game (all addons), tagged with the addon it came from.
-- Our own code is also wrapped so one failing part cannot break the others.
-- /nsct errors        = list them     /nsct errors clear = empty the list
------------------------------------------------------------
local ADDON = "NameplateSCT-Octo"
local errs = {}
local errKeys = {}
local prevErrHandler = nil
local function LogErr(addon, msg)
  msg = tostring(msg or "?")
  local key = addon.."|"..msg
  local e = errs[key]
  if e then
    e.count = e.count + 1; e.last = GetTime()
  else
    if table.getn(errKeys) >= 60 then
      local old = table.remove(errKeys, 1)
      errs[old] = nil
    end
    e = { addon=addon, msg=msg, count=1, last=GetTime() }
    errs[key] = e
    table.insert(errKeys, key)
    if addon == ADDON then Msg("error caught - type /nsct errors to read it") end
  end
end
local function CaptureError(msg)
  local text = tostring(msg)
  local _, _, a = string.find(text, "AddOns[\\/]([^\\/]+)[\\/]")
  LogErr(a or "unknown/Blizzard", text)
  if prevErrHandler then return prevErrHandler(msg) end
end
local function InstallErrorHandler()
  if not (geterrorhandler and seterrorhandler) then return end
  local cur = geterrorhandler()
  if cur ~= CaptureError then prevErrHandler = cur; seterrorhandler(CaptureError) end
end
InstallErrorHandler()
local function Safe(part, fn)
  return function()
    local ok, err = pcall(fn)
    if not ok then LogErr(ADDON, part..": "..tostring(err)) end
  end
end

-- Colors (colorblind friendly: cyan = my damage, orange = totem damage)
local COL = {
  own="00FFFF", totem="FF8000", pet="CC8400", heal="4DFF4D",
  miss="FFFFFF", overkill="FF2020", taken="FFFF40",
  buff="FFD100", debuff="CC66FF", fade="AAAAAA", mana="4DA6FF", proc="FF80FF", lowhp="FF66CC",
}
-- Colour sets. "okabe" is the Okabe-Ito colour-blind-safe set (no red, no brown, no green/red pairs).
local PALETTES = {
  default  = { own="00FFFF", totem="FF8000", pet="CC8400", heal="4DFF4D", miss="FFFFFF", overkill="FF2020",
               taken="FFFF40", buff="FFD100", debuff="CC66FF", fade="AAAAAA", mana="4DA6FF", proc="FF80FF", lowhp="FF66CC" },
  okabe    = { own="56B4E9", totem="E69F00", pet="CC79A7", heal="33D6A6", miss="FFFFFF", overkill="FF66CC",
               taken="F0E442", buff="9FD8FF", debuff="CC79A7", fade="AAAAAA", mana="5599FF", proc="F0E442", lowhp="CC79A7" },
  contrast = { own="FFFFFF", totem="FFB000", pet="AAAAAA", heal="66FF66", miss="FFFFFF", overkill="FF66FF",
               taken="FFFF00", buff="FFFFFF", debuff="FF66FF", fade="888888", mana="66CCFF", proc="FFFF00", lowhp="FFFF00" },
}
local PAL_ORDER = { "default", "okabe", "contrast" }
function NS.ApplyPalette()
  local p = PALETTES[DB.palette] or PALETTES["default"]
  for k,v in pairs(p) do COL[k] = v end
end
-- combat log miss types -> text shown
local MISS_TEXT = { MISS="Miss", PARRY="Parry", DODGE="Dodge", BLOCK="Block", RESIST="Resist",
  IMMUNE="Immune", EVADE="Evade", DEFLECT="Deflect", ABSORB="Absorb", REFLECT="Reflect" }
local function MissText(t)
  if t == nil then return "Miss" end
  local u = string.upper(tostring(t))
  if MISS_TEXT[u] then return MISS_TEXT[u] end
  return string.upper(string.sub(u, 1, 1))..string.lower(string.sub(u, 2))
end
local function HexToRGB(hex)
  return tonumber(string.sub(hex,1,2),16)/255, tonumber(string.sub(hex,3,4),16)/255, tonumber(string.sub(hex,5,6),16)/255
end

------------------------------------------------------------
-- NUMBER FORMAT
------------------------------------------------------------
local function commaSep(n)
  local s = tostring(math.floor(n))
  local out = ""
  while string.len(s) > 3 do
    out = ","..string.sub(s, -3)..out
    s = string.sub(s, 1, string.len(s)-3)
  end
  return s..out
end
local function Format(n)
  n = n or 0
  if DB.truncate then
    if n >= 1000000 then return string.format("%.1fM", n/1000000)
    elseif n >= 10000 then local t = string.format("%.0f", n/1000); if DB.truncateLetter then t=t.."k" end; return t
    elseif n >= 1000 then local t = string.format("%.1f", n/1000); if DB.truncateLetter then t=t.."k" end; return t end
  end
  if DB.commaSeparate then return commaSep(n) end
  return tostring(math.floor(n))
end

------------------------------------------------------------
-- ICONS (static table, 1.12 has no GetSpellInfo)
------------------------------------------------------------
-- Last-resort icons by (part of) the spell name. More specific names must come first.
local ICONS = {
  {"searing", "Interface\\Icons\\Spell_Fire_SearingTotem"},
  {"magma", "Interface\\Icons\\Spell_Fire_SelfDestruct"},
  {"fire nova", "Interface\\Icons\\Spell_Fire_SealOfFire"},
  {"healing stream", "Interface\\Icons\\INV_Spear_04"},
  {"mana spring", "Interface\\Icons\\Spell_Nature_ManaRegenTotem"},
  {"windfury totem", "Interface\\Icons\\Spell_Nature_Windfury"},
  {"windfury", "Interface\\Icons\\Spell_Nature_Cyclone"},
  {"flametongue totem", "Interface\\Icons\\Spell_Nature_GuardianWard"},
  {"flametongue", "Interface\\Icons\\Spell_Fire_FlameTounge"},
  {"rockbiter", "Interface\\Icons\\Spell_Nature_RockBiter"},
  {"frostbrand", "Interface\\Icons\\Spell_Frost_FrostBrand"},
  {"stormstrike", "Interface\\Icons\\Spell_Holy_SealOfMight"},
  {"flame shock", "Interface\\Icons\\Spell_Fire_FlameShock"},
  {"frost shock", "Interface\\Icons\\Spell_Frost_FrostShock"},
  {"earth shock", "Interface\\Icons\\Spell_Nature_EarthShock"},
  {"chain lightning", "Interface\\Icons\\Spell_Nature_ChainLightning"},
  {"lightning bolt", "Interface\\Icons\\Spell_Nature_Lightning"},
  {"lightning shield", "Interface\\Icons\\Spell_Nature_LightningShield"},
  {"water shield", "Interface\\Icons\\Spell_Nature_ManaRegenTotem"},
  {"ghost wolf", "Interface\\Icons\\Spell_Nature_SpiritWolf"},
  {"chain heal", "Interface\\Icons\\Spell_Nature_HealingWaveGreater"},
  {"lesser healing wave", "Interface\\Icons\\Spell_Nature_HealingWaveLesser"},
  {"healing wave", "Interface\\Icons\\Spell_Nature_MagicImmunity"},
  {"first aid", "Interface\\Icons\\Spell_Holy_SealOfProtection"},
  -- common caster / enemy spells (icons for damage taken from mobs and players)
  {"frostbolt", "Interface\\Icons\\Spell_Frost_FrostBolt02"},
  {"frost nova", "Interface\\Icons\\Spell_Frost_FrostNova"},
  {"cone of cold", "Interface\\Icons\\Spell_Frost_Glacier"},
  {"blizzard", "Interface\\Icons\\Spell_Frost_IceStorm"},
  {"fireball", "Interface\\Icons\\Spell_Fire_FlameBolt"},
  {"fire blast", "Interface\\Icons\\Spell_Fire_Fireball"},
  {"pyroblast", "Interface\\Icons\\Spell_Fire_Fireball02"},
  {"immolate", "Interface\\Icons\\Spell_Fire_Immolation"},
  {"arcane missiles", "Interface\\Icons\\Spell_Nature_StarFall"},
  {"arcane explosion", "Interface\\Icons\\Spell_Nature_WispSplode"},
  {"arcane shot", "Interface\\Icons\\Ability_ImpalingBolt"},
  {"shadow bolt", "Interface\\Icons\\Spell_Shadow_ShadowBolt"},
  {"shadow word: pain", "Interface\\Icons\\Spell_Shadow_ShadowWordPain"},
  {"corruption", "Interface\\Icons\\Spell_Shadow_AbominationExplosion"},
  {"curse of agony", "Interface\\Icons\\Spell_Shadow_CurseOfSargeras"},
  {"drain life", "Interface\\Icons\\Spell_Shadow_LifeDrain02"},
  {"death coil", "Interface\\Icons\\Spell_Shadow_DeathCoil"},
  {"mind blast", "Interface\\Icons\\Spell_Shadow_UnholyFrenzy"},
  {"holy fire", "Interface\\Icons\\Spell_Holy_SearingLight"},
  {"smite", "Interface\\Icons\\Spell_Holy_HolySmite"},
  -- more classes (last-resort list; your own spellbook and SuperWoW are used first, and icons are remembered)
  {"bandage", "Interface\\Icons\\INV_Misc_Bandage_15"},
  {"heroic strike", "Interface\\Icons\\Ability_Rogue_Ambush"},
  {"mortal strike", "Interface\\Icons\\Ability_Warrior_SavageBlow"},
  {"bloodthirst", "Interface\\Icons\\Spell_Nature_BloodLust"},
  {"whirlwind", "Interface\\Icons\\Ability_Whirlwind"},
  {"cleave", "Interface\\Icons\\Ability_Warrior_Cleave"},
  {"execute", "Interface\\Icons\\INV_Sword_48"},
  {"slam", "Interface\\Icons\\Ability_Warrior_DecisiveStrike"},
  {"revenge", "Interface\\Icons\\Ability_Warrior_Revenge"},
  {"sunder armor", "Interface\\Icons\\Ability_Warrior_Sunder"},
  {"thunder clap", "Interface\\Icons\\Spell_Nature_ThunderClap"},
  {"sinister strike", "Interface\\Icons\\Spell_Shadow_RitualOfSacrifice"},
  {"backstab", "Interface\\Icons\\Ability_BackStab"},
  {"eviscerate", "Interface\\Icons\\Ability_Rogue_Eviscerate"},
  {"hemorrhage", "Interface\\Icons\\Spell_Shadow_LifeDrain"},
  {"garrote", "Interface\\Icons\\Ability_Rogue_Garrote"},
  {"rupture", "Interface\\Icons\\Ability_Rogue_Rupture"},
  {"kidney shot", "Interface\\Icons\\Ability_Rogue_KidneyShot"},
  {"cheap shot", "Interface\\Icons\\Ability_CheapShot"},
  {"gouge", "Interface\\Icons\\Ability_Gouge"},
  {"deadly poison", "Interface\\Icons\\Ability_Rogue_DualWeild"},
  {"judgement", "Interface\\Icons\\Spell_Holy_RighteousFury"},
  {"holy shock", "Interface\\Icons\\Spell_Holy_SearingLight"},
  {"consecration", "Interface\\Icons\\Spell_Holy_InnerFire"},
  {"exorcism", "Interface\\Icons\\Spell_Holy_Excorcism_02"},
  {"holy light", "Interface\\Icons\\Spell_Holy_HolyBolt"},
  {"flash of light", "Interface\\Icons\\Spell_Holy_FlashHeal"},
  {"flash heal", "Interface\\Icons\\Spell_Holy_FlashHeal"},
  {"greater heal", "Interface\\Icons\\Spell_Holy_GreaterHeal"},
  {"lesser heal", "Interface\\Icons\\Spell_Holy_LesserHeal"},
  {"prayer of healing", "Interface\\Icons\\Spell_Holy_PrayerOfHealing"},
  {"renew", "Interface\\Icons\\Spell_Holy_Renew"},
  {"power word: shield", "Interface\\Icons\\Spell_Holy_PowerWordShield"},
  {"mind flay", "Interface\\Icons\\Spell_Shadow_SiphonMana"},
  {"devouring plague", "Interface\\Icons\\Spell_Shadow_BlackPlague"},
  {"starfire", "Interface\\Icons\\Spell_Arcane_StarFire"},
  {"wrath", "Interface\\Icons\\Spell_Nature_AbolishMagic"},
  {"moonfire", "Interface\\Icons\\Spell_Nature_StarFall"},
  {"insect swarm", "Interface\\Icons\\Spell_Nature_InsectSwarm"},
  {"rejuvenation", "Interface\\Icons\\Spell_Nature_Rejuvenation"},
  {"regrowth", "Interface\\Icons\\Spell_Nature_ResistNature"},
  {"healing touch", "Interface\\Icons\\Spell_Nature_HealingTouch"},
  {"ferocious bite", "Interface\\Icons\\Ability_Druid_FerociousBite"},
  {"maul", "Interface\\Icons\\Ability_Druid_Maul"},
  {"swipe", "Interface\\Icons\\INV_Misc_MonsterClaw_03"},
  {"multi-shot", "Interface\\Icons\\Ability_UpgradeMoonGlaive"},
  {"serpent sting", "Interface\\Icons\\Ability_Hunter_Quickshot"},
  {"mongoose bite", "Interface\\Icons\\Ability_Hunter_SwiftStrike"},
  {"aimed shot", "Interface\\Icons\\INV_Spear_07"},
  {"concussive shot", "Interface\\Icons\\Spell_Frost_Stun"},
  {"searing pain", "Interface\\Icons\\Spell_Fire_SoulBurn"},
  {"scorch", "Interface\\Icons\\Spell_Fire_SoulBurn"},
  {"flamestrike", "Interface\\Icons\\Spell_Fire_SelfDestruct"},
  {"arcane blast", "Interface\\Icons\\Spell_Arcane_Blast"},
  {"siphon life", "Interface\\Icons\\Spell_Shadow_Requiem"},
  {"shadowburn", "Interface\\Icons\\Spell_Shadow_ScourgeBuild"},
  {"rain of fire", "Interface\\Icons\\Spell_Shadow_RainOfFire"},
  {"hellfire", "Interface\\Icons\\Spell_Fire_Incinerate"},
  {"thorns", "Interface\\Icons\\Spell_Nature_Thorns"},
  {"retribution aura", "Interface\\Icons\\Spell_Holy_AuraOfLight"},
  {"arcane", "Interface\\Icons\\Spell_Nature_WispSplode"},
  {"totem", "Interface\\Icons\\Spell_Nature_StoneClawTotem"},
}
local MELEE_FALLBACK = "Interface\\Icons\\Ability_MeleeDamage"
-- Icons come from (1) SuperWoW SpellInfo(spellId) if available, (2) your own spellbook
-- (works for any class), (3) the small built-in list above.
local bookIcons = {}
local bookIdx = {}     -- lowercase spell name -> spellbook slot (highest rank wins); used by cooldown alerts
local function ScanSpellbook()
  if not (GetSpellName and GetSpellTexture) then return end
  local found, idxs = {}, {}
  local books = { "spell", "pet" }
  for b=1, 2 do
    local i = 1
    while i < 500 do
      local n = GetSpellName(i, books[b])
      if not n or n == "" then break end
      local t = GetSpellTexture(i, books[b])
      if t then found[string.lower(n)] = t end
      if b == 1 then idxs[string.lower(n)] = i end
      i = i + 1
    end
  end
  bookIcons = found
  bookIdx = idxs
  for n, t in pairs(found) do NS.Learn(n, t) end
end
-- Icons are remembered between sessions and shared by all your characters:
-- an alt can show icons for spells that only another character has in its spellbook.
function NS.Learn(name, tex)
  if not name or not tex or not ROOT.icons then return end
  local l = string.lower(name)
  if ROOT.icons[l] == tex then return end
  if not ROOT.icons[l] then
    ROOT.iconN = (ROOT.iconN or 0) + 1
    if ROOT.iconN > 1200 then return end
  end
  ROOT.icons[l] = tex
end
-- a texture is only usable if it exists and is not the "?" placeholder
local function GoodTex(t)
  if not t or t == "" then return nil end
  if string.find(string.lower(tostring(t)), "inv_misc_questionmark", 1, true) then return nil end
  return t
end

-- Icons of everything on your action bars (slots 1-120), keyed by lowercase name.
-- Covers weapon imbues, procs, items and custom server spells that the spellbook does not list.
local actionIcons = {}
local actionDirty = true
local lastActionScan = 0
local scanTip = nil
local function ScanActionBar()
  lastActionScan = GetTime(); actionDirty = false
  if not (GetActionTexture and HasAction) then return end
  if not scanTip then scanTip = CreateFrame("GameTooltip", "NSCTScanTip", UIParent, "GameTooltipTemplate") end
  local tipText = getglobal("NSCTScanTipTextLeft1")
  local found = {}
  for slot=1, 120 do
    local tex = GoodTex(GetActionTexture(slot))
    if tex and HasAction(slot) then
      local name = nil
      if scanTip and tipText then
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
        scanTip:ClearLines()
        scanTip:SetAction(slot)
        name = tipText:GetText()
      end
      if (not name or name == "") and GetActionText then name = GetActionText(slot) end
      if name and name ~= "" then
        local l = string.lower(name)
        if not found[l] then found[l] = tex end
      end
    end
  end
  actionIcons = found
end

-- Icons of the items in your bags (potions, bandages ...), keyed by lowercase item name.
local itemIcons = {}
local bagDirty = true
local lastBagScan = 0
local function ScanBags()
  lastBagScan = GetTime(); bagDirty = false
  if not (GetContainerNumSlots and GetContainerItemLink and GetContainerItemInfo) then return end
  local found = {}
  for bag=0, 4 do
    local n = GetContainerNumSlots(bag)
    if n then
      for slot=1, n do
        local link = GetContainerItemLink(bag, slot)
        if link then
          local _, _, nm = string.find(link, "%[(.-)%]")
          local tex = GoodTex(GetContainerItemInfo(bag, slot))
          if nm and tex then found[string.lower(nm)] = tex end
        end
      end
    end
  end
  itemIcons = found
end

-- Auto attacks show the weapon you are holding: main hand (slot 16) for melee, ranged/wand (slot 18) for Shoot etc.
local RANGED_NAMES = { ["shoot"]=true, ["auto shot"]=true, ["throw"]=true }
local function WeaponIcon(l)
  if not GetInventoryItemTexture then return nil end
  if RANGED_NAMES[l] then return GoodTex(GetInventoryItemTexture("player", 18)) end
  if l == "attack" then return GoodTex(GetInventoryItemTexture("player", 16)) or MELEE_FALLBACK end
  return nil
end

-- name lookup order: spellbook -> action bars -> built-in list
local function LookupName(key)
  if not key then return nil end
  local l = string.lower(key)
  local base = string.gsub(l, "%s+[ivx]+$", "")   -- "searing totem iv" -> "searing totem"
  if bookIcons[l] then return bookIcons[l] end
  if bookIcons[base] then return bookIcons[base] end
  if actionIcons[l] then return actionIcons[l] end
  if actionIcons[base] then return actionIcons[base] end
  if itemIcons[l] then return itemIcons[l] end
  local lr = ROOT.icons
  if lr then
    if lr[l] then return lr[l] end
    if lr[base] then return lr[base] end
  end
  for i=1, table.getn(ICONS) do
    if string.find(l, ICONS[i][1], 1, true) then return ICONS[i][2] end
  end
  return nil
end

local function IconFor(a, b, id, kind)
  local isTotem = (kind == "totem")
  if not isTotem then
    -- melee / ranged auto attacks: the equipped weapon
    local w = nil
    if a then w = WeaponIcon(string.lower(a)) end
    if not w and b then w = WeaponIcon(string.lower(b)) end
    if w then return w end
  end
  local t
  if isTotem then
    -- totems: the totem's own name FIRST, never the "Attack" weapon icon
    t = LookupName(b)
    if not t then t = LookupName(a) end
    if t then return t end
  end
  if id and SpellInfo then
    local ok, n, r, tex = pcall(SpellInfo, id)
    if ok then
      tex = GoodTex(tex)           -- "?" textures are rejected and we keep looking
      if tex then NS.Learn(n, tex); return tex end
    end
  end
  if not isTotem then
    t = LookupName(a)
    if not t then t = LookupName(b) end
  end
  return t
end

------------------------------------------------------------
-- NAMEPLATE TRACKING
-- P[frame]  = info about each nameplate frame (name, health bar, guid, recent health drop)
-- byName    = name -> list of plate frames
-- byGUID    = guid -> plate frame (only when SuperWoW gives plate GUIDs)
------------------------------------------------------------
local P = {}
local byName, byGUID = {}, {}
local lastDestGUID = nil
local plateCount, plateGuidCount = 0, 0

local function NormGUID(g)
  if g == nil or g == "" or g == 0 or g == "0" or g == "0x0000000000000000" then return nil end
  return string.lower(tostring(g))
end

local function ScanPlates()
  local now = GetTime()
  byName, byGUID = {}, {}
  plateCount, plateGuidCount = 0, 0
  local ch = { WorldFrame:GetChildren() }
  for i=1, table.getn(ch) do
    local c = ch[i]
    if c and not c:GetName() then
      local info = P[c]
      if not info then
        info = {}
        P[c] = info
        local regs = { c:GetRegions() }
        for j=1, table.getn(regs) do
          local r = regs[j]
          if r and r.GetObjectType and r:GetObjectType() == "FontString" then info.fs = r break end
        end
        if not info.fs then info.skip = true end
        local b = c:GetChildren()
        if b and b.GetObjectType and b:GetObjectType() == "StatusBar" then info.bar = b end
      end
      if not info.skip then
        local vis = c:IsVisible()
        if vis then info.lastSeen = now end
        if vis or (info.lastSeen and now - info.lastSeen < 0.6) then
          local nm = info.fs:GetText()
          if (not nm or nm == "") and not vis then nm = info.name end
          if nm and nm ~= "" then
            -- health-drop tracking (used to tell same-name mobs apart)
            if vis and info.bar then
              local val = info.bar:GetValue()
              local _, mx = info.bar:GetMinMaxValues()
              if mx and mx > 0 and val then
                local frac = val / mx
                if info.wasVis and info.name == nm and info.prev then
                  local d = info.prev - frac
                  if d > 0.0005 then
                    info.pend = (info.pend or 0) + d
                    info.pendAbs = (info.pendAbs or 0) + ((info.prevVal or val) - val)
                    info.absMode = (mx > 100)      -- bar holds real hit points (not a 0-100 percentage)
                    info.pt = now
                  end
                end
                info.prev = frac; info.prevVal = val
              end
            else
              info.prev = nil
            end
            if info.pt and now - info.pt > 1 then info.pend = 0; info.pendAbs = 0 end
            info.name = nm
            info.wasVis = vis
            -- GUID from SuperWoW: nameplate:GetName(1) returns the unit GUID
            if vis then
              local ok, g = pcall(c.GetName, c, 1)
              info.guid = ok and NormGUID(g) or nil
            end
            plateCount = plateCount + 1
            if not byName[nm] then byName[nm] = {} end
            table.insert(byName[nm], c)
            if info.guid then byGUID[info.guid] = c; plateGuidCount = plateGuidCount + 1 end
          end
        else
          info.wasVis = false
          info.prev = nil
        end
      end
    end
  end
end

-- "Where does my own character's number go?" (no own nameplate in 1.12)
local selfAnchor = CreateFrame("Frame", nil, UIParent)
selfAnchor:SetWidth(1); selfAnchor:SetHeight(1)
selfAnchor:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
-- auras appear to the left of your character, mana gains to the right
local auraAnchor = CreateFrame("Frame", nil, UIParent)
auraAnchor:SetWidth(1); auraAnchor:SetHeight(1)
auraAnchor:SetPoint("CENTER", UIParent, "CENTER", -150, 40)
local manaAnchor = CreateFrame("Frame", nil, UIParent)
manaAnchor:SetWidth(1); manaAnchor:SetHeight(1)
manaAnchor:SetPoint("CENTER", UIParent, "CENTER", 150, 40)
-- SCROLL AREAS (MSBT style): "in" = damage taken + your heals, "note" = auras + mana.
-- Numbers scroll up in a column and wait for each other, so they never pile on top of each other
-- and never mix with the numbers over enemy nameplates.
local inAnchor = CreateFrame("Frame", nil, UIParent)
inAnchor:SetWidth(1); inAnchor:SetHeight(1)
local noteAnchor = CreateFrame("Frame", nil, UIParent)
noteAnchor:SetWidth(1); noteAnchor:SetHeight(1)
-- the third column is for ALERTS: procs, "cooldown ready", low health / low mana
local procAnchor = CreateFrame("Frame", nil, UIParent)
procAnchor:SetWidth(1); procAnchor:SetHeight(1)
local scrollAreas = {
  ["in"]   = { anchor=inAnchor,   queue={}, last=nil, styleKey="styleIn" },
  ["note"] = { anchor=noteAnchor, queue={}, last=nil, styleKey="styleNote" },
  ["proc"] = { anchor=procAnchor, queue={}, last=nil, styleKey="styleProc" },
}
-- motion styles (each column, the damage numbers and the crits can have their own)
--   up / down = straight line   fountain = sideways arc that falls   arc = rainbow hump   static = stays, then fades
local STYLE_LIST = { "up", "down", "fountain", "arc", "static" }
local PLATE_ANIM  = { up="verticalUp", down="verticalDown", fountain="fountain", arc="arc", static="static" }
local SCROLL_ANIM = { up="scroll", down="scrolldown", fountain="fountain", arc="arc", static="static" }
local function PlaceAreas()
  local a = DB.area or "left"
  local ix, iy, nx, ny = -260, -40, 260, -40
  local px, py = DB.procX or 0, DB.procY or 120
  if a == "right" then ix, nx = 260, -260
  elseif a == "center" then ix, nx = 0, -260
  elseif a == "custom" then
    ix = DB.inX or DB.areaX or -260; iy = DB.inY or DB.areaY or -40
    nx = DB.noteX or (DB.areaX and -DB.areaX) or 260; ny = DB.noteY or DB.areaY or -40
  end
  NS.pos = { ix, iy, nx, ny }
  inAnchor:ClearAllPoints();   inAnchor:SetPoint("CENTER", UIParent, "CENTER", ix, iy)
  noteAnchor:ClearAllPoints(); noteAnchor:SetPoint("CENTER", UIParent, "CENTER", nx, ny)
  procAnchor:ClearAllPoints(); procAnchor:SetPoint("CENTER", UIParent, "CENTER", px, py)
  if NS.PlaceHandles then NS.PlaceHandles(ix, iy, nx, ny, px, py) end
end
PlaceAreas()
local SCROLL_SPEED = 100

------------------------------------------------------------
-- NUMBER OBJECTS (pooled, WoW frames can never be freed)
------------------------------------------------------------
local pool = {}
local active = {}
local function GetItem()
  local it
  if table.getn(pool) > 0 then it = table.remove(pool) end
  if not it then
    local fr = CreateFrame("Frame", nil, UIParent)
    fr:SetFrameStrata("HIGH"); fr:SetWidth(1); fr:SetHeight(1)
    fr:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    it = { frame=fr, fs=fr:CreateFontString(nil, "OVERLAY"), icon=fr:CreateTexture(nil, "BACKGROUND") }
  end
  it.frame:Show()
  return it
end
local function Release(it)
  it.frame:Hide(); it.icon:Hide()
  table.insert(pool, it)
end

local function Spawn(plate, text, size, alpha, col, anim, iconTex, dur, startY)
  if anim ~= "scroll" and table.getn(active) >= (DB.maxNumbers or 40) then return nil end   -- performance cap
  if size < 8 then size = 8 end
  local it = GetItem()
  it.fs:SetFont(FONT, size, "OUTLINE")
  it.fs:SetTextColor(HexToRGB(col))
  it.fs:SetAlpha(alpha)
  it.fs:SetText(text)
  startY = startY or 6
  it.fs:ClearAllPoints()
  it.fs:SetPoint("BOTTOM", plate, "TOP", 0, startY)
  if iconTex and DB.showIcon then
    it.icon:SetTexture(iconTex); it.icon:SetTexCoord(0.062,0.938,0.062,0.938)
    it.icon:SetWidth(size); it.icon:SetHeight(size)
    it.icon:ClearAllPoints(); it.icon:SetPoint("RIGHT", it.fs, "LEFT", -2, 0)
    it.icon:SetAlpha(alpha); it.icon:Show()
  else
    it.icon:Hide()
  end
  local dir = 1; if math.random(2) == 1 then dir = -1 end
  local ent = {
    it=it, t=0, plate=plate, anim=anim, alpha=alpha, startY=startY,
    dur=(dur or 1.0) * DB.animSpeed,
    arcX=dir*math.random(50,150), arcTop=math.random(10,50), arcBot=-math.random(10,50),
  }
  table.insert(active, ent)
  return ent
end

-- queue a line into a scroll area; ScrollPump (called every frame) releases it when there is room
local function ScrollAdd(key, text, size, alpha, col, icon)
  local ar = scrollAreas[key]
  if table.getn(ar.queue) >= 15 then table.remove(ar.queue, 1) end
  table.insert(ar.queue, { text=text, size=size, alpha=alpha, col=col, icon=icon })
end
local SCROLL_KEYS = { "in", "note", "proc" }
local function ScrollPump()
  for k=1, 3 do
    local ar = scrollAreas[SCROLL_KEYS[k]]
    local nxt = ar.queue[1]
    if nxt then
      local last = ar.last
      local style = DB[ar.styleKey] or "up"
      local ready
      if (not last) or last.dead then ready = true
      elseif style == "up" or style == "down" then ready = (last.t * SCROLL_SPEED >= nxt.size + 4)   -- room in the column
      elseif style == "static" then ready = (last.t >= last.dur * 0.9)                              -- one at a time, same spot
      else ready = (last.t >= 0.45) end
      if ready then
        table.remove(ar.queue, 1)
        ar.last = Spawn(ar.anchor, nxt.text, nxt.size, nxt.alpha, nxt.col, SCROLL_ANIM[style] or "scroll", nxt.icon, 2.0, 0)
      end
    end
  end
end

-- is this spell one of a totem's? (some servers report totem hits as coming from the shaman)
local function IsTotemSpell(n)
  if not n then return false end
  local l = string.lower(n)
  return string.find(l, "totem", 1, true) ~= nil or string.find(l, "searing bolt", 1, true) ~= nil
      or string.find(l, "fire nova", 1, true) ~= nil
end

-- Small-hit tracking
local numEv, lastTime, runAvg = 0, nil, 0

-- Rapid ticks (DoTs, totem and pet hits) on the same plate are held for a moment and shown as ONE number.
local mergeBuf = {}
-- small text after the number: "!" for crits, "(glancing, 40 absorbed ...)", "x3" for merged ticks
local function TagText(rec)
  local s = ""
  if rec.crit then s = "!" end
  local p = ""
  if rec.glance then p = p..", glancing" end
  if rec.crush then p = p..", crushing" end
  if rec.absorb then p = p..", "..Format(rec.absorb).." absorbed" end
  if rec.resist then p = p..", "..Format(rec.resist).." resisted" end
  if rec.block then p = p..", "..Format(rec.block).." blocked" end
  if p ~= "" then s = s.." ("..string.sub(p, 3)..")" end
  if rec.merged and rec.merged > 1 then s = s.." x"..rec.merged end
  return s
end

-- rec fields: name, amt, crit, kind (hit/dot/totem/pet/heal/taken/miss), spell, srcName, overkill, missType, self
--             optional: absorb, resist, block, glance, crush, merged
local function ShowRec(plate, rec)
  local kind = rec.kind
  if DB.mergeHits and not rec.noMerge and not rec.self and rec.amt and (kind == "dot" or kind == "totem" or kind == "pet" or kind == "reflect") then
    local key = tostring(plate).."|"..kind.."|"..tostring(rec.spell)
    local e = mergeBuf[key]
    if e then
      e.rec.amt = e.rec.amt + rec.amt; e.n = e.n + 1
      if rec.crit then e.rec.crit = true end
      if rec.overkill and rec.overkill > 0 then e.rec.overkill = rec.overkill end
    else
      mergeBuf[key] = { rec=rec, plate=plate, t=GetTime(), n=1 }
    end
    return
  end
  local isTarget = rec.self or (rec.name == UnitName("target") and plate:GetAlpha() > 0.995)
  local size, alpha = DB.fontSize, DB.alpha
  if not isTarget then size = DB.offTargetSize; alpha = DB.offTargetAlpha end
  -- lines that go to the personal scroll columns have their own sizes
  local selfScroll = rec.self and DB.personalScroll and (kind == "taken" or kind == "heal" or kind == "miss")
  if selfScroll then
    if kind == "heal" then size = DB.noteSize else size = DB.inSize end
    alpha = DB.alpha
  end
  local amount = rec.amt
  if kind == "hit" and DB.smallHits and amount then
    local now = GetTime()
    if not lastTime or (lastTime + 30 < now) then numEv = 0; runAvg = 0 end
    runAvg = ((runAvg*numEv) + amount) / (numEv+1); numEv = numEv + 1; lastTime = now
    if (not rec.crit and amount < 0.5*runAvg) or (rec.crit and amount/2 < 0.5*runAvg) then size = size * DB.smallHitsScale end
  end
  if rec.crit and kind ~= "miss" then size = size * DB.critScale end

  local col = COL.own
  if kind == "heal" then col = COL.heal
  elseif kind == "miss" then col = COL.miss
  elseif kind == "totem" then col = COL.totem
  elseif kind == "pet" then col = COL.pet
  elseif kind == "taken" then col = COL.taken end

  local anim = PLATE_ANIM[DB.styleHit or "fountain"] or "fountain"
  if rec.crit or kind == "miss" then anim = PLATE_ANIM[DB.styleCrit or "up"] or "verticalUp" end
  local txt
  if kind == "miss" then txt = rec.missType or "Miss" else txt = Format(amount or 0) end
  if rec.self and kind == "heal" then txt = "+"..txt end
  if DB.showTags and kind ~= "miss" then txt = txt..TagText(rec) end
  local icon
  if rec.self and rec.spell and string.lower(rec.spell) == "attack" then
    icon = MELEE_FALLBACK          -- an enemy's melee swing on me: plain crossed axes, not MY weapon
  else
    icon = IconFor(rec.spell, rec.srcName, rec.spellId, kind)
  end
  if selfScroll then
    -- health you gain goes in the aura column; damage taken and misses in the incoming column
    if kind == "heal" then ScrollAdd("note", txt, size, alpha, col, icon)
    else ScrollAdd("in", txt, size, alpha, col, icon) end
    return
  end
  -- crowded screen: numbers over plates that are not your target (and not crits) are dropped first
  if not isTarget and not rec.crit and table.getn(active) >= (DB.maxNumbers or 40) * 0.7 then return end
  Spawn(plate, txt, size, alpha, col, anim, icon, 1.0, 6)

  -- Overkill: only on a killing blow (combat log overkill field > 0)
  if DB.showOverkill and rec.overkill and rec.overkill > 0 and kind ~= "heal" and kind ~= "miss" and kind ~= "taken" then
    -- always drawn like a crit (crit size, crit motion style), so it never looks like a small hit
    local osz = size
    if not rec.crit then osz = size * DB.critScale end
    local oanim = PLATE_ANIM[DB.styleCrit or "up"] or "verticalUp"
    local oy = 6
    if oanim == "verticalUp" then oy = 6 + osz end        -- start above the damage number so they do not overlap
    Spawn(plate, "Overkill "..Format(rec.overkill), osz, alpha, COL.overkill, oanim, nil, 1.5, oy)
  end
end

function NS.FlushMerges(now, force)
  for k, e in pairs(mergeBuf) do
    if force or now - e.t >= (DB.mergeWindow or 0.3) then
      mergeBuf[k] = nil
      e.rec.noMerge = true
      e.rec.merged = e.n
      ShowRec(e.plate, e.rec)
    end
  end
end

------------------------------------------------------------
-- PICKING THE RIGHT PLATE
-- 1) GUID match (exact)   2) only one plate with that name
-- 3) twins: the plate whose health bar just dropped
-- 4) last resort for MY OWN hits only: the plate that is my target. Never for totems.
------------------------------------------------------------
local guidHits, guidMisses, guidMismatch = 0, 0, false
local function ResolvePlate(rec, final)
  if rec.guid then
    if byGUID[rec.guid] then guidHits = guidHits + 1; return byGUID[rec.guid] end
    -- STRICT: plates carry GUIDs (SuperWoW), so a GUID that has no plate means "that mob has no
    -- plate right now" - never guess by name, the number could jump to a twin.
    if plateGuidCount > 0 and not guidMismatch then
      guidMisses = guidMisses + 1
      -- safety valve: if GUIDs have NEVER matched, the two GUID formats differ - stop being strict
      if guidHits == 0 and guidMisses >= 5 then
        guidMismatch = true
        Msg("plate GUIDs never match combat log GUIDs - using name + health tracking instead. (/nsct guid to look)")
      end
      return nil, "none"
    end
  end
  local cands = byName[rec.name]
  if not cands then return nil, "none" end
  local n = table.getn(cands)
  if n == 1 then return cands[1] end
  -- twins: pick the plate whose health just dropped. With real hit points on the bar, the one whose
  -- drop is closest to this hit; with percentages, the one that dropped first (oldest unclaimed drop).
  local best, bs = nil, nil
  for i=1, n do
    local inf = P[cands[i]]
    if (inf.pend or 0) > 0.0005 then
      local score
      if rec.amt and inf.absMode and inf.pendAbs then score = math.abs(inf.pendAbs - rec.amt)
      else score = inf.pt or 0 end
      if not bs or score < bs then best = cands[i]; bs = score end
    end
  end
  if best then P[best].pend = 0; P[best].pendAbs = 0; return best end
  if final then
    if not rec.totem and rec.name == UnitName("target") then
      for i=1, n do if cands[i]:GetAlpha() > 0.995 then return cands[i] end end
    end
    return nil, "none"
  end
  return nil, "wait"
end

-- AURAS (gained / faded on you, any class, procs included) and MANA GAINS (totems, potions, etc.)
local enterTime = 0
local lastAura = {}
local curSpellId = nil
local bandageT = 0          -- when "Recently Bandaged" last landed on me (so bandage ticks get a bandage icon)
local function AuraEvent(gain, name, id, auraType)
  if not name or name == "" then return end
  local now = GetTime()
  if gain and name == "Recently Bandaged" then bandageT = now end
  if not DB.showAuras then return end
  if now - enterTime < 5 then return end            -- ignore the burst of buffs when loading in
  local key = (gain and "+" or "-")..name
  if lastAura[key] and now - lastAura[key] < 2 then return end
  lastAura[key] = now
  local col = COL.fade
  if gain then
    if auraType == "DEBUFF" then col = COL.debuff else col = COL.buff end
  end
  local txt = (gain and "+ " or "- ")..name
  -- PROC ALERT: buffs in your proc list (/nsct proc) go to their own alert column, big, with an optional sound
  if gain and DB.procs and DB.procs[string.lower(name)] then
    NS.ProcLine("! "..name.." !", math.floor(DB.noteSize * (DB.procScale or 1.5)), COL.proc, IconFor(name, nil, id))
    NS.Sound(DB.soundProc)
    return
  end
  NS.NoteLine(txt, DB.noteSize, col, IconFor(name, nil, id))
end
local function PowerEvent(amount, ptype, spell, id)
  if not DB.showMana or not amount or amount <= 0 then return end
  if ptype ~= nil and ptype ~= 0 and ptype ~= "0" then return end   -- mana only
  local now = GetTime()
  local key = "P"..amount
  if lastAura[key] and now - lastAura[key] < 0.3 then return end
  lastAura[key] = now
  if DB.personalScroll then
    ScrollAdd("note", "+"..Format(amount).." Mana", DB.noteSize, DB.alpha, COL.mana, IconFor(spell, nil, id))
  else
    Spawn(manaAnchor, "+"..Format(amount).." Mana", DB.noteSize, DB.alpha, COL.mana, "fountain", IconFor(spell, nil, id), 1.0, 6)
  end
end

local pending = {}
local healCredit, pendGain = {}, {}   -- heals already reported / health rises seen on my own bar
local seen = {}   -- dedupe between combat log and chat parsing
local guidScanned = {}   -- guid -> last time we rescanned plates because we had no plate for it

local function Dispatch(rec)
  rec.t = GetTime()
  if rec.spellId == nil then rec.spellId = curSpellId end
  if rec.crit == 0 or rec.crit == "0" then rec.crit = nil end   -- a crit flag of 0 means "not a crit" (0 is true in Lua)
  -- your own filters: hidden spells (/nsct hide X) and the minimum hit size (/nsct minhit N)
  if rec.spell and DB.hiddenSpells and DB.hiddenSpells[string.lower(rec.spell)] then return end
  if rec.amt and (DB.minDamage or 0) > 0 and rec.amt < DB.minDamage
     and (rec.kind == "hit" or rec.kind == "dot" or rec.kind == "totem" or rec.kind == "pet" or rec.kind == "reflect") and not rec.crit then return end
  -- dedupe (same name+amount, or same miss, seen from the other source within 0.3s)
  local dkey = nil
  if rec.amt and rec.name then
    dkey = (rec.kind == "heal" and "H|" or (rec.kind == "taken" and "T|" or ""))..rec.name.."|"..rec.amt
  elseif rec.kind == "miss" then dkey = tostring(rec.name).."|miss|"..tostring(rec.missType) end
  if dkey then
    local s = seen[dkey]
    if s and s.src ~= rec.src and rec.t - s.t < 0.3 then return end
    seen[dkey] = { t=rec.t, src=rec.src }
  end
  if rec.self and rec.kind == "heal" and rec.src ~= "hp" and rec.amt then
    table.insert(healCredit, { t=rec.t, amt=rec.amt })   -- so the health-bar fallback does not show it twice
  end
  if rec.self then ShowRec(selfAnchor, rec); return end
  if not rec.name then return end
  -- a GUID we have no plate for yet: the plate may have just appeared, so look again right now
  if rec.guid and not byGUID[rec.guid] then
    local last = guidScanned[rec.guid]
    if not last or rec.t - last > 0.25 then
      guidScanned[rec.guid] = rec.t
      ScanPlates()
    end
  end
  local plate, state = ResolvePlate(rec, false)
  if not plate and not rec.guid and not byName[rec.name] then
    ScanPlates()
    plate, state = ResolvePlate(rec, false)
  end
  if plate then ShowRec(plate, rec)
  elseif state == "wait" then
    if table.getn(pending) < 30 then table.insert(pending, rec) end
  else
    Dbg("no plate for "..tostring(rec.name).." ("..tostring(rec.amt)..") - nothing shown")
  end
end

------------------------------------------------------------
-- MAIN UPDATE
------------------------------------------------------------
-- HEALTH GAINED, whatever the server prints: bandages, food, potions, procs and anything else that
-- raises my health bar. Every rise is compared with the heals the combat log / chat already reported;
-- only the part nobody explained is shown. Out of combat, tiny rises (normal regeneration) are ignored.
local function ReconcileHeals(now)
  for i=table.getn(healCredit), 1, -1 do
    if now - healCredit[i].t > 3 then table.remove(healCredit, i) end
  end
  local gi = 1
  while gi <= table.getn(pendGain) do
    local g = pendGain[gi]
    if now - g.t >= 0.5 then
      local explained = 0
      for i=1, table.getn(healCredit) do
        local c = healCredit[i]
        if not c.used and c.t >= g.t - 0.6 and c.t <= g.t + 0.5 then explained = explained + c.amt; c.used = true end
      end
      local resid = g.amt - explained
      local frac = 0.01
      if UnitAffectingCombat("player") then frac = 0.002 end
      if DB.showHeals and resid >= math.max(3, g.max * frac) then
        local sp = nil
        if now - bandageT < 12 then sp = "First Aid" end      -- "Recently Bandaged" is on me: show the bandage icon
        Dispatch({ src="hp", name=UnitName("player"), self=true, amt=resid, kind="heal", spell=sp })
      end
      table.remove(pendGain, gi)
    else
      gi = gi + 1
    end
  end
end
local hpLast, hpMaxLast = nil, nil
local hpFrame = CreateFrame("Frame")
hpFrame:RegisterEvent("UNIT_HEALTH")
hpFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
hpFrame:RegisterEvent("PLAYER_DEAD")
hpFrame:SetScript("OnEvent", Safe("health", function()
  if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_DEAD" then hpLast = nil; return end
  if arg1 ~= "player" then return end
  if UnitIsDeadOrGhost("player") then hpLast = nil; return end
  local hp, mx = UnitHealth("player"), UnitHealthMax("player")
  if hpLast and hpMaxLast == mx and hp > hpLast and table.getn(pendGain) < 20 then
    table.insert(pendGain, { t=GetTime(), amt=hp-hpLast, max=mx })
  end
  hpLast = hp; hpMaxLast = mx
end))

local scanT = 0
local updater = CreateFrame("Frame")
updater:SetScript("OnUpdate", Safe("update", function()
  local dt = arg1 or 0
  scanT = scanT + dt
  if scanT >= 0.1 then
    scanT = 0
    ScanPlates()
    local now = GetTime()
    ReconcileHeals(now)
    NS.tick(now)
    local pi = 1
    while pi <= table.getn(pending) do      -- oldest hit first, so near-simultaneous twins keep their order
      local rec = pending[pi]
      local old = now - rec.t > 0.35
      local plate = ResolvePlate(rec, old)
      if plate then ShowRec(plate, rec); table.remove(pending, pi)
      elseif old then Dbg("twins unresolved, dropped: "..tostring(rec.name)); table.remove(pending, pi)
      else pi = pi + 1 end
    end
    for k,s in pairs(seen) do if now - s.t > 1 then seen[k] = nil end end
    for k,tm in pairs(guidScanned) do if now - tm > 5 then guidScanned[k] = nil end end
    if actionDirty and now - lastActionScan > 3 then ScanActionBar() end
    if bagDirty and now - lastBagScan > 3 then ScanBags() end
  end
  ScrollPump()
  for i=table.getn(active), 1, -1 do
    local a = active[i]
    a.t = a.t + dt
    if a.t >= a.dur then
      a.dead = true
      Release(a.it); table.remove(active, i)
    else
      local p = a.t / a.dur
      local x, y = 0, 0
      if a.anim == "verticalUp" then y = p * DB.riseDist
      elseif a.anim == "verticalDown" then y = -p * DB.riseDist
      elseif a.anim == "scroll" then y = a.t * SCROLL_SPEED
      elseif a.anim == "scrolldown" then y = -a.t * SCROLL_SPEED
      elseif a.anim == "arc" then
        x = p * a.arcX
        y = 4 * (a.arcTop + 40) * p * (1 - p)
      elseif a.anim == "fountain" then
        x = p * a.arcX
        local aa = 4*a.arcTop - 2*a.arcBot
        local bb = 4*a.arcTop - a.arcBot
        y = -aa*p*p + bb*p
      end
      a.it.fs:ClearAllPoints()
      a.it.fs:SetPoint("BOTTOM", a.plate, "TOP", x, a.startY + y)
      local fade
      if a.anim == "scroll" or a.anim == "scrolldown" then
        if p < 0.7 then fade = 1 else fade = (1-p)/0.3 end
      elseif a.anim == "static" then
        if p < 0.6 then fade = 1 else fade = (1-p)/0.4 end
      else fade = 1 - p end
      if fade < 0 then fade = 0 end
      a.it.fs:SetAlpha(a.alpha * fade)
      a.it.icon:SetAlpha(a.alpha * fade)
    end
  end
end))

------------------------------------------------------------
-- COMBAT LOG (ClassicAPI)
-- arg2 subevent, arg3 srcGUID, arg4 srcName, arg6 destGUID, arg7 destName
-- SWING_DAMAGE:  arg9 amount, arg10 overkill, arg15 crit
-- SPELL_DAMAGE:  arg10 spell, arg12 amount, arg13 overkill, arg18 crit
-- SPELL_HEAL:    arg10 spell, arg12 amount, arg15 crit
------------------------------------------------------------
-- Blizzard's floating combat text: hidden while this addon is active, put back on logout.
-- (An addon cannot run code after it is removed, so the restore happens every logout instead.
--  Remove the addon any time after a normal logout and the default text is already back.)
local BLIZZ_CVARS = { "CombatDamage", "CombatHealing" }   -- the only two CVars 1.12 has for this
local function TurnOffBlizzard()
  if not ROOT.orig then ROOT.orig = {} end
  for _, n in ipairs(BLIZZ_CVARS) do
    local ok, cur = pcall(GetCVar, n)
    if ok and cur ~= nil then
      if ROOT.orig[n] == nil then ROOT.orig[n] = cur       -- first run: remember what you had
      elseif cur == "1" then ROOT.orig[n] = "1" end      -- you turned it on yourself since
      pcall(SetCVar, n, "0")
    end
  end
  ROOT.hidden = true
end
local function RestoreBlizzard()
  if not ROOT.orig then return end
  for _, n in ipairs(BLIZZ_CVARS) do
    pcall(SetCVar, n, ROOT.orig[n] or "1")
  end
  ROOT.hidden = false
end

local f = CreateFrame("Frame")
f:RegisterEvent("VARIABLES_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_LOGOUT")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("SPELLS_CHANGED")
f:RegisterEvent("BAG_UPDATE")
f:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
f:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
f:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
f:SetScript("OnEvent", Safe("combat log", function()
  if event == "VARIABLES_LOADED" then
    if NameplateSCTOctoDB == nil then NameplateSCTOctoDB = {} end
    ROOT = NameplateSCTOctoDB
    NS.InitProfiles()
    return
  end
  if event == "PLAYER_LOGIN" then
    InstallErrorHandler()  -- other addons may have replaced the handler since load; re-hook
    NS.OnLogin()           -- picks this character's profile
    if DB.hideBlizzard then TurnOffBlizzard() end
    Msg("loaded. /nsct for commands. Left-click the Cleave minimap icon for the menu.")
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then enterTime = GetTime(); ScanSpellbook(); actionDirty = true; bagDirty = true; return end
  if event == "SPELLS_CHANGED" then ScanSpellbook(); actionDirty = true; return end
  if event == "ACTIONBAR_SLOT_CHANGED" or event == "ACTIONBAR_PAGE_CHANGED" then actionDirty = true; return end
  if event == "BAG_UPDATE" then bagDirty = true; return end
  if event == "PLAYER_LOGOUT" then
    if ROOT.hidden then RestoreBlizzard() end
    return
  end
  if event ~= "COMBAT_LOG_EVENT_UNFILTERED" then return end

  if DB.debug and type(arg3) == "boolean" and arg2 and (string.find(arg2, "DAMAGE") or string.find(arg2, "HEAL")) then
    Dbg("RAW 1-24: "..tostring(arg1).." | "..tostring(arg2).." | "..tostring(arg3).." | "..tostring(arg4).." | "..tostring(arg5)
      .." | "..tostring(arg6).." | "..tostring(arg7).." | "..tostring(arg8).." | "..tostring(arg9).." | "..tostring(arg10)
      .." | "..tostring(arg11).." | "..tostring(arg12).." | "..tostring(arg13).." | "..tostring(arg14).." | "..tostring(arg15)
      .." | "..tostring(arg16).." | "..tostring(arg17).." | "..tostring(arg18).." | "..tostring(arg19).." | "..tostring(arg20)
      .." | "..tostring(arg21).." | "..tostring(arg22).." | "..tostring(arg23).." | "..tostring(arg24))
  end
  if type(arg3) == "boolean" then
    -- This client sends the retail-style combat log: hideCaster, srcGUID, srcName, srcFlags, srcRaidFlags,
    -- destGUID, destName, destFlags, destRaidFlags, then the suffix (spell id, name, school, amount, overkill ...).
    -- Shift it into the layout the rest of this function reads (src/dst names, suffix starting at arg9).
    local a4, a5, a6, a8, a9, a10 = arg4, arg5, arg6, arg8, arg9, arg10
    local s12, s13, s14, s15, s16, s17 = arg12, arg13, arg14, arg15, arg16, arg17
    local s18, s19, s20, s21, s22, s23 = arg18, arg19, arg20, arg21, arg22, arg23
    arg3, arg4, arg5, arg6, arg7, arg8 = a4, a5, a6, a8, a9, a10
    arg9, arg10, arg11, arg12, arg13, arg14 = s12, s13, s14, s15, s16, s17
    arg15, arg16, arg17, arg18, arg19, arg20 = s18, s19, s20, s21, s22, s23
  end
  local sub, srcGUID, src, destGUID, dst = arg2, arg3, arg4, arg6, arg7
  if not sub then return end
  STAT.cl = STAT.cl + 1
  lastDestGUID = destGUID
  local me = UnitName("player")
  curSpellId = nil
  if string.find(sub, "^SPELL") or string.find(sub, "^RANGE") or sub == "DAMAGE_SHIELD" then curSpellId = arg9 end

  -- auras gained/faded on me, mana gained
  if sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REMOVED" then
    if dst == me then AuraEvent(sub == "SPELL_AURA_APPLIED", arg10, arg9, arg12) end
    return
  end
  if sub == "SPELL_ENERGIZE" or sub == "SPELL_PERIODIC_ENERGIZE" then
    if dst == me then PowerEvent(arg12, arg13, arg10, arg9) end
    return
  end

  -- FALL / DROWNING / LAVA damage on me (Personal): ENVIRONMENTAL_DAMAGE, arg9 = type ("Falling"), arg10 = amount
  if sub == "ENVIRONMENTAL_DAMAGE" then
    if dst == me and DB.personal then
      local eamt = tonumber(arg10)
      if eamt and eamt > 0 then Dispatch({ src="cl", name=me, self=true, amt=eamt, kind="taken", spell=tostring(arg9 or "Falling") }) end
    end
    return
  end

  local isPet = UnitExists("pet") and src ~= nil and src == UnitName("pet")
  local isTotem = src ~= nil and string.find(src, "Totem", 1, true) ~= nil
  local mine = (src == me)
  local gid = NormGUID(destGUID)

  if DB.debug and (string.find(sub, "DAMAGE") or string.find(sub, "HEAL")) then
    Dbg(sub.." "..tostring(src).." -> "..tostring(dst).." guid="..tostring(destGUID))
    -- raw combat-log fields, so we can see exactly what this client sends (amount, overkill ...)
    Dbg("NORM 1-20: "..tostring(arg1).." | "..tostring(arg2).." | "..tostring(arg3).." | "..tostring(arg4).." | "..tostring(arg5)
      .." | "..tostring(arg6).." | "..tostring(arg7).." | "..tostring(arg8).." | "..tostring(arg9).." | "..tostring(arg10)
      .." | "..tostring(arg11).." | "..tostring(arg12).." | "..tostring(arg13).." | "..tostring(arg14).." | "..tostring(arg15)
      .." | "..tostring(arg16).." | "..tostring(arg17).." | "..tostring(arg18).." | "..tostring(arg19).." | "..tostring(arg20))
  end

  -- HEALS (self-heals show over my character)
  if sub == "SPELL_HEAL" or sub == "SPELL_PERIODIC_HEAL" then
    if not DB.showHeals then return end
    local amt, crit = arg12, arg15
    if not amt or amt <= 0 then return end
    if dst == me then
      -- any heal that lands on me (my own, a totem's, another player's) shows in the aura column
      Dispatch({ src="cl", name=me, self=true, amt=amt, crit=crit, kind="heal", spell=arg10, srcName=src })
    elseif mine then
      Dispatch({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind="heal", spell=arg10, srcName=src })
    end
    return
  end

  -- DAMAGE TAKEN (Personal)
  if dst == me and not mine and not isTotem and not isPet then
    if DB.personal and (sub == "SWING_DAMAGE" or sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE" or sub == "DAMAGE_SHIELD") then
      local amt, crit
      local rec
      if sub == "SWING_DAMAGE" then
        amt, crit = arg9, arg15
        rec = NS.Extras({ src="cl", name=me, self=true, amt=amt, crit=crit, kind="taken", spell=arg10, srcName=src }, arg12, arg13, arg14, arg16, arg17)
      else
        amt, crit = arg12, arg18
        rec = NS.Extras({ src="cl", name=me, self=true, amt=amt, crit=crit, kind="taken", spell=arg10, srcName=src }, arg15, arg16, arg17, arg19, arg20)
      end
      if amt and amt > 0 then Dispatch(rec) end
    elseif DB.personal and DB.showMisses and (sub == "SWING_MISSED" or sub == "SPELL_MISSED" or sub == "RANGE_MISSED") then
      -- INCOMING miss / parry / dodge / block ... shown in your personal area
      local mt, sp
      if sub == "SWING_MISSED" then mt = arg9; sp = "Attack" else mt = arg12; sp = arg10 end
      Dispatch({ src="cl", name=me, self=true, kind="miss", missType=MissText(mt), spell=sp, srcName=src })
    end
    return
  end

  -- my stuff only: me, my pet (if enabled), totems
  if not mine and not isPet and not isTotem then return end
  if isPet and not DB.showPet and not isTotem then return end
  if dst == me then return end

  local kind = "hit"
  if isTotem then kind = "totem" elseif isPet then kind = "pet" end
  -- totem hits reported under the shaman's own name still count as totem damage (orange)
  if kind == "hit" and (sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE") and IsTotemSpell(arg10) then
    kind = "totem"; isTotem = true
  end
  if kind == "totem" and not DB.showTotem then return end

  if sub == "SWING_DAMAGE" then
    local amt, over, crit = arg9, arg10, arg15
    if amt and amt > 0 then
      Dispatch(NS.Extras({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind=kind, spell="Attack", srcName=src, overkill=over, totem=isTotem }, arg12, arg13, arg14, arg16, arg17))
    end
  elseif sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" then
    local amt, over, crit = arg12, arg13, arg18
    if amt and amt > 0 then
      Dispatch(NS.Extras({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind=kind, spell=arg10, srcName=src, overkill=over, totem=isTotem }, arg15, arg16, arg17, arg19, arg20))
    end
  elseif sub == "DAMAGE_SHIELD" then
    -- Thorns, Lightning Shield, Retribution Aura ...: damage the ENEMY takes for hitting me (source = me, target = the attacker)
    local amt, over, crit = arg12, arg13, arg18
    if amt and amt > 0 then
      Dispatch(NS.Extras({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind="reflect", spell=arg10, srcName=src, overkill=over }, arg15, arg16, arg17, arg19, arg20))
    end
  elseif sub == "SPELL_PERIODIC_DAMAGE" then
    if DB.showDots then
      local amt, over, crit = arg12, arg13, arg18
      if kind == "hit" then kind = "dot" end
      if amt and amt > 0 then
        Dispatch(NS.Extras({ src="cl", name=dst, guid=gid, amt=amt, crit=crit, kind=kind, spell=arg10, srcName=src, overkill=over, totem=isTotem }, arg15, arg16, arg17, arg19, arg20))
      end
    end
  elseif sub == "SWING_MISSED" then
    -- OUTGOING miss / parry / dodge / block / resist / immune ... over the enemy plate
    if DB.showMisses and mine then Dispatch({ src="cl", name=dst, guid=gid, kind="miss", missType=MissText(arg9), spell="Attack" }) end
  elseif sub == "SPELL_MISSED" or sub == "RANGE_MISSED" then
    if DB.showMisses and mine then Dispatch({ src="cl", name=dst, guid=gid, kind="miss", missType=MissText(arg12), spell=arg10 }) end
  end
end))

------------------------------------------------------------
-- CHAT FALLBACK (only used if the combat log event is silent; duplicates are filtered)
-- Totems: if we cannot read who the totem hit, we show NOTHING (never the player's target).
------------------------------------------------------------
local chatFrame = CreateFrame("Frame")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_SELF_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_SELF_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_SELF_MISSES")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_SELF_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_CREATURE_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_CREATURE_VS_CREATURE_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_CREATURE_VS_CREATURE_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_PET_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PET_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_CREATURE_VS_SELF_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_CREATURE_VS_SELF_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_HOSTILEPLAYER_HITS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_HOSTILEPLAYER_DAMAGE")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_SELF_BUFFS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_SELF_BUFF")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_FRIENDLYPLAYER_BUFF")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PARTY_BUFF")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_FRIENDLYPLAYER_BUFFS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_PERIODIC_PARTY_BUFFS")
chatFrame:RegisterEvent("CHAT_MSG_SPELL_AURA_GONE_SELF")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_CREATURE_VS_SELF_MISSES")
chatFrame:RegisterEvent("CHAT_MSG_COMBAT_HOSTILEPLAYER_MISSES")
chatFrame:SetScript("OnEvent", Safe("chat parsing", function()
  local msg = arg1 or ""
  Dbg("chat ["..tostring(event).."] "..msg)
  STAT.chat = STAT.chat + 1
  NS.LogLine(event, msg)
  local me = UnitName("player")
  local crit = string.find(msg, "crit", 1, true) ~= nil
  local s, e, c1, c2, c3
  curSpellId = nil

  -- heal lines built from the game's own text templates (works in any client language when the template exists)
  do
    local lsp, lam, lcr = NS.LocalHeal(msg)
    if lam then
      if DB.showHeals and lam > 0 then Dispatch({ src="chat", name=me, self=true, amt=lam, crit=lcr, kind="heal", spell=lsp }) end
      return
    end
  end
  -- mana gained ("You gain 20 Mana from Mana Spring Totem.")
  s,e,c1,c2,c3 = string.find(msg, "^You gain (%d+) (%a+) from (.-)%.?$")
  if c1 then
    if c2 == "Mana" then PowerEvent(tonumber(c1), 0, c3)
    elseif string.lower(c2) == "health" then
      -- potions, bandages, HoT ticks: "You gain 66 health from Linen Bandage." / "... from Joe's Rejuvenation."
      local sp = c3
      local _, _, owner, nm = string.find(sp, "^(.-)'s (.+)$")
      if nm then sp = nm end
      if DB.showHeals and tonumber(c1) and tonumber(c1) > 0 then
        Dispatch({ src="chat", name=me, self=true, amt=tonumber(c1), crit=false, kind="heal", spell=sp })
      end
    end
    return
  end
  -- direct heals on me: "Your Healing Wave heals you for 500." / "Joe's Healing Touch critically heals you for 700." / "Healing Stream Totem heals you for 40."
  do
    local hs, ha, hc = nil, nil, false
    s,e,c1,c2 = string.find(msg, "^Your (.-) critically heals you for (%d+)")
    if c2 then hs = c1; ha = c2; hc = true end
    if not hs then s,e,c1,c2 = string.find(msg, "^Your (.-) heals you for (%d+)"); if c2 then hs = c1; ha = c2 end end
    if not hs then s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) critically heals you for (%d+)"); if c3 then hs = c2; ha = c3; hc = true end end
    if not hs then s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) heals you for (%d+)"); if c3 then hs = c2; ha = c3 end end
    if not hs then s,e,c1,c2 = string.find(msg, "^(.-) critically heals you for (%d+)"); if c2 then hs = c1; ha = c2; hc = true end end
    if not hs then s,e,c1,c2 = string.find(msg, "^(.-) heals you for (%d+)"); if c2 then hs = c1; ha = c2 end end
    if hs then
      if DB.showHeals and tonumber(ha) and tonumber(ha) > 0 then
        Dispatch({ src="chat", name=me, self=true, amt=tonumber(ha), crit=hc, kind="heal", spell=hs })
      end
      return
    end
  end
  -- aura faded / gained / debuff applied on me
  s,e,c1 = string.find(msg, "^(.-) fades from you")
  if c1 then AuraEvent(false, c1, nil, "BUFF"); return end
  s,e,c1 = string.find(msg, "^You gain (.-)%.$")
  if c1 then
    if not string.find(c1, "^%d") then
      c1 = string.gsub(c1, "%s*%(%d+%)$", "")
      AuraEvent(true, c1, nil, "BUFF")
    end
    return
  end
  s,e,c1 = string.find(msg, "^You are afflicted by (.-)%.$")
  if c1 then
    c1 = string.gsub(c1, "%s*%(%d+%)$", "")
    AuraEvent(true, c1, nil, "DEBUFF")
    return
  end
  -- FALL damage and friends (Personal): "You fall and lose 55 health."
  do
    local fa = nil
    s,e,fa = string.find(msg, "^You fall and lose (%d+) health")
    if not fa then s,e,fa = string.find(msg, "^You are drowning and lose (%d+) health") end
    if not fa then s,e,fa = string.find(msg, "^You lose (%d+) health for swimming in") end
    if fa then
      if DB.personal and tonumber(fa) and tonumber(fa) > 0 then
        Dispatch({ src="chat", name=me, self=true, amt=tonumber(fa), kind="taken", spell="Falling" })
      end
      return
    end
  end
  -- Thorns / damage shields hitting the enemy: "You reflect 6 Nature damage to Defias Bandit."
  do
    local ra, rt = nil, nil
    s,e,ra,rt = string.find(msg, "^You reflect (%d+) %a+ damage to (.-)%.?$")
    if rt then
      if tonumber(ra) and tonumber(ra) > 0 then
        Dispatch({ src="chat", name=rt, amt=tonumber(ra), kind="reflect", spell=NS.ShieldName() })
      end
      return
    end
  end
  -- damage taken (Personal): "X hits you for 12.", "X's Fireball crits you for 90 Fire damage.", "You suffer 8 Nature damage from X's Y."
  local inAmt, inSpell, inCrit = nil, nil, false
  s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) hits you for (%d+)")
  if c3 then inAmt = c3; inSpell = c2 end
  if not inAmt then s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) crits you for (%d+)"); if c3 then inAmt = c3; inSpell = c2; inCrit = true end end
  if not inAmt then s,e,c1,c2 = string.find(msg, "^(.-) hits you for (%d+)"); if c2 then inAmt = c2; inSpell = "Attack" end end
  if not inAmt then s,e,c1,c2 = string.find(msg, "^(.-) crits you for (%d+)"); if c2 then inAmt = c2; inSpell = "Attack"; inCrit = true end end
  if not inAmt then s,e,c1,c2,c3 = string.find(msg, "^You suffer (%d+) .- damage from (.-)'s (.-)%.?$"); if c1 then inAmt = c1; inSpell = c3 end end
  if not inAmt then s,e,c1,c2 = string.find(msg, "^(.-) reflects (%d+) %a+ damage to you"); if c2 then inAmt = c2; inSpell = "Reflect" end end
  if inAmt then
    if DB.personal and not string.find(msg, "Totem", 1, true) and tonumber(inAmt) and tonumber(inAmt) > 0 then
      Dispatch({ src="chat", name=me, self=true, amt=tonumber(inAmt), crit=inCrit, kind="taken", spell=inSpell })
    end
    return
  end

  -- INCOMING misses: "X misses you."  "X attacks. You parry."  "X's Y was dodged."  "X's Y missed you."
  do
    local VERB = { parry="Parry", dodge="Dodge", block="Block", miss="Miss" }
    local WAS = { dodged="Dodge", parried="Parry", blocked="Block", resisted="Resist" }
    local mt, src2, sp2 = nil, nil, nil
    s,e,c1 = string.find(msg, "^(.-) misses you")
    if c1 then mt = "Miss"; src2 = c1; sp2 = "Attack" end
    if not mt then
      s,e,c1,c2 = string.find(msg, "^(.-) attacks%. You (%a+)")
      if c2 and VERB[c2] then mt = VERB[c2]; src2 = c1; sp2 = "Attack" end
    end
    if not mt then
      s,e,c1,c2 = string.find(msg, "^(.-)'s (.-) missed you")
      if c2 then mt = "Miss"; src2 = c1; sp2 = c2 end
    end
    if not mt then
      s,e,c1,c2,c3 = string.find(msg, "^(.-)'s (.-) was (%a+)%.?$")
      if c3 and WAS[c3] then mt = WAS[c3]; src2 = c1; sp2 = c2 end
    end
    if mt then
      if DB.personal and DB.showMisses then
        Dispatch({ src="chat", name=me, self=true, kind="miss", missType=mt, spell=sp2, srcName=src2 })
      end
      return
    end
  end
  -- OUTGOING parry / dodge / block: "You attack. X parries."  "Your Y was dodged by X."
  do
    local VERB2 = { parries="Parry", dodges="Dodge", blocks="Block" }
    local WAS2 = { dodged="Dodge", parried="Parry", blocked="Block", resisted="Resist" }
    local mt, tg, sp3 = nil, nil, nil
    s,e,c1,c2 = string.find(msg, "^You attack%. (.-) (%a+)%.?$")
    if c2 and VERB2[c2] then mt = VERB2[c2]; tg = c1; sp3 = "Attack" end
    if not mt then
      s,e,c1,c2,c3 = string.find(msg, "^Your (.-) was (%a+) by (.-)%.?$")
      if c2 and WAS2[c2] then mt = WAS2[c2]; tg = c3; sp3 = c1 end
    end
    if mt then
      if DB.showMisses and tg and tg ~= "" then Dispatch({ src="chat", name=tg, kind="miss", missType=mt, spell=sp3 }) end
      return
    end
  end

  if string.find(msg, "Totem", 1, true) then
    local amt, tgt
    s,e,amt = string.find(msg, "for (%d+)")
    if not amt then s,e,amt = string.find(msg, "suffers (%d+)") end
    s,e,tgt = string.find(msg, "^(.-) suffers")
    if not tgt then s,e,tgt = string.find(msg, "hits (.-) for %d+") end
    if not tgt then s,e,tgt = string.find(msg, "crits (.-) for %d+") end
    if tgt then tgt = string.gsub(tgt, "^%s+", ""); tgt = string.gsub(tgt, "%s+$", "") end
    amt = tonumber(amt)
    if not tgt or tgt == "" or not amt or amt <= 0 or tgt == me then Dbg("totem line not parsed, showing nothing"); return end
    local tn = "Totem"
    if string.find(msg, "Searing") then tn = "Searing Totem" elseif string.find(msg, "Magma") then tn = "Magma Totem" elseif string.find(msg, "Fire Nova") then tn = "Fire Nova Totem" end
    Dispatch({ src="chat", name=tgt, amt=amt, crit=crit, kind="totem", spell=tn, srcName=tn, totem=true })
    return
  end

  s,e,c1 = string.find(msg, "^You miss (.-)%.?$")
  if c1 then if DB.showMisses then Dispatch({ src="chat", name=c1, kind="miss", missType="Miss", spell="Attack" }) end return end
  s,e,c1,c2 = string.find(msg, "^Your (.-) missed (.-)%.?$")
  if c2 then if DB.showMisses then Dispatch({ src="chat", name=c2, kind="miss", missType="Miss", spell=c1 }) end return end

  local tgt, amt, spell, kind
  s,e,c1,c2 = string.find(msg, "^You hit (.-) for (%d+)")
  if c2 then tgt, amt, spell, kind = c1, c2, "Attack", "hit" end
  if not tgt then s,e,c1,c2 = string.find(msg, "^You crit (.-) for (%d+)"); if c2 then tgt, amt, spell, kind = c1, c2, "Attack", "hit" end end
  if not tgt then s,e,c1,c2,c3 = string.find(msg, "^Your (.-) hits (.-) for (%d+)"); if c3 then tgt, amt, spell, kind = c2, c3, c1, "hit" end end
  if not tgt then s,e,c1,c2,c3 = string.find(msg, "^Your (.-) crits (.-) for (%d+)"); if c3 then tgt, amt, spell, kind = c2, c3, c1, "hit" end end
  if not tgt then
    s,e,c1,c2,c3 = string.find(msg, "^(.-) suffers (%d+) .- damage from your (.-)%.?$")
    if c3 then tgt, amt, spell, kind = c1, c2, c3, "dot" end
  end
  amt = tonumber(amt)
  if not tgt or not amt or amt <= 0 then return end
  if kind == "dot" and not DB.showDots then return end
  Dispatch({ src="chat", name=tgt, amt=amt, crit=crit, kind=kind, spell=spell })
end))

------------------------------------------------------------
-- EXTRAS (v3.0)
-- profiles + presets, draggable columns, proc / cooldown alerts, version check, settings window,
-- heal-line parsing from the game's own text templates, absorb / resist tags
------------------------------------------------------------
local function Num(v) v = tonumber(v); if v and v > 0 then return v end return nil end
local function Fl(v) if v == nil or v == false or v == 0 or v == "0" then return nil end return true end
-- absorbed / resisted / blocked amounts and glancing / crushing flags from the combat log
function NS.Extras(rec, res, blk, ab, gl, cr)
  rec.resist = Num(res); rec.block = Num(blk); rec.absorb = Num(ab); rec.glance = Fl(gl); rec.crush = Fl(cr)
  return rec
end

-- last chat lines that mention heals / bandages (shown by /nsct lines, so the exact server wording can be pasted into a bug report)
function NS.LogLine(ev, msg)
  local l = string.lower(msg)
  if string.find(l, "heal", 1, true) or string.find(l, "bandage", 1, true) or string.find(l, "first aid", 1, true) or string.find(l, "health", 1, true) then
    if table.getn(lineLog) >= 12 then table.remove(lineLog, 1) end
    table.insert(lineLog, { ev=ev, msg=msg })
  end
end

-- Heal lines from the game's own text templates ("Your %s heals you for %d." in English, the translated
-- version in other clients). Only used when the template exists; the English patterns below still run after it.
local LOCAL_HEAL = {}
do
  local names = { "HEALEDSELFSELF", "HEALEDCRITSELFSELF", "HEALEDOTHERSELF", "HEALEDCRITOTHERSELF",
                  "PERIODICAURAHEALSELFSELF", "PERIODICAURAHEALOTHERSELF" }
  for i=1, table.getn(names) do
    local g = getglobal(names[i])
    if type(g) == "string" and not string.find(g, "$", 1, true) then
      local types = {}
      local pos = 1
      while true do
        local a, b, t = string.find(g, "%%([sd])", pos)
        if not a then break end
        table.insert(types, t); pos = b + 1
      end
      local pat = string.gsub(g, "([%^%$%(%)%.%[%]%*%+%-%?%%])", "%%%1")
      pat = string.gsub(pat, "%%%%s", "(.-)")
      pat = string.gsub(pat, "%%%%d", "(%%d+)")
      table.insert(LOCAL_HEAL, { pat="^"..pat, types=types, crit=(string.find(names[i], "CRIT", 1, true) ~= nil) })
    end
  end
end
function NS.LocalHeal(msg)
  for i=1, table.getn(LOCAL_HEAL) do
    local e = LOCAL_HEAL[i]
    local caps = { string.find(msg, e.pat) }
    if caps[1] then
      local amt, sp = nil, nil
      for j=1, table.getn(e.types) do
        local v = caps[2+j]
        if e.types[j] == "d" then amt = tonumber(v) else sp = v end
      end
      if amt then return sp, amt, e.crit end
    end
  end
  return nil
end

-- ALERT column (procs, cooldown ready, low health / mana); falls back to a floating number if scroll columns are off
function NS.ProcLine(txt, size, col, icon)
  if DB.personalScroll then ScrollAdd("proc", txt, size, DB.alpha, col, icon)
  else Spawn(auraAnchor, txt, size, DB.alpha, col, "verticalUp", icon, 1.5, 6) end
end
function NS.Sound(name)
  if name and name ~= "off" and PlaySound then pcall(PlaySound, name) end
end
-- which shield is probably hitting enemies for me (only needed for the chat-line fallback)
function NS.ShieldName()
  local _, cls = UnitClass("player")
  if cls == "SHAMAN" then return "Lightning Shield" elseif cls == "PALADIN" then return "Retribution Aura" end
  return "Thorns"
end

-- lines in the aura column (auras, gained health, mana); falls back to a floating number if scroll columns are off
function NS.NoteLine(txt, size, col, icon, alpha)
  if DB.personalScroll then ScrollAdd("note", txt, size, alpha or DB.alpha, col, icon)
  else Spawn(auraAnchor, txt, size, alpha or DB.alpha, col, "verticalUp", icon, 1.5, 6) end
end

------------------------------------------------------------
-- PROFILES + PRESETS
-- ROOT.profiles[name] = a full set of settings; ROOT.chars["Name-Realm"] = the profile that character uses.
-- Old (v2.x) flat settings are moved into the "Default" profile the first time v3 loads.
------------------------------------------------------------
function NS.InitProfiles()
  if not ROOT.profiles then
    local prof = {}
    for k,v in pairs(defaults) do
      if ROOT[k] ~= nil then prof[k] = ROOT[k]; ROOT[k] = nil end
    end
    if ROOT.areaX ~= nil then prof.areaX = ROOT.areaX; ROOT.areaX = nil end
    if ROOT.areaY ~= nil then prof.areaY = ROOT.areaY; ROOT.areaY = nil end
    if (ROOT.ver or 0) < 2 then prof.showHeals = true end
    ROOT.profiles = { Default = prof }
  end
  if not ROOT.profiles.Default then ROOT.profiles.Default = {} end
  if not ROOT.chars then ROOT.chars = {} end
  if not ROOT.icons then ROOT.icons = {} end
  if ROOT.minimapAngle == nil then ROOT.minimapAngle = 45 end
  ROOT.ver = 3
  NS.UseProfile("Default")            -- until the character is known (PLAYER_LOGIN)
  if NSCT_UpdateMinimapPos then NSCT_UpdateMinimapPos() end
end

function NS.UseProfile(name)
  local p = ROOT.profiles and ROOT.profiles[name]
  if not p then return false end
  for k,v in pairs(defaults) do if p[k] == nil then p[k] = Copy(v) end end
  DB = p
  NS.cur = name
  if NS.key and ROOT.chars then ROOT.chars[NS.key] = name end
  NS.ApplyPalette()
  PlaceAreas()
  if NS.RefreshUI then NS.RefreshUI() end
  return true
end

function NS.OnLogin()
  local realm = "?"
  if GetRealmName then realm = GetRealmName() or "?" end
  NS.key = tostring(UnitName("player")).."-"..realm
  local pick = ROOT.chars[NS.key]
  if not pick or not ROOT.profiles[pick] then pick = "Default" end
  NS.UseProfile(pick)
  NS.verAt = GetTime() + 8
  if not ROOT.welcomed then NS.welcomeAt = GetTime() + 6 end     -- first run: show the welcome window once
end

function NS.ProfileNames()
  local list = {}
  for n in pairs(ROOT.profiles or {}) do table.insert(list, n) end
  table.sort(list)
  return list
end
function NS.FindProfile(name)
  if not name or name == "" then return nil end
  local l = string.lower(name)
  for n in pairs(ROOT.profiles or {}) do if string.lower(n) == l then return n end end
  return nil
end

local PRESETS = {
  default = {},
  dps     = { showOverkill=true, fontSize=22, personal=false },
  tank    = { personal=true, showMisses=true, showAuras=true, inSize=24, fontSize=18 },
  healer  = { personal=true, showHeals=true, showAuras=true, showMana=true, noteSize=20, inSize=18, fontSize=16, showTags=false },
  minimal = { showOverkill=false, showAuras=false, showMana=false, showTags=false, showDots=false, personal=false,
              showMisses=false, fontSize=18, offTargetSize=13, mergeHits=true, maxNumbers=25 },
}
local PRESET_ORDER = { "default", "dps", "tank", "healer", "minimal" }
-- things a preset never touches: your colours, hidden spells, alert lists, column place, Blizzard text choice
local KEEP = { palette=true, hiddenSpells=true, cdWatch=true, procs=true, area=true, hideBlizzard=true, versionCheck=true, debug=true,
  styleHit=true, styleCrit=true, styleIn=true, styleNote=true, styleProc=true,
  alertHP=true, alertMana=true, lowHealthPct=true, lowManaPct=true, alertRepeat=true,
  soundHP=true, soundMana=true, soundProc=true }
function NS.ApplyPreset(name)
  local p = PRESETS[name]
  if not p then return false end
  for k,v in pairs(defaults) do if not KEEP[k] then DB[k] = Copy(v) end end
  for k,v in pairs(p) do DB[k] = v end
  if NS.RefreshUI then NS.RefreshUI() end
  return true
end

------------------------------------------------------------
-- DRAGGABLE COLUMNS (/nsct unlock): drag the two blue boxes, positions are saved in the profile
------------------------------------------------------------
local inMove, noteMove, procMove = nil, nil, nil
local function MakeHandle(label, kx, ky, isProc)
  local h = CreateFrame("Frame", nil, UIParent)
  h:SetWidth(170); h:SetHeight(34); h:SetFrameStrata("DIALOG")
  h:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", tile=true, tileSize=16, edgeSize=12, insets={left=3,right=3,top=3,bottom=3}})
  h:SetBackdropColor(0, 0.3, 0.6, 0.85)
  local fs = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("CENTER", h, "CENTER", 0, 0); fs:SetText(label)
  h:EnableMouse(true); h:SetMovable(true); h:RegisterForDrag("LeftButton")
  h:SetScript("OnDragStart", function() h:StartMoving() end)
  h:SetScript("OnDragStop", function()
    h:StopMovingOrSizing()
    local fx, fy = h:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if fx and ux and isProc then
      DB[kx] = math.floor(fx - ux + 0.5); DB[ky] = math.floor(fy - uy + 0.5)   -- the alert column has its own place
    elseif fx and ux then
      if DB.area ~= "custom" and NS.pos then      -- first drag: remember where both columns are, then move this one
        DB.inX, DB.inY, DB.noteX, DB.noteY = NS.pos[1], NS.pos[2], NS.pos[3], NS.pos[4]
      end
      DB[kx] = math.floor(fx - ux + 0.5); DB[ky] = math.floor(fy - uy + 0.5)
      DB.area = "custom"
    end
    PlaceAreas()
  end)
  h:Hide()
  return h
end
function NS.PlaceHandles(ix, iy, nx, ny, px, py)
  if inMove then inMove:ClearAllPoints(); inMove:SetPoint("CENTER", UIParent, "CENTER", ix, iy) end
  if noteMove then noteMove:ClearAllPoints(); noteMove:SetPoint("CENTER", UIParent, "CENTER", nx, ny) end
  if procMove then procMove:ClearAllPoints(); procMove:SetPoint("CENTER", UIParent, "CENTER", px or 0, py or 120) end
end
function NS.ResetPositions()
  DB.area = "left"
  DB.inX = nil; DB.inY = nil; DB.noteX = nil; DB.noteY = nil; DB.areaX = nil; DB.areaY = nil
  DB.procX = nil; DB.procY = nil
  PlaceAreas()
end
NS.unlocked = false
function NS.SetUnlocked(on)
  if not inMove then
    inMove = MakeHandle("Incoming damage  (drag me)", "inX", "inY")
    noteMove = MakeHandle("Auras / heals  (drag me)", "noteX", "noteY")
    procMove = MakeHandle("Procs / alerts  (drag me)", "procX", "procY", true)
  end
  NS.unlocked = on and true or false
  if NS.unlocked then
    PlaceAreas(); inMove:Show(); noteMove:Show(); procMove:Show()
    Msg("columns UNLOCKED - drag the three blue boxes, then /nsct lock (numbers start at the box)")
  else
    inMove:Hide(); noteMove:Hide(); procMove:Hide()
    Msg("columns locked")
  end
  if NS.RefreshUI then NS.RefreshUI() end
end

------------------------------------------------------------
-- COOLDOWN ALERTS (/nsct cd add <spell>) and VERSION CHECK
------------------------------------------------------------
local cdState, cdT = {}, 0
function NS.CheckCooldowns(now)
  if now - cdT < 0.5 then return end
  cdT = now
  if not (DB.cdWatch and GetSpellCooldown) then return end
  for l, disp in pairs(DB.cdWatch) do
    local idx = bookIdx[l]
    if idx then
      local ok, start, dur = pcall(GetSpellCooldown, idx, "spell")
      if ok and start then
        if start > 0 and dur and dur > 1.6 then
          cdState[l] = true                       -- on cooldown (the 1.5 s global cooldown does not count)
        elseif cdState[l] then
          cdState[l] = nil                        -- it was on cooldown and is ready again
          NS.ProcLine(disp.." READY", math.floor(DB.noteSize * (DB.procScale or 1.5)), COL.proc, LookupName(disp))
          NS.Sound(DB.soundProc)
        end
      end
    end
  end
end

local lastSend = 0
function NS.SendVersion()
  if not (SendAddonMessage and DB.versionCheck) then return end
  local now = GetTime()
  if now - lastSend < 30 then return end
  lastSend = now
  if GetNumRaidMembers and GetNumRaidMembers() > 0 then pcall(SendAddonMessage, "NSCTOCTO", VERSION, "RAID")
  elseif GetNumPartyMembers and GetNumPartyMembers() > 0 then pcall(SendAddonMessage, "NSCTOCTO", VERSION, "PARTY") end
  if IsInGuild and IsInGuild() then pcall(SendAddonMessage, "NSCTOCTO", VERSION, "GUILD") end
end
local verFrame = CreateFrame("Frame")
verFrame:RegisterEvent("CHAT_MSG_ADDON")
verFrame:RegisterEvent("PARTY_MEMBERS_CHANGED")
verFrame:RegisterEvent("RAID_ROSTER_UPDATE")
verFrame:SetScript("OnEvent", Safe("version check", function()
  if event == "CHAT_MSG_ADDON" then
    if arg1 == "NSCTOCTO" and arg2 then
      local v, mine = tonumber(arg2), tonumber(VERSION)
      if v and mine and v > mine and DB.versionCheck and ROOT.warned ~= arg2 then
        ROOT.warned = arg2; ROOT.newest = arg2
        Msg("a newer version ("..arg2..") is out - you have "..VERSION..". Check the GitHub page.")
      end
    end
  else
    NS.verAt = GetTime() + 4
  end
end))

-- LOW HEALTH / LOW MANA: one warning when you drop under the limit, repeated while you are still low and fighting
local lowHP, lowMP, hpWarnT, mpWarnT, lowT = false, false, 0, 0, 0
function NS.CheckLow(now)
  if now - lowT < 0.25 then return end
  lowT = now
  if now - enterTime < 8 then return end
  if UnitIsDeadOrGhost("player") then lowHP = false; lowMP = false; return end
  local combat = UnitAffectingCombat("player")
  local size = math.floor(DB.noteSize * (DB.procScale or 1.5))
  local rep = DB.alertRepeat or 10
  local hmax = UnitHealthMax("player")
  if DB.alertHP and hmax and hmax > 0 then
    local pct = UnitHealth("player") / hmax * 100
    local lim = DB.lowHealthPct or 35
    if pct <= lim then
      if (not lowHP) or (combat and now - hpWarnT >= rep) then
        lowHP = true; hpWarnT = now
        NS.ProcLine("LOW HEALTH "..math.floor(pct).."%", size, COL.lowhp)
        NS.Sound(DB.soundHP)
      end
    elseif pct > lim + 5 then lowHP = false end
  end
  if DB.alertMana and UnitPowerType and UnitPowerType("player") == 0 then
    local mmax = UnitManaMax("player")
    if mmax and mmax > 0 then
      local pct = UnitMana("player") / mmax * 100
      local lim = DB.lowManaPct or 20
      if pct <= lim then
        if (not lowMP) or (combat and now - mpWarnT >= rep) then
          lowMP = true; mpWarnT = now
          NS.ProcLine("LOW MANA "..math.floor(pct).."%", size, COL.mana)
          NS.Sound(DB.soundMana)
        end
      elseif pct > lim + 5 then lowMP = false end
    end
  end
end
function NS.TestAlerts()
  local size = math.floor(DB.noteSize * (DB.procScale or 1.5))
  NS.ProcLine("LOW HEALTH 30%", size, COL.lowhp); NS.Sound(DB.soundHP)
  NS.ProcLine("LOW MANA 18%", size, COL.mana); NS.Sound(DB.soundMana)
  NS.ProcLine("! Clearcasting !", size, COL.proc); NS.Sound(DB.soundProc)
end

function NS.tick(now)
  NS.FlushMerges(now)
  NS.CheckCooldowns(now)
  NS.CheckLow(now)
  if NS.verAt and now >= NS.verAt then NS.verAt = nil; NS.SendVersion() end
  if NS.welcomeAt and now >= NS.welcomeAt then NS.welcomeAt = nil; ROOT.welcomed = true; NS.OpenWelcome(true) end
end

------------------------------------------------------------
-- SETTINGS WINDOW (/nsct config): three tabs - Sizes, Show, More
------------------------------------------------------------
local setWin = nil
local setReg = { sliders={}, checks={}, cycles={}, refreshing=false }
local BACKDROP = {bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", tile=true, tileSize=16, edgeSize=16, insets={left=4,right=4,top=4,bottom=4}}

local function Mod(a, b) return a - math.floor(a/b) * b end
local function NewSlider(page, idx, key, label, lo, hi, step, y0)
  local nm = "NSCTSlider_"..key
  local sl = CreateFrame("Slider", nm, page, "OptionsSliderTemplate")
  sl:SetWidth(250); sl:SetHeight(16)
  sl:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -(y0 or 34) - (idx-1)*46)
  sl:SetMinMaxValues(lo, hi); sl:SetValueStep(step)
  local txt = getglobal(nm.."Text")
  getglobal(nm.."Low"):SetText(tostring(lo)); getglobal(nm.."High"):SetText(tostring(hi))
  sl:SetScript("OnValueChanged", function()
    local v = arg1
    if not v then return end
    v = math.floor(v/step + 0.5) * step
    v = tonumber(string.format("%.2f", v))
    if step >= 1 then v = math.floor(v + 0.5) end
    txt:SetText(label..": "..v)
    if setReg.refreshing then return end
    DB[key] = v
  end)
  table.insert(setReg.sliders, { s=sl, txt=txt, key=key, label=label, lo=lo })
end

local function NewCheck(page, idx, key, label, hook)
  local col = Mod(idx-1, 2)
  local row = math.floor((idx-1)/2)
  local nm = "NSCTCheck_"..key
  local cb = CreateFrame("CheckButton", nm, page, "OptionsCheckButtonTemplate")
  cb:SetPoint("TOPLEFT", page, "TOPLEFT", 8 + col*148, -10 - row*28)
  getglobal(nm.."Text"):SetText(label)
  cb:SetScript("OnClick", function()
    DB[key] = (cb:GetChecked() and true or false)
    if hook then hook() end
    if NS.RefreshMenu then NS.RefreshMenu() end
  end)
  table.insert(setReg.checks, { cb=cb, key=key })
end

local function NewBtn(parent, text, w, x, y, func)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetWidth(w); b:SetHeight(22); b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  b:SetText(text)
  b:SetScript("OnClick", function() func(); NS.RefreshUI() end)
  return b
end

local SOUND_LIST = { "off", "RaidWarning", "TellMessage", "igQuestFailed", "MapPing", "LEVELUP", "AuctionWindowOpen" }
-- a button that steps through a list of values for one setting
local function NewCycle(page, y, key, label, list, after)
  local b = NewBtn(page, label, 280, 10, y, function()
    local cur = 1
    for i=1, table.getn(list) do if list[i] == DB[key] then cur = i end end
    DB[key] = list[Mod(cur, table.getn(list)) + 1]
    if after then after(DB[key]) end
  end)
  table.insert(setReg.cycles, { b=b, key=key, label=label })
end

function NS.BuildSettings()
  local w = CreateFrame("Frame", "NSCTSettings", UIParent)
  setWin = w
  w:SetWidth(320); w:SetHeight(440); w:SetFrameStrata("DIALOG")
  w:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
  w:SetBackdrop(BACKDROP); w:SetBackdropColor(0, 0, 0, 0.92)
  w:SetMovable(true); w:EnableMouse(true); w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", function() w:StartMoving() end)
  w:SetScript("OnDragStop", function() w:StopMovingOrSizing() end)
  w:Hide()
  local t = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  t:SetPoint("TOP", w, "TOP", 0, -12); t:SetText(TITLE.." "..VERSION)
  local x = CreateFrame("Button", nil, w, "UIPanelCloseButton")
  x:SetPoint("TOPRIGHT", w, "TOPRIGHT", -2, -2)
  if UISpecialWindows then table.insert(UISpecialWindows, "NSCTSettings") end   -- Esc closes it

  local tabNames = { "Sizes", "Show", "Styles", "Alerts", "More" }
  local pages = {}
  for i=1, 5 do
    local pg = CreateFrame("Frame", nil, w)
    pg:SetWidth(300); pg:SetHeight(370); pg:SetPoint("TOPLEFT", w, "TOPLEFT", 10, -62)
    pages[i] = pg
    local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    b:SetWidth(57); b:SetHeight(22); b:SetPoint("TOPLEFT", w, "TOPLEFT", 14 + (i-1)*60, -36)
    b:SetText(tabNames[i])
    b:SetScript("OnClick", function()
      for j=1, 5 do if j == i then pages[j]:Show() else pages[j]:Hide() end end
    end)
  end
  for j=2, 5 do pages[j]:Hide() end

  -- tab 1: sizes
  NewSlider(pages[1], 1, "fontSize", "Damage size", 8, 60, 1)
  NewSlider(pages[1], 2, "offTargetSize", "Off-target size", 8, 40, 1)
  NewSlider(pages[1], 3, "inSize", "Incoming damage size", 8, 60, 1)
  NewSlider(pages[1], 4, "noteSize", "Aura / heal size", 8, 60, 1)
  NewSlider(pages[1], 5, "critScale", "Crit scale", 1, 2.5, 0.1)
  NewSlider(pages[1], 6, "procScale", "Alert / proc scale", 1, 2.5, 0.1)
  NewSlider(pages[1], 7, "animSpeed", "Animation time (1 = normal)", 0.5, 2, 0.1)

  -- tab 2: what to show
  NewCheck(pages[2], 1, "showHeals", "Heals")
  NewCheck(pages[2], 2, "personal", "Personal (damage taken)")
  NewCheck(pages[2], 3, "showOverkill", "Overkill")
  NewCheck(pages[2], 4, "showIcon", "Icons")
  NewCheck(pages[2], 5, "showAuras", "Auras")
  NewCheck(pages[2], 6, "showMana", "Mana gains")
  NewCheck(pages[2], 7, "showMisses", "Misses / parry / dodge")
  NewCheck(pages[2], 8, "showDots", "DoTs")
  NewCheck(pages[2], 9, "showPet", "Pet damage")
  NewCheck(pages[2], 10, "showTotem", "Totem damage")
  NewCheck(pages[2], 11, "personalScroll", "Scroll columns")
  NewCheck(pages[2], 12, "showTags", "Tags (!, absorbed)")
  NewCheck(pages[2], 13, "mergeHits", "Merge rapid ticks")
  NewCheck(pages[2], 14, "smallHits", "Shrink small hits")
  NewCheck(pages[2], 15, "hideBlizzard", "Hide Blizzard text", function()
    if DB.hideBlizzard then TurnOffBlizzard() else RestoreBlizzard() end
  end)

  -- tab 3: motion style of every column + moving them
  NewCycle(pages[3], -12,  "styleHit",  "Damage numbers", STYLE_LIST)
  NewCycle(pages[3], -42,  "styleCrit", "Crit numbers", STYLE_LIST)
  NewCycle(pages[3], -72,  "styleIn",   "Incoming column", STYLE_LIST)
  NewCycle(pages[3], -102, "styleNote", "Aura / heal column", STYLE_LIST)
  NewCycle(pages[3], -132, "styleProc", "Alert / proc column", STYLE_LIST)
  setReg.moveBtn = NewBtn(pages[3], "Move columns", 280, 10, -172, function() NS.SetUnlocked(not NS.unlocked) end)
  NewBtn(pages[3], "Put columns back in the default place", 280, 10, -202, function() NS.ResetPositions() end)
  NewBtn(pages[3], "Test numbers", 280, 10, -232, function() NS.DoTest() end)
  local sh = pages[3]:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  sh:SetPoint("TOPLEFT", pages[3], "TOPLEFT", 12, -266)
  sh:SetWidth(276); sh:SetJustifyH("LEFT")
  sh:SetText("up / down = straight, fountain = sideways arc, arc = rainbow, static = stays then fades. Unlock, then drag the three blue boxes.")

  -- tab 4: alerts (low health, low mana) and their sounds
  NewCheck(pages[4], 1, "alertHP", "Low health alert")
  NewCheck(pages[4], 2, "alertMana", "Low mana alert")
  NewSlider(pages[4], 1, "lowHealthPct", "Warn under this health %", 5, 90, 5, 64)
  NewSlider(pages[4], 2, "lowManaPct", "Warn under this mana %", 5, 90, 5, 64)
  NewSlider(pages[4], 3, "alertRepeat", "Repeat every (seconds, in combat)", 3, 30, 1, 64)
  NewCycle(pages[4], -214, "soundHP",   "Low health sound", SOUND_LIST, function(v) NS.Sound(v) end)
  NewCycle(pages[4], -244, "soundMana", "Low mana sound", SOUND_LIST, function(v) NS.Sound(v) end)
  NewCycle(pages[4], -274, "soundProc", "Proc / cooldown sound", SOUND_LIST, function(v) NS.Sound(v) end)
  NewBtn(pages[4], "Test the alerts", 280, 10, -306, function() NS.TestAlerts() end)

  -- tab 5: performance, colours, presets, profiles
  NewSlider(pages[5], 1, "maxNumbers", "Max numbers on screen", 10, 100, 5)
  NewSlider(pages[5], 2, "mergeWindow", "Merge window (seconds)", 0.1, 0.6, 0.05)
  NewSlider(pages[5], 3, "minDamage", "Hide hits below", 0, 1000, 10)
  setReg.palBtn = NewBtn(pages[5], "Colors", 280, 10, -152, function()
    local cur = 1
    for i=1, table.getn(PAL_ORDER) do if PAL_ORDER[i] == DB.palette then cur = i end end
    DB.palette = PAL_ORDER[Mod(cur, table.getn(PAL_ORDER)) + 1]
    NS.ApplyPalette()
  end)
  local pl = pages[5]:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  pl:SetPoint("TOPLEFT", pages[5], "TOPLEFT", 12, -182); pl:SetText("Presets (reset sizes and switches):")
  for i=1, table.getn(PRESET_ORDER) do
    local pn = PRESET_ORDER[i]
    NewBtn(pages[5], pn, 54, 10 + (i-1)*57, -198, function() NS.ApplyPreset(pn); Msg("preset: "..pn) end)
  end
  setReg.profBtn = NewBtn(pages[5], "Profile", 280, 10, -232, function()
    local list = NS.ProfileNames()
    local cur = 1
    for i=1, table.getn(list) do if list[i] == NS.cur then cur = i end end
    NS.UseProfile(list[Mod(cur, table.getn(list)) + 1])
  end)
  local hint = pages[5]:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hint:SetPoint("TOPLEFT", pages[5], "TOPLEFT", 12, -266)
  hint:SetWidth(276); hint:SetJustifyH("LEFT")
  hint:SetText("New profile for this character: /nsct profile save Name. More commands: /nsct")
end

function NS.RefreshSettings()
  if not setWin then return end
  setReg.refreshing = true
  for i=1, table.getn(setReg.sliders) do
    local r = setReg.sliders[i]
    local v = DB[r.key]
    if v == nil then v = r.lo end
    r.s:SetValue(v)
    r.txt:SetText(r.label..": "..v)
  end
  for i=1, table.getn(setReg.checks) do
    local r = setReg.checks[i]
    r.cb:SetChecked(DB[r.key] and 1 or nil)
  end
  for i=1, table.getn(setReg.cycles) do
    local r = setReg.cycles[i]
    r.b:SetText(r.label..": "..tostring(DB[r.key]))
  end
  setReg.refreshing = false
  setReg.palBtn:SetText("Colors: "..tostring(DB.palette).."  (click to change)")
  setReg.profBtn:SetText("Profile: "..tostring(NS.cur).."  (click to switch)")
  setReg.moveBtn:SetText(NS.unlocked and "Move columns: UNLOCKED (click to lock)" or "Move columns: locked (click to unlock)")
end
function NS.OpenSettings()
  if not setWin then NS.BuildSettings() end
  if setWin:IsShown() then setWin:Hide()
  else NS.RefreshUI(); setWin:Show() end
end
function NS.RefreshUI()
  if NS.RefreshMenu then NS.RefreshMenu() end
  NS.RefreshSettings()
  if NS.RefreshWelcome then NS.RefreshWelcome() end
end

------------------------------------------------------------
-- MINIMAP BUTTON + MENU (all menu buttons are created ONCE; refresh only changes their text)
------------------------------------------------------------
local mmBtn = CreateFrame("Button", "NSCTMinimapButton", Minimap)
mmBtn:SetWidth(32); mmBtn:SetHeight(32); mmBtn:SetFrameStrata("MEDIUM")
local mmTex = mmBtn:CreateTexture(nil, "BACKGROUND")
mmTex:SetTexture("Interface\\Icons\\Ability_Warrior_Cleave")
mmTex:SetTexCoord(0.062,0.938,0.062,0.938)
mmTex:SetPoint("CENTER", mmBtn, "CENTER", 0, 0); mmTex:SetWidth(20); mmTex:SetHeight(20)
local mmBorder = mmBtn:CreateTexture(nil, "OVERLAY")
mmBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
mmBorder:SetWidth(54); mmBorder:SetHeight(54); mmBorder:SetPoint("TOPLEFT", mmBtn, "TOPLEFT", 0, 0)

function NSCT_UpdateMinimapPos()
  local ang = math.rad(ROOT.minimapAngle or 45)
  mmBtn:ClearAllPoints()
  mmBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(ang)*80, math.sin(ang)*80)
end
NSCT_UpdateMinimapPos()

mmBtn:RegisterForDrag("LeftButton")
mmBtn:SetScript("OnDragStart", function() mmBtn.dragging = true end)
mmBtn:SetScript("OnDragStop", function() mmBtn.dragging = false end)
mmBtn:SetScript("OnUpdate", function()
  if mmBtn.dragging then
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local sc = Minimap:GetEffectiveScale()
    cx = cx/sc; cy = cy/sc
    ROOT.minimapAngle = math.deg(math.atan2(cy-my, cx-mx))
    NSCT_UpdateMinimapPos()
  end
end)

local ddFrame = CreateFrame("Frame", "NSCTDropdown", UIParent)
ddFrame:SetWidth(240); ddFrame:SetHeight(250); ddFrame:SetFrameStrata("DIALOG")
ddFrame:SetBackdrop({bgFile="Interface\\Tooltips\\UI-Tooltip-Background", edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", tile=true, tileSize=16, edgeSize=16, insets={left=4,right=4,top=4,bottom=4}})
ddFrame:SetBackdropColor(0,0,0,0.9)
ddFrame:Hide()
local ddTitle = ddFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
ddTitle:SetPoint("TOP", ddFrame, "TOP", 0, -10); ddTitle:SetText(TITLE)

local ddButtons = {}
local function OnOff(v) if v then return "ON" else return "OFF" end end
local function UpdateDD()
  ddButtons.move:SetText("Move columns: "..(NS.unlocked and "UNLOCKED" or "locked"))
  ddButtons.heals:SetText("Heals: "..OnOff(DB.showHeals))
  ddButtons.personal:SetText("Personal: "..OnOff(DB.personal))
  ddButtons.blizz:SetText("Blizzard text: "..(DB.hideBlizzard and "HIDDEN" or "SHOWN"))
end
NS.RefreshMenu = UpdateDD
local ddIndex = 0
local function AddDD(key, text, func, closeAfter)
  ddIndex = ddIndex + 1
  local b = CreateFrame("Button", nil, ddFrame, "UIPanelButtonTemplate")
  b:SetWidth(200); b:SetHeight(22)
  b:SetPoint("TOP", ddFrame, "TOP", 0, -35 - (ddIndex-1)*26)
  b:SetText(text)
  b:SetScript("OnClick", function()
    func()
    NS.RefreshUI()
    if closeAfter then ddFrame:Hide() end
  end)
  ddButtons[key] = b
end

local function DoTest()
  ScanPlates()
  local tgt = UnitName("target")
  local plate, isSelf = nil, false
  if tgt and byName[tgt] then
    for i=1, table.getn(byName[tgt]) do if byName[tgt][i]:GetAlpha() > 0.995 then plate = byName[tgt][i] end end
    if not plate then plate = byName[tgt][1] end
  end
  if not plate then plate = selfAnchor; isSelf = true; Msg("No target nameplate found - showing test over your character.") end
  local nm = tgt or UnitName("player")
  ShowRec(plate, { name=nm, self=isSelf, amt=1234, crit=true, kind="hit", spell="Attack", overkill=150 })
  ShowRec(plate, { name=nm, self=isSelf, amt=567, crit=false, kind="totem", spell="Searing Totem", srcName="Searing Totem" })
  ShowRec(plate, { name=nm, self=isSelf, amt=300, crit=false, kind="dot", spell="Flame Shock" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=450, crit=false, kind="heal", spell="Healing Wave" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=88, crit=false, kind="taken", spell="Attack" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=212, crit=true, kind="taken", spell="Fireball" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=150, crit=false, kind="taken", spell="Frostbolt" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=95, crit=false, kind="taken", spell="Arcane Missiles" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=66, crit=false, kind="heal", spell="First Aid" })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=140, kind="taken", spell="Attack", absorb=40, glance=true })
  ShowRec(selfAnchor, { name=UnitName("player"), self=true, amt=120, kind="taken", spell="Falling" })
  ShowRec(plate, { name=nm, self=isSelf, amt=18, kind="reflect", spell="Thorns" })
  NS.ProcLine("! Clearcasting !", math.floor(DB.noteSize * (DB.procScale or 1.5)), COL.proc, LookupName("Arcane Missiles"))
  NS.ProcLine("Earth Shock READY", math.floor(DB.noteSize * (DB.procScale or 1.5)), COL.proc, LookupName("Earth Shock"))
end

AddDD("test", "Test Numbers", DoTest, true)
NS.DoTest = DoTest
AddDD("settings", "Settings window...", function() NS.OpenSettings() end, true)
AddDD("move", "Move columns", function() NS.SetUnlocked(not NS.unlocked) end)
AddDD("heals", "Heals", function() DB.showHeals = not DB.showHeals end)
AddDD("personal", "Personal", function() DB.personal = not DB.personal end)
AddDD("blizz", "Blizzard text", function()
  if DB.hideBlizzard then DB.hideBlizzard = false; RestoreBlizzard()
  else DB.hideBlizzard = true; TurnOffBlizzard() end
end)
AddDD("close", "Close", function() end, true)

mmBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
mmBtn:SetScript("OnClick", function()
  if arg1 == "RightButton" then
    DB.personal = not DB.personal
    Msg("Personal "..OnOff(DB.personal))
    NS.RefreshUI()
  else
    if ddFrame:IsShown() then ddFrame:Hide()
    else
      NS.RefreshUI()
      ddFrame:ClearAllPoints()
      ddFrame:SetPoint("TOPRIGHT", Minimap, "BOTTOMRIGHT", 0, -10)
      ddFrame:Show()
    end
  end
end)
mmBtn:SetScript("OnEnter", function()
  GameTooltip:SetOwner(mmBtn, "ANCHOR_LEFT")
  GameTooltip:AddLine(TITLE, 1, 1, 0)
  GameTooltip:AddLine("Left-click: menu", 1, 1, 1)
  GameTooltip:AddLine("Right-click: toggle Personal", 1, 1, 1)
  GameTooltip:AddLine("Drag: move around minimap", 0.8, 0.8, 0.8)
  GameTooltip:Show()
end)
mmBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

------------------------------------------------------------
-- SLASH COMMANDS
------------------------------------------------------------
local function Flag(cur, val)
  if val == "on" then return true elseif val == "off" then return false end
  return not cur
end


-- v3.0 commands live in their own table (keeps the main command handler small)
local CHANGELOG = {
  "3.2 - Vanilla name, first-run welcome window (/nsct welcome) with mod check, overkill now crit-sized, works with this client's combat-log field order (overkill + exact targets)",
  "3.1 - fall damage, Thorns / damage shields, separate alert column (procs, cooldowns, low health / mana) with sounds, motion style for every column",
  "3.0 - draggable columns, settings window, profiles + presets, colour sets, hit merging, tags (crit/absorb/resist), proc + cooldown alerts, hide-spell filter, performance cap, /nsct report, remembered icons, version check",
  "2.7 - heals from any source via health bar (bandages), grouped size buttons, credits",
  "2.6 - heals / potions / bandages in the aura column, incoming + aura sizes, caster icons",
  "2.0 - self-heals, overkill from the log, menu built once, damage on the right plate (twins, totems)",
}
local CMD = {}
local function Names(t)
  local list = {}
  for k in pairs(t or {}) do table.insert(list, k) end
  table.sort(list)
  return list
end
local function Join(list)
  local out = ""
  for i=1, table.getn(list) do
    if i > 1 then out = out..", " end
    out = out..list[i]
  end
  if out == "" then out = "(none)" end
  return out
end
-- sound names are case sensitive: map what was typed onto the known name
local function SoundName(typed)
  if not typed or typed == "" then return "off" end
  local l = string.lower(typed)
  for i=1, table.getn(SOUND_LIST) do if string.lower(SOUND_LIST[i]) == l then return SOUND_LIST[i] end end
  return typed
end
local function SubCmd(val)
  local _, _, sub, rest = string.find(val or "", "^(%S+)%s*(.*)$")
  return sub, rest
end
CMD.unlock = function() NS.SetUnlocked(true) end
CMD.lock = function() NS.SetUnlocked(false) end
CMD.move = function() NS.SetUnlocked(not NS.unlocked) end
CMD.config = function() NS.OpenSettings() end
CMD.settings = CMD.config
CMD.options = CMD.config
CMD.palette = function(val)
  if PALETTES[val] then DB.palette = val
  else
    local cur = 1
    for i=1, table.getn(PAL_ORDER) do if PAL_ORDER[i] == DB.palette then cur = i end end
    DB.palette = PAL_ORDER[Mod(cur, table.getn(PAL_ORDER)) + 1]
  end
  NS.ApplyPalette()
  Msg("colors: "..DB.palette.."   (choose with /nsct palette "..Join(PAL_ORDER)..")")
end
CMD.preset = function(val)
  if NS.ApplyPreset(val) then Msg("preset applied: "..val.."  (your colors, hidden spells and alert lists were kept)")
  else Msg("presets: "..Join(PRESET_ORDER).."   example: /nsct preset healer") end
end
CMD.profile = function(val, raw)
  local sub, rest = SubCmd(raw)
  sub = string.lower(sub or "")
  if sub == "save" and rest ~= "" then
    ROOT.profiles[rest] = Copy(DB)
    NS.UseProfile(rest); Msg("profile saved and in use for this character: "..rest)
  elseif sub == "load" or sub == "use" then
    local n = NS.FindProfile(rest)
    if n then NS.UseProfile(n); Msg("profile in use: "..n) else Msg("no such profile. Profiles: "..Join(NS.ProfileNames())) end
  elseif sub == "delete" then
    local n = NS.FindProfile(rest)
    if not n then Msg("no such profile")
    elseif n == "Default" then Msg("the Default profile cannot be deleted")
    else
      ROOT.profiles[n] = nil
      for k, v in pairs(ROOT.chars) do if v == n then ROOT.chars[k] = "Default" end end
      if NS.cur == n then NS.UseProfile("Default") end
      Msg("profile deleted: "..n)
    end
  else
    Msg("profile in use: "..tostring(NS.cur).."   all profiles: "..Join(NS.ProfileNames()))
    Msg("/nsct profile save Name | load Name | delete Name   (each character remembers its own profile)")
  end
end
CMD.hide = function(val)
  if val == "" then Msg("/nsct hide <spell name>   hides that spell's numbers (example: /nsct hide attack)") return end
  DB.hiddenSpells[val] = true; Msg("hidden: "..val.."   (/nsct unhide "..val.." to bring it back)")
end
CMD.unhide = function(val)
  if val == "all" then DB.hiddenSpells = {}; Msg("no spells hidden"); return end
  DB.hiddenSpells[val] = nil; Msg("unhidden: "..val)
end
CMD.hidden = function() Msg("hidden spells: "..Join(Names(DB.hiddenSpells))) end
CMD.minhit = function(val)
  local n = tonumber(val)
  if not n then Msg("/nsct minhit 50   (hide your hits smaller than 50, crits always show; 0 = off)"); return end
  DB.minDamage = math.max(0, n); Msg("hits below "..DB.minDamage.." are hidden")
end
CMD.totems = function(val) DB.showTotem = Flag(DB.showTotem, val); Msg("Totem damage "..OnOff(DB.showTotem)) end
CMD.tags = function(val) DB.showTags = Flag(DB.showTags, val); Msg("Tags (crit !, absorbed ...) "..OnOff(DB.showTags)) end
CMD.merge = function(val) DB.mergeHits = Flag(DB.mergeHits, val); Msg("Merge rapid ticks "..OnOff(DB.mergeHits)) end
CMD.maxnumbers = function(val)
  local n = tonumber(val)
  if not n then Msg("/nsct maxnumbers 40   (most numbers on screen at once)"); return end
  DB.maxNumbers = math.max(10, math.min(100, n)); Msg("max numbers on screen = "..DB.maxNumbers)
end
CMD.proc = function(val, raw)
  local sub, rest = SubCmd(val)
  local _, rawrest = SubCmd(raw or "")
  if sub == "add" and rest ~= "" then DB.procs[rest] = true; Msg("proc alert added: "..rest)
  elseif sub == "remove" and rest ~= "" then DB.procs[rest] = nil; Msg("proc alert removed: "..rest)
  elseif sub == "sound" then
    if rest == "on" or rest == "" then DB.soundProc = "MapPing" else DB.soundProc = SoundName(rawrest) end
    NS.Sound(DB.soundProc); Msg("Proc / cooldown sound: "..tostring(DB.soundProc))
  elseif sub == "scale" and tonumber(rest) then DB.procScale = math.max(1, math.min(3, tonumber(rest))); Msg("proc alert scale = "..DB.procScale)
  elseif sub == "default" then DB.procs = Copy(defaults.procs); Msg("proc list reset")
  else
    Msg("proc alerts (big text when you gain these): "..Join(Names(DB.procs)))
    Msg("/nsct proc add Name | remove Name | sound on/off | scale 1.5 | default")
  end
end
CMD.alert = function(val, raw)
  local sub, rest = SubCmd(val)
  local _, rawrest = SubCmd(raw or "")
  local n = tonumber(rest)
  if sub == "hp" or sub == "health" then
    if rest == "off" then DB.alertHP = false; Msg("low health alert OFF")
    elseif n then DB.alertHP = true; DB.lowHealthPct = math.max(5, math.min(90, n)); Msg("low health alert under "..DB.lowHealthPct.."%") end
  elseif sub == "mana" then
    if rest == "off" then DB.alertMana = false; Msg("low mana alert OFF")
    elseif n then DB.alertMana = true; DB.lowManaPct = math.max(5, math.min(90, n)); Msg("low mana alert under "..DB.lowManaPct.."%") end
  elseif sub == "sound" then
    local which, snd = SubCmd(rawrest)
    which = string.lower(which or "")
    snd = SoundName(snd)
    if which == "hp" then DB.soundHP = snd; NS.Sound(snd); Msg("low health sound: "..snd)
    elseif which == "mana" then DB.soundMana = snd; NS.Sound(snd); Msg("low mana sound: "..snd)
    elseif which == "proc" then DB.soundProc = snd; NS.Sound(snd); Msg("proc sound: "..snd)
    else Msg("/nsct alert sound hp|mana|proc <name or off>   names: "..Join(SOUND_LIST)) end
  elseif sub == "test" then NS.TestAlerts()
  else
    Msg("low health: "..(DB.alertHP and (DB.lowHealthPct.."%") or "off").."  low mana: "..(DB.alertMana and (DB.lowManaPct.."%") or "off").."  sounds: "..tostring(DB.soundHP).." / "..tostring(DB.soundMana).." / "..tostring(DB.soundProc))
    Msg("/nsct alert hp 35 | hp off | mana 20 | mana off | sound hp RaidWarning | test")
  end
end
CMD.style = function(val)
  local KEYS = { damage="styleHit", crit="styleCrit", ["in"]="styleIn", incoming="styleIn", aura="styleNote", note="styleNote", proc="styleProc", alert="styleProc" }
  local which, st = SubCmd(val)
  local ok = false
  for i=1, table.getn(STYLE_LIST) do if STYLE_LIST[i] == st then ok = true end end
  if which and KEYS[which] and ok then DB[KEYS[which]] = st; Msg(which.." style: "..st)
  else Msg("/nsct style damage|crit|in|aura|proc "..Join(STYLE_LIST)) end
end
CMD.resetpos = function() NS.ResetPositions(); Msg("columns are back in the default place") end
CMD.cd = function(val)
  local sub, rest = SubCmd(val)
  if sub == "add" and rest ~= "" then
    ScanSpellbook()
    if bookIdx[rest] then
      local nm = GetSpellName(bookIdx[rest], "spell")
      DB.cdWatch[rest] = nm; Msg("cooldown alert added: "..tostring(nm))
    else Msg("'"..rest.."' is not in your spellbook (type the spell name)") end
  elseif sub == "remove" and rest ~= "" then DB.cdWatch[rest] = nil; Msg("cooldown alert removed: "..rest)
  else
    local list = {}
    for k, v in pairs(DB.cdWatch) do table.insert(list, v) end
    table.sort(list)
    Msg("cooldown alerts (shows 'NAME READY' when the cooldown ends): "..Join(list))
    Msg("/nsct cd add Earth Shock | remove Earth Shock")
  end
end
CMD.lines = function()
  local n = table.getn(lineLog)
  if n == 0 then Msg("no heal / bandage chat lines seen yet. Use a bandage, then type /nsct lines"); return end
  Msg("last chat lines about heals (paste these if a heal does not show):")
  for i=1, n do DEFAULT_CHAT_FRAME:AddMessage("  ["..tostring(lineLog[i].ev).."] "..lineLog[i].msg) end
end
CMD.changelog = function()
  for i=1, table.getn(CHANGELOG) do DEFAULT_CHAT_FRAME:AddMessage("  "..CHANGELOG[i]) end
end
CMD.about = function()
  Msg(TITLE.." "..VERSION)
  DEFAULT_CHAT_FRAME:AddMessage("  Original addon: Nameplate Scrolling Combat Text by mpstark and Justwait")
  DEFAULT_CHAT_FRAME:AddMessage("  WotLK 3.3.5a port: bkader (MIT). First 1.12 code: Meta AI. Rewritten and extended with Claude.")
  if ROOT.newest then DEFAULT_CHAT_FRAME:AddMessage("  newest version seen from other players: "..ROOT.newest) end
  NS.OpenWelcome(true)
end
CMD.credits = CMD.about
CMD.report = function()
  local function yes(f) if type(f) == "function" then return "yes" end return "no" end
  local ours, others = 0, 0
  for i=1, table.getn(errKeys) do
    if errs[errKeys[i]].addon == ADDON then ours = ours + 1 else others = others + 1 end
  end
  local gv, gb = nil, nil
  if GetBuildInfo then gv, gb = GetBuildInfo() end
  Msg("--- report (copy these lines into a bug report) ---")
  DEFAULT_CHAT_FRAME:AddMessage(TITLE.." "..VERSION.." | "..tostring(UnitName("player")).." | client "..tostring(gv).." build "..tostring(gb))
  DEFAULT_CHAT_FRAME:AddMessage("profile "..tostring(NS.cur).." | colors "..tostring(DB.palette).." | merge "..OnOff(DB.mergeHits).." | tags "..OnOff(DB.showTags).." | scroll "..OnOff(DB.personalScroll).." | area "..tostring(DB.area))
  DEFAULT_CHAT_FRAME:AddMessage("SuperWoW SpellInfo: "..yes(SpellInfo).." | Nampower: "..yes(GetNampowerVersion).." | UnitXP: "..yes(UnitXP))
  DEFAULT_CHAT_FRAME:AddMessage("combat log events seen: "..STAT.cl.." | chat lines seen: "..STAT.chat.." | plates "..plateCount.." (with GUID "..plateGuidCount..") | GUID mismatch: "..tostring(guidMismatch))
  DEFAULT_CHAT_FRAME:AddMessage("errors: "..ours.." from this addon, "..others.." from others | numbers on screen: "..table.getn(active))
  if STAT.cl == 0 then DEFAULT_CHAT_FRAME:AddMessage("!! no combat log events seen: ClassicAPI may be missing, damage will rely on chat lines") end
end

------------------------------------------------------------
-- WELCOME WINDOW: opens once on the first run, then with /nsct welcome or /nsct about
------------------------------------------------------------
local welWin = nil
local welReg = { status = {}, preset = nil }
local MOD_ROWS = {
  { "SuperWoW",   "puts every number on the right mob" },
  { "ClassicAPI", "combat log: overkill, exact hits" },
  { "Nampower",   "not used by this addon (just listed)" },
  { "UnitXP",     "not used by this addon (just listed)" },
}
local function ModFound(name)
  if name == "SuperWoW" then return type(SUPERWOW_VERSION) == "string" or type(SpellInfo) == "function" end
  if name == "Nampower" then return type(GetNampowerVersion) == "function" end
  if name == "UnitXP" then return type(UnitXP) == "function" end
  if name == "ClassicAPI" then
    if STAT.cl > 0 then return true end                  -- the combat log already reached us
    if GetNumAddOns and GetAddOnInfo then
      for i = 1, GetNumAddOns() do
        local n, _, _, en = GetAddOnInfo(i)
        if n and en and string.find(n, "ClassicAPI", 1, true) then return true end
      end
    end
  end
  return false
end
local function WFS(parent, font, x, y, w, text, r, g, b)
  local fs = parent:CreateFontString(nil, "OVERLAY", font)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if w then fs:SetWidth(w) end
  fs:SetJustifyH("LEFT")
  if r then fs:SetTextColor(r, g, b) end
  fs:SetText(text)
  return fs
end

function NS.BuildWelcome()
  local w = CreateFrame("Frame", "NSCTWelcome", UIParent)
  welWin = w
  w:SetWidth(400); w:SetHeight(560); w:SetFrameStrata("DIALOG")
  w:SetPoint("CENTER", UIParent, "CENTER", 0, 10)
  w:SetBackdrop(BACKDROP); w:SetBackdropColor(0, 0, 0, 0.94)
  w:SetMovable(true); w:EnableMouse(true); w:RegisterForDrag("LeftButton")
  w:SetScript("OnDragStart", function() w:StartMoving() end)
  w:SetScript("OnDragStop", function() w:StopMovingOrSizing() end)
  w:Hide()
  if UISpecialWindows then table.insert(UISpecialWindows, "NSCTWelcome") end   -- Esc closes it
  local x = CreateFrame("Button", nil, w, "UIPanelCloseButton")
  x:SetPoint("TOPRIGHT", w, "TOPRIGHT", -2, -2)

  local t = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  t:SetPoint("TOP", w, "TOP", 0, -16); t:SetText(TITLE)
  local v = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  v:SetPoint("TOP", w, "TOP", 0, -40); v:SetText("Version "..VERSION.." - Beta")
  local s = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  s:SetPoint("TOP", w, "TOP", 0, -57); s:SetText("Combat numbers over enemy nameplates for Vanilla 1.12")

  -- found on your game
  WFS(w, "GameFontNormal", 16, -82, nil, "Found on your game")
  for i = 1, table.getn(MOD_ROWS) do
    local y = -102 - (i-1)*18
    WFS(w, "GameFontHighlightSmall", 24, y, 80, MOD_ROWS[i][1])
    welReg.status[i] = WFS(w, "GameFontNormalSmall", 108, y, 70, "")
    WFS(w, "GameFontDisableSmall", 182, y, 210, MOD_ROWS[i][2])
  end
  WFS(w, "GameFontNormalSmall", 16, -180, 368, "Best with SuperWoW + ClassicAPI. Without them the addon still works from the chat lines, just less exact.", 0.8, 0.8, 0.8)

  -- quick start
  WFS(w, "GameFontNormal", 16, -216, nil, "Quick start")
  local cmds = {
    { "/nsct config",  "settings window" },
    { "/nsct test",    "show test numbers" },
    { "/nsct unlock",  "move the columns (then /nsct lock)" },
    { "/nsct welcome", "open this window again" },
  }
  for i = 1, table.getn(cmds) do
    local y = -236 - (i-1)*16
    WFS(w, "GameFontHighlightSmall", 24, y, 100, cmds[i][1])
    WFS(w, "GameFontDisableSmall", 126, y, 260, cmds[i][2])
  end
  NewBtn(w, "Open Settings", 112, 16,  -310, function() NS.OpenSettings() end)
  NewBtn(w, "Test numbers",  112, 134, -310, function() NS.DoTest() end)
  NewBtn(w, "Move columns",  112, 252, -310, function() NS.SetUnlocked(not NS.unlocked) end)

  -- pick a look
  WFS(w, "GameFontNormal", 16, -348, nil, "Pick a look (optional)")
  welReg.presetBtn = NewBtn(w, "Preset", 172, 16, -370, function()
    local cur = 0
    for i = 1, table.getn(PRESET_ORDER) do if PRESET_ORDER[i] == welReg.preset then cur = i end end
    welReg.preset = PRESET_ORDER[Mod(cur, table.getn(PRESET_ORDER)) + 1]
    CMD.preset(welReg.preset)
  end)
  welReg.palBtn = NewBtn(w, "Colors", 184, 194, -370, function() CMD.palette("") end)
  WFS(w, "GameFontDisableSmall", 16, -396, 368, "Colors: okabe is the colorblind-safe set. A preset resets sizes and switches, so pick it first.")

  -- good to know
  WFS(w, "GameFontNormal", 16, -428, nil, "Good to know")
  WFS(w, "GameFontHighlightSmall", 24, -448, 360,
    "Overkill is off by default: /nsct overkill on\nWorks alongside MSBT. If you see double numbers, turn Personal off in one of them.\nTested on OctoWoW / Turtle WoW 1.12.1. Beta: please report bugs with /nsct report.")

  WFS(w, "GameFontDisableSmall", 16, -494, 368,
    "Original: Nameplate Scrolling Combat Text by mpstark and Justwait. WotLK port: bkader (MIT). First 1.12 code: Meta AI. Extended with Claude.")
  local c = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
  c:SetWidth(110); c:SetHeight(22); c:SetPoint("BOTTOM", w, "BOTTOM", 0, 14)
  c:SetText("Close"); c:SetScript("OnClick", function() w:Hide() end)
end

function NS.RefreshWelcome()
  if not welWin then return end
  for i = 1, table.getn(MOD_ROWS) do
    local found = ModFound(MOD_ROWS[i][1])
    if found then welReg.status[i]:SetText("|cff33ff33Found|r")
    else welReg.status[i]:SetText("|cffaaaaaaNot found|r") end
  end
  welReg.presetBtn:SetText("Preset: "..tostring(welReg.preset or "(click to pick)"))
  welReg.palBtn:SetText("Colors: "..tostring(DB.palette).." (click)")
end

function NS.OpenWelcome(force)
  if not welWin then NS.BuildWelcome() end
  if welWin:IsShown() and not force then welWin:Hide(); return end
  NS.RefreshWelcome(); welWin:Show()
end
CMD.welcome = function() NS.OpenWelcome() end

SLASH_NSCT1 = "/nsct"; SLASH_NSCT2 = "/nameplatesct"
SlashCmdList["NSCT"] = function(msg)
  local raw = msg or ""
  msg = string.lower(raw)
  local _, _, cmd, val = string.find(msg, "^(%S+)%s*(.*)$")
  if cmd and CMD[cmd] then
    local _, _, _, rawval = string.find(raw, "^(%S+)%s*(.*)$")   -- same text but keeps capital letters (profile names)
    CMD[cmd](val, rawval or "")
    NS.RefreshUI()
    return
  end
  if cmd == "test" then DoTest()
  elseif cmd == "size" then
    local _, _, which, num = string.find(val, "^(%a+)%s+(%d+)$")
    if which and (which == "in" or which == "incoming") then
      DB.inSize = math.max(8, math.min(60, tonumber(num))); Msg("Incoming damage size = "..DB.inSize)
    elseif which and (which == "aura" or which == "auras" or which == "note" or which == "heal") then
      DB.noteSize = math.max(8, math.min(60, tonumber(num))); Msg("Aura / heal size = "..DB.noteSize)
    elseif tonumber(val) then
      DB.fontSize = math.max(8, math.min(60, tonumber(val))); Msg("Font size = "..DB.fontSize)
    else
      Msg("/nsct size 20  |  /nsct size in 22  |  /nsct size aura 16")
    end
  elseif cmd == "heals" then DB.showHeals = Flag(DB.showHeals, val); Msg("Heals "..OnOff(DB.showHeals))
  elseif cmd == "dots" then DB.showDots = Flag(DB.showDots, val); Msg("DoTs "..OnOff(DB.showDots))
  elseif cmd == "overkill" then DB.showOverkill = Flag(DB.showOverkill, val); Msg("Overkill "..OnOff(DB.showOverkill))
  elseif cmd == "misses" then DB.showMisses = Flag(DB.showMisses, val); Msg("Misses "..OnOff(DB.showMisses))
  elseif cmd == "pet" then DB.showPet = Flag(DB.showPet, val); Msg("Pet "..OnOff(DB.showPet))
  elseif cmd == "icon" then DB.showIcon = Flag(DB.showIcon, val); Msg("Icons "..OnOff(DB.showIcon))
  elseif cmd == "scroll" then DB.personalScroll = Flag(DB.personalScroll, val); Msg("Personal scroll "..OnOff(DB.personalScroll))
  elseif cmd == "area" then
    local _, _, ax, ay = string.find(val, "^(-?%d+)%s+(-?%d+)$")
    if ax then DB.inX = tonumber(ax); DB.inY = tonumber(ay); DB.noteX = -tonumber(ax); DB.noteY = tonumber(ay); DB.areaX = nil; DB.areaY = nil; DB.area = "custom"
    elseif val == "left" or val == "right" or val == "center" then DB.area = val; DB.areaX = nil; DB.areaY = nil; DB.inX = nil; DB.inY = nil; DB.noteX = nil; DB.noteY = nil
    else Msg("/nsct area left | right | center | X Y  (example: /nsct area -300 -60)") end
    PlaceAreas(); Msg("Scroll area: "..tostring(DB.area))
  elseif cmd == "auras" then DB.showAuras = Flag(DB.showAuras, val); Msg("Auras "..OnOff(DB.showAuras))
  elseif cmd == "mana" then DB.showMana = Flag(DB.showMana, val); Msg("Mana gains "..OnOff(DB.showMana))
  elseif cmd == "personal" then DB.personal = Flag(DB.personal, val); Msg("Personal "..OnOff(DB.personal))
  elseif cmd == "debug" then DB.debug = Flag(DB.debug, val); Msg("Debug "..OnOff(DB.debug))
  elseif cmd == "blizz" or cmd == "blizzoff" then
    if cmd == "blizz" and val == "show" then DB.hideBlizzard = false; RestoreBlizzard(); Msg("Blizzard combat text SHOWN (restored)")
    else DB.hideBlizzard = true; TurnOffBlizzard(); Msg("Blizzard combat text HIDDEN (restored automatically at logout)") end
  elseif cmd == "errors" then
    if val == "clear" then
      errs = {}; errKeys = {}
      Msg("error list cleared")
    else
      local n = table.getn(errKeys)
      local ours, others = 0, 0
      for i=1, n do
        if errs[errKeys[i]].addon == ADDON then ours = ours + 1 else others = others + 1 end
      end
      Msg("errors caught: "..ours.." from "..ADDON..", "..others.." from other addons")
      local shown = 0
      for pass=1, 2 do
        for i=1, n do
          local e = errs[errKeys[i]]
          if ((pass == 1 and e.addon == ADDON) or (pass == 2 and e.addon ~= ADDON)) and shown < 12 then
            shown = shown + 1
            DEFAULT_CHAT_FRAME:AddMessage("["..e.addon.."] x"..e.count.." ("..math.floor(GetTime()-e.last).."s ago): "..string.sub(e.msg, 1, 180))
          end
        end
      end
      if n == 0 then Msg("no errors so far") elseif n > shown then Msg("(showing "..shown.." of "..n..")") end
    end
  elseif cmd == "guid" then
    ScanPlates()
    local _, tg = UnitExists("target")
    Msg("target GUID (SuperWoW): "..tostring(tg))
    Msg("last combat-log destGUID: "..tostring(lastDestGUID))
    Msg("plates seen: "..plateCount.."  plates with GUID: "..plateGuidCount)
    for name, list in pairs(byName) do
      for i=1, table.getn(list) do Msg("  "..name.." -> "..tostring(P[list[i]].guid)) end
    end
  else
    Msg("--- "..TITLE.." "..VERSION.." ---")
    Msg("/nsct config = settings window | unlock / lock = move the columns | test | resetpos")
    Msg("/nsct alert (low health / mana + sounds) | style in fountain | proc add X | cd add X")
    Msg("/nsct palette | preset healer | profile save Name | hide <spell> | minhit 50")
    Msg("/nsct size 20 | size in 22 | size aura 16 | heals | dots | overkill | misses | pet | totems | tags | merge | icon")
    Msg("/nsct personal | scroll | area left/right/center or X Y | auras | mana | blizz hide/show | maxnumbers 40")
    Msg("/nsct report | lines | errors | changelog | about | welcome | debug | guid")
  end
  NS.RefreshUI()
end
