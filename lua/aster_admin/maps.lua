-- Maps tab: browse installed maps, change map, start a map vote or veto one.
-- The buttons run the normal !map, !votemap2 and !veto commands, so the same permissions apply.
-- Maps are grouped by category: automatic from the name (rp_ = Roleplay, ttt_ = Trouble in
-- Terrorist Town...), or a custom one set by staff with the "map" permission (right-click a map).
-- Custom categories are saved in garrysmod/data/aster_admin/map_categories.txt.
if SERVER then
    return function(access)
        util.AddNetworkString("aster_maps")
        local PATH="aster_admin/map_categories.txt"
        local function custom() return util.JSONToTable(file.Read(PATH,"DATA") or "") or {} end
        local last=setmetatable({},{__mode="k"})
        net.Receive("aster_maps",function(_,p)
            if not IsValid(p) or not (access.allowed(p,"map") or access.allowed(p,"votemap2")) then return end
            if (last[p] or 0)>CurTime() then return end
            last[p]=CurTime()+0.3
            -- "category <map> <name>": set a custom category, empty name = automatic again.
            if net.ReadString()=="category" and access.allowed(p,"map") then
                local map=net.ReadString():lower()
                local name=string.Trim(net.ReadString()):sub(1,40)
                if map:match("^[%w_%-]+$") then
                    local list=custom()
                    if table.Count(list)>=2000 and not list[map] then return end
                    list[map]=name~="" and name or nil
                    file.Write(PATH,util.TableToJSON(list,true))
                end
            end
            local maps={}
            for _,name in ipairs(file.Find("maps/*.bsp","GAME")) do
                maps[#maps+1]=name:sub(1,-5):lower()
                if #maps>=2000 then break end
            end
            table.sort(maps)
            local modes={}
            for _,g in ipairs(engine.GetGamemodes()) do
                if g.menusystem then modes[#modes+1]={name=g.name,title=g.title} end
            end
            local categories={}
            for map,name in pairs(custom()) do
                if #categories<2000 then categories[#categories+1]={map,name} end
            end
            net.Start("aster_maps")
            net.WriteString(game.GetMap())
            net.WriteString(engine.ActiveGamemode())
            net.WriteUInt(#maps,12)
            for _,name in ipairs(maps) do net.WriteString(name) end
            net.WriteUInt(#modes,8)
            for _,g in ipairs(modes) do net.WriteString(g.name) net.WriteString(g.title) end
            net.WriteUInt(#categories,12)
            for _,c in ipairs(categories) do net.WriteString(c[1]) net.WriteString(c[2]) end
            net.Send(p)
        end)
    end
end

local show
net.Receive("aster_maps",function()
    if not show then return end
    local data={current=net.ReadString(),mode=net.ReadString(),maps={},modes={},custom={}}
    for i=1,net.ReadUInt(12) do data.maps[i]=net.ReadString() end
    for i=1,net.ReadUInt(8) do data.modes[i]={name=net.ReadString(),title=net.ReadString()} end
    for _=1,net.ReadUInt(12) do data.custom[net.ReadString()]=net.ReadString() end
    show(data)
end)

-- Automatic categories from the start of the map name. Longest match wins.
local prefixes={
    rp="Roleplay",darkrp="Roleplay",gm="Sandbox",sb="Spacebuild",build="Sandbox",
    ttt="Trouble in Terrorist Town",zs="Zombie Survival",zm="Zombie Master",ze="Zombie Escape",
    ph="Prop Hunt",mu="Murder",jb="Jailbreak",ba="Jailbreak",dr="Deathrun",deathrun="Deathrun",
    bhop="Bunny hop",surf="Surf",kz="Climb",climb="Climb",hns="Hide and Seek",
    de="Counter-Strike",cs="Counter-Strike",aim="Counter-Strike",awp="Counter-Strike",fy="Counter-Strike",
    dm="Deathmatch",ctf="Capture the Flag",koth="King of the Hill",cp="Control Point",pl="Payload",
    mg="Minigames",cinema="Cinema",theater="Cinema",sh="Stronghold",gmt="Tower",
    d1="Half-Life 2",d2="Half-Life 2",d3="Half-Life 2",ep1="Half-Life 2: Episodes",ep2="Half-Life 2: Episodes",
    c0a0="Half-Life",c1a0="Half-Life",hls="Half-Life",background="Menu backgrounds",
}
local function autoCategory(map)
    local best
    for prefix,name in pairs(prefixes) do
        if (map:sub(1,#prefix+1)==prefix.."_" or map==prefix) and (not best or #prefix>#best[1]) then best={prefix,name} end
    end
    return best and best[2] or "Other"
end
-- Folded categories are kept for the whole game session.
local closed={}

return function(root,w,h,u,allow)
    local side=math.floor(w*0.42)
    local listBox=u.box(root,0,0,side,h)
    local info=u.box(root,side+8,0,w-side-8,h)
    local search=u.input(listBox,8,8,side-16,"Search maps")
    local list=u.widget("DScrollPanel",listBox,2,50,side-4,h-56)
    local data,picked,order={maps={},modes={},custom={}},{},{}
    local thumbs={}
    local function thumb(map)
        if thumbs[map]==nil then
            local m=Material("maps/thumb/"..map..".png")
            thumbs[map]=not m:IsError() and m or false
        end
        return thumbs[map]
    end
    local function run(id,values)
        net.Start("aster_action")
        net.WriteString(id)
        net.WriteUInt(0,6)
        for _,v in ipairs(values) do net.WriteString(v) end
        net.SendToServer()
    end
    local function selection()
        local result={}
        for _,map in ipairs(order) do if picked[map] then result[#result+1]=map end end
        return result
    end
    local function category(map) return data.custom[map] or autoCategory(map) end
    local function setCategory(map)
        u.prompt(root,"Map category","Category for "..map..". Leave empty to use the automatic one ("..autoCategory(map)..").",
            data.custom[map] or "",function(name)
                net.Start("aster_maps")
                net.WriteString("category")
                net.WriteString(map)
                net.WriteString(name)
                net.SendToServer()
            end)
    end
    local function fill()
        u.saveScroll(list)
        list:Clear()
        local term=string.Trim(search:GetValue()):lower()
        -- Group the maps that match the search by category, categories A-Z, "Other" last.
        local groups,names={},{}
        for _,map in ipairs(data.maps) do
            local cat=category(map)
            if (map.." "..cat):lower():find(term,1,true) then
                if not groups[cat] then groups[cat]={} names[#names+1]=cat end
                table.insert(groups[cat],map)
            end
        end
        table.sort(names,function(a,b)
            if (a=="Other")~=(b=="Other") then return b=="Other" end
            return a:lower()<b:lower()
        end)
        for _,cat in ipairs(names) do
            local maps=groups[cat]
            local folded=closed[cat] and term==""
            u.line(list,30,function(_,cw)
                u.text(cat.."  ("..#maps..")",6,15,u.muted,"Small")
                u.text(folded and "+" or "−",cw-8,15,u.muted,"Body",TEXT_ALIGN_RIGHT)
            end,function() closed[cat]=not closed[cat] or nil fill() end,5)
            if not folded then
                for _,map in ipairs(maps) do
                    local row=u.line(list,32,function(self,cw,ch)
                        local on=picked[map]
                        if on or self:IsHovered() then u.fill(on and u.selected or u.tile,cw,ch) end
                        u.text(map,14,16,on and u.accent or map==data.current and u.blue or u.white)
                        if map==data.current then u.text("Current",cw-10,16,u.muted,"Small",TEXT_ALIGN_RIGHT) end
                        if on then u.text("✓",cw-70,16,u.accent,"Body",TEXT_ALIGN_CENTER) end
                    end,function()
                        if picked[map] then
                            picked[map]=nil
                            for i,v in ipairs(order) do if v==map then table.remove(order,i) break end end
                        else
                            picked[map]=true
                            order[#order+1]=map
                        end
                    end,5)
                    if allow.map then
                        row:SetTooltip("Right-click to set its category")
                        row.DoRightClick=function() setCategory(map) end
                    end
                end
            end
        end
        if #names==0 then u.line(list,32,function() u.text("No maps found.",8,16,u.muted,"Small") end) end
        u.restoreScroll(list,"maps:"..term)
    end
    search.OnChange=fill

    -- Right side: picture of the last picked map, gamemode choice and the buttons.
    local mode=u.widget("DComboBox",info,12,h-186,w-side-32,32)
    mode:SetSortItems(false)
    local y=h-146
    local function action(label,color,enabled,click)
        if not enabled then return end
        u.button(info,12,y,w-side-32,38,label,color,click)
        y=y+44
    end
    action("Change to this map",u.accent,allow.map,function()
        local maps=selection()
        if #maps~=1 then return u.message(root,"Change map","Pick exactly one map to change to.") end
        local _,gamemode=mode:GetSelected()
        run("map",{maps[1],gamemode or ""})
    end)
    action("Start a vote on picked maps",u.white,allow.votemap2,function()
        local maps=selection()
        if #maps<2 or #maps>9 then return u.message(root,"Map vote","Pick 2 to 9 maps for a vote.") end
        run("votemap2",{table.concat(maps," ")})
    end)
    action("Cancel a map change from a vote",u.red,allow.veto,function() run("veto",{}) end)
    info.Paint=function(_,cw,ch)
        u.fill(u.panel,cw,ch)
        local maps=selection()
        local last=maps[#maps]
        u.text("MAPS",12,18,u.muted,"Small")
        u.text("Now playing: "..(data.current or "?"),12,42,u.white)
        local size=math.min(cw-24,ch-300,256)
        local m=last and thumb(last)
        if size>40 then
            if m then
                surface.SetDrawColor(255,255,255)
                surface.SetMaterial(m)
                surface.DrawTexturedRect(12,62,size,size)
            else
                draw.RoundedBox(6,12,62,size,size,u.ink)
                u.text(last and "No picture" or "Pick a map",12+size/2,62+size/2,u.muted,"Small",TEXT_ALIGN_CENTER)
            end
        end
        local text=#maps==0 and "Nothing picked" or #maps==1 and last or #maps.." maps picked: "..table.concat(maps,", ")
        u.text(text,12,ch-222,u.accent,"Small")
        u.text("Gamemode (for Change map)",12,ch-198,u.muted,"Small")
    end
    show=function(snapshot)
        if not IsValid(root) then return end
        data=snapshot
        for map in pairs(picked) do
            if not table.HasValue(data.maps,map) then picked[map]=nil end
        end
        mode:Clear()
        local currentTitle=data.mode
        for _,g in ipairs(data.modes) do if g.name==data.mode then currentTitle=g.title end end
        mode:AddChoice("Keep current ("..currentTitle..")","",true)
        for _,g in ipairs(data.modes) do mode:AddChoice(g.title,g.name) end
        fill()
    end
    return function()
        net.Start("aster_maps")
        net.WriteString("get")
        net.SendToServer()
    end
end
