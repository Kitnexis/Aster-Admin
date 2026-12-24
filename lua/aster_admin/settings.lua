-- Server settings in the Settings tab, for players with the "serversettings" permission:
-- votes, staff alerts, the appeal page and the ban screen text. MOTD is in motd.lua, Jail whitelist in whitelist.lua.
local OPTIONS={
    {section="Bans"},
    {cvar="aster_appeal_url",title="Appeal page (shown on the ban screen)",kind="text",hint="example.com/appeal"},
    {section="Votes"},
    {cvar="aster_vote_ratio",title="Votekick / voteban: share of yes votes needed",kind="number",min=0,max=1},
    {cvar="aster_vote_minimum",title="Votekick / voteban / staff map vote: fewest votes",kind="number",min=1,max=64,whole=true},
    {cvar="aster_votemap_ratio",title="Player !votemap: share of players needed",kind="number",min=0,max=1},
    {cvar="aster_votemap_minimum",title="Player !votemap: fewest votes",kind="number",min=1,max=64,whole=true},
    {section="Chat"},
    {cvar="aster_chattags",title="Rank tags in chat, like [Owner] (1 = on, 0 = off)",kind="number",min=0,max=1,whole=true},
    {section="Staff alerts"},
    {cvar="aster_alert_spawns",title="Prop spawns in 5 seconds before alerting (0 = off)",kind="number",min=0,max=200,whole=true},
    {cvar="aster_alert_unfreezes",title="Props unfrozen in 3 seconds before alerting (0 = off)",kind="number",min=0,max=200,whole=true},
}
local BANFILE="aster_admin/banmessage.txt"

if SERVER then
    return function(access,audit,identity,defaultBan)
        util.AddNetworkString("aster_settings")
        local byName={}
        for _,o in ipairs(OPTIONS) do if o.cvar then byName[o.cvar]=o end end
        local last=setmetatable({},{__mode="k"})
        local function reply(p)
            net.Start("aster_settings")
            for _,o in ipairs(OPTIONS) do
                if o.cvar then
                    local cv=GetConVar(o.cvar)
                    net.WriteString(o.cvar)
                    net.WriteString(cv and cv:GetString() or "")
                end
            end
            net.WriteString("")
            -- Old ban files had ; note lines at the top. The menu shows the text without them,
            -- so the next save cleans the file.
            local lines={}
            for line in ((file.Read(BANFILE,"DATA") or "").."\n"):gmatch("([^\n]*)\n") do
                if line:sub(1,1)~=";" then lines[#lines+1]=line end
            end
            net.WriteString(string.Trim(table.concat(lines,"\n")))
            net.Send(p)
        end
        net.Receive("aster_settings",function(_,p)
            if not IsValid(p) or not access.allowed(p,"serversettings") then return end
            if (last[p] or 0)>CurTime() then return end
            last[p]=CurTime()+0.2
            local key=net.ReadString()
            local value=net.ReadString()
            if key=="banreset" and defaultBan then
                file.Write(BANFILE,defaultBan)
                audit({time=os.time(),actor=identity(p),action="settings",target={},reason="Reset the ban screen text"})
            elseif key=="banmessage" then
                if #value<=4000 then
                    file.Write(BANFILE,value)
                    audit({time=os.time(),actor=identity(p),action="settings",target={},reason="Changed the ban screen text"})
                end
            elseif byName[key] then
                local o=byName[key]
                if o.kind=="bool" then value=value=="1" and "1" or "0"
                elseif o.kind=="number" then
                    local n=tonumber(value)
                    if not n or n<o.min or n>o.max or (o.whole and n~=math.floor(n)) then return reply(p) end
                    value=tostring(n)
                else
                    value=value:sub(1,300):gsub("[%c\"]","")
                end
                RunConsoleCommand(key,value)
                audit({time=os.time(),actor=identity(p),action="settings",target={},reason=key.." = "..value})
                -- The convar changes on the next tick; answer after that.
                timer.Simple(0.1,function() if IsValid(p) then reply(p) end end)
                return
            end
            reply(p)
        end)
    end
end

---------------------------------------------------------------- client part
local receive
net.Receive("aster_settings",function()
    local values={}
    while true do
        local key=net.ReadString()
        if key=="" then break end
        values[key]=net.ReadString()
    end
    values.banmessage=net.ReadString()
    if receive then receive(values) end
end)

-- Fills the Server and Ban screen tabs of the Settings page. Returns a function that reloads them.
return function(view,banView,u)
    local function send(key,value)
        net.Start("aster_settings")
        net.WriteString(key)
        net.WriteString(value)
        net.SendToServer()
    end
    local controls={}
    u.heading(view,"Server settings","Saved on the server for everyone. Changes are logged.")
    for _,o in ipairs(OPTIONS) do
        if o.section then
            u.line(view,30,function() u.text(o.section,8,15,u.muted,"Small") end)
        else
            local row=u.line(view,54,function(_,cw,ch)
                u.fill(u.ink,cw,ch)
                u.text(o.title,14,27,u.white)
            end)
            local c
            if o.kind=="bool" then
                c=u.widget("DComboBox",row,0,10,162,34)
                c:SetSortItems(false)
                c:AddChoice("On","1")
                c:AddChoice("Off","0")
                c.OnSelect=function(_,_,_,data) send(o.cvar,data) end
                c.Load=function(value) c:SetValue(value=="1" and "On" or "Off") end
                row.PerformLayout=function(_,cw) c:SetPos(cw-174,10) end
            else
                local width=o.kind=="text" and 300 or 120
                c=u.input(row,0,10,width,o.hint or (o.min.." to "..o.max))
                c.OnEnter=function(self) send(o.cvar,string.Trim(self:GetValue())) end
                c.OnLoseFocus=function(self)
                    if self.loaded~=self:GetValue() then send(o.cvar,string.Trim(self:GetValue())) end
                end
                c.Load=function(value) c:SetText(value) c.loaded=value end
                row.PerformLayout=function(_,cw) c:SetPos(cw-width-12,10) end
            end
            controls[o.cvar]=c
        end
    end
    -- Ban screen: what banned players see when they try to join.
    u.heading(banView,"Ban screen","What banned players see when they try to join. Saved on the server.")
    -- Info bar: what the words in {{ }} become, with buttons that insert them at the cursor.
    -- Garry's Mod shows this text as plain text: no colours, BB code or clickable links.
    local words={
        {"{{PLAYER_NAME}}","Player name"},{"{{REASON}}","Reason"},{"{{BANNED_BY}}","Banned by"},
        {"{{BAN_START}}","Ban date"},{"{{BAN_END}}","Ban ends"},{"{{BAN_LENGTH}}","Ban length"},
        {"{{TIME_LEFT}}","Time left"},{"{{SERVER_NAME}}","Server name"},{"{{APPEAL_URL}}","Appeal page"},
        {"{{STEAMID}}","SteamID"},{"{{STEAMID64}}","SteamID64"},
    }
    local text
    local perRow=6
    local rows=math.ceil(#words/perRow)
    local bar=u.line(banView,74+rows*36,function(_,cw,ch)
        u.fill(u.selected,cw,ch)
        u.text("Click a button to put that info into the text where your cursor is.",12,14,u.white,"Small")
        u.text("Plain text only: no colours, BB code or clickable links. Set the appeal page in Settings, Server.",12,34,u.muted,"Small")
        u.text("Keep it short so nothing gets cut off.",12,52,u.muted,"Small")
    end)
    for i,word in ipairs(words) do
        local col,row=(i-1)%perRow,math.floor((i-1)/perRow)
        u.button(bar,12+col*112,68+row*36,108,30,word[2],u.accent,function()
            if not IsValid(text) then return end
            local value,at=text:GetValue(),text:GetCaretPos()
            text:SetText(value:sub(1,at)..word[1]..value:sub(at+1))
            text:SetCaretPos(at+#word[1])
            text:RequestFocus()
        end):SetTooltip(word[1])
    end
    local box=u.line(banView,330,function() end)
    text=u.widget("DTextEntry",box,4,4,200,280)
    text:SetMultiline(true)
    text:SetFont("KA_Body")
    u.button(box,4,290,150,34,"Save ban screen",u.accent,function()
        send("banmessage",text:GetValue())
    end)
    u.button(box,162,290,150,34,"Reset to default",u.white,function()
        send("banreset","")
    end)
    box.PerformLayout=function(_,cw) text:SetSize(cw-8,280) end
    controls.banmessage={Load=function(value) text:SetText(value) end}

    receive=function(values)
        if not IsValid(view) then return end
        for key,c in pairs(controls) do
            if values[key] and not (c.HasFocus and c:HasFocus()) then c.Load(values[key]) end
        end
    end
    return function() send("get","") end
end
