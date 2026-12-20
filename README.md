# Terra Nova Uplink

*Terra Nova: Strike Force Centauri* (1996) redrawn in modern 3D, from your own copy of the game (GOG or Steam). No game files are included.

![The red planet](docs/red_planet.jpg)

- **Map viewer**: fly around every map of the game.
- **Live mode** (prototype): play the real game while Uplink redraws it live, cockpit included.
- **Online co-op** (prototype): two players in the same mission over Steam, see [COOP.md](COOP.md).

*Made with the help of Claude Code (an AI coding tool), mostly for reverse engineering the game and writing the code. Every change is tested in the real game before release.*

*Version française : [README.fr.md](README.fr.md)*

## Quick start

1. Download **Terra Nova Uplink.exe** from the [latest release](https://github.com/skw-1337/terra-nova-uplink/releases/latest).
2. Put it in an empty folder and run it. It finds your game, downloads the rest and keeps it up to date.
3. Click **PLAY** (live mode), **MAP VIEWER**, or **HOST A GAME** / **JOIN A FRIEND**.

Windows may warn about an unknown app (not signed): More info, then Run anyway.

**GOG:** Galaxy installs the game's old 1.08 build by default, and Uplink needs the newer one (the same as Steam's), which GOG offers as a beta: in GOG Galaxy, on the game's page, click **More** (the sliders button next to **Play**) > **Manage installation** > **Configure...** > **Beta channels**, pick **Beta** and let it update. Saves from the old build are in `cloud_saves\TN`: copy the `SAVE*.RES` files into `TNOVA` afterwards.

**Other copies:** PLAY and HOST A GAME start the game in the DOSBox Staging that comes with the Steam edition and GOG's Beta channel (the `_DOSBOX` folder), with their `TNOVA\__FF.EXE`. A copy installed from your own CD has its own DOSBox and exe, so for now it can't be used for those.

## Live mode

Same moment: the original game, Uplink, and Uplink with its old school filter (`\`).

![The game, Uplink and Uplink old school](docs/live_compare_base.jpg)

The game keeps running in DOSBox, so it's still the real game you play. A small bridge reads its state about 120 times a second and Uplink draws the same scene, with the game's own cockpit on top.

Click in the window to take the mouse: it looks around, the buttons fire and lock. `F` or `Pause` gives you the game's cursor (cockpit buttons, map); the free look key you set on the launcher's **Controls** page replaces `F` (an installation made before this version keeps `Y`). `\` switches to the old school look, `Shift+\` makes its pixels finer (`F12` / `Shift+F12` on an installation made before this version); both keys can be changed in the launcher (**In game**), which can also swap the crosshair for a dot or hide it. Every other key goes to the game, and so do the wheel and the extra mouse buttons you set on the **Controls** page. Close Uplink to stop.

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

- It's a prototype: Windows only, a few weapon effects aren't drawn yet, and the bridge writes into the game's memory for your controls, like [Terra Nova Plus](https://github.com/skw-1337/terra-nova-plus) does.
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
