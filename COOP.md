# Online co-op (prototype)

Two players, one mission, over Steam. The host plays the real game, the guest drives one of his squadmates from his own PC.

It's a prototype: expect bugs. Help, bugs, or looking for someone to play with: [Discord](https://discord.gg/UqtEpuUZh3).

*Version française : [COOP.fr.md](COOP.fr.md)*

## What you need

- Windows, and Steam running and logged in on both PCs.
- Each other in your Steam friends, and neither of you set to **Invisible** in Steam: an invisible friend doesn't show up in Uplink's lists. A Steam account that has never bought anything can't send friend requests: the other one adds him.
- Your own Terra Nova (GOG or Steam). On GOG, use its Beta branch: [see the README](README.md#quick-start).
- A copy set up from your own CD plays co-op too, but co-op still needs the Steam client and a free Steam account.
- The host needs the English or the French game (Steam's is English, and so is GOG's Beta branch). A copy in another language can join, not host (if you also have the English one, **HOST A GAME** switches to it by itself).
- **[Terra Nova Uplink.exe](https://github.com/skw-1337/terra-nova-uplink/releases/latest)** on both PCs: put it in an empty folder and run it. It downloads everything else and keeps it up to date. Windows may warn about an unknown app (not signed): More info, then Run anyway.
- The same Uplink version on both PCs: both on the normal one, or both with **Beta updates** on (Settings).
- For the host, an upload of about 0.5 Mbit/s, up to 1 Mbit/s for a second when the guest joins or in a big fight: his PC sends the whole mission to the guest. Between 0.5 and 1 Mbit/s it works, with fewer views a second for the guest while the link is full. With less, the one with the faster upload should host. A speed test tells you yours; pause what uploads in the background (cloud backups, streaming).
- A way to talk: Uplink has no voice chat, and its text chat is only in the lobby. Use Discord or a Steam voice chat.

Steam shows you both as playing **Spacewar**. That's normal: it's Valve's test app (App ID 480), which Uplink uses to connect you. Nothing to install, and no port to open in your router.

## Host

1. Click **HOST A GAME**. The game starts, then Uplink opens.
2. In the game, go to **Mission Outfitting** (the screen with the pilots). Or pick a mission in **START AT** (Play page) first, then in the game: Load Game, `COOP Mission NN`.
3. Invite your friend from the list at the top right of Uplink.
4. When he has pressed **READY**, click **Outfit Complete** in the game and play. Before that, Outfit Complete and Enter wait for him, and Uplink says who you are waiting for. If he is away, click Outfit Complete again (or press Enter) within 3 seconds (not a quick double click) to start without him. A one-man mission doesn't wait.

On the host, Esc on **Mission Outfitting** and the game's other screens (briefing, debriefing, its menus, the pause) is the game's own: Uplink's menu opens there with **F5** (unless you changed its key on the **Controls** page). In a mission's 3D view, Esc opens Uplink's menu too (its **Options** can give Esc back to the game).

## Guest

1. Click **JOIN A FRIEND**.
2. Click **JOIN** next to your friend (he must have clicked HOST A GAME). If he invited you, you can also accept his invite in Steam, with this window open.
3. Click **TAKE THIS COLUMN** on a squadmate, pick your pilot, suit and weapons, then **READY**. The host waits for your READY (he can still start without you). If the mission sets a column's pilot, that column keeps him.
4. When the mission starts, click in the window to take the mouse.

The keys below are the game's defaults on a QWERTY keyboard. They go by the key's place, so on AZERTY or QWERTZ they sit at the same spots. Change any of them in **Controls** (launcher).

| Key | Action |
|---|---|
| W / X | forward / back |
| S | forward at half speed (the game's Stop) |
| A / D | turn left / right |
| Z / C | step left / right |
| Shift + a move key | bound (a leap that way, again while held) |
| ` (under Esc) | crouch / stand up (walking stands you up) |
| Space (hold) | jump jets |
| Mouse | look |
| R / V | look up / down |
| Q / E (hold) | look left / right without turning the suit |
| Numpad 5 | centre the view |
| Alt or middle button (hold) | look around without turning the suit |
| Left / right button | fire / lock a target |
| T / Y | next / previous target |
| 1 - 4 | weapon |
| Tab | WEAPON / STATUS page |
| [ / ] | next page of the left / right panel |
| M | big map |
| , / . | map zoom in / out (or the wheel over a map) |
| F1 | hide / show the briefing text (while the host watches the briefing) |
| F8 | objectives (4 seconds, or F8 again) |
| F9 / F10 / F11 / F12 | map options: squad names, sensor ranges, weapon ranges, mission notes (or click them in the big map's box) |
| + / - | helmet zoom (numpad too) |
| I / G / B | infrared / full view / 360 view (your own, whatever the host uses) |
| F6 | next squadmate |
| K | your specialist task, when the host gives you one (COMM > SPECIAL): go near the target and press K (not in Controls) |
| Enter | call the dropship |
| F or Pause | free the mouse (or your **Free look** key; Y on an older installation) |
| Esc | Uplink's menu: settings, Leave the game |

With the mouse free, click the cockpit's buttons, right-click a name in the COMM panel to take that squadmate, or click your map to put a marker the host sees too (right-click takes it away).

Keys are places on the keyboard, named here as on a QWERTY one: on an AZERTY keyboard W is Z, A is Q, Q is A, and M is the comma key. The launcher's **Controls** page shows every key with your keyboard's letters. The keys you change there work for the guest too, except Tab, F6 and F8.

A gamepad works too: switch on **Gamepad** on the launcher's Co-op page. Its buttons are on the **Controls** page.

**Sound**: the guest hears the mission from where he stands: the game's sounds, his own weapons and jets, the radio voices with their subtitles, his suit's own warnings (fuel, systems and weapons hit), and the music. Briefing videos and launch cinematics play on both screens. To skip one, both players press SPACE or Enter (the host can also click, the guest can use the pad's A button). With no guest connected, the host skips alone as before. The host can also skip alone: press SPACE again within 2 seconds (a quick double tap does not count), or hold Esc for 1.5 seconds. After 20 seconds the host's keys work again: he can skip it alone. His sound, music, subtitles, zoom, crosshair and HUD colours are his own settings.

## Good to know

- The campaign and its saves are the host's, and only he gives the squad orders.
- **Strict orders** (launcher, **Squad** page, on unless you turn it off): the squad keeps the host's last order until he gives another. It works with the orders from the game's COMM panel and its keys; the order wheel isn't needed.
- Only a specialist squadmate (demolitions, electronics, repair) gets SPECIAL orders, and the host's own suit can't do tasks. When the host gives one to the guest's squadmate, a box at the top of the guest's view says what to do: walk to the target, then press K. It looks like the game's F9 box and is in English on every game.
- If the guest's suit is destroyed, he takes the next squadmate a few seconds later. With none left, he watches through the host's eyes.
- In a mission where the host has no squadmate (the trainings and the campaign's first mission, for example), the guest watches through the host's eyes. To play together from the start, the host picks a later mission in **START AT** (Play page).
- If the host dies, the mission is over for both of you, as in the game.
- The host's pause and photo mode freeze the game for both.
- While the host watches the briefing and its video doesn't play on the guest's screen, the guest reads the mission's text briefing in a small box at the top left. A long one scrolls by itself, and the box dims after 30 seconds; F1 folds it to its title line and back. For the old big box in the middle, set `TN_COOP_BRIEF_SMALL=0` before starting Uplink.
- After the mission the guest gets his own debriefing: status, time, objectives, and each squadmate's kills, assists and accuracy.
- **Run instead of Bound** (launcher, **In game**) works for both of you, each with his own setting. The guest's suit moves at its own pace, as in the game.

**Not there yet for the guest**:

- the drone and the A.S.F.;
- guided missiles.

## If something goes wrong

- **Your friend isn't in the list**: you must be Steam friends, neither of you set to Invisible, and he must have clicked HOST A GAME.
- **"Your friend is on Uplink 2.8 beta, you on Uplink 2.7"** (or the other way round): you must both run the same version. Both close Uplink and open it again so it updates; for a beta, both switch **Beta updates** on (Settings), or both off.
- **The guest keeps firing**: a gamepad trigger that doesn't go back to zero. Switch **Gamepad** off.
- **"This mission isn't in your game files"** (guest): the host plays a mission your game doesn't have (one he made, for example). You see the host's view on another map. Play a mission you both have.
- **"The game runs as administrator"** (launcher): the game was started as administrator, so the launcher can't follow it. Start the launcher as administrator too, or take the "Run as administrator" setting off the game.
- **The guest's view stutters**: a far link, or one that loses packets (Wi-Fi), shows on his screen. The player with the nearer, faster link should host.
- **Anything else**: both of you click **Report a bug** (Settings) and send the zips it puts on your desktops on [Discord](https://discord.gg/UqtEpuUZh3), with the mission and a few words on what happened. Each zip holds the logs and settings of Uplink and Terra Nova Plus; your Windows user name, your folders and Steam names are taken out of it (it says so inside).

<details>
<summary>Without the launcher (developers)</summary>

Both: Godot 4.7 (standard Windows version) next to the `.bat` files of this repo (`main`). Host: also 64-bit Python 3 with `pip install numpy psutil`, and Terra Nova Plus built from its [`coop-2.8-beta` branch](https://github.com/skw-1337/terra-nova-plus/tree/coop-2.8-beta) (`src\build.bat`), started with Display HD 848x480.

- Host: in Mission Outfitting, run `Coop online - host (prototype).bat`, wait for ONLINE · CONNECTABLE, then invite from the list at the top right.
- Guest: run `Coop online - join (prototype).bat`.

Logs: `%APPDATA%\Godot\app_userdata\Terra Nova Uplink\coop_logs`, and on the host `live\logs\coop_host_*.log`. The host's log also names the program (its exe, never the window's title) of a window that came over Uplink.
</details>
