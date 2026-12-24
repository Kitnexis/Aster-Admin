util.AddNetworkString("aster_open")
util.AddNetworkString("aster_action")
file.CreateDir("kitnexis_admin")

-- Other addons can take a message instead of chat (Aster Chat's CMD tab): hook "Aster.Redirect"
-- (player, text) returning true means it was handled.
local function tell(p, message)
    if hook.Run("Aster.Redirect", p, message) then return end
    p:ChatPrint("[Aster] " .. message)
end

local commands=include("aster_admin/commands.lua")
local db=include("aster_admin/records.lua")
local access=include("aster_admin/access.lua")(commands,db)

local function sendRules(p)
    local allowed,targets={},{}
    for _,cmd in ipairs(commands.ordered) do allowed[cmd.id]=access.allowed(p,cmd.id) end
    for _,t in ipairs(player.GetAll()) do
        if access.target(p,t) then targets[tostring(t:UserID())]=true end
    end
    net.WriteTable({allowed=allowed,targets=targets})
end
util.AddNetworkString("aster_targets")
local refresh=setmetatable({},{__mode="k"})
net.Receive("aster_targets",function(_,p)
    if not access.allowed(p,"menu") or (refresh[p] or 0)>CurTime() then return end
    refresh[p]=CurTime()+0.5
    net.Start("aster_targets")
    sendRules(p)
    net.Send(p)
end)

local function open(p)
    if not IsValid(p) then return end
    local allowed=access.allowed(p,"menu")
    file.Write("aster_admin/menu_server.txt",os.date("%H:%M:%S").." menu allowed="..tostring(allowed).."\n")
    if not allowed then return tell(p, "Admin access required.") end
    net.Start("aster_open")
    net.WriteTable(commands.published)
    sendRules(p)
    net.Send(p)
end

local function identity(p)
    return {name = p:Nick(), steam = p:SteamID64(), session = p:UserID()}
end

-- Store only the expiry here. Reasons and actor details stay in the audit log.
-- A permanent ban stores the largest 32-bit time, so every reader still sees a number.
local PERMANENT = 4294967295
file.CreateDir("kitnexis_admin/bans")
local function banPath(steam)
    if type(steam) == "string" and #steam == 17 and steam:match("^%d+$") then
        return "kitnexis_admin/bans/" .. steam .. ".txt"
    end
end

local function activeBan(path)
    if not path then return end
    local untilTime = tonumber(file.Read(path, "DATA") or "")
    if untilTime and untilTime > os.time() then return untilTime end
    if untilTime then file.Delete(path) end
end

-- Full ban record, kept for appeals: who was banned, by whom, why, when and until when.
-- The expiry file above stays the source of truth for whether a ban is active.
sql.Query([[CREATE TABLE IF NOT EXISTS ka_ban_info (steam TEXT PRIMARY KEY, name TEXT, admin TEXT,
    admin_steam TEXT, reason TEXT, start INTEGER, unban INTEGER)]])
local function banInfo(steam)
    local rows = sql.Query("SELECT * FROM ka_ban_info WHERE steam=" .. sql.SQLStr(steam))
    return rows and rows[1] or nil
end

-- minutes 0 means permanent. info = {name=, admin=, adminSteam=, reason=}.
-- Returns the stored expiry or nil and a reason.
local function writeBan(steam, minutes, info)
    local path = banPath(steam)
    if not path then return nil, "Invalid SteamID64." end
    local expiry = minutes == 0 and PERMANENT or os.time() + minutes * 60
    file.Write(path, tostring(expiry))
    if activeBan(path) ~= expiry then return nil, "Ban could not be saved." end
    info = info or {}
    local q = sql.SQLStr
    sql.Query("REPLACE INTO ka_ban_info VALUES (" .. q(steam) .. "," .. q(info.name or steam) .. "," ..
        q(info.admin or "(Console)") .. "," .. q(info.adminSteam or "") .. "," .. q(info.reason or "") .. "," ..
        os.time() .. "," .. expiry .. ")")
    return expiry
end
local function clearBan(steam)
    sql.Query("DELETE FROM ka_ban_info WHERE steam=" .. sql.SQLStr(steam))
end

-- "2 days 3 hours", "45 minutes"...
local function duration(seconds)
    local parts = {}
    for _, unit in ipairs({{"year", 31536000}, {"week", 604800}, {"day", 86400}, {"hour", 3600}, {"minute", 60}}) do
        local n = math.floor(seconds / unit[2])
        if n > 0 then
            parts[#parts + 1] = n .. " " .. unit[1] .. (n == 1 and "" or "s")
            seconds = seconds - n * unit[2]
        end
        if #parts == 2 then break end
    end
    return #parts > 0 and table.concat(parts, " ") or "less than a minute"
end
local function banLength(minutes)
    if minutes == 0 then return "permanently" end
    return "for " .. duration(minutes * 60)
end

db.directory(access.allowed,activeBan,banPath)

-- What a banned player sees when they try to join. Server owners can change the text in
-- garrysmod/data/aster_admin/banmessage.txt. Lines starting with ; are notes and are not shown.
local BAN_TEMPLATE = [[
==========================================
YOU ARE BANNED FROM {{SERVER_NAME}}
==========================================

Player:  {{PLAYER_NAME}}
Reason:  {{REASON}}
Banned by:  {{BANNED_BY}}

Banned on:  {{BAN_START}}
Ban length:  {{BAN_LENGTH}}
Ends:  {{BAN_END}}
Time left:  {{TIME_LEFT}}

------------------------------------------
Think this ban is a mistake? Appeal at:
{{APPEAL_URL}}
Include your SteamID:  {{STEAMID}}
------------------------------------------]]
-- Web address for the {{APPEAL_URL}} word. Set it in the menu: Settings, Server.
local appealURL = CreateConVar("aster_appeal_url", "", FCVAR_ARCHIVE, "Ban appeal page shown on the ban screen")
if not file.Exists("aster_admin/banmessage.txt", "DATA") then
    file.Write("aster_admin/banmessage.txt", BAN_TEMPLATE)
end
local function banMessage(steam, expiry)
    local template = file.Read("aster_admin/banmessage.txt", "DATA") or BAN_TEMPLATE
    local lines = {}
    for line in (template .. "\n"):gmatch("([^\n]*)\n") do
        if line:sub(1, 1) ~= ";" then lines[#lines + 1] = line end
    end
    local info = banInfo(steam) or {}
    local start = tonumber(info.start)
    local permanent = expiry == PERMANENT
    local appeal = string.Trim(appealURL:GetString())
    local values = {
        REASON = (info.reason and info.reason ~= "") and info.reason or "(No reason given)",
        TIME_LEFT = permanent and "Permanent" or duration(expiry - os.time()),
        BAN_LENGTH = permanent and "Permanent" or start and duration(expiry - start) or "(Unknown)",
        BAN_END = permanent and "Never" or os.date("%Y-%m-%d %H:%M", expiry),
        BANNED_BY = info.admin or "(Unknown)",
        BAN_START = start and os.date("%Y-%m-%d %H:%M", start) or "(Unknown)",
        PLAYER_NAME = info.name or "(Unknown)",
        SERVER_NAME = GetHostName(),
        APPEAL_URL = appeal ~= "" and appeal or "(Ask the staff team)",
        STEAMID = util.SteamIDFrom64(steam),
        STEAMID64 = steam,
    }
    return (string.Trim(table.concat(lines, "\n")):gsub("{{([%w_]+)}}", function(key) return values[key] end))
end

hook.Add("CheckPassword", "AsterAdmin.Bans", function(steam)
    local expiry = activeBan(banPath(steam))
    if expiry then return false, banMessage(steam, expiry) end
end)

util.AddNetworkString("aster_notice")
-- channel: where a chat addon (AstChat) should show it: "pm", "staff" or "" (normal chat).
local function notice(recipients, text, channel)
    local list = (istable(recipients) and not recipients.IsValid) and recipients or { recipients }
    local rest = {}
    for _, p in ipairs(list) do
        if IsValid(p) and not hook.Run("Aster.Redirect", p, text) then rest[#rest + 1] = p end
    end
    if #rest == 0 then return end
    net.Start("aster_notice")
    net.WriteString(text)
    net.WriteString(channel or "")
    net.Send(rest)
end

local logAction=include("aster_admin/logs.lua")(access.allowed)
local function audit(entry)
    db.record(entry)
    logAction(entry)
    file.Append("kitnexis_admin/actions.txt", util.TableToJSON(entry) .. "\n")
end

util.AddNetworkString("aster_rules")
access.install(audit,identity,tell,sendRules)

local returns = {}
local function clearReturn(p)
    local saved = returns[p]
    if saved and saved.release and IsValid(p) then p:Freeze(false) end
    returns[p] = nil
end
hook.Add("PlayerDeath", "AsterAdmin.ClearReturn", clearReturn)
hook.Add("PlayerDisconnected", "AsterAdmin.ClearReturn", function(p) returns[p]=nil end)

local function hull(p, start, finish, ignore)
    local mins,maxs = p:GetHull()
    return util.TraceHull({start=start, endpos=finish, mins=mins, maxs=maxs,
        mask=MASK_PLAYERSOLID, filter=ignore or p})
end

local function clearAt(p,pos)
    if not util.IsInWorld(pos) then return false end
    local trace = hull(p,pos,pos)
    return not trace.Hit and not trace.StartSolid and not trace.AllSolid
end

local function nearby(p,anchor)
    local origin = anchor:GetPos() + Vector(0,0,2)
    local yaw = anchor:EyeAngles().y
    for _,offset in ipairs({0,45,-45,90,-90,135,-135,180}) do
        local point = origin + Angle(0,yaw+offset,0):Forward()*72
        local path = hull(p,origin,point,{anchor,p})
        if not path.Hit and not path.StartSolid then
            local ground = hull(p,point,point-Vector(0,0,66))
            if ground.Hit and not ground.StartSolid and not ground.HitSky and
                ground.HitNormal.z >= 0.7 and not (IsValid(ground.Entity) and ground.Entity:IsPlayer()) then
                local pos = ground.HitPos + Vector(0,0,1)
                if clearAt(p,pos) then return pos end
            end
        end
    end
end

local function teleport(actor,target,action)
    local going = action=="goto"
    local mover = going and actor or target
    local anchor = going and target or actor
    local saved = returns[mover]
    local pos
    if mover:InVehicle() then return "Exit the vehicle first." end
    if action=="return" then
        if not saved then return "No saved position for this player." end
        pos = saved.pos
        if not clearAt(mover,pos) then return "Return position blocked. Try again later." end
        clearReturn(mover)
    else
        if target==actor then return "Select another player." end
        if not actor:Alive() or anchor:InVehicle() then return "Both players must be alive and on foot." end
        pos = nearby(mover,anchor)
        if not pos then return "No clear landing spot nearby." end
        local release = saved and saved.release
        if action=="freezebring" and not mover:IsFrozen() then
            mover:Freeze(true)
            release = true
        end
        returns[mover] = {pos=mover:GetPos(),release=release}
    end
    mover:SetPos(pos)
    mover:SetLocalVelocity(vector_origin)
end

-- Move a player somewhere and remember where they were, so return works.
local function place(mover,pos)
    if mover:InVehicle() then mover:ExitVehicle() end
    local saved = returns[mover]
    returns[mover] = {pos=mover:GetPos(),release=saved and saved.release}
    mover:SetPos(pos)
    mover:SetLocalVelocity(vector_origin)
end

local grip=include("aster_admin/grip.lua")(access,audit,identity,tell,clearAt)
local function freeze(t,enabled)
    if returns[t] then returns[t].release=false end
    if not enabled then grip.release(t) end
    t:Freeze(enabled)
end
include("aster_admin/bans.lua")(access,activeBan,banPath)
include("aster_admin/maps.lua")(access)
include("aster_admin/whitelist.lua").install(access,audit,identity)
include("aster_admin/settings.lua")(access,audit,identity,BAN_TEMPLATE)
include("aster_admin/motd.lua").install(access,audit,identity)
include("aster_admin/reasons.lua").install(access,audit,identity)
-- For other addons (AstWarn's automatic bans...): Aster.Ban(steamID64, minutes, reason, byName).
-- 0 minutes = permanent. Online players are kicked with the ban screen.
function Aster.Ban(steam,minutes,reason,by)
    local expiry,why=writeBan(steam,math.max(0,math.floor(tonumber(minutes) or 0)),{admin=by or "(Console)",reason=reason})
    if not expiry then return false,why end
    audit({time=os.time(),actor={name=by or "(Console)",steam=""},target={steam=steam},action="ban",reason=reason,
        minutes=minutes,expires=expiry})
    for _,p in ipairs(player.GetAll()) do
        if p:SteamID64()==steam then p:Kick(banMessage(steam,expiry)) end
    end
    return true
end
-- Warnings from AstWarn go into Aster's logs and the player's history (Players tab).
hook.Add("AstWarn.Warned","AsterAdmin",function(steam,name,admin,reason)
    audit({time=os.time(),actor=IsValid(admin) and identity(admin) or {name="(Console)",steam=""},
        target={steam=steam,name=name or steam},action="warn",reason=reason})
end)
include("aster_admin/dispatch.lua")(commands,access,open,audit,identity,{
    tell=tell,teleport=teleport,freeze=freeze,grip=grip,activeBan=activeBan,banPath=banPath,
    writeBan=writeBan,clearBan=clearBan,banLength=banLength,banMessage=banMessage,PERMANENT=PERMANENT,notice=notice,place=place,nearby=nearby,
    clearAt=clearAt,access=access,identity=identity,audit=audit
})
return true
