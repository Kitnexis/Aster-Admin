-- Server-wide votes. Players answer with their number keys (1-9).
return function(add)
    util.AddNetworkString("aster_vote")
    util.AddNetworkString("aster_vote_cast")
    local ratio=CreateConVar("aster_vote_ratio","0.6",FCVAR_ARCHIVE,"Share of yes votes needed for votekick and voteban",0,1)
    local minimum=CreateConVar("aster_vote_minimum","2",FCVAR_ARCHIVE,"Fewest votes needed for votekick, voteban and votemap",1,64)
    local SECONDS=25
    local active,serial,pendingMap=nil,0,nil

    local function broadcast(vote)
        net.Start("aster_vote")
        net.WriteBool(vote~=nil)
        if vote then
            net.WriteUInt(vote.id,16)
            net.WriteString(vote.title)
            net.WriteUInt(#vote.options,4)
            for _,option in ipairs(vote.options) do net.WriteString(option) end
            net.WriteFloat(vote.ends)
        end
        net.Broadcast()
    end
    local function finish(cancelled)
        local vote=active
        if not vote then return end
        active=nil
        timer.Remove("AsterAdmin.Vote")
        broadcast(nil)
        if cancelled then return end
        local counts,total={},0
        for i=1,#vote.options do counts[i]=0 end
        for p,choice in pairs(vote.ballots) do
            if IsValid(p) then counts[choice]=counts[choice]+1 total=total+1 end
        end
        local best,bestCount=nil,0
        for i,n in ipairs(counts) do
            if n>bestCount then best,bestCount=i,n elseif n==bestCount then best=nil end
        end
        local summary={}
        for i,option in ipairs(vote.options) do summary[i]=option.." ("..counts[i]..")" end
        vote.notice(player.GetAll(),"Vote \""..vote.title.."\" ended: "..table.concat(summary,", ")..".")
        vote.done(counts,total,best)
    end
    local function start(c,title,options,done)
        if active then return "Another vote is running. Use !stopvote to end it." end
        if pendingMap then return "A map change is pending. Use !veto first." end
        serial=serial%65535+1
        active={id=serial,title=title,options=options,ends=CurTime()+SECONDS,ballots={},done=done,notice=c.notice}
        timer.Create("AsterAdmin.Vote",SECONDS,1,function() finish(false) end)
        broadcast(active)
    end
    net.Receive("aster_vote_cast",function(_,p)
        local id,choice=net.ReadUInt(16),net.ReadUInt(4)
        if not active or active.id~=id or choice<1 or choice>#active.options then return end
        active.ballots[p]=choice
    end)
    hook.Add("PlayerInitialSpawn","AsterAdmin.Vote",function(p)
        if active then timer.Simple(2,function() if IsValid(p) and active then broadcast(active) end end) end
    end)

    local function words(text)
        local list={}
        local rest=string.Trim(text)
        while rest~="" do
            local token,after=rest:match('^"([^"]*)"%s*(.*)$')
            if not token then token,after=rest:match("^(%S+)%s*(.*)$") end
            if token~="" then list[#list+1]=token end
            rest=after or ""
        end
        return list
    end

    add({id="vote",title="Vote",category="Voting",target="none",
        description='Ask everyone a question. Example: !vote "Play hide and seek?" Yes No',
        echo="{A} started a vote",
        args={{kind="text",key="question",label='"Question" option option...',max=240}}},function(c)
        local list=words(c.args.question)
        local title=table.remove(list,1)
        if not title or #list<2 or #list>9 then return 'Give a question in quotes and 2-9 options.' end
        return start(c,title,list,function() end)
    end)

    add({id="votekick",title="Vote kick",category="Voting",other=true,
        description="Let everyone vote on kicking a player.",echo="{A} started a vote to kick {T}",
        args={{kind="text",key="reason",label="Reason",max=140}}},function(c)
        local t,reason=c.target,c.args.reason
        return start(c,"Kick "..t:Nick().."? ("..reason..")",{"Yes","No"},function(counts,total)
            if total<minimum:GetInt() or counts[1]/math.max(total,1)<ratio:GetFloat() then
                return c.notice(player.GetAll(),"Not enough yes votes. "..(IsValid(t) and t:Nick() or "The player").." stays.")
            end
            if IsValid(t) then
                c.notice(player.GetAll(),t:Nick().." was vote kicked.")
                c.audit({time=os.time(),actor=c.entry.actor,target=c.identity(t),action="kick",reason="Vote kick: "..reason})
                t:Kick("Vote kicked: "..reason)
            end
        end)
    end)

    add({id="voteban",title="Vote ban",category="Voting",other=true,steam=true,
        description="Let everyone vote on banning a player.",echo="{A} started a vote to ban {T}",
        args={{kind="int",key="minutes",label="Minutes",min=1,max=10080,default=1440},
            {kind="text",key="reason",label="Reason",max=140}}},function(c)
        local t,reason,minutes=c.target,c.args.reason,c.args.minutes
        local who=c.identity(t)
        return start(c,"Ban "..t:Nick().." for "..minutes.." min? ("..reason..")",{"Yes","No"},function(counts,total)
            if total<minimum:GetInt() or counts[1]/math.max(total,1)<ratio:GetFloat() then
                return c.notice(player.GetAll(),"Not enough yes votes. "..who.name.." is not banned.")
            end
            local expiry=c.writeBan(who.steam,minutes,{name=who.name,admin="Vote started by "..c.entry.actor.name,
                adminSteam=c.entry.actor.steam,reason="Vote ban: "..reason})
            if not expiry then return end
            c.notice(player.GetAll(),who.name.." was vote banned "..c.banLength(minutes)..".")
            c.audit({time=os.time(),actor=c.entry.actor,target=who,action="ban",reason="Vote ban: "..reason,
                minutes=minutes,expires=expiry})
            if IsValid(t) then t:Kick(c.banMessage(who.steam,expiry)) end
        end)
    end)

    add({id="votemap2",title="Staff map vote",category="Voting",target="none",
        description="Let everyone pick the next map from a list. Staff can !veto the result.",
        echo="{A} started a map vote",
        args={{kind="text",key="maps",label="Maps (2-9, separated by spaces)",max=240}}},function(c)
        local list=words(c.args.maps)
        if #list<2 or #list>9 then return "Give 2-9 map names." end
        for i,map in ipairs(list) do
            map=map:lower():gsub("%.bsp$","")
            if not map:match("^[%w_%-]+$") or not file.Exists("maps/"..map..".bsp","GAME") then
                return "Map "..map.." is not installed on the server."
            end
            list[i]=map
        end
        return start(c,"Next map?",list,function(counts,total,best)
            if not best or total<minimum:GetInt() then
                return c.notice(player.GetAll(),"No clear winner. The map stays.")
            end
            pendingMap=list[best]
            c.notice(player.GetAll(),"Changing to "..pendingMap.." in 10 seconds. Staff can type !veto to cancel.")
            timer.Create("AsterAdmin.VoteMap",10,1,function()
                local map=pendingMap
                pendingMap=nil
                if map then RunConsoleCommand("changelevel",map) end
            end)
        end)
    end)

    -- Player map votes: anyone types !votemap <map>. When enough players want the same map
    -- (aster_votemap_ratio of everyone online, and at least aster_votemap_minimum votes),
    -- the map changes after 10 seconds unless staff type !veto. !votemap alone lists the maps.
    local wanted={}
    local mapRatio=CreateConVar("aster_votemap_ratio","0.4",FCVAR_ARCHIVE,"Share of players needed for a player map vote",0,1)
    local mapMinimum=CreateConVar("aster_votemap_minimum","3",FCVAR_ARCHIVE,"Fewest player votes for a player map vote",1,64)
    hook.Add("PlayerDisconnected","AsterAdmin.VoteMap",function(p) wanted[p]=nil end)
    add({id="votemap",playerCommand=true,title="Vote for a map",category="Voting",target="none",quiet=true,
        description="Vote for the next map. Type it alone to see the maps.",
        args={{kind="word",key="map",label="Map",max=64,optional=true}}},function(c)
        local p=c.actor
        if not c.args.map then
            local maps=file.Find("maps/*.bsp","GAME")
            p:PrintMessage(HUD_PRINTCONSOLE,"Maps you can vote for:\n")
            for _,name in ipairs(maps) do p:PrintMessage(HUD_PRINTCONSOLE,"  "..name:sub(1,-5).."\n") end
            c.tell(p,#maps.." maps are listed in your console. Vote with !votemap <map>.")
            return
        end
        if pendingMap then return "A map change is already pending." end
        local map=c.args.map:lower():gsub("%.bsp$","")
        if not map:match("^[%w_%-]+$") or not file.Exists("maps/"..map..".bsp","GAME") then
            return "Map "..map.." is not installed on the server."
        end
        if map==game.GetMap() then return "You are already on that map." end
        wanted[p]=map
        local count=0
        for v,choice in pairs(wanted) do if IsValid(v) and choice==map then count=count+1 end end
        local needed=math.max(mapMinimum:GetInt(),math.ceil(#player.GetAll()*mapRatio:GetFloat()))
        c.notice(player.GetAll(),p:Nick().." voted for "..map.." ("..count.."/"..needed..").")
        if count>=needed then
            wanted={}
            pendingMap=map
            c.notice(player.GetAll(),"Vote passed. Changing to "..map.." in 10 seconds. Staff can type !veto to cancel.")
            timer.Create("AsterAdmin.VoteMap",10,1,function()
                local next=pendingMap
                pendingMap=nil
                if next then RunConsoleCommand("changelevel",next) end
            end)
        end
    end)

    add({id="veto",title="Veto map",category="Voting",target="none",
        description="Cancel a map change won by a vote.",echo="{A} vetoed the map change"},function()
        if not pendingMap then return "No map change is pending." end
        pendingMap=nil
        timer.Remove("AsterAdmin.VoteMap")
    end)

    add({id="stopvote",title="Stop vote",category="Voting",target="none",
        description="End the running vote without a result.",echo="{A} stopped the vote"},function()
        if not active then return "No vote is running." end
        finish(true)
    end)
end
