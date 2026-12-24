-- Chat tags: "[Owner] Kitnexis: hi" with the tag in the rank's colour.
-- Each rank's tag and colour are set in Groups, Hierarchy (empty tag = no tag).
-- Turn all tags off in Settings, Server (aster_chattags 0), for servers with another chat addon.
CreateConVar("aster_chattags","1",FCVAR_ARCHIVE+FCVAR_REPLICATED,"Show Aster rank tags in chat (1 = on, 0 = off).",0,1)

-- Tag styles, saved as one short text per rank:
--   "e74c3c"                 solid: one colour
--   "g:7a0000:ff5555"        gradient: blends from the first colour to the second
--   "rainbow"                rainbow: every letter a different colour
--   "p:e74c3c,f1c40f,..."    per letter: one colour per letter (the last one repeats)
-- Any of them can end in "|pulse", "|wave", "|shimmer" or "|bounce": an animation, shown by AstChat
-- (Garry's Mod's normal chat cannot animate, so without AstChat it is ignored).
local function hex(value)
    local r,g,b=tostring(value or ""):match("^(%x%x)(%x%x)(%x%x)$")
    if not r then return color_white end
    return Color(tonumber(r,16),tonumber(g,16),tonumber(b,16))
end
Aster.TagColor=hex
-- Style text -> {kind="solid"|"gradient"|"rainbow"|"letters", colors={hex,...}}, or nil if invalid.
local ANIMATIONS={pulse=true,wave=true,shimmer=true,bounce=true}
function Aster.ParseTagStyle(text)
    text=tostring(text or ""):lower()
    local base,anim=text:match("^(.-)|(%a+)$")
    if base then
        if not ANIMATIONS[anim] then return nil end
        local style=Aster.ParseTagStyle(base)
        if style then style.anim=anim end
        return style
    end
    if text=="" then return {kind="solid",colors={"ffffff"}} end
    if text:match("^%x%x%x%x%x%x$") then return {kind="solid",colors={text}} end
    if text=="rainbow" then return {kind="rainbow",colors={}} end
    local a,b=text:match("^g:(%x%x%x%x%x%x):(%x%x%x%x%x%x)$")
    if a then return {kind="gradient",colors={a,b}} end
    local list=text:match("^p:(.+)$")
    if list then
        local colors={}
        for part in (list..","):gmatch("([^,]*),") do
            if not part:match("^%x%x%x%x%x%x$") or #colors>=32 then return nil end
            colors[#colors+1]=part
        end
        return {kind="letters",colors=colors}
    end
end
function Aster.TagStyleText(style)
    if style.anim then
        local copy=table.Copy(style)
        copy.anim=nil
        return Aster.TagStyleText(copy).."|"..style.anim
    end
    if style.kind=="rainbow" then return "rainbow" end
    if style.kind=="gradient" then return "g:"..style.colors[1]..":"..style.colors[2] end
    if style.kind=="letters" then return "p:"..table.concat(style.colors,",") end
    return style.colors[1] or "ffffff"
end
-- "[Owner] " coloured by the style -> {Color, "text", Color, "text", ...} for chat.AddText.
-- The brackets take the colour of the letter next to them.
function Aster.TagParts(tag,styleText)
    local style=Aster.ParseTagStyle(styleText) or {kind="solid",colors={"ffffff"}}
    local letters={}
    for _,code in utf8.codes(tag) do letters[#letters+1]=utf8.char(code) end
    local n=math.max(#letters,1)
    local function colorAt(i)
        if style.kind=="rainbow" then return HSVToColor((i-1)/n*330,0.75,1) end
        if style.kind=="gradient" then
            local from,to=hex(style.colors[1]),hex(style.colors[2])
            local t=n>1 and (i-1)/(n-1) or 0
            return Color(Lerp(t,from.r,to.r),Lerp(t,from.g,to.g),Lerp(t,from.b,to.b))
        end
        if style.kind=="letters" then return hex(style.colors[math.min(i,#style.colors)]) end
        return hex(style.colors[1])
    end
    local parts={colorAt(1),"["}
    for i,letter in ipairs(letters) do parts[#parts+1]=colorAt(i) parts[#parts+1]=letter end
    parts[#parts+1]=colorAt(n)
    parts[#parts+1]="] "
    return parts
end
if SERVER then return end

-- prefix, prefixColor and textColor are passed by gamemodes that add their own prefix,
-- such as DarkRP's "(OOC) Name". The prefix then already holds the name.
hook.Add("OnPlayerChat","AsterAdmin.ChatTags",function(ply,text,teamOnly,dead,prefix,prefixColor,textColor)
    -- AstChat draws its own chat (with the same tags, animated), so Aster stays out of its way.
    if AstChat then return end
    if not GetConVar("aster_chattags"):GetBool() or not IsValid(ply) then return end
    local rank=Aster.GetRanks()[ply:GetUserGroup()]
    if not rank or not rank.tag or rank.tag=="" then return end
    local line={}
    if dead then line[#line+1]=Color(255,30,40) line[#line+1]="*DEAD* " end
    if teamOnly then line[#line+1]=Color(30,160,40) line[#line+1]="(TEAM) " end
    for _,part in ipairs(Aster.TagParts(rank.tag,rank.tagColor)) do line[#line+1]=part end
    if isstring(prefix) and prefix~="" then
        line[#line+1]=IsColor(prefixColor) and prefixColor or team.GetColor(ply:Team())
        line[#line+1]=prefix
    else
        line[#line+1]=ply
    end
    line[#line+1]=IsColor(textColor) and textColor or color_white
    line[#line+1]=": "..text
    chat.AddText(unpack(line))
    return true
end)
