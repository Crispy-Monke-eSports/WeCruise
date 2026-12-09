local P=require('domination_audio_player')
local a={...}
if a[1]=='--manifest' then
    local m={version=1,music=P.describe('/audio/music.dfpwm'),voices={}}
    for _,name in ipairs(fs.list('/audio/announcements')) do
        local key=name:match('^([a-z][a-z0-9_%-]*)%.dfpwm$')
        local path='/audio/announcements/'..name
        if key and #key<=64 and not fs.isDir(path) then m.voices[key]=P.describe(path) end
    end
    local h=assert(fs.open('/audio/manifest.txt','w'))
    h.write(textutils.serialize(m));h.close()
    print('Copy /audio/manifest.txt to Core; keep audio files identical on clients.')
    return
end
assert(a[1] and a[2],'Usage: wecruise_announcement music.dfpwm voice.dfpwm [speaker_name...] or --manifest')
local targets={}
for i=3,#a do
    local sp=assert(peripheral.wrap(a[i]),'Missing speaker '..a[i])
    assert(sp.playAudio,'Not a speaker '..a[i]);targets[#targets+1]=sp
end
if #targets==0 then targets={peripheral.find('speaker')} end
assert(#targets>0,'No speaker attached')
P.play(targets,shell.resolve(a[1]),shell.resolve(a[2]))
