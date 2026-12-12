--[[
===============================================================================
 Render_Targets.lua
 -----------------------------------------------------------------------------
 Schimbă rapid destinația și numele fișierelor de render: Demo, Mix, Stems,
 Negative, Master. Setează în proiect: folderul de render, șablonul numelui,
 sursa (master / stems), limitele (proiect / selecție / regions) și, opțional,
 formatul. Nu pornește render-ul (poate deschide dialogul, vezi CONFIG).

 Moduri de alegere a țintei:
   1) Meniu popup la mouse (INTERFATA = "meniu").
   2) Dialog text (INTERFATA = "dialog").
   3) Țintă directă din numele scriptului: copiază fișierul ca
      „Render_Targets_Demo.lua", „Render_Targets_Stems.lua" etc. și
      înregistrează fiecare copie ca acțiune (le poți pune pe toolbar/taste).

 - Doar API nativ ReaScript (gfx.showmenu e API nativ, nu ReaImGui).
 - Fiecare țintă își ÎNCEARCĂ formatul/sample rate/canalele: la schimbarea țintei,
   setările curente se memorează pentru ținta părăsită (ProjExtState) și se
   restabilesc la revenire. Prima dată folosește `format` din CONFIG (dacă e setat)
   sau rămâne formatul curent.
 - „Negative": mută (mute) track-urile din `mute` și ține minte DOAR ce a mutat el;
   la schimbarea țintei le dă înapoi unmute (nu atinge ce erai tu mutat).
===============================================================================
]]

local CONFIG = {
  INTERFATA = "meniu",                 -- "meniu" | "dialog"
  CALE_RELATIVA = true,                -- true: „Renders/Demo" (relativ la proiect); false: cale absolută
  DESCHIDE_DIALOG_RENDER = false,      -- true: deschide „File: Render project to disk..." după setare
  EXTSTATE = "DemoTemplate_Render",

  -- Tokeni: $project $track $region $year $month $day $hour $minute $second $bpm ... (vezi dialogul Render)
  -- sursa:  "master" | "master_stems" | "stems" | "selected_via_master"
  -- limite: "proiect" | "selectie" | "regiuni" | "regiuni_selectate"   (nil = nu schimbă)
  -- format: cod de 4 caractere pentru setări implicite ("evaw" = WAV, "l3pm" = MP3, "calf" = FLAC) sau base64; nil = nu schimbă
  -- srate / canale: nil = nu schimbă (srate 0 = ca proiectul)
  -- selecteaza_bus = true: selectează bus-urile de top (pentru Stems)
  -- mute: lista de track-uri (nume exact) puse pe mute cât timp ținta e activă
  TARGETURI = {
    { id = "demo",     eticheta = "Demo",     folder = "Renders/Demo",     pattern = "$project_DEMO_$year$month$day_$hour$minute",
      sursa = "master", limite = "proiect" },
    { id = "mix",      eticheta = "Mix",      folder = "Renders/Mix",      pattern = "$project_MIX_$year$month$day_$hour$minute",
      sursa = "master", limite = "proiect" },
    { id = "stems",    eticheta = "Stems",    folder = "Renders/Stems",    pattern = "$project_$track",
      sursa = "stems", limite = "proiect", selecteaza_bus = true },
    { id = "negative", eticheta = "Negative", folder = "Renders/Negative", pattern = "$project_NEGATIV_$year$month$day",
      sursa = "master", limite = "proiect", mute = { "VOCAL BUS" } },
    { id = "master",   eticheta = "Master",   folder = "Renders/Master",   pattern = "$project_MASTER_$year$month$day",
      sursa = "master", limite = "proiect" },
  },

  -- Bus-uri de top care NU intră în selecția pentru Stems (fragment din nume, fără diacritice, litere mici)
  STEMS_EXCLUDE = { "metronome", "fx" },
}

-------------------------------------------------------------------------------
-- UTILITARE
-------------------------------------------------------------------------------
local function log(m) reaper.ShowConsoleMsg(tostring(m) .. "\n") end
local function slash(p) return (tostring(p):gsub("\\", "/"):gsub("/+$", "")) end

local DIACRITICE = {
  ["ă"] = "a", ["â"] = "a", ["î"] = "i", ["ș"] = "s", ["ş"] = "s", ["ț"] = "t", ["ţ"] = "t",
  ["Ă"] = "a", ["Â"] = "a", ["Î"] = "i", ["Ș"] = "s", ["Ş"] = "s", ["Ț"] = "t", ["Ţ"] = "t",
}
local function normalizeaza(s) return (tostring(s):gsub(utf8.charpattern, DIACRITICE):lower()) end

local function nume_track(tr)
  local _, n = reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", "", false)
  return n
end

local function proiect_dir()
  local _, fn = reaper.EnumProjects(-1, "")
  if not fn or fn == "" then return nil end
  return slash(fn):match("^(.*)/[^/]*$")
end

local function ext_get(cheie)
  local ret, v = reaper.GetProjExtState(0, CONFIG.EXTSTATE, cheie)
  if ret > 0 and v ~= "" then return v end
  return nil
end
local function ext_set(cheie, v) reaper.SetProjExtState(0, CONFIG.EXTSTATE, cheie, v or "") end   -- "" șterge cheia

local function track_dupa_guid(g)
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    if reaper.GetTrackGUID(tr) == g then return tr end
  end
end

-------------------------------------------------------------------------------
-- MUTE (pentru „Negative")
-------------------------------------------------------------------------------
local function restabileste_mute()
  local v = ext_get("mute_guids")
  if not v then return 0 end
  local n = 0
  for g in v:gmatch("[^;]+") do
    local tr = track_dupa_guid(g)
    if tr then reaper.SetMediaTrackInfo_Value(tr, "B_MUTE", 0); n = n + 1 end
  end
  ext_set("mute_guids", "")
  return n
end

local function aplica_mute(lista)
  local guids = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    for _, nm in ipairs(lista) do
      if normalizeaza(nume_track(tr)) == normalizeaza(nm)
         and reaper.GetMediaTrackInfo_Value(tr, "B_MUTE") == 0 then     -- doar ce nu era deja mutat
        reaper.SetMediaTrackInfo_Value(tr, "B_MUTE", 1)
        guids[#guids + 1] = reaper.GetTrackGUID(tr)
      end
    end
  end
  ext_set("mute_guids", table.concat(guids, ";"))
  return #guids
end

-------------------------------------------------------------------------------
-- SELECȚIE BUS-URI (pentru Stems)
-------------------------------------------------------------------------------
local function selecteaza_bus_uri()
  for i = 0, reaper.CountTracks(0) - 1 do
    reaper.SetTrackSelected(reaper.GetTrack(0, i), false)
  end
  local n = 0
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    if not reaper.GetParentTrack(tr) and reaper.GetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH") == 1 then
      local nm, exclus = normalizeaza(nume_track(tr)), false
      for _, ex in ipairs(CONFIG.STEMS_EXCLUDE) do
        if nm:find(ex, 1, true) then exclus = true; break end
      end
      if not exclus then reaper.SetTrackSelected(tr, true); n = n + 1 end
    end
  end
  return n
end

-------------------------------------------------------------------------------
-- FORMAT / SAMPLE RATE / CANALE: memorare per țintă
-------------------------------------------------------------------------------
local function salveaza_setari(id)
  local _, fmt = reaper.GetSetProjectInfo_String(0, "RENDER_FORMAT", "", false)
  if fmt and fmt ~= "" then ext_set("fmt_" .. id, fmt) end
  ext_set("sr_" .. id, tostring(math.floor(reaper.GetSetProjectInfo(0, "RENDER_SRATE", 0, false))))
  ext_set("ch_" .. id, tostring(math.floor(reaper.GetSetProjectInfo(0, "RENDER_CHANNELS", 0, false))))
end

local function restabileste_setari(t)
  local fmt = ext_get("fmt_" .. t.id) or t.format
  if fmt then reaper.GetSetProjectInfo_String(0, "RENDER_FORMAT", fmt, true) end
  local sr = tonumber(ext_get("sr_" .. t.id)) or t.srate
  if sr then reaper.GetSetProjectInfo(0, "RENDER_SRATE", sr, true) end
  local ch = tonumber(ext_get("ch_" .. t.id)) or t.canale
  if ch and ch > 0 then reaper.GetSetProjectInfo(0, "RENDER_CHANNELS", ch, true) end
end

-------------------------------------------------------------------------------
-- APLICAREA UNEI ȚINTE
-------------------------------------------------------------------------------
-- RENDER_SETTINGS: &3 = 0 master, 1 master+stems, 2 stems; &8 matrice; &128 selected tracks via master
local SURSE = { master = 0, master_stems = 1, stems = 2, selected_via_master = 128 }
local MASCA_SURSA = 3 | 8 | 32 | 64 | 128
-- RENDER_BOUNDSFLAG: 1 = proiect întreg, 2 = selecție de timp, 3 = toate regions, 5 = regions selectate
local LIMITE = { proiect = 1, selectie = 2, regiuni = 3, regiuni_selectate = 5 }

local function aplica(t)
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  -- părăsim ținta activă: salvăm setările ei și dăm unmute la ce a mutat „Negative"
  local activ = ext_get("activ")
  if activ then salveaza_setari(activ) end
  restabileste_mute()

  -- folder
  local dir = proiect_dir()
  local folder = slash(t.folder)
  if dir then
    reaper.RecursiveCreateDirectory(dir .. "/" .. folder, 0)
  else
    log("[AVERTISMENT] Proiectul nu e salvat: folosesc calea relativă '" .. folder .. "' (se rezolvă după salvare). Rulează Setup_New_Song.lua.")
  end
  local cale = (CONFIG.CALE_RELATIVA or not dir) and folder or (dir .. "/" .. folder)
  reaper.GetSetProjectInfo_String(0, "RENDER_FILE", cale, true)
  reaper.GetSetProjectInfo_String(0, "RENDER_PATTERN", t.pattern, true)

  -- sursă + limite
  if t.sursa and SURSE[t.sursa] then
    local cur = math.floor(reaper.GetSetProjectInfo(0, "RENDER_SETTINGS", 0, false))
    reaper.GetSetProjectInfo(0, "RENDER_SETTINGS", (cur & ~MASCA_SURSA) | SURSE[t.sursa], true)
  end
  if t.limite and LIMITE[t.limite] then
    reaper.GetSetProjectInfo(0, "RENDER_BOUNDSFLAG", LIMITE[t.limite], true)
  end

  restabileste_setari(t)

  -- acțiuni specifice
  local info = ""
  if t.selecteaza_bus then info = info .. " | bus-uri selectate: " .. selecteaza_bus_uri() end
  if t.mute then info = info .. " | track-uri mutate: " .. aplica_mute(t.mute) end

  ext_set("activ", t.id)
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Render target: " .. t.eticheta, -1)

  log("[Render] " .. t.eticheta .. " -> " .. cale .. "  (" .. t.pattern .. ")" .. info)
  reaper.Help_Set("Render target: " .. t.eticheta, false)
  if CONFIG.DESCHIDE_DIALOG_RENDER then reaper.Main_OnCommand(40015, 0) end   -- File: Render project to disk...
end

-------------------------------------------------------------------------------
-- ALEGEREA ȚINTEI
-------------------------------------------------------------------------------
local function din_numele_scriptului()
  local _, fn = reaper.get_action_context()
  local sufix = fn and fn:match("Render_Targets_([^/\\]+)%.lua$")
  if not sufix then return nil end
  sufix = normalizeaza(sufix)
  for _, t in ipairs(CONFIG.TARGETURI) do
    if sufix == normalizeaza(t.id) or sufix == normalizeaza(t.eticheta) then return t end
  end
end

local function meniu(items)                -- popup nativ (gfx.showmenu) la poziția mouse-ului
  local x, y = reaper.GetMousePosition()
  if gfx.init("Render Targets", 0, 0, 0, x, y) == 0 then return nil end
  if gfx.screentoclient then gfx.x, gfx.y = gfx.screentoclient(x, y) else gfx.x, gfx.y = 0, 0 end
  local ales = gfx.showmenu(table.concat(items, "|"))
  gfx.quit()
  return ales
end

local function alege_cu_meniu()
  local activ = ext_get("activ")
  local items = {}
  for _, t in ipairs(CONFIG.TARGETURI) do
    items[#items + 1] = (t.id == activ and "!" or "") .. t.eticheta
  end
  items[#items + 1] = "Deschide dialogul Render"
  items[#items + 1] = "Restabilește mute-urile (Negative)"
  local ales = meniu(items)
  if not ales or ales == 0 then return nil end
  local n = #CONFIG.TARGETURI
  if ales <= n then return CONFIG.TARGETURI[ales] end
  if ales == n + 1 then reaper.Main_OnCommand(40015, 0)
  else
    reaper.Undo_BeginBlock()
    local k = restabileste_mute()
    reaper.Undo_EndBlock("Restabilește mute Negative", 1)
    log("[Render] Unmute: " .. k .. " track-uri.")
  end
  return nil
end

local function alege_cu_dialog()
  local nume = {}
  for _, t in ipairs(CONFIG.TARGETURI) do nume[#nume + 1] = t.id end
  local ok, v = reaper.GetUserInputs("Render target", 1, "Țintă (" .. table.concat(nume, "/") .. "),extrawidth=120", ext_get("activ") or nume[1])
  if not ok then return nil end
  v = normalizeaza(v):gsub("%s", "")
  for _, t in ipairs(CONFIG.TARGETURI) do
    if v == normalizeaza(t.id) or v == normalizeaza(t.eticheta) then return t end
  end
  reaper.MB("Țintă necunoscută: " .. v, "Render Targets", 0)
end

local function main()
  local t = din_numele_scriptului()
  if not t then
    if CONFIG.INTERFATA == "dialog" then t = alege_cu_dialog()
    else
      t = alege_cu_meniu()
    end
  end
  if t then aplica(t) end
end

main()
