-- Command packs run on the server. Clients receive only the published schema.
local M={byID={},ordered={},handlers={},alias={}}
local reserved={help=true,menu=true,ast=true,aster=true,ka=true}
function M.permission(id,title,description)
    assert(not M.byID[id],"Duplicate access key "..id)
    local spec={id=id,title=title,description=description,category="Access",passive=true}
    M.byID[id]=spec
    table.insert(M.ordered,spec)
end
M.permission("menu","Open menu","Open the command menu.")
M.permission("viewgroups","View groups","Inspect ranks and online members.")
M.permission("groups","Manage groups","Full control of membership and permissions.")
M.permission("managestaff","Promote and demote staff",
    "Add and remove players in groups ranked below your own, in the Groups tab. Cannot change permissions.")
M.permission("players","Player directory","Read stored player profiles.")
M.permission("logs","View logs","Read server event logs.")
M.permission("alerts","Activity alerts","Receive prop warnings.")
M.permission("physgun","Player pickup","Move players with the physgun.")
M.permission("seeasay","See admin chat","Read messages sent with @ or !asay.")
M.permission("adminnotifications","Can see admin notifications",
    "Shows which staff member did something in chat messages like \"Kitnexis slayed Bob\". Players without this see \"(Someone) slayed Bob\" instead.")
M.permission("serversettings","Change server settings",
    "Change server settings in the Settings tab: MOTD, votes, staff alerts and the ban screen.")
M.permission("jailwhitelist","Edit jail weapon whitelist",
    "Use the Jail whitelist in the Settings tab to choose which weapons jailed players keep, for example DarkRP keys.")
M.permission("reasons","Edit reasons",
    "Add and remove saved reasons in Settings, Reasons. They show in the ▼ list next to reason boxes (ban, kick, warn).")
local kinds={int=true,text=true,steam=true,word=true,player=true,time=true}
local function register(spec,handler)
    local id=spec.id
    assert(type(id)=="string" and id:match("^[a-z][a-z0-9_]*$") and #id<=20,"Invalid command id")
    assert(not reserved[id] and not M.byID[id] and not M.alias[id],"Duplicate command "..id)
    assert(type(handler)=="function" and type(spec.title)=="string" and type(spec.category)=="string",id)
    assert(not spec.passive and #spec.title<=48 and #spec.category<=48,id)
    spec.args=spec.args or {}
    spec.description=spec.description or spec.title
    spec.target=spec.target or "one"
    assert(spec.target=="one" or spec.target=="many" or spec.target=="none",id)
    -- echo may be a function on the server; clients only need to know it exists.
    assert(spec.echo==nil or type(spec.echo)=="string" or type(spec.echo)=="function",id)
    spec.usage=(spec.consoleOnly and "ast " or "!")..id..(spec.target=="none" and "" or spec.selfDefault and " [player]" or " <player>")
    for _,name in ipairs(spec.aliases or {}) do
        assert(name:match("^[a-z][a-z0-9_]*$") and not reserved[name] and not M.byID[name] and not M.alias[name],id)
    end
    local keys={}
    for i,arg in ipairs(spec.args) do
        assert(i<=6 and arg.key and not keys[arg.key] and arg.label,id)
        keys[arg.key]=true
        assert(kinds[arg.kind],id)
        if arg.kind=="text" then assert(i==#spec.args,"Text must be last") end
        if arg.kind=="int" or arg.kind=="time" then assert(arg.min and arg.max and arg.min<=arg.max,id) end
        spec.usage=spec.usage.." "..((arg.default~=nil or arg.optional) and "["..arg.key.."]" or "<"..arg.key..">")
    end
    for _,name in ipairs(spec.aliases or {}) do M.alias[name]=id end
    M.byID[id]=spec
    M.handlers[id]=handler
    table.insert(M.ordered,spec)
end

local files=file.Find("aster_admin/modules/*.lua","LUA")
table.sort(files)
for _,name in ipairs(files) do
    local before=#M.ordered
    local ok,err=pcall(function()
        local install=include("aster_admin/modules/"..name)
        assert(type(install)=="function","Expected a pack installer")
        install(register)
    end)
    if not ok then
        while #M.ordered>before do
            local spec=table.remove(M.ordered)
            M.byID[spec.id]=nil
            M.handlers[spec.id]=nil
            for _,alias in ipairs(spec.aliases or {}) do M.alias[alias]=nil end
        end
        ErrorNoHalt("[Aster] Skipping "..name.." - "..tostring(err).."\n")
    end
end
-- The menu receives this table with net.WriteTable, which cannot carry functions.
-- playerCommand=true: a command for regular players (!votemap, !motd...). It works from chat
-- and console but is not listed in the menu, since regular players cannot open the menu.
M.published={}
for _,spec in ipairs(M.ordered) do
    local copy={}
    for k,v in pairs(spec) do if type(v)~="function" then copy[k]=v end end
    if spec.echo then copy.echo=true end
    M.published[#M.published+1]=copy
end
return M
