local categories={
    {"all","All events"},{"alert","Alerts"},{"spawn","Spawn logs"},{"lock","Prop locks"},
    {"connect","Connections"},{"death","Deaths"},{"weapon","Weapons"},{"mod","Moderation"},
    {"staff","Staff actions"},{"rules","Permissions"},{"server","Server"},{"chat","Chat"}
}
local titles={}
for _,item in ipairs(categories) do titles[item[1]]=item[2] end

if SERVER then
    local q=sql.SQLStr
    local function run(query)
        local result=sql.Query(query)
        if result==false then ErrorNoHalt("[Aster logs] "..sql.LastError().."\n") end
        return result
    end
    run([[CREATE TABLE IF NOT EXISTS ka_server_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT, stamp INTEGER, category TEXT, action TEXT,
        actor TEXT, actorid TEXT, subject TEXT, targetid TEXT, detail TEXT, map TEXT)]])
    run("CREATE INDEX IF NOT EXISTS ka_log_category ON ka_server_logs(category,id)")
    local pending,touched={},{}
    local function flush()
        if #pending==0 then return end
        sql.Begin()
        for _,statement in ipairs(pending) do run(statement) end
        for category in pairs(touched) do
            local where="category="..q(category)
            run("DELETE FROM ka_server_logs WHERE "..where.." AND id < (SELECT id FROM ka_server_logs WHERE "..
                where.." ORDER BY id DESC LIMIT 1 OFFSET 1999)")
        end
        sql.Commit()
        pending,touched={},{}
    end
    timer.Create("AsterAdmin.FlushLogs",2,0,flush)
    local function record(category,action,actor,actorid,subject,targetid,detail)
        local values={os.time(),q(category),q(action),q(actor or ""),q(actorid or ""),
            q(subject or ""),q(targetid or ""),q(detail or ""),q(game.GetMap())}
        pending[#pending+1]="INSERT INTO ka_server_logs VALUES (NULL,"..table.concat(values,",")..")"
        touched[category]=true
        if #pending>=128 then flush() end
    end
    -- For other addons (Aster Chat's chat log): Aster.Log("chat", action, actorName, actorSteamID64, subject, targetSteamID64, text)
    Aster.Log=function(category,action,actor,actorid,subject,targetid,detail)
        if not titles[category] then category="server" end
        record(category,action,actor,actorid,subject,targetid,detail)
    end

    local function listen(name,callback)
        hook.Add(name,"AsterAdmin.Log."..name,callback)
    end
    util.AddNetworkString("aster_activity_alert")
    local limits={
        Prop={label="Prop burst",verb="spawned",seconds=5,
            count=CreateConVar("aster_alert_spawns","10",FCVAR_ARCHIVE,"Prop spawns in 5 seconds to alert staff (0 disables)",0,200)},
        Unfrozen={label="Mass unfreeze",verb="unfroze",seconds=3,
            count=CreateConVar("aster_alert_unfreezes","15",FCVAR_ARCHIVE,"Distinct props unfrozen in 3 seconds to alert staff (0 disables)",0,200)}
    }
    local activity={}
    local access
    local function detect(action,p,ent,location)
        local rule=limits[action]
        if not rule or not access then return end
        if action=="Unfrozen" and not ent:GetClass():match("^prop_physics") then return end
        local threshold=rule.count:GetInt()
        if threshold==0 then return end
        local now=RealTime()
        activity[p]=activity[p] or {}
        local state=activity[p][action]
        if not state then
            state={events={},quietUntil=0,sequence=0}
            activity[p][action]=state
        end
        if now<state.quietUntil then return end

        -- Spawns count successful callbacks. Unfreezes count each entity only once.
        state.sequence=state.sequence+1
        local key=action=="Prop" and state.sequence or ent:EntIndex()
        state.events[key]=now
        local count=0
        for id,stamp in pairs(state.events) do
            if now-stamp>rule.seconds then state.events[id]=nil else count=count+1 end
        end
        if count<threshold then return end
        state.events={}
        state.quietUntil=now+30
        local summary=string.format("%s %d prop%s in %ds",rule.verb,count,count==1 and "" or "s",rule.seconds)
        record("alert",rule.label,p:Nick(),p:SteamID64(),summary,nil,location)
        local recipients={}
        for _,staff in ipairs(player.GetAll()) do
            if access(staff,"alerts") and not staff:IsBot() then recipients[#recipients+1]=staff end
        end
        if #recipients==0 then return end
        net.Start("aster_activity_alert")
        net.WriteString(p:Nick())
        net.WriteString(summary)
        net.Send(recipients)
    end

    local function object(category,action,p,ent,model)
        if not IsValid(p) or not IsValid(ent) then return end
        local pos=ent:GetPos()
        local location=string.format("%s #%d   (%d, %d, %d)",ent:GetClass(),ent:EntIndex(),pos.x,pos.y,pos.z)
        record(category,action,p:Nick(),p:SteamID64(),model or ent:GetModel() or ent:GetClass(),nil,location)
        detect(action,p,ent,location)
    end
    for _,kind in ipairs({"Prop","Ragdoll","Effect"}) do
        listen("PlayerSpawned"..kind,function(p,model,ent) object("spawn",kind,p,ent,model) end)
    end
    for _,kind in ipairs({"NPC","Vehicle","SENT","SWEP"}) do
        listen("PlayerSpawned"..kind,function(p,ent) object("spawn",kind,p,ent) end)
    end
    listen("PlayerFrozeObject",function(p,ent) object("lock","Frozen",p,ent) end)
    listen("PlayerUnfrozeObject",function(p,ent) object("lock","Unfrozen",p,ent) end)
    listen("PlayerInitialSpawn",function(p) record("connect","Joined",p:Nick(),p:SteamID64()) end)
    listen("PlayerDisconnected",function(p)
        activity[p]=nil
        record("connect","Left",p:Nick(),p:SteamID64())
    end)
    local function weaponEvent(action,p,wep)
        if not IsValid(p) or not IsValid(wep) then return end
        record("weapon",action,p:Nick(),p:SteamID64(),wep:GetClass())
    end
    listen("WeaponEquip",function(wep,p) weaponEvent("Equipped",p,wep) end)
    listen("PlayerDroppedWeapon",function(p,wep) weaponEvent("Dropped",p,wep) end)

    -- Capture damage before the gamemode can strip or switch weapons.
    local fatal=setmetatable({}, {__mode="k"})
    local damageKinds={
        {DMG_FALL,"Fall"},{DMG_DROWN,"Drowning"},{DMG_VEHICLE,"Vehicle"},
        {DMG_CRUSH,"Crush"},{DMG_BLAST,"Blast"},{DMG_BURN,"Burn"},
        {DMG_BULLET,"Bullet",true},{DMG_BUCKSHOT,"Buckshot",true},
        {DMG_CLUB,"Melee",true},{DMG_SLASH,"Slash",true}
    }
    listen("DoPlayerDeath",function(victim,attacker,dmg)
        local kind,direct="Damage",false
        for _,item in ipairs(damageKinds) do
            if item[1] and dmg:IsDamageType(item[1]) then kind,direct=item[2],item[3] break end
        end
        local source=dmg:GetInflictor()
        local weapon=dmg.GetWeapon and dmg:GetWeapon()
        local tool
        if IsValid(weapon) and weapon:IsWeapon() then
            tool=weapon:GetClass()
        elseif direct and source==attacker and IsValid(attacker) and attacker:IsPlayer() then
            local held=attacker:GetActiveWeapon()
            if IsValid(held) then tool=held:GetClass().." (inferred)" end
        end
        fatal[victim]={kind=kind,tool=tool,damage=dmg:GetDamage(),attacker=attacker,time=CurTime()}
    end)
    listen("PlayerSpawn",function(p) fatal[p]=nil end)
    listen("PlayerDeath",function(victim,inflictor,attacker)
        local hit=fatal[victim]
        fatal[victim]=nil
        if hit and (hit.attacker~=attacker or CurTime()-hit.time>0.5) then hit=nil end
        local source=IsValid(inflictor) and inflictor:GetClass() or nil
        if source=="player" or source=="worldspawn" then source=nil end
        local info=hit and hit.tool or source or ""
        if hit then
            if source and source~=info then info=info.."   /   "..source end
            if info~="" then info=info.."   •   " end
            info=info..string.format("%s   •   %.1f damage",hit.kind,hit.damage)
        end
        if info=="" then info="Unknown source" end
        if IsValid(attacker) and attacker:IsVehicle() and IsValid(attacker:GetDriver()) then
            attacker=attacker:GetDriver()
        end
        local playerKill=IsValid(attacker) and attacker:IsPlayer()
        local actor=playerKill and attacker:Nick() or (IsValid(attacker) and attacker:GetClass() or "World")
        record("death",attacker==victim and "Self-inflicted" or "Killed",actor,playerKill and attacker:SteamID64(),
            victim:Nick(),victim:SteamID64(),info)
    end)
    listen("InitPostEntity",function() record("server","Map loaded","Server") end)
    listen("PostCleanupMap",function() record("server","Map cleaned","Server") end)
    listen("ShutDown",function() record("server","Session ended","Server") flush() end)

    return function(allowed)
        access=allowed
        local throttle=setmetatable({}, {__mode="k"})
        util.AddNetworkString("aster_history")
        net.Receive("aster_history",function(bits,p)
            if bits>800 or not IsValid(p) or not allowed(p,"logs") then return end
            local now=CurTime()
            local slot=math.max(now,throttle[p] or 0)
            if slot>now+0.8 then return end
            throttle[p]=slot+0.2
            local category=net.ReadString()
            local search=net.ReadString()
            local cursor=net.ReadUInt(32)
            local token=net.ReadUInt(16)
            if not titles[category] or #search>64 then return end
            flush()
            local where=category=="all" and "1" or "category="..q(category)
            if cursor>0 then where=where.." AND id<"..cursor end
            if search~="" then
                where=where..[[ AND instr(lower(actor||' '||actorid||' '||subject||' '||targetid||
                    ' '||action||' '||detail||' '||map),lower(]]..q(search).."))>0"
            end
            local rows=run("SELECT * FROM ka_server_logs WHERE "..where.." ORDER BY id DESC LIMIT 26")
            if rows==false then return end
            rows=rows or {}
            net.Start("aster_history")
            net.WriteUInt(token,16)
            net.WriteUInt(#rows>25 and tonumber(rows[25].id) or 0,32)
            net.WriteUInt(math.min(#rows,25),5)
            for i=1,math.min(#rows,25) do
                local row=rows[i]
                net.WriteUInt(tonumber(row.stamp),32)
                for _,key in ipairs({"category","action","actor","actorid","subject","targetid","detail","map"}) do
                    net.WriteString(row[key])
                end
            end
            net.Send(p)
        end)
        local types={warn="mod",kick="mod",ban="mod",unban="mod",permission="rules",
            mute="mod",unmute="mod",gag="mod",ungag="mod",jail="mod",unjail="mod",jailtp="mod",
            votekick="mod",voteban="mod",jailwhitelist="rules",settings="rules"}
        return function(entry)
            local detail=entry.minutes and (entry.minutes.." min   ") or ""
            record(types[entry.action] or "staff",entry.action,entry.actor.name,entry.actor.steam,
                entry.target.name or entry.target.steam,entry.target.steam,detail..(entry.reason or ""))
        end
    end
end

-- Native HUD notices also work while the menu is closed.
net.Receive("aster_activity_alert",function()
    local name=net.ReadString():gsub("%c"," ")
    local summary=net.ReadString()
    if cookie.GetString("aster_activity_notices","On")=="Off" then return end
    notification.AddLegacy("[Aster] "..name.." "..summary,NOTIFY_HINT,8)
end)

-- Client viewer
local show,token=nil,0
net.Receive("aster_history",function()
    if net.ReadUInt(16)~=token or not show then return end
    local cursor=net.ReadUInt(32)
    local rows={}
    for i=1,net.ReadUInt(5) do
        local row={time=net.ReadUInt(32)}
        for _,key in ipairs({"category","action","actor","actorid","subject","targetid","detail","map"}) do
            row[key]=net.ReadString()
        end
        rows[i]=row
    end
    show(rows,cursor)
end)

-- Category, search and page are kept for the whole game session.
local memory={category="all",search="",stack={},cursor=0}
return function(root,w,h,widget,button,label,line,colors,u)
    local ink,panel,tile,mint,white,muted=unpack(colors)
    local width=math.min(184,math.floor(w*.24))
    local rail=widget("DScrollPanel",root,6,8,width,h-16)
    local x=width+14
    local body=w-x-12
    local category,search,stack,cursor=memory.category,memory.search,memory.stack,memory.cursor
    local input=widget("DTextEntry",root,x,12,body-166,34)
    input:SetFont("KA_Body")
    input:SetPlaceholderText("Player, SteamID64, model, map…")
    input:SetText(memory.search)
    local feed=widget("DScrollPanel",root,x,58,body,h-116)
    local older,newer
    local function request()
        token=(token+1)%65536
        older:SetEnabled(false)
        newer:SetEnabled(false)
        memory.category,memory.search,memory.stack,memory.cursor=category,search,stack,cursor
        u.saveScroll(feed)
        feed:Clear()
        local deadline=RealTime()+3
        line(feed,44,function()
            label(RealTime()<deadline and "Loading…" or "No response. Select Refresh to retry.",8,22,muted)
        end)
        net.Start("aster_history")
        net.WriteString(category)
        net.WriteString(search)
        net.WriteUInt(cursor,32)
        net.WriteUInt(token,16)
        net.SendToServer()
    end
    local function latest(selected)
        local value=string.Trim(input:GetValue())
        if #value>64 then return u.message(root,"Search","Use up to 64 characters.") end
        if type(selected)=="string" then category=selected end
        search,stack,cursor=value,{},0
        request()
    end
    input.OnEnter=function() latest() end
    button(root,w-170,12,74,34,"Search",mint,latest)
    button(root,w-90,12,78,34,"Refresh",white,latest)
    for _,item in ipairs(categories) do
        line(rail,37,function(self,rw,rh)
            local active=item[1]==category
            if active or self:IsHovered() then draw.RoundedBox(6,0,0,rw,rh,tile) end
            if active then draw.RoundedBox(1,0,8,3,21,mint) end
            label(item[2],9,18,active and mint or white,"Body")
        end,function()
            latest(item[1])
        end)
    end
    local nextCursor=0
    newer=button(root,x,h-47,84,34,"‹ Newer",white,function()
        if #stack==0 then return end
        cursor=table.remove(stack)
        request()
    end)
    older=button(root,w-96,h-47,84,34,"Older ›",white,function()
        if nextCursor==0 then return end
        table.insert(stack,cursor)
        cursor=nextCursor
        request()
    end)
    root.Paint=function(_,rw,rh)
        draw.RoundedBox(9,0,0,rw,rh,panel)
        label("Page "..(#stack+1),x+body/2,h-30,muted,"Small",TEXT_ALIGN_CENTER)
    end
    show=function(rows,following)
        if not IsValid(root) then return end
        nextCursor=following
        newer:SetEnabled(#stack>0)
        older:SetEnabled(following>0)
        feed:Clear()
        if #rows==0 then line(feed,44,function() label("No matching events.",8,22,muted) end) end
        for _,row in ipairs(rows) do
            local title=titles[row.category].."   /   "..row.action
            local who=row.actor..(row.subject~="" and "   →   "..row.subject or "")
            local info=row.detail~="" and row.detail or row.actorid
            if row.category=="server" then info=row.map end
            if row.category=="weapon" then info=row.actor end
            if row.category=="death" then who,info=info,who end
            if row.category=="weapon" then who=row.subject end
            local id=row.targetid~="" and row.targetid or row.actorid
            local stamp=os.date("%d %b  %H:%M:%S",row.time)
            local card=line(feed,82,function(self,rw,rh)
                draw.RoundedBox(7,0,0,rw,rh,self:IsHovered() and tile or ink)
                label(title,12,17,mint,"Small")
                label(stamp,rw-12,17,muted,"Small",TEXT_ALIGN_RIGHT)
                label(who,12,40,white)
                label(info,12,64,muted,"Small")
            end,function()
                if id~="" then SetClipboardText(id) end
            end)
            card:SetTooltip(who.."\n"..info.."\nMap: "..row.map..(id~="" and "\nClick to copy "..id or ""))
        end
        u.restoreScroll(feed,"logs:"..category..":"..search..":"..cursor)
    end

    -- Opening the tab reloads the same category, search and page as last time.
    return function() request() end
end

