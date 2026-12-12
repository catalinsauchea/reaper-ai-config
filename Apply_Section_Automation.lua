--[[
===============================================================================
 Apply_Section_Automation.lua
 -----------------------------------------------------------------------------
 Automatizări discrete pe track-uri, submix-uri și retururi, pe baza regionelor.
 Folosește doar API nativ ReaScript. Pentru volum prefera envelope-ul
 "Trim Volume"; faderul de mix rămâne liber și I_AUTOMODE nu este modificat.
===============================================================================
]]

local CONFIG = {
  DRY_RUN = false,
  OVERWRITE = false,               -- true = șterge doar intervalele secțiunilor procesate
  FINAL_CHORUS_LIFT_DB = 2.5,
  FADE_OUT = false,
  DIP_BEFORE_REFRAIN_BEATS = 1,
  TWO_MEASURE_RAMP = true,

  -- Căutare ținte: exacte, apoi fragment. Denumirile sunt normalizate RO/EN.
  TARGETE = {
    drums = { "DRUMS BUS", "MUSIC SUBMIX" },
    bass = { "BASS BUS", "MUSIC SUBMIX" },
    guitars = { "GUITARS BUS", "MUSIC SUBMIX", "Gtr Lead" },
    backing = { "BACKING BUS", "VOCALS SUBMIX" },
    vocal = { "VOCAL BUS", "Lead Vox", "VOCALS SUBMIX" },
    keys = { "KEYS BUS", "MUSIC SUBMIX", "Pad" },
    winds = { "WINDS BUS", "MUSIC SUBMIX" },
    verb = { "VERB" },
    delay_long = { "DELAY LONG" },
    master = { "MASTER" },
  },

  AUTOMATION = {
    intro = {
      STEP = { backing=-1.5, keys=-1, winds=-1 },
    },
    strofa = {
      STEP = { backing=-2, keys=-1.5, winds=-1.5 },
    },
    prerefren = {
      RAMP = { keys=1.5, pad=1.5, verb=2.0 },
      DIP = { drums=-1.0, bass=-0.8, guitars=-0.8 },
    },
    refren = {
      STEP = { drums=1.5, guitars=1.0, backing=1.5, vocal=0.5 },
      FINAL_LIFT = { drums=1.0, guitars=1.0, backing=1.0, vocal=0.5 },
    },
    postrefren = {
      STEP = { backing=-0.5, drums=-0.5, guitars=-0.5 },
    },
    solo = {
      STEP = { guitars=1.5, backing=-2, vocal=-0.5 },
      THROW = { delay_long=2.0 },
    },
    bridge = {
      STEP = { drums=-2, bass=-2, guitars=-2, keys=1, verb=1.5 },
      RAMP = { drums=1.5, bass=1.0, guitars=1.5 },
    },
    outro = {
      STEP = { backing=-1.5, vocal=-1 },
      FADE_OUT = true,
    },
  },
}

local DIACRITICE = {
  ["ă"]="a", ["â"]="a", ["î"]="i", ["ș"]="s", ["ş"]="s", ["ț"]="t", ["ţ"]="t",
  ["Ă"]="a", ["Â"]="a", ["Î"]="i", ["Ș"]="S", ["Ş"]="S", ["Ț"]="T", ["Ţ"]="T",
  ["á"]="a", ["à"]="a", ["ä"]="a", ["é"]="e", ["è"]="e", ["ë"]="e",
  ["í"]="i", ["ó"]="o", ["ö"]="o", ["ú"]="u", ["ü"]="u", ["ç"]="c",
}

local function log(m)
  reaper.ShowConsoleMsg(tostring(m) .. "\n")
end

local function normalizeaza(s)
  s = tostring(s or ""):gsub(utf8.charpattern, DIACRITICE):lower()
  s = s:gsub("%d+", " ")
  s = s:gsub("[^%a%s%-]", " ")
  s = s:gsub("%-", " ")
  s = s:gsub("%s+", " ")
  return s:gsub("^%s+", ""):gsub("%s+$", "")
end

local function nume_track(tr)
  local _, n = reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", "", false)
  return n or ""
end

local function clasifica_region(nume)
  local n = normalizeaza(nume)
  if n:find("prerefren", 1, true) or n:find("pre refren", 1, true)
    or n:find("prechorus", 1, true) or n:find("pre chorus", 1, true) then
    return "prerefren"
  elseif n:find("postrefren", 1, true) or n:find("post refren", 1, true)
    or n:find("postchorus", 1, true) or n:find("post chorus", 1, true) then
    return "postrefren"
  elseif n:find("strofa", 1, true) or n:find("verse", 1, true) then
    return "strofa"
  elseif n:find("refren", 1, true) or n:find("chorus", 1, true) then
    return "refren"
  elseif n:find("intro", 1, true) then
    return "intro"
  elseif n:find("solo", 1, true) then
    return "solo"
  elseif n:find("bridge", 1, true) then
    return "bridge"
  elseif n:find("outro", 1, true) or n:find("ending", 1, true) then
    return "outro"
  end
  return nil
end

local function db_to_linear(db)
  return 10 ^ (db / 20)
end

local function envelope_scaled_value(env, db)
  local lin = db_to_linear(db)
  local mode = reaper.GetEnvelopeScalingMode and reaper.GetEnvelopeScalingMode(env) or 0
  if reaper.ScaleToEnvelopeMode then
    return reaper.ScaleToEnvelopeMode(mode, lin)
  end
  return lin
end

local function insert_point(env, t, db, shape)
  if not reaper.InsertEnvelopePoint then return false end
  local val = envelope_scaled_value(env, db)
  reaper.InsertEnvelopePoint(env, t, val, shape or 0, 0, false, true)
  return true
end

local function automode_name(tr)
  local mode = reaper.GetMediaTrackInfo_Value(tr, "I_AUTOMODE")
  if mode == 0 then return "off"
  elseif mode == 1 then return "read"
  elseif mode == 2 then return "touch"
  elseif mode == 3 then return "write"
  elseif mode == 4 then return "latch"
  end
  return tostring(mode)
end

local function cauta_track_uri(nume)
  local exact = normalizeaza(nume)
  local results = {}
  if exact == "master" and reaper.GetMasterTrack then
    local master = reaper.GetMasterTrack(0)
    if master then results[#results + 1] = master end
  end
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local n = normalizeaza(nume_track(tr))
    if n == exact then
      results[#results + 1] = tr
      break
    elseif n:find(exact, 1, true) then
      results[#results + 1] = tr
    end
  end
  return results
end

local function cauta_tinta(tinta)
  local found = {}
  local names = CONFIG.TARGETE[tinta]
  if not names then return found end
  for _, name in ipairs(names) do
    local matches = cauta_track_uri(name)
    for _, tr in ipairs(matches) do
      local duplicate = false
      for _, existing in ipairs(found) do
        if existing == tr then duplicate = true; break end
      end
      if not duplicate then found[#found + 1] = tr end
    end
  end
  return found
end

local function time_to_beats(t)
  if reaper.TimeMap2_timeToBeats then
    local beat = reaper.TimeMap2_timeToBeats(0, t)
    if type(beat) == "number" then return beat end
  end
  return nil
end

local function beats_to_time(beat)
  if reaper.TimeMap2_beatsToTime then
    local t = reaper.TimeMap2_beatsToTime(0, beat)
    if type(t) == "number" then return t end
  end
  return nil
end

local function beats_per_measure(t)
  local num, den = reaper.TimeMap_GetTimeSigAtTime(0, t)
  num = tonumber(num) or 4
  den = tonumber(den) or 4
  if num == 0 then num = 4 end
  if den == 0 then den = 4 end
  return num * 4 / den
end

local function ramp_start(t0, t1)
  if not CONFIG.TWO_MEASURE_RAMP then return t0 end
  local b1 = time_to_beats(t1)
  if not b1 then return t0 end
  local bpm = beats_per_measure(t1)
  local bs = b1 - bpm * 2
  local ts = beats_to_time(bs)
  if ts and ts > t0 then return ts end
  return t0
end

local function numara_refrene(region_type, regions, index)
  if region_type ~= "refren" then return 0 end
  local n = 0
  for i = 1, index do
    if regions[i].tip == "refren" then n = n + 1 end
  end
  return n
end

local function get_envelope(tr, create)
  if reaper.GetTrackEnvelopeByName then
    local env = reaper.GetTrackEnvelopeByName(tr, "Trim Volume", false)
    if env then return env, true end
    if create then
      env = reaper.GetTrackEnvelopeByName(tr, "Trim Volume", true)
      if env then
        log("[INFO] " .. nume_track(tr) .. ": Trim Volume creat.")
        return env, true
      end
    end
  end
  return nil, false
end

local function has_existing_points(env)
  if reaper.CountEnvelopePoints then
    return reaper.CountEnvelopePoints(env) > 0
  end
  return false
end

local function delete_section_range(env, t0, t1)
  if reaper.DeleteEnvelopePointRange then
    reaper.DeleteEnvelopePointRange(env, t0, t1)
  end
end

local function process_region_for_track(tr, env, region, index, total_refraine, is_final_refren, tinta)
  local cfg = CONFIG.AUTOMATION[region.tip]
  if not cfg then return 0 end
  local t0, t1 = region.start, region.finish
  local added = 0

  local function apply_step(tinta, db)
    if db == nil then return end
    if insert_point(env, t0, db, 1) then added = added + 1 end
    if insert_point(env, t1, 0, 1) then added = added + 1 end
  end

  local function apply_ramp(tinta, db)
    if db == nil then return end
    local rs = ramp_start(t0, t1)
    if insert_point(env, rs, 0, 0) then added = added + 1 end
    if insert_point(env, t1, db, 0) then added = added + 1 end
  end

  local function apply_dip(db)
    if db == nil then return end
    local endbeat = time_to_beats(t1)
    if not endbeat then return end
    local dipbeat = endbeat - CONFIG.DIP_BEFORE_REFRAIN_BEATS
    local diptime = beats_to_time(dipbeat)
    if diptime and diptime > t0 then
      if insert_point(env, diptime, db, 1) then added = added + 1 end
      if insert_point(env, t1, 0, 0) then added = added + 1 end
    end
  end

  local function apply_throw(db)
    if db == nil then return end
    local endbeat = time_to_beats(t1)
    if not endbeat then return end
    local before = beats_to_time(endbeat - 1)
    if before and before > t0 then
      if insert_point(env, before, db, 0) then added = added + 1 end
      if insert_point(env, t1, 0, 1) then added = added + 1 end
    end
  end

  for target, db in pairs(cfg.STEP or {}) do
    if target == tinta then
      local db_aplicat = db
      if is_final_refren and cfg.FINAL_LIFT and cfg.FINAL_LIFT[tinta] then
        db_aplicat = db + CONFIG.FINAL_CHORUS_LIFT_DB
      end
      apply_step(target, db_aplicat)
    end
  end
  for target, db in pairs(cfg.RAMP or {}) do
    if target == tinta then apply_ramp(target, db) end
  end
  for target, db in pairs(cfg.DIP or {}) do
    if target == tinta then apply_dip(db) end
  end
  for target, db in pairs(cfg.THROW or {}) do
    if target == tinta then apply_throw(db) end
  end

  if region.tip == "outro" and CONFIG.FADE_OUT and cfg.FADE_OUT then
    if insert_point(env, t0, 0, 0) then added = added + 1 end
    if insert_point(env, t1, -60, 0) then added = added + 1 end
  end

  return added
end

local function enum_regions()
  local out = {}
  local i = 0
  while true do
    local ret, isrgn, pos, finish, name = reaper.EnumProjectMarkers3(0, i)
    if ret == 0 then break end
    if isrgn then
      local tip = clasifica_region(name)
      if tip then
        out[#out + 1] = { start=pos, finish=finish, name=name, tip=tip }
      end
    end
    i = i + 1
  end
  table.sort(out, function(a, b) return a.start < b.start end)
  return out
end

local function region_applies_to_tinta(region, tinta)
  local cfg = CONFIG.AUTOMATION[region.tip]
  if not cfg then return false end
  for _, group_name in ipairs({ "STEP", "RAMP", "DIP", "THROW", "FINAL_LIFT" }) do
    local group = cfg[group_name]
    if group and group[tinta] ~= nil then return true end
  end
  if region.tip == "outro" and cfg.FADE_OUT and tinta == "master" then return true end
  return false
end

local function final_refren_region(region, regions)
  if region.tip ~= "refren" then return false end
  for i = 1, #regions do
    if regions[i].start > region.start and regions[i].tip == "refren" then return false end
  end
  return true
end

local function warn_automation_mode(tr)
  local mode = reaper.GetMediaTrackInfo_Value(tr, "I_AUTOMODE")
  if mode ~= 0 then
    log("[AVERTISMENT] " .. nume_track(tr) .. ": modul de automatizare este '" ..
      automode_name(tr) .. "'; nu este schimbat.")
  end
end

local function process_target(tinta)
  local tracks = cauta_tinta(tinta)
  if #tracks == 0 then
    local names = CONFIG.TARGETE[tinta] or {}
    log("[ȚINTĂ LIPSĂ] " .. tinta .. ": " .. table.concat(names, " / "))
    return 0
  end

  local regions = enum_regions()
  local points = 0
  for _, tr in ipairs(tracks) do
    warn_automation_mode(tr)
    local env = get_envelope(tr, not CONFIG.DRY_RUN)
    if not env then
      if CONFIG.DRY_RUN then
        for _, region in ipairs(regions) do
          if region_applies_to_tinta(region, tinta) then
            log("[DRY-RUN] " .. nume_track(tr) .. ": " .. region.tip .. " " ..
              string.format("%.3f-%.3f", region.start, region.finish))
          end
        end
      else
        log("[OMIS] " .. nume_track(tr) .. ": Trim Volume nu este disponibil; nu se scrie fallback.")
      end
    else
      if has_existing_points(env) and not CONFIG.OVERWRITE then
        log("[OMIS] " .. nume_track(tr) .. ": envelope-ul Trim Volume are deja puncte; pune OVERWRITE=true pentru a-l modifica.")
      else
        reaper.Undo_BeginBlock()
        reaper.PreventUIRefresh(1)
        for i, region in ipairs(regions) do
          if region_applies_to_tinta(region, tinta) then
            if CONFIG.OVERWRITE then delete_section_range(env, region.start, region.finish) end
            if not CONFIG.DRY_RUN then
              points = points + process_region_for_track(tr, env, region, i,
                numara_refrene(region.tip, regions, i),
                final_refren_region(region, regions),
                tinta)
            else
              log("[DRY-RUN] " .. nume_track(tr) .. ": " .. region.tip .. " " ..
                string.format("%.3f-%.3f", region.start, region.finish))
            end
          end
        end
        if not CONFIG.DRY_RUN then
          reaper.Envelope_SortPoints(env)
        end
        reaper.PreventUIRefresh(-1)
        reaper.Undo_EndBlock("Apply Section Automation", -1)
      end
    end
  end
  return points
end

local function main()
  local regions = enum_regions()
  if #regions == 0 then
    log("[AVERTISMENT] Nu am găsit regions clasificate. Verifică denumirile.")
    return
  end

  reaper.PreventUIRefresh(1)
  local total = 0

  local tinte = {}
  for tinta in pairs(CONFIG.TARGETE) do tinte[#tinte + 1] = tinta end
  table.sort(tinte)
  for _, tinta in ipairs(tinte) do
    total = total + process_target(tinta)
  end

  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()

  log("[GATA] Apply_Section_Automation: " .. #regions .. " regions clasificate, " ..
    total .. " puncte de automație procesate.")
  log("[LIMITĂ] FILTER_SWEEP nu este scris automat: conversia frecvență→normalized depinde de ReaEQ/parametru.")
end

main()
