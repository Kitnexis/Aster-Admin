--[[ Aster's Lua functions for other addons and server config. They work on server and client.

    Aster sets each player's Garry's Mod usergroup to their Aster rank and tells CAMI the rank
    ladder, so ply:GetUserGroup(), ply:IsAdmin(), ply:IsSuperAdmin() and every CAMI addon
    (DarkRP, FPP, ...) follow Aster's ranks. IsAdmin() is true for admin and every rank above it,
    IsSuperAdmin() for superadmin and above (coowner, owner).

    Aster.GetRank(ply)            -> the player's rank name, e.g. "moderator"
    Aster.GetRankLabel(ply)       -> the rank's label, e.g. "Co-Owner" (for coowner)
    Aster.IsRank(ply, "a", "b")   -> true if the rank is exactly one of these
    Aster.HasRank(ply, "moderator") -> true for moderator and every rank above it in the ladder
    Aster.AtLeast(ply, "moderator") -> same idea, but compares priority numbers (also works for
                                       ranks on a separate branch, like VIP ranks)
    Aster.Can(ply, "ban")         -> true if the player has that Aster permission (server only)
    Aster.GetRanks()              -> table: rank name -> { parent=, priority=, label= }

    DarkRP job, moderators and up only (put this in darkrpmodification jobs.lua):
        TEAM_SWAT = DarkRP.createJob("SWAT", {
            ...
            customCheck = function(ply) return Aster.HasRank(ply, "moderator") end,
            CustomCheckFailMsg = "Only moderators and up can be SWAT.",
        })

    Only for some ranks (for example two VIP ranks):
        customCheck = function(ply) return Aster.IsRank(ply, "vip", "vipplus") end,
]]
Aster=Aster or {}
local ranks=Aster.ranksTable or {}
Aster.ranksTable=ranks

function Aster.GetRank(ply)
    if not IsValid(ply) or not ply:IsPlayer() then return "user" end
    return ply:GetUserGroup()
end
-- The rank's label, what players see: "Co-Owner" for coowner. Custom ranks get one too.
function Aster.GetRankLabel(ply)
    local rank=Aster.GetRank(ply)
    return ranks[rank] and ranks[rank].label or rank
end
function Aster.IsRank(ply,...)
    local rank=Aster.GetRank(ply)
    for _,name in ipairs({...}) do
        if rank==name then return true end
    end
    return false
end
function Aster.HasRank(ply,rank)
    return CAMI.UsergroupInherits(Aster.GetRank(ply),rank)
end
function Aster.AtLeast(ply,rank)
    local mine,need=ranks[Aster.GetRank(ply)],ranks[rank]
    if not mine or not need then return Aster.HasRank(ply,rank) end
    return mine.priority>=need.priority
end
function Aster.GetRanks() return ranks end
-- Server only: Aster's own permission check. Set by access.lua.
function Aster.Can(ply,permission)
    if CLIENT or not Aster.allowed or not IsValid(ply) then return false end
    return Aster.allowed(ply,permission)==true
end

-- Rank ladder from the server: kept here and registered with CAMI on both sides,
-- so inheritance (and IsAdmin) also works on the client, for example in DarkRP's job menu.
local registered={}
function Aster.setRanks(list)
    for name in pairs(ranks) do ranks[name]=nil end
    local seen={}
    for _,r in ipairs(list) do
        ranks[r.name]={parent=r.parent,priority=r.priority,label=r.label or r.name,tag=r.tag or "",tagColor=r.tagColor or ""}
        seen[r.name]=true
        CAMI.RegisterUsergroup({Name=r.name,Inherits=r.parent~="" and r.parent or "user"},"Aster")
        registered[r.name]=true
    end
    -- Ranks Aster registered before but that no longer exist (Garry's Mod's own three stay).
    for name in pairs(registered) do
        if not seen[name] and name~="user" and name~="admin" and name~="superadmin" then
            CAMI.UnregisterUsergroup(name,"Aster")
            registered[name]=nil
        end
    end
end
if CLIENT then
    net.Receive("aster_ranks",function() Aster.setRanks(net.ReadTable()) end)
end

-- IsAdmin / IsSuperAdmin follow the rank ladder instead of only the exact names.
local meta=FindMetaTable("Player")
function meta:IsSuperAdmin() return CAMI.UsergroupInherits(self:GetUserGroup(),"superadmin") end
function meta:IsAdmin() return CAMI.UsergroupInherits(self:GetUserGroup(),"admin") end

--[[ Settings tabs from other addons, shown in Aster's menu under Settings (client only).
    Aster.AddSettingsTab({
        id = "astchat",                   -- unique; adding the same id again replaces it
        title = "Chat",                   -- the tab's name
        permissions = {"Aster Chat Settings"}, -- shown when the player has any of these (CAMI privileges work)
        scroll = true,                    -- the page scrolls (DScrollPanel)
        build = function(page, u, w, h, allow) ... return reload end, -- reload runs when Settings opens
    })
    u is Aster's UI kit (u.line, u.button, u.input, u.text, u.heading, colours u.ink, u.accent...).
]]
Aster.SettingsTabs=Aster.SettingsTabs or {}
function Aster.AddSettingsTab(tab)
    for i,existing in ipairs(Aster.SettingsTabs) do
        if existing.id==tab.id then Aster.SettingsTabs[i]=tab return end
    end
    Aster.SettingsTabs[#Aster.SettingsTabs+1]=tab
end
