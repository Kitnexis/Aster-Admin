return function(access,audit,identity,tell,clearAt)
    local held,locked={},{}
    local function log(p,t,action)
        audit({time=os.time(),actor=identity(p),target=identity(t),action=action})
    end
    local function permit(p,t)
        return IsValid(p) and IsValid(t) and t:IsPlayer() and p~=t and p:Alive() and t:Alive()
            and not p:InVehicle() and not t:InVehicle() and not p:IsFrozen()
            and not t.PhysgunDisabled and access.allowed(p,"physgun") and access.target(p,t)
    end
    local function restore(t,state)
        if not IsValid(t) then return end
        if t:GetMoveType()==MOVETYPE_NONE then t:SetMoveType(state.move) end
        t:SetLocalVelocity(vector_origin)
    end
    local function release(t)
        local state=locked[t]
        if not state then return end
        locked[t]=nil
        if IsValid(t) then
            t:Freeze(false)
            restore(t,state)
        end
    end
    local function finish(t,freeze)
        local state=held[t]
        if not state then return end
        held[t]=nil
        if not IsValid(t) then return end
        local p=state.owner
        if t:Alive() and not clearAt(t,t:GetPos()) and clearAt(t,state.start) then t:SetPos(state.start) end
        if freeze and permit(p,t) and access.allowed(p,"freeze") and access.allowed(p,"unfreeze") then
            locked[t]=state
            t:SetLocalVelocity(vector_origin)
            t:SetMoveType(MOVETYPE_NONE)
            t:Freeze(true)
            log(p,t,"Air freeze")
            tell(p,"Frozen. Grab them again with the physgun to unfreeze.")
        else
            restore(t,state)
            if IsValid(p) then log(p,t,"Physgun drop") end
        end
    end
    local function listen(name,callback)
        hook.Add(name,"AsterAdmin.Grip."..name,callback)
    end
    -- A frozen player (air freeze or !freeze) can be grabbed again by staff who may unfreeze;
    -- grabbing unfreezes them, and dropping lets them go. Right-click while holding freezes.
    local function frozen(t) return locked[t]~=nil or t:IsFrozen() end
    local function regrab(p,t) return frozen(t) and access.allowed(p,"unfreeze") end
    listen("PhysgunPickup",function(p,t)
        if not IsValid(t) or not t:IsPlayer() then return end
        if held[t] then return held[t].owner==p and permit(p,t) end
        if not permit(p,t) or held[p] then return false end
        if frozen(t) then return regrab(p,t) end
        return t:GetMoveType()==MOVETYPE_WALK
    end)
    listen("OnPhysgunPickup",function(p,t)
        if not IsValid(t) or not t:IsPlayer() or not permit(p,t) or held[t] then return end
        if frozen(t) then
            if not regrab(p,t) then return end
            if locked[t] then release(t) else t:Freeze(false) end
            log(p,t,"Physgun unfreeze")
        end
        if t:GetMoveType()~=MOVETYPE_WALK then return end
        held[t]={owner=p,move=t:GetMoveType(),start=t:GetPos()}
        t:SetMoveType(MOVETYPE_NONE)
        t:SetLocalVelocity(vector_origin)
        log(p,t,"Physgun pickup")
    end)
    listen("OnPhysgunFreeze",function(_,_,t,p)
        if not held[t] or held[t].owner~=p then return end
        finish(t,true)
        return true
    end)
    listen("PhysgunDrop",function(p,t)
        if held[t] and held[t].owner==p then finish(t,p:KeyDown(IN_ATTACK2)) end
    end)
    local function cleanup(p)
        finish(p,false)
        release(p)
        for t,state in pairs(held) do if state.owner==p then finish(t,false) end end
        for t,state in pairs(locked) do if state.owner==p then release(t) end end
    end
    listen("PlayerDeath",cleanup)
    listen("PlayerSilentDeath",cleanup)
    listen("PlayerDisconnected",cleanup)
    listen("PlayerSpawn",cleanup)
    listen("CanPlayerEnterVehicle",function(t) if held[t] or locked[t] then return false end end)
    listen("PlayerNoClip",function(t) if held[t] or locked[t] then return false end end)
    local nextCheck=0
    listen("Think",function()
        if CurTime()<nextCheck then return end
        nextCheck=CurTime()+0.25
        for t,state in pairs(held) do
            local p=state.owner
            if not permit(p,t) or not p:KeyDown(IN_ATTACK) then finish(t,false) end
        end
        for t,state in pairs(locked) do
            local p=state.owner
            if not IsValid(t) or not t:IsFrozen() or not IsValid(p) or not access.target(p,t)
                or not access.allowed(p,"physgun") or not access.allowed(p,"freeze")
                or not access.allowed(p,"unfreeze") then release(t) end
        end
    end)
    listen("PreCleanupMap",function()
        for t in pairs(held) do finish(t,false) end
        for t in pairs(locked) do release(t) end
    end)
    return {release=release,busy=function(t) return held[t]~=nil end}
end

