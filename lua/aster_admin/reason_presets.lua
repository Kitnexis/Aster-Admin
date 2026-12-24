-- Ready-made reasons per gamemode, used the first time the server starts (when there is no
-- reasons file yet) and by the "Add ... reasons" button in Settings, Reasons.
-- Tags: w = warn, k = kick, b = ban. Staff can change or remove every one of them afterwards.
local common={
    {"Spamming chat","wk"},{"Mic spam","wk"},{"Harassment","wkb"},{"Racism or hate speech","wkb"},
    {"Disrespecting staff","wk"},{"Advertising another server","wkb"},{"Exploiting bugs","kb"},
    {"Cheating","b"},{"Ban evasion","b"},{"Impersonating staff","wkb"},
}
local M={
    -- Based on the rules most DarkRP, TTT and Sandbox servers publish (checked 2026-12-24).
    darkrp={title="DarkRP",list={
        {"RDM (random deathmatch)","wkb"},{"Mass RDM","kb"},{"VDM (vehicle deathmatch)","wkb"},
        {"Revenge killing","wk"},{"NLR (new life rule)","wk"},{"FailRP","wk"},{"Metagaming","wk"},
        {"Prop blocking","wk"},{"Prop pushing","wk"},{"Prop killing","wkb"},{"Prop spam","wk"},
        {"Prop surfing or climbing","wk"},{"Breaking raid rules","wk"},{"Breaking job rules","wk"},
    }},
    terrortown={title="TTT",list={
        {"RDM (random deathmatch)","wkb"},{"Mass RDM","kb"},{"Ghosting","kb"},{"False KOS","wk"},
        {"Killing on suspicion only","wk"},{"Traitor baiting","wk"},{"Teaming with a traitor","wkb"},
    }},
    sandbox={title="Sandbox",list={
        {"Prop spam","wk"},{"Prop killing","wkb"},{"Prop pushing","wk"},{"Trapping players","wk"},
        {"Griefing builds","wkb"},{"Causing lag on purpose","wkb"},{"Crashing the server","kb"},
    }},
}
-- The preset for the running gamemode (DarkRP-based gamemodes count as DarkRP).
function M.current()
    local name=engine.ActiveGamemode():lower()
    if DarkRP or name:find("darkrp",1,true) then return M.darkrp end
    if M[name] and M[name].list then return M[name] end
    if GAMEMODE and GAMEMODE.IsSandboxDerived then return M.sandbox end
end
-- Entries {text, warn, kick, ban}: the common reasons plus the gamemode's.
function M.entries(preset)
    local out={}
    local function add(list)
        for _,r in ipairs(list) do
            out[#out+1]={text=r[1],warn=r[2]:find("w")~=nil,kick=r[2]:find("k")~=nil,ban=r[2]:find("b")~=nil}
        end
    end
    add(common)
    if preset then add(preset.list) end
    return out
end
return M
