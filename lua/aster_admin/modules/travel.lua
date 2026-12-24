return function(add)
    for _,item in ipairs({
        {"goto","Goto","Move to another player.","{A} teleported to {T}"},
        {"bring","Bring","Move this player to you.","{A} brought {T}"},
        {"freezebring","Freeze Bring","Bring and freeze this player.","{A} brought and froze {T}"},
        {"return","Return","Restore the last saved location.","{A} returned {T} to their last position"}
    }) do
        -- goto takes one player; bring and return take several, and return defaults to yourself.
        add({id=item[1],title=item[2],description=item[3],category="Teleportation",echo=item[4],
            target=item[1]~="goto" and "many" or "one",selfDefault=item[1]=="return",
            alive=true,other=item[1]~="return",travel=true},function(c)
            return c.teleport(c.actor,c.target,c.entry.action)
        end)
    end

    add({id="send",title="Send",category="Teleportation",alive=true,travel=true,
        description="Move a player next to another player.",echo="{A} sent {T} to {to}",
        args={{kind="player",key="to",label="Destination player"}}},function(c)
        local to=c.args.to
        if not IsValid(to) or to==c.target then return "Pick two different players." end
        if not to:Alive() or to:InVehicle() then return to:Nick().." must be alive and on foot." end
        local pos=c.nearby(c.target,to)
        if not pos then return "No clear landing spot near "..to:Nick().."." end
        c.place(c.target,pos)
    end)

    add({id="tp",aliases={"teleport"},title="Teleport",category="Teleportation",selfDefault=true,
        alive=true,travel=true,description="Move a player (or yourself) to where you are aiming.",
        echo="{A} teleported {T}"},function(c)
        local t,eye=c.target,c.actor:EyePos()
        local dir=c.actor:GetAimVector()
        local tr=util.TraceLine({start=eye,endpos=eye+dir*16384,filter={c.actor,t},mask=MASK_PLAYERSOLID})
        if tr.HitSky or not tr.Hit then return "Aim at the ground or a wall." end
        local mins,maxs=t:GetHull()
        local base=tr.HitNormal.z>0.7 and tr.HitPos+Vector(0,0,1) or tr.HitPos+tr.HitNormal*(maxs.x+2)-Vector(0,0,maxs.z/2)
        -- Step back towards the aimer until the player fits.
        for step=0,20 do
            local pos=base-dir*(step*16)
            if c.clearAt(t,pos) then
                c.place(t,pos)
                return
            end
        end
        return "No room there."
    end)
end
