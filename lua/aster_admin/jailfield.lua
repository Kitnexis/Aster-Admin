-- Energy-field jail walls. Runs on server and client so movement is predicted without jitter.
-- The field is a box on the floor, HALF units out from the centre and HEIGHT units tall.
local HALF,HEIGHT=48,120
local ROOM=HALF-17          -- player hull is 32 wide, plus 1 unit of space
local CEILING=HEIGHT-73     -- player is 72 tall
hook.Add("FinishMove","AsterAdmin.JailField",function(p,mv)
    if not p:GetNWBool("Aster.Jailed",false) then return end
    local c=p:GetNWVector("Aster.Jail",vector_origin)
    local pos,vel=mv:GetOrigin(),mv:GetVelocity()
    local changed=false
    for _,axis in ipairs({"x","y"}) do
        local d=pos[axis]-c[axis]
        if d>ROOM then
            pos[axis]=c[axis]+ROOM
            if vel[axis]>0 then vel[axis]=0 end
            changed=true
        elseif d<-ROOM then
            pos[axis]=c[axis]-ROOM
            if vel[axis]<0 then vel[axis]=0 end
            changed=true
        end
    end
    if pos.z>c.z+CEILING then
        pos.z=c.z+CEILING
        if vel.z>0 then vel.z=0 end
        changed=true
    elseif pos.z<c.z-8 then
        pos.z=c.z
        vel.z=0
        changed=true
    end
    if changed then
        mv:SetOrigin(pos)
        mv:SetVelocity(vel)
    end
end)
return {HALF=HALF,HEIGHT=HEIGHT}
