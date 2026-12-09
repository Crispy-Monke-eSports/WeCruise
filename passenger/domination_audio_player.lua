-- WeCruise Passenger Audio System - 10 second music holds
-- Usage: wecruise_announcement <music.dfpwm> <voice.dfpwm> [speaker_name]
-- Both inputs: raw DFPWM, mono, 48000 Hz.
local P={}
function P.play(speaker,musicPath,voicePath,cancel)
    local dfpwm = require('cc.audio.dfpwm')
    cancel=cancel or function() return false end
    local targets=speaker and speaker.playAudio and {speaker} or speaker
    assert(type(targets)=='table' and #targets>0, 'Ingen hogtalare hittades')
    local live={};for _,s in ipairs(targets) do live[#live+1]=s end
for _, path in ipairs({musicPath, voicePath}) do
    assert(fs.exists(path) and not fs.isDir(path), 'Filen saknas: '..path)
    assert(fs.getSize(path) > 0, 'Tom ljudfil: '..path)
end

-- Volume and timing settings. Volume here is a multiplier of PCM amplitude.
local RATE = 48000
local CHUNK = 1200 -- DFPWM bytes: 9600 samples = 0.2 s
local MUSIC_HIGH = 0.70
local MUSIC_LOW = 0.10 -- set to 0 for completely silent music during speech
local VOICE_GAIN = 0.85
local SPEAKER_VOLUME = 3 -- Maximum CC:Tweaked speaker volume
local MUSIC_HOLD = 10 * RATE -- Full music level, excluding fades
local FADE_IN = 1.5 * RATE
local FADE_DOWN = 1 * RATE
local FADE_UP = 1 * RATE
local FADE_OUT = 2 * RATE
local INTRO = FADE_IN + MUSIC_HOLD + FADE_DOWN
local OUTRO = FADE_UP + MUSIC_HOLD + FADE_OUT
local voiceEnd = INTRO + fs.getSize(voicePath) * 8
local finish = voiceEnd + OUTRO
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
        -- Decode/mix once. Each speaker accepts this chunk at most once.
        -- A detached or stalled speaker must not block the rest of the ship.
        local pending={};for _,s in ipairs(live) do pending[s]=true end
        local deadline=os.clock()+2
        while next(pending) do
            if cancel() then return false end
            for i=#live,1,-1 do
                local s=live[i]
                if pending[s] then
                    if cancel() then return false end
                    local ok,accepted=pcall(s.playAudio,buffer,SPEAKER_VOLUME)
                    if cancel() then return false end
                    if ok and accepted then pending[s]=nil
                    elseif not ok or os.clock()>=deadline then
                        pending[s]=nil;table.remove(live,i)
                        if s.stop then pcall(s.stop) end
                    end
                end
            end
            if #live==0 then return false end
            if next(pending) then sleep(0.05) end
        end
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
