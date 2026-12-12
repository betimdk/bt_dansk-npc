local RES = GetCurrentResourceName()
math.randomseed(os.time())

local D = { roster = {}, gangs = {}, nextId = 1 }
local dirty, active, scenarios, scen, sidN, lastReport = false, {}, {}, 0, 0, 0
local keyCache = {}

local function pick(t) return t[math.random(#t)] end
local function copy(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == 'table' and copy(v) or v end return o end

-- ---------- gem / indlæs ----------
local function load()
  local raw = LoadResourceFile(RES, 'data/rp_save.json')
  if raw and #raw > 2 then
    local ok, t = pcall(json.decode, raw)
    if ok and type(t) == 'table' then D = t end
  end
  D.roster, D.gangs, D.nextId = D.roster or {}, D.gangs or {}, D.nextId or 1
end
local function save() SaveResourceFile(RES, 'data/rp_save.json', json.encode(D), -1) end
CreateThread(function() while true do Wait(5000) if dirty then dirty = false save() end end end)
AddEventHandler('onResourceStop', function(r) if r == RES and dirty then save() end end)

-- ---------- spiller-nøgle (til at huske hvem der gjorde hvad) ----------
local function keyOf(src)
  if keyCache[src] then return keyCache[src] end
  local id = GetPlayerIdentifierByType(src, 'license') or ('src' .. src)
  local h = 0
  for i = 1, #id do h = (h * 31 + id:byte(i)) % 2147483647 end
  keyCache[src] = 'p' .. h
  return keyCache[src]
end
RegisterNetEvent('dansknpc:minNoegle', function() TriggerClientEvent('dansknpc:noegle', source, keyOf(source)) end)
AddEventHandler('playerDropped', function() keyCache[source] = nil end)

-- ---------- bander og roster ----------
local function addMember(gang)
  local g = D.gangs[gang]; if not g then return end
  local id = 'n' .. D.nextId; D.nextId = D.nextId + 1
  local count = 0 for _, m in pairs(D.roster) do if m.gang == gang then count = count + 1 end end
  D.roster[id] = { id = id, gang = gang, model = pick(g.modeller), rank = count == 0 and 'leder' or (count == 1 and 'næstkommanderende' or 'soldat') }
  dirty = true
end

local function ensureRoster()
  for name in pairs(D.gangs) do
    local count = 0 for _, m in pairs(D.roster) do if m.gang == name then count = count + 1 end end
    for _ = count + 1, Config.RP.MedlemmerPrBande do addMember(name) end
  end
end

local function initGangs()
  for _, b in ipairs(Config.Bander) do if not D.gangs[b.navn] then D.gangs[b.navn] = copy(b) end end
  ensureRoster()
end

local function formNewGang()
  local n = 0 for _ in pairs(D.gangs) do n = n + 1 end
  if n >= Config.RP.MaxBander then return end
  local pool = {}
  for _, t in ipairs(Config.NyeBander) do if not D.gangs[t.navn] then pool[#pool + 1] = t end end
  if #pool == 0 then return end
  local g = copy(pick(pool))
  local names = {} for k in pairs(D.gangs) do names[#names + 1] = k end
  local r = pick(names)
  g.rivaler = { r }
  D.gangs[r].rivaler = D.gangs[r].rivaler or {}
  table.insert(D.gangs[r].rivaler, g.navn)
  D.gangs[g.navn] = g
  ensureRoster(); dirty = true
  print(('[dansknpc] Ny bande dannet: %s (rival: %s)'):format(g.label, r))
end

CreateThread(function()
  load(); initGangs(); save()
  while true do
    Wait(Config.RP.NyBandeMinutter * 60000)
    if Config.RP.Aktiv and math.random() < 0.5 then formNewGang() end
  end
end)

-- ---------- hukommelse (events på NPC'ens statebag) ----------
RegisterNetEvent('dansknpc:logEvent', function(netId, ev)
  local src = source
  if type(ev) ~= 'table' then return end
  local ent = NetworkGetEntityFromNetworkId(netId)
  if not ent or ent == 0 or not DoesEntityExist(ent) then return end
  ev.t = os.time()
  if ev.who == 'player' then ev.who = keyOf(src) end
  local st = Entity(ent).state
  local list = {}
  local raw = st['dnp:events']
  if raw then local ok, t = pcall(json.decode, raw) if ok and type(t) == 'table' then list = t end end
  local last = list[#list]
  if last and last.k == ev.k and last.who == ev.who and last.role == ev.role and ev.t - last.t < 8 then return end
  list[#list + 1] = ev
  while #list > 25 do table.remove(list, 1) end
  st:set('dnp:events', json.encode(list), true)
  local id = st['dnp:id']
  if id and D.roster[id] then D.roster[id].events = list; dirty = true end
end)

RegisterNetEvent('dansknpc:savePersona', function(id, persona)
  if D.roster[id] and type(persona) == 'table' then D.roster[id].persona = persona; dirty = true end
end)

RegisterNetEvent('dansknpc:vidneRapport', function(data)
  if type(data) ~= 'table' then return end
  local now = os.time()
  if now - lastReport < Config.RP.AnmeldelseCooldown then return end
  lastReport = now
  data.src = source
  TriggerEvent('dansknpc:anmeldelse', data)               -- til dit dispatch-script (server)
  TriggerClientEvent('dansknpc:anmeldelse', -1, data)     -- indbygget besked/blip
end)

-- ---------- scene-direktør ----------
local function inactiveOf(gang)
  local t = {}
  for id, m in pairs(D.roster) do if m.gang == gang and not active[id] then t[#t + 1] = m end end
  return t
end
local function take(list, n)
  local out = {}
  while #out < n and #list > 0 do out[#out + 1] = table.remove(list, math.random(#list)) end
  return out
end
local function gangInfo(name) local g = D.gangs[name]; return { navn = g.navn, label = g.label, vaaben = g.vaaben, rivaler = g.rivaler } end

local function pickType()
  local tot = 0 for _, w in pairs(Config.RP.Vaegte) do tot = tot + w end
  local r = math.random() * tot
  for k, w in pairs(Config.RP.Vaegte) do r = r - w if r <= 0 then return k end end
  return 'hangout'
end

local function startScenario()
  local players = GetPlayers()
  if #players == 0 or scen >= Config.RP.MaxScenarier then return end
  local host = tonumber(players[math.random(#players)])
  local typ = pickType()
  local names = {} for k in pairs(D.gangs) do names[#names + 1] = k end
  local members, gangs = {}, {}

  if typ == 'skudduel' then
    local order = {} for _, n in ipairs(names) do order[#order + 1] = n end
    for i = #order, 2, -1 do local j = math.random(i) order[i], order[j] = order[j], order[i] end
    for _, a in ipairs(order) do
      local ia = inactiveOf(a)
      local rivals = D.gangs[a].rivaler or {}
      if #ia >= 2 and #rivals > 0 then
        local b = pick(rivals)
        local ib = D.gangs[b] and inactiveOf(b) or {}
        if #ib >= 2 then
          for _, m in ipairs(take(ia, math.random(2, 3))) do members[#members + 1] = m end
          for _, m in ipairs(take(ib, math.random(2, 3))) do members[#members + 1] = m end
          gangs = { gangInfo(a), gangInfo(b) }
          break
        end
      end
    end
  else
    local order = {} for _, n in ipairs(names) do order[#order + 1] = n end
    for i = #order, 2, -1 do local j = math.random(i) order[i], order[j] = order[j], order[i] end
    for _, a in ipairs(order) do
      local ia = inactiveOf(a)
      if #ia >= 2 then
        for _, m in ipairs(take(ia, typ == 'roeveri' and math.random(2, 3) or math.random(2, 4))) do members[#members + 1] = m end
        gangs = { gangInfo(a) }
        break
      end
    end
  end
  if #members == 0 then return end

  sidN = sidN + 1
  local sid, ids = sidN, {}
  local payload = {}
  for _, m in ipairs(members) do
    active[m.id] = true; ids[#ids + 1] = m.id
    payload[#payload + 1] = { id = m.id, gang = m.gang, model = m.model, rank = m.rank, persona = m.persona, events = m.events }
  end
  scenarios[sid] = { members = ids, host = host, t = os.time() }
  scen = scen + 1
  TriggerClientEvent('dansknpc:scenario', host, { sid = sid, typ = typ, gangs = gangs, members = payload })
end

local function release(sid, survivors)
  local sc = scenarios[sid]; if not sc then return end
  scenarios[sid] = nil; scen = math.max(0, scen - 1)
  local alive = {} for _, id in ipairs(survivors or {}) do alive[id] = true end
  for _, id in ipairs(sc.members) do
    active[id] = nil
    if survivors and not alive[id] then D.roster[id] = nil end   -- døde medlemmer erstattes
  end
  dirty = true; ensureRoster()
end

RegisterNetEvent('dansknpc:scenarioSlut', function(sid, survivors) release(sid, survivors) end)

CreateThread(function()   -- sikkerhedsnet hvis værten forsvinder
  while true do
    Wait(15000)
    local now = os.time()
    for sid, sc in pairs(scenarios) do
      if now - sc.t > (Config.RP.HangoutTid + Config.RP.SkudduelTid + 240) then release(sid, nil) end
    end
  end
end)
AddEventHandler('playerDropped', function()
  local src = source
  for sid, sc in pairs(scenarios) do if sc.host == src then release(sid, nil) end end
end)

CreateThread(function()
  Wait(60000)
  while true do
    Wait(math.random(Config.RP.MinPause, Config.RP.MaxPause) * 1000)
    if Config.RP.Aktiv then local ok, e = pcall(startScenario) if not ok then print('[dansknpc] ' .. tostring(e)) end end
  end
end)

RegisterCommand('dnp_scene', function(src)
  if src ~= 0 and not IsPlayerAceAllowed(src, 'command') then return end
  pcall(startScenario)
end, true)
