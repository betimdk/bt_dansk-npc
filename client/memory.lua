DNP = DNP or {}
DNP.localEvents = DNP.localEvents or {}
DNP.myKey = nil

CreateThread(function() Wait(3000) TriggerServerEvent('dansknpc:minNoegle') end)
RegisterNetEvent('dansknpc:noegle', function(k) DNP.myKey = k end)

-- ---------- hjælpere ----------
local function u(h) return h & 0xFFFFFFFF end
local WN = {
  WEAPON_PISTOL = 'en pistol', WEAPON_COMBATPISTOL = 'en pistol', WEAPON_APPISTOL = 'en maskinpistol', WEAPON_PISTOL50 = 'en stor pistol',
  WEAPON_MICROSMG = 'en maskinpistol', WEAPON_SMG = 'en maskinpistol', WEAPON_ASSAULTRIFLE = 'en riffel', WEAPON_CARBINERIFLE = 'en riffel',
  WEAPON_PUMPSHOTGUN = 'et haglgevær', WEAPON_SAWNOFFSHOTGUN = 'et afsavet haglgevær', WEAPON_KNIFE = 'en kniv', WEAPON_BAT = 'et baseballbat',
  WEAPON_UNARMED = 'næverne', WEAPON_SNIPERRIFLE = 'en riffel med kikkert',
}
local WH = {}
for k, v in pairs(WN) do WH[u(GetHashKey(k))] = v end
function DNP.weaponName(h) return WH[u(h)] or 'et våben' end

function DNP.describeMe()
  if Config.SpillerBeskrivelse then
    local ok, s = pcall(Config.SpillerBeskrivelse)
    if ok and s then return s end
  end
  local me = PlayerPedId()
  local g = IsPedMale(me) and 'en mand' or 'en kvinde'
  local v = GetVehiclePedIsIn(me, false)
  if v ~= 0 then
    local label = GetLabelText(GetDisplayNameFromVehicleModel(GetEntityModel(v)))
    if label and label ~= 'NULL' then g = g .. ' i en ' .. label end
  end
  return g
end
local function masked() return GetPedDrawableVariation(PlayerPedId(), 1) > 0 end

-- ---------- log + hent hukommelse ----------
function DNP.logEvent(ped, ev)
  if not DoesEntityExist(ped) then return end
  if NetworkGetEntityIsNetworked(ped) then
    TriggerServerEvent('dansknpc:logEvent', NetworkGetNetworkIdFromEntity(ped), ev)
  else
    local l = DNP.localEvents[ped] or {}
    ev.t = GetCloudTimeAsInt()
    if ev.who == 'player' then ev.who = DNP.myKey end
    l[#l + 1] = ev
    DNP.localEvents[ped] = l
  end
end

function DNP.getEvents(ped)
  local ok, raw = pcall(function() return Entity(ped).state['dnp:events'] end)
  if ok and raw then
    local ok2, t = pcall(json.decode, raw)
    if ok2 and type(t) == 'table' then return t end
  end
  return DNP.localEvents[ped] or {}
end

local function ago(t)
  local d = GetCloudTimeAsInt() - (t or 0)
  if d < 90 then return 'lige før' end
  if d < 3600 then return ('for %d minutter siden'):format(d // 60) end
  if d < 86400 then return ('for %d timer siden'):format(d // 3600) end
  return ('for %d dage siden'):format(d // 86400)
end

local function who(ev)
  if ev.who and DNP.myKey and ev.who == DNP.myKey then
    return ev.masked and 'en person med maske (det kan godt være den, du taler med nu, men du er ikke sikker)' or 'DEN PERSON DU TALER MED NU'
  end
  if ev.who and ev.who:sub(1, 6) == 'bande:' then return 'folk fra ' .. ev.who:sub(7) end
  return (ev.desc or 'en ukendt person') .. (ev.masked and ' med maske' or '')
end

local function evText(ev)
  local w, k, x = who(ev), ev.k, ev.extra
  if k == 'skud' then
    if ev.role == 'offer' then return w .. ' skød på DIG' .. (x and (' med ' .. x) or '') end
    if ev.role == 'hoerte' then return 'du hørte skud tæt på, men så ikke hvem der skød' end
    return w .. ' skød med ' .. (x or 'et våben') .. ' i nærheden af dig'
  elseif k == 'drab' then
    return w .. ' dræbte en person, og du så det'
  elseif k == 'vold' then
    if ev.role == 'offer' then return w .. ' slog dig' end
    return w .. ' slog en person'
  elseif k == 'vaaben_paa' then
    if ev.role == 'offer' then return w .. ' pegede et våben mod dig' end
    return w .. ' truede en person med et våben'
  elseif k == 'bilran' then
    return w .. ' stjal en bil'
  elseif k == 'roeveri' then
    if ev.role == 'deltog' then return 'du var med til at røve en butik sammen med din bande' end
    return w .. ' røvede en butik'
  elseif k == 'skudduel' then
    if ev.role == 'deltog' then return 'du var med i en skudveksling mod ' .. (x or 'en rivaliserende bande') .. (ev.resultat and (' og ' .. ev.resultat) or '') end
    return 'du så en skudveksling mellem ' .. (x or 'to bander')
  end
  return nil
end

function DNP.memoryText(ped)
  local evs, lines = DNP.getEvents(ped), {}
  local from = math.max(1, #evs - 11)
  for i = from, #evs do
    local t = evText(evs[i])
    if t then lines[#lines + 1] = ('- %s: %s'):format(ago(evs[i].t), t) end
  end
  if #lines == 0 then return 'Der er ikke sket noget særligt endnu.' end
  return table.concat(lines, '\n')
end

-- ---------- vidner ----------
local function witnesses(center, radius, me)
  local out = {}
  for _, p in ipairs(GetGamePool('CPed')) do
    if p ~= me and not IsPedAPlayer(p) and not IsEntityDead(p) then
      local d = #(GetEntityCoords(p) - center)
      if d <= radius then out[#out + 1] = { ped = p, d = d } end
    end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  return out
end
DNP.witnesses = witnesses

local last = {}
local function rate(k, ms)
  local n = GetGameTimer()
  if last[k] and n - last[k] < ms then return false end
  last[k] = n
  return true
end

local function crime(kind, extra, victim)
  local me = PlayerPedId()
  local c = GetEntityCoords(me)
  local radius = kind == 'skud' and 90.0 or 40.0
  local seenRange = kind == 'skud' and 70.0 or (kind == 'vaaben_paa' and 30.0 or 35.0)
  local ws, seen, n = witnesses(c, radius, me), false, 0
  local desc, mk = DNP.describeMe(), masked()
  for _, w in ipairs(ws) do
    n = n + 1; if n > 12 then break end
    local role = 'hoerte'
    if w.d <= seenRange and HasEntityClearLosToEntity(w.ped, me, 17) then role = 'saa'; seen = true end
    if w.ped == victim then role = 'offer' end
    if role ~= 'hoerte' or kind == 'skud' then
      DNP.logEvent(w.ped, { k = kind, who = 'player', desc = desc, masked = mk, extra = extra, role = role })
    end
  end
  if seen and kind ~= 'vaaben_paa' and rate('rapport', 15000) and math.random() < Config.RP.AnmeldelseChance then
    TriggerServerEvent('dansknpc:vidneRapport', { k = kind, x = c.x, y = c.y, z = c.z, tekst = ('Vidner melder: %s (%s)'):format(kind, desc) })
  end
end

CreateThread(function()
  while true do
    Wait(100)
    local me = PlayerPedId()
    if IsPedShooting(me) and rate('skud', 3000) then crime('skud', DNP.weaponName(GetSelectedPedWeapon(me))) end
    if IsPedJacking(me) and rate('bilran', 10000) then crime('bilran') end
    if IsPlayerFreeAiming(PlayerId()) then
      local ok, t = GetEntityPlayerIsFreeAimingAt(PlayerId())
      if ok and t and t ~= 0 and IsEntityAPed(t) and not IsPedAPlayer(t) and rate('aim' .. t, 10000) then
        crime('vaaben_paa', DNP.weaponName(GetSelectedPedWeapon(me)), t)
      end
    end
  end
end)

AddEventHandler('gameEventTriggered', function(name, args)
  if name ~= 'CEventNetworkEntityDamage' then return end
  local victim, att = args[1], args[2]
  local me = PlayerPedId()
  if att ~= me or victim == att or not IsEntityAPed(victim) or IsPedAPlayer(victim) then return end
  CreateThread(function()
    Wait(150)
    local w = GetSelectedPedWeapon(me)
    local dead = IsEntityDead(victim)
    local melee = u(w) == u(GetHashKey('WEAPON_UNARMED')) or u(w) == u(GetHashKey('WEAPON_KNIFE')) or u(w) == u(GetHashKey('WEAPON_BAT'))
    local k = dead and 'drab' or (melee and 'vold' or 'skud')
    if rate('dmg' .. victim .. k, 4000) then crime(k, DNP.weaponName(w), victim) end
  end)
end)

-- ---------- indbygget anmeldelse (valgfri) ----------
RegisterNetEvent('dansknpc:anmeldelse', function(d)
  if not Config.VisAnmeldelser or not Config.ErBetjent() then return end
  TriggerEvent('chat:addMessage', { args = { 'Anmeldelse', d.tekst or 'Der er meldt en forbrydelse.' } })
  if d.x then
    local b = AddBlipForCoord(d.x, d.y, d.z)
    SetBlipSprite(b, 161); SetBlipColour(b, 1); SetBlipFlashes(b, true)
    SetTimeout(60000, function() RemoveBlip(b) end)
  end
end)
