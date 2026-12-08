-- Owned state values. Writers publish whole tables; readers treat published
-- views as read-only. copy() is used at legacy mutating-module boundaries.
local S={}
function S.copy(value,seen)
 if type(value)~='table' then return value end
 seen=seen or {}
 if seen[value] then return seen[value] end
 local out={};seen[value]=out
 for k,v in pairs(value) do out[k]=S.copy(v,seen) end
 return out
end
function S.new(initial)
 local value=S.copy(initial);local revision=0
 local store={}
 function store:view() return value,revision end
 function store:publish(nextValue)
  value=S.copy(nextValue);revision=revision+1;return revision
 end
 function store:snapshot() return S.copy(value),revision end
 return store
end
return S
