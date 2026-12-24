-- Message of the day. Three modes, set in the menu (Settings, MOTD):
--   0 Off, 1 Built-in page made from a title, welcome text and rules (no website needed),
--   2 Web address. Shown on join (if turned on) and with !motd.
-- The built-in page text is saved in garrysmod/data/aster_admin/motd.json.
if SERVER then
    util.AddNetworkString("aster_motd")
    util.AddNetworkString("aster_motd_edit")
    local PATH="aster_admin/motd.json"
    local mode=CreateConVar("aster_motd_mode","1",FCVAR_ARCHIVE,"MOTD: 0 off, 1 built-in page, 2 web address",0,2)
    local url=CreateConVar("aster_motd","",FCVAR_ARCHIVE,"Web address for the MOTD (mode 2)")
    local join=CreateConVar("aster_motd_join","1",FCVAR_ARCHIVE,"Show the MOTD when players join (1 = yes)",0,1)
    local DEFAULT={
        title="",
        welcome="Welcome to {{SERVER_NAME}}! Have fun and follow the rules below.",
        rules="Be respectful to other players.\nNo cheating, exploits or scripts.\nDo not spam chat, voice or props.\nListen to staff. If you disagree, talk to them calmly.",
        staff=true,
        addons=false,
    }
    local function load()
        local saved=util.JSONToTable(file.Read(PATH,"DATA") or "") or {}
        local data={}
        for k,v in pairs(DEFAULT) do
            if saved[k]~=nil and type(saved[k])==type(v) then data[k]=saved[k] else data[k]=v end
        end
        return data
    end
    local function escape(text)
        return (tostring(text):gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;"):gsub('"',"&quot;"))
    end

    local M={}
    -- Set by install(); kept global so every copy of this file sees it.
    local function access() return AsterMotdAccess end
    -- The built-in page, in Aster's colours.
    function M.page()
        local d=load()
        local server=GetHostName()
        local function fill(text) return (text:gsub("{{SERVER_NAME}}",server)) end
        local parts={[[<!DOCTYPE html><html><head><meta charset="utf-8"><style>
body{margin:0;background:#11151e;color:#eff4fb;font-family:Segoe UI,Arial,sans-serif;font-size:16px}
.wrap{max-width:820px;margin:0 auto;padding:28px}
h1{margin:0 0 6px;font-size:30px;color:#6fdccf}
.sub{color:#a5b4c9;margin-bottom:22px}
.card{background:#1a202c;border-radius:9px;padding:18px 22px;margin-bottom:16px}
h2{margin:0 0 10px;font-size:18px;color:#6fdccf}
ol{margin:0;padding-left:22px}li{margin:6px 0}
.row{display:flex;justify-content:space-between;padding:5px 0;border-bottom:1px solid #2b3546}
.muted{color:#a5b4c9}p{margin:0;white-space:pre-wrap;line-height:1.5}
</style></head><body><div class="wrap">]]}
        local function add(text) parts[#parts+1]=text end
        add("<h1>"..escape(fill(d.title~="" and d.title or server)).."</h1>")
        add('<div class="sub">'..escape(game.GetMap()).."  ·  "..#player.GetAll().."/"..game.MaxPlayers().." players</div>")
        if string.Trim(d.welcome)~="" then add('<div class="card"><p>'..escape(fill(d.welcome)).."</p></div>") end
        local rules={}
        for line in (d.rules.."\n"):gmatch("([^\n]*)\n") do
            line=string.Trim(line)
            if line~="" then rules[#rules+1]="<li>"..escape(line).."</li>" end
        end
        if #rules>0 then add('<div class="card"><h2>Rules</h2><ol>'..table.concat(rules).."</ol></div>") end
        if d.staff and access() then
            local rows={}
            for _,p in ipairs(player.GetAll()) do
                if access().allowed(p,"menu") then
                    rows[#rows+1]='<div class="row"><span>'..escape(p:Nick())..'</span><span class="muted">'..
                        escape(access().role(p)).."</span></div>"
                end
            end
            add('<div class="card"><h2>Staff online</h2>'..(#rows>0 and table.concat(rows) or
                '<span class="muted">No staff online right now.</span>').."</div>")
        end
        if d.addons then
            local rows={}
            for _,a in ipairs(engine.GetAddons()) do
                if a.mounted and #rows<150 then rows[#rows+1]="<li>"..escape(a.title).."</li>" end
            end
            if #rows>0 then add('<div class="card"><h2>Addons on this server</h2><ol>'..table.concat(rows).."</ol></div>") end
        end
        add("</div></body></html>")
        return table.concat(parts)
    end
    -- Show the MOTD to one player. Returns false when it is off or has no address.
    function M.show(p)
        local m=mode:GetInt()
        local isPage,content=m==1,nil
        if m==1 then content=M.page()
        elseif m==2 then
            content=string.Trim(url:GetString())
            if not content:match("^https?://") then return false end
        else return false end
        local data=util.Compress(content)
        net.Start("aster_motd")
        net.WriteBool(isPage)
        net.WriteUInt(#data,16)
        net.WriteData(data,#data)
        net.Send(p)
        return true
    end
    hook.Add("PlayerInitialSpawn","AsterAdmin.Motd",function(p)
        if join:GetBool() then timer.Simple(4,function() if IsValid(p) then M.show(p) end end) end
    end)

    -- Settings, MOTD tab. Needs the "serversettings" permission.
    function M.install(access,audit,identity)
        AsterMotdAccess=access
        local last=setmetatable({},{__mode="k"})
        local function reply(p)
            local d=load()
            net.Start("aster_motd_edit")
            net.WriteTable({mode=mode:GetInt(),join=join:GetBool(),url=url:GetString(),
                title=d.title,welcome=d.welcome,rules=d.rules,staff=d.staff,addons=d.addons})
            net.Send(p)
        end
        net.Receive("aster_motd_edit",function(_,p)
            if not IsValid(p) or not access.allowed(p,"serversettings") then return end
            if (last[p] or 0)>CurTime() then return end
            last[p]=CurTime()+0.2
            local key,value=net.ReadString(),net.ReadString()
            local changed=true
            if key=="mode" and (value=="0" or value=="1" or value=="2") then mode:SetString(value)
            elseif key=="join" then join:SetString((value=="1" or value=="true") and "1" or "0")
            elseif key=="url" then url:SetString((value:sub(1,300):gsub("[%c\"]","")))
            elseif key=="title" or key=="welcome" or key=="rules" then
                local d=load()
                d[key]=value:sub(1,key=="title" and 80 or 4000)
                file.Write(PATH,util.TableToJSON(d,true))
            elseif key=="staff" or key=="addons" then
                local d=load()
                d[key]=value=="1" or value=="true"
                file.Write(PATH,util.TableToJSON(d,true))
            else changed=false end
            if changed then
                audit({time=os.time(),actor=identity(p),action="settings",target={},reason="MOTD: changed "..key})
            end
            reply(p)
        end)
    end
    AsterMotd=M
    return M
end

---------------------------------------------------------------- client
net.Receive("aster_motd",function()
    local isPage=net.ReadBool()
    local content=util.Decompress(net.ReadData(net.ReadUInt(16))) or ""
    local w,h=math.min(1000,ScrW()-40),math.min(700,ScrH()-40)
    local frame=vgui.Create("DFrame")
    frame:SetSize(w,h)
    frame:Center()
    frame:SetTitle("Message of the day")
    frame:MakePopup()
    local page=vgui.Create("DHTML",frame)
    page:Dock(FILL)
    if isPage then page:SetHTML(content) else page:OpenURL(content) end
end)

local receive
net.Receive("aster_motd_edit",function()
    local data=net.ReadTable()
    if receive then receive(data) end
end)

-- Settings, MOTD tab. Returns a function that reloads the values.
return function(view,u)
    local function send(key,value)
        net.Start("aster_motd_edit")
        net.WriteString(key)
        net.WriteString(tostring(value))
        net.SendToServer()
    end
    local load={}
    u.heading(view,"Message of the day","What players see when they join or type !motd. Saved on the server.")
    local function row(title,height)
        return u.line(view,height or 54,function(_,cw,ch)
            u.fill(u.ink,cw,ch)
            u.text(title,14,27,u.white)
        end)
    end
    local function choice(title,key,options)
        local r=row(title)
        local box=u.widget("DComboBox",r,0,10,200,34)
        box:SetSortItems(false)
        for _,o in ipairs(options) do box:AddChoice(o[1],o[2]) end
        box.OnSelect=function(_,_,_,data) send(key,data) end
        r.PerformLayout=function(_,cw) box:SetPos(cw-212,10) end
        load[key]=function(v)
            for _,o in ipairs(options) do if o[2]==tostring(v) then box:SetValue(o[1]) end end
        end
    end
    local function input(title,key,hint)
        local r=row(title)
        local box=u.input(r,0,10,340,hint)
        box.OnEnter=function(self) send(key,string.Trim(self:GetValue())) end
        box.OnLoseFocus=function(self) if self.loaded~=self:GetValue() then send(key,string.Trim(self:GetValue())) end end
        r.PerformLayout=function(_,cw) box:SetPos(cw-352,10) end
        load[key]=function(v) if not box:HasFocus() then box:SetText(v) box.loaded=v end end
    end
    local function textarea(title,key,hint)
        u.line(view,24,function() u.text(title.."   -   "..hint,8,12,u.muted,"Small") end)
        local r=u.line(view,190,function() end)
        local box=u.widget("DTextEntry",r,4,4,200,140)
        box:SetMultiline(true)
        box:SetFont("KA_Body")
        u.button(r,4,150,120,34,"Save",u.accent,function() send(key,box:GetValue()) end)
        r.PerformLayout=function(_,cw) box:SetSize(cw-8,140) end
        load[key]=function(v) if not box:HasFocus() then box:SetText(v) end end
    end
    choice("Show","mode",{{"Off","0"},{"Built-in page","1"},{"Web address","2"}})
    choice("Show when players join","join",{{"On","true"},{"Off","false"}})
    input("Web address (for Web address)","url","https://example.com/motd")
    u.line(view,30,function() u.text("Built-in page",8,15,u.muted,"Small") end)
    input("Title (empty = server name)","title","My Server")
    textarea("Welcome text","welcome","{{SERVER_NAME}} becomes your server's name")
    textarea("Rules","rules","one rule per line, they get numbered")
    choice("Show staff online","staff",{{"On","true"},{"Off","false"}})
    choice("Show installed addons","addons",{{"On","true"},{"Off","false"}})
    local preview=u.line(view,50,function() end)
    u.button(preview,4,8,180,34,"Preview the MOTD",u.white,function() RunConsoleCommand("ast","motd") end)
    receive=function(data)
        if not IsValid(view) then return end
        for key,fn in pairs(load) do if data[key]~=nil then fn(data[key]) end end
    end
    return function() send("get","") end
end
