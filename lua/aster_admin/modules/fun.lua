-- Punishments and player effects.
return function(add)
    local function slap(t,damage)
        if not IsValid(t) or not t:Alive() then return end
        if t:InVehicle() then t:ExitVehicle() end
        if damage>0 then
            local hp=t:Health()-damage
            if hp<=0 then t:Kill() return end
            t:SetHealth(hp)
        end
        local push=VectorRand()
        push.z=math.abs(push.z)+0.6
        t:SetVelocity(push:GetNormalized()*math.random(250,450))
        t:ViewPunch(Angle(math.random(-15,15),math.random(-15,15),0))
        t:EmitSound("physics/body/body_medium_impact_hard"..math.random(1,6)..".wav")
    end
    local function fx(id,title,help,echo,callback,extra)
        local spec={id=id,title=title,category="Fun",target="many",description=help,echo=echo}
        for k,v in pairs(extra or {}) do spec[k]=v end
        add(spec,callback)
    end
    local damage={kind="int",key="damage",label="Damage",min=0,max=1000,default=0}

    fx("slap","Slap","Knock players around, with optional damage.","{A} slapped {T}",function(c)
        slap(c.target,c.args.damage)
    end,{alive=true,args={damage}})

    fx("whip","Whip","Slap players several times in a row.","{A} whipped {T} {times} times",function(c)
        local t,left=c.target,c.args.times
        timer.Create("AsterAdmin.Whip."..t:UserID(),0.2,left,function() slap(t,c.args.damage) end)
    end,{alive=true,args={{kind="int",key="times",label="Times",min=2,max=100,default=10},damage}})

    fx("slay","Slay","Kill players.","{A} slayed {T}",function(c)
        if c.target:InVehicle() then c.target:ExitVehicle() end
        c.target:Kill()
    end,{alive=true})
    fx("sslay","Silent slay","Kill players without a death notice.","{A} silently slayed {T}",function(c)
        if c.target:InVehicle() then c.target:ExitVehicle() end
        c.target:KillSilent()
    end,{alive=true})

    fx("ignite","Ignite","Set players on fire.","{A} set {T} on fire",function(c)
        c.target:Ignite(c.args.seconds)
    end,{alive=true,args={{kind="int",key="seconds",label="Seconds",min=1,max=300,default=300}}})
    fx("unignite","Extinguish","Put out burning players.","{A} put out {T}",function(c)
        c.target:Extinguish()
    end)
    add({id="unigniteall",title="Extinguish everything",category="Fun",target="none",
        description="Put out every burning player and object.",echo="{A} put out every fire"},function()
        for _,ent in ipairs(ents.GetAll()) do
            if ent:IsOnFire() then ent:Extinguish() end
        end
    end)

    fx("god","God mode","Players take no damage.","{A} granted god mode to {T}",function(c)
        c.target:GodEnable()
    end,{selfDefault=true})
    fx("ungod","Remove god mode","Players take damage again.","{A} removed god mode from {T}",function(c)
        c.target:GodDisable()
    end,{selfDefault=true})

    fx("hp","Set health","Set health to an exact amount.","{A} set the health for {T} to {amount}",function(c)
        c.target:SetHealth(c.args.amount)
        c.entry.reason=c.args.amount.." health"
    end,{alive=true,args={{kind="int",key="amount",label="Health",min=1,max=100000,default=100}}})

    local function paint(t,alpha)
        local list={t}
        for _,w in ipairs(t:GetWeapons()) do list[#list+1]=w end
        for _,e in ipairs(list) do
            e:SetRenderMode(alpha<255 and RENDERMODE_TRANSALPHA or RENDERMODE_NORMAL)
            local col=e:GetColor()
            col.a=alpha
            e:SetColor(col)
        end
        t:DrawShadow(alpha==255)
    end
    fx("cloak","Cloak","Make players see-through or invisible.","{A} cloaked {T}",function(c)
        paint(c.target,255-c.args.amount)
    end,{selfDefault=true,args={{kind="int",key="amount",label="Strength (255 = invisible)",min=0,max=255,default=255}}})
    fx("uncloak","Uncloak","Make players fully visible again.","{A} uncloaked {T}",function(c)
        paint(c.target,255)
    end,{selfDefault=true})

    fx("blind","Blind","Darken the screen of players.","{A} blinded {T}",function(c)
        c.target:SetNWInt("Aster.Blind",c.args.amount)
    end,{args={{kind="int",key="amount",label="Strength (255 = black)",min=1,max=255,default=255}}})
    fx("unblind","Unblind","Give players their sight back.","{A} unblinded {T}",function(c)
        c.target:SetNWInt("Aster.Blind",0)
    end)

    fx("strip","Strip weapons","Remove all weapons.","{A} stripped weapons from {T}",function(c)
        c.target:StripWeapons()
    end,{alive=true})

    ---------------------------------------------------------------- jail
    -- Energy-field jail: no props. The cell is two networked values on the player
    -- (Aster.Jail = floor centre, Aster.JailEnd = release time, 0 = until unjail).
    -- hud.lua draws it and both realms keep the player inside (see FinishMove below),
    -- so movement inside stays smooth.
    local jailed={}
    -- Jailed players lose every weapon except the ones on the jail whitelist. Taken weapons
    -- and ammo come back on release.
    -- The Jail whitelist in the Settings tab edits the same list (see whitelist.lua).
    local whitelist=include("aster_admin/whitelist.lua")
    local function keeps(class) return whitelist.has(class) end
    -- Takes away every weapon not on the list. Returns what was taken so it can be given back.
    local function stripJailed(t)
        local taken={}
        for _,w in ipairs(t:GetWeapons()) do
            local class=w:GetClass()
            if not keeps(class) then
                taken[#taken+1]={class,w:Clip1(),w:Clip2()}
                t:StripWeapon(class)
            end
        end
        local active=t:GetActiveWeapon()
        if not IsValid(active) then
            local first=t:GetWeapons()[1]
            if IsValid(first) then t:SelectWeapon(first:GetClass()) end
        end
        return taken
    end
    local function takeWeapons(t)
        local kit={ammo=t:GetAmmo(),active=IsValid(t:GetActiveWeapon()) and t:GetActiveWeapon():GetClass()}
        kit.weapons=stripJailed(t)
        return kit
    end
    local function giveWeapons(t,kit)
        if not kit or not t:Alive() then return end
        for _,item in ipairs(kit.weapons) do
            local w=t:Give(item[1],true)
            if IsValid(w) then
                if item[2]>=0 then w:SetClip1(item[2]) end
                if item[3]>=0 then w:SetClip2(item[3]) end
            end
        end
        for id,count in pairs(kit.ammo or {}) do t:SetAmmo(count,id) end
        if kit.active then t:SelectWeapon(kit.active) end
    end
    local function unjail(t)
        local cell=jailed[t]
        if not cell then return false end
        jailed[t]=nil
        if IsValid(t) then
            timer.Remove("AsterAdmin.Jail."..t:UserID())
            t:SetNWBool("Aster.Jailed",false)
            giveWeapons(t,cell.kit)
        end
        return true
    end
    local function jail(t,pos,seconds)
        local old=jailed[t]
        if old then jailed[t]=nil timer.Remove("AsterAdmin.Jail."..t:UserID()) end
        if t:InVehicle() then t:ExitVehicle() end
        if t:GetMoveType()==MOVETYPE_NOCLIP then t:SetMoveType(MOVETYPE_WALK) end
        t:SetPos(pos+Vector(0,0,2))
        t:SetLocalVelocity(vector_origin)
        -- Jailing someone again keeps the weapons saved the first time.
        jailed[t]={center=pos,kit=old and old.kit or takeWeapons(t)}
        t:SetNWVector("Aster.Jail",pos)
        t:SetNWFloat("Aster.JailEnd",seconds>0 and CurTime()+seconds or 0)
        t:SetNWBool("Aster.Jailed",true)
        if seconds>0 then
            timer.Create("AsterAdmin.Jail."..t:UserID(),seconds,1,function()
                if unjail(t) and IsValid(t) then t:ChatPrint("[Aster] Your jail time is over.") end
            end)
        end
    end
    local seconds={kind="int",key="seconds",label="Seconds (0 = until unjail)",min=0,max=86400,default=0}
    fx("jail","Jail","Lock players in a cell where they stand.","{A} jailed {T}",function(c)
        if not c.target:IsOnGround() and c.target:GetMoveType()~=MOVETYPE_NOCLIP then
            -- Drop the cell to the floor below them.
            local tr=util.TraceLine({start=c.target:GetPos(),endpos=c.target:GetPos()-Vector(0,0,4096),filter=c.target})
            jail(c.target,tr.HitPos,c.args.seconds)
        else
            jail(c.target,c.target:GetPos(),c.args.seconds)
        end
    end,{alive=true,args={seconds}})
    add({id="jailtp",title="Jail at aim",category="Fun",alive=true,
        description="Move a player to where you aim and jail them there.",echo="{A} teleported and jailed {T}",
        args={seconds}},function(c)
        local eye=c.actor:EyePos()
        local tr=util.TraceLine({start=eye,endpos=eye+c.actor:GetAimVector()*16384,filter={c.actor,c.target}})
        if not tr.Hit or tr.HitSky or tr.HitNormal.z<0.7 then return "Aim at the floor." end
        local pos=tr.HitPos
        local back=c.actor:GetAimVector()
        back.z=0
        pos=pos-back:GetNormalized()*48
        local ground=util.TraceLine({start=pos+Vector(0,0,32),endpos=pos-Vector(0,0,256),filter={c.actor,c.target}})
        if not ground.Hit then return "No room there." end
        jail(c.target,ground.HitPos,c.args.seconds)
    end)
    fx("unjail","Unjail","Let jailed players out.","{A} unjailed {T}",function(c)
        if not unjail(c.target) then return "Not jailed." end
    end)

    ---------------------------------------------------------------- ragdoll
    local ragdolled={}
    local function unragdoll(t)
        local state=ragdolled[t]
        if not state then return false end
        ragdolled[t]=nil
        local pos=IsValid(state.body) and state.body:GetPos() or state.pos
        if IsValid(state.body) then state.body:Remove() end
        if not IsValid(t) then return true end
        t:UnSpectate()
        t:Spawn()
        t:SetPos(pos+Vector(0,0,4))
        t:SetHealth(state.health)
        t:SetArmor(state.armor)
        t:StripWeapons()
        for _,class in ipairs(state.weapons) do t:Give(class) end
        return true
    end
    fx("ragdoll","Ragdoll","Turn players into a limp ragdoll.","{A} ragdolled {T}",function(c)
        local t=c.target
        if ragdolled[t] then return "Already a ragdoll." end
        if jailed[t] then return "Unjail them first." end
        if t:InVehicle() then t:ExitVehicle() end
        local body=ents.Create("prop_ragdoll")
        body:SetModel(t:GetModel())
        body:SetPos(t:GetPos())
        body:SetAngles(t:GetAngles())
        body:Spawn()
        body:Activate()
        local velocity=t:GetVelocity()
        for i=0,body:GetPhysicsObjectCount()-1 do
            local bone=body:GetPhysicsObjectNum(i)
            local pos,ang=t:GetBonePosition(body:TranslatePhysBoneToBone(i))
            if IsValid(bone) then
                if pos and ang then bone:SetPos(pos) bone:SetAngles(ang) end
                bone:SetVelocity(velocity)
            end
        end
        body.AsterRagdoll=t
        local weapons={}
        for _,w in ipairs(t:GetWeapons()) do weapons[#weapons+1]=w:GetClass() end
        ragdolled[t]={body=body,pos=t:GetPos(),health=t:Health(),armor=t:Armor(),weapons=weapons}
        t:StripWeapons()
        t:Spectate(OBS_MODE_CHASE)
        t:SpectateEntity(body)
    end,{alive=true})
    fx("unragdoll","Unragdoll","Let ragdolled players stand up.","{A} unragdolled {T}",function(c)
        if not unragdoll(c.target) then return "Not a ragdoll." end
    end)

    ---------------------------------------------------------------- maul
    local maulers={}
    local function clearMaul(t)
        for _,npc in ipairs(maulers[t] or {}) do if IsValid(npc) then npc:Remove() end end
        maulers[t]=nil
    end
    fx("maul","Maul","Surround players with fast zombies.","{A} mauled {T}",function(c)
        local t=c.target
        clearMaul(t)
        local list={}
        for i=1,4 do
            local dir=Angle(0,i*90,0):Forward()
            local pos=t:GetPos()+dir*80+Vector(0,0,8)
            local npc=ents.Create("npc_fastzombie")
            if IsValid(npc) then
                npc:SetPos(pos)
                npc:SetAngles((-dir):Angle())
                npc.AsterPunish=true
                npc:Spawn()
                npc:Activate()
                npc:AddEntityRelationship(t,D_HT,99)
                npc:SetEnemy(t)
                list[#list+1]=npc
            end
        end
        maulers[t]=list
        timer.Create("AsterAdmin.Maul."..t:UserID(),30,1,function() clearMaul(t) end)
    end,{alive=true})

    ---------------------------------------------------------------- shared rules
    local function died(t)
        clearMaul(t)
        local state=ragdolled[t]
        if state then
            -- Slain while a ragdoll: drop the body and let them respawn normally.
            ragdolled[t]=nil
            if IsValid(state.body) then state.body:Remove() end
            t:UnSpectate()
        end
    end
    hook.Add("PlayerDeath","AsterAdmin.Fun",died)
    hook.Add("PlayerSilentDeath","AsterAdmin.Fun",died)
    hook.Add("PlayerDisconnected","AsterAdmin.Fun",function(t)
        unjail(t)
        clearMaul(t)
        local state=ragdolled[t]
        if state then
            if IsValid(state.body) then state.body:Remove() end
            ragdolled[t]=nil
        end
    end)
    hook.Add("PlayerSpawn","AsterAdmin.Fun",function(t)
        local cell=jailed[t]
        if cell then
            -- Respawning does not get you out of jail.
            timer.Simple(0,function()
                if not IsValid(t) or not jailed[t] then return end
                t:SetPos(cell.center+Vector(0,0,4))
                -- The normal loadout ran; take away what is not on the whitelist again.
                stripJailed(t)
            end)
        end
    end)
    hook.Add("EntityRemoved","AsterAdmin.Fun",function(e)
        local t=e.AsterRagdoll
        if t and ragdolled[t] and ragdolled[t].body==e then
            timer.Simple(0,function() if IsValid(t) then unragdoll(t) end end)
        end
    end)
    local function locked(p) return jailed[p] or ragdolled[p] end
    local function deny(p) if locked(p) then return false end end
    for _,name in ipairs({"PlayerNoClip","CanPlayerSuicide","PlayerSpawnObject","PlayerSpawnProp","PlayerSpawnSENT",
        "PlayerSpawnSWEP","PlayerSpawnVehicle","PlayerSpawnNPC","PlayerSpawnEffect","PlayerSpawnRagdoll",
        "PlayerGiveSWEP","CanPlayerEnterVehicle"}) do
        hook.Add(name,"AsterAdmin.Jail",deny)
    end
    -- No weapons, tools, physgun, context menu, driving or pressing buttons while jailed.
    for _,name in ipairs({"PlayerCanPickupItem","CanTool","CanProperty","CanDrive",
        "PlayerUse","GravGunPickupAllowed","GravGunPunt"}) do
        hook.Add(name,"AsterAdmin.Jail",deny)
    end
    hook.Add("PhysgunPickup","AsterAdmin.Jail",function(p,e)
        if e.AsterRagdoll or locked(p) then return false end
    end)
    -- Only whitelisted weapons can be picked up in jail (DarkRP keys and similar).
    hook.Add("PlayerCanPickupWeapon","AsterAdmin.Jail",function(p,w)
        if ragdolled[p] then return false end
        if jailed[p] and not keeps(w:GetClass()) then return false end
    end)

    -- Jailed players cannot hurt anyone: not with weapons, and not with things they own
    -- (props, explosives, vehicles, NPCs) that are still out in the map. They can still hurt themself.
    local function ownerOf(e)
        if not IsValid(e) then return end
        if e:IsPlayer() then return e end
        if e.CPPIGetOwner then
            local owner=e:CPPIGetOwner()
            if IsValid(owner) then return owner end
        end
        if e.GetCreator and IsValid(e:GetCreator()) then return e:GetCreator() end
        if IsValid(e:GetOwner()) and e:GetOwner():IsPlayer() then return e:GetOwner() end
        if e.GetPhysicsAttacker and IsValid(e:GetPhysicsAttacker()) then return e:GetPhysicsAttacker() end
    end
    -- Jailed players also cannot be hurt by anyone else: not by players, their props or NPCs.
    -- Staff punishments still work (slap, slay, ignite and maul do not count as someone else).
    local function fromSomeoneElse(victim,source)
        if not IsValid(source) or source==victim or source.AsterPunish then return false end
        if source:IsNPC() or source:IsNextBot() then return true end
        local owner=ownerOf(source)
        return IsValid(owner) and owner~=victim
    end
    hook.Add("EntityTakeDamage","AsterAdmin.Jail",function(victim,info)
        local sources={info:GetAttacker(),info:GetInflictor()}
        for _,source in ipairs(sources) do
            local owner=ownerOf(source)
            if IsValid(owner) and jailed[owner] and owner~=victim then return true end
        end
        if victim:IsPlayer() and jailed[victim] then
            for _,source in ipairs(sources) do
                if fromSomeoneElse(victim,source) then return true end
            end
        end
    end)
    -- The energy field has no props, so a map cleanup leaves the jail in place.
    hook.Add("PreCleanupMap","AsterAdmin.Fun",function()
        for t in pairs(ragdolled) do unragdoll(t) end
    end)
    -- Keeps jailed players inside the field. Shared with the client for smooth movement.
    include("aster_admin/jailfield.lua")
end
