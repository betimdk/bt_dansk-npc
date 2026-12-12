DNP = DNP or {}
local groups = {}

local function pick(t) return t[math.random(#t)] end
local function gangGroup(name)
  if not groups[name] then
    local _, h = AddRelationshipGroup('DNP_' .. name)
    groups[name] = h or GetHashKey('DNP_' .. name)
  end
  return groups[name]
end
local function loadModel(m)
  local h = type(m) == 'number' and m or GetHashKey(m)
  if not IsModelInCdimage(h) then return nil end
  RequestModel(h)
  local t = 0
  while not HasModelLoaded(h) and t < 200 do Wait(25) t = t + 1 end
  return HasModelLoaded(h) and h or nil
end

local function findBase(minD, maxD, around)
  local c = around or GetEntityCoords(PlayerPedId())
  for i = 1, 14 do
    local a, d = math.random() * 6.283, minD + math.random() * (maxD - minD)
    local x, y = c.x + math.cos(a) * d, c.y + math.sin(a) * d
    local ok, z = GetGroundZFor_3dCoord(x, y, c.z + 40.0, false)
    if ok then
      local found, safe = GetSafeCoordForPed(x, y, z, true, 16)
      if found and (around or i > 8 or not IsSphereVisible(safe.x, safe.y, safe.z, 3.0)) then return safe end
    end
  end
end

local function strip(per)
  local t = {}
  for k, v in pairs(per) do if k ~= 'events' and k ~= 'model' then t[k] = v end end
  return t
end

local function mates(sc, gang, self)
  local n = {}
  for _, m in ipairs(sc.members) do
    if m.gang == gang.navn and m.id ~= self.id and m.persona then n[#n + 1] = m.persona.navn end
  end
  return #n > 0 and table.concat(n, ', ') or 'nogle andre fra bandens kerne'
end

local function labels(names, gangs)
  local out = {}
  for _, n in ipairs(names or {}) do
    local label = n
    for _, g in ipairs(gangs) do if g.navn == n then label = g.label end end
    out[#out + 1] = label
  end
  return #out > 0 and table.concat(out, ' og ') or 'ingen faste'
end

local function spawnMember(sc, m, pos)
  local gang
  for _, g in ipairs(sc.gangs) do if g.navn == m.gang then gang = g end end
  if not gang then return end
  local h = loadModel(m.model)
  if not h then return end
  local ped = CreatePed(4, h, pos.x, pos.y, pos.z, math.random(0, 359) + 0.0, true, true)
  if not ped or ped == 0 then return end
  SetEntityAsMissionEntity(ped, true, true)
  SetPedRelationshipGroupHash(ped, gangGroup(gang.navn))
  GiveWeaponToPed(ped, GetHashKey(pick(gang.vaaben)), 250, false, true)
  SetPedAccuracy(ped, Config.RP.Praecision)
  SetPedCombatAbility(ped, 1); SetPedCombatMovement(ped, 2)
  SetPedCombatAttributes(ped, 46, true); SetPedFleeAttributes(ped, 0, false)
  SetPedDropsWeaponsWhenDead(ped, false)

  local st = Entity(ped).state
  st:set('dnp:id', m.id, true); st:set('dnp:gang', gang.navn, true)
  if m.events then st:set('dnp:events', json.encode(m.events), true) end

  local per = m.persona
  if not per then
    per = DNP.makePersona(ped)
  end
  per.model = GetEntityModel(ped)
  per.bande, per.rang = gang.label, m.rank
  per.rivaler = labels(gang.rivaler, sc.gangs)
  per.fakta = ('Du har et våben på dig, som du ikke har lov til at have, og du har været med i ulovlige ting for %s. Det fortæller du ikke til en fremmed.'):format(gang.label)
  per.tilstaaelse = 'Du nægter næsten altid og indrømmer kun, når du er helt fanget.'
  per.humoer = pick({ 'på vagt', 'kold', 'afslappet men vagtsom', 'irriteret' })
  per.events = {}
  DNP.personas[ped] = per
  m.ped, m.persona = ped, per
  return ped
end

local function finishPersonas(sc)
  for _, m in ipairs(sc.members) do
    if m.ped and DNP.personas[m.ped] then
      DNP.personas[m.ped].kolleger = mates(sc, { navn = m.gang }, m)
      local per = DNP.personas[m.ped]
      Entity(m.ped).state:set('dnp:persona', json.encode(strip(per)), true)
      TriggerServerEvent('dansknpc:savePersona', m.id, strip(per))
    end
  end
end

local function alive(m) return m.ped and DoesEntityExist(m.ped) and not IsEntityDead(m.ped) end

local function finish(sc)
  local survivors = {}
  for _, m in ipairs(sc.members) do if alive(m) then survivors[#survivors + 1] = m.id end end
  TriggerServerEvent('dansknpc:scenarioSlut', sc.sid, survivors)
  for _, m in ipairs(sc.members) do
    if alive(m) then
      CreateThread(function()
        while DNP.session() and DNP.session().ped == m.ped do Wait(2000) end
        if DoesEntityExist(m.ped) then
          ClearPedTasks(m.ped)
          SetBlockingOfNonTemporaryEvents(m.ped, false)
          TaskWanderStandard(m.ped, 10.0, 10)
          SetEntityAsNoLongerNeeded(m.ped)
        end
      end)
    end
  end
end

local function logBy(ped, ev) DNP.logEvent(ped, ev) end

-- ================= hangout =================
local SCEN = { 'WORLD_HUMAN_SMOKING', 'WORLD_HUMAN_HANG_OUT_STREET', 'WORLD_HUMAN_STAND_IMPATIENT', 'WORLD_HUMAN_DRUG_DEALER' }
local function hangout(sc)
  local base = findBase(45, 90)
  if not base then return finish(sc) end
  for _, m in ipairs(sc.members) do
    local ped = spawnMember(sc, m, base + vector3(math.random(-30, 30) / 10, math.random(-30, 30) / 10, 0.0))
    if ped then TaskStartScenarioInPlace(ped, pick(SCEN), 0, true) end
  end
  finishPersonas(sc)
  local t = 0
  while t < Config.RP.HangoutTid do
    Wait(2000); t = t + 2
    local any = false
    for _, m in ipairs(sc.members) do if alive(m) then any = true end end
    if not any then break end
  end
  finish(sc)
end

-- ================= skudduel =================
local function skudduel(sc)
  local base = findBase(55, 95)
  if not base or #sc.gangs < 2 then return finish(sc) end
  local gA, gB = sc.gangs[1], sc.gangs[2]
  local grA, grB = gangGroup(gA.navn), gangGroup(gB.navn)
  SetRelationshipBetweenGroups(5, grA, grB); SetRelationshipBetweenGroups(5, grB, grA)
  local ang = math.random() * 6.283
  local dir = vector3(math.cos(ang), math.sin(ang), 0.0)
  for i, m in ipairs(sc.members) do
    local side = (m.gang == gA.navn) and 1 or -1
    spawnMember(sc, m, base + dir * (12.0 * side) + vector3(math.random(-20, 20) / 10, math.random(-20, 20) / 10, 0.0))
  end
  finishPersonas(sc)
  for _, m in ipairs(sc.members) do
    if m.ped then
      ClearPedTasks(m.ped)
      TaskCombatHatedTargetsAroundPed(m.ped, 80.0, 0)
      logBy(m.ped, { k = 'skudduel', role = 'deltog', extra = (m.gang == gA.navn) and gB.label or gA.label })
    end
  end
  TriggerServerEvent('dansknpc:vidneRapport', { k = 'skudduel', x = base.x, y = base.y, z = base.z, tekst = ('Skudveksling mellem %s og %s'):format(gA.label, gB.label) })

  local t, logged = 0, false
  while t < Config.RP.SkudduelTid do
    Wait(1000); t = t + 1
    local a, b = 0, 0
    for _, m in ipairs(sc.members) do if alive(m) then if m.gang == gA.navn then a = a + 1 else b = b + 1 end end end
    if t == 5 and not logged then
      logged = true
      local me, anchor = PlayerPedId(), nil
      for _, m in ipairs(sc.members) do if alive(m) then anchor = m.ped break end end
      for _, w in ipairs(DNP.witnesses(base, 70.0, me)) do
        local mine = false
        for _, m in ipairs(sc.members) do if m.ped == w.ped then mine = true end end
        if not mine and HasEntityClearLosToEntity(w.ped, anchor or me, 17) then
          logBy(w.ped, { k = 'skudduel', role = 'saa', extra = gA.label .. ' og ' .. gB.label })
        end
      end
    end
    if a == 0 or b == 0 then break end
  end
  SetRelationshipBetweenGroups(3, grA, grB); SetRelationshipBetweenGroups(3, grB, grA)
  for _, m in ipairs(sc.members) do
    if alive(m) then
      logBy(m.ped, { k = 'skudduel', role = 'deltog', extra = (m.gang == gA.navn) and gB.label or gA.label, resultat = 'du overlevede' })
    end
  end
  finish(sc)
end

-- ================= røveri =================
local function roeveri(sc)
  local me = GetEntityCoords(PlayerPedId())
  local store, best
  for _, s in ipairs(Config.Butikker) do
    local d = #(s - me)
    if d < Config.RP.RoeveriMaxAfstand and (not best or d < best) then store, best = s, d end
  end
  if not store then return finish(sc) end
  local start = findBase(25, 35, store) or (store + vector3(25.0, 0.0, 0.0))
  for _, m in ipairs(sc.members) do
    local ped = spawnMember(sc, m, start + vector3(math.random(-20, 20) / 10, math.random(-20, 20) / 10, 0.0))
    if ped then
      SetBlockingOfNonTemporaryEvents(ped, true)
      TaskGoStraightToCoord(ped, store.x, store.y, store.z, 1.0, 20000, 0.0, 0.5)
    end
  end
  finishPersonas(sc)

  local t = 0
  while t < 25 do
    Wait(1000); t = t + 1
    local close, total = 0, 0
    for _, m in ipairs(sc.members) do if alive(m) then total = total + 1 if #(GetEntityCoords(m.ped) - store) < 7.0 then close = close + 1 end end end
    if total == 0 or close == total then break end
  end

  local gang = sc.gangs[1]
  for _, m in ipairs(sc.members) do
    if alive(m) then
      TaskAimGunAtCoord(m.ped, store.x, store.y, store.z + 1.0, 14000, false, false)
      logBy(m.ped, { k = 'roeveri', role = 'deltog' })
    end
  end
  TriggerServerEvent('dansknpc:vidneRapport', { k = 'roeveri', x = store.x, y = store.y, z = store.z, tekst = 'Væbnet røveri i gang (' .. gang.label .. ')' })
  local me2 = PlayerPedId()
  local first
  for _, m in ipairs(sc.members) do if alive(m) then first = m.ped break end end
  for _, w in ipairs(DNP.witnesses(store, 40.0, me2)) do
    local isMember = false
    for _, m in ipairs(sc.members) do if m.ped == w.ped then isMember = true end end
    if not isMember and first and HasEntityClearLosToEntity(w.ped, first, 17) then
      logBy(w.ped, { k = 'roeveri', who = 'bande:' .. gang.label, role = 'saa' })
    end
  end
  Wait(8000)
  if first and alive({ ped = first }) then
    TaskShootAtCoord(first, store.x + 1.0, store.y, store.z + 1.8, 1000, GetHashKey('FIRING_PATTERN_SINGLE_SHOT'))
  end
  Wait(6000)
  for _, m in ipairs(sc.members) do
    if alive(m) then
      SetBlockingOfNonTemporaryEvents(m.ped, false)
      TaskSmartFleeCoord(m.ped, store.x, store.y, store.z, 500.0, 40000, false, false)
    end
  end
  Wait(30000)
  finish(sc)
end

RegisterNetEvent('dansknpc:scenario', function(sc)
  CreateThread(function()
    local ok, err = pcall(function()
      if sc.typ == 'hangout' then hangout(sc)
      elseif sc.typ == 'skudduel' then skudduel(sc)
      elseif sc.typ == 'roeveri' then roeveri(sc)
      else finish(sc) end
    end)
    if not ok then print('[dansknpc] scene fejlede: ' .. tostring(err)); finish(sc) end
  end)
end)
