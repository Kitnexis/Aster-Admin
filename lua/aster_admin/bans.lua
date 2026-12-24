if SERVER then
    return function(access,active,path)
        util.AddNetworkString("aster_bans")
        local last=setmetatable({},{__mode="k"})
        net.Receive("aster_bans",function(bits,p)
            if bits>640 or not access.allowed(p,"menu") or not access.allowed(p,"unban") then return end
            if (last[p] or 0)>CurTime() then return end
            last[p]=CurTime()+0.3
            local page=net.ReadUInt(16)
            local query=net.ReadString():lower()
            if #query>64 then return end
            local files=file.Find("kitnexis_admin/bans/*.txt","DATA")
            table.sort(files)
            local rows,count={},0
            for _,name in ipairs(files) do
                local id=name:match("^(%d+)%.txt$")
                local expiry=active(path(id))
                if expiry then
                    local result=sql.Query("SELECT nickname FROM ka_profiles WHERE steam="..sql.SQLStr(id))
                    local nick=result and result[1].nickname or id
                    if (nick.." "..id):lower():find(query,1,true) then
                        count=count+1
                        if count>page*20 then
                            -- Full ban record first; older bans only have the audit event.
                            local b=sql.Query("SELECT admin,reason FROM ka_ban_info WHERE steam="..sql.SQLStr(id))
                            local event=b and b[1]
                            if not event then
                                local r=sql.Query("SELECT actor AS admin,reason FROM ka_events WHERE action='ban' AND steam="..sql.SQLStr(id).." ORDER BY event_id DESC LIMIT 1")
                                event=r and r[1] or {}
                            end
                            local why=(event.reason and event.reason~="") and event.reason or "No reason given"
                            rows[#rows+1]={name=nick,id=id,expiry=expiry,actor=event.admin or "Unknown",reason=why}
                            if #rows==21 then break end
                        end
                    end
                end
            end
            net.Start("aster_bans")
            net.WriteTable({rows=rows,page=page,query=query})
            net.Send(p)
        end)
    end
end
local render
net.Receive("aster_bans",function() if render then render(net.ReadTable()) end end)
-- Search and page are kept for the whole game session, so the tab reopens where it was.
local memory={query="",page=0}
return function(view,u,selectCommand)
    local function request(page)
        memory.page=page
        net.Start("aster_bans")
        net.WriteUInt(page,16)
        net.WriteString(memory.query)
        net.SendToServer()
    end
    -- The Bans tab handles its own actions: unban straight from here, no trip to Commands.
    -- The server still checks the unban permission.
    local function unban(r)
        net.Start("aster_action")
        net.WriteString("unban")
        net.WriteUInt(0,6)
        net.WriteString(r.id)
        net.SendToServer()
        timer.Simple(0.4,function() if IsValid(view) then request(memory.page) end end)
    end
    local function actions(r)
        local menu=DermaMenu()
        menu:AddOption("Unban "..r.name,function() unban(r) end):SetIcon("icon16/lock_open.png")
        menu:AddSpacer()
        menu:AddOption("Copy SteamID64",function() SetClipboardText(r.id) end):SetIcon("icon16/page_copy.png")
        menu:AddOption("Copy SteamID",function() SetClipboardText(util.SteamIDFrom64(r.id)) end):SetIcon("icon16/page_copy.png")
        menu:AddOption("Copy reason",function() SetClipboardText(r.reason) end):SetIcon("icon16/page_copy.png")
        menu:Open()
    end
    render=function(data)
        if not IsValid(view) then return end
        u.saveScroll(view)
        view:Clear()
        u.heading(view,"Active bans","Click or right-click a ban to unban it or copy its details.")
        local bar=u.line(view,42,function() end)
        local input=u.input(bar,6,0,226,"Name or SteamID64")
        input:SetText(data.query)
        local function search()
            local value=string.Trim(input:GetValue())
            if #value<=64 then memory.query=value request(0) end
        end
        input.OnEnter=search
        u.button(bar,242,0,85,34,"Search",u.accent,search)
        u.button(bar,335,0,85,34,"Refresh",u.white,function() request(memory.page) end)
        if #data.rows==0 then u.line(view,42,function() u.text("No active bans found.",8,20,u.muted) end) end
        for i,r in ipairs(data.rows) do
            if i>20 then break end
            local expiry=r.expiry>=4294967295 and "Permanent" or "Until "..os.date("%d %b %Y  %H:%M",r.expiry)
            local row=u.line(view,76,function(self,w,h)
                u.fill(self:IsHovered() and u.tile or u.ink,w,h)
                u.text(r.name,12,16,u.white)
                u.text(expiry,w-14,16,u.red,"Small",TEXT_ALIGN_RIGHT)
                u.text(r.id.."     /     "..r.actor,12,38,u.muted,"Small")
                u.text(r.reason,12,58,u.white,"Small")
            end,function() actions(r) end)
            row.DoRightClick=function() actions(r) end
            row:SetTooltip(r.reason.."\nClick or right-click for Unban and copy options")
        end
        local pager=u.line(view,42,function() end)
        if data.page>0 then u.button(pager,4,0,95,34,"Previous",u.white,function() request(data.page-1) end) end
        if #data.rows>20 then u.button(pager,110,0,95,34,"Next",u.white,function() request(data.page+1) end) end
        u.restoreScroll(view,"bans:"..data.query..":"..data.page)
    end
    return function() request(memory.page) end
end
