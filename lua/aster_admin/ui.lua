local u={ink=Color(17,21,30),panel=Color(26,32,44),tile=Color(43,53,70),
    accent=Color(111,220,207),muted=Color(165,180,201),white=Color(239,244,251),
    red=Color(255,154,149),selected=Color(31,67,73),blue=Color(143,188,255)}
for key,size in pairs({Title=22,Body=16,Small=14}) do
    surface.CreateFont("KA_"..key,{font="Roboto",size=size,weight=key=="Small" and 500 or 650,extended=true})
end
function u.text(value,x,y,color,font,align)
    draw.SimpleText(tostring(value),"KA_"..(font or "Body"),x,y,color or u.white,align or TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
end
function u.fill(c,w,h) draw.RoundedBox(5,0,0,w,h,c) end
function u.widget(kind,parent,x,y,w,h)
    local object=vgui.Create(kind,parent)
    object:SetPos(x,y)
    object:SetSize(w,h)
    return object
end
function u.box(parent,x,y,w,h,color)
    local obj=u.widget("DPanel",parent,x,y,w,h)
    obj.Paint=function(_,cw,ch) u.fill(color or u.panel,cw,ch) end
    return obj
end
function u.input(parent,x,y,width,hint)
    local input=u.widget("DTextEntry",parent,x,y,width,34)
    input:SetFont("KA_Body")
    input:SetPlaceholderText(hint)
    input:SetTextColor(u.white)
    input:SetCursorColor(u.white)
    input:SetHighlightColor(u.selected)
    input.Paint=function(self,w,h)
        u.fill(u.ink,w,h)
        if self:GetValue()=="" and not self:HasFocus() then u.text(hint,8,h/2,u.muted,"Small") end
        self:DrawTextEntryText(u.white,u.selected,u.white)
    end
    return input
end
function u.button(parent,x,y,w,h,caption,color,click)
    local b=u.widget("DButton",parent,x,y,w,h)
    b:SetText("")
    b.Paint=function(self,cw,ch)
        u.fill(self:IsHovered() and u.selected or u.tile,cw,ch)
        u.text(caption,cw/2,ch/2,self:IsEnabled() and color or u.muted,"Body",TEXT_ALIGN_CENTER)
    end
    b.DoClick=click
    return b
end
function u.line(parent,height,paint,click,margin)
    local row=vgui.Create(click and "DButton" or "DPanel",parent)
    row:Dock(TOP)
    row:SetTall(height)
    row:DockMargin(margin or 10,4,margin or 10,0)
    if click then row:SetText("") row.DoClick=click end
    row.Paint=paint
    return row
end
-- Scroll memory for scrolling lists. Every list remembers its position per view key
-- (for example "bans:<search>:<page>") for the whole game session, also after the menu closes.
-- Call u.saveScroll(panel) before clearing a list and u.restoreScroll(panel,key) after filling it.
-- Kept in one shared table so it survives the menu being rebuilt or this file being loaded again.
AsterAdminScrolls=AsterAdminScrolls or {}
local scrolls=AsterAdminScrolls
function u.saveScroll(panel)
    if IsValid(panel) and panel.asterScrollKey then scrolls[panel.asterScrollKey]=panel:GetVBar():GetScroll() end
end
function u.restoreScroll(panel,key)
    panel.asterScrollKey=key
    if not panel.asterScrollSaved then
        panel.asterScrollSaved=true
        local removed=panel.OnRemove
        panel.OnRemove=function(self)
            u.saveScroll(self)
            if removed then removed(self) end
        end
    end
    local y=scrolls[key] or 0
    local function apply()
        if not IsValid(panel) then return end
        panel:GetCanvas():InvalidateLayout(true)
        panel:InvalidateLayout(true)
        panel:GetVBar():SetScroll(y)
    end
    apply()
    if y>0 then timer.Simple(0,apply) end
end
-- Aster's own popup, drawn inside the menu window (never a separate Garry's Mod dialog).
-- owner: any panel in the menu. o={title=,text=,input=default text or nil,hint=,
-- buttons={{label,color,function(value) end},...}}. Clicking outside or the × closes it.
-- Aster never uses popups to ask "are you sure?": only to type something in or to tell you something.
function u.popup(owner,o)
    local root=owner
    while IsValid(root:GetParent()) and root:GetParent()~=vgui.GetWorldPanel() do root=root:GetParent() end
    local shade=vgui.Create("DPanel",root)
    shade:SetSize(root:GetWide(),root:GetTall())
    shade:MoveToFront()
    shade.Paint=function(_,cw,ch) surface.SetDrawColor(0,0,0,150) surface.DrawRect(0,0,cw,ch) end
    shade.OnMousePressed=function(self) self:Remove() end
    local width=440
    local height=o.input and 196 or 150
    local box=u.box(shade,(shade:GetWide()-width)/2,(shade:GetTall()-height)/2,width,height,u.panel)
    box.OnMousePressed=function() end
    box.PaintOver=function(_,cw)
        draw.RoundedBox(1,0,0,cw,3,u.accent)
        u.text(o.title or "Aster",16,22,u.white,"Body")
    end
    u.button(box,width-40,8,30,28,"×",u.white,function() shade:Remove() end)
    local text=vgui.Create("DLabel",box)
    text:SetPos(16,42)
    text:SetSize(width-32,o.input and 50 or 56)
    text:SetFont("KA_Small")
    text:SetTextColor(u.muted)
    text:SetWrap(true)
    text:SetContentAlignment(7)
    text:SetText(o.text or "")
    local field
    if o.input then
        field=u.input(box,16,96,width-32,o.hint or "")
        field:SetText(o.input)
        field:RequestFocus()
        field:SelectAllOnFocus()
    end
    local buttons=o.buttons or {{"OK",u.accent}}
    local x=width-16
    for i=#buttons,1,-1 do
        local b=buttons[i]
        x=x-120
        u.button(box,x,height-50,116,34,b[1],b[2] or u.white,function()
            local value=field and string.Trim(field:GetValue()) or nil
            shade:Remove()
            if b[3] then b[3](value) end
        end)
    end
    if field then
        field.OnEnter=function()
            local value=string.Trim(field:GetValue())
            shade:Remove()
            if buttons[1][3] then buttons[1][3](value) end
        end
    end
    return shade
end
-- Ask for one line of text. done(value) runs when Save is pressed or Enter is hit.
function u.prompt(owner,title,text,default,done,hint)
    return u.popup(owner,{title=title,text=text,input=default or "",hint=hint,
        buttons={{"Save",u.accent,done},{"Cancel",u.white}}})
end
-- Tell the staff member something. Closes with OK, the × or a click outside.
function u.message(owner,title,text)
    return u.popup(owner,{title=title,text=text})
end
function u.heading(view,title,subtitle)
    return u.line(view,68,function()
        u.text(title,8,22,u.white,"Title")
        u.text(subtitle,8,48,u.muted,"Small")
    end)
end
return u
