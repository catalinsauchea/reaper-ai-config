--[[
===============================================================================
 Build_Demo_Template.lua
 -----------------------------------------------------------------------------
 Construiește, într-un proiect gol, un template de „mixing station" pentru
 demo-uri: bus-uri + track-uri, chain-uri FX, send-uri, compresie paralelă,
 sidechain, metronom, master, culori și secțiuni (regions).

 - Doar API nativ ReaScript (Lua) + efecte stock Cockos. Fără SWS / ReaImGui.
 - NU șterge și NU modifică nimic din ce există deja în proiect (adaugă la final).
 - Tot ce se poate personaliza este în blocul CONFIG de mai jos.
 - La prima rulare lasă DEBUG_PARAMETRI = true: scriptul listează în consolă
   numele reale ale parametrilor fiecărui FX (doar prima instanță a fiecărui tip),
   ca să poți ajusta tiparele de căutare din CONFIG dacă la tine diferă.
===============================================================================
]]

local NEG_INF = -math.huge   -- „-inf dB": send creat, dar la zero (îl ridici tu din fader)

-------------------------------------------------------------------------------
-- CONFIG
-------------------------------------------------------------------------------
local CONFIG = {

  -- ── 1) STRUCTURA (ordinea de sus în jos; editabilă) ──────────────────────
  -- cheie = identificator intern (folosit în tabelele de send-uri / culori / filtre)
  -- bus   = numele track-ului folder; copii = track-urile individuale din el
  STRUCTURA = {
    { cheie = "metronome", bus = "METRONOME BUS", copii = { "Click", "Voiceover", "Counter" } },
    { cheie = "drums",     bus = "DRUMS BUS",     copii = { "Kick", "Snare", "HiHat", "Toms", "Overheads", "Room" } },
    { cheie = "bass",      bus = "BASS BUS",      copii = { "Bass" } },
    { cheie = "guitars",   bus = "GUITARS BUS",   copii = { "Gtr Acoustic", "Gtr Elec L", "Gtr Elec R", "Gtr Lead" } },
    { cheie = "keys",      bus = "KEYS BUS",      copii = { "Piano", "Synth", "Pad", "Organ" } },
    { cheie = "winds",     bus = "WINDS BUS",     copii = { "Flute", "Sax", "Brass" } },
    { cheie = "backing",   bus = "BACKING BUS",   copii = { "BV 1", "BV 2", "BV 3" } },
    { cheie = "vocal",     bus = "VOCAL BUS",     copii = { "Lead Vox", "Double Vox", "Adlibs" } },
  },

  -- Folderul de efecte (ultimul în listă). „id" = cheia folosită în SEND_DB.
  FOLDER_FX = "FX",
  FX_BUSES = {
    { id = "verb",        nume = "VERB" },
    { id = "delay_short", nume = "DELAY SHORT" },
    { id = "delay_long",  nume = "DELAY LONG" },
    { id = "chorus",      nume = "CHORUS" },
    { id = "parallel",    nume = "PARALLEL COMP" },
  },

  FOLDER_COMPACT = 0,            -- 0 = normal, 1 = mic, 2 = restrâns (se aplică bus-urilor)
  INTREABA_DACA_NU_E_GOL = true, -- dacă proiectul are track-uri, cere confirmare (se adaugă la final)

  -- ── 2) NUME FX (prima variantă care merge e folosită; restul = alternative) ─
  FX_NUME = {
    eq     = { "ReaEQ", "VST: ReaEQ (Cockos)" },
    comp   = { "ReaComp", "VST: ReaComp (Cockos)" },
    verb   = { "ReaVerbate", "VST: ReaVerbate (Cockos)", "ReaVerb" },
    delay  = { "ReaDelay", "VST: ReaDelay (Cockos)" },
    limit  = { "ReaLimit", "VST: ReaLimit (Cockos)" },
    chorus = { "JS: Guitar/chorus", "JS: Chorus", "JS: chorus", "JS: Delay/chorus" },
  },
  DEBUG_PARAMETRI = true,        -- listează o dată/tip numele parametrilor FX în consolă

  -- ── 3) CHAIN PE TRACK-URI: ReaEQ -> ReaComp ──────────────────────────────
  METRONOME_FARA_CHAIN = true,   -- track-urile din METRONOME nu primesc EQ/Comp

  -- Valori „blânde" de pornire pentru ReaComp. Unitățile: dB, :1, ms.
  COMP_IMPLICIT = { prag_db = -14, raport = 2.0, attack_ms = 15, release_ms = 150 },
  -- Suprascrieri pe familie (se aplică peste COMP_IMPLICIT, doar cheile prezente):
  COMP_FAMILIE = {
    vocal = { prag_db = -18, raport = 3.0, attack_ms = 10, release_ms = 120 },
    bass  = { prag_db = -16, raport = 3.0, attack_ms = 25, release_ms = 200 },
    drums = { prag_db = -12, raport = 2.0, attack_ms = 25, release_ms = 120 },
  },
  -- Peste toate, doar pe BUS-uri (compresie de „glue", foarte blândă):
  COMP_BUS = { prag_db = -12, raport = 1.5, attack_ms = 30, release_ms = 200 },

  -- High-pass opțional per familie. IMPORTANT: ReaEQ nu expune tipul benzii ca
  -- parametru, deci implicit „HPF/LPF" = shelf (low shelf pe banda 1 / high shelf
  -- pe ultima bandă) cu tăiere de `shelf_taiere_db`. Dacă vrei filtre reale,
  -- pune metoda = "tip_banda" (încearcă TrackFX_SetNamedConfigParm "BANDTYPEn";
  -- indecșii hp/lp din ReaEQ trebuie verificați vizual o dată, vezi nota din răspuns).
  FILTRE = {
    activ = true,
    metoda = "shelf",                       -- "shelf" | "tip_banda"
    shelf_taiere_db = -12,
    tip_banda = { hp = 4, lp = 3 },         -- folosit doar la metoda "tip_banda"
    hpf_hz = { bass = 30, guitars = 80, keys = 60, winds = 100, backing = 120, vocal = 80 },
    -- drums = nelistat => fără HPF (nu tăiem kick-ul)
  },

  -- ── 4) RETURURILE DE EFECTE ──────────────────────────────────────────────
  -- ReaEQ după efect, pentru „curățat" returnul (hpf_hz / lpf_hz, în Hz)
  FX_RETUR = {
    verb        = { hpf_hz = 250, lpf_hz = 9000 },
    delay_short = { hpf_hz = 300, lpf_hz = 7000 },
    delay_long  = { hpf_hz = 300, lpf_hz = 6000 },
    chorus      = { hpf_hz = 200, lpf_hz = 10000 },
  },
  -- Delay: durata în sferturi de notă (beats): 0.5 = 1/8, 1.5 = 1/4 punctat.
  -- Se calculează în ms din BPM-ul proiectului LA MOMENTUL construcției.
  DELAY = {
    delay_short = { beats = 0.5 },
    delay_long  = { beats = 1.5 },
    tipare_lungime_ms   = { "length.*time", "length.*ms", "length" },   -- tipare pe numele parametrului
    tipare_selector_tip = { "length.*type", "length.*unit", "time.*unit" },
  },

  -- ── 5) SEND-URI (dB, post-fader). NEG_INF = send creat dar la zero ───────
  SEND_LA_MINUS_INF = true,      -- true: creează send-ul și la -inf (îl ridici din fader); false: nu-l creează
  SEND_DB = {
    --            verb  delay_short delay_long chorus   parallel
    drums   = { verb = -22,    delay_short = NEG_INF, delay_long = NEG_INF, chorus = NEG_INF, parallel = -12 },
    bass    = { verb = NEG_INF, delay_short = NEG_INF, delay_long = NEG_INF, chorus = NEG_INF, parallel = -15 },
    guitars = { verb = -18,    delay_short = -20,     delay_long = NEG_INF, chorus = -22,     parallel = -18 },
    keys    = { verb = -16,    delay_short = NEG_INF, delay_long = -22,     chorus = -20,     parallel = -20 },
    winds   = { verb = -16,    delay_short = -24,     delay_long = NEG_INF, chorus = NEG_INF, parallel = NEG_INF },
    backing = { verb = -14,    delay_short = NEG_INF, delay_long = -22,     chorus = -18,     parallel = -18 },
    vocal   = { verb = -18,    delay_short = -20,     delay_long = -24,     chorus = -24,     parallel = -20 },
  },

  -- ── 6) COMPRESIE PARALELĂ ────────────────────────────────────────────────
  -- Agresiv; „dry" e oprit (sursa uscată rămâne neatinsă în bus-uri), „makeup" = Wet în dB.
  PARALLEL = {
    comp = { prag_db = -30, raport = 10, attack_ms = 1, release_ms = 80, wet_db = 6, dry_db = "min" },
    hpf_hz = 80, lpf_hz = nil,
  },

  -- ── 7) SIDECHAIN ─────────────────────────────────────────────────────────
  SIDECHAIN = {
    activ = true,
    surse = { "Kick" },                       -- track-uri (nume) care trimit semnalul de control
    destinatii = { "BASS BUS", "KEYS BUS" },  -- bus-uri (nume) care primesc „SC Comp"
    nume_fx = "SC Comp",
    send_db = 0,
    mod_send = 3,                             -- 0 = post-fader, 1 = pre-FX, 3 = post-FX / pre-fader
    comp = { prag_db = -24, raport = 3, attack_ms = 3, release_ms = 120 },
  },

  -- ── 8) METRONOM ──────────────────────────────────────────────────────────
  METRONOME = {
    cheie = "metronome",
    fara_master = true,                       -- B_MAINSEND = 0 (nu apare în bounce-uri)
    hw_out = { activ = false, canal_dst = 2, vol_db = 0 },  -- 0 = out 1/2, 2 = out 3/4, ...
  },

  -- ── 9) MASTER ────────────────────────────────────────────────────────────
  MASTER = {
    eq = true,
    glue = { prag_db = -12, raport = 2, attack_ms = 30, release_auto = true, release_ms = 200 },
    limiter = { ceiling_db = -1 },
    -- Ieșiri hardware suplimentare ale master-ului (ex. căști). Master-ul nu are
    -- „send-uri" către track-uri în REAPER, doar hardware outputs.
    hw_outputs = {
      { activ = false, canal_src = 0, canal_dst = 2, vol_db = 0 },
    },
  },

  -- ── 10) CULORI ───────────────────────────────────────────────────────────
  SUPRASCRIE_CULORI_MANUALE = false,   -- false = nu atinge track-urile colorate manual
  COPII_MAI_DESCHISI = true,
  LUMINARE = 0.30,                     -- cât de deschis (0..1) e copilul față de bus
  EXTSTATE = "DemoTemplate_AutoColor", -- secțiunea unde se memorează culorile puse automat
  CULORI = {
    metronome = { 235, 235, 235 }, drums = { 220, 60, 60 },   bass = { 240, 140, 40 },
    guitars   = { 80, 175, 90 },   keys  = { 65, 120, 220 },  winds = { 40, 190, 190 },
    backing   = { 150, 95, 205 },  vocal = { 235, 205, 55 },  fx    = { 140, 140, 140 },
  },
  -- Cuvinte-cheie (fără diacritice, litere mici). Prima regulă care se potrivește câștigă.
  -- exact = tokenul din nume e identic; prefix = tokenul începe cu...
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

  -- ── 11) SECȚIUNI (regions) ───────────────────────────────────────────────
  SECTIUNI = {
    activ = true,
    bar_start = 1,                    -- măsura de început (cum apare în REAPER)
    dialog_tempo = true,              -- întreabă BPM + măsură și le aplică proiectului
    numeroteaza_refrene = false,      -- true => „Refren 1", „Refren 2", ...
    lungimi = { intro = 4, strofa = 8, prerefren = 4, refren = 8, postrefren = 4, solo = 8, bridge = 8, outro = 4 },
    ordine = {
      { tip = "intro",      nume = "Intro" },
      { tip = "strofa",     nume = "Strofă 1" },
      { tip = "prerefren",  nume = "Pre-Refren" },
      { tip = "refren",     nume = "Refren" },
      { tip = "postrefren", nume = "Post-Refren" },
      { tip = "strofa",     nume = "Strofă 2" },
      { tip = "prerefren",  nume = "Pre-Refren" },
      { tip = "refren",     nume = "Refren" },
      { tip = "solo",       nume = "Solo" },
      { tip = "bridge",     nume = "Bridge" },
      { tip = "refren",     nume = "Refren" },
      { tip = "outro",      nume = "Outro" },
    },
    culori = {
      intro = { 130, 130, 150 }, strofa = { 70, 130, 200 },  prerefren = { 80, 180, 160 },
      refren = { 230, 90, 60 },  postrefren = { 230, 160, 60 }, solo = { 160, 90, 200 },
      bridge = { 200, 170, 60 }, outro = { 110, 110, 120 },
    },
  },
}

-------------------------------------------------------------------------------
-- UTILITARE GENERALE
-------------------------------------------------------------------------------
local function log(msg) reaper.ShowConsoleMsg(tostring(msg) .. "\n") end

local vazute = {}
local function log_unic(msg)               -- același mesaj nu se afișează de două ori
  if not vazute[msg] then vazute[msg] = true; log(msg) end
end

local function db_la_lin(db)               -- dB -> factor liniar (<= -150 dB => 0)
  if db == nil or db <= -150 then return 0 end
  return 10 ^ (db / 20)
end

-- Diacritice -> litere simple (RO + câteva comune), folosit la potrivirea numelor
local DIACRITICE = {
  ["ă"] = "a", ["â"] = "a", ["î"] = "i", ["ș"] = "s", ["ş"] = "s", ["ț"] = "t", ["ţ"] = "t",
  ["Ă"] = "a", ["Â"] = "a", ["Î"] = "i", ["Ș"] = "s", ["Ş"] = "s", ["Ț"] = "t", ["Ţ"] = "t",
  ["á"] = "a", ["à"] = "a", ["ä"] = "a", ["é"] = "e", ["è"] = "e", ["ë"] = "e", ["í"] = "i",
  ["ó"] = "o", ["ö"] = "o", ["ú"] = "u", ["ü"] = "u", ["ç"] = "c",
}

local function normalizeaza(s)             -- fără diacritice, litere mici
  return (tostring(s):gsub(utf8.charpattern, DIACRITICE):lower())
end

-- Împarte un nume în cuvinte: „HiHat" -> hi, hat; „Gtr Elec L" -> gtr, elec, l; „BV 1" -> bv
local function tokeni(nume)
  local s = tostring(nume):gsub(utf8.charpattern, DIACRITICE)
  s = s:gsub("(%l)(%u)", "%1 %2")          -- camelCase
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
  -- ColorToNative + flagul 0x1000000 = „culoare custom activă"
  return reaper.ColorToNative(math.floor(r + 0.5), math.floor(g + 0.5), math.floor(b + 0.5)) | 0x1000000
end

local function coloreaza_track(tr, familie, copil, fortare)
  local rgb = familie and CONFIG.CULORI[familie]
  if not rgb then return end
  local cur = math.floor(reaper.GetMediaTrackInfo_Value(tr, "I_CUSTOMCOLOR") + 0.5)
  if cur ~= 0 and not fortare and not CONFIG.SUPRASCRIE_CULORI_MANUALE then return end
  local c = rgb_la_nativ(rgb, copil and CONFIG.COPII_MAI_DESCHISI)
  -- SetTrackColor este API-ul dedicat; SetMediaTrackInfo_Value păstrează compatibilitatea.
  if reaper.SetTrackColor then reaper.SetTrackColor(tr, c) end
  reaper.SetMediaTrackInfo_Value(tr, "I_CUSTOMCOLOR", c)
  -- memorăm că e culoare „automată" (folosit de AutoColor_Tracks.lua)
  reaper.SetProjExtState(0, CONFIG.EXTSTATE, reaper.GetTrackGUID(tr), tostring(c))
end

-------------------------------------------------------------------------------
-- UTILITARE FX / PARAMETRI
-------------------------------------------------------------------------------
local cache_x = {}        -- cache: (tip FX, parametru, țintă) -> valoare normalizată găsită
local deja_listat = {}

local function lista_param(track, fx)
  local out = {}
  for p = 0, reaper.TrackFX_GetNumParams(track, fx) - 1 do
    local _, nm = reaper.TrackFX_GetParamName(track, fx, p, "")
    out[#out + 1] = { idx = p, nume = nm, n = normalizeaza(nm) }
  end
  return out
end

local function debug_param(track, fx, eticheta)
  if not CONFIG.DEBUG_PARAMETRI or deja_listat[eticheta] then return end
  deja_listat[eticheta] = true
  local v = {}
  for _, p in ipairs(lista_param(track, fx)) do v[#v + 1] = p.idx .. "=" .. p.nume end
  log("[DEBUG] Parametri " .. eticheta .. ": " .. table.concat(v, " | "))
end

local function potriviri(P, tipare, exclude)   -- toți parametrii al căror nume se potrivește
  local rez = {}
  for _, p in ipairs(P) do
    local ok = false
    for _, t in ipairs(tipare) do
      if p.n:find(t) then ok = true; break end
    end
    if ok and exclude then
      for _, t in ipairs(exclude) do
        if p.n:find(t) then ok = false; break end
      end
    end
    if ok then rez[#rez + 1] = p end
  end
  return rez
end

local function gaseste(P, tipare, exclude) return potriviri(P, tipare, exclude)[1] end

-- Interpretează textul afișat de FX („-18.0 dB", "1.5 kHz", "2.00:1", "-inf")
-- Întoarce număr sau nil. kHz -> Hz, s -> ms. Textele cu „/" (1/8) nu sunt numerice.
local function parse_val(s)
  if type(s) ~= "string" or s == "" or s:find("/") then return nil end
  local l = s:lower()
  if l:find("^%s*%-%s*inf") then return -math.huge end
  if l:find("^%s*%+?%s*inf") then return math.huge end
  local num, unit = l:match("^%s*([%-%+]?%d*%.?%d+)%s*(%a*)")
  num = tonumber(num)
  if not num then return nil end
  if unit == "khz" or unit == "k" or unit == "s" then num = num * 1000 end
  return num
end

-- Setează un parametru astfel încât valoarea AFIȘATĂ de plugin să fie `tinta`
-- (număr, "min" sau "max"). Căutare binară pe valoarea normalizată, fără să
-- presupunem scala internă a plugin-ului. `tipar_unitate` (opțional) = tipar Lua
-- pe care trebuie să-l respecte textul afișat (ex. "m?s%s*$" pentru timp).
-- Întoarce true, text_final  sau  false, motiv (parametrul revine la valoarea inițială).
local function seteaza_param(track, fx, p, tinta, cheie_cache, tipar_unitate)
  local ck = cheie_cache and (cheie_cache .. "|" .. p.n .. "|" .. tostring(tinta) .. "|" .. tostring(tipar_unitate))
  if ck and cache_x[ck] then
    reaper.TrackFX_SetParamNormalized(track, fx, p.idx, cache_x[ck])
    return true
  end
  local orig = reaper.TrackFX_GetParamNormalized(track, fx, p.idx)
  local function afis(x)
    reaper.TrackFX_SetParamNormalized(track, fx, p.idx, x)
    local _, s = reaper.TrackFX_GetFormattedParamValue(track, fx, p.idx, "")
    return parse_val(s), s
  end
  local function renunta(motiv)
    reaper.TrackFX_SetParamNormalized(track, fx, p.idx, orig)
    return false, motiv
  end
  local v0, v1 = afis(0), afis(1)
  if v0 == nil or v1 == nil or v0 == v1 then return renunta("valoarea afișată nu e numerică") end
  local cresc = v1 > v0
  local x
  if tinta == "min" then
    x = cresc and 0 or 1
  elseif tinta == "max" then
    x = cresc and 1 or 0
  else
    local lo, hi = 0.0, 1.0
    for _ = 1, 30 do
      local mid = (lo + hi) / 2
      local v = afis(mid)
      if v == nil then return renunta("valoare ilizibilă la mijlocul intervalului") end
      if (v < tinta) == cresc then lo = mid else hi = mid end
    end
    x = (lo + hi) / 2
  end
  local vf, sf = afis(x)
  if tipar_unitate and not (sf or ""):lower():find(tipar_unitate) then
    return renunta("unitate neașteptată: '" .. tostring(sf) .. "'")
  end
  if type(tinta) == "number" and vf ~= nil and math.abs(vf - tinta) > math.max(0.6, math.abs(tinta) * 0.06) then
    log_unic("[INFO] '" .. p.nume .. "': ținta " .. tostring(tinta) .. " e în afara intervalului; rămâne la '" .. tostring(sf) .. "'.")
  end
  if ck then cache_x[ck] = x end
  return true, sf
end

-- Parametru „cu opțiuni" (ex. Detector input): alege opțiunea al cărei text trece de `predicat`.
local function seteaza_param_text(track, fx, p, predicat)
  local orig = reaper.TrackFX_GetParamNormalized(track, fx, p.idx)
  local gasite = {}
  for i = 0, 200 do
    local x = i / 200
    reaper.TrackFX_SetParamNormalized(track, fx, p.idx, x)
    local _, s = reaper.TrackFX_GetFormattedParamValue(track, fx, p.idx, "")
    if s and predicat(normalizeaza(s)) then gasite[#gasite + 1] = x end
  end
  if #gasite == 0 then
    reaper.TrackFX_SetParamNormalized(track, fx, p.idx, orig)
    return false
  end
  reaper.TrackFX_SetParamNormalized(track, fx, p.idx, gasite[math.ceil(#gasite / 2)])
  return true
end

-- Caută parametrul după nume și îl setează; dacă nu-l identifică sigur, nu atinge nimic.
local function seteaza_dupa_nume(track, fx, P, tipare, tinta, eticheta, fxkey, tipar_unitate, exclude)
  if tinta == nil then return false end
  local p = gaseste(P, tipare, exclude)
  if not p then
    log_unic("[INFO] " .. fxkey .. ": parametrul '" .. eticheta .. "' nu a fost identificat sigur după nume; rămâne valoarea implicită.")
    return false
  end
  local ok, info = seteaza_param(track, fx, p, tinta, fxkey, tipar_unitate)
  if not ok then
    log_unic("[INFO] " .. fxkey .. ": nu am putut seta '" .. p.nume .. "' (" .. tostring(info) .. "); rămâne implicit.")
  end
  return ok
end

-- Adaugă un FX nou (mereu instanță nouă, instantiate = -1). Încearcă numele alternative.
local function adauga_fx(track, tip)
  local lista = CONFIG.FX_NUME[tip]
  for i, nume in ipairs(lista) do
    local idx = reaper.TrackFX_AddByName(track, nume, false, -1)
    if idx >= 0 then
      if i > 1 then log_unic("[INFO] FX '" .. tip .. "': am folosit numele alternativ '" .. nume .. "'.") end
      debug_param(track, idx, nume)
      return idx, nume
    end
    log_unic("[AVERTISMENT] FX '" .. nume .. "' nu a fost găsit" ..
      (lista[i + 1] and ("; încerc '" .. lista[i + 1] .. "'.") or "."))
  end
  log_unic("[EROARE] Niciun nume nu a funcționat pentru FX-ul '" .. tip .. "'. Pasul se omite (verifică FX_NUME în CONFIG).")
  return nil
end

local function redenumeste_fx(track, fx, nume)
  local ok = reaper.TrackFX_SetNamedConfigParm(track, fx, "renamed_name", nume)
  if not ok then
    log_unic("[INFO] Nu am putut redenumi instanța FX în '" .. nume .. "' (cere o versiune REAPER mai nouă); rămâne numele implicit.")
  end
end

-------------------------------------------------------------------------------
-- CONFIGURARE FX CONCRETE
-------------------------------------------------------------------------------
-- ReaComp: s = { prag_db, raport, attack_ms, release_ms, release_auto, wet_db, dry_db }
local function configureaza_comp(track, fx, s)
  local P = lista_param(track, fx)
  local function set(tipare, tinta, et) return seteaza_dupa_nume(track, fx, P, tipare, tinta, et, "ReaComp") end
  set({ "^thresh" }, s.prag_db, "Threshold")
  set({ "^ratio" }, s.raport, "Ratio")
  set({ "^attack" }, s.attack_ms, "Attack")
  local auto_ok = false
  if s.release_auto then
    local p = gaseste(P, { "^auto%-?%s*rel" })
    if p then reaper.TrackFX_SetParamNormalized(track, fx, p.idx, 1.0); auto_ok = true end
  end
  if not auto_ok then set({ "^release" }, s.release_ms, "Release") end
  set({ "^wet" }, s.wet_db, "Wet")
  set({ "^dry" }, s.dry_db, "Dry")
end

-- „Detector input" = Auxiliary Input L+R (identificat după TEXTUL opțiunii, nu după poziție)
local function configureaza_detector_aux(track, fx)
  local P = lista_param(track, fx)
  local p = gaseste(P, { "detector" })
  local ok = false
  if p then
    ok = seteaza_param_text(track, fx, p, function(s)
      return s:find("aux") and s:find("l%s*%+%s*r") and not s:find("main")
    end)
  end
  if not ok then
    log_unic("[AVERTISMENT] ReaComp: nu am putut seta 'Detector input' pe Auxiliary Input L+R; setează-l manual în '" ..
      CONFIG.SIDECHAIN.nume_fx .. "'.")
  end
end

-- Filtre pe ReaEQ (vezi nota din CONFIG.FILTRE despre shelf vs. tip de bandă)
local function configureaza_filtre(track, fx, hpf_hz, lpf_hz)
  if not hpf_hz and not lpf_hz then return end
  local F = CONFIG.FILTRE
  local P = lista_param(track, fx)
  local freq, gain = potriviri(P, { "freq" }), potriviri(P, { "gain" })
  if #freq < 2 or #gain < 2 then
    log_unic("[INFO] ReaEQ: nu am găsit parametrii Freq/Gain după nume; HPF/LPF nu sunt setate.")
    return
  end
  local function banda(i, hz, rol)
    if F.metoda == "tip_banda" then
      local tip = (rol == "hp") and F.tip_banda.hp or F.tip_banda.lp
      if reaper.TrackFX_SetNamedConfigParm(track, fx, "BANDTYPE" .. (i - 1), tostring(tip)) then
        seteaza_param(track, fx, freq[i], hz, "ReaEQ")
        return
      end
      log_unic("[AVERTISMENT] ReaEQ: tipul benzii nu poate fi setat prin API în versiunea ta; folosesc aproximarea cu shelf.")
    end
    local ok1 = seteaza_param(track, fx, freq[i], hz, "ReaEQ")
    local ok2 = seteaza_param(track, fx, gain[i], F.shelf_taiere_db, "ReaEQ")
    if not (ok1 and ok2) then log_unic("[INFO] ReaEQ: filtrul de pe banda " .. i .. " nu a putut fi setat complet.") end
  end
  if hpf_hz then banda(1, hpf_hz, "hp") end
  if lpf_hz then banda(math.min(#freq, 4), lpf_hz, "lp") end
end

-- 100% wet: oprește „Dry" (la min). Dacă nu găsește parametrul, spune să se facă manual.
local function seteaza_100_wet(track, fx, fxkey)
  local P = lista_param(track, fx)
  local p = gaseste(P, { "^dry", "dry" })
  if p and seteaza_param(track, fx, p, "min", fxkey) then return end
  log_unic("[AVERTISMENT] " .. fxkey .. ": nu am putut opri 'Dry' automat; setează manual 100% wet.")
end

-- ReaDelay: lungimea în ms, calculată din BPM; setată doar dacă parametrul e verificat (unitate ms/s)
local function configureaza_delay(track, fx, beats)
  local bpm = reaper.Master_GetTempo()
  local ms = beats * 60000 / bpm
  local P = lista_param(track, fx)
  local D = CONFIG.DELAY
  local ptip = gaseste(P, D.tipare_selector_tip)
  if ptip then       -- dacă există selector musical/timp, îl punem pe timp (ms)
    seteaza_param_text(track, fx, ptip, function(s) return s:find("ms", 1, true) or s:find("time", 1, true) or s:find("sec", 1, true) end)
  end
  for _, pat in ipairs(D.tipare_lungime_ms) do
    for _, p in ipairs(potriviri(P, { pat }, { "type", "unit", "musical", "feedback", "enable" })) do
      if seteaza_param(track, fx, p, ms, "ReaDelay", "m?s%s*$") then
        return true
      end
    end
  end
  log_unic(string.format("[AVERTISMENT] ReaDelay: nu am putut seta lungimea (%.0f ms la %.1f BPM) în mod sigur; setează-o manual.", ms, bpm))
  return false
end

-------------------------------------------------------------------------------
-- CONSTRUIRE TRACK-URI
-------------------------------------------------------------------------------
local REG = { buses = {}, bus_lista = {}, copii = {}, dupa_nume = {}, fx = {}, creat = 0 }

local function creeaza_track(nume)
  local idx = reaper.CountTracks(0)
  reaper.InsertTrackAtIndex(idx, false)
  local tr = reaper.GetTrack(0, idx)
  reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", nume, true)
  REG.dupa_nume[normalizeaza(nume)] = tr
  REG.creat = REG.creat + 1
  return tr
end

local function seteaza_depth(tr, d) reaper.SetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH", d) end

local function construieste_structura()
  for _, g in ipairs(CONFIG.STRUCTURA) do
    local fam = CONFIG.CULORI[g.cheie] and g.cheie or detecteaza_familie(g.bus)
    local bus = creeaza_track(g.bus)
    REG.buses[g.cheie] = bus
    REG.bus_lista[#REG.bus_lista + 1] = { cheie = g.cheie, track = bus, familie = fam }
    seteaza_depth(bus, (#g.copii > 0) and 1 or 0)
    reaper.SetMediaTrackInfo_Value(bus, "I_FOLDERCOMPACT", CONFIG.FOLDER_COMPACT)
    coloreaza_track(bus, fam, false, true)
    for i, nume in ipairs(g.copii) do
      local tr = creeaza_track(nume)
      seteaza_depth(tr, (i == #g.copii) and -1 or 0)   -- ultimul copil închide folderul
      coloreaza_track(tr, fam, true, true)
      REG.copii[#REG.copii + 1] = { track = tr, cheie = g.cheie }
    end
  end
  -- Folderul FX
  local fxf = creeaza_track(CONFIG.FOLDER_FX)
  REG.fx_folder = fxf
  seteaza_depth(fxf, (#CONFIG.FX_BUSES > 0) and 1 or 0)
  reaper.SetMediaTrackInfo_Value(fxf, "I_FOLDERCOMPACT", CONFIG.FOLDER_COMPACT)
  coloreaza_track(fxf, "fx", false, true)
  for i, f in ipairs(CONFIG.FX_BUSES) do
    local tr = creeaza_track(f.nume)
    seteaza_depth(tr, (i == #CONFIG.FX_BUSES) and -1 or 0)
    coloreaza_track(tr, "fx", true, true)
    REG.fx[f.id] = tr
  end
end

-------------------------------------------------------------------------------
-- CHAIN-URI
-------------------------------------------------------------------------------
local function hpf_pentru(cheie)
  local F = CONFIG.FILTRE
  if not F.activ then return nil end
  return F.hpf_hz[cheie]
end

local function copiaza_in(dest, sursa) for k, v in pairs(sursa or {}) do dest[k] = v end end

-- Pe track-uri individuale și pe bus-urile instrumentelor: ReaEQ, apoi ReaComp
local function chain_standard(track, cheie, este_bus)
  local eq = adauga_fx(track, "eq")
  if eq then configureaza_filtre(track, eq, hpf_pentru(cheie), nil) end
  local comp = adauga_fx(track, "comp")
  if comp then
    local s = {}
    copiaza_in(s, CONFIG.COMP_IMPLICIT)
    copiaza_in(s, CONFIG.COMP_FAMILIE[cheie])
    if este_bus then copiaza_in(s, CONFIG.COMP_BUS) end
    configureaza_comp(track, comp, s)
  end
end

local function construieste_chain_uri()
  for _, g in ipairs(CONFIG.STRUCTURA) do
    local fara = CONFIG.METRONOME_FARA_CHAIN and g.cheie == CONFIG.METRONOME.cheie
    if not fara then chain_standard(REG.buses[g.cheie], g.cheie, true) end
  end
  for _, c in ipairs(REG.copii) do
    local fara = CONFIG.METRONOME_FARA_CHAIN and c.cheie == CONFIG.METRONOME.cheie
    if not fara then chain_standard(c.track, c.cheie, false) end
  end
end

local function construieste_fx_buses()
  for _, f in ipairs(CONFIG.FX_BUSES) do
    local tr = REG.fx[f.id]
    local cfg = CONFIG.FX_RETUR[f.id] or {}
    if f.id == "parallel" then
      -- PARALLEL COMP: ReaComp agresiv + ReaEQ
      local comp = adauga_fx(tr, "comp")
      if comp then configureaza_comp(tr, comp, CONFIG.PARALLEL.comp) end
      local eq = adauga_fx(tr, "eq")
      if eq then configureaza_filtre(tr, eq, CONFIG.PARALLEL.hpf_hz, CONFIG.PARALLEL.lpf_hz) end
    else
      local fx, nume
      if f.id == "verb" then fx, nume = adauga_fx(tr, "verb")
      elseif f.id == "delay_short" or f.id == "delay_long" then fx, nume = adauga_fx(tr, "delay")
      elseif f.id == "chorus" then fx, nume = adauga_fx(tr, "chorus")
      end
      if fx then
        seteaza_100_wet(tr, fx, nume)
        if CONFIG.DELAY[f.id] then configureaza_delay(tr, fx, CONFIG.DELAY[f.id].beats) end
      end
      local eq = adauga_fx(tr, "eq")      -- ReaEQ pentru curățat returnul (HPF/LPF)
      if eq then configureaza_filtre(tr, eq, cfg.hpf_hz, cfg.lpf_hz) end
    end
  end
end

-------------------------------------------------------------------------------
-- SEND-URI (bus instrument -> bus-uri FX), post-fader
-------------------------------------------------------------------------------
local function construieste_send_uri()
  for _, g in ipairs(CONFIG.STRUCTURA) do
    if g.cheie ~= CONFIG.METRONOME.cheie then       -- METRONOME nu are send-uri de FX
      local tabel = CONFIG.SEND_DB[g.cheie] or {}
      for _, f in ipairs(CONFIG.FX_BUSES) do
        local db = tabel[f.id]
        local activ = db ~= nil and db > -150
        if activ or CONFIG.SEND_LA_MINUS_INF then
          local si = reaper.CreateTrackSend(REG.buses[g.cheie], REG.fx[f.id])
          if si >= 0 then
            reaper.SetTrackSendInfo_Value(REG.buses[g.cheie], 0, si, "D_VOL", db_la_lin(db))
            reaper.SetTrackSendInfo_Value(REG.buses[g.cheie], 0, si, "I_SENDMODE", 0)   -- 0 = post-fader
          else
            log("[EROARE] Nu am putut crea send-ul " .. g.bus .. " -> " .. f.nume)
          end
        end
      end
    end
  end
end

-------------------------------------------------------------------------------
-- SIDECHAIN
-------------------------------------------------------------------------------
local function este_stramos(anc, tr)
  local p = reaper.GetParentTrack(tr)
  while p do
    if p == anc then return true end
    p = reaper.GetParentTrack(p)
  end
  return false
end

local function configureaza_sidechain()
  local S = CONFIG.SIDECHAIN
  if not S.activ then return end
  for _, nd in ipairs(S.destinatii) do
    local dest = REG.dupa_nume[normalizeaza(nd)]
    if not dest then
      log("[AVERTISMENT] Sidechain: destinația '" .. nd .. "' nu există; omisă.")
    else
      reaper.SetMediaTrackInfo_Value(dest, "I_NCHAN", 4)          -- 4 canale: 3/4 = intrarea de sidechain
      local fx = adauga_fx(dest, "comp")
      if fx then
        redenumeste_fx(dest, fx, S.nume_fx)
        configureaza_comp(dest, fx, S.comp)
        configureaza_detector_aux(dest, fx)
        reaper.TrackFX_SetEnabled(dest, fx, false)                -- bypassed: îl activezi dintr-un click
      end
      for _, ns in ipairs(S.surse) do
        local src = REG.dupa_nume[normalizeaza(ns)]
        if not src then
          log("[AVERTISMENT] Sidechain: sursa '" .. ns .. "' nu există; omisă.")
        elseif src == dest or este_stramos(dest, src) then
          log("[AVERTISMENT] Sidechain: '" .. ns .. "' e în interiorul lui '" .. nd .. "' (ar crea feedback); omis.")
        else
          local si = reaper.CreateTrackSend(src, dest)
          if si >= 0 then
            reaper.SetTrackSendInfo_Value(src, 0, si, "I_SRCCHAN", 0)   -- sursa: canalele 1/2
            reaper.SetTrackSendInfo_Value(src, 0, si, "I_DSTCHAN", 2)   -- destinația: canalele 3/4
            reaper.SetTrackSendInfo_Value(src, 0, si, "D_VOL", db_la_lin(S.send_db))
            reaper.SetTrackSendInfo_Value(src, 0, si, "I_SENDMODE", S.mod_send)
          end
        end
      end
    end
  end
end

-------------------------------------------------------------------------------
-- HARDWARE OUTPUTS, METRONOM, MASTER
-------------------------------------------------------------------------------
local function adauga_hw_out(track, src_ch, dst_ch, vol_db)
  local si = reaper.CreateTrackSend(track, nil)        -- dest = nil => hardware output
  if si < 0 then log("[EROARE] Nu am putut crea hardware output."); return false end
  reaper.SetTrackSendInfo_Value(track, 1, si, "I_SRCCHAN", src_ch)   -- categoria 1 = hardware outputs
  reaper.SetTrackSendInfo_Value(track, 1, si, "I_DSTCHAN", dst_ch)
  reaper.SetTrackSendInfo_Value(track, 1, si, "D_VOL", db_la_lin(vol_db or 0))
  return true
end

local function configureaza_metronom()
  local M = CONFIG.METRONOME
  local bus = REG.buses[M.cheie]
  if not bus then return end
  if M.fara_master then reaper.SetMediaTrackInfo_Value(bus, "B_MAINSEND", 0) end
  if M.hw_out.activ then adauga_hw_out(bus, 0, M.hw_out.canal_dst, M.hw_out.vol_db) end
end

local function configureaza_master()
  local M = CONFIG.MASTER
  local master = reaper.GetMasterTrack(0)
  if reaper.TrackFX_GetCount(master) > 0 then
    log("[INFO] Master-ul are deja FX-uri; adaug ale mele la sfârșit (ReaLimit va fi ultimul adăugat).")
  end
  if M.eq then adauga_fx(master, "eq") end
  local comp = adauga_fx(master, "comp")
  if comp then
    redenumeste_fx(master, comp, "Glue Comp")
    configureaza_comp(master, comp, {
      prag_db = M.glue.prag_db, raport = M.glue.raport, attack_ms = M.glue.attack_ms,
      release_ms = M.glue.release_ms, release_auto = M.glue.release_auto,
    })
  end
  local lim, nume = adauga_fx(master, "limit")
  if lim then
    local P = lista_param(master, lim)
    seteaza_dupa_nume(master, lim, P, { "ceil" }, M.limiter.ceiling_db, "Ceiling", nume)
  end
  for _, h in ipairs(M.hw_outputs) do
    if h.activ then adauga_hw_out(master, h.canal_src, h.canal_dst, h.vol_db) end
  end
end

-------------------------------------------------------------------------------
-- TEMPO + SECȚIUNI (REGIONS)
-------------------------------------------------------------------------------
local function dialog_tempo()
  if not CONFIG.SECTIUNI.dialog_tempo then return end
  local bpm0 = reaper.Master_GetTempo()
  local n0, d0 = reaper.TimeMap_GetTimeSigAtTime(0, 0)
  local implicit = string.format("%g,%d/%d", bpm0, math.floor(n0), math.floor(d0))
  local ok, csv = reaper.GetUserInputs("Tempo și măsură", 2, "BPM,Măsură (ex. 4/4),extrawidth=60", implicit)
  if not ok then return end
  local a, b = csv:match("^([^,]*),([^,]*)$")
  local bpm = tonumber(a or "")
  local n, d = (b or ""):match("(%d+)%s*/%s*(%d+)")
  n, d = tonumber(n), tonumber(d)
  if not bpm or bpm < 20 or bpm > 400 or not n or not d or n < 1 or d < 1 then
    log("[AVERTISMENT] Valori BPM/măsură invalide; las tempo-ul proiectului neschimbat.")
    return
  end
  local nrm = reaper.CountTempoTimeSigMarkers(0)
  if nrm == 0 and n == math.floor(n0) and d == math.floor(d0) then
    reaper.SetCurrentBPM(0, bpm, false)
  else
    local idx = -1
    if nrm > 0 then
      local _, tp = reaper.GetTempoTimeSigMarker(0, 0)
      if tp and tp < 0.001 then idx = 0 end        -- modifică markerul de la 0, altfel creează unul
    end
    reaper.SetTempoTimeSigMarker(0, idx, 0, -1, -1, bpm, n, d, false)
  end
  reaper.UpdateTimeline()
end

local function masura_la_timp(m0)   -- m0 = indexul măsurii (0 = prima); începutul ei în secunde
  local _, qn_start = reaper.TimeMap_GetMeasureInfo(0, m0)
  return reaper.TimeMap2_QNToTime(0, qn_start)
end

local function exista_regiune(nume, start)
  local i = 0
  while true do
    local ret, isrgn, pos, _, nm = reaper.EnumProjectMarkers3(0, i)
    if ret == 0 then return false end
    if isrgn and nm == nume and math.abs(pos - start) < 0.001 then return true end
    i = i + 1
  end
end

local function construieste_regions()
  local S = CONFIG.SECTIUNI
  if not S.activ then return end
  local m = S.bar_start - 1
  local nr_refren, adaugate = 0, 0
  for _, sec in ipairs(S.ordine) do
    local lung = S.lungimi[sec.tip] or 4
    local nume = sec.nume
    if sec.tip == "refren" then
      nr_refren = nr_refren + 1
      if S.numeroteaza_refrene then nume = nume .. " " .. nr_refren end
    end
    local t0, t1 = masura_la_timp(m), masura_la_timp(m + lung)
    if not exista_regiune(nume, t0) then
      local rgb = S.culori[sec.tip] or { 128, 128, 128 }
      local c = reaper.ColorToNative(rgb[1], rgb[2], rgb[3]) | 0x1000000
      reaper.AddProjectMarker2(0, true, t0, t1, nume, -1, c)
      adaugate = adaugate + 1
    end
    m = m + lung
  end
  log("[OK] Secțiuni adăugate: " .. adaugate .. " (până la măsura " .. (m + 1) .. ").")
end

-------------------------------------------------------------------------------
-- PROGRAM PRINCIPAL
-------------------------------------------------------------------------------
local function main()
  dialog_tempo()
  construieste_structura()
  construieste_chain_uri()
  construieste_fx_buses()
  construieste_send_uri()
  configureaza_sidechain()
  configureaza_metronom()
  configureaza_master()
  construieste_regions()
  log(string.format("[GATA] Template construit: %d track-uri create. Sidechain-ul e bypassed în '%s' (unbypass = activ).",
    REG.creat, CONFIG.SIDECHAIN.nume_fx))
end

local function ruleaza()
  local n = reaper.CountTracks(0)
  if CONFIG.INTREABA_DACA_NU_E_GOL and n > 0 then
    local r = reaper.MB("Proiectul conține deja " .. n .. " track-uri.\n\nAdaug structura template-ului la final?\n" ..
      "(Nu se șterge și nu se modifică nimic existent.)", "Build Demo Template", 4)
    if r ~= 6 then return end
  end
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local ok, err = xpcall(main, debug.traceback)
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Build Demo Template", -1)
  if not ok then
    log("[EROARE FATALĂ] " .. tostring(err))
    reaper.MB("Scriptul a întâmpinat o eroare (detalii în consola ReaScript).\nPoți anula cu Ctrl+Z.", "Build Demo Template", 0)
  end
end

ruleaza()
