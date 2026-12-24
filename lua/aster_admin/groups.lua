local receive
net.Receive("aster_groups",function()
    if receive then receive(net.ReadTable()) end
end)

-- The picked group and tab are kept for the whole game session.
local memory={active="user",tab="Members"}
local u=include("aster_admin/ui.lua")
return function(root,w,h,registry,privileged,widget,button,label,line,colors,selectPlayer,staffManager)
    local ink,panel,tile,mint,white,muted,red=unpack(colors)
    -- Permission colours: clear green for allowed, clear red for denied, grey for "follow the rank below".
    local GREEN,RED,GREY=Color(76,200,110),Color(232,82,82),Color(150,160,175)
    local side=math.min(222,math.floor(w*0.28))
    local rail=widget("DScrollPanel",root,4,50,side-8,h-104)
    local body=widget("DScrollPanel",root,side+8,92,w-side-16,h-100)
    local active,tab,data=memory.active,memory.tab
    -- Garry's Mod's own groups cannot be deleted (other addons rely on them).
    local builtin={user=true,admin=true,superadmin=true}
    -- Every rank has a label (what players see), separate from its ID.
    local function display(name)
        local r=data and data.groups[name]
        return r and r.label or name
    end
    -- Is my rank above this group? (Protected groups can only be changed by higher ranks.)
    local function outranks(group)
        local me=LocalPlayer()
        if game.SinglePlayer() or me:IsListenServerHost() then return true end
        local mine,other=data and data.groups[me:GetUserGroup()],data and data.groups[group]
        if not mine or not other then return false end
        return mine.targets=="any" or mine.priority>other.priority
    end
    local function send(op,name,key,value)
        -- Staff managers may only send member changes; the server checks the rest.
        if not (privileged or staffManager and op=="member") or not IsValid(root) then return end
        net.Start("aster_group_edit")
        net.WriteString(op)
        net.WriteString(name)
        net.WriteString(key or "")
        net.WriteString(value or "")
        net.SendToServer()
    end
    local function refresh()
        net.Start("aster_groups")
        net.SendToServer()
    end
    -- Flat list, sorted by who can target whom: highest priority first (owner at the top).
    local function names()
        local result={}
        for name in pairs(data.groups) do result[#result+1]=name end
        table.sort(result,function(a,b)
            local pa,pb=data.groups[a].priority,data.groups[b].priority
            if pa~=pb then return pa>pb end
            return a:lower()<b:lower()
        end)
        return result
    end
    local lock=Material("icon16/lock.png")
    root.Paint=function(_,cw,ch)
        draw.RoundedBox(9,0,0,cw,ch,panel)
        draw.RoundedBox(9,0,0,side,ch,ink)
        label("GROUPS",16,25,muted,"Small")
        label("Priority",side-14,25,muted,"Small",TEXT_ALIGN_RIGHT)
        if not data then label("Loading groups…",side+22,26,muted) return end
        local r=data.groups[active]
        label(display(active),side+20,26,white,"Title")
        label("Priority "..r.priority,cw-22,26,mint,"Body",TEXT_ALIGN_RIGHT)
    end
    local function describe(text)
        line(body,32,function() label(text,6,16,muted,"Small") end)
    end
    local function option(key,value,click,tint)
        return line(body,42,function(self,cw,ch)
            draw.RoundedBox(6,0,0,cw,ch,click and self:IsHovered() and tile or ink)
            label(key,12,21,white)
            label(value,cw-12,21,tint or mint,"Small",TEXT_ALIGN_RIGHT)
        end,click)
    end
    local function assign(id,group)
        send("member",group,id)
    end
    local render
    local function members(name,r)
        -- Everyone without another rank is a user, so the User group has no member list.
        if name=="user" then
            describe("Everyone without another rank is in User. Nobody needs to be added here.")
            describe("To take someone's rank away, open their group and use Remove from group.")
            return
        end
        -- Protected groups: only higher ranks can change their members.
        local editable=(privileged or staffManager) and (not r.protected or outranks(name))
        if r.protected and not editable then
            describe("Protected group. Only ranks above "..display(name).." can change its members.")
        end
        -- Click a member to select them; the toolbar then works on that member.
        local selected=memory.member
        -- Forget a selection from another group.
        local inGroup=selected and data.members[selected]==name
        for _,p in ipairs(player.GetAll()) do
            if p:SteamID64()==selected and data.online[tostring(p:UserID())]==name then inGroup=true end
        end
        if not inGroup then selected=nil memory.member=nil end
        local function nameOf(id)
            for _,p in ipairs(player.GetAll()) do if p:SteamID64()==id then return p:Nick() end end
            return id
        end
        -- Remove: back to the group they had before Aster (or User).
        local function removeMember(id)
            if data.members[id] then send("member",name,id,"native") else assign(id,"user") end
            memory.member=nil
        end
        local function rankMenu(menu,id)
            local sub=menu:AddSubMenu("Change rank")
            for _,other in ipairs(names()) do
                if other~=name then sub:AddOption(display(other),function() assign(id,other) memory.member=nil end) end
            end
        end
        if editable then
            local bar=line(body,46,function(_,cw,ch)
                draw.RoundedBox(6,0,0,cw,ch,ink)
                label(selected and nameOf(selected) or "Click a member to change or remove them",290,ch/2,
                    selected and white or muted,"Small")
            end)
            button(bar,6,6,130,34,"+ Add member",mint,function()
                local menu=DermaMenu()
                for _,p in ipairs(player.GetAll()) do
                    local id=p:SteamID64()
                    if not p:IsBot() and data.online[tostring(p:UserID())]~=name then
                        menu:AddOption(p:Nick(),function() assign(id,name) end)
                    end
                end
                menu:AddOption("Enter SteamID64…",function()
                    u.prompt(root,"Add to "..display(name),"Type the player's SteamID64.","",function(id) assign(id,name) end,"7656119...")
                end)
                menu:Open()
            end)
            local change=button(bar,142,6,140,34,"Change rank ▾",white,function()
                if not selected then return end
                local menu=DermaMenu()
                for _,other in ipairs(names()) do
                    if other~=name then menu:AddOption(display(other),function() assign(selected,other) memory.member=nil end) end
                end
                menu:Open()
            end)
            local remove=button(bar,0,6,170,34,"Remove from group",red,function()
                if selected then removeMember(selected) end
            end)
            change:SetEnabled(selected~=nil)
            remove:SetEnabled(selected~=nil)
            bar.PerformLayout=function(_,cw) remove:SetPos(cw-176,6) end
        end
        local seen,count={},0
        local function member(id,p)
            local row=line(body,48,function(self,cw,ch)
                local on=selected==id
                draw.RoundedBox(6,0,0,cw,ch,on and tile or self:IsHovered() and panel or ink)
                if on then draw.RoundedBox(1,0,6,3,ch-12,mint) end
                label(IsValid(p) and p:Nick() or nameOf(id),12,15,on and mint or white)
                label(IsValid(p) and id or id.."   /   Offline",12,34,muted,"Small")
            end,function()
                selected=selected~=id and id or nil
                memory.member=selected
                render()
            end)
            row.DoRightClick=function()
                local menu=DermaMenu()
                if editable then
                    rankMenu(menu,id)
                    menu:AddOption("Remove from group",function() removeMember(id) end):SetIcon("icon16/delete.png")
                    menu:AddSpacer()
                end
                if IsValid(p) then menu:AddOption("Open in Commands",function() selectPlayer(p) end):SetIcon("icon16/application_go.png") end
                menu:AddOption("Copy SteamID64",function() SetClipboardText(id) end):SetIcon("icon16/page_copy.png")
                menu:Open()
            end
        end
        describe("Online members")
        for _,p in ipairs(player.GetAll()) do
            local id=p:SteamID64() or ""
            seen[id]=true
            if data.online[tostring(p:UserID())]==name then member(id,p) count=count+1 end
        end
        if count==0 then describe("No members online.") end
        local offline=false
        for id,group in pairs(data.members) do
            if not seen[id] and group==name then
                if not offline then describe("Offline members") offline=true end
                member(id)
            end
        end
    end
    local function origin(name,id)
        local cursor=name
        while cursor do
            local r=data.groups[cursor]
            if r.rules[id] then return cursor end
            cursor=r.parent
        end
    end
    local function permissions(name,r)
        if not r.effective.menu then describe("Menu access is off. Physgun and alert permissions work independently.") end
        local search=line(body,38,function() end)
        local input=widget("DTextEntry",search,0,1,220,32)
        input:SetPlaceholderText("Search permissions")
        input:SetFont("KA_Body")
        search.PerformLayout=function(_,cw) input:SetWide(cw) end
        local indexed={}
        input.OnChange=function()
            local term=string.Trim(input:GetValue()):lower()
            for _,item in ipairs(indexed) do item.row:SetVisible(item.key:find(term,1,true)~=nil) end
            body:GetCanvas():InvalidateLayout(true)
        end
        local function category(section)
            local heading=line(body,28,function() label(section[1],6,14,muted,"Small") end)
            local headingIndex={row=heading,key=section[1]:lower()}
            indexed[#indexed+1]=headingIndex
            for _,cmd in ipairs(section[3]) do
                -- Three buttons: ✓ allow, ✗ deny, = follow the rank below (the group it inherits from).
                local enabled=r.effective[cmd.id]
                local own=r.rules[cmd.id]
                local source=origin(name,cmd.id)
                -- No text: the buttons show it. Own rule: that button is filled. Following the rank
                -- below: = is filled and the result (✓ or ✗) gets a coloured outline. Not set anywhere: ✗ is filled.
                local shown=own or (source and "inherit") or "deny"
                local result=enabled and "allow" or "deny"
                local row=line(body,46,function(_,cw,ch)
                    draw.RoundedBox(6,0,0,cw,ch,ink)
                    label(cmd.title,12,23,enabled and white or muted)
                end)
                local choices={{"allow","✓",GREEN,"Allow"},{"deny","✗",RED,"Deny"}}
                if r.parent then choices[3]={"inherit","=",GREY,"Follow "..display(r.parent)} end
                local boxes={}
                for i,choice in ipairs(choices) do
                    local key,mark,tint,hint=choice[1],choice[2],choice[3],choice[4]
                    local on=shown==key
                    local outline=shown=="inherit" and key==result
                    local b=button(row,0,8,34,30,"",tint,privileged and function()
                        if not on then send("rule",name,cmd.id,key) end
                    end or nil)
                    b.Paint=function(self,cw,ch)
                        -- The chosen one is filled with its colour; the others stay dark with a coloured mark.
                        draw.RoundedBox(6,0,0,cw,ch,on and tint or self:IsHovered() and privileged and panel or ink)
                        if outline then surface.SetDrawColor(tint) surface.DrawOutlinedRect(0,0,cw,ch,2) end
                        label(mark,cw/2,ch/2,on and ink or tint,"Body",TEXT_ALIGN_CENTER)
                    end
                    b:SetTooltip(key=="inherit" and source and hint..": "..(enabled and "allowed" or "denied") or hint)
                    if not privileged then b:SetCursor("arrow") end
                    boxes[i]=b
                end
                row.PerformLayout=function(_,cw)
                    for i,b in ipairs(boxes) do b:SetPos(cw-8-(#boxes-i+1)*38,8) end
                end
                row:SetTooltip(cmd.description)
                local key=(section[1].." "..cmd.id.." "..cmd.title):lower()
                indexed[#indexed+1]={key=key,row=row}
                headingIndex.key=headingIndex.key.." "..key
            end
        end
        category(registry.controls)
        for _,section in ipairs(registry.groups) do category(section) end
    end
    local function settings(name,r)

        local function picker(op,values)
            if not privileged then return end
            return function()
                local menu=DermaMenu()
                for _,v in ipairs(values) do
                    menu:AddOption(display(v),function()
                        send(op,name,v)
                    end)
                end
                menu:Open()
            end
        end
        local parents={}
        for _,other in ipairs(names()) do
            local cursor=other
            while cursor and cursor~=name do cursor=data.groups[cursor].parent end
            if not cursor then parents[#parents+1]=other end
        end
        option("Label",display(name)..(privileged and "   (click to change)" or ""),privileged and (not r.protected or outranks(name)) and function()
            u.prompt(root,"Label","What players see for this rank. The ID stays "..name..".",display(name),function(v) send("label",name,v) end)
        end or nil)
        option("ID",name,nil,muted)
        -- Chat tag: text (empty = no tag) and style: solid, gradient, rainbow or per letter.
        -- The preview shows how it looks in chat.
        local canTag=privileged and (not r.protected or outranks(name))
        local style=Aster.ParseTagStyle(r.tagColor) or {kind="solid",colors={"ffffff"}}
        -- Keeps the animation unless the new style sets one ("none" removes it).
        local function save(newStyle)
            if newStyle.anim==nil then newStyle.anim=style.anim end
            if newStyle.anim=="none" then newStyle.anim=nil end
            send("tag",name,r.tag,Aster.TagStyleText(newStyle))
        end
        line(body,42,function(_,cw,ch)
            draw.RoundedBox(6,0,0,cw,ch,ink)
            label("Chat tag",12,21,white)
            if r.tag=="" then
                label("No tag"..(canTag and "   (click to set)" or ""),cw-12,21,muted,"Small",TEXT_ALIGN_RIGHT)
                return
            end
            -- Draw the tag part by part, right-aligned, then the sample message.
            surface.SetFont("KA_Body")
            local parts=Aster.TagParts(r.tag,r.tagColor)
            local sample=LocalPlayer():Nick()..": hi"
            local width=surface.GetTextSize(sample)
            for i=2,#parts,2 do width=width+surface.GetTextSize(parts[i]) end
            local x=cw-12-width
            for i=1,#parts,2 do
                label(parts[i+1],x,21,parts[i])
                x=x+surface.GetTextSize(parts[i+1])
            end
            label(sample,x,21,white)
        end,canTag and function()
            u.prompt(root,"Chat tag","Shown before the name in chat, like [Owner]. Leave empty for no tag.",r.tag,function(v)
                send("tag",name,v,r.tagColor~="" and r.tagColor or "ffffff")
            end)
        end or nil)
        if canTag and r.tag~="" then
            -- Style buttons.
            local kinds={{"solid","Solid"},{"gradient","Gradient"},{"rainbow","Rainbow"},{"letters","Per letter"}}
            local styleRow=line(body,42,function(_,cw,ch)
                draw.RoundedBox(6,0,0,cw,ch,ink)
                label("Tag style",12,21,white)
            end)
            local styleButtons={}
            for i,k in ipairs(kinds) do
                local b=button(styleRow,0,7,92,28,"",white,function()
                    if style.kind==k[1] then return end
                    local first=style.colors[1] or "e74c3c"
                    if k[1]=="solid" then save({kind="solid",colors={first}})
                    elseif k[1]=="gradient" then save({kind="gradient",colors={first,"ffffff"}})
                    elseif k[1]=="rainbow" then save({kind="rainbow",colors={}})
                    else
                        local list={}
                        for _ in utf8.codes(r.tag) do list[#list+1]=first end
                        save({kind="letters",colors=list})
                    end
                end)
                b.Paint=function(self,cw,ch)
                    local on=style.kind==k[1]
                    draw.RoundedBox(6,0,0,cw,ch,on and tile or self:IsHovered() and panel or ink)
                    if on then draw.RoundedBox(1,6,ch-3,cw-12,3,mint) end
                    label(k[2],cw/2,ch/2,on and mint or white,"Small",TEXT_ALIGN_CENTER)
                end
                styleButtons[i]=b
            end
            styleRow.PerformLayout=function(_,cw)
                for i,b in ipairs(styleButtons) do b:SetPos(cw-12-(#styleButtons-i+1)*96,7) end
            end
            -- Animation: shown by AstChat (normal chat cannot animate), so only offered when it is installed.
            if AstChat then
                local animRow=line(body,42,function(_,cw,ch)
                    draw.RoundedBox(6,0,0,cw,ch,ink)
                    label("Animation (Aster Chat)",12,21,white)
                end)
                local animButtons={}
                for i,a in ipairs({{"none","None"},{"pulse","Pulse"},{"wave","Wave"},{"shimmer","Shimmer"},{"bounce","Bounce"}}) do
                    local b=button(animRow,0,7,80,28,"",white,function()
                        local copy=table.Copy(style)
                        copy.anim=a[1]
                        save(copy)
                    end)
                    b.Paint=function(self,cw,ch)
                        local on=(style.anim or "none")==a[1]
                        draw.RoundedBox(6,0,0,cw,ch,on and tile or self:IsHovered() and panel or ink)
                        if on then draw.RoundedBox(1,6,ch-3,cw-12,3,mint) end
                        label(a[2],cw/2,ch/2,on and mint or white,"Small",TEXT_ALIGN_CENTER)
                    end
                    animButtons[i]=b
                end
                animRow.PerformLayout=function(_,cw)
                    for i,b in ipairs(animButtons) do b:SetPos(cw-12-(#animButtons-i+1)*84,7) end
                end
            end
            -- A row of colour swatches plus Hex…; pick(value) gets the chosen colour.
            local swatches={"7a0000","e74c3c","e67e22","f1c40f","2ecc71","1abc9c","3498db","5dade2","9b59b6","ec407a","95a5a6","ffffff"}
            local function colourRow(title,current,pick)
                local row=line(body,42,function(_,cw,ch)
                    draw.RoundedBox(6,0,0,cw,ch,ink)
                    label(title,12,21,white)
                end)
                local boxes={}
                for i,value in ipairs(swatches) do
                    local color=Aster.TagColor(value)
                    local b=button(row,0,7,28,28,"",white,function() pick(value) end)
                    b.Paint=function(self,cw,ch)
                        draw.RoundedBox(6,0,0,cw,ch,color)
                        if current()==value or self:IsHovered() then
                            surface.SetDrawColor(255,255,255)
                            surface.DrawOutlinedRect(0,0,cw,ch,2)
                        end
                    end
                    b:SetTooltip("#"..value)
                    boxes[i]=b
                end
                local custom=button(row,0,7,70,28,"Hex…",white,function()
                    u.prompt(root,title,"A colour as 6 hex digits, for example e74c3c.",current() or "",function(v)
                        v=v:gsub("#",""):lower()
                        if v:match("^%x%x%x%x%x%x$") then pick(v) end
                    end)
                end)
                row.PerformLayout=function(_,cw)
                    custom:SetPos(cw-82,7)
                    for i,b in ipairs(boxes) do b:SetPos(cw-82-(#boxes-i+1)*32,7) end
                end
            end
            if style.kind=="solid" then
                colourRow("Colour",function() return style.colors[1] end,function(v) save({kind="solid",colors={v}}) end)
            elseif style.kind=="gradient" then
                colourRow("From",function() return style.colors[1] end,function(v) save({kind="gradient",colors={v,style.colors[2]}}) end)
                colourRow("To",function() return style.colors[2] end,function(v) save({kind="gradient",colors={style.colors[1],v}}) end)
            elseif style.kind=="letters" then
                -- Click a letter, then a colour. The chosen letter stays picked while you work.
                local letters={}
                for _,code in utf8.codes(r.tag) do letters[#letters+1]=utf8.char(code) end
                memory.letter=math.Clamp(memory.letter or 1,1,math.max(#letters,1))
                local letterRow=line(body,42,function(_,cw,ch)
                    draw.RoundedBox(6,0,0,cw,ch,ink)
                    label("Letter",12,21,white)
                end)
                local letterButtons={}
                for i,letter in ipairs(letters) do
                    local b=button(letterRow,0,7,26,28,"",white,function() memory.letter=i render() end)
                    b.Paint=function(self,cw,ch)
                        local on=memory.letter==i
                        draw.RoundedBox(6,0,0,cw,ch,on and tile or self:IsHovered() and panel or ink)
                        if on then draw.RoundedBox(1,4,ch-3,cw-8,3,mint) end
                        label(letter,cw/2,ch/2,Aster.TagColor(style.colors[math.min(i,#style.colors)]),"Body",TEXT_ALIGN_CENTER)
                    end
                    letterButtons[i]=b
                end
                letterRow.PerformLayout=function(_,cw)
                    for i,b in ipairs(letterButtons) do b:SetPos(cw-12-(#letterButtons-i+1)*29,7) end
                end
                colourRow("Colour for letter "..memory.letter,function() return style.colors[math.min(memory.letter,#style.colors)] end,
                    function(v)
                        local list=table.Copy(style.colors)
                        for i=#list+1,#letters do list[i]=list[#list] or "ffffff" end
                        list[memory.letter]=v
                        save({kind="letters",colors=list})
                    end)
            end
        end
        if r.parent then option("Inherits permissions from",display(r.parent),picker("parent",parents)) end
        option("Targeting",r.targets,picker("targets",{"self","users","lower","any"}))
        option("Priority",tostring(r.priority),privileged and function()
            u.prompt(root,"Priority","0 to 9999. Higher numbers have higher priority.",tostring(r.priority),function(n) send("priority",name,n) end)
        end or nil)
        describe("Target self, lower non-menu users, lower priorities, or anyone.")
        describe("Only permissions grant access. Priority controls targeting.")
        if privileged and not builtin[name] then
            option("Delete group","Empty groups only",function()
                send("delete",name)
            end,red)
        end
    end
    -- Protected tab: is this group locked, and how to change it from the server console.
    local function protection(name,r)
        -- Ranks above this group can switch protection on or off here.
        local canSwitch=privileged and outranks(name)
        option("Protected",(r.protected and "Yes" or "No")..(canSwitch and "   (click to change)" or ""),canSwitch and function()
            send("protect",name,"",r.protected and "off" or "on")
        end or nil,r.protected and mint or nil)
        if r.protected then
            describe("Only ranks above this one can add or remove its members, or rename or delete it.")
            describe("Lower ranks cannot touch it, even with the Groups permission.")
        else
            describe("Anyone with the right permissions can change this group's members in game.")
        end
        describe("Only ranks above this group can turn protection on or off. Commands:")
        describe((r.protected and "ast unprotectgroup " or "ast protectgroup ")..name)
        describe("ast adduser <player or SteamID> "..name)
        describe("ast removeuser <player or SteamID>")
    end
    local pending
    render=function(reset)
        if not data then return end
        -- Every list keeps its place: the group list, and each group's tab on its own.
        memory.active,memory.tab=active,tab
        u.saveScroll(rail)
        u.saveScroll(body)
        rail:Clear()
        body:Clear()
        for _,name in ipairs(names()) do
            local r=data.groups[name]
            local row=line(rail,34,function(self,cw,ch)
                if active==name or self:IsHovered() then draw.RoundedBox(6,0,0,cw,ch,tile) end
                label(display(name),10,ch/2,active==name and mint or white)
                label(r.priority,cw-10,ch/2,r.protected and mint or muted,"Small",TEXT_ALIGN_RIGHT)
                if r.protected then
                    surface.SetDrawColor(255,255,255)
                    surface.SetMaterial(lock)
                    surface.DrawTexturedRect(cw-56,ch/2-8,16,16)
                end
            end,function() active=name render(true) end)
            if r.protected then row:SetTooltip("Protected: only higher ranks can change it") end
            -- Right click: group actions. The server still checks every one of them.
            if privileged then
                row.DoRightClick=function()
                    local menu=DermaMenu()
                    menu:AddOption("Clone group",function()
                        u.prompt(root,"Clone "..display(name),"Name for the copy. It gets the same parent, priority, "..
                            "targeting and permissions. Members are not copied.",name.."_copy",function(value)
                            pending=value
                            send("clone",value,name)
                        end)
                    end):SetIcon("icon16/page_copy.png")
                    menu:AddOption("Add group",function()
                        u.prompt(root,"New group","Name for the new group. It inherits from "..display(name)..".","",function(value)
                            pending=value
                            send("create",value,name)
                        end)
                    end):SetIcon("icon16/add.png")
                    if not builtin[name] and (not r.protected or outranks(name)) then
                        menu:AddOption("Change ID",function()
                            u.prompt(root,"Change ID","New ID for "..display(name).." (letters, digits, - or _). The label stays.",name,function(value)
                                pending=value
                                send("rename",name,value)
                            end)
                        end):SetIcon("icon16/textfield_rename.png")
                    end
                    if not r.protected or outranks(name) then
                        menu:AddOption("Change label",function()
                            u.prompt(root,"Label","What players see for this rank. The ID stays "..name..".",display(name),
                                function(v) send("label",name,v) end)
                        end):SetIcon("icon16/tag_blue_edit.png")
                    end
                    menu:AddOption("Change priority",function()
                        u.prompt(root,"Priority","0 to 9999. Higher numbers have higher priority.",tostring(r.priority),
                            function(n) send("priority",name,n) end)
                    end):SetIcon("icon16/arrow_up.png")
                    if not builtin[name] and (not r.protected or outranks(name)) then
                        menu:AddSpacer()
                        menu:AddOption("Delete group (empty groups only)",function() send("delete",name) end):SetIcon("icon16/delete.png")
                    end
                    menu:Open()
                end
            end
        end
        local r=data.groups[active]
        if tab=="Members" then members(active,r)
        elseif tab=="Permissions" then permissions(active,r)
        elseif tab=="Protected" then protection(active,r)
        else settings(active,r) end
        u.restoreScroll(rail,"groups:list")
        u.restoreScroll(body,"groups:"..active..":"..tab)
    end
    for i,name in ipairs({"Members","Permissions","Hierarchy","Protected"}) do
        local step=math.min(140,math.floor((w-side-36)/4))
        local b=button(root,side+16+(i-1)*step,49,step-4,35,name,white,function() tab=name render(true) end)
        b.Paint=function(self,cw,ch)
            if tab==name or self:IsHovered() then draw.RoundedBox(6,0,0,cw,ch,tile) end
            label(name,cw/2,17,tab==name and mint or white,"Body",TEXT_ALIGN_CENTER)
        end
    end
    if privileged then
        button(root,12,h-46,side-24,34,"+ Add group",mint,function()
            local parent=active
            u.prompt(root,"New group","Name for the new group. It inherits from "..display(parent)..".","",function(value)
                pending=value
                send("create",pending,parent)
            end)
        end)
    end
    receive=function(snapshot)
        if not IsValid(root) then return end
        data=snapshot
        if pending and data.groups[pending] then active=pending tab="Hierarchy" end
        pending=nil
        if not data.groups[active] then active="user" end
        render(false)
    end
    return refresh
end
