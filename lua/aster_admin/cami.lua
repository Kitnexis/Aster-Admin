-- CAMI: the shared interface admin mods use so other addons (DarkRP, FPP, ...) can read ranks
-- and ask "may this player do X?". Written for Aster, following the CAMI standard
-- (github.com/glua/CAMI). Several addons ship their own copy: the newest version wins, and a
-- newer copy keeps every usergroup and privilege registered before it loaded.
local version=20211019
if CAMI and CAMI.Version and CAMI.Version>=version then return end

CAMI=CAMI or {}
CAMI.Version=version

local usergroups=CAMI.GetUsergroups and CAMI.GetUsergroups() or {
    user={Name="user",Inherits="user",CAMI_Source="Garry's Mod"},
    admin={Name="admin",Inherits="user",CAMI_Source="Garry's Mod"},
    superadmin={Name="superadmin",Inherits="admin",CAMI_Source="Garry's Mod"},
}
local privileges=CAMI.GetPrivileges and CAMI.GetPrivileges() or {}

---------------------------------------------------------------- usergroups
function CAMI.RegisterUsergroup(usergroup,source)
    if source then usergroup.CAMI_Source=tostring(source) end
    usergroups[usergroup.Name]=usergroup
    hook.Call("CAMI.OnUsergroupRegistered",nil,usergroup,source)
    return usergroup
end
function CAMI.UnregisterUsergroup(name,source)
    local usergroup=usergroups[name]
    if not usergroup then return false end
    usergroups[name]=nil
    hook.Call("CAMI.OnUsergroupUnregistered",nil,usergroup,source)
    return true
end
function CAMI.GetUsergroups() return usergroups end
function CAMI.GetUsergroup(name) return usergroups[name] end
-- True when usergroup is ancestor or inherits from it (directly or further up).
function CAMI.UsergroupInherits(name,ancestor)
    for _=1,64 do
        if name==ancestor then return true end
        local usergroup=usergroups[name]
        if not usergroup or usergroup.Inherits==name then return false end
        name=usergroup.Inherits
    end
    return false
end
function CAMI.InheritanceRoot(name)
    for _=1,64 do
        local usergroup=usergroups[name]
        if not usergroup then return end
        if usergroup.Inherits==name then return name end
        name=usergroup.Inherits
    end
end

---------------------------------------------------------------- privileges
function CAMI.RegisterPrivilege(privilege)
    privileges[privilege.Name]=privilege
    hook.Call("CAMI.OnPrivilegeRegistered",nil,privilege)
    return privilege
end
function CAMI.UnregisterPrivilege(name)
    local privilege=privileges[name]
    if not privilege then return false end
    privileges[name]=nil
    hook.Call("CAMI.OnPrivilegeUnregistered",nil,privilege)
    return true
end
function CAMI.GetPrivileges() return privileges end
function CAMI.GetPrivilege(name) return privileges[name] end

---------------------------------------------------------------- access checks
-- Used when no admin mod answers: the privilege's MinAccess (user, admin or superadmin)
-- decides, following usergroup inheritance.
local fallback={
    ["CAMI.PlayerHasAccess"]=function(_,actor,name,callback,_,extra)
        if not IsValid(actor) then return callback(true,"Fallback.") end
        local privilege=privileges[name]
        local need=privilege and privilege.MinAccess or extra and extra.Fallback
        if need=="user" then return callback(true,"Fallback.") end
        if need=="admin" then return callback(actor:IsAdmin(),"Fallback.") end
        if need=="superadmin" then return callback(actor:IsSuperAdmin(),"Fallback.") end
        if need then return callback(CAMI.UsergroupInherits(actor:GetUserGroup(),need),"Fallback.") end
        callback(false,"Fallback.")
    end,
    ["CAMI.SteamIDHasAccess"]=function(_,_,_,callback)
        callback(false,"No information available.")
    end,
}
-- Without a callback the answer is returned right away (admin mods must answer immediately then).
function CAMI.PlayerHasAccess(actor,name,callback,target,extra)
    local has,reason
    local answer=callback or function(h,r) has,reason=h,r end
    hook.Call("CAMI.PlayerHasAccess",fallback,actor,name,answer,target,extra)
    if callback~=nil then return end
    if has==nil then
        error("CAMI.PlayerHasAccess: no immediate answer for privilege \""..tostring(name).."\".",2)
    end
    return has,reason
end
function CAMI.GetPlayersWithAccess(name,callback,target,extra)
    local all=player.GetAll()
    local allowed,waiting={},#all
    if waiting==0 then return callback(allowed) end
    for _,p in ipairs(all) do
        CAMI.PlayerHasAccess(p,name,function(has)
            if has then allowed[#allowed+1]=p end
            waiting=waiting-1
            if waiting==0 then callback(allowed) end
        end,target,extra)
    end
end
function CAMI.SteamIDHasAccess(actor,name,callback,target,extra)
    hook.Call("CAMI.SteamIDHasAccess",fallback,actor,name,callback,target,extra)
end

---------------------------------------------------------------- change signals
function CAMI.SignalUserGroupChanged(ply,old,new,source)
    hook.Call("CAMI.PlayerUsergroupChanged",nil,ply,old,new,source)
end
function CAMI.SignalSteamIDUserGroupChanged(steam,old,new,source)
    hook.Call("CAMI.SteamIDUsergroupChanged",nil,steam,old,new,source)
end
