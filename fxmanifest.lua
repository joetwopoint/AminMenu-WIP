fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'TwoPoint_AdminMenu'
author 'TwoPoint Development'
version '1.0.0'
description 'TwoPoint Development admin/utility menu (vMenu ACE compatible) + death manager + realistic stamina. No time/weather.'

ui_page 'html/index.html'

files {
  'config/*.json',
  'config/*.cfg',
  'html/twopointdevelopment.png',
  'html/images/*.png',
  'data/*.json',
  'html/index.html',
  'html/style.css',
  'html/app.js',
  'html/effect.png'
}

shared_scripts { 'config/config.lua' }
client_scripts { 'client/main.lua' ,
  'client/tp_death_stamina.lua'
}
server_scripts { 'server/main.lua' }
