# Terra Nova Uplink

[![CI](https://github.com/skw-1337/terra-nova-uplink/actions/workflows/stable.yml/badge.svg?branch=main)](https://github.com/skw-1337/terra-nova-uplink/actions/workflows/stable.yml)

*Terra Nova: Strike Force Centauri* (Looking Glass, 1996) redrawn in modern 3D while the real game keeps running underneath. It uses your own copy of the game (GOG or Steam). No game files are included.

![The red planet](docs/red_planet.jpg)

*Made with the help of Claude Code (an AI coding tool), mostly for reverse engineering the game and writing the code. Every change is tested in the real game before release.*

*Version française : [README.fr.md](README.fr.md)*

> **2.8 is out.** Graphics presets, an order wheel for the squad, an in-game menu, accessibility options, a built-in benchmark and a lot of co-op work. The launcher updates itself.
> [Full changelog](https://github.com/skw-1337/terra-nova-uplink/releases/tag/v2.8.0) · [2.8.1 (bugfixes, save backups)](https://github.com/skw-1337/terra-nova-uplink/releases/tag/v2.8.1) · [Pictures and roadmap](https://www.ttlg.com/forums/showthread.php?t=153557&p=2545417#post2545417)

## What it does

Three things, from one launcher:

- **Play** the campaign: the game runs in DOSBox and Uplink redraws it live, cockpit included.
- **Co-op** (experimental): a friend takes a seat in your squad, over Steam.
- **Map viewer**: fly around every map of the game without starting it.

## Features

What is new in 2.8 is marked `2.8`.

**Playing**

- The game's own cockpit, HUD and map over a modern 3D view, at your screen's resolution
- Mouse look, key remapping, second binds on the wheel and the extra mouse buttons
- Order wheel for the squad: hold a button, pick an order, choose who gets it `2.8`
- In-game menu on Esc: controls, graphics, options, accessibility `2.8`
- Gamepad support, with remapping `2.8`
- Photo mode `2.8`, screenshots, frame limit
- Built-in benchmark, mission demos and clips `2.8`
- Start at any mission you have reached, or any mission at all with the Cheats switch `2.8`

**Look**

- Graphics presets: Original, Classic+, Modern, Light, with a preview of every option `2.8`
- Old school look: the game's own pixels and palette, on one key
- Weapons redrawn from the game's own effects: beams, trails, impacts, explosions
- Light from shots, and scorch marks where they hit `2.8`
- Footprints, vehicle tracks, cloud shadows `2.8`
- Look down and see your own legs `2.8`
- Snow, rain, night missions, and each planet its own light

**Accessibility** `2.8`

- Colour-blind modes: protanopia, deuteranopia, tritanopia
- Subtitles for squad chatter, in three sizes

**Co-op** (experimental)

- Two players in the same mission over Steam: one hosts his campaign, the other joins
- Briefing videos and launch cinematics on both screens
- The guest gets the game's own cockpit, with his own sound, settings and aim `2.8`
- Not there yet for the guest: drone, A.S.F., guided missiles
- How it works and troubleshooting: [COOP.md](COOP.md)

**Launcher**

- One exe: it finds your game, installs everything else and keeps it up to date
- Checked downloads, roll back to the previous version, beta channel
- Music of your choice: Roland / GS, FM, the game's own, or AWE32 with your own ROM dump `2.8`

| | |
|---|---|
| ![The order wheel](https://raw.githubusercontent.com/skw-1337/terra-nova-uplink/50f474896101ede963dc8504391b153c3b66d44a/2.8/12_order_wheel.gif) | ![Shots, blasts and the marks they leave](https://raw.githubusercontent.com/skw-1337/terra-nova-uplink/50f474896101ede963dc8504391b153c3b66d44a/2.8/13_shots.gif) |
| ![The Graphics page of the launcher](https://raw.githubusercontent.com/skw-1337/terra-nova-uplink/50f474896101ede963dc8504391b153c3b66d44a/2.8/02_graphics_page.jpg) | ![The in-game menu on Esc](https://raw.githubusercontent.com/skw-1337/terra-nova-uplink/50f474896101ede963dc8504391b153c3b66d44a/2.8/07_esc_menu.jpg) |
| ![Co-op: the host's screen and his friend's](https://raw.githubusercontent.com/skw-1337/terra-nova-uplink/50f474896101ede963dc8504391b153c3b66d44a/2.8/09_coop.jpg) | ![The beta's invitation in the launcher](https://raw.githubusercontent.com/skw-1337/terra-nova-uplink/50f474896101ede963dc8504391b153c3b66d44a/2.8/01_invitation.jpg) |

## Quick start

1. Download **Terra Nova Uplink.exe** from the [latest release](https://github.com/skw-1337/terra-nova-uplink/releases/latest).
2. Put it in an empty folder and run it. It finds your game, downloads the rest and keeps it up to date.
3. Click **PLAY** (live mode), **MAP VIEWER**, or **HOST A GAME** / **JOIN A FRIEND**.

Windows may warn about an unknown app (not signed): More info, then Run anyway.

**GOG:** Galaxy installs the game's old 1.08 build by default, and Uplink needs the newer one (the same as Steam's), which GOG offers as a beta: in GOG Galaxy, on the game's page, click **More** (the sliders button next to **Play**) > **Manage installation** > **Configure...** > **Beta channels**, pick **Beta** and let it update. Saves from the old build are in `cloud_saves\TN`: copy the `SAVE*.RES` files into `TNOVA` afterwards.

**A copy from your own CD (new in 2.8.0):** PLAY and HOST A GAME need the layout of the Steam edition (with DOSBox Staging in `_DOSBOX`). For a game installed from your own CD, **Set up a CD copy** (on the card PLAY shows, or under **Change**) can prepare one in a new folder from your files. You need your CD or an image of it, [DOSBox Staging](https://www.dosbox-staging.org/download/windows/) 0.82 or later, and, for the English 1.08 CD, the [1.09 patch](https://www.patches-scrolls.de/patch/4169/7/). It downloads nothing and changes none of your files.

## Live mode

Same moment: the original game, Uplink, and Uplink with its old school filter (`\`).

![The game, Uplink and Uplink old school](docs/live_compare_base.jpg)

The game keeps running in DOSBox, so it's still the real game you play. A small bridge reads its state about 120 times a second and Uplink draws the same scene, with the game's own cockpit on top.

Click in the window to take the mouse: it looks around, the buttons fire and lock. `F` or `Pause` gives you the game's cursor (cockpit buttons, map); the free look key you set on the launcher's **Controls** page replaces `F` (an installation made before this version keeps `Y`). `\` switches to the old school look, `Shift+\` makes its pixels finer (`F12` / `Shift+F12` on an installation made before this version); both keys can be changed in the launcher (**Display**), which can also swap the crosshair for a dot or hide it. Every other key goes to the game, and so do the wheel and the extra mouse buttons you set on the **Controls** page. Close Uplink to stop.

## Gallery

| | |
|---|---|
| ![Moon base, Earth in the sky](docs/moon_base_earth.jpg) | ![Snowy valley](docs/snow_valley.jpg) |
| ![Red desert canyon](docs/red_canyon.jpg) | ![Desert base](docs/desert_base.jpg) |
| ![Ice base](docs/ice_base.jpg) | ![Green planet base](docs/green_base.jpg) |
| ![Lake and islands](docs/golden_lake.jpg) | ![Night](docs/night_base.jpg) |
| ![Green valley](docs/green_valley.jpg) | ![Storm and rain](docs/storm_rain.jpg) |
| ![Biped mech](docs/biped_mech.jpg) | ![Power suit](docs/power_suit.jpg) |

## Map viewer

All 37 campaign missions, training, the two cut missions, the mission generator maps and the demos, with the game's own ground, 3D models, soldiers, forests and skies. The last entry of the list is a gallery of all 119 3D models.

| Key | Action |
|---|---|
| Right mouse button + mouse | look around |
| WASD / ZQSD | move |
| Space / Ctrl | up / down |
| Shift / mouse wheel | faster / speed |
| Tab | mission list |
| F2 / F3 / F4 | labels / mission markers / trees |

Fun find: there are Easter Island heads hidden on the red planet in *Operation Pigpen*.

## Good to know

- Windows only. Co-op is experimental. The bridge writes into the game's memory for your controls, like [Terra Nova Plus](https://github.com/skw-1337/terra-nova-plus) does.
- HD cutscenes: `tools/upscale_movies.py` upscales the game's videos once on your PC (needs ffmpeg, Real-ESRGAN and RIFE).
- For modders: [technical notes](docs/formats.md).

<details>
<summary>Manual install (without the launcher)</summary>

Map viewer:
1. Get [Godot 4.7](https://godotengine.org/download/windows/) (standard version) and unzip it.
2. Download this repo (**Code** → **Download ZIP**), unzip it and double-click **`Map viewer.bat`**. If the game isn't found, Uplink asks for its folder.

Live mode, also:
1. Install 64-bit [Python 3](https://www.python.org/downloads/), then run `pip install numpy psutil`.
2. Start the game with [Terra Nova Plus](https://github.com/skw-1337/terra-nova-plus), Display **HD 848x480**.
3. Double-click **`Live (prototype).bat`**. It finds the mission in progress and opens Uplink on it.
</details>

## Legal

Fan project, not affiliated with the game's rights holders or with the Godot Foundation. Made with [Godot](https://godotengine.org). You need your own copy of the game. Code under the [MIT License](LICENSE).
