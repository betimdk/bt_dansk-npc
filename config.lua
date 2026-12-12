Config = {}

-- Gratis nøgle: https://aistudio.google.com/apikey
-- Bedst: sæt den i server.cfg:  setr dansknpc_gemini_key "DIN_NOEGLE"
Config.GeminiNoegle   = 'dinkey'
Config.Model          = 'gemini-3.1-flash-live-preview'
Config.ReserveModel   = 'gemini-2.5-flash-native-audio-latest'

Config.TaleTast       = 'N'      -- N bruges af FiveM/pma-voice til voice-chat, så standard er J; kan ændres af spilleren under Indstillinger > Taster > FiveM
Config.Lydstyrke      = 0.9      -- 0.0 - 1.0
Config.MaxAfstand     = 6.0      -- meter
Config.VisUndertekster = true
Config.VisHvadDuSagde  = true
Config.Snakkesalighed = 'Kort'   -- 'Kort' eller 'Normal'
Config.Kommandoer     = true     -- "stig ud", "hænderne op", "følg med mig" osv.
Config.DanskeNavne    = true
Config.Aar            = 2025     -- bruges til fødselsdato

-- Er spilleren "betjent"? Tilpas til dit framework.
-- QBCore:  return QBCore.Functions.GetPlayerData().job.name == 'police'
-- ESX:     return ESX.PlayerData.job and ESX.PlayerData.job.name == 'police'
-- Ellers behandles alle samtaler som samtale med en betjent.
Config.ErBetjent = function() return true end

-- ====================== HØRELSE ======================
-- true = hold-tast styrer præcis hvornår du taler (anbefalet, giver bedst forståelse).
-- Sæt til false, hvis modellen ikke understøtter manuel aktivitet.
Config.ManuelAktivitet = true

-- ====================== ANMELDELSER ======================
-- Vidner kan "ringe til politiet". Serveren udløser eventet 'dansknpc:anmeldelse' (til dit dispatch-script).
Config.VisAnmeldelser = false   -- true = betjente (Config.ErBetjent) får chatbesked + blip
-- Valgfri: returner din rollespilskarakters udseende, fx "en høj mand i sort jakke"
-- Config.SpillerBeskrivelse = function() return 'en mand i sort jakke' end

-- Butikker NPC'erne kan røve (rediger efter dit kort)
Config.Butikker = {
  vector3(24.47,-1346.62,29.5), vector3(-47.02,-1758.23,29.42), vector3(-707.37,-914.26,19.21),
  vector3(1163.37,-323.8,69.2), vector3(-1820.55,792.77,138.11), vector3(-3038.9,585.9,7.9),
  vector3(-3241.92,1001.46,12.83), vector3(1728.66,6415.63,35.03), vector3(549.42,2671.39,42.15),
  vector3(1698.38,4924.4,42.06),
}
