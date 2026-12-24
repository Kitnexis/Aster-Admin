local display
net.Receive("aster_directory",function()
    if not display then return end
    local mode=net.ReadString()
    local query=net.ReadString()
    local page=net.ReadUInt(16)
    local more=net.ReadBool()
    local rows={}
    for i=1,net.ReadUInt(5) do
        local row={}
        if mode=="players" then
            row.id=net.ReadString()
            row.name=net.ReadString()
            row.first=net.ReadUInt(32)
            row.last=net.ReadUInt(32)
            row.expiry=net.ReadUInt(32)
        else
            row.time=net.ReadUInt(32)
            row.actor=net.ReadString()
            row.action=net.ReadString()
            row.reason=net.ReadString()
            row.minutes=net.ReadUInt(16)
        end
        rows[i]=row
    end
    display(mode,query,page,more,rows)
end)

-- Search, page and open profile are kept for the whole game session.
local memory={search="",page=0}
return function(view,line,heading,widget,button,label,colors,openCommand,u)
    local ink,tile,mint,white,muted,red=unpack(colors)
    local search,page,profile=memory.search,memory.page,memory.profile
    local function online(id)
        for _,p in ipairs(player.GetAll()) do
            if p:SteamID64()==id then return p end
        end
    end
    local function date(t) return os.date("%d %b %Y  %H:%M",t) end
    local function request()
        memory.search,memory.page,memory.profile=search,page,profile
        net.Start("aster_directory")
        net.WriteString(profile and "history" or "players")
        net.WriteString(profile and profile.id or search)
        net.WriteUInt(profile and profile.page or page,16)
        net.SendToServer()
    end
    display=function(mode,query,index,more,rows)
        if not IsValid(view) or index~=(profile and profile.page or page) then return end
        if mode~=(profile and "history" or "players") or query~=(profile and profile.id or search) then return end
        u.saveScroll(view)
        view:Clear()
        if profile then
            local record=profile
            heading(view,record.name,record.id.."     •     First seen "..date(record.first))
            local actions=line(view,44,function() end)
            button(actions,6,0,96,34,"‹ Players",white,function() profile=nil request() end)
            button(actions,112,0,110,34,"Copy ID64",white,function() SetClipboardText(record.id) end)
            if record.expiry>os.time() then
                button(actions,232,0,112,34,"Unban…",red,function() openCommand("unban",nil,record.id) end)
            elseif online(record.id) then
                button(actions,232,0,112,34,"Commands",mint,function()
                    local p=online(record.id)
                    if IsValid(p) then openCommand(nil,p) end
                end)
            end
            line(view,34,function()
                label(record.expiry>=4294967295 and "Banned permanently" or record.expiry>os.time() and "Banned until "..date(record.expiry) or "Moderation history",8,15,mint)
            end)
        else
            heading(view,"Players","Authenticated Steam players seen since the directory was installed.")
            local bar=line(view,42,function() end)
            local input=widget("DTextEntry",bar,6,0,260,34)
            input:SetFont("KA_Body")
            input:SetPlaceholderText("Name or SteamID64")
            input:SetText(search)
            local function find()
                local value=string.Trim(input:GetValue())
                if #value>64 then return u.message(view,"Search","Use up to 64 characters.") end
                search=value page=0 request()
            end
            input.OnEnter=find
            button(bar,276,0,90,34,"Search",mint,find)
            button(bar,376,0,90,34,"Reset",white,function() search="" page=0 request() end)
        end
        if #rows==0 then
            line(view,44,function() label(profile and "No recorded actions." or "No matching players.",8,22,muted) end)
        end
        for _,record in ipairs(rows) do
            if mode=="players" then
                local connected=online(record.id)
                line(view,62,function(self,w,h)
                    draw.RoundedBox(7,0,0,w,h,self:IsHovered() and tile or ink)
                    label(record.name,14,19,white)
                    label(record.id,14,43,muted,"Small")
                    local banned=record.expiry>os.time()
                    label(banned and "Banned" or IsValid(connected) and "Online" or "Offline",
                        w-16,19,banned and red or mint,"Body",TEXT_ALIGN_RIGHT)
                    label("Last seen "..date(record.last),w-16,43,muted,"Small",TEXT_ALIGN_RIGHT)
                end,function() profile=record profile.page=0 request() end)
            else
                local row=line(view,64,function(_,w,h)
                    draw.RoundedBox(7,0,0,w,h,ink)
                    local duration=record.minutes>0 and "  •  "..record.minutes.." min" or ""
                    label(record.action:upper()..duration.."    /    "..record.actor,12,19,mint)
                    label(date(record.time),w-12,19,muted,"Small",TEXT_ALIGN_RIGHT)
                    label(record.reason~="" and record.reason or "No reason recorded",12,44,white,"Small")
                end)
                row:SetTooltip(record.reason)
            end
        end
        if more or index>0 then
            local pager=line(view,46,function() label("Page "..(index+1),125,18,muted) end)
            local function go(n)
                if profile then profile.page=n else page=n end
                request()
            end
            if index>0 then button(pager,6,0,96,34,"Previous",white,function() go(index-1) end) end
            if more then button(pager,212,0,96,34,"Next",mint,function() go(index+1) end) end
        end
        u.restoreScroll(view,"players:"..mode..":"..query..":"..index)
    end
    heading(view,"Players","Loading player directory…")
    return function() request() end
end

