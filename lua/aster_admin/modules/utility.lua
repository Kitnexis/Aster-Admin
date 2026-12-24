-- Server and staff utilities.
return function(add)
    local VERSION="Aster Admin 1.1 (24 Dec 2026)"
    -- MOTD lives in motd.lua (built-in page or web address, set in Settings, MOTD).
    local motd=include("aster_admin/motd.lua")

    add({id="map",title="Change map",category="Utility",target="none",
        description="Change to another map. The gamemode is optional.",echo="{A} changed the map to {map}",
        args={{kind="word",key="map",label="Map",max=64},{kind="word",key="gamemode",label="Gamemode",max=64,optional=true}}},function(c)
        local map=c.args.map:lower():gsub("%.bsp$","")
        if not map:match("^[%w_%-]+$") or not file.Exists("maps/"..map..".bsp","GAME") then
            return "Map "..map.." is not installed on the server."
        end
        local mode=c.args.gamemode
        if mode and (not mode:match("^[%w_%-]+$") or not file.Exists("gamemodes/"..mode,"GAME")) then
            return "Gamemode "..mode.." is not installed."
        end
        c.args.map=map
        timer.Simple(2,function()
            if mode then RunConsoleCommand("gamemode",mode) end
            RunConsoleCommand("changelevel",map)
        end)
    end)

    add({id="noclip",title="Noclip",category="Utility",target="many",selfDefault=true,alive=true,
        description="Toggle flying through walls.",echo="{A} toggled noclip for {T}"},function(c)
        local t=c.target
        if t:InVehicle() then return "Exit the vehicle first." end
        t:SetMoveType(t:GetMoveType()==MOVETYPE_NOCLIP and MOVETYPE_WALK or MOVETYPE_NOCLIP)
    end)

    -- Spectating keeps the admin's place, health and weapons and gives them back after.
    local watching={}
    local function stopWatching(p)
        local state=watching[p]
        if not state then return false end
        watching[p]=nil
        if not IsValid(p) then return true end
        p:UnSpectate()
        p:SetNoDraw(false)
        p:Spawn()
        p:SetPos(state.pos)
        p:SetEyeAngles(state.ang)
        p:SetHealth(state.health)
        p:SetArmor(state.armor)
        p:StripWeapons()
        for _,class in ipairs(state.weapons) do p:Give(class) end
        if state.weapon then p:SelectWeapon(state.weapon) end
        p:ChatPrint("[Aster] Stopped spectating.")
        return true
    end
    add({id="spectate",title="Spectate",category="Utility",other=true,quiet=true,
        description="Watch a player through their eyes. Press jump to stop."},function(c)
        local p,t=c.actor,c.target
        if watching[p] then stopWatching(p) end
        if not p:Alive() then return "You must be alive to start spectating." end
        if p:InVehicle() then p:ExitVehicle() end
        local weapons={}
        for _,w in ipairs(p:GetWeapons()) do weapons[#weapons+1]=w:GetClass() end
        local active=p:GetActiveWeapon()
        watching[p]={pos=p:GetPos(),ang=p:EyeAngles(),health=p:Health(),armor=p:Armor(),weapons=weapons,
            weapon=IsValid(active) and active:GetClass() or nil,target=t}
        p:StripWeapons()
        p:Spectate(OBS_MODE_IN_EYE)
        p:SpectateEntity(t)
        p:SetNoDraw(true)
        c.tell(p,"Spectating "..t:Nick()..". Press jump to stop.")
    end)
    hook.Add("KeyPress","AsterAdmin.Spectate",function(p,key)
        if watching[p] and key==IN_JUMP then stopWatching(p) end
    end)
    hook.Add("PlayerDisconnected","AsterAdmin.Spectate",function(p)
        watching[p]=nil
        for watcher,state in pairs(watching) do
            if state.target==p then stopWatching(watcher) end
        end
    end)

    add({id="who",playerCommand=true,title="Who",category="Utility",target="none",quiet=true,
        description="List the players online with their group and ID in your console."},function(c)
        local p=c.actor
        p:PrintMessage(HUD_PRINTCONSOLE,string.format("%-6s %-32s %-20s %s\n","ID","Name","Group","SteamID"))
        for _,t in ipairs(player.GetAll()) do
            p:PrintMessage(HUD_PRINTCONSOLE,string.format("%-6s %-32s %-20s %s\n","#"..t:UserID(),
                t:Nick():sub(1,32),c.access.role(t),t:SteamID()))
        end
        c.tell(p,#player.GetAll().." player(s) online. The list is in your console.")
    end)

    add({id="motd",playerCommand=true,title="Message of the day",category="Utility",target="none",quiet=true,
        description="Open the server's message of the day."},function(c)
        if not motd.show(c.actor) then return "This server has no message of the day." end
    end)

    add({id="version",playerCommand=true,title="Version",category="Utility",target="none",quiet=true,
        description="Show which Aster version is running."},function(c)
        c.tell(c.actor,VERSION)
    end)
end
