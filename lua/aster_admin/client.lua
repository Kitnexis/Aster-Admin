local function module(name) return include("aster_admin/"..name..".lua") end
local u=module("ui")
local console,groups,directory,logs,bans=module("console"),module("groups"),module("directory"),module("logs"),module("bans")
module("hud")
local maps=module("maps")
local whitelist=module("whitelist")
local serverSettings=module("settings")
local motdSettings=module("motd")
local reasonsSettings=module("reasons")
local frame,state,refresh
-- The last open tab, kept while the game runs so reopening the menu returns to it.
local lastTab,lastSettingsTab
-- ESC closes the menu instead of opening the game's pause menu.
hook.Add("OnPauseMenuShow","AsterAdmin.CloseMenu",function()
    if IsValid(frame) then
        frame:Close()
        return false
    end
end)
-- The key the menu is bound to closes it again at once (bind m "ast"), without asking the server.
hook.Add("PlayerBindPress","AsterAdmin.CloseMenu",function(_,bind,pressed)
    if not pressed or not IsValid(frame) then return end
    local command=string.Trim(bind:lower())
    if command=="ast" or command=="ast menu" or command=="aster" or command=="say !menu" then
        frame:Close()
        return true
    end
end)
-- Only a text field inside the menu may take the keyboard, and only while it is being typed in.
hook.Add("OnTextEntryGetFocus","AsterAdmin.Keyboard",function(panel)
    if IsValid(frame) and IsValid(panel) and panel:HasParent(frame) then frame:SetKeyboardInputEnabled(true) end
end)
hook.Add("OnTextEntryLoseFocus","AsterAdmin.Keyboard",function(panel)
    if IsValid(frame) and IsValid(panel) and panel:HasParent(frame) then frame:SetKeyboardInputEnabled(false) end
end)
hook.Add("PhysgunPickup","AsterAdmin.Grip.Predict",function(p,t)
    if IsValid(t) and t:IsPlayer() and p:GetNWBool("Aster.Physgun",false) then return true end
end)
local function catalog(rows)
    local result={byID={},ordered=rows,groups={},controls={"Access",nil,{}}}
    local sections={}
    for _,spec in ipairs(rows) do
        result.byID[spec.id]=spec
        if spec.passive then
            table.insert(result.controls[3],spec)
        else
            local name=spec.category
            if not sections[name] then
                sections[name]={name,nil,{}}
                table.insert(result.groups,sections[name])
            end
            table.insert(sections[name][3],spec)
        end
    end
    -- Most used first: moderation tools on top, fun and server tools lower down.
    -- Categories not listed here (from future packs) go after these, in load order.
    local rank={}
    for i,name in ipairs({"Moderation","Teleportation","Player tools","Chat","Utility","Voting","Fun","Server","Ranks"}) do
        rank[name]=i
    end
    local loaded={}
    for i,section in ipairs(result.groups) do loaded[section[1]]=i end
    table.sort(result.groups,function(a,b)
        local ra,rb=rank[a[1]] or 100+loaded[a[1]],rank[b[1]] or 100+loaded[b[1]]
        return ra<rb
    end)
    return result
end
local function changed()
    local updated=net.ReadTable()
    if not IsValid(frame) then return end
    for key,v in pairs(state.allowed) do
        if updated.allowed[key]~=v then
            frame:Close()
            notification.AddLegacy("Aster access changed. Reopen !menu.",NOTIFY_HINT,5)
            return
        end
    end
    state.targets=updated.targets
    refresh()
end
net.Receive("aster_targets",changed)
net.Receive("aster_rules",changed)
net.Receive("aster_open",function()
    file.Write("aster_admin/menu_client.txt",os.date("%H:%M:%S").." received\n")
    if IsValid(frame) then frame:Close() return end
    local registry=catalog(net.ReadTable())
    state=net.ReadTable()
    local allow=state.allowed
    if not allow.menu then return end
    local fw,fh=math.min(1080,ScrW()-16),math.min(646,ScrH()-16)
    local w,h=fw-20,fh-94
    frame=vgui.Create("DFrame")
    local f=frame
    f:SetSize(fw,fh)
    f:SetTitle("")
    f:ShowCloseButton(false)
    f:Center()
    f:MakePopup()
    -- Mouse only: the keyboard stays with the game so the admin can keep moving.
    -- Typing in a text field takes the keyboard until that field loses focus.
    f:SetKeyboardInputEnabled(false)
    f.Paint=function()
        u.fill(u.ink,fw,fh)
        u.text("✳",25,28,u.accent,"Title",TEXT_ALIGN_CENTER)
        u.text("ASTER",46,28,u.white,"Title")
        u.text("ast help    /    ^ yourself    /    @ aim    /    # player ID",14,fh-16,u.muted,"Small")
        u.text(#player.GetAll().." ONLINE",fw-16,fh-16,u.accent,"Small",TEXT_ALIGN_RIGHT)
    end
    u.button(f,fw-46,11,34,32,"×",u.white,function() f:Close() end)
    local pages,names,onEnter={},{},{}
    local active
    local function page(name,scroll)
        local panel=u.widget(scroll and "DScrollPanel" or "DPanel",f,10,58,w,h)
        panel.Paint=function(_,cw,ch) u.fill(u.panel,cw,ch) end
        pages[name]=panel
        names[#names+1]=name
        return panel
    end
    local function switch(name)
        if not pages[name] then name="Commands" end
        active=name
        lastTab=name
        for key,panel in pairs(pages) do panel:SetVisible(key==name) end
        if onEnter[name] then onEnter[name]() end
    end
    local colors={u.ink,u.panel,u.tile,u.accent,u.white,u.muted,u.red}
    local commandPage=page("Commands")
    commandPage.Paint=function() end
    local selectCommand=console(commandPage,w,h,u,registry,state)
    local function go(id,t,steam)
        if id and not allow[id] then return u.message(f,"Aster","You do not have permission for this command.") end
        switch("Commands")
        selectCommand(id,t,steam)
    end
    if allow.viewgroups then
        onEnter.Groups=groups(page("Groups"),w,h,registry,allow.groups,u.widget,u.button,u.text,u.line,colors,
            function(p) go(nil,p) end,allow.managestaff)
    end
    if allow.unban then onEnter.Bans=bans(page("Bans",true),u,go) end
    if allow.map or allow.votemap2 then onEnter.Maps=maps(page("Maps"),w,h,u,allow) end
    if allow.players then
        onEnter.Players=directory(page("Players",true),u.line,u.heading,u.widget,u.button,u.text,
            {u.ink,u.tile,u.accent,u.white,u.muted,u.red},go,u)
    end
    if allow.logs then onEnter.Logs=logs(page("Logs"),w,h,u.widget,u.button,u.text,u.line,colors,u) end
    -- Settings has its own tabs: Your settings, Server, Ban screen, Jail whitelist.
    -- Server, Ban screen and Jail whitelist only show for players with those permissions.
    local settingsPage=page("Settings")
    settingsPage.Paint=function(_,cw,ch) u.fill(u.panel,cw,ch) end
    local subPages,subNames={},{}
    local subActive=lastSettingsTab
    local function subPage(name,scroll)
        local panel=u.widget(scroll and "DScrollPanel" or "DPanel",settingsPage,0,48,w,h-48)
        panel.Paint=function() end
        subPages[name]=panel
        subNames[#subNames+1]=name
        return panel
    end
    local function subSwitch(name)
        if not subPages[name] then name=subNames[1] end
        subActive=name
        lastSettingsTab=name
        for key,panel in pairs(subPages) do panel:SetVisible(key==name) end
    end
    local settings=subPage("Your settings",true)
    u.heading(settings,"Your settings","Saved on this computer only")
    local function preference(title,key,options,default)
        local row=u.line(settings,54,function(_,cw,ch)
            u.fill(u.ink,cw,ch)
            u.text(title,14,27,u.white)
        end)
        local box=u.widget("DComboBox",row,0,10,162,34)
        box:SetSortItems(false)
        box:SetValue(cookie.GetString(key,default))
        for _,value in ipairs(options) do box:AddChoice(value) end
        box.OnSelect=function(_,_,value) cookie.Set(key,value) end
        row.PerformLayout=function(_,cw) box:SetPos(cw-174,10) end
    end
    preference("Open on","aster_start",names,"Commands")
    preference("Activity alerts","aster_activity_notices",{"On","Off"},"On")
    -- Server-wide settings, like ULX's settings page. Each part needs its own permission.
    local reloads={}
    if allow.serversettings then
        reloads[#reloads+1]=serverSettings(subPage("Server",true),subPage("Ban screen",true),u)
        reloads[#reloads+1]=motdSettings(subPage("MOTD",true),u)
    end
    if allow.reasons then reloads[#reloads+1]=reasonsSettings(subPage("Reasons",true),u) end
    if allow.jailwhitelist then
        reloads[#reloads+1]=whitelist(subPage("Jail whitelist"),w,h-48,u)
    end
    -- Tabs from other addons (AstChat, AstWarn...), added with Aster.AddSettingsTab.
    for _,tab in ipairs(Aster.SettingsTabs or {}) do
        local can=false
        for _,permission in ipairs(tab.permissions) do if allow[permission] then can=true end end
        if can then
            local ok,reload=pcall(tab.build,subPage(tab.title,tab.scroll),u,w,h-48,allow)
            if ok and isfunction(reload) then reloads[#reloads+1]=reload
            elseif not ok then ErrorNoHalt("[Aster] Settings tab "..tab.title..": "..tostring(reload).."\n") end
        end
    end
    local subStep=math.min(150,math.floor((w-16)/#subNames))
    for i,name in ipairs(subNames) do
        local b=u.button(settingsPage,8+(i-1)*subStep,8,subStep-4,34,name,u.white,function() subSwitch(name) end)
        b.Paint=function(self,cw,ch)
            if subActive==name or self:IsHovered() then u.fill(u.tile,cw,ch) end
            if subActive==name then draw.RoundedBox(1,6,ch-3,cw-12,3,u.accent) end
            u.text(name,cw/2,17,subActive==name and u.accent or u.white,"Body",TEXT_ALIGN_CENTER)
        end
    end
    subSwitch(subActive)
    onEnter.Settings=function() for _,reload in ipairs(reloads) do reload() end end
    local step=math.min(120,math.floor((fw-194)/#names))
    for i,name in ipairs(names) do
        local tab=u.widget("DButton",f,135+(i-1)*step,5,step-2,46)
        tab:SetText("")
        tab.Paint=function(self,cw,ch)
            if active==name or self:IsHovered() then u.fill(u.tile,cw,ch) end
            if active==name then draw.RoundedBox(1,6,ch-3,cw-12,3,u.accent) end
            u.text(name,cw/2,23,active==name and u.accent or u.white,step<96 and "Small" or "Body",TEXT_ALIGN_CENTER)
        end
        tab.DoClick=function() switch(name) end
    end
    refresh=function()
        selectCommand()
        if active=="Groups" then onEnter.Groups() end
    end
    local signature,nextCheck=nil,0
    local think=f.Think
    f.Think=function(self)
        think(self)
        -- Backup for ESC in case the pause menu still opened.
        if gui.IsGameUIVisible() then
            gui.HideGameUI()
            self:Close()
            return
        end
        if RealTime()<nextCheck then return end
        nextCheck=RealTime()+1
        local keys={}
        for _,p in ipairs(player.GetAll()) do
            keys[#keys+1]=p:UserID()..p:GetNWString("Aster.Role","")..p:GetUserGroup()..tostring(p:Alive())
        end
        local nextKey=table.concat(keys,"|")
        if signature and signature~=nextKey then
            net.Start("aster_targets")
            net.SendToServer()
        end
        signature=nextKey
    end
    switch(lastTab or cookie.GetString("aster_start","Commands"))
    file.Append("aster_admin/menu_client.txt","window created\n")
end)
return true
