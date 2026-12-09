-- WeCruise Passenger Audio System - 10 second music holds
-- Usage: wecruise_announcement <music.dfpwm> <voice.dfpwm> [speaker_name]
-- Both inputs: raw DFPWM, mono, 48000 Hz.
local P={}
-- Adler-32 components, encoded as decimal strings (integrity, not security).
function P.describe(path,cancel)
    local h=assert(fs.open(path,'rb'),'Cannot open '..path)
    local ok,result=pcall(function()
        local a,b,size=1,0,0
        while true do
            if cancel and cancel() then return nil end
            local data=h.read(16384)
            if not data or #data==0 then break end
            for i=1,#data do a=(a+data:byte(i))%65521;b=(b+a)%65521 end
            size=size+#data
            if size%262144==0 then sleep(0) end
        end
        return {bytes=size,checksum=tostring(a)..':'..tostring(b)}
    end)
    h.close()
    if not ok then error(result,0) end
    return result
end
local function matches(path,expected,cancel)
    if type(expected)~='table' or fs.getSize(path)~=expected.bytes then return false end
    local actual=P.describe(path,cancel)
    return actual and actual.bytes==expected.bytes and actual.checksum==expected.checksum
end
local function number(v,default,lo,hi)
    return type(v)=='number' and v==v and math.max(lo,math.min(hi,v)) or default
end
function P.play(speaker,musicPath,voicePath,cancel,opts)
    local dfpwm = require('cc.audio.dfpwm')
    cancel=cancel or function() return false end
    opts=opts or {}
    local start=opts.startUtc and opts.startUtc+number(opts.offset,0,-250,250)
    local function utc() return os.epoch('utc') end
    local targets=speaker and speaker.playAudio and {speaker} or speaker
    assert(type(targets)=='table' and #targets>0, 'Ingen hogtalare hittades')
    local live={};for _,s in ipairs(targets) do live[#live+1]=s end
for _, path in ipairs({musicPath, voicePath}) do
    assert(fs.exists(path) and not fs.isDir(path), 'Filen saknas: '..path)
    assert(fs.getSize(path) > 0, 'Tom ljudfil: '..path)
end

-- Volume and timing settings. Volume here is a multiplier of PCM amplitude.
local RATE = 48000
local CHUNK = 6000 -- DFPWM bytes: 48000 samples = 1 s
local MUSIC_HIGH = 0.70
local MUSIC_LOW = 0.10 -- set to 0 for completely silent music during speech
local VOICE_GAIN = 0.85
local SPEAKER_VOLUME = number(opts.volume,3,0,3)
local MUSIC_HOLD = 10 * RATE -- Full music level, excluding fades
local FADE_IN = 1.5 * RATE
local FADE_DOWN = 1 * RATE
local FADE_UP = 1 * RATE
local FADE_OUT = 2 * RATE
local INTRO = FADE_IN + MUSIC_HOLD + FADE_DOWN
local OUTRO = FADE_UP + MUSIC_HOLD + FADE_OUT
local voiceEnd = INTRO + fs.getSize(voicePath) * 8
local finish = voiceEnd + OUTRO
if start then
    if utc()>start+1000 then print('Audio skipped: missed start');return false end
    if finish/48>opts.endUtc-opts.startUtc then print('Audio skipped: voice exceeds scheduled slot');return false end
    if opts.music or opts.voice then
        if not matches(musicPath,opts.music,cancel) or not matches(voicePath,opts.voice,cancel) then
            print('Audio skipped: manifest mismatch');return false
        end
    end
end
local edges = {FADE_IN, INTRO-FADE_DOWN, INTRO, voiceEnd,
               voiceEnd+FADE_UP, finish-FADE_OUT, finish}

local function gain(t)
    if t < FADE_IN then return MUSIC_HIGH * t / FADE_IN end
    if t < INTRO-FADE_DOWN then return MUSIC_HIGH end
    if t < INTRO then
        return MUSIC_HIGH + (MUSIC_LOW-MUSIC_HIGH)*(t-(INTRO-FADE_DOWN))/FADE_DOWN
    end
    if t < voiceEnd then return MUSIC_LOW end
    if t < voiceEnd+FADE_UP then
        return MUSIC_LOW + (MUSIC_HIGH-MUSIC_LOW)*(t-voiceEnd)/FADE_UP
    end
    if t < finish-FADE_OUT then return MUSIC_HIGH end
    return MUSIC_HIGH * math.max(0, finish-t)/FADE_OUT
end

local music, voice
local musicDecode, voiceDecode = dfpwm.make_decoder(), dfpwm.make_decoder()
local function musicBuffer(n)
    local out, remaining = {}, n
    while remaining > 0 do
        local data = music.read(remaining)
        if not data or #data == 0 then
            music.close()
            music = assert(fs.open(musicPath, 'rb'), 'Kan inte oppna musiken igen')
            musicDecode = dfpwm.make_decoder()
            data = assert(music.read(remaining), 'Musikfilen ar tom')
            assert(#data > 0, 'Musikfilen ar tom')
        end
        local decoded = musicDecode(data)
        if remaining == n and #data == n then return decoded end
        for i = 1, #decoded do out[#out+1] = decoded[i] end
        remaining = remaining - #data
    end
    return out
end

local function run()
    music = assert(fs.open(musicPath, 'rb'), 'Kan inte oppna musiken')
    voice = assert(fs.open(voicePath, 'rb'), 'Kan inte oppna rosten')
    local pos = 0
    local names={}
    for _,s in ipairs(live) do
        if peripheral and peripheral.getName then
            local ok,name=pcall(peripheral.getName,s);if ok then names[s]=name end
        end
    end
    print('Spelar passagerarutrop...')
    while pos < finish do
        if cancel() then return false end
        -- Split at envelope boundaries and speech start/end, never across them.
        local count = math.min(CHUNK*8, finish-pos)
        for _, edge in ipairs(edges) do
            if edge > pos then count = math.min(count, edge-pos) end
        end
        local n = count/8
        local buffer = musicBuffer(n)
        local speech
        if pos >= INTRO and pos < voiceEnd then
            local raw = assert(voice.read(n), 'Rostfilen slutade ovantat')
            assert(#raw == n, 'Rostfilen slutade ovantat')
            speech = voiceDecode(raw)
        end
        local g = gain(pos)
        local step = (gain(pos+count)-g)/count
        -- At voice start, gain(INTRO) is MUSIC_LOW; at voice end it is also MUSIC_LOW.
        for i = 1, count do
            local value = buffer[i]*g + (speech and speech[i]*VOICE_GAIN or 0)
            buffer[i] = math.max(-128, math.min(127, math.floor(value+0.5)))
            g = g+step
        end
        -- Prepare the first mixed buffer before the common absolute start.
        if pos==0 and start then
            while not cancel() and utc()<start do
                local timer=os.startTimer(math.max(0,(start-utc())/1000))
                local event,id=os.pullEvent()
                if event~='timer' or id~=timer then os.cancelTimer(timer) end
            end
            if cancel() then return false end
            local skew=utc()-start
            if skew>1000 then print('Audio skipped: preparation late '..skew..'ms');return false end
            print('Audio start offset: '..skew..'ms')
        end
        -- Independent workers share the mixed PCM and a bounded lag budget.
        local firstAccepted, dropped=nil,{}
        local deadline=os.clock()+4
        -- Once playback has begun, server tick lag affects all ship clients.
        -- Do not drop a healthy speaker merely because UTC advanced faster
        -- than CraftOS; isolate it by its actual buffer response instead.
        local tasks={}
        for i,s in ipairs(live) do
            tasks[i]=function()
                local function drop(reason)
                    dropped[s]=true
                    if s.stop then pcall(s.stop) end
                    print('Audio speaker dropped: '..tostring(names[s] or i)..' '..reason)
                end
                while not cancel() do
                    local now=os.clock()
                    if now>=deadline or (firstAccepted and now-firstAccepted>=0.75) then
                        drop('buffer timeout');return
                    end
                    local ok,accepted=pcall(s.playAudio,buffer,SPEAKER_VOLUME)
                    if cancel() then return end
                    if not ok then drop('peripheral error');return end
                    if accepted then
                        now=os.clock()
                        if (firstAccepted and now-firstAccepted>=0.75) then drop('late acceptance');return end
                        firstAccepted=firstAccepted or now
                        return
                    end
                    local timer=os.startTimer(0.1)
                    while not cancel() do
                        local event,name=os.pullEvent()
                        if event=='timer' and name==timer then break end
                        if event=='speaker_audio_empty' and (not names[s] or name==names[s]) then
                            os.cancelTimer(timer);break
                        end
                    end
                    if cancel() then os.cancelTimer(timer) end
                end
            end
        end
        parallel.waitForAll(table.unpack(tasks))
        if cancel() then return false end
        for i=#live,1,-1 do if dropped[live[i]] then table.remove(live,i) end end
        if #live==0 then return false end
        pos = pos + count
    end
    print('Hela utropet har skickats till hogtalaren.')
    return true
end
local ok, err = pcall(run)
if music then pcall(music.close) end
if voice then pcall(voice.close) end
-- A mute may arrive while a peripheral call is yielding. Stop any
-- samples accepted during that call as well as the earlier buffered audio.
if not ok or not err then
    for _,s in ipairs(live) do if s.stop then pcall(s.stop) end end
end
if not ok then error(err, 0) end
return err
end
return P
