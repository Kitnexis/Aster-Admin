-- Rank management from chat or console. Same rules as the Groups page, see access.manage.
return function(add)
    local group={kind="word",key="group",label="Group",max=20}
    local permission={kind="word",key="permission",label="Permission",max=20}
    local steam={kind="steam",key="steam",label="SteamID"}
    local function rank(spec,handler)
        spec.category="Ranks"
        spec.echoStaff=true
        -- Console only (ast adduser ...): not in the menu's Commands tab and not from chat.
        spec.consoleOnly=true
        add(spec,handler)
    end
    local function nameOf(c,id)
        for _,t in ipairs(player.GetAll()) do if t:SteamID64()==id then return t:Nick() end end
        return id
    end

    rank({id="adduser",title="Set player group",steam=true,description="Put a player in a group.",
        echo="{A} added {T} to group {group}",args={group}},function(c)
        local ok,err=c.access.manage(c.actor,"member",c.args.group,c.target:SteamID64())
        if not ok then return err end
    end)
    rank({id="adduserid",title="Set SteamID group",target="none",description="Put a SteamID in a group, even offline.",
        echo="{A} added {who} to group {group}",args={steam,group}},function(c)
        local ok,err=c.access.manage(c.actor,"member",c.args.group,c.args.steam)
        if not ok then return err end
        c.args.who=nameOf(c,c.args.steam)
    end)
    local function remove(c,id)
        local current=c.access.memberOf(id)
        if not current then return "This player has no Aster group. Their native group is used." end
        local ok,err=c.access.manage(c.actor,"member",current,id,"native")
        if not ok then return err end
    end
    rank({id="removeuser",title="Remove player group",steam=true,description="Remove a player's Aster group.",
        echo="{A} removed {T} from their group"},function(c)
        return remove(c,c.target:SteamID64())
    end)
    rank({id="removeuserid",title="Remove SteamID group",target="none",description="Remove a SteamID's Aster group.",
        echo="{A} removed {who} from their group",args={steam}},function(c)
        c.args.who=nameOf(c,c.args.steam)
        return remove(c,c.args.steam)
    end)

    -- Per-player permissions win over the player's group.
    for _,item in ipairs({{"allow","Allow","gave {perm} access to"},{"deny","Deny","took {perm} access from"},
        {"inherit","Reset","reset {perm} access for"}}) do
        local state,word,verb=item[1],item[2],item[3]
        local suffix=state=="allow" and "allow" or state=="deny" and "deny" or "reset"
        rank({id="user"..suffix,title=word.." player permission",steam=true,
            description=word.." one permission for one player, whatever their group.",
            echo="{A} "..verb:gsub("{perm}","{permission}").." {T}",args={permission}},function(c)
            local ok,err=c.access.manage(c.actor,"userrule",c.target:SteamID64(),c.args.permission,state)
            if not ok then return err end
        end)
        rank({id="user"..suffix.."id",title=word.." SteamID permission",target="none",
            description=word.." one permission for a SteamID, even offline.",
            echo="{A} "..verb:gsub("{perm}","{permission}").." {who}",args={steam,permission}},function(c)
            local ok,err=c.access.manage(c.actor,"userrule",c.args.steam,c.args.permission,state)
            if not ok then return err end
            c.args.who=nameOf(c,c.args.steam)
        end)
        rank({id="group"..suffix,title=word.." group permission",target="none",
            description=word.." one permission for a whole group.",
            echo="{A} "..verb:gsub("{perm}","{permission}").." group {group}",args={group,permission}},function(c)
            local ok,err=c.access.manage(c.actor,"rule",c.args.group,c.args.permission,state)
            if not ok then return err end
        end)
    end

    rank({id="addgroup",title="Create group",target="none",description="Create a group that inherits from another.",
        echo="{A} created group {name}",
        args={{kind="word",key="name",label="New group",max=20},{kind="word",key="parent",label="Inherits from",max=20,default="user"}}},function(c)
        local ok,err=c.access.manage(c.actor,"create",c.args.name,c.args.parent)
        if not ok then return err end
    end)
    rank({id="removegroup",title="Delete group",target="none",description="Delete an empty group.",
        echo="{A} deleted group {group}",args={group}},function(c)
        local ok,err=c.access.manage(c.actor,"delete",c.args.group)
        if not ok then return err end
    end)
    rank({id="renamegroup",title="Rename group",target="none",description="Give a group a new name.",
        echo="{A} renamed group {group} to {name}",args={group,{kind="word",key="name",label="New name",max=20}}},function(c)
        local ok,err=c.access.manage(c.actor,"rename",c.args.group,c.args.name)
        if not ok then return err end
    end)
    rank({id="setgroupparent",title="Set group parent",target="none",description="Choose which group a group inherits from.",
        echo="{A} made group {group} inherit from {parent}",args={group,{kind="word",key="parent",label="Inherits from",max=20}}},function(c)
        local ok,err=c.access.manage(c.actor,"parent",c.args.group,c.args.parent)
        if not ok then return err end
    end)
    rank({id="setgrouppriority",title="Set group priority",target="none",description="Higher priority groups can target lower ones.",
        echo="{A} set the priority of group {group} to {priority}",
        args={group,{kind="int",key="priority",label="Priority",min=0,max=9999}}},function(c)
        local ok,err=c.access.manage(c.actor,"priority",c.args.group,tostring(c.args.priority))
        if not ok then return err end
    end)
    rank({id="setgrouptargets",title="Set group targeting",target="none",
        description="Who a group can target: self, users, lower or any.",
        echo="{A} set targeting for group {group} to {mode}",
        args={group,{kind="word",key="mode",label="self / users / lower / any",max=5}}},function(c)
        local mode=c.args.mode:lower()
        if mode~="self" and mode~="users" and mode~="lower" and mode~="any" then return "Use self, users, lower or any." end
        local ok,err=c.access.manage(c.actor,"targets",c.args.group,mode)
        if not ok then return err end
    end)
end
