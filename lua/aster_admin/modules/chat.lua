-- Messaging and chat restrictions.
return function(add)
    util.AddNetworkString("aster_csay")
    local muted=setmetatable({},{__mode="k"})
    local gagged=setmetatable({},{__mode="k"})
    local gimped=setmetatable({},{__mode="k"})
    local lines={
        "I love this server so much!",
        "Can someone teach me how to jump?",
        "Is the floor supposed to be down there?",
        "I think my keyboard is upside down.",
        "Wow, the admins here are amazing.",
        "Does anyone know what this button does?",
        "brb, feeding my goldfish",
        "I promise I will behave now."
    }
    local message={kind="text",key="message",label="Message",max=200}

    add({id="psay",playerCommand=true,aliases={"p","pm"},title="Private message",category="Chat",other=true,anyone=true,quiet=true,
        description="Send a private chat message to one player.",args={message}},function(c)
        c.notice(c.target,c.actor:Nick().." to You: "..c.args.message,"pm")
        c.notice(c.actor,"You to "..c.target:Nick()..": "..c.args.message,"pm")
        c.entry.reason=c.args.message
    end)

    add({id="asay",playerCommand=true,title="Admin chat",category="Chat",target="none",quiet=true,
        description="Message the staff online. In chat you can also start a line with @.",args={message}},function(c)
        local list={}
        for _,v in ipairs(player.GetAll()) do
            if v~=c.actor and c.access.allowed(v,"seeasay") then list[#list+1]=v end
        end
        if #list>0 then c.notice(list,c.actor:Nick().." to admins: "..c.args.message,"staff") end
        c.notice(c.actor,"You to admins: "..c.args.message,"staff")
        if #list==0 then c.tell(c.actor,"No staff are online right now.") end
        c.entry.reason=c.args.message
    end)

    add({id="tsay",title="Chat announcement",category="Chat",target="none",quiet=true,
        description="Post a message in everyone's chat. In chat you can also start a line with @@.",args={message}},function(c)
        c.notice(player.GetAll(),c.args.message)
        c.entry.reason=c.args.message
    end)

    add({id="csay",title="Centre announcement",category="Chat",target="none",quiet=true,
        description="Show a large message in the middle of every screen. In chat: @@@.",args={message}},function(c)
        net.Start("aster_csay")
        net.WriteString(c.args.message)
        net.Broadcast()
        c.entry.reason=c.args.message
    end)

    local lastTime=0
    add({id="thetime",playerCommand=true,title="The time",category="Chat",target="none",quiet=true,
        description="Show the server time to everyone."},function(c)
        if lastTime>CurTime() then return "Please wait a little before asking again." end
        lastTime=CurTime()+30
        c.notice(player.GetAll(),"The server time is "..os.date("%H:%M")..".")
    end)

    local function toggle(id,title,set,on,help,echo)
        add({id=id,title=title,category="Chat",target="many",description=help,echo=echo},function(c)
            set[c.target]=on or nil
        end)
    end
    toggle("mute","Mute",muted,true,"Stop players from using text chat.","{A} muted {T}")
    toggle("unmute","Unmute",muted,false,"Let muted players use text chat again.","{A} unmuted {T}")
    toggle("gag","Gag",gagged,true,"Stop players from using voice chat.","{A} gagged {T}")
    toggle("ungag","Ungag",gagged,false,"Let gagged players use voice chat again.","{A} ungagged {T}")
    toggle("gimp","Gimp",gimped,true,"Replace what players type with silly lines.","{A} gimped {T}")
    toggle("ungimp","Ungimp",gimped,false,"Let gimped players type normally again.","{A} ungimped {T}")

    hook.Add("AsterPlayerSay","AsterAdmin.ChatLimits",function(p)
        if muted[p] then
            p:ChatPrint("[Aster] You are muted.")
            return ""
        end
        if gimped[p] then return lines[math.random(#lines)] end
    end)
    hook.Add("PlayerCanHearPlayersVoice","AsterAdmin.Gag",function(_,talker)
        if gagged[talker] then return false end
    end)
end
