-- 测试服务边界：内存 DataStore 与可注入失败，强制校验 JSON 键类型并执行真实 JSON 往返序列化
local serde=require("@lune/serde")
local Mock={}
local serial=0
local function AssertDataStoreJsonSafe(value,path)
 local t=type(value)
 if t=="string" or t=="boolean" then return end
 if t=="number" then
  assert(value==value and math.abs(value)<math.huge,"Non-finite number in DataStore at "..path)
  return
 end
 assert(t=="table","Unsupported type '"..t.."' in DataStore at "..path)
 local strCount,numCount,maxNum=0,0,0
 for k,v in value do
  local kt=type(k)
  if kt=="string" then
   strCount+=1
  elseif kt=="number" then
   assert(k>=1 and k%1==0,"Non-array numeric key '"..tostring(k).."' in DataStore at "..path)
   numCount+=1
   if k>maxNum then maxNum=k end
  else
   error("Non-string/number key '"..kt.."' in DataStore at "..path)
  end
  assert(not (strCount>0 and numCount>0),"Mixed string+number keys in DataStore at "..path)
  AssertDataStoreJsonSafe(v,path.."."..tostring(k))
 end
 if numCount>0 then
  assert(maxNum==numCount,"Sparse numeric array keys in DataStore at "..path)
 end
end
Mock.HttpService={GenerateGUID=function() serial+=1;return "test-"..serial end}
Mock.DataStoreTool={SafeUpdate=function(store,key,transform)
 assert(type(key)=="string","DataStore key must be string")
 if store.fail then return false,nil end
 local current=store.values[key]
 local metadata=store.metadata[key] or {}
 local info={GetMetadata=function() return table.clone(metadata) end,GetUserIds=function() return {} end}
 local value,_,nextMetadata=transform(current,info)
 if value~=nil then
  AssertDataStoreJsonSafe(value,"root")
  store.values[key]=serde.decode("json",serde.encode("json",value))
  store.metadata[key]=nextMetadata
 end
 return true,store.values[key]
end}
function Mock.NewStore() return {values={},metadata={},fail=false} end
return Mock
