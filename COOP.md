# Online co-op (prototype)

Two players, one mission, over Steam. The host plays the real game, the guest drives one of his squadmates from his own PC.

It's a prototype: expect bugs. Help, bugs, or looking for someone to play with: [Discord](https://discord.gg/UqtEpuUZh3).

## What you need

- Windows, Steam running, and each other in your Steam friends.
- Your own Terra Nova (GOG or Steam). On GOG, use its Beta branch: [see the README](README.md#quick-start). The host needs the English version (Steam's is).
- **[Terra Nova Uplink.exe](https://github.com/skw-1337/terra-nova-uplink/releases/latest)**: put it in an empty folder and run it. It downloads everything else and keeps it up to date. Windows may warn about an unknown app (not signed): More info, then Run anyway.

## Host

1. Click **HOST A GAME**. The game starts, then Uplink opens.
2. In the game, go to **Mission Outfitting** (the screen with the pilots). Or pick a mission in **Start at** first, then in the game: Load Game, `COOP Mission NN`.
3. Invite your friend from the list at the top right of Uplink.
4. When he has pressed **READY**, click **Outfit Complete** in the game and play.

## Guest

1. Click **JOIN A FRIEND**.
2. Click **JOIN** next to your friend (he must have clicked HOST A GAME).
3. Click **TAKE THIS COLUMN** on a squadmate, pick your pilot, suit and weapons, then **READY**.
4. When the mission starts, click in the window to take the mouse.

| Key | Action |
|---|---|
| W / S / A / D | move |
| Shift + W / S / A / D | bound (a leap that way, again while held) |
| Mouse | look |
| Alt or middle button (hold) | look around without turning the suit |
| Left / right button | fire / lock a target |
| Space (hold) | jump jets |
| 1 - 4 | weapon |
| Tab | WEAPON / STATUS page |
| M | big map |
| F8 | objectives (as the game: 4 seconds, or F8 again) |
| F9 / F10 / F11 / F12 | map options: squad names, sensor ranges, weapon ranges, mission notes (or click them in the big map's box) |
| + / - | helmet zoom (numpad too) |
| F6 | next squadmate (or right-click a name in the COMM panel, mouse freed) |
| Enter | call the dropship |
| F | free the mouse (Y on an installation made before this version; the freelook key of **Game keys**) |
| I / G / B | infrared / full view / 360 view (his own, whatever the host uses) |

A gamepad works too: switch on **Gamepad for the guest** on the launcher's Co-op page.

Keys changed in the launcher's **Game keys** follow for the guest too: forward, back, the side steps, the turns, the jets and the weapon keys.

**Sound**: the guest hears the mission from where he stands: the game's sounds, his own weapons and jets, the radio voices with their subtitles, and the music. Briefing videos and launch cinematics play on both screens. His sound, music, subtitles, zoom, crosshair and HUD colours are his own settings.

**Not there yet for the guest**: the drone, the A.S.F. and guided missiles.

## If something goes wrong

- **Your friend isn't in the list**: you must be Steam friends, and he must have clicked HOST A GAME.
- **"Your friend is on Uplink 2.8 beta, you on Uplink 2.7"** (or the other way round): you must both run the same version. Both close Uplink and open it again so it updates; for a beta, both switch **Beta updates** on (Settings > Updates), or both off.
- **The guest keeps firing**: a gamepad trigger that doesn't go back to zero. Switch **Gamepad for the guest** off.
- **Anything else**: click **Report a bug** in the launcher and send the zip it puts on your desktop on [Discord](https://discord.gg/UqtEpuUZh3), with a few words on what happened. The zip holds the logs and settings of Uplink and Terra Nova Plus; your Windows user name, your folders and Steam names are taken out of it (it says so inside).

<details>
<summary>Without the launcher (developers)</summary>

Both: Godot 4.7 (standard Windows version) next to the `.bat` files of this repo (`main`). Host: also 64-bit Python 3 with `pip install numpy psutil`, and Terra Nova Plus built from its [`coop` branch](https://github.com/skw-1337/terra-nova-plus/tree/coop) (`src\build.bat`), started with Display HD 848x480.

- Host: in Mission Outfitting, run `Coop online - host (prototype).bat` and wait for ONLINE · CONNECTABLE.
- Guest: run `Coop online - join (prototype).bat`.

Logs: `%APPDATA%\Godot\app_userdata\Terra Nova Uplink\coop_logs`, and on the host `live\logs\coop_host_*.log`.
</details>
