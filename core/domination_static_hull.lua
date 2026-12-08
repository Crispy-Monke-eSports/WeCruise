-- Original exterior lower faces after removing the union of rotor voxels.
-- Only changed Z rows are stored. No interpolation across patch rows.
-- Not a current interior, material, mass or upper-surface model.
local H=require('domination_hull_profile')
local S={profileId='lz01-charlie-static-underside-v2',sourceSha256=H.sourceSha256,
 occupiedBlocks=32388,occupiedColumns=3706,removedBlocks=542,
 lowerSha256='40146c17dab0f94030fddbd0ba6b9f54674a3429590d05b6c58ce8fe0defcf09'}
local lower=[[
-42 .................DGIIJJJJJIIGGGFFD
-41 .................CGIIJJJJJIIGEFFEC
-38 ......DF.B.DBBB..B9IIJJJJJII9AJJIB
-37 ......DD.B...DBB.A98IJJJJJI89AABBB
-36 ......FD..B...DBBA988JJJJJ889AADCB
-35 ......FD..B....DBA9887JJJ7889AAABA
-34 ......FDD.B.....BB98877J77889AAAA9
-33 ......F.D.B.....DB98877K778899A776
-32 ..BBBBB.DDBFFFF.JB9887777788997444
-31 BB.....BDBDDDDDFFB9887777788974443
-30 ........CDDDDDDDDB9887777788744333
-29 FF.....BDBDDDDDBBB9887777787443333
-28 ..FFFFB.DDBBBBB.JB9887777787443332
-27 ......B.D.F....JIB9887777787443322
-26 ......BDD.F....JBB9887777774433322
-25 ......BD..F....DBB9887777774433222
-24 ......BD..F...DBBI9887777774433222
-23 ......DB.F...DBBJI9887777774432221
-22 ......DB.F.DBBBJJJI887777764332221
22 ......DF.B.DBBB...KJGFDC8432211110
23 ......DD.B...DBB...LIGEA8433211111
24 ......FD..B...DBB..LIGFA9433211111
25 ......FD..B....DB..MJHGA9433211111
26 ......FDD.B.....BB.NJIGA9543221111
27 ......F.D.B.....DBCDDDCA9543221111
28 ..BBBBB.DDBFFFF..B..KIHA8543222111
29 BB.....BDBDDDDDFFB..LIHA8543222111
30 ........CDDDDDDDDBDDDDDA8643322211
31 FF.....BDBDDDDDBBB...KIA9643322221
32 ..FFFFB.DDBBBBB..B...LKA9744332222
33 ......B.D.F.....DBCDDDCA8644332222
34 ......BDD.F.....BB....KB9844332222
35 ......BD..F....DB.....KBA844433222
36 ......BD..F...DBB.....LBA974433322
37 ......DB.F...DBB......NKB974433332
38 ......DB.F.DBBB........LB964433333
]]
S.lowerRows={}
for z,row in pairs(H.lowerRows) do S.lowerRows[z]=row end
for z,row in lower:gmatch('(-?%d+) ([%.%w]+)') do
 assert(#row==34 and S.lowerRows[tonumber(z)],'Invalid static hull patch')
 S.lowerRows[tonumber(z)]=row..row:sub(1,33):reverse()
end
local alphabet='0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
function S.column(x,z)
 if x%1~=0 or z%1~=0 or x< -33 or x>33 or z< -49 or z>52 then return nil end
 local low=S.lowerRows[z]:sub(x+34,x+34)
 if low=='.' then return nil end
 return assert(alphabet:find(low,1,true))-1
end
return S
