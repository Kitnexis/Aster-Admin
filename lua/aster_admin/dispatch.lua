return function(commands,access,open,audit,identity,tools)
    local tell=tools.tell
    local nextAction=setmetatable({},{__mode="k"})
    local MAX_TARGETS=128

    -- Announce an action. build(viewer,anon) returns the text for one viewer, so every player
    -- reads it from their own point of view ("You slapped Bob", "Kitnexis slapped You").
    -- anon is true for viewers without "adminnotifications": they get "(Someone)" for the staff name.
    -- staff=true limits it to players with menu access. Returns true when the actor saw it.
    function tools.echo(build,staff,actor)
        MsgN("[Aster] "..build(nil,false))
        local seen=false
        for _,v in ipairs(player.GetAll()) do
            if not staff or access.allowed(v,"menu") then
                local anon=v~=actor and not access.allowed(v,"adminnotifications")
                tools.notice(v,build(v,anon))
                if v==actor then seen=true end
            end
        end
        return seen
    end

    -- Time arguments work like other admin mods: plain minutes ("30"), or a number with a unit:
    -- m minutes, h hours, d days, w weeks, y years, and they add up ("1d12h").
    -- 0, "perm" and "permanent" mean forever. Returns minutes, or nil when it cannot be read.
    local units={m=1,h=60,d=1440,w=10080,y=525600}
    local function minutesFrom(text)
        text=text:lower():gsub("%s","")
        if text=="perm" or text=="permanent" then return 0 end
        if text:match("^%d+$") then return tonumber(text) end
        local total,rest=0,text
        while rest~="" do
            local number,unit,after=rest:match("^(%d+%.?%d*)(%a)(.*)$")
            if not number or not units[unit] then return nil end
            total=total+tonumber(number)*units[unit]
            rest=after
        end
        return math.floor(total+0.5)
    end
    tools.minutesFrom=minutesFrom

    local function take(line)
        local token,rest=line:match('^"([^"]*)"%s*(.*)$')
        if not token then token,rest=line:match("^(%S+)%s*(.*)$") end
        return token or "",rest or ""
    end

    -- One player: ^ self, @ aim, $ID or $SteamID, #number (user ID), SteamID64, STEAM_ id,
    -- exact name, then a unique part of a name.
    local function findOne(p,name)
        name=string.Trim(name or "")
        if name=="" then return nil,"Name a player." end
        if name=="^" then return p end
        if name=="@" then
            local t=p:GetEyeTrace().Entity
            if IsValid(t) and t:IsPlayer() then return t end
            return nil,"Aim at a player."
        end
        if name:sub(1,1)=="$" and #name>1 then
            local key=name:sub(2)
            for _,t in ipairs(player.GetAll()) do
                if tostring(t:UserID())==key or t:SteamID()==key:upper() or t:SteamID64()==key then return t end
            end
            return nil,'No player with ID "'..key..'".'
        end
        local lower,upper=name:lower(),name:upper()
        local exact,partial={},{}
        for _,t in ipairs(player.GetAll()) do
            local nick=t:Nick():lower()
            if "#"..t:UserID()==name or t:SteamID64()==name or t:SteamID()==upper or nick==lower then
                exact[#exact+1]=t
            elseif nick:find(lower,1,true) then
                partial[#partial+1]=t
            end
        end
        if #exact==1 then return exact[1] end
        if #exact>1 or #partial>1 then return nil,'More than one player matches "'..name..'". Be more exact or use #ID.' end
        if partial[1] then return partial[1] end
        return nil,'No player matches "'..name..'".'
    end
    tools.findOne=findOne

    -- Many players: comma list of anything findOne takes, plus * (everyone), #group (exactly that group),
    -- %group (that group and groups that inherit from it) and ! in front to leave someone out.
    local function findMany(p,list)
        local chosen,wide={},false
        local first=true
        for part in (list..","):gmatch("([^,]*),") do
            part=string.Trim(part)
            if part~="" then
                local negate=part:sub(1,1)=="!" and #part>1
                if negate then part=part:sub(2) end
                if negate and first then
                    wide=true
                    for _,t in ipairs(player.GetAll()) do chosen[t]=true end
                end
                first=false
                local matched={}
                if part=="*" then
                    wide=true
                    matched=player.GetAll()
                elseif part:sub(1,1)=="%" and #part>1 then
                    wide=true
                    local group=part:sub(2)
                    if not access.groupExists(group) then return nil,'No group named "'..group..'".' end
                    for _,t in ipairs(player.GetAll()) do
                        if access.inherits(access.role(t),group) then matched[#matched+1]=t end
                    end
                elseif part:match("^#%a") then
                    -- #number stays a user ID (handled by findOne); #name is one exact group.
                    wide=true
                    local group=part:sub(2)
                    if not access.groupExists(group) then return nil,'No group named "'..group..'".' end
                    for _,t in ipairs(player.GetAll()) do
                        if access.role(t):lower()==group:lower() then matched[#matched+1]=t end
                    end
                else
                    local t,err=findOne(p,part)
                    if not t then return nil,err end
                    matched={t}
                end
                for _,t in ipairs(matched) do chosen[t]=(not negate) or nil end
            end
        end
        local result={}
        for _,t in ipairs(player.GetAll()) do if chosen[t] then result[#result+1]=t end end
        return result,wide
    end

    -- Why a player cannot be a target of this command, or nil when they can.
    local function blocked(p,spec,t)
        -- anyone=true is for harmless commands such as private messages.
        if not spec.anyone and not access.target(p,t) then return "You cannot target "..t:Nick().."." end
        if spec.other and t==p then return "You cannot target yourself with this command." end
        if spec.alive and not t:Alive() then return t:Nick().." is dead." end
        if spec.alive and tools.grip.busy(t) then return "Drop "..t:Nick().." first." end
        if spec.steam and (t:IsBot() or not t:IsFullyAuthenticated()) then return t:Nick().." is not a Steam player." end
    end

    local function fill(text,values)
        return (text:gsub("{(%w+)}",function(key) return values[key] or "" end))
    end

    local function execute(p,spec,ids,values)
        if not spec or spec.passive then return end
        if not access.allowed(p,spec.id) then return tell(p,"Permission denied.") end
        if (nextAction[p] or 0)>CurTime() then return tell(p,"Please wait a moment.") end
        nextAction[p]=CurTime()+0.35
        local args={}
        for i,arg in ipairs(spec.args) do
            local value=string.Trim(((values[i] or ""):gsub("%c"," ")))
            if value=="" and arg.default~=nil then value=tostring(arg.default) end
            if value=="" and arg.optional then
                value=nil
            elseif arg.kind=="int" then
                value=tonumber(value)
                if not value or value<arg.min or value>arg.max or value~=math.floor(value) then
                    return tell(p,arg.label.." must be a whole number from "..arg.min.." to "..arg.max..".")
                end
            elseif arg.kind=="time" then
                local minutes=minutesFrom(value)
                if not minutes or minutes<arg.min or minutes>arg.max then
                    return tell(p,arg.label..": use minutes or a time like 30, 2h, 3d, 1w. 0 means permanent.")
                end
                value=minutes
            elseif arg.kind=="steam" then
                if value:upper():match("^STEAM_%d:%d:%d+$") then value=util.SteamIDTo64(value:upper()) end
                if not tools.banPath(value) then return tell(p,"Enter a SteamID64 or STEAM_0:X:Y.") end
            elseif arg.kind=="player" then
                local t,err=findOne(p,value)
                if not t then return tell(p,arg.label..": "..err) end
                if not access.target(p,t) then return tell(p,"You cannot target "..t:Nick()..".") end
                value=t
            elseif value=="" or #value>(arg.max or 140) or (arg.kind=="word" and value:find("%s")) then
                return tell(p,"Invalid "..arg.label..". Usage: "..spec.usage)
            end
            args[arg.key]=value
        end
        if (spec.target=="none" and #ids~=0) or (spec.target~="none" and #ids<1)
            or #ids>(spec.target=="many" and MAX_TARGETS or 1) then return tell(p,"Invalid target count.") end
        local online,targets={},{}
        for _,t in ipairs(player.GetAll()) do online[t:UserID()]=t end
        for _,id in ipairs(ids) do
            local t=online[id]
            if not IsValid(t) then return tell(p,"A player left or was selected twice.") end
            online[id]=nil
            local why=blocked(p,spec,t)
            if why then return tell(p,why) end
            targets[#targets+1]=t
        end
        local actor=identity(p)
        local done,failed={},{}
        for i=1,math.max(#targets,1) do
            local t=targets[i]
            local entry={time=os.time(),actor=actor,target=t and identity(t) or {name="Server"},
                action=spec.id,reason=args.reason,minutes=args.minutes}
            local ctx=setmetatable({actor=p,target=t,args=args,entry=entry},{__index=tools})
            local ok,err=pcall(commands.handlers[spec.id],ctx)
            if not ok then
                ErrorNoHalt("[Aster] "..spec.id.." - "..tostring(err).."\n")
                return tell(p,"Command failed. See server console.")
            end
            if err then
                if #targets<=1 then return tell(p,tostring(err)) end
                failed[#failed+1]=t:Nick()..": "..tostring(err)
            else
                audit(entry)
                if t then done[#done+1]=t end
            end
        end
        if #failed>0 then tell(p,table.concat(failed,"  /  ")) end
        if #targets>0 and #done==0 then return end
        local seen=false
        if spec.echo then
            local everyone=#done>1 and #done==#player.GetAll()
            local base={}
            for k,v in pairs(args) do if not isentity(v) then base[k]=tostring(v) end end
            local text=spec.echo
            if isfunction(text) then text=text(base,args,p,done) end
            if text then
                -- Names from the viewer's point of view: You / Yourself / Themself.
                seen=tools.echo(function(viewer,anon)
                    local values=table.Copy(base)
                    values.A=viewer==p and "You" or anon and "(Someone)" or p:Nick()
                    if everyone then
                        values.T="Everyone"
                    else
                        local names={}
                        for i,t in ipairs(done) do
                            if t==p then names[i]=viewer==p and "Yourself" or "Themself"
                            elseif t==viewer then names[i]="You"
                            else names[i]=t:Nick() end
                        end
                        values.T=table.concat(names,", ")
                    end
                    for k,v in pairs(args) do
                        if isentity(v) and IsValid(v) then values[k]=v==viewer and "You" or v:Nick() end
                    end
                    return fill(text,values)
                end,spec.echoStaff,p)
            end
        end
        if not seen and not spec.quiet then
            tell(p,spec.title.." completed"..(#done>0 and " for "..#done.." player(s)." or "."))
        end
    end
    tools.execute=execute

    net.Receive("aster_action",function(bits,p)
        if bits>11000 or not access.allowed(p,"menu") then return end
        local spec=commands.byID[net.ReadString()]
        if not spec or spec.passive or spec.consoleOnly then return end
        local count=net.ReadUInt(6)
        if count>32 then return end
        local ids,values={},{}
        for i=1,count do ids[i]=net.ReadUInt(32) end
        for i=1,#spec.args do values[i]=net.ReadString() end
        execute(p,spec,ids,values)
    end)

    local consoleRun
    local function run(p,line,fromChat)
        if not IsValid(p) then return end
        local id,rest=take(string.Trim(line))
        id=id:lower()
        if id=="" or id=="menu" then return open(p) end
        if id=="help" then
            local list={}
            for _,cmd in ipairs(commands.ordered) do
                if not cmd.passive and access.allowed(p,cmd.id) then list[#list+1]=cmd.id end
            end
            tell(p,table.concat(list,", "))
            p:PrintMessage(HUD_PRINTCONSOLE,"Aster commands you can use:\n")
            for _,cmd in ipairs(commands.ordered) do
                if not cmd.passive and access.allowed(p,cmd.id) then
                    p:PrintMessage(HUD_PRINTCONSOLE,"  "..cmd.usage.."  -  "..cmd.description.."\n")
                end
            end
            p:PrintMessage(HUD_PRINTCONSOLE,"Targets: name or part of it, $ID or $SteamID, ^ you, @ aim, * everyone, #group, %group (with groups under it), !name to leave out, commas for several.\n")
            return
        end
        local spec=commands.byID[commands.alias[id] or id]
        if id=="protectgroup" or id=="unprotectgroup" then
            -- The host (single player) counts as the server console. Players: only ranks above
            -- the group may protect or unprotect it (checked in access.manage).
            if access.isHost(p) then return consoleRun(line) end
            local group=string.Trim(line:match("^%S+%s*(.*)$") or "")
            if group=="" or not access.groupExists(group) then return tell(p,"Usage: ast "..id.." <group>") end
            local on=id=="protectgroup"
            local ok,why=access.manage(p,"protect",group,"",on and "on" or "off")
            if not ok then return tell(p,why) end
            return tell(p,"You "..(on and "protected" or "unprotected").." "..group..".")
        end
        if not spec or spec.passive then return tell(p,"Use ast help to list commands.") end
        if spec.consoleOnly and fromChat then return tell(p,"This command only works in the console: ast "..spec.id) end
        local ids,values={},{}
        if spec.target~="none" then
            local name
            name,rest=take(rest)
            if name=="" and spec.selfDefault then name="^" end
            if name=="" then return tell(p,"Usage: "..spec.usage) end
            if spec.target=="one" then
                local t,err=findOne(p,name)
                if not t then return tell(p,err.." Usage: "..spec.usage) end
                ids[1]=t:UserID()
            else
                local list,wide=findMany(p,name)
                if not list then return tell(p,wide) end
                for _,t in ipairs(list) do
                    -- Group and * picks quietly skip players this command cannot touch.
                    if not wide or not blocked(p,spec,t) then ids[#ids+1]=t:UserID() end
                end
                if #ids==0 then return tell(p,"No players you can target matched.") end
            end
        end
        for i,arg in ipairs(spec.args) do
            if arg.kind=="text" then values[i],rest=rest,"" else values[i],rest=take(rest) end
        end
        if rest~="" then return tell(p,"Usage: "..spec.usage) end
        execute(p,spec,ids,values)
    end

    -- For other addons (Aster Chat's CMD tab): run an Aster command line as this player, e.g. "slay bob".
    Aster.RunCommand=function(p,line) run(p,line,true) end
    hook.Add("PlayerSay","AsterAdmin.Commands",function(p,msg,team)
        local line=string.Trim(msg)
        local first=line:sub(1,1)
        if first=="@" then
            -- @ talks to admins, @@ and @@@ send server-wide and centre messages for staff who may.
            local depth=#line:match("^@+")
            local text=string.Trim(line:sub(depth+1))
            local id=depth>=3 and "csay" or depth==2 and "tsay" or "asay"
            if id~="asay" and not access.allowed(p,id) then
                id="asay"
                text=string.Trim(line:sub(2))
            end
            if text~="" and commands.byID[id] then
                execute(p,commands.byID[id],{},{text})
                return ""
            end
        elseif first=="!" then
            local name,rest=take(line:sub(2))
            name=name:lower()
            if name=="ast" then run(p,rest,true) return ""
            elseif (name=="menu" or name=="ka") and rest=="" then open(p) return ""
            elseif name=="help" and rest=="" then run(p,"help") return ""
            elseif commands.handlers[name] or commands.alias[name] then run(p,line:sub(2),true) return "" end
        end
        -- Mute, gimp and similar chat effects hook in here so commands always work first.
        local result=hook.Run("AsterPlayerSay",p,msg,team)
        if result~=nil then return result end
    end)
    -- Server console (and rcon): rank commands with full rights. This is the only place
    -- that can change members of protected groups or turn protection on and off.
    consoleRun=function(line)
        local id,rest=take(string.Trim(line))
        id=id:lower()
        local function say(text) MsgN("[Aster] "..text) end
        local function steamOf(name)
            if name:upper():match("^STEAM_%d:%d:%d+$") then return util.SteamIDTo64(name:upper()) end
            if name:match("^7656119%d+$") and #name==17 then return name end
            if name=="^" or name=="@" or name=="" then return nil,"Name a player or SteamID." end
            local t,err=findOne(nil,name)
            if not t then return nil,err end
            return t:SteamID64()
        end
        local function nameOf(steam)
            for _,t in ipairs(player.GetAll()) do if t:SteamID64()==steam then return t:Nick() end end
            return util.SteamIDFrom64(steam)
        end
        local function staff(text)
            say(text)
            for _,v in ipairs(player.GetAll()) do
                if access.allowed(v,"menu") then tools.notice(v,text) end
            end
        end
        local who,group
        if id=="adduser" or id=="adduserid" then
            who,rest=take(rest)
            group=take(rest)
            local steam,err=steamOf(who)
            if not steam then return say(err) end
            if group=="" then return say("Usage: ast "..id.." <player or SteamID> <group>") end
            local ok,why=access.console("member",group,steam)
            if not ok then return say(why) end
            return staff("(Console) added "..nameOf(steam).." to group "..group)
        elseif id=="removeuser" or id=="removeuserid" then
            who=take(rest)
            local steam,err=steamOf(who)
            if not steam then return say(err) end
            local current=access.memberOf(steam)
            if not current then return say("This player has no Aster group. Their native group is used.") end
            local ok,why=access.console("member",current,steam,"native")
            if not ok then return say(why) end
            return staff("(Console) removed "..nameOf(steam).." from group "..current)
        elseif id=="protectgroup" or id=="unprotectgroup" then
            group=take(rest)
            if group=="" or not access.groupExists(group) then return say("Usage: ast "..id.." <group>") end
            local on=id=="protectgroup"
            local ok,why=access.console("protect",group,"",on and "on" or "off")
            if not ok then return say(why) end
            return staff("(Console) "..(on and "protected" or "unprotected").." group "..group..
                (on and ". Only higher ranks can change it now." or "."))
        end
        say("Server console commands: ast adduser <player or SteamID> <group>, ast removeuser <player or SteamID>,"..
            " ast protectgroup <group>, ast unprotectgroup <group>")
    end
    concommand.Add("ast",function(p,_,args,raw)
        local line=raw or table.concat(args or {}," ")
        if not IsValid(p) then return consoleRun(line) end
        run(p,line)
    end,
        nil,"Open Aster or run ast <command> <target> [arguments]")
end
