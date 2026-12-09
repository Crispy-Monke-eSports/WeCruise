-- Load the previous fixed-layout module and all of its original dependencies
-- without sharing state, configuration or package entries with the current Core.
return function(directory,module)
 local oldPath=package.path
 local function takeModules()
  local out={}
  for name,value in pairs(package.loaded) do
   if name:match('^domination_') then out[name]=value;package.loaded[name]=nil end
  end
  return out
 end
 local current=takeModules()
 package.path=directory..'/?.lua'
 local ok,result=pcall(require,module)
 takeModules()
 package.path=oldPath
 for name,value in pairs(current) do package.loaded[name]=value end
 return assert(ok and result,result)
end
