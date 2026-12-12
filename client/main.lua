local RES = GetCurrentResourceName()
local profiles, ethn, voices, tpl = {}, {}, {}, {}
local personas, session, pttDown = {}, nil, false
DNP = DNP or {}
DNP.personas = personas

-- ---------- data ----------
CreateThread(function()
  local p = json.decode(LoadResourceFile(RES, 'data/profiler.json')) or {}
  for name, v in pairs(p) do profiles[GetHashKey(name) & 0xFFFFFFFF] = v end
  ethn   = json.decode(LoadResourceFile(RES, 'data/stemme_etnicitet.json')) or {}
  voices = json.decode(LoadResourceFile(RES, 'data/gemini_stemmer.json')) or {}
  for _, n in ipairs({ 'borger', 'politi', 'kollega', 'bande' }) do
    tpl[n] = LoadResourceFile(RES, 'prompts/' .. n .. '.txt') or ''
  end
end)

local function fill(t, v) return (t:gsub('{([%w_]+)}', function(k) return v[k] or '' end)) end
local function pick(t) return t[math.random(#t)] end

-- ---------- persona-generering ----------
local N = {
  hvid_m = { 'Jesper','Mikkel','Lars','Søren','Anders','Thomas','Henrik','Morten','Kasper','Rasmus','Peter','Niels','Jens','Michael','Frederik' },
  hvid_k = { 'Mette','Louise','Camilla','Anne','Line','Sofie','Katrine','Maria','Lone','Susanne','Julie','Pernille','Hanne','Ida','Emma' },
  and_m  = { 'Ahmed','Mohammed','Omar','Carlos','Kevin','Tariq','Daniel','Jonas','Marcus','Ali' },
  and_k  = { 'Fatima','Aisha','Maria','Sara','Nadia','Amina','Lin','Camilla','Yasmin','Sofia' },
  efter  = { 'Nielsen','Jensen','Hansen','Pedersen','Andersen','Christensen','Larsen','Sørensen','Rasmussen','Jørgensen','Petersen','Madsen','Kristensen','Olsen','Thomsen' },
  and_e  = { 'Hussein','Ali','Khan','Nguyen','Ahmed','Hassan','Rodriguez','Yilmaz','Mortensen','Abdi' },
  veje   = { 'Vestergade','Nørregade','Østergade','Søndergade','Kirkevej','Skolevej','Havnegade','Strandvejen','Parkvej','Bakkevej','Algade','Industrivej' },
  byer   = { '2100 København Ø','5000 Odense C','8000 Aarhus C','9000 Aalborg','6000 Kolding','7100 Vejle','4000 Roskilde','6700 Esbjerg','2800 Kongens Lyngby' },
}
local HUMOER = { 'rolig','neutral','lidt irriteret','nervøs','træt','glad','sur','afslappet','stresset','mistænksom' }
local SITUATION = { 'på vej hjem','på vej på arbejde','ude at gå en tur','har lidt travlt','venter på nogen','er ude at handle','har det hele dagen fri' }
local FAKTA_LOVLIG = { 'Du har ikke noget at skjule.','Du har et ganske almindeligt liv og ingenting ulovligt på dig.' }
local FAKTA_ULOVLIG = {
  'Du har en lille smule hash på dig.','Du har kørt en tur med et par øl i maven i går og er lidt bange for at blive spurgt.',
  'Du har en kniv i lommen, som du ikke må have.','Du har et par ubetalte bøder og er nervøs for politiet.',
}
local TILSTAAELSE = {
  rolig = 'Du er ærlig, når du bliver konfronteret med noget konkret, men siger ikke noget af dig selv.',
  nervoes = 'Du bliver nervøs og indrømmer ret hurtigt, når betjenten presser dig.',
  haard = 'Du nægter længe og indrømmer først, når du bliver taget på fersk gerning.',
}


-- ---------- danske tal/datoer som ord (bedre udtale) ----------
local ONES = { [0]='nul','en','to','tre','fire','fem','seks','syv','otte','ni','ti','elleve','tolv','tretten','fjorten','femten','seksten','sytten','atten','nitten' }
local TENS = { [2]='tyve',[3]='tredive',[4]='fyrre',[5]='halvtreds',[6]='tres',[7]='halvfjerds',[8]='firs',[9]='halvfems' }
local function below100(n)
  if n < 20 then return ONES[n] end
  local t, o = n // 10, n % 10
  if o == 0 then return TENS[t] end
  return ONES[o] .. 'og' .. TENS[t]
end
local function tal(n)
  if n < 100 then return below100(n) end
  if n < 1000 then
    local h, r = n // 100, n % 100
    local s = (h == 1 and 'et' or ONES[h]) .. ' hundrede'
    if r > 0 then s = s .. ' og ' .. below100(r) end
    return s
  end
  local th, r = n // 1000, n % 1000
  local s = (th == 1 and 'et' or ONES[th]) .. ' tusind'
  if r > 0 then s = s .. (r < 100 and ' og ' or ' ') .. tal(r) end
  return s
end
local function aar(y)
  if y >= 2000 then return tal(y) end
  local h, r = y // 100, y % 100
  local s = below100(h) .. ' hundrede'
  if r > 0 then s = s .. ' og ' .. below100(r) end
  return s
end
local ORD = { 'første','anden','tredje','fjerde','femte','sjette','syvende','ottende','niende','tiende','ellevte','tolvte','trettende','fjortende','femtende','sekstende','syttende','attende','nittende','tyvende','enogtyvende','toogtyvende','treogtyvende','fireogtyvende','femogtyvende','seksogtyvende','syvogtyvende','otteogtyvende' }
local MDR = { 'januar','februar','marts','april','maj','juni','juli','august','september','oktober','november','december' }

local function makePersona(ped)
  if personas[ped] then return personas[ped] end
  do  -- bande-NPC'er spawnet af en anden spiller: persona ligger på entitetens statebag
    local ok, raw = pcall(function() return Entity(ped).state['dnp:persona'] end)
    if ok and raw then
      local ok2, t = pcall(json.decode, raw)
      if ok2 and type(t) == 'table' then t.model = GetEntityModel(ped); t.events = {}; personas[ped] = t; return t end
    end
  end
  local prof = profiles[GetEntityModel(ped) & 0xFFFFFFFF]
  local male = prof and prof.koen == 'mand' or (not prof and IsPedMale(ped))
  local grp  = prof and prof.aldersgruppe or pick({ 'ung','midaldrende','ældre' })
  local alder = prof and (prof.alder + math.random(-3, 3)) or math.random(18, 70)
  local et = prof and prof.etnicitet or 'hvid'
  if et == 'varierer' or not prof then
    local ok, h = pcall(GetAmbientVoiceNameHash, ped)
    et = (ok and ethn[tostring(h < 0 and h + 4294967296 or h)]) or 'hvid'
  end
  local navn
  if Config.DanskeNavne then
    local fn = (et == 'hvid') and (male and N.hvid_m or N.hvid_k) or (male and N.and_m or N.and_k)
    navn = pick(fn) .. ' ' .. pick(et == 'hvid' and N.efter or (math.random() < .5 and N.and_e or N.efter))
  else navn = 'Ukendt' end

  -- stemme
  local cand = {}
  for vn, v in pairs(voices) do
    if v.koen == (male and 'mand' or 'kvinde') then
      for _, a in ipairs(v.alder) do if a == grp then cand[#cand + 1] = { vn, v.klang } break end end
    end
  end
  table.sort(cand, function(a, b) return a[1] < b[1] end)
  local v = #cand > 0 and cand[math.random(#cand)] or { 'Kore', 'fast' }

  local humoer = pick(HUMOER)
  local nerv = humoer == 'nervøs' or humoer == 'stresset'
  local skjuler = math.random() < 0.25
  local dd, mm, yy = math.random(1, 28), math.random(1, 12), Config.Aar - alder
  local vej, hus, by = pick(N.veje), math.random(1, 80), pick(N.byer)
  local bynavn = by:match('%d+ (.+)'):gsub(' %u$', ''):gsub(' Ø$', '')
  local per = {
    navn = navn, alder = alder,
    fdato = ('%02d.%02d.%d'):format(dd, mm, yy),
    fdatoTale = ('den %s %s %s'):format(ORD[dd], MDR[mm], aar(yy)),
    adresse = vej .. ' ' .. hus .. ', ' .. by,
    adresseTale = vej .. ' ' .. (hus == 1 and 'et' or tal(hus)) .. ', ' .. bynavn,
    type = prof and prof.type or 'En helt almindelig dansker.',
    humoer = humoer, situation = pick(SITUATION),
    fakta = skjuler and pick(FAKTA_ULOVLIG) or pick(FAKTA_LOVLIG),
    tilstaaelse = skjuler and TILSTAAELSE.haard or (nerv and TILSTAAELSE.nervoes or TILSTAAELSE.rolig),
    stemmeNavn = v[1], stemme = ('Du har en %s %sstemme.'):format(v[2], male and 'mande' or 'kvinde'),
    koen = male and 'mand' or 'kvinde', model = GetEntityModel(ped),
    events = {},
  }
  personas[ped] = per
  return per
end

local function laengde()
  if Config.Snakkesalighed == 'Kort' then
    return 'LÆNGDE: Svar kort - typisk én eller to korte sætninger. Betjenten/den fremmede styrer samtalen.'
  end
  return 'LÆNGDE: Svar naturligt - ofte to-tre sætninger, men aldrig lange monologer.'
end

local function omgivelser(ped)
  local s = {}
  local h = GetClockHours()
  s[#s + 1] = (h >= 6 and h < 22) and 'Det er dag/aften.' or 'Det er nat.'
  if IsPedInAnyVehicle(ped, false) then s[#s + 1] = 'Du sidder i en bil.' end
  return 'OMGIVELSER: ' .. table.concat(s, ' ')
end

local function erKollega(ped)
  local g = GetPedRelationshipGroupHash(ped)
  return g == GetHashKey('COP') or g == GetHashKey('MEDIC') or g == GetHashKey('FIREMAN') or g == GetHashKey('SECURITY_GUARD')
end

local KOLLEGA_HANDLINGER = '- foelg_mig, staa_stille, gaa_vaek, haender_op, haender_ned.'
local ALLE_HANDLINGER = { 'foelg_mig','staa_stille','haender_op','haender_ned','laeg_dig_ned','stig_ud','stig_ind','smid_vaaben','gaa_vaek','giv_id','giv_koerekort','sluk_motor','rul_vindue_ned','bliv_i_bilen','vend_dig_om','saet_dig_ned','ring_efter_nogen' }

local UDTALE = [[UDTALE (meget vigtigt): Tal dansk som en indfødt dansker med naturlig rigsdansk udtale - aldrig med svensk, norsk, tysk eller engelsk accent. Brug stød og danske reducerede endelser, og tal i et almindeligt, afslappet tempo uden at trække ordene ud. Skriv og sig altid tal, datoer, klokkeslæt og forkortelser som ord, præcis som de udtales på dansk (fx "tolv", "den femte marts"). Brug ingen engelske ord. INDDATA: Det du hører, er dansk tale fra en spiller i et computerspil, nogle gange med lidt baggrundsstøj. Forstå det som almindeligt dansk, og lyt efter hele udsagnet, før du svarer. Er noget virkelig uklart, så reager som en person der ikke hørte det ordentligt - find ikke på, at personen sagde noget andet. Oplysninger om navn, fødselsdato og adresse herunder er allerede skrevet, som de udtales - sig dem præcis sådan.

]]

local function buildPrompt(ped)
  local p = makePersona(ped)
  local vars = {
    navn = p.navn, alder = p.alder, fdato = p.fdatoTale, adresse = p.adresseTale, type = p.type,
    humoer = p.humoer, situation = p.situation, omgivelser = omgivelser(ped),
    fakta = p.fakta, tilstaaelse = p.tilstaaelse, laengde = laengde(), stemme = p.stemme,
    hukommelse = DNP.memoryText and DNP.memoryText(ped) or 'Der er ikke sket noget særligt endnu.',
    ekstra_handlinger = '',
  }
  if erKollega(ped) then
    vars.rolle = 'kollega (politi/redning/sikkerhed)'
    vars.rollesprog = 'Du taler kort og professionelt, som en kollega på en opgave.'
    vars.handlinger = KOLLEGA_HANDLINGER
    return UDTALE .. fill(tpl.kollega, vars), p
  end
  local politi = Config.ErBetjent()
  if p.bande then
    vars.bande, vars.rang, vars.rivaler, vars.kolleger = p.bande, p.rang or 'medlem', p.rivaler or 'andre bander', p.kolleger or 'nogle andre fra bandens kerne'
    vars.rollehint = politi and 'Personen du taler med er politibetjent - det kan du se.' or 'Du ved ikke på forhånd, hvem personen er eller hvilken bande vedkommende hører til.'
    return UDTALE .. fill(tpl.bande, vars), p
  end
  return UDTALE .. fill(politi and tpl.politi or tpl.borger, vars), p
end

-- ---------- find NPC ----------
local function findPed()
  local me = PlayerPedId()
  local mc, fwd = GetEntityCoords(me), GetEntityForwardVector(me)
  local best, bestScore
  for _, ped in ipairs(GetGamePool('CPed')) do
    if ped ~= me and not IsPedAPlayer(ped) and not IsEntityDead(ped) and not IsPedInAnyHeli(ped) and not IsPedInCombat(ped, 0) then
      local d = #(GetEntityCoords(ped) - mc)
      if d <= Config.MaxAfstand then
        local dir = (GetEntityCoords(ped) - mc) / math.max(d, 0.01)
        local score = d - (fwd.x * dir.x + fwd.y * dir.y) * 2.0
        if not bestScore or score < bestScore then best, bestScore = ped, score end
      end
    end
  end
  return best
end

-- ---------- NUI ----------
local function nui(t) SendNUIMessage(t) end

local EKSTRA_BANDE = { 'traek_vaaben', 'angrib', 'flygt', 'tilkald_bande' }
local function toolsFor(p)
  local t = {}
  if Config.Kommandoer then for _, x in ipairs(ALLE_HANDLINGER) do t[#t + 1] = x end else t = { 'gaa_vaek' } end
  if p.bande then for _, x in ipairs(EKSTRA_BANDE) do t[#t + 1] = x end end
  return t
end

local function startSession(ped)
  local prompt, p = buildPrompt(ped)
  session = { ped = ped, lastVeh = GetVehiclePedIsIn(ped, false), persona = p, mode = 'idle' }
  local sess = session
  SetEntityAsMissionEntity(ped, true, true)
  SetBlockingOfNonTemporaryEvents(ped, true)
  SetPedKeepTask(ped, true)
  SetPedFleeAttributes(ped, 0, false)
  SetPedCanRagdoll(ped, true)
  if IsPedInAnyVehicle(ped, false) then
    local v = GetVehiclePedIsIn(ped, false)
    BringVehicleToHalt(v, 5.0, 3, false)
  else
    ClearPedTasks(ped)
    TaskStandStill(ped, -1)
    CreateThread(function()
      Wait(150)
      TaskTurnPedToFaceEntity(ped, PlayerPedId(), 1500)
      Wait(1700)
      if session == sess and sess.mode == 'idle' and DoesEntityExist(ped) then TaskStandStill(ped, -1) end
    end)
  end
  nui({
    type = 'start',
    key = GetConvar('dansknpc_gemini_key', Config.GeminiNoegle),
    model = Config.Model, reserve = Config.ReserveModel,
    prompt = prompt, voice = p.stemmeNavn, volume = Config.Lydstyrke, manual = Config.ManuelAktivitet ~= false,
    subtitles = Config.VisUndertekster, heard = Config.VisHvadDuSagde,
    tools = toolsFor(p),
    name = p.navn,
  })
end

local function stopSession()
  if not session then return end
  nui({ type = 'stop' })
  if DoesEntityExist(session.ped) then
    SetBlockingOfNonTemporaryEvents(session.ped, false)
    SetEntityAsNoLongerNeeded(session.ped)
  end
  session = nil
end

RegisterKeyMapping('+dansknpc_tale', 'DanskNPC+: Tal med person', 'keyboard', Config.TaleTast)
RegisterCommand('+dansknpc_tale', function()
  pttDown = true
  if not session or not DoesEntityExist(session.ped) then
    local ped = findPed()
    if not ped then return end
    startSession(ped)
  end
  nui({ type = 'ptt', down = true })
end, false)
RegisterCommand('-dansknpc_tale', function()
  pttDown = false
  nui({ type = 'ptt', down = false })
end, false)

-- ---------- handlinger ----------
local function loadAnim(d) RequestAnimDict(d) local t = 0 while not HasAnimDictLoaded(d) and t < 100 do Wait(20) t = t + 1 end end

local function doAction(kind)
  if not session then return end
  local ped, me = session.ped, PlayerPedId()
  if not DoesEntityExist(ped) then return end
  local veh = GetVehiclePedIsIn(ped, false)
  if veh ~= 0 then session.lastVeh = veh end
  local MODE = { foelg_mig='follow', haender_op='handsup', laeg_dig_ned='prone', saet_dig_ned='sit', ring_efter_nogen='scenario', stig_ind='enter', gaa_vaek='leaving', traek_vaaben='aim', angrib='combat', flygt='flee', tilkald_bande='call' }
  if MODE[kind] then session.mode = MODE[kind]
  elseif kind == 'staa_stille' or kind == 'haender_ned' or kind == 'bliv_i_bilen' or kind == 'stig_ud' then session.mode = 'idle' end
  if kind == 'foelg_mig' then
    ClearPedTasks(ped); TaskFollowToOffsetOfEntity(ped, me, 0.0, -1.5, 0.0, 1.5, -1, 2.0, true)
  elseif kind == 'staa_stille' then
    ClearPedTasks(ped); TaskStandStill(ped, -1)
  elseif kind == 'haender_op' then
    ClearPedTasks(ped); TaskHandsUp(ped, -1, me, -1, true)
  elseif kind == 'haender_ned' then
    ClearPedTasks(ped); TaskStandStill(ped, -1)
  elseif kind == 'laeg_dig_ned' then
    ClearPedTasks(ped); loadAnim('random@arrests@busted')
    TaskPlayAnim(ped, 'random@arrests@busted', 'idle_a', 8.0, -8.0, -1, 1, 0, false, false, false)
  elseif kind == 'stig_ud' then
    if veh ~= 0 then TaskLeaveVehicle(ped, veh, 0) end
  elseif kind == 'stig_ind' then
    if session.lastVeh and session.lastVeh ~= 0 then TaskEnterVehicle(ped, session.lastVeh, -1, -1, 1.0, 1, 0) end
  elseif kind == 'smid_vaaben' then
    local ok, w = GetCurrentPedWeapon(ped, true)
    if ok and w ~= GetHashKey('WEAPON_UNARMED') then SetPedDropsInventoryWeapon(ped, w, 0.0, 0.5, 0.0, -1) end
  elseif kind == 'giv_id' or kind == 'giv_koerekort' then
    local p = session.persona
    TriggerEvent('dansknpc:visId', { type = kind, navn = p.navn, fdato = p.fdato, adresse = p.adresse })
    TriggerEvent('chat:addMessage', { args = { kind == 'giv_id' and 'ID-kort' or 'Kørekort',
      ('%s - født %s - %s'):format(p.navn, p.fdato, p.adresse) } })
  elseif kind == 'sluk_motor' then
    if veh ~= 0 then SetVehicleEngineOn(veh, false, true, true) end
  elseif kind == 'rul_vindue_ned' then
    if veh ~= 0 then RollDownWindow(veh, 0) end
  elseif kind == 'bliv_i_bilen' then
    ClearPedTasks(ped); TaskStandStill(ped, -1)
  elseif kind == 'vend_dig_om' then
    SetEntityHeading(ped, GetEntityHeading(me))
  elseif kind == 'saet_dig_ned' then
    TaskStartScenarioInPlace(ped, 'PROP_HUMAN_SEAT_BENCH', 0, true)
  elseif kind == 'ring_efter_nogen' then
    TaskStartScenarioInPlace(ped, 'WORLD_HUMAN_STAND_MOBILE', 0, true)
  elseif kind == 'traek_vaaben' then
    ClearPedTasks(ped)
    local w = GetBestPedWeapon(ped, false)
    if w == GetHashKey('WEAPON_UNARMED') then w = GetHashKey('WEAPON_PISTOL'); GiveWeaponToPed(ped, w, 120, false, true) end
    SetCurrentPedWeapon(ped, w, true)
    TaskAimGunAtEntity(ped, me, -1, false)
  elseif kind == 'angrib' then
    ClearPedTasks(ped)
    local w = GetBestPedWeapon(ped, false)
    if w == GetHashKey('WEAPON_UNARMED') then w = GetHashKey('WEAPON_PISTOL'); GiveWeaponToPed(ped, w, 120, false, true) end
    SetCurrentPedWeapon(ped, w, true)
    SetBlockingOfNonTemporaryEvents(ped, false)
    TaskCombatPed(ped, me, 0, 16)
  elseif kind == 'flygt' then
    SetBlockingOfNonTemporaryEvents(ped, false)
    TaskSmartFleePed(ped, me, 120.0, -1, false, false)
  elseif kind == 'tilkald_bande' then
    local okg, gang = pcall(function() return Entity(ped).state['dnp:gang'] end)
    if okg and gang then
      local pc = GetEntityCoords(ped)
      for _, o in ipairs(GetGamePool('CPed')) do
        if o ~= ped and not IsEntityDead(o) and #(GetEntityCoords(o) - pc) < 150.0 then
          local ok2, g2 = pcall(function() return Entity(o).state['dnp:gang'] end)
          if ok2 and g2 == gang then TaskGoToEntity(o, ped, -1, 5.0, 3.0, 1073741824, 0) end
        end
      end
    end
  elseif kind == 'gaa_vaek' then
    local s = session
    SetTimeout(5000, function()
      if DoesEntityExist(s.ped) then
        SetBlockingOfNonTemporaryEvents(s.ped, false)
        if GetVehiclePedIsIn(s.ped, false) ~= 0 then TaskVehicleDriveWander(s.ped, GetVehiclePedIsIn(s.ped, false), 20.0, 786603)
        else TaskWanderStandard(s.ped, 10.0, 10) end
      end
      if session == s then stopSession() end
    end)
  end
end

RegisterNUICallback('action', function(d, cb) if Config.Kommandoer or d.type == 'gaa_vaek' or (session and session.persona.bande) then doAction(d.type) end cb('ok') end)
RegisterNUICallback('ready', function(_, cb) cb({}) end)

-- ---------- narrator / overvågning ----------
local aimed, lastDmg = false, 0
CreateThread(function()
  while true do
    Wait(300)
    if session and DoesEntityExist(session.ped) then
      local ped, me = session.ped, PlayerPedId()
      if #(GetEntityCoords(ped) - GetEntityCoords(me)) > Config.MaxAfstand * 3 or IsEntityDead(ped) then
        stopSession()
      else
        if session.mode == 'idle' then
          local inVeh = GetVehiclePedIsIn(ped, false)
          if inVeh ~= 0 then
            if GetEntitySpeed(inVeh) > 0.5 then BringVehicleToHalt(inVeh, 5.0, 2, false) end
          elseif IsPedWalking(ped) or IsPedRunning(ped) or IsPedSprinting(ped) then
            TaskStandStill(ped, -1)
          end
        end
        local _, tgt = GetEntityPlayerIsFreeAimingAt(PlayerId())
        local nowAimed = IsPlayerFreeAiming(PlayerId()) and tgt == ped
        if nowAimed and not aimed then
          nui({ type = 'narrator', text = '[Fortæller] Personen peger et våben mod dig.' })
        end
        aimed = nowAimed
        if HasEntityBeenDamagedByEntity(ped, me, true) and GetGameTimer() - lastDmg > 3000 then
          lastDmg = GetGameTimer(); ClearEntityLastDamageEntity(ped)
          nui({ type = 'narrator', text = '[Fortæller] Personen slår eller skader dig.' })
        end
      end
    end
  end
end)

AddEventHandler('onResourceStop', function(r) if r == RES then stopSession() end end)

-- eksport til memory.lua / rp.lua
DNP.makePersona = makePersona
DNP.pick = pick
DNP.session = function() return session end
DNP.nui = nui
