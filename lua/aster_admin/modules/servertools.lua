-- Powerful server tools. Only superadmin gets these by default.
return function(add)
    add({id="rcon",title="Server command",category="Server",target="none",echoStaff=true,
        description="Run a command in the server console.",echo="{A} ran server command: {command}",
        args={{kind="text",key="command",label="Command",max=500}}},function(c)
        game.ConsoleCommand(c.args.command.."\n")
        -- Passwords and tokens are not shown to staff or kept in the logs.
        c.args.command=c.args.command:gsub("([^;]*)",function(part)
            local word=part:match("^%s*(%S+)")
            if word and (word:lower()=="rcon_password" or word:lower()=="sv_password" or word:lower()=="sv_setsteamaccount") then
                return " "..word.." ***"
            end
        end)
        c.entry.reason=c.args.command
    end)

    add({id="luarun",title="Run Lua",category="Server",target="none",echoStaff=true,
        description="Run Lua code on the server.",echo="{A} ran Lua: {code}",
        args={{kind="text",key="code",label="Lua",max=1000}}},function(c)
        c.entry.reason=c.args.code
        local err=RunString(c.args.code,"Aster luarun ("..c.actor:Nick()..")",false)
        if err then return "Lua error: "..tostring(err) end
    end)

    add({id="exec",title="Run config",category="Server",target="none",echoStaff=true,
        description="Run a .cfg file from the server's cfg folder.",echo="{A} ran config {file}",
        args={{kind="word",key="file",label="Config file",max=64}}},function(c)
        local name=c.args.file:gsub("%.cfg$","")
        if not name:match("^[%w_%-/]+$") or name:find("%.%.") then return "Invalid config name." end
        if not file.Exists("cfg/"..name..".cfg","GAME") then return "cfg/"..name..".cfg does not exist." end
        game.ConsoleCommand("exec "..name..".cfg\n")
    end)

    add({id="cexec",title="Client command",category="Server",target="many",echoStaff=true,
        description="Run a console command on players' games.",echo="{A} ran \"{command}\" on {T}",
        args={{kind="text",key="command",label="Command",max=250}}},function(c)
        c.target:ConCommand(c.args.command)
        c.entry.reason=c.args.command
    end)

    add({id="ent",title="Spawn entity",category="Server",target="none",echoStaff=true,
        description='Spawn an entity where you aim. Settings: key:value,key:value',echo="{A} spawned {class}",
        args={{kind="word",key="class",label="Class",max=64},
            {kind="text",key="settings",label="Settings (optional)",max=240,optional=true}}},function(c)
        local p=c.actor
        if not c.args.class:match("^[%w_]+$") then return "Invalid class name." end
        local tr=p:GetEyeTrace()
        local e=ents.Create(c.args.class)
        if not IsValid(e) then return "Could not create "..c.args.class.."." end
        e:SetPos(tr.HitPos+tr.HitNormal*16)
        for pair in ((c.args.settings or "")..","):gmatch("([^,]*),") do
            local key,value=pair:match("^%s*([^:]+):(.*)$")
            if key then e:SetKeyValue(string.Trim(key),string.Trim(value)) end
        end
        e:Spawn()
        e:Activate()
        undo.Create("Aster entity")
        undo.AddEntity(e)
        undo.SetPlayer(p)
        undo.Finish()
        c.entry.reason=c.args.class.." "..(c.args.settings or "")
    end)
end
