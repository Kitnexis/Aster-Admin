local base="aster_admin/"
local realm=SERVER and "server" or "client"
file.CreateDir("aster_admin")
local report=base..realm..".txt"
file.Write(report,os.date("%Y-%m-%d %H:%M:%S").."  starting\n")
local function boot()
    if SERVER then
        AddCSLuaFile("autorun/aster_admin.lua")
        for _,name in ipairs({"client","ui","console","groups","directory","logs","bans","hud","maps","jailfield","whitelist","settings","motd","reasons"}) do
            AddCSLuaFile(base..name..".lua")
        end
    end
    -- CAMI and Aster's public functions first, on both sides, so other addons can use them.
    if SERVER then
        AddCSLuaFile(base.."cami.lua")
        AddCSLuaFile(base.."api.lua")
        AddCSLuaFile(base.."chattags.lua")
    end
    include(base.."cami.lua")
    include(base.."api.lua")
    include(base.."chattags.lua")
    local ready=include(base..realm..".lua")
    if ready~=true then error("Aster "..realm.." startup did not complete. Check Lua errors.") end
end
local ok,why=xpcall(boot,debug.traceback)
if ok then
    file.Append(report,"ready\n")
else
    file.Append(report,tostring(why).."\n")
    ErrorNoHalt("[Aster] "..tostring(why).."\n")
end
