# Terra Nova Uplink: terrain, water, mission entities, named script zones, free camera.
extends Node3D

const TNData = preload("res://scripts/tn_data.gd")
const EditorSandbox = preload("res://scripts/editor_sandbox.gd")
const Terrain = preload("res://scripts/terrain.gd")
const TNObjects = preload("res://scripts/tn_objects.gd")
const SuitGait = preload("res://scripts/suit_gait.gd")
const GROUND = preload("res://terrain.gdshader")
const LIMB = preload("res://limb.gdshader")
const OLDSCHOOL = preload("res://oldschool.gdshader")
const SPRITE_SHADOW = preload("res://sprite_shadow.gdshader")
const WAYPOINT = preload("res://waypoint.gdshader")
const INFRARED = preload("res://infrared.gdshader")
const SUBVIEW = preload("res://subview.gdshader")
const SMOKE = preload("res://smoke.gdshader")
const PUFF = preload("res://puff.gdshader")
const ANIM = preload("res://anim.gdshader")
const ANIM_SOFT = preload("res://anim_soft.gdshader")
const DUST = preload("res://dust.gdshader")
const HAZE = preload("res://haze.gdshader")
const BEAM = preload("res://beam.gdshader")
const WATER = preload("res://water.gdshader")
const UplinkMenu = preload("res://scripts/uplink_menu.gd")   # (the water's ripples by graphics preset)
const SPRITE = preload("res://sprite.gdshader")
const SNOW = preload("res://snow.gdshader")
const SKY_SHADER = preload("res://sky.gdshader")
const SKY_DISTANCE := 2400.0             # sky sprites: far away, following the camera
const SKY_ITEM = preload("res://sky_item.gdshader")
const DEFAULT_SUN := Vector3(-52, -35, 0)
const SMOKE_WIDTH := 1.4                # world width of a smoke column
const FUMEE_COLUMN := false             # the "Fumee" objects (4/61) as a looping smoke column (not the game's: it
                                        # deletes them at load, see tn_objects.gd SMOKE_TYPE); the owner's choice
const POSES_FILE := "res://data/soldier_poses.json"   # real poses read from the running game
# Standing pose computed by the game for a Hog scout (suit 4), read in a RAM snapshot:
# joints (right, up, forward) in world units, ground at 0. Other suits get the same joint
# directions with their own bone lengths (sprite pixel length / 256 x the game's size factor, _part_scale).
const TEMPLATE_POSE := [Vector3(-0.0378, 0.0, 0.0329), Vector3(0.0378, 0.0, 0.0329),
		Vector3(-0.0279, 0.0422, -0.0169), Vector3(0.0279, 0.0422, -0.0169),
		Vector3(-0.0203, 0.1445, 0.0034), Vector3(0.0388, 0.1445, 0.0035),
		Vector3(-0.0312, 0.2494, 0.0), Vector3(0.0312, 0.2494, -0.0), Vector3(0.0, 0.2494, 0.0),
		Vector3(0.0, 0.4043, 0.0), Vector3(-0.0689, 0.3826, 0.0117), Vector3(0.0874, 0.3826, 0.012),
		Vector3(-0.0695, 0.322, 0.061), Vector3(0.0932, 0.3227, 0.0609),
		Vector3(-0.0714, 0.3061, 0.1374), Vector3(0.111, 0.3112, 0.136)]
const TEMPLATE_SUIT := 4
# A soldier's size (0x27F00C, 0x2817B0): v = 6 + (r1 + r2 + r3) / 4 (r: 0..15, mean 11.25), 11 for the clones (suits 6-8);
# the squad's from a table by character. d = v + the suit's offset - 8: legs (thigh, shin) x (1 + d / 64), arms and
# torso x (1 + d / 128), feet as they are. Standing, the game's legs reach 0.9 x thigh + shin (its field +0x2ED).
const SIZE_OFFSET := {4: 10, 2: 5, 5: 5, 3: 2, 1: -2}
const SIZE_MEAN := 11.25
const SIZE_CLONE := 11.0
const LEG_STAND := 0.9
const CFG := "user://viewer.cfg"

var data = TNData.new()
var objects = TNObjects.new()
var objects_ok := false
var pal := PackedColorArray()   # 256-color palette of the current planet
var pal_key := ""
var pal_first := 17           # the old school's first palette colour (1 on a planet whose ground uses colours 1-16)
var world: Node3D
var camera: Camera3D
var ui: CanvasLayer
var oldschool_rect: ColorRect      # live mode, "old school": the game's pixels and palette over the 3D view (F12)
var ir_rect: ColorRect            # live mode: the game's infrared view (its orange ramp), under the HUD
var ir_on := false
# The HUD's side views (live mode): the selected squadmate's camera (bottom left, button VUE) and the probe's (right),
# drawn here by Godot over the game's own small views (panels 1 = squadmate, 2 = target camera, 3 = probe, 4 = the
# player's own view in the probe's panel while the probe's is in the HUD, 5 to 7 = the 360 view's left, back and
# right cameras, 8 = the player's own view in the map's panel while the map is in the HUD).
const SUB_RECTS := {1: true, 2: true, 3: true, 4: true, 5: true, 6: true, 7: true, 8: true}
const SUB_FOV_PROBE := 78.0      # the probe's: its compass labels (45 deg apart) seen at 340 of its 670 pixels (the
                                  # game's code says 84.55 at zoom 1, as SUB_FOV: kept until a live check settles it)
const PROBE_TILT := 0.3
const SUB_BAR := 16                # the drone's panel: its button bar, the bottom rows of its frame (not under the view)
const SUB_FOV := 84.55            # horizontal, degrees: the game's panel cameras at zoom 1, 2 atan(1 / 1.1) (its
                                  # projection multiplies the zoom by 1.1, 0x29e7b3), over their whole canvas
const SUB_FOV_SELF := 84.55       # the player's own view in a panel (4, 8): the game's own field (its compass
                                  # labels there: S seen 37 deg aside at 140 of the panel's 170 half pixels)
const SUB_FOV_AROUND := 84.55     # the 360 view's cameras (5 to 7): the player's own field too (a squadmate followed
                                  # across each panel while the player turns on the spot: 83 to 85 degrees)
const SUB_EASE := 0.2             # side view cameras: share of the way to the new reading (~120 a second)
const SUB_HIDE_LAYER := 1 << 19   # the unit carrying a side view's camera: hidden from that view only
const SUB_HIDE_MATE := 1 << 15    # ... the squadmate's view's and the drone's have a layer each: the target camera on a
const SUB_HIDE_DRONE := 1 << 14   # drone whose view was in its own panel showed nothing (it was hidden from every side view)
const PLAYER_LAYER := 1 << 18     # the player's own body: seen only in the side views (the main view is its eyes)
const FX_LAYER := 1 << 1          # shots and effects: seen by every view, left alone by the ground's burn marks (decals)
const DEEP_LAYER := 1 << 17       # models on the map's darkest light level: lit by sun_half, not by the sun (_apply_deep)
const NO_HAZE_LAYER := 1 << 16    # a camera without it sees no haze (tn_haze.gdshaderinc: the co-op maps high above)
var live_ents := {}               # coop guest's map: the last live entities (index -> class, type, active, x, y, z, h),
                                  # but the shots and effects (classes 5 and 6: _live_units)
var live_player := -1             # the entity whose body is hidden (the view's own suit)
var live_player_node: Node3D        # its node (an extra, or one of the mission's units); read it through _player_node
var sub_views := {}               # panel -> {"vp", "cam", "rect", "seen", "node"}
# The target camera (panel 2) turned every frame towards the target as it is drawn (on unless TN_TCAM_AIM=0): the
# bridge aims it at the target's place in the game's table, once a packet, while the target is drawn eased a little
# behind and the packets do not come in step with the frames: through a field of a few degrees the target shook in
# the panel (owner, 12/12/2026). The locked target comes after the packet's records (the bridge's 'SUBV')
var tcam_aim := OS.get_environment("TN_TCAM_AIM") != "0"
# ... and its place glides every frame from where it is drawn to each new one the bridge sends, over the time they
# come apart (as the units, UNIT_GAP). Set once a packet, a fifth of the way each time (SUB_EASE), it moved by steps
# 60 to 70 times a second while its aim turned every frame: the target held still and all around it shook (owner,
# 13/12/2026: "the view trembles in the small target camera, also in the air"). TN_TCAM_GLIDE=0: as before
var tcam_glide := OS.get_environment("TN_TCAM_GLIDE") != "0"
var sub_black_any := OS.get_environment("TN_SUBVIEW_BLACK") == "1"
var sub_lock := 0
var sub_layer: CanvasLayer
var oldschool_key := ""
var panel: PanelContainer
var list: ItemList
var info: Label
var status: Label
var path_edit: LineEdit
var missions := []
var labels_on := true
var zones_on := true
var veg_on := true
var zone_nodes := {}             # zone number -> its post (the mission editor moves them)
var editor: Node                 # the mission editor (map viewer, F6)
var yaw := 0.0
var pitch := -0.45
var speed := 30.0
var look := false
var current := {}
var load_pending := ""                     # the mission file _load is on its way to ("" none): asked twice, loaded once
var env: Environment
var sun: DirectionalLight3D
var sky_root: Node3D
var mats := {}
# --live: the camera follows the running game (sent by live/live_bridge.py over UDP, port 47821:
# x, y, z in game units, camera heading and pitch in radians, horizontal field of view in degrees)
var LIVE_PORT := 47821                         # --live-port N (coop: the guest's window)
const LIVE_RING := 1 << 22     # what the bridge says while a picture lasts (a mission's start, a full PC). With the engine's
                               # own 64 KB it got full: each packet dropped is a warning in the log, slower than the next
                               # ones come, and the first picture lasted over a minute (23/12/2026)
const MINE_TYPE := 47          # class 4: the mine, pitched with the ground as a vehicle (0x29b3ac)
# half the length of each vehicle type's model (RESTNOBJ 1372 headers), when a node has no model to read it from
const VEHICLE_HALF := [1.1730, 0.9594, 1.0267, 1.7062, 0.7459, 1.1133, 1.1266, 2.7452, 1.2472, 4.6339, 0.9448, 0.7686]
const GAME_Z := 0.12          # shots, smoke, flying lift: this much below the game's heights (units are drawn with
								# the game's own offset by class and type: TNObjects.draw_offset)
var live := false
var udp: PacketPeerUDP
var live_seen := 0
var live_units_seen := 0          # entity packets applied since the game came back to its 3D (_start_ready)
var live_shot := ""
var live_shot_frame := 60
var live_nodes := []          # one node per mission entity, in file order
var live_off := -1            # game entity table index of the first mission entity
var mission_tag := ""         # the mission's file (the pirates' arms in the map viewer, _pirate_arms)
var draw_distance := OS.get_environment("TN_DRAW_DISTANCE") == "1"   # live: hide what the game does not draw
var live_drawn := PackedByteArray()  # the bridge's DRAW bits (entity index), empty: none received
var live_sizes := {}          # game entity index -> its soldier's bone lengths (the bridge's SLEN, _live_size)
var live_gaits := {}          # game entity index -> its soldier's walk in the game (the bridge's GAIT, _gait_game)
var live_gaits_new := false
var live_lod := 272.0         # a unit's height in the game's pixels at 1 unit (the bridge's GAIT; TN+ HD 848 x 480: 272)
var live_refs := {}           # live: game index -> [handedness, the 5 chains' limb reference vectors (right, up, fwd)]
var live_alarm := false       # the mission's alarm (the bridge, [0x371174] of the English exe): type-57 lamps lit
var live_extra := {}          # game entity index -> node, for units not in the mission file (squadmates...)
var live_fx := {}             # game entity index -> glowing sprite: shots (class 5) and their sparks (class 6)
var live_piles := {}          # game entity index -> pile of armour pieces of a burst suit (6/33)
var fx_mats := {}
var puffs := []               # live smoke puffs: [node, start msec]; type 6/29 (jetpack exhaust, laser trail)
var puff_mat: ShaderMaterial
var puff_mesh: QuadMesh
var veg_cells := {}           # vegetation cell (cx * 128 + cy) -> [[multimesh, instance]]: what to hide when it goes
var veg_values := PackedByteArray()
var scorch_prev := PackedByteArray()
var ground_mats := []        # ground materials of the map, for the sky they mirror (the water's too)
var water_mats := []         # the water's (water.gdshader): plain in the infrared view
# Uplink's ripples on the old school water (water.gdshader ripples): none in the Original graphics preset, as the game
# of 1996 (uplink_menu.gd ripples_for); given to each water material (_water_mat), changed by the menu (set_water_ripples)
var water_ripples := UplinkMenu.ripples_at_start()
var sky_clouds: Texture2D
var sky_haze_lut: ImageTexture = null    # the sky's haze rows (SKY 150) as colours: 256 indices x 16 levels
var sky_haze_idx: ImageTexture = null    # the same as palette indices (R8)
var cur_ir := {}                         # the planet's IR tables (TNData.ir_palettes)
var fx_ir := true                        # the effects in infrared through those tables (tests: false = as before, the fitted ramp)
var ir_smoke := Color(0, 0, 0, 0)        # what the game's smoke discs lift the picture towards in infrared (_ir_colours); a 0: unknown
var sky_haze := Color(0.7, 0.76, 0.84)
var sky_light := Color(0.91, 0.94, 0.97)     # the lightest cloud colour (the horizon)
var sun_to := Vector3(0, 0.7, 0.7)           # towards the sun (the map's light direction)
# --hud: the game's own screen (cockpit, HUD) over the view, its 3D window transparent (port 47823: 'PAL' palette +
# 3D window, then one 'HUZ' packet: the 320 x 400 screen as (palette index, alpha), deflated); the camera is then
# off-centre like the game's, whose view looks at the middle of its 3D window (_view_row)
const HUD_PORT := 47823
const LIVE_LIGHT := 0.73       # sun in live mode, and the sky's share of the ambient light: the game's ground is
const SUIT_SQUASH := 1.0       # suits: height of the joints (0.75 was measured while the live view was zoomed in)
const LIVE_AMBIENT := 0.28     # darker (measured on the same view against the running game)
# live mode: the game's haze (0x2B4E8C), one curve for every planet: level 0 up to 20 units, then
# min(15, 16 (1 - exp(-(d - 20) / k))), k = the mission's haze radius (99 in most). Godot's depth fog
# pow(smoothstep(begin, end, d), 0.4) follows it within 0.01 with begin 20 + 16 k / 99, end 20 + 300 k / 99; its
# level 15 is not a wall (0.66-0.80 of the way to the haze colour in the SKY tables): LIVE_FOG_MAX
const LIVE_FOG_BEGIN := 36.0
const LIVE_FOG_END := 320.0
const LIVE_FOG_MAX := 0.72
const LIVE_FOG_CURVE := 0.4
const LIVE_SHADOW := 70.0       # live mode: the objects' shadows up to there (the ground casts none)
const LIVE_SATURATION := 1.4    # the 3D's colours (the sky and the water take it back: their "desat")
const LIVE_SKY := 1.0          # its sky as is (1.5 was brighter than the game once the bloom was off)
# live mode: each planet's ambiance over that look (its RESPLNTn file; a storm sky, SKY0S, changes its planet's):
# the fog's colour (the sky's haze mixed with a tint), the sun's colour (the ground's: the models take a white sun) and
# light, the sky's share of the ambient light, saturation, contrast, brightness; sparkle: snow crystals catching the
# light
const PLANET_LOOK := {
	"RESPLNT0.RES": {"tint": Color(0.78, 0.84, 0.92), "tint_mix": 0.0,        # temperate (its haze: the sky's own)
		"sun": Color(1.0, 0.94, 0.82), "light": 0.82, "ambient": 0.3, "sat": 1.45, "contrast": 1.03},
	"RESPLNT1.RES": {"tint": Color(0.80, 0.86, 0.95), "tint_mix": 0.0,        # ice (its fog: the sky's own pale green haze)
		"sun": Color(0.86, 0.93, 1.0), "light": 0.8, "ambient": 0.4, "sat": 1.2, "contrast": 1.08, "sparkle": 1.2},
	"RESPLNT2.RES": {"tint": Color(0.86, 0.62, 0.42), "tint_mix": 0.6,       # desert
		"sun": Color(1.0, 0.87, 0.68), "light": 0.95, "ambient": 0.24, "sat": 1.3, "contrast": 1.1},
	"RESPLNT3.RES": {"tint": Color(0.1, 0.12, 0.1), "tint_mix": 0.6,          # meteor:
		"sun": Color(0.82, 1.0, 0.84), "light": 0.62, "ambient": 0.2, "sat": 1.3, "contrast": 1.08},       # dark teal

	"RESPLNT4.RES": {"tint": Color(0.18, 0.24, 0.36), "tint_mix": 0.6,        # night
		"sun": Color(0.62, 0.74, 1.0), "light": 0.42, "ambient": 0.1, "sat": 1.0, "contrast": 1.12, "bright": 0.72},
	"SKY0S.RES": {"tint": Color(0.52, 0.56, 0.6), "tint_mix": 0.55,          # storm
		"sun": Color(0.82, 0.86, 0.92), "light": 0.5, "ambient": 0.36, "sat": 1.15, "contrast": 0.98},
}
var hud := false
var hud_udp: PacketPeerUDP
const HudPump = preload("res://scripts/hud_pump.gd")
var hud_pump: Node                              # what comes on it, taken between two pictures too
var hud_img: Image
var hud_tex: ImageTexture
var hud_pal_img: Image
var hud_pal: ImageTexture
var hud_rect: TextureRect
var hud_parts := {}
var hud_frame := -1
var hud_win := Rect2i()           # 3D window in the game's 320 x 400 screen
# Uplink's own colours on the game's cockpit, as on the co-op guest's (coop_hud.gd): the energy bar's leds and its "E"
# in orange where the game has its green ramp (palette 0x83 to 0x8B), and the whole parts of the armour indicator
# (the game's green, 0x84) in light blue; its damaged parts keep the game's yellow and red. Only inside those two
# places, which the bridge tells with the palette (their rectangles on the game's screen, live_bridge.py hud_places):
# nothing else that is green changes. TN_HUD_COLOURS=0: the game's colours.
var hud_colours := OS.get_environment("TN_HUD_COLOURS") != "0"
var hud_places := PackedByteArray()
# --play: keyboard and mouse go to the game through the bridge (port 47824): keys as PC scancodes of their physical
# position ('K'), mouse moves ('M', the bridge turns them into the look), left / right buttons ('B'). A click in the
# window captures the mouse; Pause gives it back (also when the window loses the focus).
var PLAY_PORT := 47824                         # --play-port N
var play := false
var play_udp: PacketPeerUDP
var play_dx := 0.0
# coop guest's window (--coop-hud / --coop-guest): free look, the middle button or Alt held: the mouse turns only
# his camera (up to 120 degrees aside, 60 up / down), his suit and aim stay; let go: the view comes back
var guest_win := false
var demo_player: Node = null           # a demo watched as a film (demo_player.gd), with TN_TAPE_PLAY only
var demo_bench: Node = null            # demos and the benchmark (demo_bench.gd), with TN_DEMO only
var uplink_menu: Node = null           # Uplink's own menu over a live window (uplink_menu.gd)
var pad_map: Node = null               # the gamepad's bindings and sticks (pad_map.gd)
var lobby_was_open := false
var free_look := false
var look_off := Vector2.ZERO
var view_drift: RefCounted = preload("res://scripts/view_drift.gd").new()   # the view at rest: logs only (view_drift.gd)
var play_dy := 0.0
# the sub-count rest of play_dx / play_dy dropped once nothing added to it for REST_DROP_MS (14/12/2026: kept for good,
# a later one-count jitter of a still mouse sent it as a turn that stayed). TN_VIEW_REST_DROP=0: kept, as before
const REST_DROP_MS := 250
var rest_drop := OS.get_environment("TN_VIEW_REST_DROP") != "0"
var play_rest_at := Vector2.ZERO                   # the rest as last seen...
var play_rest_t := 0                               # ... since when (ms)
var mouse_sens := maxf(0.1, OS.get_environment("TN_MOUSE_SENS").to_float()) if OS.get_environment("TN_MOUSE_SENS") != "" else 1.0
var invert_y := OS.get_environment("TN_INVERT_Y") == "1"    # the launcher's settings (its environment)
var play_held := {}
var play_started := false        # the first click in the window only takes the mouse
var take_click := false           # ... its left button still down (its release is not sent either: "CLICK TO TAKE THE
                                  # MOUSE AND PLAY" never fires, 13/12/2026)
# live mode without coop: "Host online" (top left, while the mouse is free) turns this game into an online coop host,
# as Coop online - host.bat does: coop_net.gd opens the Steam lobby, the bridge ('HOST') starts its coop module
# (only with TN_COOP set: it needs the TN+ coop build, which the solo game does not run; the Coop launcher hosts with
# --coop-host itself)
var host_btn: Button
var versus_btn: Button           # "1v1 (versus)": the same, the guest drives a suit of the other side (experimental)
# the game's own screen when it is not in its 3D (menus, death screen, briefing, video, pause): the bridge captures
# the DOSBox window and sends it (see live_bridge.py menu_loop); shown over everything, the mouse goes to the game
var menu_mode := false
var menu_rect: TextureRect
var menu_bg: ColorRect            # black behind it, where it does not fill the window
var menus43 := OS.get_environment("TN_MENUS43") == "1"   # the launcher: the game's screens come whole (see _menu_box)
var hd_movie: VideoStreamPlayer               # a cutscene in HD (movies_hd\, made by tools/upscale_movies.py on the
var hd_movie_box: AspectRatioContainer        # player's own files) over the game's own, while the game plays it
var hd_movie_name := ""
var menu_tex: ImageTexture
var menu_img: Image                # the game's screen as received (zones of it are updated)
var menu_cursor: Image             # the game's arrow, shown as the mouse cursor on its screens (no lag)
var menu_cursor_hot := Vector2i.ZERO
var menu_cursor_own := false       # the bridge hides the game's arrow: ours is shown
var menu_frame := Vector2i(640, 480)  # the game's mouse range on that screen
var menu_parts := {}
var menu_img_n := -1
var play_cursor := Vector2i(-1, -1)
var play_cursor_sent := Vector2i(-1, -1)
# the game's cursor in its 3D while the mouse is free: the bridge empties the game's own and sends its picture ('CUR'
# with its first bit set), shown here as the mouse cursor itself (_play_cursor)
var play_cur_img: Image
var play_cur_hot := Vector2i.ZERO
var play_cur_n := 0               # (one more with each new picture)
var play_cur_t := -100000         # when the bridge last sent it (msec)
var play_cur_set := ""            # the one set as the mouse cursor now ("": not ours)
var play_free := -1               # what the bridge was told last ('F'), and when
var play_free_t := 0
# The crosshair of the look mode is the game's own cursor, which the bridge keeps on the view's centre (_cross_pixel:
# row 144 of the game's screen in the cockpit view). The player can have a dot instead, or nothing (the launcher:
# TN_CROSSHAIR = dot / none): the
# bridge is then asked to empty the game's cursor in the look mode too (as for the free cursor), and the dot is
# drawn here.
var crosshair := OS.get_environment("TN_CROSSHAIR").to_lower()
var cross_dot: TextureRect
# The right button held, the mouse free. On a map the game then keeps its cursor where the button went down: it reads
# how far the mouse goes from there, scrolls the map by that much and puts the cursor back. Positions sent as the
# cursor's ('P') made the map race away: while the button is held the mouse's moves are sent as moves ('R'), and the
# bridge says when the game holds its cursor ('PIN'). From then on, as in the game, the mouse is taken (no edge of the
# window stops the hand), the cursor stays where the button went down (the game's picture of it, drawn here:
# drag_cur) and the mouse comes back there when the button is let go. Anywhere else (the 3D view) the cursor goes on
# following the mouse.
var play_hold := false              # the right button is down, the mouse free
var play_drag := false              # ... and the game holds its cursor
var drag_cur: TextureRect
var play_drag_at := Vector2i.ZERO   # where the button went down, on the game's screen
var play_drag_win := Vector2.ZERO   # ... and in the window
var play_drag_acc := Vector2.ZERO   # moves not sent yet (game pixels)
const SCANCODES := {
	KEY_ESCAPE: 0x01, KEY_1: 0x02, KEY_2: 0x03, KEY_3: 0x04, KEY_4: 0x05, KEY_5: 0x06, KEY_6: 0x07, KEY_7: 0x08,
	KEY_8: 0x09, KEY_9: 0x0A, KEY_0: 0x0B, KEY_MINUS: 0x0C, KEY_EQUAL: 0x0D, KEY_BACKSPACE: 0x0E, KEY_TAB: 0x0F,
	KEY_Q: 0x10, KEY_W: 0x11, KEY_E: 0x12, KEY_R: 0x13, KEY_T: 0x14, KEY_Y: 0x15, KEY_U: 0x16, KEY_I: 0x17,
	KEY_O: 0x18, KEY_P: 0x19, KEY_BRACKETLEFT: 0x1A, KEY_BRACKETRIGHT: 0x1B, KEY_ENTER: 0x1C, KEY_A: 0x1E,
	KEY_S: 0x1F, KEY_D: 0x20, KEY_F: 0x21, KEY_G: 0x22, KEY_H: 0x23, KEY_J: 0x24, KEY_K: 0x25, KEY_L: 0x26,
	KEY_SEMICOLON: 0x27, KEY_APOSTROPHE: 0x28, KEY_QUOTELEFT: 0x29, KEY_BACKSLASH: 0x2B, KEY_Z: 0x2C, KEY_X: 0x2D,
	KEY_C: 0x2E, KEY_V: 0x2F, KEY_B: 0x30, KEY_N: 0x31, KEY_M: 0x32, KEY_COMMA: 0x33, KEY_PERIOD: 0x34,
	KEY_SLASH: 0x35, KEY_KP_MULTIPLY: 0x37, KEY_SPACE: 0x39, KEY_CAPSLOCK: 0x3A, KEY_F1: 0x3B, KEY_F2: 0x3C,
	KEY_F3: 0x3D, KEY_F4: 0x3E, KEY_F5: 0x3F, KEY_F6: 0x40, KEY_F7: 0x41, KEY_F8: 0x42, KEY_F9: 0x43, KEY_F10: 0x44,
	KEY_NUMLOCK: 0x45, KEY_SCROLLLOCK: 0x46, KEY_KP_7: 0x47, KEY_KP_8: 0x48, KEY_KP_9: 0x49, KEY_KP_SUBTRACT: 0x4A,
	KEY_KP_4: 0x4B, KEY_KP_5: 0x4C, KEY_KP_6: 0x4D, KEY_KP_ADD: 0x4E, KEY_KP_1: 0x4F, KEY_KP_2: 0x50, KEY_KP_3: 0x51,
	KEY_KP_0: 0x52, KEY_KP_PERIOD: 0x53, KEY_SECTION: 0x56, KEY_F11: 0x57, KEY_F12: 0x58,
	KEY_KP_ENTER: 0xE01C, KEY_KP_DIVIDE: 0xE035, KEY_HOME: 0xE047, KEY_UP: 0xE048, KEY_PAGEUP: 0xE049,
	KEY_LEFT: 0xE04B, KEY_RIGHT: 0xE04D, KEY_END: 0xE04F, KEY_DOWN: 0xE050, KEY_PAGEDOWN: 0xE051,
	KEY_INSERT: 0xE052, KEY_DELETE: 0xE053}


# Uplink's clock for all it animates by itself (the units' easing, puffs, flashes, the effects' pictures): the
# engine's, less the time spent with the scene frozen (the photo mode, _photo_set): on leaving, everything goes on
# from where it stood. The shaders' time is the same (tn_time, set each frame: the water's waves freeze too).
# Everything in this file that times something reads _ticks(), never the engine's clock: the two are apart by
# clock_lag after a photo mode. (The engine's own is read only here and by the photo mode.)
var clock_lag := 0                 # msec spent frozen so far
var clock_stop := -1               # the engine's msec when the scene froze (-1: it runs)
var scene_t := 0.0                 # the shaders' seconds (as their TIME: back to 0 every hour)
var weather_t := 0.0               # the snow's and the rain's own (they may go on falling over a frozen scene)


func _ticks() -> int:
	return (clock_stop if clock_stop >= 0 else Time.get_ticks_msec()) - clock_lag


func _ticks_usec() -> int:
	return (clock_stop * 1000 if clock_stop >= 0 else Time.get_ticks_usec()) - clock_lag * 1000


# The window's name. Uplink runs on Godot's editor build: there, Window.title (get_window().title = ...) writes
# " (DEBUG)" after whatever it is given, on the main window. Each mode names its window itself (the mission editor
# changes it while it is open) through set_window_title, which also gives the name straight to the display server
# (no suffix there), and again after a language change (the Window puts its own name back then).
const APP_TITLE := "Terra Nova Uplink"
var base_title := APP_TITLE
var window_title := APP_TITLE

func set_window_title(t: String) -> void:
	window_title = t
	get_window().title = t                     # (the Window's own copy, for anything that reads it)
	_apply_window_title()

func _apply_window_title() -> void:
	var w := get_window()
	if w.get_window_id() != DisplayServer.INVALID_WINDOW_ID:
		DisplayServer.window_set_title(window_title, w.get_window_id())

func _window_title(args: PackedStringArray) -> void:
	if OS.get_environment("TN_BENCH") != "" or OS.get_environment("TN_BENCH_FILM") != "":
		base_title = APP_TITLE + " - Benchmark"
	elif OS.get_environment("TN_DEMO") != "":
		base_title = APP_TITLE + " - Demo"
	elif "--coop-host" in args:
		base_title = APP_TITLE + " - Co-op (host)"
	elif "--coop-guest" in args or "--coop-hud" in args:
		base_title = APP_TITLE + " - Co-op"
	elif not "--live" in args:
		base_title = APP_TITLE + " - Map viewer"
	if OS.get_environment("TN_LAB") != "":
		base_title += " (lab)"
	set_window_title(base_title)
	_apply_window_title.call_deferred()        # (and once more after the first frame's setup, in case the Window redid it)


# Sprites and effects seen from high up lean back towards the eye (steep_face.gdshaderinc; TN_STEEP_SPRITES=0: off)
var steep_sprites := OS.get_environment("TN_STEEP_SPRITES") != "0"
# The camera rolled (the photo mode's Q / E): the sky's haze bands and the water's mirror of the hills along the horizon,
# not the screen's rows (_sky_rows, water.gdshader tn_roll_fix; TN_ROLL_HORIZON=0: off)
var roll_horizon := OS.get_environment("TN_ROLL_HORIZON") != "0"


func _ready() -> void:
	RenderingServer.frame_pre_draw.connect(_sky_rows)
	RenderingServer.global_shader_parameter_set("tn_steep_face", 1.0 if steep_sprites else 0.0)
	RenderingServer.global_shader_parameter_set("tn_roll_fix", 1.0 if roll_horizon else 0.0)
	_build_scene()
	_build_ui()
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	var given := OS.get_environment("TN_GAME_DIR").replace("\\", "/")   # the launcher (Uplink or Coop): its game
	var root := TNData.find_root(given if given != "" else cfg.get_value("game", "root", ""))
	var args := OS.get_cmdline_user_args()
	_window_title(args)
	_use_sandbox(root, args)
	if root == "" or not data.setup(root):
		_ask_path("Terra Nova folder not found. Paste the game folder (the one containing TNOVA):")
		return
	objects_ok = objects.setup(data.data_dir())
	_fill_list()
	if "--live" in args:
		live = true
		if "--native" in args:                          # the screen's own resolution: fullscreen on the main screen
			get_window().current_screen = DisplayServer.get_primary_screen()
			get_window().mode = Window.MODE_FULLSCREEN
		var fl := CanvasLayer.new()                     # frames per second, top right, over the game's HUD
		fl.layer = 20
		add_child(fl)
		fps_label = Label.new()
		fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		fps_label.offset_left = -110
		fps_label.offset_right = -8
		fps_label.offset_top = 6
		fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		fps_label.add_theme_font_size_override("font_size", 18)
		fps_label.add_theme_color_override("font_color", Color(1, 1, 0.4))
		fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
		fps_label.add_theme_constant_override("outline_size", 4)
		fl.add_child(fps_label)
		# the launcher's "In game" switches: the counter is off unless asked for (ticket #13), and a cap on the pictures
		# a second (the view ran as fast as the card goes: 240 a second for nothing on a fast one)
		fps_label.visible = OS.get_environment("TN_FPS") == "1" and OS.get_environment("TN_BENCH_FILM") == ""   # (the film benchmark shows its own figure: one counter, not two)
		var cap := int(OS.get_environment("TN_FPS_CAP"))
		if cap > 0:
			Engine.max_fps = clampi(cap, 20, 1000)
		_make_oldschool()
		var il := CanvasLayer.new()                     # the game's infrared view, under the old school mode and the HUD
		il.layer = -2
		add_child(il)
		ir_rect = ColorRect.new()
		ir_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		ir_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var im := ShaderMaterial.new()
		im.shader = INFRARED
		ir_rect.material = im
		ir_rect.visible = false
		il.add_child(ir_rect)
		# colours of the running game: its 3D is darker and more saturated than this viewer's look (fitted on the
		# same view, 3D pixels only: mean error 61 -> 16 / 255); the HUD on top is not affected
		# done on the lights (terrain, objects), not on the whole image: the sky and the water keep their light. The
		# ground's light is mostly the sky's ambient, which only its sky contribution scales (not its energy), and
		# the blurred sky reflection Godot adds to every surface: off
		sun.light_energy = LIVE_LIGHT
		# shadows: trees, objects, suits (the player's too, see _shadow_twin) cast them; the hills do not (their shade
		# is in the map's light levels, which the ground is drawn with). Sharper near the eye: 8192 atlas, splits at
		# 4, 14, 35 units
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = LIVE_SHADOW
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1 = 0.06
		sun.directional_shadow_split_2 = 0.2
		sun.directional_shadow_split_3 = 0.5
		sun.directional_shadow_blend_splits = true
		sun.shadow_blur = 0.6
		sun.shadow_opacity = 0.75
		sun.shadow_bias = 0.03
		sun.shadow_normal_bias = 1.0
		RenderingServer.directional_shadow_atlas_set_size(8192, true)
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
		env.ambient_light_sky_contribution = LIVE_AMBIENT
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.adjustment_enabled = true
		env.adjustment_saturation = LIVE_SATURATION
		# the game's view ends in its haze: depth fog (its colour is the planet's haze, set with the sky)
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = LIVE_FOG_BEGIN
		env.fog_depth_end = LIVE_FOG_END
		env.fog_density = LIVE_FOG_MAX
		env.fog_depth_curve = LIVE_FOG_CURVE
		env.fog_aerial_perspective = 0.0      # (its colour as is, as the game's haze rows and the shaders' haze)
		env.fog_sun_scatter = 0.0
		env.fog_sky_affect = 0.0
		var lpi := args.find("--live-port")
		if lpi >= 0 and lpi + 1 < args.size():
			LIVE_PORT = int(args[lpi + 1])
		var ppi := args.find("--play-port")
		if ppi >= 0 and ppi + 1 < args.size():
			PLAY_PORT = int(args[ppi + 1])
		udp = PacketPeerUDP.new()
		udp.bind(LIVE_PORT, "127.0.0.1", LIVE_RING)
		var ls := args.find("--shot")
		if ls >= 0 and ls + 1 < args.size():
			live_shot = args[ls + 1]
		var lf := args.find("--shot-frame")
		if lf >= 0 and lf + 1 < args.size():
			live_shot_frame = int(args[lf + 1])
	if not live:                              # the map viewer: old school too (F12), to see a map as in the game
		_make_oldschool()
	if live and ("--coop-host" in args or "--coop-guest" in args):   # coop over Steam (coop_net.gd)
		add_child(load("res://scripts/coop_net.gd").new())
	if live and ("--coop-hud" in args or "--coop-guest" in args):  # the coop guest's HUD (coop_hud.gd)
		add_child(load("res://scripts/coop_hud.gd").new())
		guest_win = true
		# his views come over the network, 40 a second at best and unevenly: his camera eased from one to the next (the
		# host's stays the game's: TN_SMOOTH); TN_SMOOTH=0 for none
		smooth = OS.get_environment("TN_SMOOTH") != "0"
	if live and "--hud" in args:
		_hud_setup()
	if live and "--play" in args:
		play = true
		play_udp = PacketPeerUDP.new()
		play_udp.set_dest_address("127.0.0.1", PLAY_PORT)
		if OS.get_environment("TN_COOP") != "" and not ("--coop-host" in args or "--coop-guest" in args or "--coop-hud" in args):
			var bl := CanvasLayer.new()
			bl.layer = 21                               # over the game's screens (menus)
			add_child(bl)
			host_btn = Button.new()
			host_btn.text = "Host online"
			host_btn.tooltip_text = "Online coop: a Steam friend drives a teammate (TN+ Coop build, Steam running)"
			host_btn.position = Vector2(12, 8)
			host_btn.focus_mode = Control.FOCUS_NONE        # keys stay the game's
			host_btn.add_theme_font_size_override("font_size", 16)
			host_btn.pressed.connect(_host_online)
			bl.add_child(host_btn)
			versus_btn = Button.new()
			versus_btn.text = "1v1 (versus)"
			versus_btn.tooltip_text = "Experimental: a Steam friend drives an enemy suit and fights you (pick a mission or a\n" + \
				"scenario with enemy suits, then start it)"
			versus_btn.position = Vector2(12, 44)
			versus_btn.focus_mode = Control.FOCUS_NONE
			versus_btn.add_theme_font_size_override("font_size", 16)
			versus_btn.pressed.connect(_host_online.bind(true))
			bl.add_child(versus_btn)
	if live and hud and play and live_shot == "":
		_boot_hold_begin()
	_extras()
	if live and play:                         # Uplink's own menu (Esc for a coop guest, F5 for the host) and the
		uplink_menu = load("res://scripts/uplink_menu.gd").new()   # first mission's keys line (uplink_menu.gd)
		add_child(uplink_menu)
	if live and guest_win:                    # coop guest: where the host's game is (host_state.gd)
		add_child(load("res://scripts/host_state.gd").new())
	if live and play:                         # the gamepad as the player set it (pad_map.gd): solo, host, guest
		pad_map = load("res://scripts/pad_map.gd").new()
		add_child(pad_map)
	if live:                                  # shots and sparks glow (only what is brighter than white: no bloom
		env.glow_enabled = true               # over the whole picture, it made it too bright)
		env.glow_intensity = 0.8
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.3          # (the explosions' own pictures, at most white, do not glow)
	if "--clean" in args or live:             # screenshots: no labels, zones, panel or help line
		labels_on = false
		zones_on = false
		panel.visible = false
		status.visible = false
	if not live and (OS.get_environment("TN_EDITOR") == "1" or "--editor" in args):
		editor = load("res://scripts/mission_editor.gd").new()   # the mission editor: an option, off unless asked for
		add_child(editor)
		status.text += "   F6 or the EDIT MISSION button: mission editor (%s)" % ("on a copy: the game is not changed"
			if data.sandbox != "" else "no copy of the game's data: nothing can be saved")
	if OS.get_environment("TN_LAB") != "" and not ("--coop-guest" in args or "--coop-hud" in args):
		add_child(load("res://scripts/lab.gd").new())   # live graphics lab (lab.gd): only with the lab shortcut
	if "--all" in args:                       # test: load every mission, then quit
		for k in missions.size():
			await _load(k)
		get_tree().quit()
		return
	var i := args.find("--mission")
	if i >= 0 and i + 1 < args.size():
		_load_by_label(args[i + 1])
	elif live:                                # the game in its menus: the small flat map until a mission starts
		_load_by_label("MISSFLAT.RES")          # ('MIS' then loads the real one; a whole map here was a slow start)
	else:
		list.select(4)
		_load(4)


# ------------------------------------------------------------------ scene
func _build_scene() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.5, 0.78)
	sm.sky_horizon_color = Color(0.72, 0.78, 0.86)
	sm.ground_horizon_color = Color(0.72, 0.78, 0.86)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = VIEW_AMBIENT
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.76, 0.84)
	env.fog_density = 0.0005
	env.fog_sky_affect = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_haze_globals()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = DEFAULT_SUN
	sun.light_energy = VIEW_LIGHT
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	add_child(sun)
	sun_half = DirectionalLight3D.new()            # (no shadows of its own: a second shadow map would halve the sun's)
	sun_half.light_cull_mask = DEEP_LAYER
	sun_half.visible = deep_shade
	add_child(sun_half)
	if deep_shade:
		sun.light_cull_mask = 0xFFFFF & ~DEEP_LAYER
	world = Node3D.new()
	add_child(world)
	sky_root = Node3D.new()
	add_child(sky_root)
	camera = Camera3D.new()
	camera.cull_mask = 0xFFFFF & ~PLAYER_LAYER       # the player's body: only in the HUD's side views
	camera.far = 3000.0
	camera.fov = 70.0
	add_child(camera)
	var terrain_mat := StandardMaterial3D.new()
	terrain_mat.vertex_color_use_as_albedo = true
	terrain_mat.vertex_color_is_srgb = true
	terrain_mat.roughness = 1.0
	mats["terrain"] = terrain_mat
	var water := ShaderMaterial.new()          # the sky mirrored on ripples (its clouds set with the sky)
	water.shader = WATER
	mats["water"] = water
	for key in ["friend", "enemy", "building", "decor", "tree", "rock", "zone"]:
		var m := StandardMaterial3D.new()
		m.roughness = 0.8
		m.albedo_color = {"friend": Color(0.25, 0.55, 1.0), "enemy": Color(0.95, 0.25, 0.2),
			"building": Color(0.72, 0.72, 0.78), "decor": Color(0.7, 0.55, 0.35),
			"tree": Color(0.16, 0.38, 0.14), "rock": Color(0.5, 0.48, 0.45),
			"zone": Color(1.0, 0.85, 0.15)}[key]
		if key == "zone":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.8, 0.1)
			m.emission_energy_multiplier = 0.6
		mats[key] = m


func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	panel = PanelContainer.new()
	panel.position = Vector2(10, 10)
	ui.add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	var title := Label.new()
	title.text = "Terra Nova Uplink"
	vb.add_child(title)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(360, 520)
	list.item_selected.connect(_load)
	vb.add_child(list)
	info = Label.new()
	info.custom_minimum_size = Vector2(360, 0)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(info)
	path_edit = LineEdit.new()
	path_edit.visible = false
	path_edit.text_submitted.connect(_on_path)
	vb.add_child(path_edit)
	status = Label.new()
	status.anchor_top = 1.0
	status.anchor_bottom = 1.0
	status.offset_left = 10
	status.offset_top = -34
	status.text = "Right mouse: look   WASD/ZQSD: move   Space/Ctrl: up/down   Shift: fast   Wheel: speed   Tab: panel   F2: labels   F3: script zones (yellow posts)   F4: vegetation"
	ui.add_child(status)


# The mission editor works on a copy of the game's DATA folder, never on the game (editor_sandbox.gd): with the
# editor on (map viewer), the copy is made or brought up to date here, before anything is read, and data_dir() is
# the copy's. The launcher gives its folder (TN_SANDBOX_DIR); without it, Uplink's user folder holds it. A game the
# launcher started on the copy (Play this mission: TN_SANDBOX_PLAY=1) is read from it too, as it is.
func _use_sandbox(root: String, args: PackedStringArray) -> void:
	data.sandbox = ""
	data.sandbox_info = {}
	if root == "":
		return
	var dir := OS.get_environment("TN_SANDBOX_DIR").replace("\\", "/").trim_suffix("/")
	if "--live" in args:
		if OS.get_environment("TN_SANDBOX_PLAY") == "1" and dir != "" and EditorSandbox.place_error(dir, root) == "" \
				and FileAccess.file_exists(EditorSandbox.data_of(dir).path_join("RESMISS.RES")):
			data.sandbox = dir
		return
	if not (OS.get_environment("TN_EDITOR") == "1" or "--editor" in args):
		return
	if dir == "":
		dir = EditorSandbox.default_dir(root)
	var e := EditorSandbox.place_error(dir, root)
	data.sandbox_info = {"error": e, "kept": [], "legacy": false} if e != "" else \
		EditorSandbox.prepare(dir, root.path_join("TNOVA/DATA"))
	if data.sandbox_info["error"] == "":
		data.sandbox = dir


func _ask_path(msg: String) -> void:
	info.text = msg
	path_edit.visible = true


func _on_path(t: String) -> void:
	var root := TNData.find_root(t.strip_edges().replace("\\", "/"))
	data.sandbox = ""                             # (the game's own: no editor is made from here)
	if root == "" or not data.setup(root):
		info.text = "Still not found: pick the folder that contains TNOVA."
		return
	var cfg := ConfigFile.new()
	cfg.set_value("game", "root", root)
	cfg.save(CFG)
	path_edit.visible = false
	objects_ok = objects.setup(data.data_dir())
	_fill_list()


func _fill_list() -> void:
	missions = data.mission_list()
	if objects_ok:
		missions.append({"label": "Gallery  all 3D models", "file": "", "gallery": true})
	list.clear()
	for m in missions:
		list.add_item(m["label"])
	info.text = "%d missions found in\n%s" % [missions.size(), data.root]
	var sb: Dictionary = data.sandbox_info
	if not sb.is_empty():                         # (the mission editor's copy)
		if data.sandbox != "":
			info.text += "\nMission editor: on your sandbox copy (the game is not changed)"
		else:
			info.text += "\nMission editor: no sandbox copy (%s): nothing can be saved" % str(sb.get("error", ""))
		if not sb.get("kept", []).is_empty():
			info.text += "\n" + "\n".join(sb["kept"])


func _load_by_label(t: String) -> void:
	for i in missions.size():
		if missions[i]["label"].contains(t) or missions[i]["file"].get_file().to_upper() == t.to_upper():
			list.select(i)
			_load(i)
			return


# ------------------------------------------------------------------ loading
func _load(index: int) -> void:
	if editor and not editor.allow_load(index):   # (unsaved changes in the mission editor: asked first)
		return
	var entry: Dictionary = missions[index]
	var f := String(entry["file"]).get_file().to_upper()
	if f != "" and f == load_pending:              # (the same mission already on its way: the co-op guest's lobby and
		return                                     # his map's follow both ask for it, coop_net.gd _follow_mission)
	load_pending = f
	info.text = "Loading %s..." % entry["label"]
	await get_tree().process_frame
	await get_tree().process_frame
	load_pending = ""                              # (the rest runs in one go)
	if entry.get("gallery", false):
		_load_gallery()
		return
	var t0 := _ticks()
	var mis: Dictionary = data.load_mission(entry["file"])
	if mis.is_empty():
		info.text = "Cannot read " + entry["file"]
		return
	var note := ""
	var map_path: String = data.resolve(entry["file"], mis["map"])
	if map_path == "":
		note = "\nMap %s is missing from the game: shown on the generator's flat terrain." % mis["map"]
		map_path = data.resolve(entry["file"], "FLAT.RES")
	var m: Dictionary = data.load_map(map_path, entry["file"])
	if m.is_empty():
		info.text = "Cannot read map " + map_path
		return
	for c in world.get_children():
		c.queue_free()
	var pl: Dictionary = m["planet_data"]
	ground_mats.clear()
	water_mats.clear()
	var det_mat: Material = mats["terrain"]
	var out_mat: Material = mats["terrain"]
	snow_pl = pl                          # (the game's snow on its tiles: _live_tiles)
	snow_tex = null
	snow_lit = null
	snow_idx = null
	snow_raw.clear()
	snow_px.clear()
	snow_mats.clear()
	if pl["ok"]:                          # real ground textures (else: average colors)
		det_mat = _ground_mat(pl, m["detail"], Vector2(0, 0), 1.0)
		snow_mats.append(det_mat)
		if not m["outer"].is_empty():
			out_mat = _ground_mat(pl, m["outer"], Vector2(-256, -256), 4.0)
			snow_mats.append(out_mat)
	Terrain.build(world, m["detail"], 1.0, Vector2(0, 0), Rect2i(), det_mat, PackedByteArray(), 0.0 if m["outer"].is_empty() else 3.0)
	if not m["outer"].is_empty():
		Terrain.build(world, m["outer"], 4.0, Vector2(-256, -256), Rect2i(64, 64, 128, 128), out_mat)
	# the hills cast no shadow: the map's light levels already hold them (the ground is drawn with them, see
	# terrain.gdshader), and the game shades no object behind a hill
	for gi in world.find_children("*", "GeometryInstance3D", true, false):
		if gi.material_override == det_mat or gi.material_override == out_mat:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if pl["ok"] and pl.get("water_mask") != null:    # the water, over its tiles (water.gdshader)
		var tint: Color = pl["water_tint"]
		if entry["file"].get_file().to_upper() == "MISS2.RES":
			tint = Color8(128, 128, 128)              # (the game's mission 2: a grey tint, 0x2A83BC)
		for gi in [[m["detail"], 1.0, Vector2(0, 0), Rect2i()], [m["outer"], 4.0, Vector2(-256, -256), Rect2i(64, 64, 128, 128)]]:
			var grid: Dictionary = gi[0]
			if grid.is_empty():
				continue
			var only := _water_cells(grid, pl["water"])
			if only.is_empty():
				continue
			Terrain.build(world, grid, gi[1], gi[2], gi[3], _water_mat(pl, grid, gi[2], gi[1], tint), only)
	pal = pl["palette"] if pl.has("palette") else data.full_palette(PackedByteArray())
	cur_ir = pl.get("ir", {})
	pal_first = 1 if pl.get("base_share", 0.0) > 0.05 else 17
	pal_key = m["planet"]
	haze_k = mis.get("haze_k", 99)
	mis_params = mis.get("params", {})
	cloud_base = Vector2.ZERO
	cloud_set = Vector2(-1.0, -1.0)
	if cloud_steady:                                     # (the last map's offsets and speed: not this one's)
		_sky_reset()
	_limb_light(m)
	sky_ref_y = TNData.height_at(m, _drop_zone(mis).x, _drop_zone(mis).y) + SKY_EYE
	far_ground = _mean_ground(m, pl)
	_set_sky(data.resolve(entry["file"], mis.get("sky", "")) if mis.get("sky", "") != "" else "", m["light"])
	map_dif = m.get("dif", DEFAULT_DIF)
	map_amb = m.get("amb", DEFAULT_AMB)
	# live: the models shaded as the game does (model.gdshader): the planet's light table, the map's light (res 82)
	objects.game_shade = {}
	if live and objects_ok and pl.get("shade_idx") != null and pal.size() >= 256:
		var pimg := Image.create(256, 1, false, Image.FORMAT_RGB8)
		for i in 256:
			pimg.set_pixel(i, 0, pal[i])
		objects.game_shade = {"shade_idx": pl["shade_idx"], "pal_tex": ImageTexture.create_from_image(pimg),
				"ir_lut": pl.get("ir_lut")}
	_ir_colours(pl)
	RenderingServer.global_shader_parameter_set("tn_model_light", Vector4(sun_to.x, sun_to.y, sun_to.z, 1.0))
	RenderingServer.global_shader_parameter_set("tn_model_shade", Vector4(map_amb, map_dif, 0.0, 0.0))
	if live:
		planet_look(m["planet"], mis.get("sky", ""))
	else:                                     # the map's own sun and ambient (res 82), against the pair the look was
		sun.light_energy = VIEW_LIGHT * map_dif / DEFAULT_DIF          # tuned on (36 maps of 55 have it)
		env.ambient_light_energy = VIEW_AMBIENT * map_amb / DEFAULT_AMB
		_ground_look(VIEW_LIGHT, VIEW_AMBIENT)
	var nveg := _add_vegetation(m)
	var counts := {}
	live_nodes.clear()
	live_player_node = null                   # (freed with the old world: never read as a freed instance, _player_node)
	live_off = -1
	live_alarm = false                        # (cleared by the game at each mission start)
	live_sizes.clear()
	live_gaits.clear()
	live_gaits_t.clear()
	far_eye_host = Vector3.INF                # (the last mission's host suit, _far_eye)
	live_drawn = PackedByteArray()            # (the last mission's DRAW bits)
	mission_tag = String(entry["file"]).get_file().to_upper()
	live_extra.clear()
	order_tris.clear()                        # (the move-there aim's models: _order_wall)
	live_fx.clear()
	live_piles.clear()
	own_piles.clear()                         # (Uplink's own bodies went with the old world: _own_piles)
	pile_wait.clear()
	piles_seen.clear()
	dead_suits.clear()                        # (the last mission's dead: they named the suit of piles here)
	scorch_prev = PackedByteArray()           # (the burns: on the new map's ground, _live_scorch)
	anims.clear()
	anim_seen.clear()
	anim_mats.clear()                         # (their pictures are in the mission's palette)
	anim_warm = null                          # (made again ahead, in this palette: _anims_warm)
	smoke_pending.clear()
	puffs.clear()                             # (their nodes went with the old world too: kept, every later frame
	puff_units.clear()                        # threw errors on freed nodes until Uplink crashed)
	for e in mis["entities"]:
		live_nodes.append(_add_object(m, e["cls"], e["sub"], e["x"], e["y"], e["heading"], e["group"], true, e["z"],
				e.get("team", 0), e.get("pitch", 0.0), e.get("state", 0)))
		live_nodes[-1].set_meta("mission", true)       # placed from the file: buildings stay on the ground
		counts[e["cls"]] = counts.get(e["cls"], 0) + 1
	zone_nodes.clear()
	for z in mis["zones"]:
		zone_nodes[int(z.get("index", zone_nodes.size()))] = _add_zone(m, z)
	current = {"map": m, "mission": mis, "entry": entry, "map_path": map_path}   # (map_path: the coop guest's map panel)
	if not live:                              # the map's own burnt points, drawn as the live ones (the bridge sends
		_live_scorch(_map_burns(m))             # them again in play, read from the game's memory)
	_sync_sun_half()
	_place_camera(m, mis)
	info.text = "%s\nmap %s (%s), %d objects, %d named zones, %d plants%s\nloaded in %.1f s" % [
		entry["label"], mis["map"], m["planet"], mis["entities"].size(), mis["zones"].size(), nveg, note,
		(_ticks() - t0) / 1000.0]
	print(info.text.replace("\n", " | "))
	var args := OS.get_cmdline_user_args()
	var s := args.find("--shot")
	if s >= 0 and s + 1 < args.size() and not live:
		_screenshot(args[s + 1])


# Vegetation generated like the engine does (see TNData.load_map). Each plant is a decor type whose
# sprite (or model) comes from RESTNOBJ: one MultiMesh per sprite.
func _add_vegetation(m: Dictionary) -> int:
	var vmap: PackedByteArray = m["veg_map"]
	var sets: Array = m["veg_sets"]
	if vmap.size() < 128 * 128:
		return 0
	var groups := {}                  # sprite / model ref (or stand-in shape name) -> Array[Transform3D]
	var n := 0
	for cx in 128:
		for cy in 128:
			var v := vmap[cx * 128 + cy]  # column by column
			if v == 0 or v > sets.size():
				continue
			for it in sets[v - 1]:
				var x: float = cx * 4.0 + it["ox"]
				var y: float = cy * 4.0 + it["oy"]
				var key := Vector2i(it["cls"], it["sub"])
				if not groups.has(key):
					groups[key] = []
				groups[key].append([Transform3D(Basis.IDENTITY, Vector3(x, TNData.height_at(m, x, y), y)), cx * 128 + cy])
				n += 1
	veg_cells.clear()
	veg_values = vmap.duplicate()
	for key in groups:                # key = (class, type)
		var mesh: Mesh = null
		var mat: Material = null
		var shadow: Material = null
		var ref: Vector2i = objects.ref_for(key.x, key.y) if objects_ok else Vector2i.ZERO
		if OS.has_environment("TN_DEBUG"):
			print("vegetation %s ref %s %s x%d largeur %.3f" % [key, ref, data.type_name(key.x, key.y), groups[key].size(), objects.sprite_width(key.x, key.y)])
		if TNObjects.is_sprite(ref):
			var sp: Dictionary = objects.sprite(ref, pal, pal_key)
			if not sp.is_empty():
				mesh = _sprite_quad(sp, objects.sprite_width(key.x, key.y) * SPRITE_SCALE, SPRITE_TALL, sprite_hd)
				mat = _sprite_mat_rows(ref, sp, m) if _sprites_per_index(m) else _sprite_mat(ref, sp)
				shadow = _sprite_shadow_mat(ref, sp)
		elif TNObjects.is_model(ref):
			var md: Dictionary = objects.model(ref, pal, pal_key)
			if not md.is_empty():
				mesh = md["mesh"]
		if mesh == null:
			var name: String = data.type_name(key.x, key.y).to_lower()
			var shape := "rock" if name.contains("rocher") or name.contains("rock") else (
					"bush" if name.contains("buisson") or name.contains("bush") else "tree")
			mesh = _placeholder(shape)
			mat = mats["rock"] if shape == "rock" else mats["tree"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var lit := mat is StandardMaterial3D or mat is ShaderMaterial   # sprites: the light of the ground at their foot
		mm.use_colors = lit                   # (before the count)
		mm.mesh = mesh
		var trs: Array = groups[key]
		mm.instance_count = trs.size()
		for i in trs.size():
			mm.set_instance_transform(i, trs[i][0])
			if lit:
				var o: Vector3 = trs[i][0].origin
				mm.set_instance_color(i, Color(_foot_row(m, o.x, o.z) / 15.0, 0.0, 0.0) if mat is ShaderMaterial and 						(mat as ShaderMaterial).get_shader_parameter("per_index") else _foot_light(m, o.x, o.z))
			var cell: int = trs[i][1]
			if not veg_cells.has(cell):
				veg_cells[cell] = []
			veg_cells[cell].append([mm, i, trs[i][0]])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if mat != null:
			mmi.material_override = mat
		if mat is StandardMaterial3D:
			(mat as StandardMaterial3D).vertex_color_use_as_albedo = true
		elif lit:
			(mat as ShaderMaterial).set_shader_parameter("use_vcol", true)
		mmi.add_to_group("vegetation")
		mmi.visible = veg_on
		world.add_child(mmi)
		if shadow != null:                    # sprites: their shadow comes from a twin facing the light, which shares
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # the plants (one hidden: its shadow too)
			var sh := MultiMeshInstance3D.new()
			sh.multimesh = mm
			sh.material_override = shadow
			sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			sh.add_to_group("vegetation")
			sh.visible = veg_on
			world.add_child(sh)
	return n


# Sprites (plants, rocks, probes) take the light of the ground at their foot, as the game draws them (0x29B039 ->
# 0x294B18: twice the light level there, on the ground's triangles, floored; that row of the planet's light table)
func _foot_light(m: Dictionary, x: float, y: float) -> Color:
	var rows: PackedFloat32Array = m["planet_data"].get("rows", PackedFloat32Array())
	var k := rows[clampi(TNData.level2_at(m, x, y), 0, 15)] if rows.size() == 16 else 1.0
	return Color(ground_light.r * k, ground_light.g * k, ground_light.b * k)


# The row of the planet's light table at that foot (file row: 0 = full light)
func _foot_row(m: Dictionary, x: float, y: float) -> int:
	return clampi(TNData.level2_at(m, x, y), 0, 15)


# Live: the sprites as the game lights them, each texel's palette index through that row (TNData.shade_luts), in the
# game's colours, not the ground's look times the row's mean brightness (the plants came out darker than the game's)
func _sprites_per_index(m: Dictionary) -> bool:
	return live and not m.is_empty() and ((m["planet_data"] as Dictionary).get("shade_luts", []) as Array).size() == 16


func _sprite_mat_rows(ref: Vector2i, sp: Dictionary, m: Dictionary) -> ShaderMaterial:
	var k := "spriterows%s/%s" % [ref, pal_key]
	if not mats.has(k):
		var arr := objects.sprite_rows(ref, pal_key, (m["planet_data"] as Dictionary)["shade_luts"])
		if arr == null:
			return _sprite_mat(ref, sp)
		var sm := ShaderMaterial.new()
		sm.shader = SPRITE
		sm.set_shader_parameter("tex", sp["texture"])
		sm.set_shader_parameter("tex_rows", arr)
		sm.set_shader_parameter("per_index", true)
		var irp: Dictionary = (m["planet_data"] as Dictionary).get("ir", {})
		if irp.has(60):                                # infrared: the plants through table 60 (0x29BFE1)
			var ti := objects.sprite_ir(ref, pal_key, 60, irp[60])
			if ti != null:
				sm.set_shader_parameter("tex_ir", ti)
				sm.set_shader_parameter("has_ir", true)
		mats[k] = sm
	return mats[k]


func _sprite_lit_row(ref: Vector2i, sp: Dictionary, m: Dictionary, row: int) -> ShaderMaterial:
	var key := "spriterows%s/%s/%d" % [ref, pal_key, row]
	if not mats.has(key):
		var sm := _sprite_mat_rows(ref, sp, m).duplicate() as ShaderMaterial
		sm.set_shader_parameter("use_vcol", false)
		sm.set_shader_parameter("row", float(row))
		mats[key] = sm
	return mats[key]


# (a sprite object: its own copy of the sprite's material at that light)
func _sprite_lit(ref: Vector2i, sp: Dictionary, c: Color) -> ShaderMaterial:
	var q := Color(roundi(c.r * 40.0) / 40.0, roundi(c.g * 40.0) / 40.0, roundi(c.b * 40.0) / 40.0)
	var key := "sprite%s/lit%s" % [ref, q.to_html(false)]
	if not mats.has(key):
		var sm := _sprite_mat(ref, sp).duplicate() as ShaderMaterial
		sm.set_shader_parameter("use_vcol", false)
		sm.set_shader_parameter("albedo", q)             # (alpha untouched: the sprite's cut-out)
		mats[key] = sm
	return mats[key]


# The ground at full light (light level 0), the colour terrain.gdshader draws it with: what flat ground took from the
# sun and the sky under the high sun of the map the look was tuned on (MAP30, 57.7 deg: GROUND_SUN_REF), from the
# look's base sun (not the map's own diffuse light: the levels hold it)
const GROUND_SUN_REF := 0.845
var ground_light := Color(1, 1, 1)
var planet_sun := Color(1, 1, 1)         # the planet's sun colour (PLANET_LOOK), for the ground only
const VIEW_LIGHT := 1.0                  # the map viewer's sun and ambient
const VIEW_AMBIENT := 0.35
const DEFAULT_DIF := 46000.0 / 65536.0   # the usual pair of res 82 (diffuse, ambient once clamped)
const DEFAULT_AMB := 19536.0 / 65536.0
var map_dif := DEFAULT_DIF
var map_amb := DEFAULT_AMB


# An object on the map's darkest stored light level (all its triangle's corners at it: 0x294B18 gives twice the map's
# highest level, 0x294900) is lit with half the diffuse and no shine (0x29B645 -> 0x29E544); a suit there also loses the
# ambient lift the game gives them (0x29C9B3: (amb + 1) / 2 -> amb). On the 10 maps stored at level 0 everywhere (the
# generator's), every model and suit. Checked in the game (FARM, 18/11/2026): the suits measure 0.57 x and a crate
# 0.61 x their light without it. On by default; TN_DEEP_SHADE=0 turns it off.
var deep_shade := OS.get_environment("TN_DEEP_SHADE") != "0"
var sun_half: DirectionalLight3D


func _apply_deep(node: Node3D, m: Dictionary, x: float, y: float) -> void:
	if not deep_shade or m.is_empty():
		return
	var deep: bool = TNData.level2_at(m, x, y) == 2 * int(m["detail"].get("level_max", 0))
	if node.get_meta("deep", false) == deep and node.has_meta("deep"):
		return
	node.set_meta("deep", deep)
	var stack: Array = [node]
	while not stack.is_empty():
		var nd = stack.pop_back()
		stack.append_array(nd.get_children())
		if nd.has_meta("shadow_twin") or nd is Label3D or not (nd is GeometryInstance3D):
			continue
		var gi := nd as GeometryInstance3D
		if _has_deep(gi):                       # the game's own light in the shader (limb, model): the exact rule
			gi.set_instance_shader_parameter("deep", 1.0 if deep else 0.0)
		elif gi.layers == 1 or gi.layers == DEEP_LAYER:      # Godot's lights: half the sun (sun_half)
			gi.layers = DEEP_LAYER if deep else 1


func _has_deep(gi: GeometryInstance3D) -> bool:
	var mat: Material = gi.material_override
	var mesh_i := gi as MeshInstance3D
	if mat == null and mesh_i != null and mesh_i.mesh != null and mesh_i.mesh.get_surface_count() > 0:
		mat = mesh_i.get_active_material(0)
	if not (mat is ShaderMaterial) or (mat as ShaderMaterial).shader == null:
		return false
	var sh: Shader = (mat as ShaderMaterial).shader
	return sh == LIMB or sh == TNObjects.MODEL_SHADER


func _sync_sun_half() -> void:
	if sun_half == null or not deep_shade:
		return
	sun_half.global_transform = sun.global_transform
	sun_half.light_color = sun.light_color
	sun_half.light_energy = 0.5 * sun.light_energy


func _ground_look(base_light: float, base_ambient: float) -> void:
	var amb := base_ambient
	var c := planet_sun * base_light * GROUND_SUN_REF
	ground_light = Color(c.r + sky_haze.r * amb, c.g + sky_haze.g * amb, c.b + sky_haze.b * amb)
	for sm in ground_mats:
		sm.set_shader_parameter("ground_light", Vector3(ground_light.r, ground_light.g, ground_light.b))


# The game projects its world with 1.1 x the focal it draws its sprites with (camera matrix 0x29EB64 against the view's
# focal 0x29EA84): a sprite looks like an object 1 / 1.1 as wide as its width (twice its radius, sprite_width), with
# its bitmap's proportions. (The 21/10/2026 eye fit, 1.2 x radius by 1.5 x taller, matched Terra Nova Plus's HD720
# view, whose focal across is too short: TN_SPRITES_HD720=1 brings that look back, 0.70 x as wide.)
const SPRITE_SCALE := 1.0 / 1.1
const SPRITE_TALL := 1.0
var sprite_hd := 0.70 if OS.get_environment("TN_SPRITES_HD720") == "1" else 1.0


# Simple stand-in shapes, standing on their base, when the game data has no sprite / model.
func _placeholder(shape: String) -> Mesh:
	var mesh: PrimitiveMesh
	match shape:
		"tree":
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 1.1
			cone.height = 4.5
			cone.radial_segments = 7
			cone.rings = 1
			mesh = cone
		"bush":
			var sph := SphereMesh.new()
			sph.radius = 0.7
			sph.height = 1.0
			sph.radial_segments = 8
			sph.rings = 4
			mesh = sph
		_:
			var bx := BoxMesh.new()
			bx.size = Vector3(1.6, 1.0, 1.4)
			mesh = bx
	# lift the shape so that it stands on its base
	var arrays := mesh.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var up := Vector3(0, mesh.get_aabb().size.y * 0.5, 0)
	for i in verts.size():
		verts[i] += up
	arrays[Mesh.ARRAY_VERTEX] = verts
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


# Sprite (tree, bush, rock, probe): upright quad turning to face the camera, standing on the node's point (its
# bottom middle), or, for a frame with an anchor, that pixel on the point (the game's rule, 0x29BF41: either word
# non-zero, both used; the probes' discs are centred so). narrow: its width alone (TN_SPRITES_HD720)
func _sprite_quad(sp: Dictionary, width: float, tall: float = 1.0, narrow: float = 1.0) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(width * narrow, width * sp["aspect"] * tall)
	q.center_offset = Vector3(0, q.size.y * 0.5, 0)
	if _sprite_anchored(sp):
		var an: Vector2 = sp["anchor"]
		var px: Vector2 = sp["px"]
		q.center_offset = Vector3(q.size.x * (0.5 - an.x / px.x), q.size.y * (an.y / px.y - 0.5), 0)
	return q


static func _sprite_anchored(sp: Dictionary) -> bool:
	var px: Vector2 = sp.get("px", Vector2.ZERO)
	return sp.get("anchor", Vector2.ZERO) != Vector2.ZERO and px.x > 0.0 and px.y > 0.0


func _sprite_mat(key: Vector2i, sp: Dictionary) -> ShaderMaterial:
	var k := "sprite%s" % key
	if mats.has(k):
		return mats[k]
	var sm := ShaderMaterial.new()                 # upright, facing the camera, alpha cut, no sun: the ground's light
	sm.shader = SPRITE                             # at their foot (_foot_light), hazed as the game does
	sm.set_shader_parameter("tex", sp["texture"])
	mats[k] = sm
	return sm


# A sprite's shadow: the sprite turns to face the camera and its shadow turned with it (it swung round as the player
# looked around, and thinned to a line when he looked across the light). The sprite casts none; a twin of its quad,
# drawn in the shadow passes only, stands facing the light (sprite_shadow.gdshader).
func _sprite_shadow_mat(key: Vector2i, sp: Dictionary) -> ShaderMaterial:
	var k := "shadow%s" % key
	if not mats.has(k):
		var sm := ShaderMaterial.new()
		sm.shader = SPRITE_SHADOW
		sm.set_shader_parameter("tex", sp["texture"])
		mats[k] = sm
	return mats[k]


# (a sprite object's: a child, it follows it and hides with it)
func _sprite_shadow(mi: MeshInstance3D, key: Vector2i, sp: Dictionary) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tw := MeshInstance3D.new()
	tw.set_meta("shadow_twin", true)
	tw.mesh = mi.mesh
	tw.material_override = _sprite_shadow_mat(key, sp)
	tw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	tw.extra_cull_margin = (mi.mesh as QuadMesh).size.x * 0.5    # (turned towards the light: out of the quad's own box)
	mi.add_child(tw)


# Every model of RESTNOBJ.RES in rows on flat ground (planet 0 colors), each with its file name
# and the object types that use it. Models face +X (east).
func _load_gallery() -> void:
	for c in world.get_children():
		c.queue_free()
	var pl: Dictionary = data.load_planet(data.data_dir().path_join("RESPLNT0.RES"))
	pal = pl["palette"] if pl.has("palette") else data.full_palette(PackedByteArray())
	pal_key = "RESPLNT0.RES"
	var users := {}                   # model ref -> names of the object types using it
	for c in objects.refs:
		var arr: Array = objects.refs[c]
		for i in arr.size():
			var nm: String = data.type_name(c, i).strip_edges()
			if nm == "" or nm.begins_with("?"):
				continue
			if not users.has(arr[i]):
				users[arr[i]] = PackedStringArray()
			if not users[arr[i]].has(nm):
				users[arr[i]].append(nm)
	var x := 0.0
	var z := 0.0
	var depth := 0.0
	var n := 0
	for ref in objects.all_models():
		var md: Dictionary = objects.model(ref, pal, pal_key)
		if md.is_empty():
			continue
		var box: AABB = md["mesh"].get_aabb()
		if x > 0.0 and x + box.size.x > 70.0:
			x = 0.0
			z += depth + 4.0
			depth = 0.0
		var mi := MeshInstance3D.new()
		mi.mesh = md["mesh"]
		mi.position = Vector3(x - box.position.x, 0.0, z - box.position.z)
		world.add_child(mi)
		var l := Label3D.new()
		var who: PackedStringArray = users.get(ref, PackedStringArray())
		l.text = md["name"] + ("" if who.is_empty() else "
" + ", ".join(who))
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.font_size = 32
		l.pixel_size = 0.01
		l.outline_size = 8
		l.position = Vector3(box.get_center().x, md["height"] + 0.4, box.get_center().z)
		l.add_to_group("labels")
		l.visible = labels_on
		mi.add_child(l)
		x += box.size.x + 2.0
		depth = maxf(depth, box.size.z)
		n += 1
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.4, 0.34)
	gm.roughness = 1.0
	ground.material_override = gm
	ground.position = Vector3(35, -0.01, z * 0.5)
	world.add_child(ground)
	yaw = 0.0
	pitch = -0.3
	camera.position = Vector3(12, 5, z + depth + 14)
	var args := OS.get_cmdline_user_args()
	var c := args.find("--cam")          # test: --cam x,z,height,yaw_deg,pitch_deg
	if c >= 0 and c + 1 < args.size():
		var v := args[c + 1].split_floats(",")
		camera.position = Vector3(v[0], v[2], v[1])
		yaw = deg_to_rad(v[3])
		pitch = deg_to_rad(v[4])
	camera.rotation = Vector3(pitch, yaw, 0)
	current = {}
	info.text = "Gallery: %d distinct 3D models from RESTNOBJ.RES
(file name, then the object types using it)" % n
	print(info.text.replace("
", " | "))
	var sh := args.find("--shot")
	if sh >= 0 and sh + 1 < args.size():
		_screenshot(args[sh + 1])


# The cells of a grid whose tile is water (0x2B219C: the cell's first point), 1 at y * n + x; empty: none.
func _water_cells(grid: Dictionary, water: PackedByteArray) -> PackedByteArray:
	var tiles: PackedByteArray = grid["tile"]
	var n: int = grid["n"]
	var out := PackedByteArray()
	out.resize(n * n)
	var any := false
	for i in n * n:
		if water[tiles[i]] == 1:
			out[i] = 1
			any = true
	return out if any else PackedByteArray()


func _water_mat(pl: Dictionary, grid: Dictionary, origin: Vector2, step: float, tint: Color) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = WATER
	sm.set_shader_parameter("tiles", pl["textures"])
	sm.set_shader_parameter("water_mask", pl["water_mask"])
	sm.set_shader_parameter("tilemap", ImageTexture.create_from_image(grid["tilemap"]))
	sm.set_shader_parameter("origin", origin)
	sm.set_shader_parameter("step_size", step)
	sm.set_shader_parameter("grid_n", float(grid["n"]))
	sm.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	sm.set_shader_parameter("plain", ir_on)
	sm.set_shader_parameter("ripples", water_ripples)
	var far: Color = pl.get("water_far", Color(0.41, 0.54, 0.5))
	sm.set_shader_parameter("water_far", far)
	var fp: PackedColorArray = pl.get("palette", PackedColorArray())
	if fp.size() >= 256:
		var pimg := Image.create(256, 1, false, Image.FORMAT_RGB8)
		for i in 256:
			pimg.set_pixel(i, 0, fp[i])
		sm.set_shader_parameter("pal_tex", ImageTexture.create_from_image(pimg))
		sm.set_shader_parameter("has_pal", true)
	ground_mats.append(sm)
	water_mats.append(sm)
	_sky_to(sm)
	return sm


# the old school water's ripples on or off at once (Uplink's menu, a graphics preset), and on the water made later
func set_water_ripples(on: bool) -> void:
	water_ripples = on
	for sm in water_mats:
		sm.set_shader_parameter("ripples", on)


func _ground_mat(pl: Dictionary, grid: Dictionary, origin: Vector2, step: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = GROUND
	sm.set_shader_parameter("tiles", pl["textures"])
	sm.set_shader_parameter("tiles_soft", pl["textures"])
	sm.set_shader_parameter("tiles_wrap", pl["textures"])
	if pl.get("tiles_lit") != null:                     # lit per palette index through the shade rows, as the game
		sm.set_shader_parameter("tiles_lit", pl["tiles_lit"])
		sm.set_shader_parameter("tiles_lit_soft", pl["tiles_lit"])
		sm.set_shader_parameter("tile_count", float(pl["count"]))
		sm.set_shader_parameter("per_index", true)
	if pl.get("tiles_idx") != null and pl.get("shade_idx") != null:   # (live, old school: _sky_to adds the haze rows)
		sm.set_shader_parameter("tiles_idx", pl["tiles_idx"])
		sm.set_shader_parameter("shade_idx", pl["shade_idx"])
	if pl.get("ir_lut") != null:
		sm.set_shader_parameter("ir_lut", pl["ir_lut"])
		sm.set_shader_parameter("has_ir", true)
	sm.set_shader_parameter("game_colours", live)
	sm.set_shader_parameter("tilemap", ImageTexture.create_from_image(grid["tilemap"]))
	var built: PackedByteArray = pl.get("built", PackedByteArray())
	if built.size() == 64:                              # the built ground's tiles (tn_data _built_tiles)
		sm.set_shader_parameter("tile_built", ImageTexture.create_from_image(Image.create_from_data(64, 1, false, Image.FORMAT_R8, built)))
	sm.set_shader_parameter("cliffs", OS.get_environment("TN_FX_CLIFFS") != "0")   # (an extra: steep faces textured from the side)
	sm.set_shader_parameter("origin", origin)
	sm.set_shader_parameter("step_size", step)
	sm.set_shader_parameter("grid_n", float(grid["n"]))
	var rows: PackedFloat32Array = pl.get("rows", PackedFloat32Array())
	if rows.size() == 16:
		sm.set_shader_parameter("light_rows", rows)
	sm.set_shader_parameter("ground_light", Vector3(ground_light.r, ground_light.g, ground_light.b))
	var t0 := _ticks()
	sm.set_shader_parameter("relief", ImageTexture.create_from_image(_relief_image(grid["h"], grid["n"], step)))
	sm.set_shader_parameter("has_relief", true)
	print("relief %dx%d : %d ms" % [grid["n"], grid["n"], _ticks() - t0])
	ground_mats.append(sm)
	_sky_to(sm)
	return sm


# Relief of a height grid for the ground shader: hollows darker, crests lighter. The height minus its blur at two
# sizes (about 3 and 12 world units), each scaled by its spread over the map; one texel per grid vertex, 0.5 =
# unchanged (the shader adds 0.5).
func _relief_image(h: PackedFloat32Array, n: int, step: float) -> Image:
	var fine := _box_blur(h, n, maxi(1, roundi(3.0 / step)))
	var wide := _box_blur(h, n, maxi(1, roundi(12.0 / step)))
	var s1 := 0.0
	var s2 := 0.0
	for i in n * n:
		s1 += (h[i] - fine[i]) * (h[i] - fine[i])
		s2 += (h[i] - wide[i]) * (h[i] - wide[i])
	s1 = maxf(sqrt(s1 / (n * n)), 1e-4)
	s2 = maxf(sqrt(s2 / (n * n)), 1e-4)
	var data := PackedByteArray()
	data.resize(n * n)
	for i in n * n:
		var m := 1.0 + clampf((h[i] - fine[i]) / s1 * 0.07 + (h[i] - wide[i]) / s2 * 0.07, -0.3, 0.2)
		data[i] = clampi(roundi((m - 0.5) * 255.0), 0, 255)
	return Image.create_from_data(n, n, false, Image.FORMAT_R8, data)


# Box blur of an n x n grid, radius r (edges clamped), in two passes of running sums.
# a box blur over a texture that tiles (its edges wrap round)
func _wrap_blur(src: PackedFloat32Array, n: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(n * n)
	var out := PackedFloat32Array()
	out.resize(n * n)
	var w := float(2 * r + 1)
	for y in n:
		var row := y * n
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += src[row + posmod(k, n)]
		for x in n:
			tmp[row + x] = acc / w
			acc += src[row + posmod(x + r + 1, n)] - src[row + posmod(x - r, n)]
	for x in n:
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += tmp[posmod(k, n) * n + x]
		for y in n:
			out[y * n + x] = acc / w
			acc += tmp[posmod(y + r + 1, n) * n + x] - tmp[posmod(y - r, n) * n + x]
	return out


func _box_blur(src: PackedFloat32Array, n: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(n * n)
	var out := PackedFloat32Array()
	out.resize(n * n)
	var w := float(2 * r + 1)
	for y in n:
		var row := y * n
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += src[row + clampi(k, 0, n - 1)]
		for x in n:
			tmp[row + x] = acc / w
			acc += src[row + mini(x + r + 1, n - 1)] - src[row + maxi(x - r, 0)]
	for x in n:
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += tmp[clampi(k, 0, n - 1) * n + x]
		for y in n:
			out[y * n + x] = acc / w
			acc += tmp[mini(y + r + 1, n - 1) * n + x] - tmp[maxi(y - r, 0) * n + x]
	return out


# The sky's clouds and haze to a material that mirrors them (water plane, water tiles of the ground).
func _sky_to(sm: ShaderMaterial) -> void:
	sm.set_shader_parameter("has_clouds", sky_clouds != null)
	sm.set_shader_parameter("has_haze_lut", sky_haze_lut != null)
	if sky_haze_lut != null:
		sm.set_shader_parameter("haze_lut", sky_haze_lut)
		sm.set_shader_parameter("haze_lut_idx", sky_haze_idx)
	if sky_clouds != null:
		sm.set_shader_parameter("clouds", sky_clouds)
	sm.set_shader_parameter("haze", Vector3(sky_haze.r, sky_haze.g, sky_haze.b))
	sm.set_shader_parameter("reflect_gain", 0.8)
	if sky_clouds != null:
		sm.set_shader_parameter("clouds_soft", sky_clouds)
	sm.set_shader_parameter("light", Vector3(sky_light.r, sky_light.g, sky_light.b))
	sm.set_shader_parameter("sun_dir", sun_to)
	sm.set_shader_parameter("desat", 1.0 / LIVE_SATURATION if live else 1.0)
	sm.set_shader_parameter("modern", _is_modern())
	if fx_cloud_shadows:                              # (an extra: the clouds' shadows on the ground, _cloud_cover)
		sm.set_shader_parameter("cloud_shadows", cloud_cover != null)
		if cloud_cover != null:
			sm.set_shader_parameter("cloud_cover", cloud_cover)
			sm.set_shader_parameter("cloud_patch", cloud_patch)
			var lk: Array = _cloud_look()
			sm.set_shader_parameter("cloud_cov", lk[0])
			sm.set_shader_parameter("cloud_edge", lk[1])
			sm.set_shader_parameter("cloud_dark", lk[2])
			sm.set_shader_parameter("cloud_floor", lk[3])
			sm.set_shader_parameter("cloud_sun", Vector4(sun_to.x, maxf(sun_to.y, 0.15), sun_to.z,
					sky_ref_y + 0.0478 * (float(mis_params.get("cloud_h", 1024)) - 8.0 * sky_ref_y)))


# The planet's IR colours (RESPLNT 66 through tables 59-62) to the passes over the view (old school, infrared): in IR,
# what the ground, the plants and the models drew in them is kept, the rest goes through the old luma ramp.
func _ir_colours(pl: Dictionary) -> void:
	# The particles' see-through discs (a shell's smoke, a jetpack's trail, a smoke grenade's cloud) in the game's
	# infrared: not their veil but pixel = table 62 [44 - the mean of r, g, b of what is behind / 16] (0x2A6478 /
	# 0x2A6564 through the 256 bytes 0x2A63C0 builds at 0x423630): the dark is lifted, the bright kept, and disc over
	# disc the picture climbs to the one colour that maps onto itself (255, 191, 127 on every planet), a quarter of
	# the way with each disc (IR_SMOKE: fitted on the table's own steps). Here: that colour laid at that strength.
	ir_smoke = Color(0, 0, 0, 0)
	if cur_ir.has(62):
		var k := 44
		for n in 24:
			var c: Color = cur_ir[62][k]
			var k2 := 44 - ((c.r8 + c.g8 + c.b8) / 3 >> 4)
			if k2 == k:
				ir_smoke = Color(c.r, c.g, c.b, 1.0)
				break
			k = k2
	if puff_mat != null:
		puff_mat.set_shader_parameter("ir_veil", ir_smoke if fx_ir else Color(0, 0, 0, 0))
	var cols: Array = pl.get("ir_colours", [])
	var img := Image.create(64, 1, false, Image.FORMAT_RGB8)
	for i in mini(cols.size(), 64):
		img.set_pixel(i, 0, cols[i])
	var tex := ImageTexture.create_from_image(img)
	for r in [oldschool_rect, ir_rect]:
		if r != null:
			(r.material as ShaderMaterial).set_shader_parameter("ir_pal", tex)
			(r.material as ShaderMaterial).set_shader_parameter("ir_n", mini(cols.size(), 64))


# Old school off (F12, and the map viewer): the modern sky and water (sky_common.gdshaderinc); on: the game's.
func _is_modern() -> bool:
	return oldschool_rect == null or not oldschool_rect.visible


# The planet's ambiance (PLANET_LOOK) over the live look, once per map, after its sky (whose haze the fog starts from).
# Also called by the lab, for the map viewer. The sun's and the ambient's strength: the planet's, tuned on the maps
# that have the usual pair (DEFAULT_DIF / DEFAULT_AMB), scaled by the map's own (map_dif, map_amb: res 82). The night
# planet and the storm sky take planet 0's: their darkness is in their maps' pair.
func planet_look(planet: String, sky_file: String) -> void:
	var a: Dictionary = PLANET_LOOK.get(sky_file.get_file().to_upper(), PLANET_LOOK.get(planet.to_upper(), {}))
	var base: Dictionary = a
	if sky_file.get_file().to_upper() == "SKY0S.RES" or planet.to_upper() == "RESPLNT4.RES":
		base = PLANET_LOOK["RESPLNT0.RES"]
	_haze_fog(haze_k)
	env.fog_light_color = env.fog_light_color.lerp(a.get("tint", Color.WHITE), a.get("tint_mix", 0.0))
	# the sun lights the models (the ground takes the planet's sun colour in ground_light): white, as the game shades
	# them through its shade rows (RESPLNT 53), which keep a grey grey on every planet. A tinted sun showed once
	# the maps' own light (res 82) made it the models' main light: MAP10's 1.36 x the sun and 0.16 x the sky's ambient
	# turned the temperate planet's warm sun into khaki buildings and olive weapons
	planet_sun = a.get("sun", Color.WHITE)
	sun.light_color = Color.WHITE
	sun.light_energy = base.get("light", LIVE_LIGHT) * map_dif / DEFAULT_DIF
	env.ambient_light_sky_contribution = base.get("ambient", LIVE_AMBIENT) * map_amb / DEFAULT_AMB
	_ground_look(base.get("light", LIVE_LIGHT), env.ambient_light_energy * base.get("ambient", LIVE_AMBIENT))
	env.adjustment_saturation = a.get("sat", LIVE_SATURATION)
	env.adjustment_contrast = a.get("contrast", 1.0)
	env.adjustment_brightness = a.get("bright", 1.0)
	for sm in ground_mats:
		sm.set_shader_parameter("sparkle", a.get("sparkle", 0.0))
	_haze_globals()                               # (after the view's adjustments: the haze colour goes through them)
	if env_nofog_cache != null:                   # the coop's maps: the same colours
		for p in ["ambient_light_sky_contribution", "adjustment_saturation", "adjustment_contrast", "adjustment_brightness"]:
			env_nofog_cache.set(p, env.get(p))


# The depth fog for haze radius k (see LIVE_FOG_BEGIN): the mission's, or the one the running game draws with (the
# bridge's 'HAZE': Terra Nova Plus's FAR distance makes it 180)
var haze_k := 99


func _haze_fog(k: float) -> void:
	haze_k = roundi(k)
	env.fog_depth_begin = 20.0 + 16.0 * k / 99.0
	env.fog_depth_end = 20.0 + 300.0 * k / 99.0
	env.fog_depth_curve = LIVE_FOG_CURVE
	env.fog_density = LIVE_FOG_MAX
	_haze_globals()


# The haze of the shaders that draw it as the game does (tn_haze.gdshaderinc: the ground, the water, the sprites, the
# suits, the effects): in live mode the game's levels from the haze radius k, each a share of the way to the haze
# colour in the palette's values (measured on the running game, MISS10, its table forced to one level: 0.11 at
# level 4, 0.27 at 8, 0.49 at 12, 0.70 at 15, towards the sky's own haze colour, SKY 150 level 15); the colour is
# taken back through the view's contrast and saturation (applied after, in sRGB: the haze then ends on the sky's own
# colour, as in the game). The map viewer keeps its exponential fog. The models: the same, more from afar (OBJECT_HAZE).
const HAZE_SHARE_A := 0.019      # share at level L: (A + B L) L
const HAZE_SHARE_B := 0.00185
# The models' haze (tn_haze_model): one level for the whole object, its share up to this many times the ground's from
# afar (the game's stop at level 6, 0x2A23DB: too sharp for their distance here, the owner 15/12/2026);
# TN_OBJECT_HAZE=0 (or off, false, no) hazes them as the ground, per pixel
const OBJECT_HAZE := 1.6
var object_haze_on := env_on("TN_OBJECT_HAZE")


# a switch that is on unless set to 0, off, false or no (any case, spaces around it ignored)
static func env_on(name: String) -> bool:
	return not (OS.get_environment(name).strip_edges().to_lower() in ["0", "off", "false", "no"])


func _haze_globals() -> void:
	var c := env.fog_light_color
	var r := Vector4.ZERO
	var b := 1.0
	if env.fog_enabled and env.fog_mode == Environment.FOG_MODE_DEPTH:
		r = Vector4(maxf(float(haze_k), 1.0), HAZE_SHARE_A, HAZE_SHARE_B, 1.0)
		if env.adjustment_enabled:
			b = maxf(env.adjustment_brightness, 0.01)
			var v := Vector3(c.r, c.g, c.b)
			var m := (v.x + v.y + v.z) / 3.0
			v = Vector3(m, m, m) + (v - Vector3(m, m, m)) / maxf(env.adjustment_saturation, 0.01)
			v = Vector3(0.5, 0.5, 0.5) + (v - Vector3(0.5, 0.5, 0.5)) / maxf(env.adjustment_contrast, 0.01)
			c = Color(v.x, v.y, v.z)
	elif env.fog_enabled:
		r = Vector4(env.fog_density, 0.0, 0.0, 2.0)
	RenderingServer.global_shader_parameter_set("tn_haze_color", Vector4(c.r, c.g, c.b, b))
	RenderingServer.global_shader_parameter_set("tn_haze_range", r)
	RenderingServer.global_shader_parameter_set("tn_haze_obj", OBJECT_HAZE if object_haze_on else 0.0)
	var on := live and env.adjustment_enabled
	RenderingServer.global_shader_parameter_set("tn_view_bcs", Vector4(env.adjustment_brightness,
			env.adjustment_contrast, env.adjustment_saturation, 1.0) if on else Vector4(1, 1, 1, 0))


# The cloud ceiling (mission resource 178): a plane at cloud_h, 1 texel a unit, seen from the eye (0x2A7222:
# cloud_h - 8 x the eye's height): the shaders' texels per unit of slope, 44 at MISS30's start (1080, eye 6.18). The
# wind moves it (live: the game's own offset, SKYO; the viewer: from the mission's wind); the desert missions' clouds
# also ripple and sway in a circle of 30 texels (0x2A6F38). Every frame: ten times a second, the sky jumped a little
# every 6th picture against a moving camera (its size follows the eye's height, the wind moves it). The sky is drawn
# again each frame anyway (it follows the eye, and _sky_rows sets it before each frame).
var mis_params := {}
var cloud_sh := Vector2.ZERO           # the cloud shadows' offset (texels): see _cloud_shadows_drift
var cloud_sh_base := Vector2.INF       # the clouds' offset it last followed
var cloud_sh2 := Vector2.ZERO          # the modern look's patches' offset (world units): CLOUD_PATCH_SPEED of the sky's
var cloud_sh3 := Vector2.ZERO          # their detail's
var cloud_wind := Vector2(0.8, 0.6)    # the way the shadows go: the sky's drift when it has one
var cloud_base := Vector2.ZERO         # texels (column, row)
var cloud_set := Vector2(-1.0, -1.0)   # (cloud_px, cloud_t) last set; -1: a new map
var cloud_t := 0.0                     # the viewer's wind clock (s): the frames' own time, as the free flight's
var cloud_sway := 0                    # live: the game's sway phase
var cloud_live_t := 0
# The game's offset comes ten times a second (five to a co-op guest): set as it came, the sky moved in steps. Between
# two of them it goes on at the speed the last two gave (TN_SKY_GLIDE=0: in steps, as before).
var cloud_glide := OS.get_environment("TN_SKY_GLIDE") != "0"
var cloud_net := Vector2.ZERO          # the offset as the game last gave it
var cloud_vel := Vector2.ZERO          # texels a millisecond
var cloud_net_sway := 0
var cloud_sway_vel := 0.0              # the sway's phase a millisecond
# The speed from the last two offsets, each timed by its arrival (+/- 15 ms over 100), and the sky put back on each new
# one: it snapped 4.8 times a second by 5 frames' way and went back 4 times a second (13/12/2026, hidden rig, mission
# 36). Now the speed over the last 1.5 s of offsets (the wind does not change), the sky drawn on at that speed and
# eased toward where the offsets put it (SKY_EASE_MS), set at once only on a jump. TN_SKY_STEADY=0: as 8c17076.
var cloud_steady := cloud_glide and OS.get_environment("TN_SKY_STEADY") != "0"
const SKY_SPAN_MS := 1500
const SKY_EASE_MS := 250.0
var sky_hist: Array = []               # [our ms, x, y, sway] unwrapped (floats: doubles, no 256 wrap)
var sky_wrapped := Vector2.ZERO        # the last offset as it came
var sky_v := [0.0, 0.0, 0.0]           # x, y, sway a millisecond
var sky_draw := [0.0, 0.0, 0.0]        # where it is drawn, unwrapped
var sky_draw_ms := -1.0
# A paused game: its clock (gt_clock: 'GTIM' to the host's window, the views' stamp to a guest's) still for SKY_PAUSE_MS.
# Two equal offsets 80 ms apart were taken for it, and below 10 pictures a second (5 to a guest) that is play: the sky
# stopped and went on. No clock (an older bridge or host): that rule still. Paused, the sky holds where it is drawn
# (eased back to the last offset, it went back), and for SKY_SPAN_MS after it never steps against the wind.
const SKY_PAUSE_MS := 250                # (a step of the game's clock this long is a pause to _state_clock too)
var sky_clk := -1                        # the game's clock last seen, and when it moved (our ms)
var sky_clk_t := 0
var sky_still := false                   # (no clock) two equal offsets 80 ms apart: paused till a new one
var sky_held := false
var sky_unheld := -100000.0              # (our ms) when the hold ended
# The bridge's own word with each offset (SKYO's 17th byte, live_bridge.py): 1 the game stands still (its pause flag,
# or its clock still for 0.25 s), 0 it runs. An online guest had only the views' stamp for it, and the offsets every
# 2 s while they do not change: live (13/12/2026, French host, guest standing still) his clouds stopped 1.5 to 2.5 s
# again and again in play and went on through a real pause. With the word: paused exactly when the host's game is,
# the sky held where it is drawn (the offsets' line moved there: no jump after), and while the game runs the sky goes
# on at the wind's speed across a gap of offsets up to SKY_GAP_RUN_MS (the guest's relay sends one at least every
# 2 s). No word from the bridge (an older one; the host's window and a local guest get none), or none for SKY_FLAG_MS:
# the rules above.
const SKY_FLAG_MS := 4500                # (2 s apart while it does not change: one of them lost is not the word gone)
const SKY_GAP_MS := 1000                 # (no word: a longer gap is a new start, and 400 ms the farthest it goes on)
const SKY_AHEAD_MS := 400
const SKY_GAP_RUN_MS := 2600
var sky_flag := -1                       # the bridge's word (-1: none)
var sky_flag_t := -100000                # (our ms) when it came


# a SKYO packet (the game's cloud offset, its sway phase, the bridge's still byte: live_bridge.py), come at our ms
# sky_now (apart for test_sky_word.gd: the packets as they come, byte for byte)
func _sky_live(q: PackedByteArray, sky_now: int) -> void:
	var sky_new := Vector2(q.decode_float(4), q.decode_float(8))   # the game's wind offset of its clouds
	var sway_new := q.decode_u32(12) if q.size() >= 16 else cloud_sway   # its cloud sway's phase ([0x427DB0], +193 a tick)
	var sky_dt := sky_now - cloud_live_t
	if cloud_live_t > 0 and sky_dt >= 30 and sky_dt <= 1000:
		var dv := sky_new - cloud_net
		dv = Vector2(fposmod(dv.x + 128.0, 256.0) - 128.0, fposmod(dv.y + 128.0, 256.0) - 128.0)   # (it wraps at 256)
		var ds := float(sway_new - cloud_net_sway)
		if dv.length() < 8.0 and ds >= 0.0 and ds < 400000.0:   # (a jump: a new mission, a loaded game)
			cloud_vel = dv / float(sky_dt)
			cloud_sway_vel = ds / float(sky_dt)
		else:
			cloud_vel = Vector2.ZERO
			cloud_sway_vel = 0.0
	elif sky_dt > 1000 or cloud_live_t <= 0:
		cloud_vel = Vector2.ZERO
		cloud_sway_vel = 0.0
	if sky_dt >= 30 or cloud_live_t <= 0:        # (the same offset twice in a frame: the speed's base stays)
		cloud_net = sky_new
		cloud_net_sway = sway_new
		cloud_live_t = sky_now
	if q.size() >= 17:                          # (the bridge's word on its game: sky_flag)
		sky_flag = 1 if q[16] == 1 else 0
		sky_flag_t = sky_now
	if cloud_steady:
		_sky_in(sky_now, sky_new, q.decode_u32(12) if q.size() >= 16 else -1)
	else:
		cloud_base = sky_new
		cloud_sway = sway_new


func _sky_reset() -> void:
	sky_hist = []
	sky_v = [0.0, 0.0, 0.0]
	sky_draw = [0.0, 0.0, 0.0]
	sky_draw_ms = -1.0
	sky_still = false
	sky_held = false
	sky_unheld = -100000.0
	sky_flag = -1
	cloud_net = Vector2.ZERO
	cloud_vel = Vector2.ZERO
	cloud_net_sway = 0
	cloud_sway_vel = 0.0
	cloud_live_t = 0


# the bridge's word on its game is fresh (see sky_flag)
func _sky_word(now: int) -> bool:
	return sky_flag >= 0 and now - sky_flag_t < SKY_FLAG_MS


# 1 the game is paused, 0 it runs, -1 no clock to tell
func _sky_paused(now: int) -> int:
	if _sky_word(now):
		return sky_flag
	if gt_c < 0:
		return -1
	if gt_clock != sky_clk:
		sky_clk = gt_clock
		sky_clk_t = now
	return 1 if now - sky_clk_t >= SKY_PAUSE_MS else 0


func _sky_in(now: int, off: Vector2, sway: int) -> void:
	var fresh := sky_hist.is_empty()
	if sway < 0:                                     # (a bridge that sends no sway: it stays)
		sway = 0 if fresh else int(float(sky_hist[-1][3]))
	if not fresh:
		var last: Array = sky_hist[-1]
		var dv := off - sky_wrapped
		dv = Vector2(fposmod(dv.x + 128.0, 256.0) - 128.0, fposmod(dv.y + 128.0, 256.0) - 128.0)   # (it wraps at 256)
		var ds := float(sway) - float(last[3])
		var same := dv == Vector2.ZERO and ds == 0.0
		var word := _sky_word(now)
		if word and (sky_flag == 1 or sky_held) and clock_stop < 0 and dv.length() < 8.0 and ds >= 0.0 and ds < 400000.0:
			# The bridge says the game stands still: the sky stays where it is drawn, and the offsets' line is moved
			# there (what the game's offset did meanwhile, or the way the sky went on before the word came, is never
			# a step once it runs again); its first offset once it runs again too. Its speed is kept (the wind's: it
			# goes on at once, learnt again from that moment; from the last offset of the pause, 2 s before, it began
			# at a tenth of the wind's, and from none it stood still 0.2 s and caught up). A jump while paused (a
			# loaded game): afresh, below. The sway's line stays the game's phase as it came (as everywhere in
			# sky_hist): drawn ahead of it, the next offset of the pause was behind it, taken for a new start (a jump)
			sky_hist = [[now, float(sky_draw[0]), float(sky_draw[1]), float(sway)]]
			sky_wrapped = off
			sky_still = false
			return
		if same and (sky_held or _sky_paused(now) == 1):
			# The same offset, the game paused: the speed of the 1.5 s before drove the sky on for up to 1.5 s and
			# back. Now it stops there, its speed taken again from here once the game goes on. (While our own clock
			# is frozen, photo mode: nothing to learn, left out. Online the guest gets it every 2 s: no long gap)
			if clock_stop < 0:
				sky_hist = [[now, last[1], last[2], last[3]]]
				sky_v = [0.0, 0.0, 0.0]
			return
		var gap := SKY_GAP_RUN_MS if word and sky_flag == 0 else SKY_GAP_MS
		if now - int(last[0]) > gap or dv.length() >= 8.0 or ds < 0.0 or ds >= 400000.0:
			fresh = true                             # (a new mission, a loaded game, a long gap: afresh)
		elif same:
			# (the game's clock runs: a picture slower than the offsets, nothing new. No clock: 80 ms apart, paused)
			if _sky_paused(now) < 0 and now - int(last[0]) >= 80 and clock_stop < 0:
				sky_hist = [[now, last[1], last[2], last[3]]]
				sky_v = [0.0, 0.0, 0.0]
				sky_still = true
			return
		else:
			sky_hist.append([now, float(last[1]) + dv.x, float(last[2]) + dv.y, float(sway)])
	sky_still = false
	var dh := off - sky_wrapped
	dh = Vector2(fposmod(dh.x + 128.0, 256.0) - 128.0, fposmod(dh.y + 128.0, 256.0) - 128.0)
	if fresh and (sky_held or now - sky_unheld < SKY_SPAN_MS) and not sky_hist.is_empty() and dh.length() < 8.0 and sway >= int(float(sky_hist[-1][3])) \
			and sway - int(float(sky_hist[-1][3])) < 400000:
		# (a long gap that was a pause, online, its end seen first or not: its speed afresh, the sky on from where it holds)
		var lh: Array = sky_hist[-1]
		sky_hist = [[now, float(lh[1]) + dh.x, float(lh[2]) + dh.y, float(sway)]]
		sky_v = [0.0, 0.0, 0.0]
	elif fresh:
		sky_hist = [[now, float(off.x), float(off.y), float(sway)]]
		sky_v = [0.0, 0.0, 0.0]
		sky_draw = [float(off.x), float(off.y), float(sway)]
		sky_draw_ms = float(now)
	sky_wrapped = off
	while sky_hist.size() > 2 and now - int(sky_hist[1][0]) >= SKY_SPAN_MS:
		sky_hist.pop_front()
	var a: Array = sky_hist[0]
	var b: Array = sky_hist[-1]
	var span := float(int(b[0]) - int(a[0]))
	if span >= 30.0:
		for k in 3:
			sky_v[k] = (float(b[k + 1]) - float(a[k + 1])) / span


# every frame: the sky's offset and sway phase, on at the wind's speed, toward the offsets' line
func _sky_steady() -> void:
	_sky_steady_at(_ticks_usec() / 1000.0)           # (to the microsecond: whole ms made the frames' steps a quarter
	                                                 # longer or shorter at 250 frames a second, some none)


func _sky_steady_at(now: float) -> void:
	if sky_hist.is_empty():
		return
	var last: Array = sky_hist[-1]
	var dt := clampf(now - sky_draw_ms, 0.0, 100.0)
	sky_draw_ms = now
	var p := _sky_paused(int(now))
	var hold := (p == 1 or (p < 0 and sky_still)) and clock_stop < 0
	if hold != sky_held:
		sky_held = hold
		if not hold:
			sky_unheld = now
	var since := now - float(last[0])
	# (nothing new for 0.4 s: it waits there. The bridge says the game runs: on at the wind's speed up to the gap
	# that is still the same run of offsets)
	var cap := float(SKY_GAP_RUN_MS if p == 0 and _sky_word(int(now)) else SKY_AHEAD_MS)
	var ahead := clampf(since, 0.0, cap)
	var after := now - sky_unheld < SKY_SPAN_MS
	for k in 3:
		if hold:
			break                                    # (paused: where it is drawn)
		var was := float(sky_draw[k])
		if since < cap:
			sky_draw[k] = float(sky_draw[k]) + float(sky_v[k]) * dt
		var to := float(last[k + 1]) + float(sky_v[k]) * ahead
		var err := to - float(sky_draw[k])
		if since >= cap and err * float(sky_v[k]) < 0.0:
			continue                                     # (past the run of offsets it waits where it is drawn: the bridge's
			                                             # word gone stale, its cap from 2.6 s to 0.4 s took it back ~6 texels)
		# (a jump: set at once. The sway's phase goes 45000 a second: 2000 was a late offset's 45 ms, and its
		# snap took the clouds back with it, once a second)
		if absf(err) > (60000.0 if k == 2 else 4.0):
			sky_draw[k] = to
		else:
			sky_draw[k] = float(sky_draw[k]) + err * minf(1.0, dt / SKY_EASE_MS)
			if after and (float(sky_draw[k]) - was) * float(sky_v[k]) <= 0.0 and float(sky_draw[k]) != was:
				sky_draw[k] = was                    # (just after a pause it waits for the offsets to catch up)
	cloud_base = Vector2(fposmod(float(sky_draw[0]), 256.0), fposmod(float(sky_draw[1]), 256.0))
	cloud_sway = int(float(sky_draw[2]))
var ripple_img: Image
var ripple_tex: ImageTexture
var ripple_at := -1.0                  # the ticks the ripple tables were last built for
const CLOUD_REF := 1030.56             # 1080 - 8 x 6.18
const TICK_HZ := 280.0                 # the game's clock (not measured: the map viewer's wind and ripple speed)
var ripple_sin := PackedInt32Array()


# The game picks its sky's haze level per screen row, at the row's end (sky.gdshader ceiling_r): the main camera's
# axes and the tangent of half its width, given to the sky just before each frame is drawn.
func _sky_rows() -> void:
	if camera == null or env == null or env.sky == null or not (env.sky.sky_material is ShaderMaterial):
		return
	var sm := env.sky.sky_material as ShaderMaterial
	var b := camera.global_transform.basis.orthonormalized()
	var px := camera.get_camera_projection().x.x
	var rows := sky_row_axes(b, roll_horizon)
	sm.set_shader_parameter("row_right", rows.x)
	sm.set_shader_parameter("row_up", rows.y)
	sm.set_shader_parameter("row_fwd", -b.z)
	sm.set_shader_parameter("row_edge", 1.0 / px if px > 0.0 else 0.0)
	if fx_stars and px > 0.0:                         # (an extra: sharp stars, sky.gdshader star_scale)
		# pixels of the picture (the old school's own, when it is on) per pixel of the game's star map (TAU / 4 / 512)
		var wide := _old_grid(old_sharp).x if oldschool_rect != null and oldschool_rect.visible else get_viewport().get_visible_rect().size.x
		sm.set_shader_parameter("star_scale", (TAU / 2048.0) / (2.0 / (px * maxf(wide, 1.0))))


# The rows the sky's haze levels are picked by (sky.gdshader ceiling_r: the game picks one per row of its screen, flat
# bands across the view): the camera's own axes, the roll undone (roll: the photo mode's Q / E). With them as they
# were the bands turned with the screen, across the clouds at a slant against the horizon. Looking straight up or down
# (no level right to take) the camera's right axis, turned to the same side, takes over smoothly: the bands snapped
# from level to the screen's at 0.06 degrees from straight up or down (13/12/2026 review). Static: the offline test
# calls it (test_far_render.gd).
static func sky_row_axes(b: Basis, level: bool) -> Basis:
	var f := -b.z
	var r := f.cross(Vector3.UP)
	if not level:
		return b
	var xl := b.x - f * b.x.dot(f)                   # (the camera's right, square to the view: always is)
	if xl.dot(r) < -1e-5:                            # (straight up or down r is rounding noise: as it is)
		xl = -xl
	var k := 1.0 - smoothstep(0.0, 0.05, r.length())
	r = r + xl * (k * 0.05)
	if r.length() < 1e-6:
		return b
	r = r.normalized()
	return Basis(r, r.cross(f), b.z)


func _clouds_update(delta: float) -> void:
	cloud_t += delta
	if mis_params.is_empty():
		return
	var dt := delta if cloud_set.y >= 0.0 else 0.0      # (a new map: its clouds start from where they are)
	var mats_c: Array = ground_mats + [mats["water"]]
	if env.sky.sky_material is ShaderMaterial:
		mats_c.append(env.sky.sky_material)
	var px := 44.0 * maxf(64.0, float(mis_params["cloud_h"]) - 8.0 * camera.position.y) / CLOUD_REF
	var ticks := cloud_t * TICK_HZ
	if live:
		if cloud_steady:
			_sky_steady()
		elif cloud_glide and cloud_live_t > 0 and (cloud_vel != Vector2.ZERO or cloud_sway_vel != 0.0):
			var ahead := float(clampi(_ticks() - cloud_live_t, 0, 400))   # (nothing new for 0.4 s: it waits there)
			var cb := cloud_net + cloud_vel * ahead
			cloud_base = Vector2(fposmod(cb.x, 256.0), fposmod(cb.y, 256.0))
			cloud_sway = cloud_net_sway + int(cloud_sway_vel * ahead)
		ticks = cloud_sway / 193.0
	else:
		var a: float = mis_params["wind_angle"]
		cloud_base += float(mis_params["wind_speed"]) / 65536.0 * dt * TICK_HZ * Vector2(cos(a), sin(a))
		cloud_base = Vector2(fposmod(cloud_base.x, 256.0), fposmod(cloud_base.y, 256.0))
	var off := cloud_base
	jit_cloud = cloud_base                              # (TN_JITTER_LOG only)
	var desert: bool = mis_params["desert"]
	if desert:
		var phi := (floorf(193.0 * ticks) / 256.0) / 65536.0 * TAU
		off += Vector2(30.0 * sin(phi), 30.0 * cos(phi))
		if ticks != ripple_at:                          # (live: the game's phase, new with each SKYO)
			_ripple_tables(ticks)
			ripple_at = ticks
	for sm in mats_c:
		sm.set_shader_parameter("cloud_px", px)
		sm.set_shader_parameter("cloud_off", off)
		sm.set_shader_parameter("has_ripple", desert)
		if desert and sm.get_shader_parameter("ripple") != ripple_tex:   # (the tables change in place)
			sm.set_shader_parameter("ripple", ripple_tex)
	cloud_set = Vector2(px, cloud_t)


# The cloud shadows' place (terrain.gdshader): the clouds' steady drift only, every frame. The desert skies' sway
# (+/- 30 texels round and round) and ripple are the clouds' own shimmer: carried onto the ground they made its
# shadows swing to and fro, a wave over the ground and the cliffs that moved by itself.
# They move as the clouds the player sees move, not as far: the sky draws its clouds on a ceiling ~44 units over the
# eye, the ground is 0.4 under it, and a cloud's real shadow, gone as far as the cloud, crossed the ground before it 110 times
# faster than the sky seemed to move (mission 36's wind, ~3 texels a second: a broad shadow swept the ground in 5 s
# while the sky stood nearly still, "it moves by itself"). Each drift of the clouds is carried onto their shadows
# scaled by eye height / ceiling height: a shadow at some angle below the horizon then moves on the screen exactly as
# a cloud at the same angle above it (the same direction, the same speed); still sky, still shadows.
func _cloud_shadows_drift(delta: float) -> void:
	if cloud_cover == null:
		return
	if cloud_sh_base == Vector2.INF:
		cloud_sh = cloud_base
		cloud_sh_base = cloud_base
	var ds := Vector2(wrapf(cloud_base.x - cloud_sh_base.x, -128.0, 128.0), wrapf(cloud_base.y - cloud_sh_base.y, -128.0, 128.0))
	cloud_sh_base = cloud_base
	if ds.length() <= 20.0:                          # (more: a jump, a new mission's offset)
		var ceiling := 1.12 * (cloud_set.x if cloud_set.x > 1.0 else 44.0)   # (the sky's texels per unit of slope, sky.gdshader)
		cloud_sh += ds * SKY_EYE / ceiling
		cloud_sh = Vector2(fposmod(cloud_sh.x, 256.0), fposmod(cloud_sh.y, 256.0))
		if ds.length() > 0.0005:
			cloud_wind = cloud_wind.lerp(ds.normalized(), 0.02).normalized()
		# the masses and their detail each on their own way (800 units: both textures' periods, 400 and 160, no jump)
		var go := ds * CLOUD_PATCH_SPEED + cloud_wind * CLOUD_WIND * minf(delta, 0.1)
		cloud_sh2 += go
		cloud_sh2 = Vector2(fposmod(cloud_sh2.x, 800.0), fposmod(cloud_sh2.y, 800.0))
		cloud_sh3 += go.rotated(0.4) * 1.45
		cloud_sh3 = Vector2(fposmod(cloud_sh3.x, 800.0), fposmod(cloud_sh3.y, 800.0))
	for sm in ground_mats:
		sm.set_shader_parameter("cloud_off", cloud_sh)
		sm.set_shader_parameter("cloud_off2", cloud_sh2)
		sm.set_shader_parameter("cloud_off3", cloud_sh3)


# The two 256-entry tables of the desert clouds (0x2A6F38): two waves each (1 and 3 periods over the table, 6144 and
# 1536 x the game's biased sine S[k] = int((sin(2 pi k / 1024) 65536 + 65536) / 513), / 65536), their phases V x
# ticks / 65536 index units: 1797 and 16384 (columns, 0x425200), 2615 and 14099 (rows, 0x425300).
static func ripple_table(ticks: float, v1: int, v2: int, sn: PackedInt32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(256)
	var p1 := int(floorf(v1 * ticks / 65536.0))
	var p2 := int(floorf(v2 * ticks / 65536.0))
	for i in 256:
		out[i] = ((6144 * sn[(4 * i + p1) & 1023]) >> 16) + ((1536 * sn[(12 * i + p2) & 1023]) >> 16)
	return out


static func ripple_sine() -> PackedInt32Array:
	var sn := PackedInt32Array()
	sn.resize(1024)
	for k in 1024:
		sn[k] = int((sin(TAU * k / 1024.0) * 65536.0 + 65536.0) / 513.0)
	return sn


func _ripple_tables(ticks: float) -> void:
	if ripple_sin.is_empty():
		ripple_sin = ripple_sine()
	var d := ripple_table(ticks, 1797, 16384, ripple_sin) + ripple_table(ticks, 2615, 14099, ripple_sin)
	if ripple_img == null:
		ripple_img = Image.create_from_data(256, 2, false, Image.FORMAT_R8, d)
		ripple_tex = ImageTexture.create_from_image(ripple_img)
	else:
		ripple_img.set_data(256, 2, false, Image.FORMAT_R8, d)
		ripple_tex.update(ripple_img)


func _apply_look() -> void:
	var m := _is_modern()
	if env.sky.sky_material is ShaderMaterial:
		(env.sky.sky_material as ShaderMaterial).set_shader_parameter("modern", m)
	for sm in ground_mats + [mats["water"]]:
		sm.set_shader_parameter("modern", m)
	for c in sky_root.get_children():                   # the sky's pictures (sky_item.gdshader)
		if c is MeshInstance3D and (c as MeshInstance3D).material_override is ShaderMaterial:
			((c as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("modern", m)


# A mission record's pitch (+22, MISS16's crashed ship #20 and MISS3D #18 only): nose up for > 0. The game draws the
# model turned by its entity's pitch word (+0x1D, 0x29B3AC), which the record sets (MISS16's wreck: 3072 in memory,
# 16.9 deg, as in the file); same tilt as the game seen from the south, north and east (audit 65). Kept in live mode
# too (_live_place): the bridge sends no pitch, the wreck was drawn flat there.
const PITCH_SIGN := 1.0
# How high the probes (class 3 types 0-6) fly above the ground: the mission files leave their z at 0 and the map
# viewer has no game to ask (live mode takes the game's own z), and no file of the game gives it (RESSIM 903 / 912 /
# 921 hold the same values for the five types). Measured in the game, entity z minus the ground under it, every 0.5 s
# for a minute (audits 64 and 65): hornet 2 0.1-1.3 (median 0.57), spy 3 2.5-3.9 (3.2), hunter 4 2.5-3.9 (3.2),
# bomber 5 4.9-6.7 (5.8) in MISS16, diver 6 2.5-7.4 (5.9) in MISS13. Their middle:
const PROBE_HOVER := {2: 0.6, 3: 3.2, 4: 3.3, 5: 6.0, 6: 5.9}
const PROBE_HOVER_DEFAULT := 3.0       # types 0 and 1 (camera and explosive probes): in no mission file


# team: the mission's side of its group (1 = the player's, anything else the enemy's); pitch: the mission
# record's (classes 0, 3 and 4; vehicles and building type 0x2F lie on the slope instead, 0x29DD64); state: a decor
# object's picture (1: hit once, its burnt stump; the mission file or the live game say so).
func _add_object(m: Dictionary, cls: int, sub: int, x: float, y: float, heading: float, group: String,
		label: bool, z: float = 0.0, team: int = 0, pitch: float = 0.0, state: int = 0) -> MeshInstance3D:
	var name: String = data.type_name(cls, sub)
	var ground := TNData.height_at(m, x, y)
	# z = height above the ground; the mission files leave it at 0 except for the Nid d'aigle bridge
	# (spanning a ravine): ships then sit on the ground / dock, probes hover as high as their type flies (PROBE_HOVER)
	var lift := z
	var probe := z == 0.0 and cls == 3 and sub <= 6
	var mi := MeshInstance3D.new()
	var top := 0.0
	var ref: Vector2i = objects.ref_for(cls, sub, state) if objects_ok else Vector2i.ZERO
	var no_picture := objects_ok and cls == 0 and state != 0 and ref == Vector2i.ZERO   # (the game draws nothing)
	mi.set_meta("state", state)
	mi.set_meta("type", sub)                 # (a killed soldier's type: _make_corpse)
	var soldier := false
	if cls == 1 and objects_ok:
		var suit := TNObjects.suit_of(sub)
		top = _add_mech(mi) if suit == TNObjects.MECH_SUIT else _add_soldier(mi, suit, _pirate_arms(suit, x, y))
		soldier = top > 0.0
	# "Fumee" (4/61): the game deletes it right after loading it (one puff of 1186, 0.9 s): nothing to draw. The old
	# smoke column (looping for ever) is kept behind FUMEE_COLUMN, at the game's 14 frames a second
	var fumee := cls == 4 and sub == TNObjects.SMOKE_TYPE and objects_ok
	if fumee:
		mi.visible = false
	if fumee and FUMEE_COLUMN:
		var sm: Dictionary = objects.anim(TNObjects.SMOKE_ANIM, pal, pal_key)
		if not sm.is_empty():
			mi.visible = true
			var q := QuadMesh.new()
			q.size = Vector2(SMOKE_WIDTH, SMOKE_WIDTH * sm["size"].y / sm["size"].x)
			q.center_offset = Vector3(0, q.size.y * 0.5, 0)
			mi.mesh = q
			var smat := ShaderMaterial.new()
			smat.shader = SMOKE
			smat.set_shader_parameter("frames", sm["tex"])
			smat.set_shader_parameter("frame_count", sm["frames"])
			smat.set_shader_parameter("fps", 1000.0 / float(objects.fx_def(15).get("ms", 71)))
			mi.material_override = smat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = SMOKE_WIDTH
			top = q.size.y
	if soldier or mi.mesh != null or fumee:
		pass
	elif TNObjects.is_model(ref):
		# lamps (types 56 / 57): their colour and full brightness (tn_objects.gd LAMP_TYPES); 57 waits for the alarm
		var lamp := TNObjects.lamp_state(cls, sub, live_alarm)
		var md: Dictionary = objects.model(ref, pal, pal_key, PackedByteArray(), lamp)
		if not md.is_empty():
			mi.mesh = md["mesh"]
			top = md["height"]
			if md["params"] > 0:
				mi.set_meta("art_ref", ref)              # articulated parts: posed by the live game (_live_arts)
			if lamp != TNObjects.LAMP_NONE:
				mi.set_meta("lamp", [ref, cls, sub])
				mi.add_to_group("lamps")
			if cls == 2 or (cls == 4 and sub == MINE_TYPE):
				mi.set_meta("half", md["half_len"])      # (its pitch on the ground: _ground_pitch)
			if cls == 3 and sub >= SHIP_FIRST and sub <= SHIP_LAST:
				mi.set_meta("foot", _foot_of(md["mesh"], 0.0 if sub == DROPSHIP_TYPE else SHIP_SINK))  # (ship_lift)
	elif TNObjects.is_sprite(ref):
		var sp: Dictionary = objects.sprite(ref, pal, pal_key)
		if not sp.is_empty():
			var q := _sprite_quad(sp, objects.sprite_width(cls, sub) * SPRITE_SCALE, SPRITE_TALL, sprite_hd)
			mi.mesh = q
			if _sprite_anchored(sp):
				mi.set_meta("anchored", true)          # its anchor on the game's point itself (_live_place)
			mi.material_override = _sprite_lit_row(ref, sp, m, _foot_row(m, x, y)) if _sprites_per_index(m) 					else _sprite_lit(ref, sp, _foot_light(m, x, y))   # lit like the vegetation
			_sprite_shadow(mi, ref, sp)
			top = q.size.y
	if probe:                                   # the entity's z, drawn as live draws it: a model at z less its class
		lift = PROBE_HOVER.get(sub, PROBE_HOVER_DEFAULT)   # and type's draw offset, a picture at z (_live_place)
		if objects_ok and TNObjects.is_model(ref):
			lift -= objects.draw_offset(cls, sub)
	# nothing usable in the data (e.g. the biped mech): a box; not for the Fumee the game deletes at load, nor a hit
	# decor whose second picture is none
	if mi.mesh == null and not soldier and not fumee and not no_picture:
		var box := BoxMesh.new()
		match cls:
			0:
				box.size = Vector3(1.2, 1.2, 1.2)
				mi.material_override = mats["decor"]
			1:
				box.size = Vector3(0.5, 1.4, 0.5)
				mi.material_override = mats["friend"] if team == 1 else mats["enemy"]
			2, 3:
				box.size = Vector3(1.4, 0.8, 1.4)
				mi.material_override = mats["friend"] if team == 1 else mats["enemy"]
			_:
				box.size = Vector3(4, 3, 4)
				mi.material_override = mats["building"]
		mi.mesh = box
		top = box.size.y
		lift += box.size.y * 0.5
		top -= box.size.y * 0.5
	mi.position = Vector3(x, ground + lift, y)
	mi.rotation.y = -heading
	if (cls == 2 or (cls == 4 and sub == MINE_TYPE)) and mi.has_meta("half"):   # a vehicle or a mine: pitched with
		# the ground as the game draws it (0x29DD64)
		mi.basis = Basis(Vector3.UP, -heading) * Basis(Vector3(0, 0, 1), _ground_pitch(m, x, y, heading, mi.get_meta("half")))
	elif pitch != 0.0 and TNObjects.is_model(ref) and (cls == 0 or cls == 3 or (cls == 4 and sub != MINE_TYPE)):
		mi.rotate_object_local(Vector3(0, 0, 1), PITCH_SIGN * pitch)   # (models face +X: their side axis is Z)
		mi.set_meta("pitch", PITCH_SIGN * pitch)
	mi.set_meta("lift", lift)
	world.add_child(mi)
	if soldier or TNObjects.is_model(ref):         # (sprites take the light at their foot: _foot_light)
		mi.set_meta("deep_ok", true)
		_apply_deep(mi, m, x, y)
	if label:
		var l := Label3D.new()
		l.text = name if group == "" or group.begins_with("(NULL") or group.begins_with("DEFAULT") else "%s\n[%s]" % [name, group]
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.font_size = 36
		l.pixel_size = 0.02
		l.outline_size = 10
		l.visibility_range_end = 140.0
		l.position = Vector3(0, top + 1.0, 0)
		l.add_to_group("labels")
		l.visible = labels_on
		mi.add_child(l)
	return mi


const PIRATE_SUIT := 9
const CAPTAIN_SUIT := 10
const CAPTAIN_ARM := 12605.0 / 32768.0    # the game's odds for each arm (rand 0..0x7FFF mod 13 < 5)


# The map viewer cannot know which pirates the game gives captain arms (its random draws at mission start, seeded 0,
# depend on every draw before): each arm drawn with the game's odds from the mission and the place, the same at each
# load. Live, the bridge's ARMS packet tells the real ones (_live_arms).
func _pirate_arms(suit: int, x: float, y: float) -> int:
	if suit != PIRATE_SUIT:
		return 0
	var h := hash("%s/%.3f/%.3f" % [mission_tag, x, y])
	var out := 0
	if float(h & 0x7FFF) / 32768.0 < CAPTAIN_ARM:
		out |= 1
	if float((h >> 15) & 0x7FFF) / 32768.0 < CAPTAIN_ARM:
		out |= 2
	return out


# A pirate whose arms the game drew otherwise than the viewer's guess: built again.
func _live_arms(idx: int, arms: int) -> void:
	var node := _live_node(idx)
	if node == null or not node.has_meta("soldier") or node.has_meta("corpse") or int(node.get_meta("suit", -1)) != PIRATE_SUIT:
		return
	if int(node.get_meta("arms", 0)) == arms:
		return
	for part in node.get_meta("soldier"):
		(part[0] as Node).queue_free()
	_add_soldier(node, PIRATE_SUIT, arms)
	node.remove_meta("size")                     # (its standing lengths were reset: its own sizes put back, SLEN)


const LIMB_WPX := 1.0 / 256.0   # a limb sprite's pixel across its bone, in world units (the game's part +4 = 256)


# A suit's limbs for the pose loop (_pose_apply, _bones_long: run for every suit, every frame): its "soldier" parts as
# typed arrays, and what each limb was last given (its view, its cull margin) so that only what changes is sent on.
class SuitParts:
	var segs: Array[MeshInstance3D] = []
	var ja := PackedInt32Array()            # the limb's two joints
	var jb := PackedInt32Array()
	var chain := PackedInt32Array()         # its chain (the game's reference vector for its view)
	var blen := PackedFloat64Array()        # its sprite's pixels between the two joints
	var sizex := PackedFloat64Array()       # its sprite's width
	var long_lim := PackedFloat64Array()    # the bone length past which a pose is not drawn (_bones_long)
	var mirror := PackedByteArray()         # 1: a left limb, drawn mirrored
	var views9 := PackedByteArray()         # 1: a 9-view part (torso)
	var gv := PackedVector2Array()          # the view last given to the limb (limb.gdshader game_view)
	var margin := PackedFloat64Array()      # its cull margin, the same


const LIMB_PULL := 0.05          # a standing suit's limbs drawn this much nearer the camera (_add_soldier)

# The standing suits seen from high above (jumping over them, looking down past the game's limit): limb.gdshader lays
# them out as from a lower eye (its pivot, STEEP). Each frame the suits near the eye and under it more than STEEP_FROM
# get their middle as the pivot of their limbs; the others none (most frames: no suit, nothing set).
var steep_nodes := []                   # every suit made (_add_soldier); freed ones dropped here
const STEEP_FROM := 0.75                # radians up from the suit to the eye (limb.gdshader STEEP.x 0.87, less a margin)
const STEEP_NEAR := 12.0                # units
const STEEP_MID := 0.2                  # the suit's middle over its node (a suit is 0.4 tall)
const STEEP_NEAR_OUT := 1.0             # (on: kept on out to STEEP_NEAR + this: a camera's bob across 12 flipped its limbs)
const STEEP_FROM_OUT := 0.05            # (... and down to STEEP_FROM - this)
var steep_hyst := OS.get_environment("TN_STEEP_HYST") != "0"


func _steep_suits() -> void:
	var eye := camera.global_position
	for k in range(steep_nodes.size() - 1, -1, -1):
		var n = steep_nodes[k]
		if n == null or not is_instance_valid(n):
			steep_nodes.remove_at(k)
			continue
		var on := false
		var mid := Vector3.ZERO
		var own_cam: Camera3D = _own_body_cam(n) if n.has_meta("player_body") else null   # (his own: seen from a side view)
		# (the photo mode: the main camera draws his own suit too, and flies high over suits far away: all of them, at any
		# distance. The shader still checks each camera's own angle)
		if n.is_visible_in_tree() and not n.has_meta("corpse") and (not n.has_meta("player_body") or own_cam != null or photo_on):
			mid = n.global_position + Vector3(0.0, STEEP_MID, 0.0)
			var e: Vector3 = (own_cam.global_position if own_cam != null else eye) - mid
			var held: bool = steep_hyst and bool(n.get_meta("steep", false))
			var near_lim := STEEP_NEAR + (STEEP_NEAR_OUT if held else 0.0)
			var from_lim := STEEP_FROM - (STEEP_FROM_OUT if held else 0.0)
			on = (photo_on or e.length() < near_lim) and e.y > 0.0 and asin(clampf(e.y / maxf(e.length(), 1e-5), -1.0, 1.0)) > from_lim
		var was: bool = n.get_meta("steep", false)
		if not on and not was:
			continue
		n.set_meta("steep", on)
		var sp: SuitParts = n.get_meta("sp")
		var pv := Vector4(mid.x, mid.y, mid.z, 1.0) if on else Vector4.ZERO
		for seg in sp.segs:
			if is_instance_valid(seg):
				seg.set_instance_shader_parameter("pivot", pv)

# Power suit in its standing pose (see TEMPLATE_POSE); the limbs become children of holder.
# Joints of skeletons 884 / 885: 0/1 toes, 2/3 ankles, 4/5 knees, 6/7 hips, 8 pelvis, 9 neck,
# 10/11 shoulders, 12/13 elbows, 14/15 hands. Returns the suit height (0 when it has no sprites).
# arms: a pirate's (suit 9) captain arms, bit 0 the right one (segments 3, 4), bit 1 the left (9, 10): the game draws
# each, at the pirate's creation, with the captain's sprites (suit 10) 5 times in 13 (0x27F150).
func _add_soldier(holder: Node3D, suit: int, arms := 0) -> float:
	var segs: Array = objects.skeleton(suit)
	var limbs := {}                                    # segment index -> its limb
	var lsuit := {}                                    # segment index -> the suit its sprites come from
	for k in segs.size():
		var sg: Array = segs[k]
		var es := suit
		if suit == PIRATE_SUIT and ((k in [3, 4] and arms & 1) or (k in [9, 10] and arms & 2)):
			es = CAPTAIN_SUIT
		var ld: Dictionary = objects.limb(es, sg[2], pal, pal_key)
		if ld.is_empty():
			return 0.0
		limbs[k] = ld
		lsuit[k] = es
	var p := _soldier_pose(suit, segs, limbs)
	var parts := []
	for k in segs.size():
		var sg: Array = segs[k]
		var ld: Dictionary = limbs[k]
		var seg := MeshInstance3D.new()
		seg.mesh = _limb_quad(ld)
		seg.material_override = _limb_mat(lsuit[k], sg[2], ld)
		# a left limb: the right one's sprite, mirrored (per instance: both sides share the material)
		seg.set_instance_shader_parameter("mirror", 1.0 if int(sg[3]) & 1 else 0.0)
		# drawn a little nearer the camera than they are (limb.gdshader pull), every limb by the same amount: their
		# order is the game's, by the depth of each bone's middle (its sort 0x315E60: the sum of the two joints' depths,
		# far to near; feet or shins pulled more than the rest covered what the game paints over them). (0.25 for
		# the whole suit: one just behind a wall showed through it.) A foot reaching under the ground: lifted, there
		(seg.material_override as ShaderMaterial).set_shader_parameter("pull", LIMB_PULL)
		seg.set_instance_shader_parameter("foot", 1.0 if maxi(sg[0], sg[1]) <= 3 else 0.0)
		seg.set_instance_shader_parameter("bone_px", float(ld["len"]))   # (its depth: the middle of its bone, limb.gdshader)
		holder.add_child(seg)
		parts.append([seg, sg[0], sg[1], float(ld["len"]), float(ld["size"].x), _part_scale(suit, sg[2]), int(sg[4])])
	var sp := SuitParts.new()
	for part in parts:
		sp.segs.append(part[0])
		sp.ja.append(part[1])
		sp.jb.append(part[2])
		sp.chain.append(part[6])
		sp.blen.append(part[3])
		sp.sizex.append(part[4])
		sp.long_lim.append(BONE_LONG * float(part[3]) / 256.0 * float(part[5]))
		sp.mirror.append(1 if float((part[0] as MeshInstance3D).get_instance_shader_parameter("mirror")) > 0.5 else 0)
		var pm := (part[0] as MeshInstance3D).material_override as ShaderMaterial
		sp.views9.append(1 if pm != null and int(pm.get_shader_parameter("view_count")) < 16 else 0)
		sp.gv.append(Vector2(-9.0, -9.0))       # (none given yet)
		sp.margin.append(-1.0)
	holder.set_meta("sp", sp)
	steep_nodes.append(holder)
	pose_pending.erase(holder)
	holder.set_meta("soldier", parts)
	holder.set_meta("suit", suit)
	holder.set_meta("arms", arms)
	holder.set_meta("leg_rest", [p[6].distance_to(p[4]), p[4].distance_to(p[2]), p[7].distance_to(p[5]),
			p[5].distance_to(p[3])])          # thighs and shins standing (see _leg_lengths)
	holder.set_meta("stand", p)              # and its arms (_arms_back)
	return _pose_soldier(holder, p) + 0.1


# Facing of a left / right pair of joints, in node axes (forward = +X, right = +Z): level, square to the pair.
func _facing(left: Vector3, right: Vector3) -> Vector3:
	var r := right - left                             # (right, up, forward)
	var f := r.cross(Vector3.UP)
	f.y = 0.0
	if f.length() < 0.0001:
		return Vector3(1, 0, 0)
	f = f.normalized()
	return Vector3(f.z, 0.0, f.x)


# The views the game's limb drawer 0x2F6C50 picks for a suit's limbs (live: the bridge's reference vectors, 'refs'
# meta, taken once): n = (eye -> joint a) x bone, normalized, X = asin(n . R) through its 64-step table (0x30FB60),
# R the reference vector of the limb's chain (skeleton byte 2; the suit's record +0x26F, 12 bytes a chain);
# (eye -> joint a) . R > 0: 90 deg - X, else 270 deg + X, in 16 views rounded; a left limb (flags bit 0) takes
# (16 - v) & 15 mirrored, a 9-view torso 16 - v mirrored past 8. Worked out in the suit's own frame (the bridge's
# (right, up, forward), a turn of the game's: the same cross products; refs[0] = -1 when it is upside down), in
# _pose_apply; without refs every limb takes the view of its front (limb.gdshader).
# The eye in the suit's frame, where it is now (null without refs).
func _pose_eye(holder: Node3D, refs: Array) -> Variant:
	if refs.size() != 6 or not holder.is_inside_tree():
		return null
	var cam: Camera3D = _own_body_cam(holder)
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return null
	var e := _node_axes(holder.global_transform.affine_inverse() * cam.global_position)
	e.y /= SUIT_SQUASH
	return e


# The camera the player's own body is seen by. Its layer (PLAYER_LAYER) is drawn by the side views only (the drone's
# panel, a squadmate's view looking back at him), but its limbs' views (game_view, shared by every viewport) and its
# steep layout were picked from the main camera: his eye, inside his own suit, the torso seen from its own neck (from
# its side), each leg and arm another way. Seen from the drone his suit came out turned about (skw, 12/12/2026). The
# nearest side view that draws it now; null when the main camera draws it (the photo mode, the film's flying camera)
# or no side view shows it (the views as before). The co-op guest's own panels (his drone's camera, the VIEW page:
# guest_equipment.gd, coop_panels.gd) are not side views here: their cameras are in the group OWN_VIEWS, counted
# while their picture is drawn.
const OWN_VIEWS := "own_body_views"


func _own_body_cam(holder: Node3D) -> Camera3D:
	if photo_on or not holder.has_meta("player_body") or (camera.cull_mask & PLAYER_LAYER) != 0:
		return null
	var cams := []
	for panel in sub_views:
		var sv: Dictionary = sub_views[panel]
		if (sv["rect"] as TextureRect).is_visible_in_tree():
			cams.append(sv["cam"])
	for c in get_tree().get_nodes_in_group(OWN_VIEWS):
		var svp := (c as Node).get_viewport() as SubViewport
		if svp != null and svp.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			cams.append(c)
	var best: Camera3D = null
	var bd := INF
	for c in cams:
		var cam := c as Camera3D
		if cam == null or not cam.is_inside_tree() or (cam.cull_mask & PLAYER_LAYER) == 0:
			continue
		var d := cam.global_position.distance_squared_to(holder.global_position)
		if cam.is_position_behind(holder.global_position + Vector3(0.0, STEEP_MID, 0.0)):
			continue                                     # (one that cannot see him at all never poses his limbs: a far
														# VIEW page camera, his suit behind it, 12/12/2026)
		if d < bd:
			bd = d
			best = cam
	return best


# The photo mode holds the scene still: the suits' own steps and the game's poses stop with it, and each limb kept the
# view picked when it was last posed, from the camera of that moment: the player's eye. Seen from behind or from a side
# his own suit showed its front pictures (chest, toe caps), turned about; the others the same, as seen from where he
# stood. While it is on, every suit's views are picked again each frame from the photo camera, its pose kept; for a
# suit laid out as from a lower eye (its pivot, _steep_suits) from that eye, as limb.gdshader lays it out.
const STEEP_LAY := Vector2(0.87, 1.05)  # limb.gdshader STEEP


func _photo_views() -> void:
	_steep_suits()                                   # (the camera has just moved: _photo_update)
	var cp := camera.global_position
	var fw := -camera.global_transform.basis.z
	for n in steep_nodes:
		if n == null or not is_instance_valid(n) or not n.is_visible_in_tree() or not n.has_meta("pose_at"):
			continue
		var pa: Array = n.get_meta("pose_at")
		if (pa[1] as Array).size() != 6:
			continue                                 # (no reference vectors: the shader picks its views per camera)
		var at := cp
		if n.get_meta("steep", false):
			at = _steep_eye(n.global_position + Vector3(0.0, STEEP_MID, 0.0), cp, fw)
		var e := _node_axes(n.global_transform.affine_inverse() * at)
		e.y /= SUIT_SQUASH
		_pose_apply(n, pa[0], pa[1], e)


# the lower eye limb.gdshader lays a steeply seen suit out from (its vertex(): cv), once past the middle of its blend
func _steep_eye(mid: Vector3, cp: Vector3, fw: Vector3) -> Vector3:
	var e := cp - mid
	var d := e.length()
	if d <= 0.05:
		return cp
	var el := asin(clampf(e.y / d, -1.0, 1.0))
	if el <= STEEP_LAY.x + 0.06:
		return cp
	var elv := STEEP_LAY.x + (STEEP_LAY.y - STEEP_LAY.x) * tanh((el - STEEP_LAY.x) / (STEEP_LAY.y - STEEP_LAY.x))
	var fh := Vector2(fw.x, fw.z)
	fh = fh.normalized() if fh.length() > 1e-4 else Vector2(0.0, -1.0)
	var hd := (Vector2(e.x, e.z) - fh * 0.05 * d).normalized()
	return mid + Vector3(hd.x * cos(elv), sin(elv), hd.y * cos(elv)) * d


# The photo mode's pause also froze each suit as the game posed it for the player's eye: beyond ~8.5 units of him (16
# of its pixels) its knees half way between hip and ankle, the feet flat, the arms hanging, forearms straight ahead
# (suit_gait.gd detail), and the suits on Uplink's own steps the same (_gait_game: as the game would draw them). The
# photo camera flies up to them: they stood stiff. Once the game is paused (clock_stop), every suit in sight is posed
# again at that moment as the game draws one up close: its walk taken over from the pose drawn (the ankles, hips and
# pelvis where they are, the knees solved, the arms swung from the feet and lifted to their aim), or for a suit on its
# own steps a copy of them, all of it at once (no easing, no cross-fade: both run on the stopped clock and would hold
# the pose drawn). A suit that comes into sight meanwhile, the same as it comes. The suits the game drew in full
# keep its pose (aiming, crouching, dying), the player's own body its own. Leaving, each one gets back the pose it had
# and the game's poses and their steps go on as before (the walk itself was not touched). Not in the film benchmark
# (its suits are on their own steps in full, _gait_wanted) nor without the game's walk (TN_GAIT=old, no GAIT).
const PHOTO_FULL := 15                   # suit_gait.gd detail: above, the game solves the knees and swings the arms
var photo_eye := Vector3.ZERO            # the player's eye when the photo mode began
var photo_posed := {}                    # suit -> its pose before ([joints, refs]), or null: left as it was


func _photo_repose() -> void:
	if clock_stop < 0 or current.is_empty() or not game_gait:
		return
	var m: Dictionary = current["map"]
	var now := _ticks()
	for node in live_nodes + live_extra.values():
		if node == null or not is_instance_valid(node) or not node.visible or not node.has_meta("soldier") \
				or photo_posed.has(node):
			continue
		photo_posed[node] = null
		if node.has_meta("player_body") or node.has_meta("corpse") or not node.has_meta("leg_rest") \
				or not node.has_meta("gk") or not node.has_meta("pose_at"):
			continue
		_pose_flush(node)
		var gk: Array = node.get_meta("gk")
		var st: Dictionary = node.get_meta("gait", {})
		var sg: RefCounted = st.get("sg")
		var xf: Transform3D = node.global_transform
		if sg != null:
			sg = _gait_copy(sg)                      # (its own steps: a copy, theirs go on as they were afterwards)
			xf.origin.y = float(node.get_meta("gait_y", xf.origin.y))   # (as _gait_game laid it, _y_ease on top)
		else:
			var gv: PackedFloat32Array = gk[0]
			var far := maxf(node.global_position.distance_to(photo_eye), 0.5)
			if roundi(live_lod * (gv[0] + gv[18]) / far) > PHOTO_FULL:
				continue                             # (drawn in full by the game: its own pose)
			var jn := _joints_now(node)
			if jn.size() != 16:
				continue
			var arr := []
			for j in 16:
				var w: Vector3 = jn[j]
				arr.append(Vector3(w.x, w.z, w.y))
			sg = SuitGait.new()
			sg.ground = func(x: float, y: float) -> float: return TNData.height_at(m, x, y)
			sg.setup(gk[0], gk[1], gk[2], false)
			sg.take_over(arr, -node.rotation.y, 0.0, _unit_velocity(node, now), gk[3], gk[4], gk[5])
			sg.aim = (gk[6] as PackedFloat32Array).duplicate()
			sg.stand = gk[7]
			for leg in 2:                            # (a foot in a step: where the game has it, not where the
				if int(sg.l_state[leg]) == 1:        # step taken up would put it)
					sg.l_from[leg] = arr[2 + leg]
					sg.l_to[leg] = arr[2 + leg]
					sg.l_lift[leg] = 0.0
		sg.detail = SuitGait.FULL
		sg.d_now = -1e9                              # (the pose itself, no easing: suit_gait.gd _display)
		sg.pose()
		var jj: Array[Vector3] = sg.D
		var inv: Transform3D = xf.affine_inverse()
		var q := []
		for j in 16:
			var l: Vector3 = inv * Vector3(jj[j].x, jj[j].z, jj[j].y)
			q.append(Vector3(l.z, l.y / SUIT_SQUASH, l.x))
		var rf: Array = [-1.0]
		for v in sg.refs():
			var lv: Vector3 = inv.basis * Vector3(v.x, v.z, v.y)
			rf.append(Vector3(lv.z, lv.y, lv.x))
		var p := _leg_lengths(q, node.get_meta("leg_rest"))
		if _bones_long(node, p):
			continue
		photo_posed[node] = node.get_meta("pose_at")
		node.set_meta("photo_pose", true)
		_pose_apply(node, p, rf, _pose_eye(node, rf))


# leaving the photo mode: each suit posed again as it was (the game's poses and its steps take over from the next frame)
func _photo_unpose() -> void:
	for node in photo_posed:
		var pa = photo_posed[node]
		if pa == null or not is_instance_valid(node):
			continue
		node.remove_meta("photo_pose")
		_pose_apply(node, pa[0], pa[1], _pose_eye(node, pa[1]))
	photo_posed.clear()


# a copy of a suit's own steps (suit_gait.gd: every value of it, its arrays copied)
func _gait_copy(sg: RefCounted) -> RefCounted:
	var c: RefCounted = SuitGait.new()
	for pr in sg.get_property_list():
		if int(pr["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v = sg.get(pr["name"])
			if v is Array or v is PackedFloat32Array:
				v = v.duplicate()
			c.set(pr["name"], v)
	return c


# A pose without the game's reference vectors (live: the co-op host's suit in the guest's window, a rest pose): the
# ones the game's walk gives a suit standing straight, its side vector for every chain (suit_gait.gd refs), so that
# its limbs take their views by the game's rule too (the feet above all: by the shader's own rule a foot pointing
# at the camera took any view).
const REFS_OWN := [-1.0, Vector3(-1, 0, 0), Vector3(-1, 0, 0), Vector3(-1, 0, 0), Vector3(-1, 0, 0), Vector3(-1, 0, 0)]


func _pose_refs(holder: Node3D) -> Array:
	var refs: Array = holder.get_meta("refs", [])
	holder.remove_meta("refs")
	# (not for a suit still being built, outside the scene tree: it has no place to see the camera from yet; its first
	# pose takes the views of its front, limb.gdshader, the next one, a frame later, these)
	if refs.size() != 6 and live and holder.is_inside_tree() and not holder.has_meta("corpse"):
		return REFS_OWN
	return refs


# Poses given but not yet put on the limbs (_pose_later): holder -> [joints, refs, eye]. Live, a suit is given the
# game's pose (_live_units) and, right after, its eased one (_unit_smooth): the first one never showed and cost as
# much as the second. It now waits here: thrown away when another pose takes its place, put on the limbs otherwise
# (_pose_flush_all, before anything reads or draws them).
var pose_pending := {}


# Puts a soldier's limbs on its 16 joints, (right, up, forward) from the ground under it: its pose at load, then
# in live mode the game's own joints every frame (walking, arms, aiming). Returns the highest joint.
func _pose_soldier(holder: Node3D, p: Array, knees_given := false) -> float:
	if holder.has_meta("leg_rest") and not holder.has_meta("corpse") and not knees_given:
		p = _leg_lengths(p, holder.get_meta("leg_rest"))
	# last guard: a bone far longer than its limb (joints the game left where it last drew the suit) is not drawn, the
	# suit keeps its previous pose (each sprite is scaled by its bone: such a limb came out several times too big)
	if _bones_long(holder, p):
		_pose_flush(holder)
		return -1.0
	pose_pending.erase(holder)
	var refs := _pose_refs(holder)
	return _pose_apply(holder, p, refs, _pose_eye(holder, refs))


# The same, put on the limbs later (_pose_flush_all) unless another pose comes first.
func _pose_later(holder: Node3D, p: Array, knees_given := false) -> void:
	if holder.has_meta("leg_rest") and not holder.has_meta("corpse") and not knees_given:
		p = _leg_lengths(p, holder.get_meta("leg_rest"))
	if _bones_long(holder, p):
		_pose_flush(holder)
		return
	var refs := _pose_refs(holder)
	pose_pending[holder] = [p, refs, _pose_eye(holder, refs)]


func _pose_flush(holder: Node3D) -> void:
	if pose_pending.is_empty():
		return
	var pd = pose_pending.get(holder)
	if pd != null:
		pose_pending.erase(holder)
		_pose_apply(holder, pd[0], pd[1], pd[2])


func _pose_flush_all() -> void:
	if pose_pending.is_empty():
		return
	for holder in pose_pending:
		if is_instance_valid(holder):
			var pd: Array = pose_pending[holder]
			_pose_apply(holder, pd[0], pd[1], pd[2])
	pose_pending.clear()


func _pose_apply(holder: Node3D, p: Array, refs: Array, eye) -> float:
	var sp: SuitParts = holder.get_meta("sp")
	holder.set_meta("pose_at", [p, refs])           # (the photo mode picks its views again from it, _photo_views)
	var segs := sp.segs
	var ja := sp.ja
	var jb := sp.jb
	var chain := sp.chain
	var blen := sp.blen
	var sizex := sp.sizex
	var mirror := sp.mirror
	var views9 := sp.views9
	var gvl := sp.gv
	var marg := sp.margin
	var changed := false
	var top := 0.0
	# the body's right, which sets each limb's front (the views turn around the bone): the hips' line for the legs
	# and feet, the shoulders' for the torso and arms (joints 6 / 7 hips, 10 / 11 shoulders). Front = right x bone:
	# a leg hanging down faces forward, a foot (the same leg turned forward at the ankle) faces up
	var d_hips: Vector3 = p[7] - p[6]
	var d_top: Vector3 = p[11] - p[10]
	var r_hips := Vector3(d_hips.z, d_hips.y, d_hips.x)      # (pose axes -> node axes: _node_axes)
	var r_top := Vector3(d_top.z, d_top.y, d_top.x)
	# live, a pose the game drew: each limb's view picked as the game does, from its chain's reference vector (above);
	# the suit's own steps and the map viewer: from the limb's front below (limb.gdshader)
	var views: bool = eye != null
	var e := Vector3.ZERO
	var hand := 0.0
	if views:
		e = eye
		# (the sign: seen from the front the game shows the chest, the toes and the muzzles, view 8; with the other
		# sign every limb took view 0, its back, and its front from behind: fronts and backs swapped, sides right)
		hand = float(refs[0])
	for i in segs.size():
		var ai := ja[i]
		var bi := jb[i]
		var a: Vector3 = p[ai]
		var b: Vector3 = p[bi]
		var ab := b - a
		var gview := Vector2(-1.0, 1.0)
		if views and chain[i] < 5:
			var v := a - e
			var nn := v.cross(ab)
			var rv: Vector3 = refs[1 + chain[i]]
			var c := 0.0 if nn.length() < 1e-6 else hand * nn.normalized().dot(rv)
			var q := asin(floorf(clampf(c, -1.0, 1.0) * 64.0) / 64.0) / (PI / 2.0)
			var psi := 4.0 - 4.0 * q if v.dot(rv) > 0.0 else 12.0 + 4.0 * q
			var vw := int(floorf(psi + 0.5)) & 15
			var f := 1.0
			if mirror[i] != 0:
				vw = (16 - vw) & 15
				f = -1.0
			if views9[i] != 0 and vw > 8:
				vw = 16 - vw
				f = -f
			gview = Vector2(vw, f)
		var ga := Vector3(a.z, a.y, a.x) * Vector3(1.0, SUIT_SQUASH, 1.0)
		var gb := Vector3(b.z, b.y, b.x) * Vector3(1.0, SUIT_SQUASH, 1.0)
		var dir := Vector3(ab.z, ab.y, ab.x)             # (scale from the true bone)
		var dl := dir.length()
		var sc: float = maxf(dl, 0.001) / blen[i]
		var yn := dir.normalized() if dl > 0.0001 else Vector3.DOWN
		var r: Vector3 = r_hips if maxi(ai, bi) <= 8 else r_top
		var side := r - yn * r.dot(yn)
		if side.length() < 0.2 * r.length():             # bone along the body's right (arm held out sideways):
			side = (Vector3.UP - yn * yn.y) * signf(r.dot(yn))   # its front is still the body's forward
		side = side.normalized()
		var xn := side.cross(yn).normalized()
		var seg := segs[i]
		# across the bone: the game's fixed 1/256 unit a sprite pixel (limb.gdshader), not the bone's scale
		var xf := Transform3D(Basis(xn * LIMB_WPX, yn * sc, xn.cross(yn) * LIMB_WPX), ga)
		if seg.transform != xf:
			seg.transform = xf
		if gvl[i] != gview:
			seg.set_instance_shader_parameter("game_view", gview)
			gvl[i] = gview
			changed = true
		var cm := maxf(sizex[i] * LIMB_WPX, blen[i] * sc)
		if marg[i] != cm:
			seg.extra_cull_margin = cm
			marg[i] = cm
			changed = true
		top = maxf(top, maxf(ga.y, gb.y))
	if changed:
		sp.gv = gvl
		sp.margin = marg
	return top


# The game rewrites a suit's toes, ankles, hips, pelvis and neck every frame but its knees, shoulders, elbows and
# hands only when it draws the suit: the player's own (never drawn, seen from inside) and the ones the bridge reads
# between two game frames lag behind, and the walk replayed for the far suits (walk_anim.py, learnt from such poses,
# often another type's) keeps them: thighs and shins from 0.4 to 1.5 x their length along a stride (each limb sprite,
# stretched to its bone, grew and shrank), arms off the shoulders. Each knee is put back from the hip and the ankle, two
# bones of the suit's standing length bent forwards, every frame (only the stretched ones, and the bones jumped from
# one way to the other: spasms). A suit walking on its own steps lowers its pelvis to keep within LEG_REACH (_gait).
const LEGS := [[6, 4, 2, 0], [7, 5, 3, 1]]     # hip, knee, ankle, toe (left, right)
const LEG_REACH := 0.98
const LEG_SOFT := 0.04
const LEG_KEEP := 0.04


func _leg_lengths(p: Array, rest: Array) -> Array:
	var q := p                                       # (copied when a knee is put back: most poses come as they are)
	var copied := false
	for s in 2:
		var leg: Array = LEGS[s]
		var l1: float = rest[2 * s]
		var l2: float = rest[2 * s + 1]
		var hip: Vector3 = q[leg[0]]
		var d: Vector3 = (q[leg[2]] as Vector3) - hip
		var dl := d.length()
		if l1 <= 0.0 or l2 <= 0.0 or dl < 0.001:
			continue
		# a knee the game has just drawn already sits a thigh from the hip and a shin from the ankle (within 1.5 %
		# measured): kept as it is, whichever way it bends (a stride's leg turned out, a foot up on a step); only the
		# stale ones are put back
		var gk: Vector3 = (q[leg[1]] as Vector3) - hip
		if absf(gk.length() / l1 - 1.0) < LEG_KEEP and absf(((q[leg[2]] as Vector3) - (q[leg[1]] as Vector3)).length() / l2 - 1.0) < LEG_KEEP:
			continue
		var dn := d / dl
		# near a straight leg the knee's bend changes fast with the reach (a standing suit, its ankle a hair nearer or
		# farther each frame: the knee jumped from straight to bent, it stuttered in place): over the last LEG_SOFT of
		# the reach it straightens smoothly, never quite (the shin a hair longer to the ankle)
		var full := l1 + l2
		var soft := full * LEG_SOFT
		if dl > full - soft:
			dl = full - soft + soft * (1.0 - exp(-(dl - full + soft) / soft))
		var a := (l1 * l1 - l2 * l2 + dl * dl) / (2.0 * dl)
		var fw := Vector3(0, 0, 1) - dn * dn.z          # (pose axes: right, up, forward)
		fw = fw.normalized() if fw.length() > 0.001 else Vector3(0, 0, 1)
		# towards the game's own knee when it is clearly bent and not backwards (a stride, a crouch turned aside)
		var gp := gk - dn * gk.dot(dn)
		if gp.length() > 0.25 * l1 and gp.normalized().dot(fw) > 0.0:
			fw = gp.normalized()
		if not copied:
			q = p.duplicate()
			copied = true
		q[leg[1]] = hip + dn * a + fw * sqrt(maxf(l1 * l1 - a * a, 0.0))
	return q


# Suits walking on their own steps. The game animates only the suits it draws up close: the far ones keep a frozen
# pose it slides along with them (their ankles, hips and pelvis rewritten every frame, always in the same place: the
# game shows them gliding too, unseen at its size), and the player's own (never drawn, seen from inside) only gets its
# feet moved from one footfall to the next. Those suits (the player's; one without a pose from the game for GAIT_STALE
# ms, the bridge leaving out the ones the game has not just drawn; and for GAIT_BACK ms after) walk on their own steps
# instead: the
# feet one after the other, each planted on the ground until the body has moved on, set down ahead of its hip and
# lifted as far behind it, at the cadence of a long stride (GAIT_STRIDE: faster, longer steps, both feet off the
# ground a moment between them, a run); when it stops, the foot left behind steps up to its place (the one ahead
# stays within GAIT_REST of the leg), and turning on the spot, the feet follow. The pelvis as standing, lowered as
# far as a long stride needs (at most GAIT_DROP of the leg); the knees from the hips and ankles (_leg_lengths); the
# upper body as standing, leaning a little at speed, the shoulders turning against the hips and the arms swinging
# against the legs. In the air (a jump) the legs hang under it. Suits the game draws keep its own pose (aiming,
# crouching, dying), cross-faded from and to their steps (_pose_suit), except the far ones it draws in its simplified
# walk (_far_simple: those walk on their own steps in full; a far one it draws in any other pose keeps that pose).
const ARM_TOL := 0.15                          # an arm's bone against the other arm's (_arms_off)
const GAIT_STALE := 250                        # ms without a pose from the game
const GAIT_STALE_MOVING := 100                 # the same for a suit that moves (it slides, its legs still, meanwhile; a
										# suit the game draws has a pose under 40 ms old 98.7 % of the time)
const GAIT_BACK := 400                         # ms of its poses again before they are drawn
const GAIT_STRIDE := 2.6                       # legs covered by a cycle, a step of each foot (the game's walk: 4.3,
const GAIT_CYCLE := Vector2(0.55, 1.3)         # its feet sliding); a cycle's duration (s), the quickest, the slowest
const GAIT_DUTY := 0.6                         # a foot planted at most this share of the cycle (walking: both down a
const GAIT_HALF := 0.45                        # while), at most this share of the leg ahead of its hip, as far behind
const GAIT_ADJUST := 0.35                      # a step back to its place, stopped (s)
const GAIT_REST := 0.45                        # stopped: a foot this far ahead of its place stays (share of the leg)
const GAIT_TURN := 0.6                         # a foot set down with the suit facing this far (radians) away steps
const GAIT_LIFT := 0.16                        # a foot's lift mid-step, share of the leg
const GAIT_DROP := 0.14                        # the pelvis lowered at most this share of the leg
const GAIT_AIR := 0.3                          # its feet this share of the leg above the ground: in the air
const GAIT_FEET := 0.034                       # a suit's feet below its entity (its height minus the game's
										# draw offset, 0.146: the same feet as when it was 0.06 below the entity - 0.12)
const GAIT_LEAN := 0.12                        # forward lean at full speed (radians)
const GAIT_NEAR := 12.0                        # its steps every frame nearer the camera (~28 us each), else GAIT_FAR_HZ
const GAIT_FAR_HZ := Vector2(60.0, 30.0)       # times a second, the second one beyond GAIT_FAR
const GAIT_FAR := 50.0
const WALK_ARMS := 0.45                        # arm swing for the leg's (opposite side)
const WALK_TWIST := 0.12                       # shoulders against the hips
const WALK_EASE := 8.0                         # the upper body's swing eased (rate a second)
const POSE_FADE := 250.0                       # ms: from the game's pose to its own steps and back


# A pose read while the game was writing it (a bridge that cannot wait for the gap between two pictures): an arm's
# bone is not the other arm's. (Every bone was held to the suit's own lengths, thighs and shins to 10 %: the game's
# legs have no fixed length, the knee is put half way with both bones stretched or squeezed to fit, 0.06 to 0.2 for
# 0.115 standing, so a suit crouching, kneeling to fire or striding out never passed, nor the Hog clones at all, and
# stood on its own steps as a statue while the game moved it. A pose the game has not just drawn is left out by the
# bridge, which sees the joints the game only writes when it draws.)
func _arms_off(p: Array) -> bool:
	for pair in [[[10, 12], [11, 13]], [[12, 14], [13, 15]]]:
		var a := (p[pair[0][0]] as Vector3).distance_to(p[pair[0][1]])
		var b := (p[pair[1][0]] as Vector3).distance_to(p[pair[1][1]])
		if absf(a - b) > ARM_TOL * maxf(a, b):
			return true
	return false


# a bone far longer than its limb's sprite (_pose_soldier does not draw such a pose; the game's own legs go up to
# 1.7 x their standing length in a long stride)
const BONE_LONG := 2.0


func _bones_long(node: Node3D, p: Array) -> bool:
	var sp: SuitParts = node.get_meta("sp")
	var ja := sp.ja
	var jb := sp.jb
	var lim := sp.long_lim                           # (BONE_LONG x the sprite's pixels / 256 x the suit's size)
	for i in ja.size():
		if ((p[jb[i]] as Vector3) - (p[ja[i]] as Vector3)).length() > lim[i]:
			return true
	return false


# A soldier's own bone lengths, read by the bridge in its game record (thigh, shin, upper arm, forearm, torso, reach):
# the knees are put back with the thigh and shin as they are (the game draws its suits with exactly these bones; its
# hip to ankle, 0.9 x their sum standing, bends the knees: with bones of 0.9 x a crouching suit's legs came out
# straight); its feet stay at their file length.
func _live_size(node: Node3D, sz: Array) -> void:
	node.set_meta("size", sz)
	if node.has_meta("corpse") or not node.has_meta("stand"):
		return
	var th: float = float(sz[0])                 # (the bones the game draws its suits with: standing, its hip to ankle is
	var sh: float = float(sz[1])                 # LEG_STAND x their sum, the knees a little bent)
	node.set_meta("leg_rest", [th, sh, th, sh])


func _gait_wanted(node: Node3D, now: int) -> bool:
	if not node.has_meta("leg_rest") or node.has_meta("corpse"):
		return false
	# The film benchmark's flying camera: every suit on its own steps. The game poses a suit for ITS player's eyes:
	# beyond 8.5 units of him the knees are not solved, the feet flat, the arms hang (suit_gait.gd detail), and out of
	# his view not at all. The camera here flies close to suits that were far from him: they looked stiff (seen by
	# skw, 11/12/2026).
	if bench_fly and game_gait and node.has_meta("gk"):
		return true
	if _far_simple(node):
		return true
	return node.has_meta("player_body") or \
			now - int(node.get_meta("jt", -100000)) > _gait_stale(node, now) or now - int(node.get_meta("jt0", -100000)) < GAIT_BACK


# Far suits in full (on unless TN_FAR_POSE=0). The game poses a suit by its size on ITS screen (suit_gait.gd detail,
# 320 x 200 or TN+'s 848 x 480): under 16 of its pixels, past ~8.5 units of its player, the knees stay half way
# between hip and ankle, the feet flat, the arms hang with the forearms straight ahead. Its own screen is small enough
# to hide it; Uplink's is not: every soldier past 8 units walked stiff-legged, arms dangling (13/12/2026). Such a suit
# now walks on its own steps (_gait_game, the game's walk ported) in full: its knees solved, its arms swung by the
# opposite foot and lifted to their aim, as the game draws its near ones.
# Its size on the game's screen is not sent per suit: live_lod (the game's pixels for 1 unit at 1 unit, measured by
# the bridge on the suits it draws) x its height / its straight distance from the game's player. That distance is
# never shorter than the depth the game divides by, so the estimate is never above the game's: no simplified suit is
# missed. FAR_OWN_IN / FAR_OWN_OUT: a margin (two pixels over the game's 16, and back only under 20: no flipping
# between the two poses at that distance). TN_FAR_POSE=steps: the full walk for the suits already on their own steps
# only (out of the game's view), the far ones it poses as it poses them.
# Only its simplified walk is replaced (review of 13/12/2026): a far suit the game draws in any other pose (a death
# fall, a stagger, anything but that walk: _pose_far_walk false) keeps the game's pose, and for FAR_KEEP_MS after the
# last such pose (no flipping between the two on a pose or two). TN_FAR_POSE_KEEP=0: every far suit on its own steps.
# The co-op guest's window does the same as the host's: the game poses for the host's eyes, so there the distance is
# from the host's suit (coop_own_suit), and the poses it gets are the host's game's.
# CPU: such a suit walked in full 60 times a second (~30 us each); beyond GAIT_NEAR now FAR_OWN_HZ times
# (TN_FAR_POSE_HZ=0: as the other suits on their steps).
var far_pose := OS.get_environment("TN_FAR_POSE") != "0"
var far_take := far_pose and OS.get_environment("TN_FAR_POSE") != "steps"
var far_keep := OS.get_environment("TN_FAR_POSE_KEEP") != "0"
var far_cap := OS.get_environment("TN_FAR_POSE_HZ") != "0"
const FAR_OWN_IN := 18.0                       # under this size on the game's screen (its pixels): on its own steps
const FAR_OWN_OUT := 20.0                      # ... and back on the game's pose only over this one
const FAR_KEEP_MS := 300                       # the game's own pose kept this long after its last one not its walk
const FAR_WALK_TOL := 0.03                     # a share of the bone: the simplified walk's knees and arms read back
const FAR_OWN_HZ := 30.0                       # their steps this often a second beyond GAIT_NEAR (_gait_update)
var far_eye_frame := -1
var far_eye := Vector3.ZERO
# The co-op guest's window (TN_COOP_GAIT_DRAWN=0: off; the host's and solo untouched): its allies glided, their legs
# still while their bodies moved on, and far ones walked stiff (seen by him, 14/12/2026). Their steps took their speed
# from the packets' moves only, back to nothing after a view gap while the suit drawn (eased, led) went on: now from the
# suit as drawn then (_gait_game, gait_drawn_vel). A suit new in the list waited for the next GAIT (0.5 to 1 s) for its
# walk, on the game's simplified one meanwhile: given the last one at once (_gaits_apply). And the game's player lost
# (the host's suit not in the list a moment) was the guest's own camera: where the host's suit was last (_far_eye).
var gait_drawn := OS.get_environment("TN_COOP_GAIT_DRAWN") != "0"
var far_eye_host := Vector3.INF                    # the host's suit where it was last found (_far_eye; INF: none yet)
var gait_n := [0, 0, 0, 0]                         # (the log, every 5 s: steps kept going, suits without their walk,
var gait_n_t := -1                                 # own-steps frames, walks given late; _gait_update)
const GAIT_DRAWN_MIN := 0.3                        # units a second: slower as drawn is the easing settling, not a walk
const GAIT_DRAWN_MAX := 8.0                        # units a second between two packets: faster is no run (a soldier: 3
const GAIT_DRAWN_JUMP := 1.0                       # to 5) but put elsewhere (respawn, teleport) if over this (units)...
const GAIT_JUMP_MS := 250                          # ... and its steps not as drawn this long (the jump eased: _note_move)
var live_gaits_t := {}                             # (guest: when each walk came in its GAIT, _gaits_apply)
const GAIT_GIVE_MS := 1500                         # a walk this old is not given to a suit new in the list (the index
                                                   # may be someone else's now; GAIT relayed every 0.5 s)


func _far_simple(node: Node3D) -> bool:
	if not far_take or not game_gait or not node.has_meta("gk") or node.has_meta("player_body"):
		return false
	var gk: Array = node.get_meta("gk")
	var v: PackedFloat32Array = gk[0]
	var held := bool(node.get_meta("far_own", false))
	var on := far_simple_size(live_lod, v[0] + v[18], node.global_position.distance_to(_far_eye()), held)
	if on != held:
		node.set_meta("far_own", on)
	var now := _ticks()
	var game_t := int(node.get_meta("far_game", -100000))
	if not on and far_near:
		on = far_near_walk(now, int(node.get_meta("far_walk", -100000)), game_t)
	return on and not far_kept(far_keep, now, game_t)


# Near suits the game poses in its simplified walk (TN_FAR_POSE_NEAR=0: off). The game poses a suit out of its view
# (behind its player) as a far one: knees half way, arms hanging, and once it is not drawn at all its feet stand under
# its hips as it moves (suit_gait.gd _cheap). Uplink's window shows them all the same, the co-op guest's above all (he
# looks at the squad from elsewhere than the host): they glided. Measured on the stress scene's tape (11/12/2026): of the
# walking suits under 8.5 units of the player, 95 % of the poses of those behind him are that walk, their feet together
# on 90 % (those ahead of him: 6 %, the rest solved in full). A suit read as that walk on its last pose (and under
# FAR_KEEP_MS ago) walks on its own steps at any distance.
var far_near := far_take and OS.get_environment("TN_FAR_POSE_NEAR") != "0"


# (static: test_far_render.gd) its last pose of the game was the simplified walk, under FAR_KEEP_MS ago
static func far_near_walk(now: int, walk_t: int, game_t: int) -> bool:
	return now - walk_t < FAR_KEEP_MS and walk_t >= game_t


# the game's own pose kept: one not its simplified walk came under FAR_KEEP_MS ago (static: test_far_render.gd)
static func far_kept(keep: bool, now: int, game_t: int) -> bool:
	return keep and now - game_t < FAR_KEEP_MS


# where the game's player is (its poses are for his eyes): the view's own body; in the co-op guest's window the host's
# suit (the guest's own body is not the game's player). Once a frame.
func _far_eye() -> Vector3:
	var fr := Engine.get_process_frames()
	if fr == far_eye_frame:
		return far_eye
	far_eye_frame = fr
	far_eye = camera.global_position if camera != null else Vector3.ZERO
	var pn: Node3D = _player_node()
	if guest_win:
		var hs := coop_own_suit().y
		pn = _live_node(hs) if hs > 0 else null
	if pn != null and is_instance_valid(pn):
		far_eye = pn.global_position
		if guest_win:
			far_eye_host = far_eye
	elif guest_win and gait_drawn and far_eye_host != Vector3.INF:
		far_eye = far_eye_host                       # (the host's suit not found: where it was, not the guest's camera)
	return far_eye


# a pose the game has just drawn (the joints loop): not its simplified walk, so a far suit keeps it (FAR_KEEP_MS)
func _far_note_pose(node: Node3D, p: Array, now: int) -> void:
	if not far_take or not (far_keep or far_near) or not node.has_meta("gk"):
		return
	var gk: Array = node.get_meta("gk")
	if pose_far_walk(p, gk[6] if gk.size() > 6 and gk[6] is PackedFloat32Array else PackedFloat32Array(),
			pose_velocity(node.global_transform.basis, _unit_velocity(node, now))):
		node.set_meta("far_walk", now)                   # (a near one on its own steps too: far_near_walk)
	else:
		node.set_meta("far_game", now)                   # (kept only with far_keep: far_kept)


# The game's simplified walk (suit_gait.gd _knee and _arms at detail 15 or less), read back from a pose (right, up,
# forward): each knee half way between its hip and ankle, each upper arm hanging straight down from its shoulder, its
# forearm level. A pose the game draws in full never has all of it at once (solved knees are off the middle unless the
# leg is straight and its two bones equal; swung arms hang 22.5 degrees back, the forearm bent 60 or more); its other
# poses (a fall, a stagger) neither. Static: the offline test calls it (test_far_render.gd).
# aim: the suit's arms' aim (gk[6]: yaw, pitch, share for each arm, as the bridge sends it): the game lifts an arm to
# its aim after the walk's arms at any size (suit_gait.gd _aim), so an arm with a share is not read (its knees tell):
# else every far suit aiming as it walked (most of a fight) kept the game's stiff legs (second review, 13/12/2026).
# The knees one picture late: the game writes them when it draws the suit, its hips and ankles every picture, and the
# bridge reads in between: both knees off their middles by the same step, the suit's move of a picture (the stress
# scene's tape, 11/12/2026: the two offsets equal within 0.2 % of the leg on 90 % of the poses; their mean 0.005 standing,
# 0.019 at 1-2 units a second, 0.036 at 3-5, 0.09 at most). Read against the middle, a walking suit's poses were not
# that walk 85 % of the time beyond 35 units, 44 % from 12 to 35: it kept the game's pose (FAR_KEEP_MS each time), its
# feet still under it, and glided (seen by skw in 2.8 and v5.4). Each knee now against the middle moved by the two knees' mean offset, that
# offset at most FAR_WALK_LAG, or the suit's move in FAR_WALK_LAG_S (speed: its units a second, _unit_velocity): a picture
# of the game is ~15 ms on that tape, but a slower host or a running suit moves further (review: at 6 to 10 units a
# second half its poses were over 0.1, and 4 units a second at 35 pictures a second is 0.11: they glided again).
# vel (laptop review, 13/12/2026): the suit's velocity in the pose's own axes (right, up, forward: pose_velocity). The
# lag is a late picture's: behind the suit, along its velocity (lag . direction < 0, within FAR_WALK_LAG_DIR of it), at
# most FAR_WALK_LAG or its move in FAR_WALK_LAG_S, as before (a slow suit on a host under 20 pictures a second is more
# than its 0.05 s move late: 1 unit a second at 12 pictures, 0.083). Under FAR_WALK_LAG_STILL any lag passes (a slow suit's, and a speed read a little
# late). A pose drawn in full with both knees bent the same way (a symmetric bent knee standing, a crouch-run with its
# knees ahead) has an equal offset too, but not behind the move: before, read as the walk and replaced. vel null (the
# tape's poses: no direction): the fixed FAR_WALK_LAG cap alone, as before.
const FAR_WALK_LAG := 0.1
const FAR_WALK_LAG_S := 0.05                   # s: the game at 20 pictures a second
const FAR_WALK_LAG_STILL := 0.02               # a lag this small passes whatever the move (1 to 2 units a second)
const FAR_WALK_LAG_DIR := 0.7                  # cos 45 degrees: the lag's direction against the suit's move


# the suit's velocity (world x, z a second: _unit_velocity) in its pose's axes (right, up, forward), its node's basis
# turning the pose's axes as _node_axes (forward = +X, up = +Y, right = +Z)
static func pose_velocity(basis: Basis, v: Vector2) -> Vector3:
	var l := basis.orthonormalized().inverse() * Vector3(v.x, 0.0, v.y)
	return Vector3(l.z, l.y, l.x)


static func pose_far_walk(p: Array, aim: PackedFloat32Array = PackedFloat32Array(), vel = null) -> bool:
	if p.size() < 16:
		return false
	var off: Array[Vector3] = []
	var tol: Array[float] = []
	for leg in [[6, 4, 2], [7, 5, 3]]:
		var hip: Vector3 = p[leg[0]]
		var ank: Vector3 = p[leg[2]]
		tol.append(FAR_WALK_TOL * maxf(hip.distance_to(ank), 0.05))
		off.append((p[leg[1]] as Vector3) - (hip + ank) * 0.5)
	var lag := (off[0] + off[1]) * 0.5
	if off[0].distance_to(lag) > tol[0] or off[1].distance_to(lag) > tol[1]:
		return false
	if vel == null:
		if lag.length() > FAR_WALK_LAG:
			return false
	elif lag.length() > FAR_WALK_LAG_STILL:
		var v3: Vector3 = vel
		var vh := Vector2(v3.x, v3.z)
		var lh := Vector2(lag.x, lag.z)
		if lag.length() > maxf(FAR_WALK_LAG, FAR_WALK_LAG_S * vh.length()) or vh.length() < 0.01 or \
				-lh.dot(vh.normalized()) < FAR_WALK_LAG_DIR * lh.length():
			return false
	for arm in [[10, 12, 14, 2], [11, 13, 15, 5]]:
		if aim.size() >= 6 and aim[arm[3]] > 0.0:
			continue                                 # (lifted to its aim: _aim)
		var ua: Vector3 = (p[arm[1]] as Vector3) - (p[arm[0]] as Vector3)
		var fa: Vector3 = (p[arm[2]] as Vector3) - (p[arm[1]] as Vector3)
		var lu := maxf(ua.length(), 0.01)
		var lf := maxf(fa.length(), 0.01)
		if ua.y > 0.0 or Vector2(ua.x, ua.z).length() > FAR_WALK_TOL * lu or absf(fa.y) > FAR_WALK_TOL * lf:
			return false
	return true


# its size on the game's screen against the margin above (static: the offline test calls it, test_far_render.gd)
static func far_simple_size(lod: float, height: float, dist: float, held: bool) -> bool:
	var size := lod * height / maxf(dist, 0.05)
	return size < (FAR_OWN_OUT if held else FAR_OWN_IN)


# how long without a pose from the game before a suit takes its own steps: sooner when it moves (the game's walk
# goes on from its last pose, _gait_game)
func _gait_stale(node: Node3D, now: int) -> int:
	if game_gait and node.has_meta("gk") and _unit_velocity(node, now).length() > 0.3:
		return GAIT_STALE_MOVING
	return GAIT_STALE


# A soldier's moves of the last 90 ms (each packet that moves it), for its speed whether the game poses it or not:
# the walk taken over from the game's pose needs it at once (_gait_game), and a suit that moves leaves the game's
# pose sooner (_gait_stale). No move for 120 ms: stopped (a late picture of the game: not yet).
func _note_move(node: Node3D, p2: Vector2) -> void:
	var now := _ticks()
	if guest_win and gait_drawn:                     # (put elsewhere: over GAIT_DRAWN_JUMP since its last packet, faster
		var pk_was: Array = node.get_meta("pk_was", [])   # than a run; a gap's catch-up is a walk over the gap: _gait_game)
		if not pk_was.is_empty() and (pk_was[1] as Vector2).distance_to(p2) > GAIT_DRAWN_JUMP \
				and (pk_was[1] as Vector2).distance_to(p2) * 1000.0 > GAIT_DRAWN_MAX * maxf(float(now - int(pk_was[0])), 1.0):
			node.set_meta("gait_jump_t", now)
		node.set_meta("pk_was", [now, p2])
	if not node.has_meta("mv"):
		node.set_meta("mv", [[now, p2]])
		return
	var mv: Array = node.get_meta("mv")
	if (mv[-1][1] as Vector2) == p2:
		return
	var span := _move_span(node)
	if (mv[-1][1] as Vector2).distance_to(p2) > 1.0 or now - int(mv[-1][0]) > span[1]:
		mv.clear()                                   # (put elsewhere, or moving again)
	elif unit_lead and guest_win:                    # (how often the game moves it: _move_span)
		node.set_meta("mv_gap", lerpf(float(node.get_meta("mv_gap", 33.0)), clampf(float(now - int(mv[-1][0])), 8.0, UNIT_GAP_FAR), 0.25))
	mv.append([now, p2])
	while mv.size() > 2 and now - int(mv[1][0]) >= span[0]:   # (150 ms: a suit slowing down or speeding up was 0.3
		mv.pop_front()                                   # units a second off, its steps a pace too long or short)


# the window its speed is taken over and how long without a move it is stopped (ms): 90 and 120, or in the co-op
# guest's window as long as the game takes to move it (far from the game's player it moves it less often: its legs
# stopped between two moves while it went on, eased)
func _move_span(node: Node3D) -> Vector2:
	if not (unit_lead and guest_win):
		return Vector2(90.0, 120.0)
	var g := float(node.get_meta("mv_gap", 33.0))
	return Vector2(maxf(90.0, 2.0 * g), maxf(120.0, 2.5 * g))


func _unit_velocity(node: Node3D, now: int) -> Vector2:
	var mv: Array = node.get_meta("mv", [])
	if mv.size() < 2 or now - int(mv[-1][0]) > _move_span(node).y:
		return Vector2.ZERO
	var v: Vector2 = ((mv[-1][1] as Vector2) - (mv[0][1] as Vector2)) / maxf((int(mv[-1][0]) - int(mv[0][0])) / 1000.0, 0.001)
	return v if v.length() < 20.0 else Vector2.ZERO


# every frame (after the game's state): the suits walking on their own steps take theirs
func _gait_update(dt: float) -> void:
	if current.is_empty() or dt <= 0.0:
		return
	var m: Dictionary = current["map"]
	var now := _ticks()
	for node in live_nodes + live_extra.values():
		if node != null and is_instance_valid(node) and node.visible and node.has_meta("mech"):
			_mech_steps(node, now, dt, m)                # (the walker's own steps when the game poses it not)
			continue
		if node == null or not is_instance_valid(node) or not node.visible or not node.has_meta("soldier"):
			continue
		if not _gait_wanted(node, now):
			if node.has_meta("gait"):
				node.remove_meta("gait")             # the game draws it again: its own pose (steps start afresh later)
			continue
		if guest_win and gait_drawn:
			gait_n[2] += 1
			if not node.has_meta("gk"):
				gait_n[1] += 1
		_gait_place(node, now)
		var acc: float = float(node.get_meta("gait_dt", 0.0)) + dt
		var far: float = node.global_position.distance_to(camera.global_position)
		var hz: float = GAIT_FAR_HZ.x if far < GAIT_FAR else GAIT_FAR_HZ.y
		if far_cap and bool(node.get_meta("far_own", false)):   # (a far suit posed simplified by the game, in full
			hz = minf(hz, FAR_OWN_HZ)                # now: CPU, FAR_OWN_HZ)
		if far > GAIT_NEAR and not node.has_meta("player_body") and acc < 1.0 / hz:
			node.set_meta("gait_dt", acc)            # (a pose each time: the far ones less often)
			# ... but its height every frame: falling beside the player (the drop, a jump: 20 units a second) a
			# squadmate 12 units away came down by steps 60 times a second against a view moved every frame, and
			# juddered in the air (seen by him, measured 06/12/2026: no move one frame in two)
			var gs: Dictionary = node.get_meta("gait", {})
			if gs.has("ez") and node.has_meta("gait_ez"):
				var dz: float = float(gs["ez"]) - float(node.get_meta("gait_ez"))
				if absf(dz) < SMOOTH_JUMP:
					node.position.y += dz
				node.set_meta("gait_ez", float(gs["ez"]))
			continue
		node.set_meta("gait_dt", 0.0)
		var gs0: Dictionary = node.get_meta("gait", {})
		if gs0.has("ez"):
			node.set_meta("gait_ez", float(gs0["ez"]))
		if game_gait and node.has_meta("gk"):
			_gait_game(node, m, minf(acc, 0.25))
		else:
			_gait(node, m, minf(acc, 0.1))
	if guest_win and gait_drawn and (gait_n_t < 0 or now - gait_n_t >= 5000):
		if gait_n_t >= 0 and gait_n[2] > 0:
			print("coop: gait: %d steps kept going (would glide), %d without walk data, %d given it, of %d own-steps frames" % [
					gait_n[0], gait_n[1], gait_n[3], gait_n[2]])
		gait_n_t = now
		gait_n = [0, 0, 0, 0]


# a suit on its own steps: its moves from the game (~30 a second, each one a jump: its planted legs jerked) kept for
# its speed, and the suit drawn one move late, eased from the one before (TN_SMOOTH does it for all, see _live_smooth)
func _gait_place(node: Node3D, now: int) -> void:
	var st: Dictionary = node.get_meta("gait", {})
	if not st.has("arms"):
		return
	var hist: Array = st["hist"]
	var p2: Vector2 = node.get_meta("pkt", Vector2(node.position.x, node.position.z))
	var ez: float = node.get_meta("ez", node.position.y)
	# (eased with its place, _unit_smooth; the view's own body is not eased: its height as the camera's, from the same
	# packet. Taken from an easing it no longer gets, the co-op guest's body stayed at the height it had when he took
	# that suit: on the ground under him in a jump, its legs and the camera moving apart)
	st["ez"] = float(node.get_meta("ez_s", ez)) if unit_smooth and not node.has_meta("player_body") else ez
	if node.has_meta("ez_own"):                      # (the co-op guest's own: eased with his camera, _own_body_place)
		st["ez"] = float(node.get_meta("ez_own"))
	if hist.is_empty() or hist[-1][1] != p2 or hist[-1][2] != ez:
		if not hist.is_empty() and now - int(hist[-1][0]) > 120:   # moving again: from one game move before
			hist.assign([[now - 33, hist[-1][1], hist[-1][2]]])
		hist.append([now, p2, ez])
	while hist.size() > 2 and now - int(hist[1][0]) >= 150:
		hist.pop_front()
	if smooth or unit_smooth or hist.size() < 2:
		return
	var a: Vector2 = hist[-2][1]
	var b: Vector2 = hist[-1][1]
	var gap := int(hist[-1][0]) - int(hist[-2][0])
	if gap > 0 and gap < 120 and a.distance_to(b) < 1.0 and absf(float(hist[-1][2]) - float(hist[-2][2])) < 1.0:
		var k := clampf((now - int(hist[-1][0])) / float(gap), 0.0, 1.0)
		var d := a.lerp(b, k)
		node.position.x = d.x
		node.position.z = d.y
		st["ez"] = lerpf(hist[-2][2], hist[-1][2], k)


# a suit's pose from the game or from its own steps (_gait): from one to the other cross-faded over POSE_FADE (the
# upper body jumped from the game's aim to standing, the feet from its stride to theirs)
func _pose_suit(node: Node3D, q: Array, own: bool, later := false) -> void:
	var now := _ticks()
	if bool(node.get_meta("own", own)) != own and node.has_meta("pose_last"):
		var last: Array = node.get_meta("pose_last")
		node.set_meta("fade_t", now)
		node.set_meta("fade_from", last)
		if node.has_meta("fade_off"):
			node.remove_meta("fade_off")
		if own and node.has_meta("took") and last.size() == q.size():
			# its steps going on from the game's pose (_gait_game): what differs at the start fades out on top of the
			# steps. (Faded from the pose itself, which stands still, the legs were held back a moment, then sprang
			# forward: joints at 6 units a second for 2 on the game's pose)
			var off := []
			for j in q.size():
				off.append((last[j] as Vector3) - (q[j] as Vector3))
			node.set_meta("fade_off", off)
	node.set_meta("own", own)
	if own and node.has_meta("refs_eased"):
		node.remove_meta("refs_eased")               # (its own steps: the game's reference vectors no longer hold)
	var game := q                                    # (the pose given, before the fade)
	var wf := 1.0
	if node.has_meta("fade_t"):
		var w := clampf((now - int(node.get_meta("fade_t"))) / POSE_FADE, 0.0, 1.0)
		wf = w * w * (3.0 - 2.0 * w)
		if w >= 1.0:
			node.remove_meta("fade_t")
			node.remove_meta("fade_from")
			if node.has_meta("fade_off"):
				node.remove_meta("fade_off")
		else:
			w = w * w * (3.0 - 2.0 * w)
			var b := []
			if node.has_meta("fade_off"):
				var off: Array = node.get_meta("fade_off")
				for j in q.size():
					b.append((q[j] as Vector3) + (off[j] as Vector3) * (1.0 - w))
			else:
				var from: Array = node.get_meta("fade_from")
				for j in q.size():
					b.append((from[j] as Vector3).lerp(q[j], w))
			q = b
	node.set_meta("pose_last", q)
	if own or not node.has_meta("leg_rest") or node.has_meta("corpse"):
		if later:
			_pose_later(node, q)
		else:
			_pose_soldier(node, q)
		return
	# the game's pose: its knees where the game has them, the thigh and shin stretched or squeezed between the hip and
	# the ankle as it draws them (put back at the suit's standing lengths, _leg_lengths, a crouching suit's knees
	# stuck out); from its own steps, from those knees to the game's over the fade
	var g := q
	if wf < 1.0:
		g = q.duplicate()
		var solved := _leg_lengths(q, node.get_meta("leg_rest"))
		for k in [4, 5]:
			g[k] = (solved[k] as Vector3).lerp(game[k], wf)
	if later:
		_pose_later(node, g, true)
	else:
		_pose_soldier(node, g, true)


# where the suit's joints are drawn now (world), from its limbs
func _joints_now(node: Node3D) -> Dictionary:
	_pose_flush(node)
	var j := {}
	for part in node.get_meta("soldier"):
		var seg: MeshInstance3D = part[0]
		j[part[1]] = node.global_transform * seg.transform.origin
		j[part[2]] = node.global_transform * (seg.transform.origin + seg.transform.basis.y * float(part[3]))
	return j


func _gait(node: Node3D, m: Dictionary, dt: float) -> void:
	var stand: Array = node.get_meta("stand")
	var rest: Array = node.get_meta("leg_rest")
	var leg: float = (rest[0] + rest[1] + rest[2] + rest[3]) * 0.5
	var ground := TNData.height_at(m, node.position.x, node.position.z)
	# on the ground under it; above where the game has its feet (its entity minus GAIT_FEET) once they are clearly
	# off the ground (a jump: rising with it, no jump at the start)
	var ez: float = (node.get_meta("gait", {}) as Dictionary).get("ez", node.get_meta("ez", ground))
	var gy := ground + maxf(ez - GAIT_FEET - ground - 0.04, 0.0)
	var now := _ticks()
	if not node.has_meta("gait") and absf(node.position.y - gy) < 1.0:
		node.set_meta("y_off", [node.position.y - gy, now])   # (from the game's pose: its height eased, _y_ease)
	node.set_meta("gait_y", gy)
	node.position.y = gy + _y_ease(node, now)
	var air := gy - ground > leg * GAIT_AIR
	var xf := node.global_transform
	var home := []                                       # where each ankle stands (under its hip: a stride even
	for s in 2:                                          # both ways)
		home.append(xf * _node_axes(Vector3(stand[2 + s].x, stand[2 + s].y, stand[6 + s].z)))
	var st: Dictionary = node.get_meta("gait", {})
	if not st.has("arms") or (st["feet"][0] as Vector3).distance_to(home[0]) > leg * 3.0:
		var f: Array = [home[0], home[1]]
		if not st.has("arms"):                          # from where it is drawn now (a jump away: where it stands)
			var now_j := _joints_now(node)
			for s in 2:
				if now_j.has(2 + s) and (now_j[2 + s] as Vector3).distance_to(home[s]) < leg:
					f[s] = now_j[2 + s]
		st = {"feet": f, "from": f.duplicate(), "k": [-1.0, -1.0], "phase": 0.25, "moving": false, "vel": Vector3.ZERO,
				"hist": [], "dir": Vector3.ZERO, "yaw": [node.rotation.y, node.rotation.y], "arms": [0.0, 0.0]}
		node.set_meta("gait", st)
	# its speed over the last 150 ms of its moves (_gait_place; none for 80 ms: stopped), eased
	var hist: Array = st["hist"]
	var v2 := Vector2.ZERO
	if hist.size() >= 2 and now - int(hist[-1][0]) < 80:
		v2 = ((hist[-1][1] as Vector2) - (hist[0][1] as Vector2)) / maxf((int(hist[-1][0]) - int(hist[0][0])) / 1000.0, 0.001)
	if v2.length() > 20.0:
		v2 = Vector2.ZERO
	st["vel"] = (st["vel"] as Vector3).lerp(Vector3(v2.x, 0.0, v2.y), 1.0 - exp(-dt * 8.0))
	var vel: Vector3 = st["vel"]
	var speed := vel.length()
	var vdir := vel / speed if speed > 0.001 else Vector3.ZERO
	var moving: bool = speed > leg * (0.08 if bool(st["moving"]) else 0.12)
	if moving:
		st["dir"] = vdir
	# its cadence: a cycle (a step of each foot) covers GAIT_STRIDE legs; each foot planted GAIT_DUTY of it, or as
	# long as its reach allows (GAIT_HALF of the leg ahead of its hip, as far behind), swinging the rest
	var cyc := clampf(GAIT_STRIDE * leg / maxf(speed, 0.001), GAIT_CYCLE.x, GAIT_CYCLE.y)
	var stance := minf(GAIT_DUTY * cyc, 2.0 * GAIT_HALF * leg / maxf(speed, 0.001))
	var swing_t := cyc - stance if moving else GAIT_ADJUST
	var half := speed * stance * 0.5                     # set down this far ahead of its hip, lifted as far behind
	var feet: Array = st["feet"]
	var from: Array = st["from"]
	var yaws: Array = st["yaw"]
	var k: Array = st["k"]                               # each foot's swing (0 to 1), -1 planted
	var ph: float = st["phase"]                          # the cycle: the left foot sets off at 0, the right at 0.5
	if air:
		var was_at: Vector3 = st.get("at", xf.origin)
		for s in 2:                                      # its legs hanging under it, a little bent (eased: with it)
			var o: Vector3 = (feet[s] as Vector3) - was_at
			o = o.lerp((home[s] as Vector3) + Vector3(0.0, leg * 0.12, 0.0) - xf.origin, 1.0 - exp(-dt * 20.0))
			feet[s] = xf.origin + o
			k[s] = -1.0
	else:
		var need := [false, false]
		var behind := [0.0, 0.0]
		for s in 2:
			var d: Vector3 = (feet[s] as Vector3) - (home[s] as Vector3)
			d.y = 0.0
			behind[s] = -d.dot(vdir if moving else st["dir"])
			need[s] = d.length() > leg * GAIT_REST or behind[s] > leg * 0.15 or \
					absf(angle_difference(float(yaws[s]), node.rotation.y)) > GAIT_TURN
		var first := 0 if behind[0] >= behind[1] else 1
		var start := [false, false]
		var down := float(k[0]) < 0.0 and float(k[1]) < 0.0
		if moving and not bool(st["moving"]) and down:   # setting off: the foot behind first
			ph = 0.5 * first
			start[first] = true
		elif moving:
			var nph := ph + dt / cyc
			start[0] = nph >= 1.0
			start[1] = ph < 0.5 and nph >= 0.5
			ph = fmod(nph, 1.0)
		elif down and (need[0] or need[1]):              # stopped: a foot left behind (or too far ahead, or turned
			start[first if need[0] and need[1] else (0 if need[0] else 1)] = true   # from) steps back, one at a time
		for s in 2:
			if start[s] and float(k[s]) < 0.0:
				k[s] = 0.0
				from[s] = feet[s]
		for s in 2:
			var f: Vector3 = feet[s]
			if float(k[s]) < 0.0:                        # planted: where it was set down, on the ground (landing
				var fy := TNData.height_at(m, f.x, f.z) + (stand[2 + s] as Vector3).y   # from a jump: down to it)
				f.y = fy if f.y < fy + 0.002 else minf(lerpf(f.y, fy, 1.0 - exp(-dt * 30.0)), (home[s] as Vector3).y + leg * 0.12)
				feet[s] = f
				continue
			var kk := minf(float(k[s]) + dt / swing_t, 1.0)
			var to: Vector3 = (home[s] as Vector3) + vel * ((1.0 - kk) * swing_t) + vdir * half
			var fr: Vector3 = from[s]
			f = fr.lerp(to, kk * kk * (3.0 - 2.0 * kk))
			var hop := Vector2(to.x - fr.x, to.z - fr.z).length()
			f.y = TNData.height_at(m, f.x, f.z) + (stand[2 + s] as Vector3).y + \
					sin(PI * kk) * leg * GAIT_LIFT * clampf(hop / (leg * 0.6), 0.3, 1.0)
			feet[s] = f
			k[s] = kk
			if kk >= 1.0:
				k[s] = -1.0                              # set down
				yaws[s] = node.rotation.y
	st["phase"] = ph
	st["moving"] = moving
	st["at"] = xf.origin
	# the pose (right, up, forward from the ground under the suit): the feet where they are, toes with them
	var inv := xf.affine_inverse()
	var q: Array = stand.duplicate()
	for s in 2:
		var lf: Vector3 = inv * (feet[s] as Vector3)
		var a := Vector3(lf.z, lf.y / SUIT_SQUASH, lf.x)
		q[2 + s] = a
		q[s] = (stand[s] as Vector3) + (a - (stand[2 + s] as Vector3))
	# the pelvis (with the hips and the upper body) as standing, lowered as far as a long stride needs; a foot still
	# out of reach (a stride too long for its legs) drawn at the end of its leg
	var dy := 0.0
	for s in 2:
		var full: float = (rest[2 * s] + rest[2 * s + 1]) * LEG_REACH
		var hip: Vector3 = stand[6 + s]
		var a: Vector3 = q[2 + s]
		var flat := Vector2(a.x - hip.x, a.z - hip.z).length()
		dy = minf(dy, a.y + sqrt(maxf(full * full - flat * flat, 0.0)) - hip.y)
	dy = maxf(dy, -leg * GAIT_DROP)
	dy = lerpf(float(st.get("dy", dy)), dy, 1.0 - exp(-dt * 30.0))   # (eased: the pelvis jumped as a long stride
	st["dy"] = dy                                        # ended)
	for j in range(6, 16):
		q[j] = (stand[j] as Vector3) + Vector3(0.0, dy, 0.0)
	for s in 2:
		var full: float = (rest[2 * s] + rest[2 * s + 1]) * LEG_REACH
		var d: Vector3 = (q[2 + s] as Vector3) - (q[6 + s] as Vector3)
		if d.length() > full:
			var a: Vector3 = (q[6 + s] as Vector3) + d.normalized() * full
			q[s] = (q[s] as Vector3) + (a - (q[2 + s] as Vector3))
			q[2 + s] = a
	# the upper body: leaning a little at speed, the shoulders against the hips, each arm against its leg
	var swing := [0.0, 0.0]
	for s in 2:
		var d: Vector3 = (q[2 + s] as Vector3) - (q[6 + s] as Vector3)
		swing[s] = atan2(d.z, maxf(-d.y, 0.001))
	var arms: Array = st["arms"]                         # (eased: the legs swing quickly, the arms less)
	for s in 2:
		arms[s] = lerpf(float(arms[s]), swing[s], 1.0 - exp(-dt * WALK_EASE))
	var fwd := (inv.basis * vel).x                       # (node axes: forward = +X)
	var pel: Vector3 = q[8]
	var upper := Basis(Vector3.UP, WALK_TWIST * (float(arms[1]) - float(arms[0]))) * \
			Basis(Vector3.RIGHT, GAIT_LEAN * clampf(fwd / (leg * 6.0), -0.5, 1.0))
	for j in range(9, 16):
		q[j] = pel + upper * ((q[j] as Vector3) - pel)
	var right: Vector3 = upper * Vector3.RIGHT
	for s in 2:                                          # (the left arm 10, 12, 14 with the left leg, backwards)
		var sh: Vector3 = q[10 + s]
		var r := Basis(right, WALK_ARMS * float(arms[s]))
		for j in [12 + s, 14 + s]:
			q[j] = sh + r * ((q[j] as Vector3) - sh)
	_pose_suit(node, q, true)


# A suit on its own steps, the game's own walk (suit_gait.gd: its code ported) run on the suit's moves, with the
# soldier's values from its game record (the bridge's GAIT: bones, paces, stance): the same stride, cadence, knees,
# arms and lean as the game gives a suit it draws. (The steps above, _gait, were Uplink's own: a fixed cadence and
# stride, straighter legs, arms eased after the legs; kept for a bridge that sends no GAIT, and TN_GAIT=old.)
# The suit's speed from its moves of the last 90 ms (_unit_velocity; the game's: from one picture to the next; here
# they come eased and by packets). Taken over from a pose of the game (it stopped drawing the suit): the walk goes on from that pose,
# the feet where they are, a foot in the air carried on (take_over), under the poses' cross-fade (_pose_suit).
var game_gait := OS.get_environment("TN_GAIT") != "old"
var gait_full := OS.get_environment("TN_GAIT_DETAIL") == "full"


# suit_gait.gd draws a suit more simply under detail 15 (knees, feet flat, arms hanging) and 6: a suit standing near that
# distance went to and fro across it every few frames (the detail moves with the camera's bob and the game's own detail,
# 4 a second), its limbs twitching and the whole suit hopping (its lowest toe changed): 13/12/2026, far standing soldiers
# shaking. Two steps of margin each way (TN_LOD_HYST=0: as before).
var lod_hyst := OS.get_environment("TN_LOD_HYST") != "0"


func _lod_hyst(prev: int, raw: int) -> int:
	if not lod_hyst:
		return raw
	var r := 14 if raw == 15 else raw                # (15 is half of each: knees halfway, feet not flat: one or the other)
	if prev > 50:                                    # (a new SuitGait starts at FULL: no history yet)
		return r
	if prev >= 16 and r >= 13 and r <= 14:
		return 16
	if prev <= 14 and r >= 16 and r <= 17:
		return 14
	if prev >= 7 and r >= 5 and r <= 6:
		return 7
	if prev <= 6 and r >= 7 and r <= 8:
		return 6
	return r


# A suit's speed for its steps in the co-op guest's window (gait_drawn; static: test_coop_gait_drawn.gd): from the
# packets' moves (v2) while they come; none (after a view gap the suit drawn catches up, eased: its legs stood still
# while it went 0.2 unit, then took 0.1 s to get going) its move as drawn since its last steps (p_was to p_now in dt),
# a walk's speed only and no further back than across the way the packets last took it (v_pk: an easing back after a
# real stop is no step backwards; not the steps' own speed, which has died away after a long gap). (The catch-up
# drawn after a gap goes at 8 to 10 units a second for a walk of 3: a jump is told by its packets, _note_move.)
static func gait_drawn_vel(v2: Vector2, v_pk: Vector2, p_now: Vector2, p_was: Vector2, dt: float) -> Vector2:
	if v2 != Vector2.ZERO or dt <= 0.0:
		return v2
	var vd := (p_now - p_was) / dt
	if vd.length() <= GAIT_DRAWN_MIN or vd.length() >= 20.0 or vd.dot(v_pk) < 0.0:
		return v2
	return vd


func _gait_game(node: Node3D, m: Dictionary, dt: float) -> void:
	var gk: Array = node.get_meta("gk")
	var now := _ticks()
	var st: Dictionary = node.get_meta("gait", {})
	var sg: RefCounted = st.get("sg")
	var fresh := sg == null
	var ground := TNData.height_at(m, node.position.x, node.position.z)
	if fresh:
		sg = SuitGait.new()
		sg.ground = func(x: float, y: float) -> float: return TNData.height_at(m, x, y)
		st = {"sg": sg, "hist": [], "vel": _unit_velocity(node, now), "arms": [0.0, 0.0], "t": 0.0, "gk": null}
		node.set_meta("gait", st)
	if not is_same(st["gk"], gk):
		st["gk"] = gk
		sg.setup(gk[0], gk[1], gk[2], node.has_meta("player_body"))
	# as detailed as the game draws a suit of that size on its screen (suit_gait.gd detail): far ones with stiff legs
	# and still arms, as the suits it poses beside them (TN_GAIT_DETAIL=full: always all of it)
	# Far suits in full (_far_simple, TN_FAR_POSE): all of it at any distance, as the far ones the game poses are now
	# on these steps too (the co-op guest's window as the host's)
	if gait_full or bench_fly or far_pose:   # (the flying camera: all of it, _gait_wanted)
		sg.detail = 99
	else:
		var far := maxf(node.global_position.distance_to(camera.global_position), 0.5)
		sg.detail = _lod_hyst(sg.detail, roundi(live_lod * (float(sg.torso) + float(sg.legtot)) / far))
	var v2 := _own_body_vel(node) if node.has_meta("own_vh") else _unit_velocity(node, now)   # (the guest's own: as drawn)
	if guest_win and gait_drawn and not node.has_meta("own_vh"):   # (no move in the packets: as drawn, gait_drawn)
		var p_now := Vector2(node.position.x, node.position.z)
		var p_was: Vector2 = st.get("p_last", p_now)
		var t_was: int = st.get("p_last_t", now)
		st["p_last"] = p_now
		st["p_last_t"] = now
		if v2 != Vector2.ZERO:
			st["v_pk"] = v2                          # (where the packets last took it)
		var vd := v2 if now - int(node.get_meta("gait_jump_t", -1000000000)) < GAIT_JUMP_MS \
				else gait_drawn_vel(v2, st.get("v_pk", Vector2.ZERO), p_now, p_was, (now - t_was) / 1000.0)
		if vd != v2:
			v2 = vd
			gait_n[0] += 1
	var vel: Vector2 = (st["vel"] as Vector2).lerp(v2, 1.0 - exp(-dt * 30.0))
	if v2 == Vector2.ZERO and vel.length() < 0.02:
		vel = Vector2.ZERO
	st["vel"] = vel
	var t: float = float(st["t"]) + dt
	st["t"] = t
	var h := -node.rotation.y
	var ez: float = st.get("ez", node.get_meta("ez", ground))
	if fresh and not bool(node.get_meta("own", true)) and now - int(node.get_meta("jt", -100000)) < 1500:
		var jn := _joints_now(node)                      # the game's pose as it is drawn: the walk goes on from it
		if jn.size() == 16:
			var arr := []
			for j in 16:
				var w: Vector3 = jn[j]
				arr.append(Vector3(w.x, w.z, w.y))
			sg.take_over(arr, h, t - dt, vel, gk[3], gk[4], gk[5])
			sg.aim = (gk[6] as PackedFloat32Array).duplicate()   # (its arms as the game had them, at once)
			node.set_meta("took", true)                  # (what differs fades out on top of the steps, _pose_suit)
	if not fresh and node.has_meta("took"):
		node.remove_meta("took")
	# the arms' aim, eased (it comes 4 times a second): turn and pitch by the shortest way, the share straight
	var am: PackedFloat32Array = sg.aim
	var ak := 1.0 - exp(-dt * 12.0)
	for a in 6:
		am[a] = lerpf(am[a], gk[6][a], ak) if a % 3 == 2 else lerp_angle(am[a], gk[6][a], ak)
	sg.aim = am
	sg.stand = gk[7]
	sg.step(node.position.x, node.position.z, ez + float(sg.zoff), h, dt, t, gk[3], gk[4], gk[5], vel)
	sg.pose()
	# the suit on its lowest toe (as with the game's poses), the joints from there (right, up, forward)
	var jj: Array[Vector3] = sg.D                    # (its joints with their jumps spread out, suit_gait.gd D)
	if node.has_meta("player_body"):
		jj = _feet_on_slope(jj, m, float(sg.footh))
	var base := minf(jj[0].z, jj[1].z)
	if fresh and absf(node.position.y - base) < 1.0:
		node.set_meta("y_off", [node.position.y - base, now])   # (from the game's pose: its height eased, _y_ease)
	node.set_meta("gait_y", base)
	var xf := node.global_transform
	xf.origin.y = base
	var inv := xf.affine_inverse()
	var q := []
	for j in 16:
		var l: Vector3 = inv * Vector3(jj[j].x, jj[j].z, jj[j].y)
		q.append(Vector3(l.z, l.y / SUIT_SQUASH, l.x))
	node.position.y = base + _y_ease(node, now)
	# each limb's view picked as the game does, from the reference vectors its walk gives (_game_views)
	var rf: Array = [-1.0]
	for v in sg.refs():
		var lv: Vector3 = inv.basis * Vector3(v.x, v.z, v.y)
		rf.append(Vector3(lv.z, lv.y, lv.x))
	node.set_meta("refs", rf)
	_pose_suit(node, q, true)


# The player's own feet on a slope (his body is a solid when he looks down past the game's limit, look_down.gd). The
# game's walk stands a foot at the height of the ground under the body (_stand_feet: 0x27ffdc) and lays it flat from
# its ankle (_toe): on a slope of 24 degrees its sole went 0.02 into the ground on the uphill side and its toe cap
# under it (the solid boot cut by the ground: a ragged open shell), and floated over it downhill. The game paints its
# suits over the ground and shows none of it. Here a foot set down (not in a step) stands on the ground at its own
# place: its ankle no lower than the sole's height over the ground under the ankle and the heel, its toe on the ground
# under the toe (the foot turned about its ankle, its length kept). Game axes (z up).
const FOOT_SET := 0.03                  # a foot whose sole is within this of the ground: set down
const HEEL := 0.4                       # the heel this share of the foot behind the ankle


func _feet_on_slope(jj: Array[Vector3], m: Dictionary, footh: float) -> Array[Vector3]:
	var out: Array[Vector3] = jj.duplicate()
	for s in 2:
		var a: Vector3 = out[2 + s]
		var t: Vector3 = out[s]
		var ga := TNData.height_at(m, a.x, a.y)
		if a.z - footh - ga > FOOT_SET:
			continue                                     # (lifted: a step, a jump)
		var d := t - a
		var flat := Vector2(d.x, d.y)
		var heel := Vector2(a.x, a.y) - flat * HEEL
		var lift := maxf(maxf(ga, TNData.height_at(m, heel.x, heel.y)) + footh - a.z, 0.0)
		a.z += lift
		var length := d.length()
		var dz := TNData.height_at(m, t.x, t.y) - a.z
		if absf(d.z + footh) < 0.01 and flat.length() > 1e-4 and absf(dz) < length:
			var hz := sqrt(length * length - dz * dz)    # (the toe on the ground under it, the foot as long)
			var fl := flat.normalized() * hz
			t = Vector3(a.x + fl.x, a.y + fl.y, a.z + dz)
		else:
			t.z += lift
		out[2 + s] = a
		out[s] = t
	return out


# (right, up, forward) -> node axes (forward = +X, up = +Y, right = +Z)
func _node_axes(v: Vector3) -> Vector3:
	return Vector3(v.z, v.y, v.x)


var captured_poses = null


# A suit's standing bone length for a part, x its pixels / 256: the game's size rule (SIZE_OFFSET) for a soldier of the
# mean size (the game draws each one's at random: not reproducible), the legs as they stand (LEG_STAND).
static func _part_scale(suit: int, part: int) -> float:
	var v := SIZE_CLONE if suit in [6, 7, 8] else SIZE_MEAN
	var d: float = v + SIZE_OFFSET.get(suit, 0) - 8.0
	match part:
		0:
			return 1.0
		1, 2:
			return LEG_STAND * (1.0 + d / 64.0)
		_:
			return 1.0 + d / 128.0


# The pose captured in the game for this suit when there is one (data/soldier_poses.json, written
# by _MODS/re/poses.py), else the template pose rebuilt with this suit's bone lengths.
func _soldier_pose(suit: int, segs: Array, limbs: Dictionary) -> Array[Vector3]:
	if captured_poses == null:
		captured_poses = {}
		if FileAccess.file_exists(POSES_FILE):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(POSES_FILE))
			if parsed is Dictionary:
				captured_poses = parsed
	var p: Array[Vector3] = []
	p.resize(16)
	if captured_poses.has(str(suit)):
		var raw: Array = captured_poses[str(suit)]
		for k in mini(16, raw.size()):
			p[k] = Vector3(raw[k][0], raw[k][1], raw[k][2])
		return p
	var t: Array[Vector3] = []
	for v in TEMPLATE_POSE:
		t.append(v)
	var length := func(k: int) -> float:              # segment k's bone (limbs by segment)
		return limbs[k]["len"] / 256.0 * _part_scale(suit, segs[k][2]) if limbs.has(k) else 0.08
	var torso := -1
	for k in segs.size():
		if segs[k][2] == 5:
			torso = k
	# free joints (pelvis, hips, shoulders) keep their place relative to the pelvis / neck,
	# scaled with the torso; every limb keeps its direction and takes this suit's length
	var k_torso: float = length.call(torso) / t[8].distance_to(t[9])
	p[8] = t[8]
	p[9] = p[8] + (t[9] - t[8]).normalized() * length.call(torso)
	for i in 2:
		p[6 + i] = p[8] + (t[6 + i] - t[8]) * k_torso
		p[10 + i] = p[9] + (t[10 + i] - t[9]) * k_torso
	for chain in [[6, 4, 2, 0], [7, 5, 3, 1], [10, 12, 14], [11, 13, 15]]:
		for c in range(1, chain.size()):
			var a: int = chain[c - 1]
			var b: int = chain[c]
			var seg_k := -1
			for k in segs.size():
				if (segs[k][0] == a and segs[k][1] == b) or (segs[k][0] == b and segs[k][1] == a):
					seg_k = k
			p[b] = p[a] + (t[b] - t[a]).normalized() * length.call(seg_k)
	var ground := minf(minf(p[0].y, p[1].y), minf(p[2].y, p[3].y))
	for k in 16:
		p[k].y -= ground
	return p


# Biped mech (skeleton 886): legs and body are small 3D models (RESTNOBJ 877-883, "pbmb00-06"),
# each hanging from its first joint with its y axis along the segment. Joints: 0/1 toes, 2/3 ankles, 4/5 knees,
# 6/7 hips, 8 body bottom, 9 body top.
# Standing pose as the game builds it (0x281918, 0x281CBC) from the parts' heights h (header max y - min y), in 16.16:
# shin = h(878) x 0.8, thigh = h(879) x 0.8, body = h(880) x 0.8, hips h(881) x 0.983 apart, ankle h(877) x 0.327 high,
# toes 0x2E00 ahead of the ankle, hips (thigh + shin + ankle) x 0.8 high. The game keeps no knee at rest: put back by
# the two bones, bent backwards as all its walking frames show them (bird legs).
func _add_mech(holder: Node3D) -> float:
	var segs: Array = objects.skeleton(TNObjects.MECH_SUIT)
	var p: Array[Vector3] = []                     # (right, up, forward)
	p.resize(16)
	var h := func(part: int, fallback: int) -> int:
		var e: int = objects.mech_yext(part)
		return e if e > 0 else fallback
	var shin_i: int = (h.call(1, 0x7D2A) * 0xCCCC) >> 16
	var thigh_i: int = (h.call(2, 0x601A) * 0xCCCC) >> 16
	var body_i: int = (h.call(3, 0x68A4) * 0xCCCC) >> 16
	var hipw_i: int = (h.call(4, 0x6723) * 0xFB9F) >> 16
	var ankle_i: int = (h.call(0, 0x6723) * 0x539C) >> 16
	var hip_i: int = ((thigh_i + shin_i + ankle_i) * 0xCCCC) >> 16
	var ankle := ankle_i / 65536.0
	var hip_y := hip_i / 65536.0
	var half := hipw_i / 131072.0
	var toe := 0x2E00 / 65536.0
	# the knee: half way from the hip to the ankle, as the game puts it on every mech it draws (read on MISS30's two
	# walking mechs, every frame: within 0.003), so a standing leg is straight
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		p[i] = Vector3(side * half, 0.0, toe)
		p[2 + i] = Vector3(side * half, ankle, 0.0)
		p[4 + i] = Vector3(side * half, (hip_y + ankle) / 2.0, 0.0)
		p[6 + i] = Vector3(side * half, hip_y, 0.0)
	p[8] = Vector3(0.0, hip_y, 0.0)
	p[9] = Vector3(0.0, hip_y + body_i / 65536.0, 0.0)
	var parts := []
	var feet_pts := [PackedVector3Array(), PackedVector3Array()]
	for sg in segs:
		var md: Dictionary = objects.model(Vector2i(877 + sg[2], 0), pal, pal_key)
		if md.is_empty():
			return 0.0
		var part := MeshInstance3D.new()
		part.mesh = md["mesh"]
		_mech_ir(part, 877 + int(sg[2]))
		holder.add_child(part)
		parts.append([part, sg[0], sg[1]])
		if int(sg[1]) <= 1 and part.mesh != null:   # a foot (ankle to toe): its points, for _mech_pad_lift
			var fp := PackedVector3Array()
			for si in part.mesh.get_surface_count():
				fp.append_array(part.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX])
			feet_pts[int(sg[1])] = fp
	holder.set_meta("mech", parts)
	holder.set_meta("mech_bones", Vector2(thigh_i / 65536.0, shin_i / 65536.0))   # (its knees: _mech_knees)
	holder.set_meta("mech_rest", p.duplicate())      # (its own steps start from it: _mech_own_pose)
	if not (feet_pts[0] as PackedVector3Array).is_empty() and not (feet_pts[1] as PackedVector3Array).is_empty():
		holder.set_meta("pad_pts", feet_pts)
	return _pose_mech(holder, p) + 0.1


# Infrared: the walker is drawn by the soldier draw, which swaps the view's remap for table 62 around the whole unit
# (0x29C96E), its 3D parts included: their materials' twins with that table (live, model.gdshader).
func _mech_ir(part: MeshInstance3D, rid: int) -> void:
	if not live or part.mesh == null:
		return
	for s in part.mesh.get_surface_count():
		var sm := part.mesh.surface_get_material(s) as ShaderMaterial
		if sm == null or sm.shader != TNObjects.MODEL_SHADER or not sm.get_shader_parameter("has_ir"):
			continue
		var k := "mechir%d/%d/%s" % [rid, s, pal_key]
		if not mats.has(k):
			var tw := sm.duplicate() as ShaderMaterial
			tw.set_shader_parameter("ir_table", 3)
			mats[k] = tw
		part.set_surface_override_material(s, mats[k])


# A walker's knees (joints 4 / 5) as the game draws them: half way between hip and ankle (a walker small on its screen)
# or solved with its two bones (mech_bones: thigh 0.300, shin 0.391) and bent backwards, away from the foot (every one
# drawn up close: both lengths within 0.002, its bend 0.11 to 0.27 off the hip-ankle line). The game writes them only
# when it draws the walker: one it does not draw (behind the eye, beyond its range) keeps the knees where it last drew
# it, 0.3 to 3 units off as it walks on, and its legs were drawn pulled apart, the shins hanging off to one side (QA of
# 01/12/2026). Such a knee, neither half way nor at both bones' lengths, is put back from the hip and the ankle as the
# game's own rule puts it (checked on its 56 solved knees: within 0.0035). Returns p, or a copy with the knees put back.
const MECH_KNEE_MID := 0.03                    # a knee this near the middle of hip and ankle: the game's far one
const MECH_KNEE_BONE := 0.012                  # a knee within this of both bones' lengths: the game's near one


func _mech_knees(holder: Node3D, p: Array) -> Array:
	var bones: Vector2 = holder.get_meta("mech_bones", Vector2(0.3003, 0.3911))
	var q := p
	var copied := false
	for s in 2:
		var hip: Vector3 = p[6 + s]
		var knee: Vector3 = p[4 + s]
		var ankle: Vector3 = p[2 + s]
		if knee.distance_to((hip + ankle) * 0.5) < MECH_KNEE_MID:
			continue
		if absf(knee.distance_to(hip) - bones.x) < MECH_KNEE_BONE and absf(ankle.distance_to(knee) - bones.y) < MECH_KNEE_BONE:
			continue
		var d := ankle - hip
		var r := d.length()
		if r < 0.001:
			continue
		var dn := d / r
		var m := clampf((bones.x * bones.x - bones.y * bones.y + r * r) / (2.0 * r), -bones.x, bones.x)
		var f: Vector3 = (p[s] as Vector3) - ankle         # the foot, level (the toe ahead of its ankle): the knee bends
		f.y = 0.0                                          # away from it, the game's (0x27f2a4, its walker's side)
		var fp := f - dn * f.dot(dn)
		if fp.length() < 0.0001:
			fp = Vector3(0.0, 0.0, 1.0) - dn * dn.z        # (no foot: the walker's forward)
		if fp.length() < 0.0001:
			continue
		if not copied:
			q = p.duplicate()
			copied = true
		q[4 + s] = hip + dn * m - fp.normalized() * sqrt(maxf(bones.x * bones.x - m * m, 0.0))
	return q


# Puts a mech's parts (3D models, not stretched) on its joints: this standing pose at load, the game's own
# joints every frame in live mode (it walks like the suits). Returns the highest joint.
func _pose_mech(holder: Node3D, p: Array) -> float:
	p = _mech_knees(holder, p)
	if holder.has_meta("mech_fade"):                 # (from the game's pose to its own steps and back: _mech_steps)
		var fd: Array = holder.get_meta("mech_fade")
		var k := float(_ticks() - int(fd[1])) / POSE_FADE
		if k >= 1.0 or k < 0.0:
			holder.remove_meta("mech_fade")
		else:
			k = k * k * (3.0 - 2.0 * k)
			var q := p.duplicate()
			for j in mini(10, mini(q.size(), (fd[0] as Array).size())):
				q[j] = (fd[0][j] as Vector3).lerp(p[j], k)
			p = q
	holder.set_meta("mech_shown", p)                 # (the pose drawn, its knees put back: a fade starts from it)
	var lift: Vector2 = holder.get_meta("pad_lift", Vector2.ZERO)
	if lift != Vector2.ZERO:                         # (its feet on Uplink's ground: _mech_pad_lift)
		p = p.duplicate()
		for s in 2:
			p[s] = (p[s] as Vector3) + Vector3(0.0, lift[s], 0.0)
			p[2 + s] = (p[2 + s] as Vector3) + Vector3(0.0, lift[s], 0.0)
	var top := 0.0
	var f_hips := _facing(p[6], p[7])
	for part in holder.get_meta("mech"):
		var a: Vector3 = p[part[1]]
		var b: Vector3 = p[part[2]]
		var node: MeshInstance3D = part[0]
		node.transform = _mech_part_xf(a, b, f_hips)
		top = maxf(top, maxf(a.y, b.y))
	return top


# A walker's part on its two joints (pose axes), in the walker's frame: as the game places it (0x2F737C), the feet too:
# y along its segment (a foot: ankle to toe, down the slope to the ground; model y, mesh -Y, runs from a to b), x the
# mech's facing square to it (the game's reference vectors at suit +0x26F, all "backwards" in the mech's frame, x =
# minus that)
func _mech_part_xf(a: Vector3, b: Vector3, f_hips: Vector3) -> Transform3D:
	var ga := Vector3(a.z, a.y, a.x)
	var d := Vector3(b.z, b.y, b.x) - ga
	var down := d.normalized() if d.length() > 0.0001 else Vector3.DOWN
	var yn := -down
	var fw := f_hips
	if absf(fw.dot(yn)) > 0.95:
		fw = Vector3(0, 1, 0)
	var xn := (fw - yn * fw.dot(yn)).normalized()
	return Transform3D(Basis(xn, yn, xn.cross(yn)), ga)


func _limb_quad(ld: Dictionary) -> ArrayMesh:
	if ld.has("mesh"):
		return ld["mesh"]
	var w: float = ld["size"].x
	var h: float = ld["size"].y
	var a1: float = ld["a1"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
	for c in corners:
		st.set_uv(c)
		st.add_vertex(Vector3((c.x - 0.5) * w, c.y * h - a1, 0.0))
	var mesh := st.commit()
	ld["mesh"] = mesh
	return mesh


func _limb_mat(suit: int, part: int, ld: Dictionary, shade := -1.0) -> ShaderMaterial:
	var k := "limb%d/%d/%s/%.2f" % [suit, part, pal_key, shade]
	if mats.has(k):
		return mats[k]
	var sm := ShaderMaterial.new()
	sm.shader = LIMB
	sm.set_shader_parameter("views", ld["tex"])
	sm.set_shader_parameter("view_count", ld["views"])
	sm.set_shader_parameter("shade", shade if shade >= 0.0 else 1.0)
	if live and cur_ir.has(62) and objects_ok:      # infrared: the suits and their pieces through table 62
		var ti := objects.limb_ir(suit, part, pal_key, 62, cur_ir[62])
		if ti != null:
			sm.set_shader_parameter("views_ir", ti)
			sm.set_shader_parameter("has_ir", true)
	if shade < 0.0:                                 # a standing suit: lit like the game's (_limb_light)
		sm.set_meta("lit", true)
		_limb_light_set(sm)
	mats[k] = sm
	return sm


# The game's light on the standing suits (limb.gdshader lit), for the map: its light direction without the sky's
# azimuth offset (the game's own model light vector, 0x36244F), ambient (amb + 1) / 2 and diffuse from resource 82,
# and the planet's shade rows (resource 53) as colour gains, weighted by how often each colour shows on the limbs
# (linear light: the textures are). The infrared view: unlit (the game swaps its palette remap, no light per limb).
var limb_light := {}


func _limb_light(m: Dictionary) -> void:
	var light: Vector2 = m.get("light", Vector2(0.0, TAU / 8.0))
	var dir := Vector3(cos(light.y) * cos(light.x), sin(light.y), cos(light.y) * sin(light.x))
	var rows := PackedVector3Array()
	rows.resize(16)
	rows.fill(Vector3.ONE)
	var cls := PackedVector3Array()
	cls.resize(112)
	cls.fill(Vector3.ONE)
	var sr: PackedByteArray = (m.get("planet_data", {}) as Dictionary).get("shade_rows", PackedByteArray())
	if sr.size() >= 16 * 256 and objects_ok:
		var hist := objects.limb_histogram()
		var lin := PackedVector3Array()
		lin.resize(256)
		for i in 256:
			var c := (pal[i] as Color).srgb_to_linear()
			lin[i] = Vector3(c.r, c.g, c.b)
		var base := Vector3.ZERO
		for i in 256:
			base += lin[i] * hist[i]
		for r in 15:
			var fo := 256 * (15 - r)                 # the game's row r = file row 15 - r
			var acc := Vector3.ZERO
			for i in 256:
				acc += lin[sr[fo + i]] * hist[i]
			rows[r] = Vector3(acc.x / maxf(base.x, 1e-6), acc.y / maxf(base.y, 1e-6), acc.z / maxf(base.z, 1e-6))
		# per colour class (limb_light.gdshaderinc): the same gains over the colours of each class alone
		var cw := []
		for i in 256:
			cw.append(_limb_class(lin[i]))
		for c in 7:
			var cb := Vector3.ZERO
			for i in 256:
				cb += lin[i] * (hist[i] * cw[i][c])
			for r in 15:
				var g := rows[r]
				if cb.length() > 1e-4:
					var fo := 256 * (15 - r)
					var acc := Vector3.ZERO
					for i in 256:
						if cw[i][c] > 0.0:
							acc += lin[sr[fo + i]] * (hist[i] * cw[i][c])
					g = Vector3(acc.x / maxf(cb.x, 1e-6) if cb.x > 1e-5 else g.x, acc.y / maxf(cb.y, 1e-6) if cb.y > 1e-5 else g.y,
							acc.z / maxf(cb.z, 1e-6) if cb.z > 1e-5 else g.z)
				cls[7 * r + c] = g
	limb_light = {"dir": dir, "amb": (float(m.get("light_amb", 0.3)) + 1.0) * 0.5, "dif": float(m.get("light_dif", 0.7)),
			"rows": rows, "cls": cls}
	for k in mats:
		if mats[k] is ShaderMaterial and (mats[k] as ShaderMaterial).has_meta("lit"):
			_limb_light_set(mats[k])


func _limb_light_set(sm: ShaderMaterial) -> void:
	if limb_light.is_empty():
		return
	sm.set_shader_parameter("lit", not ir_on)
	sm.set_shader_parameter("light_dir", limb_light["dir"])
	sm.set_shader_parameter("light_amb", limb_light["amb"])
	sm.set_shader_parameter("light_dif", limb_light["dif"])
	sm.set_shader_parameter("light_rows", limb_light["rows"])
	sm.set_shader_parameter("light_cls", limb_light["cls"])


# a colour's weights over the 7 classes of limb_light.gdshaderinc (the same sums: neutral, then the six hues)
static func _limb_class(c: Vector3) -> Array:
	var mx := maxf(c.x, maxf(c.y, c.z))
	var mn := minf(c.x, minf(c.y, c.z))
	var d := mx - mn
	var sat := d / maxf(mx, 1e-4)
	var h := 0.0
	if d > 1e-5:
		if mx == c.x:
			h = fposmod((c.y - c.z) / d, 6.0)
		elif mx == c.y:
			h = (c.z - c.x) / d + 2.0
		else:
			h = (c.x - c.y) / d + 4.0
	var t := clampf((sat - 0.15) / 0.2, 0.0, 1.0)
	var wn := 1.0 - t * t * (3.0 - 2.0 * t)
	var k := int(floorf(h)) % 6
	var f := h - floorf(h)
	var w := [wn, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	w[1 + k] += (1.0 - wn) * (1.0 - f)
	w[1 + (k + 1) % 6] += (1.0 - wn) * f
	return w


func _add_zone(m: Dictionary, z: Dictionary) -> MeshInstance3D:
	# script zone (waypoint, trigger, drop / pickup point): thin post, name at eye level
	var ground := TNData.height_at(m, z["x"], z["y"])
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.07
	cyl.bottom_radius = 0.07
	cyl.height = 6.0
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.material_override = mats["zone"]
	mi.position = Vector3(z["x"], ground + 3.0, z["y"])
	mi.add_to_group("zones")
	mi.visible = zones_on
	var l := Label3D.new()
	l.text = z["name"]
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 40
	l.pixel_size = 0.018
	l.modulate = Color(1.0, 0.9, 0.3)
	l.outline_size = 12
	l.visibility_range_end = 300.0
	l.fixed_size = false
	l.position = Vector3(0, 3.6, 0)
	mi.add_child(l)
	world.add_child(mi)
	return mi


func _drop_zone(mis: Dictionary) -> Vector2:
	for z in mis.get("zones", []):
		if z["name"].to_lower().contains("drop"):
			return Vector2(z["x"], z["y"])
	return Vector2(256, 256)


func _place_camera(m: Dictionary, mis: Dictionary) -> void:
	var target := _drop_zone(mis)
	var ground := TNData.height_at(m, target.x, target.y)
	yaw = 0.0
	pitch = -0.45
	camera.position = Vector3(target.x, ground + 28.0, target.y + 45.0)
	var args := OS.get_cmdline_user_args()
	var c := args.find("--cam")          # test: --cam x,y,height_above_ground,yaw_deg,pitch_deg
	if c >= 0 and c + 1 < args.size():
		var v := args[c + 1].split_floats(",")
		camera.position = Vector3(v[0], TNData.height_at(m, v[0], v[1]) + v[2], v[1])
		yaw = deg_to_rad(v[3])
		pitch = deg_to_rad(v[4])
	camera.rotation = Vector3(pitch, yaw, 0)


func _screenshot(path: String) -> void:
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot ", path)
	get_tree().quit()


# ------------------------------------------------------------------ camera
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			look = event.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if look else Input.MOUSE_MODE_VISIBLE
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			speed = minf(speed * 1.25, 400.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			speed = maxf(speed / 1.25, 2.0)
	elif event is InputEventMouseMotion and look:
		yaw -= event.relative.x * 0.003
		pitch = clampf(pitch - event.relative.y * 0.003, -1.5, 1.5)
		camera.rotation = Vector3(pitch, yaw, 0)
	elif event is InputEventKey and _look_keys(event):
		pass
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB:
				panel.visible = not panel.visible
			KEY_F2:
				labels_on = not labels_on
				get_tree().call_group("labels", "set_visible", labels_on)
			KEY_F3:
				zones_on = not zones_on
				get_tree().call_group("zones", "set_visible", zones_on)
			KEY_F4:
				veg_on = not veg_on
				get_tree().call_group("vegetation", "set_visible", veg_on)
			KEY_F6:
				if editor:
					editor.toggle()


# old school mode: the game's look over the 3D view, under its HUD (F12)
func _make_oldschool() -> void:
	var rl := CanvasLayer.new()
	rl.layer = -1
	add_child(rl)
	oldschool_rect = ColorRect.new()
	oldschool_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	oldschool_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rm := ShaderMaterial.new()
	rm.shader = OLDSCHOOL
	oldschool_rect.material = rm
	oldschool_rect.visible = false                      # shown once the planet's palette is known
	rl.add_child(oldschool_rect)
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	var k := int(cfg.get_value("look", "old_sharp", 1))
	old_sharp = k if k in OLD_SHARP else 1
	_oldschool_grid()
	get_viewport().size_changed.connect(_oldschool_grid)   # (its grid is counted in the window's pixels)


# the planet's palette for it (each new map); live: on from the start (--smooth: off), the map viewer: off (F12;
# TN_OLDSCHOOL=1: on)
func _oldschool_palette() -> void:
	if oldschool_rect != null and pal_key != oldschool_key and pal.size() >= 256:
		var pimg := Image.create(256, 1, false, Image.FORMAT_RGB8)
		for i in 256:
			pimg.set_pixel(i, 0, pal[i])
		(oldschool_rect.material as ShaderMaterial).set_shader_parameter("pal_tex", ImageTexture.create_from_image(pimg))
		(oldschool_rect.material as ShaderMaterial).set_shader_parameter("first_index", pal_first)
		if oldschool_key == "":
			oldschool_rect.visible = (live and not ("--smooth" in OS.get_cmdline_user_args()) and OS.get_environment("TN_OLDSCHOOL") == "1") \
					or (not live and OS.get_environment("TN_OLDSCHOOL") == "1")     # (the map viewer: on when asked)
			if OS.get_environment("TN_BENCH") != "":      # a benchmark is always run in Uplink's own look (one look: results compare)
				oldschool_rect.visible = false
			_apply_look()
		oldschool_key = pal_key


func _oldschool_toggle() -> void:
	if demo_bench != null and (demo_bench.running or (demo_bench.film and not demo_bench.done)):
		return                                          # (not during a benchmark's run: see _oldschool_palette)
	if oldschool_rect != null and oldschool_key != "":
		oldschool_rect.visible = not oldschool_rect.visible
		_apply_look()
		_mode_toast("Old school look: " + ("on" if oldschool_rect.visible else "off"))


# How fine the old school's pixel grid is (Shift+F12, kept in viewer.cfg): the game's own pixels (848 x 400 over the
# window, its HD screen), 2 or 3 times as many each way, or the window's own (0): the palette alone is then left of
# the look. Never finer than the window. The HUD's side views follow (_sub_views).
const OLD_GRID := Vector2(848, 400)
const OLD_SHARP := [1, 2, 3, 0]
var old_sharp := 1


func _old_grid(k: int) -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	return vs if k <= 0 else (OLD_GRID * k).min(vs)


func _oldschool_grid() -> void:
	if oldschool_rect != null:
		(oldschool_rect.material as ShaderMaterial).set_shader_parameter("grid", _old_grid(old_sharp))


# the next one that changes something in this window (1280 x 720: twice the game's pixels is already the window's)
func _oldschool_sharper() -> void:
	if oldschool_rect == null or not oldschool_rect.visible:
		return
	var was := _old_grid(old_sharp)
	var i := OLD_SHARP.find(old_sharp)
	for n in OLD_SHARP.size():
		i = (i + 1) % OLD_SHARP.size()
		if _old_grid(OLD_SHARP[i]) != was:
			break
	old_sharp = OLD_SHARP[i]
	_oldschool_grid()
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	cfg.set_value("look", "old_sharp", old_sharp)
	cfg.save(CFG)
	var g := _old_grid(old_sharp)
	_mode_toast("Pixels: " + ("Max" if g == get_viewport().get_visible_rect().size else "%d×" % old_sharp))


# A line at the top of the window for a moment (a setting just changed).
var note_label: Label
var note_n := 0


# the bridge's noclip (the launcher's Cheats, a solo mission: live/noclip.py), what it says when its key is pressed
const NOCLIP_NEWS := {1: "Noclip ON  -  move keys to fly, Space / Ctrl up / down, Shift faster", 0: "Noclip OFF",
		2: "Noclip: only in a mission", 3: "Noclip: not in co-op", 4: "Noclip OFF"}

func _note(text: String) -> void:
	if note_label == null:
		var nl := CanvasLayer.new()
		nl.layer = 20                                   # over the game's HUD
		add_child(nl)
		note_label = Label.new()
		note_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
		note_label.offset_top = 8
		note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		note_label.add_theme_font_size_override("font_size", 20)
		note_label.add_theme_color_override("font_color", Color(1, 1, 0.4))
		note_label.add_theme_color_override("font_outline_color", Color.BLACK)
		note_label.add_theme_constant_override("outline_size", 5)
		nl.add_child(note_label)
	note_label.text = text
	note_label.visible = true
	note_n += 1
	var mine := note_n
	await get_tree().create_timer(2.5).timeout
	if mine == note_n:
		note_label.visible = false


# The mission's sky (see TNObjects.load_sky): shader sky with the cloud texture and the haze color
# (also the fog color), sprites placed by azimuth / elevation, the moon and the sunlight in the
# map's light direction (map resource 82).
func _set_sky(path: String, light: Vector2) -> void:
	for c in sky_root.get_children():
		c.queue_free()
	sky_items.clear()
	var sk: Dictionary = objects.load_sky(path, pal) if objects_ok and path != "" else {}
	# the map's light direction (azimuth, elevation; game y axis = Godot z), azimuth 0 along +x: the light levels the
	# maps store are baked from it so (MAP10 99.6 % of points, MAP23 99.85 %), and the game lights its models with
	# (sin az cos el, -sin el, cos az cos el) in its 3D library's axes (0x29E5FC), which place world x on their z
	var to_light := Vector3(cos(light.y) * cos(light.x), sin(light.y), cos(light.y) * sin(light.x))
	sun.look_at_from_position(Vector3.ZERO, -to_light, Vector3.UP if absf(to_light.y) < 0.99 else Vector3.FORWARD)
	sun_to = to_light
	cloud_cover = null
	if sk.is_empty():
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.32, 0.5, 0.78)
		sm.sky_horizon_color = Color(0.72, 0.78, 0.86)
		sm.ground_horizon_color = Color(0.72, 0.78, 0.86)
		env.sky.sky_material = sm
		env.fog_light_color = Color(0.7, 0.76, 0.84)
		_haze_globals()
		for gm in ground_mats:
			gm.set_shader_parameter("cloud_shadows", false)
		return
	var mat := ShaderMaterial.new()
	mat.shader = SKY_SHADER
	mat.set_shader_parameter("has_clouds", sk["clouds"] != null)
	mat.set_shader_parameter("has_stars", sk.get("stars") != null)
	if sk.get("stars") != null:
		mat.set_shader_parameter("stars", sk["stars"])
	if sk["clouds"] != null:
		mat.set_shader_parameter("clouds", sk["clouds"])
		mat.set_shader_parameter("clouds_soft", sk["clouds"])
		mat.set_shader_parameter("levels", sk["cloud_levels"])
		mat.set_shader_parameter("levels_soft", sk["cloud_levels"])
		var band: Array = sk["band_rain"] if int(mis_params.get("weather_kind", 0)) == 2 else sk["band"]
		var bi := Image.create(5, 1, false, Image.FORMAT_RGB8)   # sampled as the cloud texels are (the same colours)
		for i in 4:
			bi.set_pixel(i, 0, band[i])
		# 5th: under the horizon, where no ground is drawn (beyond the outer map, 256 units past the map's edge),
		# the map's mean ground colour at the modern look's full haze (tn_haze: 0.70 of the haze colour, sRGB)
		bi.set_pixel(4, 0, far_ground.lerp(sk["haze"], 0.7))
		mat.set_shader_parameter("bands", ImageTexture.create_from_image(bi))
	var haze: Color = sk["haze"]
	mat.set_shader_parameter("haze", Vector3(haze.r, haze.g, haze.b))
	env.sky.sky_material = mat
	env.fog_light_color = haze
	_haze_globals()
	mat.set_shader_parameter("gain", LIVE_SKY if live else 1.0)
	mat.set_shader_parameter("desat", 1.0 / LIVE_SATURATION if live else 1.0)
	if sk.get("light") != null:                         # the clouds lighten towards the horizon
		var lt: Color = sk["light"]
		if int(mis_params.get("weather_kind", 0)) == 2 and pal.size() > 0x20:
			lt = pal[0x20]                              # rain (0x2A7085): its far band in greys 0x20.. (not 0xA2..)
		mat.set_shader_parameter("light", Vector3(lt.r, lt.g, lt.b))
		sky_light = lt
	else:
		sky_light = haze                                # (no clouds: the horizon's haze, not the last sky's clouds:
		# the water mirrored a white horizon under a black night sky)
	sky_clouds = sk["clouds"]
	sky_haze = haze
	# (no cloud shadows where it rains or snows: the sky is overcast, and its storm wind sent the shadows racing over
	# the ground)
	cloud_cover = _cloud_cover(sk["clouds"]) if fx_cloud_shadows and int(mis_params.get("weather_kind", 0)) == 0 else null
	mat.set_shader_parameter("has_ir", false)
	if live and cur_ir.has(60) and sk.get("cloud_idx") != null:   # infrared: the cloud layer through table 60 (0x2A7654)
		var c60: PackedColorArray = cur_ir[60]
		var cidx: PackedByteArray = sk["cloud_idx"]
		var t151: PackedByteArray = sk.get("cloud_haze", PackedByteArray())
		var ilayers: Array[Image] = []
		for k in 8:
			var rgb := PackedByteArray()
			rgb.resize(256 * 256 * 3)
			for p in 256 * 256:
				var c: Color = c60[t151[k * 256 + cidx[p]] if k > 0 and t151.size() >= 2048 else cidx[p]]
				rgb[3 * p] = c.r8
				rgb[3 * p + 1] = c.g8
				rgb[3 * p + 2] = c.b8
			var li := Image.create_from_data(256, 256, false, Image.FORMAT_RGB8, rgb)
			li.generate_mipmaps()
			ilayers.append(li)
		var iarr := Texture2DArray.new()
		iarr.create_from_images(ilayers)
		var bimg := Image.create(4, 1, false, Image.FORMAT_RGB8)
		for i in 4:
			bimg.set_pixel(i, 0, c60[0xA5 - i])
		mat.set_shader_parameter("levels_ir", iarr)
		mat.set_shader_parameter("bands_ir", ImageTexture.create_from_image(bimg))
		mat.set_shader_parameter("has_ir", true)
	sky_haze_lut = null
	var t150: PackedByteArray = sk.get("haze_rows", PackedByteArray())
	if t150.size() >= 4096 and pal.size() >= 256:      # the colour of each palette index at each haze level
		var rgb := PackedByteArray()
		rgb.resize(4096 * 3)
		for i in 4096:
			var c: Color = pal[t150[i]]
			rgb[3 * i] = c.r8
			rgb[3 * i + 1] = c.g8
			rgb[3 * i + 2] = c.b8
		sky_haze_lut = ImageTexture.create_from_image(Image.create_from_data(256, 16, false, Image.FORMAT_RGB8, rgb))
		sky_haze_idx = ImageTexture.create_from_image(Image.create_from_data(256, 16, false, Image.FORMAT_R8,
				t150.slice(0, 4096)))
		# the haze rows give the far ground the base colours 1-16 (the temperate planet's greens go to its teal greys
		# 1 and 2 from level 12 on): the old school pass then needs them, or it turned that far ground a neutral grey
		var base_n := 0
		for i in range(256, 4096):
			if i % 256 >= 17 and t150[i] >= 1 and t150[i] < 17:
				base_n += 1
		if base_n > 40:
			pal_first = 1
			if oldschool_rect != null:
				(oldschool_rect.material as ShaderMaterial).set_shader_parameter("first_index", pal_first)
	for sm in ground_mats + [mats["water"]]:
		_sky_to(sm)
	_apply_look()
	var sprites: Array = sk["items"].duplicate()
	if sk["clouds"] != null:
		sprites.clear()                                 # under a cloud ceiling the game shows none of them: no sun,
		# moon or little clouds on a full turn of the running game (they are beyond its opaque ceiling); only the
		# skies without clouds (space) show them
	elif sk.get("moon") != null:
		var moon: Dictionary = sk["moon"].duplicate()
		moon["moon"] = true
		moon["az"] = light.x
		moon["el"] = light.y
		sprites.append(moon)
	for it in sprites:
		var az: float = it["az"]
		var el: float = it["el"]
		var q := QuadMesh.new()                         # (1 x 1: sized and placed by sky_item.gdshader)
		# (sky_item.gdshader: the game's colours whatever the view's adjustments, behind the modern look's horizon glow)
		var m3 := ShaderMaterial.new()
		m3.shader = SKY_ITEM
		m3.set_shader_parameter("dir", Vector2(az, el))
		m3.set_shader_parameter("dist", SKY_DISTANCE)
		m3.set_shader_parameter("game_place", live)
		# held at its place in the sky (TN_SKY_EXACT=1: in the screen's frame as the game's routine does, where it
		# slides against the ground and the stars as the view turns)
		m3.set_shader_parameter("pinned", not sky_exact)
		m3.set_shader_parameter("tex", it["tex"])
		m3.set_shader_parameter("haze", Vector3(haze.r, haze.g, haze.b))
		m3.set_shader_parameter("modern", _is_modern())
		m3.set_shader_parameter("gain", LIVE_SKY if live else 1.0)
		m3.set_shader_parameter("desat", 1.0 / LIVE_SATURATION if live else 1.0)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = m3
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = AABB(Vector3.ONE * -SKY_DISTANCE * 2.0, Vector3.ONE * SKY_DISTANCE * 4.0)   # (moved in the shader)
		sky_root.add_child(mi)
		sky_items.append([mi, az, el, 0.0 if it.get("moon", false) else 1.0, it["size"]])
	sky_items_key = Vector4.INF
	_sky_items_place()


var far_ground := Color(0.5, 0.5, 0.5)      # the ground at the outer map's edge (sRGB), _mean_ground


# The mean colour of the ground at the outer map's edge (what the far ground under the horizon continues): its tiles'
# mean colours along the outer grid's border (8 points deep), or over the detail grid without one.
func _mean_ground(m: Dictionary, pl: Dictionary) -> Color:
	var cols = pl.get("tile_color", [])
	var g: Dictionary = m.get("outer", {})
	var rim := 8
	if not g.has("tilemap"):
		g = m.get("detail", {})
		rim = 1 << 20
	if cols.is_empty() or not g.has("tilemap"):
		return Color(0.5, 0.5, 0.5)
	var img: Image = g["tilemap"]
	var w := img.get_width()
	var h := img.get_height()
	var acc := Vector3.ZERO
	var n := 0
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			if mini(mini(x, w - 1 - x), mini(y, h - 1 - y)) >= rim:
				continue
			var ti := int(round(img.get_pixel(x, y).r * 255.0))
			if ti < cols.size():
				var c: Color = cols[ti]
				acc += Vector3(c.r, c.g, c.b)
				n += 1
	acc /= maxf(1.0, float(n))
	return Color(acc.x, acc.y, acc.z)


# The sky's pictures as the game draws them (EN 0x2A80FC, called by 0x2A6C40 for the one on the light's side and for
# resource 153's list): in the main view's own frame, not at a place in the world. Their middle (0x2A8244: minus half
# the width and height) at fx tan(azimuth - heading) across from the view's centre and fy tan(elevation - pitch) up
# (fx, fy: the view's pixels per unit of tangent, 0x41EBCC / 0x41EBD0), the list's pictures then (eye's height + 64) /
# 384 fy lower (0x2A816C, the eye's height 0x41EB70: the Earth went down when the player jumped); their size the
# picture's pixels, twice its rows, in the game's 320x400 display at any zoom (0x2A81A2, 0x2A81B9: 51 x 82 for the
# 51 x 41 Earth). The game's 3D draws fx and fy times 1.1 per unit of tangent (0x29EB6F): those pixels are turned into
# that 3D's angles (sky_item.gdshader), so they keep the angles of the game's 320x400 view in every display and do not
# grow on the screen when zooming. Live: for the game's eye, its view's width (320 full view, 298 or 318 the cockpit)
# and helmet zoom (the bridge's SKYP); the map viewer: a world direction for the eye at the drop zone (sky_ref_y).
# Live they are then held at one place in the sky (sky_item.gdshader pinned): the direction the game shows them in when
# the view is level and turned to them, for an eye standing at the drop zone (sky_ref_y). Left in the screen's frame
# as the game's routine has them, they slid against the ground and the stars each time the view turned or tilted (the
# game's own pictures do: its sky routine's focal length is 1.1 times shorter than its 3D's), and with the eye's own
# height they went down each time the player jumped or climbed. TN_SKY_EXACT=1: both as the game.
var sky_items := []          # [node, azimuth, elevation, 1: the list's (0: the light's side), picture size]
var sky_items_key := Vector4.INF
var sky_exact := OS.get_environment("TN_SKY_EXACT") == "1"
var sky_ref_y := 0.0         # the eye's height the sky's pictures are placed for (_load)
var sky_view := Vector3(160.0, 265.97, 1.0)   # 320x400: half the view's width, fy at the normal zoom, helmet zoom
const SKY_EYE := 0.4         # the eye above the ground (entity z + 0x38FB1C + 0x3000, 0x2752C4: 0.39 measured)
const SKY_GAME_K := 1.1


func _sky_items_place() -> void:
	var eye: float = (cam_to[0] as Vector3).y if live and cam_t > 0 and sky_exact else sky_ref_y
	var key := Vector4((eye + 64.0) / 384.0, sky_view.x, sky_view.y, sky_view.z)
	if key.is_equal_approx(sky_items_key):
		return
	sky_items_key = key
	var keep := []
	for it in sky_items:
		if not is_instance_valid(it[0]):
			continue
		keep.append(it)
		var m3 := (it[0] as MeshInstance3D).material_override as ShaderMaterial
		var drop: float = key.x * it[3]
		var px: Vector2 = it[4]
		m3.set_shader_parameter("size", Vector2(px.x / sky_view.x, 2.0 * px.y / sky_view.y) / (SKY_GAME_K * sky_view.z))
		m3.set_shader_parameter("drop", drop)
		if not live:                                 # (the map viewer: centred where the game puts it, heading on)
			var az: float = it[1]
			var el: float = atan((tan(it[2]) - drop) / SKY_GAME_K)
			(it[0] as Node3D).position = Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az)) * SKY_DISTANCE
	sky_items = keep


func _hud_setup() -> void:
	hud = true
	hud_udp = PacketPeerUDP.new()
	var err := hud_udp.bind(HUD_PORT, "127.0.0.1", 1 << 22)   # ~256 KB of screen per frame
	if err != OK:
		push_warning("HUD port %d: error %d" % [HUD_PORT, err])
	hud_pump = HudPump.new()
	add_child(hud_pump)
	hud_pump.start(hud_udp)
	hud_img = Image.create(320, 400, false, Image.FORMAT_RG8)
	hud_tex = ImageTexture.create_from_image(hud_img)
	hud_pal_img = Image.create(256, 1, false, Image.FORMAT_RGB8)
	hud_pal = ImageTexture.create_from_image(hud_pal_img)
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform sampler2D pal : filter_nearest;
uniform vec4 energy = vec4(0.0);   // the energy bar on the game's screen: x0, y0, x1, y1 (none: zeros)
uniform vec4 armour = vec4(0.0);   // the armour indicator
uniform sampler2D cvd : filter_nearest;   // colour-blind mode (colour_vision.gd): a palette index's colour instead (alpha 1)
uniform bool cvd_on = false;
uniform vec4 cvd_box[32];          // ... only where it marks something: the outline of the game's brackets in the 3D
uniform int cvd_boxes = 0;         // window (not what they frame: the game's own 3D pixels in the old school look),
uniform vec4 cvd_area[4];          // the lock's lines and armour bar beside its brackets (kind 1: its green only, 2: the
uniform int cvd_area_kind[4];      // red only, 3: both),
uniform int cvd_areas = 0;
uniform vec4 cvd_map = vec4(0.0);  // the map panel (its dots) and the armour indicator
uniform vec4 cvd_arm = vec4(0.0);
uniform bool slip_on = false;      // the game's marks (alpha 253: its brackets, the lock's lines) where the view has them
uniform mat3 slip_m = mat3(1.0);   // now (_hud_slip): a ray of the view now -> of the camera the game drew the picture with
uniform vec4 slip_v = vec4(1.0);   // the window's width, height, the view's centre row and focal, in its pixels
uniform bool mk_on = false;        // the game's marks by unit (alpha 192 + the group: _hud_marks), each moved whole
uniform int mk_n = 0;
uniform vec4 mk_off[48];           // ... by its offset (UV)
uniform vec4 mk_src[48];           // ... from its place on the game's screen (x0, y0, x1 + 1, y1 + 1 in 320 x 400)
const vec3 LIT = vec3(255.0, 165.0, 40.0) / 255.0;
const vec3 DIM = vec3(170.0, 95.0, 25.0) / 255.0;
const vec3 BLUE = vec3(135.0, 200.0, 255.0) / 255.0;
bool inside(vec2 p, vec4 r) { return p.x >= r.x && p.x < r.z && p.y >= r.y && p.y < r.w; }
void fragment() {
	vec4 t = texture(TEXTURE, UV);
	vec2 src = UV;
	if (mk_on) {
		float a = t.g * 255.0;
		if (a > 191.5 && a < 240.5) {
			t.g = 0.0;                      // a mark of the game's: not where its picture had it
		}
		for (int k = 0; k < mk_n; k++) {
			vec2 q = UV - mk_off[k].xy;
			vec2 qp = q * vec2(320.0, 400.0);
			if (inside(qp, mk_src[k])) {
				vec4 t2 = texture(TEXTURE, q);
				if (abs(t2.g * 255.0 - (192.0 + float(k))) < 0.5) {
					t = vec4(t2.r, 1.0, 0.0, 0.0);   // ... but where Uplink draws its unit now
					src = q;
					break;
				}
			}
		}
	} else if (slip_on) {
		vec2 s = UV * slip_v.xy;
		vec3 d = slip_m * vec3(s.x - slip_v.x * 0.5, slip_v.z - s.y, -slip_v.w);
		vec4 t2 = vec4(0.0);
		if (d.z < 0.0) {
			vec2 q = vec2(slip_v.x * 0.5 - d.x / d.z * slip_v.w, slip_v.z + d.y / d.z * slip_v.w) / slip_v.xy;
			if (q.x >= 0.0 && q.x < 1.0 && q.y >= 0.0 && q.y < 1.0) {
				t2 = texture(TEXTURE, q);
			}
		}
		if (abs(t2.g * 255.0 - 253.0) < 0.5) {
			t = t2;                         // a mark of the game's: where the view has it now
		} else if (abs(t.g * 255.0 - 253.0) < 0.5) {
			t.g = 0.0;                      // ... and not where the game's picture had it
		}
	}
	float ta = t.g * 255.0;
	if (abs(ta - 253.0) < 0.5 || (ta > 191.5 && ta < 240.5)) {
		t.g = 1.0;                          // (a mark of the game's not moved: where it drew it)
	}
	float i = floor(t.r * 255.0 + 0.5);
	vec3 c = texture(pal, vec2((i + 0.5) / 256.0, 0.5)).rgb;
	vec2 p = src * vec2(320.0, 400.0);
	if (i >= 131.0 && i <= 139.0 && energy.z > energy.x) {
		if (inside(p, energy)) {            // the leds, from the brightest (0x83) to the dimmest (0x8B)
			c = mix(LIT, DIM, (i - 131.0) / 8.0);
		} else if (inside(p, vec4(energy.x - 9.0, energy.y - 6.0, energy.x - 1.0, energy.y + 8.0))) {
			c = mix(LIT, DIM, clamp((i - 136.0) / 3.0, 0.0, 1.0));   // the "E" left of them: its two greens, 0x88 and 0x8B
		}
	}
	bool own = false;
	if (i == 132.0 && inside(p, armour)) {
		c = BLUE;
		own = true;
	}
	if (cvd_on && !own) {
		bool mark = inside(p, cvd_map) || inside(p, cvd_arm);
		for (int k = 0; k < cvd_areas && !mark; k++) {
			int want = cvd_area_kind[k];
			mark = inside(p, cvd_area[k]) && (want == 3 || (want == 1 && i == 132.0) || (want == 2 && i == 68.0));
		}
		for (int k = 0; k < cvd_boxes && !mark; k++) {
			vec4 b = cvd_box[k];
			vec2 q = floor(p);
			mark = inside(p, b) && (q.x == b.x || q.x == b.z - 1.0 || q.y == b.y || q.y == b.w - 1.0);
		}
		vec4 r = texture(cvd, vec2((i + 0.5) / 256.0, 0.5));
		if (mark && r.a > 0.5) {
			c = r.rgb;
		}
	}
	COLOR = vec4(c, t.g);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("pal", hud_pal)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud_rect = TextureRect.new()
	hud_rect.texture = hud_tex
	hud_rect.material = mat
	hud_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	hud_rect.stretch_mode = TextureRect.STRETCH_SCALE
	hud_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hud_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud_rect)
	cv_cues = CvCues.new()
	hud_rect.add_child(cv_cues)
	cv_cues.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cv_apply()
	_gm_setup(layer)
	var ml := CanvasLayer.new()                    # the game's screen out of its 3D: over the view and the HUD
	ml.layer = 10
	add_child(ml)
	menu_bg = ColorRect.new()
	menu_bg.color = Color.BLACK
	menu_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_bg.visible = false
	ml.add_child(menu_bg)
	menu_rect = TextureRect.new()
	menu_rect.stretch_mode = TextureRect.STRETCH_SCALE
	menu_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	# the game's own pixels (640 x 480 in its menus) blown up crisp: each pixel flat, only its edges blended over one
	# window pixel ("sharp bilinear"), so that uneven scales do not give uneven pixels
	var msh := Shader.new()
	msh.code = """shader_type canvas_item;
uniform float fade = 1.0;
void fragment() {
	vec2 src = vec2(textureSize(TEXTURE, 0));
	vec2 t = UV * src;
	vec2 sc = 1.0 / max(fwidth(t), vec2(1e-4));
	vec2 c = fract(t) - 0.5;
	vec2 r = max(0.5 - 0.5 / sc, vec2(0.0));
	vec2 f = (c - clamp(c, -r, r)) * sc + 0.5;
	COLOR = texture(TEXTURE, (floor(t) + f) / src);
	COLOR.a *= fade;
}"""
	var mmat := ShaderMaterial.new()
	mmat.shader = msh
	menu_rect.material = mmat
	menu_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	menu_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE   # (placed by _menu_place)
	menu_rect.visible = false
	ml.add_child(menu_rect)
	var mbg := ColorRect.new()
	mbg.color = Color.BLACK
	mbg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hd_movie_box = AspectRatioContainer.new()
	hd_movie_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	hd_movie_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hd_movie_box.visible = false
	hd_movie = VideoStreamPlayer.new()
	hd_movie.expand = true
	hd_movie.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hd_movie_box.add_child(hd_movie)
	mbg.visible = false
	ml.add_child(mbg)
	ml.add_child(hd_movie_box)
	hd_movie_box.set_meta("bg", mbg)
	_compass_setup()


# The compass at the top is the game's own, in its screen: a new picture per game frame (~30 a second), while the view
# follows the heading 120 times a second, so it moved by jerks. Its strip (COMPASS in the 320 x 400 screen: 256 pixels
# = 360 degrees) is drawn again every frame over it, shifted by what the heading turned since. Where the letters are in
# each game picture: measured on it (their pixels against the first picture's, the best match near where the heading
# puts them); how the heading maps to that: learnt while playing (the direction when turning, the offset when still:
# the game's own compass until then). The game's yellow brackets stay in place.
const COMPASS := Rect2i(32, 5, 256, 17)
const COMPASS_ROWS := [9, 10, 11, 12, 13, 14, 15, 16, 17]   # all the letters' rows (N / S and E / W look alike in the
                                                           # middle ones: half a turn off now and then)
var compass_rect: TextureRect
var compass_mat: ShaderMaterial
var compass_ref := []                          # per row: x of the letters' pixels in the first picture
var compass_sig := ""                          # the game picture last measured
var compass_phase := 0.0                       # where its letters are (pixels from the first picture)
var compass_prev := []                         # [heading, phase] of the previous game picture
var compass_votes := 0                         # the direction: + when letters and heading move together
var compass_off := Vector2.ZERO                # the offset (an average on a circle)
var compass_yaw := 0.0                         # the heading when it last moved more than 0.5 degree, and when
var compass_yaw_t := 0
var compass_rows := []                         # the letters' pixels of the last game picture read, and which one
var compass_read := -1
var hud_version := 0                           # game pictures received (the compass reads only a new one)


func _compass_setup() -> void:
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform sampler2D hud : filter_nearest;
uniform sampler2D pal : filter_nearest;
uniform float shift = 0.0;
uniform vec4 strip = vec4(32.0, 5.0, 256.0, 17.0);
vec3 col(vec2 px) {
	vec4 t = texture(hud, (floor(px) + 0.5) / vec2(320.0, 400.0));
	return texture(pal, vec2((floor(t.r * 255.0 + 0.5) + 0.5) / 256.0, 0.5)).rgb;
}
bool yellow(vec3 c) { return c.r > 0.55 && c.g > 0.45 && c.b < 0.35; }
void fragment() {
	vec2 p = strip.xy + UV * strip.zw;
	vec3 c0 = col(p);
	vec3 c1 = col(vec2(strip.x + mod(p.x - strip.x - shift, strip.z), p.y));
	COLOR = vec4(yellow(c0) ? c0 : (yellow(c1) ? vec3(0.0) : c1), 1.0);
}"""
	compass_mat = ShaderMaterial.new()
	compass_mat.shader = sh
	compass_mat.set_shader_parameter("hud", hud_tex)
	compass_mat.set_shader_parameter("pal", hud_pal)
	compass_mat.set_shader_parameter("strip", Vector4(COMPASS.position.x, COMPASS.position.y, COMPASS.size.x,
			COMPASS.size.y))
	var cl := CanvasLayer.new()
	cl.layer = 2                               # over the game's screen (1), under its menus (10)
	add_child(cl)
	compass_rect = TextureRect.new()
	compass_rect.texture = hud_tex
	compass_rect.material = compass_mat
	compass_rect.stretch_mode = TextureRect.STRETCH_SCALE
	compass_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	compass_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compass_rect.anchor_left = COMPASS.position.x / 320.0
	compass_rect.anchor_right = COMPASS.end.x / 320.0
	compass_rect.anchor_top = COMPASS.position.y / 400.0
	compass_rect.anchor_bottom = COMPASS.end.y / 400.0
	compass_rect.visible = false
	cl.add_child(compass_rect)


func _compass_update() -> void:
	if compass_rect == null:
		return
	if menu_mode:
		compass_rect.visible = false
		return
	# the strip is the cockpit view's place for it. In the full view (G) the game's bars are there and its compass
	# lower, over the 3D: the strip redrew the bars, shifted as the view turned (#11). The game's own compass then
	if hud_win.size.y > 0 and hud_win.intersects(COMPASS):
		compass_rect.visible = false
		return
	var now := _ticks()
	var yaw: float = cam_to[1]
	if absf(angle_difference(compass_yaw, yaw)) > deg_to_rad(0.5):
		compass_yaw = yaw
		compass_yaw_t = now
	var w := COMPASS.size.x
	if compass_read != hud_version:            # the letters' pixels (light, not the brackets' yellow): read once per
		compass_read = hud_version             # game picture (~30 a second), not every frame
		compass_rows = []
		for y in COMPASS_ROWS:
			var xs := []
			for x in w:
				var c := hud_pal_img.get_pixel(int(round(hud_img.get_pixel(COMPASS.position.x + x, y).r * 255.0)), 0)
				if c.get_luminance() > 0.55 and not (c.r > 0.55 and c.g > 0.45 and c.b < 0.35):
					xs.append(x)
			compass_rows.append(xs)
	var rows := compass_rows
	var n := 0
	for r in rows:
		n += (r as Array).size()
	if n < 6:                                  # no compass on the game's screen
		compass_rect.visible = false
		return
	var learnt := absi(compass_votes) >= 3 and compass_off.length() >= 0.5
	var sig := str(rows)
	if sig != compass_sig:                     # a new game picture: where its letters are
		compass_sig = sig
		if compass_ref.is_empty():
			compass_ref = rows
		var hist := PackedInt32Array()
		hist.resize(w)
		for k in rows.size():
			for p in rows[k]:
				for q in compass_ref[k]:
					hist[posmod(p - q, w)] += 1
		var best := 0
		for d in w:
			if hist[d] > hist[best]:
				best = d
		if learnt:                             # the best match near where the heading puts them
			var c := posmod(int(round(signf(compass_votes) * yaw * w / TAU + compass_off.angle() / TAU * w)), w)
			best = c
			for o in range(-48, 49):
				if hist[posmod(c + o, w)] > hist[best]:
					best = posmod(c + o, w)
		compass_phase = float(best)
		if not compass_prev.is_empty():        # the direction: letters and heading between two game pictures
			var dy := rad_to_deg(angle_difference(compass_prev[0], yaw))
			var dp := wrapf(compass_phase - float(compass_prev[1]), -w / 2.0, w / 2.0)
			if absf(dy) > 3.0 and absf(dp) > 1.0 and absf(dp) < 60.0:
				compass_votes = clampi(compass_votes + (1 if dp * dy > 0.0 else -1), -20, 20)
		compass_prev = [yaw, compass_phase]
	if compass_votes != 0 and now - compass_yaw_t > 250:   # still: the game picture is up to date (and does not
		var a := (compass_phase - signf(compass_votes) * yaw * w / TAU) / w * TAU   # change), the offset
		compass_off = compass_off * 0.8 + Vector2(cos(a), sin(a))
	if not learnt:
		compass_rect.visible = false           # (the game's own compass as it is)
		return
	var want := signf(compass_votes) * yaw * w / TAU + compass_off.angle() / TAU * w
	var shift := wrapf(want - compass_phase, -w / 2.0, w / 2.0)
	if absf(shift) > 120.0:                    # (nearly half a turn off: something is wrong, the game's own)
		compass_rect.visible = false
		return
	compass_mat.set_shader_parameter("shift", shift)
	compass_rect.visible = true


func _hud_update() -> void:
	var last_pal := PackedByteArray()
	var last_huz := PackedByteArray()
	for pk: PackedByteArray in (hud_pump.take() if hud_pump != null else HudPump.all_of(hud_udp)):   # (none: a view the tests made)
		if pk.size() < 9:
			continue
		var tag := pk.slice(0, 3).get_string_from_ascii()
		var frame := pk.decode_u32(3)
		if tag == "MOV":                                 # the game's cutscene: its HD version, if made
			_hd_movie_play(pk.slice(7).get_string_from_ascii().to_upper())
			continue
		if tag == "FAD" and pk.size() >= 11:             # the game's own fade (its palette), see _menu_fade
			game_fade = clampf(pk.decode_float(7), 0.0, 1.0)
			game_fade_t = _ticks()
			continue
		if tag == "MIS":                                 # back in the game's 3D: another mission?
			var mf := pk.slice(7).get_string_from_ascii().to_upper()
			live_mis_name = mf
			if not current.is_empty() and current["entry"]["file"].get_file().to_upper() != mf:
				_load_by_label(mf)
			continue
		if tag == "PIN":                                 # the game holds its cursor: a map dragged (see play_hold)
			if frame & 1:
				_play_hold_pin()
			continue
		if tag == "CUR" and pk.size() >= 15:
			var cw := pk.decode_s16(7)
			var ch := pk.decode_s16(9)
			if frame & 1:                                  # the cursor of the game's 3D (_play_cursor); no size: none
				if cw > 0 and ch > 0 and pk.size() >= 15 + cw * ch * 4:
					var im3 := Image.create_from_data(cw, ch, false, Image.FORMAT_RGBA8, pk.slice(15, 15 + cw * ch * 4))
					var hot3 := Vector2i(pk.decode_s16(11), pk.decode_s16(13))
					if play_cur_img == null or im3.get_data() != play_cur_img.get_data() or hot3 != play_cur_hot:
						play_cur_img = im3
						play_cur_hot = hot3
						play_cur_n += 1
					play_cur_t = _ticks()
				else:
					play_cur_t = -100000
				continue
			if cw > 0 and ch > 0 and pk.size() >= 15 + cw * ch * 4:
				var img := Image.create_from_data(cw, ch, false, Image.FORMAT_RGBA8, pk.slice(15, 15 + cw * ch * 4))
				var hot := Vector2i(pk.decode_s16(11), pk.decode_s16(13))
				if menu_cursor == null or img.get_data() != menu_cursor.get_data() or hot != menu_cursor_hot:
					menu_cursor = img
					menu_cursor_hot = hot
					_menu_cursor_apply()
			continue
		if tag == "MOD" and pk.size() >= 12:
			menu_frame = Vector2i(maxi(1, pk.decode_s16(8)), maxi(1, pk.decode_s16(10)))
			menu_mod_seen = true
			var own := pk.size() >= 13 and pk[12] == 1
			if own != menu_cursor_own:
				menu_cursor_own = own
				_menu_cursor_apply()
			var screen := pk[7] == 1
			if screen and menu_frame.x < 640 and ((photo_on and photo_freeze) or Time.get_ticks_msec() - photo_end_t < 1500):
				screen = false                              # (the mission paused for the photo mode, or just resumed)
			if pk.size() >= 14 and pk[13] == 1 and menu_frame.x < 640:
				screen = false                              # (the game's pause alone: our view kept, _pause_note)
				game_pause_t = Time.get_ticks_msec()
			else:
				game_pause_t = -100000
			_set_menu_mode(screen)
			continue
		if tag == "SCR" and pk.size() > 11:
			if frame != menu_img_n:
				menu_parts.clear()
				menu_img_n = frame
			menu_parts[pk.decode_u16(7)] = pk.slice(11)
			if menu_parts.size() == pk.decode_u16(9):
				var jpg := PackedByteArray()
				for k in menu_parts.size():
					jpg.append_array(menu_parts.get(k, PackedByteArray()))
				# the game's screen size, then the zone that changed (x, y, w, h) and its RGB pixels (zlib)
				if jpg.size() > 12:
					var sw := jpg.decode_u16(0)
					var sh := jpg.decode_u16(2)
					var zx := jpg.decode_u16(4)
					var zy := jpg.decode_u16(6)
					var zw := jpg.decode_u16(8)
					var zh := jpg.decode_u16(10)
					var raw := jpg.slice(12).decompress(zw * zh * 3, FileAccess.COMPRESSION_DEFLATE)
					var whole := zx == 0 and zy == 0 and zw == sw and zh == sh
					if raw.size() == zw * zh * 3 and (whole or (menu_img != null and menu_img.get_size() == Vector2i(sw, sh))):
						var zone := Image.create_from_data(zw, zh, false, Image.FORMAT_RGB8, raw)
						if whole:
							if menu_img == null or menu_img.get_size() != Vector2i(sw, sh):
								menu_size_t = Time.get_ticks_msec()
							menu_img = zone
						else:
							menu_img.blit_rect(zone, Rect2i(0, 0, zw, zh), Vector2i(zx, zy))
						if menu_tex == null or menu_tex.get_size() != Vector2(menu_img.get_size()):
							menu_tex = ImageTexture.create_from_image(menu_img)
							menu_rect.texture = menu_tex
						else:
							menu_tex.update(menu_img)
						menu_fresh = true                               # (shown by _menu_fade)
						menu_img_t = Time.get_ticks_msec()
						var px := menu_img.get_data()
						menu_remnant = px.size() - px.count(0) < px.size() / 50
				menu_parts.clear()
			continue
		if tag == "PAL" and pk.size() >= 15 + 768:
			last_pal = pk                               # the bridge sends every game frame: only the latest is shown
			cv_note(frame, pk)
		elif tag == "HUZ":
			last_huz = pk
		elif tag == "MRK" and pk.size() >= 8:       # its marks by unit (_hud_marks)
			while hud_marks_q.size() > 8:
				hud_marks_q.erase(hud_marks_q.keys()[0])
			var gs := []
			for k in int(pk[7]):
				var o := 8 + 22 * k
				if o + 22 > pk.size():
					break
				gs.append([pk.decode_u16(o), Rect2(pk.decode_s16(o + 2), pk.decode_s16(o + 4),
						pk.decode_s16(o + 6) - pk.decode_s16(o + 2) + 1, pk.decode_s16(o + 8) - pk.decode_s16(o + 4) + 1),
						Vector4(pk.decode_s16(o + 10), pk.decode_s16(o + 12), pk.decode_s16(o + 14) + 1, pk.decode_s16(o + 16) + 1),
						Vector2(pk.decode_s16(o + 18), pk.decode_s16(o + 20))])
			hud_marks_q[frame] = gs
		elif tag == "HCM" and pk.size() >= 11:      # the camera the game drew that picture with (_hud_slip)
			while hud_cams.size() > 8:
				hud_cams.erase(hud_cams.keys()[0])
			hud_cams[frame] = Vector2(pk.decode_u16(7), pk.decode_s16(9))
		elif tag == "HUD":
			if frame != hud_frame:
				hud_parts.clear()
				hud_frame = frame
			hud_parts[pk.decode_u16(7)] = pk.slice(9)
			if hud_parts.size() == 5:
				var buf := PackedByteArray()
				for row in [0, 80, 160, 240, 320]:
					if not hud_parts.has(row):
						return
					buf.append_array(hud_parts[row])
				if buf.size() == 320 * 400 * 2:
					hud_img.set_data(320, 400, false, Image.FORMAT_RG8, buf)
					hud_tex.update(hud_img)
					hud_version += 1
					hud_t = Time.get_ticks_msec()
					hud_cam = hud_cams.get(frame, hud_cam)
					hud_marks = hud_marks_q.get(frame, [])
					cv_scan()
					if OS.has_environment("TN_DEBUG") and frame % 20 == 0:
						print("hud image ", frame, " win ", hud_win)
				hud_parts.clear()
	if not last_pal.is_empty():
		_gm_parse(last_pal)
		hud_win = Rect2i(last_pal.decode_s16(7), last_pal.decode_s16(9), last_pal.decode_s16(11), last_pal.decode_s16(13))
		if play and not guest_win and not menu_mode and hud_win.size.y > 0:
			_mode_toast("Full view", "full", hud_win.size.y > 300)   # (the game's full view: its 3D window down to the bottom)
		hud_pal_img.set_data(256, 1, false, Image.FORMAT_RGB8, last_pal.slice(15, 15 + 768))
		hud_pal.update(hud_pal_img)
		var places := last_pal.slice(15 + 768, 15 + 768 + 16)
		if places.size() == 16:
			cv_places(places)
		if hud_colours and places.size() == 16 and places != hud_places:
			hud_places = places
			var m := hud_rect.material as ShaderMaterial
			m.set_shader_parameter("energy", Vector4(places.decode_s16(0), places.decode_s16(2), places.decode_s16(4), places.decode_s16(6)))
			m.set_shader_parameter("armour", Vector4(places.decode_s16(8), places.decode_s16(10), places.decode_s16(12), places.decode_s16(14)))
	if not last_huz.is_empty():
		var raw := last_huz.slice(7).decompress(320 * 400 * 2, FileAccess.COMPRESSION_DEFLATE)
		if raw.size() == 320 * 400 * 2:
			hud_img.set_data(320, 400, false, Image.FORMAT_RG8, raw)
			hud_tex.update(hud_img)
			hud_version += 1
			hud_t = Time.get_ticks_msec()
			hud_cam = hud_cams.get(last_huz.decode_u32(3))
			hud_marks = hud_marks_q.get(last_huz.decode_u32(3), [])
			cv_game = cv_seen.get(last_huz.decode_u32(3), cv_game)
			cv_scan()


# ------------------------------------------------------------------ colour-blind mode (colour_vision.gd)
# The game's cockpit is its own picture: the HUD's shader draws the colours that mark something (the lock's green,
# the hostile red) in the mode's colours, only where they mark: the outline of the game's brackets in the 3D window
# (found in each new picture: in the old school look the window also shows the game's own 3D pixels, whose reds and
# greens stay), the lock's box, armour bar and lines, the map panel and the armour indicator. Each hostile unit's
# brackets (0x26A188) also get Uplink's triangle over them (CvCues), so that a shape tells it too.
const ColourVision = preload("res://scripts/colour_vision.gd")
const MAP_PANEL := Rect2i(112, 256, 96, 124)   # the map panel (118, 264, 84 x 108) and the training suit's 8 lower
var cv_cues: Control
var cv_arm := Vector4.ZERO
var hud_cams := {}                # the game's camera (its saved heading, pitch: 'HCM') by HUD picture, until it comes
var hud_cam = null                # ... of the picture shown (null: not told)
var hud_slip_on := OS.get_environment("TN_HUD_SLIP") != "0"
var hud_slip_set := false
var hud_marks_q := {}             # the game's marks by unit ('MRK') by HUD picture, until it comes
var hud_marks := []               # ... of the picture shown: [unit, its box, the group's place], on the 320 x 400 screen
var hud_marks_set := false
var marks_gap := {}               # by unit: its brackets' middle against its box's, smoothed (_hud_marks)
var marks_raw := OS.get_environment("TN_MARKS_SMOOTH") == "0"   # (tests: that gap as the game rounds it)


# The game's marks on what it sees (brackets, the lock's box and lines) are in its HUD picture where its own view had
# the units when it drew it: a picture or two behind the player's view, which turns at the window's rate (own_look.gd):
# they trembled behind their units. The bridge tells them apart in the picture (alpha 253) and says the camera of
# each picture; the HUD's shader draws them where the view now has the direction they were drawn at (a turn only: the
# few centimetres walked in a picture are not taken). The view as the game's own: nothing moved.
func _hud_slip() -> void:
	if hud_rect == null:
		return
	var on: bool = hud_slip_on and hud_cam != null and play and not guest_win and not photo_on and not menu_mode \
			and camera.projection == Camera3D.PROJECTION_FRUSTUM and camera.size > 0.0
	var dy := 0.0
	var dp := 0.0
	if on:
		var h: float = hud_cam.x / 65536.0 * TAU
		dy = wrapf(yaw - atan2(-cos(h), -sin(h)), -PI, PI)
		dp = pitch + hud_cam.y / 65536.0 * TAU
		# The view turned down past the game's limit (look_down.gd: up to 0.75 rad more than the game's) is part of
		# the turn: it is in the camera's rotation, not in pitch. Left out, the marks stayed at the game's places
		# while he looked at the ground: a third of the screen under their units (seen by him twice, 06/12/2026)
		if look_dn != null:
			dp += look_dn.extra
		on = absf(dy) < 0.5 and absf(dp) < 1.0 and (absf(dy) > 0.00002 or absf(dp) > 0.00002)
	var by_unit: bool = not hud_marks.is_empty() and play and not guest_win and not photo_on and not menu_mode \
			and camera.projection == Camera3D.PROJECTION_FRUSTUM and camera.size > 0.0
	if by_unit:
		_hud_marks(on, dy, dp)
		return
	if hud_marks_set:
		hud_marks_set = false
		(hud_rect.material as ShaderMaterial).set_shader_parameter("mk_on", false)
		if cv_cues != null:
			cv_cues.shift([], PackedVector4Array(), Vector2.ONE)
	if not on:
		if hud_slip_set:
			hud_slip_set = false
			(hud_rect.material as ShaderMaterial).set_shader_parameter("slip_on", false)
		return
	var vs := get_viewport().get_visible_rect().size
	var now := Basis.from_euler(camera.rotation)
	var then := Basis.from_euler(camera.rotation - Vector3(dp, dy, 0))
	var m := hud_rect.material as ShaderMaterial
	m.set_shader_parameter("slip_m", then.inverse() * now)
	m.set_shader_parameter("slip_v", Vector4(vs.x, vs.y, vs.y * 0.5 + camera.frustum_offset.y / camera.size * vs.x,
			vs.x * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)))
	m.set_shader_parameter("slip_on", true)
	hud_slip_set = true


# The game's marks by unit (the bridge's 'MRK', 11/12/2026: brackets and the lock box shook, a hint text slid with
# the view). Each unit's marks move whole, every frame, by where Uplink draws that unit now against where the game had
# it: the middle of its box on the screen (the game's from its list, Uplink's from the unit's model seen by the view,
# both the box of the model's corners). The pixels stay the game's own, only their place follows the unit smoothly
# instead of the game's 320-column steps at its picture rate. A unit Uplink does not draw: the view's turn only (as
# _hud_slip). TN_HUD_MARKS=0 at the bridge: _hud_slip as before
func _hud_marks(turn_ok: bool, dy: float, dp: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	var k := Vector2(vs.x / 320.0, vs.y / 400.0)
	var f := vs.x * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	var yc := vs.y * 0.5 + camera.frustum_offset.y / camera.size * vs.x
	var back := Basis()
	if turn_ok:
		back = (Basis.from_euler(camera.rotation - Vector3(dp, dy, 0)).inverse() * Basis.from_euler(camera.rotation)).inverse()
	var offs := PackedVector4Array()
	var srcs := PackedVector4Array()
	var seen := PackedVector2Array()            # (tests: where Uplink draws each unit's middle)
	for gr in hud_marks:
		var box: Rect2 = gr[1]
		var at := (box.position + box.size * 0.5) * k             # the game's middle of the unit, in the window's pixels
		var off := Vector2.ZERO
		var mine := _mark_box(_live_node(gr[0]))
		seen.append(mine.get_center() if mine.size != Vector2.ZERO else Vector2(-1, -1))
		if mine.size != Vector2.ZERO and not marks_raw:
			# where its shape starts against its box's middle, kept within the game's rounding: each is rounded on its
			# own, the gap went a pixel of the game's (6 of his screen) one way then the other while he strafed past a
			# crate. Held while it stays within a pixel of the game's, eased toward it with each picture; a real
			# change (the unit walks, comes closer) is followed at once past that pixel
			var mid: Vector2 = gr[3]
			var gap: Vector2 = mid - (box.position + box.size * 0.5)
			var st: Array = marks_gap.get(gr[0], [])
			var now_s := Time.get_ticks_msec() / 1000.0
			if st.is_empty() or (gap - (st[0] as Vector2)).length() > 3.0 or now_s - float(st[2]) > 0.5:
				st = [gap, hud_version, now_s]
			else:
				var g0: Vector2 = st[0]
				g0 = Vector2(clampf(g0.x, gap.x - 1.0, gap.x + 1.0), clampf(g0.y, gap.y - 1.0, gap.y + 1.0))
				if st[1] != hud_version:
					g0 = g0.lerp(gap, 0.05)
				st = [g0, hud_version, now_s]
			marks_gap[gr[0]] = st
			off = mine.get_center() + (st[0] as Vector2) * k - mid * k
		elif mine.size != Vector2.ZERO:
			off = mine.get_center() - at
		elif turn_ok:
			var d := back * Vector3(at.x - vs.x * 0.5, yc - at.y, -f)
			if d.z < -0.001:
				off = Vector2(vs.x * 0.5 - d.x / d.z * f, yc + d.y / d.z * f) - at
		if absf(off.x) > vs.x * 0.5 or absf(off.y) > vs.y * 0.5:
			off = Vector2.ZERO
		offs.append(Vector4(off.x / vs.x, off.y / vs.y, 0.0, 0.0))
		srcs.append(gr[2])
	if marks_dbg != "":
		_marks_debug(offs, seen, turn_ok and (absf(dy) > 0.002 or absf(dp) > 0.002))
	while offs.size() < 48:
		offs.append(Vector4.ZERO)
		srcs.append(Vector4.ZERO)
	if marks_gap.size() > 256:
		marks_gap.clear()
	if cv_cues != null:
		cv_cues.shift(hud_marks, offs, vs)
	var m := hud_rect.material as ShaderMaterial
	m.set_shader_parameter("mk_off", offs)
	m.set_shader_parameter("mk_src", srcs)
	m.set_shader_parameter("mk_n", mini(hud_marks.size(), 48))
	if not hud_marks_set:
		m.set_shader_parameter("mk_on", true)
		m.set_shader_parameter("slip_on", false)
		hud_marks_set = true
		hud_slip_set = false


# TN_MARKS_DEBUG=<folder> (tests): each frame's groups (unit, the game's middle, the offset, drawn by Uplink or not)
# in marks.txt, and 90 frames in a row saved as pictures once the view turns with marks shown
var marks_dbg := OS.get_environment("TN_MARKS_DEBUG")
var marks_dbg_shots := 0
var marks_dbg_all := OS.get_environment("TN_MARKS_DEBUG_ALL") == "1"   # (300 frames in a row, 0.3 s after marks first come)
var marks_dbg_t0 := 0


func _marks_debug(offs: PackedVector4Array, seen: PackedVector2Array, turning: bool) -> void:
	var f := FileAccess.open(marks_dbg.path_join("marks.txt"), FileAccess.READ_WRITE if FileAccess.file_exists(marks_dbg.path_join("marks.txt")) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	var vs := get_viewport().get_visible_rect().size
	var line := "%d %d %d" % [Time.get_ticks_usec(), hud_version, int(turning)]
	for i in hud_marks.size():
		var gr: Array = hud_marks[i]
		var box: Rect2 = gr[1]
		var c := box.position + box.size * 0.5
		var a: Vector2 = gr[3]
		line += " | %d %.1f %.1f %.2f %.2f %.1f %.1f %d %d" % [gr[0], c.x, c.y, offs[i].x * vs.x, offs[i].y * vs.y,
				seen[i].x, seen[i].y, int(a.x), int(a.y)]
	f.store_line(line)
	f.close()
	if marks_dbg_all and not hud_marks.is_empty() and marks_dbg_t0 == 0:
		marks_dbg_t0 = Time.get_ticks_msec()
	var all_now := marks_dbg_all and marks_dbg_t0 > 0 and Time.get_ticks_msec() - marks_dbg_t0 > int(OS.get_environment("TN_MARKS_DEBUG_DELAY") if OS.get_environment("TN_MARKS_DEBUG_DELAY") != "" else "300") and marks_dbg_shots < 300
	if (turning and not marks_dbg_all and marks_dbg_shots < 90) or all_now:
		var name := marks_dbg.path_join("f%03d_%s.png" % [marks_dbg_shots, line.get_slice(" ", 0)])
		marks_dbg_shots += 1
		RenderingServer.frame_post_draw.connect(func():          # (this frame once drawn, not the one before)
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(name), CONNECT_ONE_SHOT)


# a unit's box on the window as Uplink draws it now: its model's corners (the model's box, kept once with the node)
func _mark_box(n: Node3D) -> Rect2:
	if n == null or not is_instance_valid(n) or not n.visible:
		return Rect2()
	var parts: Array = _mark_parts(n)            # (its meshes, found once; their box taken each frame: a suit's limbs move)
	var ab := AABB()
	var first := true
	for x in parts:
		var mi := x as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or not mi.is_visible_in_tree():
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		ab = b if first else ab.merge(b)
		first = false
	if first:
		return Rect2()
	var r := Rect2()
	var any := false
	for i in 8:
		var pt := ab.get_endpoint(i)
		if camera.is_position_behind(pt):           # (a corner behind the eye: the rest of it)
			continue
		var px := _order_pixel(pt)
		r = r.expand(px) if any else Rect2(px, Vector2.ZERO)
		any = true
	if not any:
		return Rect2()
	return r.intersection(Rect2(Vector2(-2000, -2000), get_viewport().get_visible_rect().size + Vector2(4000, 4000)))


var cv_game := [0, 0, Rect2i()]   # the bridge's lock for the picture shown (cv_note)
var cv_seen := {}                 # ... by picture, until that picture comes


class CvCues extends Control:
	var cues := PackedVector2Array()     # the triangles' tips, in the game's 320 x 400 screen
	var col := Color.MAGENTA
	var groups := []                     # the marks moved with their units (_hud_marks): [their place, the move]
	var moves := PackedVector2Array()

	func shift(gs: Array, offs: PackedVector4Array, vs: Vector2) -> void:
		groups = []
		moves = PackedVector2Array()
		for i in gs.size():
			groups.append(gs[i][2])
			moves.append(Vector2(offs[i].x * vs.x, offs[i].y * vs.y))
		if not cues.is_empty():
			queue_redraw()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var k := (get_parent() as Control).size / Vector2(320.0, 400.0)     # (over the whole game's screen)
		for c in cues:
			var o := Vector2.ZERO
			for i in groups.size():                # (a tip is over its brackets: within 24 of their place)
				var r: Vector4 = groups[i]
				if c.x >= r.x - 24.0 and c.x < r.z + 24.0 and c.y >= r.y - 24.0 and c.y < r.w + 24.0:
					o = moves[i] / k
					break
			ColourVision.foe_cue(self, c.x + 0.5 + o.x, c.y + o.y, k, col)


# the mode as it is now (at the start, and from the Esc menu)
func cv_apply() -> void:
	if hud_rect == null:
		return
	var m := hud_rect.material as ShaderMaterial
	m.set_shader_parameter("cvd", ImageTexture.create_from_image(ColourVision.table_image()))
	m.set_shader_parameter("cvd_on", ColourVision.on())
	m.set_shader_parameter("cvd_map", Vector4(MAP_PANEL.position.x, MAP_PANEL.position.y, MAP_PANEL.end.x, MAP_PANEL.end.y))
	m.set_shader_parameter("cvd_arm", cv_arm)
	m.set_shader_parameter("cvd_boxes", 0)
	m.set_shader_parameter("cvd_areas", 0)
	if cv_cues != null:
		cv_cues.col = ColourVision.foe_colour()
		cv_cues.cues = PackedVector2Array()
		cv_cues.queue_redraw()
	cv_scan()


# the bridge's places (with the palette): the armour indicator's rectangle
func cv_places(places: PackedByteArray) -> void:
	var a := Vector4(places.decode_s16(8), places.decode_s16(10), places.decode_s16(12), places.decode_s16(14))
	if a != cv_arm:
		cv_arm = a
		(hud_rect.material as ShaderMaterial).set_shader_parameter("cvd_arm", a)


# the end of the bridge's 'PAL' (live_bridge.py hud_lock), read with picture n: the lock, the unit the game wrote its
# lines for in that picture (0: none) and that unit's box on its 320 x 400 screen (x0, y0, x1, y1)
func cv_note(n: int, pk: PackedByteArray) -> void:
	var o := 15 + 768 + 16
	if pk.size() < o + 12:
		return
	var who := pk.decode_u16(o + 2)
	var a := Vector2i(pk.decode_s16(o + 4), pk.decode_s16(o + 6))
	var b := Vector2i(pk.decode_s16(o + 8), pk.decode_s16(o + 10))
	cv_seen[n] = [pk.decode_u16(o), who, Rect2i(a, b - a + Vector2i.ONE) if who > 0 else Rect2i()]
	while cv_seen.size() > 8:
		cv_seen.erase(cv_seen.keys()[0])


# a new picture of the game: the hostile units' brackets in its 3D window (the game's red, 0x26A380: 11 x 18 pixels
# of its 400-row screen, corners of 2 or more) and the lines the game writes for the lock or the unit under its
# cursor (0x26A7C8: with the lock's box and armour bar), found from what the bridge read with the picture (cv_game)
func cv_scan() -> void:
	if cv_cues == null or hud_img == null:
		return
	var m := hud_rect.material as ShaderMaterial
	if not ColourVision.on():
		if not cv_cues.cues.is_empty():
			cv_cues.cues = PackedVector2Array()
			cv_cues.queue_redraw()
		return
	if _gm_on():                    # (the marks are Uplink's: recoloured and cued as game_marks.gd draws them)
		m.set_shader_parameter("cvd_boxes", 0)
		m.set_shader_parameter("cvd_areas", 0)
		if not cv_cues.cues.is_empty():
			cv_cues.cues = PackedVector2Array()
			cv_cues.queue_redraw()
		return
	var w := Rect2i(hud_win) if hud_win.size.y > 0 else Rect2i(11, 42, 298, 199)
	var mk := _cv_marks(hud_img.get_data(), w, cv_game[0], cv_game[1], cv_game[2])
	var boxes: PackedVector4Array = mk["boxes"]
	var areas: PackedVector4Array = mk["areas"]
	m.set_shader_parameter("cvd_box", boxes)
	m.set_shader_parameter("cvd_boxes", boxes.size())
	m.set_shader_parameter("cvd_area", areas)
	m.set_shader_parameter("cvd_area_kind", mk["kinds"])
	m.set_shader_parameter("cvd_areas", areas.size())
	if mk["cues"] != cv_cues.cues:
		cv_cues.cues = mk["cues"]
		cv_cues.queue_redraw()


# What the mode marks in the game's picture d (index, alpha pairs) whose 3D window is w; lock: the game's lock, who:
# the unit the game wrote its lines for in that picture (0: none) and box, that unit's box on its screen (the bridge's,
# hud_lock). "boxes", the hostile brackets (their outline drawn in the mode's colours) and "cues", their triangles'
# tips; "areas" and "kinds" (the shader's), the lock's box and armour bar (every colour of the mode's) and the lines
# (their red); "at", the point the game wrote the lines from ((-1, -1): not found), "boxed": the lock's box found
# there; "skip", where no bracket is taken (the letters, and the doubled box's sides, have corners too).
func _cv_marks(d: PackedByteArray, w: Rect2i, lock: int, who: int, box: Rect2i) -> Dictionary:
	var areas := PackedVector4Array()
	var kinds := PackedInt32Array()
	var skip: Array[Rect2i] = []
	var p := Vector2i(-1, -1)
	var boxed := false
	if who > 0 and box.size.x > 0 and box.size.y > 0:
		if who == lock:
			p = _cv_lock_find(d, w, box)
			boxed = p.x >= 0
		if p.x < 0:                               # the unit under the cursor (no lock: no box), or the box hidden
			p = _cv_text_find(d, w, box)
	if p.x >= 0:
		var lines := _cv_text(d, w, p)
		skip.append_array(lines)
		if boxed:
			skip.append(Rect2i(p.x - 7, p.y - 11, 15, 25))
			areas.append(Vector4(p.x - 7, p.y - 10, p.x + 8, p.y + 13))
			kinds.append(3)                                                                  # its box and armour bar
		if not lines.is_empty():
			var t := lines[0]
			for r in lines:
				t = t.merge(r)
			areas.append(Vector4(t.position.x, t.position.y, t.end.x, t.end.y))
			kinds.append(2)                                                                  # the lines (red)
	var found := _cv_brackets(d, w, ColourVision.FOE, skip)
	var cues := PackedVector2Array()
	for b in found:
		cues.append(Vector2(b.x + 5, b.w - 20))
	return {"boxes": found, "cues": cues, "areas": areas, "kinds": kinds, "at": p, "boxed": boxed, "skip": skip}


const CV_ARMOUR := [0x84, 0x4E, 0x44]   # the lock box's sides: the armour on that side, whole, worn, low (0x286994)
const CV_TICK := 0x1D                   # the white ends of its armour bar


# The lock's box (0x26A4F4) around the point P the game writes the lock's lines from (0x29CBA4: a point of the unit,
# so inside its box on the screen, box): four lines open at the corners, 7 pixels across at P.y - 10 and P.y + 9, 14
# rows down at P.x - 6 and P.x + 6, each in the colour of the target's armour on that side (red on three sides for a
# worn-out one), doubled inside when the aim is on it; the armour bar under it on row P.y + 12, white at P.x -/+ 7.
# Tried from the bar's white ends and from the sides (pixels of those colours 12 apart on a row, the column's run
# giving the top or the bottom), P in the unit's box: P ((-1, -1): not there, or too much of it hidden).
func _cv_lock_find(d: PackedByteArray, w: Rect2i, box: Rect2i) -> Vector2i:
	var r := box.grow(3)
	var xa := maxi(r.position.x - 7, w.position.x)
	var xb := mini(r.end.x + 7, w.end.x)
	var best := Vector2i(-1, -1)
	if xb - xa < 13:
		return best
	var cands: Array[Vector2i] = []
	# the bar's ends: the game's white, seldom anywhere else in the 3D window (looked for over all the rows at once)
	var k := d.find(CV_TICK, 2 * 320 * maxi(r.position.y + 12, w.position.y))
	var stop := 2 * 320 * mini(r.end.y + 12, w.end.y)
	while k >= 0 and k < stop:
		var x := (k >> 1) % 320
		var y := (k >> 1) / 320
		if x >= xa and x < xb:
			if CV_ARMOUR.has(_cv_at(d, w, x + 1, y)) and CV_ARMOUR.has(_cv_at(d, w, x + 2, y)):
				cands.append(Vector2i(x + 7, y - 12))
			if CV_ARMOUR.has(_cv_at(d, w, x - 1, y)) and CV_ARMOUR.has(_cv_at(d, w, x - 2, y)):
				cands.append(Vector2i(x - 7, y - 12))
		k = d.find(CV_TICK, k + 1)
	var tried := {}
	var best_n := 0
	for c in cands:
		if tried.has(c) or not r.has_point(c):
			continue
		tried[c] = _cv_lock_score(d, w, c, best_n)
		if tried[c] > best_n:
			best = c
			best_n = tried[c]
	if best_n >= 30:                                                      # (most of it there: no need to look further)
		return best
	cands.clear()
	# the sides, on every third row of them
	var runs := {}                                                        # column -> the run of it last measured
	for y in range(r.position.y - 6, mini(r.end.y + 7, w.end.y), 3):
		if y < w.position.y:
			continue
		var row := d.slice(2 * (320 * y + xa), 2 * (320 * y + xb))
		for col: int in CV_ARMOUR:
			k = row.find(col)
			while k >= 0:
				var x := xa + (k >> 1)
				var was: Vector2i = runs.get(x, Vector2i(9999, -9999))
				# (both columns going on down or up: letters 12 apart seldom do)
				if (y < was.x or y > was.y) and CV_ARMOUR.has(_cv_at(d, w, x + 12, y)) and \
						((CV_ARMOUR.has(_cv_at(d, w, x, y + 1)) and CV_ARMOUR.has(_cv_at(d, w, x + 12, y + 1))) or \
						(CV_ARMOUR.has(_cv_at(d, w, x, y - 1)) and CV_ARMOUR.has(_cv_at(d, w, x + 12, y - 1)))):
					var ends := _cv_lock_side(d, w, x, y)
					runs[x] = ends if ends.x >= 0 else Vector2i(y, y)
					if ends.x >= 0:
						cands.append(Vector2i(x + 6, ends.x + 7))
						cands.append(Vector2i(x + 6, ends.y - 6))
				k = row.find(col, k + 1)
	for c in cands:
		if tried.has(c) or not r.has_point(c):
			continue
		tried[c] = _cv_lock_score(d, w, c, best_n)
		if tried[c] > best_n:
			best = c
			best_n = tried[c]
	return best


# the lock's colours in column x around row y (one or two pixels of something else between them: the game's
# crosshair over it): their first and last rows, if it can be one side of the lock's box (14 rows, fewer where the
# window's edge or something over it cuts it; more when another mark of those colours goes on from it, one end
# is still the box's); (-1, -1): not one
func _cv_lock_side(d: PackedByteArray, w: Rect2i, x: int, y: int) -> Vector2i:
	var ends := [y, y]
	var cut := [false, false]
	for s in 2:
		var step := -1 if s == 0 else 1
		var r := y
		var miss := 0
		while miss < 3 and absi(r - y) < 16:
			r += step
			var v := _cv_at(d, w, x, r)
			if CV_ARMOUR.has(v):
				ends[s] = r
				miss = 0
			else:
				cut[s] = cut[s] or (miss == 0 and v != -1)       # (out of the window, or something opaque over it)
				miss += 1
	var n: int = ends[1] - ends[0] + 1
	if n < 5 or (n < 11 and not cut[0] and not cut[1]):
		return Vector2i(-1, -1)
	return Vector2i(ends[0], ends[1])


# how much of the lock's box around c is there: its outline's pixels in the armour's colours, less those clear (0: not
# that box, or no more than need; one pixel off, a side or a line falls on the clear 3D). Some may be out of the
# window, under the game's crosshair or cockpit, a few sent clear by the bridge (equal to the 3D behind them); both
# sides there, and inside it little of those colours (the armour indicator's rings, letters)
func _cv_lock_score(d: PackedByteArray, w: Rect2i, c: Vector2i, need: int = 0) -> int:
	var n := 0
	var hit := 0
	var clear := 0
	var side := [0, 0, 0, 0]                    # the left side's pixels in the window and those there, the right's
	for i in 42:
		var s := 0 if i < 14 else (2 if i < 28 else 4)
		var v := _cv_at(d, w, c.x - 6 if s == 0 else c.x + 6, c.y - 7 + i % 14) if s < 4 else \
				_cv_at(d, w, c.x - 3 + i % 7, c.y - 10 if i < 35 else c.y + 9)
		if v == -2:
			continue
		n += 1
		if s < 4:
			side[s] += 1
		if v == -1:
			clear += 1
			if clear > 6:
				return 0
		elif CV_ARMOUR.has(v):
			hit += 1
			if s < 4:
				side[s + 1] += 1
	if n < 21 or hit < 20 or clear * 8 > n or side[1] * 2 < mini(side[0], 10) or side[3] * 2 < mini(side[2], 10):
		return 0
	if hit - 2 * clear <= need:
		return 0
	var inside := 0                             # (on every second row)
	for y in range(c.y - 8, c.y + 8, 2):
		for x in range(c.x - 4, c.x + 5):
			inside += 1 if CV_ARMOUR.has(_cv_at(d, w, x, y)) else 0
	return hit - 2 * clear if inside <= 10 else 0


# the palette index at x, y of the game's screen: -1 clear (the bridge sends the 3D so), -2 out of the window w
func _cv_at(d: PackedByteArray, w: Rect2i, x: int, y: int) -> int:
	if x < w.position.x or x >= w.end.x or y < w.position.y or y >= w.end.y:
		return -2
	var o := 2 * (320 * y + x)
	return d[o] if d[o + 1] >= 128 else -1


# The point P the game writes a unit's lines from when it draws no box there (0x26A7C8: the unit under its cursor with
# no lock, or the lock's box hidden): a line's letters from P.x + 12 (an I or a 1 one or two further in) on 10 rows,
# two rows clear of red over and under them, nothing red in the 5 columns before them (the lock box's side and a
# bracket's arm are further left), then up to the first of the lines starting there, rows P.y - 3 to P.y + 6; P in
# the unit's box. Tried from the red pixels with no red in the 5 columns before them, those on the most rows first
# (the letters' left edge, on every line); of two, the one with more lines under it starting where it does, then
# more letters. (-1, -1): not found.
func _cv_text_find(d: PackedByteArray, w: Rect2i, box: Rect2i) -> Vector2i:
	var r := box.grow(2)
	var xa := maxi(r.position.x + 10, w.position.x)
	var xb := mini(r.end.x + 15, w.end.x)
	var best := Vector2i(-1, -1)
	if xb <= xa:
		return best
	var starts := {}                               # (red with none in the 5 columns before it: column -> rows; the
	var xs := maxi(xa - 5, w.position.x)          # game's cursor, alpha 254, may hide the first letter's left side)
	for y in range(maxi(r.position.y - 3, w.position.y), mini(r.end.y + 7, w.end.y)):
		var row := d.slice(2 * (320 * y + xs), 2 * (320 * y + xb))
		var k := row.find(ColourVision.FOE)
		var was := -99
		while k >= 0:
			var x := xs + (k >> 1)
			var at := x
			while at > xs and at > x - 2 and row[2 * (at - 1 - xs) + 1] == 254:
				at -= 1
			if at - was > 5 and at >= xa:
				starts[at] = starts.get(at, 0) + 1
			was = x
			k = row.find(ColourVision.FOE, k + 2)
	var best_n := -1
	var y0 := r.position.y - 3                     # (its first row: P.y - 3, P in r)
	var y1 := r.end.y - 3
	var order: Array = starts.keys()
	order.sort_custom(func(a, b): return starts[a] > starts[b])
	for x: int in order:
		if starts[x] < 2 or best_n >= 100:
			break
		var band := PackedByteArray()               # rows y0 - 2 to y1 + 12: red in the 16 columns from x (1), or
		band.resize(y1 - y0 + 14)                   # hidden under something drawn over them (2: the cockpit)
		for i in band.size():
			var y := y0 - 2 + i
			if _cv_red(d, w, x, x + 16, y):
				band[i] = 1
			elif _cv_at(d, w, x, y) >= 0 and _cv_at(d, w, x + 3, y) >= 0:
				band[i] = 2
		for y in range(y0, y1):
			var i := y - y0 + 2
			if band[i] != 1 or band[i - 1] == 1 or band[i - 2] == 1 or band[i + 10] == 1 or band[i + 11] == 1:
				continue
			var n := 0
			for j in 10:
				n += 1 if band[i + j] > 0 else 0
			if n < mini(9, w.end.y - y):
				continue
			if _cv_reds(d, w, x - 5, x, y, 10) > 2 or _cv_span(d, w, x, y) < 3:
				continue
			var top := y                            # (the first line: up while the one over it starts at x too)
			while top - 12 >= y0 and _cv_line_at(d, w, x, top - 12):
				top -= 12
			var score := mini(_cv_reds(d, w, x, x + 16, top, 10), 99)    # (the lines under it that start at x too,
			for k in range(1, 4):                                          # then its letters)
				score += 100 if _cv_line_at(d, w, x, top + 12 * k) else 0
			if score > best_n:
				best = Vector2i(x - 12, top + 3)
				best_n = score
			break
	return best


# a line of the game's letters starting at column x, its 10 rows from y: red in its first 4 columns, next to none in
# the 5 before them
func _cv_line_at(d: PackedByteArray, w: Rect2i, x: int, y: int) -> bool:
	if _cv_reds(d, w, x - 5, x, y, 10) > 2:
		return false
	for j in 10:
		if _cv_red(d, w, x, x + 4, y + j):
			return true
	return false


# anything of the game's red on row y of the 3D window w between x0 and x1
func _cv_red(d: PackedByteArray, w: Rect2i, x0: int, x1: int, y: int) -> bool:
	if y < w.position.y or y >= w.end.y:
		return false
	x0 = maxi(x0, w.position.x)
	x1 = mini(x1, w.end.x)
	return x1 > x0 and d.slice(2 * (320 * y + x0), 2 * (320 * y + x1)).find(ColourVision.FOE) >= 0


# how far the letters of a line starting at column x go in its first 16 columns (its 10 rows from y): red columns at
# most 5 apart (a space leaves 4; the lock box's side is 6 before the letters)
func _cv_span(d: PackedByteArray, w: Rect2i, x: int, y: int) -> int:
	var cols := PackedByteArray()
	cols.resize(16)
	var xb := mini(x + 16, w.end.x)
	for r in range(maxi(y, w.position.y), mini(y + 10, w.end.y)):
		if xb <= x:
			break
		var row := d.slice(2 * (320 * r + x), 2 * (320 * r + xb))
		var k := row.find(ColourVision.FOE)
		while k >= 0:
			cols[k >> 1] = 1
			k = row.find(ColourVision.FOE, k + 2)
	var last := 0
	for i in range(1, 16):
		if cols[i] == 1:
			if i - last > 5:
				break
			last = i
	return last


# how many of the game's red pixels the n rows from y have between x0 and x1 (in the 3D window w)
func _cv_reds(d: PackedByteArray, w: Rect2i, x0: int, x1: int, y: int, n: int) -> int:
	x0 = maxi(x0, w.position.x)
	x1 = mini(x1, w.end.x)
	var k := 0
	for r in range(maxi(y, w.position.y), mini(y + n, w.end.y)):
		if x1 > x0:
			k += d.slice(2 * (320 * r + x0), 2 * (320 * r + x1)).count(ColourVision.FOE)
	return k


# The lines the game writes for a unit (0x26A7C8: the game's red, font 503, a line every 12 rows from P.x + 12, P.y - 5,
# its letters on the 10 rows from 2 under it; one word a line, a blank one before the distance, and for the lock one
# more before LOCKED / Out of Range): each line's letters as a rectangle, with the 2 columns left of them and the 2
# rows above (a bracket's corner is tried from one pixel off its arms), down to three blank lines running. A line's
# letters start within 3 of P.x + 12 (an I, a 1 further in) and go on while they are at most 6 apart (a space: 4).
func _cv_text(d: PackedByteArray, w: Rect2i, p: Vector2i) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	var xa := maxi(p.x + 12, w.position.x)
	var xb := mini(p.x + 12 + 64, w.end.x)               # (the widest word: 62 pixels)
	if xb <= xa:
		return out
	var blank := 0
	for k in 16:
		var y0 := maxi(p.y - 3 + 12 * k, w.position.y)
		var y1 := mini(p.y + 7 + 12 * k, w.end.y)
		if y0 >= w.end.y or blank >= 3:
			break
		if y1 <= y0:
			continue
		var cols := PackedByteArray()
		cols.resize(xb - xa)
		for y in range(y0, y1):
			var row := d.slice(2 * (320 * y + xa), 2 * (320 * y + xb))
			var j := row.find(ColourVision.FOE)
			while j >= 0:
				cols[j >> 1] = 1
				j = row.find(ColourVision.FOE, j + 2)
		var first := -1
		var last := -1
		for i in cols.size():
			if cols[i] == 0:
				continue
			if first < 0:
				if xa + i > maxi(p.x + 15, xa + 3):
					break
				first = i
			elif i - last > 6:
				break
			last = i
		if first < 0:
			blank += 1
			continue
		blank = 0
		out.append(Rect2i(xa + first - 2, y0 - 2, last - first + 3, y1 - y0 + 2))
	return out


func _cv_skipped(skip: Array[Rect2i], x: int, y: int) -> bool:
	for r in skip:
		if r.has_point(Vector2i(x, y)):
			return true
	return false


# the game's brackets of palette colour col in the 3D window w (d: the picture's index, alpha pairs), as rectangles.
# Found by their corners: thin Ls 10 pixels apart across, 12 to 17 rows down. The bridge leaves out a pixel of them
# here and there, so a corner is 2 of its 3 pixels across and 2 of its 3 down, nothing inside it; one bottom corner may
# be broken if the other side's arm reaches down there, and both may be hidden under the game's crosshair or the
# lock's lines (then nothing between the top arms: the game's red letters and the arms of brackets crossing there
# have such corners too). Two brackets crossing each other are both found (their red between the corners is not looked
# at). Left out: what skip covers (the lines the game writes for the lock or the unit under its cursor, "LOCKED",
# "OUT OF RANGE"..., whose letters have corners too, and the lock's box).
func _cv_brackets(d: PackedByteArray, w: Rect2i, col: int, skip: Array[Rect2i] = []) -> PackedVector4Array:
	var out := PackedVector4Array()
	var tried := {}
	var from := 2 * 320 * maxi(w.position.y, 1)
	var stop := 2 * 320 * mini(w.end.y, 400 - 19)
	while out.size() < 32:
		var at := d.find(col, from)
		if at < 0 or at >= stop:
			break
		from = at + 1
		if at & 1 or d[at + 1] < 128:                      # (an index, opaque)
			continue
		# this pixel as the top-left corner, or as the second pixel of its top or left arm (the corner left out)
		for o: int in [at, at - 2, at - 640]:
			if tried.has(o):
				continue
			tried[o] = true
			var x := (o >> 1) % 320
			var y := (o >> 1) / 320
			if x < w.position.x or x + 10 >= w.end.x or y < w.position.y or _cv_skipped(skip, x, y):
				continue
			if not _cv_corner(d, o, 2, 640, col) or not _cv_corner(d, o + 20, -2, 640, col):
				continue
			var top := 0
			var mid := 0                                   # (between the top arms)
			for c in range(1, 10):
				var on := 1 if _cv_px(d, o + 2 * c) == col else 0
				top += on
				mid += on if c >= 3 and c <= 7 else 0
			if top >= 9:                                   # (a solid line, not a bracket)
				continue
			var bot := -1
			for r in range(17, 11, -1):
				var q := o + r * 640
				var bl := _cv_corner(d, q, 2, -640, col)
				var br := _cv_corner(d, q + 20, -2, -640, col)
				if (bl and br) or (bl and _cv_run(d, o + 20, col, r - 3, 4) >= 2) or (br and _cv_run(d, o, col, r - 3, 4) >= 2):
					bot = r
					break
			if bot < 0:
				# its bottom corners hidden (the game's crosshair, the lock's lines and armour bar are drawn over
				# them): the two top corners and their side arms are enough, at the full 18 rows, if nothing is
				# between the top arms (two letters 10 apart, the tops of the ones between them)
				if _cv_run(d, o, col, 1, 2) < 2 or _cv_run(d, o + 20, col, 1, 2) < 2 or mid > 0:
					continue
				bot = 17
			if _cv_run(d, o, col, 1, bot - 1) >= bot - 1:  # (a solid column)
				continue
			# little of that red inside: another bracket crossing it puts in its corners' arms (about 15 %), the
			# game's own pixels of a red place in the old school look fill it more
			var inside := 0
			for r in range(3, bot - 2):
				for c in range(2, 9):
					inside += 1 if _cv_px(d, o + r * 640 + 2 * c) == col else 0
			if inside * 4 > 7 * (bot - 5):
				continue
			out.append(Vector4(x, y, x + 11, y + bot + 1))
	return out


# the palette index at byte offset o of the game's screen (-1 outside it)
func _cv_px(d: PackedByteArray, o: int) -> int:
	return d[o] if o >= 0 and o < d.size() else -1


# a corner of a bracket at byte offset o: its arms along dx (2: right, -2: left) and dy (640: down, -640: up), 2 of the
# 3 pixels of each in colour col, the pixel inside the corner not (or, a second bracket one pixel off putting its own
# arm there, the next one in)
func _cv_corner(d: PackedByteArray, o: int, dx: int, dy: int, col: int) -> bool:
	var h := 0
	var v := 0
	for i in range(3):
		h += 1 if _cv_px(d, o + dx * i) == col else 0
		v += 1 if _cv_px(d, o + dy * i) == col else 0
	return h >= 2 and v >= 2 and (_cv_px(d, o + dx + dy) != col or _cv_px(d, o + 2 * (dx + dy)) != col)


# how many of the n pixels from row r down (under byte offset o, in the same column) have colour col
func _cv_run(d: PackedByteArray, o: int, col: int, r: int, n: int) -> int:
	var k := 0
	for i in range(r, r + n):
		var q := o + i * 640
		if q >= 0 and q < d.size() and d[q] == col:
			k += 1
	return k


# The row of the game's 320 x 400 screen the view looks at: the middle of its 3D window. The game projects about
# half its canvas ([0x41ebd8] = height >> 1: 99 of the cockpit's 199 rows, 191 of the full view's 383); 2 rows
# lower (the old 51 %) put Uplink's whole picture 2 rows under the game's at every pitch, in both views.
func _view_row() -> float:
	return hud_win.position.y + hud_win.size.y * 0.5


# The pixel of the game's screen its cursor is kept on in the look mode (the bridge's centre()): the middle of the 3D
# window, 3 rows down. 160, 144 in the cockpit view; 160, 210 in the full view.
func _cross_pixel() -> Vector2i:
	if hud_win.size.x < 100 or hud_win.size.y < 100:
		return Vector2i(160, 144)
	return Vector2i(hud_win.position.x + hud_win.size.x / 2, hud_win.position.y + hud_win.size.y / 2 + 3)


# The game's 3D window (in its 320 x 400 screen, stretched over the window) with the view's centre where the game's
# is (_view_row): off-centre frustum, the horizontal field of view over the whole width (true 16:9: the 3D spans the
# screen).
func _hud_camera(fov: float) -> void:
	if hud_win.size.y <= 0:
		return
	var vs := get_viewport().get_visible_rect().size
	var near := 0.05
	var w := 2.0 * near * tan(deg_to_rad(fov) / 2.0)
	var yc := _view_row() / 400.0 * vs.y
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.near = near
	camera.size = w
	camera.frustum_offset = Vector2(0, (yc - vs.y / 2.0) / vs.x * w)
	for sm in water_mats:                     # (the water's mirror stops at the game's 3D window)
		(sm as ShaderMaterial).set_shader_parameter("view_rows", 400.0)
		(sm as ShaderMaterial).set_shader_parameter("view_top", hud_win.position.y / 400.0)
		(sm as ShaderMaterial).set_shader_parameter("view_bottom", (hud_win.position.y + hud_win.size.y) / 400.0)


func _play_scancode(e: InputEventKey) -> int:
	var k := e.physical_keycode
	var sc := _mod_sc(e)
	if sc != 0:
		if not (guest_win and keys_ext and key_map.has(sc)):
			return sc                                         # (Ctrl, Shift, Alt as they are: Shift the bridge's Bound)
	else:                                                     # co-op guest: a command he put on one of them (TN_COOP_KEYS_EXT)
		sc = SCANCODES.get(k, 0)
	if not key_map.has(sc):
		if not guest_win:
			return sc
		if not _guest_keys().as_command(sc):
			return _guest_keys().plain(sc)             # (co-op guest: his Stop and Back, guest_keys.gd)
	var cmd: int = key_map.get(sc, sc)                     # (a turn or sidestep key he left where the game has it: its command)
	if cmd == 0x1F and guest_win:
		return _guest_keys().stop()                       # (his Stop on a key he chose: guest_keys.gd)
	if GUEST_TURN.has(cmd):                               # turn left / right by key: his suit turns with the look
		if e.pressed:
			guest_turn[sc] = GUEST_TURN[cmd]
		else:
			guest_turn.erase(sc)
		return 0
	return GUEST_KEYS.get(cmd, cmd)


# The coop guest's own keys (his launcher's Game keys, in TN+'s KEYBOARD page): TN_KEYS = "2C:11,11:0,...", the key
# pressed -> the game's key for that command (0: none). The host's are TN+'s own, in his game.
# His suit is not moved by the game's keys but by the host's bridge, which knows its own few (coop_guest.py: 11
# forward, 1F back, 1E / 20 a step left / right, 39 the jets; the game's own: 2D back, 2C / 2E the steps, 1E / 20 turn,
# 1F stop). So a command he put on a key is sent as the bridge's key for it: with back, the steps and the turns moved
# (any AZERTY set) his keys did nothing, or something else. Stop has no key for a guest. The turns: as the mouse does.
const GUEST_KEYS := {0x2D: 0x1F, 0x2C: 0x1E, 0x2E: 0x20, 0x1F: 0}
const GUEST_TURN := {0x1E: -1.0, 0x20: 1.0}
const GUEST_MAP := 0x32                          # the game's Map to HUD (M): his own map. On the key his map has (an AZERTY
                                                 # set puts it on the key printed M, 0x27; 0x32 is then the comma, nothing)
const GUEST_TURN_RATE := 1100.0                  # mouse counts a second (about a quarter turn in 1.2 s at TN+'s own speed)
var guest_turn := {}                             # his turn keys held: key -> -1 left, 1 right
var play_buttons := {}                           # the mouse buttons sent down in the look ('B'), not yet let go
var key_map := _key_map()
# TN_COOP_KEYS_EXT (on unless "0"; controls.gd keys_ext): a co-op guest's command on Ctrl, Shift or Alt alone goes
# through his key map like any key (that key is then no longer sent as itself: Shift no longer bounds once he put a
# command there; untouched, Shift stays the bridge's Bound and Ctrl its Ctrl + Home), and so does one on a grey key
var keys_ext := OS.get_environment("TN_COOP_KEYS_EXT") != "0"


# Ctrl, Shift, Alt: their scancode, the right ones' with E0 (0: another key)
static func _mod_sc(e: InputEventKey) -> int:
	match e.physical_keycode:
		KEY_CTRL:
			return 0xE01D if e.location == KEY_LOCATION_RIGHT else 0x1D
		KEY_SHIFT:
			return 0x36 if e.location == KEY_LOCATION_RIGHT else 0x2A
		KEY_ALT:
			return 0xE038 if e.location == KEY_LOCATION_RIGHT else 0x38
	return 0


# coop guest: the key's own scancode, as his key map reads it (Ctrl, Shift, Alt only when he put a command there)
func _guest_raw(event: InputEventKey) -> int:
	var m := _mod_sc(event)
	if m != 0:
		return m if keys_ext and key_map.has(m) else 0
	return SCANCODES.get(event.physical_keycode, 0)


# coop guest: the game's command of a key, through his key map (the key's own scancode when he did not move it)
func _guest_cmd(event: InputEventKey) -> int:
	var raw := _guest_raw(event)
	return key_map.get(raw, raw)


static func _key_map() -> Dictionary:
	var m := {}
	for pair in OS.get_environment("TN_KEYS").split(",", false):
		var ab := pair.split(":")
		if ab.size() == 2:
			m[ab[0].hex_to_int()] = ab[1].hex_to_int()
	return m


# The key that swaps look and cursor: TN+'s freelook key, which the player sets on its KEYBOARD page (the launcher's
# Game keys). Its PC scancode comes from the launcher (TN_KEY_FREELOOK) or, with a launcher that does not send it,
# from the TNPlus.ini of the launcher's TN+ next to this folder (tnplus\, else tnplus_coop\: key_freelook); F when
# neither says, or for a key this window does not know (Y on settings made before: they say so).
var look_key := _look_key()

static func _look_key() -> int:
	var sc := OS.get_environment("TN_KEY_FREELOOK").hex_to_int()
	if sc <= 0:
		var comp := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
		for d in ["tnplus", "tnplus_coop"]:
			var ini := comp.path_join(d).path_join("TNPlus.ini")
			if not FileAccess.file_exists(ini):
				continue
			for line in FileAccess.get_file_as_string(ini).split("\n"):
				var kv := line.split("=")
				if kv.size() == 2 and kv[0].strip_edges() == "key_freelook":
					sc = kv[1].strip_edges().hex_to_int()
			break                                    # (the first one there is the one the keys are set in)
	for k in SCANCODES:
		if SCANCODES[k] == sc:
			return k
	return KEY_F


# The viewer's own two keys: the old school look on / off (\; F12 on installations made before) and its pixel grid finer
# or coarser (Shift with it). The
# player picks them in the launcher (TN_KEY_OLDSCHOOL, TN_KEY_SHARP: a PC scancode in hex, after SHIFT+, CTRL+ or ALT+
# if any, as TN+ writes its keys). The grid's not given: Shift with the look's key.
# Two more of its own: a screenshot (TN_KEY_SHOT; not given: Ctrl with the look's key) and the frame counter on / off
# (TN_KEY_FPS; not given: Ctrl+Shift with it).
var own_keys := _own_keys()       # [the look's, the grid's, the screenshot's, the counter's, the clip's], each [physical key, modifiers (KEY_MASK_...)]
var own_held := {}                # those that are down: their release is the viewer's too

static func _own_keys() -> Array:
	var old := _own_key(OS.get_environment("TN_KEY_OLDSCHOOL"))
	if old.is_empty():
		old = [KEY_BACKSLASH, 0]                     # (as it comes: \, free in the game; F12 is its Mission info)
	var sharp := _own_key(OS.get_environment("TN_KEY_SHARP"))
	if sharp.is_empty():
		sharp = [KEY_NONE, 0] if int(old[1]) & KEY_MASK_SHIFT else [old[0], int(old[1]) | KEY_MASK_SHIFT]
	var shot := _own_key(OS.get_environment("TN_KEY_SHOT"))
	if shot.is_empty():
		shot = [KEY_NONE, 0] if int(old[1]) != 0 else [old[0], KEY_MASK_CTRL]
	var fps := _own_key(OS.get_environment("TN_KEY_FPS"))
	if fps.is_empty():
		fps = [KEY_NONE, 0] if int(old[1]) != 0 else [old[0], KEY_MASK_CTRL | KEY_MASK_SHIFT]
	var rec := _own_key(OS.get_environment("TN_KEY_RECORD"))
	if rec.is_empty():
		rec = [KEY_H, 0]                             # (Record on/off: H, free in the game, TN+ and Uplink; Alt+H stays the game's)
	return [old, sharp, shot, fps, rec]


static func _own_key(spec: String) -> Array:
	var parts := spec.strip_edges().to_upper().split("+", false)
	if parts.is_empty():
		return []
	var mods := 0
	for i in parts.size() - 1:
		mods |= int({"SHIFT": KEY_MASK_SHIFT, "CTRL": KEY_MASK_CTRL, "ALT": KEY_MASK_ALT}.get(parts[i].strip_edges(), 0))
	var sc := parts[parts.size() - 1].strip_edges().hex_to_int()
	for k in SCANCODES:
		if SCANCODES[k] == sc:
			return [k, mods]
	return []


# TN+'s second binds (the launcher's Game keys: the middle and side buttons, the wheel, PgUp / PgDn, Home / End, Ins /
# Del can press a command's key as well). TN+ only acts on them when the game's own window is in front: behind
# Uplink's they did nothing. Uplink does it: the launcher says which input presses which key (TN_BINDS: NAME:chord,
# the chord a PC scancode in hex after SHIFT+, CTRL+ or ALT+ if any, the player's own key for that command; or
# NAME:FREELOOK for the look / cursor swap). A button or a key: held as long as it is; a wheel notch: a short press,
# one at a time (as TN+ does).
const BIND_BUTTONS := {MOUSE_BUTTON_MIDDLE: "MID", MOUSE_BUTTON_XBUTTON1: "M4", MOUSE_BUTTON_XBUTTON2: "M5",
		MOUSE_BUTTON_WHEEL_UP: "WHEELUP", MOUSE_BUTTON_WHEEL_DOWN: "WHEELDOWN"}
const BIND_KEYS := {KEY_PAGEUP: "PGUP", KEY_PAGEDOWN: "PGDN", KEY_HOME: "HOME", KEY_END: "END", KEY_INSERT: "INS",
		KEY_DELETE: "DEL"}
var binds := _binds()             # input's name -> [scancode, its modifier's scancode (0: none)]; []: the look swap
var bind_down := {}               # those held: name -> the modifier pressed with it (0: none, or the player's own)
var bind_taps := []               # wheel notches waiting
var bind_tap := ""                # the one pressed now
var bind_tap_t := 0               # when it is let go, then when the next may start (msec)

static func _binds() -> Dictionary:
	var d := {}
	for it in OS.get_environment("TN_BINDS").split(",", false):
		var kv := it.split(":")
		if kv.size() != 2:
			continue
		var parts := kv[1].strip_edges().to_upper().split("+", false)
		if parts.is_empty():
			continue
		if parts[0] == "FREELOOK":
			d[kv[0].strip_edges().to_upper()] = []
			continue
		var mod := int({"SHIFT": 0x2A, "CTRL": 0x1D, "ALT": 0x38}.get(parts[0], 0)) if parts.size() > 1 else 0
		var sc := parts[parts.size() - 1].hex_to_int()
		if sc > 0:
			d[kv[0].strip_edges().to_upper()] = [sc, mod]
	return d


# a bound input pressed or let go, in a mission: true if it has a bind. One that is held is always let go, whatever
# is on screen by then: a game screen that came while it was down left its key down in the game (repeated into the
# menus and the next mission, an Alt bind turning every later key into an Alt chord).
func _bind(name: String, down: bool) -> bool:
	if not binds.has(name):
		return false
	if guest_win:                                     # a co-op guest's own binds: his command, as his own key does
		if not play_started:
			return false
		if (binds[name] as Array).is_empty():         # his free look bind: the look / cursor swap, as his look key
			if down:
				_look_swap()
			return true
		_guest_bind(name, down)                       # (a wheel notch: one press of its key. Over a map his wheel
		return true                                   # zoomed it before it got here, _guest_cockpit; his middle
		                                              # button is his free look and never comes here pressed)
	if not down and bind_down.has(name):
		_bind_set(name, false)
		return true
	if not play_started or _on_menu():
		return false
	if (binds[name] as Array).is_empty():             # the look / cursor swap
		if down:
			_look_swap()
	elif name.begins_with("WHEEL"):
		if down and bind_taps.size() < 8:
			bind_taps.append(name)
	else:
		_bind_set(name, down)
	return true


# a co-op guest's bind: the key it stands for is his own key for a command (TN_BINDS), turned as his keys are (his
# cockpit's keys, the turns, the bridge's few moving keys: see _play_scancode)
func _guest_bind(name: String, down: bool) -> void:
	var b: Array = binds[name]
	var cmd: int = key_map.get(int(b[0]), int(b[0]))
	for n in get_children():
		if n.has_method("cockpit_key") and n.cockpit_key(cmd, down):
			return
	if cmd == GUEST_MAP:                              # his map, big or small (as his map key: _input)
		if down:
			for n in get_children():
				if n.has_method("toggle_map"):
					n.toggle_map()
		return
	if GUEST_TURN.has(cmd):
		if down:
			guest_turn[int(b[0])] = GUEST_TURN[cmd]
		else:
			guest_turn.erase(int(b[0]))
		return
	var sc: int = GUEST_KEYS.get(cmd, cmd)
	if int(b[1]) != 0:
		_key_hold(int(b[1]), name, down)
	if sc != 0:
		_key_hold(sc, name, down)


func _bind_set(name: String, down: bool) -> void:
	if down == bind_down.has(name):
		return
	var b: Array = binds[name]
	if down:
		_key_hold(int(b[1]), name, true)              # its Alt / Ctrl / Shift first, if it has one
		_key_hold(int(b[0]), name, true)
		bind_down[name] = int(b[1])
	else:
		_key_hold(int(b[0]), name, false)
		_key_hold(int(bind_down[name]), name, false)
		bind_down.erase(name)


# One of the game's own screens (menus, briefing, debriefing, options: its mouse frame is 640 wide), where the second
# binds do nothing. A paused mission is not one: its binds stay on, like its keys (a bind on Pause must resume too).
func _on_menu() -> bool:
	return menu_mode and menu_frame.x >= 640


# Who holds each of the game's keys down: the player's own keys ("@" + the key: _key_who; "" one with no name) and the
# second binds (their input's name). A key goes down in the game with its first holder and up with its last. (A bind
# let go used to send its key's and its modifier's release whoever else held them: turning with A held, a click on a
# bind for Alt + A stopped the turn; a bind's Alt let go under the player's own Alt turned his next order into a plain
# letter.)
var key_holders := {}             # scancode -> {holder: true}
var shift_down := {}              # the Shift keys held, 0x2A left / 0x36 right (_play_key_event)

func _key_hold(sc: int, who: String, down: bool) -> void:
	if sc == 0:
		return
	var h: Dictionary = key_holders.get(sc, {})
	if down:
		if h.is_empty():
			_play_key(sc, true)
		h[who] = true
		key_holders[sc] = h
		return
	if not h.erase(who) and not ((who == "" or who.begins_with("@")) and h.is_empty()):
		return                                        # (not one of its holders: nothing of its to let go)
	if h.is_empty():
		key_holders.erase(sc)
		_play_key(sc, false)                          # (also a key that went down before the window was in play)


# the wheel's notches, each frame: one pressed for 50 ms, the next 30 ms after it is let go
func _bind_taps() -> void:
	var now := _ticks()
	if bind_tap != "":
		if now >= bind_tap_t:
			_bind_set(bind_tap, false)
			bind_tap = ""
			bind_tap_t = now + 30
	elif not bind_taps.is_empty() and now >= bind_tap_t:
		if not play_started or _on_menu():
			bind_taps.clear()
			return
		bind_tap = bind_taps.pop_front()
		_bind_set(bind_tap, true)
		bind_tap_t = now + 50


# ------------------------------------------------------------------ the order wheel
# Squad orders on one button (the launcher's "Order wheel": TN_ORDER_WHEEL = 1; off unless asked). The button is the
# middle one unless the player chose another (TN_ORDER_KEY: MID, M4, M5, or a key as TN+ writes its own, a PC scancode
# in hex after SHIFT+, CTRL+ or ALT+ if any); with the wheel on it is Uplink's, no longer one of TN+'s second binds.
# A short press: the obvious order at once (an enemy under the crosshair: attack it; the ground: go there). Held: the
# wheel opens on the middle of the view (order_wheel.gd), nothing picked; the mouse then picks a pane instead of
# turning the view, the mouse wheel changes who gets the order (the entire squad, then each squadmate), let go on a
# pane: sent; let go in the middle, or the right button: nothing. What is aimed at is kept from the press: the enemy
# nearest the crosshair (those the bridge names, 'ORDS': the game's units of another side, in sight), else the point
# of the ground under it. The bridge gives the order to the game with the game's own keys (live_bridge.py 'O',
# orders.py) and says whether it took it ('ORDR'). Not on a game screen, not without a squad, not for a coop guest.
# The launcher's "Order wheel" page can change what is where (nothing given: as written above). TN_ORDER_PANES: the
# order of each pane, clockwise from the top, six numbers with commas (0 attack target, 1 move there, 2 take cover,
# 3 retreat, 4 follow me, 5 hold position, 6 assume formation, -1 an empty pane, which cannot be picked);
# TN_ORDER_TAP_ENEMY and TN_ORDER_TAP_GROUND: the short press's order on an enemy and on the ground (-1: none);
# TN_ORDER_TAP_MS: how long a short press is; TN_ORDER_DEAD: the middle where no pane is picked (pixels of 1080 rows).
const OrderWheel = preload("res://scripts/order_wheel.gd")
const LGRes = preload("res://scripts/lgres.gd")
const ORDER_TAP_MS := 200                # held less: the obvious order, no wheel
const ORDER_SHOW_MS := 2000              # the marker and the line stay that long after an order
const ORDER_SEL_KEEP_MS := 5000          # no squad for that long (the mission is over): the squadmate picked is forgotten
const ORDER_DEAD := 48.0                 # the hand within that of where it was (pixels of a 1080-row window): no pane
const ORDER_REACH := 150.0               # ... and it counts no further than that (a quick way back)
var order_on := OS.get_environment("TN_ORDER_WHEEL") == "1"
var order_panes := _order_panes()        # the order on each pane, clockwise from the top (-1: an empty pane)
var order_tap := [_order_env("TN_ORDER_TAP_ENEMY", 0, -1, 6), _order_env("TN_ORDER_TAP_GROUND", 1, -1, 6)]
var order_tap_ms := _order_env("TN_ORDER_TAP_MS", ORDER_TAP_MS, 50, 1000)
var order_dead := float(_order_env("TN_ORDER_DEAD", int(ORDER_DEAD), 10, int(ORDER_REACH) - 10))
var order_key := _order_key()            # [mouse button (0: a key), physical key, modifiers]
var order_state := 0                     # 0 nothing, 1 the button is down (wheel not open yet), 2 the wheel, 3 cancelled
var order_t := 0                         # when the button went down
var order_ptr := Vector2.ZERO            # how far the hand went since
var order_aim := {}                      # what was aimed at then: "ent" (-1: none), "point" (game x, y; null: none)
var order_who := 0                       # 0 the entire squad, else the place in order_mates + 1
var order_sel := 0                       # the squadmate picked by a short press on him (his entity; 0: none): the
                                         # orders that follow are his alone, until a short press on him again
var order_mates := []                    # the squadmates, from the bridge: [the game's F key number, entity, pilot]
var order_can := false                   # the bridge: there is a squad to give orders to
var order_lock := 0                      # the player's locked target (0: none)
var order_enemies := PackedInt32Array()  # the entities an attack can be ordered on
var order_news := -100000                # when the bridge last said so
var order_can_t := -100000               # ... and when it last told of a squad
var order_n := 0                         # the last order's number (the bridge answers with it)
var order_rmb := false                   # the right button that cancelled is still down (its release is not the game's)
var order_mouse := Vector2.ZERO          # where the mouse last was in the window (the cursor mode's aim)
var order_mark := {}                     # the last order's target, shown until order_mark_end
var order_mark_end := 0
var order_line := ""                     # ... and its line
var order_line_bad := false
var order_wheel: OrderWheel
var order_names := PackedStringArray()   # the pilots' names (RESGAME.RES 364: the COMM panel's)
var order_names_read := false


static func _order_key() -> Array:
	var spec := OS.get_environment("TN_ORDER_KEY").strip_edges().to_upper()
	var b: int = {"": MOUSE_BUTTON_MIDDLE, "MID": MOUSE_BUTTON_MIDDLE, "M4": MOUSE_BUTTON_XBUTTON1, "M5": MOUSE_BUTTON_XBUTTON2}.get(spec, 0)
	if b != 0:
		return [b, KEY_NONE, 0]
	var k := _own_key(spec)
	return [0, k[0], k[1]] if not k.is_empty() else [MOUSE_BUTTON_MIDDLE, KEY_NONE, 0]


# a whole number of the launcher's, kept between lo and hi (not given, or not a number: def)
static func _order_env(name: String, def: int, lo: int, hi: int) -> int:
	var v := OS.get_environment(name).strip_edges()
	return clampi(v.to_int(), lo, hi) if v.is_valid_int() else def


static func _order_panes() -> Array:
	var out := []
	for p in OS.get_environment("TN_ORDER_PANES").split(","):
		var v := p.strip_edges()
		if not v.is_valid_int() or v.to_int() < -1 or v.to_int() > 6:
			return [0, 1, 2, 3, 4, 5]
		out.append(v.to_int())
	return out if out.size() == 6 else [0, 1, 2, 3, 4, 5]


# an order can be given now: in a mission, its map loaded, with a squad (the bridge's news, fresh), the mouse not
# dragging a map
func _order_ready() -> bool:
	if not (order_on and play and play_started and not menu_mode and not guest_win and not play_hold and order_can) \
			or current.is_empty() or _ticks() - order_news >= 1500:
		return false
	# (the mission's own map is the one loaded: the aim is taken on its ground)
	return live_mis_name == "" or str(current["entry"]["file"]).get_file().to_upper() == live_mis_name


# the bridge's 'ORDS': a squad to order (bit 0), its count, the player's lock, three squadmates (in use, entity,
# pilot), then the entities that can be attacked
func _order_status(q: PackedByteArray) -> void:
	if q.size() < 22:
		return
	order_news = _ticks()
	order_can = q[4] & 1 == 1
	if order_can:
		order_can_t = order_news
	elif order_news - order_can_t >= ORDER_SEL_KEEP_MS:    # (the next mission's entities are other people)
		order_sel = 0
	order_lock = q.decode_u16(6)
	order_mates.clear()
	for k in 3:
		if q[8 + 4 * k] != 0:
			order_mates.append([k + 1, q.decode_u16(9 + 4 * k), q[11 + 4 * k]])
	var n := mini(q.decode_u16(20), (q.size() - 22) / 2)
	order_enemies.resize(n)
	for i in n:
		order_enemies[i] = q.decode_u16(22 + 2 * i)


# the bridge's 'ORDR': the last order's number, 0 if the game took it
func _order_result(q: PackedByteArray) -> void:
	if q.size() >= 8 and q[4] == order_n and q[5] != 0:
		order_line = "ORDER NOT SENT"
		order_line_bad = true
		order_mark = {}
		order_mark_end = _ticks() + ORDER_SHOW_MS


func _order_name(mate: Array) -> String:
	if not order_names_read:
		order_names_read = true
		var res = LGRes.open(data.data_dir().path_join("RESGAME.RES"))
		if res and res.has(364):
			order_names = res.strings(364)
	var pilot: int = mate[2]
	if pilot < 33 and pilot < order_names.size() and order_names[pilot].strip_edges() != "":
		return order_names[pilot].strip_edges().to_upper()
	return "SQUADMATE %d" % int(mate[0])


# the place (1..) in order_mates of the squadmate picked by a short press on him; 0: none (gone: forgotten)
func _order_sel_place() -> int:
	if order_sel != 0:
		for i in order_mates.size():
			if int(order_mates[i][1]) == order_sel:
				return i + 1
		order_sel = 0
	return 0


func _order_who_name() -> String:
	if order_who <= 0 or order_who > order_mates.size():
		return "ENTIRE SQUAD"
	return _order_name(order_mates[order_who - 1])


# The ray of the view through a pixel of the window, and the pixel a point of the world is seen at. Not Camera3D's
# own (project_ray_normal, unproject_position): with the HUD's camera (_hud_camera: a frustum as wide as the window,
# its centre where the game's 3D window has it) they take the view's centre for the window's and the frustum's size
# for its height (measured: a point seen 512 pixels left of the middle was given 288 pixels left of it).
func _order_ray(at: Vector2) -> Vector3:
	var vs := get_viewport().get_visible_rect().size
	if camera.projection != Camera3D.PROJECTION_FRUSTUM:
		return camera.project_ray_normal(at)
	var f := vs.x * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	var yc := vs.y * 0.5 + camera.frustum_offset.y / camera.size * vs.x
	return (camera.global_transform.basis * Vector3(at.x - vs.x * 0.5, yc - at.y, -f)).normalized()


func _order_pixel(p: Vector3) -> Vector2:
	if camera.projection != Camera3D.PROJECTION_FRUSTUM:
		return camera.unproject_position(p)
	var vs := get_viewport().get_visible_rect().size
	var l := camera.global_transform.affine_inverse() * p
	var f := vs.x * 0.5 / tan(deg_to_rad(camera.fov) * 0.5)
	var yc := vs.y * 0.5 + camera.frustum_offset.y / camera.size * vs.x
	return Vector2(vs.x * 0.5 + l.x / maxf(-l.z, 0.001) * f, yc - l.y / maxf(-l.z, 0.001) * f)


# nothing of the ground between the eye and a unit (it is not ordered through a hill)
func _order_sight(m: Dictionary, from: Vector3, to: Vector3) -> bool:
	var n := clampi(int(from.distance_to(to) * 2.0), 8, 96)
	for i in range(1, n):
		var q := from.lerp(to, float(i) / n)
		if TNData.height_at(m, q.x, q.z) > q.y + 0.3:
			return false
	return true


# "Move there" stops at the first building, wall or model the aim meets (TN_ORDER_WALLS=0: through them, as before):
# the place is the ground just in front of it, on the player's side (ORDER_WALL_BACK units back along the aim)
const ORDER_WALL_BACK := 1.5
const ORDER_WALL_MIN_H := 0.6                          # (lower models: the aim goes over them)
var order_walls := OS.get_environment("TN_ORDER_WALLS") != "0"
var order_tris := {}                                   # a model's mesh -> its triangles (TriangleMesh), made once


# how far along the ray (from, dir: normalised) the first building / wall / model is met (reach: none before it): the
# mission's units and buildings (live_ents) and the map's own models (its walls and buildings, laid out with the
# plants: veg_cells; a model the game removed is scaled to nothing there)
func _order_wall(from: Vector3, dir: Vector3, reach: float) -> float:
	var best := reach
	for cell in veg_cells:
		for it in veg_cells[cell]:
			var mm: MultiMesh = it[0]
			if not (mm.mesh is ArrayMesh):
				continue                                   # (sprites and stand-ins: plants, rocks)
			var xf: Transform3D = mm.get_instance_transform(int(it[1]))
			if absf(xf.basis.determinant()) < 1e-6:
				continue
			best = _order_mesh_hit(mm.mesh, xf, from, dir, best)
	for id in live_ents:
		var e = live_ents[id]
		var cls := int(e[0])
		if not (cls == 0 or cls == 3 or cls == 4) or int(e[2]) & 1 == 0:
			continue
		if cls == 4 and (int(e[1]) == MINE_TYPE or int(e[1]) == TNObjects.SMOKE_TYPE):
			continue
		var n := _live_node(int(id)) as MeshInstance3D
		if n == null or n == live_player_node or not n.visible or not n.is_inside_tree() or n.mesh == null or n.mesh is QuadMesh:
			continue
		best = _order_mesh_hit(n.mesh, n.global_transform, from, dir, best)
	return best


# a model (its mesh placed by xf) on the ray: the nearer of its hit and best
func _order_mesh_hit(mesh: Mesh, xf: Transform3D, from: Vector3, dir: Vector3, best: float) -> float:
	var bb: AABB = mesh.get_aabb()
	if bb.size.y * xf.basis.get_scale().y < ORDER_WALL_MIN_H:
		return best
	var inv := xf.affine_inverse()
	var lf := inv * from
	var ld := inv.basis * dir
	var at = bb.intersects_ray(lf, ld)                     # (its box first: most are missed there)
	if at == null or from.distance_to(xf * (at as Vector3)) >= best:
		return best
	if not order_tris.has(mesh):
		order_tris[mesh] = mesh.generate_triangle_mesh()
	var tm: TriangleMesh = order_tris[mesh]
	var d := from.distance_to(xf * (at as Vector3))
	if tm != null:
		var r: Dictionary = tm.intersect_ray(lf, ld)
		if r.is_empty():
			return best
		d = from.distance_to(xf * (r["position"] as Vector3))
	return minf(best, d)


# what the player aims at: the crosshair (the look mode; the game's cursor on the 3D view in the cursor mode); with
# the game's map in the HUD, what its cursor is on there (_map_pick)
func _order_pick() -> Dictionary:
	var vs := get_viewport().get_visible_rect().size
	var at := (Vector2(_cross_pixel()) + Vector2(0.5, 0.5)) / Vector2(320.0, 400.0) * vs
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if hud_win.size.y > 0 and hud_win.has_point(_play_game_pos(order_mouse)):
			at = order_mouse
	if _map_on():                                          # (the cursor's, wherever it is: off the map, nothing)
		var on_map := {} if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else _map_pick(order_mouse)
		if on_map.is_empty():
			return {"ent": -1, "point": null}
		order_centre = order_mouse                         # (the wheel opens there)
		return on_map
	var m: Dictionary = current["map"]
	var from := camera.global_position
	var dir := _order_ray(at)
	var ent := -1
	var best := 1.0
	for id in order_enemies:                               # the enemy nearest the ray, within 1.6 degrees or its own size
		var e = live_ents.get(id)
		if e == null or int(e[2]) & 1 == 0:
			continue
		var p := Vector3(e[3], e[5] + 0.2, e[4])
		var d := from.distance_to(p)
		if d < 0.3:
			continue
		var r := dir.angle_to(p - from) / maxf(deg_to_rad(1.6), atan(0.7 / d))
		if r < best and _order_sight(m, from, p + Vector3(0, 0.3, 0)):   # (its head in sight is enough)
			best = r
			ent = id
	var mate := -1                                         # a squadmate nearer the ray than any enemy: the sight on
	for mt in order_mates:                                 # his suit itself (they often stand in the way of the aim)
		var e = live_ents.get(int(mt[1]))
		if e == null or int(e[2]) & 1 == 0:
			continue
		var p := Vector3(e[3], e[5] + 0.2, e[4])
		var d := from.distance_to(p)
		if d < 0.3:
			continue
		var r := dir.angle_to(p - from) / maxf(deg_to_rad(1.0), atan(0.45 / d))
		if r < best and _order_sight(m, from, p + Vector3(0, 0.3, 0)):
			best = r
			mate = int(mt[1])
	if mate >= 0:
		return {"ent": -1, "point": null, "mate": mate}
	var point = null                                       # the ground under the ray, inside the map
	var t := 0.0
	var wall := _order_wall(from, dir, 300.0) if order_walls else 1e9
	if wall < 300.0:                                       # a building, wall or model first: the ground in front of it
		var h := Vector2(dir.x, dir.z)
		var q := from + dir * wall
		var p := Vector2(q.x, q.z)
		if h.length() > 0.001:
			p -= h.normalized() * minf(ORDER_WALL_BACK, Vector2(q.x - from.x, q.z - from.z).length())
		var ground_t := 0.0                                # (unless the ground is met before it)
		while ground_t < wall and dir.y < 0.3:
			var c := from + dir * ground_t
			if c.y <= TNData.height_at(m, c.x, c.z):
				break
			ground_t += maxf(0.25, ground_t * 0.02)
		if ground_t >= wall or dir.y >= 0.3:
			if p.x >= 10.0 and p.y >= 10.0 and p.x <= 502.0 and p.y <= 502.0:
				point = p
			return {"ent": ent, "point": point}
	while t < 300.0 and dir.y < 0.3:
		var step := maxf(0.25, t * 0.02)
		var q := from + dir * (t + step)
		if q.x < 0.0 or q.z < 0.0 or q.x >= 512.0 or q.z >= 512.0:
			break
		if q.y <= TNData.height_at(m, q.x, q.z):
			var lo := t
			var hi := t + step
			for i in 14:
				var mid := (lo + hi) * 0.5
				var c := from + dir * mid
				if c.y <= TNData.height_at(m, c.x, c.z):
					hi = mid
				else:
					lo = mid
			q = from + dir * hi
			if q.x >= 10.0 and q.z >= 10.0 and q.x <= 502.0 and q.z <= 502.0:
				point = Vector2(q.x, q.z)
			break
		t += step
	return {"ent": ent, "point": point}


# where an order of that kind would go, of what is aimed at: [1, the ground's point] or [2, the entity], [0] nothing
func _order_target(order: int) -> Array:
	var ent: int = order_aim.get("ent", -1)
	var point = order_aim.get("point")
	if order == 1:                                         # move there: the ground, else where the enemy stands
		if point != null:
			return [1, point]
		var e = live_ents.get(ent)
		return [1, Vector2(e[3], e[4])] if e != null else [0]
	if ent >= 0:
		return [2, ent]
	if order == 0:                                         # attack with nothing aimed at: the player's own lock
		return [2, order_lock] if order_lock != 0 else [0]
	return [1, point] if point != null else [0]


# the order's button, down or up
func _order_button(down: bool) -> void:
	if down:
		if order_state != 0 or not _order_ready():
			return
		order_centre = null
		order_aim = _order_pick()
		order_t = _ticks()
		order_ptr = Vector2.ZERO
		order_who = _order_sel_place()                     # (the squadmate picked by a short press, else the squad)
		if int(order_aim.get("mate", -1)) >= 0:              # held on a squadmate: the wheel is his, this once
			for i in order_mates.size():
				if int(order_mates[i][1]) == int(order_aim["mate"]):
					order_who = i + 1
		order_state = 1
		return
	var was := order_state
	order_state = 0
	if was == 1:                                           # a short press: the obvious order
		if int(order_aim.get("mate", -1)) >= 0:              # ... on a squadmate: the orders that follow are his alone
			var e := int(order_aim["mate"])                   # (once more on him: the entire squad again)
			order_sel = 0 if order_sel == e else e
			order_who = _order_sel_place()
			order_line = "ORDERS TO: %s" % _order_who_name()
			order_line_bad = false
			order_mark = {}
			order_mark_end = _ticks() + ORDER_SHOW_MS
		elif int(order_aim.get("ent", -1)) >= 0:
			_order_send(int(order_tap[0]), _order_sel_place())
		elif order_aim.get("point") != null:
			_order_send(int(order_tap[1]), _order_sel_place())
	elif was == 2:
		var pane := OrderWheel.pane_at(order_ptr, order_dead * _order_scale())
		if pane >= 0 and not _order_off().has(pane):
			_order_send(int(order_panes[pane]), order_who)


func _order_scale() -> float:
	return get_viewport().get_visible_rect().size.y / 1080.0


# the panes that cannot be picked now (an empty one: never)
func _order_off() -> Dictionary:
	var off := {}
	for pane in 6:
		var o := int(order_panes[pane])
		if o < 0:
			off[pane] = ""
		elif o == 0 and _order_target(0)[0] == 0:
			off[pane] = "NO TARGET"
		elif o == 1 and _order_target(1)[0] == 0:
			off[pane] = "NO GROUND"
	return off


# the mouse wheel while the button is held: who gets the order
func _order_turn(step: int) -> void:
	order_state = 2                                        # (the wheel at once: who is written under it)
	order_who = posmod(order_who + step, order_mates.size() + 1)


func _order_cancel() -> void:
	if order_state != 0:
		order_state = 3                                    # (until the button is let go)


func _order_send(order: int, who: int) -> void:
	if order < 0 or order >= OrderWheel.LABELS.size():
		return
	var tg := _order_target(order)
	var kind := 0
	var ent := 0
	var pt := Vector2.ZERO
	if order == 0 and int(order_aim.get("ent", -1)) >= 0:
		kind = 1
		ent = int(order_aim["ent"])
	elif order == 1:
		if tg[0] == 0:
			return
		kind = 2
		pt = tg[1]
	elif order == 0 and tg[0] == 0:
		return
	var mate := 0
	var to := "ENTIRE SQUAD"
	if who > 0 and who <= order_mates.size():
		mate = int(order_mates[who - 1][0])
		to = _order_name(order_mates[who - 1])
	order_n = (order_n + 1) & 0xFF
	var b := PackedByteArray()
	b.resize(15)
	b[0] = 0x4F
	b[1] = order_n
	b[2] = order
	b[3] = mate
	b[4] = kind
	b.encode_u16(5, ent)
	b.encode_float(7, pt.x)
	b.encode_float(11, pt.y)
	_play_send(b)
	order_line = "ORDER: %s > %s" % [OrderWheel.LABELS[order], to]
	order_line_bad = false
	order_mark = {"at": tg} if order <= 1 else {}
	order_mark_end = _ticks() + ORDER_SHOW_MS


# where a target is on the screen: [1 the ground / 2 an enemy / 0 not in view, its pixel]
func _order_on_screen(tg: Array) -> Array:
	if tg.is_empty() or int(tg[0]) == 0 or current.is_empty():
		return [0, Vector2.ZERO]
	if _map_on():                                          # the game's map in the HUD: where the map has it
		var w: Vector2 = tg[1] if int(tg[0]) == 1 else Vector2.ZERO
		if int(tg[0]) == 2:
			var u = live_ents.get(int(tg[1]))
			if u == null:
				return [0, Vector2.ZERO]
			w = Vector2(u[3], u[4])
		var px := _map_pixel(w)
		return [int(tg[0]), px] if _map_rect().has_point(px) else [0, Vector2.ZERO]
	var p: Vector3
	if int(tg[0]) == 2:
		var e = live_ents.get(int(tg[1]))
		if e == null:
			return [0, Vector2.ZERO]
		p = Vector3(e[3], e[5] + 0.2, e[4])
	else:
		var g: Vector2 = tg[1]
		p = Vector3(g.x, TNData.height_at(current["map"], g.x, g.y), g.y)
	if camera.is_position_behind(p):
		return [0, Vector2.ZERO]
	return [int(tg[0]), _order_pixel(p)]


# each frame: the wheel opens once the button has been held long enough, its picture follows
func _order_update() -> void:
	if not order_on:
		return
	var now := _ticks()
	if order_state != 0 and not _order_ready():
		order_state = 3                                    # (a game screen came, the squad is gone)
	if order_state == 1 and now - order_t >= order_tap_ms:
		order_state = 2
	if now >= order_mark_end:
		order_line = ""
		order_mark = {}
	var sel := _order_sel_place() if order_can else 0      # (0 once he is gone, or out of a mission)
	if order_wheel == null:
		if order_state != 2 and order_line == "" and order_mark.is_empty() and sel == 0:
			return
		var ol := CanvasLayer.new()
		ol.layer = 5                                       # over the game's HUD and the old school look, under its screens
		add_child(ol)
		order_wheel = OrderWheel.new()
		ol.add_child(order_wheel)
	var w := order_wheel
	var vs := get_viewport().get_visible_rect().size
	w.k = _order_scale()
	w.centre = ((Vector2(_cross_pixel()) + Vector2(0.5, 0.5)) / Vector2(320.0, 400.0) * vs).round()
	if order_state == 2 and order_centre != null:          # on the map: at the cursor, the whole wheel in the window
		var room := Vector2(OrderWheel.RF + 8.0, OrderWheel.RF + 8.0) * w.k
		var low := vs - Vector2(OrderWheel.RF + 8.0, OrderWheel.RF + 72.0) * w.k
		w.centre = (order_centre as Vector2).clamp(room, low.max(room)).round()
	w.marker_k = 0.5 if _map_on() else 1.0
	w.shown = order_state == 2
	var mark := [0, Vector2.ZERO]
	if order_state == 2:
		w.panes = order_panes
		w.off = _order_off()
		var pane := OrderWheel.pane_at(order_ptr, order_dead * w.k)
		w.picked = -1 if w.off.has(pane) else pane
		w.who = _order_who_name()
		# the mark in the middle: where the pane under the hand would send them, else what is aimed at
		var po := int(order_panes[w.picked]) if w.picked >= 0 else -1
		mark = _order_on_screen(_order_target(po if po == 0 or po == 1 else -1))
		if mark[0] == 0 and w.picked < 0:
			mark = _order_on_screen(_order_target(0))
	elif not order_mark.is_empty() and not menu_mode:
		mark = _order_on_screen(order_mark["at"])
	w.marker = mark[0]
	w.marker_at = mark[1]
	w.line = "" if menu_mode else order_line
	w.line_bad = order_line_bad
	# the squadmate picked by a short press: his name under the sight, a mark over him when he is in view
	w.sel = "" if sel == 0 or menu_mode or not _order_ready() else _order_name(order_mates[sel - 1])
	w.sel_at = null
	if w.sel != "" and not _map_on():
		var u = live_ents.get(order_sel)
		if u != null:
			var top := Vector3(u[3], u[5] + 0.75, u[4])
			if not camera.is_position_behind(top):
				w.sel_at = _order_pixel(top)
	w.visible = w.shown or w.marker != 0 or w.line != "" or w.sel != ""
	w.queue_redraw()


# the order wheel's own inputs, before anything else gets them: true if the event was its
func _order_input(event: InputEvent) -> bool:
	if not order_on or guest_win:
		return false
	if event is InputEventMouse:
		order_mouse = event.position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and _map_click(event):
		return true
	if event is InputEventMouseButton:
		if int(order_key[0]) != 0 and event.button_index == int(order_key[0]):
			_order_button(event.pressed)
			return true
		if event.button_index == MOUSE_BUTTON_RIGHT and order_rmb and not event.pressed:
			order_rmb = false
			return true
		if order_state == 0:
			return false
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed and order_state != 3:
				_order_turn(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			return true
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			order_rmb = true
			_order_cancel()
			return true
		return false
	if event is InputEventMouseMotion:
		if order_state != 1 and order_state != 2:          # (cancelled: the mouse turns the view again at once)
			return false
		order_ptr = (order_ptr + event.relative).limit_length(ORDER_REACH * _order_scale())
		return true                                        # (the view does not turn meanwhile)
	if event is InputEventKey and int(order_key[0]) == 0 and event.physical_keycode == int(order_key[1]):
		if not event.pressed:
			if order_state == 0:
				return false
			_order_button(false)
			return true
		if event.echo:
			return order_state != 0
		var mods := (KEY_MASK_SHIFT if event.shift_pressed else 0) | (KEY_MASK_CTRL if event.ctrl_pressed else 0) | \
				(KEY_MASK_ALT if event.alt_pressed else 0)
		if mods != int(order_key[2]):
			return false
		_order_button(true)
		return true
	return false


# ------------------------------------------------------------------ orders on the map
# With the order wheel on, the game's map shown in the HUD (its full screen map: key M, the MAP button) takes orders
# too (the units the map shows and the game lets be attacked: the bridge's 'MAPV' and 'ORDS'). The wheel's button
# held on the map opens the wheel at the cursor, on that place or unit (who gets the order: the mouse wheel, as
# ever); a short press gives the quick tap's order there. The order's mark is drawn on the map. A plain left click
# puts the player's marker (map_click_orders below; before, it sent the squad there). A click with Shift, Ctrl or Alt
# held is the game's own, as without the option (it puts the player's nav marker there), and so are a click on the
# map's box of switches and any click while the game itself waits for one on its map (an order of its COMM menu that
# asks for a place or a target).
const MAP_NEAR := 5.0                    # an enemy's mark is clicked within that of it (pixels of the game's screen)
var map_news := -100000                  # when the bridge last said the map is in the HUD
var map_wait := false                    # the game itself waits for a click on its map
var map_box := Rect2()                   # the map on the game's 320 x 400 screen
var map_origin := Vector2.ZERO           # the world's x, y at its top left corner
var map_step := Vector2.ONE              # the world's length of one of its columns, of one of its rows
var map_keys := Rect2()                  # its box of switches (the game's own: what the map shows), on the game's screen
var map_ents := {}                       # the units it shows (the game's contacts)
var map_click := false                   # the left button went down on it for an order
# Since 18/11/2026 a plain left click on that map is the game's own again: it puts the player's marker there (in co-op
# the host's, drawn orange; the guest's window: his own, light blue). Orders on the map stay on the wheel's button
# (held: the wheel at the cursor; a short press: the quick tap). TN_MAP_CLICK_ORDERS=1: the click orders, as before.
var map_click_orders := OS.get_environment("TN_MAP_CLICK_ORDERS") == "1"
var order_centre = null                  # the wheel's middle when it opened on the map (else: the crosshair)


# the bridge's 'MAPV': flags, the map's rectangle, its corner in the world, a column's and a row's length, its box of
# switches, the contacts
func _map_status(q: PackedByteArray) -> void:
	if q.size() < 39:
		return
	if q[4] & 1 == 0:
		map_news = -100000
		return
	map_news = Time.get_ticks_msec()
	map_wait = q[4] & 2 != 0
	map_box = Rect2(q.decode_s16(5), q.decode_s16(7), q.decode_s16(9) - q.decode_s16(5), q.decode_s16(11) - q.decode_s16(7))
	map_origin = Vector2(q.decode_float(13), q.decode_float(17))
	map_step = Vector2(maxf(q.decode_float(21), 0.0001), maxf(q.decode_float(25), 0.0001))
	map_keys = Rect2(q.decode_s16(29), q.decode_s16(31), q.decode_s16(33) - q.decode_s16(29), q.decode_s16(35) - q.decode_s16(31))
	map_ents.clear()
	for i in mini(q.decode_u16(37), (q.size() - 39) / 2):
		map_ents[q.decode_u16(39 + 2 * i)] = true


# the game's map is in the HUD and orders can be given on it
func _map_on() -> bool:
	return order_on and Time.get_ticks_msec() - map_news < 600 and not menu_mode and map_box.size.x > 0.0


# the map in the window
func _map_rect() -> Rect2:
	var s := get_viewport().get_visible_rect().size / Vector2(320.0, 400.0)
	return Rect2(map_box.position * s, map_box.size * s)


# a place of the world -> where the map shows it in the window, and back
func _map_pixel(w: Vector2) -> Vector2:
	var s := get_viewport().get_visible_rect().size / Vector2(320.0, 400.0)
	return (map_box.position + (w - map_origin) / map_step) * s


func _map_world(at: Vector2) -> Vector2:
	var s := get_viewport().get_visible_rect().size / Vector2(320.0, 400.0)
	return map_origin + (at / s - map_box.position) * map_step


# what a point of the window is on, on the map: the enemy whose mark is nearest within MAP_NEAR, else the place (a
# point of the world inside the mission's ground). Empty: not on the map.
func _map_pick(at: Vector2) -> Dictionary:
	if not _map_rect().has_point(at):
		return {}
	var s := get_viewport().get_visible_rect().size / Vector2(320.0, 400.0)
	if map_keys.has_point(at / s):
		return {}                                          # (its box of switches: the game's)
	var ent := -1
	var best := MAP_NEAR
	for id in order_enemies:
		var e = live_ents.get(id)
		if e == null or int(e[2]) & 1 == 0 or not map_ents.has(id):
			continue
		var d := ((_map_pixel(Vector2(e[3], e[4])) - at) / s).length()
		if d <= best:
			best = d
			ent = id
	var w := _map_world(at)
	var point = w if w.x >= 10.0 and w.y >= 10.0 and w.x <= 502.0 and w.y <= 502.0 else null
	return {"ent": ent, "point": point}


# the left button on the map: an order for the entire squad when it is let go (true: the click was the order's)
func _map_click(event: InputEventMouseButton) -> bool:
	if not event.pressed:
		if not map_click:
			return false
		map_click = false
		if order_state == 0 and _order_ready() and _map_on() and map_click_orders:
			if int(order_aim.get("ent", -1)) >= 0:
				_order_send(0, 0)
			elif order_aim.get("point") != null:
				_order_send(1, 0)
		return true
	if not map_click_orders or order_state != 0 or play_hold or map_wait or not _map_on() or not _order_ready() \
			or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or event.shift_pressed or event.ctrl_pressed or event.alt_pressed:
		return false
	var aim := _map_pick(event.position)
	if aim.is_empty():
		return false
	order_aim = aim
	map_click = true
	return true


# ------------------------------------------------------------------ the squadmates' subtitles
# What a squadmate says, written (the launcher's "Subtitles": TN_SUBTITLES = 1; off unless asked). The game plays a
# voice clip and shows nothing; the bridge says who plays which clip and what it means (live_bridge.py 'SUBT',
# subtitles.py: the game's own reply texts where it has them), again every fifth of a second while the clip plays.
# One line a speaker (subtitles.gd), kept as long as he speaks and no less than SUBS_MIN_MS. Not on a game screen,
# not for a coop guest.
const Subtitles = preload("res://scripts/subtitles.gd")
const SUBS_MIN_MS := 1500                # a line stays at least that long (a one-word answer lasts half a second)
const SUBS_LATE_MS := 450                # no news of a clip for that long: it is over
var subs_on := OS.get_environment("TN_SUBTITLES") == "1"
# their size (the launcher's Settings > Accessibility, the Esc menu's: TN_SUBTITLE_SIZE 0 Normal, 1 Large, 2 Larger)
const SUBS_SIZES := [1.0, 1.3, 1.6]
var subs_size := clampi(OS.get_environment("TN_SUBTITLE_SIZE").to_int(), 0, 2)
var subs := {}                           # squadmate (1-3) -> {n, pilot, text, since, seen, playing, ms, clip, event}
var subs_view: Subtitles


# the bridge's 'SUBT': number, squadmate, pilot, event, flags (bit 0: playing), clip, length (ms), text
func _subs_packet(q: PackedByteArray) -> void:
	if not subs_on or q.size() < 13:                   # (a coop guest: his own switch; the host's bridge sends them)
		return
	var mate := int(q[5])
	var now := Time.get_ticks_msec()
	var s = subs.get(mate)
	if s == null or int(s["n"]) != int(q[4]):
		if q[8] & 1 == 0:
			return                                         # (the end of a line never shown)
		s = {"n": int(q[4]), "pilot": int(q[6]), "event": int(q[7]), "clip": q.decode_u16(9), "ms": q.decode_u16(11),
				"text": _subs_text(q), "since": now}
		subs[mate] = s
	s["seen"] = now
	s["playing"] = q[8] & 1 == 1


# the line's text: the host's language; a co-op guest's window its own game's (flag 4: English, then French, each
# after a 0)
func _subs_text(q: PackedByteArray) -> String:
	var raw := q.slice(13)
	var cut := raw.find(0)
	if cut < 0:
		return raw.get_string_from_utf8()
	var text := raw.slice(0, cut).get_string_from_utf8()
	if guest_win and q[8] & 4:
		var rest := raw.slice(cut + 1)
		var cut2 := rest.find(0)
		if cut2 >= 0:
			text = (rest.slice(cut2 + 1) if _own_french() else rest.slice(0, cut2)).get_string_from_utf8()
	return text


var own_fr := -1                         # this PC's game in French (1) or not (0); -1 not read yet

func _own_french() -> bool:
	if own_fr < 0:
		own_fr = 0
		if data != null:
			var r = LGRes.open(data.data_dir().path_join("RESGAME.RES"))
			if r != null and r.has(0x16E):
				var items: PackedStringArray = r.strings(0x16E)   # its items: "Smoke Grenade" / "Grenade fumigene"
				own_fr = 1 if items.size() > 2 and items[2].to_lower().begins_with("grenade") else 0
	return own_fr == 1


func _subs_update() -> void:
	if not subs_on:
		return
	var now := Time.get_ticks_msec()
	var shown := []
	for mate in subs.keys():
		var s: Dictionary = subs[mate]
		var end := int(s["seen"]) + (SUBS_LATE_MS if bool(s["playing"]) else 0)
		if now >= maxi(end, int(s["since"]) + SUBS_MIN_MS):
			subs.erase(mate)
		else:
			shown.append([int(s["since"]), mate])
	if subs_view == null:
		if shown.is_empty():
			return
		var sl := CanvasLayer.new()
		sl.layer = 4                                       # over the game's HUD and the old school look, under the order wheel
		add_child(sl)
		subs_view = Subtitles.new()
		sl.add_child(subs_view)
	shown.sort()                                           # the newest line lowest
	var lines := []
	for it in shown:
		var s: Dictionary = subs[it[1]]
		var text := str(s["text"])
		lines.append([_order_name([it[1], 0, int(s["pilot"])]), it[1], text, text.begins_with("[")])
	var vs := get_viewport().get_visible_rect().size
	var v := subs_view
	v.k = vs.y / 1080.0
	v.big = SUBS_SIZES[clampi(subs_size, 0, 2)]
	# at the bottom of the game's 3D window (its cockpit's dashboard rises in the middle), far under the crosshair
	var win := Rect2(hud_win) if hud_win.size.y > 0 else Rect2(11, 42, 298, 199)
	v.foot = Vector2((win.position.x + win.size.x * 0.5) / 320.0 * vs.x, (win.position.y + win.size.y * 0.89) / 400.0 * vs.y).round()
	v.lines = lines
	v.visible = not lines.is_empty() and not menu_mode
	v.queue_redraw()


# look <-> cursor (the look key, Pause, or a bind): the cursor starts on the view's centre
func _look_swap() -> void:
	if not play_started or play_hold or menu_mode:      # (a game screen: the mouse is its cursor's)
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		for bt in play_buttons.keys():                   # (a button held in the look: let go there)
			_play_send(PackedByteArray([0x42, bt, 0]))
		play_buttons.clear()
		Input.mouse_mode = _free_mouse_mode()
		var vs := get_viewport().get_visible_rect().size
		Input.warp_mouse((Vector2(_cross_pixel()) + Vector2(0.5, 0.5)) / Vector2(320.0, 400.0) * vs)   # (where the crosshair was)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# the mouse in the cursor mode: hidden, the game draws its own cursor (and _play_cursor shows its picture); a co-op
# guest has no game of his own to draw one: the arrow (it was hidden too, and he could not see where he clicked)
func _free_mouse_mode() -> Input.MouseMode:
	return Input.MOUSE_MODE_VISIBLE if guest_win else Input.MOUSE_MODE_HIDDEN


# old school on / off, or its grid: true if the key was one of the two (the game does not get it)
func _look_keys(event: InputEventKey) -> bool:
	var k := event.physical_keycode
	if not event.pressed:
		return own_held.erase(k)
	var mods := (KEY_MASK_SHIFT if event.shift_pressed else 0) | (KEY_MASK_CTRL if event.ctrl_pressed else 0) | \
			(KEY_MASK_ALT if event.alt_pressed else 0)
	for i in own_keys.size():
		if k == int(own_keys[i][0]) and mods == int(own_keys[i][1]):
			own_held[k] = true
			if not event.echo:
				match i:
					0: _oldschool_toggle()
					1: _oldschool_sharper()
					2: _shot_key()
					3: _fps_toggle()
					4: _record_toggle()
			return true
	return false


# The window's picture as it is (the view, the HUD, a game screen) saved as a PNG: in the player's Pictures folder,
# "Terra Nova Uplink" (TN_SHOT_DIR: another folder, the tests'). Its name is the date and the time.
func _shot_key() -> void:
	if photo_on:                                          # (the photo mode's own capture: without its help line)
		_photo_shot()
		return
	var path := _shot_path()
	var dir := path.get_base_dir()
	var rec_seen := rec_label != null and rec_label.visible
	if rec_seen:
		rec_label.visible = false                       # (the clip's REC: not in the picture either)
	if mode_toast != null and mode_toast.hide_now() or rec_seen:
		await RenderingServer.frame_post_draw          # (the modes' notice: not in the picture)
	var img := get_viewport().get_texture().get_image()
	_rec_badge_text()
	if img != null and img.save_png(path) == OK:
		_note("Screenshot saved: " + path)
	else:
		_note("The screenshot could not be saved in " + dir)


# the folder (made if it is not there) and the name of a new picture; tag: added to the name
func _shot_path(tag := "") -> String:
	var dir := OS.get_environment("TN_SHOT_DIR")
	if dir == "":
		dir = OS.get_system_dir(OS.SYSTEM_DIR_PICTURES).path_join("Terra Nova Uplink")
	DirAccess.make_dir_recursive_absolute(dir)
	var t := Time.get_datetime_dict_from_system()
	return dir.path_join("uplink_%04d-%02d-%02d_%02d-%02d-%02d%s.png" % [t.year, t.month, t.day, t.hour, t.minute, t.second, tag])


func _fps_toggle() -> void:
	if fps_label != null:
		if demo_bench != null and (demo_bench.running or (demo_bench.film and not demo_bench.done)):
			return                                      # (a benchmark shows its own figure: this counter stays off)
		fps_label.visible = not fps_label.visible
		_mode_toast("Frame counter: " + ("on" if fps_label.visible else "off"))


# ------------------------------------------------------------------ the clip key (Record on/off)
# A film of what Uplink is shown from that moment, kept by the bridge (live_bridge.py clip_start): the key asks, the
# bridge answers ('TREC' + a code). A red "REC" with the time while it records, then "Clip saved" with its size. Watched
# in the launcher (Settings, Recordings): in Uplink alone, no sound, this window's view. Not in the co-op guest's
# window (the host's bridge films the host's view), nor during a demo (it has its own film)
const CLIP_NEWS := {3: "Record: only in a mission", 4: "Record: the clip could not be saved", 5: "Record: not during a demo",
		6: "Record: stopped at 20 minutes, the clip is being saved"}
var clip_on := false
var clip_t0 := 0
var rec_label: Label = null


func _record_toggle() -> void:
	if not (live and play) or photo_on:
		return
	if guest_win:
		_note("Record: only the host's window records (its own view)")
	elif OS.get_environment("TN_DEMO") != "":
		_note(CLIP_NEWS[5])
	elif OS.get_environment("TN_CLIP_DIR") == "":
		_note("Record: start Uplink from its launcher to record clips")
	else:
		_play_send("TREC".to_ascii_buffer() + PackedByteArray([0 if clip_on else 1]))


# the bridge's answer, 'TREC' + a code (live_bridge.py clip_tell)
func _clip_news(q: PackedByteArray) -> void:
	var c := q[4]
	if c == 1:
		if not clip_on:
			clip_t0 = Time.get_ticks_msec()
			if q.size() > 5:
				_preview_later(q.slice(5).get_string_from_utf8())
		clip_on = true
		_mode_toast("Recording a clip")
	elif c == 0:
		clip_on = false
		_mode_toast("Clip stopped: saving...")
	elif c == 2 and q.size() >= 9:
		clip_on = false
		_note("Clip saved (%.1f MB): %s. Watch it in the launcher: Settings, Recordings" % [q.decode_u32(5) / 1024.0, q.slice(9).get_string_from_utf8()])
	else:
		clip_on = false
		_note(CLIP_NEWS.get(c, "Record"))
	_rec_badge()


# A recording's picture (preview.jpg in its folder, shown by the launcher's Recordings window): what this window shows a
# moment after it started, without Uplink's notices (the REC, a demo's badge, the modes' notice), 480 wide
var preview_done := false

func _preview_later(dir: String) -> void:
	await get_tree().create_timer(2.5).timeout
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return
	var hidden_n := []
	for n in [rec_label, note_label, fps_label, demo_bench.badge if demo_bench != null else null]:
		if n != null and n.visible:
			n.visible = false
			hidden_n.append(n)
	if mode_toast != null:
		mode_toast.hide_now()
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for n in hidden_n:
		n.visible = true
	if img == null or img.get_width() < 16:
		return
	img.resize(480, maxi(1, roundi(img.get_height() * 480.0 / img.get_width())), Image.INTERPOLATE_LANCZOS)
	img.save_jpg(dir.path_join("preview.jpg"), 0.85)


func _rec_badge() -> void:
	if rec_label == null:
		var cl := CanvasLayer.new()
		cl.layer = 20
		add_child(cl)
		var k := clampf(get_viewport().get_visible_rect().size.y / 900.0, 0.75, 2.5)
		rec_label = Label.new()
		rec_label.position = Vector2(14, 44) * k          # (where a demo's badge is: never both)
		rec_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rec_label.add_theme_font_size_override("font_size", roundi(20 * k))
		rec_label.add_theme_color_override("font_color", Color(1.0, 0.27, 0.22))
		rec_label.add_theme_color_override("font_outline_color", Color.BLACK)
		rec_label.add_theme_constant_override("outline_size", 4)
		cl.add_child(rec_label)
		var tm := Timer.new()
		tm.wait_time = 0.5
		tm.autostart = true
		tm.timeout.connect(_rec_badge_text)
		cl.add_child(tm)
	_rec_badge_text()


func _rec_badge_text() -> void:
	if rec_label == null:
		return
	rec_label.visible = clip_on and not photo_on
	if clip_on:
		var sec := (Time.get_ticks_msec() - clip_t0) / 1000
		rec_label.text = "●  REC  %d:%02d" % [sec / 60, sec % 60]


# ------------------------------------------------------------------ the modes' notice (mode_toast.gd)
var mode_toast: Node = null
var coop_task_box: Node = null       # co-op host: the guest's specialist task ('GTSK', coop_task.gd)


func _mode_toast(text: String, watch_id := "", on := false, stale := false) -> void:
	if mode_toast == null:
		mode_toast = load("res://scripts/mode_toast.gd").new()
		add_child(mode_toast)
	if watch_id != "":
		mode_toast.watch(watch_id, on, text, stale)
	else:
		mode_toast.show_mode(text)


# ------------------------------------------------------------------ the game's pause (P)
# The game paused with no box of its own (the bridge's 'MOD', byte 13: live/fail_box.py plain_pause): the 3D view stays
# as it was, with a small "Paused" note at the top, instead of the game's raw 320 x 400 screen (13/12/2026). Gone when
# the bridge says otherwise or stops saying it (PAUSE_NOTE_MS). Its boxes (Yes / No) still come as its own screen.
# In the host's language ("Pause" on a French game: _own_french). Esc stays the game's meanwhile, as when the pause was
# the game's screen (uplink_menu.gd _esc_ours); Uplink's menu opens with its own key (F5 unless changed).
const PAUSE_NOTE_MS := 700
var game_pause_t := -100000
var pause_note: Label = null


func game_paused() -> bool:
	return Time.get_ticks_msec() - game_pause_t < PAUSE_NOTE_MS


func _pause_note_update() -> void:
	var on := game_paused() and not menu_mode and not photo_on and not guest_win
	if pause_note == null:
		if not on:
			return
		var layer := CanvasLayer.new()
		layer.layer = 20                                 # (over the game's HUD, as the modes' notice)
		add_child(layer)
		pause_note = Label.new()
		pause_note.text = "Paused"
		pause_note.visible = false                       # (placed below as it first shows)
		pause_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
		f.font_weight = 600
		pause_note.add_theme_font_override("font", f)
		pause_note.add_theme_color_override("font_color", Color(0.93, 0.95, 0.93))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.07, 0.07, 0.72)
		sb.set_corner_radius_all(64)
		sb.border_color = Color8(232, 134, 42)
		pause_note.add_theme_stylebox_override("normal", sb)
		layer.add_child(pause_note)
	if on and not pause_note.visible:                     # (placed each time it comes: the window may have changed)
		pause_note.text = "Pause" if _own_french() else "Paused"   # (the host's language: his game's, as the subtitles)
		var vs := get_viewport().get_visible_rect().size
		var k := clampf(vs.y / 1080.0, 0.75, 2.2)
		var sb := pause_note.get_theme_stylebox("normal") as StyleBoxFlat
		sb.content_margin_left = 16 * k
		sb.content_margin_right = 16 * k
		sb.content_margin_top = 5 * k
		sb.content_margin_bottom = 5 * k
		sb.border_width_left = maxi(2, roundi(3 * k))
		sb.border_width_right = sb.border_width_left
		pause_note.add_theme_font_size_override("font_size", roundi(20 * k))
		pause_note.reset_size()
		pause_note.position = Vector2(roundf((vs.x - pause_note.size.x) * 0.5), roundf(vs.y * 0.08))
	pause_note.visible = on


# its name on the player's keyboard (the key at that place: Y is Z on a German one)
func look_key_name() -> String:
	var s := OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(look_key))
	return s if s != "" else OS.get_keycode_string(look_key)


# ------------------------------------------------------------------ photo mode
# A key of Uplink's window, in a mission (O unless the player chose another in the launcher: TN_KEY_PHOTO, a PC
# scancode in hex after SHIFT+, CTRL+ or ALT+ if any, as Uplink's other keys). Nothing of it runs until the key is
# pressed. Then:
# - the game is paused, by its own Pause command: the bridge presses the game's key for it and watches the game's
#   pause flag ('X' + 1 / 0 on the play port, live_bridge.py photo_step; its news: 'PHOT'). The game's own screen of
#   a paused mission is not shown: Uplink goes on drawing the scene as it stood, its own clock stopped (_ticks), so
#   that puffs, flashes, animations, the units' easing, the water and (unless asked) the snow hold still;
# - nothing goes to the game any more: the keys and buttons held are let go there first, then the mouse and the keys
#   are the camera's until the mode is left;
# - the camera is free: the mouse turns it (as far as straight up and down), the map viewer's keys fly it (W A S D,
#   Space / Ctrl up / down, Shift four times faster, the wheel sets the speed), Q / E roll it, Z / C narrow and widen
#   the field of view, R puts it back in the player's eyes;
# - the cockpit and the HUD are hidden (H shows them), the old school look stays as it was (its own key switches it),
#   the weather holds still (T lets it fall); the player's own suit, which the main view never draws, is drawn once
#   the camera has left it;
# - Enter (or the screenshot key) saves the picture as a PNG in the screenshots' folder, without the help line or
#   any note; 2 switches to pictures twice the window's size (the whole view drawn at that size for the capture).
# The key again, or Esc: the camera back in the player's view, the field, the look and the mouse as they were, the
# game resumed. Not on the game's screens (a menu, a paused mission: the key is the game's there) and not in a coop
# guest's window (he cannot pause the host's game).
const PHOTO_LOOK := 0.003                # radians a pixel of mouse (the map viewer's camera)
const PHOTO_BODY := 0.35                 # the player's own suit is drawn once the camera is that far from his eyes
const PHOTO_ABOVE := 0.1                 # the camera no lower than that over the ground
const PHOTO_SHADOW_MAX := 330.0          # the shadows' reach added at most (units, _photo_update)
# the camera tilted 75 degrees down (or up) at most: straight down the suits, drawn as the game's flat pictures, had
# nothing left to show but their tops (+/-89 degrees before)
const PHOTO_PITCH_MAX := 75.0 * PI / 180.0
var photo_key := _photo_key()            # [physical key, modifiers]
var photo_key_held := false              # (its release is the photo mode's too)
var photo_on := false
var photo_freeze := false                # the game is paused for it, the scene holds still
var photo_pos := Vector3.ZERO
var photo_yaw := 0.0
var photo_pitch := 0.0
var photo_roll := 0.0
var photo_fov := 90.0                    # horizontal, degrees
var photo_speed := 6.0                   # units a second
var photo_hud := false                   # the cockpit and the HUD shown
var photo_still := true                  # the weather's flakes held in place
var photo_big := false                   # pictures twice the window's size
var photo_game_fov := 90.0               # the game's own field meanwhile (the way back)
var photo_was := {}                      # what is put back on leaving
var photo_held := {}                     # its keys that are down
var photo_up := {}                       # those still down when it was left: their release is not the game's either
var photo_state := 0                     # the bridge's news: 0 the game runs, 1 its key is going, 2 paused, 3 it would not pause
var photo_sent_t := 0                    # when the bridge was last told (the engine's msec)
var photo_again := 0                     # left: told that many times more
var photo_end_t := -100000               # when it was left
var photo_last := 0                      # the last frame (the engine's usec: its own clock is stopped)
var photo_t0 := 0                        # when it was entered (the engine's msec)
var photo_busy := false                  # a picture is being taken
var photo_help: Label
var photo_help_key := ""


static func _photo_key() -> Array:
	var k := _own_key(OS.get_environment("TN_KEY_PHOTO"))
	# L by default: O is the game's own Options key (an old saved O is taken as L too)
	return k if not k.is_empty() and not (k[0] == KEY_O and int(k[1]) == 0) else [KEY_L, 0]


# in a mission that is being played, on Uplink's own view
func _photo_can() -> bool:
	if not (live and play) or guest_win or menu_mode or start_hold or current.is_empty() or live_units_seen < 2:
		return false
	if game_fade < 0.999:                                 # (the mission ends: the game is fading out)
		return false
	for n in get_children():                             # (typing in the coop chat: a letter of his message)
		if n.has_method("wants_keys") and n.wants_keys():
			return false
	return true


func _photo_hides() -> bool:
	return photo_on and not photo_hud


# the photo mode's key, and everything while it is on: true if the event was its
func _photo_input(event: InputEvent) -> bool:
	if bench_fly:                                         # (the benchmark flies it: no key or mouse is the camera's)
		return false
	var pk := int(photo_key[0])
	if event is InputEventKey and pk != KEY_NONE and event.physical_keycode == pk:
		if not event.pressed:
			if photo_key_held:
				photo_key_held = false
				return true
		elif event.echo:
			if photo_key_held:
				return true
		else:
			# (a Shift held on top of it is the run's or the fast flight's, not another key: the mode is entered in the
			# middle of a sprint and left in the middle of a fast flight)
			var want := int(photo_key[1])
			var mods := (KEY_MASK_SHIFT if event.shift_pressed and want & KEY_MASK_SHIFT else 0) | \
					(KEY_MASK_CTRL if event.ctrl_pressed else 0) | (KEY_MASK_ALT if event.alt_pressed else 0)
			if mods == want and not photo_busy and (photo_on or _photo_can()):
				photo_key_held = true
				_photo_set(not photo_on)
				return true
	if not photo_on:
		if event is InputEventKey and not photo_up.is_empty() and not event.echo and photo_up.erase(event.physical_keycode):
			return not event.pressed                    # (let go after the way out; pressed again: the game's)
		return false
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			photo_yaw = wrapf(photo_yaw - event.relative.x * PHOTO_LOOK, -PI, PI)
			photo_pitch = clampf(photo_pitch - event.relative.y * PHOTO_LOOK, -PHOTO_PITCH_MAX, PHOTO_PITCH_MAX)
	elif event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			photo_speed = minf(photo_speed * 1.25, 400.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			photo_speed = maxf(photo_speed / 1.25, 0.25)
		elif event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED    # (the window was left: this click takes the mouse again)
	elif event is InputEventKey:
		var k: int = event.physical_keycode
		if _look_keys(event):                               # the look's own keys: old school on / off, its grid, a picture
			pass
		elif not event.pressed:
			photo_held.erase(k)
		elif not event.echo:
			photo_held[k] = true
			match k:
				KEY_ESCAPE:
					_photo_set(false)
				KEY_ENTER, KEY_KP_ENTER:
					_photo_shot()
				KEY_H:
					photo_hud = not photo_hud
				KEY_T:
					photo_still = not photo_still
				KEY_2:
					photo_big = not photo_big
				KEY_R:
					photo_pos = cam_to[0]
					photo_yaw = cam_to[1]
					photo_pitch = clampf(cam_to[2], -PHOTO_PITCH_MAX, PHOTO_PITCH_MAX)
					photo_roll = 0.0
					photo_fov = photo_game_fov
	return true


# what the game holds of the player's is let go: his keys, the second binds', the order wheel, the buttons
func _photo_release() -> void:
	_play_hold_end()                                      # (the right button held on a map)
	for sc in play_held.keys():
		_play_key(sc, false)
	key_holders.clear()
	shift_down.clear()
	bind_down.clear()
	bind_taps.clear()
	bind_tap = ""
	order_state = 0
	order_rmb = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:     # (the look mode: a shot being fired, a lock being taken)
		for bt in [1, 2]:
			_play_send(PackedByteArray([0x42, bt, 0]))
	elif play_started and play_cursor.x >= 0:             # (the cursor mode: the left button, where the cursor is)
		var lb := PackedByteArray([0x43, 1, 0, 0, 0, 0, 0])
		lb.encode_s16(3, play_cursor.x)
		lb.encode_s16(5, play_cursor.y)
		_play_send(lb)
	play_dx = 0.0
	play_dy = 0.0
	free_look = false


# the bridge is told (twice a second while it lasts): the game paused for the photo mode, or resumed
func _photo_tell() -> void:
	photo_sent_t = Time.get_ticks_msec()
	if bench_fly:                                         # (a film: no game to tell)
		return
	_play_send(PackedByteArray([0x58, 1 if photo_on and photo_freeze else 0]))


func _photo_set(on: bool) -> void:
	if on == photo_on:
		return
	var real := Time.get_ticks_msec()
	if on:
		_photo_release()
		photo_was = {"mouse": Input.mouse_mode, "started": play_started,
				"old": oldschool_rect != null and oldschool_rect.visible, "mask": camera.cull_mask,
				"proj": camera.projection, "near": camera.near, "size": camera.size, "off": camera.frustum_offset,
				"keep": camera.keep_aspect}
		photo_on = true
		photo_freeze = not guest_win
		photo_pos = camera.position
		photo_yaw = camera.rotation.y
		photo_pitch = clampf(camera.rotation.x, -PHOTO_PITCH_MAX, PHOTO_PITCH_MAX)   # (the film's camera: its own, _fly_path)
		photo_roll = 0.0
		photo_fov = camera.fov
		photo_eye = camera.global_position               # (which suits the game drew small, _photo_repose)
		photo_posed.clear()
		photo_game_fov = camera.fov
		photo_hud = false
		photo_still = true
		photo_held.clear()
		photo_up.clear()
		photo_state = 0
		photo_again = 0
		photo_last = Time.get_ticks_usec()
		photo_t0 = real
		Input.set_custom_mouse_cursor(null)
		play_cur_set = ""                                 # (the game's cursor is set again afterwards, _play_cursor)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		photo_on = false
		photo_up = photo_held.duplicate()
		photo_held.clear()
		if clock_stop >= 0:
			clock_lag += real - clock_stop
			clock_stop = -1
		photo_end_t = real
		photo_again = 3
		camera.cull_mask = int(photo_was["mask"])
		sun.directional_shadow_max_distance = LIVE_SHADOW
		camera.projection = int(photo_was["proj"]) as Camera3D.ProjectionType
		camera.near = float(photo_was["near"])
		camera.size = float(photo_was["size"])
		camera.frustum_offset = photo_was["off"]
		camera.keep_aspect = int(photo_was["keep"]) as Camera3D.KeepAspect
		camera.fov = photo_game_fov
		if hud or hud_win.size.y > 0:
			_hud_camera(camera.fov)
		_live_smooth()                                    # the camera in the player's eyes again, where the game has them
		_photo_unpose()                                   # (the suits as the game and their steps had them)
		if oldschool_rect != null and oldschool_key != "" and oldschool_rect.visible != bool(photo_was["old"]):
			_oldschool_toggle()
		# the mouse as it was: the look mode's, or the cursor's (shown by _play_cursor), or free (the window was left);
		# on one of the game's screens: its arrow
		if menu_mode:
			play_started = true
			_menu_cursor_apply()
		elif int(photo_was["mouse"]) == Input.MOUSE_MODE_CAPTURED:
			play_started = true
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif bool(photo_was["started"]):
			play_started = true
			Input.mouse_mode = _free_mouse_mode()
		else:
			play_started = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_photo_tell()
	_photo_show()


# each frame while it is on: the camera flown, its picture set up
func _photo_update() -> void:
	var us := Time.get_ticks_usec()
	var dt := clampf((us - photo_last) / 1e6, 0.0, 0.1)
	photo_last = us
	if menu_mode or current.is_empty():                   # one of the game's screens came
		_photo_set(false)
		return
	if photo_freeze:
		var real := Time.get_ticks_msec()
		if photo_state == 2 and clock_stop < 0:
			clock_stop = real                             # the game is paused: the scene holds still from here
		elif photo_state == 3 or (clock_stop < 0 and real - photo_t0 > 2500):
			_photo_set(false)                             # (no pause: no bridge for it, or the game would not take its key)
			_note("Photo mode: the game would not pause")
			return
		if real - photo_sent_t > 500:
			_photo_tell()
	if bench_fly:
		_fly_path(dt)
	var b := Basis.from_euler(Vector3(photo_pitch, photo_yaw, 0.0))
	var move := Vector3.ZERO
	if photo_held.has(KEY_W):
		move -= b.z
	if photo_held.has(KEY_S):
		move += b.z
	if photo_held.has(KEY_A):
		move -= b.x
	if photo_held.has(KEY_D):
		move += b.x
	if photo_held.has(KEY_SPACE):
		move += Vector3.UP
	if photo_held.has(KEY_CTRL):
		move -= Vector3.UP
	var ground: float = TNData.height_at(current["map"], photo_pos.x, photo_pos.z)
	if move != Vector3.ZERO:
		photo_pos += move.normalized() * photo_speed * (4.0 if photo_held.has(KEY_SHIFT) else 1.0) * dt
		# (not under the ground: the terrain is drawn from above only, under it the scene showed from below on the sky)
		ground = TNData.height_at(current["map"], photo_pos.x, photo_pos.z)
		photo_pos.y = maxf(photo_pos.y, ground + PHOTO_ABOVE)
	# the objects' shadows as far again as the camera is above the ground (LIVE_SHADOW is the eye's: a picture from
	# high above had none past 70 units from the camera). Not in the film benchmark: its figures as before
	if not bench_fly:
		sun.directional_shadow_max_distance = LIVE_SHADOW + clampf(photo_pos.y - ground, 0.0, PHOTO_SHADOW_MAX)
	photo_roll = wrapf(photo_roll + (float(photo_held.has(KEY_Q)) - float(photo_held.has(KEY_E))) * 0.9 * dt, -PI, PI)
	photo_fov = clampf(photo_fov + (float(photo_held.has(KEY_C)) - float(photo_held.has(KEY_Z))) * 40.0 * dt, 8.0, 150.0)
	camera.position = photo_pos
	camera.rotation = Vector3(photo_pitch, photo_yaw, photo_roll)
	camera.fov = photo_fov                               # (what the rest reads: the waypoint's letters)
	if photo_hud and (hud or hud_win.size.y > 0):
		_hud_camera(photo_fov)                           # in the game's 3D window, as the cockpit frames it
	else:
		var near := 0.05
		camera.projection = Camera3D.PROJECTION_FRUSTUM
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.near = near
		camera.size = 2.0 * near * tan(deg_to_rad(photo_fov) / 2.0)
		camera.frustum_offset = Vector2.ZERO
		for sm in water_mats:                             # (the water mirrors over the whole window)
			(sm as ShaderMaterial).set_shader_parameter("view_top", 0.0)
			(sm as ShaderMaterial).set_shader_parameter("view_bottom", 1.0)
	var mask := int(photo_was["mask"])
	camera.cull_mask = mask | PLAYER_LAYER if photo_pos.distance_to(cam_to[0]) > PHOTO_BODY else mask
	_photo_show()


# what the photo mode hides and shows: the cockpit, the HUD and what Uplink draws for it; its help line
func _photo_show() -> void:
	var show := not _photo_hides()
	if hud_rect != null:
		hud_rect.visible = show
	if sub_layer != null:
		sub_layer.visible = show
	if compass_rect != null and not show:
		compass_rect.visible = false
	if waypoint != null:
		waypoint.visible = show and waypoint_at.x != 0.0 and not current.is_empty()
	if mate_wp != null:
		mate_wp.visible = show and mate_wp_at.x != 0.0 and not current.is_empty()
	if photo_on:
		if order_wheel != null:
			order_wheel.visible = false
		if cross_dot != null:
			cross_dot.visible = false
		if drag_cur != null:
			drag_cur.visible = false
		if subs_view != null:
			subs_view.visible = false               # (a squadmate's line that was up: back when it is left, _subs_update)
	if not photo_on:
		if photo_help != null:
			photo_help.visible = false
		return
	if photo_help == null:
		var hl := CanvasLayer.new()
		hl.layer = 20                                     # over the game's HUD
		add_child(hl)
		photo_help = Label.new()
		photo_help.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		photo_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
		photo_help.offset_left = 12
		photo_help.offset_right = -12
		photo_help.offset_bottom = -6
		photo_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		photo_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		photo_help.mouse_filter = Control.MOUSE_FILTER_IGNORE
		photo_help.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
		photo_help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		photo_help.add_theme_constant_override("outline_size", 4)
		hl.add_child(photo_help)
	var vs := get_viewport().get_visible_rect().size
	var key := "%s %s %s %d" % [photo_big, photo_freeze, clock_stop >= 0, int(vs.y)]
	if key != photo_help_key:
		photo_help_key = key
		var n := func(k: int) -> String: return _photo_key_name([k, 0])
		var parts := ["PHOTO MODE" + ("" if not photo_freeze or clock_stop >= 0 else " (pausing the game...)"),
				"mouse: look", "%s %s %s %s: move" % [n.call(KEY_W), n.call(KEY_A), n.call(KEY_S), n.call(KEY_D)],
				"Space / Ctrl: up / down", "Shift: fast", "wheel: speed", "%s / %s: roll" % [n.call(KEY_Q), n.call(KEY_E)],
				"%s / %s: zoom" % [n.call(KEY_Z), n.call(KEY_C)], "%s: reset" % n.call(KEY_R),
				"%s: cockpit" % n.call(KEY_H)]
		if oldschool_rect != null and int(own_keys[0][0]) != KEY_NONE:
			parts.append("%s: old school" % _photo_key_name(own_keys[0]))
		if photo_freeze:
			parts.append("%s: weather still / falling" % n.call(KEY_T))
		parts.append("%s: picture size (now x%d)" % [n.call(KEY_2), 2 if photo_big else 1])
		parts.append("Enter: take the picture")
		parts.append("%s: leave" % _photo_key_name(photo_key))
		photo_help.text = "   ".join(parts)
		photo_help.add_theme_font_size_override("font_size", clampi(roundi(vs.y / 72.0), 11, 28))
	photo_help.visible = not photo_busy and not bench_fly                   # (not in its pictures)


# a key as this keyboard prints it, with its Shift, Ctrl or Alt ([physical key, modifiers])
func _photo_key_name(k: Array) -> String:
	var s := OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(int(k[0])))
	if s == "":
		s = OS.get_keycode_string(int(k[0]))
	var m := int(k[1])
	return ("Ctrl+" if m & KEY_MASK_CTRL else "") + ("Shift+" if m & KEY_MASK_SHIFT else "") + ("Alt+" if m & KEY_MASK_ALT else "") + s


# The picture: the window as it is drawn, less the help line, the notes and Uplink's own marks; at twice its size
# when asked (the whole view is drawn at that size for the capture: the window's own picture is that one, scaled
# down, for those few frames). Saved where the screenshots go.
func _photo_shot() -> void:
	if photo_busy or not photo_on:
		return
	photo_busy = true
	var hidden := []
	photo_help.visible = false
	var marks: Array = [note_label, fps_label, host_btn, versus_btn, demo_bench, demo_player]   # (and the demo's badge)
	for n in get_children():                              # (the coop's own panels and chat)
		if n is CanvasLayer and n.has_method("wants_keys"):
			marks.append(n)
	for c in marks:
		if c != null and is_instance_valid(c) and c.visible:
			c.visible = false
			hidden.append(c)
	var win := get_window()
	var big := photo_big and maxi(win.size.x, win.size.y) * 2 <= 16384
	var was := [win.content_scale_mode, win.content_scale_aspect, win.content_scale_size]
	if big:
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		win.content_scale_size = win.size * 2
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	for i in (4 if big else 2):                           # (drawn without them, at the new size)
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if big:
		win.content_scale_mode = was[0]
		win.content_scale_aspect = was[1]
		win.content_scale_size = was[2]
	for c in hidden:
		if is_instance_valid(c):
			c.visible = true
	var path := _shot_path("_photo")
	var k := 2
	while FileAccess.file_exists(path):                   # (several in the same second)
		path = _shot_path("_photo_%d" % k)
		k += 1
	photo_help_key = ""                                   # (its help line shown again by the next frame)
	if img != null and img.save_png(path) == OK:
		_note("Picture saved: %s  (%d x %d)  in %s" % [path.get_file(), img.get_width(), img.get_height(), path.get_base_dir()])
	else:
		_note("The picture could not be saved in " + path.get_base_dir())
	photo_busy = false


# The graphics chip this window is drawn with and the window's size, said to the bridge every 5 s (it may start later than
# this window): where showing the game's own window slows the game down, that window is kept out of sight, and a PC
# remembers it by both (live\game_window.py; a laptop has two chips, and a smaller window leaves them more time)
var chip_said := -100000


func _chip_say() -> void:
	chip_said = Time.get_ticks_msec()
	if OS.get_environment("TN_HIDE_WINDOW") != "0":
		var size := DisplayServer.window_get_size()
		_play_send(("GPUN%s, %dx%d" % [RenderingServer.get_video_adapter_name(), size.x, size.y]).to_utf8_buffer())


func _play_send(bytes: PackedByteArray) -> void:
	if not bytes.is_empty() and bytes[0] in [0x4B, 0x42, 0x43]:
		view_drift.input(_ticks())                     # (a key, a button: view_drift.gd)
	play_udp.put_packet(bytes)


# coop guest: his right button pressed, with the units he sees under his crosshair (coop_hud.gd pick_units, the
# game's click rule on what this window draws), nearest first: the host's bridge locks the first it allows
# coop guest: his click on the lock light (beside his COMM panel): the target camera on or off (coop_hud.gd)
func _guest_light_click(event: InputEventMouseButton) -> bool:
	for n in get_children():
		if n.has_method("lock_light_rect") and n.lock_light_rect().has_point(Vector2(_play_game_pos(event.position))):
			n.toggle_target_camera()
			return true
	return false


func _guest_lock_packet() -> PackedByteArray:
	var b := PackedByteArray([0x42, 2, 1])
	for n in get_children():
		if n.has_method("pick_units"):
			for idx in n.pick_units():
				var k := b.size()
				b.resize(k + 2)
				b.encode_u16(k, idx)
			break
	return b


func _host_online(versus := false) -> void:
	host_btn.get_parent().queue_free()
	host_btn = null
	versus_btn = null
	_play_send(("HOSTV" if versus else "HOST").to_ascii_buffer())
	add_child(load("res://scripts/coop_net.gd").new())


func _play_key(sc: int, down: bool) -> void:
	var b := PackedByteArray([0x4B, sc & 0xFF, sc >> 8, 1 if down else 0])
	_play_send(b)
	if down:
		play_held[sc] = true
	else:
		play_held.erase(sc)


func _play_release_all() -> void:
	guest_turn.clear()
	photo_held.clear()                                   # (F5 in the photo mode: its key let go in the menu, it flew on)
	if guest_keys != null:
		guest_keys.release()
	for bt in play_buttons.keys():                       # a button held in the look, let go elsewhere (the window left,
		_play_send(PackedByteArray([0x42, bt, 0]))       # the mouse freed): its release, else a guest's fire stayed held
	play_buttons.clear()
	for sc in play_held.keys():
		_play_key(sc, false)
	key_holders.clear()
	shift_down.clear()
	bind_down.clear()                                    # (their keys were among those)
	bind_taps.clear()
	bind_tap = ""
	order_state = 0                                      # (the order wheel closes, nothing sent)
	order_rmb = false
	map_click = false
	for bt in [1, 2]:                                    # a button let go elsewhere (alt-tab) would fire forever
		_play_send(PackedByteArray([0x42, bt, 0]))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	play_started = false
	take_click = false


# In and out of the game's own screen (menus...): shown over everything, the mouse freed for the game's cursor (it is
# drawn in the picture); back in the 3D, the mouse is taken again for looking around.
func _hd_movie_play(movie: String) -> void:
	if movie == hd_movie_name or hd_movie == null:
		return
	hd_movie_name = movie
	if OS.has_environment("TN_DEBUG"):
		print("cinematique HD : ", movie)
	var path := ProjectSettings.globalize_path("res://movies_hd/%s.ogv" % movie) if movie != "" else ""
	if path == "" or not FileAccess.file_exists(path):
		hd_movie.stop()
		hd_movie_box.visible = false
		hd_movie_box.get_meta("bg").visible = false
		return
	var st := VideoStreamTheora.new()
	st.file = path
	hd_movie.stream = st
	hd_movie.play()
	hd_movie_box.visible = true
	hd_movie_box.get_meta("bg").visible = true


func _set_menu_mode(on: bool) -> void:
	if on == menu_mode:
		return
	if not on:
		_hd_movie_play("")
	if OS.has_environment("TN_DEBUG"):
		print("menus : mode ", on, " (image ", menu_tex != null, ")")
	menu_mode = on
	if not on and live:
		start_hold = true                               # (black until the mission is ready, _start_ready)
		start_hold_t = _ticks()
		live_units_seen = 0
		start_hold_hud = hud_version
	if on:
		menu_fresh = false                              # its picture: one taken from now on (the last one is an old screen)
		menu_mode_t = _ticks()
	if not play:
		return
	_play_hold_end()                                    # (a button held when one of the game's screens comes)
	if on:
		play_started = true
		_menu_cursor_apply()
	else:
		Input.set_custom_mouse_cursor(null)
		if play_started or not guest_win:              # (a co-op guest still in his lobby: his next click takes it)
			_mouse_take()


# The mouse taken by the game, with no click of the player's (a mission starts, the game's big map closes): only while
# Uplink's window is in front. Windows locks the cursor into the window that takes it, whatever window he is in: gone
# to another one while the mission loaded, his mouse was stuck in the place of a window he did not see. Owed then, and
# taken once he is back: by itself (Alt+Tab), or with the click he comes back with, which only takes the mouse (_input).
# Uplink's own menu open as the mission starts: its closing takes it.
const MOUSE_BACK_MS := 150        # in front for that long: the click that brought the window there has been seen
var mouse_owed := false
var mouse_owed_t := 0             # ms (real clock): the last time it could not be taken yet


func _mouse_take() -> void:
	mouse_owed = false
	if uplink_menu != null and uplink_menu.is_open():
		uplink_menu.was_captured = true
		return
	mouse_owed = not _window_front()
	mouse_owed_t = Time.get_ticks_msec()
	play_started = not mouse_owed                      # (owed: as after an Alt+Tab, a click takes it and fires nothing)
	if mouse_owed:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# every frame: the mouse still owed, taken now that the player is back
func _mouse_back() -> void:
	if not mouse_owed:
		return
	if menu_mode or play_started:                       # (one of the game's screens again, or his click took it)
		mouse_owed = false
	elif not _window_front() or _mouse_held():          # (a button held: he may be moving or sizing the window)
		mouse_owed_t = Time.get_ticks_msec()
	elif Time.get_ticks_msec() - mouse_owed_t >= MOUSE_BACK_MS:
		_mouse_take()


# Uplink's window has the keyboard. One that can never have it (the hidden tests' windows) counts as in front.
func _window_front() -> bool:
	return DisplayServer.window_is_focused() or DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS)


func _mouse_held() -> bool:
	return DisplayServer.mouse_get_button_state() != 0


# On the game's screens: its arrow (sent by the bridge, which hides the game's own) as the mouse cursor, stretched
# like the picture; until it is known, the game's cursor in the picture (the mouse hidden).
func _menu_cursor_apply() -> void:
	if not (play and menu_mode):
		return
	if menu_cursor == null or not menu_cursor_own:
		Input.set_custom_mouse_cursor(null)
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		return
	var vs := _menu_box().size
	var k := Vector2(clampf(vs.x / menu_frame.x, 1.0, 4.0), clampf(vs.y / menu_frame.y, 1.0, 4.0))
	var im := menu_cursor.duplicate() as Image
	im.resize(maxi(1, roundi(im.get_width() * k.x)), maxi(1, roundi(im.get_height() * k.y)), Image.INTERPOLATE_NEAREST)
	var hot := (Vector2(menu_cursor_hot) * k).floor()
	hot = hot.clamp(Vector2.ZERO, Vector2(im.get_width() - 1, im.get_height() - 1))
	Input.set_custom_mouse_cursor(im, Input.CURSOR_ARROW, hot)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# The mouse free in the game's 3D (the cursor mode). The bridge is told (F: at once when it changes, and twice a
# second); it empties the game's cursor and sends its picture, which is shown here as the mouse cursor itself: it
# follows the hand at once, where the game's own came with the cockpit's picture (as often as the game draws, one
# game pixel at a time: jerky over the cockpit's map). Stretched like the game's screen, its tip on the pixel it
# points at. Until the bridge has sent it, and if it stops: the game's own, the mouse hidden.
func _play_cursor() -> void:
	if guest_win:                                     # (a coop guest's window: no game of its own to tell)
		return
	var now := _ticks()
	var free := play_started and not menu_mode and (play_drag or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED)
	# (the game's cursor emptied: for the free cursor, shown here, and for a look mode without the game's crosshair)
	var empty := free or _cross_own(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	var dot := _cross_own(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED) and crosshair == "dot" and not play_drag \
			and play_cur_img != null and now - play_cur_t < 1500
	# (and which crosshair this window draws instead of the game's: 1 the dot, 2 none, 0 the free cursor or the
	# game's own. The bridge tells a co-op guest who watches, whose copy of our screen has no crosshair then)
	var kind := 0
	if empty and not free:
		kind = 1 if dot else (2 if crosshair == "none" else 0)
	if int(empty) + 4 * kind != play_free or now - play_free_t > 500:
		play_free = int(empty) + 4 * kind
		play_free_t = now
		_play_send(PackedByteArray([0x46, int(empty), kind]))
	var vs := get_viewport().get_visible_rect().size
	_cross_draw(dot, vs)
	var want := "%d %s %s" % [play_cur_n, vs, play_drag] if free and play_cur_img != null and now - play_cur_t < 1500 else ""
	if want == play_cur_set:
		if want != "" and not play_drag and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	play_cur_set = want
	if drag_cur != null:
		drag_cur.visible = false
	if want == "":
		if menu_mode:
			_menu_cursor_apply()                          # (a game screen: its own arrow)
		else:
			Input.set_custom_mouse_cursor(null)
			if free and not play_drag:
				Input.mouse_mode = Input.MOUSE_MODE_HIDDEN  # the game draws its own cursor
		return
	var k := Vector2(vs.x / 320.0, vs.y / 400.0)
	k *= minf(1.0, 256.0 / maxf(play_cur_img.get_width() * k.x, play_cur_img.get_height() * k.y))   # (a cursor's most)
	var im := play_cur_img.duplicate() as Image
	im.resize(maxi(1, roundi(im.get_width() * k.x)), maxi(1, roundi(im.get_height() * k.y)), Image.INTERPOLATE_NEAREST)
	var hot := ((Vector2(play_cur_hot) + Vector2(0.5, 0.5)) * k).floor()
	hot = hot.clamp(Vector2.ZERO, Vector2(im.get_width() - 1, im.get_height() - 1))
	if play_drag:                                     # held where the button went down (the mouse is taken: it has
		if drag_cur == null:                          # no cursor of its own meanwhile)
			var dl := CanvasLayer.new()
			dl.layer = 20                             # over the game's HUD
			add_child(dl)
			drag_cur = TextureRect.new()
			drag_cur.mouse_filter = Control.MOUSE_FILTER_IGNORE
			drag_cur.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			dl.add_child(drag_cur)
		drag_cur.texture = ImageTexture.create_from_image(im)
		drag_cur.position = play_drag_win - hot
		drag_cur.size = Vector2(im.get_size())
		drag_cur.visible = true
		return
	Input.set_custom_mouse_cursor(im, Input.CURSOR_ARROW, hot)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# the look mode with the player's own choice of crosshair (a dot, or none) instead of the game's
func _cross_own(captured: bool) -> bool:
	return captured and play_started and not menu_mode and crosshair in ["dot", "none"]


# The dot: on the pixel the game's cursor is kept on in the look mode (_cross_pixel: 160, 144 of its 320 x 400 screen
# in the cockpit view, 160, 210 in the full view), in the colour of the game's crosshair, a dark rim around it. Only
# once the bridge has the game's cursor in hand (it sends
# its picture): until then the game's own crosshair is still there.
func _cross_draw(on: bool, vs: Vector2) -> void:
	if not on:
		if cross_dot != null:
			cross_dot.visible = false
		return
	var d := maxi(4, roundi(vs.y / 180.0))               # its width: 5 pixels at 960 rows, 12 at 4K
	if cross_dot == null:
		var cl := CanvasLayer.new()
		cl.layer = 20                                 # over the game's HUD
		add_child(cl)
		cross_dot = TextureRect.new()
		cross_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cl.add_child(cross_dot)
	if cross_dot.get_meta("key", "") != "%d %d" % [d, play_cur_n]:
		cross_dot.set_meta("key", "%d %d" % [d, play_cur_n])
		var col := Color(0.25, 1.0, 0.35)
		var best := -1.0                                  # the crosshair's brightest colour
		for y in play_cur_img.get_height():
			for x in play_cur_img.get_width():
				var c := play_cur_img.get_pixel(x, y)
				if c.a > 0.5 and c.get_luminance() > best:
					best = c.get_luminance()
					col = Color(c.r, c.g, c.b)
		var n := d + 4
		var im := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var mid := (n - 1) * 0.5
		for y in n:
			for x in n:
				var r := Vector2(x - mid, y - mid).length()
				var a := clampf(d * 0.5 + 1.5 - r, 0.0, 1.0)        # the rim, soft outside
				var k := clampf(d * 0.5 - r + 0.5, 0.0, 1.0)        # the dot inside it
				im.set_pixel(x, y, Color(col.r * k, col.g * k, col.b * k, a * (0.75 + 0.25 * k)))
		cross_dot.texture = ImageTexture.create_from_image(im)
		cross_dot.size = Vector2(n, n)
	cross_dot.position = ((Vector2(_cross_pixel()) + Vector2(0.5, 0.5)) / Vector2(320.0, 400.0) * vs - cross_dot.size * 0.5).round()
	cross_dot.visible = true


# Where the game's own screen is shown in the window. Its 640 x 480 screens (menus, briefings, outfitting) keep their
# own proportions, black on the sides: stretched over a 16:9 window everything on them was a third too wide. (TN+
# 1.2.5 narrows them itself, in the game's picture, by dropping columns of pixels: uneven letters once blown up here.
# The launcher tells it to leave the picture whole: wide_menus = 1.) The other screens fill the window, like the
# cockpit they come with.
func _menu_box() -> Rect2:
	var vs := get_viewport().get_visible_rect().size
	var px: Vector2i = menu_img.get_size() if menu_img != null else menu_frame
	# (only when the launcher says the picture is whole, TN_MENUS43: it started the game with wide_menus = 1. A game
	# the player started himself, or an older launcher: TN+ may have narrowed the screens already, the picture fills
	# the window as it always did)
	if not menus43 or px != Vector2i(640, 480) or vs.x * 3.0 <= vs.y * 4.0:
		return Rect2(Vector2.ZERO, vs)
	var w := roundf(vs.y * 4.0 / 3.0)
	return Rect2(Vector2(floorf((vs.x - w) * 0.5), 0.0), Vector2(w, vs.y))


# each frame: the picture in its box, the black behind it when it does not fill the window
# The game's screen fades in over the view and out to it (0.35 s) instead of cutting: a mission that ends and its
# debriefing, a mission that starts. In: once a picture taken after the change has come (or 0.6 s later: the game's
# screen may be the same as before, and nothing new is sent then).
const MENU_FADE_S := 0.3
var menu_fade := 0.0
var menu_veil := 0.0                             # the black between the two (menu_bg, which is also the screen's black sides)
var menu_fresh := false
# The game's screen as a mission ends, between its fade and its end movie: black but for the cockpit map's labels and
# a few dots, at one place then another, which showed for a moment out of the black ("a pop before the end movie",
# 2026-12-05; seen picture by picture on the rig). A screen all but black (fewer than 2 % of its bytes lit) in the
# first MENU_REMNANT_MS of the game's screens is not shown: the black stays until a real screen comes.
const MENU_REMNANT_MS := 5000
var menu_remnant := false
var menu_mode_t := 0
# The game's own picture of its running 3D, caught as one of its screens: as a mission starts again (Replay Mission,
# after Abort Mission or a death) the bridge reads the game's window for a moment while the game already draws its
# cockpit over its own low-resolution 3D (the last map's view, or bare green ground), and that picture was shown full
# screen, then faded out: the game seemed frozen ("comme si le jeu avait crashé", seen in his captures of 12/12/2026,
# 21:01, 21:05, 21:07). A screen not at the game's own screen size (the bridge's half-window grab) is not shown
# while the game sends its cockpit pictures, or when it came with them (it draws its 3D: no menu); the black stays.
# (Its own pause, cockpit pictures stopped: shown as before.)
# Bounded (sweep of 14/12/2026, solo and co-op alike): the 640 x 480 rule (the bridge's 'MOD' not yet caught up with
# the game's new mode, at most 0.2 s) holds only MENU_STALE_MS after the picture took that size; a picture that came
# with the cockpit pictures stays black only MENU_GAME3D_HOLD_MS after the last of them (the bridge sends the whole
# screen again each second: the same as before when it does, and a still screen is shown even if it does not).
const MENU_GAME3D_MS := 400
const MENU_GAME3D_HOLD_MS := 1000
const MENU_STALE_MS := 1000
var menu_size_t := -100000                       # (real clock) when the game's screen picture took its size
var menu_img_t := -100000                        # (real clock: the game's own stops in its pauses)
var hud_t := -100000
# A film (live/demo_tape.py, its 'TAPE' ten times a second): the windows above are the recording's time, so they are
# divided by the film's speed (0.1 to 8); after a jump on its time line (the last pictures of each kind sent again at
# once) the test is skipped for MENU_JUMP_MS. The 640 x 480 rule waits for a 'MOD' (a clip may start mid-menu with
# its pictures only: 640 x 480 is just the default then).
const MENU_JUMP_MS := 1000
var menu_mod_seen := false
var tape_speed := 1.0
var tape_pos := -1.0
var tape_paused := false
var tape_t := -100000                            # (real clock) the last 'TAPE'
var tape_jump_t := -100000
var tape_jump_open := false                      # (a jump's MENU_JUMP_MS not yet closed by _menu_is_game3d)
var menu_g3d_last := false                       # (its answer, kept while the film is paused)


# the film's 'TAPE': its speed, and a jump on its time line: ahead of where its pace would have it, or behind the last
# one. A 'TAPE' handled late (a long frame, a map load) is behind the clock only: never a jump.
func _tape_note(at: float, paused: bool, speed: float) -> void:
	var now := Time.get_ticks_msec()
	if tape_pos >= 0.0 and now - tape_t < 1500:
		var want := tape_pos + (0.0 if tape_paused else (now - tape_t) / 1000.0 * tape_speed)
		var thr := 0.5 + 0.25 * maxf(tape_speed, 1.0)
		if at > want + thr or at < tape_pos - thr:
			tape_jump_t = now
			tape_jump_open = true
			menu_g3d_last = false
			hud_t = -100000
			menu_img_t = -100000
			menu_size_t = -100000
			if at < tape_pos:
				menu_mod_seen = false                 # (back before its 'MOD' maybe: the 640 x 480 rule waits again)
	tape_pos = at
	tape_paused = paused
	tape_speed = clampf(speed, 0.1, 8.0)
	tape_t = now


func _menu_time_k() -> float:
	return tape_speed if Time.get_ticks_msec() - tape_t < 1500 else 1.0
# The game's own fade to black (a mission that ends, the death screen: its palette, bridge 'FAD', 1 = as in play): the
# black follows it over the whole window, and the 3D stays as it was (no removal, no unloading) until the game's
# screen comes. The fade used to start only once the game had left its mission: the player saw its objects and its
# map vanish first. Back in a mission: black until its map is loaded and its objects are placed (start_hold).
var game_fade := 1.0
var game_fade_t := 0
var live_mis_name := ""
var start_hold := false
var start_hold_t := 0
# The game's cockpit pictures received when the black started (start_hold): the view shows once new ones come. A
# mission left from the game's options (Abort Mission) goes back to its 3D for half a second with no cockpit drawn,
# its camera already gone: its map was seen bare, the cockpit empty, before the debriefing (seen 12/12/2026)
var start_hold_hud := 0
# The start (the launcher's PLAY): the window is black with one line from its first picture until the game's first
# one, a screen of its menus or its cockpit over the mission's map once loaded (as start_hold: 4 s at most). The
# small flat map (or the mission's, being loaded) was seen for several seconds before.
# Nothing from the game after BOOT_SLOW ms (it did not start, or it stopped on the way): a second line says so and
# what to do; the black stays (behind it there is only the small flat map), and it lifts as usual if the game comes.
const BOOT_AMBER := Color8(240, 178, 48)         # (the launcher's)
const BOOT_SLOW := 60000
const BOOT_SLOW_TEXT := "Starting Terra Nova...\n\nThe game is taking a long time to start.\nIf nothing comes, close this window and press PLAY again in the launcher."
var boot_hold := false
var boot_t := 0
var boot_t0 := 0                                 # (the real clock: the game's own is not running yet)
var boot_slow := false
var boot_label: Label
var boot_px := 0


func _boot_hold_begin() -> void:
	boot_hold = true
	menu_veil = 1.0
	menu_bg.modulate.a = 1.0
	menu_bg.visible = true
	boot_label = Label.new()
	boot_label.text = "Starting Terra Nova..."
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	boot_label.add_theme_font_override("font", f)
	boot_label.add_theme_color_override("font_color", BOOT_AMBER)
	boot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	boot_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_bg.add_child(boot_label)
	boot_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	boot_t0 = Time.get_ticks_msec()
	_boot_hold_update()
	_boot_said()


# The launcher's own start screen (the same black, the same line) lies over this window until this one is drawn: it
# goes when this file is there (the launcher removes it before each start), so that one follows the other without a
# blink. (This window's prints do not reach the launcher: the bridge starts it.)
func _boot_said() -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var f := FileAccess.open("user://start_screen.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("up")
		f.close()


func _boot_hold_update() -> void:
	var px := maxi(16, roundi(get_viewport().get_visible_rect().size.y / 33.0))   # (22 in a 720-row window)
	if px != boot_px:
		boot_px = px
		boot_label.add_theme_font_size_override("font_size", px)
	if menu_mode:
		boot_hold = menu_fade <= 0.0
	elif hud_version > 0 or live_units_seen >= 2:        # (in a mission with no cockpit picture: its units arrive)
		if boot_t == 0:
			boot_t = _ticks()
		boot_hold = not (_start_ready() or _ticks() - boot_t > 4000)
	elif not boot_slow and Time.get_ticks_msec() - boot_t0 > BOOT_SLOW:
		boot_slow = true
		boot_label.text = BOOT_SLOW_TEXT
		print("start: nothing from the game after %d s" % (BOOT_SLOW / 1000))
	if not boot_hold:
		boot_label.queue_free()
		boot_label = null


func _menu_fade() -> void:
	if menu_rect == null:
		return
	var want := 0.0
	if menu_mode and menu_tex != null and (menu_fresh or _ticks() - menu_mode_t > 600) \
			and not (menu_remnant and _ticks() - menu_mode_t < MENU_REMNANT_MS):
		want = 1.0
	var game3d := _menu_is_game3d()
	if game3d:
		want = 0.0
		menu_fade = 0.0                                      # (cut, not faded: it is not a screen of the game's)
	var step := get_process_delta_time() / MENU_FADE_S
	var now := _ticks()
	if game_fade < 1.0 and now - game_fade_t > 2000:
		game_fade = 1.0                                      # (no news: the bridge went away)
	if start_hold and (now - start_hold_t > 4000 or _start_ready()):
		start_hold = false
	if menu_mode:
		menu_veil = move_toward(menu_veil, 1.0, step)        # to black first, then the screen out of it
		if menu_veil >= 1.0:
			menu_fade = move_toward(menu_fade, want, step)
	else:
		menu_fade = move_toward(menu_fade, 0.0, step)        # the screen to black first, then the view out of it
		if menu_fade <= 0.0 and not start_hold and not boot_hold:
			menu_veil = move_toward(menu_veil, 0.0, step)
		menu_veil = maxf(menu_veil, 1.0 - game_fade)         # the game's own fade, as it goes
	if boot_hold:
		_boot_hold_update()
	menu_rect.visible = menu_fade > 0.0
	(menu_rect.material as ShaderMaterial).set_shader_parameter("fade", menu_fade)   # (its shader writes COLOR: no modulate)
	menu_bg.visible = menu_veil > 0.0
	menu_bg.modulate.a = menu_veil


func _menu_is_game3d() -> bool:
	if menu_img == null or menu_img.get_size() == menu_frame or menu_img.get_size() == Vector2i(320, 400):
		return false                                  # (320 x 400: the game's own Abort Mission box, fail_box.py)
	var now := Time.get_ticks_msec()
	if now - tape_jump_t < MENU_JUMP_MS:
		return false                                  # (a film's jump: its last pictures all sent again at once)
	if tape_jump_open:
		tape_jump_open = false                        # the jump's window over: a cockpit picture of the jump's own
		if hud_t - tape_jump_t < 150:                 # instant (sent again, handled after its 'TAPE') is not one
			hud_t = -100000                           # that flows
	if tape_paused and now - tape_t < 1500:
		return menu_g3d_last                          # (a paused film: no picture comes, its answer stays as it was)
	var k := _menu_time_k()
	if menu_mod_seen and menu_frame == Vector2i(640, 480) and now - menu_size_t < MENU_STALE_MS / k:
		menu_g3d_last = true
		return true                                   # (its menus' mouse frame still, the picture already its 3D's)
	var near := MENU_GAME3D_MS / k
	menu_g3d_last = now - hud_t < near or (absi(menu_img_t - hud_t) < near and now - hud_t < MENU_GAME3D_HOLD_MS / k)
	return menu_g3d_last


# a mission back in the game's 3D is ready to be seen: its map loaded (the one the bridge names) and its objects placed
func _start_ready() -> bool:
	if current.is_empty() or live_units_seen < 2:
		return false
	if hud_version > 0 and hud_version < start_hold_hud + 2:   # (the game draws its cockpit again: see start_hold_hud)
		return false
	return live_mis_name != "" and current["entry"]["file"].get_file().to_upper() == live_mis_name


func _menu_place() -> void:
	if menu_rect == null:
		return
	_menu_fade()
	var box := _menu_box()
	if menu_rect.position != box.position or menu_rect.size != box.size:
		menu_rect.position = box.position
		menu_rect.size = box.size
		_menu_cursor_apply()                              # (the game's arrow is stretched like its screen)


# Window position -> the game's mouse range on its own screen (menus), the picture in its box (_menu_box).
func _menu_game_pos(p: Vector2) -> Vector2i:
	var box := _menu_box()
	return Vector2i(clampi(int((p.x - box.position.x) / box.size.x * menu_frame.x), 0, menu_frame.x - 1),
			clampi(int((p.y - box.position.y) / box.size.y * menu_frame.y), 0, menu_frame.y - 1))


# coop guest, mouse free: a click on his map panel (or his big map) is his marker's
func _guest_map_click(event: InputEventMouseButton) -> bool:
	if event.button_index != MOUSE_BUTTON_LEFT and event.button_index != MOUSE_BUTTON_RIGHT:
		return false
	for n in get_children():
		if n.has_method("map_click"):
			return n.map_click(event.position, event.button_index == MOUSE_BUTTON_RIGHT)
	return false


# coop guest: a button of his cockpit with the mouse free (left or right), or the wheel (free: over a map; in the
# look: the map in the HUD) for his map's zoom (coop_hud.gd cockpit_click / cockpit_wheel)
func _guest_cockpit(event: InputEventMouseButton, captured: bool) -> bool:
	var b := event.button_index
	for n in get_children():
		if not n.has_method("cockpit_click"):
			continue
		if b == MOUSE_BUTTON_WHEEL_UP or b == MOUSE_BUTTON_WHEEL_DOWN:
			return n.cockpit_wheel(event.position, b == MOUSE_BUTTON_WHEEL_UP)
		if not captured and (b == MOUSE_BUTTON_LEFT or b == MOUSE_BUTTON_RIGHT):
			return n.cockpit_click(event.position, b == MOUSE_BUTTON_RIGHT)
	return false


# coop guest: Alt held looks around, unless he put a command on an Alt key (TN_COOP_KEYS_EXT)
func _guest_alt_look() -> bool:
	if keys_ext and (key_map.has(0x38) or key_map.has(0xE038)):
		return false
	return _alt_down()


func _alt_down() -> bool:                         # (a test gives its own)
	return Input.is_physical_key_pressed(KEY_ALT)


# coop guest: his key as the game's (his own keys' command, as _play_scancode) to his cockpit first
func _guest_cockpit_key(event: InputEventKey) -> bool:
	var raw := _guest_raw(event)
	var sc: int = key_map.get(raw, raw)
	if sc == 0:
		return false
	for n in get_children():
		if n.has_method("cockpit_key"):
			return n.cockpit_key(sc, event.pressed, raw)   # (raw: the key itself, F6 his next teammate)
	return false


# the co-op guest's view: the field the host's bridge gives for his suit, through his own helmet zoom (coop_info.gd)
func _guest_fov(f: float) -> float:
	if guest_win:
		coop_own_suit()                                  # (finds his HUD)
		if coop_hud_node != null and "info" in coop_hud_node and coop_hud_node.info != null:
			return coop_hud_node.info.zoomed_fov(f)
	return f


# Window position -> the game's 320 x 400 screen (the HUD image is stretched over the whole window).
func _play_game_pos(p: Vector2) -> Vector2i:
	var vs := get_viewport().get_visible_rect().size
	return Vector2i(clampi(int(p.x / vs.x * 320.0), 0, 319), clampi(int(p.y / vs.y * 400.0), 0, 399))


func _lobby_open() -> bool:
	for n in get_children():                              # coop guest: the outfitting lobby (coop_lobby.gd) is on screen
		if n.get("lobby") and n.lobby.root and n.lobby.root.visible:
			return true
	return false


# The view at rest (view_drift.gd, logs only): what the player does, as it comes
func _drift_input(event: InputEvent) -> void:
	var now := _ticks()
	if event is InputEventMouseMotion:
		view_drift.mouse(event.relative, now)          # (the gamepad's look stick comes this way too, pad_map.gd)
	elif event is InputEventJoypadMotion:
		if view_drift.axis_held(event.axis, event.axis_value):   # (a stick pushed, not a worn one's drift: view_drift.gd)
			view_drift.input(now)
	elif (event is InputEventKey and not event.echo) or event is InputEventMouseButton or event is InputEventJoypadButton:
		view_drift.input(now)


# ... and every frame: a key, a button or a look key held (a turn key keeps sending small 'M's), a gamepad stick held
func _drift_held() -> void:
	if not play_held.is_empty() or not play_buttons.is_empty() or not guest_turn.is_empty() \
			or (guest_keys != null and not guest_keys.held.is_empty()):
		view_drift.input(_ticks())
	var pads := Input.get_connected_joypads()          # (a stick held still sends no event)
	if not pads.is_empty() and OS.get_environment("TN_NO_PAD") != "1":
		var axes := []
		for a in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			axes.append(Input.get_joy_axis(pads[0], a))
		_drift_look()
		view_drift.pad(axes, _ticks())


# view_drift.gd's look stick as pad_map.gd has it now: which axes, how far pushed it moves the view (its dead zone)
func _drift_look() -> void:
	if pad_map != null:
		view_drift.look_axes = pad_map.look_axes()
		view_drift.look_held = pad_map.look_held()


# the game's view moving by itself, as it does (view_drift.gd: not a drift): why, or ""
func _drift_scripted() -> String:
	if photo_on:
		return "photo"
	if menu_mode:
		return "menu"
	if current.is_empty() or live_units_seen < 2:
		return "loading"
	if game_fade < 0.99:
		return "fade"
	if hd_movie_box != null and hd_movie_box.visible:
		return "video"
	if game_paused():
		return "paused"
	if demo_player != null or bench_film:
		return "film"
	if guest_win and coop_hud_node != null and is_instance_valid(coop_hud_node) and int(coop_hud_node.state) != 0:
		return "watching"                                # (co-op guest: through another's eyes, or dead)
	return ""


func _input(event: InputEvent) -> void:
	if not play:
		return
	_drift_input(event)
	if uplink_menu and uplink_menu.menu_input(event):     # Uplink's menu (uplink_menu.gd): open, or its key
		return
	if guest_win and _lobby_open():                       # its buttons, lists and chat get the mouse and keys
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if not lobby_was_open:
			_play_release_all()                              # nothing held from the mission into the lobby
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		lobby_was_open = true
		return
	if lobby_was_open:                                     # the mission starts: the next click takes the mouse again
		lobby_was_open = false
		play_started = false
	if _photo_input(event):                                # the photo mode: its key, and every input while it is on
		get_viewport().set_input_as_handled()
		return
	# Two modes, swapped by the freelook key (F unless the player's settings say otherwise, see look_key) or Pause, which stay in
	# the viewer: look (mouse captured, it turns the view, clicks at the view's centre) and cursor (the game's own
	# cursor follows the mouse, clicks where it is: the HUD's buttons, the map, free aiming).
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if _order_input(event):                                # the order wheel: its button, and the mouse while it is held
		get_viewport().set_input_as_handled()
		return
	# a second bind's button let go: seen first, the branches below take the mouse's events for something else (the
	# right button held, a game screen, a button of Uplink's own). (A bound key's release always reaches _bind below.)
	if event is InputEventMouseButton and not event.pressed and BIND_BUTTONS.has(event.button_index):
		_bind(BIND_BUTTONS[event.button_index], false)
	if play_hold and event is InputEventMouse:           # the right button held (see play_hold): moves sent as moves
		if event is InputEventMouseMotion:
			play_drag_acc += event.relative * Vector2(320.0, 400.0) / get_viewport().get_visible_rect().size
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
			if not event.pressed:
				_play_hold_end(event.position)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var at := play_drag_at if play_drag else _play_game_pos(event.position)   # (where the game's cursor is)
			var lb := PackedByteArray([0x43, 1, 1 if event.pressed else 0, 0, 0, 0, 0])
			lb.encode_s16(3, at.x)
			lb.encode_s16(5, at.y)
			_play_send(lb)
		get_viewport().set_input_as_handled()
		return
	if host_btn and host_btn.visible and event is InputEventMouse and (host_btn.get_global_rect().has_point(event.position) or
			(versus_btn and versus_btn.get_global_rect().has_point(event.position))):
		return                                          # the "Host online" button's, not the game's
	if event is InputEventKey:
		for n in get_children():                         # typing in coop_net.gd's search or chat
			if n.has_method("wants_keys") and n.wants_keys():
				return
		var fo := get_viewport().gui_get_focus_owner()  # typing in any other text field: a letter of it, not a key
		if event.pressed and (fo is LineEdit or fo is TextEdit) and fo.is_visible_in_tree():   # of the game (a K
			return                                       # there is not the co-op guest's task key; releases still go)
	if event is InputEventMouse:
		for n in get_children():                         # coop_net.gd's own buttons (invite a friend, lock, chat)
			if n.has_method("owns_point") and n.owns_point(event.position):
				return
	if menu_mode and (event is InputEventMouseButton or event is InputEventMouseMotion):
		var mp := _menu_game_pos(event.position)          # the game's own screen: its cursor follows the mouse
		if event is InputEventMouseMotion:
			var c := PackedByteArray([0x50, 0, 0, 0, 0])
			c.encode_s16(1, mp.x)
			c.encode_s16(3, mp.y)
			_play_send(c)
		elif event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			# (a press in the black beside a 4:3 screen is not the game's: it was sent as a click on its first or last
			# column; a release always goes, for a press that began on the picture)
			if not event.pressed or _menu_box().has_point(event.position):
				var b := PackedByteArray([0x43, 1 if event.button_index == MOUSE_BUTTON_LEFT else 2, 1 if event.pressed else 0, 0, 0, 0, 0])
				b.encode_s16(3, mp.x)
				b.encode_s16(5, mp.y)
				_play_send(b)
		elif BIND_BUTTONS.has(event.button_index):       # (a paused mission keeps its second binds: see _on_menu)
			_bind(BIND_BUTTONS[event.button_index], event.pressed)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			take_click = false                                 # (a new press: that release went elsewhere)
		if take_click and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			take_click = false                                 # (the release of the click that took the mouse: not the
		elif not play_started:                                 # game's either; its press was never sent)
			if event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
				play_started = true
				take_click = event.button_index == MOUSE_BUTTON_LEFT
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # this click takes the mouse (a left one only that)
				if guest_win and event.button_index == MOUSE_BUTTON_RIGHT:
					_play_send(_guest_lock_packet())                # coop guest: a right click is his lock, not lost
		elif guest_win and event.button_index == MOUSE_BUTTON_MIDDLE:
			free_look = event.pressed
		elif guest_win and not captured and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _guest_light_click(event):
			pass                                          # coop guest: the lock light, his target camera
		elif guest_win and event.pressed and _guest_cockpit(event, captured):
			pass                                          # coop guest: his cockpit's buttons, map zoom (coop_panels.gd)
		elif guest_win and not captured and event.pressed and _guest_map_click(event):
			pass                                          # coop guest: his own marker on his map (coop_hud.gd)
		elif event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			var bt := 1 if event.button_index == MOUSE_BUTTON_LEFT else 2
			if captured:
				if guest_win and bt == 2 and event.pressed:
					_play_send(_guest_lock_packet())
				elif guest_win and bt == 1 and event.pressed and coop_hud_node != null and coop_hud_node.fire_pick != null \
						and coop_hud_node.fire_pick.on:
					_play_send(PackedByteArray([0x42, 1, 1]) + coop_hud_node.fire_pick.pick())   # (what his crosshair is on)
				else:
					_play_send(PackedByteArray([0x42, bt, 1 if event.pressed else 0]))
				if event.pressed:
					play_buttons[bt] = true
				else:
					play_buttons.erase(bt)
			else:
				var gp := _play_game_pos(event.position)
				var b := PackedByteArray([0x43, bt, 1 if event.pressed else 0, 0, 0, 0, 0])
				b.encode_s16(3, gp.x)
				b.encode_s16(5, gp.y)
				_play_send(b)
				if bt == 2 and event.pressed and not guest_win:     # held: its moves are sent as moves (see play_hold)
					play_hold = true
					play_drag = false
					play_drag_at = gp
					play_drag_win = event.position
					play_drag_acc = Vector2.ZERO
		elif BIND_BUTTONS.has(event.button_index):       # the wheel, the middle and side buttons: TN+'s second binds
			_bind(BIND_BUTTONS[event.button_index], event.pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if captured and guest_win and (free_look or _guest_alt_look()):
			look_off.x = clampf(look_off.x - event.relative.x * 0.004, -2.1, 2.1)
			look_off.y = clampf(look_off.y - event.relative.y * 0.004, -1.05, 1.05)
		elif captured and not guest_win and game_paused():
			pass                                          # (the game's pause: no turn, see _live_update)
		elif captured:
			play_dx += event.relative.x * mouse_sens
			var down: float = event.relative.y * mouse_sens * (-1.0 if invert_y else 1.0)
			play_dy += look_dn.take(down) if look_dn != null else down   # (past the game's limit: look_down.gd)
		elif play_started:
			play_cursor = _play_game_pos(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		if guest_win and not event.echo and _guest_cockpit_key(event):
			get_viewport().set_input_as_handled()     # coop guest: map zoom, the MFDs' pages (coop_panels.gd)
			return
		if guest_win and event.physical_keycode == KEY_TAB and event.pressed and not event.echo:
			for n in get_children():                 # coop guest: WEAPON / STATUS page (coop_hud.gd)
				if n.has_method("toggle_status"):
					n.toggle_status()
			get_viewport().set_input_as_handled()
			return
		if guest_win and _guest_cmd(event) == GUEST_MAP and event.pressed and not event.echo:
			for n in get_children():                 # coop guest: his map, big or small (coop_hud.gd), on his Map to HUD key
				if n.has_method("toggle_map"):
					n.toggle_map()
			get_viewport().set_input_as_handled()
			return
		# (not on a game screen: the swap took the mouse there, which then stayed hidden; and the key is the game's
		# there, a letter to type in a save's name)
		if (event.physical_keycode == KEY_PAUSE or event.physical_keycode == look_key) and not menu_mode:
			if event.pressed and not event.echo:
				_look_swap()
		elif _look_keys(event):                         # the viewer's own: old school on / off, its pixel grid
			pass
		elif not event.echo:
			_play_key_event(event)
			if BIND_KEYS.has(event.physical_keycode):    # (a second bind on it: its command's key as well)
				_bind(BIND_KEYS[event.physical_keycode], event.pressed)
		get_viewport().set_input_as_handled()


# a key pressed or let go in the play (not a repeat): its code held under the key's own name (_key_who), so that two
# keys on one command (a guest's Ctrl alone and its TN+ key, both Crouch) hold it until both are let go
func _play_key_event(event: InputEventKey) -> void:
	var sc := _play_scancode(event)
	if guest_win and sc in [0x17, 0x22, 0x30]:      # co-op guest: his own infrared, full view, 360 view
		if event.pressed:                         # (coop_views.gd; not sent to the host's game)
			for n in get_children():
				if n.has_method("view_key"):
					n.view_key(sc)
		sc = 0
	if guest_win and sc != 0 and _guest_keys().key(sc, event.pressed):
		sc = 0                                    # co-op guest: his look keys, his own view's (guest_keys.gd)
	if sc != 0:
		_key_hold(sc, _key_who(event), event.pressed)
	# both Shift keys down, one let go: Windows only tells of the last one let go. The other stayed down in the game
	# for good (the bridge holds a Shift until told: the Bound went on with nothing held). Each Shift may carry a
	# command of a guest's (TN_COOP_KEYS_EXT: Crouch on one, the Bound on the other): the other one is let go as its
	# own key-up would, whatever it holds
	var m := _mod_sc(event)
	if m != 0x2A and m != 0x36:
		return
	if event.pressed:
		shift_down[m] = true
		return
	shift_down.erase(m)
	for o in shift_down.keys():
		shift_down.erase(o)
		var e := InputEventKey.new()
		e.physical_keycode = KEY_SHIFT
		e.keycode = KEY_SHIFT
		e.location = KEY_LOCATION_RIGHT if o == 0x36 else KEY_LOCATION_LEFT
		_play_key_event(e)


# the holder of a key's code in key_holders: the physical key ("@" its keycode and side)
static func _key_who(e: InputEventKey) -> String:
	return "@%d:%d" % [e.physical_keycode, e.location]


# the bridge: the game holds its cursor where the right button went down (a map is being dragged)
func _play_hold_pin() -> void:
	if play_hold and not play_drag:
		play_drag = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# The right button let go (or the window left, or one of the game's screens come): the button up where the game's
# cursor is. Where the button went down if the game held it there (the mouse comes back to that place, free), else
# where the mouse is.
func _play_hold_end(win_pos = null) -> void:
	if not play_hold:
		return
	play_hold = false
	var at := play_drag_at
	if not play_drag:
		at = _play_game_pos(win_pos if win_pos != null else get_viewport().get_mouse_position())
	var b := PackedByteArray([0x43, 2, 0, 0, 0, 0, 0])
	b.encode_s16(3, at.x)
	b.encode_s16(5, at.y)
	_play_send(b)
	play_cursor = at
	play_drag_acc = Vector2.ZERO
	if play_drag:
		play_drag = false
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN      # the cursor mode again (_play_cursor shows the cursor)
			Input.warp_mouse(play_drag_win)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_inside_tree():
		_apply_window_title.call_deferred()            # (the Window wrote its name back, " (DEBUG)" with it)
	if play and what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_play_hold_end()
		_play_release_all()
		# co-op guest: his free look (middle button, Alt) let go while the window was away left no key-up here; it held
		# until a later frame, then swung back by itself with nothing touched. Back to his suit's view at once
		if guest_win and (free_look or look_off != Vector2.ZERO):
			print("look: free look cleared on leaving the window (%.3f, %.3f)" % [look_off.x, look_off.y])
		free_look = false
		look_off = Vector2.ZERO
		if photo_on:                                       # (the mouse is free: a click in the window takes it again,
			photo_held.clear()                             # and it stays free on leaving the photo mode)
			photo_was["mouse"] = Input.MOUSE_MODE_VISIBLE
			photo_was["started"] = false


# every frame, after the 'M': the mouse's sub-count rest, unchanged for REST_DROP_MS (no move, no key turn added to it),
# dropped (rest_drop)
func _play_rest_drop(now: int) -> void:
	var r := Vector2(play_dx, play_dy)
	if r != play_rest_at:
		play_rest_at = r
		play_rest_t = now
		return
	if rest_drop and r != Vector2.ZERO and now - play_rest_t >= REST_DROP_MS:
		play_dx = 0.0
		play_dy = 0.0
		play_rest_at = Vector2.ZERO
		play_rest_t = now


func _live_update() -> void:
	_smoke_linger()
	if play and not guest_win and look_dn != null:
		_look_dn_send()
	if play and not guest_win and Time.get_ticks_msec() - chip_said > 5000:
		_chip_say()
	if guest_win and sub_last > 0 and _ticks() - sub_last > 300:
		sub_last = 0                                       # (co-op guest: the host's side views stopped coming, he
		_sub_views(PackedByteArray([0x53, 0x55, 0x42, 0x56, 0, 0, 0]))   # has a suit again: off, _sub_views)
	for sc in guest_turn:                                 # coop guest: his turn keys held
		play_dx += float(guest_turn[sc]) * GUEST_TURN_RATE * get_process_delta_time()
	if guest_win and guest_keys != null:
		guest_keys.tick(get_process_delta_time())         # coop guest: his look keys held (guest_keys.gd)
	if play and not guest_win and game_paused():
		play_dx = 0.0                                    # (the game's pause kept as our 3D view: the mouse turns
		play_dy = 0.0                                    # nothing, as on its own screen; the bridge would write it)
	if play:
		_drift_held()
		view_drift.tick(_ticks())
	if play and (absf(play_dx) >= 1.0 or absf(play_dy) >= 1.0):
		var dx := clampi(int(play_dx), -32000, 32000)
		var dy := clampi(int(play_dy), -32000, 32000)
		play_dx -= dx
		play_dy -= dy
		var b := PackedByteArray([0x4D, 0, 0, 0, 0])
		b.encode_s16(1, dx)
		b.encode_s16(3, dy)
		if guest_win and _coop_feel() != null:
			b = coop_feel.look_sent(b, dx, dy)         # (co-op guest: numbered, his view turns at once, coop_feel.gd)
		elif not guest_win and _own_look() != null:
			b = own_look.look_sent(b, dx, dy)          # (the host, solo: with his totals, own_look.gd)
		_play_send(b)
		view_drift.sent_m(dx, dy, _ticks())             # (a few counts after the mouse rested: logged, view_drift.gd)
		if look_dn != null:
			look_dn.sent(dy)
	if play:
		_play_rest_drop(_ticks())
	if play and play_cursor != play_cursor_sent and play_cursor.x >= 0 and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		var c := PackedByteArray([0x50, 0, 0, 0, 0])
		c.encode_s16(1, play_cursor.x)
		c.encode_s16(3, play_cursor.y)
		_play_send(c)
		play_cursor_sent = play_cursor
	if play_hold and (absf(play_drag_acc.x) >= 1.0 or absf(play_drag_acc.y) >= 1.0):
		var mv := Vector2i(play_drag_acc)               # (whole pixels of the game's screen; the rest kept)
		play_drag_acc -= Vector2(mv)
		var r := PackedByteArray([0x52, 0, 0, 0, 0])
		r.encode_s16(1, clampi(mv.x, -32000, 32000))
		r.encode_s16(3, clampi(mv.y, -32000, 32000))
		_play_send(r)
	if play and not photo_on:
		_mouse_back()
		_play_cursor()
		_bind_taps()
		_order_update()
		_subs_update()
	if play and not photo_on and photo_again > 0 and Time.get_ticks_msec() - photo_sent_t > 300:
		_photo_tell()                                      # (left: said again, a lost packet would leave the game paused)
		photo_again -= 1
	if host_btn:
		host_btn.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not photo_busy and not boot_hold
		if versus_btn:
			versus_btn.visible = host_btn.visible
	if hud:
		_hud_update()
	_menu_place()                                     # (after the screen's own news: its black sides come and go with it)
	_puffs_update()
	_anims_update()
	if fps_label != null:
		fps_label.text = "%d fps" % Engine.get_frames_per_second()
	_oldschool_palette()
	var pk := PackedByteArray()
	while udp.get_available_packet_count() > 0:
		var q := udp.get_packet()
		if q.size() == 4 + 128 * 128 and q.slice(0, 4).get_string_from_ascii() == "VEGM":
			_live_vegetation(q.slice(4))
		elif q.size() >= 8 and q.slice(0, 4).get_string_from_ascii() == "SCOR":
			_live_scorch(q.slice(4))
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "DRAW" and q.size() == 6 + (q.decode_u16(4) + 7) / 8:
			live_drawn = q.slice(6)
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "SLEN" and q.size() == 6 + 28 * q.decode_u16(4):
			for k in q.decode_u16(4):
				var o := 6 + 28 * k
				live_sizes[q.decode_s32(o)] = [q.decode_float(o + 4), q.decode_float(o + 8), q.decode_float(o + 12),
						q.decode_float(o + 16), q.decode_float(o + 20), q.decode_float(o + 24)]
		elif q.size() >= 10 and q.slice(0, 4).get_string_from_ascii() == "GAIT" and q.size() == 10 + 128 * q.decode_u16(4):
			if q.decode_float(q.size() - 4) > 1.0:
				live_lod = q.decode_float(q.size() - 4)
			for k in q.decode_u16(4):                       # each soldier's walk as its game record has it: 20 constants
				var o := 6 + 128 * k                        # (suit_gait.gd setup), knee side, flat feet, then what the
				live_gaits[q.decode_s32(o)] = [q.slice(o + 8, o + 88).to_float32_array(), q.decode_s8(o + 4),   # game's AI
						q[o + 5] != 0, q.decode_float(o + 88), q.decode_float(o + 92), int(q[o + 6]),   # sets: height, lean, stance,
						q.slice(o + 96, o + 120).to_float32_array(),                             # each arm's aim, the height
						Vector2(q.decode_float(o + 120), q.decode_float(o + 124))]                # and lean it stood with
				if guest_win and gait_drawn:
					live_gaits_t[q.decode_s32(o)] = _ticks()
			live_gaits_new = true
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "ARMS" and q.size() == 6 + 5 * q.decode_u16(4):
			for k in q.decode_u16(4):
				_live_arms(q.decode_s32(6 + 5 * k), q[10 + 5 * k])
		elif q.size() >= 22 and q.slice(0, 4).get_string_from_ascii() == "ORDS":
			_order_status(q)                                # the squad and who can be attacked (live_bridge.py, orders.py)
		elif q.size() == 8 and q.slice(0, 4).get_string_from_ascii() == "ORDR":
			_order_result(q)
		elif q.size() >= 39 and q.slice(0, 4).get_string_from_ascii() == "MAPV":
			_map_status(q)                                  # the game's map in the HUD, for the orders given on it
		elif q.size() >= 13 and q.slice(0, 4).get_string_from_ascii() == "SUBT":
			_subs_packet(q)                                 # a squadmate speaks (live_bridge.py, subtitles.py)
		elif q.size() == 5 and q.slice(0, 4).get_string_from_ascii() == "PHOT":
			photo_state = q[4]                              # the photo mode's pause, as the bridge has it (_photo_update)
		elif q.size() >= 5 and q.slice(0, 4).get_string_from_ascii() == "TREC":
			_clip_news(q)                                   # the clip key's answer (live_bridge.py clip_tell)
		elif q.size() == 5 and q.slice(0, 4).get_string_from_ascii() == "NCLP":
			_note(NOCLIP_NEWS.get(q[4], "Noclip"))          # the launcher's Cheats: the bridge's noclip (live/noclip.py NEWS)
		elif q.size() == 5 and q.slice(0, 4).get_string_from_ascii() == "IRVW":
			_ir_set(q[4] == 1)                              # the game's infrared view (key I)
		elif q.size() >= 5 and q.slice(0, 4).get_string_from_ascii() == "SUBV":
			sub_last = _ticks()
			_sub_views(q)
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "FX29" and q.size() == 6 + 5 * q.decode_u16(4):
			fx29.clear()                                    # the 6/29 that are not a shot's dust (live_bridge.py)
			for k in q.decode_u16(4):
				fx29[q.decode_s32(6 + 5 * k)] = q[10 + 5 * k]
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "BOLT" and q.size() == 6 + 25 * mini(q.decode_u16(4), 2000):
			_live_bolts(q)                                  # the SIR's lightning (live_bridge.py eclairs)
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "ANIM" and q.size() == 6 + 5 * q.decode_u16(4):
			anim_frames.clear()                             # the animated effects' frames in the game (live_bridge.py animations)
			for k in q.decode_u16(4):
				anim_frames[q.decode_s32(6 + 5 * k)] = q[10 + 5 * k]
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "PART" and q.size() == 6 + 14 * q.decode_u16(4):
			_live_parts(q)                                  # the shots' dust, particle by particle (live_bridge.py poussieres)
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "DEBR" and q.size() == 6 + 22 * q.decode_u16(4):
			_live_debr(q)                                   # a blown-up building's pieces (live_bridge.py debris)
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "BEAM" and q.size() == 6 + 29 * q.decode_u16(4):
			beams.clear()                                   # the game's beams, their two ends (live_bridge.py rayons)
			beam_mode = true
			for k in q.decode_u16(4):
				var o := 6 + 29 * k
				beams[q.decode_s32(o)] = [Vector3(q.decode_float(o + 4), q.decode_float(o + 12), q.decode_float(o + 8)),
						Vector3(q.decode_float(o + 16), q.decode_float(o + 24), q.decode_float(o + 20)), q[o + 28]]
				_beam_flash_note(q.decode_s32(o))
		elif q.size() >= 6 and q.slice(0, 4).get_string_from_ascii() == "BEAX" and q.size() == 6 + 29 * q.decode_u16(4):
			_beam_missed(q)                                 # (co-op guest: the beams between two of his views)
		elif q.size() >= 5 and q.slice(0, 4).get_string_from_ascii() == "SMKC" and _smoke_packet_ok(q):
			_live_smoke(q)                                  # smoke grenades' clouds (live_bridge.py, fumees)
		elif q.size() == 9 and q.slice(0, 4).get_string_from_ascii() == "DEMO":
			if demo_bench != null:
				demo_bench.packet(q.decode_u8(4), q.decode_u32(5))   # the game records / plays a demo (demo_bench.gd)
			if q.decode_u8(4) == 1 and not preview_done and OS.get_environment("TN_DEMO") == "rec":
				preview_done = true                         # (a demo recorded: its picture where the launcher collects it)
				_preview_later(OS.get_environment("TN_DEMO_LOOK").get_base_dir())
		elif q.size() == 17 and q.slice(0, 4).get_string_from_ascii() == "TAPE":
			_tape_note(q.decode_float(4), q.decode_u8(12) != 0, q.decode_float(13))   # (_menu_is_game3d)
			if bench_film:                                  # the film benchmark: it runs (no more 'TGO'), its second
				if q.decode_u8(12) == 0:
					film_going = true
					fly_off = maxf(fly_off, q.decode_float(4) - Time.get_ticks_msec() / 1000.0)
				if demo_bench != null:
					demo_bench.tape(q.decode_float(4), q.decode_float(8), q.decode_u8(12) != 0)
			if demo_player != null:                         # a demo's film: where it is (demo_player.gd)
				demo_player.status(q.decode_float(4), q.decode_float(8), q.decode_u8(12) != 0, q.decode_float(13))
		elif q.size() == 16 and q.slice(0, 4).get_string_from_ascii() == "WTHR":
			_live_weather(q)                                # snow / rain (live_bridge.py, meteo)
		elif q.size() > 6 and q.slice(0, 4).get_string_from_ascii() == "TEXL":
			_live_tiles(q)                                  # the ground tiles as the game holds them (its snow)
		elif q.size() == 20 and q.slice(0, 4).get_string_from_ascii() == "GTIM":
			gt_c = q.decode_u32(4)                          # the game's picture the state that follows is read in, when the
			gt_t = q.decode_double(8) * 1000.0              # bridge first saw it, the game's own clock (live_bridge.py)
			gt_clock = q.decode_u32(16)
		elif q.size() == 6 and q.slice(0, 4).get_string_from_ascii() == "HPIT":
			if look_dn != null:
				look_dn.head_is(q.decode_s16(4))            # the game's head pitch (look_down.gd)
		elif q.size() >= 5 and q.slice(0, 4).get_string_from_ascii() == "KAPL":
			if uplink_menu != null and uplink_menu.has_method("keys_applied"):   # the game's keys applied now, or not
				uplink_menu.keys_applied(q[4] == 1, q.slice(5).get_string_from_utf8())   # (live/tnp_keys.py)
		elif q.size() == 8 and q.slice(0, 4).get_string_from_ascii() == "HLDN":
			if look_dn != null and guest_win:
				look_dn.host_extra(q.decode_float(4))       # (co-op guest watching: the host's look past the limit)
		elif q.size() == 8 and q.slice(0, 4).get_string_from_ascii() == "HAZE":
			_haze_fog(q.decode_float(4))                   # the haze the game draws with (live_bridge.py, hazing.py)
		elif (q.size() == 12 or q.size() == 16) and q.slice(0, 4).get_string_from_ascii() == "WAYP":
			if q.size() == 16:                              # the game's angle word (12 bytes: an older bridge, none)
				_waypoint_word(q.decode_u32(12) & 0xFFFF)
			_live_waypoint(Vector2(q.decode_float(4), q.decode_float(8)))
		elif q.size() >= 13 and q.slice(0, 4).get_string_from_ascii() == "GNAV":
			_mate_nav(q)                                    # co-op: the guest's map marker (coop_guest.py host_marker)
		elif q.size() >= 12 and q.slice(0, 4).get_string_from_ascii() == "GTSK":
			if coop_task_box == null:                       # co-op: the guest's specialist task (live/coop_task.py)
				coop_task_box = load("res://scripts/coop_task.gd").new()
				coop_task_box.host = true
				add_child(coop_task_box)
			coop_task_box.feed(q, 4)
		elif q.size() == 8 and q.slice(0, 4).get_string_from_ascii() == "GFAC":
			var fa := Vector2i(q.decode_s16(4), q.decode_s16(6))   # co-op: where the guest's face is on our screen
			guest_face_t = _ticks()
			if fa != guest_face_at:
				guest_face_at = fa
				if mate_view != null:
					mate_view.queue_redraw()
		elif q.size() >= 12 and q.slice(0, 4).get_string_from_ascii() == "SKYO":
			_sky_live(q, _ticks())
		elif q.size() == 16 and q.slice(0, 4).get_string_from_ascii() == "SKYP":
			sky_view = Vector3(q.decode_float(4), q.decode_float(8), q.decode_float(12))   # (_sky_items_place)
		else:
			pk = q
	if pk.size() < 24:
		_live_smooth()
		return
	var h := pk.decode_float(12)
	if guest_win and _coop_feel() != null:
		coop_feel.view_in(pk)                         # (co-op guest: the view's stamp, coop_feel.gd)
	if guest_win and _coop_predict() != null:
		coop_predict.view_in(pk)                      # (co-op guest, TN_COOP_PREDICT: his own suit ahead, coop_predict.gd)
	if not guest_win and _own_look() != null:
		own_look.view_in(pk, atan2(-cos(h), -sin(h)), pk.decode_float(16))   # (the host, solo: his look at once, own_look.gd)
	_state_clock(_ticks())                            # (TN_SMOOTH=2: this state's own time)
	# game heading 0 = +x, then towards +y (Godot +z)
	_cam_target(Vector3(pk.decode_float(0), pk.decode_float(8), pk.decode_float(4)), atan2(-cos(h), -sin(h)), pk.decode_float(16))
	if play:                                        # (the game's view left its rest with nothing sent: logged, view_drift.gd)
		view_drift.view(cam_to[0], cam_to[1], cam_to[2], pk.decode_s32(28) if pk.size() >= 32 else -1, _drift_scripted(),
				"guest" if guest_win else "host/solo", _ticks())
	if photo_on:                                    # (the photo mode's camera is its own: the game's field is kept
		photo_game_fov = pk.decode_float(20)        # for the way back)
	else:
		camera.keep_aspect = Camera3D.KEEP_WIDTH    # the game gives its horizontal field of view
		camera.fov = _guest_fov(pk.decode_float(20))   # (a co-op guest: his own helmet zoom, coop_info.gd)
	_live_smooth()
	if not photo_on and (hud or hud_win.size.y > 0):  # coop guest: its cockpit's window (coop_hud.gd)
		_hud_camera(camera.fov)
	live_seen += 1
	if play and OS.has_environment("TN_PLAYTEST") and (live_seen == 100 or live_seen == 220):
		var ev := InputEventKey.new()          # tests: Forward held for 120 frames, as if typed in the window
		ev.physical_keycode = KEY_W
		ev.pressed = live_seen == 100
		Input.parse_input_event(ev)
	if pk.size() >= 32 and not current.is_empty() and game_fade < 0.7:
		pass                                            # (the game fading out: its scene kept as it was; it empties
		# its entities once black, so a third of the way is soon enough, and a short dim (a flash) stops nothing)
	elif pk.size() >= 32 and not current.is_empty():
		_live_units(pk)
		_shards_prune(_ticks())                         # (a lost closing 'DEBR': shard_seen)
		_own_body_capture()                             # (an eased camera: his own body with it)
		_smooth_capture()
		if guest_win and _coop_motion() != null:
			coop_motion.capture()                       # (co-op guest: his shots eased with his view, coop_motion.gd)
		_pose_flush_all()
		live_units_seen += 1
	if live_shot != "" and live_seen == live_shot_frame:
		_screenshot(live_shot)


# The player's waypoint (a click on the cockpit's map; live_bridge.py 'WAYP', x = 0: none). The game draws it in its
# own 3D, which this view replaces: a purple wire pyramid turning on itself, its middle 1 above the ground (apex 1
# up, three base points 0.5 down and 1 around: its drawobj.c), seen through the hills, and next to it its distance
# in the game's metres (6 to a unit). Lines and letters keep their size on the screen whatever the distance, as the
# game's do (a line: about a pixel of its 848 x 400 picture; waypoint.gdshader). The HUD's side views show the
# pyramid too, without the distance (letters that size are too small there).
const WAYPOINT_COLOUR := 0x9C                    # its colour in the game's palette
const WAYPOINT_POINTS := [Vector3(0, 1, 0), Vector3(-1, -0.5, 0), Vector3(0.5, -0.5, 0.855), Vector3(0.5, -0.5, -0.855)]
# its turn: the game's own angle word (sent by the bridge), heading as the units' (-word turns about up; these points
# stand 90 degrees off the game's model axes), followed between packets at its last rate. Without it (an older
# bridge): about the game's rate, 1/256 of a turn with each 3D view it draws (~64 a second; twice that with a camera
# panel open), the same way
const WAYPOINT_TURN := 0.25                      # turns a second (an approximation: see above)
var wp_word := -1.0                              # its last angle word (-1: none came), the time it came, its rate
var wp_t := 0.0
var wp_rate := 0.0
const WAYPOINT_LINE := 1.25                      # its lines' width, in rows of the game's picture
const WAYPOINT_TEXT := 9.5                       # its letters' size, the same (capitals 7 rows high)
var waypoint: Node3D
var waypoint_at := Vector2.ZERO
var live_me := -1                                # the player's entity (live): the waypoint's distance is from his suit


func _live_waypoint(at: Vector2) -> void:
	waypoint_at = at
	if at.x == 0.0 or current.is_empty():
		if waypoint != null:
			waypoint.visible = false
		return
	if waypoint == null:
		waypoint = _waypoint_new()
	var col: Color = hud_pal_img.get_pixel(WAYPOINT_COLOUR, 0) if hud_pal_img != null and hud_version > 0 else (
			pal[WAYPOINT_COLOUR] if pal.size() > WAYPOINT_COLOUR else Color(0.47, 0.0, 0.72))
	_waypoint_put(waypoint, at, HOST_MARK if guest_win or _coop_marks() else col)   # (co-op: the host's, in his colour)
	_waypoint_update(0.0)


# Co-op: a map marker for each player. The host's is the game's own (above). The guest's is Uplink's: his window
# asks the host's bridge for it (coop_hud.gd map_click), which says it back to both windows. Each window draws the
# other player's and its own in the 3D as the game's pyramid, in the co-op HUD's colours (the host's orange, the
# guest's light blue), and the host's window draws the guest's over the game's maps: 'GNAV' tells where they are on
# its screen and what they show. It also draws the host's own again where the game drew it on its maps, in orange
# over the game's purple (not with TN_HUD_COLOURS=0: the game's colour, in the 3D too). Solo: the game's colours.
const HOST_MARK := Color8(255, 165, 40)          # (coop_hud.gd ENERGY_LIT, ARMOUR_LIT)
const MATE_MARK := Color8(135, 200, 255)
var mate_wp: Node3D                              # the guest's marker in the 3D
var mate_wp_at := Vector2.ZERO
var mate_maps := []                              # host: [the map on the game's screen, its corner in the world, a column's
# and a row's length, where the game draws its own marker on it (x < 0: nowhere), as one pixel]
var mate_news := -100000                         # host: when the bridge last said it
var mate_view: Control
# host: the guest's Steam avatar (coop_net.gd, the largest that came), drawn smooth over the game's 21 x 27 portrait of
# him where the bridge finds it on our screen ('GFAC', coop_guest.py face_on_screen; -1: not shown)
var guest_face_tex: ImageTexture
var guest_face_at := Vector2i(-1, -1)
var guest_face_t := -100000


func set_guest_face(img: Image) -> void:
	if img == null or img.is_empty() or (guest_face_tex != null and guest_face_tex.get_width() >= img.get_width()):
		return
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	guest_face_tex = ImageTexture.create_from_image(img)
	if mate_view != null:
		mate_view.queue_redraw()


# host: the guest gone (coop_net.gd): his face forgotten, the next guest's taken whatever its size
func clear_guest_face() -> void:
	guest_face_tex = null
	if mate_view != null:
		mate_view.queue_redraw()


# the guest's marker put at a place of the world (x = 0: none)
func mate_marker(at: Vector2) -> void:
	mate_wp_at = at
	if at.x == 0.0 or current.is_empty():
		if mate_wp != null:
			mate_wp.visible = false
		return
	if mate_wp == null:
		mate_wp = _waypoint_new()
	_waypoint_put(mate_wp, at, MATE_MARK)
	_waypoint_update(0.0)


# host: the bridge's 'GNAV'
func _mate_nav(q: PackedByteArray) -> void:
	mate_news = _ticks()
	var at := Vector2(q.decode_float(4), q.decode_float(8))
	if at != mate_wp_at:
		mate_marker(at)
	mate_maps = []
	for i in mini(q[12], (q.size() - 13) / 29):
		var o := 13 + 29 * i
		mate_maps.append([Rect2(q.decode_s16(o), q.decode_s16(o + 2), q.decode_s16(o + 4) - q.decode_s16(o), q.decode_s16(o + 6) - q.decode_s16(o + 2)),
				Vector2(q.decode_float(o + 8), q.decode_float(o + 12)), Vector2(maxf(q.decode_float(o + 16), 0.0001), maxf(q.decode_float(o + 20), 0.0001)),
				Vector2(q.decode_s16(o + 24), q.decode_s16(o + 26)), q[o + 28] != 0])
	if mate_view == null:
		var ml := CanvasLayer.new()
		ml.layer = 3                                       # over the game's HUD, under the subtitles, the wheel and its screens
		add_child(ml)
		mate_view = Control.new()
		mate_view.set_anchors_preset(Control.PRESET_FULL_RECT)
		mate_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mate_view.draw.connect(_mate_draw)
		mate_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # (the guest's face)
		ml.add_child(mate_view)
	mate_view.queue_redraw()


# host, co-op with Uplink's HUD colours: his own marker is orange
func _coop_marks() -> bool:
	return hud_colours and not guest_win and _ticks() - mate_news < 2000


# host: on the game's maps, his own marker again in orange on the game's purple one (the game's mark: 3 pixels
# across, 3 rows down; one pixel at its zoom levels 0 to 3), and the guest's marker in his colour (always the small
# cross) where each map shows that place
func _mate_draw() -> void:
	if menu_mode or _photo_hides() or _ticks() - mate_news > 2000:
		return
	var k := get_viewport().get_visible_rect().size / Vector2(320.0, 400.0)
	if guest_face_tex != null and guest_face_at.x >= 0 and _ticks() - guest_face_t < 2000:
		var r := Rect2(Vector2(guest_face_at) * k, Vector2(21, 27) * k)
		var sz := Vector2(guest_face_tex.get_size())        # (cut to the portrait's shape: its band a little above
		var h := minf(sz.y, sz.x * r.size.y / r.size.x)     # the middle, as coop_net.gd cuts the game's)
		mate_view.draw_texture_rect_region(guest_face_tex, r, Rect2(0.0, (sz.y - h) * 0.4, sz.x, h))
	for m in mate_maps:
		var box: Rect2 = m[0]
		var own: Vector2 = m[3]
		if hud_colours and own.x >= 0.0:
			if m[4]:
				mate_view.draw_rect(Rect2(own * k, k), HOST_MARK)
			else:
				mate_view.draw_rect(Rect2((own + Vector2(-1, 0)) * k, Vector2(3, 1) * k).intersection(Rect2(box.position * k, box.size * k)), HOST_MARK)
				mate_view.draw_rect(Rect2((own + Vector2(0, -1)) * k, Vector2(1, 3) * k).intersection(Rect2(box.position * k, box.size * k)), HOST_MARK)
		if mate_wp_at.x == 0.0:
			continue
		var p: Vector2 = box.position + ((mate_wp_at - (m[1] as Vector2)) / (m[2] as Vector2)).floor()
		if not box.grow(-1.0).has_point(p):
			continue
		mate_view.draw_rect(Rect2((p + Vector2(-1, 0)) * k, Vector2(3, 1) * k), MATE_MARK)
		mate_view.draw_rect(Rect2((p + Vector2(0, -1)) * k, Vector2(1, 3) * k), MATE_MARK)


func _waypoint_put(n: Node3D, at: Vector2, col: Color) -> void:
	(n.get_meta("mat") as ShaderMaterial).set_shader_parameter("colour", col)
	(n.get_node("label") as Label3D).modulate = col
	(n.get_node("label") as Label3D).outline_modulate = col
	n.position = Vector3(at.x, TNData.height_at(current["map"], at.x, at.y) + 1.0, at.y)
	n.visible = not _photo_hides()


func _waypoint_new() -> Node3D:
	var n := Node3D.new()
	var wm := ShaderMaterial.new()
	wm.shader = WAYPOINT
	wm.render_priority = 10
	var rod := CylinderMesh.new()               # one for all its lines: 1 long, 1 thick (the shader sizes it)
	rod.top_radius = 1.0
	rod.bottom_radius = 1.0
	rod.height = 1.0
	rod.radial_segments = 6
	rod.rings = 0
	var spin := Node3D.new()
	spin.name = "spin"
	n.add_child(spin)
	for e in [[0, 1], [0, 2], [0, 3], [1, 2], [2, 3], [3, 1]]:
		var a: Vector3 = WAYPOINT_POINTS[e[0]]
		var b: Vector3 = WAYPOINT_POINTS[e[1]]
		var up := (b - a).normalized()
		var side := up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
		var mi := MeshInstance3D.new()
		mi.mesh = rod
		mi.material_override = wm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = (a + b) * 0.5
		mi.basis = Basis(side, up * (b - a).length(), side.cross(up))
		mi.extra_cull_margin = 2.0                  # (thicker than its mesh when seen from far)
		spin.add_child(mi)
	var l := Label3D.new()
	l.name = "label"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.no_depth_test = true
	l.shaded = false
	l.render_priority = 11
	l.outline_size = 5                          # (thick strokes, as the game's small letters)
	l.font_size = 48
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.layers = SUB_HIDE_LAYER                   # (the main view only)
	n.add_child(l)
	n.set_meta("mat", wm)
	add_child(n)
	return n


func _waypoint_word(w: int) -> void:
	var now := _ticks_usec() / 1e6
	var dt := now - wp_t
	if wp_word < 0.0 or dt > 0.5:
		wp_rate = 0.0                                   # (the first, or after a gap: no rate from stale data)
	elif dt > 0.0:
		wp_rate = fposmod(float(w) - wp_word, 65536.0) / dt
	wp_word = float(w)
	wp_t = now


func _waypoint_update(delta: float) -> void:
	if mate_wp != null and mate_wp.visible:
		if not guest_win and _ticks() - mate_news > 2000:   # (host: the bridge no longer says it)
			mate_marker(Vector2.ZERO)
		else:
			_waypoint_turn(mate_wp, mate_wp_at, delta)
	if mate_view != null and mate_view.visible != (_ticks() - mate_news < 2000):
		mate_view.visible = not mate_view.visible          # (host: co-op over, nothing more over the game's maps)
	if waypoint != null and waypoint.visible:
		_waypoint_turn(waypoint, waypoint_at, delta)


func _waypoint_turn(n: Node3D, at: Vector2, delta: float) -> void:
	var spin := n.get_node("spin") as Node3D
	if wp_word >= 0.0:
		var wd := wp_word + wp_rate * minf(_ticks_usec() / 1e6 - wp_t, 0.25)
		spin.rotation.y = fposmod(-wd / 65536.0 * TAU - PI / 2.0, TAU)
	else:
		spin.rotation.y = fposmod(spin.rotation.y - TAU * WAYPOINT_TURN * delta, TAU)
	var vs := get_viewport().get_visible_rect().size
	(n.get_meta("mat") as ShaderMaterial).set_shader_parameter("width", WAYPOINT_LINE * vs.y / 400.0)
	# the letters: what a window pixel is worth one unit away (the field of view is the game's horizontal one, zoom
	# included)
	var px := 2.0 * tan(deg_to_rad(camera.fov) * 0.5) / vs.x
	var l := n.get_node("label") as Label3D
	l.pixel_size = WAYPOINT_TEXT * vs.y / 400.0 * px / l.font_size
	# the game writes it 15 columns right of the pyramid's middle and from 3 rows above it (of its 848 x 400 picture)
	l.offset = Vector2(15.0 * vs.x / 848.0, 3.0 * vs.y / 400.0) * px / l.pixel_size
	# from the player's suit, as the game measures it (the eye stands a little ahead of the suit: from the camera it
	# read a metre short)
	var from := Vector2(camera.position.x, camera.position.z)
	var me: Array = live_ents.get(live_me, [])
	if me.size() >= 5:
		from = Vector2(me[3], me[4])
	l.text = "%d M" % int(6.0 * (from - at).length())


# Game entities after the camera: count, player index, then 32 bytes each: index, class, type, active (int32),
# x, y, z (game units), heading (radians). The mission file's entities are a run of the game's table (in the same
# order, after the player): found once by their class / type, then moved, turned, hidden when gone. A destroyed
# entity's slot is reused (shots, sparks), so the run is the best match, not a perfect one.
# After them: the soldiers' joints, the articulated parts, then the entity the view is seen from: the player, or his
# drone while he looks through it (its view swapped with the HUD's: "DRONE VIEW").
# an effect's node can be freed by another path (an animation that ended, a node replaced by another kind) while
# its dictionary still holds it: dropped here before anything touches it
func _drop_freed(d: Dictionary) -> void:
	for idx in d.keys():
		if not is_instance_valid(d[idx]):
			d.erase(idx)


func _live_units(pk: PackedByteArray) -> void:
	var n := pk.decode_s32(24)
	var player := pk.decode_s32(28)
	live_me = player
	var body := player                                 # whose body the view hides: the one it is seen from
	var tail := 32 + 32 * n
	if pk.size() >= tail + 4:
		tail += 4 + 200 * pk.decode_s32(tail)
		if pk.size() >= tail + 4:
			tail += 4 + 8 * pk.decode_s32(tail)
			if pk.size() >= tail + 4:
				body = pk.decode_s32(tail)
				if pk.size() >= tail + 8:
					_live_alarm(pk.decode_s32(tail + 4) != 0)   # (after the body: the alarm, newer bridges)
				live_refs.clear()
				if pk.size() >= tail + 12:                # (then the suits' limb reference vectors: _pose_apply)
					var o := tail + 12
					for k in pk.decode_s32(tail + 8):
						if o + 68 > pk.size():
							break
						var rv := [pk.decode_float(o + 4)]
						for c in 5:
							rv.append(Vector3(pk.decode_float(o + 8 + 12 * c), pk.decode_float(o + 12 + 12 * c), pk.decode_float(o + 16 + 12 * c)))
						live_refs[pk.decode_s32(o)] = rv
						o += 68
	# the view's own body hides (coop: the guest's window changes suit, or watched the host's until it had one: the
	# old body shows again). A teammate is one of the mission's units (live_nodes, placed once live_off is found),
	# not only an extra: looked for again each time, else the guest saw his own suit around his eyes
	body = _coop_body_guard(body)
	var pn: Node3D = _live_node(body) if body >= 0 else null
	if body != live_player or pn != live_player_node:
		var was: Node3D = _player_node()
		# (the old body made after the view first named it, as an extra below: its node was never kept here, and the
		# host's suit, watched through until the guest had his own, stayed hidden as "his own body" for the whole
		# mission: the real sessions of 2026-11-18)
		if (was == null or not is_instance_valid(was)) and live_player >= 0:
			was = _live_node(live_player)
		if was != null and is_instance_valid(was) and was != pn:
			was.remove_meta("player_body")
			_sub_hide(was, false, PLAYER_LAYER)
			was.remove_meta("player_body")
		if pn != null:
			_sub_hide(pn, true, PLAYER_LAYER)
		live_player = body
		live_player_node = pn
		if pn != null:                                 # (its height eased as another unit's: no longer, _gait_place)
			for k in ["ez_s", "sm", "sm_done"]:
				if pn.has_meta(k):
					pn.remove_meta(k)
	# the entities, 32 bytes each (index, class, type, active, x, y, z, heading), read in one go as whole numbers and
	# as decimals. The shots and effects (classes 5 and 6: in a fight, thousands of dust particles) are not put in the
	# table, where nothing looks for them: their places in the packet are kept, in its order (fx_at), for _live_fx
	var ents := {}
	live_ents = ents
	var ne := clampi(mini(n, (pk.size() - 32) / 32), 0, 1 << 20)
	var eblock := pk.slice(32, 32 + 32 * ne)
	var ei := eblock.to_int32_array()
	var ef := eblock.to_float32_array()
	var fx_at := PackedInt32Array()
	if fx_shots != null:
		fx_shots.ents = {}
	for k in ne:
		var o := 8 * k
		var cls := ei[o + 1]
		if cls == 5 or cls == 6:
			fx_at.append(o)
			# (the extras that follow the shots, fx_shots.gd: the shots and the game's animated effects, not the dust)
			if fx_shots != null and ei[o + 3] != 0 and (cls == 5 or not FX_NOT_FOLLOWED.has(ei[o + 2])):
				fx_shots.ents[ei[o]] = [cls, ei[o + 2], ei[o + 3], ef[o + 4], ef[o + 5], ef[o + 6], ef[o + 7]]
		else:
			ents[ei[o]] = [cls, ei[o + 2], ei[o + 3], ef[o + 4], ef[o + 5], ef[o + 6], ef[o + 7]]
	var joints := {}                                   # game index -> 16 joints (after the entities)
	var feet := {}                                     # game index -> height of its lowest foot
	var jo := 32 + 32 * n
	if pk.size() >= jo + 4:
		var nj := pk.decode_s32(jo)
		jo += 4
		for k in nj:
			if jo + 200 > pk.size():
				break
			var jp: Array[Vector3] = []
			for q in 16:
				jp.append(Vector3(pk.decode_float(jo + 8 + 12 * q), pk.decode_float(jo + 12 + 12 * q), pk.decode_float(jo + 16 + 12 * q)))
			joints[pk.decode_s32(jo)] = jp
			feet[pk.decode_s32(jo)] = pk.decode_float(jo + 4)
			jo += 200
		if pk.size() >= jo + 4:
			_live_arts(pk, jo)
	var mis: Array = current["mission"]["entities"]
	if live_off < 0 and not mis.is_empty():         # (the start-up flat map has none: searched once a mission loads)
		var best_n := 0
		for off in 64:
			var hits := 0
			for k in mis.size():
				var e = ents.get(off + k)
				if e != null and e[0] == mis[k]["cls"] and e[1] == mis[k]["sub"]:
					hits += 1
			if hits > best_n:
				best_n = hits
				live_off = off
		if best_n < mini(3, mis.size()):
			live_off = -1                               # not found yet: units still drawn where the file puts them
			# (a few survivors in place pin it: late in a mission most of the file's units are dead and their slots
			# reused, and the run is still at the same index)
		else:
			print("live: mission entities at game index ", live_off, " (", best_n, " / ", mis.size(), " in place)")
	var m: Dictionary = current["map"]
	var revived := 0
	if live_off >= 0:
		for k in live_nodes.size():
			var e = ents.get(live_off + k)
			if e != null and (e[0] != mis[k]["cls"] or e[1] != mis[k]["sub"]):
				e = null                                # its slot holds something else now: it was destroyed
			var node: Node3D = live_nodes[k]
			if node.has_meta("corpse"):
				if e == null or e[2] == 0:
					continue
				node.remove_meta("corpse")              # active again in its own slot: the mission was restarted
				node.set_meta("alive", false)           # (killed units stayed hidden after "Retry the mission")
				revived += 1
			if e == null and node.get_meta("alive", false) and (node.has_meta("soldier") or node.has_meta("mech")):
				_make_corpse(node, m)                    # killed, and its slot already reused
				continue
			_live_place(node, e, m)
			if e != null and e[2] != 0:
				node.set_meta("alive", true)
	if revived >= 2:
		_own_piles_clear()                          # (a restart: the game's piles went, Uplink's own go too)
	for d in [live_fx, live_piles, live_extra]:
		_drop_freed(d)
		for idx in d:
			d[idx].visible = false
	for idx in live_extra.keys():                   # a soldier set up in play whose slot went straight to a shot or an
		var xn: Node3D = live_extra[idx]            # effect (freed and taken again between two packets): killed
		if not ents.has(idx) and xn.has_meta("soldier") and not xn.has_meta("corpse"):
			_make_corpse(xn, m)
			live_extra.erase(idx)
	puff_units.clear()
	if ents.has(player):                             # the player's own jetpack only: around the other soldiers the
		var u = ents[player]                         # weapons' dust settles at their feet too (thousands of 6/29 in a
		puff_units.append(Vector3(u[3], u[5], u[4]))  # fight), which made puffs fill the screen; the game shows none
	_pulsar_trails(ei, ef, fx_at)
	_beam_flashes()
	var fx_any := false
	var no_clouds := smoke_clouds.is_empty()
	var no_29 := fx29.is_empty()
	for en in ne:                                       # (in the packet's order, shots, effects and units together)
		var o := 8 * en
		var idx := ei[o]
		var ecls := ei[o + 1]
		if ecls == 5 or ecls == 6:
			if ei[o + 3] == 0:
				continue
			if not fx_any:
				fx_any = true
				if live_shot != "" and OS.has_environment("TN_FXSHOT") and live_shot_frame > live_seen + 20:
					live_shot_frame = live_seen + 20       # tests: capture as soon as a shot flies
			if ecls == 6 and ei[o + 2] == 29:
				# a shot's dust, by far the most of them: _live_fx has nothing to do for one that is no smoke cloud, no
				# smoke of a tree or jetpack (fx29), not under the player (_live_puff), when the bridge sends the
				# particles themselves (part_mode); the same tests as there, without building its entry
				if not no_clouds and smoke_clouds.has(idx):
					continue
				var k29: int = 7 if no_29 else int(fx29.get(idx, 7))
				if k29 == 8:
					continue
				if k29 != 9 and part_mode:
					var under := false
					var fxy := Vector2(ef[o + 4], ef[o + 5])
					for u in puff_units:
						if Vector2(u.x, u.z).distance_to(fxy) < 0.25:
							under = true
							break
					if not under:
						continue
			_live_fx(idx, [ecls, ei[o + 2], ei[o + 3], ef[o + 4], ef[o + 5], ef[o + 6], ef[o + 7]])
			continue
		var e = ents[idx]
		var k: int = idx - live_off
		var mine: bool = live_off >= 0 and k >= 0 and k < mis.size() and e[0] == mis[k]["cls"] and e[1] == mis[k]["sub"]
		if mine or e[0] > 4:
			continue                                    # units, vehicles, probes, buildings set up in play (turrets),
		# and decor: when a tree or bush is hit, the game empties its vegetation cell and makes every plant of the
		# cell a decor entity, intact (drawn like the plant); hit once, its picture is its burnt stump (the bridge:
		# bit 1 of active), a destroyed one leaves the table, its ground burnt. (A mission's own plants keep the
		# state of the file: the only ones, MISS13's, start burnt and the game never puts one back)
		var ct := Vector3i(e[0], e[1], (int(e[2]) >> 1) & 1 if e[0] == 0 else 0)
		if live_extra.has(idx) and live_extra[idx].get_meta("ct") != ct:
			var old: Node3D = live_extra[idx]           # slot reused by another unit
			if old.has_meta("soldier") or old.has_meta("mech"):
				_make_corpse(old, m)                    # the soldier that was there died: its body stays
			else:
				if old == live_player_node:
					live_player_node = null
				old.queue_free()
			live_extra.erase(idx)
		if not live_extra.has(idx) and e[2] != 0:
			live_extra[idx] = _add_object(m, e[0], e[1], e[3], e[4], e[6], "", false, 0.0, 0, 0.0, ct.z)
			live_extra[idx].set_meta("ct", ct)
			if idx == body:
				_sub_hide(live_extra[idx], true, PLAYER_LAYER)
				live_player_node = live_extra[idx]
		if live_extra.has(idx):
			_live_place(live_extra[idx], e, m)
	_own_piles(ei, ef, fx_at)
	if draw_distance and not live_drawn.is_empty() and not free_look and not photo_on:
		# as in the game (its distances per type, see the bridge's DRAW): hidden, not freed (a suit keeps its steps)
		var all_idx: Array = ents.keys()
		for o in fx_at:
			all_idx.append(ei[o])
		for idx in all_idx:
			if idx >> 3 >= live_drawn.size() or live_drawn[idx >> 3] & (1 << (idx & 7)) or idx == body:
				continue
			for hid in [_live_node(idx), live_fx.get(idx), live_piles.get(idx)]:
				if hid != null and is_instance_valid(hid):
					hid.visible = false
	for idx in live_sizes:                             # each soldier's own lengths (the bridge's SLEN): for the game's
		var se = ents.get(idx)                         # poses and for its own steps alike (_gait: the far ones, the
		if se == null or se[0] != 1:                   # player's own body)
			continue
		var sn := _live_node(idx)
		if sn != null and sn.has_meta("soldier") and sn.get_meta("size", []) != live_sizes[idx]:
			_live_size(sn, live_sizes[idx])
	_gaits_apply(ents)
	for idx in joints:                                 # soldiers the game draws: its own animation
		var node: Node3D = live_extra.get(idx)
		if node == null and live_off >= 0 and idx - live_off >= 0 and idx - live_off < live_nodes.size():
			node = live_nodes[idx - live_off]
		if node != null and node.visible and node.has_meta("soldier"):
			var now_ms := _ticks()
			# a pose read half written (_arms_off) is left out: the suit keeps its last one, and with none for
			# GAIT_STALE (a far suit the game no longer animates) walks on its own steps. (Each one put the suit on its own
			# steps for 3 s: one the game drew in all but 2 frames in 760 walked on them most of the time, its feet on
			# the map's ground, strides narrower than the game's, a leg straight on a step)
			# Nor one with a bone too long to draw (_pose_soldier left the suit in its last pose, for as long as they came)
			if not _bones_long(node, joints[idx]) and not _arms_off(joints[idx]) and not _pose_stuck(node, joints[idx], now_ms):
				if now_ms - int(node.get_meta("jt", -100000)) > GAIT_STALE:
					node.set_meta("jt0", now_ms)            # its poses again after a while without (GAIT_BACK; after a
					# shorter gap, GAIT_STALE_MOVING, the game never stopped posing it: back on its pose at once)
				node.set_meta("jt", now_ms)
				_far_note_pose(node, joints[idx], now_ms)   # (a far suit the game draws in a pose of its own keeps it)
				if not _gait_wanted(node, now_ms) and not node.has_meta("photo_pose"):   # (its photo pose: _photo_repose)
					if live_refs.has(idx):
						node.set_meta("refs", live_refs[idx])
						node.set_meta("refs_eased", live_refs[idx])   # (for its eased poses, _unit_smooth)
					_pose_suit(node, joints[idx], false, true)   # (put on its limbs after the easing, _pose_flush_all)
			if not node.has_meta("corpse") and not node.has_meta("gait"):
				node.position.y = feet[idx]              # on its lowest foot (the entity minus GAME_Z left suits
				# ~0.06 above the game's, seen up close)
				node.set_meta("feet_off", feet[idx] - float(node.get_meta("ez", feet[idx])))
		elif node != null and node.visible and node.has_meta("mech") and _mech_game_pose(node, joints[idx]):
			var mp := _mech_knees(node, joints[idx])  # (its knees as drawn: eased from one pose to the next as they are)
			node.position.y = feet[idx]              # on its feet: the walker's entity is 0.23 to 0.39 above them
			# as it walks (a suit's: 0.15), so GAME_Z left it floating
			node.set_meta("feet_off", feet[idx] - float(node.get_meta("ez", feet[idx])))
			node.set_meta("pad_lift", _mech_pad_lift(node, mp, m))
			_pose_mech(node, mp)
			node.set_meta("mech_pose", mp)


# A walker's pads on the ground. The game's far walkers (30 to 45 units away) stand with their toes 5 to 15 cm under its
# ground (the same planar ground as Uplink's, TNData.height_at), some close ones too, and it paints them whole over it
# (its objects over the ground): here the ground hid their pads (QA of 01/12/2026). Each foot is drawn raised (its ankle
# and toe; the shin aimed at the raised ankle, the parts rigid as ever) by as much as its pad's lowest point is under
# the ground right under it, at most MECH_PAD_LIFT; the game's joints are kept as they are (mech_pose). (Its pad's points
# brought up onto the ground instead, one by one, folded a deeply sunk pad: its sole turned up as a black slab.)
const MECH_PAD_LIFT := 0.2


func _mech_pad_lift(node: Node3D, p: Array, m: Dictionary) -> Vector2:
	var out := Vector2.ZERO
	if not node.has_meta("pad_pts"):
		return out
	var pts: Array = node.get_meta("pad_pts")      # [the left foot's points, the right foot's] (_add_mech)
	var xf := node.global_transform
	var f_hips := _facing(p[6], p[7])
	for s in 2:
		var pf := xf * _mech_part_xf(p[2 + s], p[s], f_hips)
		var lift := 0.0
		for q in (pts[s] as PackedVector3Array):
			var w: Vector3 = pf * q
			lift = maxf(lift, TNData.height_at(m, w.x, w.z) - w.y)
		out[s] = minf(lift, MECH_PAD_LIFT)
	return out


# The walker's own steps. The game poses a walker only while it draws it; the rest of the time (behind the host's eye,
# beyond its range, or not drawn since the mission began) it holds its joints in the standing pose (ankles 0.396 apart,
# both under the hips, knees half way), and when it draws it again it starts from that pose, both feet sliding back
# until its first step (0.2 to 0.55 s). Uplink drew that pose on the moving walker: straight, still legs gliding over
# the ground, in every window, each time the host looked away (the co-op guest: 50 to 90 % of a near walker's moving
# time, hidden two-window runs of 20/12/2026; a walker the game never drew: its rest model). Such a pose, on a walker
# that moves, is now taken as none, and after MECH_STALE without one of the game's own the walker takes its own steps,
# measured on the game's walking walkers (MISS22, MISS30, MISS31): a foot planted while the other swings, each step
# as long as the game's at that speed (MECH_LEN; the planted ankle from half a step ahead of the hips to half behind), the swinging foot
# MECH_LIFT up mid-step, the body MECH_BOB higher with the feet side by side; knees from both bones (_mech_knees).
# Its steps start where the game's pose left its feet and it goes back to the game's poses once they have come for
# MECH_BACK, POSE_FADE each way. Stopped, its swinging foot comes down (MECH_SETTLE) and nothing moves.
# ON BY DEFAULT, in every window (the host's, solo, the co-op guest's). This is a decision to put to the owner, not
# the rule for new behaviour (off by default): it mends a fault he reported as a guest ("les mechas, ils glissent"),
# and at those moments the game draws no walker at all, so there is no game picture to keep to. What the game does
# not have: its steps where the game's memory holds the standing pose, and for 0.5 to 0.8 s after the host turns back
# to a walking walker (the game slides both feet back from that pose 0.2 to 0.55 s before its first step: seen in its
# memory). TN_MECH_STEPS=0 restores the old drawing (the standing pose drawn on the moving walker).
var mech_steps := OS.get_environment("TN_MECH_STEPS") != "0"
const MECH_STALE := 200                        # ms without a pose of the game's own: its own steps
const MECH_BACK := 300                         # ms of the game's poses again before they are drawn
const MECH_MOVING := 0.15                      # units a second: moving
const MECH_SAME := Vector2(0.02, 0.03)         # both ankles this close ahead / up: not one of its steps
const MECH_STEP := 0.6                         # units of its way a step
const MECH_LIFT := 0.10                        # the swinging ankle's lift mid-step
const MECH_BOB := Vector2(0.003, 0.017)        # the body above its standing height, feet side by side; less, apart
const MECH_SETTLE := 0.3                       # s: the swinging foot down, stopped (and up again, walking)
const MECH_JUMP := 1.0                         # units in a frame: put elsewhere, no step
const MECH_SNAP := 0.12                        # an ankle this far from the pose drawn: the new one faded in
const MECH_TURN := 0.2                         # units of a step's way a radian turned
const MECH_REACH := 0.45                       # the planted ankle this far from its standing place: a step at once
const MECH_GAP := 0.06                         # the swinging ankle at least this far out from the middle (no crossing)
# its step's length by its speed, and where its feet come down sideways: the game's walking walkers, from their drawn
# ankles alone (its memory, walkers it draws, 25 hidden runs of 19-20/12/2026): 0.27 u a step at 0.15-0.6 u/s, 0.47 at
# 0.6-1.2, 0.54 at 1.2-2; the ankles 0.35 to 0.38 apart sideways. (With MECH_STEP at every speed and the standing
# width, the first model's feet were 0.53 to 0.61 apart, the game's 0.40 to 0.48: legs spread wide on a slow walker.)
const MECH_LEN := Vector3(0.11, 0.4, 0.25)     # a step: x + y * its speed (u/s), at least z, at most MECH_STEP - 0.04
const MECH_TRACK := 0.18                       # a foot this far out from the middle when it comes down


# whether a pose of the bridge is the game's own walk (drawn) and the walker back on it
func _mech_game_pose(node: Node3D, j: Array) -> bool:
	if not mech_steps or j.size() < 10:
		return true
	var now := _ticks()
	var a0: Vector3 = j[2]
	var a1: Vector3 = j[3]
	if float(node.get_meta("mech_spd", 0.0)) > MECH_MOVING and absf(a0.z - a1.z) < MECH_SAME.x \
			and absf(a0.y - a1.y) < MECH_SAME.y:
		return false                                 # (its standing pose on the move: not drawn, or sliding from it)
	if now - int(node.get_meta("mech_jt", -100000)) > MECH_STALE:
		node.set_meta("mech_jt0", now)
	node.set_meta("mech_jt", now)
	var snap := false
	if node.has_meta("mech_steps"):
		if now - int(node.get_meta("mech_jt0", now)) < MECH_BACK:
			return false
		node.remove_meta("mech_steps")
		snap = true
	elif node.has_meta("mech_shown") and not node.has_meta("mech_fade"):
		var sh: Array = node.get_meta("mech_shown")      # (a stopped walker the game no longer draws: its standing
		snap = (sh[2] as Vector3).distance_to(a0) > MECH_SNAP or (sh[3] as Vector3).distance_to(a1) > MECH_SNAP
	if snap and node.has_meta("mech_shown"):         # pose at once, from mid-step; and back)
		node.set_meta("mech_fade", [node.get_meta("mech_shown"), now])
	return true


# every frame: its speed over the ground, and its own steps while the game poses it not. The planted foot is held
# where it was put down IN THE WORLD (whatever the walker does: straight on, sideways, turning), and the other swings
# from where it lifted to half a step beyond its standing place along the way the walker goes; a step is done once
# the walker has gone its length (MECH_LEN; turning counts MECH_TURN a radian), or sooner if the planted foot is left MECH_REACH
# from its standing place. (The first model put its feet along the facing only: measured on the rig, hidden run of
# 20/12/2026, MISS30, its planted foot slid with the walker's sideways way and its turns, p50 0.07, p90 0.32 a step.)
func _mech_steps(node: Node3D, now: int, dt: float, m: Dictionary) -> void:
	if not mech_steps or node.has_meta("corpse") or not node.has_meta("mech_rest"):
		return
	var pos := Vector2(node.position.x, node.position.z)
	var fx := node.global_transform.basis.x               # (node axes: forward = +X, right = +Z)
	var fw := Vector2(fx.x, fx.z)
	fw = fw.normalized() if fw.length() > 0.0001 else Vector2.RIGHT
	var fz := node.global_transform.basis.z
	var rt := Vector2(fz.x, fz.z)
	rt = rt.normalized() if rt.length() > 0.0001 else Vector2.DOWN
	var was: Vector2 = node.get_meta("mech_at", pos)
	node.set_meta("mech_at", pos)
	var mv := pos - was if pos.distance_to(was) < MECH_JUMP else Vector2.ZERO
	var fw0: Vector2 = node.get_meta("mech_fw", fw)
	node.set_meta("mech_fw", fw)
	var turn := absf(fw0.angle_to(fw)) if pos.distance_to(was) < MECH_JUMP else 0.0
	var spd := lerpf(float(node.get_meta("mech_spd", 0.0)), (mv.length() + MECH_TURN * turn) / dt, 1.0 - exp(-dt / 0.15))
	node.set_meta("mech_spd", spd)
	var dir: Vector2 = node.get_meta("mech_dir", Vector2(0.0, 1.0))   # (right, forward) of its way, eased
	if mv.length() > 0.0005:
		dir = dir.lerp(Vector2(mv.dot(rt), mv.dot(fw)).normalized(), 1.0 - exp(-dt / 0.2))
		dir = dir.normalized() if dir.length() > 0.01 else Vector2(0.0, 1.0)
	node.set_meta("mech_dir", dir)
	if not node.has_meta("mech_steps") and now - int(node.get_meta("mech_jt", -100000)) <= MECH_STALE:
		return                                       # (the game's pose)
	var r: Array = node.get_meta("mech_rest")
	var st: Array = node.get_meta("mech_steps", [])
	if st.is_empty():
		var sh: Array = node.get_meta("mech_shown", r)
		st = _mech_phase(sh)
		var s0 := int(st[0])
		var o0: Vector3 = sh[3 - s0]
		st.append(_mech_world(node, sh[2 + s0]))       # [3] the planted ankle in the world
		st.append(Vector2(o0.x, o0.z))                 # [4] where the swinging ankle lifted (right, forward)
		st.append(_mech_len(spd))                      # [5] this step's length
		if node.has_meta("mech_shown"):
			node.set_meta("mech_fade", [node.get_meta("mech_shown"), now])
		node.remove_meta("mech_pose")               # (no longer eased toward the game's: _smooth_capture)
		node.remove_meta("feet_off")                 # (on its entity, as the game's standing pose puts it)
	elif pos.distance_to(was) >= MECH_JUMP:
		# (put elsewhere in one frame: a teleport, a big correction after lost packets. Its planted point is left where
		# it was, metres away: both feet re-seated under the body, standing, and the step starts again from there)
		var s := int(st[0])
		st[3] = _mech_world(node, r[2 + s])
		st[4] = Vector2((r[3 - s] as Vector3).x, (r[3 - s] as Vector3).z)
		st[1] = 0.0
		st[5] = _mech_len(spd)
	else:
		var s := int(st[0])
		var d := float(st[1]) + mv.length() + MECH_TURN * turn
		var pl := _mech_local(node, st[3])
		var off := Vector2(pl.x - (r[2 + s] as Vector3).x, pl.z - (r[2 + s] as Vector3).z)
		var ln := float(st[5])
		if d >= ln or off.length() > MECH_REACH:
			# (the swinging foot down where it aimed, or where it is when the planted one is left too far behind)
			var land := _mech_swing(r, s, (st[4] as Vector2), minf(d / ln, 1.0), dir, ln)
			st[3] = _mech_world(node, Vector3(land.x, (r[3 - s] as Vector3).y, land.y))
			st[4] = Vector2(pl.x, pl.z)
			st[0] = 1 - s
			d = fmod(d, ln) if d >= ln else 0.0
			st[5] = _mech_len(spd)
		st[1] = d
	st[2] = move_toward(float(st[2]), 1.0 if spd > MECH_MOVING else 0.0, dt / MECH_SETTLE)
	node.set_meta("mech_steps", st)
	var p := _mech_world_pose(node, r, st, dir)
	node.set_meta("pad_lift", _mech_pad_lift(node, p, m))
	_pose_mech(node, p)


# [planted foot, its way into the step, lift] from a pose: the lower ankle planted (level: the one ahead, just down),
# into its step by how far it is behind MECH_STEP / 2 ahead
func _mech_phase(p: Array) -> Array:
	var a0: Vector3 = p[2]
	var a1: Vector3 = p[3]
	var side := 0
	if absf(a0.y - a1.y) < 0.01:
		side = 0 if a0.z >= a1.z else 1
	elif a1.y < a0.y:
		side = 1
	var d := clampf(MECH_STEP / 2.0 - (p[2 + side] as Vector3).z, 0.0, MECH_STEP)
	return [side, d, 1.0 if absf(a0.y - a1.y) >= 0.01 else 0.0]


# a pose point (right, up, forward) of the walker in the world, and back (its parts: _mech_part_xf)
func _mech_world(node: Node3D, a: Vector3) -> Vector3:
	return node.global_transform * Vector3(a.z, a.y, a.x)


func _mech_local(node: Node3D, w: Vector3) -> Vector3:
	var l: Vector3 = node.global_transform.affine_inverse() * w
	return Vector3(l.z, l.y, l.x)


# a step's length at its speed (MECH_LEN)
func _mech_len(spd: float) -> float:
	return clampf(MECH_LEN.x + MECH_LEN.y * spd, MECH_LEN.z, MECH_STEP - 0.04)


# the swinging ankle (right, forward) at u (0 lifted, 1 down) of its step of `ln`: from where it lifted to ln / 2 beyond
# its standing place, MECH_TRACK out from the middle, along the way it goes, never across the other leg
func _mech_swing(r: Array, s: int, from: Vector2, u: float, dir: Vector2, ln: float) -> Vector2:
	var o := 1 - s
	var ra: Vector3 = r[2 + o]
	var aim := Vector2(signf(ra.x) * MECH_TRACK, ra.z) + dir * (ln / 2.0)
	aim.x = minf(aim.x, -MECH_GAP) if ra.x < 0.0 else maxf(aim.x, MECH_GAP)
	return from.lerp(aim, u * u * (3.0 - 2.0 * u))


# its own pose from its standing pose (_add_mech) and its step: the planted ankle where it is in the world, the other
# on its swing, lifted MECH_LIFT mid-step; the body MECH_BOB higher with the feet side by side; the ground at 0
func _mech_world_pose(node: Node3D, r: Array, st: Array, dir: Vector2) -> Array:
	var s := int(st[0])
	var o := 1 - s
	var ln := float(st[5])
	var u := clampf(float(st[1]) / ln, 0.0, 1.0)
	var k := float(st[2])
	var pl := _mech_local(node, st[3])
	var sw := _mech_swing(r, s, st[4], u, dir, ln)
	var p := r.duplicate()
	var w := clampf((pl.z - (r[2 + s] as Vector3).z) / (ln / 2.0), -1.0, 1.0)
	var bob := Vector3(0.0, (MECH_BOB.x - MECH_BOB.y * w * w) * k, 0.0)
	var dp := Vector3(pl.x - (r[2 + s] as Vector3).x, 0.0, pl.z - (r[2 + s] as Vector3).z)
	var ds := Vector3(sw.x - (r[2 + o] as Vector3).x, MECH_LIFT * sin(PI * u) * k, sw.y - (r[2 + o] as Vector3).z)
	p[s] = (r[s] as Vector3) + dp                    # (toe and ankle together)
	p[2 + s] = (r[2 + s] as Vector3) + dp
	p[o] = (r[o] as Vector3) + ds
	p[2 + o] = (r[2 + o] as Vector3) + ds
	for q in 2:
		p[6 + q] = (r[6 + q] as Vector3) + bob
		p[4 + q] = p[6 + q]                           # (put back from both bones, bent back: _mech_knees)
	p[8] = (r[8] as Vector3) + bob
	p[9] = (r[9] as Vector3) + bob
	return p


# its own pose (right, up, forward; the ground under its planted foot at 0) from its standing pose (_add_mech)
func _mech_own_pose(r: Array, side: int, d: float, k: float) -> Array:
	var p := r.duplicate()
	var half := MECH_STEP / 2.0
	var w := (half - d) / half                       # the planted ankle: 1 ahead, -1 behind
	var bob := Vector3(0.0, (MECH_BOB.x - MECH_BOB.y * w * w) * k, 0.0)
	for s in 2:
		var ahead := half - d if s == side else d - half
		var up := 0.0 if s == side else MECH_LIFT * sin(PI * d / MECH_STEP) * k
		p[s] = (r[s] as Vector3) + Vector3(0.0, up, ahead)
		p[2 + s] = (r[2 + s] as Vector3) + Vector3(0.0, up, ahead)
		p[6 + s] = (r[6 + s] as Vector3) + bob
		p[4 + s] = p[6 + s]                           # (put back from both bones, bent back: _mech_knees)
	p[8] = (r[8] as Vector3) + bob
	p[9] = (r[9] as Vector3) + bob
	return p


# The co-op guest's window: a pose of the game whose legs no longer change while the suit walks is one the game no
# longer draws (it writes the knees, shoulders, elbows and hands only when it draws the suit; far from the host it
# does not, and the bridge's own test, perimees, let some through): taken as none, so that after GAIT_STALE_MOVING
# the suit walks on its own steps. Measured (18/11/2026, Aegis, enemies 50-75 units from the host near the guest):
# their legs did not move on 100 % of the frames they walked, on these stale poses. (TN_COOP_UNIT_LEAD=0: off)
# A film (a demo watched, the film benchmark): the same, its camera goes where the game's player did not look. Measured
# (11/12/2026, the stress scene's film): of the walking suits' poses, 31 to 99 % had legs unchanged for 0.25 s (the
# suits behind the player, the far ones): they glided past the flying camera.
var film_view := OS.get_environment("TN_TAPE_PLAY") != "" or OS.get_environment("TN_BENCH_FILM") != ""
func _pose_stuck(node: Node3D, j: Array, now: int) -> bool:
	var host_air := air_pose and not guest_win and not film_view
	if not ((unit_lead and guest_win) or film_view or host_air) or j.size() < 6:
		return false
	# (the bridge sends them in the suit's frame: left behind in the world, they still move against it; what stays is
	# how far apart the two knees and the two ankles are)
	var sep := Vector2((j[4] as Vector3).distance_to(j[5]), (j[2] as Vector3).distance_to(j[3]))
	var was: Vector2 = node.get_meta("knees", Vector2(-1.0, -1.0))
	node.set_meta("knees", sep)
	if host_air:                                     # (the host's window and solo: in the air only, with the hold)
		if was.distance_to(sep) >= 0.0002:
			node.set_meta("knees_t", now)
			return false
		return now - int(node.get_meta("knees_t", now)) > STUCK_HOLD_MS and _suit_air(node) \
				and _unit_velocity(node, now).length() > 0.3
	if not stuck_hold or not guest_win:              # (a film as before: the hold was measured on the guest only)
		return was.distance_to(sep) < 0.0002 and _unit_velocity(node, now).length() > 0.3
	if was.distance_to(sep) >= 0.0002:
		node.set_meta("knees_t", now)
		return false
	return now - int(node.get_meta("knees_t", now)) > STUCK_HOLD_MS and _unit_velocity(node, now).length() > 0.3
# The bridge sends the last clean read of the joints again for up to 150 ms (live_bridge.py REPRISE) while the game is
# drawing: with its waits in 15.6 ms steps, 7 states in 10 (13/12/2026, hidden rig). Each repeat looked stuck, the suit
# went to its own steps after GAIT_STALE_MOVING and back with POSE_FADE each way: 180 to 218 flips a minute of the
# walking enemies 25 to 50 units away in the guest's window (12 with 1 ms waits). Stuck now only once its knees have
# not changed for longer than a repeat lasts. TN_COOP_STUCK_HOLD=0: at the first repeat, as before.
const STUCK_HOLD_MS := 200
var stuck_hold := OS.get_environment("TN_COOP_STUCK_HOLD") != "0"
# A suit in the air (a jetpack hop), the host's window and solo (20/12/2026, hidden rig, missions 22, 29 and 37). In the
# air the game holds a suit's legs in one of two still poses: the one it draws (both legs hanging, the guest's own
# steps hold the same), and, on the pictures it does not draw the suit, a cheaper one with the feet under the hips and
# the pelvis higher, which it never shows. The bridge sends both, so this window snapped between them with a cross-fade
# every time the host's game stopped or started drawing that suit (up to 10 times in 4 s for a squadmate). The guest's
# window took neither (its stuck test, above) and held the drawn pose: the two windows differed in the air only. Now this
# window does the same as the guest's: in the air, a pose whose legs have not changed for STUCK_HOLD_MS while the suit
# moves is left out, and the suit hangs its legs on its own steps (_gait_game, the game's air pose). TN_AIR_POSE=0: as
# before.
var air_pose := OS.get_environment("TN_AIR_POSE") != "0"
const AIR_POSE_UP := 0.09                        # its entity this far over the ground (less the draw offset): in the air


func _suit_air(node: Node3D) -> bool:
	if not current.has("map"):
		return false
	var p: Vector2 = node.get_meta("pkt", Vector2(node.position.x, node.position.z))
	return float(node.get_meta("ez", -1e9)) - TNData.height_at(current["map"], p.x, p.y) > AIR_POSE_UP


# The game's infrared view on or off (key I): the host's as his bridge reads it ('IRVW'), a co-op guest's his own
# (coop_views.gd: his key, whatever the host's)
func _ir_set(on: bool) -> void:
	if live and play and not menu_mode:
		_mode_toast("Infrared", "ir", on)
	if ir_on != on:
		ir_on = on
		for k in mats:                              # (the suits: unlit in it, _limb_light)
			if mats[k] is ShaderMaterial and (mats[k] as ShaderMaterial).has_meta("lit"):
				_limb_light_set(mats[k])
	var old := oldschool_rect != null and oldschool_rect.visible
	if ir_rect != null:
		ir_rect.visible = ir_on and not old             # (the old school mode reads the view itself: it tints)
	for wm in water_mats:                          # the game draws its water tiles plain in infrared
		wm.set_shader_parameter("plain", ir_on)
	if oldschool_rect != null:
		(oldschool_rect.material as ShaderMaterial).set_shader_parameter("ir", ir_on)
	RenderingServer.global_shader_parameter_set("tn_ir", 1.0 if ir_on else 0.0)


# The HUD's side views: each one a small viewport sharing the world, its camera where the game puts it (the unit's
# position, from the shared viewpoint the game draws them with) facing the unit's heading, laid over the game's own
# small view in the HUD. Hidden when the bridge stops seeing it (button off, probe recalled) or on the game's screens.
func _sub_views(q: PackedByteArray) -> void:
	var now := _ticks()
	var vs := get_viewport().get_visible_rect().size
	var k := vs / Vector2(320, 400)
	if sub_layer == null:
		sub_layer = CanvasLayer.new()
		sub_layer.layer = 2                          # over the HUD, under the game's screens
		add_child(sub_layer)
	# (the co-op guest watching through the host's eyes: the host's side views, coop_guest.py subv, over his cockpit
	# picture, coop_hud.gd's layer 9, with its palette indices for the game's labels let through)
	var hud_src: Texture2D = hud_tex
	if guest_win:
		coop_own_suit()
		var watching: bool = coop_hud_node != null and int(coop_hud_node.state) != 0
		sub_layer.layer = 10 if watching else 2
		if coop_hud_node != null and "cockpit_idx" in coop_hud_node and coop_hud_node.cockpit_idx != null:
			hud_src = coop_hud_node.cockpit_idx
	var n := q[4]
	sub_lock = q.decode_u16(5 + 37 * n) if q.size() >= 7 + 37 * n else 0    # (older bridges and films: none)
	for j in n:
		var o := 5 + 37 * j
		if o + 37 > q.size():
			break
		var panel := q[o] & 0x7F
		# the drone recalled (the bridge's + 0x80): its panel has no button bar then, the game's red "DRONE / RECALLED"
		# over its camera
		var recalled := panel == 3 and q[o] >= 0x80
		if panel in [5, 6, 7] and play and not guest_win:
			_mode_toast("360 view", "360", true, true)  # (the game's 360 view: its mirrors; stale: off)
		if not SUB_RECTS.has(panel):
			continue
		var sv: Dictionary = sub_views.get(panel, {})
		if sv.is_empty():
			var vp := SubViewport.new()
			vp.world_3d = get_viewport().world_3d
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			var cam := Camera3D.new()
			cam.keep_aspect = Camera3D.KEEP_WIDTH
			cam.fov = SUB_FOV
			cam.near = 0.05
			cam.far = camera.far
			cam.cull_mask = 0xFFFFF & ~SUB_HIDE_LAYER
			vp.add_child(cam)
			add_child(vp)
			var tr := TextureRect.new()
			tr.texture = vp.get_texture()
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sm := ShaderMaterial.new()
			sm.shader = SUBVIEW
			tr.material = sm
			sub_layer.add_child(tr)
			sv = {"vp": vp, "cam": cam, "rect": tr, "seen": 0, "node": null}
			sub_views[panel] = sv
		# its frame in the cockpit (sent by the bridge: they move from one suit to another), less the name under the
		# squadmate's picture and the button bar under the probe's (measured on two cockpits; the target camera has
		# neither: cut the same, its bottom 17 rows showed the game's own picture); the probe's compass labels are let
		# through by the shader
		var x0 := q.decode_s16(o + 29)
		var y0 := q.decode_s16(o + 31)
		var x1 := q.decode_s16(o + 33)
		var y1 := q.decode_s16(o + 35)
		# (the 360 view's and the map panel's, 5 to 8: the whole frame, as the target camera's)
		# the drone's panel (3, and 4: the player's own view in it): the whole frame. The game draws its camera on all
		# of it and its button bar over the bottom rows (0x275654: 16 rows, 8 in the small layout, filled with colour
		# 0x26, the labels in 0x1D), and no bar at all while the drone flies back or in a training mission: the frame
		# less 16 rows left the game's own low-res picture showing under Uplink's view there (owner, MISS47)
		var r := Rect2(x0, y0, x1 - x0, y1 - y0) if panel in [3, 4] else (Rect2(x0, y0 + 1, x1 - x0, y1 - y0 - 1)
				if panel != 1 else Rect2(x0, y0 + 1, x1 - x0, y1 - y0 - 17))
		var tr: TextureRect = sv["rect"]
		tr.position = r.position * k
		tr.size = r.size * k
		# rendered 1.2 x taller, then squeezed into the frame: the game's 3D library draws with a vertical scale of
		# 0.833 (its pixel ratio, as the main view): same width of view, more of it up and down
		var px := Vector2i(maxi(16, roundi(tr.size.x)), maxi(16, roundi(tr.size.y * 1.2)))
		if (sv["vp"] as SubViewport).size != px:
			(sv["vp"] as SubViewport).size = px
		(tr.material as ShaderMaterial).set_shader_parameter("ir", ir_on)
		(tr.material as ShaderMaterial).set_shader_parameter("hud", hud_src)
		(tr.material as ShaderMaterial).set_shader_parameter("frame", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
		# the game's labels over its small view: the probe's compass (lavender, dark blue outline), the target camera's
		# name (red), and its red messages anywhere in the panel (an ID lock: "SENDING" under the name while the
		# game sends the target's identity, MISS8; hidden under the 3D view). The name is index 68, SENDING the next,
		# darker red, 69 (read on the game's screen: 232, 0, 0 and 205, 0, 0)
		(tr.material as ShaderMaterial).set_shader_parameter("label_rows", 16.0 if panel in [3, 4] else (r.size.y if panel == 2 else 0.0))
		(tr.material as ShaderMaterial).set_shader_parameter("label_a", 47.0 if panel in [3, 4] else 68.0)
		(tr.material as ShaderMaterial).set_shader_parameter("label_b", 59.0 if panel in [3, 4] else 69.0)
		# the drone's panel: the game's red messages over its camera, anywhere ("DRONE / RECALLED" at 24, 24 while it
		# flies back, the Explod-O-Drone's target lock at 40, 15: colour 0x44, index 68, as the target camera's name)
		(tr.material as ShaderMaterial).set_shader_parameter("alert", 68.0 if panel in [3, 4] else -1.0)
		# the game's black let through in its tooltips only (subview.gdshader tip_edge) in the target camera (its crates'
		# dark faces, 13/12/2026); the drone's panels let all of it through as before (14/12/2026: its compass and
		# "DRONE RECALLED" came out cut or crossed with the rule on). TN_SUBVIEW_BLACK=1: any, everywhere
		(tr.material as ShaderMaterial).set_shader_parameter("tip_edge", -1.0 if sub_black_any or panel in [3, 4] else 132.0)
		# and its buttons, where the game has drawn them (the bar's colour down to the frame's last row)
		(tr.material as ShaderMaterial).set_shader_parameter("bar_rows", float(SUB_BAR) if panel in [3, 4] and not recalled else 0.0)
		# the 360 view's panels are mirrors: what is on the player's left is on the left of the one behind him, and the
		# three read as one strip from his left shoulder round his back to his right one (the game turns each row of
		# their picture over once drawn: its panels' flag 0x40, set with these three views only)
		(tr.material as ShaderMaterial).set_shader_parameter("mirror", panel in [5, 6, 7])
		var old := oldschool_rect != null and oldschool_rect.visible    # F12: the side views follow the main view
		(tr.material as ShaderMaterial).set_shader_parameter("old", old)
		if old:
			(tr.material as ShaderMaterial).set_shader_parameter("pal_tex",
					(oldschool_rect.material as ShaderMaterial).get_shader_parameter("pal_tex"))
			(tr.material as ShaderMaterial).set_shader_parameter("first_index", pal_first)
			(tr.material as ShaderMaterial).set_shader_parameter("grid",
					tr.size if old_sharp <= 0 else (r.size * old_sharp).min(tr.size))   # (as the main view's, _old_grid)
		var idx := q.decode_s32(o + 1)
		var cam: Camera3D = sv["cam"]
		# the panel camera's zoom (the target camera: its distance to the target, 1 to 16), as the main view's
		var zoom: float = maxf(0.2, q.decode_float(o + 25))
		var field := SUB_FOV_PROBE if panel == 3 else (SUB_FOV_SELF if panel in [4, 8] else (SUB_FOV_AROUND if panel >= 5 else SUB_FOV))
		cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(field) / 2.0) / zoom))
		if panel in [3, 4]:
			# the picture as it was over the frame less its bar (where its horizon was set against the game's), the
			# bar's rows more of it below: the frustum's window kept where it was at the top, its centre SUB_BAR / 2
			# rows lower (one row of the 400 = 1.2 x k.y pixels of the viewport; near-plane units: its width / its pixels)
			cam.projection = Camera3D.PROJECTION_FRUSTUM
			cam.size = 2.0 * cam.near * tan(deg_to_rad(cam.fov) / 2.0)
			cam.frustum_offset = Vector2(0.0, -0.5 * SUB_BAR * cam.size * 1.2 * k.y / maxf(1.0, float(px.x)))
		elif cam.projection != Camera3D.PROJECTION_PERSPECTIVE:
			cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		var h := q.decode_float(o + 17)
		var want_pos := Vector3(q.decode_float(o + 5), q.decode_float(o + 13), q.decode_float(o + 9))
		# the probe's pitch in the viewpoint (~11 deg down) is drawn much flatter by the game: a third of it puts the
		# ridge where the game has it (measured with an undamaged suit: damage scrambles the game's own views); the
		# squadmate's and the target camera's are drawn as given
		var tilt := q.decode_float(o + 21) * (PROBE_TILT if panel == 3 else 1.0)
		var want_rot := Vector3(tilt, atan2(-cos(h), -sin(h)), 0.0)
		# eased over a few readings: the target camera's angles change a few tenths of a degree from one to the next,
		# and through its zoom (up to 16 x: a field of a few degrees) the picture shook; a jump (another target, a
		# teleport) is taken at once
		var was_pos: Vector3 = sv.get("pos", want_pos)
		var was_rot: Vector3 = sv.get("rot", want_rot)
		var glide := panel == 2 and tcam_glide and tcam_aim
		if glide:
			_tcam_glide_in(sv, cam, want_pos)            # (its place: every frame, _tcam_aim)
		if was_pos.distance_to(want_pos) < 1.0 and absf(angle_difference(was_rot.y, want_rot.y)) < 0.35:
			want_pos = was_pos.lerp(want_pos, SUB_EASE)
			want_rot = Vector3(lerp_angle(was_rot.x, want_rot.x, SUB_EASE), lerp_angle(was_rot.y, want_rot.y, SUB_EASE), 0.0)
		sv["pos"] = want_pos
		sv["rot"] = want_rot
		if not glide:
			cam.position = want_pos
		cam.rotation = want_rot
		var node: Node3D = _live_node(idx)
		if node != sv["node"]:
			_sub_hide(sv["node"], false)
			_sub_hide(node, true, _sub_layer(panel))
			sv["node"] = node
		# from the player's own suit (the target camera): without its body, which the other side views show (walking,
		# its head and arms came in front of the lens: the picture went black)
		cam.cull_mask = 0xFFFFF & ~SUB_HIDE_LAYER & ~_sub_layer(panel) & (~PLAYER_LAYER if node != null and node.has_meta("player_body") else 0xFFFFF)
		sv["seen"] = now
	for panel in sub_views:
		var sv: Dictionary = sub_views[panel]
		# kept 0.15 s without news (the bridge itself keeps a viewpoint it caught for 0.4 s and sends it every turn: half a
		# second more here left a camera over what its panel showed next, the drone's map); the 360 view's, which it
		# sends every time while they are there: a tenth
		var on: bool = now - int(sv["seen"]) < (100 if panel in [5, 6, 7] else 150) and not menu_mode
		if on and int(sv["seen"]) != now:                # not in this packet: off at once if another one, which is, has
			for other in sub_views:                      # its place (a panel shows one view at a time)
				var so: Dictionary = sub_views[other]
				if int(so["seen"]) == now and (so["rect"] as TextureRect).get_rect().intersects((sv["rect"] as TextureRect).get_rect()):
					on = false
		(sv["rect"] as TextureRect).visible = on
		(sv["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		if not on and sv["node"] != null:
			_sub_hide(sv["node"], false)
			sv["node"] = null
	_map_cursor(sub_views.has(8) and (sub_views[8]["rect"] as TextureRect).visible)


# The game's full screen map (M, or its button under the cockpit's map): the map takes the HUD's view, which goes to a
# panel (8). It is used with the cursor (waypoints, the squad's orders): the mouse goes to the game's cursor by itself
# while it is shown, and back to looking around when it closes (only if it was taken for the map: a player already
# in the cursor mode stays in it).
var map_freed := false

func _map_cursor(on: bool) -> void:
	if not play or guest_win:
		return
	if on and not map_freed and play_started and not menu_mode and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look_swap()
		map_freed = true
	elif not on and map_freed:
		map_freed = false
		if play_started and not menu_mode and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_mouse_take()


# The objects' articulated parts (the dropship's door, turrets): after the joints, a count then for each object its
# game index and the two angle words the game draws it with (65536 = a full turn), followed to 1/256 of a turn. The
# model is built once, at rest, each part's vertices on a bone of their own: a skeleton turns the parts (the same
# faces in the same order; vertices within 0.000002 unit and normals within 0.0002 rad of the model rebuilt at that
# pose, as checked on every articulated model over 2000 poses), without the 2.5 ms each new pose cost. A model whose
# parts are not rigid pieces (none in the game's files) is rebuilt as before (cached by pose).
func _live_arts(pk: PackedByteArray, at: int) -> void:
	var na := pk.decode_s32(at)
	for k in na:
		var o := at + 4 + 8 * k
		if o + 8 > pk.size():
			break
		var mi := _live_node(pk.decode_s32(o)) as MeshInstance3D
		if mi == null or not mi.has_meta("art_ref"):
			continue
		var pr := PackedByteArray()
		pr.resize(8)
		pr.encode_u16(0, pk.decode_u16(o + 4) & 0xFF00)
		pr.encode_u16(4, pk.decode_u16(o + 6) & 0xFF00)
		if mi.get_meta("art_pose", PackedByteArray()) == pr:
			continue
		mi.set_meta("art_pose", pr)
		var lp: Array = mi.get_meta("lamp", [])
		var lamp := TNObjects.lamp_state(lp[1], lp[2], live_alarm) if not lp.is_empty() else TNObjects.LAMP_NONE
		var rest: Dictionary = objects.model(mi.get_meta("art_ref"), pal, pal_key, PackedByteArray(), lamp)
		if not ART_REBUILD and not rest.is_empty() and not (rest["joints"] as Array).is_empty():
			_art_turn(mi, rest, pr)
			continue
		var md: Dictionary = objects.model(mi.get_meta("art_ref"), pal, pal_key, pr, lamp)
		if not md.is_empty():
			mi.mesh = md["mesh"]


const ART_REBUILD := false                      # (tests: the old way, a mesh for each pose)


func _art_turn(mi: MeshInstance3D, rest: Dictionary, pr: PackedByteArray) -> void:
	var joints: Array = rest["joints"]
	var sk: Skeleton3D = mi.get_meta("art_bones") if mi.has_meta("art_bones") else null
	if sk == null or not is_instance_valid(sk) or sk.get_bone_count() != joints.size() + 1:
		sk = Skeleton3D.new()
		for k in joints.size() + 1:
			sk.add_bone("part%d" % k)
		mi.add_child(sk)
		mi.skeleton = mi.get_path_to(sk)
		mi.set_meta("art_bones", sk)
	if mi.mesh != rest["mesh"]:
		mi.mesh = rest["mesh"]
	var bones := TNObjects.Decoder.joint_bones(joints, pr)
	for k in range(1, bones.size()):
		var b: Transform3D = bones[k]
		sk.set_bone_pose_position(k, b.origin)
		sk.set_bone_pose_rotation(k, b.basis.get_rotation_quaternion())


# The alarm went on (it stays on until the next mission): the type-57 lamps light up, as the game's 0x29B4D0 sees it.
func _live_alarm(on: bool) -> void:
	if on == live_alarm:
		return
	live_alarm = on
	for n in get_tree().get_nodes_in_group("lamps"):
		var mi := n as MeshInstance3D
		var lp: Array = mi.get_meta("lamp")
		# (a model turned by its bones, _art_turn: its rest mesh)
		var md: Dictionary = objects.model(lp[0], pal, pal_key,
				PackedByteArray() if mi.has_meta("art_bones") else mi.get_meta("art_pose", PackedByteArray()),
				TNObjects.lamp_state(lp[1], lp[2], on))
		if not md.is_empty():
			mi.mesh = md["mesh"]


# Smooth motion. The game moves the camera and the units once per frame of its own (often 25-40 a second) while
# Uplink draws up to a few hundred: shown as they come, they moved by jerks. Each new game state is reached in one
# game frame (its length measured), from where it was drawn: one game frame later, but without the steps. Jumps
# of more than SMOOTH_JUMP units (a teleport, a new mission) are not eased.
const SMOOTH_JUMP := 4.0
var smooth := OS.get_environment("TN_SMOOTH") in ["1", "2"]   # off by default for now (tried by players: the view felt wrong)
var sm_int := 33.0                                   # ms between two game states (measured, eased)
var sm_last := 0                                     # when the camera last changed
var cam_from := [Vector3.ZERO, 0.0, 0.0]             # camera: where its easing started (position, yaw, pitch)
var cam_to := [Vector3.ZERO, 0.0, 0.0]               # ... and the game's newest state
var cam_t := -100000
# What look_down.gd added to the camera's place after the last _live_smooth (the eye forward of the hips): not the
# game's view. Taken back out where the easing starts from the camera's drawn place (_cam_target): left in, it came
# back at each new state of the game and eased away again, and the whole picture jerked 25 to 40 times a second.
var cam_extra := Vector3.ZERO
# The game's time of a state ('GTIM' before each one, live_bridge.py): its picture counter, when the bridge first saw
# that picture (ms, the bridge's clock) and the game's own clock (ms, once per mission frame)
var gt_c := -1
var gt_t := 0.0
var gt_clock := 0
# TN_SMOOTH=2 (for films: a little later, even): each state reached at the game's own time. Eased over the mean gap
# from the moment it came (TN_SMOOTH=1), the view went a third faster or slower from one frame to the next: the
# bridge catches a state up to 8 ms after the game made it, never the same, and the game itself moves everything by
# its clock's step (4 to 8 ticks of 4.3 ms a frame), not by the time its picture took. Here a state is due at its
# own clock + the least lateness seen so far + CLOCK_DELAY: late enough for the next state to be known before the
# view gets there, so it never waits; and the easing to a new state starts from where the view is at that instant on
# its way, not from where it was drawn a frame earlier (a frame's way lost at every state). A player walking straight
# then moves across the picture at one speed: the step from one picture to the next within 2 % of its mean (30 % before).
var smooth_clock := OS.get_environment("TN_SMOOTH") == "2"
const CLOCK_DELAY := 60.0                            # ms (TN_SMOOTH_DELAY: another, tests)
const CLOCK_DRIFT := 0.1                             # ms a state: the least lateness let go this fast (a game clock
                                                     # a little slower than ours: measured 0.15 % on the test rig)
var clock_delay := float(OS.get_environment("TN_SMOOTH_DELAY")) if OS.get_environment("TN_SMOOTH_DELAY") != "" else CLOCK_DELAY
var clk_last := -1                                   # the game's clock of the last state (-1: none yet, or not a clock)
var clk_off := INF                                   # our time less the game's clock: the least late state's
# A game that stood still (a game screen opened, the PAUSED state: its clock stops, ours goes on) and then goes on
# with steps of the usual size: every state after it looked later than clk_off by the pause's length, which CLOCK_DRIFT
# lets go at 4 ms a second (a 3 s pause: 12 minutes), each view meanwhile due before it came and taken in one go at
# 40 Hz (12/12/2026, watching the host: "not smooth, then smooth again after a while"). A state that comes more than
# clock_pause_ms later than its clock's step after the one before starts the clock afresh (as a step of 250 ms does);
# a burst of the network's: the least lateness found again within a few states. TN_COOP_PAUSE_REBASE=0: as before.
var clock_pause_ms := 150.0                           # (ms)
var clock_pause_on := OS.get_environment("TN_COOP_PAUSE_REBASE") != "0"
var clk_last_t := -1                                 # (our ms) when clk_last came
# The co-op guest's window held each state, then jumped to it, for whole sessions (13/12/2026, hidden co-op rig): a
# host's game clock slower than ours by more than CLOCK_DRIFT a state (DOSBox short of time: 1 % slower, 0.2 ms a state
# at 45 states a second) left clk_off behind the real lateness by 0.1 ms more at every state, without end; coop_feel.gd's
# delay followed it up to its DELAY_MAX (120 ms) in about 25 s, then every state was due before it came and was taken
# in 1 ms (cam_due = now + 1), the camera standing still until the next (56-87 % of his frames). Nothing set it right:
# only a pause of the game starts the clock afresh. Here clk_off goes up towards the least lateness of the last
# CLOCK_FOLLOW_WIN ms as well, at most CLOCK_FOLLOW_PCT of each step faster. TN_COOP_CLOCK_FOLLOW=0: as before.
var clock_follow_on := OS.get_environment("TN_COOP_CLOCK_FOLLOW") != "0"
const CLOCK_FOLLOW_WIN := 2000                       # ms
const CLOCK_FOLLOW_PCT := 0.04                       # of the game's step (the view 4 % slower while it catches up)
var lat_win: Array = []                              # [our ms, lateness]: the least lateness of the window first
# What clk_off went up by on top of CLOCK_DRIFT is let go again at most CLOCK_FOLLOW_FALL of each step (the view 2 %
# faster, as coop_feel.gd's DELAY_DOWN), not at once: views later for a few seconds (a slower route, a busy Wi-Fi)
# then on time again had the view thrown forward by all of it in one go (+80 ms for 6 s: 82 ms of the game in 10
# states, 27 ms before; review of 13/12/2026). clk_base: clk_off as CLOCK_DRIFT alone has it (the old one).
const CLOCK_FOLLOW_FALL := 0.02
var clk_base := INF
var state_due := 0.0                                 # when the state last received is due (our ms; 0: by its arrival)
var state_new := false                               # ... and it is a new picture of the game (its clock moved)
var cam_due := 0.0                                   # when the camera is due at cam_to
var cam_t0 := -100000.0                              # when its easing started (cam_t, to the microsecond with TN_SMOOTH=2)


# our clock for the easing (ms): whole ms as ever; with TN_SMOOTH=2 the frame's own time, taken once at its start (to
# the microsecond: the camera, the player's body and what else is eased are all placed for the same instant)
var ease_mode := 2                                   # (tests: 0 whole ms at each call, 1 microseconds at each call)
var ease_frame := 0.0
func _now_ease() -> float:
	if not smooth_clock or ease_mode == 0:
		return float(_ticks())
	return ease_frame if ease_mode == 2 else _ticks_usec() / 1000.0


# a state came: when it is due (state_due), from the game's clock sent before it
func _state_clock(now: int) -> void:
	state_new = false
	if not smooth_clock or gt_c < 0:
		state_due = 0.0
		return
	var step := gt_clock - clk_last
	if clk_last >= 0 and step == 0:
		return                                           # (the same state again: due as it was)
	state_new = true
	var ok := clk_last >= 0 and step > 0 and step < 250  # (the first one, a pause, a clock that is not one: by arrival)
	if ok and clock_pause_on and clk_last_t >= 0 and float(now - clk_last_t - step) > clock_pause_ms:
		ok = false                                       # (the game stood still meanwhile: afresh)
	clk_last = gt_clock
	clk_last_t = now
	if not ok:
		clk_off = INF
		clk_base = INF
		state_due = 0.0
		lat_win.clear()
		if ease_path != "":
			_ease_log("S", now, step, -1.0)
		return
	var late := float(now) - float(gt_clock)
	var rise := CLOCK_DRIFT
	if clock_follow_on and guest_win:
		# (TN_COOP_CLOCK_FOLLOW) the least lateness of the last CLOCK_FOLLOW_WIN ms, reached at most CLOCK_FOLLOW_PCT of
		# the step faster than CLOCK_DRIFT: the view at most that much slower meanwhile, as coop_feel.gd's delay grows.
		# (the first state after a fresh start is in the window too: without it the next ones, a little later by
		# chance, pulled clk_off up to them at once)
		while not lat_win.is_empty() and now - int(lat_win[0][0]) > CLOCK_FOLLOW_WIN:
			lat_win.pop_front()
		while not lat_win.is_empty() and float(lat_win[-1][1]) >= late:
			lat_win.pop_back()                           # (a min queue: each kept one less late than all after it)
		lat_win.append([now, late])
		var floor_l := float(lat_win[0][1])
		if clk_off < INF and floor_l > clk_off + CLOCK_DRIFT:
			rise = minf(floor_l - clk_off, CLOCK_DRIFT + CLOCK_FOLLOW_PCT * float(step))
		var base := minf(clk_base + CLOCK_DRIFT, late)
		var off := minf(clk_off + rise, late)
		if clk_off < INF and clk_off > clk_base:         # (some of it the follow's own: let go slowly; never so
			off = maxf(off, base + maxf(clk_off - clk_base - CLOCK_FOLLOW_FALL * float(step), 0.0))   # otherwise)
		clk_base = base
		clk_off = off
	else:
		clk_off = minf(clk_off + rise, late)
	state_due = float(gt_clock) + clk_off + clock_delay
	if ease_path != "":
		_ease_log("S", now, step, rise)


func _cam_target(p: Vector3, y: float, pt: float) -> void:
	var to: Vector3 = cam_to[0]
	if p.is_equal_approx(to) and is_equal_approx(y, cam_to[1]) and is_equal_approx(pt, cam_to[2]):
		_cam_settle()
		return
	if coop_feel != null and coop_feel.own and p.is_equal_approx(to):
		_cam_settle()
		cam_to = [cam_to[0], y, pt]                  # (co-op guest: his look turns by itself; a view that only turned
		return                                       # him leaves his place's easing as it was, coop_feel.gd)
	var now := _ticks()
	var gap := now - sm_last
	if gap > 4 and gap < 200:
		sm_int = lerpf(sm_int, float(gap), 0.1)
	sm_last = now
	var nowf := _now_ease()
	if smooth_clock and state_due > 0.0 and smooth and not photo_on and p.distance_to(to) < SMOOTH_JUMP:
		var a := _cam_a(nowf)                        # (where it is now on its way)
		cam_from = [(cam_from[0] as Vector3).lerp(cam_to[0], a), lerp_angle(cam_from[1], cam_to[1], a), lerpf(cam_from[2], cam_to[2], a)]
	else:
		cam_from = [camera.position - cam_extra, yaw, pitch] if smooth and not photo_on and p.distance_to(to) < SMOOTH_JUMP else [p, y, pt]
	if not (cam_from[0] as Vector3).is_finite() or not is_finite(float(cam_from[1])) or not is_finite(float(cam_from[2])) \
			or (cam_from[0] as Vector3).distance_to(p) > 2.0 * SMOOTH_JUMP:
		cam_from = [p, y, pt]                        # (never on from a camera thrown off: coop_feel.gd amax)
	cam_to = [p, y, pt]
	cam_t = now
	cam_t0 = nowf
	cam_due = maxf(state_due, nowf + 1.0) if state_due > 0.0 else nowf + sm_int
	cam_lead = true
	if ease_path != "":
		_ease_log("T", now, 0, 0.0)


# The co-op guest's camera goes on past its last view while the next is late (coop_feel.gd amax). A new picture of
# the game with the same camera then said nothing: the camera stayed past it, up to its last way once more, until the
# camera changed again (watching a host who stopped turning or walking: off by 1 to 34 deg for seconds, then the
# other way, smaller, at each change; the laser and the lock boxes off the host's aim, 13/12/2026). Such a picture now
# brings it back from where it is drawn, by that picture's time, and no further. TN_COOP_LEAD_SETTLE=0: as before.
var cam_lead := true                                 # (false: the camera eased back to cam_to, never past it)
var lead_settle := OS.get_environment("TN_COOP_LEAD_SETTLE") != "0"
# Such a picture that comes before the camera is past cam_to: no lead from then on (the easing to cam_to as it was),
# so it never goes past at all. And a game that stands still (paused, a game screen: the same picture again, its clock
# stopped, clock_pause_ms on) right after a turn, with no new picture in between: brought back over STILL_EASE ms.
const STILL_EASE := 100.0                            # ms
func _cam_settle() -> void:
	if not lead_settle or not cam_lead or not smooth_clock or state_due <= 0.0 or not smooth or photo_on:
		return
	if not state_new and not (clk_last_t >= 0 and float(_ticks() - clk_last_t) > clock_pause_ms):
		return
	var nowf := _now_ease()
	var a := _cam_a(nowf)
	cam_lead = false
	if a <= 1.0:
		return
	cam_from = [(cam_from[0] as Vector3).lerp(cam_to[0], a), lerp_angle(cam_from[1], cam_to[1], a), lerpf(cam_from[2], cam_to[2], a)]
	cam_t = _ticks()
	cam_t0 = nowf
	cam_due = maxf(state_due, nowf + 1.0) if state_new else nowf + STILL_EASE


# The view's own body with its camera. The co-op guest's camera is eased from one view of the host to the next
# (smooth): his body, placed as each view comes, stepped against it (in the air, 0.1 unit a frame, 0.46 to 0.63 under
# the eye for 0.49 to 0.53 in the host's window: his legs juddered and the view passed into them). Each frame it is
# moved as the camera is from the view's place: the two keep the game's own distance, and move together.
func _own_body_follow() -> void:
	var n: Node3D = _player_node()
	if n == null or not is_instance_valid(n):
		return
	if n.has_meta("own_to"):                         # (his own body placed as his eased camera is, below)
		for k in ["follow_off", "follow_at"]:
			if n.has_meta(k):
				n.remove_meta(k)
		return
	var off: Vector3 = (camera.position - (cam_to[0] as Vector3)) if smooth and not photo_on else Vector3.ZERO
	if off.length() > SMOOTH_JUMP:
		off = Vector3.ZERO
	var prev: Vector3 = n.get_meta("follow_off", Vector3.ZERO)
	var at: Vector3 = n.get_meta("follow_at", Vector3(INF, INF, INF))
	var p := n.position
	var base := Vector3(p.x - prev.x if p.x == at.x else p.x, p.y - prev.y if p.y == at.y else p.y,
			p.z - prev.z if p.z == at.z else p.z)        # (a component written since, by a view or the steps: as it is)
	n.position = base + off
	n.set_meta("follow_off", off)
	n.set_meta("follow_at", n.position)


# The co-op guest's own body is his: each frame it is where his camera's view puts it, eased exactly as his camera is.
# Each view from the host gives the camera and his suit (place, height, heading) from the same picture of the game;
# his camera goes from where it is drawn to the view's in the time the views come apart (_cam_target, _live_smooth),
# and his body now does the same from where IT is drawn, at the same pace: between the two, the host window's own
# relation at every frame, whatever the network does (a late view: both wait; two at once: both go on together). Its
# legs step at the speed he is drawn moving (the last OWN_VEL ms of his frames), not at the jerky arrival of the views.
# (Before: his place moved by the camera's easing offset, his heading and height only as views came, his legs' speed
# from the views' arrival times. TN_COOP_OWN_BODY=0: that.) What the host sends stays the truth: only its picture eases.
# The same for the host's own body when his camera is eased (TN_SMOOTH=1): moved by the camera's easing offset after its
# steps were taken, his walk was worked out at the game's raw place the frames a state came and at the eased one the
# others: his planted feet jumped back and forth by a game frame's way (0.03 unit walking, 20 to 80 points of the
# picture looking down at them), 25 to 40 times a second.
var own_body_on := OS.get_environment("TN_COOP_OWN_BODY") != "0"
var own_node: Node3D                              # the suit eased so (its metas cleared when it is no longer his)
var own_cam_t := -1                               # the camera's easing start the suit's last view was taken with
const OWN_VEL := 150                              # ms of his drawn moves for his legs' speed
const OWN_KEYS := ["own_from", "own_to", "own_drawn", "own_vh", "ez_own", "own_eye", "own_t", "own_t0", "own_due"]
const AIR_FROM := 0.35                            # (his entity this far over the ground: in the air)
const AIR_SPAN := 0.4
const AIR_HANG := 0.05


# the view's own body's node, null once it was freed (a typed variable given a freed instance raises before any check:
# a spectator whose watched suit's slot was reused, a map loaded again)
func _player_node() -> Node3D:
	return live_player_node if is_instance_valid(live_player_node) else null


func _own_body_mode(n: Node3D) -> bool:
	return own_body_on and smooth and not photo_on and n != null and is_instance_valid(n) \
			and n.has_meta("soldier") and n.has_meta("player_body")


# a view came (after _live_units): his suit's place in it, to be reached as the camera reaches the view's
func _own_body_capture() -> void:
	var n: Node3D = _player_node()
	if own_node != null and (not is_instance_valid(own_node) or own_node != n or not _own_body_mode(n)):
		if is_instance_valid(own_node):
			for k in OWN_KEYS:
				if own_node.has_meta(k):
					own_node.remove_meta(k)
		own_node = null
	if not _own_body_mode(n):
		return
	var to := [n.get_meta("pkt", Vector2(n.position.x, n.position.z)), float(n.get_meta("ez", n.position.y)), n.rotation.y]
	var last = n.get_meta("own_drawn") if n.has_meta("own_drawn") else null     # (get_meta with a null default says an error)
	if smooth_clock and state_due > 0.0 and last != null and n.has_meta("own_to") and n.has_meta("own_from"):
		last = _own_body_at(n, _now_ease())          # (TN_SMOOTH=2: where it is now on its way, as the camera, _cam_target)
	# from where it is drawn (unless the camera jumped with this view, or the suit did), over the camera's easing; a
	# view that changed nothing of the camera (the game turns the suit a picture after its view) eased as long from now
	var cam_new := cam_t != own_cam_t
	var jumped: bool = cam_new and cam_from[0] == cam_to[0] and cam_from[1] == cam_to[1] and cam_from[2] == cam_to[2]
	var eased: bool = last != null and not jumped \
			and (to[0] as Vector2).distance_to(last[0]) < SMOOTH_JUMP and absf(float(to[1]) - float(last[1])) < SMOOTH_JUMP
	if last != null and not cam_new and to == (n.get_meta("own_to") if n.has_meta("own_to") else null):
		return                                       # (the same again: its easing goes on)
	n.set_meta("own_from", last if eased else to)
	n.set_meta("own_to", to)
	n.set_meta("own_t", cam_t if cam_new else _ticks())
	n.set_meta("own_t0", cam_t0 if cam_new else _now_ease())
	n.set_meta("own_due", cam_due if cam_new else _now_ease() + sm_int)
	own_cam_t = cam_t
	own_node = n


# his suit where its easing has it at that time, eased as the camera is (_live_smooth): [place, height, heading]
func _own_body_at(n: Node3D, nowf: float) -> Array:
	var t0 := float(n.get_meta("own_t0", cam_t0))
	var span := maxf(float(n.get_meta("own_due", t0 + sm_int)) - t0, 1.0)
	var a := clampf((nowf - t0) / span, 0.0, coop_feel.amax(span) if coop_feel != null and cam_lead else 1.0)   # (as _cam_a)
	var f: Array = n.get_meta("own_from")
	var t: Array = n.get_meta("own_to")
	return [(f[0] as Vector2).lerp(t[0], a), lerpf(float(f[1]), float(t[1]), a), lerp_angle(float(f[2]), float(t[2]), a)]


# every frame, before its steps (_gait_update): his suit where his camera's easing has it
func _own_body_place() -> void:
	var n: Node3D = own_node
	if n == null or not is_instance_valid(n) or n != live_player_node or not n.has_meta("own_to") or not _own_body_mode(n):
		return
	var now := _ticks()
	var at := _own_body_at(n, _now_ease())
	var p: Vector2 = at[0]
	var ez: float = at[1]
	var h: float = at[2]
	# in the air, under his eye as on the ground: his eye is the game's from his suit's own pose (coop_guest.py EYE_K),
	# which rises over the suit as it goes up (0.06 at 4 units a second: his legs hung 0.53 to 0.67 under his eye in
	# jets, the host's own 0.53 all the way). Off the ground (from AIR_FROM, fully AIR_SPAN higher) his height is his
	# eye's less what it was on the ground, raised by AIR_HANG: the walk hangs the legs that much lower in the air, and
	# the game lowers the host's eye as much there (0.52 over his entity standing, 0.46 flying): the host's window keeps
	# 0.53-0.54 from his eye to his feet in both
	n.set_meta("own_drawn", [p, ez, h])               # (the next view eased from here)
	if coop_predict != null:                          # (TN_COOP_PREDICT: where his view is, his keys ahead, coop_predict.gd)
		var po: Vector3 = coop_predict.body_off()
		p += Vector2(po.x, po.z)
		ez += po.y
	var o := camera.position.y - ez
	var up := ez - TNData.height_at(current["map"], p.x, p.y) if current.has("map") else 0.0
	var w := clampf((up - AIR_FROM) / AIR_SPAN, 0.0, 1.0) if guest_win else 0.0   # (the host's eye is the game's own)
	if w <= 0.0 or not n.has_meta("own_eye"):
		n.set_meta("own_eye", o)
	else:
		ez = lerpf(ez, camera.position.y - float(n.get_meta("own_eye")) + AIR_HANG, w)
	n.position.x = p.x
	n.position.z = p.y
	n.basis = Basis(Vector3.UP, h)
	n.set_meta("ez_own", ez)
	var vh: Array = n.get_meta("own_vh", [])
	if not vh.is_empty() and (p.distance_to(vh[-1][1]) > 1.0 or now - int(vh[-1][0]) > 250):
		vh.clear()                                       # (put elsewhere, or a long pause)
	vh.append([now, p])
	while vh.size() > 2 and now - int(vh[1][0]) >= OWN_VEL:
		vh.pop_front()
	n.set_meta("own_vh", vh)


# The co-op guest's own body held under his eye as the host's is under his (TN_COOP_BODY_RIGID=0: as before). His eye
# is the game's for his suit (coop_guest.py game_eye), his body Uplink's walk (suit_gait.gd), which springs the pelvis
# after a jump or a landing and lags a fast climb: the two came apart, his neck 0.10 to 0.13 under his eye for moments
# as he took off and landed (0.025 standing; the host's 0.050 all the time), for seconds online, and his torso's
# belly, dissolved while the eye is that near it (look_down.gd PIECE_FADE), showed whole, a grey dome under his view
# (02/12/2026). His drawn neck is kept no lower under his eye than it stands, plus RIGID_TOL, and in the air at the
# gap he stands with: the whole body raised (or, in the air, lowered with its feet kept clear of the ground), its pose
# its own. The gap standing is learnt while he stands still on the ground. Every frame after the walk (_gait_update)
var own_rigid_on := OS.get_environment("TN_COOP_BODY_RIGID") != "0"
var own_gap := -1.0                               # his eye over his neck, standing (-1: not known yet)
var own_gap_of: Node3D                            # (for that suit)
var own_eye_y := 0.0                              # (his eye's height a frame before: its speed)
const RIGID_TOL := 0.035                          # (his walk's own sway stays within it)
const RIGID_STILL := Vector2(0.1, 0.15)           # standing: under this speed across, his eye under this one up / down
const RIGID_AIR := Vector2(0.1, 0.2)              # in the air from his feet this high over the ground, fully this much higher
const RIGID_CLEAR := 0.05


func _own_body_rigid(dt: float) -> void:
	if not guest_win or not own_rigid_on or dt <= 0.0:
		return
	var n: Node3D = own_node
	if n == null or not is_instance_valid(n) or n != live_player_node or not n.visible or not n.has_meta("ez_own") \
			or not n.has_meta("gait_y"):
		return
	var sg: RefCounted = (n.get_meta("gait", {}) as Dictionary).get("sg")
	if sg == null or (sg.D as Array).size() < 10:
		return
	if n != own_gap_of:
		own_gap_of = n
		own_gap = -1.0
	var eye: float = camera.position.y
	var neck: float = n.position.y + float((sg.D[9] as Vector3).z) - float(n.get_meta("gait_y"))
	var gap := eye - neck
	var vy := (eye - own_eye_y) / dt
	own_eye_y = eye
	var ground := TNData.height_at(current["map"], n.position.x, n.position.z) if current.has("map") else n.position.y
	var up := float(n.get_meta("ez_own")) - ground
	if up < 0.08 and absf(vy) < RIGID_STILL.y and _own_body_vel(n).length() < RIGID_STILL.x and gap > 0.0 and gap < 0.2:
		own_gap = gap if own_gap < 0.0 else lerpf(own_gap, gap, 1.0 - exp(-dt * 2.0))
	if own_gap < 0.0:
		return
	var want := minf(gap, own_gap + RIGID_TOL)
	# in the air (his feet RIGID_AIR over the ground), held at the gap he stands with, as the host's in the air: raised,
	# or lowered no further than his feet RIGID_CLEAR over the ground (it hung up to 0.055 higher in a jump: the thighs
	# nearer the eye)
	var clear := n.position.y - ground
	want = lerpf(want, own_gap, clampf((clear - RIGID_AIR.x) / RIGID_AIR.y, 0.0, 1.0))
	var lift := gap - want
	if lift < 0.0:
		lift = minf(0.0, maxf(lift, RIGID_CLEAR - clear))
	n.position.y += lift


# his speed as he is drawn moving (for his legs, _gait_game)
func _own_body_vel(n: Node3D) -> Vector2:
	var vh: Array = n.get_meta("own_vh", [])
	if vh.size() < 2:
		return Vector2.ZERO
	var v: Vector2 = ((vh[-1][1] as Vector2) - (vh[0][1] as Vector2)) / maxf((int(vh[-1][0]) - int(vh[0][0])) / 1000.0, 0.001)
	return v if v.length() < 20.0 else Vector2.ZERO


# where the camera is on its way to the last state (1: there; a co-op guest's goes on past it, its last way, while
# the next is late: coop_feel.gd amax)
func _cam_a(nowf: float) -> float:
	return clampf((nowf - cam_t0) / maxf(cam_due - cam_t0, 1.0), 0.0,
			coop_feel.amax(cam_due - cam_t0) if coop_feel != null and cam_lead else 1.0)


func _live_smooth() -> void:
	var now := _ticks()
	var a := _cam_a(_now_ease())
	if ease_path != "":
		_ease_log("E", now, 0, 0.0)
	yaw = lerp_angle(cam_from[1], cam_to[1], a)
	pitch = lerpf(cam_from[2], cam_to[2], a)
	if not photo_on:                                  # (the photo mode flies its own camera, _photo_update)
		camera.position = (cam_from[0] as Vector3).lerp(cam_to[0], a)
		cam_extra = Vector3.ZERO
		camera.rotation = _look_rotation()
	for node in smooth_nodes:
		if is_instance_valid(node):
			_unit_smooth(node, now)
	if coop_feel != null:
		coop_feel.apply()                            # (co-op guest: his look, coop_feel.gd)
	if coop_predict != null:
		coop_predict.apply()                         # (co-op guest, TN_COOP_PREDICT: his view where his keys take him)
	if own_look != null:
		own_look.apply()                             # (the host, solo: his look, own_look.gd)
	_tcam_aim()
	_hud_slip()
	_gm_frame()


# The co-op guest's own view and shots between two views of the host (coop_feel.gd, coop_motion.gd), his window only
# (TN_COOP_LOOK=0, TN_COOP_CLOCK=0, TN_COOP_SHOT_EASE=0: each off)
var coop_feel: RefCounted
var coop_motion: RefCounted


var own_look: RefCounted
var guest_keys: RefCounted       # the co-op guest's look keys and Stop key (guest_keys.gd), his window only


func _guest_keys() -> RefCounted:
	if guest_keys == null:
		guest_keys = load("res://scripts/guest_keys.gd").new()
		guest_keys.v = self
	return guest_keys


# an extra set in the Esc menu only (the thick smoke, the water's mirror): the launcher's word (TN_FX_<NAME>), or with
# a launcher that does not know it yet, the menu's own in viewer.cfg; on unless turned off
func _fx_more(id: String) -> bool:
	var e := OS.get_environment("TN_FX_" + id.to_upper())
	if e != "":
		return e != "0"
	var cfg := ConfigFile.new()
	return cfg.load(CFG) != OK or str(cfg.get_value("launcher", "fx_" + id, "1")) != "0"


func _own_look() -> RefCounted:
	if own_look == null and play and not guest_win:
		own_look = load("res://scripts/own_look.gd").new()
		own_look.v = self
		# With his look his own, the view's place is eased like the units' (one game frame late, his look not at all):
		# left to the game's 70 states a second against units eased every frame, a squadmate falling beside him
		# trembled (measured 06/12/2026: 0.031 units a frame apart, 0.013 eased). The easing was off because the
		# eased look felt late; the look is no longer part of it. TN_SMOOTH=0: as before
		# Taken back out by default the same day: he felt his own moves rubber-banding and lagging in play (the
		# place eased from each state's arrival goes a third faster or slower from one frame to the next, as said
		# at smooth above). TN_SMOOTH_OWN=1: this easing again (tests)
		if OS.get_environment("TN_SMOOTH") == "" and OS.get_environment("TN_SMOOTH_OWN") == "1":
			smooth = true
	return own_look


func _coop_feel() -> RefCounted:
	if coop_feel == null and guest_win:
		coop_feel = load("res://scripts/coop_feel.gd").new()
		coop_feel.v = self
	return coop_feel


# The co-op guest's own suit moved at once by his move keys, the host's views then taken in (coop_predict.gd), his
# window only. Off unless TN_COOP_PREDICT is "1" (or "true", "on") or "views", spaces and case aside: otherwise nothing
# is loaded and this stays null
var coop_predict: RefCounted
var coop_predict_env := OS.get_environment("TN_COOP_PREDICT").strip_edges().to_lower()


func _coop_predict() -> RefCounted:
	if coop_predict == null and guest_win and coop_predict_env in ["1", "true", "on", "views"]:
		coop_predict = load("res://scripts/coop_predict.gd").new()
		coop_predict.v = self
	return coop_predict


func _coop_motion() -> RefCounted:
	if coop_motion == null and guest_win:
		coop_motion = load("res://scripts/coop_motion.gd").new()
		coop_motion.v = self
	return coop_motion


# The units, eased (on unless TN_UNIT_SMOOTH=0; the camera stays the game's, TN_SMOOTH): the game moves each one
# once per frame of its own (a suit it poses: once per picture the bridge reads between two, often fewer), Uplink
# draws many more; shown as they came, they moved by jerks. Each new state of a unit (its place, its turn, the game's
# pose of a suit, the walker's) is reached in the time its states come apart (measured per unit, UNIT_GAP), from
# where it is drawn: a little behind, without the steps. A suit's place and pose come from the same picture of the
# game (the bridge): eased together, its planted feet stay put. Jumps of more than SMOOTH_JUMP are taken at once.
var unit_smooth := OS.get_environment("TN_UNIT_SMOOTH") != "0"
const UNIT_GAP := Vector2(8.0, 90.0)              # ms: the shortest and longest easing
# The co-op guest's window: the host's views come at their rate and not all of them hold a new state of the game (the
# game's pictures and the views are not in step): a walking unit reached its place in one gap and stood until the next
# state, a halt every few views. There it goes on along its way for at most UNIT_LEAD gaps past its place (its place
# only, not its turn or pose), and eases back when two views in a row leave it where it was (it stopped). A unit the
# game moves less often (far from its player) is eased over its own gap, up to UNIT_GAP_FAR (TN_COOP_UNIT_LEAD=0: off)
const UNIT_LEAD := 1.0
const UNIT_GAP_FAR := 400.0
var unit_lead := OS.get_environment("TN_COOP_UNIT_LEAD") != "0"
var smooth_nodes: Array[Node3D] = []
var sm_n := 0                                     # the units' captures so far (one a packet)

# after the units are placed (their game positions): each one eased from where it is drawn to there
func _smooth_capture() -> void:
	var now := _ticks()
	smooth_nodes.clear()
	if not (smooth or unit_smooth):
		return
	sm_n += 1
	for idx in live_ents:
		var cls: int = live_ents[idx][0]
		if cls < 1 or cls > 4:
			continue
		var node := _live_node(idx)
		if node == null or not is_instance_valid(node) or not node.visible or node.has_meta("corpse") \
				or node.has_meta("player_body"):
			continue                                     # (the view's own body: with the camera, the game's)
		var gait := node.has_meta("gait")
		var to := [node.position, node.quaternion, null, float(node.get_meta("ez", node.position.y))]
		if node.has_meta("soldier") and not gait and node.has_meta("pose_last") and not node.get_meta("own", false):
			to[2] = node.get_meta("pose_last")
		elif node.has_meta("mech") and node.has_meta("mech_pose"):
			to[2] = node.get_meta("mech_pose")
		var sm: Array = node.get_meta("sm", [])
		var lead := unit_lead and guest_win
		if sm.is_empty() or int(node.get_meta("sm_n", -1)) != sm_n - 1 or (to[0] as Vector3).distance_to(sm[1][0]) >= SMOOTH_JUMP:
			sm = [to, to, now, float(node.get_meta("sm_gap", 33.0)), gait, now]    # new, shown again, jumped: at once
		elif not ((to[0] as Vector3).is_equal_approx(sm[1][0]) and (to[1] as Quaternion).is_equal_approx(sm[1][1])
				and to[2] == sm[1][2] and is_equal_approx(to[3], sm[1][3])):
			var gap := float(node.get_meta("sm_gap", 33.0))
			var dt := float(now - int(sm[5]))           # since its last new state
			var top := UNIT_GAP_FAR if lead else UNIT_GAP.y
			if dt > 0.0 and dt < top * 2.2:
				gap = lerpf(gap, clampf(dt, UNIT_GAP.x, top), 0.25)
				node.set_meta("sm_gap", gap)
			var from := _unit_drawn(sm, now)
			if bool(sm[4]) and not gait:              # back on the game's pose from its own steps: its height eased
				from = from.duplicate()                  # apart, over the pose's cross-fade (_y_ease)
				var p0: Vector3 = from[0]
				p0.y = (to[0] as Vector3).y
				from[0] = p0
				node.set_meta("y_off", [float(node.get_meta("gait_y", (to[0] as Vector3).y)) - (to[0] as Vector3).y, now])
			sm = [from, to, now, _unit_span(gap, now), gait, now, lead]
			node.set_meta("sm_same", 0)
			var dd := state_due - float(node.get_meta("sm_due", 0.0))   # (its rhythm on the game's clock, _unit_still)
			if lead and state_due > 0.0 and float(node.get_meta("sm_due", 0.0)) > 0.0 and dd > 0.0 and dd < top * 2.2:
				var dg := float(node.get_meta("sm_dgap", dd))   # (a halt between two walks: a third more at most)
				node.set_meta("sm_dgap", lerpf(dg, minf(dd, 2.2 * dg), 0.25))
			if lead:
				node.set_meta("sm_due", state_due)
		elif sm.size() > 6 and bool(sm[6]) and _unit_still(node):
			# (led and a picture says it stopped: as the camera, _cam_settle: no lead from here on; already past its
			# place, back to it by this picture's time, STILL_EASE in a pause)
			if now - int(sm[2]) > int(sm[3]):
				var back := maxf(state_due - float(now), 1.0) if state_new else STILL_EASE
				sm = [_unit_drawn(sm, now), sm[1], now, back, gait, int(sm[5])]
			else:
				sm = [sm[0], sm[1], sm[2], sm[3], gait, int(sm[5])]
			node.remove_meta("sm_done")
		elif sm.size() > 6 and bool(sm[6]) and now - int(sm[2]) > int(sm[3]) and (state_new or not smooth_clock):
			# (led past its place: a second view in a row with it there, it stopped: back to it over a gap; on the
			# game's clock, views of a newer picture only)
			var same := int(node.get_meta("sm_same", 0)) + 1
			node.set_meta("sm_same", same)
			if same >= 2:
				sm = [_unit_drawn(sm, now), sm[1], now, float(sm[3]), gait, int(sm[5])]
				node.remove_meta("sm_done")
		node.set_meta("sm", sm)
		node.set_meta("sm_n", sm_n)
		smooth_nodes.append(node)
	_live_smooth()                                   # drawn eased from this frame on


# The co-op guest's unit led past its place stayed past it after it stopped: until two newer pictures in a row had
# left it there and it was past its place at both, then eased back (a squadmate who stopped from 4 units/s: 0.08 to
# 0.09 unit past for 50 ms or more, live/test_spec_unit.gd, and held through a pause; the lock boxes, drawn on the
# unit, with it). Now the first newer picture that leaves it where it was, a game step or more after its own
# rhythm said its next state was due (UNIT_STILL of its gap: a unit the game moves every other picture is not taken
# as stopped on the picture between), or a game that stands still, ends its lead as the camera's (_cam_settle).
# On the game's clock only (a stamped host). And a unit at the end of its lead is kept there (_unit_smooth), no
# longer put back on its place by the next view of the same picture. TN_COOP_UNIT_SETTLE=0: as before.
var unit_settle := OS.get_environment("TN_COOP_UNIT_SETTLE") != "0"
const UNIT_STILL := 0.75
func _unit_still(node: Node3D) -> bool:
	if not unit_settle or coop_feel == null or not smooth_clock:
		return false
	if not state_new:
		return clk_last_t >= 0 and float(_ticks() - clk_last_t) > clock_pause_ms
	if state_due <= 0.0 or not node.has_meta("sm_dgap") or float(node.get_meta("sm_due", 0.0)) <= 0.0:
		return false
	return state_due - float(node.get_meta("sm_due")) >= UNIT_STILL * float(node.get_meta("sm_dgap"))


# TN_SMOOTH=2: a unit's new state is from the same picture of the game as the camera's: reached when the camera's is
# (state_due), later by what its own states come apart beyond the camera's (a far unit, moved less often)
func _unit_span(gap: float, now: int) -> float:
	if state_due <= float(now):
		return gap
	return maxf(state_due - float(now) + maxf(gap - sm_int, 0.0), UNIT_GAP.x)


# a suit's height between the game's pose and its own steps (each puts its feet a little differently): the step
# between the two eased away over POSE_FADE
func _y_ease(node: Node3D, now: int) -> float:
	if not node.has_meta("y_off"):
		return 0.0
	var yo: Array = node.get_meta("y_off")
	var k := (now - int(yo[1])) / POSE_FADE
	if k >= 1.0 or absf(float(yo[0])) > 1.0:
		node.remove_meta("y_off")
		return 0.0
	return float(yo[0]) * (1.0 - k * k * (3.0 - 2.0 * k))


# how far a co-op guest's unit goes on past its place, in spans of its easing: UNIT_LEAD; on the game's clock (its
# pictures come in time) only while one is late, as his camera (coop_feel.gd lead)
func _unit_lead_x(sm: Array) -> float:
	if smooth_clock and coop_feel != null:
		return coop_feel.amax(float(sm[3])) - 1.0     # (lead / span; none past one that came late: coop_feel.gd amax)
	return UNIT_LEAD


# where a unit is drawn now: [position, turn, pose or null, height of its entity], from sm's two states
func _unit_drawn(sm: Array, now: int) -> Array:
	var a := clampf(float(now - int(sm[2])) / float(sm[3]), 0.0, 1.0)
	var f: Array = sm[0]
	var t: Array = sm[1]
	if a >= 1.0 and sm.size() > 6 and bool(sm[6]):  # (the guest's: on along its way, its place only)
		var x := minf(float(now - int(sm[2])) / float(sm[3]), 1.0 + _unit_lead_x(sm))
		return [(f[0] as Vector3).lerp(t[0], x), t[1], t[2], lerpf(f[3], t[3], x)]
	if a >= 1.0:
		return t
	var q = null
	if t[2] != null and f[2] != null and (t[2] as Array).size() == (f[2] as Array).size():
		q = []
		for j in (t[2] as Array).size():
			q.append((f[2][j] as Vector3).lerp(t[2][j], a))
	elif t[2] != null:
		q = t[2]
	return [(f[0] as Vector3).lerp(t[0], a), (f[1] as Quaternion).slerp(t[1], a), q, lerpf(f[3], t[3], a)]


func _unit_smooth(node: Node3D, now: int) -> void:
	var sm: Array = node.get_meta("sm")
	var gait := node.has_meta("gait")
	if int(node.get_meta("sm_done", -1)) == int(sm[2]) and (gait or not node.has_meta("y_off")):
		if unit_settle and coop_feel != null and sm.size() > 6 and bool(sm[6]):
			# (the guest's, led to the end of its lead: kept there, its place only. Left alone, the next view of the
			# same picture put it back on its place at once, and the next new state took it from the led place
			# again: a jump back and a jump on, 0.03 unit in a hidden co-op test of 13/12/2026)
			var q: Vector3 = _unit_drawn(sm, now)[0]
			node.position = Vector3(q.x, node.position.y if gait else q.y + _y_ease(node, now), q.z)
		return                                       # (reached: left where it is, a suit's own steps move it)
	var d := _unit_drawn(sm, now)
	if now - int(sm[2]) >= int(sm[3]) * (1.0 + _unit_lead_x(sm) if sm.size() > 6 and bool(sm[6]) else 1.0):
		node.set_meta("sm_done", int(sm[2]))
	var p: Vector3 = d[0]
	if gait:
		p.y = node.position.y                        # (a suit on its own steps: its height from the ground, _gait)
		node.set_meta("ez_s", d[3])
	else:
		p.y += _y_ease(node, now)
	node.position = p
	node.quaternion = d[1]
	if d[2] != null and not node.has_meta("photo_pose"):   # (its photo pose kept: _photo_repose)
		if node.has_meta("mech"):
			_pose_mech(node, d[2])
		else:
			# the game's pose eased keeps the game's limb views (its reference vectors are taken once by the pose they
			# came with, _game_views: the eased pose that follows every frame had none and fell back on Uplink's own
			# choice of views, 19 frames in 20)
			if node.has_meta("refs_eased") and not bool(node.get_meta("own", false)):
				node.set_meta("refs", node.get_meta("refs_eased"))
			_pose_soldier(node, d[2])


# The co-op guest's window: the view's own body is his own suit while he has one (his HUD's entity, coop_hud.gd), never
# the host's. (The real session of 2026-11-18 logged the host's suit hidden as the guest's own body: the guest then
# saw his own suit drawn around his eyes, and no host.) Watching through the host's eyes (no suit of his own) or his
# drone, the body the view gives stays.
var coop_hud_node: Node
var coop_guard_said := false

# The host's look past the game's limit (look_down.gd extra) to his bridge ('LDWN'), which gives it to a guest who
# watches through his eyes (coop_guest.py, 'HLDN'): the guest then sees the host's legs as the host does (12/12/2026:
# his view stopped at the game's 45 degrees). Sent as it changes, every 0.25 s while it is past the limit, and once
# back at 0. TN_COOP_HOST_LOOK_DOWN=0: not sent.
var look_dn_sent := 0.0
var sub_last := 0                                 # (msec) the last 'SUBV' (the co-op guest: they stop coming)
var look_dn_sent_t := -100.0
var look_dn_send_on := OS.get_environment("TN_COOP_HOST_LOOK_DOWN") != "0"


func _look_dn_send() -> void:
	if not look_dn_send_on:
		return
	var x: float = look_dn.extra
	var now := Time.get_ticks_msec() / 1000.0
	var moved := absf(x - look_dn_sent) > 0.002
	if not (moved and now - look_dn_sent_t > 0.03) and not (x < 0.0 and now - look_dn_sent_t > 0.25):
		return
	if x == 0.0 and look_dn_sent == 0.0:
		return
	look_dn_sent = x
	look_dn_sent_t = now
	var b := "LDWN".to_ascii_buffer()
	b.resize(8)
	b.encode_float(4, x)
	_play_send(b)


func coop_own_suit() -> Vector2i:                 # (his suit or -1, the host's suit or -1)
	if not guest_win:
		return Vector2i(-1, -1)
	if coop_hud_node == null or not is_instance_valid(coop_hud_node):
		coop_hud_node = null
		for n in get_children():
			if "host_ent" in n and "entity" in n and "state" in n:
				coop_hud_node = n
		if coop_hud_node == null:
			return Vector2i(-1, -1)
	var h: int = coop_hud_node.host_ent if coop_hud_node.host_ent > 0 else -1
	return Vector2i(coop_hud_node.entity if coop_hud_node.state == 0 and coop_hud_node.entity > 0 else -1, h)


func _coop_body_guard(body: int) -> int:
	var own := coop_own_suit()
	if own.x > 0 and body > 0 and body != own.x and body == own.y:
		if not coop_guard_said:
			coop_guard_said = true
			print("coop: the view's own body was the host's suit (entity %d): his own (%d) instead" % [body, own.x])
		return own.x
	return body


# the target camera's turn and zoom towards the target as drawn this frame (tcam_aim): its feet, as the game aims it
# (the entity's z: the drawn height plus its draw offset); the camera where the last packet put it
func _tcam_aim() -> void:
	if not tcam_aim or not sub_views.has(2):
		return
	var sv: Dictionary = sub_views[2]
	if sv.has("g_to"):                                    # its place, glided (tcam_glide)
		var gk := clampf((_ticks_usec() / 1000.0 - float(sv["g_t0"])) / float(sv["g_gap"]), 0.0, 1.0)
		(sv["cam"] as Camera3D).position = (sv["g_from"] as Vector3).lerp(sv["g_to"], gk)
	if sub_lock <= 0:
		return
	if not (sv["rect"] as TextureRect).visible:
		return
	var node := _live_node(sub_lock)
	if node == null or not is_instance_valid(node) or not node.visible or node.has_meta("player_body"):
		return
	var ez: float
	if node.has_meta("gait") and node.has_meta("ez_s"):
		ez = float(node.get_meta("ez_s"))            # (a suit on its own steps: the game's height, eased)
	elif node.has_meta("sm"):
		ez = float(_unit_drawn(node.get_meta("sm"), _ticks())[3])
	else:
		ez = float(node.get_meta("ez", node.position.y))
	var cam: Camera3D = sv["cam"]
	var d := Vector3(node.position.x, ez + float(node.get_meta("ez_f", 0.0)), node.position.z) - cam.position
	var dist := d.length()
	if dist < 0.05 or dist > 900.0:
		return
	var h := atan2(d.z, d.x)                          # (Godot x, z: the game's x, y)
	cam.rotation = Vector3(atan2(d.y, dist), atan2(-cos(h), -sin(h)), 0.0)
	cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(SUB_FOV) / 2.0) / clampf(dist, 1.0, 16.0)))
	sv["rot"] = cam.rotation


# each soldier's walk in the game (the bridge's GAIT) onto its suit when a GAIT comes; in the co-op guest's window
# (gait_drawn) a suit new in the list takes the last one at once, not at the next GAIT
func _gaits_apply(ents: Dictionary) -> void:
	var fresh := live_gaits_new
	if not fresh and not (guest_win and gait_drawn):
		return
	live_gaits_new = false
	var now := _ticks()
	for idx in live_gaits:
		var ge = ents.get(idx)
		var gn := _live_node(idx) if ge != null and ge[0] == 1 else null
		if gn != null and gn.has_meta("soldier") and (fresh or not gn.has_meta("gk")):
			if not fresh:
				if now - int(live_gaits_t.get(idx, -1000000000)) > GAIT_GIVE_MS:
					continue                         # (from a GAIT long gone: maybe another soldier's, the next one)
				gait_n[3] += 1
			gn.set_meta("gk", live_gaits[idx])


# a packet's place for the target camera (tcam_glide): a new one is reached from where the camera is drawn, over the
# time between the last two new ones (UNIT_GAP); the same one again changes nothing; a jump (another suit, a
# teleport: a unit or more) is taken at once
func _tcam_glide_in(sv: Dictionary, cam: Camera3D, p: Vector3) -> void:
	var nowf := _ticks_usec() / 1000.0
	if sv.has("g_to") and (sv["g_to"] as Vector3).is_equal_approx(p):
		return
	var gap: float = sv.get("g_gap", 16.0)
	if sv.has("g_to") and cam.position.distance_to(p) < 1.0:
		var dt := nowf - float(sv["g_t0"])
		if dt > 0.0 and dt < UNIT_GAP.y * 2.2:
			gap = lerpf(gap, clampf(dt, UNIT_GAP.x, UNIT_GAP.y), 0.25)
		sv["g_from"] = cam.position
	else:
		sv["g_from"] = p
	sv["g_to"] = p
	sv["g_t0"] = nowf
	sv["g_gap"] = gap


func _live_node(idx: int) -> Node3D:
	if live_extra.has(idx):
		return live_extra[idx]
	if live_off >= 0 and idx - live_off >= 0 and idx - live_off < live_nodes.size():
		return live_nodes[idx - live_off]
	return null


func _sub_layer(panel: int) -> int:
	return SUB_HIDE_MATE if panel == 1 else (SUB_HIDE_DRONE if panel == 3 else SUB_HIDE_LAYER)


func _sub_hide(node: Node3D, hide: bool, layer: int = SUB_HIDE_LAYER) -> void:
	if node == null or not is_instance_valid(node) or (node.has_meta("player_body") and layer != PLAYER_LAYER):
		return
	if layer == PLAYER_LAYER:
		node.set_meta("player_body", true)
	var stack: Array = [node]
	while not stack.is_empty():
		var nd = stack.pop_back()
		if nd.has_meta("shadow_twin"):
			continue
		if nd is VisualInstance3D:
			(nd as VisualInstance3D).layers = layer if hide else 1
			if layer == PLAYER_LAYER and hide and nd is MeshInstance3D and not nd.has_meta("twinned"):
				_shadow_twin(nd)
		stack.append_array(nd.get_children())


# The player's body is on a layer the main camera does not draw, and Godot only casts the shadows of what the camera
# draws: each of its pieces gets a twin on the main layer that only casts the shadow (a child: it follows the piece).
func _shadow_twin(mi: MeshInstance3D) -> void:
	mi.set_meta("twinned", true)
	if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		return
	var tw := MeshInstance3D.new()
	tw.set_meta("shadow_twin", true)
	tw.set_meta("own_twin", true)
	tw.mesh = mi.mesh
	tw.material_override = mi.material_override
	tw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	tw.extra_cull_margin = mi.extra_cull_margin
	# a limb's own values (limb.gdshader: its bone's length, a left limb mirrored, a foot). Without them the twin was laid
	# out at its sprite's full length whatever its bone's lean, upright when the bone pointed along the light: walking
	# away from the sun, the legs of the player's shadow stuck out sideways and swung about, far from his feet
	for k in ["bone_px", "mirror", "foot"]:
		var val = mi.get_instance_shader_parameter(k)
		if val != null:
			tw.set_instance_shader_parameter(k, val)
	mi.add_child(tw)


# The player's own shadow only where it holds to his feet. The hills cast no shadow: from a crest, under a low sun,
# his shadow flew over the valley behind and stood alone on the next hill, a figure far away ("I look like I
# levitate", 2026-12-05). Cast when the ray from his head meets the ground within OWN_SHADOW_NEAR times what it would
# take on level ground from his height above it (a jump keeps its shadow), a little less to come back (no flicker).
# (1.5 and 1.3 at first: walking down a gentle slope with the sun behind, the shadow, still at his feet, went out
# at once: "I see my shadow, I barely move and it is gone". 4 times: only the shadow that flies off.)
const OWN_SHADOW_NEAR := Vector2(4.0, 3.5)
const OWN_SHADOW_TALL := 0.4                 # (a suit's height)


func _own_shadow_fit() -> void:
	var pn: Node3D = _player_node()
	if pn == null or not is_instance_valid(pn) or current.is_empty():
		return
	var was: bool = pn.get_meta("own_shadow", true)
	var on := true
	var flat := Vector2(sun_to.x, sun_to.z).length()
	if not photo_on and sun_to.y > 0.02 and flat > 0.001:
		var m: Dictionary = current["map"]
		var head := pn.global_position + Vector3(0.0, OWN_SHADOW_TALL, 0.0)
		var up := maxf(head.y - TNData.height_at(m, head.x, head.z), OWN_SHADOW_TALL)
		var lim := up * flat / sun_to.y * (OWN_SHADOW_NEAR.x if was else OWN_SHADOW_NEAR.y) + 0.2
		on = false
		var t := 0.0
		while t <= lim:                                # (along the ground, away from the sun)
			var p := head - sun_to * (t / flat)
			if p.y <= TNData.height_at(m, p.x, p.z):
				on = true
				break
			t += 0.1
	if on == was:
		return
	pn.set_meta("own_shadow", on)
	if OS.has_environment("TN_DEBUG_OWN_SHADOW"):
		print("own shadow: ", "on" if on else "off", " at ", pn.global_position, " sun ", sun_to)
	var stack: Array = [pn]
	while not stack.is_empty():
		var nd = stack.pop_back()
		if nd.has_meta("own_twin"):
			(nd as Node3D).visible = on
		stack.append_array(nd.get_children())


# The same environment without its fog, for the cameras high above the map (the coop's maps): the live view's depth
# fog begins 35 units away
var env_nofog_cache: Environment


func env_nofog() -> Environment:
	if env_nofog_cache == null:
		env_nofog_cache = env.duplicate()
		env_nofog_cache.fog_enabled = false
	return env_nofog_cache


# A burst suit (6/33): one entity, drawn by the game as a pile of the suit's armour pieces (its limb sprites: torso,
# thighs, shins, arms, feet) lying flat every which way around it, ~0.6 unit across (seen on the running game).
# The entity is thrown up when the soldier dies and bounces to rest (its height: the whole pile follows it). Where
# each piece lies is not decoded: spread from the entity's number. The suit is the game's own, from its burst record
# (the bridge puts it in the heading; -1, not known: the nearest death seen here).
const PILE_RADIUS := 0.3                      # (measured: a compact pile, ~0.5 unit across)
const PILE_SHADE := 0.8                       # lighter than the standing suits (their light grey, on the game)
const PILE_SCALE := 0.0027                    # world units per sprite pixel (measured: smaller than standing suits')


func _live_debris(idx: int, e) -> void:
	var holder: Node3D = live_piles.get(idx)
	var game_suit := int(round(e[6]))
	# the armour the bridge names comes and goes (the dead soldier's record found or not as the entities near the
	# player change: the pile was rebuilt as the default suit, the player's own): a pile keeps the first one named, and
	# one built without (guessed) takes it when it comes; a slot taken by a pile elsewhere starts again
	if holder != null and Vector2(holder.position.x, holder.position.z).distance_to(Vector2(e[3], e[4])) < 1.5:
		var had := int(holder.get_meta("suit_src", -1))
		if had >= 0 or game_suit < 0:
			game_suit = had
	var key := "pile%d" % game_suit
	var m: Dictionary = current["map"]
	if holder == null or holder.get_meta("kind", "") != key:
		if holder != null:
			holder.queue_free()
		var suit := game_suit if game_suit >= 0 and game_suit < TNObjects.MECH_SUIT else 1
		var best := 4.0 if game_suit < 0 else 0.0
		for d in dead_suits:
			var dd: float = Vector2(d[0].x, d[0].z).distance_to(Vector2(e[3], e[4]))
			if dd < best:
				best = dd
				suit = d[1]
		holder = Node3D.new()
		holder.set_meta("kind", key)
		holder.set_meta("suit_src", game_suit)
		world.add_child(holder)
		live_piles[idx] = holder
		var g0 := TNData.height_at(m, e[3], e[4])
		var segs: Array = objects.skeleton(suit) if objects_ok else []
		var k := 0
		for sg in segs:
			var part: int = sg[2]
			var ld: Dictionary = objects.limb(suit, part, pal, pal_key)
			if ld.is_empty():
				continue
			var h1 := float(((idx + 1) * 2654435761 + k * 40503) % 100000) / 100000.0
			var h2 := float(((idx + 7) * 1103515245 + k * 12345) % 100000) / 100000.0
			var h3 := float(((idx + 3) * 69069 + k * 2891336453) % 100000) / 100000.0
			k += 1
			if part != 5 and fmod(h1 * 13.7 + h2 * 5.3, 1.0) > 0.62:
				continue                                     # ~7 pieces, like the game's piles
			var r := PILE_RADIUS * (0.2 + 0.8 * sqrt(h1)) * (0.5 if part == 5 else 1.0)    # the torso nearer the middle
			var a := TAU * h2
			var off := Vector3(r * cos(a), 0.0, r * sin(a))
			var yaw := TAU * h3
			var dir := Vector3(cos(yaw), 0.0, sin(yaw))                   # the piece's bone, lying flat
			var half: float = float(ld["len"]) * PILE_SCALE * 0.5
			var ground := TNData.height_at(m, e[3] + off.x, e[4] + off.z) - g0
			var seg := MeshInstance3D.new()
			seg.mesh = _limb_quad(ld)
			seg.material_override = _limb_mat(suit, part, ld, PILE_SHADE)
			seg.extra_cull_margin = 1.0
			# Y = the bone (lying), X = its front (up: seen from above), from joint a: the piece centred on its spot
			seg.transform = Transform3D(Basis(Vector3.UP * PILE_SCALE, dir * PILE_SCALE, Vector3.UP.cross(dir) * PILE_SCALE),
					off - dir * half + Vector3(0.0, ground + 0.03, 0.0))
			# lying: across the screen, tilted up to ~45 deg either way
			var tilt := (fmod(h1 * 7.31 + h3 * 3.17, 1.0) - 0.5) * 1.6
			var spin0 := (PI * 0.5 if h2 < 0.5 else PI * 1.5) + tilt
			seg.set_instance_shader_parameter("spin", spin0)
			seg.set_meta("rest", seg.position)
			seg.set_meta("spin0", spin0)
			seg.set_meta("fly", Vector3(off.x * 0.5, 0.05 + 0.2 * h3, off.z * 0.5))   # its own flight off the pile
			seg.set_meta("turn", (h1 - 0.5) * 14.0)                               # radians per second, in the air
			holder.add_child(seg)
	# the pile follows its entity: thrown up, then at rest on the ground. In the air (seen on the running game) its
	# pieces fly apart, higher and wider, turning, and fall back together onto the pile. In the air: while its height
	# changes (at rest the game's ground and this one can differ by a few hundredths: a pile left that much above it
	# was taken for flying, its pieces turned for ever)
	var gc := TNData.height_at(m, e[3], e[4])
	var t := _ticks() / 1000.0
	if absf(float(e[5]) - float(holder.get_meta("z", e[5]))) > 0.003:
		holder.set_meta("z_t", t)
	holder.set_meta("z", e[5])
	var flying: bool = t - float(holder.get_meta("z_t", -10.0)) < 0.3
	var lift := maxf(0.0, e[5] - GAME_Z - gc + 0.12) if flying else 0.0
	holder.position = Vector3(e[3], gc + lift, e[4])
	var k2 := clampf(lift / 0.3, 0.0, 1.0)
	for seg in holder.get_children():
		if not seg.has_meta("rest"):
			continue
		var rest: Vector3 = seg.get_meta("rest")
		var fly: Vector3 = seg.get_meta("fly")
		seg.position = rest + fly * k2
		var spin: float = seg.get_meta("spin0")
		if k2 > 0.02:                                   # turning while in the air, keeping its last angle on landing
			spin += float(seg.get_meta("turn")) * (t - float(seg.get_meta("t", t)))
			seg.set_meta("spin0", spin)
		seg.set_meta("t", t)
		(seg as MeshInstance3D).set_instance_shader_parameter("spin", fposmod(spin, TAU))
	holder.visible = true


# A dead soldier: the game does not keep a body, the suit bursts into pieces lying around (type 6/33, see
# _live_debris). The soldier is hidden; where it fell and its suit are kept, for the pieces.
func _make_corpse(node: Node3D, m: Dictionary) -> void:
	node.visible = false
	if node.has_meta("corpse"):
		return
	node.set_meta("corpse", true)
	if node.has_meta("suit"):
		dead_suits.append([node.position, int(node.get_meta("suit"))])
		# its pile awaited (_own_piles); not for the soldiers the game flies away instead (types 0-2, and 13: its
		# pba_dying list, 0x28A140), nor the player's own body (the death camera rides the game's pile), nor one never
		# seen alive here ("lived", _live_place: already dead when Uplink came, as in a game loaded or joined late, its
		# node still where the mission file put it)
		var t := int(node.get_meta("type", -1))
		if t > 2 and t != 13 and node != live_player_node and node.has_meta("lived"):
			pile_wait.append([node.position.x, node.position.z, node.position.y + GAME_Z, int(node.get_meta("suit")), _ticks()])


# A body the game could not make. A killed soldier's suit bursts into a pile (6/33), one of the game's effect objects,
# and it has room for 127 of them (explosions, smoke, shots' dust and sparks, piles: pool 6, 0x2C bytes a record, the
# bridge's FUM REC). In a big fight they can all be in use: the soldier then vanishes with only its sound, no blast,
# no pile (the original game's limit, G19 in Freefall's BUGS.md: about one enemy in ten in its owner's big fights).
# Each soldier killed (_make_corpse) waits PILE_WAIT_MS for a new pile born within PILE_NEAR of where it fell; none:
# Uplink lays its own there (_live_debris, the suit it wore), kept as the game keeps its own (12 burst records, the
# oldest dropped first), until the mission is loaded again or restarted. The mech has no pile in the game (0x282CFC
# returns for suit 11) and no "suit" here: none awaited.
const PILE_WAIT_MS := 500
const PILE_NEAR := 2.0
const OWN_PILE_ID := 0x30000                  # (above any game entity and the co-op guest's ids)
const OWN_PILE_MAX := 12
var pile_wait := []        # [x, y, z, suit, msec, effects in use then] of the soldiers killed whose pile is not seen yet
var piles_seen := {}       # 6/33 entity -> [msec first seen, where (x, y), claimed by a death]
var own_piles := {}        # id -> the entity _live_debris draws for it: [6, 33, 1, x, y, z, suit]
var own_pile_next := OWN_PILE_ID
var own_clock := 0         # the game's clock last seen (gt_clock): back by more than 2 s = the mission restarted


func _own_piles_clear() -> void:
	for id in own_piles:
		if live_piles.has(id) and is_instance_valid(live_piles[id]):
			live_piles[id].queue_free()
		live_piles.erase(id)
	own_piles.clear()
	pile_wait.clear()


func _own_piles(ei: PackedInt32Array, ef: PackedFloat32Array, fx_at: PackedInt32Array) -> void:
	var now := _ticks()
	if gt_clock + 2000 < own_clock:
		_own_piles_clear()
	own_clock = gt_clock
	var cur := {}
	var n6 := 0                                 # the game's effect objects in use (class 6, active: all sent)
	for o in fx_at:
		if ei[o + 1] == 6 and ei[o + 3] != 0:
			n6 += 1
		if ei[o + 1] == 6 and ei[o + 2] == 33 and ei[o + 3] != 0:
			cur[ei[o]] = true
			if not piles_seen.has(ei[o]):
				piles_seen[ei[o]] = [now, Vector2(ef[o + 4], ef[o + 5]), false]
	for idx in piles_seen.keys():
		if not cur.has(idx):
			piles_seen.erase(idx)                   # (its slot may hold a new pile later: a new one then)
	for k in range(pile_wait.size() - 1, -1, -1):
		var w: Array = pile_wait[k]
		if w.size() == 5:
			w.append(n6)                            # (the packet its death was seen in: 127 = the game had no room)
		var at := Vector2(w[0], w[1])
		var mine := false
		for idx in piles_seen:
			var ps: Array = piles_seen[idx]
			if not ps[2] and int(ps[0]) >= int(w[4]) - PILE_WAIT_MS and (ps[1] as Vector2).distance_to(at) < PILE_NEAR:
				ps[2] = true                        # (one pile for one death)
				mine = true
				break
		if mine:
			pile_wait.remove_at(k)
		elif now - int(w[4]) > PILE_WAIT_MS:
			pile_wait.remove_at(k)
			if own_piles.size() >= OWN_PILE_MAX:
				var oldest: int = own_piles.keys().min()
				own_piles.erase(oldest)
				if live_piles.has(oldest) and is_instance_valid(live_piles[oldest]):
					live_piles[oldest].queue_free()
				live_piles.erase(oldest)
			own_piles[own_pile_next] = [6, 33, 1, w[0], w[1], w[2], float(w[3])]
			own_pile_next += 1
			if OS.has_environment("TN_PILE_LOG"):
				print("pile: none from the game at %.1f, %.1f (suit %d, %d effects in use): Uplink's own" % [w[0], w[1], w[3], w[5]])
	for id in own_piles:
		_live_debris(id, own_piles[id])


# The game's vegetation map, as it is now: a tree or bush hit empties its whole 4 x 4 cell (measured: shot tree ->
# its cell's value 3 -> 0), its plants become decor entities (drawn as such). The plants of a cell emptied in the
# game are hidden here.
func _live_vegetation(game_map: PackedByteArray) -> void:
	if veg_values.size() != game_map.size():
		return
	for i in game_map.size():
		if game_map[i] == veg_values[i]:
			continue
		veg_values[i] = game_map[i]
		for it in veg_cells.get(i, []):                 # emptied: hidden; filled again (mission restarted): back
			var mm: MultiMesh = it[0]
			var t0: Transform3D = it[2]
			mm.set_instance_transform(it[1], t0 if game_map[i] != 0 else Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), t0.origin))


# Burnt ground: the game sets bit 0x40 of a vertex's tile where a tree was destroyed or a blast hit (its ground map
# in memory, read by the bridge) and stamps one of its four burn pictures (RESTNOBJ 1164, pictures 1 to 4: black and
# brown, ragged) over the whole ground square of the burnt point (its routine 0x2AC650), lit and hazed with the ground.
# Drawn so here, by the ground's shader (burn_map: one texel per point, 1 + its picture; burn_idx: the pictures' palette
# indices), through the same light and haze rows as the tiles. (They were decals: on a ground drawn in its own colours
# (emission) they no longer showed, and they painted their brown and orange on whatever stood on them, a stump, a
# soldier, a corpse.) Packet: count, then vertex indices (y * 513 + x, game y = Godot z).
var burn_img: Image
var burn_tex: ImageTexture
var burn_pics: Texture2DArray


func _burn_pictures() -> Texture2DArray:
	if burn_pics != null or not objects_ok:
		return burn_pics
	var imgs: Array[Image] = []
	for k in 4:
		var im: Image = objects.sprite_idx(Vector2i(1164, 1 + k))
		if im == null:
			return null
		im.resize(64, 64, Image.INTERPOLATE_NEAREST)
		imgs.append(im)
	burn_pics = Texture2DArray.new()
	burn_pics.create_from_images(imgs)
	return burn_pics


# The burnt points stored in the map (TNData._grid), as the bridge's packet: count, then y * 513 + x.
func _map_burns(m: Dictionary) -> PackedByteArray:
	var b: PackedInt32Array = m["detail"].get("burned", PackedInt32Array())
	var pk := PackedByteArray()
	pk.resize(4 + 4 * b.size())
	pk.encode_u32(0, b.size())
	for k in b.size():
		pk.encode_u32(4 + 4 * k, b[k])
	return pk


func _live_scorch(pk: PackedByteArray) -> void:
	if current.is_empty() or pk == scorch_prev:
		return
	scorch_prev = pk
	var pics := _burn_pictures()
	if pics == null:
		return
	if burn_img == null:
		burn_img = Image.create(513, 513, false, Image.FORMAT_R8)
	burn_img.fill(Color(0, 0, 0))
	var n := mini(pk.decode_u32(0), (pk.size() - 4) / 4)
	for k in n:
		var v := pk.decode_u32(4 + 4 * k)
		if v < 513 * 513:
			burn_img.set_pixel(v % 513, v / 513, Color8(1 + v % 4, 0, 0))
	if burn_tex == null:
		burn_tex = ImageTexture.create_from_image(burn_img)
	else:
		burn_tex.update(burn_img)
	var fp: PackedColorArray = (current["map"]["planet_data"] as Dictionary).get("palette", PackedColorArray())
	for sm in ground_mats:
		if (sm as ShaderMaterial).shader != GROUND or float((sm as ShaderMaterial).get_shader_parameter("grid_n")) != 513.0:
			continue                                    # (the detailed map only: the outer grid's points are 4 apart)
		if (sm as ShaderMaterial).get_shader_parameter("burn_pal") == null and fp.size() >= 256:
			var pimg := Image.create(256, 1, false, Image.FORMAT_RGB8)
			for i in 256:
				pimg.set_pixel(i, 0, fp[i])
			(sm as ShaderMaterial).set_shader_parameter("burn_pal", ImageTexture.create_from_image(pimg))
		(sm as ShaderMaterial).set_shader_parameter("burn_map", burn_tex)
		(sm as ShaderMaterial).set_shader_parameter("burn_idx", pics)
		(sm as ShaderMaterial).set_shader_parameter("has_burn", n > 0)


# Shots (class 5) and their effects (class 6), which the game keeps a fraction of a second in its entity table, at
# their real position (no ground snapping). The laser (5/4) is a bolt flying ~55 u/s straight at the crosshair from
# 1 unit in front of the eye; the game draws it as a red beam from the gun to the bolt. For the player's own shots
# the gun is beside the head, on the side the bolt starts (left for weapons 1-2, right for 3-4); for the others it
# is where the bolt was first seen. Types 28 / 29 are the beam's trail, barely visible in the game (drawn, they were
# a cloud of orange balls); the other class 6 types are the impacts' sparks.
const MUZZLE := Vector3(0.417, -0.089, -0.3)   # camera space, x to the side of the hand that fired (fitted on the game's beam)
const MUZZLE_W := 0.0167                       # half width of the player's beam at the gun and at the bolt (world units)
const BOLT_W := 0.0053
const DUST_DOTS := 20                          # dots drawn for each dust particle, scattered DUST_SPREAD across and
const DUST_SPREAD := 0.04                      # DUST_DROP up and down, most near the middle (radians from the camera:
const DUST_DROP := 0.024                       # measured on the game's HD picture, a laser's impact on the ground is ~100
                                               # dark red pixels in a 40 x 25 pixel cloud from its 8 particles 6/29)
const DUST_PX := 0.0019                        # dust radius per unit of distance: ~2 pixels of the game's HD picture
const DUST_HALO := 0.3                         # share of the dots in the sparse halo, 3 times as wide (its picture)
const SPARK_DOTS := 6                          # the impact's spark (6/8): a few salmon pixels in the cloud's middle
const STREAK := 1.5                            # length of a laser bolt in flight
const FLASH_MS := 25                           # the beam from the gun, as the bolt leaves (the game: 1 frame)
func _live_fx(idx: int, e) -> void:
	var cls: int = e[0]
	var typ: int = e[1]
	var pos0 := Vector3(e[3], e[5] - GAME_Z, e[4])
	if cls == 6 and typ == 29 and smoke_clouds.has(idx):
		return                                          # a smoke grenade's cloud: drawn by _live_smoke
	if cls == 6 and typ == 29 and fx29.get(idx, 7) == 8:
		return                                          # the same smoke from a blown-up tree: its column is drawn
	if cls == 6 and typ == 29 and fx29.get(idx, 7) == 9:
		if fx29.get(-1, 0) == 9:
			return                                      # a jetpack's trail: the game's own particles (_live_parts)
		if puff_seen.get(idx, -10) != live_seen - 1:
			_spawn_puff(pos0, 1.0, 0.0, Vector3.ZERO, 1.0, 1.0, true)   # (an older bridge: a puff, not a shot's red dust)
		puff_seen[idx] = live_seen
		return
	# (an older bridge, which does not say what a 6/29 is: one at the player's feet is taken for his jetpack's smoke.
	# With the particles' kinds known this took the dust that settles at his feet, and a trail's first picture, for
	# his jetpack: puffs born against the camera, a grey veil over the view as soon as he stepped back)
	if cls == 6 and typ == 29 and not part_mode and _live_puff(idx, pos0, e):
		return
	if cls == 6 and typ == 29 and part_mode:
		return                                          # a shot's dust: its own particles (_live_parts)
	if cls == 6 and typ == 33:
		_live_debris(idx, e)
		return
	if cls == 6 and typ == 32:
		shard_seen[idx] = _ticks()                      # (its entity is still there: _shards_prune)
		if shards.has(idx):
			_live_shard(idx, e, shards[idx])            # a piece of a blown-up building
		elif live_fx.has(idx):
			live_fx[idx].visible = false
		return                                          # (never the default orange ball: the yellow circles of #12)
	if cls == 6 and typ == 31 and bolt_mode:
		return                                          # the SIR's lightning: its own lines (_live_bolts)
	if cls == 5 and typ != 10 and beam_mode:
		if SHOT_BALLS.has(typ):
			_live_ball(idx, e)                          # the game's one sprite for these shots
		return                                          # (the others: only what they leave behind them)
	if cls == 5 and typ == 5:
		_live_pulsar(idx, e)
		return
	if cls == 6 and typ == 28 and beam_mode:
		if beams.has(idx):
			_live_beam(idx, beams[idx])                 # the game's own line, from its two ends
		return
	if cls == 6 and typ == 28 and pulsar_dust.has(idx):
		return                                          # a pulsar bolt's trail: drawn with its bolt
	if cls == 6 and _fx_anim(typ):
		_live_anim(idx, typ, Vector3(e[3], e[5], e[4]), int(e[2]) & 4 != 0)
		return
	# kinds: 0 other shot, 1 red beam (laser 5/4), 2 orange spark, 3 red dust (6/29), 4 blue beam (5/11),
	# 5 blue dust (6/28), 6 missile (5/10), 7 red particle shot (5/6), 8 green plasma (5/22 the enemies' slow
	# green streak ~0.35 unit long along its flight, in the planet palette's green; 5/25 its spray), 9 tracer
	# (5/23 machine gun bullet, and 6/7 its fading streak: a thin white line ~0.25 unit long along its flight),
	# 12 grenade (5/2, smoke or blast: thrown in an arc, 0.7-2 s and 3-8 units; was not drawn, only its smoke seen:
	# drawn as the weapon panel shows it, _grenade_mesh, along its flight),
	# matched on the running game
	var kind: int = 0
	if cls == 5:
		kind = {4: 1, 11: 4, 10: 6, 6: 7, 22: 8, 25: 8, 23: 9, 2: 12}.get(typ, 0)
		if kind == 0:
			return                                      # other shots (5/24, 5/26, 5/27 on the hover tanks, 5/29...):
			# nothing the game draws, at most a dot (a 0.8 unit glowing ball hid the walkers in a fight)
		if beam_mode and (kind == 1 or kind == 4):
			return                                      # its beam is the game's own line (6/28, _live_beam)
	else:
		kind = {29: 3, 28: 5, 7: 9, 5: 10, 8: 11}.get(typ, 2)
	var beam := kind == 1 or kind == 4
	var dust := kind == 3 or kind == 5 or kind == 11
	var mi: MeshInstance3D = live_fx.get(idx)
	if mi == null:
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(mi)
		live_fx[idx] = mi
	if mi.get_meta("kind", -1) != kind:
		mi.transform = Transform3D.IDENTITY             # the slot may have held a stretched beam
		if beam:
			mi.mesh = ImmediateMesh.new()               # a ribbon rebuilt every frame from the gun to the bolt
		elif dust:
			mi.mesh = ImmediateMesh.new()               # dust: its scattered dots, rebuilt every frame
		elif kind == 12:
			mi.mesh = _grenade_mesh()                   # its own colours (the material below left off)
		elif kind == 6:
			# the missile: the game's own model (RESTNOBJ 1343 item 1, a dart 0.12 long and 0.014 thick; the only
			# shot it draws as a model: its routine 0x29ACA8). Before: a cone 0.32 long and 0.09 thick
			var md: Dictionary = objects.model(Vector2i(1343, 1), pal, pal_key) if objects_ok else {}
			mi.set_meta("model", not md.is_empty())
			if not md.is_empty():
				mi.mesh = md["mesh"]
			else:
				var cn := CylinderMesh.new()            # (no such model in the files: a little cone, nose ahead)
				cn.top_radius = 0.0
				cn.bottom_radius = 0.007
				cn.height = 0.12
				cn.radial_segments = 6
				cn.rings = 1
				mi.mesh = cn
		else:
			var sp := SphereMesh.new()
			sp.radius = {0: 0.2, 2: 0.05, 3: 0.014, 5: 0.014, 7: 0.02, 8: 0.045, 9: 0.008, 10: 0.02, 12: 0.05}[kind]
			sp.height = sp.radius * {0: 4.0, 8: 8.0, 9: 32.0}.get(kind, 2.0)
			sp.radial_segments = 4 if kind == 3 or kind == 5 else 8
			sp.rings = 2 if kind == 3 or kind == 5 else 4
			mi.mesh = sp
		if beam and not fx_mats.has(kind):
			var bm := ShaderMaterial.new()
			bm.shader = BEAM
			if kind == 4:                               # the ion rifle's blue beam
				bm.set_shader_parameter("core", Color(0.45, 0.6, 1.0))
				bm.set_shader_parameter("edge", Color(0.06, 0.12, 0.45))
			fx_mats[kind] = bm
		if not fx_mats.has(kind):
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			var green := pal[137] if pal.size() > 137 else Color(0.1, 0.8, 0.1)
			m.albedo_color = [Color(1.0, 0.85, 0.6), Color(1.0, 0.12, 0.08), Color(1.0, 0.75, 0.3), Color(1.0, 0.25, 0.15),
					Color(0.15, 0.3, 1.0), Color(0.3, 0.45, 1.0), Color(1.0, 0.72, 0.15), Color(1.0, 0.2, 0.12), green,
					Color(1.0, 0.97, 0.85), Color(0.99, 0.25, 0.25), Color(0.93, 0.6, 0.5), Color(0.2, 0.22, 0.18)][kind]
			m.emission_enabled = kind != 12                 # (the grenade: a dark casing, no glow)
			m.emission = m.albedo_color
			m.emission_energy_multiplier = [4.0, 3.5, 2.5, 3.0, 3.0, 3.0, 2.0, 3.0, 1.3, 2.0, 1.0, 1.0, 0.0][kind]
			if dust:                                    # dust: plain dots of the game's red / blue / salmon, no glow
				m.emission_enabled = false
				m.albedo_color = {3: Color(0.62, 0.0, 0.0), 5: Color(0.3, 0.42, 0.95)}.get(kind, m.albedo_color)
				m.cull_mode = BaseMaterial3D.CULL_DISABLED  # (its dots are quads facing the camera)
			m.disable_fog = true
			fx_mats[kind] = m
		mi.material_override = null if kind == 12 or (kind == 6 and mi.get_meta("model", false)) else fx_mats[kind]
		mi.set_meta("kind", kind)
	# shots, dust and sparks at their true height (the camera is the player's height + the eye's, like the game's
	# view): the units' offset (GAME_Z, their feet below their entity) put a laser's dust trail below its path, a
	# second laser going askew from under the crosshair
	var pos := Vector3(e[3], e[5], e[4])
	var fresh: bool = mi.get_meta("seen", -10) != live_seen - 1    # a new shot in this slot
	mi.set_meta("seen", live_seen)
	if beam:
		var cam := camera.global_transform
		# a new bolt: a new slot, or this one taken again by the next bolt (it jumps back towards the gun)
		var near := pos.distance_to(cam.origin)
		if fresh or not mi.has_meta("tail") or near < float(mi.get_meta("near", 0.0)) - 1.0:
			var rel := cam.affine_inverse() * pos       # where the bolt starts, in camera space
			mi.set_meta("mine", rel.length() < 2.5)
			mi.set_meta("side", -1.0 if rel.x < 0.0 else 1.0)
			mi.set_meta("tail", pos)
			mi.set_meta("born", _ticks())
		mi.set_meta("near", near)
		# the player's own bolt: like the game, one beam from the gun to the bolt for a single game frame as it
		# leaves, then nothing (the bolt flies unseen to its impact; a held trigger fires every 0.125 s and the
		# streak drawn after the flash made two lasers in the air). Others' bolts: a short streak flying on
		var tail: Vector3 = mi.get_meta("tail")
		var w_tail := 0.004
		var w_bolt := 0.004
		if mi.get_meta("mine"):
			if _ticks() - int(mi.get_meta("born")) >= FLASH_MS:
				mi.visible = false
				return
			tail = cam * Vector3(MUZZLE.x * float(mi.get_meta("side")), MUZZLE.y, MUZZLE.z)
			w_tail = MUZZLE_W                           # (fitted on the game's beam: 34 pixels wide at the edge of
			w_bolt = BOLT_W                             # the view, 4 at the bolt, a straight taper)
		elif pos.distance_to(tail) > STREAK:
			tail = pos + (tail - pos).normalized() * STREAK
		var seg := pos - tail
		if seg.length() < 0.05:
			mi.visible = false
			return
		# a ribbon facing the camera, as wide as the game's at both ends
		var across := seg.cross(cam.origin - (tail + pos) * 0.5).normalized()
		var im := mi.mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fx_mats[kind])
		var corners := [[tail - across * w_tail, 0.0], [tail + across * w_tail, 1.0], [pos + across * w_bolt, 1.0],
				[tail - across * w_tail, 0.0], [pos + across * w_bolt, 1.0], [pos - across * w_bolt, 0.0]]
		for c in corners:
			im.surface_set_uv(Vector2(0.0, c[1]))
			im.surface_add_vertex(c[0])
		im.surface_end()
		mi.global_transform = Transform3D.IDENTITY
		mi.extra_cull_margin = 4.0
		mi.visible = true
		return
	if pos.distance_to(camera.position) < (0.3 if dust else 0.05 if kind == 6 and part_mode else 1.5):   # at the gun: inside the cockpit
		mi.visible = false
		return
	if kind == 6 and not part_mode:
		_spawn_puff(pos, 1.4, 0.0, Vector3.ZERO, 1.0, 1.0, true)   # missile: its thick grey smoke trail (the game's own: _live_parts)
	if dust:
		if mi.get_meta("dust_pos", Vector3.INF) != pos:   # a new particle (they do not move): drawn by _dust_update
			mi.set_meta("dust_pos", pos)
			mi.set_meta("dust_born", _ticks())
		mi.global_transform = Transform3D.IDENTITY
		mi.extra_cull_margin = 2.0
	elif kind == 2 or kind == 7 or kind == 10:
		mi.transform = Transform3D(Basis.IDENTITY, pos)
	elif kind == 6:
		# the missile as the game draws it (0x29b3ac): its heading (+0x1B, set once at launch along its horizontal
		# velocity), level for its whole flight (+0x1D stays 0, no roll), from its first frame on
		var yawed := Basis(Vector3.UP, -float(e[6]))
		mi.transform = Transform3D(yawed if mi.get_meta("model", false) else yawed * Basis(Vector3(0, 0, 1), -PI / 2), pos)
	else:                                           # other shots: a bolt along its flight
		var dir := Vector3.ZERO
		if not fresh:
			var prev: Vector3 = mi.get_meta("prev", pos)
			if prev.distance_to(pos) > 0.01 and prev.distance_to(pos) < 20.0:
				dir = (pos - prev).normalized()
		if dir == Vector3.ZERO:
			dir = -camera.global_transform.basis.z
		mi.look_at_from_position(pos, pos + dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
		mi.rotate_object_local(Vector3.RIGHT, PI / 2)   # long axis along the flight
	mi.set_meta("prev", pos)
	mi.visible = true


# The grenade (5/2) as the game's weapon panel shows it: a whitish grey capsule girded with a green band (its long
# axis Y: set along the flight like the other shots)
var grenade_mesh: ArrayMesh


func _grenade_mesh() -> ArrayMesh:
	if grenade_mesh != null:
		return grenade_mesh
	var body := CapsuleMesh.new()
	body.radius = 0.04
	body.height = 0.13
	body.radial_segments = 12
	body.rings = 4
	var band := TorusMesh.new()
	band.inner_radius = 0.036
	band.outer_radius = 0.05
	band.rings = 16
	band.ring_segments = 6
	grenade_mesh = ArrayMesh.new()
	for part in [[body, Color(0.82, 0.83, 0.8)], [band, Color(0.15, 0.62, 0.2)]]:
		grenade_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (part[0] as PrimitiveMesh).get_mesh_arrays())
		var m := StandardMaterial3D.new()
		m.albedo_color = part[1]
		m.roughness = 0.6
		grenade_mesh.surface_set_material(grenade_mesh.get_surface_count() - 1, m)
	return grenade_mesh


# Dust (6/29, 6/28) and sparks (6/8), every frame. The game draws a dust particle (it does not move) as dots of a
# pixel scattered around it, mostly below, drawn again elsewhere when it draws a new random number: near the camera
# they spread over the view's lower left, far away they make a dense cloud at the impact (measured on the game's
# picture; dots right on the particles made a thin second laser along the shot). Scattered again at the game's own
# rate (~30 a second) they moved by jerks next to the view, and kept as long as the game keeps the particle they stayed
# on screen well after a short shot: scattered DUST_HZ times a second here, fewer and fewer over DUST_LIFE seconds.
const DUST_HZ := 60.0
const DUST_LIFE := 0.3


func _dust_update() -> void:
	var now := _ticks()
	var tick := int(now * DUST_HZ / 1000.0)
	var cb := camera.global_transform.basis
	for idx in live_fx:
		var any = live_fx[idx]
		if not is_instance_valid(any):
			continue
		var mi: MeshInstance3D = any
		if mi == null or not mi.visible or not mi.has_meta("dust_pos"):
			continue
		var kind: int = mi.get_meta("kind", -1)
		if not (kind == 3 or kind == 5 or kind == 11) or not mi.mesh is ImmediateMesh:
			continue
		var left := 1.0 - (now - int(mi.get_meta("dust_born"))) / 1000.0 / DUST_LIFE
		if left <= 0.0:
			mi.visible = false                       # (shown again by its next update: hidden again here)
			continue
		var pos: Vector3 = mi.get_meta("dust_pos")
		var d := pos.distance_to(camera.position)
		var hs := d * DUST_PX
		var im := mi.mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, fx_mats[kind])
		var tight := 0.35 if kind == 11 else 1.0        # the spark: its few pixels in the middle
		for j in ceili({11: SPARK_DOTS, 5: 3}.get(kind, DUST_DOTS) * left):   # (the ion beam's blue trail: barely seen)
			var r1 := float(((idx + 1) * 2654435761 + tick * 40503 + j * 7919) % 100000) / 100000.0
			var r2 := float(((idx + 3) * 1103515245 + tick * 12345 + j * 104729) % 100000) / 100000.0
			var r3 := float(((idx + 7) * 69069 + tick * 2891 + j * 31337) % 100000) / 100000.0
			# (a spread of a few pixels of the game whatever the distance: wider than tall, a little below)
			var c := pos + (cb.x * (r1 - 0.5) * 2.0 * DUST_SPREAD + cb.y * ((r2 - 0.55) * 2.0 * DUST_DROP)) * d * (0.25 + 0.75 * r3) * tight * (3.0 if kind == 3 and j % 10 < int(DUST_HALO * 10) else 1.0)
			var q := [c - cb.x * hs - cb.y * hs, c + cb.x * hs - cb.y * hs, c + cb.x * hs + cb.y * hs,
					c - cb.x * hs - cb.y * hs, c + cb.x * hs + cb.y * hs, c - cb.x * hs + cb.y * hs]
			for v in q:
				im.surface_add_vertex(v)
		im.surface_end()


# A shot in flight (class 5). The game has one sprite for all of them (RESTNOBJ 1164 picture 0: a grey ball with four
# yellow studs, 10 x 9 pixels, 0x1555 wide in its 16.16 units: 0.05 unit on its screen, a dot beyond a few units) and
# a model for the missile alone (its routine 0x29ACA8). Seen on the game, picture by picture: the ball is there for
# what is thrown or launched (grenades, shells: the weapons of its table that leave no trail, byte +2 = 0), not for
# the bolts of the weapons with a trail (laser, pulsars, particle beams, railguns, thermal disruptors, ion rifle),
# which show only by what they leave behind them: beams (_live_beam), dust (_live_parts). Before: shapes of Uplink's
# own (a capsule with a green band for a grenade, a red ball, a green streak, a white tracer, bars for the pulsar),
# fitted on pictures of the game when its beams were not read.
const SHOT_BALLS := [2, 3, 8, 13, 14, 17, 21, 28, 29, 30, 31, 32, 33]   # the weapons without a trail (10: the missile's model)
const SHOT_BALL_W := 0.05                        # 0x1555 / 65536 x the sprites' scale (1.2) / 2
var ball_mesh: QuadMesh
var ball_mat: StandardMaterial3D
var ball_key := ""
var ball_ir := false                             # its material holds the infrared picture


func _live_ball(idx: int, e) -> void:
	if ball_mesh == null or ball_key != pal_key:
		var sp: Dictionary = objects.sprite(Vector2i(1164, 0), pal, pal_key) if objects_ok else {}
		if sp.is_empty():
			return
		ball_key = pal_key
		ball_ir = false
		ball_mesh = QuadMesh.new()
		ball_mesh.size = Vector2(SHOT_BALL_W, SHOT_BALL_W * sp["aspect"] * 1.2)   # (the game's pixels: 1.2 x taller than wide)
		ball_mat = StandardMaterial3D.new()
		ball_mat.albedo_texture = sp["texture"]
		ball_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		ball_mat.alpha_scissor_threshold = 0.5
		ball_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		ball_mat.billboard_keep_scale = true
		ball_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ball_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		ball_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		ball_mat.disable_fog = true
	var mi: MeshInstance3D = live_fx.get(idx)
	if mi == null or mi.get_meta("kind", -1) != 14:
		if mi != null:
			mi.queue_free()
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = FX_LAYER
		mi.set_meta("kind", 14)
		world.add_child(mi)
		live_fx[idx] = mi
	mi.mesh = ball_mesh
	mi.material_override = ball_mat
	if _fx_ir(60) != ball_ir:                        # infrared: its sprite through table 60 (_ir_colour)
		ball_ir = not ball_ir
		var bt: Texture2D = objects.sprite(Vector2i(1164, 0), pal, pal_key).get("texture")
		if ball_ir:
			var c60 := PackedColorArray()
			for c in (cur_ir[60] as PackedColorArray):
				c60.append(_screen_exact(c).linear_to_srgb())
			var it := objects.sprite_ir(Vector2i(1164, 0), pal_key + "/fx", 60, c60)
			if it != null:
				bt = it
		ball_mat.albedo_texture = bt
	var pos := Vector3(e[3], e[5], e[4])
	mi.transform = Transform3D(Basis.IDENTITY, pos)
	mi.visible = pos.distance_to(camera.position) > 0.05    # (the game draws it from the gun on: huge for a picture)


# What a shot leaves behind it (class 6 type 29: a particle system of the game's engine): the game's own particles,
# where the game has them ('PART', live_bridge.py poussieres), drawn as the game plots each kind. Kind 7, a shot's
# dust (8 to 32 particles a system, 0.4 s): dots that keep their size on the screen, in the colour the game gives
# them (the dark reds of a laser, the dark blues of an ion rifle). Kinds 10 and 8, the thin smoke of a railgun and
# the puffs of a shell or a missile: flat see-through discs through one of the game's veils, which grow as they come
# near (dust.gdshader). Kind 9, a jetpack's trail: the same discs, 16 pixels of the game's picture wide at one unit
# and single pixels past 4 units (0x2A5A7C; before: smoke puffs of Uplink's own, up to 1.4 units wide, a grey veil
# over the view when the player's own trail was next to the camera). Kind 11, a thermal disruptor's haze: discs that
# warp what is behind them (haze.gdshader).
# Before: for each system red dots scattered at random around its entity whatever the weapon (_dust_update), and
# a shell's smoke taken for a smoke grenade's screen.
const PART_MAX := 1024                           # the game's engine holds no more particles
# a particle's kind -> its disc's width in world units (the game: a disc 40 pixels of its 848 wide at one unit for
# a shell's smoke, 4 for a railgun's, and 413 pixels to the radian; 0: a dot whatever the distance)
const PART_WIDTH := {7: 0.0, 8: 0.097, 9: 0.0388, 10: 0.0097}   # (9, a jetpack's trail: 16 pixels at one unit)
# how far a kind is still a disc: beyond, the game plots the particle as ONE pixel through its veil (0x2A59DC: kind 9
# past 4 units, kind 8 past 10; a soldier's jetpack 5 units away drawn as discs was a grey cloud where the game shows
# a faint speckle)
const PART_FAR := {8: 10.0, 9: 4.0}          # (8: past 10 units, 0x2A5A4E)
const HAZE_WIDTH := 0.24                         # a thermal disruptor's haze (100 pixels at one unit)
# how much of its veil a kind lays: a railgun's 64 particles a system pile up into a white bar at the veil's own
# strength, where the game shows a faint pale streak (seen side by side)
const PART_THIN := {10: 0.25}
# the particles' translucency tables (their "colours" 248 to 255, [0x423230] + 4 c, built at 0x28D4E8): the grey each
# one lays over the picture, and how much (as the code builds them: 248 a thin white veil ... 253 nearly black)
const PART_TINT := {248: Color(0.882, 0.882, 0.882, 0.200), 249: Color(0.813, 0.813, 0.813, 0.304),
		250: Color(0.682, 0.682, 0.682, 0.414), 251: Color(0.506, 0.506, 0.506, 0.349), 252: Color(0.394, 0.394, 0.394, 0.398),
		253: Color(0.098, 0.098, 0.098, 0.561), 254: Color(0.138, 0.138, 0.138, 0.340), 255: Color(0.050, 0.050, 0.050, 0.316)}
const IR_SMOKE := 0.26                           # how far one disc takes the picture towards ir_smoke in infrared
var part_mode := false                          # the bridge sends the particles (an older one: the dots, as before)
var part_node: MultiMeshInstance3D = null       # dots and see-through discs
var haze_node: MultiMeshInstance3D = null       # the thermal disruptor's
var part_px := 0.0019                           # a dot's half size per unit of distance (the lab can tune it)


func _part_cloud(shader: Shader) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = PART_MAX
	mm.visible_instance_count = 0
	node.multimesh = mm
	var sm := ShaderMaterial.new()
	sm.shader = shader
	node.material_override = sm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = FX_LAYER
	node.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))   # (particles anywhere on the map)
	add_child(node)
	return node


func _live_parts(q: PackedByteArray) -> void:
	part_mode = true
	var n := mini(q.decode_u16(4), PART_MAX)
	if part_node == null:
		if n == 0:
			return
		part_node = _part_cloud(DUST)
		haze_node = _part_cloud(HAZE)
	(part_node.material_override as ShaderMaterial).set_shader_parameter("px", part_px)
	var pir := _fx_ir(59) and ir_smoke.a > 0.0       # infrared: the dots through table 59, the discs' own rule (_ir_colours)
	(part_node.material_override as ShaderMaterial).set_shader_parameter("ir_exact", pir)
	var buf := PackedFloat32Array()
	buf.resize(PART_MAX * 16)                        # per particle: a transform (12: its width, its place), a colour (4)
	var hbuf := PackedFloat32Array()
	hbuf.resize(PART_MAX * 16)
	var cols := {}
	var np := 0
	var nh := 0
	for k in n:
		var o := 6 + 14 * k
		var kind := q[o + 13]
		if kind == 8 and fx_smoke != null and fx_smoke.covers(Vector3(q.decode_float(o), q.decode_float(o + 8), q.decode_float(o + 4))):
			continue                                    # a smoke screen's disc: real smoke stands for it (fx_smoke.gd)
		var haze := kind == 11
		var b := (nh if haze else np) * 16
		var w: float = HAZE_WIDTH if haze else maxf(PART_WIDTH.get(kind, 0.0), 0.00001)
		var into := hbuf if haze else buf
		into[b] = w
		into[b + 5] = w if haze else float(PART_FAR.get(kind, 1.0e6))   # (the discs' shader reads it there)
		into[b + 10] = w
		into[b + 3] = q.decode_float(o)
		into[b + 7] = q.decode_float(o + 8)          # (the game's z is up)
		into[b + 11] = q.decode_float(o + 4)
		if haze:
			nh += 1
			continue
		np += 1
		var ci := q[o + 12] + (0 if kind == 7 else 1000 * kind)
		if not cols.has(ci):
			var c: Color = _game_colour(ci) if kind == 7 else PART_TINT.get(q[o + 12], Color(0.6, 0.6, 0.6, 0.3))
			if pir:
				c = _ir_colour(ci, 59) if kind == 7 else Color(ir_smoke.r, ir_smoke.g, ir_smoke.b, IR_SMOKE)
			cols[ci] = Color(c.srgb_to_linear(), c.a * float(PART_THIN.get(kind, 1.0)))
		var cc: Color = cols[ci]
		buf[b + 12] = cc.r
		buf[b + 13] = cc.g
		buf[b + 14] = cc.b
		buf[b + 15] = cc.a
	part_node.multimesh.buffer = buf
	part_node.multimesh.visible_instance_count = np
	part_node.visible = np > 0
	haze_node.multimesh.buffer = hbuf
	haze_node.multimesh.visible_instance_count = nh
	haze_node.visible = nh > 0


# The SIR's lightning (class 6 type 31): the game's own forked lines from the gun ('BOLT', live_bridge.py eclairs:
# each stretch between two of its nodes and its colour, pale lilac fading to dark blue), each a line one pixel of
# the game's picture wide whatever the distance. Before: an orange ball at each of the six effects.
var bolt_mode := false                          # the bridge sends the lightning (an older one: nothing changes)
var bolt_node: MeshInstance3D = null
var bolt_mat: StandardMaterial3D
var bolt_px := 1.0                              # its lines' width, in pixels of the game's picture


func _live_bolts(q: PackedByteArray) -> void:
	bolt_mode = true
	var n := mini(q.decode_u16(4), 2000)
	if bolt_node == null:
		if n == 0:
			return
		bolt_node = MeshInstance3D.new()
		bolt_node.mesh = ImmediateMesh.new()
		bolt_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bolt_node.layers = FX_LAYER
		bolt_node.extra_cull_margin = 16384.0
		bolt_mat = StandardMaterial3D.new()
		bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bolt_mat.vertex_color_use_as_albedo = true
		bolt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		bolt_mat.disable_fog = true
		add_child(bolt_node)
	var im := bolt_node.mesh as ImmediateMesh
	im.clear_surfaces()
	bolt_node.visible = n > 0
	if n == 0:
		return
	var cam := camera.global_transform
	var px := tan(deg_to_rad(camera.fov) * 0.5) / 848.0 * bolt_px     # half a pixel of the game's picture, one unit away
	var cols := {}
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, bolt_mat)
	for k in n:
		var o := 6 + 25 * k
		var p0 := Vector3(q.decode_float(o), q.decode_float(o + 8), q.decode_float(o + 4))
		var p1 := Vector3(q.decode_float(o + 12), q.decode_float(o + 20), q.decode_float(o + 16))
		var across := (p1 - p0).cross(cam.origin - (p0 + p1) * 0.5)
		if across.length() < 1e-9:
			continue
		across = across.normalized()
		var a0: Vector3 = across * p0.distance_to(cam.origin) * px
		var a1: Vector3 = across * p1.distance_to(cam.origin) * px
		var ci := q[o + 24]
		if not cols.has(ci):                              # (infrared: through table 62, _ir_colour)
			cols[ci] = _screen_exact(_ir_colour(ci, 62)) if _fx_ir(62) else _game_colour(ci)
		im.surface_set_color(cols[ci])
		for v in [p0 - a0, p0 + a0, p1 + a1, p0 - a0, p1 + a1, p1 - a1]:
			im.surface_add_vertex(v)
	im.surface_end()


# A beam of the game (class 6 type 28: the laser's flash from the gun to its bolt, the ion rifle's, each bar of a
# pulsar's bolt): the game draws a line between the entity and a second point kept in its record, 0x200 wide in its
# 16.16 units, its core (0xC0) in a colour of its palette and the rest six colours further (colour 0x28: 0x20 inside
# 0x25, 0x50 inside 0xC0). On its screen the line is as wide as a sprite of that size (the same scale: 1.2), so it
# tapers with the distance: ~4 pixels of its 848 at a bolt one unit away, ~30 at the gun beside the eye. Here: a
# ribbon facing the camera between the two points the bridge reads ('BEAM', live_bridge.py rayons), in the game's
# own colours. Before: Uplink's own red and blue beams fitted on pictures, and dots for the rest.
const BEAM_W := 0.0078125                        # 0x200 / 65536
var beam_scale := 1.2                           # (the lab: the beams' width against the game's line)
var beam_min_px := 1.0                          # a beam's least width, in pixels of the game's picture
var beams := {}                                 # 6/28 entity -> [from, to, colour]


# A piece of a blown-up building (class 6 type 32, live_bridge.py debris). The game draws a small slab seen from both
# sides: a rectangle of one of its textures (the more of it the bigger the piece: an eighth of the picture per
# thirty-second of a unit), or its dark grey 0x25 when it has none. The game's rectangle (0x29B730: corners +/-a,
# +/-b in x, y and a fixed +/-0.25 in z, turned by heading +0x1B and pitch +0x1D only): 2a wide, always level and
# across the heading, 2 * sqrt(b^2 + 1/16) long (0.5 to 0.66), the pitch turning it about its width. The third angle
# (+0x1F) is sent but the game never uses it. Before: the default of an effect Uplink did not know, an orange ball
# (the yellow circles of ticket #12).
var shards := {}                                # 6/32 entity -> [texture, half width, b, heading, pitch, (unused)]
# The bridge sends the pieces in every frame that has some, then ONE empty 'DEBR' when the last is gone. Lost (the
# co-op guest's window: an online link drops one-shot packets; seen once even on one PC, the guest kept three entries
# 56 s after a walker's wreck, MISS31, 20/12/2026), the old entries stayed, ready to dress a later piece of the same
# number with a dead one's texture and size. An entry is now dropped once neither a 'DEBR' nor its entity has come for
# SHARD_GONE ms (the entities come with every view, and online a gone entity is told as such).
var shard_seen := {}                            # 6/32 entity -> _ticks() its entry or its entity last came
const SHARD_GONE := 500
var shard_mesh: QuadMesh
var shard_mats := {}


func _live_debr(q: PackedByteArray) -> void:
	shards.clear()
	shard_seen.clear()
	var now := _ticks()
	for k in q.decode_u16(4):
		var o := 6 + 22 * k
		shards[q.decode_s32(o)] = [q.decode_s32(o + 4), q.decode_float(o + 8), q.decode_float(o + 12),
				q.decode_u16(o + 16), q.decode_u16(o + 18), q.decode_u16(o + 20)]
		shard_seen[q.decode_s32(o)] = now


func _shards_prune(now: int) -> void:
	for k in shard_seen.keys():
		if now - int(shard_seen[k]) > SHARD_GONE:
			shard_seen.erase(k)
			shards.erase(k)


func _shard_mat(tex_index: int, ka: int, kb: int) -> StandardMaterial3D:
	var key := "%d/%d/%d/%s" % [tex_index, ka, kb, pal_key]
	if shard_mats.has(key):
		return shard_mats[key]
	var m := StandardMaterial3D.new()
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	var tex: Texture2D = null
	if objects_ok and tex_index >= 0:
		# a piece of a tree or a bush has the plant's own picture, cut out (its colour 0 shows through); a piece of
		# a building one of the models' textures, whole
		var ref: Vector2i = objects.tex_ref.get(tex_index, Vector2i.ZERO)
		if TNObjects.is_sprite(ref):
			var sp: Dictionary = objects.sprite(ref, pal, pal_key)
			if not sp.is_empty():
				tex = sp["texture"]
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = 0.5
		else:
			tex = objects._texture(tex_index, pal, pal_key)
	if tex != null:
		m.albedo_texture = tex
		m.uv1_scale = Vector3(ka / 8.0, kb / 8.0, 1.0)
	else:
		m.albedo_color = pal[0x25] if pal.size() > 0x25 else Color(0.25, 0.25, 0.25)
	shard_mats[key] = m
	return m


func _live_shard(idx: int, e, d: Array) -> void:
	var a: float = d[1]
	var b: float = d[2]
	var mi: MeshInstance3D = live_fx.get(idx)
	if a <= 0.0:                                     # (no width: nothing to see; b = 0 is a 2a x 0.5 strip)
		if mi != null:
			mi.visible = false
		return
	if shard_mesh == null:
		shard_mesh = QuadMesh.new()
		shard_mesh.size = Vector2(1.0, 1.0)
	if mi == null or mi.get_meta("kind", -1) != 32:
		if mi != null:
			mi.queue_free()
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("kind", 32)
		mi.mesh = shard_mesh
		world.add_child(mi)
		live_fx[idx] = mi
	mi.material_override = _shard_mat(int(d[0]), int(round(a * 32.0)), int(round(b * 32.0)))
	# the game's axes: x, y on the ground, z up (Uplink's: x, up, y). Its model axes turned by heading and pitch
	# (rotation order 1, no third angle): X across the heading, Y and Z in the vertical plane of the heading. The
	# corners: +/-U +/-V, U = a X (half width), V = b Y + 0.25 Z (half length); the texture's u across the width
	var h := TAU * float(d[3]) / 65536.0
	var p := TAU * float(d[4]) / 65536.0
	var gx := Vector3(-sin(h), cos(h), 0.0)
	var gy := Vector3(sin(p) * cos(h), sin(p) * sin(h), -cos(p))
	var gz := Vector3(cos(p) * cos(h), cos(p) * sin(h), sin(p))
	var u := gx * a
	var v := gy * b + gz * 0.25
	var c0 := Vector3(u.x, u.z, u.y) * -2.0
	var c1 := Vector3(v.x, v.z, v.y) * 2.0
	mi.transform = Transform3D(Basis(c0, c1, c0.cross(c1).normalized()), Vector3(e[3], e[5], e[4]))
	mi.visible = true
var beam_mode := false                          # the bridge sends the beams (an older one: Uplink's own, as before)
var beam_mats := {}
# A beam at the gun (the player's laser: the thick red line from the gun to the bolt) is in the game for ONE of its
# pictures, then the bolt is far and its line a few pixels. The bridge reads the game faster than Uplink draws: when
# that picture's beams and the next one's came between two of Uplink's views, only the next one's were drawn and the
# shot showed no beam at all. Each beam near the eye is noted as it comes and drawn in the next view if the game's
# state then no longer has it. TN_BEAM_HOLD (milliseconds, default 0: as the game) keeps it on screen that long, for
# those who find a sixtieth of a second too short (the game at its 1996 pace showed it for about 50).
const BEAM_FLASH_NEAR := 2.5                    # how near the eye (units)
const BEAM_FLASH_LONG := 0.05                   # not a pulsar bolt's bars (0.02 long, a chain of them)
var beam_hold := maxi(0, int(OS.get_environment("TN_BEAM_HOLD")))
var beam_flash := []                            # [6/28 entity, beam, msec it came, drawn]
const GUN_FLASH_ID := 0x10000                   # co-op guest: his gun's beam the bridge adds (coop_gun_flash.py), no
                                                # entity of the game: drawn once as it comes, like the gun beam above
const BEAM_MISSED_ID := 0x20000                 # co-op guest: a beam of the host's game that came and went between two
												# of his views ('BEAX', coop_guest.py extras): drawn once, wherever


# 'BEAX': those beams, noted to be drawn once with the next view (_beam_flashes: never the game's state, never his gun)
func _beam_missed(q: PackedByteArray) -> void:
	var now := _ticks()
	for k in q.decode_u16(4):
		if beam_flash.size() >= 128:
			break
		var o := 6 + 29 * k
		beam_flash.append([BEAM_MISSED_ID, [Vector3(q.decode_float(o + 4), q.decode_float(o + 12), q.decode_float(o + 8)),
				Vector3(q.decode_float(o + 16), q.decode_float(o + 24), q.decode_float(o + 20)), q[o + 28]], now, false])


func _beam_flash_note(idx: int) -> void:
	var b: Array = beams[idx]
	var eye := camera.global_position
	if (b[0] as Vector3).distance_to(b[1]) < BEAM_FLASH_LONG or (idx < GUN_FLASH_ID and 			minf((b[0] as Vector3).distance_to(eye), (b[1] as Vector3).distance_to(eye)) > BEAM_FLASH_NEAR):
		return                                          # (the co-op guest's gun piece wherever it is: the host's
														# window draws it too, far from its own eye)
	for f in beam_flash:                                # (the same state, sent again while the game holds it)
		if f[0] == idx and (f[1][0] as Vector3) == (b[0] as Vector3) and (f[1][1] as Vector3) == (b[1] as Vector3):
			return
	if beam_flash.size() < 64:
		beam_flash.append([idx, b, _ticks(), false])
	if idx < GUN_FLASH_ID and beam_held_on:
		_beam_held_shot(b)


# with each view: the noted beams the game's state no longer has, not drawn yet (or held: TN_BEAM_HOLD)
func _beam_flashes() -> void:
	var now := _ticks()
	var keep := []
	# (co-op guest: his own shot's flash drawn in his camera, coop_motion.gd own_shot; first, so that the game's pieces
	# it stands for are known before any is drawn)
	var own: bool = coop_motion != null and guest_win and coop_motion.own_ready()
	if own:
		for f in beam_flash:
			if (int(f[0]) == GUN_FLASH_ID + 1 or int(f[0]) == GUN_FLASH_ID + 2) and not f[3]:
				var c = beams.get(f[0])
				if c != null and (c[0] as Vector3) == (f[1][0] as Vector3) and (c[1] as Vector3) == (f[1][1] as Vector3):
					f[3] = coop_motion.own_shot(f[1], int(f[0]) - GUN_FLASH_ID)
	for f in beam_flash:
		var b: Array = f[1]
		var cur = beams.get(f[0])
		var same: bool = cur != null and (cur[0] as Vector3) == (b[0] as Vector3) and (cur[1] as Vector3) == (b[1] as Vector3)
		if own and (int(f[0]) == GUN_FLASH_ID + 1 or int(f[0]) == GUN_FLASH_ID + 2):
			if same:
				keep.append(f)                              # (his flash stands for it: never in the world)
			continue
		if own and int(f[0]) >= BEAM_MISSED_ID and not f[3] and coop_motion.own_hidden_piece(b):
			f[3] = true                                     # (a piece of his flash's first chain: not drawn)
			keep.append(f)
			continue
		if same and int(f[0]) >= GUN_FLASH_ID and int(f[0]) < BEAM_MISSED_ID:
			if not f[3] or now - int(f[2]) < beam_hold:   # (sent again while it lasts: drawn once, or held)
				f[3] = true
				_live_beam(-1 - keep.size(), b)
				if coop_motion != null:
					coop_motion.gun_beam(-1 - keep.size(), b, int(f[0]) - GUN_FLASH_ID)   # (kept on his gun as his view goes on)
			keep.append(f)
		elif same:
			f[3] = true                                 # in this view as it is (_live_beam)
			keep.append(f)
		elif not f[3] or now - int(f[2]) < beam_hold:
			f[3] = true
			_live_beam(-1 - keep.size(), b)
			_beam_follow(-1 - keep.size(), b)
			keep.append(f)
	beam_flash = keep


# A co-op guest who watches the host: a beam of the host's gun drawn on its own (no longer in the game's state, or one
# that came and went between two views) came with the view his camera eases to, and was drawn where that view has it
# while his camera was still on its way: in the air (the host's jets, fast) its gun end floated half a metre to a metre
# off the host's gun (12/12/2026). Its gun end now kept on his eased camera (coop_motion.gd gun_beam), its far end in
# the world. Only one that starts at that view's eye (BEAM_EYE_NEAR): not a squadmate's next to him.
const BEAM_EYE_NEAR := 0.6
func _beam_follow(idx: int, b: Array) -> void:
	if coop_motion == null or not guest_win or not bool(coop_motion.get("follow")):
		return
	if bool(coop_motion.get("anchor")) and bool(coop_motion.get("on")):
		return                                          # (drawn from its own picture instead: coop_motion.gd anchor)
	if coop_hud_node == null or not is_instance_valid(coop_hud_node) or int(coop_hud_node.state) == 0:
		return
	if (b[0] as Vector3).distance_to(cam_to[0]) < BEAM_EYE_NEAR:
		coop_motion.gun_beam(idx, b)
	elif (b[1] as Vector3).distance_to(cam_to[0]) < BEAM_EYE_NEAR:   # (the game's beam the other way round)
		coop_motion.gun_beam(idx, [b[1], b[0], b[2]])


func _game_colour(i: int) -> Color:
	if hud_pal_img != null and hud_version > 0:
		return hud_pal_img.get_pixel(i & 0xFF, 0)
	return pal[i & 0xFF] if pal.size() > (i & 0xFF) else Color(1.0, 0.0, 0.0)


# The effects in the game's infrared view. The game draws everything through its 2D library's colour table (the
# canvas's fill table, [0x44B1A0] + 0x24): the planet's table 59 unless a draw swaps it. From its code:
# - an effect's sprite (the animated ones: sparks, blasts, fireballs, flames; 0x29BE78): table 60, or 62 for a "hot"
#   effect (flag 0x40 of its record, set where it is born from the impact's definition; the bridge sends it as bit 2
#   of the entity's state) - _spawn_anim, anim.gdshader;
# - a beam (6/28, 0x29DE8C) and a dust particle (kind 7, 0x2A6478): plain colours through the table in place, 59 -
#   _live_beam, _live_parts;
# - the see-through discs (smoke): see _ir_colours - _live_parts, puff.gdshader;
# - the SIR's lightning (0x2B3898): table 62 - _live_bolts;
# - a shot's ball (class 5: never hot): table 60 - _live_ball.
# i: the game's colour, table: 59 to 62; the colour it shows in infrared.
func _ir_colour(i: int, table: int) -> Color:
	return cur_ir[table][i & 0xFF]


func _fx_ir(table: int) -> bool:
	return fx_ir and ir_on and cur_ir.has(table)


# A see-through effect's veils (its pixels 248 and 249: a blast's smoke, its flash) in infrared. The game's span
# routine with a colour table (0x332941) writes table[veil[what is behind]], and a veil's table (0x2F1C64, built at
# the mission's start from the planet's palette) is the palette colour nearest to veil x opacity + behind x
# (1 - opacity) x veil / 64, "behind" being the planet's own colour at that index: under the infrared colours
# (176-230) that is unrelated to how bright they are, so the veil is no veil there but an opaque mottled patch. Here:
# an opaque patch of the mean of what that gives over the 55 infrared colours.
var ir_veil_cache := {}


func _ir_veils(table: int) -> Dictionary:
	var key := "%s/%d" % [pal_key, table]
	if ir_veil_cache.has(key):
		return ir_veil_cache[key]
	var out := {}
	for veil in [[248, 240.0 / 256.0, 0.5], [249, 224.0 / 256.0, 0.25]]:
		var k: float = veil[1]
		var o: float = veil[2]
		var sum := Vector3.ZERO
		for d in range(176, 231):
			var c: Color = pal[d]
			var b := Vector3(k * o + c.r * (1.0 - o) * k, k * o + c.g * (1.0 - o) * k, k * o + c.b * (1.0 - o) * k)
			var best := 0
			var bd := 1e9
			for i in 256:
				var e: Color = pal[i]
				var dd := Vector3(e.r, e.g, e.b).distance_squared_to(b)
				if dd < bd:
					bd = dd
					best = i
			var ic: Color = cur_ir[table][best]
			sum += Vector3(ic.r, ic.g, ic.b)
		sum /= 55.0
		out[veil[0]] = Color(sum.x, sum.y, sum.z, 1.0)
	ir_veil_cache[key] = out
	return out


# A colour of the game as the linear colour that shows it on the screen through the view's adjustments (the shaders'
# tn_game_colour, tn_haze.gdshaderinc): for the materials that are no shader of ours.
func _screen_exact(c: Color) -> Color:
	var v := Vector3(c.r, c.g, c.b)
	var b := 1.0
	if live and env.adjustment_enabled:
		var m := (v.x + v.y + v.z) / 3.0
		v = Vector3(m, m, m) + (v - Vector3(m, m, m)) / maxf(env.adjustment_saturation, 0.01)
		v = Vector3(0.5, 0.5, 0.5) + (v - Vector3(0.5, 0.5, 0.5)) / maxf(env.adjustment_contrast, 0.01)
		b = maxf(env.adjustment_brightness, 0.01)
	var lin := Color(clampf(v.x, 0.0, 1.0), clampf(v.y, 0.0, 1.0), clampf(v.z, 0.0, 1.0)).srgb_to_linear()
	return Color(lin.r / b, lin.g / b, lin.b / b, c.a)


func _live_beam(idx: int, b: Array) -> void:
	if held_mi != null and held_mi.visible and _beam_at_gun(b):
		return                                          # the held beam stands for it (_beam_held_shot)
	var mi: MeshInstance3D = live_fx.get(idx)
	if idx >= 0 and coop_motion != null and coop_motion.own_hide.has(idx) and coop_motion.own_hidden(idx):
		if mi != null:                                  # (co-op guest: his own shot's flash stands for it, coop_motion.gd)
			mi.visible = false
		return
	if mi == null or mi.get_meta("kind", -1) != 13:
		if mi != null:
			mi.queue_free()
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.mesh = ImmediateMesh.new()
		mi.layers = FX_LAYER
		mi.set_meta("kind", 13)
		world.add_child(mi)
		live_fx[idx] = mi
	_beam_ribbon(mi, b, Transform3D.IDENTITY)
	mi.global_transform = Transform3D.IDENTITY
	mi.extra_cull_margin = 4.0
	mi.visible = true


# a beam's ribbon facing the camera, its corners through "into" (the held beam: into the camera's own space)
func _beam_ribbon(mi: MeshInstance3D, b: Array, into: Transform3D) -> void:
	var col: int = b[2]
	if not beam_mats.has(col):
		var bm := ShaderMaterial.new()
		bm.shader = BEAM
		bm.set_shader_parameter("core_frac", 0x50 / float(0xC0) if col == 0x28 else 0xC0 / float(0x200))
		beam_mats[col] = bm
	var mat: ShaderMaterial = beam_mats[col]
	var bir := _fx_ir(59)                            # infrared: its two colours through table 59 (_ir_colour)
	mat.set_shader_parameter("ir_exact", bir)
	mat.set_shader_parameter("core", _ir_colour(0x20 if col == 0x28 else col, 59) if bir else _game_colour(0x20 if col == 0x28 else col))
	mat.set_shader_parameter("edge", _ir_colour(0x25 if col == 0x28 else col + 6, 59) if bir else _game_colour(0x25 if col == 0x28 else col + 6))
	var hw := BEAM_W * (0xC0 / float(0x200) if col == 0x28 else 1.0) * beam_scale * 0.5
	var p0: Vector3 = b[0]
	var p1: Vector3 = b[1]
	var cam := camera.global_transform
	var seg := p1 - p0
	var across := seg.cross(cam.origin - (p0 + p1) * 0.5)
	if seg.length() < 0.001 or across.length() < 1e-9:  # no length (or seen end on): a dot of its width
		across = cam.basis.x
		p0 -= cam.basis.y * hw
		p1 = p0 + cam.basis.y * hw * 2.0
	across = across.normalized()
	# never thinner than a pixel of the game's picture (848 across its view): far away its line keeps that width
	var px := tan(deg_to_rad(camera.fov) * 0.5) / 848.0 * beam_min_px
	var a0: Vector3 = across * maxf(hw, p0.distance_to(cam.origin) * px)
	var a1: Vector3 = across * maxf(hw, p1.distance_to(cam.origin) * px)
	var im := mi.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for c in [[p0 - a0, 0.0], [p0 + a0, 1.0], [p1 + a1, 1.0], [p0 - a0, 0.0], [p1 + a1, 1.0], [p1 - a1, 0.0]]:
		im.surface_set_uv(Vector2(0.5, c[1]))
		im.surface_add_vertex(into * (c[0] as Vector3))
	im.surface_end()


# The held beam. The game's laser is a string of shots, one every 0.125 s while the trigger is held, each showing its
# beam for one picture: at Uplink's pace a flicker ("stutter", "a-coups"). From the second shot of a string the beam
# stays on screen until the next one is due: the last shot's own line, kept where it was in the view (a child of the
# camera: it turns with the look), gone a moment after the last shot. What the shots do is the game's, unchanged.
# Off unless TN_BEAM_HELD=1: the game's own beam.
const HELD_STRING := 450                        # ms: two shots closer than this are one string
const HELD_GUN := 0.3                           # a shot's first piece: its end this near the eye (units)
const HELD_FAR := 40.0                          # the held beam's length when nothing tells where the shots end
var beam_held_on := OS.get_environment("TN_BEAM_HELD") == "1"   # (off: he tried it and wanted the game's own beam back, 06/12/2026)
var held_mi: MeshInstance3D
var held_t := -100000                           # the last shot of the player's gun (msec)
var held_for := 0                               # how long its beam is held (ms)
var held_ends := []                             # its two ends in the camera's space
var held_gun := Vector3.ZERO                    # the gun's end of the beam in the camera's space (learnt)
var held_cam := Vector3.ZERO
var held_cam_t := 0
var held_reach := HELD_FAR                      # how far the last shot went (fx_marks: its impact) ...
var held_reach_t := -100000                     # ... and when


# a piece of the game's beam the held beam stands for: lying along it
func _beam_at_gun(b: Array) -> bool:
	if held_ends.size() != 2:
		return false
	var mid: Vector3 = camera.global_transform.affine_inverse() * (((b[0] as Vector3) + (b[1] as Vector3)) * 0.5)
	var e0: Vector3 = held_ends[0]
	var d: Vector3 = ((held_ends[1] as Vector3) - e0).normalized()
	var t := (mid - e0).dot(d)
	return t > -0.5 and (mid - e0 - d * t).length() < 0.12 + 0.03 * t


# The game's beam is a chain of short pieces leaving the gun (4 a picture, 0.13 to 0.9 unit from the eye in the
# first): the piece nearest the eye tells a new shot, and the chain's line is from its near end through its far end
func _beam_held_shot(b: Array) -> void:
	var eye := camera.global_position
	var g: Vector3 = b[0]
	var f: Vector3 = b[1]
	if f.distance_to(eye) < g.distance_to(eye):
		g = b[1]
		f = b[0]
	if g.distance_to(eye) > HELD_GUN or g.distance_to(f) < BEAM_FLASH_LONG:
		return
	var now := _ticks()
	var gap := now - held_t
	if gap < 40:
		return                                          # (the same shot, sent again)
	held_t = now
	var inv := camera.global_transform.affine_inverse()
	var e0: Vector3 = inv * g
	var way: Vector3 = (inv.basis * (f - g)).normalized()
	# where the gun is in the view: learnt while he stands or walks. In a jump the game's shot is a picture behind
	# where the eye already is (a tenth of a unit, as much as the gun is from the eye): its line came out anywhere
	var cam_at := camera.global_position
	var speed := cam_at.distance_to(held_cam) / maxf((now - held_cam_t) / 1000.0, 0.001)
	held_cam = cam_at
	held_cam_t = now
	if held_gun.x * e0.x < 0.0:
		held_gun = Vector3.ZERO                         # (the other hand's gun)
	if held_gun == Vector3.ZERO or (speed < 1.2 and e0.distance_to(held_gun) < 0.08):
		held_gun = e0 if held_gun == Vector3.ZERO else held_gun.lerp(e0, 0.3)
	if e0.distance_to(held_gun) > 0.03:
		e0 = held_gun
	var reach := held_reach if now - held_reach_t < HELD_STRING else HELD_FAR
	var e1: Vector3 = e0 + way * maxf(reach - 0.1, 1.0)
	e0 -= way * 0.4                                     # (from behind the eye: no gap at the view's edge)
	if gap >= HELD_STRING:
		held_ends = []                                  # a string's first shot: the game's own flash
		return
	held_ends = [e0, e1]
	held_for = clampi(int(gap * 1.6), 150, HELD_STRING)
	if held_mi == null or not is_instance_valid(held_mi):
		held_mi = MeshInstance3D.new()
		held_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		held_mi.mesh = ImmediateMesh.new()
		held_mi.layers = FX_LAYER
		held_mi.extra_cull_margin = 4.0
		camera.add_child(held_mi)
	var cam := camera.global_transform
	_beam_ribbon(held_mi, [cam * e0, cam * e1, b[2]], inv)
	held_mi.transform = Transform3D.IDENTITY
	held_mi.visible = true


func _beam_held_tick() -> void:
	if held_mi != null and held_mi.visible and _ticks() - held_t > held_for:
		held_mi.visible = false
		held_ends = []


# The pulsar (5/5): five bolts in a quincunx, each trailed by a few 6/28 particles flying with it (0.03-0.12 unit
# behind). The game draws the bolt and each of its particles as a small bar lying flat on the screen, a light red
# core (252,64,64) in a dark red outline (123,1,1), ~0.022 x 0.012 unit: each bolt makes a short chain of bars
# (measured on its picture). Its impacts (6/5): small light red marks.
const PULSAR_BAR := Vector2(0.011, 0.006)        # half size of a pulsar bar (world units)
var pulsar_parts := {}                          # pulsar bolt index -> its particles this frame (bolt first)
var pulsar_dust := {}                           # 6/28 particles trailing a pulsar bolt: not drawn as dust
var pulsar_mat: ShaderMaterial


func _pulsar_trails(ei: PackedInt32Array, ef: PackedFloat32Array, fx_at: PackedInt32Array) -> void:
	pulsar_parts.clear()
	pulsar_dust.clear()
	for o in fx_at:                                     # (the packet's shots and effects: _live_units)
		if ei[o + 1] == 5 and ei[o + 2] == 5 and ei[o + 3] != 0:
			pulsar_parts[ei[o]] = [Vector3(ef[o + 4], ef[o + 6], ef[o + 5])]
	if pulsar_parts.is_empty() or beam_mode:            # (its 6/28 are the game's own lines then: _live_beam)
		return
	for o in fx_at:
		if not (ei[o + 1] == 6 and ei[o + 2] == 28 and ei[o + 3] != 0):
			continue
		var idx := ei[o]
		var p := Vector3(ef[o + 4], ef[o + 6], ef[o + 5])
		var best := -1
		var bd := 0.4
		for b in pulsar_parts:
			var d: float = p.distance_to(pulsar_parts[b][0])
			if d < bd:
				bd = d
				best = b
		if best >= 0:
			pulsar_dust[idx] = true
			pulsar_parts[best].append(p)


func _live_pulsar(idx: int, e) -> void:
	var mi: MeshInstance3D = live_fx.get(idx)
	if mi == null or mi.get_meta("kind", -1) != 11:
		if mi != null:
			mi.queue_free()
		mi = MeshInstance3D.new()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.mesh = ImmediateMesh.new()
		mi.set_meta("kind", 11)
		world.add_child(mi)
		live_fx[idx] = mi
	if pulsar_mat == null:
		pulsar_mat = ShaderMaterial.new()
		pulsar_mat.shader = BEAM
		pulsar_mat.set_shader_parameter("core", Color(0.988, 0.251, 0.251))
		pulsar_mat.set_shader_parameter("edge", Color(0.482, 0.004, 0.004))
		pulsar_mat.set_shader_parameter("core_frac", 0.4)
		pulsar_mat.set_shader_parameter("core_frac_x", 0.75)
	var cam := camera.global_transform
	var bx := cam.basis.x * PULSAR_BAR.x
	var by := cam.basis.y * PULSAR_BAR.y
	var parts: Array = pulsar_parts.get(idx, [Vector3(e[3], e[5], e[4])]).filter(func(c): return c.distance_to(cam.origin) >= 0.25)
	if parts.is_empty():                              # all of it at the gun: nothing to draw (an empty surface is an error)
		mi.visible = false
		return
	var im := mi.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, pulsar_mat)
	for c in parts:
		for v in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
			im.surface_set_uv(Vector2(v[0] * 0.5 + 0.5, v[1] * 0.5 + 0.5))
			im.surface_add_vertex(c + bx * v[0] + by * v[1])
	im.surface_end()
	mi.global_transform = Transform3D.IDENTITY
	mi.extra_cull_margin = 2.0
	mi.visible = true


# Type 6/29 is a smoke puff: the jetpack drops one at the player's feet every frame, the laser a few along its
# trail. The game keeps the entity only a moment, so each new one starts a puff that lives on its own here.
const PUFF_LIFE := 1.2
var puff_seen := {}

# Effects the game draws as an animation (class 6: impacts, sparks, splashes, blasts, flames): its own table, read
# in the player's files (tn_objects.gd, fx_def): for each type its animation, drawn as wide as the type's sprite
# whatever the bitmap's size and anchored on the entity, a frame's time, played once or looping. The game keeps the
# entity as long as its animation plays: here each new entity starts the animation, which plays on its own (a
# looping one lives and moves with its entity). 23 is also a tree blown up: its black smoke comes with it.
# (Before: four types fitted by eye, two of them on another type's animation and two half their size, the 24
# others a small orange ball.)
const FX_GAP_MS := 150           # an entity not seen for that long, then seen again in its slot: a new effect
var fx_scale := 1.0 / 1.1        # the effects' scale against their width (SPRITE_SCALE: the same routine draws them)
var anims := []                  # [node, start msec, duration in s (0: looping), its entity]
var smoke_pending := []          # blasts (6/23) waiting to know whether a suit burst there: [position, msec]
var anim_seen := {}              # entity -> [msec last seen, type, position, its looping node or null]
var anim_mats := {}              # type -> [material, mesh, duration]
var anim_frames := {}            # entity -> the frame the game shows of its animation ('ANIM'; none: Uplink's own clock)


func _fx_anim(typ: int) -> bool:
	return objects_ok and not objects.fx_def(typ).is_empty()


func _live_anim(idx: int, typ: int, pos: Vector3, hot := false) -> void:
	var now := _ticks()
	var seen = anim_seen.get(idx)
	var fresh: bool = seen == null or seen[1] != typ or now - int(seen[0]) > FX_GAP_MS or (seen[2] as Vector3).distance_to(pos) > 0.5
	var node: MeshInstance3D = null
	if not fresh and seen != null and is_instance_valid(seen[3]):   # (a looping node ended by _anims_update is freed)
		node = seen[3]
	if fresh:
		node = _spawn_anim(pos, typ, idx)
		if typ == 23 and not smoke_pending.any(func(s): return (s[0] as Vector3).distance_to(pos) < 0.5):
			smoke_pending.append([Vector3(pos.x, pos.y - GAME_Z, pos.z), now])   # a tree's black smoke, unless it was a soldier (see below)
	elif node != null and is_instance_valid(node):
		node.position = pos                             # (it moves with its entity: a blast's fireballs, flames)
	if node != null and is_instance_valid(node) and node.get_meta("hot", false) != hot:
		node.set_meta("hot", hot)                       # a hot effect: its own table in infrared (_ir_colour)
		node.set_instance_shader_parameter("hot", 1.0 if hot else 0.0)
	anim_seen[idx] = [now, typ, pos, node]


# Starts the animation of an effect; returns its node (it follows its entity: a blast's fireballs fly apart).
func _spawn_anim(pos: Vector3, typ: int, idx := -1) -> MeshInstance3D:
	var fd: Dictionary = objects.fx_def(typ) if objects_ok else {}
	if fd.is_empty():
		return null
	if not _anim_mat(typ, fd):
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = anim_mats[typ][1]
	mi.material_override = anim_mats[typ][0]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = FX_LAYER                             # (a burn mark under it darkened it)
	mi.extra_cull_margin = 2.0
	mi.position = pos
	world.add_child(mi)
	anims.append([mi, _ticks(), anim_mats[typ][2], idx])
	return mi


# An effect's material and quad, made once per mission (its frames in the mission's palette, and in infrared): 12 to
# 29 ms each, its pictures turned into a texture array pixel by pixel. Made on its first blast, several new kinds in
# one picture stopped Uplink for 60 to 120 ms near the destructions (measured 09/12/2026): now made at the start of
# the mission, one kind per picture (_anims_warm; TN_FX_WARM=0: on the first blast, as before).
func _anim_mat(typ: int, fd: Dictionary) -> bool:
	if anim_mats.has(typ):
		return not anim_mats[typ].is_empty()
	var ad: Dictionary = objects.anim(fd["res"], pal, pal_key)
	if ad.is_empty():
		anim_mats[typ] = []
		return false
	var am := ShaderMaterial.new()
	am.shader = ANIM_SOFT if ad.get("soft", false) else ANIM
	var frames: int = mini(ad["frames"], fd["frames"])
	var fps: float = 1000.0 / fd["ms"]
	am.set_shader_parameter("frames", ad["tex"])
	am.set_shader_parameter("frame_count", frames)
	am.set_shader_parameter("fps", fps)
	am.set_shader_parameter("loop", fd["loop"])
	if live and fx_ir and cur_ir.has(60) and cur_ir.has(62):   # infrared: its frames through tables 60 and 62
		var a60: Dictionary = objects.anim(fd["res"], cur_ir[60], pal_key + "/ir60", _ir_veils(60))
		var a62: Dictionary = objects.anim(fd["res"], cur_ir[62], pal_key + "/ir62", _ir_veils(62))
		if not a60.is_empty() and not a62.is_empty():
			am.set_shader_parameter("frames_ir", a60["tex"])
			am.set_shader_parameter("frames_hot", a62["tex"])
			am.set_shader_parameter("has_ir", true)
	var sc: float = fd["width"] * fx_scale / ad["size"].x     # world units per pixel of its bitmap
	var w: float = ad["size"].x * sc
	var h: float = ad["size"].y * sc
	var a: Vector2 = ad["anchor"] * sc
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
		st.set_uv(c)
		st.add_vertex(Vector3(c.x * w - a.x, a.y - c.y * h, 0.0))
	am.set_shader_parameter("mid_y", a.y - h * 0.5)        # (its middle: steep_face.gdshaderinc, from high up)
	anim_mats[typ] = [am, st.commit(), 0.0 if fd["loop"] else frames / fps]
	return true


# One effect kind made ahead per picture, from the start of a live mission (_anim_mat), until all are made.
var anim_warm = null             # kinds still to make (null: not listed yet for this mission)
var anim_warm_on := OS.get_environment("TN_FX_WARM") != "0"
func _anims_warm() -> void:
	if not anim_warm_on or not objects_ok or (anim_warm != null and (anim_warm as Array).is_empty()):
		return
	if anim_warm == null:
		objects.fx_def(0)                           # (reads the game's table)
		anim_warm = []
		for t in objects.fx_defs:
			if int(t) >= 0 and not objects.fx_defs[t].is_empty():
				anim_warm.append(int(t))
		return
	var t: int = anim_warm.pop_back()
	var t0 := Time.get_ticks_usec()
	_anim_mat(t, objects.fx_def(t))
	if anim_warm.is_empty():
		print("effects made ahead (last: kind %d, %d us)" % [t, Time.get_ticks_usec() - t0])


# The black smoke a blown-up tree sends up as its fireball dies (the game's own is a swarm of class 6 particles,
# like a laser's trail, which this viewer draws as dust): dark puffs rising from it into a cloud.
func _smoke_column(pos: Vector3) -> void:
	for k in 22:
		var r := float((k * 7919 + int(pos.x * 100.0)) % 1000) / 1000.0
		var r2 := float((k * 104729 + int(pos.z * 100.0)) % 1000) / 1000.0
		var top := float(k) / 21.0                       # the later ones higher and spread wider: a cloud on top
		var off := Vector3((r - 0.5) * (0.3 + 1.2 * top), 0.5 + 1.6 * top, (r2 - 0.5) * (0.3 + 1.2 * top))
		var vel := Vector3((r2 - 0.5) * 0.6, 0.7 + 0.4 * r, (r - 0.5) * 0.6)
		_spawn_puff(pos + off, 0.45 + 0.3 * r, 0.5 + 0.035 * k, vel, 0.3, 2.2)


func _anims_update() -> void:
	_anims_warm()
	var now := _ticks()
	# a blast where a suit burst (its pile, 6/33, appears with it) has no smoke column: only a tree's has
	for k in range(smoke_pending.size() - 1, -1, -1):
		if now - int(smoke_pending[k][1]) < 250:
			continue
		var at: Vector3 = smoke_pending[k][0]
		var suit_there := false
		for idx in live_piles:
			var pl: Node3D = live_piles[idx]
			if pl.visible and Vector2(pl.position.x, pl.position.z).distance_to(Vector2(at.x, at.z)) < 2.0:
				suit_there = true
		if not suit_there:
			_smoke_column(at)
		smoke_pending.remove_at(k)
	for k in range(anims.size() - 1, -1, -1):
		var age := (now - int(anims[k][1])) / 1000.0
		var mi: MeshInstance3D = anims[k][0]
		var looping := float(anims[k][2]) <= 0.0
		var framed: bool = int(anims[k][3]) >= 0 and anim_frames.has(anims[k][3])   # the game says which frame
		var done := age >= float(anims[k][2]) and not looping and not framed
		if int(anims[k][3]) >= 0:                       # it lives as long as the game keeps its entity (a looping
			var seen = anim_seen.get(anims[k][3])       # one: only that long; a fireball that lands goes out)
			done = done or seen == null or seen[3] != mi or now - int(seen[0]) > FX_GAP_MS
		if done:
			mi.queue_free()
			anims.remove_at(k)
		else:
			mi.set_instance_shader_parameter("age", age)
			mi.set_instance_shader_parameter("frame", float(anim_frames[anims[k][3]]) if framed else -1.0)
var fps_label: Label
var dead_suits := []       # [position, suit] of the soldiers killed: their pieces of armour around
var puff_units := []      # positions of the units this update (jetpacks)
var fx29 := {}            # 6/29 entity -> its particles' kind when not a shot's dust: 8 smoke, 9 a jetpack's trail
func _live_puff(idx: int, pos: Vector3, e) -> bool:
	if not puff_units.any(func(u): return Vector2(u.x, u.z).distance_to(Vector2(e[3], e[4])) < 0.25):
		return false                                # not right under a unit: a weapon's red dust
	var fresh: bool = puff_seen.get(idx, -10) != live_seen - 1
	puff_seen[idx] = live_seen
	if fresh:
		_spawn_puff(pos, 1.0, 0.0, Vector3.ZERO, 1.0, 1.0, true)
	return true


# Smoke grenades (the game's 6/29 at the impact, alive ~17 s): their cloud is a particle system of the game's engine,
# sent by the bridge 20 times a second ('SMKC': per cloud its entity, centre and up to 160 particles, world position,
# size 24-127 growing as they rise, life left). The game draws each particle as one of its smoke discs (kind 8, as a
# shell's smoke: 0x2A5A4E, 40 pixels wide at one unit, one pixel past 10 units) through its dark translucency table:
# a column of dark puffs (~190 at first, fewer and fewer, up to ~3.5 units high and 1-2 units around). A bridge that
# says so (FX29 entry -2 = 8) sends those particles with the others ('PART', _live_parts): drawn as the game draws
# them, nothing of Uplink's own. Before (and with an older bridge): each update started a few of the jetpack's puffs
# at some of its particles, bigger and denser, a low wall around its foot and puffs kept 25 + 15 s after the game's
# cloud was gone: a flat grey sheet over most of the view where the game shows a dark column further off.
const SMOKE_PUFFS := 8                         # puffs started at the cloud's particles per update (20 a second)
const SMOKE_BASE := 3                          # and around its foot, while the cloud is at its thickest
const SMOKE_FULL := 190.0                      # particles of a fresh cloud
const SMOKE_SIZE := 1.1                        # puff size for the game's biggest particle (127)
const SMOKE_DENSE := 1.7                       # puff opacity factor (the jetpack's: 1)
var smoke_clouds := {}                         # game entity index -> true, the clouds of the last update
var smoke_rng := RandomNumberGenerator.new()
# the screen outlasts the game's cloud (half its particles gone after 4 s, all of them at ~17-20 s, too short): puffs
# filling the same volume, thick for smoke_hold s, thinning out over smoke_fade s (vars: the lab can tune them)
var smoke_hold := 25.0
var smoke_fade := 15.0
var smoke_screens := {}                        # game entity index -> [centre, start msec]
var smoke_counts := {}                         # game entity index -> its particles in the last update
var smoke_linger_t := 0


func _smoke_packet_ok(q: PackedByteArray) -> bool:
	var o := 5
	for _c in q[4]:
		if o + 18 > q.size():
			return false
		o += 18 + 14 * q.decode_u16(o + 16)
	return o == q.size()


func _live_smoke(q: PackedByteArray) -> void:
	smoke_clouds.clear()
	smoke_counts.clear()
	if fx29.get(-2, 0) == 8:                         # the game's own particles ('PART'): only which 6/29 they are
		smoke_screens.clear()
		var at := 5
		for _c in q[4]:
			smoke_clouds[q.decode_s32(at)] = true
			if fx_smoke != null:                        # (real smoke in its place: fx_smoke.gd)
				fx_smoke.cloud(q.decode_s32(at), Vector3(q.decode_float(at + 4), q.decode_float(at + 12),
						q.decode_float(at + 8)), q.decode_u16(at + 16))
			at += 18 + 14 * q.decode_u16(at + 16)
		if fx_smoke != null:                            # (every packet lists all the game's clouds: one left out is gone)
			fx_smoke.sent(smoke_clouds)
		return
	var o := 5
	for _c in q[4]:
		var idx := q.decode_s32(o)
		var centre := Vector3(q.decode_float(o + 4), q.decode_float(o + 12), q.decode_float(o + 8))
		var n := q.decode_u16(o + 16)
		smoke_clouds[idx] = true
		smoke_counts[idx] = n
		if not smoke_screens.has(idx) or (smoke_screens[idx][0] as Vector3).distance_to(centre) > 1.0:
			smoke_screens[idx] = [centre, _ticks()]     # (a new cloud, maybe in an old one's slot)
		var p0 := o + 18
		o = p0 + 14 * n
		if n == 0:
			continue
		for _k in mini(SMOKE_PUFFS, n):
			var po := p0 + 14 * smoke_rng.randi_range(0, n - 1)
			var pos := Vector3(q.decode_float(po), q.decode_float(po + 8), q.decode_float(po + 4))
			var grow := float(q[po + 12]) / 127.0
			var vel := Vector3(smoke_rng.randf_range(-0.15, 0.15), 0.2 + 0.2 * grow, smoke_rng.randf_range(-0.15, 0.15))
			_spawn_puff(pos, SMOKE_SIZE * (0.5 + 0.5 * grow), smoke_rng.randf_range(0.0, 0.05), vel, 0.95, SMOKE_DENSE)
		var thick := clampf(float(n) / SMOKE_FULL, 0.0, 1.0)
		for _k in SMOKE_BASE:                            # the foot of the screen, thinning out with the cloud
			if smoke_rng.randf() > thick:
				continue
			var a := smoke_rng.randf() * TAU
			var r := smoke_rng.randf_range(0.2, 1.3)
			var pos := centre + Vector3(cos(a) * r, smoke_rng.randf_range(0.1, 0.6), sin(a) * r)
			_spawn_puff(pos, 1.3, 0.0, Vector3(cos(a) * 0.2, 0.1, sin(a) * 0.2), 0.9, SMOKE_DENSE * thick)


# Weather ('WTHR', 10 times a second: kind 0 snow, 1 rain, 0xFF none; colour index; drift and fall ranges; the
# game's flake count and its view's area). The game's snow (missions 21 and 36, the ice planet's sky SKY1) is not in
# the world: ~1000 dots on the screen (1 pixel far, 3 x 3 crosses near) with a fake depth that only sets their speed
# and how far they slide when the camera moves, i.e. a shell ~1.6-3.2 units around the eye. Here: Uplink's own
# flakes in a box around the camera, as many per volume as the game's in that shell, falling at the game's speed.
const WEATHER_SHELL := 11.5                    # volume of the game's flakes in its view (units^3, ~100 deg x 40 deg)
const WEATHER_BOX := Vector3(7.0, 5.0, 7.0)
const WEATHER_FALL := 0.45                     # the game's fall step (1/16 px per depth per 32 ms) in units/s
var weather_scale := 0.8                       # flakes per volume against the game's (they are bigger and softer)
var weather_node: MultiMeshInstance3D = null
var weather_key := ""
var weather_off_t := 0
const WEATHER_OFF_MS := 700


# Snow settling on the ground (live). While it snows (weather kind 1: MISS17 and MISS30, the ice planet), the game
# whitens its ground tiles themselves: every 45-70 ticks of its clock (0x2B0358), on each of the 64 tiles, one texel
# at random takes a snow colour, palette 29-32 (and, 1 time in 16, one of the 16 x 16 copy too). Nothing undoes it:
# the longer the mission, the whiter its ground (a quarter of the texels, then two thirds, in the test game). Its far
# ground (the column rings, 0x2AC2B7) is drawn with the 16 x 16 copies, snowed at the same rate a texel: the mips of
# the same tiles here. The bridge sends the tiles from the game's memory ('TEXL': first tile, count, then the tiles'
# palette indices, deflated); the ground (detail and outer maps) is drawn with them. Up to the first snow nothing
# changes.
var snow_pl := {}                               # the map's planet (tn_data _read_planet)
var snow_mats := []                             # the ground's materials (detail and outer maps)
var snow_tex: Texture2DArray = null             # its tiles as the game holds them (null: the planet's own)
var snow_lit: Texture2DArray = null             # the same through the shade rows (TNData.lit_tiles)
var snow_idx: Texture2DArray = null             # and as palette indices (TNData.index_tiles)
var snow_raw := {}                              # tile -> the palette indices last laid on snow_tex
var snow_px := {}                               # tile -> [its colours, its colours through each shade row] as laid


func _live_tiles(q: PackedByteArray) -> void:
	var first := q[4]
	var count := q[5]
	if snow_mats.is_empty() or not snow_pl.get("ok", false) or not snow_pl.has("raw") or count == 0:
		return
	var px := q.slice(6).decompress(count * 4096, FileAccess.COMPRESSION_DEFLATE)
	if px.size() != count * 4096:
		return
	var raw: PackedByteArray = snow_pl["raw"]
	var tex: Texture2DArray = snow_pl["textures"]
	var fp: PackedColorArray = snow_pl["palette"]
	var n: int = tex.get_layers()
	for k in count:
		var t := first + k
		if t >= n:
			break
		var p := px.slice(k * 4096, k * 4096 + 4096)
		var prev: PackedByteArray = snow_raw.get(t, raw.slice(t * 4096, t * 4096 + 4096))
		if p == prev:
			continue
		if snow_tex == null:                         # the first change: a copy of the planet's tiles (shared by its maps)
			var imgs: Array[Image] = []
			for i in n:
				imgs.append(tex.get_layer_data(i))
			snow_tex = Texture2DArray.new()
			snow_tex.create_from_images(imgs)
			for sm in snow_mats:
				for u in ["tiles", "tiles_soft", "tiles_wrap"]:
					(sm as ShaderMaterial).set_shader_parameter(u, snow_tex)
			if snow_pl.get("tiles_lit") != null:
				var lt: Texture2DArray = snow_pl["tiles_lit"]
				var limgs: Array[Image] = []
				for i in lt.get_layers():
					limgs.append(lt.get_layer_data(i))
				snow_lit = Texture2DArray.new()
				snow_lit.create_from_images(limgs)
				for sm in snow_mats:
					for u in ["tiles_lit", "tiles_lit_soft"]:
						(sm as ShaderMaterial).set_shader_parameter(u, snow_lit)
			if snow_pl.get("tiles_idx") != null:
				var it: Texture2DArray = snow_pl["tiles_idx"]
				var iimgs: Array[Image] = []
				for i in it.get_layers():
					iimgs.append(it.get_layer_data(i))
				snow_idx = Texture2DArray.new()
				snow_idx.create_from_images(iimgs)
				for sm in snow_mats:
					(sm as ShaderMaterial).set_shader_parameter("tiles_idx", snow_idx)
		# The snow comes a few dozen texels at a time on every tile, each tile every few seconds: the first time a tile
		# changes its colours are worked out whole (its 4096 texels, as they are and through each of the 16 shade rows)
		# and kept; after that only the texels that changed are put in them (the same bytes as worked out whole, for a
		# hundredth of the work: it was 5 ms a tile, 10 times a second)
		var luts: Array = snow_pl["shade_luts"] if snow_lit != null else []
		var rgb: PackedByteArray
		var lit: Array[PackedByteArray] = []
		if snow_px.has(t) and (snow_px[t][1] as Array).size() == luts.size():
			rgb = snow_px[t][0]
			lit = snow_px[t][1]
			for i in 4096:
				var pi := p[i]
				if pi == prev[i]:
					continue
				var c: Color = fp[pi]
				rgb[3 * i] = c.r8
				rgb[3 * i + 1] = c.g8
				rgb[3 * i + 2] = c.b8
				for row in lit.size():
					var lut: PackedByteArray = luts[row]
					var lb := lit[row]
					lb[3 * i] = lut[3 * pi]
					lb[3 * i + 1] = lut[3 * pi + 1]
					lb[3 * i + 2] = lut[3 * pi + 2]
		else:
			rgb.resize(4096 * 3)
			for i in 4096:
				var c: Color = fp[p[i]]
				rgb[3 * i] = c.r8
				rgb[3 * i + 1] = c.g8
				rgb[3 * i + 2] = c.b8
			for row in luts.size():
				lit.append(TNData.lit_tile(p, luts[row]).get_data().slice(0, 4096 * 3))   # (its full-size level)
		var img := Image.create_from_data(64, 64, false, Image.FORMAT_RGB8, rgb)
		img.generate_mipmaps()
		snow_tex.update_layer(img, t)
		if snow_idx != null:
			snow_idx.update_layer(TNData.index_tile(p), t)
		for row in lit.size():
			var limg := Image.create_from_data(64, 64, false, Image.FORMAT_RGB8, lit[row])
			limg.generate_mipmaps()
			snow_lit.update_layer(limg, row * n + t)
		snow_px[t] = [rgb, lit]
		snow_raw[t] = p


func _live_weather(q: PackedByteArray) -> void:
	var kind := q[4]
	var n := q.decode_u16(10)
	if kind == 0xFF or n == 0:
		# a single "none" now and then (the game's views rebuilt between two reads) blinked the snow off for a tenth
		# of a second: hidden only once it has said so for WEATHER_OFF_MS
		if weather_off_t == 0:
			weather_off_t = _ticks()
		if weather_node != null and _ticks() - weather_off_t >= WEATHER_OFF_MS:
			weather_node.visible = false
		return
	weather_off_t = 0
	if weather_node == null:
		weather_node = MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = QuadMesh.new()
		weather_node.multimesh = mm
		var sm := ShaderMaterial.new()
		sm.shader = SNOW
		weather_node.material_override = sm
		weather_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		weather_node.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))   # moved by the shader
		add_child(weather_node)
	var key := "%d/%d" % [kind, n]
	if key != weather_key:
		weather_key = key
		var vol := WEATHER_BOX.x * WEATHER_BOX.y * WEATHER_BOX.z
		var count := clampi(int(n / WEATHER_SHELL * vol * weather_scale), 0, 30000)
		var buf := PackedFloat32Array()
		buf.resize(count * 16)                     # per flake: identity transform (12), custom (4): seed, phase
		var rng := RandomNumberGenerator.new()
		rng.seed = 36
		for i in count:
			var o := i * 16
			buf[o] = 1.0
			buf[o + 5] = 1.0
			buf[o + 10] = 1.0
			for k in 4:
				buf[o + 12 + k] = rng.randf()
		weather_node.multimesh.instance_count = count
		weather_node.multimesh.buffer = buf
	var rain := kind == 1
	var fall := (q.decode_s8(8) + q.decode_s8(9)) * 0.5 * WEATHER_FALL
	var sm := weather_node.material_override as ShaderMaterial
	# rain: the game also moves its drops as if the camera went +x by 0x1249 (16.16) per 32 ms (wind towards -x)
	sm.set_shader_parameter("drift", Vector3(-2.2 if rain else 0.0, -fall, 0.0))
	sm.set_shader_parameter("sway", 0.0 if rain else 0.03 * (q.decode_s8(7) - q.decode_s8(6)))
	sm.set_shader_parameter("size", 0.012 if rain else 0.03)
	sm.set_shader_parameter("stretch", 6.0 if rain else 1.0)
	var c := pal[q[5]] if pal.size() > q[5] else Color(0.92, 0.95, 1.0)
	sm.set_shader_parameter("color", Color(c.r, c.g, c.b, 0.5 if rain else 0.9))
	weather_node.visible = true


# what the game's own particles no longer give, 20 times a second: puffs in its volume (up to ~3.5 above the ground,
# ~1.8 around), and at its foot
func _smoke_linger() -> void:
	var now := _ticks()
	if now - smoke_linger_t < 50 or smoke_screens.is_empty():
		return
	smoke_linger_t = now
	for idx in smoke_screens.keys():
		var age := (now - int(smoke_screens[idx][1])) / 1000.0
		if age > smoke_hold + smoke_fade:
			smoke_screens.erase(idx)
			continue
		var fill := 1.0 - clampf((age - smoke_hold) / smoke_fade, 0.0, 1.0)
		var extra := fill - clampf(float(smoke_counts.get(idx, 0)) / SMOKE_FULL, 0.0, 1.0)
		if extra <= 0.0:
			continue
		var centre: Vector3 = smoke_screens[idx][0]
		var n := int(round(SMOKE_PUFFS * extra))
		if smoke_rng.randf() < SMOKE_PUFFS * extra - n:
			n += 1
		for _k in n:
			var a := smoke_rng.randf() * TAU
			var r := sqrt(smoke_rng.randf()) * 1.8
			var h := smoke_rng.randf_range(0.1, 3.5)
			var grow := h / 3.5
			var vel := Vector3(smoke_rng.randf_range(-0.15, 0.15), 0.15 + 0.15 * grow, smoke_rng.randf_range(-0.15, 0.15))
			_spawn_puff(centre + Vector3(cos(a) * r, h, sin(a) * r), SMOKE_SIZE * (0.5 + 0.5 * grow),
					smoke_rng.randf_range(0.0, 0.05), vel, 0.95, SMOKE_DENSE)
		for _k in SMOKE_BASE:
			if smoke_rng.randf() > extra:
				continue
			var a := smoke_rng.randf() * TAU
			var r := smoke_rng.randf_range(0.2, 1.3)
			_spawn_puff(centre + Vector3(cos(a) * r, smoke_rng.randf_range(0.1, 0.6), sin(a) * r), 1.3, 0.0,
					Vector3(cos(a) * 0.2, 0.1, sin(a) * 0.2), 0.9, SMOKE_DENSE * fill)


# trail: a puff of a trail (a jetpack's, a missile's with an older bridge), born next to who leaves it: it fades out
# as the camera comes near instead of veiling the view (the others, a smoke screen's, do screen it)
func _spawn_puff(pos: Vector3, size: float, delay := 0.0, vel := Vector3.ZERO, tint := 1.0, dense := 1.0, trail := false) -> void:
	if puff_mat == null:
		var sm: Dictionary = objects.smoke_anim(pal, pal_key) if objects_ok else {}
		if sm.is_empty():
			return
		puff_mat = ShaderMaterial.new()
		puff_mat.shader = PUFF
		puff_mat.set_shader_parameter("frames", sm["tex"])
		puff_mat.set_shader_parameter("frame_count", sm["frames"])
		puff_mat.set_shader_parameter("life", PUFF_LIFE)
		puff_mat.set_shader_parameter("ir_veil", ir_smoke if fx_ir else Color(0, 0, 0, 0))
		puff_mesh = QuadMesh.new()
		puff_mesh.size = Vector2(1.0, 1.0)
	var mi := MeshInstance3D.new()
	mi.mesh = puff_mesh
	mi.material_override = puff_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.0
	world.add_child(mi)
	mi.position = pos
	mi.visible = delay <= 0.0
	mi.set_instance_shader_parameter("size", size)
	mi.set_instance_shader_parameter("tint", tint)
	mi.set_instance_shader_parameter("dense", dense)
	mi.set_instance_shader_parameter("near_fade", 1.0 if trail else 0.0)
	puffs.append([mi, _ticks() + int(delay * 1000.0), pos, vel])


func _puffs_update() -> void:
	var now := _ticks()
	var keep := []
	for p in puffs:
		var age := (now - int(p[1])) / 1000.0
		if not is_instance_valid(p[0]):
			continue
		if age >= PUFF_LIFE:
			p[0].queue_free()
			continue
		keep.append(p)
		if age < 0.0:                                   # not started yet
			continue
		p[0].position = p[2] + p[3] * age
		p[0].set_instance_shader_parameter("age", age)
		p[0].visible = p[0].position.distance_to(camera.position) > 0.6   # not inside the cockpit
	puffs = keep


func _live_place(node: Node3D, e, m: Dictionary) -> void:
	if node == null:
		return
	if e == null or (e[2] == 0 and e[0] != 1):
		node.visible = false
		return
	node.visible = true
	if node.has_meta("deep_ok"):
		_apply_deep(node, m, e[3], e[4])
	if e[0] == 1 and e[2] == 0:
		_make_corpse(node, m)
		return
	node.set_meta("lived", true)                     # (seen active: its death awaits a pile, _make_corpse)
	if node.has_meta("corpse"):                      # alive again: the mission was restarted
		node.remove_meta("corpse")
	# units (classes 1-3) and buildings set up in play (a deployed turret, a mine): the game's own height, already
	# real (no extra lift: a probe hovers by itself), less the game's draw offset of its class and type (RESSIM.RES:
	# 0.146 for a suit or a vehicle, 0.3 the mech, 0.117 to 0.667 probes and ships, 0 a building; a picture, as the
	# camera probe, drawn at its z)
	if (e[0] >= 1 and e[0] <= 3) or (e[0] == 4 and not node.has_meta("mission")):
		# A picture (0x29BE78) is projected from the entity's raw z: an anchored one (a probe's disc) has its anchor on
		# that point (_sprite_quad), any other its foot
		var f := 0.0
		if objects_ok and not TNObjects.is_sprite(objects.ref_for(e[0], e[1])):
			f = objects.draw_offset(e[0], e[1])
		var y: float = e[5] - f
		if node.has_meta("foot"):
			# (worked out again only when it moved, turned or changed height: a landed ship costs nothing)
			var at := [e[3], e[4], e[6], y]
			if node.get_meta("ship_lift_at", []) != at or not is_same(node.get_meta("ship_lift_map", null), m):
				node.set_meta("ship_lift_at", at)
				node.set_meta("ship_lift_map", m)
				node.set_meta("ship_lift_v", ship_lift(node.get_meta("foot"), m, e[3], e[4], e[6], y))
			y += float(node.get_meta("ship_lift_v"))
		node.set_meta("ez", y)
		node.set_meta("ez_f", e[5] - y)                  # (the entity's own z less this: the target camera aims at it)
		node.set_meta("pkt", Vector2(e[3], e[4]))
		if e[0] == 1 and node.has_meta("soldier"):
			_note_move(node, Vector2(e[3], e[4]))
		if node.has_meta("gait"):
			y = node.position.y                          # (a suit on its own steps: on the ground, _gait)
		elif node.has_meta("feet_off") and absf(float(node.get_meta("feet_off"))) < 0.5:
			y += float(node.get_meta("feet_off"))        # (a suit on the game's pose, none in this packet: on its feet
			# as in the last one, not up and down by the entity's draw offset)
		node.position = Vector3(e[3], y, e[4])
	elif e[0] == 0 and not node.has_meta("mission"):
		node.position = Vector3(e[3], e[5], e[4])        # decor made in play (a hit plant, rubble): the game's height
		# (a rock left 0.13 above the map's ground there)
	else:
		node.position = Vector3(e[3], TNData.height_at(m, e[3], e[4]) + float(node.get_meta("lift", 0.0)), e[4])
	if e[0] != 2 and not (e[0] == 4 and e[1] == MINE_TYPE):
		node.basis = Basis(Vector3.UP, -e[6])           # (a body tipped over is set back up)
		if node.has_meta("pitch"):                      # a mission record's pitch (MISS16's wreck): the game keeps it
			node.basis = node.basis * Basis(Vector3(0, 0, 1), float(node.get_meta("pitch")))
		return
	# vehicles and mines pitch with the ground along their heading as the game draws them (its entity has only a
	# heading): no roll, no easing, worked out again on every draw
	node.basis = Basis(Vector3.UP, -e[6]) * Basis(Vector3(0, 0, 1),
			_ground_pitch(m, e[3], e[4], e[6], float(node.get_meta("half", _half_len(e[0], e[1])))))


# The game's pitch of a vehicle (and of a mine) on the ground (0x29dd64 of the English exe): atan2(ground ahead -
# ground behind, its length), the ground taken half its model's length ahead of and behind its origin along its
# heading. Positive: the nose up (a turn about its sideways axis, local Z: its length is local X).
func _ground_pitch(m: Dictionary, x: float, y: float, heading: float, half: float) -> float:
	if half <= 0.0:
		return 0.0
	var c := half * cos(heading)
	var s := half * sin(heading)
	return atan2(TNData.height_at(m, x + c, y + s) - TNData.height_at(m, x - c, y - s), 2.0 * half)


# Ships (class 3, types 7 to 14: the pickup dropship 3/7, the transports, the shuttles, the recon aircraft) on a slope.
# The game draws them level (0x29B3AC, no pitch for class 3; 3/7 at z - 0.5, 8 to 14 at z - 0.667) and, drawing its
# objects over its ground (no depth test between the two), shows the whole ship even where its hull goes below the
# slope. Here the ground hid what is under it: on a steep pickup point the dropship sank into the hill (its lower hull
# and pod cut along the slope on mission 25, against the game's own picture at the same instant). Raised so: level as
# the game has it, until the ground no longer rises above any point of its model (every face, taken exactly:
# ship_lift). On flat ground and in the air nothing changes: the game's
# height, flight and heading are kept (its dropship really flies low, 1.7 above the ground under it, as its own picture
# shows). The pickup dropship (type 7) was left out until now.
const SHIP_FIRST := 7
const SHIP_LAST := 14
const DROPSHIP_TYPE := 7                     # (its drawn bottom may not stay in the ground at its origin: sink 0)
# (more faces in a model than that: the lowest kept. The game's, counted in RESTNOBJ (GOG, 14/12/2026): type 7 477,
# 8 168, 9 442, 10 158, 11 168, 12 283, 13 169, 14 168: none cut)
const SHIP_HULL_MAX := 1024


# A ship's foot for ship_lift: [the model's lowest point, the rectangle (x, z) under its bottom quarter, sink (how far
# its drawn bottom may stay under the ground at its origin), its hull's underside, the rectangle (x, z) under that
# underside]. The underside: every face of the model (they are not all closed: wings are single faces), as {"v": their
# corners in model space, "e": their edges (2 corner indices each), "f": the faces not standing upright (3 corner
# indices each)}, each without repeats and the lowest first.
static func _foot_of(mesh: Mesh, sink: float) -> Array:
	var bb := mesh.get_aabb()
	var lo := bb.position.y
	var cut := lo + 0.25 * bb.size.y
	var r := Rect2()
	var first := true
	var faces: Array = []                    # [its lowest y, a, b, c, upright]
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for p in v:
			if p.y <= cut:
				if first:
					r = Rect2(p.x, p.z, 0.0, 0.0)
					first = false
				else:
					r = r.expand(Vector2(p.x, p.z))
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var idx = arr[Mesh.ARRAY_INDEX]
		var n: int = v.size() if idx == null else (idx as PackedInt32Array).size()
		for t in range(0, n - 2, 3):
			var p0 := v[t if idx == null else idx[t]]
			var p1 := v[t + 1 if idx == null else idx[t + 1]]
			var p2 := v[t + 2 if idx == null else idx[t + 2]]
			# every face, those looking up too: the models are not closed. Type 12's wings are single faces looking up,
			# their tips down at 0.03; types 8, 9, 11 and 14 have points at 0 only on faces looking up, the dropship at
			# 0.1. Left out, a wing tip stayed 0.34 in a dune (MISS26, hidden rig 14/12/2026). On a closed hull a face
			# looking up has one under it, lower: it changes nothing there (and the lowest first, it is soon skipped)
			var nrm := (p2 - p0).cross(p1 - p0)
			var l := nrm.length()
			if l > 1e-12:
				faces.append([minf(p0.y, minf(p1.y, p2.y)), p0, p1, p2, absf(nrm.y) <= 1e-7 * l])
	faces.sort_custom(func(fa: Array, fb: Array) -> bool: return fa[0] < fb[0])
	if faces.size() > SHIP_HULL_MAX:
		push_warning("ship hull: %d faces, the lowest %d kept" % [faces.size(), SHIP_HULL_MAX])
		faces.resize(SHIP_HULL_MAX)
	var corners: Array = []                  # [y, point]
	var at := {}                             # point -> its index in corners (before sorting)
	for f: Array in faces:
		for j in range(1, 4):
			if not at.has(f[j]):
				at[f[j]] = corners.size()
				corners.append([(f[j] as Vector3).y, f[j]])
	var order := range(corners.size())
	order.sort_custom(func(i: int, j: int) -> bool: return corners[i][0] < corners[j][0])
	var rank := PackedInt32Array()
	rank.resize(corners.size())
	var hv := PackedVector3Array()
	var hr := r
	for k in order.size():
		var p: Vector3 = corners[order[k]][1]
		rank[order[k]] = k
		hv.append(p)
		hr = Rect2(p.x, p.z, 0.0, 0.0) if k == 0 else hr.expand(Vector2(p.x, p.z))
	var edges: Array = []                    # [lower corner, upper corner] (indices into hv: lower = lower y)
	var seen := {}
	var hf := PackedInt32Array()
	for f: Array in faces:
		var ids := [rank[at[f[1]]], rank[at[f[2]]], rank[at[f[3]]]]
		if not f[4]:
			hf.append_array(PackedInt32Array(ids))
		for j in 3:
			var a: int = mini(ids[j], ids[(j + 1) % 3])
			var b: int = maxi(ids[j], ids[(j + 1) % 3])
			if not seen.has(Vector2i(a, b)):
				seen[Vector2i(a, b)] = true
				edges.append([a, b])
	edges.sort_custom(func(ea: Array, eb: Array) -> bool: return ea[0] < eb[0])   # (hv is sorted: lowest first)
	var he := PackedInt32Array()
	for ed: Array in edges:
		he.append_array(PackedInt32Array(ed))
	return [lo, r, sink, {"v": hv, "e": he, "f": hf}, hr]


# How much a ship whose origin is drawn at height oy (the entity's z less its draw offset) is raised: by how far the
# ground rises above the highest-reaching point of its hull's underside (the most of ground - hull over every point of
# it), less how far its drawn bottom (oy + the model's lowest point) is allowed under the ground at its origin: foot[2]
# (_add_object: SHIP_SINK for types 8 to 14, the game itself drawing them 0.133 into flat ground, z - 0.667 with z
# 0.533 above it, MISS31's shuttle and cruiser, which is kept; 0 for the dropship, which flies with z only 0.1 to 0.45
# over a crest at its origin, its drawn bottom under that ground: floored there, its nose stayed up to 0.28 in the
# crest, mission 12, hidden rig 14/12/2026). No foot[2]: its bottom floored at the ground under its origin, as before.
# Landed: the rise of the ground under its hull over its allowed floor. In the air: 0, unless the ground under it
# reaches its hull. The most and least of terms continuous along its path and its turns: no jump from one draw to the
# next.
# Exact: the ground is planes over triangles (1-unit cells inside the middle 512, 4-unit cells outside, each cut by one
# diagonal: TNData._planar) and each face of the hull is a plane, so ground - face is linear on each piece where they
# overlap, and its most over a face is at one of: the face's corners; a cell vertex inside the face; where an edge of
# the face crosses a cell's side or diagonal (both diagonals and both zones' lines: more points than needed, never
# fewer). An upright face: its edges only (its lowest point over any spot is on one). Without a hull (foot[3] missing):
# the flat bottom of foot[1], the rectangle under the bottom quarter, at its lowest point (9ee6ba4; it held a hull
# narrowing under that quarter 0.06 to 0.21 above a slope).
# The two zones do not meet: along x or y = 0 and 512 (the middle 512's sides) the ground steps, up to several units on
# the game's maps (the outside's grid takes every 4th point of the middle's along 0 and 512 and has its own column and
# row 192 at 512). Every point on those lines is read on both sides, the higher kept (_ground_hi): the most over a hull
# across them is then the higher side's: no jump while it slides across them, only the step itself as it reaches or
# leaves them.
const SHIP_SINK := 0.134
const SHIP_FOOT_GRID := 64                  # (more cells than that a side in one zone: not that zone's lines; a foot is
#                                            a few units)
static func ship_lift(foot: Array, m: Dictionary, x: float, y: float, heading: float, oy: float) -> float:
	var c := cos(-heading)
	var s := sin(-heading)
	var bottom := oy + float(foot[0])
	var sink: float = float(foot[2]) if foot.size() > 2 else INF
	# how far its bottom may stay under the ground (0 or more): the ground at its origin, at most sink
	var give := maxf(bottom, minf(TNData.height_at(m, x, y), bottom + sink)) - bottom
	var hull: Dictionary = foot[3] if foot.size() > 4 else {}
	# First its flat bottom under the whole hull's rectangle: never less than the hull's own lift (every point of the
	# hull is over that rectangle and no lower than its bottom), so 0 there is 0 for the hull too (the air, flat ground)
	var top := _ground_top(foot[4] if not hull.is_empty() else foot[1], m, x, y, c, s)
	var flat := maxf(0.0, top - bottom - give)
	if flat == 0.0 or hull.is_empty():
		return flat
	# Its corners, edges and faces, each list the lowest first: once no ground over the hull's rectangle (top) reaches
	# above an item's lowest point by more than the most so far, or than give, neither it nor any after it can change
	# the lift
	var hv: PackedVector3Array = hull["v"]
	var wx := PackedFloat64Array()                              # (local to world as Basis(UP, -heading) turns it:
	var wy := PackedFloat64Array()                              # x' = x cos + z sin, z' = -x sin + z cos)
	var wh := PackedFloat64Array()
	wx.resize(hv.size())
	wy.resize(hv.size())
	wh.resize(hv.size())
	var lox := INF
	var loy := INF
	var hix := -INF
	var hiy := -INF
	for k in hv.size():
		var p := hv[k]
		wx[k] = x + p.x * c + p.z * s
		wy[k] = y - p.x * s + p.z * c
		wh[k] = oy + p.y
		lox = minf(lox, wx[k])
		loy = minf(loy, wy[k])
		hix = maxf(hix, wx[k])
		hiy = maxf(hiy, wy[k])
	var most := -INF                                            # (ground - hull, the most so far)
	for k in hv.size():
		if top - wh[k] <= maxf(most, give):
			break
		most = maxf(most, _ground_hi(m, wx[k], wy[k]) - wh[k])
	# A bound on the ground over each edge and face, from the highest corner of each 1-unit cell under the hull (a
	# cell's two planes never rise above its corners): those that cannot reach the most so far are skipped. Only in the
	# middle 512 (outside it: top alone).
	var cells := _cell_tops(m, lox, loy, hix, hiy)
	var cx0 := floori(lox)
	var cy0 := floori(loy)
	var cw := floori(hix) - cx0 + 1
	var he: PackedInt32Array = hull["e"]
	for k in range(0, he.size(), 2):
		var a := he[k]
		var need := maxf(most, give)
		if top - wh[a] <= need:
			break
		var b := he[k + 1]
		if not cells.is_empty() and _cells_top(cells, cw, cx0, cy0, minf(wx[a], wx[b]), minf(wy[a], wy[b]),
				maxf(wx[a], wx[b]), maxf(wy[a], wy[b])) - minf(wh[a], wh[b]) <= need:
			continue
		most = maxf(most, _edge_rise(m, wx[a], wy[a], wh[a], wx[b], wy[b], wh[b]))
	var hf: PackedInt32Array = hull["f"]
	for k in range(0, hf.size(), 3):
		var a := hf[k]
		var b := hf[k + 1]
		var e := hf[k + 2]
		var need := maxf(most, give)
		var low := minf(wh[a], minf(wh[b], wh[e]))
		if top - low <= need:
			break
		if not cells.is_empty() and _cells_top(cells, cw, cx0, cy0, minf(wx[a], minf(wx[b], wx[e])),
				minf(wy[a], minf(wy[b], wy[e])), maxf(wx[a], maxf(wx[b], wx[e])),
				maxf(wy[a], maxf(wy[b], wy[e]))) - low <= need:
			continue
		most = maxf(most, _inside_rise(m, wx[a], wy[a], wh[a], wx[b], wy[b], wh[b], wx[e], wy[e], wh[e]))
	return maxf(0.0, most - give)


# The highest corner of each 1-unit cell under a box on the map (lox, loy to hix, hiy), row by row from cell
# (floor(lox), floor(loy)): an upper bound on the ground over each cell. Empty when the box is not all inside the middle
# 512's grid, its sides not touched (the ground steps there: _ground_hi), or more than SHIP_FOOT_GRID cells a side.
static func _cell_tops(m: Dictionary, lox: float, loy: float, hix: float, hiy: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var g: Dictionary = m["detail"]
	var n: int = g["n"]
	var x0 := floori(lox)
	var y0 := floori(loy)
	var x1 := floori(hix)
	var y1 := floori(hiy)
	if (lox <= SHIP_SEAM_EPS or loy <= SHIP_SEAM_EPS or hix >= 512.0 - SHIP_SEAM_EPS or hiy >= 512.0 - SHIP_SEAM_EPS
			or x1 + 1 > n - 2 or y1 + 1 > n - 2
			or x1 - x0 > SHIP_FOOT_GRID or y1 - y0 > SHIP_FOOT_GRID):
		return out
	var h: PackedFloat32Array = g["h"]
	out.resize((x1 - x0 + 1) * (y1 - y0 + 1))
	var k := 0
	for j in range(y0, y1 + 1):
		for i in range(x0, x1 + 1):
			var r := j * n + i
			out[k] = maxf(maxf(h[r], h[r + 1]), maxf(h[r + n], h[r + n + 1]))
			k += 1
	return out


# The most of _cell_tops' cells (cw a row, from cell (cx0, cy0)) under a box on the map inside theirs
static func _cells_top(cells: PackedFloat32Array, cw: int, cx0: int, cy0: int, lox: float, loy: float, hix: float,
		hiy: float) -> float:
	var top := -INF
	for j in range(floori(loy) - cy0, floori(hiy) - cy0 + 1):
		for i in range(floori(lox) - cx0, floori(hix) - cx0 + 1):
			top = maxf(top, cells[j * cw + i])
	return top


# The highest ground under the turned rectangle r of a foot (its origin at x, y; c, s: cos and sin of -heading),
# exactly: its corners, the cell vertices inside it, where its edges cross the cells' sides and diagonals. 055201d
# sampled 3 x 3 points half the foot apart and missed a crest between two rows (laptop review, 14/12/2026).
static func _ground_top(r: Rect2, m: Dictionary, x: float, y: float, c: float, s: float) -> float:
	var pts: Array[Vector2] = []
	for k in 4:
		var lx := r.position.x + (r.size.x if k == 1 or k == 2 else 0.0)
		var lz := r.position.y + (r.size.y if k >= 2 else 0.0)
		pts.append(Vector2(x + lx * c + lz * s, y - lx * s + lz * c))
	var top := -INF
	for p in pts:
		top = maxf(top, _ground_hi(m, p.x, p.y))
	for zone: Array in [[1.0, 0.0], [4.0, -256.0]]:          # (grid = (world - off) / size: the middle 512, the outside)
		var sz: float = zone[0]
		var off: float = zone[1]
		var g: Array[Vector2] = []
		for p in pts:
			g.append((p - Vector2(off, off)) / sz)
		var lo := g[0]
		var hi := g[0]
		for q in g:
			lo = lo.min(q)
			hi = hi.max(q)
		if hi.x - lo.x > SHIP_FOOT_GRID or hi.y - lo.y > SHIP_FOOT_GRID:
			continue
		var poly := PackedVector2Array(g)
		for gi in range(ceili(lo.x), floori(hi.x) + 1):        # (cell vertices inside)
			for gj in range(ceili(lo.y), floori(hi.y) + 1):
				var v := Vector2(gi, gj)
				if Geometry2D.is_point_in_polygon(v, poly) or _on_edges(v, g):
					top = maxf(top, _ground_hi(m, gi * sz + off, gj * sz + off))
		for e in 4:                                             # (edges across sides and diagonals)
			var a := g[e]
			var b := g[(e + 1) % 4]
			for line: Vector3 in [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, -1, 0)]:
				var da := line.x * a.x + line.y * a.y
				var db := line.x * b.x + line.y * b.y
				if absf(db - da) < 1e-9:
					continue
				for k in range(ceili(minf(da, db)), floori(maxf(da, db)) + 1):
					var q := a.lerp(b, (float(k) - da) / (db - da))
					top = maxf(top, _ground_hi(m, q.x * sz + off, q.y * sz + off))
	return top


static func _on_edges(v: Vector2, g: Array[Vector2]) -> bool:
	for e in 4:
		if Geometry2D.get_closest_point_to_segment(v, g[e], g[(e + 1) % 4]).distance_to(v) < 1e-6:
			return true
	return false


# The most the ground rises over one edge of a hull's underside (its ends on the map (f0, g0), (f1, g1), at heights
# h0, h1): ground - edge at its ends and where it crosses the cells' sides and diagonals, in both zones' cells where it
# reaches them (ship_lift). Plain floats, not Vector2: 64 bits.
static func _edge_rise(m: Dictionary, f0: float, g0: float, h0: float, f1: float, g1: float, h1: float) -> float:
	var most := maxf(_ground_hi(m, f0, g0) - h0, _ground_hi(m, f1, g1) - h1)
	for zone in 2:
		if not _in_zone(zone, minf(f0, f1), minf(g0, g1), maxf(f0, f1), maxf(g0, g1)):
			continue
		var sz := 1.0 if zone == 0 else 4.0
		var off := 0.0 if zone == 0 else -256.0
		var a0 := (f0 - off) / sz
		var b0 := (g0 - off) / sz
		var a1 := (f1 - off) / sz
		var b1 := (g1 - off) / sz
		if absf(a1 - a0) > SHIP_FOOT_GRID or absf(b1 - b0) > SHIP_FOOT_GRID:
			continue
		for line in 4:                                          # (x = k, y = k, x + y = k, x - y = k)
			var dp := a0 if line == 0 else (b0 if line == 1 else (a0 + b0 if line == 2 else a0 - b0))
			var dq := a1 if line == 0 else (b1 if line == 1 else (a1 + b1 if line == 2 else a1 - b1))
			if absf(dq - dp) < 1e-12:
				continue
			for k in range(ceili(minf(dp, dq)), floori(maxf(dp, dq)) + 1):
				var t := (float(k) - dp) / (dq - dp)
				most = maxf(most, _ground_hi(m, lerpf(f0, f1, t), lerpf(g0, g1, t)) - lerpf(h0, h1, t))
	return most


# The most the ground rises over the cell vertices inside one face of a hull's underside not standing upright (its
# corners on the map (ax, ay), (bx, by), (cx, cy), at heights ha, hb, hc): ground - its plane there (ship_lift; its
# corners and edges are taken on their own). Plain floats: a face nearly upright (the game's have 0.00002 of slant)
# keeps its plane exact.
static func _inside_rise(m: Dictionary, ax: float, ay: float, ha: float, bx: float, by: float, hb: float,
		cx: float, cy: float, hc: float) -> float:
	var most := -INF
	var e1x := bx - ax
	var e1y := by - ay
	var e2x := cx - ax
	var e2y := cy - ay
	var d := e1x * e2y - e1y * e2x                              # (twice its area on the map, signed)
	if d == 0.0:
		return most
	var lox := minf(ax, minf(bx, cx))
	var loy := minf(ay, minf(by, cy))
	var hix := maxf(ax, maxf(bx, cx))
	var hiy := maxf(ay, maxf(by, cy))
	for zone in 2:
		if not _in_zone(zone, lox, loy, hix, hiy):
			continue
		var sz := 1.0 if zone == 0 else 4.0
		var off := 0.0 if zone == 0 else -256.0
		var glox := (lox - off) / sz
		var gloy := (loy - off) / sz
		var ghix := (hix - off) / sz
		var ghiy := (hiy - off) / sz
		if ghix - glox > SHIP_FOOT_GRID or ghiy - gloy > SHIP_FOOT_GRID:
			continue
		for gi in range(ceili(glox), floori(ghix) + 1):
			for gj in range(ceili(gloy), floori(ghiy) + 1):
				var qx := gi * sz + off
				var qy := gj * sz + off
				var u := ((qx - ax) * e2y - (qy - ay) * e2x) / d
				var w := (e1x * (qy - ay) - e1y * (qx - ax)) / d
				if u >= -1e-9 and w >= -1e-9 and u + w <= 1.0 + 1e-9:
					most = maxf(most, _ground_hi(m, qx, qy) - (ha + u * (hb - ha) + w * (hc - ha)))
	return most


# Whether a box on the map (lox, loy to hix, hiy) reaches the middle 512 (zone 0: its 1-unit cells) or outside it
# (zone 1: its 4-unit cells), touching its sides included (both are read there: _ground_hi)
static func _in_zone(zone: int, lox: float, loy: float, hix: float, hiy: float) -> bool:
	if zone == 0:
		return (hix >= -SHIP_SEAM_EPS and hiy >= -SHIP_SEAM_EPS and lox <= 512.0 + SHIP_SEAM_EPS
				and loy <= 512.0 + SHIP_SEAM_EPS)
	return (lox <= SHIP_SEAM_EPS or loy <= SHIP_SEAM_EPS or hix >= 512.0 - SHIP_SEAM_EPS
			or hiy >= 512.0 - SHIP_SEAM_EPS)


# The ground at (x, y) for ship_lift: TNData.height_at, but on the middle 512's sides (x or y = 0 or 512, the other
# between 0 and 512, to SHIP_SEAM_EPS: the points ship_lift takes there come out of a division) the higher of the two
# zones' grids, each read at its edge. The ground steps there (the zones' grids do not meet: up to several units on the
# game's maps), and the most of ground - hull over a hull across that line is the higher side's.
const SHIP_SEAM_EPS := 1e-6
static func _ground_hi(m: Dictionary, x: float, y: float) -> float:
	var h := TNData.height_at(m, x, y)
	var outer: Dictionary = m["outer"]
	if outer.is_empty():
		return h
	var e := SHIP_SEAM_EPS
	var in_x := x >= -e and x <= 512.0 + e
	var in_y := y >= -e and y <= 512.0 + e
	if ((in_y and (absf(x) <= e or absf(x - 512.0) <= e)) or (in_x and (absf(y) <= e or absf(y - 512.0) <= e))):
		h = maxf(h, maxf(TNData._planar(m["detail"], clampf(x, 0.0, 512.0), clampf(y, 0.0, 512.0)),
				TNData._planar(outer, (x + 256.0) / 4.0, (y + 256.0) / 4.0)))
	return h


# Half the model's length by class and type, when its node has none (no model in the data: a box).
func _half_len(cls: int, sub: int) -> float:
	if cls == 4:
		return 0.0798 if sub == MINE_TYPE else 0.0
	return float(VEHICLE_HALF[sub]) if cls == 2 and sub >= 0 and sub < VEHICLE_HALF.size() else 0.0


# The benchmark on a film (live/demo_tape.py play --bench): the film waits for this window. Once the mission's map is
# loaded and a few frames are drawn, 'TGO' is said (again until the film's 'TAPE' says it runs)
var bench_film := OS.get_environment("TN_BENCH_FILM") != ""
var film_going := false
# The film benchmark seen from the air (TN_BENCH_FLY, on unless "0"): the photo mode's free camera, flown by Uplink
# around the fight on a path that is the same at every run (so that two results compare), the cockpit and the HUD
# hidden, the player's own suit drawn. Nothing of it outside the film benchmark.
var bench_fly := bench_film and OS.get_environment("TN_BENCH_FLY") != "0"
var fly_t0 := -1
var fly_mid := Vector3.ZERO
# A film can come with its own camera track (camera.json beside tape.gz, TN_BENCH_CAM; made offline from the film's
# content: a cut every few seconds, each shot a move, always aimed at where the shots, blasts and deaths are). It is
# flown on the film's own second ('TAPE'), so it shows the same thing at every run. Without it: the orbit below.
var fly_track := {}
var fly_shot_t := PackedFloat32Array()
var fly_off := -INF                                  # film second - this PC's clock (a packet is only ever late: the largest)


func _fly_load() -> void:
	var p := OS.get_environment("TN_BENCH_CAM")
	if p == "" or not FileAccess.file_exists(p):
		return
	var j = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(j) != TYPE_DICTIONARY or not (j.get("shots") is Array) or not (j.get("focus") is Array):
		return
	if (j["shots"] as Array).is_empty() or (j["focus"] as Array).size() < 2 or float(j.get("focus_step", 0.0)) <= 0.0 or not j.has("seconds") or not j.has("focus_t0"):
		return
	fly_track = j
	for sh in j["shots"]:
		fly_shot_t.append(float(sh["t"]))
	print("benchmark camera: ", fly_shot_t.size(), " shots")


func _fly_v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[2]), float(a[1]))


func _fly_track_at() -> bool:
	if fly_track.is_empty() or fly_off == -INF:
		return false
	var t := fly_off + Time.get_ticks_msec() / 1000.0
	var shots: Array = fly_track["shots"]
	var i := clampi(fly_shot_t.bsearch(t, false) - 1, 0, shots.size() - 1)
	var sh: Dictionary = shots[i]
	var t1: float = fly_shot_t[i + 1] if i + 1 < shots.size() else float(fly_track["seconds"])
	var u := clampf((t - float(sh["t"])) / maxf(t1 - float(sh["t"]), 0.01), 0.0, 1.0)
	var p := _fly_v(sh["from"]).lerp(_fly_v(sh["to"]), u)
	p.y = maxf(p.y, TNData.height_at(current["map"], p.x, p.z) + 0.8)
	var foc: Array = fly_track["focus"]
	var k := clampf((t - float(fly_track["focus_t0"])) / float(fly_track["focus_step"]), 0.0, foc.size() - 1.001)
	var aim := _fly_v(foc[int(k)]).lerp(_fly_v(foc[int(k) + 1]), k - int(k))
	var d := aim - p
	photo_pos = p
	photo_yaw = atan2(-d.x, -d.z)
	photo_pitch = atan2(d.y, Vector2(d.x, d.z).length())
	photo_roll = 0.0
	photo_fov = float(sh.get("fov", 75.0))
	return true


func _fly_start() -> void:
	_photo_set(true)
	if not photo_on:
		return
	photo_freeze = false
	photo_still = false
	if fly_t0 < 0:
		_fly_load()
		fly_t0 = Time.get_ticks_msec()
		fly_mid = cam_to[0]
		photo_pos = fly_mid + Vector3(21.0, 8.0, 0.0)


# each frame: a slow orbit around where the player is (followed with a delay), wider and higher by turns, never
# under 2.5 units above the ground it flies over, looking at the fight
func _fly_path(dt: float) -> void:
	if _fly_track_at():
		return
	var t := (Time.get_ticks_msec() - fly_t0) / 1000.0
	fly_mid = fly_mid.lerp(cam_to[0], clampf(dt / 3.0, 0.0, 1.0))
	var a := t * 0.16
	var r := 21.0 + 9.0 * sin(t * 0.07)
	var p := fly_mid + Vector3(cos(a) * r, 0.0, sin(a) * r)
	var ground: float = TNData.height_at(current["map"], p.x, p.z)
	p.y = lerpf(photo_pos.y, maxf(ground + 3.5, fly_mid.y + 6.5 + 4.0 * sin(t * 0.11 + 1.0)), clampf(dt * 1.5, 0.0, 1.0))
	p.y = maxf(p.y, ground + 2.5)
	photo_pos = p
	var d := fly_mid + Vector3(0.0, 1.0, 0.0) - p
	photo_yaw = atan2(-d.x, -d.z)
	photo_pitch = atan2(d.y, Vector2(d.x, d.z).length())
	photo_roll = 0.0
	photo_fov = 75.0
var film_frames := 0
var film_said := 0
var film_udp: PacketPeerUDP = null

func _film_go() -> void:
	if current.is_empty():
		return
	film_frames += 1
	if film_frames < 8 or Time.get_ticks_msec() - film_said < 250:
		return
	film_said = Time.get_ticks_msec()
	if film_udp == null:
		film_udp = PacketPeerUDP.new()
		film_udp.set_dest_address("127.0.0.1", 47826)
	film_udp.put_packet("TGO".to_ascii_buffer())


# TEST ONLY (13/12/2026): TN_JITTER_LOG=<file> writes, each frame, the camera (place, yaw, pitch), the sky's offset as
# drawn, the last state's game clock and every soldier within 150 units: drawn place and the place of its last state.
# Changes nothing drawn. Unset: nothing.
var jit_path := OS.get_environment("TN_JITTER_LOG")
var jit_f: FileAccess
var jit_cloud := Vector2.ZERO
var jit_n := 0


# TEST ONLY (13/12/2026): TN_EASE_LOG=<file> writes the easing on the game's clock (TN_SMOOTH=2 / co-op guest): a line
# S per new state (our usec, unix time, our ms, its game clock, its step, clk_off, the lateness now - clock, clk_off's
# rise (-1: started afresh), clock_delay, state_due - now), T when the camera takes it (cam_due - now: 1 = taken at
# once) and E per frame (a, cam_due - now, amax, branch: ease / hold (at the state, waiting) / lead (on past it)).
# Changes nothing drawn. Unset: nothing.
var ease_path := OS.get_environment("TN_EASE_LOG")
var ease_f: FileAccess
var ease_n := 0


func _ease_log(kind: String, now: int, step: int, rise: float) -> void:
	if ease_f == null:
		ease_f = FileAccess.open(ease_path + ("_guest.log" if guest_win else "_host.log"), FileAccess.WRITE)
		if ease_f == null:
			ease_path = ""
			return
	var s := ""
	if kind == "S":
		s = "S %d %.4f %d %d %d %.2f %.2f %.3f %.2f %.2f" % [_ticks_usec(), Time.get_unix_time_from_system(), now, gt_clock, step,
				clk_off if clk_off < INF else -1.0, float(now) - float(gt_clock), rise, clock_delay,
				state_due - float(now) if state_due > 0.0 else -9999.0]
	elif kind == "T":
		s = "T %d %.3f %.3f" % [_ticks_usec(), cam_due - cam_t0, state_due]
	else:
		var nowf := _now_ease()
		var a := _cam_a(nowf)
		var am: float = coop_feel.amax(cam_due - cam_t0) if coop_feel != null else 1.0
		var br := "ease" if a < 1.0 else ("lead" if a > 1.0 else "hold")
		s = "E %d %.4f %.3f %.3f %s" % [_ticks_usec(), a, cam_due - nowf, am, br]
	ease_f.store_line(s)
	ease_n += 1
	if ease_n % 200 == 0:
		ease_f.flush()


func _jit_log() -> void:
	if jit_f == null:
		jit_f = FileAccess.open(jit_path + ("_guest.log" if guest_win else "_host.log"), FileAccess.WRITE)
		if jit_f == null:
			jit_path = ""
			return
	var c := camera.position
	var s := "F %d %.4f %.4f %.4f %.4f %.5f %.5f %.4f %.4f %d %d %d" % [_ticks_usec(), Time.get_unix_time_from_system(), c.x, c.y,
			c.z, yaw, pitch, jit_cloud.x, jit_cloud.y, sm_n, gt_clock, live_me]
	for idx in live_ents:
		if int(live_ents[idx][0]) != 1:
			continue
		var node := _live_node(idx)
		if node == null or not is_instance_valid(node) or not node.visible or not node.has_meta("soldier"):
			continue
		var p := node.global_position
		if p.distance_to(c) > 150.0:
			continue
		var sm: Array = node.get_meta("sm", [])
		var t: Vector3 = (sm[1][0] as Vector3) if sm.size() > 1 else p
		s += " %d:%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%d,%d,%d" % [idx, p.x, p.y, p.z, t.x, t.y, t.z, 1 if node.has_meta("gait") else 0,
				1 if node.get_meta("own", false) else 0, mini(_ticks() - int(node.get_meta("jt", -100000)), 99999)]
	jit_f.store_line(s)
	jit_n += 1
	if jit_n % 60 == 0:
		jit_f.flush()


# co-op guest: his free look let go, back to his suit's view in ~0.3 s; turned as _live_smooth turns the camera (his
# look past the game's limit with it: without it the frame's camera was drawn without look_down.gd's turn until
# _live_smooth set it again)
func _guest_look_return(delta: float) -> void:
	if not guest_win or look_off == Vector2.ZERO:
		return
	if not (free_look or _guest_alt_look() or (guest_keys != null and guest_keys.head_busy())):
		look_off = look_off.move_toward(Vector2.ZERO, delta * 6.0)
	if not photo_on:
		camera.rotation = _look_rotation()


# the camera's turn: the game's view, the guest's free look, the look past the game's limit (look_down.gd)
func _look_rotation() -> Vector3:
	return Vector3(pitch + look_off.y + (look_dn.extra if look_dn != null else 0.0), yaw + look_off.x, 0)


func _process(delta: float) -> void:
	if bench_film and not film_going:
		_film_go()
	ease_frame = _ticks_usec() / 1000.0               # (TN_SMOOTH=2: this frame's time, _now_ease)
	_beam_held_tick()
	if not live:
		_oldschool_palette()
	_guest_look_return(delta)
	if hd_movie_box != null and hd_movie_box.visible and hd_movie.get_video_texture() != null:
		var vsz := hd_movie.get_video_texture().get_size()
		if vsz.y > 0:
			hd_movie_box.ratio = vsz.x / vsz.y           # the video at its own proportions, black around
	# the shaders' time (tn_time: the water, a disruptor's haze) and the weather's: Uplink's own, stopped with its clock
	var still := clock_stop >= 0
	if not still:
		scene_t = fmod(scene_t + delta, 3600.0)
		RenderingServer.global_shader_parameter_set("tn_time", scene_t)
	if weather_node != null and not (still and photo_still):
		weather_t = fmod(weather_t + delta, 3600.0)
		(weather_node.material_override as ShaderMaterial).set_shader_parameter("now", weather_t)
	_sync_sun_half()
	_clouds_update(delta)
	_cloud_shadows_drift(0.0 if still else delta)   # (the photo mode's pause: the scene still, its shadows too)
	_sky_items_place()
	_steep_suits()
	sky_root.position = camera.position
	if live:
		_live_update()
		_pause_note_update()
		if coop_motion != null:
			coop_motion.frame()                          # (co-op guest: his shots between views, coop_motion.gd)
		if bench_fly and film_going and not photo_on and not menu_mode and not current.is_empty() and live_units_seen >= 2 and cam_to.size() > 0:
			_fly_start()
		if photo_on:
			_photo_update()
		_dust_update()
		_own_body_place()
		_gait_update(0.0 if still else delta)
		_own_body_rigid(0.0 if still else delta)      # (co-op guest: his body under his eye)
		_own_body_follow()
		if photo_on and not bench_fly:               # (the film's scene runs: its suits are posed from its camera)
			_photo_repose()                          # (once paused: every suit as the game draws one up close)
			_photo_views()                           # (every pose of this frame given: their views from the photo camera)
		_own_shadow_fit()
		_waypoint_update(0.0 if still else delta)
		if hud and not _photo_hides():
			_compass_update()
		sky_root.position = camera.position
		if jit_path != "":
			_jit_log()
		return
	if (list.has_focus() or get_viewport().gui_get_focus_owner() is LineEdit) and not look:
		return
	if editor and editor.active and editor.ctrl_chord:
		return                                    # (the editor's Ctrl+S / Ctrl+Z: no flying down until Ctrl is up)
	var b := camera.global_transform.basis
	var move := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		move -= b.z
	if Input.is_physical_key_pressed(KEY_S):
		move += b.z
	if Input.is_physical_key_pressed(KEY_A):
		move -= b.x
	if Input.is_physical_key_pressed(KEY_D):
		move += b.x
	if Input.is_physical_key_pressed(KEY_SPACE):
		move += Vector3.UP
	if Input.is_physical_key_pressed(KEY_CTRL):
		move -= Vector3.UP
	if move != Vector3.ZERO:
		var fast := 4.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0
		camera.position += move.normalized() * speed * fast * delta


# ------------------------------------------------------------------ optional extras
# Novelties on top of the game's look, each on unless turned off (the launcher's "In game" switches, or the
# environment: TN_FX_<NAME>=0), each in its own script, nothing of them made when off:
# TN_FX_MARKS    impact marks where the shots hit the ground (fx_marks.gd)
# TN_FX_LIGHTS   light from the shots: gun flashes, flying bolts, blasts (fx_lights.gd)
# TN_FX_TRACKS   footprints of the walking suits and mechs, tracks of the ground vehicles (fx_tracks.gd)
# TN_FX_CLOUD_SHADOWS  the sky's clouds cast drifting shadows on the ground (_cloud_cover, terrain.gdshader)
# TN_FX_LOOK_DOWN the view turns on down past the game's 45 degrees, onto the player's own legs (look_down.gd)
# TN_FX_CLIFFS    steep faces textured along the slope instead of stretched tiles (terrain.gdshader cliffs)
# TN_FX_STARS     the space skies' stars as sharp points at the window's resolution (sky.gdshader star_scale)
var fx_shots: Node               # the game's shots followed (fx_shots.gd), for the extras that need them
var fx_smoke: Node               # real smoke (fx_smoke.gd), null: off (the game's discs, the old wisps)
var smoke_test := 0.0            # (tests: a cloud that far ahead of the view, fx_smoke.gd)
var look_dn: Node                # looking down past the game's limit (look_down.gd), null: off
const FX_NOT_FOLLOWED := [28, 29, 31, 32, 33]   # class 6: beams, particles, lightning, debris, burst suits


func _extras() -> void:
	if live and OS.get_environment("TN_FX_MARKS") != "0":         # (the co-op guest too: the shots are in his views)
		var mk: Node = load("res://scripts/fx_marks.gd").new()
		mk.v = self
		mk.shots = _fx_shots()
		add_child(mk)
	if live and _fx_more("smoke"):         # (the co-op guest too: the clouds are sent to him)
		fx_smoke = load("res://scripts/fx_smoke.gd").new()
		fx_smoke.v = self
		add_child(fx_smoke)
	if live and _fx_more("mirror"):        # (a trial: the water's real mirror, fx_mirror.gd)
		var mr: Node = load("res://scripts/fx_mirror.gd").new()
		mr.v = self
		add_child(mr)
	if live and OS.get_environment("TN_FX_LIGHTS") != "0":
		var lt: Node = load("res://scripts/fx_lights.gd").new()
		lt.v = self
		lt.shots = _fx_shots()
		add_child(lt)
	if live and OS.get_environment("TN_FX_TRACKS") != "0":         # (host, solo and guest: from the units they draw)
		var tr: Node = load("res://scripts/fx_tracks.gd").new()
		tr.v = self
		add_child(tr)
	if live and not guest_win and OS.get_environment("TN_TAPE_PLAY") != "":
		demo_player = load("res://scripts/demo_player.gd").new()
		demo_player.v = self
		add_child(demo_player)
	if live and not guest_win and OS.get_environment("TN_DEMO") != "":   # a demo recorded or played, the benchmark
		demo_bench = load("res://scripts/demo_bench.gd").new()
		demo_bench.v = self
		add_child(demo_bench)
	if live and OS.get_environment("TN_FX_LOOK_DOWN") != "0":     # (the co-op guest too: his own suit, his own look)
		look_dn = load("res://scripts/look_down.gd").new()
		look_dn.v = self
		if guest_win:
			look_dn.setup_guest()
		add_child(look_dn)


func _fx_shots() -> Node:
	if fx_shots == null:
		fx_shots = load("res://scripts/fx_shots.gd").new()
		fx_shots.v = self
		add_child(fx_shots)
	return fx_shots


# Cloud shadows (TN_FX_CLOUD_SHADOWS): how thick the sky's cloud layer is, texel by texel, for the ground's shader
# (terrain.gdshader cloud_shadows), which looks it up where the sun's ray from the ground meets the cloud ceiling
# (the height the sky is drawn with at the drop zone: 0.0478 x (the mission's cloud height - 8 x the eye's), _sky_to)
# and darkens by rows of the planet's light table. The sky's wind offset moves it (_clouds_update gives the ground's
# materials the sky's cloud_off): the shadows drift with the clouds. On the planets' skies the clouds are the light,
# pale texels on a deeper sky (thick = light); a storm sky is grey all over, its darker texels the thicker cloud,
# and shades half as much. No clouds (the space skies): no shadows.
var fx_cloud_shadows := OS.get_environment("TN_FX_CLOUD_SHADOWS") != "0"
var fx_stars := OS.get_environment("TN_FX_STARS") != "0"
var cloud_cover: ImageTexture
# The modern look's cloud shadows (2.8 beta 2): patches cut out of the sky's own cloud texture, hardly blurred (its
# clouds, 20 to 60 texels across, laid 1.6 to a world unit: patches of 12 to 40 units, several in a view), where
# the sky is thickest; a border a few units wide. They drift at CLOUD_PATCH_SPEED world units per texel of the sky's
# drift (missions 9 / 36: ~0.6 / 1.2 units a second, a patch crosses a hill in 20 to 40 s; no wind, still).
# Three looks (TN_CLOUD_SHADOW_LOOK = A, B or C): [share of the ground covered, border (rank), light rows taken, the
# least light left]; the cover follows the sky's cloudiness (cloud_amount). The old school look keeps its whole rows.
const CLOUD_PATCH_SPEED := 0.4
# 2.8: broad soft masses that change shape as they drift, never still (CLOUD_WIND units a second with no wind at all:
# the slow patches with sharp borders read as holes in the ground, owner 05/12). Wide borders, lighter shade.
const CLOUD_WIND := 2.5
const CLOUD_LOOKS := {"A": [0.36, 0.16, 2.8, 0.64], "B": [0.42, 0.17, 3.6, 0.56], "C": [0.50, 0.12, 4.6, 0.46]}
var cloud_patch: ImageTexture
var cloud_amount := 0.45                 # the sky's share of cloud (texels over the middle of its range)


func _cloud_look() -> Array:
	var lk: Array = (CLOUD_LOOKS.get(OS.get_environment("TN_CLOUD_SHADOW_LOOK").to_upper(), CLOUD_LOOKS["B"]) as Array).duplicate()
	lk[0] = float(lk[0]) * clampf(cloud_amount / 0.45, 0.75, 1.25)
	return lk


func _cloud_cover(clouds: Texture2D) -> ImageTexture:
	if clouds == null:
		return null
	var img := clouds.get_image()
	if img == null or img.get_width() != 256 or img.get_height() != 256:
		return null
	img.convert(Image.FORMAT_RGB8)
	var d := img.get_data()
	var lum := PackedFloat32Array()
	lum.resize(65536)
	var sat := 0.0
	for i in 65536:
		var r := d[3 * i] / 255.0
		var g := d[3 * i + 1] / 255.0
		var b := d[3 * i + 2] / 255.0
		lum[i] = 0.3 * r + 0.59 * g + 0.11 * b
		sat += maxf(r, maxf(g, b)) - minf(r, minf(g, b))
	var sorted := lum.duplicate()
	sorted.sort()
	var lo: float = sorted[6553]
	var hi: float = sorted[58982]
	# a plain or grey overcast sky (a storm's ceiling, the pale skies of the grey planets) lights the ground evenly: no
	# patches (its texture's faint grain cast as shadows read as dirt sliding over the ground); nor at night
	if hi - lo < 0.08 or sat / 65536.0 < 0.04 or sun_to.y < 0.08:
		return null
	# the modern look's patches: the clouds themselves, a light blur (their grain off), ranked as below
	var mid := 0.5 * (lo + hi)
	var thick := 0
	for i in 65536:
		if lum[i] > mid:
			thick += 1
	cloud_amount = thick / 65536.0
	var pl := lum.duplicate()
	for _round in 2:
		pl = _wrap_blur(pl, 256, 3)
	var pr := pl.duplicate()
	pr.sort()
	var pout := PackedByteArray()
	pout.resize(65536)
	for i in 65536:
		pout[i] = int(255.0 * pr.bsearch(pl[i]) / 65535.0)
	cloud_patch = ImageTexture.create_from_image(Image.create_from_data(256, 256, false, Image.FORMAT_R8, pout))
	# big soft patches: the cloud texture blurred wide, wrapping round as it tiles (no seam), three passes
	for _round in 3:
		lum = _wrap_blur(lum, 256, 10)
	# each texel's rank among the sky's (0 the thinnest, 1 the thickest): the shader shades the thickest shares of the
	# sky, whatever the texture's contrast once blurred
	var ranked := lum.duplicate()
	ranked.sort()
	var out := PackedByteArray()
	out.resize(65536)
	for i in 65536:
		out[i] = int(255.0 * ranked.bsearch(lum[i]) / 65535.0)
	return ImageTexture.create_from_image(Image.create_from_data(256, 256, false, Image.FORMAT_R8, out))


# TN_HUD_DRAWN (12/12/2026): the game's marks over its 3D (its brackets, its lock's ticks, armour bar and label) drawn by
# Uplink itself, every frame, on the units as Uplink draws them (game_marks.gd), the game's own being hidden by the
# bridge ('GMK' at the end of 'PAL', live_bridge.hud_drawn_marks). Moving the game's pixels came apart under fire (the
# impacts' red is the label's) and shook by a game pixel (his videos, 11/12/2026). TN_HUD_DRAWN=0: the old way.
const GameMarks = preload("res://scripts/game_marks.gd")
const GM_LGRes = preload("res://scripts/lgres.gd")
const GM_NONE := Vector2(-100000, -100000)
const GM_CHEST := 0.2        # a soldier: the game's point is up its chest, not its model's middle
var gm := {}
var gm_t := 0
var gm_pal := PackedColorArray()
var gm_pal_raw := PackedByteArray()
var gm_clip: Control
var gm_canvas: Control
var gm_letters: RefCounted
var gm_texts := {}
var gm_hello_t := 0
var gm_want := OS.get_environment("TN_HUD_DRAWN") != "0"
var gm_dbg := OS.get_environment("TN_GM_DEBUG")
var gm_dbg_t0 := 0
var gm_dbg_shots := 0
var gm_still := [0, Transform3D(), Vector3(), 0, 0]   # (_gm_learn: unit, view, its place, since, last picture)


func _gm_setup(layer: CanvasLayer) -> void:
	gm_clip = Control.new()                         # the game's 3D window only, over the HUD's picture
	gm_clip.clip_contents = true
	gm_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gm_clip.visible = false
	layer.add_child(gm_clip)
	layer.move_child(gm_clip, 0)                    # (under the HUD's picture: its cockpit in front, as in the game)
	gm_canvas = Control.new()
	gm_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gm_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	gm_clip.add_child(gm_canvas)
	gm_canvas.draw.connect(_gm_draw)


func _gm_parse(pk: PackedByteArray) -> void:
	var o := 15 + 768 + 16 + 12
	if pk.size() < o + 25 or pk.slice(o, o + 3).get_string_from_ascii() != "GMK":
		gm = {}
		return
	var fl: int = pk[o + 4]
	var iff := []
	for i in int(pk[o + 24]):
		var q := o + 25 + 7 * i
		if q + 7 > pk.size():
			break
		iff.append([pk.decode_u16(q), int(pk[q + 2]), Vector2(pk.decode_s16(q + 3), pk.decode_s16(q + 5))])
	gm = {"on": (fl & 1) != 0, "map": (fl & 2) != 0, "ticks": (fl & 4) != 0, "far": (fl & 8) != 0,
		"aim": (fl & 16) != 0, "hover": (fl & 128) != 0, "lock": pk.decode_u16(o + 5), "label": pk.decode_u16(o + 7),
		"cls": int(pk[o + 9]), "type": int(pk[o + 10]), "kind": int(pk[o + 11]), "arg": int(pk[o + 12]),
		"bar": int(pk[o + 13]), "tc": [int(pk[o + 14]), int(pk[o + 15]), int(pk[o + 16]), int(pk[o + 17])],
		"metres": pk.decode_u16(o + 18), "p": Vector2(pk.decode_s16(o + 20), pk.decode_s16(o + 22)), "iff": iff,
		"box": Rect2(pk.decode_s16(o - 8), pk.decode_s16(o - 6), pk.decode_s16(o - 4) - pk.decode_s16(o - 8) + 1,
				pk.decode_s16(o - 2) - pk.decode_s16(o - 6) + 1)}
	gm_t = Time.get_ticks_msec()
	var raw := pk.slice(15, 15 + 768)
	if raw != gm_pal_raw:
		gm_pal_raw = raw
		gm_pal.resize(256)
		for i in 256:
			gm_pal[i] = Color8(raw[3 * i], raw[3 * i + 1], raw[3 * i + 2])


func _gm_on() -> bool:
	return gm_want and not gm.is_empty() and gm["on"] and not gm["map"] \
		and not guest_win and not menu_mode and not _photo_hides() and hud_rect != null and hud_rect.visible \
		and hud_win.size.x > 0 and hud_win.size.y > 0 and gm_pal.size() == 256 and camera != null \
		and camera.projection == Camera3D.PROJECTION_FRUSTUM


func _gm_frame() -> void:
	if gm_clip == null:
		return
	if gm_want and play and not guest_win and Time.get_ticks_msec() - gm_hello_t > 1000:
		gm_hello_t = Time.get_ticks_msec()
		_play_send("GMKV".to_ascii_buffer() + PackedByteArray([1]))     # (the bridge hides only while this comes)
	var on := _gm_on()
	gm_clip.visible = on
	if not on:
		return
	var vs := get_viewport().get_visible_rect().size
	var k := vs / Vector2(320.0, 400.0)
	gm_clip.position = Vector2(hud_win.position) * k
	gm_clip.size = Vector2(hud_win.size) * k
	gm_canvas.position = -gm_clip.position
	gm_canvas.size = vs
	gm_canvas.queue_redraw()


func _mark_parts(n: Node3D) -> Array:
	if n.has_meta("mark_parts"):
		return n.get_meta("mark_parts")
	var parts: Array = []
	var todo: Array = [n]
	while not todo.is_empty():
		var x = todo.pop_back()
		todo.append_array(x.get_children())
		if x is MeshInstance3D and (x as MeshInstance3D).mesh != null:
			parts.append(x)
	n.set_meta("mark_parts", parts)
	return parts


# where Uplink draws unit e now, as the game's point for its marks (its model's middle, up a soldier's chest), in the
# game's 320 x 400 units; that point on the model is taken again every half second and eased (limbs: no wobble)
func _gm_anchor(e: int, cls: int, k: Vector2, lock := false) -> Vector2:
	var n := _live_node(e)
	if n == null or not is_instance_valid(n) or not n.is_visible_in_tree():
		return GM_NONE
	var now := Time.get_ticks_msec()
	if not n.has_meta("gm_mid") or now - int(n.get_meta("gm_mid_t")) > 500:
		var ab := AABB()
		var first := true
		for x in _mark_parts(n):
			var mi := x as MeshInstance3D
			if mi != null and is_instance_valid(mi) and mi.is_visible_in_tree():
				var b: AABB = mi.global_transform * mi.get_aabb()
				ab = b if first else ab.merge(b)
				first = false
		var loc := Vector3(0, 0.35, 0)
		if not first:
			loc = n.to_local(ab.get_center() + Vector3(0, ab.size.y * GM_CHEST if cls == 1 else 0.0, 0))
		if n.has_meta("gm_mid"):
			loc = (n.get_meta("gm_mid") as Vector3).lerp(loc, 0.5)
		n.set_meta("gm_mid", loc)
		n.set_meta("gm_mid_t", now)
		n.set_meta("gm_h", ab.size.y if not first else 1.0)
	var p := n.to_global(n.get_meta("gm_mid"))
	if lock:
		p.y += float(n.get_meta("gm_up", 0.0))
	if camera.is_position_behind(p):
		return GM_NONE
	return _order_pixel(p) / k


# the game's point of its lock is not its model's middle on every model (a Centauri transport: 16.6 rows higher at
# 30 m, a light tank 5 lower, 20/12/2026): while the view and the unit hold still, the height is taken from the
# game's point P (the bridge finds it in the game's picture), eased, kept on the unit
func _gm_learn(e: int, c: Vector2, k: Vector2) -> void:
	var n := _live_node(e)
	var t := camera.global_transform
	var now := Time.get_ticks_msec()
	if gm_still[0] != e or t.origin.distance_to(gm_still[1].origin) > 0.02 or t.basis.z.dot(gm_still[1].basis.z) < 0.99999 \
			or n.global_position.distance_to(gm_still[2]) > 0.02:
		gm_still = [e, t, n.global_position, now, gm_t]
		return
	if now - int(gm_still[3]) < 250 or gm_t == int(gm_still[4]) or now - gm_t > 150 or gm["p"].x <= -32768.0:
		return
	gm_still[4] = gm_t
	var up := float(n.get_meta("gm_up", 0.0))
	var p := n.to_global(n.get_meta("gm_mid")) + Vector3(0, up, 0)
	var s := (_order_pixel(p + Vector3.UP) / k).y - c.y      # (game rows a unit up)
	var err: float = gm["p"].y - c.y
	if absf(s) < 0.5 or absf(err) > 40.0:
		return
	var lim := 0.6 * float(n.get_meta("gm_h", 1.0))
	n.set_meta("gm_up", clampf(up + 0.3 * err / s, -lim, lim))


func _gm_text(rid: int, i: int) -> String:
	if not gm_texts.has(rid):
		var r = GM_LGRes.open(data.data_dir().path_join("RESGAME.RES"))
		gm_texts[rid] = r.strings(rid) if r and r.has(rid) else PackedStringArray()
	var s: PackedStringArray = gm_texts[rid]
	return s[i] if i >= 0 and i < s.size() else ""


func _gm_font() -> RefCounted:
	if gm_letters == null:
		gm_letters = preload("res://scripts/game_letters.gd").new()
		var r = GM_LGRes.open(data.data_dir().path_join("RESHLMHI.RES"))
		if r and r.has(503):
			gm_letters.f = r.data(503)
	return gm_letters


func _gm_cls(e: int) -> int:
	return int(live_ents[e][0]) if live_ents.has(e) else 0


func _gm_draw() -> void:
	if not _gm_on():
		return
	var ci := gm_canvas
	var k := get_viewport().get_visible_rect().size / Vector2(320.0, 400.0)
	var px := Vector2.ONE / k                         # (on the window's pixels, never the game's: no steps of 6)
	var w := Rect2(hud_win).grow(16.0)
	for r in gm["iff"]:                                # the brackets first, then the lock and its text (the game's order)
		var e: int = r[0]
		if (e == gm["lock"] and e != 0) or e == live_player:
			continue                                   # (the lock: its ticks below; a hovered unit keeps its brackets)
		var c := _gm_anchor(e, _gm_cls(e), k)
		if c == GM_NONE:
			if _live_node(e) != null:
				continue                               # (behind the eye)
			c = r[2]                                   # (a unit Uplink does not draw: where the game had it)
		c = (c / px).round() * px
		if not w.has_point(c):
			continue
		GameMarks.brackets(ci, k, c.x, c.y, ColourVision.idx(gm_pal, r[1]))
		if ColourVision.on() and ColourVision.is_foe(r[1]):
			ColourVision.foe_cue(ci, c.x + 0.5, c.y - 11.0, k, ColourVision.foe_colour())
	var lab: int = gm["label"]
	if lab == 0:
		return
	var cl: Vector2 = _gm_anchor(lab, gm["cls"], k, gm["ticks"])
	if cl == GM_NONE:
		if _live_node(lab) != null:
			return                                      # (behind the eye)
		cl = gm["p"] if gm["p"].x > -32768.0 else gm["box"].get_center()   # (not drawn by Uplink: the game's point)
	elif gm["ticks"]:
		_gm_learn(lab, cl, k)
	cl = (cl / px).round() * px
	if not Rect2(hud_win).has_point(cl):
		return                                          # (out of the window: the game drops its label there too)
	if gm_dbg != "":
		_gm_debug(lab, cl)
	if gm["ticks"]:
		var tc := []
		for t in gm["tc"]:
			tc.append(ColourVision.idx(gm_pal, t))
		GameMarks.ticks(ci, k, cl.x, cl.y, tc, gm["aim"])
	var name := ""
	match int(gm["kind"]):
		1: name = _gm_text(375, gm["arg"])
		2: name = _gm_text(364, gm["arg"])
		3:
			name = data.type_name(gm["cls"], gm["type"])
			if name.begins_with("?"):
				name = ""
	if name == "":
		return                                          # (no name: the game draws its ticks only)
	var mark := _gm_text(370, 2) if not gm["ticks"] else _gm_text(370, 0x11 if gm["far"] else 1)
	var red := ColourVision.idx(gm_pal, 0x44)
	GameMarks.label(ci, k, _gm_font(), GameMarks.lines(_gm_text(370, 0), name, gm["metres"], mark),
			cl.x + 12.0, cl.y - 5.0, red, 12.0)
	if gm["ticks"] and gm["bar"] > 0:
		GameMarks.bar(ci, k, cl.x, cl.y + 12.0, gm["bar"], gm_pal[0x1D], ColourVision.idx(gm_pal, 0x84), red)


# TN_GM_DEBUG=<folder>: a line a frame (the drawn point, the game's point, its box's middle) in gm.txt
func _gm_debug(e: int, c: Vector2) -> void:
	var f := FileAccess.open(gm_dbg.path_join("gm.txt"), FileAccess.READ_WRITE if FileAccess.file_exists(gm_dbg.path_join("gm.txt")) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("%d e %d drawn %.2f %.2f P %.0f %.0f box %.1f %.1f ticks %d bar %d metres %d" % [Time.get_ticks_usec(), e,
			c.x, c.y, gm["p"].x, gm["p"].y, gm["box"].get_center().x, gm["box"].get_center().y, int(gm["ticks"]), gm["bar"], gm["metres"]])
	f.close()
	if gm["ticks"] and gm_dbg_t0 == 0:                # (TN_GM_DEBUG_DELAY ms after the first lock: 300 frames in a row)
		gm_dbg_t0 = Time.get_ticks_msec()
	var wait := int(OS.get_environment("TN_GM_DEBUG_DELAY")) if OS.get_environment("TN_GM_DEBUG_DELAY") != "" else 300
	if gm_dbg_t0 > 0 and Time.get_ticks_msec() - gm_dbg_t0 > wait and gm_dbg_shots < 300:
		var name := gm_dbg.path_join("g%03d.png" % gm_dbg_shots)
		gm_dbg_shots += 1
		RenderingServer.frame_post_draw.connect(func():
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(name), CONNECT_ONE_SHOT)
