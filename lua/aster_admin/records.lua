-- Server-local SQLite. SteamID64 is always stored and sent as text.
local db = {}
local q = sql.SQLStr
local function run(statement)
    local result=sql.Query(statement)
    if result==false then ErrorNoHalt("[Aster] " .. sql.LastError() .. "\n") end
    return result
end
run([[CREATE TABLE IF NOT EXISTS ka_profiles (
    steam TEXT PRIMARY KEY, nickname TEXT NOT NULL, first_seen INTEGER, last_seen INTEGER)]])
run([[CREATE TABLE IF NOT EXISTS ka_events (
    event_id INTEGER PRIMARY KEY, steam TEXT, stamp INTEGER, actor TEXT, action TEXT, reason TEXT, minutes INTEGER)]])
run("CREATE INDEX IF NOT EXISTS ka_events_player ON ka_events(steam,event_id)")
run("CREATE INDEX IF NOT EXISTS ka_last_seen ON ka_profiles(last_seen)")
run("CREATE TABLE IF NOT EXISTS ka_admin_denied (command TEXT PRIMARY KEY)")

local function valid(id)
    return type(id)=="string" and #id==17 and id:match("^%d+$")
end
local function remember(p)
    if not IsValid(p) or p:IsBot() or not p:IsFullyAuthenticated() then return end
    local id=p:SteamID64()
    if not valid(id) then return end
    local stamp=os.time()
    run("INSERT OR IGNORE INTO ka_profiles VALUES ("..q(id)..","..q(p:Nick())..","..stamp..","..stamp..")")
    run("UPDATE ka_profiles SET nickname="..q(p:Nick())..",last_seen="..stamp.." WHERE steam="..q(id))
end
hook.Add("PlayerAuthed","AsterAdmin.RecordAuth",remember)
hook.Add("PlayerInitialSpawn","AsterAdmin.RecordSpawn",remember)
hook.Add("PlayerDisconnected","AsterAdmin.RecordExit",remember)
hook.Add("ShutDown","AsterAdmin.RecordShutdown",function()
    for _,p in ipairs(player.GetAll()) do remember(p) end
end)
for _,p in ipairs(player.GetAll()) do remember(p) end

local tracked={warn=true,ban=true,unban=true,kick=true}
function db.record(entry)
    local id=entry.target.steam
    if not tracked[entry.action] or not valid(id) then return end
    run("INSERT INTO ka_events (steam,stamp,actor,action,reason,minutes) VALUES ("..
        q(id)..","..entry.time..","..q(entry.actor.name)..","..q(entry.action)..","..
        q(entry.reason or "")..","..(entry.minutes or 0)..")")
end

function db.denied()
    local rows=run("SELECT command FROM ka_admin_denied")
    if rows==false then return nil end
    local denied={}
    for _,row in ipairs(rows or {}) do denied[row.command]=true end
    return denied
end

function db.directory(allowed,activeBan,banPath)
    util.AddNetworkString("aster_directory")
    local nextRead=setmetatable({}, {__mode="k"})
    net.Receive("aster_directory",function(bits,p)
        if bits>800 or not IsValid(p) or not allowed(p,"players") then return end
        local now=CurTime()
        local nextSlot=math.max(now,nextRead[p] or 0)
        if nextSlot>now+0.6 then return end
        nextRead[p]=nextSlot+0.15
        local mode=net.ReadString()
        local query=net.ReadString()
        local page=net.ReadUInt(16)
        if #query>64 then return end
        local rows
        if mode=="history" and valid(query) then
            rows=run("SELECT * FROM ka_events WHERE steam="..q(query).." ORDER BY event_id DESC LIMIT 21 OFFSET "..page*20)
        elseif mode=="players" then
            local needle=q(query)
            rows=run("SELECT * FROM ka_profiles WHERE instr(lower(nickname),lower("..needle.."))>0 OR instr(steam,"..
                needle..")>0 ORDER BY last_seen DESC,steam LIMIT 21 OFFSET "..page*20)
        else return end
        if rows==false then return end
        rows=rows or {}
        net.Start("aster_directory")
        net.WriteString(mode)
        net.WriteString(query)
        net.WriteUInt(page,16)
        net.WriteBool(#rows>20)
        net.WriteUInt(math.min(#rows,20),5)
        for i=1,math.min(#rows,20) do
            local row=rows[i]
            if mode=="players" then
                net.WriteString(row.steam)
                net.WriteString(row.nickname)
                net.WriteUInt(tonumber(row.first_seen),32)
                net.WriteUInt(tonumber(row.last_seen),32)
                net.WriteUInt(activeBan(banPath(row.steam)) or 0,32)
            else
                net.WriteUInt(tonumber(row.stamp),32)
                net.WriteString(row.actor)
                net.WriteString(row.action)
                net.WriteString(row.reason)
                net.WriteUInt(tonumber(row.minutes),16)
            end
        end
        net.Send(p)
    end)
end
return db

