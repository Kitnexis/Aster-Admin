-- Client effects for Aster commands: chat notices, blind, centre text and votes. The MOTD is in motd.lua.
local accent,white,muted=Color(111,220,207),Color(239,244,251),Color(165,180,201)
local ink=Color(17,21,30,235)
surface.CreateFont("KA_Center",{font="Roboto",size=34,weight=700,extended=true})
surface.CreateFont("KA_VoteTitle",{font="Roboto",size=18,weight=700,extended=true})
surface.CreateFont("KA_Vote",{font="Roboto",size=16,weight=500,extended=true})

-- channel ("pm", "staff" or "") lets a chat addon such as AstChat put it in the right tab.
net.Receive("aster_notice",function()
    local text,channel=net.ReadString(),net.ReadString()
    if AstChat and AstChat.Add and channel~="" then
        AstChat.Add(channel,{accent,"[Aster] ",white,text})
        return
    end
    chat.AddText(accent,"[Aster] ",white,text)
end)

local centre,centreUntil="",0
net.Receive("aster_csay",function()
    centre=net.ReadString()
    centreUntil=RealTime()+math.Clamp(#centre*0.08,4,12)
    MsgN("[Aster] "..centre)
end)

local vote,choice
net.Receive("aster_vote",function()
    if not net.ReadBool() then vote,choice=nil,nil return end
    local id,title=net.ReadUInt(16),net.ReadString()
    local options={}
    for i=1,net.ReadUInt(4) do options[i]=net.ReadString() end
    vote={id=id,title=title,options=options,ends=net.ReadFloat()}
    choice=nil
    surface.PlaySound("buttons/blip1.wav")
end)
hook.Add("PlayerBindPress","AsterAdmin.Vote",function(_,bind,pressed)
    if not vote or not pressed then return end
    local n=tonumber(bind:match("^slot(%d)$"))
    if not n or n<1 or n>#vote.options then return end
    choice=n
    net.Start("aster_vote_cast")
    net.WriteUInt(vote.id,16)
    net.WriteUInt(n,4)
    net.SendToServer()
    return true
end)

hook.Add("HUDPaint","AsterAdmin.Hud",function()
    local me=LocalPlayer()
    local dark=IsValid(me) and me:GetNWInt("Aster.Blind",0) or 0
    if dark>0 then
        surface.SetDrawColor(0,0,0,dark)
        surface.DrawRect(0,0,ScrW(),ScrH())
    end
    if RealTime()<centreUntil then
        local alpha=math.Clamp((centreUntil-RealTime())*255,0,255)
        draw.SimpleTextOutlined(centre,"KA_Center",ScrW()/2,ScrH()*0.3,ColorAlpha(accent,alpha),
            TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,2,Color(0,0,0,alpha))
    end
    if vote then
        local left=math.max(0,math.ceil(vote.ends-CurTime()))
        local w,h=300,58+#vote.options*24
        local x,y=16,ScrH()*0.3
        draw.RoundedBox(8,x,y,w,h,ink)
        draw.SimpleText(vote.title,"KA_VoteTitle",x+12,y+18,white,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        draw.SimpleText("Press a number key  ·  "..left.."s","KA_Vote",x+12,y+40,muted,TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        for i,option in ipairs(vote.options) do
            draw.SimpleText(i..".  "..option,"KA_Vote",x+18,y+48+i*24-6,choice==i and accent or white,
                TEXT_ALIGN_LEFT,TEXT_ALIGN_CENTER)
        end
    end
end)

-- Energy-field jail: see-through teal walls with glowing edges and a soft pulse,
-- a label and countdown on top, and a countdown on the jailed player's own screen.
local field=include("aster_admin/jailfield.lua")
surface.CreateFont("KA_Jail",{font="Roboto",size=44,weight=800,extended=true})
surface.CreateFont("KA_JailTime",{font="Roboto",size=30,weight=600,extended=true})
local function timeLeft(p)
    local ends=p:GetNWFloat("Aster.JailEnd",0)
    if ends<=0 then return nil end
    local left=math.max(0,math.ceil(ends-CurTime()))
    return string.format("%d:%02d",math.floor(left/60),left%60)
end
local fieldMins=Vector(-field.HALF,-field.HALF,0)
local fieldMaxs=Vector(field.HALF,field.HALF,field.HEIGHT)
hook.Add("PostDrawTranslucentRenderables","AsterAdmin.JailField",function(_,skybox)
    if skybox then return end
    local pulse=(math.sin(RealTime()*3)+1)/2
    local eye=EyePos()
    for _,p in ipairs(player.GetAll()) do
        if p:GetNWBool("Aster.Jailed",false) then
            local c=p:GetNWVector("Aster.Jail",vector_origin)
            if eye:DistToSqr(c)<4000*4000 then
                render.SetColorMaterial()
                local wall=Color(accent.r,accent.g,accent.b,18+pulse*22)
                -- Draw both sides so the walls show from inside the cell too.
                render.DrawBox(c,angle_zero,fieldMins,fieldMaxs,wall)
                render.CullMode(MATERIAL_CULLMODE_CW)
                render.DrawBox(c,angle_zero,fieldMins,fieldMaxs,wall)
                render.CullMode(MATERIAL_CULLMODE_CCW)
                render.DrawWireframeBox(c,angle_zero,fieldMins,fieldMaxs,Color(accent.r,accent.g,accent.b,150+pulse*105),true)
                -- Faint bands that climb the walls.
                local band=(RealTime()*24)%field.HEIGHT
                render.DrawWireframeBox(c,angle_zero,Vector(-field.HALF,-field.HALF,band),
                    Vector(field.HALF,field.HALF,band),Color(accent.r,accent.g,accent.b,60),true)
                local top=c+Vector(0,0,field.HEIGHT+14)
                local ang=Angle(0,(eye-top):Angle().y+90,90)
                cam.Start3D2D(top,ang,0.12)
                    draw.SimpleTextOutlined("JAILED","KA_Jail",0,0,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,2,Color(0,0,0,200))
                    local left=timeLeft(p)
                    if left then
                        draw.SimpleTextOutlined(left,"KA_JailTime",0,42,white,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,2,Color(0,0,0,200))
                    end
                cam.End3D2D()
            end
        end
    end
end)
hook.Add("HUDPaint","AsterAdmin.JailHud",function()
    local me=LocalPlayer()
    if not IsValid(me) or not me:GetNWBool("Aster.Jailed",false) then return end
    local left=timeLeft(me)
    local text=left and "You are jailed  ·  "..left or "You are jailed until staff let you out"
    surface.SetFont("KA_VoteTitle")
    local tw=surface.GetTextSize(text)
    draw.RoundedBox(8,ScrW()/2-tw/2-16,ScrH()-120,tw+32,36,ink)
    draw.SimpleText(text,"KA_VoteTitle",ScrW()/2,ScrH()-102,accent,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
end)

return true
