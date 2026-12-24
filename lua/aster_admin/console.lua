-- Three independently scrolling lanes. A selection is bound to this session's user IDs.
-- Memory survives closing the menu (for the rest of the game session): the chosen command,
-- the selected players, both search boxes and what was typed in each command's fields.
-- So an admin who closes the menu mid-ban comes back to the same ban, reason and player.
local memory={fields={},selected={}}
return function(root,w,h,u,catalog,state)
    local left=math.floor(w*.245)
    local mid=math.floor(w*.375)
    local right=w-left-mid-16
    local rail=u.box(root,0,0,left,h)
    local roster=u.box(root,left+8,0,mid,h)
    local form=u.box(root,left+mid+16,0,right,h)
    local function caption(parent,title)
        local header=u.widget("DPanel",parent,12,4,180,30)
        header.Paint=function() u.text(title,0,15,u.muted,"Small") end
    end
    caption(rail,"COMMANDS")
    caption(roster,"TARGETS")
    local filter=u.input(rail,8,36,left-16,"Find a command")
    local search=u.input(roster,8,36,mid-16,"Name, rank or SteamID")
    local list=u.widget("DScrollPanel",rail,2,76,left-4,h-83)
    local players=u.widget("DScrollPanel",roster,2,76,mid-4,h-83)
    local options=u.widget("DScrollPanel",form,0,0,right,h-66)
    local current,selected,fields,closed=nil,{},{},memory.closed or {}
    memory.closed=closed
    -- Put a list back at a scroll position after it was rebuilt. Lay it out first so the
    -- height is known, and once more next frame in case the rows were not sized yet.
    local function holdScroll(panel,y)
        if not y or y<=0 then return end
        local function apply()
            if not IsValid(panel) then return end
            panel:GetCanvas():InvalidateLayout(true)
            panel:InvalidateLayout(true)
            panel:GetVBar():SetScroll(y)
        end
        apply()
        timer.Simple(0,apply)
    end
    local function matches(t)
        if not current or current.target=="none" or not IsValid(t) then return false end
        if not (current.anyone or state.targets[tostring(t:UserID())]) or current.other and t==LocalPlayer() then return false end
        if current.alive and not t:Alive() or current.steam and t:IsBot() then return false end
        return true
    end
    local function group(t)
        local key=t:GetNWString("Aster.Role","")
        local rank=Aster.GetRanks()[key~="" and key or t:GetUserGroup()]
        if rank and rank.label then return rank.label end
        return key~="" and key or t:GetUserGroup()
    end
    local function selection()
        local ids,names={},{}
        for id,t in pairs(selected) do
            if matches(t) and t:UserID()==id then
                ids[#ids+1]=id
                names[#names+1]=t:Nick()
            else selected[id]=nil end
        end
        return ids,names
    end
    -- top=true when the search changed: then start at the top. Otherwise keep the position.
    local function populate(top)
        local keep=not top and players:GetVBar():GetScroll()
        players:Clear()
        local term=string.Trim(search:GetValue()):lower()
        local visible={}
        for _,p in ipairs(player.GetAll()) do
            local key=p:Nick().." "..group(p).." "..p:SteamID().." "..(p:SteamID64() or "")
            if matches(p) and key:lower():find(term,1,true) then visible[#visible+1]=p end
        end
        table.sort(visible,function(a,b) return a:Nick():lower()<b:Nick():lower() end)
        if #visible==0 then
            local msg=current and current.target=="none" and "No player selection needed" or "No eligible players"
            u.line(players,36,function() u.text(msg,4,18,u.muted,"Small") end)
        end
        for _,t in ipairs(visible) do
            local id=t:UserID()
            local row=u.line(players,50,function(self,cw,ch)
                if not IsValid(t) then return end
                local chosen=selected[id]==t
                u.fill(chosen and u.selected or self:IsHovered() and u.tile or u.panel,cw,ch)
                u.text(t:Nick(),51,15,chosen and u.accent or u.white)
                u.text(group(t).."    /    #"..id.."    /    "..t:Ping().." ms",51,35,u.muted,"Small")
                if chosen then u.text("✓",cw-14,24,u.accent,"Body",TEXT_ALIGN_CENTER) end
            end,function()
                if not matches(t) or id~=t:UserID() then return end
                if selected[id] then selected[id]=nil return end
                if current.target~="many" then selected={} end
                selected[id]=t
            end,5)
            local avatar=u.widget("AvatarImage",row,8,9,32,32)
            avatar:SetPlayer(t,32)
            avatar:SetMouseInputEnabled(false)
            row:SetTooltip("Right-click to copy SteamID64")
            row.DoRightClick=function() if IsValid(t) then SetClipboardText(t:SteamID64() or "") end end
        end
        holdScroll(players,keep)
    end
    local status=""
    local function execute()
        local spec=current
        if not spec or not state.allowed[spec.id] then return end
        local ids,names=selection()
        if spec.target~="none" and #ids==0 and spec.selfDefault then
            ids,names={LocalPlayer():UserID()},{"yourself"}
        end
        if spec.target~="none" and #ids==0 then status="Select a player." return end
        if #ids>32 then status="Select up to 32 players." return end
        local values={}
        for i,arg in ipairs(spec.args) do
            local v=string.Trim(fields[i]:GetValue())
            if v=="" and arg.default~=nil then v=tostring(arg.default) end
            if v=="" and arg.optional then
                -- Left empty on purpose; the server treats it as not given.
            elseif arg.kind=="int" then
                local n=tonumber(v)
                if not n or n~=math.floor(n) or n<arg.min or n>arg.max then
                    status=arg.label.." must be "..arg.min.."–"..arg.max.."." return
                end
            elseif arg.kind=="steam" and not (#v==17 and v:match("^%d+$")) and not v:upper():match("^STEAM_%d:%d:%d+$") then
                status="Enter a SteamID64 or STEAM_0:X:Y." return
            elseif arg.kind~="steam" and (v=="" or #v>(arg.max or 140)) then status="Check "..arg.label.."." return
            elseif arg.kind=="word" and v:find("%s") then status=arg.label.." must be one word." return end
            values[i]=v
        end
        local function send()
            if not IsValid(root) or spec~=current or not state.allowed[spec.id] then return end
            for _,id in ipairs(ids) do
                local t=selected[id]
                local self=spec.selfDefault and id==LocalPlayer():UserID() and not t
                if not self and (not matches(t) or t:UserID()~=id) then status="Selection changed." return end
            end
            net.Start("aster_action")
            net.WriteString(spec.id)
            net.WriteUInt(#ids,6)
            for _,id in ipairs(ids) do net.WriteUInt(id,32) end
            for _,v in ipairs(values) do net.WriteString(v) end
            net.SendToServer()
            status="Sent. Check chat for the result."
        end
        -- No "are you sure?" step: Run sends the command straight away.
        send()
    end
    local submit=u.button(form,10,h-48,right-20,38,"Run",u.accent,execute)
    submit.Paint=function(self,cw,ch)
        u.fill(self:IsHovered() and u.selected or u.tile,cw,ch)
        u.text(current and current.title or "Choose a command",cw/2,ch/2,u.accent,"Body",TEXT_ALIGN_CENTER)
    end
    -- Keep what was typed for the current command, so switching away and back loses nothing.
    local function rememberFields()
        if not current then return end
        local values={}
        for i,entry in pairs(fields) do
            if IsValid(entry) then values[i]=entry:GetValue() end
        end
        memory.fields[current.id]=values
    end
    local function choose(id,t,prefill)
        local spec=catalog.byID[id]
        if not spec or spec.passive or spec.consoleOnly or spec.playerCommand or not state.allowed[id] then return end
        rememberFields()
        current,fields,status=spec,{},""
        if t then selected={[t:UserID()]=t} end
        local ids=selection()
        if #ids>1 and spec.target~="many" then selected={} end
        options:Clear()
        options:GetVBar():SetScroll(0)
        u.line(options,78,function()
            u.text(spec.title,4,18,u.white,"Title")
            u.text(spec.description,4,44,u.muted,"Small")
            u.text(spec.usage,4,65,u.blue,"Small")
        end)
        if spec.target~="none" then
            local summary=u.line(options,62,function(_,cw,ch)
                u.fill(u.ink,cw,ch)
                local ids,names=selection()
                local title=#ids==0 and (spec.selfDefault and "Nobody selected: runs on yourself"
                    or spec.target=="many" and "Select one or more" or "Select one player") or #ids.." selected"
                u.text(title,8,16,u.accent,"Small")
                u.text(table.concat(names,", "),8,40,u.white,"Small")
            end,function() selected={} status="" end)
            summary:SetTooltip("Click to clear selection")
        end
        for i,arg in ipairs(spec.args) do
            local row=u.line(options,66,function()
                local info=arg.kind=="int" and ("   "..arg.min.."–"..arg.max) or ""
                u.text(arg.label..info,3,14,u.muted,"Small")
            end)
            local entry=u.input(row,0,27,right-38,arg.label)
            fields[i]=entry
            if arg.default~=nil then entry:SetText(tostring(arg.default)) end
            local saved=memory.fields[id] and memory.fields[id][i]
            if saved then entry:SetText(saved) end
            if arg.kind=="steam" and prefill then entry:SetText(prefill) end
            -- Reason boxes get a ▼ list of saved reasons (Settings, Reasons).
            local kinds={ban="ban",banid="ban",voteban="ban",kick="kick",votekick="kick"}
            local pick=arg.key=="reason" and Aster.ReasonButton(row,entry,0,27,34,kinds[id])
            row.PerformLayout=function(_,cw)
                entry:SetWide(pick and cw-40 or cw)
                if pick then pick:SetPos(cw-34,27) end
            end
        end
        u.line(options,36,function() u.text(status,4,16,u.muted,"Small") end)
        populate()
    end
    local function build(top)
        local keep=not top and list:GetVBar():GetScroll()
        list:Clear()
        local term=string.Trim(filter:GetValue()):lower()
        for _,section in ipairs(catalog.groups) do
            local entries={}
            for _,spec in ipairs(section[3]) do
                if state.allowed[spec.id] and not spec.consoleOnly and not spec.playerCommand and (spec.title.." "..spec.id.." "..section[1]):lower():find(term,1,true) then
                    entries[#entries+1]=spec
                end
            end
            if #entries>0 then
                local name=section[1]
                local folded=closed[name] and term==""
                u.line(list,30,function(_,cw)
                    u.text(name,6,15,u.muted,"Small")
                    u.text(folded and "+" or "−",cw-8,15,u.muted,"Body",TEXT_ALIGN_RIGHT)
                end,function() closed[name]=not closed[name] build() end,5)
                if not folded then
                    for _,spec in ipairs(entries) do
                        u.line(list,32,function(self,cw,ch)
                            local active=current==spec
                            if active or self:IsHovered() then u.fill(active and u.selected or u.tile,cw,ch) end
                            u.text(spec.title,13,16,active and u.accent or u.white)
                        end,function() choose(spec.id) end,5)
                    end
                end
            end
        end
        holdScroll(list,keep)
    end
    filter.OnChange=function() build(true) end
    search.OnChange=function() populate(true) end
    local first
    -- Start on the first command of the top category, in the same order as the list.
    for _,section in ipairs(catalog.groups) do
        for _,spec in ipairs(section[3]) do
            if not spec.consoleOnly and not spec.playerCommand and state.allowed[spec.id] then first=first or spec.id end
        end
    end
    -- Bring back what was on screen the last time the menu closed.
    filter:SetText(memory.filter or "")
    search:SetText(memory.search or "")
    for id,t in pairs(memory.selected) do
        if IsValid(t) and t:UserID()==id then selected[id]=t end
    end
    local resume=memory.command
    if resume and (not catalog.byID[resume] or catalog.byID[resume].consoleOnly or catalog.byID[resume].playerCommand or not state.allowed[resume]) then resume=nil end
    build()
    if resume or first then choose(resume or first) else u.heading(options,"No commands","No command grants for your group.") end
    -- Scroll positions from last time, so the lists open where you left them.
    holdScroll(list,memory.listScroll)
    holdScroll(players,memory.playerScroll)
    if resume then holdScroll(options,memory.optionsScroll) end
    -- Save on close. Panels get OnRemove when the menu frame is closed.
    root.OnRemove=function()
        memory.listScroll=list:GetVBar():GetScroll()
        memory.playerScroll=players:GetVBar():GetScroll()
        memory.optionsScroll=options:GetVBar():GetScroll()
        rememberFields()
        memory.command=current and current.id
        memory.selected=selected
        memory.filter=filter:GetValue()
        memory.search=search:GetValue()
    end
    return function(id,t,prefill)
        if id or t then
            search:SetText("")
            filter:SetText("")
            local key=id or (current and current.target~="none" and current.id or first)
            if key then choose(key,t,prefill) end
        else populate() end
    end
end
