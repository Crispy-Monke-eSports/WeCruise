-- WeCruise Passenger Audio System. Read-only Rednet listener, separate from FCS.
-- wecruise-auto-discovery
local B=require('domination_bus')
local Audio=require('domination_audio_service')
local args={...}
local audio=Audio.new('audio',wecruise_peripheral or args[2])
local discovery=B.discovery(os.clock,os.epoch and function()return os.epoch('utc')end,wecruise_core_id or tonumber(args[1]))
pcall(B.open)
print('Audio | väntar på Core')
local function receive()
 local warned
 while true do
  local id,p=rednet.receive(B.protocol,1)
  if not id then pcall(B.open)
  elseif B.valid(p,'status') then
   local accepted,reason=discovery:accept(id,p.body)
   if accepted then warned=nil;audio:sync(p.body)
   elseif reason and reason~=warned then print(reason);warned=reason end
  end
 end
end
if type(wecruise_boot_ready)=='function' then wecruise_boot_ready() end
parallel.waitForAny(receive,function()audio:run()end)
