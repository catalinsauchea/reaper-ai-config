--[[
===============================================================================
 AutoColor_Tracks.lua
 -----------------------------------------------------------------------------
 Colorează track-urile după nume (RO + EN, fără diacritice, case-insensitive).
 - MOD_BUCLA = false : rulează o singură dată și iese.
 - MOD_BUCLA = true  : rămâne activ (reaper.defer) și recolorează DOAR când se
   schimbă numele / structura de foldere. Verificarea e ieftină: compară întâi
   contorul de stare al proiectului, apoi o semnătură a numelor.
   Rulat a doua oară, scriptul se oprește singur (comportament de toggle).
 - Copiii folosesc culoarea bus-ului lor (opțional mai deschisă).
 - Culorile setate manual nu sunt atinse, decât dacă SUPRASCRIE_CULORI_MANUALE = true.
   „Manual" = culoare diferită de ultima culoare pusă automat (memorată în
   ProjExtState, pe GUID-ul track-ului; Build_Demo_Template.lua folosește aceeași secțiune).
===============================================================================
]]

local CONFIG = {
  MOD_BUCLA = true,
  INTERVAL_SEC = 0.25,                 -- cel mult o verificare la atâtea secunde
  SUPRASCRIE_CULORI_MANUALE = false,
  COPII_MAI_DESCHISI = true,
  LUMINARE = 0.30,                     -- 0..1
  EXTSTATE = "DemoTemplate_AutoColor", -- aceeași valoare ca în Build_Demo_Template.lua

  CULORI = {
    metronome = { 235, 235, 235 }, drums = { 220, 60, 60 },   bass = { 240, 140, 40 },
    guitars   = { 80, 175, 90 },   keys  = { 65, 120, 220 },  winds = { 40, 190, 190 },
    backing   = { 150, 95, 205 },  vocal = { 235, 205, 55 },  fx    = { 140, 140, 140 },
  },

  -- Prima regulă care se potrivește câștigă (ordinea contează: „Gtr Lead" => guitars, nu vocal).
  -- exact = tokenul e identic; prefix = tokenul începe cu... (tokeni = cuvintele din nume)
  REGULI = {
    { familie = "metronome", prefix = { "click", "clic", "metro", "counter", "count", "voiceover", "numarat" } },
    { familie = "fx",        exact = { "fx", "fxs" },
      prefix = { "verb", "reverb", "delay", "echo", "chorus", "paral" } },
    { familie = "drums",     exact = { "oh", "bd", "sd", "hh", "kd" },
      prefix = { "kick", "snare", "tom", "hihat", "hat", "drum", "tobe", "bater", "overhead", "room", "cymbal", "crash", "ride", "perc" } },
    { familie = "bass",      exact = { "bas", "bass" } },
    { familie = "guitars",   exact = { "gtr", "gtrs", "gt" },
      prefix = { "guitar", "chitar", "ghitar", "gitar" } },
    { familie = "keys",      exact = { "pad" },
      prefix = { "clap", "clav", "key", "piano", "pian", "synth", "sint", "orga", "rhodes", "wurli" } },
    { familie = "winds",     prefix = { "flaut", "flute", "sax", "brass", "trump", "trombon", "clarin", "horn", "wind", "suflat" } },
    { familie = "backing",   exact = { "bv", "bvs", "bgv", "cor", "cori" },
      prefix = { "backing", "backvoc", "armoni" } },
    { familie = "vocal",     exact = { "lead", "vox", "dbl", "adlib", "adlibs" },
      prefix = { "vocal", "voc", "voce", "voci", "vox", "adlib" } },
  },
}

-------------------------------------------------------------------------------
-- NORMALIZARE NUME + DETECTARE FAMILIE
-------------------------------------------------------------------------------
local DIACRITICE = {
  ["ă"] = "a", ["â"] = "a", ["î"] = "i", ["ș"] = "s", ["ş"] = "s", ["ț"] = "t", ["ţ"] = "t",
  ["Ă"] = "a", ["Â"] = "a", ["Î"] = "i", ["Ș"] = "s", ["Ş"] = "s", ["Ț"] = "t", ["Ţ"] = "t",
  ["á"] = "a", ["à"] = "a", ["ä"] = "a", ["é"] = "e", ["è"] = "e", ["ë"] = "e", ["í"] = "i",
  ["ó"] = "o", ["ö"] = "o", ["ú"] = "u", ["ü"] = "u", ["ç"] = "c",
}

local function tokeni(nume)               -- „HiHat" -> hi, hat; „BV 1" -> bv; „Chitară" -> chitara
  local s = tostring(nume):gsub(utf8.charpattern, DIACRITICE)
  s = s:gsub("(%l)(%u)", "%1 %2")
  s = s:lower()
  local t = {}
  for tok in s:gmatch("%a+") do t[#t + 1] = tok end
  return t
end

local function detecteaza_familie(nume)
  local toks = tokeni(nume)
  for _, regula in ipairs(CONFIG.REGULI) do
    for _, t in ipairs(toks) do
      for _, e in ipairs(regula.exact or {}) do
        if t == e then return regula.familie end
      end
      for _, p in ipairs(regula.prefix or {}) do
        if t:sub(1, #p) == p then return regula.familie end
      end
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- CULORI
-------------------------------------------------------------------------------
local function rgb_la_nativ(rgb, deschis)
  local r, g, b = rgb[1], rgb[2], rgb[3]
  if deschis then
    local k = CONFIG.LUMINARE
    r, g, b = r + (255 - r) * k, g + (255 - g) * k, b + (255 - b) * k
  end
  return reaper.ColorToNative(math.floor(r + 0.5), math.floor(g + 0.5), math.floor(b + 0.5)) | 0x1000000
end

local function nume_track(tr)
  local _, nume = reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", "", false)
  return nume
end

-- Poate fi culoarea suprascrisă? Da dacă: nu are culoare, sau SUPRASCRIE, sau e ultima culoare pusă automat.
local function permite_schimbarea(tr, cur)
  if cur == 0 or CONFIG.SUPRASCRIE_CULORI_MANUALE then return true end
  local ret, salvat = reaper.GetProjExtState(0, CONFIG.EXTSTATE, reaper.GetTrackGUID(tr))
  return ret > 0 and tonumber(salvat) == cur
end

local function coloreaza_tot()
  -- 1) calculăm ce ar trebui schimbat (fără să modificăm nimic încă)
  local familie_pe_track, de_schimbat = {}, {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local parinte = reaper.GetParentTrack(tr)
    local fam = nil
    if parinte then
      fam = familie_pe_track[parinte] or detecteaza_familie(nume_track(tr))
    else
      fam = detecteaza_familie(nume_track(tr))
    end
    familie_pe_track[tr] = fam
    local rgb = fam and CONFIG.CULORI[fam]
    if rgb then
      local dorit = rgb_la_nativ(rgb, parinte ~= nil and CONFIG.COPII_MAI_DESCHISI)
      local cur = math.floor(reaper.GetMediaTrackInfo_Value(tr, "I_CUSTOMCOLOR") + 0.5)
      if cur ~= dorit and permite_schimbarea(tr, cur) then
        de_schimbat[#de_schimbat + 1] = { tr = tr, c = dorit }
      end
    end
  end
  -- 2) aplicăm, într-un singur bloc de undo, doar dacă e ceva de făcut
  if #de_schimbat == 0 then return 0 end
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  for _, x in ipairs(de_schimbat) do
    reaper.SetMediaTrackInfo_Value(x.tr, "I_CUSTOMCOLOR", x.c)
    reaper.SetProjExtState(0, CONFIG.EXTSTATE, reaper.GetTrackGUID(x.tr), tostring(x.c))
  end
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("AutoColor tracks", 1)   -- 1 = configurația track-urilor
  return #de_schimbat
end

-------------------------------------------------------------------------------
-- SEMNĂTURĂ (nume + adâncime folder) – recolorăm doar dacă se schimbă
-------------------------------------------------------------------------------
local function semnatura()
  local t = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    t[#t + 1] = nume_track(tr) .. "\1" .. tostring(reaper.GetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH"))
  end
  return table.concat(t, "\2")
end

-------------------------------------------------------------------------------
-- PORNIRE
-------------------------------------------------------------------------------
local function ruleaza_o_data()
  local n = coloreaza_tot()
  reaper.ShowConsoleMsg("[AutoColor] Track-uri recolorate: " .. n .. "\n")
end

local function ruleaza_in_bucla()
  -- Toggle: la a doua rulare scriptul se oprește singur (dacă REAPER are set_action_options)
  if reaper.set_action_options then reaper.set_action_options(1) end
  local _, _, sectiune, comanda = reaper.get_action_context()
  if sectiune and comanda and comanda ~= 0 then
    reaper.SetToggleCommandState(sectiune, comanda, 1)
    reaper.RefreshToolbar2(sectiune, comanda)
    reaper.atexit(function()
      reaper.SetToggleCommandState(sectiune, comanda, 0)
      reaper.RefreshToolbar2(sectiune, comanda)
    end)
  end

  local ultima_sig, ultima_stare, ultimul_timp = nil, -1, 0
  local function bucla()
    local acum = reaper.time_precise()
    if acum - ultimul_timp >= CONFIG.INTERVAL_SEC then
      ultimul_timp = acum
      local stare = reaper.GetProjectStateChangeCount(0)    -- ieftin: un singur întreg
      if stare ~= ultima_stare then
        ultima_stare = stare
        local sig = semnatura()
        if sig ~= ultima_sig then
          ultima_sig = sig
          coloreaza_tot()
          ultima_stare = reaper.GetProjectStateChangeCount(0)   -- ignorăm schimbările făcute de noi
        end
      end
    end
    reaper.defer(bucla)
  end
  bucla()
end

if CONFIG.MOD_BUCLA then ruleaza_in_bucla() else ruleaza_o_data() end
