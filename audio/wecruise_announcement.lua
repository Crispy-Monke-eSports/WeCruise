local P=require('domination_audio_player')
local a={...}
assert(a[1] and a[2],'Usage: wecruise_announcement music.dfpwm voice.dfpwm [speaker_name]')
local speaker=a[3] and peripheral.wrap(a[3]) or peripheral.find('speaker')
assert(speaker,'No speaker attached')
P.play(speaker,shell.resolve(a[1]),shell.resolve(a[2]))
