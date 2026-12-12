fx_version 'cerulean'
game 'gta5'
lua54 'yes'

author 'Genetic - Betim'
description 'DanskNPC+ til FiveM - dansk AI-tale, hukommelse og kriminelle NPC-bander'
version '2.0.0'

ui_page 'html/index.html'

shared_script 'config.lua'
client_scripts { 'client/main.lua', 'client/memory.lua', 'client/rp.lua' }
server_script 'server/main.lua'

files {
  'html/index.html',
  'html/script.js',
  'data/profiler.json',
  'data/stemme_etnicitet.json',
  'data/gemini_stemmer.json',
  'prompts/*.txt'
}
