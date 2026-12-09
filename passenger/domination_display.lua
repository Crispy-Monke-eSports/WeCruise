-- WeCruise Passenger Information System 0.3.6. Read-only Rednet telemetry.
-- wecruise-auto-discovery
-- Destination-first passenger display with phase-dependent journey slides.
local B=require('domination_bus')
local Pages=require('domination_display_pages')
local Audio=require('domination_audio_service')
local audio=Audio.new('passenger')
local args={...}
local monitor=wecruise_peripheral or args[2]
local discovery=B.discovery(os.clock,os.epoch and function()return os.epoch('utc')end,wecruise_core_id or tonumber(args[1]))
pcall(B.open)
local mon=monitor and peripheral.wrap(monitor) or peripheral.find('monitor')
local monitorName=mon and peripheral.getName(mon)
assert(mon and mon.isColor(),'En avancerad monitor krävs')
local palette={0xf9f7f2,0xe9a856,0x0096a9,0x00bcd4,0xd9d6d3,0x76d5b0,0x125461,0x24374b,0xa8bacb,0x00899a,0xc9c2bd,0x172637,0x596c78,0x143a45,0xe16e70,0x101c2c}
local C={white=1,amber=2,accent=8,green=32,panel=128,muted=256,head=2048,dim=4096,done=8192,red=16384,navy=32768}
local hex='0123456789abcdef'
local function code(c)return hex:sub(math.floor(math.log(c)/math.log(2)+0.5)+1,math.floor(math.log(c)/math.log(2)+0.5)+1) end
for i,v in ipairs(palette) do mon.setPaletteColor(2^(i-1),v) end
local LOGOS={
 {w=10,h=4,rows={
  {"\151\138  \144\159\135\143\129\148","b300a3333c","aa3334404b"},
  {"\149\149\159\144\149\149\138\143\143\149","b430033332","304340404b"},
  {"\149\143\133\154\159\138\138\143\144\149","b433403302","334033403b"},
  {"\138\148\129\130\143\143\143\143\148\133","aa0033332c","b3332299ab"},
 }},
 {w=12,h=5,rows={
  {"\151\149     \159\143\143\130\148","ba00000333cc","a3333330004b"},
  {"\149\149\149  \149\149\151\131\131\129\149","b34000304442","30333443333b"},
  {"\149\149\149\149 \149\149\159\143\143\133\149","b34400304442","30303443333b"},
  {"\149\130\130\135\131\131\130\146\131\131\148\149","b03434433349","33430334443b"},
  {"\130\149\130\143\131\143\143\143\143\143\142\133","4a43433333ac","b339299999cb"},
 }},
 {w=14,h=6,rows={
  {"\135\149      \159\143\143\143\130\148","c40000003333bc","43333333a4444b"},
  {" \131\148  \151\148\149\150\143\143\143\133\149","03a003030444a9","30333034a3333b"},
  {"  \149\131\148\149\149\149\130\131\131\131\148\149","00a34303a33349","3034303000003b"},
  {"  \149\149\149\149\149\149\149   \129\149","00a44a03000029","30303030a3333b"},
  {"  \149\149\149\149  \139\143\143\143\149\149","0044a0004000a9","3303033333223b"},
  {"\139\149\143\143\143\143\143\143\143\143\143\143\135\129","aa33333333334a","b29999999999cb"},
 }},
 {w=16,h=7,rows={
  {"\143\149           \149\138\144","c4000000000003ba","4333333333333a4b"},
  {"\131\131\148   \131\148\151\129\143\143\143\143\129\149","a3400034330000a9","3433334344a33a3b"},
  {" \149\149\159\143 \149\149\149 \143\143\143\143 \149","0403304030333309","303a43034044443b"},
  {" \149\149\149  \149\149\149 \143\143\143\143\129\149","04030040304444a9","303403034033333b"},
  {" \143\154\133\143\143\159\133\138\143\143\143\143\143 \149","0433034040333309","330430333a00003b"},
  {"\143\144\149\149 \143\149  \130\131\131\131\148\143\149","343000a00a00033c","430a34333333344b"},
  {"\131\133\143\143\143\143\143\143\143\143\143\143\143\138\135\129","a033333333333aac","bc999999999999bb"},
 }},
 {w=18,h=8,rows={
  {"\143\151              \138\143","b400000000000000cb","4a333333333333334a"},
  {"\131\156\143    \143\143 \143\129\131\131\131\131\151\131","43300003303344444a","340333344300000032"},
  {" \149     \149\149  \149\129   \129\149","0a0000040000200023","30033330a303333339"},
  {" \149  \151\148 \149\149  \130\131\131\131\131\149\149","0300a0040004444443","30030430a300000039"},
  {" \149  \149\149 \149\149  \149    \131\149","0300a0040000000023","30030430a303333339"},
  {" \130\148\131\151\148\131\151\131 \143\150\131\131\131\131\148\149","00334334404a333303","334034033330000039"},
  {"\143\139\138\143\133\138\143\133   \130\131\131\131\131\130\139","33a044040004444429","0a33333333333333aa"},
  {"\131\143\143\143\143\143\143\143\143\143\143\143\143\143\143\143\135\131","c4333333333333334c","bc9999999999999ccb"},
 }},
 {w=20,h=9,rows={
  {"\143\133               \149\138\144","ba0000000000000003ca","a4333333333333333a4b"},
  {"\131\131\143     \143\144 \143\133\131\131\131\131\131\151\135","043000003a033aaaaa4a","33a33333a33440000032"},
  {" \149 \149     \149 \149\151\131\131\131\131\131\129\149","030400000004044444a3","300333330a3043333339"},
  {" \149 \149\151\131\148  \149 \149\130\131\131\131\131\131\144\149","030433400004433333a3","3003a4330a3004444439"},
  {" \149 \149\149 \149  \149 \149\159\143\143\143\143\143\133\149","030a30000004044440a3","3003a0330a3042222239"},
  {" \149 \149\149 \149\159 \149 \149\138\132     \149","03043003000442000003","3003a03a0a3003333339"},
  {"   \149\151\134\149 \129\130 \130\148     \149\149","000402a0a20a300000a3","33304300333340000029"},
  {"\131\131 \143\143 \139\143\144    \131\131\131\131\151\131\148","33044040200002222224","44332332333333333a4c"},
  {" \143\143\143\143\143\143\143\143\143\143\143\143\143\143\143\143\138\133 ","04333333333333333a00","bccbbbbbbbbbbbbbb9cb"},
 }},
 {w=22,h=10,rows={
  {"\143\133\149                \149\138\143","bca00000000000000003bb","c4333333333333333334ac"},
  {"\143\143\133         \159\143\131\131\131\131\131\131\143\133","44a0000000003333333a44","333333333333aa0000003c"},
  {" \149 \149    \149\130\149 \149 \135\131\131\131\131\131\132\149","030000003400a000000023","34033333a0a30033333339"},
  {" \149 \149 \143\143 \149 \149 \149 \138\143\143\143\143\143 \149","030003303000a033333303","34033443a0a300a4444439"},
  {" \149 \149 \149 \149\149 \149 \149 \143\143\143\143\143\143\144\149","0300040a3000a000000023","34033003a0a30044444439"},
  {" \149 \149 \149 \149\149 \149 \149 \149\131\131\131\131\131\129\149","0300040a3000a0a2222223","34033003a0a30033333339"},
  {" \130\143\146\131\159\143\131\129\143\135 \143\143\130\131\131\131\131\131 \149","0443344334404033333303","3330022042233240000039"},
  {" \159 \149 \149  \138\148    \143\143\143\143\143\143\142\149","0303040042000044444423","3a30023003333322222239"},
  {"\143\144\149\130\131\129 \131\131\129        \159\149\159\133","4caaaa0aa2000000003344","b4333333333333333324bc"},
  {" \131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\129 ","0a33333333333333333a40","bbbbbbbbbbbbbbbbbbbbbb"},
 }},
 {w=24,h=11,rows={
  {"\143\149\149                  \149\149\144","bc4000000000000000000aac","c433333333333333333334bb"},
  {"\143\143\133            \131\131\131\131\131\131\143\143\133","444000000000000333333440","33333333333333340000003c"},
  {" \151\131\131\144    \149\131\148 \149\131\159\143\143\143\143\143\143\149\149","03a3200003a00a4000000023","3a0033333403300322222239"},
  {" \149  \149    \149 \149 \149 \149       \149","0300200003000a0000000003","3a003333300a300233333339"},
  {" \149  \149\149\131\130\144\149 \149 \149 \130\131\131\131\131\131\131\144\149","0300234323000a0444444a23","3a003404300a300000000039"},
  {" \149  \149\149 \149\149\149 \149 \149 \151\131\131\131\131\131\131\133\149","0300230023000a0000000023","3a003404300a300233333339"},
  {" \149  \149\149 \149\149\149 \149 \149 \149       \149","0300230023000a0000000003","3a003404300a300233333339"},
  {"  \131\148\130\148\131\148\130\151\131\129 \130\131\148     \130\148\149","00a340a340aa000400000423","333a04340a33333000000039"},
  {"\143\143\144\149 \149\149\149 \149     \131\131\131\131\131\131\140\143\144","334300230000000400000224","443a04340a33333322222449"},
  {"\143\144\149 \130\131\129 \130\131           \149\159\133","ac4022202200000000000aaa","b433333333333333333334bb"},
  {" \130\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\131\129 ","04a3333333333333333334a0","bbbbbbbbbbbbbbbbbbbbbbbb"},
 }},
}
-- Five-by-seven glyphs. Accented letters have their own upper rows, never
-- share pixels with the letter body, and remain intact during width fitting.
local F={
 ['0']='0E11111111110E',['1']='040C040404040E',['2']='0E11010204081F',['3']='1E01010601111E',['4']='02060A121F0202',['5']='1F101E0101110E',['6']='0608101E11110E',['7']='1F010204080808',['8']='0E11110E11110E',['9']='0E11110F01020C',
 A='0E11111F111111',B='1E11111E11111E',C='0E11101010110E',D='1E11111111111E',E='1F10101E10101F',F='1F10101E101010',G='0E11101711110F',H='1111111F111111',I='0E04040404040E',J='0702020212120C',K='11121418141211',L='1010101010101F',M='111B1515111111',N='11191513111111',O='0E11111111110E',P='1E11111E101010',Q='0E11111115120D',R='1E11111E141211',S='0F10100E01011E',T='1F040404040404',U='1111111111110E',V='11111111110A04',W='1111111515150A',X='11110A040A1111',Y='11110A04040404',Z='1F01020408101F',
 ['-']='0000001F000000',['+']='0004041F040400',['/']='01010204081010',['%']='19190204081313',['?']='0E110102040004',
}
local compact={
 ['0']='75557',['1']='26227',['2']='71747',['3']='71717',['4']='55711',['5']='74717',['6']='74757',['7']='71111',['8']='75757',['9']='75717',
 A='25755',B='65656',C='74447',D='65556',E='74647',F='74644',G='74557',H='55755',I='72227',J='31156',K='55655',L='44447',M='57755',N='57775',O='75557',P='75744',Q='75573',R='75655',S='74717',T='72222',U='55557',V='55552',W='55577',X='55255',Y='55222',Z='71247',
 ['-']='00700',['.']='00002',[',']='00026',[':']='02020',['/']='11244',[' ']='00000',['%']='51245',['+']='02720',['?']='71202'}
local narrow={[' ']='0000000',['.']='0000002',[',']='0000224',[':']='0020200'}
local accented={a={'04','0A','04','00'},b={'00','0A','00','00'},c={'00','0A','00','00'}}
local base={a='A',b='A',c='O'}
local W,H,screen,seen,status
local function clamp(n,a,b)return math.max(a,math.min(b,n))end
local function finite(n)return type(n)=='number' and n==n and math.abs(n)<math.huge end
local function rect(x,y,w,h,bg)
 if w<=0 or h<=0 then return end
 for yy=y,y+h-1 do B.write(screen,x,yy,string.rep(' ',w),C.white,bg)end
end
local function tokens(s)
 -- Explicit UTF-8 conversion, including decomposed Scandinavian letters.
 -- Do not use locale-dependent string.upper() on a multi-byte sequence.
 s=tostring(s or '')
 s=s:gsub('A\204\138','Å'):gsub('a\204\138','å'):gsub('A\204\136','Ä'):gsub('a\204\136','ä'):gsub('O\204\136','Ö'):gsub('o\204\136','ö')
 s=s:gsub('Å','\1'):gsub('å','\1'):gsub('Ä','\2'):gsub('ä','\2'):gsub('Ö','\3'):gsub('ö','\3')
 -- CraftOS keyboard/clipboard text may already be encoded as single-byte Latin-1.
 -- Decode UTF-8 first, then handle the native bytes without uppercasing them.
 s=s:gsub('[\197\229]','\1'):gsub('[\196\228]','\2'):gsub('[\214\246]','\3')
 return s:upper():gsub('\1','a'):gsub('\2','b'):gsub('\3','c'):gsub('[^A-Z0-9abc ,.:/%%+?%-]','?')
end
local function number(n,decimals)
 if not finite(n) then return '--' end
 local str=string.format('%.'..decimals..'f',n)
 if tonumber(str)==0 then str=str:gsub('^-','') end
 return (str:gsub('%.',',')) -- Only the text, not gsub's replacement count.
end
local function grouped(n,decimals)
 if not finite(n) then return '--' end
 local str=number(n,decimals or 0)
 local sign=str:sub(1,1)=='-' and '-' or ''
 if sign~='' then str=str:sub(2) end
 local i,f=str:match('^(%d+)(,%d+)$');if not i then i,f=str,'' end
 return sign..i:reverse():gsub('(%d%d%d)','%1 '):reverse():gsub('^ ','')..f
end
local function eta(n)
 if not finite(n) or n<0 then return '--:--' end
 n=math.floor(n+0.5)
 if n>=86400 then return string.format('%d D %02d:%02d',math.floor(n/86400),math.floor(n/3600)%24,math.floor(n/60)%60) end
 if n>=3600 then return string.format('%d:%02d:%02d',math.floor(n/3600),math.floor(n/60)%60,n%60) end
 return string.format('%02d:%02d',math.floor(n/60),n%60)
end
local function bitmap(s)
 local height=s:find('[abc]') and 11 or 7
 local rows={};for y=1,height do rows[y]='' end
 for i=1,#s do
  local ch=s:sub(i,i);local narrowGlyph=narrow[ch];local width=narrowGlyph and 3 or 5
  local f=F[base[ch] or ch] or F['?'];local pad=height-7
  for y=1,height do
   local r=y-pad;local n=0
   if r>0 then n=narrowGlyph and tonumber(narrowGlyph:sub(r,r)) or tonumber(f:sub(r*2-1,r*2),16)
   elseif accented[ch] then n=tonumber(accented[ch][y],16) end
   local bits={};for j=width-1,0,-1 do bits[#bits+1]=math.floor(n/2^j)%2==1 and '1' or '0' end
   rows[y]=rows[y]..(i>1 and '0' or '')..table.concat(bits)
  end
 end
 return rows,#rows[1],height
end
local function compactBitmap(s,uniform)
 local height=uniform and 8 or (s:find('[abc]') and 8 or 5)
 local rows={};for y=1,height do rows[y]='' end
 for i=1,#s do
  local ch=s:sub(i,i);local f=compact[base[ch] or ch] or compact['?']
  for y=1,height do
   local r=y-(height-5);local n=0
   if r>0 then n=tonumber(f:sub(r,r))
   elseif ch=='a' then n=({2,5,2})[y]
   elseif ch=='b' or ch=='c' then n=({5,0,0})[y] end
   local b='';for j=2,0,-1 do b=b..(math.floor(n/2^j)%2==1 and '1' or '0') end
   rows[y]=rows[y]..(i>1 and '0' or '')..b
  end
 end
 return rows,#rows[1],height
end
-- All text is centred INSIDE its own bounding box, with one physical pixel
-- minimum padding at every edge. No independently scaled text can collide.
local function big(x,y,w,h,s,fg,bg,maxScale,small,uniform)
 if w<1 or h<1 then return false end
 s=tokens(s);if #s==0 then return true end
 local rows,pw,ph=bitmap(s)
 local pxW,pxH=w*2,h*3
 local scale=math.min(maxScale or 5,math.floor((pxW-2)/pw),math.floor((pxH-1)/ph))
 if small or scale<1 then
  rows,pw,ph=compactBitmap(s,uniform)
  scale=math.min(maxScale or 5,math.floor((pxW-2)/pw),math.floor((pxH-1)/ph))
 end
 if scale<1 then
  -- Small monitors: use the native terminal font as a fallback. Preserve
  -- large numeric values in full whenever they fit; never cut off digits.
  local t=s:gsub('a',string.char(197)):gsub('b',string.char(196)):gsub('c',string.char(214))
  if #t>w or h<1 then return false end
  B.write(screen,x+math.floor((w-#t)/2),y+math.floor((h-1)/2),t,fg,bg);return true
 end
 local ox=math.floor((pxW-pw*scale)/2);local oy=math.ceil((pxH-ph*scale)/2)
 local function pixel(px,py)
  px=math.floor((px-ox)/scale);py=math.floor((py-oy)/scale)
  return px>=0 and py>=0 and px<pw and py<ph and rows[py+1]:sub(px+1,px+1)=='1'
 end
 for r=0,h-1 do
  local a,b,c={},{},{}
  for col=0,w-1 do
   local mask=0;for i=0,5 do if pixel(col*2+i%2,r*3+math.floor(i/2)) then mask=mask+2^i end end
   local f,g=fg,bg;if mask>=32 then mask=63-mask;f,g=g,f end
   a[#a+1]=mask==0 and ' ' or string.char(128+mask);b[#b+1]=code(f);c[#c+1]=code(g)
  end
  screen.setCursorPos(x,y+r);screen.blit(table.concat(a),table.concat(b),table.concat(c))
 end
 return true
end
local function nativeText(x,y,w,h,s,fg,bg)
 if w<1 or h<1 then return false end
 local t=tokens(s):gsub('a',string.char(197)):gsub('b',string.char(196)):gsub('c',string.char(214))
 if #t>w then return false end
 B.write(screen,x+math.floor((w-#t)/2),y+math.floor((h-1)/2),t,fg,bg)
 return true
end
local function uniformText(x,y,w,h,s,fg,bg,useBitmap)
 if useBitmap then return big(x,y,w,h,s,fg,bg,1,true,true) end
 return nativeText(x,y,w,h,s,fg,bg)
end
local function logo(x,y,maxW,maxH)
 local l;for _,v in ipairs(LOGOS)do if v.w<=maxW and v.h<=maxH then l=v end end
 if not l then return 0 end
 for i,r in ipairs(l.rows)do screen.setCursorPos(x,y+i-1);screen.blit(r[1],r[2],r[3])end
 return l.w
end
local names={WAIT_CLEARANCE='INVÄNTAR KLARTECKEN',STANDBY='KLAR FÖR AVGÅNG',ASCEND='STIGER',DEPART='STIGER',CRUISE='UNDER FÄRD',ALT_HOLD='UNDER FÄRD',ALIGN='RIKTAR INFÖR ANKOMST',SEARCH_SITE='SÖKER ANKOMSTPLATS',WAIT_CAPTAIN_DECISION='ANKOMST BLOCKERAD',REALIGN='RIKTAR SKEPPET',DESCEND='SJUNKER',ARRIVED='FRAMME',HOLD='FLYGNING PAUSAD',SENSOR_RECOVERY='STABILISERAR',FAULT='FLYGNING AVBRUTEN',ESTOP='NÖDSTOPP',OFFLINE='ANSLUTNING SAKNAS'}
local function phaseColor(p)
 if p=='FAULT' or p=='ESTOP' then return C.red elseif p=='SENSOR_RECOVERY' or p=='WAIT_CLEARANCE' or p=='HOLD' or p=='REALIGN' or p=='OFFLINE' then return C.amber elseif p=='STANDBY' then return C.muted else return C.green end
end
local function heading(n)
 if not finite(n) then return nil end
 n=n%360
 local labels={'SÖDER','ÖSTER','NORR','VÄSTER'}
 local k=math.floor(n/90+0.5);if math.abs(n-k*90)<0.01 then return labels[k%4+1] end
 return number(n,0)..' GRADER'
end
-- Branding carousel. The logo and the horizontal separator are outside the
-- animated viewport. All three messages use the same bitmap font as the slides.
local brandTitles={'WeCruise','En del av WeAB Group','LZ 01 Domination'}
local brandHold,brandTransition=3,0.8
local brandStart=os.clock()
local brandView,brandCache
local mode,manualPage,menuIndex="auto",nil,1
local logoHit,buttons={},{}
local phaseKey,phaseStart=nil,0
local function brandBitmap(title,w,h)
 local t=tokens(title)
 local function layout(lines,renderer,scale)
  local result={};local pw,ph=0,0
  for _,line in ipairs(lines) do
   local rows,lw,lh=renderer(line)
   result[#result+1]={rows=rows,w=lw,h=lh}
   pw=math.max(pw,lw);ph=ph+lh
  end
  ph=ph+#result-1
  if pw*scale>w-2 or ph*scale>h-2 then return nil end
  local rows={}
  for i,line in ipairs(result) do
   if i>1 then rows[#rows+1]=string.rep('0',pw) end
   local left=math.floor((pw-line.w)/2)
   for _,r in ipairs(line.rows) do rows[#rows+1]=string.rep('0',left)..r..string.rep('0',pw-line.w-left) end
  end
  return {rows=rows,w=pw*scale,h=ph*scale,scale=scale}
 end
 -- Use the full 5x7 font whenever possible. Long headings can wrap at a space.
 for _,renderer in ipairs({bitmap,compactBitmap}) do
  for scale=2,1,-1 do
   local best=layout({t},renderer,scale)
   if best then return best end
   for i=1,#t do
    if t:sub(i,i)==' ' then
     local candidate=layout({t:sub(1,i-1),t:sub(i+1)},renderer,scale)
     if candidate and (not best or candidate.w<best.w) then best=candidate end
    end
   end
   if best then return best end
  end
 end
 -- A very narrow monitor can pan a long title rather than cut it off permanently.
 local rows,pw,ph=compactBitmap(t)
 return {rows=rows,w=pw,h=ph,scale=1}
end
local function drawBrand(now)
 local v=brandView;if not v then return end
 local pw,ph=v.w*2,v.h*3
 if not brandCache or brandCache.w~=pw or brandCache.h~=ph then
  brandCache={w=pw,h=ph,items={}}
  for i,title in ipairs(brandTitles) do brandCache.items[i]=brandBitmap(title,pw,ph) end
 end
 local period=brandHold+brandTransition
 local elapsed=math.max(0,now-brandStart)
 local idx=math.floor(elapsed/period)%#brandTitles+1
 local age=elapsed%period
 local current=brandCache.items[idx];local nextTitle=brandCache.items[idx%#brandTitles+1]
 local function pos(item,progress)
  if item.w<=pw-2 then return math.floor((pw-item.w)/2) end
  return math.floor(1-(item.w-pw+2)*clamp(progress,0,1)+0.5)
 end
 local offset=0
 if age>=brandHold then
  local u=clamp((age-brandHold)/brandTransition,0,1)
  offset=math.floor(pw*(u*u*(3-2*u))+0.5)
 end
 local ax=pos(current,age/brandHold)-offset
 local bx=pos(nextTitle,0)+pw-offset
 local ay=math.floor((ph-current.h)/2);local by=math.floor((ph-nextTitle.h)/2)
 local function lit(item,x,y,ox,oy)
  local px,py=x-ox,y-oy
  if px<0 or py<0 or px>=item.w or py>=item.h then return false end
  return item.rows[math.floor(py/item.scale)+1]:sub(math.floor(px/item.scale)+1,math.floor(px/item.scale)+1)=='1'
 end
 local fg,bg=code(C.white),code(C.head)
 for r=0,v.h-1 do
  local a,b,c={},{},{}
  for col=0,v.w-1 do
   local mask=0
   for i=0,5 do
    local x,y=col*2+i%2,r*3+math.floor(i/2)
    if x>=1 and x<pw-1 and y>=1 and y<ph-1 and (lit(current,x,y,ax,ay) or (offset>0 and lit(nextTitle,x,y,bx,by))) then mask=mask+2^i end
   end
   local f,g=fg,bg;if mask>=32 then mask=63-mask;f,g=g,f end
   a[#a+1]=mask==0 and ' ' or string.char(128+mask);b[#b+1]=f;c[#c+1]=g
  end
  screen.setCursorPos(v.x,v.y+r);screen.blit(table.concat(a),table.concat(b),table.concat(c))
 end
end
local function header(h)
 rect(1,1,W,h-1,C.head)
 local pad=h>=7 and 1 or 0
 local lw=logo(3,2,math.min(14,math.floor(W*0.23)),h-2-pad)
 if lw==0 then
  lw=math.min(8,math.floor(W/3));rect(2,2,lw,h-2,C.accent);big(2,2,lw,h-2,'WE',C.white,C.accent,2)
 end
 logoHit={x=1,y=1,w=lw+4,h=h-1}
 local x=lw+5;local w=W-x
 brandView={x=x,y=1+pad,w=w,h=h-1-2*pad}
 drawBrand(os.clock())
 rect(1,h,W,1,C.accent)
end
local function metricSlide(x,y,w,h,title,value,subtitle)
 rect(x,y,w,h,C.panel)
 if h<3 then big(x,y,w,h,value,C.white,C.panel,1);return end
 local margin=h>=13 and 1 or 0
 local th=math.min(7,math.max(h>=13 and 4 or 2,math.floor(h*0.24)))
 local sh=subtitle and math.min(5,math.max(4,math.floor(h*0.18))) or 0
 if h-th-sh-2*margin<3 then sh=0 end
 local innerW=w-2;local ty=y+margin
 big(x+1,ty,innerW,th,title,C.muted,C.panel,2)
 local vy=ty+th;local vh=h-2*margin-th-sh
 if not big(x+1,vy,innerW,vh,value,C.white,C.panel,6) then
  -- Extremely narrow screens may show an ungrouped but complete value.
  big(x+1,vy,innerW,vh,value:gsub(' ',''),C.white,C.panel,6)
 end
 if sh>0 then big(x+1,y+h-margin-sh,innerW,sh,subtitle,C.muted,C.panel,1) end
end
local function rpm(v)return finite(v) and number(math.abs(v),0) or '--' end
local function motorCell(x,y,w,h,label,v)
 if w<1 or h<1 then return end
 if w>=21 and h>=3 then
  if w<24 then label=label:gsub('AKTER','AKT'):gsub('HUVUD','HUV') end
  local nameW=math.min(w-8,math.max(math.floor(w*.62),math.ceil((#label*4+1)/2)));local valW=w-nameW-1
  big(x,y,nameW,h,label,C.muted,C.panel,1,true)
  big(x+nameW+1,y,valW,h,v,C.white,C.panel,2)
  return
 end
 if h<4 then if not big(x,y,w,h,label..' '..v,C.white,C.panel,1,true) then big(x,y,w,h,label:sub(-2)..' '..v,C.white,C.panel,1,true) end;return end
 local th=2
 big(x,y,w,th,label,C.muted,C.panel,1,true)
 big(x,y+th,w,h-th,v,C.white,C.panel,2,true)
end
local motorNames={
 {'S1','FÖR BB'},{'S2','FÖR SB'},{'S3','AKTER BB'},{'S4','AKTER SB'},
 {'M1','HUVUD BB'},{'M2','HUVUD SB'},{'T1','SIDOMOTOR'}
}
local function motorSlide(x,y,w,h,s)
 rect(x,y,w,h,C.panel)
 local motors=type(s.motors)=='table' and s.motors or {}
 if h<6 then
  local m=motorNames[math.floor(os.clock()/5)%#motorNames+1]
  if h>=2 then nativeText(x,y,w,1,m[1]..' RPM',C.muted,C.panel);big(x,y+1,w,h-1,rpm(motors[m[1]]),C.white,C.panel,1)
  else nativeText(x,y,w,h,m[1]..' '..rpm(motors[m[1]]),C.white,C.panel) end
  return
 end
 -- Schematic view: bow at top, port on left, starboard on right.
 local th=3
 if not big(x+1,y+1,w-2,th,'MOTORVARV/MIN - KOMMANDO',C.muted,C.panel,1,true) then big(x+1,y+1,w-2,th,'MOTORER VARV/MIN',C.muted,C.panel,1,true) end
 local ry=y+th+1;local rh=h-th-2
 if w<42 or rh<11 then
  local half=math.floor((w-3)/2);local step=math.floor(rh/4)
  if step<2 or half<13 then
   local m=motorNames[math.floor(os.clock()/5)%#motorNames+1]
   big(x+1,ry,w-2,math.max(1,math.floor(rh/2)),m[2]..' '..m[1],C.muted,C.panel,1,true)
   big(x+1,ry+math.max(1,math.floor(rh/2)),w-2,math.max(0,rh-math.max(1,math.floor(rh/2))),rpm(motors[m[1]]),C.white,C.panel,2,true)
   return
  end
  for i,m in ipairs(motorNames) do
   local xx=x+1+((i-1)%2)*(half+1);local yy=ry+math.floor((i-1)/2)*step
   motorCell(xx,yy,half,step,m[2]..' '..m[1],rpm(motors[m[1]]))
  end
  return
 end
 local center=math.max(12,math.floor(w*.27));local side=math.floor((w-center-4)/2)
 local cx=x+math.floor((w-center)/2);local right=x+w-1-side
 local labelH=2;local bodyH=rh-labelH
 local rowH=math.floor(bodyH/3)
 big(x+1,ry,side,labelH,'BABORD',C.accent,C.panel,1,true)
 big(right,ry,side,labelH,'STYRBORD',C.accent,C.panel,1,true)
 big(cx,ry,center,labelH,'NOS',C.white,C.panel,1,true)
 local by=ry+labelH
 -- Ship silhouette (schematic). Three rows: forward lift, aft lift, main drive.
 for r=0,bodyH-1 do
  local taper=(r==0 or r==bodyH-1) and 6 or ((r==1 or r==bodyH-2) and 3 or 0)
  local ww=math.max(1,center-taper);rect(cx+math.floor((center-ww)/2),by+r,ww,1,C.head)
 end
 local pairs={{'FRAM S1','FRAM S2','S1','S2'},{'AKTER S3','AKTER S4','S3','S4'},{'HUVUD M1','HUVUD M2','M1','M2'}}
 for i,p in ipairs(pairs) do
  local yy=by+(i-1)*rowH;local hh=i==3 and bodyH-2*rowH or rowH
  motorCell(x+1,yy,side,hh,p[1],rpm(motors[p[3]]));motorCell(right,yy,side,hh,p[2],rpm(motors[p[4]]))
  if i<3 and hh>=2 then rect(cx+2,yy+math.floor(hh/2),center-4,1,C.dim) end
  if i==3 then
   -- Centre label represents the shared lateral-drive channel, not physical placement.
   local inner=center-2
   local lab='SIDOMOTOR T1';if inner*2<51 then lab='STYR T1' end;if inner*2<29 then lab='SIDO' end
   if hh>=4 then
    big(cx+1,yy,inner,2,lab,C.muted,C.head,1,true)
    big(cx+1,yy+2,inner,hh-2,rpm(motors.T1),C.white,C.head,2,true)
   else
    if not big(cx+1,yy,inner,hh,'T1 '..rpm(motors.T1),C.white,C.head,1,true) then big(cx+1,yy,inner,hh,rpm(motors.T1),C.white,C.head,1,true) end
   end
  end
 end
end
-- A top-down schematic, matching the motor view: bow above stern. Each
-- section has its own measured fill, never an inferred or commanded volume.
local function balloonSlide(x,y,w,h,s)
 rect(x,y,w,h,C.panel)
 local zones=type(s.gasZones)=='table' and s.gasZones or {}
 local names={{'FORE','FÖR',5147},{'MID_A','MITT A',1603},{'MID_B','MITT B',1603},{'AFT','AKTER',5147}}
 local title='BALLONGER / '..grouped(s.gasVolume,0)..' M3'
 local th=h>=15 and 3 or 1
 if not big(x+1,y,w-2,th,title,C.white,C.panel,1,true) then nativeText(x,y,w,th,'BALLONGER',C.white,C.panel) end
 local bodyH=h-th
 if bodyH<4 then return end
 local step=math.floor(bodyH/4)
 local schematic=w>=42 and step>=2
 local left=schematic and math.floor(w*.32) or math.floor(w*.48)
 local right=schematic and math.floor(w*.28) or w-left-2
 local cx=x+left;local cw=w-left-right-2
 local rx=x+w-right-1
 local uniform=step>=4 and (left-1)*2>=25
 local pctScale=step>=4 and right*2>=32 and 2 or 1
 local pctBitmap=step*3>=6 and right*2>=17
 for i,item in ipairs(names) do
  local z=type(zones[item[1]])=='table' and zones[item[1]] or {}
  local cap=finite(z.capacity) and z.capacity>0 and z.capacity or item[3]
  local valid=finite(z.volume) and z.volume>=0
  local fill=valid and clamp(z.volume/cap,0,1) or nil
  local pct=fill and number(fill*100,0)..'%' or '--'
  local yy=y+th+(i-1)*step;local hh=i==4 and bodyH-3*step or step
  -- Thin gutter between zones; bow and stern taper at the ends.
  local band=math.max(1,hh-1)
  if schematic then
   -- Use the same bow-to-stern orientation as the motor diagram. The
   -- external chambers are wider, with tapered ends of the silhouette.
   local taper=(i==1 or i==4) and 1 or 3
   for row=0,band-1 do
    local endTaper=((i==1 and row==0) or (i==4 and row==band-1)) and 2 or 0
    local bx=cx+taper+endTaper;local bw=math.max(1,cw-2*(taper+endTaper))
    rect(bx,yy+row,bw,1,C.head)
    if fill then rect(bx,yy+row,math.floor(bw*fill+.5),1,C.accent) end
   end
  end
  local labelW=left-1
  if step>=2 and labelW>=13 then
   local labelH=uniform and 3 or 1
   uniformText(x+1,yy,labelW,labelH,item[2],C.muted,C.panel,uniform)
   nativeText(x+1,yy+labelH,labelW,hh-labelH,grouped(z.volume,0)..'/'..grouped(cap,0),C.white,C.panel)
  else
   uniformText(x+1,yy,labelW,hh,item[2],C.muted,C.panel,false)
  end
  if pctBitmap then big(rx,yy,right,hh,pct,C.white,C.panel,pctScale,true)
  else nativeText(rx,yy,right,hh,pct,C.white,C.panel) end
 end
end
local function coordinateSlide(x,y,w,h,s)
 rect(x,y,w,h,C.panel)
 local titleH=h>=9 and 3 or 1
 big(x,y,w,titleH,'KOORDINATER',C.muted,C.panel,1,true)
 local vals={grouped(s.x,1),grouped(s.z,1)}
 local side=w>=44 and h-titleH>=4
 local bw=side and math.floor((w-3)/2) or w-2
 local bh=side and h-titleH or math.floor((h-titleH)/2)
 if bh<1 then return end
 if side then rect(x+1+bw,y+titleH,1,bh,C.navy) end
 -- Equal scale for both coordinates, including world-border values.
 local labelH=bh>=6 and 2 or 1
 local valueH=bh-labelH
 if valueH<1 then
  for i,v in ipairs(vals) do nativeText(x+1,y+titleH+i-1,w-2,1,({'X ','Z '})[i]..v,C.white,C.panel) end
  return
 end
 local function fit(renderer)
  local scale=3
  for _,v in ipairs(vals) do local _,pw,ph=renderer(tokens(v));scale=math.min(scale,math.floor((bw*2-2)/pw),math.floor((valueH*3-1)/ph)) end
  return scale
 end
 local scale=fit(bitmap);local compactValues=scale<1
 if compactValues then scale=fit(compactBitmap) end
 for i,v in ipairs(vals) do
  local xx=side and x+1+(i-1)*(bw+1) or x+1
  local yy=side and y+titleH or y+titleH+(i-1)*bh
  if not uniformText(xx,yy,bw,labelH,({'X / ÖST-VÄST','Z / NORD-SYD'})[i],C.muted,C.panel,false) then
   nativeText(xx,yy,bw,labelH,({'X','Z'})[i],C.muted,C.panel)
  end
  if scale>=1 then big(xx,yy+labelH,bw,valueH,v,C.white,C.panel,scale,compactValues)
  elseif not nativeText(xx,yy+labelH,bw,valueH,v,C.white,C.panel) then
   nativeText(xx,yy+labelH,bw,valueH,v:gsub(' ',''),C.white,C.panel)
  end
 end
end
local function hit(b,x,y)return b.x and x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h end
local function button(x,y,w,h,label,action,useBitmap)
 if w<1 or h<1 then return end
 rect(x,y,w,h,C.panel);uniformText(x,y,w,h,label,C.white,C.panel,useBitmap)
 buttons[#buttons+1]={x=x,y=y,w=w,h=h,action=action}
end
local function menu(x,y,w,h)
 local cols=w>=34 and 2 or 1;local rowH=h>=15 and 4 or 3
 local rows=math.max(1,math.floor((h-3)/rowH));local count=cols*rows
 local maxPage=math.ceil(#Pages.manual/count);menuIndex=clamp(menuIndex,1,maxPage)
 if maxPage>1 then nativeText(x,y,w,2,menuIndex..'/'..maxPage,C.muted,C.navy) end
 local cw=math.floor((w-(cols-1))/cols)
 -- Select ONE font for the whole grid, not a different font per button.
 local useBitmap=(rowH-1)*3>=9
 for _,id in ipairs(Pages.manual) do
  local _,pw=compactBitmap(tokens(Pages.labels[id]),true)
  if pw>cw*2-2 then useBitmap=false end
 end
 for i=1,count do
  local id=Pages.manual[(menuIndex-1)*count+i];if id then
   button(x+((i-1)%cols)*(cw+1),y+2+math.floor((i-1)/cols)*rowH,cw,rowH-1,Pages.labels[id],id,useBitmap)
  end
 end
 if maxPage>1 then
  local half=math.floor((w-1)/2)
  button(x,y+h-1,half,1,'BAKÅT','prev');button(x+half+1,y+h-1,w-half-1,1,'NÄSTA','next')
 else button(x,y+h-1,w,1,'Bildspel','auto',false) end
end
local function draw()
 local w,h=mon.getSize();if not screen or w~=W or h~=H then W,H=w,h;screen=window.create(mon,1,1,W,H,false)end
 brandView=nil;buttons={};logoHit={}
 screen.setVisible(false);screen.setBackgroundColor(C.navy);screen.clear()
 local fresh=seen and os.clock()-seen<3 and status~=nil
 local s=fresh and status or {phase='OFFLINE'}
 local d=type(s.destination)=='table' and s.destination or nil
 local phase=names[s.phase] or 'OKÄND STATUS'
 if s.phase=='SEARCH_SITE' and s.siteSearch and s.siteSearch.stage=='EXHAUSTED' then phase='HÅLLER POSITION' end
 local progress=s.phase=='ARRIVED' and 1 or (d and finite(s.progress) and clamp(s.progress,0,1) or 0)
 local dest=d and type(d.label)=='string' and d.label~='' and d.label or (d and 'Destination' or (fresh and 'Ingen destination' or ''))
 -- Pending clearance is already visible in the phase; don't label the destination twice.
 if s.departurePending and s.phase~='FAULT' and s.phase~='ESTOP' and not s.recovering then phase='INVÄNTAR KLARTECKEN' elseif s.phase=='DEPART' and s.radarReady==false then phase='INVÄNTAR RADAR' end
 if s.returning and s.phase~='FAULT' and s.phase~='ESTOP' and not s.recovering then phase='ÅTERTAR POSITION' end
 local statusText=phase
 if Pages.progress(s) then statusText=phase..' / '..math.floor(progress*100+0.5)..'%' end
 if H<15 or W<20 then
  -- Small monitors still expose the logo toggle, and paginate the manual menu.
  logoHit={x=1,y=1,w=math.min(5,W),h=1};rect(1,1,logoHit.w,1,C.accent);B.write(screen,1,1,' WE ',C.white,C.accent)
  B.write(screen,logoHit.w+1,1,' WeCruise',C.white,C.navy)
  if mode=='menu' and H>=7 then menu(1,2,W,H-1)
  elseif mode=='menu' then big(1,2,W,H-1,'STÖRRE SKÄRM KRÄVS',C.amber,C.navy,1,true)
  elseif mode=='manual' and manualPage=='coordinates' then coordinateSlide(1,2,W,H-1,s)
  elseif mode=='manual' and manualPage=='balloon' then balloonSlide(1,2,W,H-1,s)
  elseif mode=='manual' and manualPage=='motors' then motorSlide(1,2,W,H-1,s)
  elseif mode=='manual' then
   local val=({x=grouped(s.x,1),z=grouped(s.z,1),altitude=number(s.y,1),clearance=number(s.hoverClearance or s.centerClearance or (not s.clearanceModel and s.groundClearance),1),speed=number(s.speed,2),heading=heading(s.heading) or '--',distance=grouped(s.distanceRemaining,0),eta=eta(s.etaSeconds),elapsed=eta(s.elapsed),balloon=grouped(s.gasVolume,0),motors=rpm((s.motors or {}).M1)})[manualPage]
   metricSlide(1,2,W,H-1,Pages.labels[manualPage],val or '--',nil)
  else
   if d then
    local dh=math.floor((H-1)/2);big(1,2,W,dh,dest,C.white,C.navy,2)
    big(1,2+dh,W,H-1-dh,phase,phaseColor(s.phase),C.navy,1)
   else big(1,2,W,H-1,phase,phaseColor(s.phase),C.navy,1) end
  end
  screen.setVisible(true);return
 end
 local hh=math.min(9,math.max(H>=34 and 7 or H>=30 and 6 or 5,math.floor(H*.17)))
 local dh=d and math.min(7,math.max(3,math.floor(H*.14))) or 0
 local sh=math.min(5,math.max(4,math.floor(H*.10)))
 local gap=H>=27 and 1 or 0
 if H-hh-dh-sh-3*gap<7 then hh=4;dh=d and 3 or 0;sh=2;gap=0 end
 header(hh)
 local dy=hh+gap+1;local sy=dy+dh+(dh>0 and gap or 0)
 if dh>0 and not big(2,dy,W-2,dh,dest,C.white,C.navy,4) then
  -- Page long destination names rather than letting them overlap status.
  local t=tokens(dest);local size=math.max(1,math.floor((W*2-6)/6));local start=1+(math.floor(os.clock()/3)%math.ceil(#t/size))*size
  big(2,dy,W-2,dh,t:sub(start,start+size-1):gsub('a','Å'):gsub('b','Ä'):gsub('c','Ö'),C.white,C.navy,2)
 end
 if not big(2,sy,W-2,sh,statusText,phaseColor(s.phase),C.navy,2) then big(2,sy,W-2,sh,phase,phaseColor(s.phase),C.navy,1) end
 local slideY=sy+sh+gap;local slideH=H-slideY+1-gap
 local key=tostring(s.phase)..':'..tostring(s.flightId)..':'..tostring(s.departurePending)
 if key~=phaseKey then phaseKey=key;phaseStart=os.clock() end
 if mode=='menu' then menu(2,slideY,W-2,slideH);screen.setVisible(true);return end
 local auto=Pages.auto(s);local id=mode=='manual' and manualPage or auto[math.floor((os.clock()-phaseStart)/5)%#auto+1]
 if mode=='manual' and slideH>=8 then
  button(2,slideY+slideH-1,W-2,1,'Bildspel','auto',false);slideH=slideH-1
 end
 local targetY=s.departureY or s.cruiseY
 local slides={
  distance={'Avstånd kvar',grouped(s.distanceRemaining,0),'block'},
  speed={'Fart',number(s.speed,2),'block/s'},
  altitude={'Höjd Y',number(s.y,1)},
  clearance={'Markfrigång',number(s.hoverClearance or s.centerClearance or (not s.clearanceModel and s.groundClearance),1),'block'},
  eta={'Beräknad tid kvar',eta(s.etaSeconds)},
  elapsed={'Färdtid',eta(s.elapsed)},
  heading={'Kurs',heading(s.heading) or '--'},
  climb={'Stigning kvar',finite(targetY) and finite(s.y) and number(math.max(0,targetY-s.y),1) or '--','block'},
  arrival={'Färdtid',eta(s.elapsed)},
  overview={'',phase},
 }
 if id=='balloon' then balloonSlide(2,slideY,W-2,slideH,s)
 elseif id=='coordinates' then coordinateSlide(2,slideY,W-2,slideH,s)
 elseif id=='motors' then motorSlide(2,slideY,W-2,slideH,s)
 elseif id~='overview' then local p=slides[id];if p then metricSlide(2,slideY,W-2,slideH,p[1],p[2],p[3]) end end
 screen.setVisible(true)
end
mon.setTextScale(0.5)
local function receive()
 local warned
 while true do
  local id,p=rednet.receive(B.protocol,1)
  if not id then pcall(B.open)
  elseif B.valid(p,'status') then
   local accepted,reason=discovery:accept(id,p.body)
   if accepted then status=p.body;seen=os.clock();warned=nil;audio:sync(p.body)
   elseif reason and reason~=warned then print(reason);warned=reason end
  end
 end
end
local dirty=true
local function touch()
 while true do
  local _,name,x,y=os.pullEvent('monitor_touch')
  if name==monitorName then
   if hit(logoHit,x,y) then
    if mode=='auto' then mode='menu';menuIndex=1 else mode='auto';manualPage=nil;phaseStart=os.clock() end
    dirty=true
   elseif mode=='menu' or mode=='manual' then
    for _,b in ipairs(buttons) do if hit(b,x,y) then
     if b.action=='auto' then mode='auto';manualPage=nil;phaseStart=os.clock()
     elseif b.action=='prev' then menuIndex=menuIndex-1 elseif b.action=='next' then menuIndex=menuIndex+1
     else mode='manual';manualPage=b.action end
     dirty=true;break
    end end
   end
  end
 end
end
local function ui()
 local lastFull=-math.huge;local bootReady=false
 while true do
  local now=os.clock();local w,h=mon.getSize()
  if dirty or now-lastFull>=0.5-1e-6 or w~=W or h~=H then
   dirty=false;draw();lastFull=now
   if not bootReady then bootReady=true;if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end end
  elseif brandView then
   -- Keep the requested branding animation independent of journey metrics.
   drawBrand(now)
  end
  sleep(0.1)
 end
end
parallel.waitForAny(receive,ui,touch,function()audio:run()end)
