-- Kick and ban follow the usual admin-mod standard: !ban <player> [time] [reason].
-- No time means permanent. Times can be minutes (30) or 2h, 3d, 1w, 1y, and add up (1d12h).
return function(add)
    local reason={kind="text",key="reason",label="Reason",max=140,optional=true}
    local time={kind="time",key="minutes",label="Time (empty or 0 = permanent; 30, 2h, 3d, 1w)",min=0,max=5256000,default="0"}
    local function withReason(text)
        return function(values,args) return text..(args.reason and " ({reason})" or "") end
    end
    -- Ban details for the record and the ban screen.
    local function info(c,name)
        return {name=name,admin=c.actor:Nick().."("..c.actor:SteamID()..")",adminSteam=c.actor:SteamID64(),reason=c.args.reason}
    end
    add({id="kick",title="Kick",category="Moderation",other=true,args={reason},
        echo=withReason("{A} kicked {T}"),
        description="Disconnect this player. The reason is optional."},function(c)
        local by="Kicked by "..c.actor:Nick()
        c.target:Kick(c.args.reason and by.." ("..c.args.reason..")" or by)
    end)
    add({id="ban",title="Ban",category="Moderation",other=true,steam=true,
        description="Ban a player. Leave the time empty or 0 for permanent.",
        echo=withReason("{A} banned {T} {length}"),
        args={time,reason}},function(c)
        local steam=c.entry.target.steam
        local expiry,err=c.writeBan(steam,c.args.minutes,info(c,c.target:Nick()))
        if not expiry then return err end
        c.entry.expires=expiry
        c.args.length=c.banLength(c.args.minutes)
        c.target:Kick(c.banMessage(steam,expiry))
    end)
    add({id="banid",title="Ban SteamID",category="Moderation",target="none",
        description="Ban a SteamID64 or STEAM_0 ID, online or not. Leave the time empty or 0 for permanent.",
        echo=withReason("{A} banned SteamID {who} {length}"),
        args={{kind="steam",key="steam",label="SteamID"},time,reason}},function(c)
        local steam=c.args.steam
        if not c.access.targetSteam(c.actor,steam) or steam==c.actor:SteamID64() then
            return "You cannot ban this account."
        end
        local online
        for _,t in ipairs(player.GetAll()) do if t:SteamID64()==steam then online=t end end
        local name
        if online then name=online:Nick() else
            local row=sql.Query("SELECT nickname FROM ka_profiles WHERE steam="..sql.SQLStr(steam))
            name=row and row[1].nickname or nil
        end
        local expiry,err=c.writeBan(steam,c.args.minutes,info(c,name))
        if not expiry then return err end
        c.args.length=c.banLength(c.args.minutes)
        c.args.who=util.SteamIDFrom64(steam)..(name and " ("..name..")" or "")
        -- Stored as a normal ban so the Bans page and player history show it.
        c.entry.action="ban"
        c.entry.expires=expiry
        c.entry.target={steam=steam,name=name or steam}
        if online then
            c.entry.target=c.identity(online)
            online:Kick(c.banMessage(steam,expiry))
        end
    end)
    add({id="unban",title="Unban",category="Moderation",target="none",
        echo="{A} unbanned {steam}",
        description="Remove an active ban.",args={{kind="steam",key="steam",label="SteamID"}}},function(c)
        local path=c.banPath(c.args.steam)
        if not c.activeBan(path) then return "No active ban for this account." end
        file.Delete(path)
        if c.activeBan(path) then return "Unban failed." end
        c.clearBan(c.args.steam)
        c.entry.target={steam=c.args.steam}
        c.args.steam=util.SteamIDFrom64(c.args.steam)
    end)
end
