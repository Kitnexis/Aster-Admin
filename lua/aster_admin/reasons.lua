-- Saved reasons for the ▼ lists next to reason boxes. Each reason is tagged for warn, kick
-- and/or ban, and each ▼ list only shows the reasons tagged for it.
-- Stored in garrysmod/data/aster_admin/reasons.json. The first start fills in ready-made reasons
-- for the gamemode (reason_presets.lua). Edited in Settings, Reasons,
-- by players with the "reasons" permission. Every client gets the list, so menus can show it.
-- For other addons (AstWarn...): Aster.GetReasons(kind) -> list of reason texts for "warn",
-- "kick" or "ban" (nil = all), and the hook "Aster.ReasonsChanged".
local KINDS={"warn","kick","ban"}
if SERVER then
    local PATH="aster_admin/reasons.json"
    local presets=include("aster_admin/reason_presets.lua")
    local R={}
    -- Every entry: {text=..., warn=bool, kick=bool, ban=bool}. Old plain texts count for all three.
    function R.list()
        local out={}
        for _,v in ipairs(util.JSONToTable(file.Read(PATH,"DATA") or "") or {}) do
            if isstring(v) then v={text=v,warn=true,kick=true,ban=true} end
            if istable(v) and isstring(v.text) and v.text~="" then
                out[#out+1]={text=v.text,warn=v.warn==true,kick=v.kick==true,ban=v.ban==true}
            end
        end
        return out
    end
    function R.texts(kind)
        local out={}
        for _,v in ipairs(R.list()) do if not kind or v[kind] then out[#out+1]=v.text end end
        return out
    end
    local function broadcast(p)
        net.Start("aster_reasons")
        net.WriteTable(R.list())
        local preset=presets.current()
        net.WriteString(preset and preset.title or "")
        if p then net.Send(p) else net.Broadcast() end
    end
    local audit,identity
    -- op: "add" (new reason, tagged for all three), "remove", or "toggle" (one tag on or off).
    local function change(op,text,kind,by)
        text=string.Trim(tostring(text or "")):gsub("%s+"," "):sub(1,100)
        if text=="" and op~="preset" then return false end
        local list=R.list()
        local found
        for i,v in ipairs(list) do if v.text:lower()==text:lower() then found=i end end
        local what
        if op=="add" and not found then
            list[#list+1]={text=text,warn=true,kick=true,ban=true}
            what="Added reason: "..text
        elseif op=="remove" and found then
            table.remove(list,found)
            what="Removed reason: "..text
        elseif op=="preset" then
            -- Adds the ready-made reasons for this gamemode that are not on the list yet.
            local have={}
            for _,v in ipairs(list) do have[v.text:lower()]=true end
            local added=0
            for _,v in ipairs(presets.entries(presets.current())) do
                if not have[v.text:lower()] then list[#list+1]=v added=added+1 end
            end
            if added==0 then return false end
            what="Added "..added.." ready-made reasons"
        elseif op=="toggle" and found and table.HasValue(KINDS,kind) then
            list[found][kind]=not list[found][kind]
            what=(list[found][kind] and "Reason now used for " or "Reason no longer used for ")..kind..": "..text
        else return false end
        table.sort(list,function(a,b) return a.text:lower()<b.text:lower() end)
        file.Write(PATH,util.TableToJSON(list,true))
        if audit then
            audit({time=os.time(),actor=IsValid(by) and identity(by) or {name="(Console)",steam=""},action="settings",
                target={},reason=what})
        end
        broadcast()
        hook.Run("Aster.ReasonsChanged")
        return true
    end
    function R.install(access,a,i)
        audit,identity=a,i
        util.AddNetworkString("aster_reasons")
        -- First start (no reasons file yet): fill in the ready-made reasons for this gamemode.
        -- Runs once the gamemode has loaded, so DarkRP and others can be recognised.
        hook.Add("Initialize","AsterAdmin.ReasonPresets",function()
            if not file.Exists(PATH,"DATA") then
                file.Write(PATH,util.TableToJSON(presets.entries(presets.current()),true))
            end
        end)
        Aster.GetReasons=R.texts
        hook.Add("PlayerInitialSpawn","AsterAdmin.Reasons",function(p)
            timer.Simple(2,function() if IsValid(p) then broadcast(p) end end)
        end)
        local last=setmetatable({},{__mode="k"})
        net.Receive("aster_reasons",function(_,p)
            if not IsValid(p) or (last[p] or 0)>CurTime() then return end
            last[p]=CurTime()+0.2
            local op,text,kind=net.ReadString(),net.ReadString(),net.ReadString()
            if op~="get" and access.allowed(p,"reasons") then change(op,text,kind,p) end
            broadcast(p)
        end)
    end
    return R
end

---------------------------------------------------------------- client
Aster.Reasons=Aster.Reasons or {}
local receive
net.Receive("aster_reasons",function()
    Aster.Reasons=net.ReadTable()
    Aster.ReasonPreset=net.ReadString()
    if receive then receive() end
end)
local function send(op,text,kind)
    net.Start("aster_reasons")
    net.WriteString(op)
    net.WriteString(text or "")
    net.WriteString(kind or "")
    net.SendToServer()
end
-- A small ▼ button next to a reason box: pick a saved reason to fill it in.
-- kind: "warn", "kick" or "ban" shows only those reasons; nil shows every reason.
function Aster.ReasonButton(parent,entry,x,y,size,kind)
    local b=vgui.Create("DButton",parent)
    b:SetPos(x,y)
    b:SetSize(size,size)
    b:SetText("")
    b:SetTooltip("Pick a saved reason")
    b.Paint=function(self,cw,ch)
        draw.RoundedBox(5,0,0,cw,ch,self:IsHovered() and Color(31,67,73) or Color(43,53,70))
        draw.SimpleText("▼","DermaDefault",cw/2,ch/2,Color(239,244,251),TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
    end
    b.DoClick=function()
        local menu=DermaMenu()
        local shown=0
        for _,r in ipairs(Aster.Reasons) do
            if not kind or r[kind] then
                shown=shown+1
                menu:AddOption(r.text,function() entry:SetText(r.text) entry:SetCaretPos(#r.text) end)
            end
        end
        if shown==0 then menu:AddOption("No saved reasons yet (Settings, Reasons)"):SetEnabled(false) end
        menu:Open()
    end
    return b
end

-- Settings, Reasons tab. Click Warn, Kick or Ban on a reason to turn that tag on or off.
return function(root,u)
    local names={warn="Warn",kick="Kick",ban="Ban"}
    local function draw()
        u.saveScroll(root)
        root:Clear()
        u.heading(root,"Reasons","Saved reasons show in the ▼ list next to reason boxes. Tag each one for warn, kick or ban.")
        local add=u.line(root,54,function(_,cw,ch) u.fill(u.ink,cw,ch) end)
        local typed=u.input(add,10,10,300,"New reason, e.g. RDM")
        local function save() send("add",typed:GetValue()) end
        local button=u.button(add,0,10,90,34,"Add",u.accent,save)
        typed.OnEnter=save
        add.PerformLayout=function(_,cw) typed:SetWide(cw-122) button:SetPos(cw-102,10) end
        -- Ready-made reasons for this gamemode (and general ones). Only adds what is missing.
        local title=Aster.ReasonPreset~="" and Aster.ReasonPreset.." reasons" or "general reasons"
        local preset=u.line(root,50,function(_,cw,ch)
            u.fill(u.ink,cw,ch)
            u.text("Ready-made reasons, already tagged. Only adds the ones you do not have.",12,25,u.muted,"Small")
        end)
        local presetButton=u.button(preset,0,8,220,34,"Add "..title,u.accent,function() send("preset") end)
        preset.PerformLayout=function(_,cw) presetButton:SetPos(cw-232,8) end
        if #Aster.Reasons==0 then
            u.line(root,36,function() u.text("No saved reasons yet.",8,18,u.muted,"Small") end)
        end
        for _,r in ipairs(Aster.Reasons) do
            local row=u.line(root,48,function(_,cw,ch)
                u.fill(u.ink,cw,ch)
                u.text(r.text,12,24,u.white)
            end)
            local tags={}
            for i,kind in ipairs(KINDS) do
                local tag=u.button(row,0,8,70,32,names[kind],u.white,function() send("toggle",r.text,kind) end)
                tag.Paint=function(self,cw,ch)
                    u.fill(r[kind] and u.selected or self:IsHovered() and u.tile or u.panel,cw,ch)
                    u.text((r[kind] and "✓ " or "")..names[kind],cw/2,ch/2,r[kind] and u.accent or u.muted,"Small",TEXT_ALIGN_CENTER)
                end
                tag:SetTooltip(r[kind] and "Shown for "..kind.." (click to hide)" or "Hidden for "..kind.." (click to show)")
                tags[i]=tag
            end
            local remove=u.button(row,0,8,84,32,"Remove",u.red,function() send("remove",r.text) end)
            row.PerformLayout=function(_,cw)
                remove:SetPos(cw-92,8)
                for i,tag in ipairs(tags) do tag:SetPos(cw-92-(4-i)*76,8) end
            end
        end
        u.restoreScroll(root,"reasons")
    end
    receive=function() if IsValid(root) then draw() end end
    return function() send("get") end
end
