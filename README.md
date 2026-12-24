# Aster Admin

A modern, clean admin mod for Garry's Mod. Everything is done from one menu: no long command lists to remember, no confirm popups slowing staff down.

**Steam Workshop:** https://steamcommunity.com/sharedfiles/filedetails/?id=3862235406

## Install

**Workshop (easiest):** subscribe, or add it to your server's Workshop collection.

**Raw (from GitHub):**
1. Click **Code → Download ZIP** and unzip it.
2. Rename the folder to `aster_admin` (lowercase, no spaces).
3. Put it in `garrysmod/addons/` on your server.
4. Restart the server.

Use either the Workshop version or this one, not both.

## Setup

1. Make yourself owner in the server console: `ast adduser <your name or SteamID> owner`
   (In single player or on a listen server, the host counts as the console.)
2. Join and type `!menu` in chat (or `ast` in console) to open the menu.
3. Add your staff: Groups tab, pick a rank, **+ Add member**. Or in console: `ast adduser <name> <rank>`
4. Go through Settings: ban screen text, appeal link, MOTD, saved reasons and map categories.

## Default ranks

Each rank gets everything from the ranks below it, plus:

| Rank | Adds |
|---|---|
| User | Private messages, message staff, MOTD, see who is online, vote on maps |
| Trial Moderator | Open the menu, see admin actions, kick, mute and gag, goto, bring, freeze, spectate, jail, heal, physgun players |
| Moderator | Ban, noclip, cloak, slay, strip weapons, start votes, votekick and voteban, read logs and alerts, teleport |
| Trial Admin | Unban, player list and history, god mode, set health and armor, gimp |
| Admin | Ban offline SteamIDs, map votes, veto, slap, whip, ignite |
| Senior Admin | Ragdoll, blind, maul, server-wide and centre messages, change map |
| Head Admin | Edit the jail whitelist and saved reasons |
| Staff Manager 🔒 | Add and remove staff in ranks below their own |
| Superadmin | Server settings (ban screen, MOTD, map and chat settings) |
| Co-Owner 🔒 | Everything except server console commands, Lua, config files, spawning entities and client commands |
| Owner 🔒 | Everything |

🔒 Protected ranks can only be changed by higher ranks, so nobody can promote themselves or take over the server. Ranks 1-49 are left free for your own VIP or donor ranks. Every rank, permission, label and chat tag can be changed in the Groups tab.

## Features

- **One menu for everything**: players, commands, groups, bans, logs and settings. Remembers your last tab, selection and scroll position.
- **Groups**: list sorted by rank, right-click to clone, add, rename or delete. Permissions use ✓ / ✗ / = buttons (green = allow, red = deny, = follows the rank below).
- **Rank labels and chat tags**: a nice name per rank ("Co-Owner") and a coloured chat tag: solid, gradient, rainbow or a colour per letter.
- **Bans tab**: search, see who banned and why, right-click to unban. Custom ban screen with placeholders and an appeal link.
- **Saved reasons**: ready-made reasons for DarkRP, TTT and Sandbox, tagged for warn, kick or ban.
- **Logs**: connections, deaths, spawns, staff actions, permission changes and more, searchable.
- **Modern jail**: an energy field. Jailed players cannot hurt anyone and cannot be hurt. A jail whitelist keeps approved weapons.
- **Maps**: change map or start a map vote, sorted by category automatically (`rp_` = Roleplay, `ttt_` = TTT, `gm_` = Sandbox...).
- **MOTD**: built-in welcome page with rules, online staff and addons, or your own URL.
- **Admin chat**: start a message with `@` to talk to staff.
- **Anonymous actions**: regular players see "(Someone)" instead of the staff member's name.

## For developers

- **CAMI**: DarkRP, FPP and other CAMI addons see Aster's ranks. Their permissions show up in Aster's Groups tab.
- **Lua API**, for example to restrict DarkRP jobs:
  ```lua
  Aster.IsRank(ply, "admin")       -- in this rank or a rank that inherits from it
  Aster.AtLeast(ply, "moderator")  -- this rank or higher
  Aster.Can(ply, "permission")     -- has this permission (server)
  ```
- **Settings tabs**: other addons can add a tab to Aster's Settings with `Aster.AddSettingsTab` (see `lua/aster_admin/api.lua`).

## Safety

Every request from players is checked on the server: permissions, rank, rate limits and input. Passwords and tokens typed in server commands are hidden from staff and logs. Server commands, Lua and client commands are owner only by default.

## Also by Kitnexis

- [Aster Warning](https://github.com/Kitnexis/Aster-Warning) – warning system ([Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3862237027))
- [Aster Chat](https://github.com/Kitnexis/Aster-Chat) – custom chat box ([Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3862238008))

## License

You may use and change Aster on your own servers, but not republish it. See [LICENSE](LICENSE). Official copies are only on this GitHub account and the Steam Workshop page above.

Bugs and ideas: open an issue. Please include any red console errors.
