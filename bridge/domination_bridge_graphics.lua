-- Pocket Bridge uses the terminal's native font and this calibrated palette.
local palette={0xf9f7f2,0xe9a856,0x0096a9,0x00bcd4,0xd9d6d3,0x76d5b0,0x125461,0x24374b,0xa8bacb,0x00899a,0xc9c2bd,0x172637,0x596c78,0x143a45,0xe16e70,0x101c2c}
local G={C={white=1,amber=2,accent=8,panel=128,muted=256,head=2048,red=16384,navy=32768}}
function G.palette(t)
 if t.setPaletteColor and t.isColor and t.isColor() then
  for i,v in ipairs(palette) do t.setPaletteColor(2^(i-1),v) end
 end
end
return G
