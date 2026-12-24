-- Jail weapon whitelist: weapons a jailed player keeps (for example DarkRP keys).
-- Jailed players still cannot hurt anyone with them. Stored in
-- garrysmod/data/aster_admin/jail_weapons.txt (one weapon class per line, ; starts a note),
-- and edited in the Settings tab (Jail whitelist) by players with the "jailwhitelist" permission.
if SERVER then
    local PATH="aster_admin/jail_weapons.txt"
    local HEADER="; Weapons a jailed player keeps. One weapon class per line. Lines starting with ; are notes.\n"..
        "; Edit this list in the Aster menu: Settings, Jail whitelist. Jailed players cannot hurt anyone with these.\n"
    file.CreateDir("aster_admin")
    if not file.Exists(PATH,"DATA") then file.Write(PATH,HEADER.."keys\ngmod_camera\n") end

    local W={}
    function W.list()
        local result,seen={},{}
        for line in ((file.Read(PATH,"DATA") or "").."\n"):gmatch("([^\n]*)\n") do
            line=string.Trim(line):lower()
            if line~="" and line:sub(1,1)~=";" and not seen[line] then
                seen[line]=true
                result[#result+1]=line
            end
        end
        table.sort(result)
        return result
    end
    function W.has(class)
        class=tostring(class or ""):lower()
        for _,v in ipairs(W.list()) do if v==class then return true end end
        return false
    end
    local function save(list)
        file.Write(PATH,HEADER..table.concat(list,"\n").."\n")
    end

    -- Menu messages: "get", "add <class>", "remove <class>". Every reply is the full list.
    function W.install(access,audit,identity)
        util.AddNetworkString("aster_whitelist")
        local last=setmetatable({},{__mode="k"})
        net.Receive("aster_whitelist",function(_,p)
            if not IsValid(p) or not access.allowed(p,"jailwhitelist") then return end
            if (last[p] or 0)>CurTime() then return end
            last[p]=CurTime()+0.2
            local op=net.ReadString()
            local class=string.Trim(net.ReadString()):lower()
            if op=="add" or op=="remove" then
                if not class:match("^[%w_%-%.]+$") or #class>64 then return end
                local list=W.list()
                local found
                for i,v in ipairs(list) do if v==class then found=i end end
                if op=="add" and not found then list[#list+1]=class table.sort(list)
                elseif op=="remove" and found then table.remove(list,found)
                else op=nil end
                if op then
                    save(list)
                    audit({time=os.time(),actor=identity(p),action="jailwhitelist",target={},
                        reason=(op=="add" and "Added " or "Removed ")..class})
                end
            end
            local list=W.list()
            net.Start("aster_whitelist")
            net.WriteUInt(#list,10)
            for _,v in ipairs(list) do net.WriteString(v) end
            net.Send(p)
        end)
    end
    -- Shared between fun.lua and server.lua. The list itself lives in the file, so every copy agrees.
    AsterJailWhitelist=W
    return AsterJailWhitelist
end

---------------------------------------------------------------- client tab
local receive
net.Receive("aster_whitelist",function()
    local list={}
    for i=1,net.ReadUInt(10) do list[i]=net.ReadString() end
    if receive then receive(list) end
end)

-- Every weapon this client knows about: spawn menu weapons (with HL2) and all scripted weapons,
-- so gamemode weapons such as DarkRP keys show up too.
local function known()
    local found,result={},{}
    local function addOne(class,name,category)
        if not class or found[class:lower()] then return end
        found[class:lower()]=true
        result[#result+1]={class=class:lower(),name=language.GetPhrase(name or class),category=category or "Other"}
    end
    for class,w in pairs(list.Get("Weapon")) do addOne(w.ClassName or class,w.PrintName,w.Category) end
    for _,w in ipairs(weapons.GetList()) do addOne(w.ClassName,w.PrintName,w.Category) end
    table.sort(result,function(a,b) return a.name:lower()<b.name:lower() end)
    return result
end

return function(root,w,h,u)
    local side=math.floor((w-24)/2)
    local current,allowed={},{}
    local function send(op,class)
        net.Start("aster_whitelist")
        net.WriteString(op)
        net.WriteString(class or "")
        net.SendToServer()
    end

    -- Left: what jailed players keep.
    local keepBox=u.box(root,8,8,side,h-16)
    local keepList=u.widget("DScrollPanel",keepBox,2,84,side-4,h-108)
    keepBox.PaintOver=function()
        u.text("Jailed players keep",12,18,u.white,"Body")
        u.text("Click a weapon to remove it. They still cannot hurt anyone.",12,44,u.muted,"Small")
        u.text(#current.." on the list",12,66,u.accent,"Small")
    end

    -- Right: every weapon on the server, plus a box for a class name typed by hand.
    local addBox=u.box(root,side+16,8,w-side-24,h-16)
    local bw=w-side-24
    local search=u.input(addBox,8,8,bw-16,"Search weapons")
    local typed=u.input(addBox,8,50,bw-108,"Or type a weapon class, e.g. keys")
    u.button(addBox,bw-94,50,86,34,"Add",u.accent,function()
        local class=string.Trim(typed:GetValue()):lower()
        if class=="" then return end
        typed:SetText("")
        send("add",class)
    end)
    local allList=u.widget("DScrollPanel",addBox,2,92,bw-4,h-116)
    local everything=known()

    local function fillKeep()
        u.saveScroll(keepList)
        keepList:Clear()
        local names={}
        for _,item in ipairs(everything) do names[item.class]=item.name end
        if #current==0 then
            u.line(keepList,36,function() u.text("Nothing. Jailed players lose every weapon.",8,18,u.muted,"Small") end)
        end
        for _,class in ipairs(current) do
            u.line(keepList,44,function(self,cw,ch)
                u.fill(self:IsHovered() and u.tile or u.ink,cw,ch)
                u.text(names[class] or class,12,14,u.white)
                u.text(class,12,32,u.muted,"Small")
                if self:IsHovered() then u.text("Remove",cw-12,22,u.red,"Small",TEXT_ALIGN_RIGHT) end
            end,function() send("remove",class) end,5)
        end
        u.restoreScroll(keepList,"whitelist:keep")
    end
    local function fillAll()
        u.saveScroll(allList)
        allList:Clear()
        local term=string.Trim(search:GetValue()):lower()
        local shown=0
        for _,item in ipairs(everything) do
            if (item.name.." "..item.class.." "..item.category):lower():find(term,1,true) then
                shown=shown+1
                u.line(allList,44,function(self,cw,ch)
                    local on=allowed[item.class]
                    if on or self:IsHovered() then u.fill(on and u.selected or u.tile,cw,ch) end
                    u.text(item.name,12,14,on and u.accent or u.white)
                    u.text(item.class.."    /    "..item.category,12,32,u.muted,"Small")
                    u.text(on and "✓ Kept" or self:IsHovered() and "Add" or "",cw-12,22,on and u.accent or u.white,"Small",TEXT_ALIGN_RIGHT)
                end,function()
                    send(allowed[item.class] and "remove" or "add",item.class)
                end,5)
            end
        end
        if shown==0 then u.line(allList,36,function() u.text("No weapons found.",8,18,u.muted,"Small") end) end
        u.restoreScroll(allList,"whitelist:all:"..term)
    end
    search.OnChange=function() fillAll() end

    receive=function(list)
        if not IsValid(root) then return end
        current,allowed=list,{}
        for _,class in ipairs(list) do allowed[class]=true end
        fillKeep()
        fillAll()
    end
    return function() send("get") end
end
