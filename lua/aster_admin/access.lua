return function(commands,db)
    local q=sql.SQLStr
    local groups,members,userRules
    local api={}
    local defaults=include("aster_admin/defaults.lua")
    sql.Query("CREATE TABLE IF NOT EXISTS ka_roles (name TEXT PRIMARY KEY, parent TEXT, priority INTEGER, targets TEXT)")
    -- Label: the name players see ("Co-Owner"), separate from the rank's ID ("coowner").
    local hasLabel=false
    local hasTag=false
    for _,c in ipairs(sql.Query("PRAGMA table_info(ka_roles)") or {}) do
        if c.name=="label" then hasLabel=true end
        if c.name=="tag" then hasTag=true end
    end
    if not hasLabel then sql.Query("ALTER TABLE ka_roles ADD COLUMN label TEXT DEFAULT ''") end
    -- Chat tag text and colour (hex "e74c3c"). Empty tag = no tag.
    if not hasTag then
        sql.Query("ALTER TABLE ka_roles ADD COLUMN tag TEXT DEFAULT ''")
        sql.Query("ALTER TABLE ka_roles ADD COLUMN tag_color TEXT DEFAULT ''")
    end
    -- A tidy label from an ID: "vip_plus" -> "Vip Plus".
    local function pretty(name)
        return (name:gsub("[_%-]+"," "):gsub("(%a)([%w']*)",function(a,b) return a:upper()..b end))
    end
    sql.Query("CREATE TABLE IF NOT EXISTS ka_members (steam TEXT PRIMARY KEY, role TEXT)")
    sql.Query("CREATE TABLE IF NOT EXISTS ka_grants (role TEXT, cmd TEXT, state TEXT, PRIMARY KEY(role,cmd))")
    -- Per-player overrides, checked before the player's group.
    sql.Query("CREATE TABLE IF NOT EXISTS ka_user_grants (steam TEXT, cmd TEXT, state TEXT, PRIMARY KEY(steam,cmd))")
    -- Commands that already received their default grants, so later packs get theirs exactly once.
    sql.Query("CREATE TABLE IF NOT EXISTS ka_seeded (cmd TEXT PRIMARY KEY)")
    -- Protected groups: members can only be added or removed from the server console.
    sql.Query("CREATE TABLE IF NOT EXISTS ka_protected (role TEXT PRIMARY KEY)")
    -- Defaults are persisted once. Runtime authorization only reads saved grants.
    sql.Query("CREATE TABLE IF NOT EXISTS ka_migrations (version INTEGER PRIMARY KEY)")
    local function batch(statements)
        sql.Begin()
        for _,statement in ipairs(statements) do
            if sql.Query(statement)==false then sql.Query("ROLLBACK") return false end
        end
        sql.Commit()
        return true
    end
    -- True when a default rank grants this permission itself (not counting inheritance).
    local function grants(role,id)
        if role.allowAll then return not table.HasValue(role.deny or {},id) end
        return table.HasValue(role.allow or {},id)
    end
    -- SQL to create one default rank: the rank, its own allows (and denies for allowAll ranks),
    -- and its protection. Everything else is left unset so it inherits from the parent.
    local function rankStatements(role,denied,statements)
        statements[#statements+1]="INSERT OR IGNORE INTO ka_roles (name,parent,priority,targets,label,tag,tag_color) VALUES ("..
            q(role.name)..","..q(role.parent)..","..role.priority..","..q(role.targets)..","..q(role.label or pretty(role.name))..","..
            q(role.tagColor and (role.label or pretty(role.name)) or "")..","..q(role.tagColor or "")..")"
        for id in pairs(commands.byID) do
            local state
            if grants(role,id) and not (role.legacy and denied[id]) then state="allow"
            elseif role.allowAll then state="deny" end
            if state then
                statements[#statements+1]="INSERT OR IGNORE INTO ka_grants VALUES ("..q(role.name)..","..
                    q(id)..","..q(state)..")"
            end
        end
        if role.protected then
            statements[#statements+1]="INSERT OR IGNORE INTO ka_protected VALUES ("..q(role.name)..")"
        end
    end
    local function seed()
        local existing=sql.Query("SELECT version FROM ka_migrations WHERE version=9")
        if existing~=nil then return existing~=false end
        local denied=db.denied()
        if not denied then return false end
        local statements={}
        for _,role in ipairs(defaults) do rankStatements(role,denied,statements) end
        statements[#statements+1]="INSERT INTO ka_migrations VALUES (9)"
        -- A new install already has every rank, so the rank update below is not needed.
        statements[#statements+1]="INSERT OR IGNORE INTO ka_migrations VALUES (12)"
        statements[#statements+1]="INSERT OR IGNORE INTO ka_migrations VALUES (13)"
        statements[#statements+1]="INSERT OR IGNORE INTO ka_migrations VALUES (14)"
        statements[#statements+1]="INSERT OR IGNORE INTO ka_migrations VALUES (15)"
        statements[#statements+1]="INSERT OR IGNORE INTO ka_migrations VALUES (16)"
        return batch(statements)
    end
    assert(seed(),"Aster permission migration failed")
    -- Version 10: remember the commands that version 9 shipped with.
    -- Anything newer gets the allow grants from defaults.lua once, and never again,
    -- so a later "inherit" or "deny" chosen in the menu is kept.
    local function seedNew()
        local v10=sql.Query("SELECT version FROM ka_migrations WHERE version=10")
        if v10==false then return false end
        local statements={}
        if v10==nil then
            for _,id in ipairs({"menu","viewgroups","groups","players","logs","alerts","physgun","warn","kick",
                "ban","unban","heal","armor","freeze","unfreeze","goto","bring","freezebring","return"}) do
                statements[#statements+1]="INSERT OR IGNORE INTO ka_seeded VALUES ("..q(id)..")"
            end
            statements[#statements+1]="INSERT INTO ka_migrations VALUES (10)"
            if not batch(statements) then return false end
            statements={}
        end
        local rows=sql.Query("SELECT cmd FROM ka_seeded")
        if rows==false then return false end
        local done={}
        for _,row in ipairs(rows or {}) do done[row.cmd]=true end
        for id in pairs(commands.byID) do
            if not done[id] then
                for _,role in ipairs(defaults) do
                    if grants(role,id) then
                        statements[#statements+1]="INSERT OR IGNORE INTO ka_grants VALUES ("..q(role.name)..","..
                            q(id)..",'allow')"
                    end
                end
                statements[#statements+1]="INSERT OR IGNORE INTO ka_seeded VALUES ("..q(id)..")"
            end
        end
        return #statements==0 or batch(statements)
    end
    assert(seedNew(),"Aster permission update failed")
    -- Version 11: !votemap became the player map vote (the staff vote moved to !votemap2),
    -- so every player gets it unless a rule for the user group already exists.
    local v11=sql.Query("SELECT version FROM ka_migrations WHERE version=11")
    if v11==nil then
        batch({"INSERT OR IGNORE INTO ka_grants VALUES ('user','votemap','allow')","INSERT INTO ka_migrations VALUES (11)"})
    end
    -- Version 12: the bigger rank ladder (trialmod up to owner). Existing servers only get the
    -- ranks they do not have yet; existing ranks, members and permissions are not touched.
    local v12=sql.Query("SELECT version FROM ka_migrations WHERE version=12")
    if v12==nil then
        local have={}
        for _,row in ipairs(sql.Query("SELECT name FROM ka_roles") or {}) do have[row.name:lower()]=true end
        local statements={}
        for _,role in ipairs(defaults) do
            if not have[role.name:lower()] then
                -- If the parent is missing (renamed or deleted), inherit from user instead.
                local copy=table.Copy(role)
                if copy.parent~="" and not have[copy.parent:lower()] then copy.parent="user" end
                rankStatements(copy,{},statements)
                have[role.name:lower()]=true
            end
        end
        statements[#statements+1]="INSERT INTO ka_migrations VALUES (12)"
        batch(statements)
    end
    -- Version 13: regular players no longer see which staff member did something ("(Someone)
    -- slayed Bob"). "Can see admin notifications" moves from user to trialmod (only if trialmod
    -- has no rule for it yet). Other ranks keep what they have.
    local v13=sql.Query("SELECT version FROM ka_migrations WHERE version=13")
    if v13==nil then
        local statements={"DELETE FROM ka_grants WHERE role='user' AND cmd='adminnotifications' AND state='allow'"}
        if sql.Query("SELECT name FROM ka_roles WHERE name='trialmod'") then
            statements[2]="INSERT OR IGNORE INTO ka_grants VALUES ('trialmod','adminnotifications','allow')"
        end
        statements[#statements+1]="INSERT INTO ka_migrations VALUES (13)"
        batch(statements)
    end
    -- Version 14: ranks got labels. Default ranks without one get their nice label ("Co-Owner");
    -- other ranks show a tidy version of their ID until staff set one.
    if sql.Query("SELECT version FROM ka_migrations WHERE version=14")==nil then
        local statements={}
        for _,role in ipairs(defaults) do
            statements[#statements+1]="UPDATE ka_roles SET label="..q(role.label or pretty(role.name))..
                " WHERE name="..q(role.name).." AND (label IS NULL OR label='')"
        end
        statements[#statements+1]="INSERT INTO ka_migrations VALUES (14)"
        batch(statements)
    end
    -- Version 15: chat tags. Default staff ranks get a tag (their label) in their own colour,
    -- unless a tag was already set.
    if sql.Query("SELECT version FROM ka_migrations WHERE version=15")==nil then
        local statements={}
        for _,role in ipairs(defaults) do
            if role.tagColor then
                statements[#statements+1]="UPDATE ka_roles SET tag=label, tag_color="..q(role.tagColor)..
                    " WHERE name="..q(role.name).." AND (tag IS NULL OR tag='')"
            end
        end
        statements[#statements+1]="INSERT INTO ka_migrations VALUES (15)"
        batch(statements)
    end
    -- Version 16: "Client command" (cexec, runs commands on players' games) is owner only.
    -- Head admin loses it and co-owner gets a deny, so ranks in between do not inherit it.
    if sql.Query("SELECT version FROM ka_migrations WHERE version=16")==nil then
        local statements={"DELETE FROM ka_grants WHERE role='headadmin' AND cmd='cexec' AND state='allow'"}
        if sql.Query("SELECT name FROM ka_roles WHERE name='coowner'") then
            statements[2]="INSERT OR REPLACE INTO ka_grants VALUES ('coowner','cexec','deny')"
        end
        statements[#statements+1]="INSERT INTO ka_migrations VALUES (16)"
        batch(statements)
    end
    local function load()
        local roles,assignments,overrides={},{},{}
        local custom=sql.Query("SELECT * FROM ka_roles")
        local grants=sql.Query("SELECT * FROM ka_grants")
        local people=sql.Query("SELECT * FROM ka_members")
        local personal=sql.Query("SELECT * FROM ka_user_grants")
        local locked=sql.Query("SELECT * FROM ka_protected")
        if custom==false or grants==false or people==false or personal==false or locked==false then return false end
        for _,row in ipairs(custom or {}) do
            roles[row.name]={parent=row.parent~="" and row.parent or nil,priority=tonumber(row.priority),targets=row.targets,
                label=isstring(row.label) and row.label~="" and row.label or pretty(row.name),
                tag=isstring(row.tag) and row.tag or "",tagColor=isstring(row.tag_color) and row.tag_color or ""}
        end
        if not roles.user then return false end
        for _,r in pairs(roles) do r.rules={} r.effective={} end
        for _,row in ipairs(locked or {}) do
            if roles[row.role] then roles[row.role].protected=true end
        end
        for _,row in ipairs(grants or {}) do
            if roles[row.role] then roles[row.role].rules[row.cmd]=row.state end
        end
        for _,row in ipairs(people or {}) do
            if roles[row.role] then assignments[row.steam]=row.role end
        end
        for _,row in ipairs(personal or {}) do
            if commands.byID[row.cmd] then
                overrides[row.steam]=overrides[row.steam] or {}
                overrides[row.steam][row.cmd]=row.state
            end
        end
        local function resolve(name,cmd,depth)
            if not name or depth>28 or not roles[name] then return false end
            local rule=roles[name].rules[cmd.id]
            if rule then return rule=="allow" end
            return resolve(roles[name].parent,cmd,depth+1)
        end
        for name,role in pairs(roles) do
            for key,cmd in pairs(commands.byID) do role.effective[key]=resolve(name,cmd,0) end
        end
        groups,members,userRules=roles,assignments,overrides
        return true
    end
    assert(load(),"Aster could not read groups")
    function api.role(p)
        if not p:IsBot() and p:IsFullyAuthenticated() then
            local assigned=members[p:SteamID64()]
            if assigned then return assigned end
        end
        -- Aster sets the Garry's Mod usergroup to the rank, so use the group the player had
        -- before Aster touched it (users.txt, the single-player host's superadmin...).
        local native=p.AsterNative or p:GetUserGroup()
        if groups[native] then return native end
        return "user"
    end
    -- The player hosting the game (single player or a server started from the game) counts as
    -- the server console: every permission, can target anyone, and can change protected groups.
    function api.isHost(p)
        return IsValid(p) and p:IsPlayer() and (game.SinglePlayer() or p:IsListenServerHost())
    end
    function api.allowed(p,id)
        if api.isHost(p) then return true end
        if not p:IsBot() and p:IsFullyAuthenticated() then
            local own=userRules[p:SteamID64()]
            if own and own[id] then return own[id]=="allow" end
        end
        return groups[api.role(p)].effective[id]==true
    end
    function api.groupExists(name)
        for existing in pairs(groups) do if existing:lower()==name:lower() then return true end end
        return false
    end
    function api.memberOf(steam) return members[steam] end
    -- True when role is ancestor or inherits from it (names compared without case).
    function api.inherits(role,ancestor)
        ancestor=ancestor:lower()
        local depth=0
        while role and depth<30 do
            if role:lower()==ancestor then return true end
            role=groups[role] and groups[role].parent
            depth=depth+1
        end
        return false
    end
    local function outranks(r,other)
        return r.targets=="any" or r.priority>other.priority and r.targets~="self" and (r.targets~="users" or not other.effective.menu)
    end
    function api.target(p,t)
        if api.isHost(p) then return true end
        if p==t then return true end
        return outranks(groups[api.role(p)],groups[api.role(t)])
    end
    -- Targeting by SteamID64, for players who may be offline.
    function api.targetSteam(p,steam)
        if api.isHost(p) then return true end
        for _,t in ipairs(player.GetAll()) do
            if t:SteamID64()==steam then return api.target(p,t) end
        end
        if p:SteamID64()==steam then return true end
        return outranks(groups[api.role(p)],groups[members[steam] or "user"])
    end
    function api.snapshot(p)
        local online={}
        for _,v in ipairs(player.GetAll()) do online[tostring(v:UserID())]=api.role(v) end
        net.Start("aster_groups")
        net.WriteTable({groups=groups,online=online,
            members=(api.allowed(p,"groups") or api.allowed(p,"managestaff")) and members or {}})
        net.Send(p)
    end
    local function size(t)
        local count=0
        for _ in pairs(t) do count=count+1 end
        return count
    end
    local function validName(name)
        for existing in pairs(groups) do
            if existing:lower()==name:lower() then return false,"That group already exists." end
        end
        if not name:match("^[a-zA-Z][a-zA-Z0-9_%-]*$") or #name>20 then
            return false,"Use a unique group name (1–20 letters, digits, - or _). Limit 24."
        end
        return true
    end
    local builtin={user=true,admin=true,superadmin=true}
    local function change(op,name,key,value)
        if #name>20 or #key>((op=="label" or op=="tag") and 32 or 20) or #value>(op=="tag" and 240 or 8) or name:find("%c") or key:find("%c") or value:find("%c") then return false end
        local r=groups[name]
        if op=="create" then
            local ok,err=validName(name)
            if not ok then return false,err end
            if size(groups)>=27 then return false,"Group limit reached." end
            if not groups[key] then return false,"Unknown parent group." end
            return sql.Query("INSERT INTO ka_roles (name,parent,priority,targets,label) VALUES ("..q(name)..","..q(key)..
                ",1,'users',"..q(pretty(name))..")")~=false
        end
        if op=="clone" then
            -- name is the new group, key the group to copy: same parent, priority, targeting and
            -- permissions. Members and protection are not copied.
            local ok,err=validName(name)
            if not ok then return false,err end
            if size(groups)>=27 then return false,"Group limit reached." end
            local source=groups[key]
            if not source then return false,"Unknown group." end
            local statements={"INSERT INTO ka_roles (name,parent,priority,targets,label,tag,tag_color) VALUES ("..q(name)..","..
                q(source.parent or "")..","..source.priority..","..q(source.targets)..","..q(pretty(name))..","..
                q(source.tag~="" and pretty(name) or "")..","..q(source.tagColor or "")..")"}
            for cmd,state in pairs(source.rules) do
                statements[#statements+1]="INSERT INTO ka_grants VALUES ("..q(name)..","..q(cmd)..","..q(state)..")"
            end
            return batch(statements)
        end
        if op=="userrule" then
            -- name is a SteamID64, key a permission.
            if #name~=17 or not name:match("^7656119%d+$") then return false,"Enter a SteamID64." end
            if not commands.byID[key] then return false,"Unknown permission." end
            if value=="inherit" then
                return sql.Query("DELETE FROM ka_user_grants WHERE steam="..q(name).." AND cmd="..q(key))~=false
            end
            if value~="allow" and value~="deny" then return false end
            return sql.Query("INSERT OR REPLACE INTO ka_user_grants VALUES ("..q(name)..","..q(key)..","..q(value)..")")~=false
        end
        if not r then return false,"Unknown group." end
        if op=="member" then
            if #key~=17 or not key:match("^7656119%d+$") then return false,"Enter a SteamID64." end
            if value=="native" then return sql.Query("DELETE FROM ka_members WHERE steam="..q(key))~=false end
            if not members[key] and size(members)>=256 then return false,"Group assignment limit reached." end
            return sql.Query("INSERT OR REPLACE INTO ka_members VALUES ("..q(key)..","..q(name)..")")~=false
        end
        if op=="rule" then
            local cmd=commands.byID[key]
            if not cmd then return false,"Unknown permission." end
            if value=="inherit" then
                return sql.Query("DELETE FROM ka_grants WHERE role="..q(name).." AND cmd="..q(key))~=false
            end
            if value~="allow" and value~="deny" then return false end
            return sql.Query("INSERT OR REPLACE INTO ka_grants VALUES ("..q(name)..","..q(key)..","..q(value)..")")~=false
        end
        if op=="protect" then
            if value=="on" then return sql.Query("INSERT OR IGNORE INTO ka_protected VALUES ("..q(name)..")")~=false end
            return sql.Query("DELETE FROM ka_protected WHERE role="..q(name))~=false
        end
        if op=="tag" then
            -- key is the tag text (empty = no tag), value the style (see chattags.lua), e.g. e74c3c.
            local tag=string.Trim(key)
            if value~="" and not Aster.ParseTagStyle(value) then return false,"That tag style is not valid." end
            return sql.Query("UPDATE ka_roles SET tag="..q(tag)..", tag_color="..q(value:lower()).." WHERE name="..q(name))~=false
        end
        if op=="label" then
            -- key is the new label: 1-32 characters, shown instead of the ID.
            local label=string.Trim(key)
            if label=="" then return false,"Type a label." end
            return sql.Query("UPDATE ka_roles SET label="..q(label).." WHERE name="..q(name))~=false
        end
        if op=="parent" then
            if name=="user" or not groups[key] then return false end
            local ancestor=key
            while ancestor do
                if ancestor==name then return false,"Groups cannot inherit from themselves." end
                ancestor=groups[ancestor].parent
            end
            return sql.Query("UPDATE ka_roles SET parent="..q(key).." WHERE name="..q(name))~=false
        elseif op=="priority" then
            local n=tonumber(key)
            if not n or n<0 or n>9999 or math.floor(n)~=n then return false,"Use a priority between 0 and 9999." end
            return sql.Query("UPDATE ka_roles SET priority="..n.." WHERE name="..q(name))~=false
        elseif op=="targets" and (key=="lower" or key=="users" or key=="self" or key=="any") then
            return sql.Query("UPDATE ka_roles SET targets="..q(key).." WHERE name="..q(name))~=false
        elseif op=="rename" then
            if builtin[name] then return false,"Built-in groups cannot be renamed." end
            local ok,err=validName(key)
            if not ok then return false,err end
            return batch({
                "UPDATE ka_roles SET name="..q(key).." WHERE name="..q(name),
                "UPDATE ka_roles SET parent="..q(key).." WHERE parent="..q(name),
                "UPDATE ka_grants SET role="..q(key).." WHERE role="..q(name),
                "UPDATE ka_protected SET role="..q(key).." WHERE role="..q(name),
                "UPDATE ka_members SET role="..q(key).." WHERE role="..q(name)})
        elseif op=="delete" then
            if builtin[name] then return false,"Built-in groups cannot be deleted." end
            for _,v in pairs(members) do if v==name then return false,"Move members out first." end end
            for _,v in pairs(groups) do if v.parent==name then return false,"Change child groups first." end end
            if sql.Query("DELETE FROM ka_grants WHERE role="..q(name))==false then return false end
            if sql.Query("DELETE FROM ka_protected WHERE role="..q(name))==false then return false end
            return sql.Query("DELETE FROM ka_roles WHERE name="..q(name))~=false
        end
        return false
    end
    local function sync(p)
        if not IsValid(p) then return end
        p:SetNWBool("Aster.Staff",api.allowed(p,"menu"))
        p:SetNWBool("Aster.Physgun",api.allowed(p,"physgun"))
        local role=api.role(p)
        p:SetNWString("Aster.Role",role)
        -- The Garry's Mod usergroup follows the Aster rank, so GetUserGroup, IsAdmin and
        -- CAMI addons (DarkRP...) see it. Only after the original group was remembered.
        if p.AsterNative and p:GetUserGroup()~=role then
            local old=p:GetUserGroup()
            p:SetUserGroup(role)
            CAMI.SignalUserGroupChanged(p,old,role,"Aster")
        end
    end
    hook.Add("PlayerSpawn","AsterAdmin.SyncAccess",sync)
    hook.Add("PlayerAuthed","AsterAdmin.SyncAuth",sync)
    -- Garry's Mod sets the starting usergroup during PlayerInitialSpawn. One tick later,
    -- remember it as the player's own group, then apply the Aster rank.
    hook.Add("PlayerInitialSpawn","AsterAdmin.Native",function(p)
        timer.Simple(0,function()
            if not IsValid(p) then return end
            p.AsterNative=p.AsterNative or p:GetUserGroup()
            sync(p)
        end)
    end)
    -- Tell CAMI and every client the rank ladder (names, parents, priorities).
    local function publishRanks(p)
        local list={}
        for name,r in pairs(groups) do list[#list+1]={name=name,parent=r.parent or "",priority=r.priority,label=r.label,tag=r.tag,tagColor=r.tagColor} end
        table.sort(list,function(a,b) return a.priority<b.priority end)
        Aster.setRanks(list)
        net.Start("aster_ranks")
        net.WriteTable(list)
        if p then net.Send(p) else net.Broadcast() end
    end
    Aster.allowed=function(p,id) return api.allowed(p,id) end
    -- Other addons asking CAMI about one of Aster's own permissions get Aster's answer.
    -- Other addons' privileges (DarkRP, AstWarn...) are added as Aster permissions in api.install,
    -- so staff can set them per rank in the Groups tab.
    hook.Add("CAMI.PlayerHasAccess","AsterAdmin",function(actor,name,callback,target,extra)
        if not commands.byID[name] or not IsValid(actor) then return end
        local ok=api.allowed(actor,name) and (not IsValid(target) or not target:IsPlayer() or api.target(actor,target))
        -- extra.TargetSteamID: an offline player (Aster's own addition, other mods ignore it).
        if ok and istable(extra) and isstring(extra.TargetSteamID) and not IsValid(target) then
            ok=api.targetSteam(actor,extra.TargetSteamID)
        end
        callback(ok==true,"Aster")
        return true
    end)
    hook.Add("CAMI.SteamIDHasAccess","AsterAdmin",function(steam,name,callback)
        if not commands.byID[name] then return end
        local id=util.SteamIDTo64(steam or "")
        if id=="0" then id=steam end
        local role=groups[members[id] or "user"]
        callback(role and role.effective[name]==true or false,"Aster")
        return true
    end)
    local commit
    function api.install(audit,identity,tell,sendRules)
        util.AddNetworkString("aster_groups")
        util.AddNetworkString("aster_group_edit")
        util.AddNetworkString("aster_ranks")
        publishRanks()
        -- Permissions from other addons (CAMI privileges, for example AstWarn's) show in the
        -- Groups tab like Aster's own. The first time one is seen, the rank named in its
        -- MinAccess (user, admin or superadmin) gets it and the ranks above inherit it.
        -- After that, what staff choose in the Groups tab is kept.
        local function addPrivilege(priv)
            if not istable(priv) or not isstring(priv.Name) or priv.Name=="" or commands.byID[priv.Name] then return end
            local spec={id=priv.Name,title=priv.Name:sub(1,48),category="Access",passive=true,cami=true,
                description=isstring(priv.Description) and priv.Description or
                    "Added by another addon. Default: "..tostring(priv.MinAccess or "superadmin").." and up."}
            commands.byID[spec.id]=spec
            commands.ordered[#commands.ordered+1]=spec
            commands.published[#commands.published+1]=table.Copy(spec)
            if sql.Query("SELECT cmd FROM ka_seeded WHERE cmd="..q(spec.id))==nil then
                local rank=groups[priv.MinAccess] and priv.MinAccess or groups.superadmin and "superadmin"
                local statements={"INSERT OR IGNORE INTO ka_seeded VALUES ("..q(spec.id)..")"}
                if rank then statements[2]="INSERT OR IGNORE INTO ka_grants VALUES ("..q(rank)..","..q(spec.id)..",'allow')" end
                batch(statements)
            end
            -- Reload once after a burst of new privileges.
            timer.Create("AsterAdmin.CAMIPrivileges",0,1,function()
                if not load() then return end
                for _,s in ipairs(player.GetAll()) do sync(s) end
            end)
        end
        for _,priv in pairs(CAMI.GetPrivileges()) do addPrivilege(priv) end
        hook.Add("CAMI.OnPrivilegeRegistered","AsterAdmin",addPrivilege)
        hook.Add("PlayerInitialSpawn","AsterAdmin.Ranks",function(p)
            timer.Simple(2,function() if IsValid(p) then publishRanks(p) end end)
        end)
        -- The group a SteamID64 is in right now (online players can also have a native group).
        local function currentGroup(steam)
            for _,t in ipairs(player.GetAll()) do
                if t:SteamID64()==steam then return api.role(t) end
            end
            return members[steam]
        end
        -- Protected groups: only the server console (p = nil) can add or remove members,
        -- rename or delete them, or turn protection on or off.
        -- Protected groups: only players ranked above the group may change it (add or remove
        -- members, rename, delete). A rank with "any" targeting (owner) may change every group.
        -- So a staff manager or superadmin cannot touch co-owner or owner, but the owner can.
        local function outranks(p,group)
            local mine,other=groups[api.role(p)],groups[group]
            if not mine or not other then return false end
            return mine.targets=="any" or mine.priority>other.priority
        end
        local function guard(p,op,name,key,value)
            local r=groups[name]
            if op=="protect" and not outranks(p,name) then return false,"Only ranks above "..name.." can protect or unprotect it." end
            if op=="member" then
                if r and r.protected and not outranks(p,name) then
                    return false,name.." is protected. Only higher ranks can add or remove its members."
                end
                local from=currentGroup(key)
                if from and from~=name and groups[from] and groups[from].protected and not outranks(p,from) then
                    return false,from.." is protected. Only higher ranks can remove its members."
                end
            end
            if (op=="rename" or op=="delete" or op=="label" or op=="tag") and r and r.protected and not outranks(p,name) then
                return false,name.." is protected. Only higher ranks can rename or delete it."
            end
            return true
        end
        -- Save one change, reload, log it and push fresh rules to everyone affected.
        -- One line saying what a group change did, e.g. "added Bob to moderator".
        local function describeChange(op,name,key,value)
            local function L(n) return groups[n] and groups[n].label or n end
            local function who(id)
                for _,s in ipairs(player.GetAll()) do if s:SteamID64()==id then return s:Nick() end end
                local row=sql.Query("SELECT nickname FROM ka_profiles WHERE steam="..q(id))
                return istable(row) and row[1].nickname or id
            end
            if op=="member" then
                if value=="native" then return "removed "..who(key).." from "..L(name) end
                return "added "..who(key).." to "..L(name)
            elseif op=="rule" then
                local state=value=="inherit" and "follow the rank below" or value
                return "set "..key.." to "..state.." for "..L(name)
            elseif op=="userrule" then return "set "..key.." to "..value.." for "..who(name)
            elseif op=="create" then return "created group "..L(name).." (inherits from "..L(key)..")"
            elseif op=="clone" then return "cloned "..L(key).." as "..L(name)
            elseif op=="label" then return "renamed the label of "..name.." to "..key
            elseif op=="tag" then return key=="" and "removed the chat tag of "..L(name) or "set the chat tag of "..L(name).." to ["..key.."]"
            elseif op=="delete" then return "deleted group "..name
            elseif op=="rename" then return "renamed group "..name.." to "..key
            elseif op=="parent" then return "made "..L(name).." inherit from "..L(key)
            elseif op=="targets" then return "set "..L(name).." targeting to "..key
            elseif op=="priority" then return "set "..L(name).." priority to "..key
            elseif op=="protect" then return (value=="on" and "protected " or "unprotected ")..L(name) end
            return "changed "..name
        end
        commit=function(p,op,name,key,value)
            if IsValid(p) and not api.isHost(p) then
                local allowed,why=guard(p,op,name,key or "",value or "")
                if not allowed then return false,why end
            end
            local ok,err=change(op,name,key or "",value or "")
            if not ok then return false,err or "Group change rejected." end
            if not load() then return false,"Could not reload group data." end
            publishRanks()
            audit({time=os.time(),actor=IsValid(p) and identity(p) or {name="(Console)",steam=""},action="permission",target={name=name},
                reason=describeChange(op,name,key or "",value or "")})
            for _,s in ipairs(player.GetAll()) do
                local wasStaff=s:GetNWBool("Aster.Staff",false)
                sync(s)
                if api.allowed(s,"menu") or wasStaff or s:SteamID64()==key or s:SteamID64()==name then
                    net.Start("aster_rules")
                    sendRules(s)
                    net.Send(s)
                end
            end
            return true
        end
        local limit=setmetatable({}, {__mode="k"})
        net.Receive("aster_groups",function(_,p)
            if not IsValid(p) or not api.allowed(p,"viewgroups") or (limit[p] or 0)>CurTime() then return end
            limit[p]=CurTime()+0.3
            api.snapshot(p)
        end)
        net.Receive("aster_group_edit",function(bits,p)
            if bits>4096 or not IsValid(p) then return end
            -- Full group managers can do anything. Staff managers can only change members,
            -- and only for groups below their own (checked by api.manage).
            local full=api.allowed(p,"groups")
            if not full and not api.allowed(p,"managestaff") then return end
            if (limit[p] or 0)>CurTime()+0.31 then return end
            limit[p]=math.max(CurTime(),limit[p] or 0)+0.15
            local op=net.ReadString()
            local name=net.ReadString()
            local key=net.ReadString()
            local value=net.ReadString()
            if not full and op~="member" then return tell(p,"You can only add or remove members.") end
            local ok,err
            ok,err=api.manage(p,op,name,key,value)
            if not ok then return tell(p,err) end
            if api.allowed(p,"viewgroups") then api.snapshot(p) end
            -- Say what changed, to the player who did it and to the other staff.
            local what=describeChange(op,name,key,value)
            for _,s in ipairs(player.GetAll()) do
                if s==p then tell(s,"You "..what..".")
                elseif api.allowed(s,"menu") then tell(s,p:Nick().." "..what..".") end
            end
        end)
    end
    -- Group changes from chat or console commands. Players with the full "groups"
    -- permission may do anything the menu allows; everyone else can only act on
    -- groups ranked below their own and can only hand out permissions they hold.
    function api.manage(p,op,name,key,value)
        if api.isHost(p) then return commit(p,op,name,key,value) end
        -- Everyone except the host and an "any" rank (owner) is held to these checks, also with
        -- full "Manage groups": otherwise a co-owner could grant themselves rcon or make a group
        -- above the owner and join it.
        local mine=groups[api.role(p)]
        if not mine then return false,"Permission denied." end
        if mine.targets~="any" then
            local function below(group)
                return groups[group]~=nil and (mine.targets=="any" or groups[group].priority<mine.priority)
            end
            if op=="member" then
                if key==p:SteamID64() then return false,"You cannot change your own group." end
                if not api.targetSteam(p,key) then return false,"You cannot change this player's group." end
                if value~="native" and not below(name) then return false,"You can only assign groups below your own." end
            elseif op=="userrule" then
                if name==p:SteamID64() then return false,"You cannot change your own permissions." end
                if not api.targetSteam(p,name) then return false,"You cannot change this player's permissions." end
                if not api.allowed(p,key) then return false,"You can only grant permissions you have yourself." end
            elseif op=="create" or op=="clone" then
                if not below(key) then return false,"The parent must rank below your group." end
            else
                if not below(name) then return false,"You can only change groups below your own." end
                if op=="rule" and not api.allowed(p,key) then return false,"You can only grant permissions you have yourself." end
                if op=="parent" and not below(key) then return false,"The parent must rank below your group." end
                if op=="priority" and mine.targets~="any" and (tonumber(key) or 0)>=mine.priority then
                    return false,"The priority must stay below your group's."
                end
                -- "any" targeting reaches every rank (the owner too): only an "any" rank may hand it out.
                if op=="targets" and tostring(key):lower()=="any" then return false,"Only the owner rank can give \"any\" targeting." end
            end
        end
        return commit(p,op,name,key,value)
    end
    -- Server console: full rights, protected groups included.
    function api.console(op,name,key,value)
        for existing in pairs(groups) do
            if existing:lower()==name:lower() then name=existing end
        end
        return commit(nil,op,name,key,value)
    end
    return api
end
