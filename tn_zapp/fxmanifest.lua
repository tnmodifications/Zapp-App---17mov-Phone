fx_version 'cerulean'
game 'gta5'

name 'tn_zapp'
description 'Zapp ride booking for 17mov Phone on Qbox, QBCore and ESX'
version '1.1.4'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/locale.lua',
}

client_script 'client.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/service.lua',
    'server/framework.lua',
    'server/inventory.lua',
    'server/vehicle_labels.lua',
    'server/gallery.lua',
    'server/calls.lua',
    'server/tips.lua',
    'server/main.lua',
}

ui_page 'web/index.html'

files {
    'locales/*.json',
    'web/index.html',
    'web/app.css',
    'web/app.js',
    'web/icon.png',
}

dependencies {
    '/onesync',
    'oxmysql',
    'ox_lib',
    '17mov_Phone',
}
