--[[
===============================================================================
 Setup_New_Song.lua
 -----------------------------------------------------------------------------
 Creează structura de foldere a unui cântec nou și configurează proiectul curent
 pe ea (rulezi scriptul într-un proiect nou, deschis din template):

   <RADACINA>/<AAAA-LL-ZZ_Nume cântec>/
       <Nume cântec>.rpp      <- proiectul se salvează aici
       Audio/                 <- calea de înregistrare a proiectului
       Referinte/  Versuri/  Export/
       Renders/Demo  Mix  Stems  Negative  Master   (folosite de Render_Targets.lua)

 - Doar API nativ ReaScript. NU șterge și NU suprascrie nimic: folderele existente
   sunt păstrate (se creează doar ce lipsește), iar un .rpp existent nu se rescrie.
 - Setează: calea de înregistrare (RECORD_PATH), titlul/autorul proiectului, notițele
   (doar dacă sunt goale) și folderul/numele implicit de render.
 - Dacă proiectul e deja salvat, te întreabă dacă folosești folderul lui.
===============================================================================
]]

local CONFIG = {
  RADACINA = "",                       -- gol => <home>/Documents/REAPER Demos (o poți edita și în dialog)
  SABLON_FOLDER = "{data}_{nume}",     -- {data}, {nume}, {autor}
  FORMAT_DATA = "%Y-%m-%d",            -- format os.date
  FISIER_RPP = "{nume}",               -- numele fișierului .rpp (fără extensie)
  AUTOR_IMPLICIT = "",

  -- Subfoldere create în folderul cântecului (separator „/", pe orice sistem).
  -- Păstrează „Renders/..." sincronizat cu TARGETURI din Render_Targets.lua.
  SUBFOLDERE = {
    "Audio", "Referinte", "Versuri", "Export",
    "Renders/Demo", "Renders/Mix", "Renders/Stems", "Renders/Negative", "Renders/Master",
  },

  CALE_INREGISTRARE = "Audio",         -- relativ la folderul proiectului (după salvare)
  SALVEAZA_PROIECT = true,
  SCRIE_NOTITE = true,                 -- doar dacă notițele proiectului sunt goale
  RENDER_IMPLICIT = { activ = true, folder = "Renders/Mix", pattern = "$project_MIX_$year$month$day" },
  INTREABA_DACA_E_SALVAT = true,
}

-------------------------------------------------------------------------------
-- UTILITARE
-------------------------------------------------------------------------------
local WIN = reaper.GetOS():find("Win") ~= nil

local function log(m) reaper.ShowConsoleMsg(tostring(m) .. "\n") end

local function slash(p)                  -- uniformizăm pe „/" (REAPER îl acceptă și pe Windows)
  return (tostring(p):gsub("\\", "/"):gsub("/+$", ""))
end

local function nativ(p)                  -- pentru afișare
  if WIN then return (p:gsub("/", "\\")) end
  return p
end

local function curata_nume(s)            -- scoate caracterele interzise în nume de fișiere
  s = tostring(s):gsub('[\\/:*?"<>|]', "_"):gsub("%s+", " ")
  s = s:gsub("^%s+", ""):gsub("[%s%.]+$", "")
  return s
end

local function radacina_implicita()
  local home = os.getenv("USERPROFILE") or os.getenv("HOME") or ""
  return slash(home) .. "/Documents/REAPER Demos"
end

local function subdir_exista(parinte, nume)
  local i = 0
  while true do
    local d = reaper.EnumerateSubdirectories(parinte, i)
    if not d then return false end
    if d:lower() == nume:lower() then return true end
    i = i + 1
  end
end

local function proiect_curent()          -- calea fișierului .rpp ("" dacă proiectul nu e salvat)
  local _, fn = reaper.EnumProjects(-1, "")
  return fn or ""
end

local function dir_din(fisier) return (slash(fisier):match("^(.*)/[^/]*$")) end

local function inlocuieste(sablon, v)
  return (sablon:gsub("{(%a+)}", function(k) return v[k] or "" end))
end

-------------------------------------------------------------------------------
-- DIALOG
-------------------------------------------------------------------------------
local function cere_date()
  local radacina = CONFIG.RADACINA ~= "" and slash(CONFIG.RADACINA) or radacina_implicita()
  local ok, csv = reaper.GetUserInputs("Setup cântec nou", 3,
    "Nume cântec,Autor / artist,Folder rădăcină,extrawidth=320,separator=|",
    "|" .. CONFIG.AUTOR_IMPLICIT .. "|" .. nativ(radacina))
  if not ok then return nil end
  local c = {}
  for x in (csv .. "|"):gmatch("(.-)|") do c[#c + 1] = x end
  if #c < 3 then                         -- fallback dacă separatorul custom nu e suportat
    c = {}
    for x in (csv .. ","):gmatch("(.-),") do c[#c + 1] = x end
  end
  local nume = curata_nume(c[1] or "")
  if nume == "" then
    reaper.MB("Numele cântecului lipsește.", "Setup New Song", 0)
    return nil
  end
  local rad = slash(c[3] ~= "" and c[3] or radacina)
  return { nume = nume, autor = c[2] or "", radacina = rad }
end

-------------------------------------------------------------------------------
-- PROGRAM
-------------------------------------------------------------------------------
local function main()
  local d = cere_date()
  if not d then return end

  local fn_curent = proiect_curent()
  local folder_cantec, rpp
  local salvat_deja = false

  if fn_curent ~= "" and CONFIG.INTREABA_DACA_E_SALVAT then
    local r = reaper.MB("Proiectul curent e deja salvat:\n" .. nativ(slash(fn_curent)) ..
      "\n\nDA = folosesc folderul lui (creez doar subfolderele lipsă)\n" ..
      "NU = creez folder nou și salvez proiectul acolo (fișierul vechi rămâne neatins)\nAnulare = ies",
      "Setup New Song", 3)
    if r == 2 then return end
    if r == 6 then salvat_deja = true; folder_cantec = dir_din(fn_curent) end
  end

  if not folder_cantec then
    local nume_folder = curata_nume(inlocuieste(CONFIG.SABLON_FOLDER, {
      data = os.date(CONFIG.FORMAT_DATA), nume = d.nume, autor = curata_nume(d.autor) }))
    folder_cantec = d.radacina .. "/" .. nume_folder
    if subdir_exista(d.radacina, nume_folder) then
      local r = reaper.MB("Folderul există deja:\n" .. nativ(folder_cantec) ..
        "\n\nContinui? (se completează doar ce lipsește; nu se șterge/suprascrie nimic)", "Setup New Song", 4)
      if r ~= 6 then return end
    end
  end

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  -- 1) foldere (RecursiveCreateDirectory e idempotent: nu strică ce există)
  reaper.RecursiveCreateDirectory(folder_cantec, 0)
  for _, sf in ipairs(CONFIG.SUBFOLDERE) do
    reaper.RecursiveCreateDirectory(folder_cantec .. "/" .. slash(sf), 0)
  end

  -- 2) fișierul .rpp țintă
  local nume_rpp = curata_nume(inlocuieste(CONFIG.FISIER_RPP, { nume = d.nume, autor = d.autor, data = os.date(CONFIG.FORMAT_DATA) }))
  rpp = folder_cantec .. "/" .. nume_rpp .. ".rpp"
  local va_salva = CONFIG.SALVEAZA_PROIECT and not salvat_deja
  if va_salva and reaper.file_exists(rpp) then
    log("[AVERTISMENT] " .. nativ(rpp) .. " există deja; NU îl suprascriu. Proiectul rămâne nesalvat acolo.")
    va_salva = false
  end
  local relativ = salvat_deja or va_salva   -- căile relative au sens doar dacă proiectul stă în folderul cântecului

  -- 3) configurarea proiectului
  local cale_rec = relativ and slash(CONFIG.CALE_INREGISTRARE) or (folder_cantec .. "/" .. slash(CONFIG.CALE_INREGISTRARE))
  reaper.GetSetProjectInfo_String(0, "RECORD_PATH", cale_rec, true)
  reaper.GetSetProjectInfo_String(0, "PROJECT_TITLE", d.nume, true)
  if d.autor ~= "" then reaper.GetSetProjectInfo_String(0, "PROJECT_AUTHOR", d.autor, true) end

  local R = CONFIG.RENDER_IMPLICIT
  if R.activ then
    reaper.GetSetProjectInfo_String(0, "RENDER_FILE", relativ and slash(R.folder) or (folder_cantec .. "/" .. slash(R.folder)), true)
    reaper.GetSetProjectInfo_String(0, "RENDER_PATTERN", R.pattern, true)
  end

  if CONFIG.SCRIE_NOTITE then
    local note = reaper.GetSetProjectNotes(0, false, "")
    if note == "" then
      reaper.GetSetProjectNotes(0, true, "Cântec: " .. d.nume .. "\nAutor: " .. d.autor ..
        "\nCreat: " .. os.date("%Y-%m-%d") .. "\nTonalitate: \nBPM: \n\nNotițe:\n")
    end
  end

  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Setup New Song: " .. d.nume, -1)

  -- 4) salvare (în afara blocului de undo)
  if va_salva then
    if reaper.Main_SaveProjectEx then reaper.Main_SaveProjectEx(0, rpp, 0) end
    if slash(proiect_curent()):lower() ~= rpp:lower() then
      -- fallback: dialogul „Save project as" (comanda 40022); alegi folderul afișat în consolă
      log("[INFO] Salvare automată indisponibilă; salvează manual ca:\n       " .. nativ(rpp))
      reaper.Main_OnCommand(40022, 0)
    end
  end

  log("[GATA] Cântec: " .. d.nume)
  log("       Folder:     " .. nativ(folder_cantec))
  log("       Recording:  " .. nativ(cale_rec) .. (relativ and "  (relativ la proiect)" or "  (absolut, proiect nesalvat în folder)"))
end

main()
