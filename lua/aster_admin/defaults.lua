-- Default ranks. Each rank inherits everything from its parent and lists only what it adds.
-- New installs get all of them. Existing servers get only the ranks they do not have yet
-- (their own ranks and permissions are left alone). Change them later in Groups > Permissions.
-- Priority 1-49 is left free for VIP or donor ranks between user and trialmod.
--   allowAll: every permission, except the ones in deny.
--   protected: only the server console can add or remove members (see Groups > Protected).
--   legacy: honours the old ka_admin_denied table from earlier Aster versions.
-- Chat tags: every rank with a tagColor gets a tag with its label, in that colour. User has none.
return {
    {name="user",label="User",parent="",priority=0,targets="self",
        allow={"psay","asay","thetime","motd","who","version","votemap"}},
    {name="trialmod",label="Trial Moderator",tagColor="95a5a6",parent="user",priority=50,targets="lower",
        allow={"menu","viewgroups","adminnotifications","physgun","seeasay","kick","mute","unmute","gag","ungag",
            "goto","bring","return","freeze","unfreeze","spectate","jail","unjail","heal"}},
    {name="moderator",label="Moderator",tagColor="5dade2",parent="trialmod",priority=75,targets="lower",
        allow={"ban","noclip","cloak","uncloak","slay","sslay","strip","vote","votekick","voteban","stopvote",
            "logs","alerts","freezebring","send","tp","jailtp"}},
    {name="trialadmin",label="Trial Admin",tagColor="f1c40f",parent="moderator",priority=90,targets="lower",
        allow={"unban","players","god","ungod","hp","armor","gimp","ungimp"}},
    {name="admin",label="Admin",tagColor="2ecc71",parent="trialadmin",priority=100,targets="lower",legacy=true,
        allow={"banid","votemap2","veto","slap","whip","ignite","unignite","unigniteall"}},
    {name="senioradmin",label="Senior Admin",tagColor="1abc9c",parent="admin",priority=125,targets="lower",
        allow={"ragdoll","unragdoll","blind","unblind","maul","tsay","csay","map"}},
    {name="headadmin",label="Head Admin",tagColor="3498db",parent="senioradmin",priority=150,targets="lower",
        allow={"jailwhitelist","reasons"}},
    -- Below superadmin on purpose: staff managers can only promote to ranks below their own.
    {name="staffmanager",label="Staff Manager",tagColor="ec407a",parent="headadmin",priority=175,targets="lower",protected=true,
        allow={"managestaff"}},
    {name="superadmin",label="Superadmin",tagColor="9b59b6",parent="staffmanager",priority=200,targets="lower",
        allow={"serversettings"}},
    {name="coowner",label="Co-Owner",tagColor="e67e22",parent="superadmin",priority=900,targets="lower",protected=true,allowAll=true,
        deny={"rcon","luarun","exec","ent","cexec"}},
    {name="owner",label="Owner",tagColor="e74c3c",parent="coowner",priority=1000,targets="any",protected=true,allowAll=true},
}
