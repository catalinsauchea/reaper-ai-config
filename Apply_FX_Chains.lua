--[[
===============================================================================
 Apply_FX_Chains.lua
 -----------------------------------------------------------------------------
 Aplică chain-uri de efecte pe track-urile din template, fără să dubleze FX-uri
 existente și fără să modifice parametrii unui FX redenumit de utilizator.

 Compatibilitate: REAPER 7.86, macOS/Windows, API nativ ReaScript.
 Nu folosește SWS, ReaImGui, JS_ReaScriptAPI sau plugin-uri terțe.
===============================================================================
]]

local CONFIG = {
  PROFILE = "STANDARD", -- "LITE" | "STANDARD" | "FULL"
  OPT = {
    saturation = false,
    transient_controller = false,
    stereo_width = false,
    multiband = false,
    deesser = true,
    denoise = false,
    build_filter = false,
    vocal_duck = false,
    sub_buses_drums = false,
  },

  FX_ALT = {
    eq = { "ReaEQ", "VST: ReaEQ (Cockos)" },
    comp = { "ReaComp", "VST: ReaComp (Cockos)" },
    gate = { "ReaGate", "VST: ReaGate (Cockos)" },
    xcomp = { "ReaXcomp", "VST: ReaXcomp (Cockos)" },
    limit = { "ReaLimit", "VST: ReaLimit (Cockos)" },
    verb = { "ReaVerbate", "VST: ReaVerbate (Cockos)", "ReaVerb", "VST: ReaVerb (Cockos)" },
    delay = { "ReaDelay", "VST: ReaDelay (Cockos)" },
    chorus = { "JS: Guitar/chorus", "JS: Chorus", "JS: chorus", "JS: Delay/chorus" },
    fir = { "ReaFIR", "VST: ReaFIR (Cockos)" },
    saturation = { "JS: Saturation", "JS: Tone/Lo-Fi", "JS: Lo-Fi", "JS: Guitar/Lo-Fi" },
    transient = { "JS: Transient Controller", "JS: Transient/Shaper", "JS: Transient" },
    width = { "JS: Stereo Width", "JS: Stereo width", "JS: Stereo Field" },
  },

  HEAVY_NAMES = { "ReaFIR", "ReaXcomp", "ReaVerb", "ReaLimit", "ReaVerbate" },

  PANS = {
    ["gtr elec l"] = -1.0,
    ["gtr elec r"] = 1.0,
    ["bv 1"] = -1.0,
    ["bv 2"] = 1.0,
    ["bv 3"] = 0.0,
    ["double vox"] = 0.0,
  },
}

local DIACRITICE = {
  ["ă"]="a", ["â"]="a", ["î"]="i", ["ș"]="s", ["ş"]="s", ["ț"]="t", ["ţ"]="t",
  ["Ă"]="a", ["Â"]="a", ["Î"]="i", ["Ș"]="S", ["Ş"]="S", ["Ț"]="T", ["Ţ"]="T",
  ["á"]="a", ["à"]="a", ["ä"]="a", ["é"]="e", ["è"]="e", ["ë"]="e",
  ["í"]="i", ["ó"]="o", ["ö"]="o", ["ú"]="u", ["ü"]="u", ["ç"]="c",
}

local function normalizeaza(s)
  s = tostring(s or ""):gsub("([%w])([%u])", "%1 %2")
  s = s:gsub(utf8.charpattern, DIACRITICE):lower()
  return s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
end

local function tokens(s)
  local t = {}
  for w in normalizeaza(s):gmatch("%a+") do t[#t + 1] = w end
  return t
end

local function nume_track(tr)
  local _, n = reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", "", false)
  return n or ""
end

local function log(m)
  reaper.ShowConsoleMsg(tostring(m) .. "\n")
end

local function role_for_track(tr)
  local n = normalizeaza(nume_track(tr))
  local toks = tokens(n)
  local exact = {
    ["music submix"]="music_submix", ["vocals submix"]="vocals_submix",
    ["reference"]="reference", ["fx"]="fx", ["metronome bus"]="metronome",
    ["drums bus"]="drums_bus", ["bass bus"]="bass_bus",
    ["guitars bus"]="guitars_bus", ["keys bus"]="keys_bus",
    ["winds bus"]="winds_bus", ["backing bus"]="backing_bus",
    ["vocal bus"]="vocal_bus", ["verb"]="verb",
    ["delay short"]="delay_short", ["delay long"]="delay_long",
    ["chorus"]="chorus", ["parallel comp"]="parallel",
  }
  if exact[n] then return exact[n] end

  local individual = {
    { "lead vox", "lead_vox" }, { "double vox", "double_vox" }, { "adlibs", "adlibs" },
    { "bv 1", "bv1" }, { "bv 2", "bv2" }, { "bv 3", "bv3" },
    { "gtr acoustic", "gtr_acoustic" }, { "gtr elec l", "gtr_elec_l" },
    { "gtr elec r", "gtr_elec_r" }, { "gtr lead", "gtr_lead" },
    { "kick", "kick" }, { "snare", "snare" }, { "hihat", "hihat" },
    { "toms", "toms" }, { "overheads", "overheads" }, { "room", "room" },
    { "bass", "bass" }, { "piano", "piano" }, { "synth", "synth" },
    { "pad", "pad" }, { "organ", "organ" }, { "flute", "flute" },
    { "sax", "sax" }, { "brass", "brass" },
  }
  for _, x in ipairs(individual) do
    if n == x[1] or n:match("^" .. x[1]:gsub("(%W)", "%%%1") .. "%s*%d*$") then
      return x[2]
    end
  end

  for _, t in ipairs(toks) do
    if t == "kick" or t == "snare" or t == "hihat" or t == "tom" or t == "toms"
      or t == "overhead" or t == "room" or t == "drum" or t == "drums" then
      if t == "kick" then return "kick"
      elseif t == "snare" then return "snare"
      elseif t == "hihat" or t == "hat" then return "hihat"
      elseif t == "tom" or t == "toms" then return "toms"
      elseif t == "overhead" or t == "overheads" then return "overheads"
      elseif t == "room" then return "room" end
    end
  end
  for _, t in ipairs(toks) do
    if t == "lead" or t == "vox" or t == "vocal" or t == "voce" or t == "voice" then return "lead_vox" end
  end
  for _, t in ipairs(toks) do
    if t == "gtr" or t == "guitar" or t == "chitar" or t == "gitara" then
      if n:find("lead") then return "gtr_lead" end
      if n:find("acoustic") or n:find("acustic") then return "gtr_acoustic" end
      if n:find(" elec l") or n:match("left$") or n:find(" l$") then return "gtr_elec_l" end
      if n:find(" elec r") or n:match("right$") or n:find(" r$") then return "gtr_elec_r" end
    end
  end
  return nil
end

local function profile_allows(slot)
  if CONFIG.PROFILE == "LITE" then
    return slot.profile == "LITE"
  elseif CONFIG.PROFILE == "STANDARD" then
    return slot.profile == "LITE" or slot.profile == "STANDARD"
  elseif CONFIG.PROFILE == "FULL" then
    return true
  end
  return slot.profile == "LITE" or slot.profile == "STANDARD"
end

local function opt_enabled(slot)
  if slot.state ~= "OPT" then return true end
  return slot.opt == nil or CONFIG.OPT[slot.opt] == true
end

local CHAINS = {
  kick = {
    { name="Gate", fx="gate", state="OFF", profile="STANDARD", opt=nil,
      params={ } },
    { name="EQ", fx="eq", state="ON", profile="LITE",
      params={ hpf_hz=30, cuts={{hz=350,gain=-3}}, boosts={{hz=65,gain=3},{hz=4000,gain=3}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE",
      params={ threshold_db=-14, ratio=3, attack_ms=25, release_ms=150 } },
    { name="Sat", fx="saturation", state="OFF", profile="FULL", opt="saturation" },
  },
  snare = {
    { name="Gate", fx="gate", state="OFF", profile="STANDARD" },
    { name="EQ", fx="eq", state="ON", profile="LITE",
      params={ hpf_hz=80, cuts={{hz=450,gain=-3}}, boosts={{hz=5000,gain=3}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE",
      params={ threshold_db=-14, ratio=4, attack_ms=15, release_ms=130 } },
    { name="Transient", fx="transient", state="OFF", profile="FULL", opt="transient_controller" },
  },
  hihat = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=400 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=25, release_ms=180 } },
  },
  toms = {
    { name="Gate", fx="gate", state="OFF", profile="STANDARD" },
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ cuts={{hz=400,gain=-3}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=3, attack_ms=20, release_ms=140 } },
  },
  overheads = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=250 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=30, release_ms=200 } },
  },
  room = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=150, lpf_hz=9000 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=7, attack_ms=5, release_ms=100 } },
  },
  drums_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE" },
    { name="Glue", fx="comp", state="ON", profile="LITE",
      params={ threshold_db=-12, ratio=2, attack_ms=30, release_auto=true } },
  },
  bass = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=35, cuts={{hz=250,gain=-3}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ threshold_db=-16, ratio=4, attack_ms=15, release_ms=200 } },
    { name="Sat", fx="saturation", state="OFF", profile="FULL", opt="saturation" },
    { name="Multiband", fx="xcomp", state="ON", profile="FULL", heavy=true, opt="multiband" },
  },
  bass_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE" },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=1.5, attack_ms=30, release_ms=200 } },
  },
  gtr_acoustic = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=90, cuts={{hz=250,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=3, attack_ms=20, release_ms=180 } },
  },
  gtr_elec_l = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=100, lpf_hz=9000, cuts={{hz=3500,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=20, release_ms=180 } },
  },
  gtr_elec_r = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=100, lpf_hz=9000, cuts={{hz=3500,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=20, release_ms=180 } },
  },
  gtr_lead = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=100, boosts={{hz=3000,gain=2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=3, attack_ms=15, release_ms=150 } },
  },
  guitars_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ cuts={{hz=250,gain=-2},{hz=3000,gain=-1}} } },
    { name="Glue", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=30, release_ms=200 } },
  },
  piano = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=70, cuts={{hz=300,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2.5, attack_ms=30, release_ms=180 } },
  },
  synth = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=100 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=25, release_ms=180 } },
  },
  pad = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=180, lpf_hz=9000 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=40, release_ms=250 } },
  },
  organ = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=110, cuts={{hz=2500,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=25, release_ms=180 } },
  },
  keys_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE" },
    { name="Glue", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=30, release_ms=200 } },
  },
  flute = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=220 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=3, attack_ms=15, release_ms=150 } },
  },
  sax = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=110, cuts={{hz=3000,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=3, attack_ms=15, release_ms=150 } },
  },
  brass = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=100, cuts={{hz=1500,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=3.5, attack_ms=10, release_ms=130 } },
  },
  winds_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE" },
    { name="Glue", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=30, release_ms=200 } },
  },
  bv1 = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=150, cuts={{hz=300,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ threshold_db=-18, ratio=4, attack_ms=5, release_ms=100 } },
  },
  bv2 = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=150, cuts={{hz=300,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ threshold_db=-18, ratio=4, attack_ms=5, release_ms=100 } },
  },
  bv3 = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=150, cuts={{hz=300,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ threshold_db=-18, ratio=4, attack_ms=5, release_ms=100 } },
  },
  backing_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=200, lpf_hz=12000, cuts={{hz=3000,gain=-2}} } },
    { name="Glue", fx="comp", state="ON", profile="LITE", params={ ratio=3, attack_ms=20, release_ms=150 } },
  },
  lead_vox = {
    { name="Denoise", fx="fir", state="OPT", profile="FULL", opt="denoise", heavy=true },
    { name="EQ Corectiv", fx="eq", state="ON", profile="LITE",
      params={ hpf_hz=90, cuts={{hz=300,gain=-3}} } },
    { name="Comp Peak", fx="comp", state="ON", profile="LITE",
      params={ threshold_db=-18, ratio=4, attack_ms=5, release_ms=50 } },
    { name="De-Esser", fx="xcomp", state="ON", profile="STANDARD", heavy=true, opt="deesser" },
    { name="Comp Level", fx="comp", state="ON", profile="STANDARD",
      params={ threshold_db=-18, ratio=2, attack_ms=20, release_auto=true } },
    { name="EQ Ton", fx="eq", state="ON", profile="STANDARD",
      params={ boosts={{hz=4000,gain=2},{hz=11000,gain=2}} } },
    { name="Sat", fx="saturation", state="OFF", profile="FULL", opt="saturation" },
  },
  double_vox = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=120, cuts={{hz=4000,gain=-2}} } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=4, attack_ms=8, release_ms=100 } },
    { name="De-Esser", fx="xcomp", state="ON", profile="STANDARD", heavy=true, opt="deesser" },
  },
  adlibs = {
    { name="EQ", fx="eq", state="ON", profile="LITE", params={ hpf_hz=220 } },
    { name="Comp", fx="comp", state="ON", profile="LITE", params={ ratio=4, attack_ms=5, release_ms=100 } },
  },
  vocal_bus = {
    { name="EQ", fx="eq", state="ON", profile="LITE" },
    { name="Glue", fx="comp", state="ON", profile="LITE", params={ ratio=2, attack_ms=30, release_ms=200 } },
  },
  music_submix = {
    { name="EQ", fx="eq", state="ON", profile="STANDARD" },
    { name="Glue", fx="comp", state="OFF", profile="STANDARD", params={ ratio=1.5, attack_ms=30, release_ms=200 } },
  },
  vocals_submix = {
    { name="EQ", fx="eq", state="ON", profile="STANDARD" },
    { name="Glue", fx="comp", state="OFF", profile="STANDARD", params={ ratio=1.5, attack_ms=30, release_ms=200 } },
  },
  verb = {
    { name="Reverb", fx="verb", state="ON", profile="STANDARD", heavy=true,
      params={} },
  },
  delay_short = {
    { name="Delay", fx="delay", state="ON", profile="STANDARD" },
  },
  delay_long = {
    { name="Delay", fx="delay", state="ON", profile="STANDARD" },
  },
  chorus = {
    { name="Chorus", fx="chorus", state="ON", profile="STANDARD" },
  },
}

local function fx_name(tr, fx)
  local _, n = reaper.TrackFX_GetFXName(tr, fx, "")
  return normalizeaza(n or "")
end

local function named_instance(tr, fx)
  if reaper.TrackFX_GetNamedConfigParm then
    local ok, value = reaper.TrackFX_GetNamedConfigParm(tr, fx, "renamed_name")
    if ok and value and value ~= "" then return normalizeaza(value) end
  end
  return nil
end

local function count_fxes(tr)
  return reaper.TrackFX_GetCount(tr)
end

local function find_slot_fx(tr, slot)
  for i = 0, count_fxes(tr) - 1 do
    local nm = named_instance(tr, i)
    if nm and nm == normalizeaza(slot.name) then return i end
  end

  local alternates = CONFIG.FX_ALT[slot.fx] or {}
  for i = 0, count_fxes(tr) - 1 do
    local nm = fx_name(tr, i)
    for _, alt in ipairs(alternates) do
      local a = normalizeaza(alt):gsub("^vst:%s*", "")
      if nm:find(a, 1, true) or (nm:find("js") and a:find("js")) then
        if slot.fx == "eq" and nm:find("reaeq", 1, true) then return i end
        if slot.fx == "comp" and nm:find("reacomp", 1, true) then return i end
        if slot.fx ~= "eq" and slot.fx ~= "comp" then return i end
      end
    end
  end
  return nil
end

local function set_named_parameter(tr, fx, P, patterns, value, cache_key)
  if value == nil then return true end
  local p
  for _, pat in ipairs(patterns) do
    for _, x in ipairs(P) do
      if normalizeaza(x.name):find(pat) then p = x; break end
    end
    if p then break end
  end
  if not p then return false end

  local orig = reaper.TrackFX_GetParamNormalized(tr, fx, p.idx)
  local lo, hi = 0.0, 1.0
  local function formatted(x)
    reaper.TrackFX_SetParamNormalized(tr, fx, p.idx, x)
    local _, s = reaper.TrackFX_GetFormattedParamValue(tr, fx, p.idx, "")
    local n = tonumber((tostring(s or ""):match("([%-%+]?%d*%.?%d+)")))
    if tostring(s or ""):lower():find("khz") then n = n and n * 1000 end
    if tostring(s or ""):lower():find("s") and not tostring(s or ""):lower():find("ms") then n = n and n * 1000 end
    return n
  end
  local v0, v1 = formatted(lo), formatted(hi)
  if v0 == nil or v1 == nil or v0 == v1 then
    reaper.TrackFX_SetParamNormalized(tr, fx, p.idx, orig)
    return false
  end
  local increasing = v1 > v0
  for i = 1, 28 do
    local mid = (lo + hi) / 2
    local v = formatted(mid)
    if v == nil then
      reaper.TrackFX_SetParamNormalized(tr, fx, p.idx, orig)
      return false
    end
    if (v < value) == increasing then lo = mid else hi = mid end
  end
  reaper.TrackFX_SetParamNormalized(tr, fx, p.idx, (lo + hi) / 2)
  return true
end

local function params_for(tr, fx)
  local P = {}
  for p = 0, reaper.TrackFX_GetNumParams(tr, fx) - 1 do
    local _, name = reaper.TrackFX_GetParamName(tr, fx, p, "")
    P[#P + 1] = { idx=p, name=name or "" }
  end
  return P
end

local function set_reaeq_points(tr, fx, P, slot_params)
  if not slot_params then return {}, {} end
  local set_ok, set_fail = {}, {}
  local bands = {}
  for _, x in ipairs(P) do
    local n = normalizeaza(x.name)
    local band, typ = n:match("band%s*(%d+)%s*(frequency)")
    if not band then band, typ = n:match("band%s*(%d+)%s*(gain)") end
    if band then bands[#bands + 1] = n end
  end

  local function set_point(point, is_hpf)
    if not point then return end
    local hz = point.hz
    local gain = point.gain
    for i = 1, 4 do
      local freq_pat = {"band " .. i .. " freq", "freq " .. i, "frequency " .. i}
      local gain_pat = {"band " .. i .. " gain", "gain " .. i}
      local freq, gainp = false, false
      for _, pat in ipairs(freq_pat) do
        freq = set_named_parameter(tr, fx, P, {pat}, hz, "eq.freq") or freq
      end
      if is_hpf then
        gainp = set_named_parameter(tr, fx, P, gain_pat, gain or -12, "eq.gain")
      elseif gain then
        gainp = set_named_parameter(tr, fx, P, gain_pat, gain, "eq.gain")
      end
    end
  end

  if slot_params.hpf_hz then
    set_named_parameter(tr, fx, P, {"band 1 freq", "frequency 1", "freq 1"}, slot_params.hpf_hz, "eq.hpf")
    set_named_parameter(tr, fx, P, {"band 1 gain", "gain 1"}, -12, "eq.hpf_gain")
  end
  if slot_params.lpf_hz then
    set_named_parameter(tr, fx, P, {"band 4 freq", "frequency 4", "freq 4"}, slot_params.lpf_hz, "eq.lpf")
    set_named_parameter(tr, fx, P, {"band 4 gain", "gain 4"}, -12, "eq.lpf_gain")
  end
  for i, point in ipairs(slot_params.cuts or {}) do
    if i + 1 <= 4 then
      set_named_parameter(tr, fx, P, {"band " .. (i + 1) .. " freq"}, point.hz, "eq.cut.freq")
      set_named_parameter(tr, fx, P, {"band " .. (i + 1) .. " gain"}, point.gain, "eq.cut.gain")
    end
  end
  for i, point in ipairs(slot_params.boosts or {}) do
    local band = 2 + i
    if band <= 4 then
      set_named_parameter(tr, fx, P, {"band " .. band .. " freq"}, point.hz, "eq.boost.freq")
      set_named_parameter(tr, fx, P, {"band " .. band .. " gain"}, point.gain, "eq.boost.gain")
    end
  end
  return set_ok, set_fail
end

local function configure_new_fx(tr, fx, slot)
  reaper.TrackFX_SetEnabled(tr, fx, slot.state == "ON")

  local P = params_for(tr, fx)
  local params = slot.params or {}
  local name = normalizeaza(slot.fx)

  if name == "eq" then
    set_reaeq_points(tr, fx, P, params)
  elseif name == "comp" then
    set_named_parameter(tr, fx, P, {"threshold", "thresh"}, params.threshold_db)
    set_named_parameter(tr, fx, P, {"ratio"}, params.ratio)
    set_named_parameter(tr, fx, P, {"attack"}, params.attack_ms)
    if params.release_auto then
      for _, p in ipairs(P) do
        local n = normalizeaza(p.name)
        if n:find("auto") and n:find("release") then
          reaper.TrackFX_SetParamNormalized(tr, fx, p.idx, 1.0)
          break
        end
      end
    else
      set_named_parameter(tr, fx, P, {"release"}, params.release_ms)
    end
  elseif name == "gate" then
    set_named_parameter(tr, fx, P, {"threshold", "thresh"}, params.threshold_db)
  elseif name == "xcomp" then
    -- ReaXcomp are o configurație visuală complexă; nu forțăm benzi sau crosovers.
  elseif name == "verb" then
    set_named_parameter(tr, fx, P, {"dry"}, 0)
  elseif name == "delay" then
    set_named_parameter(tr, fx, P, {"dry"}, 0)
  end
end

local function rename_fx(tr, fx, slot_name)
  if reaper.TrackFX_SetNamedConfigParm then
    reaper.TrackFX_SetNamedConfigParm(tr, fx, "renamed_name", slot_name)
  end
end

local function move_fx(tr, src, dst)
  if src == dst then return end
  if reaper.TrackFX_CopyToTrack then
    reaper.TrackFX_CopyToTrack(tr, src, tr, dst, true)
  end
end

local function add_slot(tr, slot, target_index)
  local existing = find_slot_fx(tr, slot)
  if existing then
    rename_fx(tr, existing, slot.name)
    move_fx(tr, existing, target_index)
    return "kept", existing
  end

  local alts = CONFIG.FX_ALT[slot.fx]
  if not alts then
    log("[EROARE] Nu există lista FX_ALT pentru '" .. tostring(slot.fx) .. "'.")
    return "missing", nil
  end
  for _, name in ipairs(alts) do
    local fx = reaper.TrackFX_AddByName(tr, name, false, -1)
    if fx >= 0 then
      rename_fx(tr, fx, slot.name)
      configure_new_fx(tr, fx, slot)
      move_fx(tr, fx, target_index)
      return "added", fx
    end
  end
  log("[AVERTISMENT] FX lipsă: " .. table.concat(alts, " / ") .. " (slot: " .. slot.name .. ")")
  return "missing", nil
end

local function set_pan(tr, role)
  local n = normalizeaza(nume_track(tr))
  local pan = CONFIG.PANS[n]
  if pan and reaper.SetMediaTrackInfo_Value then
    reaper.SetMediaTrackInfo_Value(tr, "D_PAN", pan)
  end
end

local function apply_track(tr, counts)
  local role = role_for_track(tr)
  if not role or role == "reference" or role == "metronome" or role == "parallel" then
    if role == "reference" then
      reaper.SetMediaTrackInfo_Value(tr, "B_MAINSEND", 0)
    end
    return role
  end
  local chain = CHAINS[role]
  if not chain then return role end

  set_pan(tr, role)
  local target = 0
  for _, slot in ipairs(chain) do
    if profile_allows(slot) and opt_enabled(slot) then
      local status, fx = add_slot(tr, slot, target)
      if status == "added" then
        counts.adaugate = counts.adaugate + 1
        log("[ADĂUGAT] " .. nume_track(tr) .. ": " .. slot.name .. " (" .. tostring(slot.fx) .. ")")
      end
      target = target + 1
    end
  end
  return role
end

local function main()
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  local counts = { adaugate=0, piste=0, roluri={} }
  local track_count = reaper.CountTracks(0)
  for i = 0, track_count - 1 do
    local tr = reaper.GetTrack(0, i)
    local role = apply_track(tr, counts)
    if role then
      counts.piste = counts.piste + 1
      counts.roluri[role] = (counts.roluri[role] or 0) + 1
    end
  end

  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Apply FX Chains", -1)

  log("[GATA] Apply_FX_Chains: profile " .. CONFIG.PROFILE .. ", track-uri procesate " .. counts.piste ..
    ", FX-uri adăugate " .. counts.adaugate .. ".")
  log("Roluri detectate:")
  for role, n in pairs(counts.roluri) do
    log("  " .. role .. ": " .. n)
  end
end

main()
