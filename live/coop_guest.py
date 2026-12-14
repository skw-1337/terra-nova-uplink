# Coop (TN+ Coop build only): a second player drives a teammate and sees through his eyes in a second Uplink window.
# TN+ Coop puts the coop code in the game at the main menu (code 0x46B040); this module picks the teammate, sends the
# guest's commands, aim and fire to the game (data page 0x46C000) and the guest's camera to his window (port 47831).
# Input: an XInput gamepad (left stick move / strafe, right stick look, right trigger fire) or the guest window
# itself (W/S/A/D, mouse, left button, F8 = next teammate), on port 47834. Online (--guest-remote) the local pad is not
# read: the guest window's coop_net.gd sends its own gamepad as 'P' packets (lx, ly, rx, ry int8 with XInput signs,
# fire 0 / 1), used only while fresh (0.3 s). The guest window's HUD gets 'GHD' packets (coop_hud.gd). Online the
# view goes as coop_view.py messages (keyframes, deltas, decor), view_hz a second; 'R' from the guest: decor again.
import builtins, ctypes, json, math, os, random, socket, struct, threading, time, traceback, zlib
from game_addr import ga
import game_addr
import host_state
import coop_voice
from coop_voice import SuitVoice
import coop_music
import coop_skip
import coop_lobby, coop_view
import coop_shot_log, coop_gun_flash
import coop_fx_relay
from coop_name import NameTag
from guest_equipment import GuestEquipment
from coop_aim import GuestAim
from coop_unit_hits import UnitHits, ON as UNIT_HITS_ON
import coop_unit_hits
import coop_map_split
from coop_own_sound import OwnSounds
from coop_world_sound import WorldSounds
import coop_guard                    # an error in the guest's code no longer stops the bridge (protect, end of file)
import coop_zones
from coop_zones import ZonePlace
import eye_hold                      # his eye kept while his suit stands still (eye_hold.py)
from coop_target import GuestTarget, ON as TARGET_ON
import coop_build                    # the game's TN+ coop build against this Uplink's, said to both windows
import bridge_beat                   # the views to an online guest on the bridge's beat
from coop_run import GuestRun, TAG as RUN_TAG
from coop_crouch import GuestCrouch
from coop_task import GuestTask       # his specialist's task with the game's own start and timer (coop_task.py)
import coop_space_push
from coop_spec_view import SpecView     # what the host's screen shows over its 3D, for a guest who watches him
# his shots at what his crosshair is on (coop_aim.py; TN_COOP_AIM=0: 30 units along his view, as before), and each
# shot's aim in the bridge's output (TN_COOP_AIMLOG=1)
AIM_ON = os.environ.get('TN_COOP_AIM') != '0'
AIM_LOG = os.environ.get('TN_COOP_AIMLOG') == '1'
PICK_FRESH = 0.3                     # his window's pick used this long after it came (s)

CAVE = 0x46B040
CAVE_WAIT = 60                    # seconds the bridge waits for it before saying it is missing
G_ON, G_FIRE, G_ID, G_TIM, G_CTRL, G_TGT = 0x46C000, 0x46C001, 0x46C002, 0x46C010, 0x46C020, 0x46C048
G_HIT = 0x46C200                  # 1v1 hit mailbox (TN+ Coop coop3): 1, +2 entity hit, +6 the guest's projectile that hit it
# versus: the guest's shots never collide with the host, so the bridge watches them (projectile entities: class 5, record
# 0x39BDF0 + n*0x1E, +6 the shooter, +0x16 range left) and sends the game a hit for one that crosses the host's body; the
# game then does the rest (damage by weapon, side hit, shield, armour, death). Spent ones (range 0) are retired (range -1)
# or they pile up and the guest cannot fire any more
PROJ, PROJ_N = ga(0x39BDF0), 0x1E
HIT_R, HIT_Z = 0.9, (-0.2, 2.6)    # the host's body: radius, height from his feet
G_JUMP, G_JV = 0x46C004, 0x46C120  # jump mailbox (TN+ Coop 1.2.2-coop2 and later): 1 = add G_JV (16.16) to the body's
                                  # speed (0x2F0CA5); one slot: written only once the cave has taken the last one
SHIFT = {0x2A, 0x36}              # Shift + a direction key: the game's directional jump (Bound, 0x27681D)
# W S A D: angle from the heading. The game's offsets: +0x4000 for C / Alt+Right (right), +0x8000 X / Down, +0xC000 Z /
# Alt+Left (left); the guest's A / D walk left / right, his S is back
JUMP_DIR = {0x11: 0.0, 0x1F: math.pi, 0x1E: -math.pi / 2, 0x20: math.pi / 2}
# His Stop key (the game's 0x1F): the game's "stop" is forward at half speed, not taken while Forward is held, and
# Back (-1) is added in every case (its 0x2D7F2C; measured on the host, 07/12/2026). On the wire his window's 0x1F
# has always been his BACK command (scripts/viewer.gd GUEST_KEYS turns the game's 0x2D into it, and sent nothing for
# Stop), so his Stop comes as a code of its own, STOP_KEY, which an older bridge drops. With Shift it bounds forward,
# as the game's list has it (0x2765F4: W, S, the up arrow -> the heading). TN_COOP_STOP=0: dropped here too, as before
STOP_ON = os.environ.get('TN_COOP_STOP') != '0'
STOP_KEY = 0x5F
if STOP_ON:
    JUMP_DIR[STOP_KEY] = 0.0
JUMP_V, JUMP_WAIT = (120, 80), 0xFA   # the game's one kick (flat, up) and its wait on the game clock (ms)
BOUND_GATE = 0x3C8                # suit record: the game's Bound only while this (signed) is under 0x30000 (meaning unknown)
# The game's Bound is tried on each press the game sees of a move key while Shift is down (0x276849), the key's
# repeats included: a held key repeats as the PC keyboard does in DOSBox (typematic: after 0.5 s, 10.9 a second),
# whatever Windows sends it. His window sends a press once, so his held move keys repeat here the same way. It leaps
# only if 4 footsteps have gone by (0x441361: +1 at each plant of a foot, 0x27E5B8; back to 0 once the legs leave the
# ground, 0x27FFDC) and while no foot swings (0x441359, from the contact test 0x27EDA0): a try now and then lands in
# the short stance after a plant. Holding Shift + W, the host leaps once in 1.7 to 5.4 s (3.2 s on average, 0.15 of
# the plants that pass the other gates). The game counts the player's feet only; the guest's are counted from his
# suit's feet (state bytes FEET, 2 = planted: legs record suit +0xDE, foot n at +0x235 + n x 0x44 + 0x18, state at
# +0x28). The game moves them only while his suit is drawn on the host's screen; else they stay planted and each
# 0.29 s of walking (the stride, host and guest alike) counts as a footstep, with the stance after it as one game update
REPEAT = (0.5, 1 / 10.9)
FEET, STEPS, STRIDE, STILL, STANCE = (0x353, 0x397), 4, 290, 600, 16
# Measured on the host (09/12/2026, Shift + W, 12 s): the game does NOT put 0x441361 back to 0 at a Bound; it keeps
# counting (11 -> 27) and goes back to 0 only once the suit really leaves the ground. With 4 steps reached, the
# host's Bounds come in runs, one every 0.25 to 0.4 s, and his "on the ground" state (0x441359 = 0) holds about a
# third of each stride. The guest now does the same: his count is cleared only when he is off the ground (outside
# the 0.25 band), and with his feet not drawn the stance after a footstep lasts a third of a stride.
# TN_COOP_BOUND_OLD=1: as before (count cleared at each Bound, 16 ms of stance)
BOUND_OLD = os.environ.get('TN_COOP_BOUND_OLD') == '1'
if not BOUND_OLD:
    STANCE = STRIDE // 3
CONTACT = ((0xE2, (1, 2)), (0x353, (1,)), (0x397, (1,)))   # suit bytes: any of these values = off the ground (0x27EDA0)
# Lock (right button, gamepad RB), as the game's for its player (a click in its 3D view, 0x269F28, or its next-target
# key, then 0x262D4C): of the units in his view (the game's list of those on its screen; here within his field of
# view, 84.5 degrees across, and 120 units), not one of the squad, the one nearest the middle; the game then plays its
# lock sound (2021, his window plays it) and keeps the target while it is on his screen or within his suit's sensor
# range (suit +0xB6, 16.16 metres: / 6 for units, 0x262B00), else drops it. While it stays within 30 degrees of his view
# his shots aim at its middle. Right button again: as the game's click (0x262D4C), the unit under it instead, or no
# target when nothing is under it. (It was the unit within 12 degrees of the middle only: a click a little off a
# target locked nothing.)
LOCK_PICK, LOCK_KEEP, LOCK_RANGE = math.radians(42.25), math.radians(30), 120.0
LOCK_PICK_V, LOCK_KEEP_V = math.radians(32), math.radians(60)   # (the view's height: 3/4 of its width)
# What the game lets its player lock (read in its code, 02/12/2026; the guest could lock units only, his right button
# on a building locked nothing): its click (0x269F28) takes a unit it drew whose class (entity +1) is 1 to 4 (suits,
# vehicles, probes, buildings), or class 0 when its type's flag is set (LOCK_FLAG + 3 x type: the lamps, ...). Its
# next / previous target keys (0x292FC4) go round the units it drew within the suit's sensor range that its filter
# 0x292E20 lets through: classes 1 to 3 but the types of CYCLE_SKIP, class 4 of the types CYCLE_BUILDINGS only, left
# to right on its screen (the left edge of each one's box). Its aim at a target (0x298730): a unit's entity height
# (classes 1-3: their middle, here + 0.35 as before), a building's (class 4, flagged class 0) from its base up half the
# height of its model (its class's table CLASS_TABLE, the type's record, by the model's kind)
LOCK_FLAG, CLASS_TABLE = ga(0x3960C4), ga(0x3C5DD0)
CYCLE_SKIP, CYCLE_BUILDINGS = {1: (0, 1, 2, 13), 2: (2,), 3: (0, 1, 7)}, (0x45, 0x46, 0x47)
SENSOR = 0xB6
PICK_HALF, PICK_GROW, PICK_SIZE, PICK_NEAR = 149.0, 20.0, 0.8, math.radians(8)   # (the game's 3D window's half width, its click margin, a unit's half size, the nearest's cone)
# His lock as his shot's target (coop_target.py, TN+ coop6): the game hands its player's lock to his fire only while
# its crosshair is on that unit's box (0x269E7C -> 0x269DBC: within 20 pixels across of the middle of the box it draws
# round the unit, and 20 rows up or down, 40 while the byte 0x38FBFE is set), else no target. The same window here
# round his crosshair (the game's 3D window as above: PICK_HALF pixels for LOCK_PICK each side, rows half a pixel
# high), or his window's pick on that unit (what his crosshair is on as he sees it). It was within LOCK_KEEP (30
# degrees across, 60 up or down) of his view: a wider help than the host has.
BOX_X, BOX_ROWS, BOX_ROWS_FLAG = 20, 20, ga(0x38FBFE)
TARGET_KEYS = {0x14: 1, 0x15: -1}   # the game's next / previous target keys (T, Y; his own keys turned into them)
LIVE_PORT, PLAY_PORT = 47831, 47834
HOST_LIVE = 47821             # the host's own window (the guest's map marker for it: 'GNAV')
# The guest's Steam face on the host's COMM panel is the game's 21 x 27 portrait (coop_name.py), blown up in blocks of
# 8 x 4 window pixels at 2560 x 1440 ("too pixelated", 12/12/2026). The host's window draws his avatar itself, smooth,
# over that portrait wherever the host's screen shows it: 'GFAC' + x, y (<2h; -1, -1: not shown), on each change and
# every second (viewer.gd). TN_COOP_HOST_FACE=0: not sent (the game's portrait only, as before).
HOST_FACE = os.environ.get('TN_COOP_HOST_FACE') != '0'
FACE_AREA = (0, 240, 140, 400)                     # x0, y0, x1, y1 of the game's screen where it is looked for
# Each view ends with a stamp (coop_view.py carries it online; an older window stops reading before it, after an
# empty list of limb references): 'GSTP', the game's clock of the picture the view was read from (ms), the last of
# his mouse moves ('M' + dx, dy + u16 number, newer windows) that is in it, flags (1: the view is his suit's own, 2:
# his moves are numbered, 4: a clock), and how one count of his mouse turns his suit (radians across, then up / down).
# His window then turns his view as he moves his mouse, without waiting for the view that has the move in it, and
# places each picture of the game at the game's own time (scripts/coop_feel.gd). TN_COOP_STAMP=0: no stamp (as before)
STAMP_ON = os.environ.get('TN_COOP_STAMP') != '0'
# The game moves a suit a little after its clock ticks (0.5 ms, up to 4: measured 13/12/2026 on the hidden rig, mission
# 38, on 99 % of its steps), so the bridge's table read with the clock unchanged around it (live_bridge.py) still had
# his suit at its place of the step before on 16 % of his views: his view then stood still for a step of the game and
# made up two at the next (felt as his camera stepping while he walks). His own place is read again here, later: when
# the clock has not moved since the table's, that read is the step's settled place (100 % of 4205 views measured), and
# his view is placed there. TN_COOP_EYE_FRESH=0: his place from the table only, as before
EYE_FRESH = os.environ.get('TN_COOP_EYE_FRESH') != '0'
# TEST ONLY (13/12/2026): TN_JITTER_EYE=<file>: one line a view of his own suit (the clocks around the reads of his
# place and eye, his place, the eye's parts, the eye sent, his place in the table of the stamp's clock)
EYE_LOG = open(os.environ['TN_JITTER_EYE'], 'w', buffering=1 << 16) if os.environ.get('TN_JITTER_EYE') else None
LOOK_PITCH = 0.003            # his pitch: radians per mouse count down (read_input), within +-PITCH_LIM (an older window)
# ... as the host's own look turns the game's head (live_bridge.py SENS_Y: 8 of its 65536 a count; across, SENS_X 12, as
# TN+'s freelook), for a window that says its look takes the pitch a count from the views' stamp (bit 0 of the 16th
# byte of its 'M'): 0.003 was 3.9 times the host's, his look up / down 2.6 times as quick as across (02/12/2026)
LOOK_PITCH_HOST = 8 / 65536 * 2 * math.pi
PITCH_LIM, LOOK_MAX = 0.9, 200   # (and at most LOOK_MAX counts of one 'M' taken)
REMOTE_VIEW = 47841           # online guest (--guest-remote): the host window's coop_net.gd sends it over Steam
PTS_FAST = 1100               # online: the shots' dust with each view while its packet is no bigger (bytes)
# Online, the host's upload: his coop_net.gd tells the view rate the guest's link carries ('VHZ' + u8, coop_rate.gd);
# the views and what goes with them (beams, dust, effects) follow it, a fight's big dust (reliable) with one view in
# four at most. His cockpit picture (37 KB, reliable) goes at once and GCK_AGAIN s later (his window may still be
# loading the mission) when he takes a teammate or joins, then every 15 s, every GCK_SLOW s while his link is full
# (the rate lowered within that time: on a 512 kbit/s upload each one is a second and a half of it): every 2 s for
# 20 s it was 18 KB/s of the host's upload, a queue of 0.3 s at 1 Mbit/s and 2 s at 512 kbit/s (fake Steam with an
# upload cap, 02/12/2026); his window is up when he joins online (his coop_net.gd is in it) and the picture comes
# reliable
GCK_AGAIN, GCK_SLOW = 5.0, 60.0
PAL_GCK_GAP = 5.0                  # s: a cockpit picture sent again because the host's palette moved (pal_moved) at most
                                   # this often (a fade that kept moving sent one each tick: tens of KB each, reliable)
# 'SND' kept under Steam's fast path (coop_net.gd UNRELIABLE_MAX 1200): what does not fit goes with the next update,
# in order (snd_pack)
SND_MAX = 1195
CKQ_GAP = 2.0                      # s: his window's asks for the cockpit again ('CKQ', cockpit_again) taken this far apart
# online: the bridge's packets about the picture relayed to the guest (relay), and their least gap (s): the sky's
# drift 5 a second (it moves slowly), the waypoint (its angle word turns every frame) twice; the rest when it changes
RELAY_GAP = {b'SKYO': 0.2, b'WAYP': 0.5, b'HAZE': 0.25, b'SLEN': 0.25, b'ARMS': 0.25, b'GAIT': 0.5, b'DEBR': 0.1,
             b'HLDN': 0.05}
# ... and sent again unchanged every RELAY_KEEP s (else 2 s): SKYO goes unreliable (coop_net.gd send_fast), a lost one
# (the still byte's change among them) is replaced within 0.5 s
RELAY_KEEP = {b'SKYO': 0.5}
X_GUARD = os.environ.get('TN_COOP_X_GUARD') != '0'   # (read_input: a packet late after his 'X' is not a join)
KEYS = {0x11, 0x1F, 0x1E, 0x20, 0x39}   # the only keys a guest can hold: W S A D, Space (network input is filtered)
if STOP_ON:
    KEYS.add(STOP_KEY)                  # ... and his Stop (half speed forward)
# The jets (Space), as the game's 0x288EF0 / 0x288F78 for a suit: near the ground a kick of 150 up every 2nd game
# update, unpaid; in the air free for 200 ms, then each update pays energy dt x 2^32 / ((f + 0x20000) / 3) (16.16, f =
# 0x442439; 1.03 a ms) and fuel ((rating / 15 << 9) x dt >> 16) & 0xFF (halved if suit +0xD is 4, none in mission
# 0x2F), none of either: no lift. No jets in mission 0x2E. The game's lift in the air (thrust into the body's +0x44,
# 0x269CF4) only exists for the player's suit and how the body turns it into speed is not decoded: JET_ACC (speed
# units/s per s) stands for it, set against the host's own jets (MISS30, Space held 2 s from full energy: the host
# 5.3 units up when it runs out, 12.0 at the top; the guest with 750: 6.4 and 12.2; with 1600 he went to 30).
# Damage to the jets (sputter, 0x27DF14) is left out
JET_ACC = float(os.environ.get('TN_JET_ACC', '750'))
JET_KICK, JET_FREE, AIR = 150, 200, 0x4000   # the ground kick, free airtime (ms), "near the ground" (0.25, 0x28927C)
# Space held: the game reads its key up for one update 260-365 ms after the press and then every ~500 ms (its jets'
# flag, suit +0xA4, back to 0 for one update: measured on the host's suit on 02/12/2026, solo and in co-op, the same,
# with the key's repeats as Windows makes them; now and then one is skipped); that update its thrust drops to 0 and
# the next one restarts it, with the game's 1940 each time (3 or 4 in a 2 s hold). His Space never goes through the
# game's keyboard: the same drops here, the first one in his jets' ignition as mostly for the host's
# (TN_COOP_JET_BLIPS=0: none). His 1940 is not played again at these: once a press or a take-off (jet_snd)
JET_BLIP0, JET_BLIP = 270, 500
JET_BLIPS = os.environ.get('TN_COOP_JET_BLIPS') != '0'
# His 1940 again only after a real landing (Space held: JET_LAND ms on the ground without a break; Space up: any tick
# on the ground) or a Space up of more than JET_UP ms: brushing the ground, sinking low on little energy or the kick's bounces in one hold no longer play it
# once a hop, nor a Space up from the link (the host's watchdog, the pad's) while he is still in the air. The game's
# own solo sound is noted two ways here (above: restarted at each blip; skw hears it once in solo): neither is
# claimed, the guest follows skw's ear (14/12/2026). TN_COOP_JET_SND_LAND=0: as before (again at every ground touch
# and every Space up)
JET_SND_LAND = os.environ.get('TN_COOP_JET_SND_LAND') != '0'
JET_LAND, JET_UP = 300, 2000
# Space up and a tick on the ground re-arm it only once Space has been up JET_UP_MIN ms: a one-tick Space up from the
# link (the host's watchdog, a stale pad) while he skims low is not a hop of his; a real quick hop (let go, fell,
# touched) is longer than that
JET_UP_MIN = 250
# The ground under him: the game's height map (English exe: pointer at 0x36F50A, 513 x 513 points of 3 bytes, the
# height s16 at +1, >> 4, / 24 units), each cell cut in two triangles as the game's 0x2949C4 does. His suit's contact
# bytes (CONTACT) are no help: the game keeps them for the player's suit only (in flight the host's +0xE2 reads 2,
# the guest's stays 0 even 100 units up), so both the Bound's "on the ground" and the jets' band are his height over
# this, as the game's 0x28927C measures it
HMAP, HMAP_N = ga(0x36F50A), 513
# The ceiling: the game keeps the player's suit within 30 units of the ground. After each physics step (0x2D3D29),
# for the entity of word 0x441350 only, a body higher than the ground (0x2949C4) + 0x1E0000 is put back at that
# height, its vertical speed at 0, the rest of its motion kept (0x2F09E3, 0x2F0BC8). His suit is not the player's:
# jets held, it went on up (121 units in a test), and the host's game stopped for good when it came down, at over
# 20 units a second. The same limit for it here, each tick: from 30 units it lands at 10 units a second. A body:
# the entity's byte +0x22 = its handle, dword 0x44B9E4 + 4 x handle = its slot (under 0x60), its state at
# 0x44E0DD + 0x30 x slot: for x, y, z (0x10 apart) the position (6 x the entity's, 16.16), the speed, the
# acceleration
CEILING = 0x1E0000
BODY, BODY_SLOT, BODY_STATE, BODY_N, BODY_Z = 0x22, ga(0x44B9E4), ga(0x44E0DD), 0x30, 0x20
MISSION, NO_JETS, NO_FUEL, ENERGY_F = ga(0x359708), 0x2E, 0x2F, ga(0x442439)
J_RATING, J_FUEL, J_HALF = 0xA6, 0xAA, 0x0D   # suit record: jets' rating (word), fuel (word), dword 4 = half the fuel
F8 = 0x42                     # next teammate
DROPSHIP = 0x1C               # Enter: the game's "Call dropship" key, pressed in the host's game (the mission's end;
                              # the host's own key for it: call_dropship)
WEAPON_KEYS = {0x02: 0, 0x03: 1, 0x04: 2, 0x05: 3}   # 1-4: weapon slot (suit record +0xCE, the fire uses it)
SEL, SLOTS, SLOT_N = 0xCE, 0x45, 0xF                # selected slot, 4 weapon slots (+0 type: weapon names 1-17)
# a weapon key as the game's cockpit handles it (0x2760d1, then 0x28ab1c): slot +0xA = its ready time (game clock
# 0x446AE8), suit byte +7, per weapon type t (0x24 bytes at 0x395100): 0x395111 its two-slot flag, 0x395124 its switch delay
SLOT_READY, SUIT_B7, CLOCK = 0x0A, 0x07, ga(0x446AE8)
W_TWO, W_DELAY, W_N = ga(0x395111), ga(0x395124), 0x24
W_RANGE = ga(0x39511E)              # (a weapon's range, units: the game's lock text 0x26AA49)
ARM_UNKNOWN = 255                    # lock_info's armour when a read of it failed (no bar drawn)
# The target's bar under the lock box (0x26AAE6 on the English exe, 0x26AAF6 on the French): % from the game's health
# function 0x27DF14 (both exes), part 0, for vehicles (class 2), class 3 and buildings (class 4): record + part
# offset, 5-byte slots, max u16 at +1 (0: 100), current u16 at +3, current*100 // max; the record index is the
# entity's signed word +3. Scenery (class 0): the bar's own sum, hp u16 at DECOR_HP + 9*index over max u16 at
# DECOR_MAX + 3*(entity byte +2). (Bases and operands read in both exes' code, 14/12/2026.)
HEALTH_AT = {2: (ga(0x3A19E8), 0x128, 0x0D), 3: (ga(0x39E590), 0x14F, 0x1B), 4: (ga(0x39C750), 0x79, 0x51)}
DECOR_HP, DECOR_MAX = ga(0x3BA087), ga(0x3960C5)
HUD_PORT = 47832              # the guest window's coop_hud.gd: 'GHD' state, armour, max, entity (online: via 47841)
PBA, PBA_N = ga(0x3A5608), 0x582   # suit records
# the suit's power plant, 16.16 dwords: +0x86 the energy (shots draw from it), +0x8A its maximum (a hit on the
# plant lowers it, 0x28b938); the game's panel bar is the one over the other (0x26d944)
EN_CUR, EN_MAX = 0x86, 0x8A
PARTS = [(0x15 + 7 * k, 0x17 + 7 * k) for k in range(4)]   # the armour: 4 parts (+0x14 + 7k: flag, current, max, current)
# the pilot's health, the red bar at the top of the helmet (manual p. 31: it only drops once a part of the suit is
# breached): the bar's routine (0x2652a0) follows the suit's pointer +0x9C to a record, max at +1 and current at +3
# (words); in a squadmate's suit record these are +0x32 / +0x34, what the armour indicator's middle reads (0x26355c)
HEALTH_PTR, HEALTH_MAX, HEALTH_CUR = 0x9C, 0x32, 0x34
# the armour indicator (RESHLMHI.RES 506, drawn by 0x2635c8): a level 0-6 for each part (0x26350c: (12 - 11 x lost /
# max) / 2), in the picture's order front, left, right, back = the suit's parts 0, 1, 3, 2, then the pilot's (0x26355c)
IND_RES, IND_PARTS, IND_EDGE = 506, (0, 1, 3, 2), 0x2A
PILOTS, PILOT_N = ga(0x391E50), 0x32   # pilot records, 4: +0 in use, +2 entity (record 0: the player, then his squad)
# a unit's side: entity byte +0x21 = its AI record (0: none), 0x3832F0 + 0x14E * a (French exe: +0xB0, as the master
# table: game_addr.py), byte +5 = 1 the player's side, 2 the enemy (0x24a6c7, 0x24a90c). The in-use byte +0 is not a test: 0 for the player
AI_SIDE, AI_N, AI_MAX = ga(0x3832F5), 0x14E, 0x3C
# the coloured brackets the game draws on the units on its screen (0x26A188, after the 3D: every unit of its list of
# drawn boxes but the target, 0x26A380 at the box's middle) in the colour 0x27D458 gives: none for decor (class 0 / 4);
# a soldier with a pilot record (his squad) the squadmate's colour (0x2769E8: SQUAD_COL + the record's byte +7); any
# other unit only once it is among his suit's contacts (suit +0xB2, its list at +0xC: 6 bytes each, 0 ends it), then
# its colour: a soldier 0x44 (type 0xD: 0x6E), class 2 0x22 (type > 3: 0x44), class 3 0x63 (type 7: 0x50, more:
# 0x6E; the mission's special one, word OBJ_SPECIAL, 0x4B). All 0x36 while byte IFF_ALL is set
SQUAD_COL, IFF_ALL, OBJ_SPECIAL, CONTACTS, IFF_MAX = ga(0x35B3ED), ga(0x42015A), ga(0x396868), 0xB2, 48
OK, DOWN, SPECTATE, EVAC = 0, 1, 2, 3
# EVAC: his suit's pilot record went to state 2 (the COMM panel's "EVAC MODE"): the game's unit-destroyed routine
# (0x28A2E8 -> 0x26645C, English exe) flies a destroyed squadmate's suit out instead of leaving a wreck; its entity
# lives on in the air, its armour may not be 0, so the test of a destroyed suit alone missed it (18/11/2026: the guest
# floated in the sky with his weapon still "charging"). Handled as his death: released, his window says so (coop_hud.gd
# state 3; an older window shows its plain no-suit view), then the next teammate or the host's view
EVAC_WAIT = 5.0                   # seconds his window shows it before the next teammate
REJOIN_S = 120.0                  # back this soon after he left or stopped answering: the suit he had, if it lives
# the eye, as the game's routine 0x27ec90 puts the main view: neck (joint 9, suit record +0x21B, 3 x 16.16 in the world)
# + k x (neck - joint 8, +0x20F), k by the suit's kind (+0xDE, jump table 0x27ec64); then the camera's own height
# (the bridge's OEIL, 0x38FB1C). Measured in mission 30: 0.35-0.40 above the entity for suits 2 and 7, 0.47 suit 8, 0.8 mechs
EYE_K, EYE_K_ELSE, J9, J8, SUIT_KIND = {0: 0x4D65, 1: 0x5D17, 2: 0x4771, 10: 0x50D7}, 0x5174, 0x21B, 0x20F, 0xDE
HEADYAW, HEADPITCH, SLOPE, SLOPE_OFF = ga(0x441355), ga(0x441357), ga(0x35AEB4), ga(0x35F544)   # the main view's terms
# The guest's cockpit (coop_hud.gd) is the host's game screen (320 x 400, palette indices + alpha, see live_bridge.py
# send_hud) with what is the host's own emptied: his panels' contents, compass, bars, rear view, and anything drawn in
# the 3D window that is not its frame (crosshair, armour indicator, target box). 'GCK' + palette + zlib(index, alpha).
# The boxes are the game's own (measured on its screen: portraits at 18, 277 + 28 k, the weapon picture at 217, 264),
# so that nothing of the host's shows around what the guest's window draws there.
CLEAR = [((17, 277, 99, 380), 60, 255),      # COMM panel, ENTIRE SQUAD box included (the guest's squad)
         ((217, 266, 298, 368), 60, 255),    # WEAPON panel, its title included (his weapon)
         ((118, 264, 202, 372), 0, 255),     # map (his own; the game's panel: 84 wide)
         ((33, 6, 289, 22), 0, 255),         # compass strip (his heading)
         ((146, 226, 172, 252), 0, 255)]     # rear view
# the two top bars: only their leds are put out (colour 0, as the game's own unlit ones), their frame stays; the
# guest's window lights them again in the game's cells. Rows 30-33; left bar x 73-148 (separators every 5 from 75),
# right bar (energy) x 165-247 (separators every 4 from 168)
# The cockpit's own regions (the table 0x389DF8: 8 pointers, x0, y0, x1, y1 at +8, built by the game for the cockpit of
# the suit worn, from resource 763 of its helmet file: HELMET_BOX below): the panels move with the cockpit (an older
# note said a "training suit" had them 8 lower and its WEAPON panel 8 further left: no helmet file has that, likely
# RESHLMHN or S mismeasured). The boxes above are for the usual cockpit (COMM 17, 276; map 118, 264; WEAPON 217, 264; compass 33, 6); each is moved by its region's corner
# from there, and the corners are sent after the picture ('RGN' + 4 x <2h: COMM, map, WEAPON, compass) for the
# guest's window to draw where they are (coop_hud.gd)
REGIONS = ga(0x389DF8)
REG_HOME = ((17, 276), (118, 264), (217, 264), (33, 6))
# The small box over the map (CLEAR's last: the weapon picture or rear view) moves with the cockpit too, and not as
# any panel: the game takes all its HUD regions from resource 763 of the helmet file of the suit worn (69 records x0,
# y0, x1, y1, picture; the same in the English and French files), the box its record 6, COMM, map, WEAPON 9-11. The
# recon's cockpit (RESHLMHS) has it 8 rows higher, 147, 218 - 173, 244: the host's weapon picture stayed in its top
# 8 rows and the guest's was drawn 8 rows low, over the box's frame (13/12/2026). The pirate suit's (RESHLMHP, suit 3:
# a host can wear it, test_coop_lobby_fixed.py) has it at the top of its 3D window, 147, 30 - 172, 55, and its panels
# elsewhere too. Which helmet: by its COMM, map and WEAPON corners (regions()); none of these: the usual cockpit's
HELMET_BOX = (((17, 276), (118, 264), (217, 264), (146, 226, 172, 252)),   # RESHLMHH (the usual cockpit)
              ((28, 272), (118, 260), (210, 272), (147, 226, 173, 252)),   # RESHLMHN
              ((30, 272), (118, 256), (209, 272), (147, 218, 173, 244)),   # RESHLMHS (recon)
              ((3, 258), (117, 284), (234, 258), (147, 30, 172, 55)))      # RESHLMHP (pirate)


def snd_pack(vol, items, cap=SND_MAX):
    """('SND' packet, the items left for the next one): the items in order while the packet stays within cap bytes
    (at least one, 255 at most); online a bigger one left Steam's unreliable path and waited behind the big reliable
    packets"""
    size, n = 5, 0
    for it in items[:255]:
        if n and size + len(it) > cap:
            break
        size += len(it)
        n += 1
    return b'SND' + bytes([vol, n]) + b''.join(items[:n]), list(items[n:])


def box_rect(reg):
    """the small box over the map (x0, y0, x1, y1) in the cockpit whose panels are reg (regions())"""
    corners = tuple(tuple(int(v) for v in r[:2]) for r in reg[:3])
    for comm, mid, wpn, box in HELMET_BOX:
        if corners == (comm, mid, wpn):
            return box
    return HELMET_BOX[0][3]
BAR_ROWS = (30, 34)
BAR_LEDS = [x for x in range(73, 149) if (x - 75) % 5] + [x for x in range(165, 248) if (x - 165) % 4 != 3]
# Watching the host (SPECTATE: no teammate left for him, a training mission without a squad...): his window draws no
# panel of its own then, and they stayed empty (02/12/2026). His cockpit picture keeps the host's panels and bars, as
# the host's screen has them, and all of the host's cockpit outside its 3D window is sent again live as it changes
# ('GPN' + count + x, y, width, height <4h each + zlib of their pixels, the cockpit's palette indices, row by row;
# coop_hud.gd), in tiles of PANEL_TILE (the mission's clock, the suit's heat and lights are where each cockpit has
# them), with what CLEAR empties inside that window (the small box over the map): the top (compass, bars) at most every
# PANEL_FAST s with the map panel (its radar, panel_clock), the rest every PANEL_SLOW s (on a full link, PANEL_FULL). An older window: the host's panels as each
# cockpit picture has them
PANEL_FAST, PANEL_SLOW, PANEL_FULL, PANEL_TILE, PANEL_TOP = 0.25, 0.5, 2.0, 16, 48
BEAMS_MISSED = os.environ.get('TN_COOP_BEAMS_MISSED') != '0'   # online: the beams between two views (extras)
BEAM_SEEN_MAX = 400
SPEC_SUBV = os.environ.get('TN_COOP_SPEC_SUBV') != '0'   # the host's side views for a guest who watches (subv)
SUBV_PANELS = (1, 3, 4, 5, 6, 7)
SPEC_MARKS = os.environ.get('TN_COOP_SPEC_MARKS') != '0'   # the host's marks drawn by a watching guest (spec_marks_on)
# His map panel and the small box over it (coop_hud.gd), as the game draws the host's. The box (the HUD's region at
# 146, 226; 0x265094): the selected weapon's picture, washed through one of two colour tables when the weapon cannot
# fire (0x28f024: 1 the slot is destroyed, 2 no ammunition, 5 not ready yet; pointers 0x389DD0 for 1 and 2, 0x389DC8
# for 5). The map's marks (0x276ef8, a panel's map: zoom 4, one world unit a pixel): the mission's map notes (list
# 0x39A510, those of its zoom and of the panel), the contacts of the whole squad (each suit's list, 0x27d158: 6 bytes
# a contact, the entity first; merged, in the entities' order), his locked target, himself, the squad's waypoints
# (0x392170, 4 x 10 x 12 bytes), the nav marker (0x38FFF0, x and y 16.16). A unit's colour: 0x2769e8.
TINT_BAD, TINT_WAIT = ga(0x389DD0), ga(0x389DC8)
W_AMMO = ga(0x39511A)                        # per weapon type (W_N bytes): over 1 = it counts its ammunition (slot +4)
NAV = ga(0x38FFF0)
NOTES, NOTES_END, NOTE_ZOOM = ga(0x39A510), ga(0x39A518), 4   # (the panel's zoom 4: bit 2 of a note's byte +0xD; its panel: bit 0 of +0xE)
CONTACTS_AT = {1: (PBA, PBA_N, 0xB2), 2: (ga(0x3A19E8), 0x128, 0x4D), 3: (ga(0x39E590), 0x14F, 0x62)}
SQUAD_COLOURS, DRONE, FOOTPRINTS, WAYPOINTS = ga(0x35B3ED), ga(0x396868), ga(0x3C5DD0), ga(0x392170)
WAYPOINT_COLOURS = (0x38, 0x3F, 0x7E, 0x84)
M_CROSS, M_SELF, M_SHAPE, M_WAYPOINT, M_NAV, M_RECT, M_ROUND, M_TEXT, M_MATE, M_NOTEZ, M_SYS, M_ROW, M_WPN = range(13)
# his objectives and map options (F8, F9-F11: coop_info.gd; an older window draws neither kind). M_RANGE, a squad
# member of the game's list (PILOTS, as its map draws them, 0x277f60 / 0x278688): entity, squad colour, map colour, pilot,
# proximity and energy sensor ranges (suit +0xB2, +0xB6, 16.16: 1/64 units), his selected weapon's range (units);
# M_OBJ: the mission, its three objectives' states ([OBJ_PTR] + 0x809: 1 complete, 2 incomplete, 3 failed, 4
# aborted) and the game's clock (a mission started again: it goes back)
M_RANGE, M_OBJ = 13, 14
PROX, ENERGY_RANGE, OBJ_PTR, OBJ_STATES = 0xB2, 0xB6, ga(0x440978), 0x809
# The cockpit's palette: the host's game fades it to black and back (a mission's start and end, its screens), and a
# cockpit picture sent in a fading palette stayed dark on the guest's screen until the next one, up to 15 s (his
# HUD's own pictures, made in the first one's palette, for the whole mission). Sent in the last still palette only
# (its brightness within PAL_MOVE for PAL_STILL s, not near black), and again as soon as the still one changes
PAL_MOVE, PAL_STILL, PAL_DARK, PAL_RESEND, PAL_LATE = 0.01, 0.3, 4000, 0.03, 3.0
# ... nor while the host's map is in his HUD (the full-screen map's view, 0 when it is closed: 0x26aee0, 0x26af6a):
# its picture filled the 3D window, joined to its edges, and was taken for the cockpit's frame: the host's map stayed
# over the guest's view until the next picture, up to 15 s (seen in a hidden co-op test on 01/12/2026)
BIG_MAP = ga(0x38FB20)
AI_REC, GROUPS, SPECIALTY, PILOT_REC, W_HEALTH = ga(0x3832F0), ga(0x380599), ga(0x39034D), ga(0x391F4D), ga(0x39511C)
GROUP_MAX = 32                       # the game's group table's records
# M_NOTEZ: a map note of any zoom (the game draws a note on a map of zoom z when bit (word 0x35B3DC + 2 z) of its byte
# +0xD is set: zooms 0-7 -> bits 4 3 3 2 2 1 1 0, 0x2784ae); an older guest window ignores the kind
# The guest's laser on the host's speakers. The cave fires for him as the game does for its player (the player's
# entity word is his during his pass), so the shot's sound takes the player's path (0x290524): heard as the host's
# own, its voice kept in his suit (+0x82: a voice of the game's table 0x370738, 0x4F bytes each; byte 0 the sound
# driver's sample, +0x17: 1 = played once). The laser's (weapon 4) is the one sound started to go on: the game stops
# it when its player lets the fire button go (0x290858, the host's suit only), so the guest's went on for ever.
# Nothing of the bridge can call the game's stop; the driver's sample (Miles: pointers at 0x44B600; +4 status, 4 =
# playing; +0x10 length, +0x18 position, +0x30 loops left, 0 = for ever) is told instead that this pass is its last:
# it ends by itself, the game frees the voice and empties the suit's.
SOUND, VOICES, VOICE_N, SAMPLES = 0x82, ga(0x370738), 0x4F, ga(0x44B600)
SND_PIECE = 0x29055D              # TN+ coop's sound piece there (a call): his shots already sound like a squadmate's
LASER_SOUNDS = {2046}             # the one weapon sound the player's path plays until stopped (weapon 4, table 0x39512A)
WORLD_ERR_LOG = 5.0               # s: a fault in the world / hit sounds logged at most this often, with how many since
                                  # (once a type hid it going on every update: laptop review, 14/12/2026)
# With TN+ coop's sound piece his shots take the squadmates' path (0x29079C): their own variant of the sound (+13 for
# the player's side, the laser's 2059), played once, a shot dropped while the suit's voice still plays. The game's
# laser is a beam heard for as long as its player holds the fire (the player's path loops it, stopped when he lets
# go); a squadmate's came out in pieces, with gaps of 0.3 s, and rang on 1.3 s after he let go. The bridge holds that
# voice's driver sample going while he fires (put back to its start before its end, as a loop: the game drops his
# shots meanwhile) and ends it when he lets go, as before.
LASER_MATE_SOUNDS = {2059}
LOOP_MARGIN = 4096                # bytes before its end (0.18 s of the 22 kHz sample) at which it is put back to its start
# The game's sounds for the guest's window (coop_sound.gd): the game's voices (VOICES: 16 here, their number at
# 0x35982D) as it starts and ends them, seen each update. A voice: byte 0 the driver's sample (-1: free), +1 its kind
# (0 not placed; 1 at a place of the world, x y z 16.16 at +0x1A; 2 and 5 at a unit, its entity at +0x1A), +0x15 its
# volume now (0-127), +0x17 1 = played once (0: until stopped), +0x18 the sound (RESSOUND.RES). A sound the game
# plays as its player's (kind 0) is a shot of the suit whose voice it is (suit +0x82): placed at that suit for the
# guest. The game's sound volume: 0x35982F. A voice started again (the driver's sample back near its start, or
# another sound) is a new sound. 'SND' + master volume + count, then 'S' starts (voice, sound, kind, once, volume,
# entity, x, y, z) and 'E' ends (voice); sent when something happened, reliable online.
VOICE_MAX, SFX_VOLUME = ga(0x35982D), ga(0x35982F)
STEP_SPEED = 0.5                                      # own_steps: none slower than this (units a second)
STEP0 = 1941                                          # the player's footsteps: 1941 + 5 x ground + 0..3 (0x248EBC)
SPEECH0, SPEECH_END = 3050, 3050 + 275 * 18          # the squad's radio (SPEECH\RESBRKnn.RES, coop_sound.gd): heard by both
# The suit's own voice, the cockpit's messages (RESGAME.RES 379: "Laser damaged", "Power plant discharging", "Suit
# temperature at critical level", "Jump jet fuel low", "Drone launched"...): the game's 0x2CEC20 (English exe) is
# called for its player's suit only (each of its 17 callers tests the suit against the player word 0x441350) and
# plays message m unplaced as kind 4 (the speech's volume, 0x359830): sound 2650 + m (0x2CEB20), for the A.S.F.'s
# (0x52-0x67) first 2685 + m. The host's, not sent to the guest, but for two: "Dropship approaching pick-up" (0x69,
# the mission's) and a weapon of HIS gone empty ("... depleted", 3 x kind + 2): the game's fire (0x28F0B4) raises it
# while TN+ coop's cave fires his weapon as its player's (voice_mine). The squad's radio (3050 and up) and the
# dropship's and command's (2800-3001), kind 4 too, go to both. TN_COOP_HOST_COCKPIT=1: all of them sent, as before
VOICE0, HOST_VOICE, VOICE_KEEP = 2650, range(2650, 2789), {2650 + 0x69}
# A squadmate's suit the guest drives keeps its place in the host's squad (its pilot, its talker slot: the radio
# voice), and the game's squad radio does not ask who drives it: "Enemy detected!", "All clear." in Sara's voice while
# he was Sara (12/12/2026). That suit's clips (its talker slot's channel, subtitles.py handle_of) are not sent to his
# window, and no subtitle is made for them (live_bridge.py). The host's own game would still play them (the real fix
# is a piece of TN+ coop at the game's 0x2CE188): see CUT_OWN_VOICE below. TN_COOP_MUTE_OWN_SUIT=0: as before.
MUTE_OWN_SUIT = os.environ.get('TN_COOP_MUTE_OWN_SUIT') != '0'
# Until TN+ coop has that piece, the bridge ends such a line on the host's speakers as laser_off ends his laser: its
# driver sample (playing, a pass left) is told it is at its end; it ends by itself and the game frees the channel and
# the talker slot (nothing of theirs is freed here: see coop_name.py). Once a line, only while he drives the suit.
# With TN_COOP_MUTE_OWN_SUIT=0 the line is still cut on the host's speakers, and still sent to his window, which plays
# it to its end (line_kept). TN_COOP_CUT_OWN_VOICE=0: the host hears them, as before.
CUT_OWN_VOICE = os.environ.get('TN_COOP_CUT_OWN_VOICE') != '0'
# The guest's cockpit picture ('GCK') is the host's screen, taken every 15 s. Once the host is badly hurt the game
# draws its HUD's damage over it (0x27A6C0: noise dots, rectangles moved, rows shifted 2 pixels): taken then, that
# broken HUD stayed on the guest's cockpit while his own suit was whole (12/12/2026). With a suit of his own, while
# the host is not whole (health or armour down), his cockpit is the last one taken while the host was whole, for that
# 3D window and those panels (ck_clean); with none yet (he came while the host was hurt), each pixel as two of the
# host's last three screens a fifth of a second apart have it (ck_majority: the game's damage moves from one moment to
# the next). Watching the host: his live screen, as before. TN_COOP_CLEAN_COCKPIT=0: as before.
CLEAN_COCKPIT = os.environ.get('TN_COOP_CLEAN_COCKPIT') != '0'
# The cockpit picture's squeezing (256 KB, zlib) held the bridge's loop 10 to 16 ms every 15 s (12/12/2026: the
# guest's view and the host's held back once each time): done in a thread of its own (zlib lets the loop go on
# meanwhile). TN_COOP_GCK_THREAD=0: in the loop, as before.
GCK_THREAD = os.environ.get('TN_COOP_GCK_THREAD') != '0'
CK_SAMPLE_GAP = 0.2
# ... but that copy also froze the host's live readouts outside the panels the guest's window draws: the mission's
# clock by the COMM button stayed at the time of the last whole picture for the rest of the mission (13/12/2026, two
# guests: 01:55, 00:05). Where the host's screen changed between two whole pictures of that cockpit (outside its 3D
# window, CLEAR's boxes and the bars: his clock, heat, lights), grown CK_LIVE_GROW pixels (left, right, up / down: the
# clock's other digits are left of its seconds) the host's live screen stays in it (ck_majority: his damage, which
# moves, voted out). A step with more than CK_LIVE_MAX pixels changed is not a readout (not counted).
# TN_COOP_CK_LIVE=0: the whole copy, as before.
CK_LIVE = os.environ.get('TN_COOP_CK_LIVE') != '0'
CK_LIVE_GROW, CK_LIVE_MAX = (28, 3, 2), 3000
# ... learnt also between looks at his screen CK_LIVE_GAP s apart while he is whole (ck_learn): with only the cockpit
# pictures (2 s apart, 5 s online, then 15 s), the host hurt before the second one left the clock frozen as before
CK_LIVE_GAP = 1.0
# ... but the guest's cockpit picture itself goes every 15 s (GCK_SLOW 60 s on a full link): with his own suit, the
# clock stepped only then (13/12/2026: 00:05, 01:38, 03:23, 03:31 over eight minutes online), 'GPN' going only while he
# watches the host. With a suit of his, the clock alone goes as a 'GPC' tile (as a 'GPN' of one tile, its own tag: a
# late tile of the host's panels from before he got his suit back is never taken for it) each time it changed, looked at
# every CLOCK_CHECK s: its box is the live part learnt (ck_live) within CLOCK_AREA (left of the map panel, above the
# COMM panel), its biggest piece, grown as cockpit() grows it, never over the 3D window nor CLEAR's boxes. The clock is
# not where the COMM region's corner says: digits at 65-84, 253-262 on the usual cockpit, 12-31, 250-260 on the
# training suit's (measured on the host's screen, Uplink_audit_captures/27_laptop_test). The host hurt: his clean
# cockpit there with the live part from ck_majority, as cockpit(), once three screens vote (ck_votes: before, nothing).
# His window takes 'GPC' only inside that area and outside its 3D window (coop_hud.gd CLOCK_ZONE), and no 'GPN' with a
# suit; an older one takes none. A few hundred bytes a second. TN_COOP_CLOCK_TILE=0: none
CLOCK_TILE = os.environ.get('TN_COOP_CLOCK_TILE') != '0'
CLOCK_AREA, CLOCK_CHECK = (0, 236, 112, 276), 0.25
# A map marker for each player. The host's is the game's own nav marker. The guest's is Uplink's: his window asks for
# it ('W' + world x, y, floats; x = 0: none), the bridge keeps it (the game is not told: it has one marker only) and
# says it back to both windows: to his in the marks of his map (M_MATE), to the host's as 'GNAV' + x, y (floats; x = 0:
# none) + the number of maps on the host's game screen, then for each its rectangle (4 words), the world x, y of its
# corner and the world length of a column and of a row (4 floats): a cockpit panel showing the map (mode 9; its view:
# the pointer at +0x20 of the panel) or the full screen map (a panel in mode 8, the view at 0x38FB20); then where the
# game draws its own marker on that map (screen x, y, words; -1: none) and whether as one pixel (zoom levels 0 to 3)
# or as its small cross (0x277424): the host's window draws it again there in his co-op colour. 'GNAV' goes on as
# long as a guest plays (10 a second): it also tells the host's window that this is co-op.
PANELS, PANEL_N, PANEL_MODE, PANEL_VIEW, FULL_MAP, MAP_ROWS = ga(0x38FC00), 32, 0x12, 0x20, ga(0x38FB20), ga(0x35A544)
# The cockpit has three panels: the game's own loops over them go from 0 to 0x60 by 0x20 (EN 0x26C430, 0x26C45C:
# "add eax, 0x20 / cmp eax, 0x60"; checked in the code image, 13/12/2026 review). Every reader below takes them all
N_PANELS = 3
# The host in his 360 view (B: a panel in mode 13 to 15, its cameras) has another cockpit on his screen: taken for the
# guest's own cockpit, it put a white bar over his COMM panel and the host's buttons (his language: VUE, CAR, STATUT,
# SONDE on an English guest's) until the next picture (13/12/2026). With a suit of his, nothing of that screen goes to
# his cockpit (no picture, no clock tile, nothing learnt, no vote): the last cockpit taken outside it stays. Watching
# the host: his screen as it is. Still AROUND_SETTLE s after his panels left those modes: the bridge's last picture
# (its HUD thread) and the game's next frame come after them, and the first look out of it took a 360 screen
AROUND_MODES, AROUND_SETTLE = (13, 14, 15), 0.5


_HOST = [0]                                           # the host's entity last read outside the guest's pass


def host_entity(g, pid_addr):
    """the host's entity (the game's player word, 0x441350). While TN+ coop's cave runs the player control pass for
    the guest's suit, that word holds the GUEST's entity (the cave swaps it in and back each game picture): a read
    falling in that pass took the guest's suit for the host's (his window hid the host's suit as its own body, keyed
    the host's sounds, map and walk on the wrong suit). Read again until the word is not the guest's; else the last
    good one"""
    v = 0
    for _ in range(8):
        r = g.read(pid_addr + 2, 2)
        v = r[0] | r[1] << 8
        on = g.read(G_ON, 4)
        if on[0] != 1 or v != (on[2] | on[3] << 8):
            if v != _HOST[0]:                          # (each change, with the guest's: never the same)
                builtins.print('coop: host entity %d (guest %d)' % (v, on[2] | on[3] << 8 if on[0] == 1 else 0), flush=True)
            _HOST[0] = v
            return v
    return _HOST[0] or v


_LOG = None


def print(*a, **k):                                   # coop messages: the console and live/logs/coop_host_<date>.log
    global _LOG
    builtins.print(*a, **k)
    try:
        if _LOG is None:
            d = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'logs')
            os.makedirs(d, exist_ok=True)
            _LOG = open(os.path.join(d, time.strftime('coop_host_%Y-%m-%d_%H-%M-%S.log')), 'a', encoding='utf-8')
        _LOG.write(time.strftime('[%H:%M:%S] ') + ' '.join(map(str, a)) + '\n'); _LOG.flush()
    except OSError:
        pass


class XState(ctypes.Structure):
    _fields_ = [('packet', ctypes.c_uint), ('buttons', ctypes.c_ushort), ('lt', ctypes.c_ubyte), ('rt', ctypes.c_ubyte),
                ('lx', ctypes.c_short), ('ly', ctypes.c_short), ('rx', ctypes.c_short), ('ry', ctypes.c_short)]


try:
    _xinput = ctypes.windll.xinput1_4
except OSError:
    _xinput = None


def pad():
    if not _xinput:
        return None
    s = XState()
    return s if _xinput.XInputGetState(0, ctypes.byref(s)) == 0 else None


def axis(v, dead=7849):
    if abs(v) < dead:
        return 0.0
    return max(-1.0, min(1.0, (v - math.copysign(dead, v)) / (32767 - dead)))


def launch(godot, vpath, mission):
    import subprocess
    # (tests on one PC: TN_GUEST_SET_<NAME>=value gives the guest's window its own setting <NAME>, as his own PC would)
    env = dict(os.environ)
    env.update({k[len('TN_GUEST_SET_'):]: v for k, v in os.environ.items() if k.startswith('TN_GUEST_SET_')})
    return subprocess.Popen([godot, '--path', vpath, '--resolution', os.environ.get('TN_GUEST_RES', '1280x720')] +
                            (['--position', os.environ['TN_GUEST_POS']] if 'TN_GUEST_POS' in os.environ else []) +
                            ['--', '--live', '--live-port', str(LIVE_PORT), '--play', '--play-port', str(PLAY_PORT), '--coop-hud'] +
                            (['--coop-preview'] if os.environ.get('TN_COOP_PREVIEW') else []) +   # Steam name / avatar
                            (['--mission', mission] if mission else []), env=env)


class Guest:
    eye_hold = None                  # (game_eye: eye_hold.EyeHold, made at its first call)

    def __init__(self, g, master, pid_addr, nent, eye, sens_x, fov_now, sock, remote=False, view_hz=20.0, versus=False,
                 eye_fixed=False, oeil=None):
        # eye: the eye's height above the entity when the game's can't be read (eye_fixed, the bridge's --eye: always);
        # oeil: the address of the camera height the game adds (the bridge's OEIL)
        self.eye_fixed, self.oeil, self.eyes = eye_fixed, oeil, {}   # eyes: each suit's last good eye (from its entity)
        # versus (1v1, experimental): the guest drives a suit of the other side instead of a teammate, its AI off, and
        # fights the host (his shots come from the enemy side, so they hurt); his "squad" is the enemy suits
        self.versus = versus or bool(os.environ.get('TN_COOP_VERSUS'))
        self.remote, self.sent_t, self.view_hz = remote, 0.0, max(1.0, view_hz)
        self.pace = bridge_beat.ViewPace()                    # online: when a view leaves (bridge_beat.py)
        self.hz_cap, self.hz_said = None, 0.0                 # online: the rate his link carries ('VHZ'), None: view_hz
        self.hz_low_t = -1e9                                  # ... last under view_hz (GCK_SLOW)
        self.smoke_t, self.smoke_on = 0.0, False
        self.weather_pk, self.weather_t = b'', 0.0
        self.relayed = {}                                     # online: per tag, the last packet relayed and when
        self.fx_pk, self.fx_sent, self.fx_t = b'', b'', 0.0
        self.beam_pk, self.beam_sent, self.part_pk, self.part_sent, self.part_t = None, None, None, None, 0.0
        self.beam_seen = {}                                    # online: beams of the game since his last view (extras)
        self.beam_drawn = set()                                # ... and those his last view's 'BMS' had
        self.host_look_down = (0.0, 0.0)                       # the host's look past the game's limit, when it came
        self.subv_pk = None                                    # (when, 'SUBV') the host's side views while he watches
        self.spec_marks_t = 0.0                                # his window draws the host's marks (spec_marks_on)
        self.spec_lock = (0.0, 0)                              # (when, the host's target) the marks last hidden for him
        self.host_cross = 0                                    # the host window's own crosshair (live_bridge.py 'F')
        self.talkers = None                                    # the bridge's subtitles.Subtitles (MUTE_OWN_SUIT)
        self.line_cut = None                                   # (channel, sample, sound) of his suit's line ended (cut_own_line)
        self.line_kept = {}                                    # channel -> (sound, until): such a line cut on the host, his
                                                               # window plays on (MUTE_OWN_SUIT=0)
        self.fxr = coop_fx_relay.FxRelay() if remote else None   # online: effects' frames, lightning, ground tiles
        self.joined = not remote                               # online: once his window speaks (coop_net.gd's 'R' / 'N')
        self.enc, self.resync_t = coop_view.Encoder() if remote else None, 0.0
        self.g, self.master, self.pid_addr, self.nent, self.eye, self.sens_x = g, master, pid_addr, nent, eye, sens_x
        self.fov_now, self.s = fov_now, sock
        self.fov_rest = None          # the game's field without the host's helmet zoom (the bridge's): the guest's view
        self.rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.rx.bind(('127.0.0.1', PLAY_PORT)); self.rx.setblocking(False)
        self.keys, self.gid, self.pitch, self.fire = set(), 0, 0.0, False
        self.gnav, self.gnav_t, self.gnav_told, self.gnav_mis = None, 0.0, False, None   # his map marker (world x, y)
        self.gfac_at, self.gfac_t = None, 0.0                  # his face on the host's screen, told (face_on_screen)
        self.fired_t, self.laser_said = 0.0, None             # when he last held the fire (his laser's sound: laser_off)
        self.snd_piece = None                                  # (the TN+ build's sound piece: None not looked yet)
        self.looped = None                                     # (voice, driver sample) of his laser held looping (laser_off)
        self.laser_t, self.laser_end = 0.0, None              # when he last fired / (voice, sound) of his laser stopped (laser_off)
        self.voices, self.voices_t = {}, 0.0                   # the game's voices seen playing: slot -> (sound, kind, ent, sample pos)
        self.step_ground, self.step_speed = 4, 0.0
        self.jet_paid = False
        self.jet_lit = self.jet_ignited = False                # (jets: the game's thrust on; its ignition done)
        self.jet_snd = False                                   # (the jets' 1940 played for this press / take-off)
        self.jet_ground = self.jet_up = None                   # (game clock: on the ground since, Space up since)
        self.jet_why, self.jet_log, self.jet_log_n = 'press', 0.0, 0   # (the 1940's log line: why, when, held back)
        self.jet_press, self.jet_blip = 0, JET_BLIP0           # (jets: when Space was pressed, the next drop)
        self.steps_heard, self.step_due, self.step_n, self.step_at = 0, 0, 0, None   # (own_steps)
        self.ghd_max = 0                                       # the biggest 'GHD' sent (logged)
        self.own_snd = OwnSounds(self.g)                       # his own cockpit sounds (coop_own_sound.py)
        self.voice = SuitVoice(self.g, self.own_snd.voice)     # his suit's computer voice (coop_voice.py)
        self.world_snd = None                                  # the world's sounds far from the host (coop_world_sound.py)
        self.world_err_t, self.world_err_n = None, 0           # (sounds: a fault there, its log; world_fault)
        self.raw_voices = {}                                   # (sounds) the game's voices as it plays them: slot -> key
        self.private_said = set()                              # the host's own cockpit sounds seen (sounds: logged once)
        self.voice_said = {}                                   # voice -> (sound, his): the suit's voice playing (sounds)
        self.rpad, self.rpad_t = None, 0.0                    # online: the guest's gamepad (lx, ly, rx, ry, fire, jets)
        self.shift, self.pad_jump, self.jump_clock = False, False, None   # jump_clock: no jump before (game clock)
        self.held, self.steps, self.feet, self.pad_t = {}, 0, None, [0.0, 0.0]   # held move keys (code -> [pressed,
        # last repeat]), his footsteps, his feet's last states, his gamepad's A (pressed, last repeat)
        self.feet_c, self.walk, self.stance, self.at = 0, 0, None, None   # feet not drawn: when they last moved, the
        # walking time to the next footstep, the end of its stance (game clock), his last place and clock
        self.pending, self.clk, self.jet_n, self.jet_air = [0, 0, 0], None, None, None
        self.lock, self.lock_req, self.pad_lock, self.lock_step = 0, False, False, 0
        self.lock_seen = []
        self.heights, self.heights_t = {}, 0.0                 # the models' heights (model_height)
        self.shots, self.hits, self.retire = {}, [], []      # versus: the guest's projectiles (last spot), hits to send
        self.vs_rec = {}                                       # versus: shot -> (its record, its shooter, frozen,
        # its retire waits: coop_unit_hits.waited)
        self.vs_pending = {}                                   # versus: shot -> (its record, its shooter, [the take's
        # tick, the game clock, its changes]): its retire once two game frames and RETIRE_WAIT passed
        self.squad, self.state, self.down_t, self.hud_t, self.amax, self.next = [], OK, 0.0, 0.0, 1, False
        self.down_gid = 0                                      # the suit he lost (EVAC: the game may fly it out after)
        self.x_t = -1e9                                        # his last 'X', monotonic (a packet late after it is not a join)
        self.left_gid, self.left_t = 0, 0.0                    # the suit he had when he left or stopped answering ('X')
        self.tag, self.name = NameTag(g), os.environ.get('TN_GUEST_NAME', 'Player 2')   # his name on the host's HUD
        self.face = None                                      # and his Steam avatar (21 x 27 RGB) as the portrait
        self.post_key, self.drop_t = None, 0.0                   # the bridge's key poster (DOSBox window)
        self.game_key = None                                   # the bridge's coop_keys.GameKey (call_dropship)
        self.hud_src, self.tpl_t, self.taken_t = None, 0.0, 0.0   # the bridge's last game screen, for his cockpit
        self.gck_spec, self.gpn_last, self.gpn_said = False, {}, False   # (watching the host: spec_panels)
        self.gpn_t = [0.0, 0.0]                                # (when the top's tiles and the others last went)
        self.spec_view, self.ck_src = SpecView(), None         # (... coop_spec_view.py; the last cockpit view: cockpit)
        self.pal_ok, self.pal_lvl, self.pal_t, self.gck_lvl = None, None, 0.0, None   # (pal_watch)
        self.pal_gck_t = -1e9                                  # (the last picture sent for pal_moved: PAL_GCK_GAP)
        self.pal_gck_lvl = None                                # (... and the still palette it was sent for)
        self.snd_carry = []                                    # (sounds that did not fit the last 'SND': snd_pack)
        self.want = 0                                          # the squadmate he named ('T': his COMM panel)
        # the Mission Outfitting lobby (his column, pilot, loadout)
        self.data_dir = coop_lobby.find_data(g)
        self.lobby, self.lobby_t, self.lobby_msgs = coop_lobby.Lobby(g, self.data_dir), 0.0, []
        self.lobby_in = None                                   # (in a mission when the lobby state was last sent)
        self.frames = {}                                       # 3D window -> its cockpit frame (mask, pixels), the host whole
        self.ck_clean = {}                                     # (3D window, panels) -> (scr, alpha) taken while the host was whole
        self.ck_live = {}                                      # (same keys) -> where his screen changed between them (CK_LIVE)
        self.ck_samples, self.ck_sample_t = [], 0.0            # the host's last screens while he is hurt (ck_majority)
        self.clk_t, self.clk_last, self.clk_box = 0.0, None, None   # his clock's own tile (clock_tile)
        self.tint_t, self.map_said = 0.0, False                 # his weapon box's colour tables: when last sent
        self.plant_top = {}                                    # suit record -> the most energy max seen (status_marks)
        self.comm, self.ind, self.ind_at = [], None, None      # his COMM rows' entities; the armour indicator's picture
        # (False: none) and where the host's game draws it (his window draws his own there)
        self.equip = GuestEquipment(self)                     # his drone and A.S.F. (guest_equipment.py, TN_COOP_EQUIP=1)
        self.aimer = GuestAim(self)                           # what his crosshair is on (coop_aim.py)
        self.unit_hits = UnitHits(self)                       # his shots' hits on that unit (coop_unit_hits.py)
        self.zones = ZonePlace(self, log=lambda *a: print(*a, flush=True))   # his group's place on his suit (coop_zones.py)
        self.tgt = GuestTarget(self.g, print)                 # his lock as his shot's target, his "depleted" (coop_target.py)
        self.run = GuestRun(self.g, master, print)            # his own run, his suit's own pace (coop_run.py, TN+ coop7)
        self.crouch = GuestCrouch(self, print)                # his Crouch key (coop_crouch.py)
        self.task = GuestTask(self, print)                    # his task key, the task in both windows (coop_task.py)
        self.gpick = None                                     # (time, 15 bytes): what it is on in his window (coop_fire_pick.gd)
        self.aim_on, self.pick_on = AIM_ON, os.environ.get('TN_COOP_PICK') != '0'
        self.view_delay, self.held_views, self.ctl_t = 0.0, [], 0.0   # (tests: test_ctl)
        self.view_jitter, self.test_hz = 0.0, 0.0
        self.look_ack, self.look_num = 0, False               # his last numbered mouse move taken ('GSTP')
        self.look_tot = None                                  # ... and his moves' totals in it (newer windows)
        self.look_k = LOOK_PITCH                              # his pitch a count: as his window's 'M' says (read_input)
        # The host's suit in his window walks with the game's own walk ported to Uplink (suit_gait.gd, as every suit
        # the game does not pose), from its real motion. host_anim.py's learned cycle (TN_HOST_ANIM=1, the old way)
        # sent a pose every view: with no cycle learned yet (a new install) it was a standing pose for good, the
        # host's suit slid along unanimated in the guest's window
        self.anim = None
        if os.environ.get('TN_HOST_ANIM') == '1':
            try:
                from host_anim import HostAnim
                self.anim = HostAnim()
            except Exception:
                pass
        # TN+ Coop writes its code into the game at the main menu, a few seconds after the bridge starts: said when it
        # is seen (step), "NOT in place" only once the game has been up a while without it
        self.ready = g.read(CAVE, 4) != bytes(4)
        self.ready_t, self.ready_said = time.time(), self.ready
        print('coop :', 'code in place' if self.ready else 'waiting for the co-op code (TN+ Coop puts it in at the main menu)', flush=True)

    def host_id(self):
        return host_entity(self.g, self.pid_addr)

    def u16(self, a):
        return struct.unpack('<H', self.g.read(a, 2))[0]

    def heading_guard(self):
        """his turns written into his suit's heading, watched: a write the game took back (heading_guard.py)"""
        gd = getattr(self, '_heading_guard', None)
        if gd is None:
            import heading_guard
            gd = self._heading_guard = heading_guard.HeadingGuard(
                'guest', self.u16, lambda a, v: self.g.write(a, struct.pack('<H', v)), clock=self.clock,
                log=lambda *a: print(*a, flush=True))
        return gd

    def i32(self, a):
        return struct.unpack('<i', self.g.read(a, 4))[0]

    def pilots(self):
        """entities with a pilot record (0x391e50, 4 x 0x32: the player and his squad): the player's side"""
        out = set()
        for a in range(PILOTS, PILOTS + 4 * PILOT_N, PILOT_N):
            r = self.g.read(a, 4)
            if r[0] | r[1]:
                out.add(struct.unpack_from('<H', r, 2)[0])
        return out

    def side(self, e):
        """the unit's side as the game keeps it: 1 the player's, 2 the enemy, 0 unknown (no AI record)"""
        a = self.g.read(self.master + 0x25 * e + 0x21, 1)[0]
        if a == 0 or a >= AI_MAX:
            return 0
        return self.g.read(AI_SIDE + AI_N * a, 1)[0]

    def dist(self, me, e):
        """2D distance between two entities"""
        mx, my = struct.unpack('<ii', self.g.read(self.master + 0x25 * me + 0x0F, 8))
        x, y = struct.unpack('<ii', self.g.read(self.master + 0x25 * e + 0x0F, 8))
        return math.hypot(x - mx, y - my) / 65536

    def suits(self, me):
        """living suits but the player's, nearest first: [(distance, entity)]"""
        mx, my = struct.unpack('<ii', self.g.read(self.master + 0x25 * me + 0x0F, 8))
        tab = self.g.read(self.master, 0x25 * self.nent)
        out = []
        for i in range(1, self.nent):
            b = tab[0x25 * i:0x25 * i + 0x17]
            if b[0] and b[1] == 1 and i != me:
                x, y = struct.unpack_from('<ii', b, 0x0F)
                out.append((math.hypot(x - mx, y - my) / 65536, i))
        return sorted(out)

    def squad_now(self, me):
        """the player's squad as the game keeps it: the living suits of the pilot records but the host's own, none of
        the enemy side (a stale record), in the records' order (the game's COMM panel; F8 goes round them in it: an
        order by distance changed as they walked, and F8 went back and forth between two); his own suit included"""
        out = []
        for k in range(4):
            r = self.g.read(PILOTS + PILOT_N * k, 8)
            e = struct.unpack_from('<H', r, 2)[0]
            if (r[0] | r[1]) and e and e != me and e not in out and self.side(e) != 2 and self.alive(e):
                out.append(e)
        return out

    def enemies_now(self, me):
        """versus: the living suits of the enemy side (no AI record: those without a pilot record), in the game's
        table order (a steady order for F8, as squad_now)"""
        friends = self.pilots()
        out = []
        for d, i in self.suits(me):
            sd = self.side(i)
            if (sd == 2 or (sd == 0 and i not in friends)) and self.alive(i):
                out.append(i)
        return sorted(out)

    def squad_info(self, me):
        """the guest's COMM panel: the host first, then his other living teammates: entity, armour %, pilot (name and
        portrait index in the game's tables, 255 = none)"""
        out = []
        for e in [me] + [i for i in self.squad if i != self.gid]:
            if not self.alive(e):
                continue
            full = self.armour_max(e)                          # current / max in its record (+0x15 / +0x17)
            pilot = 255
            for a in range(PILOTS, PILOTS + 4 * PILOT_N, PILOT_N):
                r = self.g.read(a, 8)
                if r[0] | r[1] and struct.unpack_from('<H', r, 2)[0] == e:
                    pilot = r[6]
            out.append(struct.pack('<HBB', e, max(0, min(100, self.armour(e) * 100 // full)), pilot))
        out = out[:3]
        self.comm = [struct.unpack_from('<H', r)[0] for r in out]
        # then his 4 weapon slots' types (the STATUS page) and whether a jump is allowed now (the game's gates)
        slots = bytes(self.g.read(self.suit(self.gid) + SLOTS + SLOT_N * k, 1)[0] for k in range(4)) if self.gid else bytes(4)
        en = 0
        if self.gid:                                           # then his energy, % of the suit's max (+0x8A), as the game's panel bar
            en = self.energy_pct(self.gid)
        return bytes([len(out)]) + b''.join(out) + slots + bytes([1 if self.jump_ok() else 0, en])

    def versus_hits(self, me):
        # His shot that crosses the host is frozen there as the game's own impact (coop_unit_hits.py, freeze: range 0,
        # the host's x, y, z on it; TN_COOP_HIT_FREEZE=0: as before), else an explosive one flew on to the ground and
        # blew up a second time. A slot / record taken by another is neither handed nor retired. A crossing on a shot
        # the ground ended in the same tick (range 0): a direct weapon's hit handed unfrozen, an explosive's skipped
        # (coop_unit_hits.after_the_ground). A handed shot is retired once the game's clock changed twice (two frames)
        # and coop_unit_hits.RETIRE_WAIT passed since the tick that read the cave's G_HIT back at 0 (its blast spawns at
        # the end of the game's frame), not a bridge tick later (coop_unit_hits.waited); not if that slot and record are
        # his next shot, hit again (in self.hits / self.retire). A crossing seen marks the slot ('done', record); with
        # the freeze on, a new shot in it (another record, or range back above 0) is tracked, also while one waits.
        g, M, uh = self.g, self.master, coop_unit_hits
        vs, pend = self.vs_rec, self.vs_pending              # shot -> (record, shooter, frozen, retire waits)
        now = uh.clock()
        gc = uh.game_clock(g) if uh.FREEZE else None
        busy = {(i, vs[i][0]) for i in self.hits + self.retire if i in vs}
        for i, (rec, who, w) in list(pend.items()):          # (handed shots: still range 0, or his next shot by now)
            if not uh.waited(w, now, gc):
                continue
            del pend[i]
            if (i, rec) in busy:                             # his next shot, frozen in that slot and record: leave it
                continue
            if uh.his_shot(g, M, i, who, rec) is not None and uh.left(g, rec) == 0:
                g.write(PROJ + PROJ_N * rec + 0x16, struct.pack('<i', -1))
        taken = g.read(G_HIT, 1)[0] == 0                     # (read once: the cave clears it on its own time)
        if taken:                                            # the cave took the last hit: retire, send the next
            gt = uh.game_clock(g) if uh.FREEZE else None    # (the take's clock read after G_HIT: no frame lost)
            todo = []
            for i in self.retire:
                k = vs.get(i)
                if k is not None and k[3]:
                    del vs[i]
                    pend[i] = (k[0], k[1], [now, gt, 0])      # (two game frames from now)
                else:
                    todo.append(i)
            for i in todo:
                k = vs.pop(i, None)
                if g.read(M + 0x25 * i, 2) != b'\x01\x05':      # gone already
                    continue
                if k is not None and uh.his_shot(g, M, i, k[1], k[0]) is None:   # another's slot or record by now
                    continue
                rec = struct.unpack('<h', g.read(M + 0x25 * i + 3, 2))[0]
                g.write(PROJ + PROJ_N * rec + 0x16, struct.pack('<i', -1))
            self.retire = []
            while self.hits:
                i = self.hits.pop(0)
                k = vs.get(i)
                if k is None or uh.his_shot(g, M, i, k[1], k[0]) is None or uh.left(g, k[0]) < 0 or (
                        k[2] and uh.left(g, k[0]) != 0):
                    vs.pop(i, None)                           # gone, reused or ended otherwise: no hit
                    continue
                if k[2]:
                    uh.place(g, M, i, me)                     # (the host has moved since)
                g.write(G_HIT + 2, struct.pack('<HHH', me, 0, i))
                g.write(G_HIT, b'\x01')
                uh.push(g, M, me, k[0], 'versus')              # (the game's knockback: the cave's HIT has none)
                self.retire.append(i)
                print('versus: hit on the host', flush=True)
                break
        hx, hy, hz = (self.i32(M + me * 0x25 + o) / 65536 for o in (0x0F, 0x13, 0x17))
        tab = g.read(M, 0x25 * self.nent)
        seen = {}
        for i in range(1, self.nent):
            b = tab[0x25 * i:0x25 * i + 0x1B]
            if not (b[0] and b[1] == 5):
                continue
            rec = g.read(PROJ + PROJ_N * struct.unpack_from('<h', b, 3)[0], PROJ_N)
            if struct.unpack_from('<h', rec, 6)[0] != self.gid:
                continue
            p = tuple(v / 65536 for v in struct.unpack_from('<3i', b, 0x0F))
            last = self.shots.get(i)
            k = struct.unpack_from('<h', b, 3)[0]
            rng = struct.unpack_from('<i', rec, 0x16)[0]
            if uh.FREEZE and uh.done(last) and (last[1] != k or rng > 0):
                last = None                                   # a new shot of his in that slot
            wait = pend.get(i)
            if uh.done(last) or i in self.hits or i in self.retire or (
                    wait is not None and not (uh.FREEZE and (wait[0] != k or rng > 0))):
                seen[i] = ('done', k)
                continue
            seen[i] = p
            spent = rng <= 0
            if not spent and self.crosses(last or p, p, (hx, hy, hz)):
                seen[i] = ('done', k)
                if uh.his_shot(g, M, i, self.gid, k) is not None and uh.left(g, k) > 0:
                    if uh.FREEZE:
                        uh.freeze(g, M, i, k, me)
                    vs[i] = (k, self.gid, uh.FREEZE, uh.FREEZE)
                    self.hits.append(i)
            elif (uh.FREEZE and struct.unpack_from('<i', rec, 0x16)[0] == 0 and last is not None
                  and self.crosses(last, p, (hx, hy, hz)) and uh.after_the_ground(g, M, i, 'versus')):
                seen[i] = ('done', k)                         # the ground ended it this tick: a direct weapon's hit
                vs[i] = (k, self.gid, False, True)
                self.hits.append(i)
            elif struct.unpack_from('<i', rec, 0x16)[0] == 0 and i not in self.retire:
                vs[i] = (k, self.gid, False, False)
                self.retire.append(i)                         # spent (hit the ground): free its slot
                seen[i] = ('done', k)
        self.shots = seen

    @staticmethod
    def crosses(a, b, host):
        """the shot's last step a -> b passes through the host's body (an upright cylinder)"""
        hx, hy, hz = host
        dx, dy = b[0] - a[0], b[1] - a[1]
        n = dx * dx + dy * dy
        t = 0.0 if n < 1e-9 else max(0.0, min(1.0, ((hx - a[0]) * dx + (hy - a[1]) * dy) / n))
        x, y, z = (u + (v - u) * t for u, v in zip(a, b))
        return math.hypot(x - hx, y - hy) < HIT_R and hz + HIT_Z[0] < z < hz + HIT_Z[1]

    def target_pos(self, e):
        """where a unit the game lets its player lock is aimed at (see LOCK_FLAG), or None: the middle of a unit
        (classes 1-3), half way up a building (class 4, a flagged class 0)"""
        b = self.g.read(self.master + 0x25 * e, 0x1B)
        if not b[0]:
            return None
        x, y, z = (v / 65536 for v in struct.unpack_from('<3i', b, 0x0F))
        if 1 <= b[1] <= 3:
            return (x, y, z + 0.35)
        if b[1] == 4 or (b[1] == 0 and self.g.read(LOCK_FLAG + 3 * b[2], 1)[0]):
            return (x, y, z + self.model_height(b[1], b[2]) / 2)
        return None

    def model_height(self, cls, typ):
        """the height of a class / type's model as the game's aim takes it (0x298730, see LOCK_FLAG): its class's
        table, the type's record (+ the word at 2 + 4 x type), its kind (word 0) and number (word 2), then by the kind:
        1 a pointer at + 0x14 + 8 x number, its +0x50; 2 the word at + 4 + 8 x number; 3 at + 8 + 8 x number (16.16); 0
        none. Read again every few seconds (each mission has its own)"""
        if time.time() - self.heights_t > 5.0:
            self.heights, self.heights_t = {}, time.time()
        h = self.heights.get((cls, typ))
        if h is None:
            h = 0.0
            try:
                t = struct.unpack('<I', self.g.read(CLASS_TABLE + 4 * cls, 4))[0]
                if 0x100000 <= t < 0x2000000:
                    rec = t + struct.unpack('<i', self.g.read(t + 4 * typ + 2, 4))[0]
                    kind, k = struct.unpack('<Hh', self.g.read(rec, 4))
                    if kind == 1:
                        p = struct.unpack('<I', self.g.read(rec + 8 * k + 0x14, 4))[0]
                        h = self.i32(p + 0x50) / 65536 if 0x100000 <= p < 0x2000000 else 0.0
                    elif kind in (2, 3):
                        h = self.i32(rec + 8 * k + (4 if kind == 2 else 8)) / 65536
            except (OSError, struct.error, TypeError):
                h = 0.0
            h = h if 0.0 <= h < 40.0 else 0.0
            self.heights[(cls, typ)] = h
        return h

    @staticmethod
    def off_aim(eye, view, t):
        """(side, up / down) angles between the view and the direction to t"""
        d = [a - b for a, b in zip(t, eye)]
        side = abs((math.atan2(d[1], d[0]) - math.atan2(view[1], view[0]) + math.pi) % (2 * math.pi) - math.pi)
        up = abs(math.atan2(d[2], math.hypot(d[0], d[1])) - math.asin(max(-1.0, min(1.0, view[2]))))
        return side, up

    def on_box(self, e, eye, view, t):
        """his crosshair on the unit e's box, as the game hands its player's lock to his fire (see BOX_X): his window's
        pick on e (fresh, while he fires), or the middle of e within the game's window round his crosshair"""
        if self.pick_on and self.gpick and time.time() - self.gpick[0] < PICK_FRESH:
            raw = self.gpick[1]
            if len(raw) >= 3 and raw[0] == 1 and struct.unpack_from('<H', raw, 1)[0] == e:
                return 'his window: on it'
        side, up = self.off_aim(eye, view, t)
        if side >= math.pi / 2 or up >= math.pi / 2:
            return ''
        f = PICK_HALF / math.tan(LOCK_PICK)                    # (pixels a unit of tangent)
        rows = BOX_ROWS * (2 if self.g.read(BOX_ROWS_FLAG, 1)[0] else 1)
        sx, sy = f * math.tan(side), 2 * f * math.tan(up)
        return '%.0f px, %.0f rows off' % (sx, sy) if sx < BOX_X and sy < rows else ''

    def lock_info(self, e=None, who=None):
        """the end of 'GHD' while he has a target, what the game writes beside its player's (0x26A7C8): 'LCK', the
        target's armour (% left, as its bar under the box: target_pct; ARM_UNKNOWN when it could not be read: his
        window draws no bar, an older one a full one as the 100 sent before), 1 when it is beyond
        his weapon's range (the game's "Out of Range" instead of "LOCKED": its range, word +0x1E of the weapon's
        record 0x395100, against the distance), the distance in the game's metres (6 a unit). e, who: another
        target and whose (the host's, while the guest watches: spec_marks)"""
        g = self.g
        e = self.lock if e is None else e
        who = self.gid if who is None else who
        b = g.read(self.master + 0x25 * e, 0x1B)
        t = [v / 65536 for v in struct.unpack_from('<3i', b, 0x0F)]
        me = [v / 65536 for v in struct.unpack('<3i', g.read(self.master + 0x25 * who + 0x0F, 12))]
        d = math.dist(t, me)
        arm = self.target_pct(e, b)
        p = self.suit(who)
        wt = g.read(p + SLOTS + SLOT_N * (g.read(p + SEL, 1)[0] & 3), 1)[0]
        far = 1 if d >= self.u16(W_RANGE + W_N * wt) else 0
        return b'LCK' + struct.pack('<BBH', arm, far, min(65535, int(d * 6)))

    def target_pct(self, e, b=None):
        """the % the game's bar under the lock box shows for unit e (see HEALTH_AT): a suit by its armour as before,
        vehicles, class 3, buildings and scenery by the game's own fields; ARM_UNKNOWN when a read fails (or a class-1
        unit with no suit record). The game keeps the low byte of the quotient and draws anything from 100 up as a full
        bar: sent as 100 (255 is ARM_UNKNOWN)"""
        g = self.g
        try:
            b = g.read(self.master + 0x25 * e, 5) if b is None else b
            cls, sub, idx = b[1], b[2], struct.unpack_from('<h', b, 3)[0]
            if cls == 1:
                if not 0 <= idx <= 200:
                    return ARM_UNKNOWN
                return max(0, min(100, self.armour(e) * 100 // self.armour_max(e)))
            if cls == 0:
                hp = self.u16(DECOR_HP + 9 * idx)
                mx = self.u16(DECOR_MAX + 3 * sub)
            elif cls in HEALTH_AT:
                base, size, off = HEALTH_AT[cls]
                slot = g.read(base + size * idx + off, 5)          # (part 0)
                mx, hp = struct.unpack_from('<HH', slot, 1)
            else:
                return 0                                        # (the game's health of any other class)
            if not mx:
                return 100                                      # (the game's 100 for a zero max; scenery would fault)
            return min(100, (hp * 100 // mx) & 0xFF)
        except Exception:
            return ARM_UNKNOWN

    def iff_colour(self, e, pilots, lock=None):
        """the game's colour of a unit (0x2769E8) for his screen: his target green (0x84)"""
        if e == (self.lock if lock is None else lock):
            return 0x84
        b = self.g.read(self.master + 0x25 * e + 1, 2)
        if b[0] == 1:
            if e in pilots:
                return self.g.read(SQUAD_COL + pilots[e], 1)[0]
            return 0x6E if b[1] == 0xD else 0x44
        if b[0] == 2:
            return 0x44 if b[1] > 3 else 0x22
        if b[0] == 3:
            if e == self.u16(OBJ_SPECIAL):
                return 0x4B
            return 0x63 if b[1] < 7 else 0x50 if b[1] == 7 else 0x6E
        return 0

    def iff_block(self, who=None, lock=None):
        """the end of 'GHD': the units his window marks with the game's coloured brackets (see SQUAD_COL), entity
        (u16) and palette colour (u8) each, then 'IFF' and their count. who, lock: as seen by another suit, with its
        target (the host's, while the guest watches: spec_marks)"""
        g = self.g
        who = self.gid if who is None else who
        out = {}
        all_c = g.read(IFF_ALL, 1)[0]
        pilots = {}
        for k in range(4):
            r = g.read(PILOTS + PILOT_N * k, 8)
            e = struct.unpack_from('<H', r, 2)[0]
            if (r[0] | r[1]) and e:
                pilots[e] = r[7]
        for e in pilots:
            if e != who and 0 < e < self.nent and g.read(self.master + 0x25 * e + 1, 1)[0] == 1:
                out[e] = 0x36 if all_c else self.iff_colour(e, pilots, lock)
        n, lst = struct.unpack('<2I', g.read(self.suit(who) + CONTACTS + 8, 8))
        if 0x100000 < lst < 0x2000000 and 0 < n <= 300:
            c = g.read(lst, 6 * n)
            for k in range(n):
                e = struct.unpack_from('<H', c, 6 * k)[0]
                if not e:
                    break
                if e != who and e not in out and 0 < e < self.nent and \
                        g.read(self.master + 0x25 * e + 1, 1)[0] in (1, 2, 3):
                    out[e] = 0x36 if all_c else self.iff_colour(e, pilots, lock)
        recs = [(e, c) for e, c in out.items() if c][:IFF_MAX]
        return b''.join(struct.pack('<HB', e, c) for e, c in recs) + b'IFF' + bytes([len(recs)])

    def sensor(self):
        """his suit's sensor range (units), as the game keeps a lock (0x262B00)"""
        return self.i32(self.suit(self.gid) + SENSOR) / 65536 / 6

    def lockable(self, i, me):
        """a unit he may lock: not himself, not the host (co-op), not one of his squad, not a suit of his own side
        without a pilot record; and one the game's click takes (target_pos: see LOCK_FLAG)"""
        if not 0 < i < self.nent or i == self.gid or (i == me and not self.versus) or i in self.squad:
            return False
        if not self.versus and self.g.read(self.master + 0x25 * i + 1, 1)[0] == 1 and self.side(i) == 1:
            return False
        return self.target_pos(i) is not None

    def cyclable(self, i, me):
        """a unit his next / previous target keys may take: the game's filter (0x292E20, see LOCK_FLAG) and lockable"""
        cls, typ = self.g.read(self.master + 0x25 * i + 1, 2)
        if cls in CYCLE_SKIP:
            if typ in CYCLE_SKIP[cls]:
                return False
        elif cls != 4 or typ not in CYCLE_BUILDINGS:
            return False
        return self.lockable(i, me)

    @staticmethod
    def across(eye, view, t):
        """how far t is from the middle of his view, across (radians, < 0: to its left)"""
        return (math.atan2(t[1] - eye[1], t[0] - eye[0]) - math.atan2(view[1], view[0]) + math.pi) % (2 * math.pi) - math.pi

    def in_view(self, me, eye, view):
        """the units his next / previous target keys go round, as the game's (0x292FC4): of those it drew (here in his
        field of view) within his suit's sensor range, those its filter takes (cyclable), left to right as on his
        screen: [(angle across, entity)]. (They were all he could lock within 120 units, nearest first)"""
        out = []
        reach = self.sensor()
        for i in range(1, self.nent):
            if not self.cyclable(i, me):
                continue
            t = self.target_pos(i)
            if math.dist(t[:2], eye[:2]) >= reach:
                continue
            side, up = self.off_aim(eye, view, t)
            if side < LOCK_PICK and up < LOCK_PICK_V:
                out.append((self.across(eye, view, t), i))
        return sorted(out)

    def pick_size(self, i):
        """an older window's click (pick_target): the half size of unit i round its middle (units): a unit's
        PICK_SIZE, a building's half its model's height at least"""
        cls, typ = self.g.read(self.master + 0x25 * i + 1, 2)
        return PICK_SIZE if 1 <= cls <= 3 else max(PICK_SIZE, self.model_height(cls, typ) / 2)

    def pick_target(self, me, eye, view, seen=()):
        """his right button, as the game's click on its 3D view picks its player's target (0x269F28): of the units it
        drew (its list 0x397CA0 of their boxes on the screen), those whose box grown by 20 pixels holds the click (here
        his crosshair), the one whose box's middle is nearest it. His window does that on what it draws and sends the
        units it found, nearest first (seen): the first he may lock. An older window sends none: the same rule here,
        each unit's box about PICK_SIZE units around its middle on his screen (the game's 3D window, 298 pixels for
        84.5 degrees across, rows half a pixel high); and none of those, the unit nearest his crosshair within
        PICK_NEAR. None at all: no target, and why"""
        for i in seen:
            if self.lockable(i, me):
                print('guest: lock', i, '(under his crosshair)', flush=True)
                return i
        best, pick, near, near_a, cands = None, 0, 0, None, 0
        f = PICK_HALF / math.tan(math.radians(84.5) / 2)       # (pixels a unit of tangent)
        for i in range(1, self.nent):
            if not self.lockable(i, me):
                continue
            t = self.target_pos(i)
            if math.dist(t[:2], eye[:2]) > LOCK_RANGE:
                continue
            side, up = self.off_aim(eye, view, t)
            if side > LOCK_PICK or up > LOCK_PICK_V:
                continue
            cands += 1
            a = math.hypot(side, up)
            if near_a is None or a < near_a:
                near, near_a = i, a
            d = max(0.5, math.dist(t, eye))
            sx, sy = f * math.tan(side), 2 * f * math.tan(up)  # (rows: two a pixel)
            r = f * self.pick_size(i) / d
            if sx > r + PICK_GROW or sy > 2 * r + PICK_GROW:
                continue
            score = sx * sx + sy * sy
            if best is None or score < best:
                best, pick = score, i
        if not pick and near_a is not None and near_a <= PICK_NEAR:
            pick = near
        if pick:
            print('guest: lock', pick, flush=True)
        else:
            print('guest: lock nothing (%d lockable in his view%s; his window saw %s)' % (
                cands, ', nearest %.1f deg off' % math.degrees(near_a) if near_a is not None else '',
                list(seen) or 'none'), flush=True)
        return pick

    def clock(self):
        return struct.unpack('<I', self.g.read(CLOCK, 4))[0]

    def ground(self, x, y):
        """the terrain's height under x, y (units) as the game's 0x2949C4 takes it from its height map: on the plane
        of the cell's triangle he is over (cells are cut along one diagonal or the other, by turns); None when the
        map is not there"""
        base = struct.unpack('<I', self.g.read(HMAP, 4))[0]
        if not 0x100000 <= base < 0x2000000:
            return None
        ix, iy = min(HMAP_N - 2, max(0, int(x))), min(HMAP_N - 2, max(0, int(y)))
        fx, fy = min(1.0, max(0.0, x - ix)), min(1.0, max(0.0, y - iy))
        a, b = (self.g.read(base + 3 * (HMAP_N * j + ix), 6) for j in (iy, iy + 1))
        h = lambda r, o: (struct.unpack_from('<h', r, o + 1)[0] >> 4) / 24
        h00, h10, h01, h11 = h(a, 0), h(a, 3), h(b, 0), h(b, 3)
        if (ix + iy) & 1 == 0:                                 # cut from (0, 0) to (1, 1)
            if fx > fy:
                h01 = h00 + h11 - h10
            else:
                h10 = h00 + h11 - h01
        elif fx + fy >= 1.0:                                   # cut from (1, 0) to (0, 1), the far half
            h00 = h10 + h01 - h11
        return h00 + fx * (h10 - h00) + fy * (h01 - h00)

    def near_ground(self, e):
        """entity e within 0.25 of the terrain (the game's 0x28927C); True when the height map is not there"""
        x, y, z = (v / 65536 for v in struct.unpack('<3i', self.g.read(self.master + 0x25 * e + 0x0F, 12)))
        h = self.ground(x, y)
        return h is None or abs(z - h) <= AIR / 65536

    def ceiling(self):
        """his suit kept within 30 units of the ground, as the game keeps the player's (CEILING): higher, his body
        goes back to that height with no vertical speed. True when it was put back"""
        e = self.master + 0x25 * self.gid
        x, y, z = struct.unpack('<3i', self.g.read(e + 0x0F, 12))
        h = self.ground(x / 65536, y / 65536)
        if h is None or z <= int(h * 65536) + CEILING:
            return False
        slot = self.i32(BODY_SLOT + 4 * self.g.read(e + BODY, 1)[0])
        if not 0 <= slot < 0x60:
            return False
        a = BODY_STATE + BODY_N * slot + BODY_Z
        if abs(self.i32(a) - 6 * z) > 6 * 0x80000:             # not his body (the entity follows it at each step)
            return False
        self.g.write(a, struct.pack('<3i', 6 * (int(h * 65536) + CEILING), 0, 0))
        return True

    def grounded(self, e):
        """his suit stands on something: the game's contact bytes (0x27EDA0) say so, and he is near the ground"""
        r = self.g.read(self.suit(e), 0x398)
        return not any(r[o] in v for o, v in CONTACT) and self.near_ground(e)

    def jump_ok(self):
        """the game's Bound gates for his suit: on the ground (no foot swinging, within its 0.25 band: kicks
        pressed fast no longer carry him up), 250 game ms since the last one, 4 footsteps since, suit +0x3C8 low"""
        if not self.gid:
            return False
        s, c = self.suit(self.gid), self.clock()
        if self.jump_clock is not None and c < self.jump_clock - JUMP_WAIT:
            self.jump_clock = None                             # the clock went back: a new mission or a load
        if self.jump_clock is not None and not c > self.jump_clock:
            return False
        if self.stance is None:
            down = self.grounded(self.gid)
        else:                                                  # (feet not drawn: the stance after each footstep)
            down = c <= self.stance and self.near_ground(self.gid)
        return self.steps >= STEPS and down and self.i32(s + BOUND_GATE) < 0x30000

    def bound_tick(self):
        """each tick: his footsteps (a foot planted since the last tick, near the ground; none counted and the count
        back to 0 while the jets hold him up), then the repeats of his held move keys, each a Bound try with Shift"""
        r = self.g.read(self.suit(self.gid) + FEET[0], FEET[1] - FEET[0] + 1)
        feet, c = (r[0], r[-1]), self.clock()
        here = struct.unpack('<2i', self.g.read(self.master + 0x25 * self.gid + 0x0F, 8))
        if feet != self.feet or self.at is None or not 0 <= (c - self.feet_c) & 0xFFFFFFFF < 0x80000000:
            self.feet_c = c
        drawn = (c - self.feet_c) & 0xFFFFFFFF < STILL
        if self.jet_air is not None or (not BOUND_OLD and not self.near_ground(self.gid)):
            self.steps, self.walk = 0, 0                       # (off the ground: the game's count back to 0)
        elif drawn:
            if self.feet is not None and self.near_ground(self.gid):
                self.steps += sum(1 for a, b in zip(self.feet, feet) if b == 2 and a != 2)
        elif self.at is not None:                              # his feet stand still: footsteps from his walking
            dt = (c - self.at[1]) & 0xFFFFFFFF
            if 0 < dt <= 100 and math.dist(here, self.at[0]) / 65536 > 0.3 * dt / 1000:
                self.walk += dt
                if self.walk >= STRIDE:
                    self.walk -= STRIDE
                    if self.near_ground(self.gid):
                        self.steps += 1
                        self.stance = c + STANCE
        self.stance = None if drawn else (self.stance or 0)
        if self.steps > self.steps_heard:                      # his own footsteps, for his window (own_steps)
            self.step_due += 1
        self.steps_heard = self.steps
        self.feet, self.at = feet, (here, c)
        now = time.time()
        for sc, t in self.held.items():
            if now - t[0] > REPEAT[0] and now - t[1] > REPEAT[1]:
                t[1] = now
                if self.shift and not self.run.on():           # (his run on: Shift runs, no Bound: coop_run.py)
                    self.jump(JUMP_DIR[sc])
        if self.pad_jump and self.rpad and now - self.pad_t[0] > REPEAT[0] and now - self.pad_t[1] > REPEAT[1]:
            self.pad_t[1] = now                                # (his gamepad's A held: the same)
            self.jump(self.pad_angle())

    def jump(self, angle):
        """the game's Bound toward the heading + angle: one kick of 120 flat, 80 up; it costs no energy"""
        if not self.jump_ok():
            return
        self.jump_clock = (self.clock() + JUMP_WAIT) & 0xFFFFFFFF
        if BOUND_OLD:
            self.steps = 0
        h = self.u16(self.master + 0x25 * self.gid + 0x1B) / 65536 * 2 * math.pi + angle
        self.kick(int(math.cos(h) * JUMP_V[0] * 65536), int(math.sin(h) * JUMP_V[0] * 65536), JUMP_V[1] << 16)

    def kick(self, vx, vy, vz):
        """add a speed (16.16) to his body: through the mailbox once the cave has taken the last one, else added up
        and sent on a later tick (never written over)"""
        self.pending = [a + b for a, b in zip(self.pending, (vx, vy, vz))]
        self.flush()

    def flush(self):
        if any(self.pending) and self.g.read(G_JUMP, 1)[0] == 0:
            self.g.write(G_JV, struct.pack('<3i', *(max(-0x7FFFFFFF, min(0x7FFFFFFF, v)) for v in self.pending)))
            self.g.write(G_JUMP, b'\x01')
            self.pending = [0, 0, 0]

    def push(self, jets):
        """each tick: the game's ceiling, the jets while Space is held (counted in game updates: the clock moved),
        and what waits in the mailbox"""
        c = self.clock()
        dt = 0 if self.clk is None else (c - self.clk) & 0xFFFFFFFF
        if dt > 100:
            dt = 0 if dt > 0x7FFFFFFF else 100                  # the clock went back (no update), or a long hitch
        self.clk = c
        if self.gid:
            self.ceiling()
            if jets and self.i32(MISSION) != NO_JETS:
                self.jets(self.suit(self.gid), c, dt)
            else:
                self.jet_n = self.jet_air = None
                self.jet_lit = False                           # (Space let go: the game's thrust back to 0)
                if not JET_SND_LAND:
                    self.jet_snd, self.jet_why = False, 'press'
                elif self.jet_snd:                             # his 1940 again after JET_UP ms up or a landing
                    if self.jet_up is None:
                        self.jet_up = c
                    up = (c - self.jet_up) & 0xFFFFFFFF
                    if up > JET_UP:                            # (or the clock went back)
                        self.jet_rearm('press')
                    elif up >= JET_UP_MIN and self.near_ground(self.gid):   # Space up a while and on the ground: a
                        self.jet_rearm('take-off')             # landing of his, however short (the 300 ms rule is for
                        # Space held); a Space up shorter than JET_UP_MIN is the link's (watchdog, stale pad), not his
        if self.jet_log_n and time.time() - self.jet_log >= 1.0:
            print('guest: jets sound (+%d held back)' % self.jet_log_n, flush=True)   # (a burst's end, from any path)
            self.jet_log, self.jet_log_n = time.time(), 0
        self.flush()

    def jet_rearm(self, why):
        """his jets' 1940 may play again (JET_SND_LAND): the log line's why set only here, as it goes off"""
        if self.jet_snd:
            self.jet_snd, self.jet_why = False, why
        self.jet_up = self.jet_ground = None

    def jet_landed(self, c):
        """a tick on the ground with Space held (jets' sound, JET_SND_LAND): his 1940 again once he stayed there over
        JET_LAND ms (the kick's bounces and ground brushes are shorter)"""
        if self.jet_ground is None or (c - self.jet_ground) & 0xFFFFFFFF > 0x7FFFFFFF:
            self.jet_ground = c                                # (first tick there, or the clock went back)
        elif (c - self.jet_ground) & 0xFFFFFFFF > JET_LAND and self.jet_snd:
            self.jet_rearm('take-off')

    def jet_sound(self):
        """his jets' 1940 (coop_own_sound) and its log line, at most one a second (the rest counted in the next)"""
        self.jet_snd = True
        self.own_snd.jets()
        t = time.time()
        if t - self.jet_log >= 1.0:
            more = ' (+%d)' % self.jet_log_n if self.jet_log_n else ''
            print('guest: jets sound (%s)%s' % (self.jet_why, more), flush=True)
            self.jet_log, self.jet_log_n = t, 0
        else:
            self.jet_log_n += 1

    def jets(self, s, c, dt):
        if self.jet_n is None:
            self.jet_n = 0                                     # pressed: this tick is the first update
            self.jet_press, self.jet_blip = c, JET_BLIP0
            if self.jet_up is not None and (c - self.jet_up) & 0xFFFFFFFF > JET_UP:
                self.jet_rearm('press')                        # (up long enough: a press of his, not the link's)
            self.jet_up = None
        elif dt:
            self.jet_n += 1
        else:
            return                                             # no game update since the last tick
        if (c - self.jet_press) & 0xFFFFFFFF > 0x7FFFFFFF:
            self.jet_press, self.jet_blip = c, JET_BLIP0      # (the clock went back: a mission again)
        if JET_BLIPS and (c - self.jet_press) & 0xFFFFFFFF >= self.jet_blip:
            self.jet_blip += JET_BLIP                          # (the game reads Space up for this update: its thrust
            self.jet_lit = False                               # back to 0, nothing else; the next one restarts it)
            return
        if self.near_ground(self.gid):                         # within 0.25 of the ground: the kick, unpaid
            if self.jet_air is not None:
                self.jet_n = 0                                 # back from the air: the game kicks at once (0x288EF0)
            self.jet_air = None
            self.jet_ignited = False                           # (the game's ignition again at the next take-off)
            if JET_SND_LAND:
                self.jet_landed(c)                             # (his 1940 again only after a real landing)
            else:
                self.jet_snd, self.jet_why = False, 'take-off'
            if self.jet_n % 2 == 0:
                self.kick(0, 0, JET_KICK << 16)
            return
        self.jet_ground = None                                 # (in the air: a landing starts over)
        if self.jet_air is None:
            self.jet_air = c                                   # took off, or Space pressed again in the air: there
            self.jet_paid = self.jet_ignited                   # the game's thrust comes at once (its ignition is done)
        r = self.g.read(s + J_RATING, 6)
        fuel = struct.unpack_from('<H', r, J_FUEL - J_RATING)[0]
        if fuel == 0:
            return
        if self.jet_paid or (c - self.jet_air) & 0xFFFFFFFF > JET_FREE:
            self.jet_paid = self.jet_ignited = True
            cost = (dt << 32) // ((self.i32(ENERGY_F) + 0x20000) // 3)
            pool = self.i32(s + EN_CUR)
            if pool < cost:
                return                                         # too little energy: nothing this update
            if not self.jet_lit:                               # the thrust starts again
                self.jet_lit = True
                if not self.jet_snd:                           # the game's 1940 (coop_own_sound), once a press or a
                    self.jet_sound()                           # take-off: not again at the blips (skw 13/12/2026:
                    # solo plays it once while Space is held), nor at ground brushes / link Space ups (JET_SND_LAND)
            burn = ((((struct.unpack_from('<H', r, 0)[0] // 15) << 9) * dt) >> 16) & 0xFF
            if self.i32(s + J_HALF) == 4:
                burn >>= 1
            if self.i32(MISSION) == NO_FUEL:
                burn = 0
            self.g.write(s + EN_CUR, struct.pack('<i', pool - cost))
            if burn:
                self.g.write(s + J_FUEL, struct.pack('<H', max(0, fuel - burn)))
                self.voice.fuel(fuel, max(0, fuel - burn), struct.unpack('<H', self.g.read(s + J_FUEL + 2, 2))[0])
        self.kick(0, 0, int(JET_ACC * dt / 1000 * 65536))

    def select_weapon(self, k):
        """weapon key k (slot 0-3) for his suit as the game does it for the player's (0x2760d1, 0x28ab1c): an odd
        slot gives the one before when byte +7 is 0 or that one holds a two-slot weapon; the same slot or an empty
        one: nothing; else the new slot's ready time goes up to now + the weapon's switch delay (never down), then
        the slot is selected (in that order: the cave may fire between the two writes). The game's sound and panel
        redraw are the host's cockpit: left out"""
        g, R = self.g, self.suit(self.gid)
        r = g.read(R, SEL + 1)
        typ = lambda j: r[SLOTS + SLOT_N * j]
        s = k
        if k & 1 and (r[SUIT_B7] == 0 or g.read(W_TWO + W_N * typ(k - 1), 1)[0]):
            s = k - 1
        t = typ(s)
        if s == r[SEL] or t == 0:
            return
        ready = (self.clock() + self.u16(W_DELAY + W_N * t)) & 0xFFFFFFFF
        a = R + SLOTS + SLOT_N * s + SLOT_READY
        if ready > struct.unpack('<I', g.read(a, 4))[0]:
            g.write(a, struct.pack('<I', ready))
        g.write(R + SEL, bytes([s]))
        self.own_snd.selected(t)                               # (the game's selection sounds, for his window)

    def task_port(self):
        """his window's HUD port (coop_task.py): through the host window online"""
        return REMOTE_VIEW if self.remote else HUD_PORT

    def host_port(self):
        """the host's own window (coop_task.py)"""
        return HOST_LIVE

    def call_dropship(self):
        """the guest's "Call dropship": the game's command in the host's game, as if the host pressed it; once in 5 s,
        said in the chat. Through the bridge's game_key (coop_keys.py): the host's own key for it (Terra Nova Plus may
        have moved it), his Shift / Ctrl / Alt up meanwhile; a bridge without it: Enter as it is"""
        if not self.post_key or time.time() - self.drop_t < 5.0:
            return
        if self.game_key is not None:
            if not self.game_key.press(DROPSHIP):
                print('guest: dropship NOT called (%s)' % ('a key of the guest is still going' if self.game_key.going()
                                                           else 'the host\'s keyboard has no key for it'), flush=True)
                return
        else:
            self.post_key(DROPSHIP, True)
            self.post_key(DROPSHIP, False)
        self.drop_t = time.time()
        self.lobby.say('guest', '* called the dropship *')
        print('guest: dropship called', flush=True)

    def suit(self, e):
        return PBA + PBA_N * self.u16(self.master + 0x25 * e + 3)

    def armour(self, e):
        """the suit's armour: its 4 parts' current values (hits take them down; a shot takes the energy, not this)"""
        r = self.g.read(self.suit(e), 0x30)
        return sum(max(0, struct.unpack_from('<h', r, c)[0]) for c, _ in PARTS)

    def armour_max(self, e):
        r = self.g.read(self.suit(e), 0x30)
        return max(1, sum(max(0, struct.unpack_from('<h', r, m)[0]) for _, m in PARTS))

    def health(self, e):
        """the pilot's health in suit e as the game's red bar reads it (0x2652a0): (current, max)"""
        s = self.suit(e)
        p = struct.unpack('<I', self.g.read(s + HEALTH_PTR, 4))[0]
        if 0x380000 <= p < 0x470000:
            mx, cur = struct.unpack('<HH', self.g.read(p + 1, 4))
        else:
            mx, cur = struct.unpack('<HH', self.g.read(s + HEALTH_MAX, 4))
        return (min(cur, mx), mx) if mx else (0, 0)

    def levels(self, e):
        """the armour indicator's five levels (0-6) for suit e, as the game works them out: front, left, right,
        back, pilot"""
        lvl = lambda cur, mx: 0 if mx <= 0 else max(0, min(6, (12 - (mx - max(0, min(cur, mx))) * 11 // mx) // 2))
        r = self.g.read(self.suit(e), 0x36)
        part = lambda k: struct.unpack_from('<hh', r, 0x15 + 7 * k)
        return bytes([lvl(*part(k)) for k in IND_PARTS] + [lvl(*reversed(struct.unpack_from('<HH', r, HEALTH_MAX)))])

    def hud_more(self):
        """the end of the 'GHD' packet: his pilot's health (current, max), his armour indicator's levels and where
        the game draws it (-1: not seen), then the pilot's health (%, 255: none) of each COMM row"""
        cur, mx = self.health(self.gid) if self.gid else (0, 0)
        lv = self.levels(self.gid) if self.gid else bytes(5)
        hp = []
        for e in self.comm[:3]:
            c, m = self.health(e)
            hp.append(c * 100 // m if m else 255)
        return struct.pack('<HH', cur, mx) + lv + struct.pack('<hh', *(self.ind_at or (-1, -1))) + bytes(hp + [255] * (3 - len(hp)))

    def weapon_state(self):
        """his selected weapon as the game's small box shows the player's (0x28f024): 0 it can fire, 1 destroyed, 2 no
        ammunition, 3 not enough energy for a shot (the box shows nothing of it), 5 not ready yet; and its ammunition, the
        number the box writes in its corner (0xFFFF: a weapon that counts none)"""
        p = self.suit(self.gid)
        slot = p + SLOTS + SLOT_N * (self.g.read(p + SEL, 1)[0] & 3)
        r = self.g.read(slot, SLOT_READY + 4)
        ammo = struct.unpack_from('<H', r, 4)[0] if self.u16(W_AMMO + W_N * r[0]) > 1 else 0xFFFF
        if struct.unpack_from('<h', r, 2)[0] <= 0:
            return 1, ammo
        if ammo == 0:
            return 2, ammo
        # 3: a weapon that counts no ammunition and needs more energy for a shot than the suit holds (word 0x395118 of
        # its type, 16.16 against the suit's +0x86: 0x28f05f); the panel writes "CHARGING", the box shows nothing
        if ammo == 0xFFFF and (self.u16(W_AMMO - 2 + W_N * r[0]) << 16) > self.i32(p + EN_CUR):
            return 3, ammo
        return (5 if self.clock() < struct.unpack_from('<I', r, SLOT_READY)[0] else 0), ammo

    def map_colour(self, e, b, pilots):
        """the colour of unit e's mark (0x2769e8; b: its entity record; pilots: the squad's colour numbers)"""
        if e == self.lock:
            return 0x84
        t, sub = b[1], b[2]
        if t == 1:
            if e in pilots:
                return self.g.read(SQUAD_COLOURS + pilots[e], 1)[0]
            return 0x6E if sub == 0x0D else 0x44
        if t == 2:
            return 0x22 if sub <= 3 else 0x44
        if t == 3:
            return 0x4B if e == self.u16(DRONE) else 0x63 if sub < 7 else 0x50 if sub == 7 else 0x6E
        if t == 4:
            return 0x44 if 0x45 <= sub <= 0x47 else 0x7B
        return 0x90

    def map_block(self, me):
        """the end of the 'GHD' packet: 'M', flags (bit 0: the two colour tables of the weapon box follow the
        header), his weapon's state and ammunition (a word), the number of marks; then each mark of his map in the game's drawing order:
        kind, colour (the game's palette), payload length, payload (world x, y in 1/64 units, words; a shape: its
        corners; a note: x, y, width, height and, for a text, its letters)"""
        g = self.g
        pt = lambda x, y: struct.pack('<2H', *(max(0, min(0xFFFF, v >> 10)) for v in (x, y)))
        marks = []
        a, n = struct.unpack('<I', g.read(NOTES, 4))[0], 0
        while a != NOTES_END and 0x300000 < a < 0x2000000 and n < 24:   # the mission's notes on the map
            r = g.read(a, 0x23 + 24)
            n += 1
            if r[0x0E] & 1 and r[0x0A] in (0, 2, 3):
                box = pt(*struct.unpack_from('<2i', r, 0x0F)) + pt(*struct.unpack_from('<2i', r, 0x17))
                kind = M_TEXT if r[0x0A] == 0 else M_RECT if r[0x0A] == 2 else M_ROUND
                body = box + (r[0x23:].split(b'\0')[0][:24] if kind == M_TEXT else b'')
                if r[0x0D] & NOTE_ZOOM:                        # (as an older window draws them: the panel's zoom 4)
                    marks.append((kind, r[0x0B], body))
                # every zoom's, for his window's map zoom (coop_hud.gd): the note's zoom bits, its kind, then as above
                marks.append((M_NOTEZ, r[0x0B], bytes([r[0x0D], kind]) + body))
            a = struct.unpack_from('<I', r, 0)[0]
        ents = g.read(self.master, 0x25 * 300)
        rec = lambda e: ents[0x25 * e:0x25 * e + 0x25]
        pilots = {}
        for k in range(4):
            r = g.read(PILOTS + PILOT_N * k, 8)
            if r[0] | r[1]:
                pilots[struct.unpack_from('<H', r, 2)[0]] = r[7]
        seen = set()
        for w in [self.gid] if self.versus else [me] + list(self.squad) + [self.u16(DRONE)]:   # what the squad sees
            b = rec(w) if 0 < w < 300 else b''
            if not b or not b[0] or b[1] not in CONTACTS_AT:
                continue
            base, size, at = CONTACTS_AT[b[1]]
            _, _, n, lst = struct.unpack('<4I', g.read(base + size * struct.unpack_from('<H', b, 3)[0] + at, 16))
            if not (0x300000 < lst < 0x2000000 and 0 < n <= 300):
                continue
            c = g.read(lst, 6 * n)
            for i in range(n):
                e = struct.unpack_from('<H', c, 6 * i)[0]
                if not e:
                    break
                if e < 300:
                    seen.add(e)
        if self.lock:
            seen.add(self.lock)
        for e in sorted(seen - {self.gid}) + [self.gid]:      # (himself last, as the game its player)
            b = rec(e)
            if not b[0]:
                continue
            x, y = struct.unpack_from('<2i', b, 0x0F)
            if b[1] == 4 and not (b[2] in (0x2E, 0x2F) or 0x45 <= b[2] <= 0x47):   # a building: its outline
                t = struct.unpack('<I', g.read(FOOTPRINTS + 16, 4))[0]
                if not 0x300000 < t < 0x2000000:
                    continue
                p = t + struct.unpack('<I', g.read(t + 4 * b[2] + 2, 4))[0]
                n = min(struct.unpack('<I', g.read(p, 4))[0] >> 16, 16)
                c = struct.unpack('<%di' % (2 * n), g.read(p + 4, 8 * n))
                h = struct.unpack_from('<H', b, 0x1B)[0] / 65536 * 2 * math.pi
                co, si = math.cos(h), math.sin(h)
                marks.append((M_SHAPE, 0x12, b''.join(pt(x + int(c[2 * i] * co - c[2 * i + 1] * si),
                                                          y + int(c[2 * i] * si + c[2 * i + 1] * co)) for i in range(n))))
            else:
                marks.append((M_SELF if e == self.gid else M_CROSS, self.map_colour(e, b, pilots), pt(x, y)))
        w = g.read(WAYPOINTS, 4 * 0x84)
        for k in range(40):                                   # the squad's waypoints (a place, or a unit to follow)
            r = w[0x84 * (k // 10) + 12 * (k % 10):][:12]
            if r[0] < 4:
                e = struct.unpack_from('<H', r, 1)[0]
                x, y = struct.unpack_from('<2i', rec(e), 0x0F) if 0 < e < 300 else struct.unpack_from('<2i', r, 3)
                marks.append((M_WAYPOINT, WAYPOINT_COLOURS[r[0]], pt(x, y)))
        nx, ny = struct.unpack('<2i', g.read(NAV, 8))
        if nx and ny:
            marks.append((M_NAV, 0x9C, pt(nx, ny)))
        if self.gnav:                                          # his own marker (an older window draws nothing of it)
            marks.append((M_MATE, 0, pt(*(int(v * 65536) for v in self.gnav))))
        try:                                                   # his STATUS pages and his squad's STAT (coop_panels.gd)
            marks += self.status_marks()
        except (OSError, struct.error, IndexError):
            pass
        try:
            marks = self.info_marks(pilots) + marks
        except (OSError, struct.error, IndexError):
            pass
        marks = marks[:255]
        tables = b''
        if time.time() - self.tint_t > 5.0:                    # the weapon box's two colour tables, now and then
            self.tint_t = time.time()
            for a in (TINT_BAD, TINT_WAIT):
                p = struct.unpack('<I', g.read(a, 4))[0]
                tables += g.read(p, 256) if 0x300000 < p < 0x2000000 else bytes(range(256))
        state, ammo = self.weapon_state()
        return b'M' + struct.pack('<BBHB', 1 if tables else 0, state, ammo, len(marks)) + tables + \
            b''.join(bytes([k, c, len(d)]) + d for k, c, d in marks)

    def info_marks(self, pilots):
        """M_RANGE for each member of the game's squad list, M_OBJ (see M_RANGE)"""
        g, out = self.g, []
        for k in range(4):
            r = g.read(PILOTS + PILOT_N * k, 8)
            e = struct.unpack_from('<H', r, 2)[0]
            if not (r[0] | r[1]) or not 0 < e < 300:
                continue
            s = self.suit(e)
            q = g.read(s, 0xD0)
            wt = q[SLOTS + SLOT_N * (q[SEL] & 3)]
            rng = lambda o: max(0, min(0xFFFF, struct.unpack_from('<i', q, o)[0] >> 10))
            out.append((M_RANGE, 0, struct.pack('<HBBBHHH', e, g.read(SQUAD_COLOURS + (r[7] & 3), 1)[0],
                                                 self.map_colour(e, g.read(self.master + 0x25 * e, 3), pilots), r[6],
                                                 rng(PROX), rng(ENERGY_RANGE), self.u16(W_RANGE + W_N * wt))))
        p = struct.unpack('<I', g.read(OBJ_PTR, 4))[0]
        if 0x300000 < p < 0x2000000:
            out.append((M_OBJ, 0, struct.pack('<H', struct.unpack('<I', g.read(MISSION, 4))[0] & 0xFFFF) +
                        g.read(p + OBJ_STATES, 3) + g.read(CLOCK, 4)))
        return out

    def host_maps(self):
        """the maps on the host's game screen now: [(x0, y0, x1, y1, world x, y of the corner, world length of a
        column, of a row)]"""
        g = self.g
        modes = [g.read(PANELS + PANEL_N * k + PANEL_MODE, 1)[0] for k in range(N_PANELS)]
        if 8 in modes:
            views = [self.i32(FULL_MAP)]
        else:
            views = [self.i32(PANELS + PANEL_N * k + PANEL_VIEW) for k in range(N_PANELS) if modes[k] == 9]
        out = []
        for v in views:
            if not 0x300000 <= v < 0x500000:
                continue
            x, y, zoom, step, per, canvas = struct.unpack('<iiHiiI', g.read(v, 0x16))
            if not (0x300000 <= canvas < 0x500000 and step > 0):
                continue
            x0, y0, x1, y1 = struct.unpack('<4h', g.read(canvas - 0x22 + 8, 8))
            if 0 <= x0 < x1 <= 320 and 0 <= y0 < y1 <= 400:
                rows = g.read(MAP_ROWS, 1)[0] & 3
                nx, ny = struct.unpack('<2i', g.read(NAV, 8))
                at = (x0 + (((nx - x) * per) >> 32), y0 + ((((ny - y) << rows) * per) >> 32)) if nx and ny else (-1, -1)
                if not (x0 <= at[0] < x1 and y0 <= at[1] < y1):
                    at = (-1, -1)
                out.append(struct.pack('<4h4f2hB', x0, y0, x1, y1, x / 65536, y / 65536, step / 65536,
                                       step / 65536 / (1 << rows), at[0], at[1], 1 if zoom < 4 else 0))
        return out

    def host_marker(self, in_mission):
        """the guest's map marker and the game's maps for the host's window, 10 times a second while a guest plays
        (and once more after); his marker is gone with the mission"""
        mis = self.i32(MISSION) if in_mission else None
        if mis != self.gnav_mis:
            self.gnav, self.gnav_mis = None, mis
        on = in_mission and self.joined
        if time.time() - self.gnav_t < 0.1 or not (on or self.gnav_told):
            return
        self.gnav_t, self.gnav_told = time.time(), on
        try:
            maps = self.host_maps() if on else []
        except (OSError, struct.error):
            maps = []
        self.s.sendto(b'GNAV' + struct.pack('<2fB', *(self.gnav or (0.0, 0.0)), len(maps)) + b''.join(maps),
                      ('127.0.0.1', HOST_LIVE))
        if HOST_FACE:
            try:
                at = self.face_on_screen() if on else None
            except (OSError, struct.error, ValueError):
                at = None
            at = at or (-1, -1)
            if at != self.gfac_at or time.time() - self.gfac_t > 1.0:
                self.gfac_at, self.gfac_t = at, time.time()
                self.s.sendto(b'GFAC' + struct.pack('<2h', *at), ('127.0.0.1', HOST_LIVE))

    def face_on_screen(self):
        """(x, y) of the guest's face (the game's 21 x 27 portrait coop_name.py wrote) on the host's screen now, in
        the bottom left quarter where the COMM panel shows its pilots; None: not shown"""
        import numpy as np
        px = self.tag.face_px if self.tag else None
        src = self.hud_src() if self.hud_src and px else None
        if not src or len(px) != 21 * 27 or src[0].shape != (400, 320):
            return None
        face = np.frombuffer(px, np.uint8).reshape(27, 21)
        if len(np.unique(face)) < 4:                       # (a face of one or two colours would be found on any
            return None                                    # plain stretch of the cockpit)
        scr = src[0]
        last = getattr(self, 'gfac_at', None)               # (where it was: looked at first, a few microseconds)
        if last and FACE_AREA[0] <= last[0] <= FACE_AREA[2] - 21 and FACE_AREA[1] <= last[1] <= FACE_AREA[3] - 27 \
                and (scr[last[1]:last[1] + 27, last[0]:last[0] + 21] == face).mean() > 0.97:
            return tuple(last)
        now = time.time()                                  # (the whole area at most twice a second: 10 times a second
        if now - getattr(self, 'gfac_scan_t', 0.0) < 0.5:  # was up to tens of ms of the loop with a plain first row)
            return None
        self.gfac_scan_t = now
        area = scr[FACE_AREA[1]:FACE_AREA[3], FACE_AREA[0]:FACE_AREA[2]]
        h = area.shape[0] - 26
        rows = sorted(range(27), key=lambda r: -len(np.unique(face[r])))[:3]   # (its three most varied rows, then
        score = sum((np.lib.stride_tricks.sliding_window_view(area[r:r + h], 21, axis=1) == face[r]).mean(axis=2)
                    for r in rows) / 3.0                       # the whole of it)
        ys, xs = np.nonzero(score > 0.9)
        if len(ys) > 32:                                       # (the best ones only)
            best = np.argsort(score[ys, xs])[-32:]
            ys, xs = ys[best], xs[best]
        found, top = None, 0.97
        for y, x in zip(ys, xs):
            m = (area[y:y + 27, x:x + 21] == face).mean()
            if m > top:
                found, top = (FACE_AREA[0] + int(x), FACE_AREA[1] + int(y)), m
        return found

    def status_marks(self):
        """M_SYS: his suit's systems as the game's STATUS pages list them (each %: record [suit +0x9C], 5 bytes a
        system, max word at +1, current at +3, 100 when the max is 0: 0x27e01b; systems 1-7 sensors, targdisc,
        jumpjets, infrared, target, video, drone: 0x27df14, the infrared off at 4, the 360 view off at 6), its power
        plant (the energy's max now over the most seen for this suit) and its armour parts front, left, back, right
        (%); M_ROW: each COMM row's entity, energy % and its pilot's health % (the left MFD's STAT page)"""
        out = []
        if self.gid:
            s = self.suit(self.gid)
            p = struct.unpack('<I', self.g.read(s + HEALTH_PTR, 4))[0]
            sy = self.g.read(p, 40) if 0x380000 <= p < 0x470000 else bytes(40)
            # his suit is a squadmate's to the game, which counts systems 0-3 only for one (0x27df4e: the player's 0-7;
            # what its record holds after them read as damage in a live test, infrared 0 %, drone 7 %): the others
            # are given as whole
            n = 4
            pc = []
            for k in range(1, 8):
                mx, cur = struct.unpack_from('<HH', sy, 5 * k + 1) if k < n else (0, 0)
                pc.append(100 if mx == 0 else max(0, min(100, cur * 100 // mx)))
            emax = struct.unpack('<i', self.g.read(s + EN_MAX, 4))[0]
            top = self.plant_top.get(s, 0)
            if emax > top:
                self.plant_top[s] = top = emax
            pc.append(100 if top <= 0 else max(0, min(100, emax * 100 // top)))
            r = self.g.read(s, 0x30)
            for c, m in PARTS:
                cur, mx = struct.unpack_from('<h', r, c)[0], struct.unpack_from('<h', r, m)[0]
                pc.append(0 if mx <= 0 else max(0, min(100, cur * 100 // mx)))
            out.append((M_SYS, 0, bytes(pc)))
        for e in self.comm[:3]:
            c, m = self.health(e)
            act, tgt = self.activity(e)
            out.append((M_ROW, 0, struct.pack('<HBBBBHB', e, self.energy_pct(e), c * 100 // m if m else 255,
                                              self.specialty(e), act, tgt, self.label(tgt)) + self.row_look(e)))
        if self.gid:                                           # M_WPN: his weapon panel's percentage (0x272086: the
            p = self.suit(self.gid)                            # slot's health over the type's, word 0x39511C)
            slot = p + SLOTS + SLOT_N * (self.g.read(p + SEL, 1)[0] & 3)
            r = self.g.read(slot, 4)
            top = self.u16(W_HEALTH + W_N * r[0])
            out.append((M_WPN, 0, bytes([max(0, min(255, struct.unpack_from('<h', r, 2)[0] * 100 // top)) if top else 100])))
        return out

    def specialty(self, e):
        """the STAT page's first line (0x26ce09): RESGAME 366 string 104 + the pilot's specialty (pilot slot byte +6 =
        p; 0x20: none, 104; else byte 0x39034D + 0x1EE x byte (0x391F4D + p)); 0: not a pilot of the squad"""
        for a in range(PILOTS, PILOTS + 4 * PILOT_N, PILOT_N):
            r = self.g.read(a, 8)
            if (r[0] | r[1]) and struct.unpack_from('<H', r, 2)[0] == e:
                if r[6] == 0x20:
                    return 104
                return 104 + self.g.read(SPECIALTY + 0x1EE * self.g.read(PILOT_REC + r[6], 1)[0], 1)[0]
        return 0

    def row_look(self, e):
        """the rest of a COMM row as the game draws a squadmate's (0x26cd00): his name's colour (pilot record +0x31,
        the squad colour SQUAD_COL + byte +7), the record's state word +0 (1: in the squad, its specialty and bars;
        2: "EVAC MODE" in yellow; else "Dead Duck"; one byte, 255: more), then his 4 armour parts as the first of the
        row's two small bars counts them (0x27022c, suit +0x15 + 7k current, +0x17 max): 3 above 73 % of the max
        (green), 1 under 37 % and not 0 (red), 0 at 0 (0x25), else 2 (yellow); then his armour indicator's five levels
        (the STAT page's picture of his suit, 0x2635c8). No pilot record: colour 0x1D, state 1"""
        col, st = 0x1D, 1
        for a in range(PILOTS, PILOTS + 4 * PILOT_N, PILOT_N):
            r = self.g.read(a, PILOT_N)
            if (r[0] | r[1]) and struct.unpack_from('<H', r, 2)[0] == e:
                col, st = r[0x31], min(255, struct.unpack_from('<H', r, 0)[0])
                break
        cats = []
        rec = self.g.read(self.suit(e), 0x30)
        for c, m in PARTS:
            cur, mx = struct.unpack_from('<h', rec, c)[0], struct.unpack_from('<h', rec, m)[0]
            if cur > int(mx * 73 / 100):
                cats.append(3)
            elif cur < int(mx * 37 / 100) and cur > 0:
                cats.append(1)
            elif cur == 0:
                cats.append(0)
            else:
                cats.append(2)
        lv = bytearray(self.levels(e))                     # (the pilot's level from his health as the bars read it:
        c, m = self.health(e)                              # the host's suit has no squadmate's words at +0x32)
        lv[4] = 0 if m <= 0 else max(0, min(6, (12 - (m - max(0, min(c, m))) * 11 // m) // 2))
        return bytes([col, st] + cats) + bytes(lv)

    def activity(self, e):
        """what the squadmate is doing, as the game's STAT page writes it (0x270FB0): a RESGAME 367 string (0: none)
        and the unit it names. AI record a (entity +0x21): its group g (+6) and the group's record (0x380599 +
        0x170 g: the unit it follows at +0, its mode +0xAE, its order +0xB9); held, charge, repair: by the order
        unless the mode is 0, 2 or 4; else the AI state (+0x30): 0-1 holding position, 2 and 4 following its unit
        (none: moving), 8 and 0x10 attacking (its target, byte +0xCA), anything else planning. (Left out: the
        rewiring of a turret, and the direction the game writes after "Moving".)"""
        a = self.g.read(self.master + 0x25 * e + 0x21, 1)[0]
        if not 0 < a < AI_MAX:
            return 0, 0
        ai = self.g.read(AI_REC + AI_N * a, 0xCC)
        if ai[6] >= GROUP_MAX:                             # (past the game's group table: not read)
            return 0, 0
        gr = self.g.read(GROUPS + 0x170 * ai[6], 0xC0)
        if gr[0xAE] not in (0, 2, 4):
            o = gr[0xB9]
            if o == 1:
                return 179, 0
            if o in (0x19, 0x42):
                return 176, 0
            if o == 0x34:
                return 177, 0
        st = ai[0x30]
        if st <= 1:
            return 179, 0
        if st in (2, 4):
            t = struct.unpack_from('<H', gr, 0)[0]
            return (166, t) if t else (168, 0)
        if st in (8, 0x10):
            return 167, ai[0xCA]
        return 178, 0

    def label(self, e):
        """a unit's name label (entity +0x24, 0x26a6d4: 1-0x1D RESGAME 375 string; else 0)"""
        if not 0 < e < 300:
            return 0
        b = self.g.read(self.master + 0x25 * e + 0x24, 1)[0]
        return b if b <= 0x1D else 0

    def energy_pct(self, e):
        """the energy as the game's panel bar shows it: the current over the suit's max now, both read live (power
        plant damage lowers the max, and he changes suits)"""
        cur, mx = struct.unpack('<ii', self.g.read(self.suit(e) + EN_CUR, 8))
        return 0 if mx <= 0 else max(0, min(100, cur * 100 // mx))

    def game_eye(self, e):
        """the eye of entity e's suit as the game computes its main view (0x27ec90), a world (x, y, z); a record being
        rewritten (out of the window) gives that suit's last good one"""
        b = self.g.read(self.master + 0x25 * e, 0x1D)
        p = [v / 65536 for v in struct.unpack_from('<3i', b, 0x0F)]
        if self.eye_fixed:
            return (p[0], p[1], p[2] + self.eye)
        rec = struct.unpack_from('<H', b, 3)[0]
        if rec <= 200:
            s = PBA + PBA_N * rec
            r = self.g.read(s + J8, 24)
            j8, j9 = struct.unpack_from('<3i', r, 0), struct.unpack_from('<3i', r, 12)
            k = EYE_K.get(struct.unpack('<I', self.g.read(s + SUIT_KIND, 4))[0], EYE_K_ELSE)
            off = [(a + (((a - c) * k) >> 16)) / 65536 - q for a, c, q in zip(j9, j8, p)]   # imul / shrd 16
            if 0.15 < off[2] < 1.2 and math.hypot(off[0], off[1]) < 0.2:
                if self.eye_hold is None:
                    self.eye_hold = eye_hold.EyeHold()
                # (kept while his suit keeps its place and heading: eye_hold.py)
                self.eyes[e] = self.eye_hold.take(e, struct.unpack_from('<3iH', b, 0x0F), off)
            if EYE_LOG:
                self.eye_dbg = (p[2], j9[2] / 65536, off[2])
        off = self.eyes.get(e, (0.0, 0.0, self.eye))
        z = off[2] + (self.i32(self.oeil) / 65536 if self.oeil else 0.0)
        return (p[0] + off[0], p[1] + off[1], p[2] + z)

    def host_cam(self, me):
        """the host's main view as the game makes it (0x2695a0), when the bridge gave none: his eye, heading + head,
        head pitch + the ground's slope (unless the game leaves it out); pitch as the bridge sends it (+ = up)"""
        ex, ey, ez = self.game_eye(me)
        eh = ((self.u16(self.master + 0x25 * me + 0x1B) + self.u16(HEADYAW)) & 0xffff) / 65536 * 2 * math.pi
        t = struct.unpack('<h', self.g.read(HEADPITCH, 2))[0]
        if not self.g.read(SLOPE_OFF, 1)[0] & 2:
            t = ((t + struct.unpack('<h', self.g.read(SLOPE, 2))[0] + 0x8000) & 0xffff) - 0x8000
        return (ex, ey, ez, eh, -t / 65536 * 2 * math.pi)

    def alive(self, e):
        return e and self.g.read(self.master + 0x25 * e, 2) == b'\x01\x01' and self.armour(e) > 0 and not self.evac(e)

    def evac(self, e):
        """his pilot record (by its entity, word +2) is in state 2: the game flies the suit out (EVAC above)"""
        rec = self.g.read(PILOTS, 4 * PILOT_N)
        for k in range(4):
            if struct.unpack_from('<H', rec, PILOT_N * k + 2)[0] == e:
                return struct.unpack_from('<H', rec, PILOT_N * k)[0] == 2
        return False

    def lobby_suit(self, squad):
        """the suit of the column he took on the outfitting screen, only when this mission has that column and it holds
        a living suit of the host's squad (squad_now: a pilot record of this mission, a suit, alive) of the player's side
        (AI record side 1); else 0 (then as before: a squadmate, or none and he watches the host). The slot keeps the
        last mission's entity: in a one-man mission it could name any unit, an enemy's too"""
        col = self.lobby.col
        if not col or self.versus or not self.lobby.in_squad(col, live=True):
            return 0
        gid = struct.unpack('<H', self.g.read(coop_lobby.SQUAD + coop_lobby.SQUAD_N * col + 2, 2))[0]
        if gid and gid in squad and self.side(gid) == 1 and self.alive(gid):
            return gid
        return 0

    def pick(self, me, after=0):
        """a living suit of the player's squad (the game's pilot records; versus: of the enemy side): the nearest, or
        the next one after `after` (F8); TN_GUEST_ID wins. The squad is read again each time (his COMM panel, the
        lock's exclusions)"""
        squad = self.enemies_now(me) if self.versus else self.squad_now(me)
        if squad != self.squad:
            print('guest: squad', squad, flush=True)
        self.squad = squad
        if os.environ.get('TN_GUEST_ID'):
            gid = int(os.environ['TN_GUEST_ID'])
            return gid if self.alive(gid) else 0
        if not self.versus and self.lobby.squad_size(live=True) == 1:
            return 0                                           # a one-man mission: no teammate (a pilot record left is
                                                               # stale), he watches the host
        gid = self.lobby_suit(squad) if not after else 0      # the column he took on the outfitting screen
        if gid:
            return gid
        live = self.squad                                      # (living, in a steady order)
        if not live:
            return 0
        if after in live:
            return live[(live.index(after) + 1) % len(live)]
        if not after and self.left_gid in live and time.time() - self.left_t < REJOIN_S:
            gid, self.left_gid = self.left_gid, 0              # (back after he left or stopped answering: that suit)
            return gid
        return min(live, key=lambda e: self.dist(me, e))       # a new suit: the one nearest the host

    def laser_off(self, e, firing=False):
        """the laser's sound of suit e (his, or the one he leaves) ended once he no longer fires: see SOUND"""
        if firing:
            self.fired_t = self.laser_t = time.time()
        held = firing or time.time() - self.fired_t < 0.12
        if not e:
            return
        g = self.g
        if self.snd_piece is None:                             # a TN+ coop build that plays his shots as a squadmate's
            self.snd_piece = g.read(SND_PIECE, 1) == b'\xe8'  # (each once): his laser held looping (LASER_MATE_SOUNDS)
            print("coop : the guest's shots sound", "at his suit (TN+ coop sound piece)" if self.snd_piece else
                  "as the player's (older TN+ coop build: his laser is stopped by the bridge)", flush=True)
        if held and not self.snd_piece:
            return                                             # (the player's path loops it until stopped)
        v = self.i32(self.suit(e) + SOUND)
        if not 0 <= v < g.read(VOICE_MAX, 1)[0]:
            self.looped = None
            return
        r = g.read(VOICES + VOICE_N * v, 0x1A)
        k = struct.unpack_from('<b', r, 0)[0]
        sound = struct.unpack_from('<H', r, 0x18)[0]
        if self.snd_piece:
            if k < 0 or sound not in LASER_MATE_SOUNDS:
                self.looped = None
                return
        elif k < 0 or r[0x17] != 0 or sound not in LASER_SOUNDS:
            return                                             # (no sample, or a sound played once: it ends by itself)
        p = self.i32(SAMPLES + 4 * k)
        if not 0x100000 <= p < 0x2000000:
            return
        status, length, pos, loops = (struct.unpack('<i', g.read(p + o, 4))[0] for o in (4, 0x10, 0x18, 0x30))
        if held:                                               # (TN+ coop sound piece) his laser goes on while he fires:
            if status == 4 and length > 4 * LOOP_MARGIN and pos > length - LOOP_MARGIN:   # back to its start before
                g.write(p + 0x18, struct.pack('<i', 0))        # its end (its loop count left alone: set to 0 on this
            self.looped = (v, k) if status == 4 else None      # sample it was cut at once, the laser was silent)
            return
        stale = self.snd_piece and self.looped != (v, k)       # (not seen held looping: a shot that started after the
        if stale and time.time() - getattr(self, 'laser_t', 0.0) > 0.5:   # last held look, or a sample that ran out)
            if status == 4 and (v, k) != (self.laser_said or (None, None))[:2]:
                self.laser_said = (v, k, status, loops)
                print('guest: laser sound left to its end (voice %d, sample %d, entity %d: not fired lately)' % (
                    v, k, e), flush=True)
            return                                             # (a shot's sound of his own, not held: it ends by itself)
        self.looped = None
        said = (v, k, status, loops)
        if status == 4 and (loops == 0 or self.snd_piece):
            if loops != 1:                                     # (its last pass: also a shot not started yet, below,
                g.write(p + 0x30, struct.pack('<i', 1))        # that would play its passes left)
            if 0 < pos < length - 2048:
                g.write(p + 0x18, struct.pack('<i', length - 1024))   # (and its end now: under a twentieth of a second)
            elif pos <= 0 and self.snd_piece:                  # (not started yet: nothing cut, tried again next update
                self.laser_said = said                         # while he fired lately)
                return
            self.laser_t, self.laser_end = 0.0, (v, sound)     # (stopped once, not again; its end on his window caught
                                                               # up at once: sounds)
            print('guest: laser sound stopped (voice %d, sample %d, entity %d%s)' % (
                v, k, e, ', not seen held' if stale else ''), flush=True)
        elif loops == 0 and said != self.laser_said:           # (once a case: a sound that would go on and is not stopped)
            print('guest: laser sound NOT stopped: voice %d, sample %d, status %d, loops %d' % said, flush=True)
        self.laser_said = said

    def cut_own_line(self, k, sound):
        """the AI radio line of the suit he drives (channel k, sound) ended on the host's speakers: see CUT_OWN_VOICE.
        The seconds of it that were left when cut, 0 if not cut"""
        g = self.g
        if not CUT_OWN_VOICE:
            return 0
        try:                                                   # (read again: that suit's talker still on channel k,
            if not self.gid or self.talkers.handle_of(self.gid) != k:   # the channel still on that line)
                return 0
            r = g.read(VOICES + VOICE_N * k, 0x1A)
        except (OSError, struct.error):
            return 0
        drv = struct.unpack_from('<b', r, 0)[0]
        if struct.unpack_from('<H', r, 0x18)[0] != sound or not SPEECH0 <= sound < SPEECH_END or not 0 <= drv < 16:
            return 0
        try:                                                   # (and in his suit's pilot's voice: a channel the game
            if (sound - SPEECH0) // 275 + 1 != self.talkers.voice_of(self.gid):   # gave another line is left alone)
                return 0
        except (OSError, struct.error):
            return 0
        key = (k, drv, sound)
        if self.line_cut == key:
            return 0                                           # (ended already: once a line)
        p = self.i32(SAMPLES + 4 * drv)
        if not 0x100000 <= p < 0x2000000:
            return 0
        status, length, pos, loops = (struct.unpack('<i', g.read(p + o, 4))[0] for o in (4, 0x10, 0x18, 0x30))
        if status != 4 or not 0 < pos < length - 2048:
            return 0                                           # (not playing, at its start or near its end: left)
        if loops != 1:                                         # (a sound that would start again: not a line)
            if ('c', key, loops) not in self.private_said:
                self.private_said.add(('c', key, loops))
                print("coop voice: suit %d's radio line %d on channel %d NOT cut (sample %d, %d passes left)" % (
                    self.gid, sound, k, drv, loops), flush=True)
            return 0
        g.write(p + 0x18, struct.pack('<i', length - 1024))    # (its end now: about 0.1 s at these clips' 11 kHz)
        self.line_cut = key
        print("coop voice: cut suit %d's radio line %d on channel %d (sample %d at %d of %d)" % (
            self.gid, sound, k, drv, pos, length), flush=True)
        return (length - pos) / 11025.0

    def world_fault(self, ex):
        """a fault in the world / hit sounds (sounds): one line every WORLD_ERR_LOG s at most, with how many since the
        last one; the first one with its traceback"""
        n = getattr(self, 'world_err_n', 0) + 1
        last = getattr(self, 'world_err_t', None)
        t = time.time()
        if last is not None and t - last < WORLD_ERR_LOG:
            self.world_err_n = n
            return
        print('coop: world / hit sounds: %r (%d since the last line)' % (ex, n), flush=True)
        if last is None:
            print(''.join(traceback.format_exception(type(ex), ex, ex.__traceback__)).rstrip(), flush=True)
        self.world_err_t, self.world_err_n = t, 0

    def sounds(self, me):
        """the game's sounds started and ended since the last update, for the guest's window (see VOICE_MAX)"""
        g = self.g
        if self.snd_piece and self.gid:
            self.laser_off(self.gid)                           # (his laser's voice set looping before it is told)
        n = min(g.read(VOICE_MAX, 1)[0], 32)                   # (16 in the game: subtitles.py's 0-63 is wider)
        t = g.read(VOICES, VOICE_N * n)
        owners = {}                                            # a suit's own sound (kind 0): whose
        for e in [me] + list(self.squad) + ([self.gid] if self.gid else []):
            if 0 < e < 300:
                owners.setdefault(self.i32(self.suit(e) + SOUND), e)
        out, now, vs_now = [], {}, {}
        started, raw_now = [], {}                              # (the game's new starts, for the world sounds)
        pend = []                                              # (his shot sound, its 'S'): the game's start of his shot
        own = -1                                               # the channel of his suit's AI line, if one plays
        if (MUTE_OWN_SUIT or CUT_OWN_VOICE) and self.gid and self.talkers is not None:
            try:
                own = self.talkers.handle_of(self.gid)
            except (OSError, struct.error):
                own = -1
        if own < 0:
            self.line_cut = None
        t_now = time.time()
        lend = getattr(self, 'laser_end', None)                # (voice, sound) of his laser stopped: laser_off above
        for k in range(n):
            r = t[VOICE_N * k:VOICE_N * (k + 1)]
            drv = struct.unpack_from('<b', r, 0)[0]
            sound, kind = struct.unpack_from('<H', r, 0x18)[0], struct.unpack_from('<I', r, 1)[0]
            kept = self.line_kept.get(k)
            if kept:                                           # (his suit's line cut on the host: his window's copy
                if t_now < kept[1] and (drv < 0 or sound == kept[0]) and k in self.voices:   # left to its end)
                    now[k] = self.voices[k]
                    continue
                del self.line_kept[k]
            if drv < 0:
                continue
            if k == own and SPEECH0 <= sound < SPEECH_END:
                if MUTE_OWN_SUIT:                              # (his own suit's AI line: not his)
                    if ('m', sound) not in self.private_said:
                        self.private_said.add(('m', sound))
                        print("coop: sound %d is suit %d's AI radio line, not sent to the guest who drives it" % (
                            sound, self.gid), flush=True)
                    self.cut_own_line(k, sound)
                    continue
                left = self.cut_own_line(k, sound)             # (MUTE_OWN_SUIT=0: his to hear, not the host's)
                if left:
                    self.line_kept[k] = (sound, t_now + min(left, 15.0) + 0.5)
            ent, at = 0, (0.0, 0.0, 0.0)
            if kind in (2, 5):
                ent = struct.unpack_from('<H', r, 0x1A)[0]
                if 0 < ent < self.nent:                        # (and where it is: a shot or a blast is not among the
                    at = tuple(v / 65536 for v in struct.unpack('<3i', g.read(self.master + 0x25 * ent + 0x0F, 12)))   # guest's units)
            elif kind == 1:
                at = tuple(v / 65536 for v in struct.unpack_from('<3i', r, 0x1A))
            elif kind == 0:                                    # the game's player's own sounds: a suit's shot (its
                ent = owners.get(k, 0)                         # voice, +0x82), placed at that suit; the radio (speech)
                if not ent and STEP0 <= sound < STEP0 + 30:   # (the host's footstep: the ground's kind, own_steps)
                    self.step_ground = (sound - STEP0) // 5
                if not ent and not SPEECH0 <= sound < SPEECH_END and os.environ.get('TN_COOP_HOST_COCKPIT') != '1':
                    if sound not in self.private_said:         # for both; anything else is the host's cockpit (its
                        self.private_said.add(sound)           # servos, alarms, beeps, and what the cave's pass for
                        print("coop: sound %d is the host's own, not sent to the guest" % sound, flush=True)
                    continue                                   # the guest's suit plays as the player's): not his
            elif kind == 4 and sound in HOST_VOICE and os.environ.get('TN_COOP_HOST_COCKPIT') != '1':
                was = self.voice_said.get(k)                   # the suit's voice (see HOST_VOICE): whose, decided
                vs_now[k] = was if was and was[0] == sound else (sound, sound in VOICE_KEEP or self.voice_mine(sound))
                if not vs_now[k][1]:                           # once as it starts
                    if ('v', sound) not in self.private_said:
                        self.private_said.add(('v', sound))
                        print("coop: sound %d is the host's suit voice, not sent to the guest" % sound, flush=True)
                    continue
            raw_now[k] = (sound, kind, ent, drv)
            if self.raw_voices.get(k) != raw_now[k]:
                started.append((sound, kind, ent, at))
            vol = r[0x15]
            mine = self.own_snd.shot(sound, kind, ent, self.gid, kind == 0 and ent == self.gid)
            if mine:                                           # his own shot: the player's sound, not placed, at its
                sound, kind, ent, at, vol = mine, 0, 0, (0.0, 0.0, 0.0), 255   # own volume (coop_own_sound.py)
            p = self.i32(SAMPLES + 4 * drv) if 0 <= drv < 16 else 0
            pos = self.i32(p + 0x18) if 0x100000 <= p < 0x2000000 else 0
            once = 0 if self.looped == (k, drv) else r[0x17]   # (his laser held looping: laser_off)
            now[k] = (sound, kind, ent, pos, once)
            was = self.voices.get(k)
            if was is None or was[:3] != (sound, kind, ent) or (once and was[4] and pos + 4096 < was[3]):   # (a loop going round: the same; not when his window loops it)
                if was is not None:
                    out.append(b'E' + bytes([k]))
                if mine and mine not in LASER_SOUNDS:          # (his shot: unless a projectile of his made it,
                    pend.append((mine, b'S' + struct.pack('<BHBBBH3f', k, sound, kind & 0xFF, once, vol, ent, *at)))
                    continue                                   # coop_world_sound.py OWN_SHOTS: decided below)
                out.append(b'S' + struct.pack('<BHBBBH3f', k, sound, kind & 0xFF, once, vol, ent, *at))
            elif was[4] and not once:                          # (held looping since: his window loops it too, from
                out.append(b'S' + struct.pack('<BHBBBH3f', k, sound, kind & 0xFF, once, vol, ent, *at))   # the start)
            elif once and not was[4]:                          # (no longer held looping:
                if lend == (k, raw_now[k][0]):                 # his laser stopped, laser_off: his window's loop ends
                    out.append(b'E' + bytes([k]))              # now, the host's tail is under a tenth of a second)
                else:                                          # (else his window loops on, not cut nor started again:
                    now[k] = now[k][:4] + (0,)                 # a held look that missed it once, a game's own loop)
        for k in self.voices:
            if k not in now:
                out.append(b'E' + bytes([k]))
        self.raw_voices = raw_now
        out += self.own_steps(me)
        if self.world_snd is None:
            self.world_snd = WorldSounds(self)
        gid = self.gid if self.state == OK else 0
        try:                                                   # (a fault there: logged, never the bridge down)
            out += self.world_snd.tick(me, gid, now, started, bool(self.snd_piece))   # (coop_world_sound.py)
            self.own_snd.hurt(self.suit(gid) if gid else 0, lambda: self.world_snd.hit_kind(gid))   # his hits (coop_own_sound.py)
        except Exception as ex:
            self.world_fault(ex)
        # the game's starts of his shot sound: dropped when a projectile of his made that shot's already (his window's
        # shot voice, coop_world_sound.py OWN_SHOTS), else sent as before (a weapon with no projectile: the SIR)
        for snd, s in pend:                                    # (one sent: the projectile of his that comes next is
            if not self.world_snd.own_recent(snd, t_now):      # that shot, not started again: game_sent)
                out.append(s)
                self.world_snd.game_sent(snd, t_now)
        for s in self.tgt.voices():                            # his "... depleted", kept from the host (TN+ coop6)
            if coop_voice.ON:
                self.voice.add(s - VOICE0, 'depleted')         # (one message at a time: coop_voice.py)
            else:
                self.own_snd.voice(s)
        self.voice.tick(self.suit(gid) if gid else 0)
        out += self.own_snd.packets()
        self.voices, self.voice_said = now, vs_now
        if time.time() - self.voices_t > 0.5:                 # twice a second, the voices playing: online the sounds
            self.voices_t = time.time()                        # go unreliable, an end lost is caught up this way
            out.append(b'A' + bytes([len(now)]) + b''.join(struct.pack('<BH', k, v[0]) for k, v in sorted(now.items())))
        if lend is not None and raw_now.get(lend[0], (None,))[0] != lend[1]:
            self.laser_end, self.voices_t = None, 0.0          # (his laser stopped, its voice ended: 'A' next update, a
                                                               # second packet should this one's 'E' be lost online)
        out = getattr(self, 'snd_carry', []) + out
        self.snd_carry = []
        if out:
            pk, self.snd_carry = snd_pack(g.read(SFX_VOLUME, 1)[0], out)
            self.s.sendto(pk, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))

    def voice_mine(self, sound):
        """a suit voice message (HOST_VOICE) the game raised for HIS suit: only "... depleted" can be (the game's fire
        0x28F0B4 tests the shooter against the player word, which holds his suit while TN+ coop's cave fires for him):
        a weapon of his of that kind is empty and he fired a moment ago. Not with TN+ coop6: its cave keeps his from
        the host (coop_target.py), so any the game plays is the host's"""
        m = sound - VOICE0
        if self.tgt.cave6():
            return False
        if not self.gid or m % 3 != 2 or not 2 <= m // 3 <= 14 or time.time() - self.fired_t > 3.0:
            return False
        try:
            p = self.suit(self.gid)
            return any(r[0] == m // 3 and struct.unpack_from('<H', r, 4)[0] == 0
                       for r in (self.g.read(p + SLOTS + SLOT_N * k, 6) for k in range(4)))
        except (OSError, struct.error):
            return False

    def own_steps(self, me):
        """his own footsteps in his window. The game plays footsteps for its player only (0x27E5B8 -> 0x248EBC, the
        suit's entity tested against the player word): the host's, unplaced, never the guest's suit's. His window
        gets them as the game makes the player's: the sound 1941 + 5 x the ground's kind + one of 4 at random, its
        volume 16 x the speed (units a second) + 0..9, not placed. The ground's kind: the one of the host's last
        footstep (same map), else 4. On voices 16-19 (the game has 16): an older window ignores them"""
        here = self.target_pos(self.gid) if self.gid else None
        t = time.time()
        if here and self.step_at and 0.25 <= t - self.step_at[1] < 1.0:   # (his speed over a quarter second)
            self.step_speed = math.dist(here[:2], self.step_at[0][:2]) / (t - self.step_at[1])
        if not here or not self.step_at or t - self.step_at[1] >= 0.25:
            self.step_at = (here, t) if here else None
        speed = self.step_speed
        out = []
        while self.step_due > 0:
            self.step_due -= 1
            if speed < STEP_SPEED:                             # (his feet moved standing: turning, firing; the game's
                continue                                       # footstep volume is 16 x speed: under 8, none heard)
            r = int.from_bytes(os.urandom(2), 'little')
            sound = STEP0 + 5 * self.step_ground + r % 4
            vol = max(1, min(127, int(16 * speed) + r // 4 % 10))
            out.append(b'S' + struct.pack('<BHBBBH3f', 16 + self.step_n % 4, sound, 0, 1, vol, 0, 0.0, 0.0, 0.0))
            self.step_n += 1
        return out

    def take(self, gid):
        g = self.g
        self.run.back()                                        # (the suit he had: its own pace, coop_run.py)
        if gid != self.gid:
            self.crouch.drop()                                 # (... and standing again, coop_crouch.py)
            self.task.drop()                                   # (... and his brain's stuck mark put back, coop_task.py)
        g.write(G_ON, b'\x00')
        if self.gid and self.gid != gid:
            try:
                self.fired_t = 0.0
                self.laser_off(self.gid)                       # (the suit he leaves: its sound would never be stopped)
                self.laser_t = 0.0                             # (and the next suit's 2059 not his: its AI fired it)
            except (OSError, struct.error):
                pass
        if gid != self.gid:
            coop_gun_flash.reset()                             # (his eyes of the last suit: not this one's, coop_gun_flash.py)
        self.gid = gid
        if gid:
            g.write(G_TIM, bytes(16)); g.write(G_CTRL, bytes(0x28)); g.write(G_ID, struct.pack('<H', gid))
            g.write(G_JUMP, b'\x00')                           # (a kick the last suit never took: not for this one)
            g.write(G_FIRE, b'\x00')                           # (nor a shot asked for the suit he had)
            g.write(G_ON, b'\x01')
            self.amax, self.state, self.taken_t = self.armour_max(gid), OK, time.time()
            self.pal_ok, self.pal_lvl, self.gck_lvl, self.pal_gck_lvl = None, None, None, None
            self.pending, self.jet_n, self.jet_air = [0, 0, 0], None, None
            self.jet_lit = self.jet_ignited = self.jet_snd = False
            self.jet_ground = self.jet_up = None
            self.jet_why = 'press'
            self.steps, self.feet, self.stance, self.at, self.walk = 0, None, None, None, 0
            print('guest: entity %d' % gid, flush=True)
            self.tag.put(gid, self.name, self.face)
        else:
            self.tag.restore()

    def lobby_step(self, in_mission):
        """his requests, the redraw the outfitting screen waits for, and the lobby state for his window (twice a
        second in the menus, every 3 s in a mission: there it only tells his window to hide the lobby)"""
        hs = getattr(self, 'host_state', None)               # (Outfit Complete went: no change of his from now on)
        self.lobby.launching = bool(hs) and not in_mission and hs.state == host_state.LAUNCH
        self.lobby.host_screen = getattr(hs, 'state', None) if hs else None   # (MENU / SAVES: no launch, launch_seen)
        msgs, self.lobby_msgs = self.lobby_msgs, []          # (taken first: a request that fails was tried again
        for m in msgs:                                       # every turn, for ever, and held the others back)
            try:
                r = self.lobby.request(m, in_mission) if isinstance(m, dict) else 'request dropped: not a table'
            except Exception as ex:
                r = 'request dropped (%s: %s)' % (type(ex).__name__, str(ex)[:80])
            if r:
                print('lobby:', r, flush=True)
                self.lobby_t = 0.0
        self.lobby.guest_name = self.name
        self.lobby.joined = bool(self.remote and self.joined)   # (the guard on Outfit Complete: an online guest only)
        self.lobby.versus = bool(self.versus)                   # (versus: no guard, his column means nothing there)
        self.lobby.tick(in_mission)
        # the mission begins (or ends): his window told at once. It heard it with the next state, every 3 s in a mission:
        # the outfitting screen stayed over his first view of the mission for 1.5 to 2.5 s
        if in_mission != self.lobby_in:
            self.lobby_in, self.lobby_t = in_mission, 0.0
        if time.time() - self.lobby_t >= (3.0 if in_mission else 0.5):
            self.lobby_t = time.time()
            self.s.sendto(self.lobby.packet(in_mission), ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))

    def hud(self):
        if time.time() - self.hud_t < 0.1:
            return
        self.hud_t = time.time()
        a = self.armour(self.gid) if self.gid else 0
        sel, wtype = 0, 0
        if self.gid:
            p = self.suit(self.gid)
            sel = self.g.read(p + SEL, 1)[0] & 3
            wtype = self.g.read(p + SLOTS + SLOT_N * sel, 1)[0]
        head = self.u16(self.master + 0x25 * self.gid + 0x1B) if self.gid else 0
        # then: his lock (entity, middle; 0 = none), his suit's and the host's positions (the name markers). Watching
        # the host with the host's marks hidden from the host's screen he gets (spec_marks): the host's lock instead
        spec_hid = self.state != OK and time.time() - self.spec_lock[0] < 0.5
        lk = self.lock if self.state == OK else (self.spec_lock[1] if spec_hid else 0)
        lt = self.target_pos(lk) if lk else None
        mine = self.target_pos(self.gid) if self.gid else None
        me = host_entity(self.g, self.pid_addr)
        host = tuple(self.i32(self.master + 0x25 * me + o) / 65536 for o in (0x0F, 0x13, 0x17))
        pk = b'GHD' + struct.pack('<BhhHBBH', self.state, max(0, a), self.amax, self.gid, sel, wtype, head) + \
            struct.pack('<H3f', lk if lt else 0, *(lt or (0, 0, 0))) + struct.pack('<3f', *(mine or (0, 0, 0))) + \
            struct.pack('<3f', *host) + self.squad_info(me) + struct.pack('<H', me) + self.hud_more()   # (me: the host's
        # entity, his name follows his drawn suit)
        mb, block, head = 0, b'', pk
        if self.gid and self.state == OK:
            try:
                block = self.map_block(me)                     # (an older guest window stops reading before it)
                pk += block
                mb = len(block)
            except (OSError, struct.error, IndexError) as ex:
                if not self.map_said:
                    self.map_said = True
                    print('guest: no map marks (%r)' % (ex,), flush=True)
            if self.lock:
                try:
                    pk += self.lock_info()
                except (OSError, struct.error):
                    pass
            try:
                pk += self.iff_block()                         # (at the very end: read from the end)
            except (OSError, struct.error, IndexError):
                pass
            if self.oeil:                                      # the height the game's target camera adds (0x275260)
                pk += struct.pack('<f', self.i32(self.oeil) / 65536 + 0.1875) + b'TCM'
        elif spec_hid:                                         # the host's lock and brackets, drawn by his window
            try:
                if lt:
                    pk += self.lock_info(lk, me)
                pk += self.iff_block(me, lk)
            except (OSError, struct.error, IndexError):
                pass
        whole = len(pk)
        if block:                                              # (online, over 1200 bytes it goes reliable: late; the
            self.gmk_seq = (getattr(self, 'gmk_seq', 0) + 1) & 63   # growing map goes to 'GMK', coop_map_split.py)
            pk, more = coop_map_split.split(head, block, pk[len(head) + len(block):], self.gmk_seq)
            for m in more:
                self.s.sendto(m, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))
            big = max([len(pk)] + [len(m) for m in more])
            if whole > self.ghd_max or (more and big > getattr(self, 'gmk_max', 0)):
                self.ghd_max, self.gmk_max = max(whole, self.ghd_max), max(big, getattr(self, 'gmk_max', 0))
                print('coop: %s HUD %d bytes (map block %d), sent as %d%s' % (
                    time.strftime('%H:%M:%S'), whole, mb, len(pk),
                    ' + %d GMK (%s)' % (len(more), ' '.join(str(len(m)) for m in more)) if more else ''), flush=True)
        elif len(pk) > self.ghd_max:
            self.ghd_max = len(pk)
            print('coop: HUD packet %d bytes (map block %d)' % (len(pk), mb), flush=True)
        self.s.sendto(pk, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))
        eq = self.equip.packet() if self.gid and self.state == OK else None
        if eq:                                                 # his drone and A.S.F. (guest_equipment.gd)
            self.s.sendto(eq, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))
        # the cockpit: every 2 s for 20 s after a teammate is taken (his window may still be starting), then every 15 s,
        # and at once when the host's palette is still again after a fade (pal_watch)
        self.pal_watch()
        now = time.time()
        self.ck_sample(now)                                    # (the host hurt: his screens for a cockpit without his damage)
        again = GCK_SLOW if now - self.hz_low_t < GCK_SLOW else 15.0   # (online, his link full: GCK_SLOW)
        if self.remote:                                           # (online: once more GCK_AGAIN s later)
            gap = GCK_AGAIN if now - self.taken_t < GCK_AGAIN + 1.0 else again
        else:
            gap = 2.0 if now - self.taken_t < 20.0 else again
        # no suit of his (destroyed: the 3 s of DOWN, flown out: EVAC, none left: SPECTATE): his window draws no panel
        # of its own and shows the host's view. The host's panels then (they were empty in DOWN and EVAC, 07/12/2026),
        # and what the host's screen has over its 3D (coop_spec_view.py)
        spec = self.state != OK
        pal_due = self.pal_resend_due(self.pal_moved(), now, getattr(self, 'pal_gck_t', -1e9),
                                      sum(self.pal_ok) if self.pal_ok is not None else None,
                                      getattr(self, 'pal_gck_lvl', None))
        if now - self.tpl_t > gap or pal_due or spec != self.gck_spec:
            if pal_due:
                self.pal_gck_t, self.pal_gck_lvl = now, sum(self.pal_ok)
            self.cockpit()                                     # (at once as he starts or stops watching the host)
        if spec:
            self.spec_panels()
            self.spec_view.step(self, struct.unpack('<I', self.g.read(BIG_MAP, 4))[0], ('127.0.0.1', REMOTE_VIEW if
                                self.remote else HUD_PORT), now - self.hz_low_t < GCK_SLOW)
        elif self.spec_view.key:
            self.spec_view.reset()
        if not spec:
            self.clock_tile(now)                               # (his clock live with his own suit: CLOCK_TILE)

    def indicator(self):
        """the armour indicator's picture (palette indices, 42 x 21) from the game's files; None: not there"""
        if self.ind is None:
            self.ind = False
            try:
                import numpy as np, lgres
                f = lgres.frames(lgres.load(os.path.join(self.data_dir, 'RESHLMHI.RES'))[IND_RES][2])[0]
                w, h, row = struct.unpack_from('<HHH', f, 8)
                if f[4] == 2 and len(f) >= 0x1C + row * (h - 1) + w:
                    self.ind = np.frombuffer(f[0x1C:0x1C + row * h].ljust(row * h, b'\0'), np.uint8).reshape(h, row)[:, :w]
            except Exception:
                pass
        return None if self.ind is False else self.ind

    def regions(self):
        """the cockpit's COMM, map and WEAPON panels and its compass strip (x0, y0, x1, y1), as the game has them now;
        those it does not show: where the usual cockpit has them"""
        rs = []
        for k in range(8):
            p = struct.unpack('<I', self.g.read(REGIONS + 4 * k, 4))[0]
            if 0x380000 <= p < 0x3A0000:
                rs.append(struct.unpack('<4h', self.g.read(p + 8, 8)))
        low = sorted(r for r in rs if r[1] > 200 and 40 < r[2] - r[0] < 120)
        top = [r for r in rs if r[1] < 30 and r[2] - r[0] > 200]
        home = [(x, y, x + 1, y + 1) for x, y in REG_HOME]
        return (low if len(low) == 3 else home[:3]) + [top[0] if top else home[3]]

    def box_now(self):
        """the small box over the map where the host's cockpit has it now (box_rect; coop_spec_view.py), its
        regions read again at most once a second"""
        now = time.time()
        t, box = getattr(self, 'box_seen', (-1e9, None))
        if box is None or now - t > 1.0:
            box = box_rect(self.regions())
            self.box_seen = (now, box)
        return box


    def host_around(self):
        """the host in his 360 view (AROUND_MODES), or out of it for less than AROUND_SETTLE s"""
        now = time.time()
        if any(self.g.read(PANELS + PANEL_N * k + PANEL_MODE, 1)[0] in AROUND_MODES for k in range(N_PANELS)):
            self.around_t = now
        return now - getattr(self, 'around_t', -1e9) < AROUND_SETTLE

    def cockpit(self):
        src = self.hud_src() if self.hud_src else None
        if not src:
            return
        import numpy as np
        spec = self.state != OK                                # (watching the host: his panels kept, PANEL_FAST)
        around = self.host_around()                            # (his 360 view: not for a suit of the guest's)
        # the host in his full view or on his map as the guest's suit goes or comes back: no cockpit on his screen
        # to take, and the guest's window kept the picture of the other kind (the host's panels under his own, or
        # his own panels' empty places) until the host came back to his cockpit. The last cockpit view then
        reg, kept = None, False
        away = src[2][3] > 300 or struct.unpack('<I', self.g.read(BIG_MAP, 4))[0] or (around and not spec)
        if src[2][2] >= 100 and away and spec != self.gck_spec and self.ck_src:
            (src, reg), kept = self.ck_src, True
        scr, alpha, (fx0, fy0, fw, fh), pal = src[:4]
        still = src[4] if len(src) > 4 else None
        if self.pal_ok is not None:
            pal = self.pal_ok                                  # (its pixels are the palette's numbers: the still one)
        elif time.time() - self.taken_t < PAL_LATE:
            return                                             # (none still yet: the host's game fading in)
        if fw < 100 or fh < 100:                               # the game's map or a menu: not the cockpit
            return
        if fh > 300:                                           # the host's full view (G): his, not the guest's, whose
            return                                             # window makes its own (coop_views.gd)
        if not kept and struct.unpack('<I', self.g.read(BIG_MAP, 4))[0]:
            return                                             # (his map in his HUD: BIG_MAP)
        if not kept and around and not spec:
            return                                             # (his 360 view: AROUND_MODES)
        # ... nor while the game writes a line for the host at the bottom of his cockpit (what a button does: a box
        # drawn in its green, 161 pixels across): it stayed on the guest's cockpit until the next picture
        line = np.cumsum(scr[360:400] == 0x84, axis=1)
        if (line[:, 120:] - line[:, :-120]).max() >= 120:
            return
        if not kept:
            reg = self.regions()
            if not around:                                     # (never his 360 view's, kept for a suit of the guest's)
                self.ck_src = (src, reg)
        self.tpl_t = time.time()
        scr, alpha = scr.copy(), alpha.copy()
        # the 3D window: only the cockpit's frame stays, pixel for pixel as on the host's screen (its rounded corners):
        # what is opaque there (and has not changed for a second, when the bridge knows) and joined to the window's
        # edge. The rest is the host's own, drawn in the 3D (crosshair, armour indicator, target box): left out
        win = alpha[fy0:fy0 + fh, fx0:fx0 + fw]
        opaque = still if still is not None and still.shape == win.shape else win == 255
        edge = np.zeros_like(opaque)
        edge[0], edge[-1], edge[:, 0], edge[:, -1] = opaque[0], opaque[-1], opaque[:, 0], opaque[:, -1]
        while True:
            g = edge.copy()
            g[1:] |= edge[:-1]; g[:-1] |= edge[1:]
            g[:, 1:] |= g[:, :-1].copy(); g[:, :-1] |= g[:, 1:].copy()
            g &= opaque
            if (g == edge).all():
                break
            edge = g
        # ... but not the cracks the game draws across the host's visor once he is hurt (they join the frame): the
        # frame as it was last seen while he was whole, when there is one
        pix = scr[fy0:fy0 + fh, fx0:fx0 + fw]
        me = host_entity(self.g, self.pid_addr)
        cur, mx = self.health(me)
        host_whole = cur >= mx and self.armour(me) >= self.armour_max(me)
        if host_whole:
            self.frames[(fx0, fy0, fw, fh)] = (edge.copy(), pix.copy())
        elif (fx0, fy0, fw, fh) in self.frames:
            edge, whole = self.frames[(fx0, fy0, fw, fh)]
            pix[edge] = whole[edge]
        win[:] = np.where(edge, 255, 0)
        ck_key = (fx0, fy0, fw, fh, tuple(tuple(int(v) for v in r[:4]) for r in reg))
        if CLEAN_COCKPIT and not spec:                         # (his own suit: not the host's damage, CLEAN_COCKPIT)
            if host_whole:
                if ck_key not in self.ck_clean and len(self.ck_clean) >= 8:
                    self.ck_clean.clear()                          # (a few cockpit layouts at most: never a growing pile)
                    self.ck_live.clear()
                if CK_LIVE and ck_key in self.ck_clean:            # (his readouts: what moved since the last whole one)
                    moved = self.ck_outside(scr != self.ck_clean[ck_key][0], reg, fx0, fy0, fw, fh)
                    if 0 < moved.sum() <= CK_LIVE_MAX:
                        self.ck_live[ck_key] = self.ck_live[ck_key] | moved if ck_key in self.ck_live else moved
                self.ck_clean[ck_key] = (scr.copy(), alpha.copy())
                self.ck_samples = []
            elif ck_key in self.ck_clean:
                live = self.ck_majority(scr) if CK_LIVE and ck_key in self.ck_live and self.ck_votes(scr) else None
                scr, alpha = (a.copy() for a in self.ck_clean[ck_key])
                if live is not None:                           # (his clock, heat, lights: live, CK_LIVE)
                    keep = self.ck_outside(self.ck_grow(self.ck_live[ck_key]), reg, fx0, fy0, fw, fh)
                    scr[keep] = live[keep]
                if not getattr(self, 'ck_said', False):
                    self.ck_said = True
                    print("coop: %s the host is hurt: the guest's cockpit from the last one taken while he was whole" % (
                        time.strftime('%H:%M:%S')), flush=True)
            else:                                              # (the 3D window's frame: as above)
                m = self.ck_majority(scr)
                m[fy0:fy0 + fh, fx0:fx0 + fw] = scr[fy0:fy0 + fh, fx0:fx0 + fw]
                scr = m
        # where the game draws the host's armour indicator: its dark outline, whole, in the window
        ind = self.indicator()
        if ind is not None and ind.shape[0] <= fh and ind.shape[1] <= fw:
            h, w = ind.shape
            dark = scr[fy0:fy0 + fh, fx0:fx0 + fw] == IND_EDGE
            ok = np.ones((fh - h + 1, fw - w + 1), bool)
            for y, x in zip(*np.nonzero(ind == IND_EDGE)):
                ok &= dark[y:y + fh - h + 1, x:x + fw - w + 1]
                if not ok.any():
                    break
            at = np.argwhere(ok)
            if len(at) == 1:
                self.ind_at = (fx0 + int(at[0][1]), fy0 + int(at[0][0]))
        for (x0, y0, x1, y1), c, a in self.clear_boxes(reg):
            if not spec:
                scr[y0:y1, x0:x1] = c
                alpha[y0:y1, x0:x1] = a
        if not spec:
            scr[BAR_ROWS[0]:BAR_ROWS[1], BAR_LEDS] = 0
        raw = np.dstack([scr, alpha]).tobytes() + b'RGN' + b''.join(struct.pack('<2h', *r[:2]) for r in reg)
        head = b'GCK' + struct.pack('<4h', fx0, fy0, fw, fh) + pal

        def send(raw=raw, head=head, lvl=sum(pal)):
            pk = head + zlib.compress(raw, 6)
            print('coop: %s cockpit picture %d bytes%s' % (time.strftime('%H:%M:%S'), len(pk),
                  '' if len(pk) < 60000 else ', too big: not sent'), flush=True)
            if len(pk) < 60000:
                self.s.sendto(pk, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))
                self.gck_lvl = lvl
                # his clock's tile again after this picture, as soon as clock_tile looks: sent after it (the same
                # reliable way, in order). Reset when the picture was made, a tile could go before it (GCK_THREAD
                # squeezes it meanwhile) and the picture's older time stayed up to a second
                self.clk_last, self.clk_t = None, 0.0
        if GCK_THREAD:                                         # (its 256 KB squeezed off the bridge's loop: GCK_THREAD)
            threading.Thread(target=send, daemon=True).start()
        else:
            send()
        if spec != self.gck_spec:                              # (sent or too big: not tried again each HUD tick; the
            self.gck_spec, self.gpn_last = spec, {}            # host's panels then come with 'GPN' alone)

    def ck_sample(self, now):
        """each HUD tick: while the host is hurt and the guest has a suit, the host's screen every CK_SAMPLE_GAP s
        (the last three, for ck_majority)"""
        if not CLEAN_COCKPIT or self.state != OK or now - self.ck_sample_t < CK_SAMPLE_GAP or not self.hud_src:
            return
        self.ck_sample_t = now
        try:
            me = host_entity(self.g, self.pid_addr)
            cur, mx = self.health(me)
            if cur >= mx and self.armour(me) >= self.armour_max(me):
                self.ck_samples = []
                if CK_LIVE and now - getattr(self, 'ck_whole_t', 0.0) >= CK_LIVE_GAP:
                    self.ck_whole_t = now
                    self.ck_learn()                        # (in the try: the game gone, OSError)
                return
            if self.host_around():
                self.ck_samples = []                       # (his 360 view: no vote of it, AROUND_MODES)
                return
        except (OSError, struct.error):
            return
        src = self.hud_src()
        if src and src[0].shape == (400, 320):
            self.ck_samples = (self.ck_samples + [src[0].copy()])[-3:]

    def ck_votes(self, scr):
        """three of the host's screens to vote with (ck_majority): just after he got hurt there are fewer, and scr as it
        is would carry his hit's effect into the live parts (his clock's tile, about 0.5 s)"""
        return sum(1 for a in self.ck_samples if a.shape == scr.shape) >= 3

    def ck_majority(self, scr):
        """scr with each pixel as at least two of the host's last three screens have it (where none agree: scr's)"""
        import numpy as np
        s = [a for a in self.ck_samples if a.shape == scr.shape]
        if len(s) < 3:
            return scr
        a, b, c = s[-3:]
        out = scr.copy()
        ab, ac, bc = a == b, a == c, b == c
        out[bc] = b[bc]
        out[ac] = a[ac]
        out[ab] = a[ab]
        return out

    def ck_learn(self):
        """the host whole, every CK_LIVE_GAP s: what moved on his screen since the last such look at that cockpit,
        added to ck_live (his clock learnt in a few seconds, not only between two cockpit pictures 2 to 15 s apart:
        hurt before the second one, the clock stayed frozen)"""
        import numpy as np
        src = self.hud_src()
        if not src or src[0].shape != (400, 320):
            return
        scr, (fx0, fy0, fw, fh) = src[0], src[2]
        if fw < 100 or fh < 100 or fh > 300 or struct.unpack('<I', self.g.read(BIG_MAP, 4))[0] or self.host_around():
            return                                             # (not the cockpit: as cockpit(); his 360 view)
        line = np.cumsum(scr[360:400] == 0x84, axis=1)
        if (line[:, 120:] - line[:, :-120]).max() >= 120:
            return                                             # (a button's line at the bottom: as cockpit())
        reg = self.regions()
        key = (fx0, fy0, fw, fh, tuple(tuple(int(v) for v in r[:4]) for r in reg))
        seen = self.__dict__.setdefault('ck_whole', {})
        if key in seen:
            moved = self.ck_outside(scr != seen[key], reg, fx0, fy0, fw, fh)
            if 0 < moved.sum() <= CK_LIVE_MAX:
                if key not in self.ck_live and len(self.ck_live) >= 8:
                    self.ck_live.clear()                       # (a few cockpit layouts at most, as ck_clean)
                self.ck_live[key] = self.ck_live[key] | moved if key in self.ck_live else moved
        elif len(seen) >= 8:
            seen.clear()
        seen[key] = scr.copy()

    @staticmethod
    def ck_outside(mask, reg, fx0, fy0, fw, fh):
        """mask (400 x 320, bool) without the 3D window, CLEAR's boxes and the bars' rows (what the guest's window or
        the frame's own handling draws there)"""
        m = mask.copy()
        m[max(0, fy0):fy0 + fh, max(0, fx0):fx0 + fw] = False
        for (x0, y0, x1, y1), _, _ in Guest.clear_boxes(reg):
            m[y0:y1, x0:x1] = False
        m[BAR_ROWS[0]:BAR_ROWS[1]] = False
        return m

    @staticmethod
    def ck_grow(mask):
        """mask grown CK_LIVE_GROW pixels: (left, right, up and down)"""
        left, right, ud = CK_LIVE_GROW
        g = mask.copy()
        for d in range(1, left + 1):
            g[:, :-d] |= mask[:, d:]
        for d in range(1, right + 1):
            g[:, d:] |= mask[:, :-d]
        h = g.copy()
        for d in range(1, ud + 1):
            h[:-d] |= g[d:]
            h[d:] |= g[:-d]
        return h

    @staticmethod
    def clear_boxes(reg):
        """CLEAR's boxes where the cockpit has its panels now (reg: regions()): [((x0, y0, x1, y1), colour, alpha)]"""
        moves = [(reg[k][0] - REG_HOME[k][0], reg[k][1] - REG_HOME[k][1]) for k in range(4)]
        out = []
        for i, ((x0, y0, x1, y1), c, a) in enumerate(CLEAR):
            dx, dy = moves[i] if i < 4 else (0, 0)          # (CLEAR: COMM, WEAPON, map, compass, rear view)
            if i in (1, 2):
                dx, dy = moves[3 - i]
            if i == 4:                                       # (the box: where this cockpit has it, box_rect)
                (x0, y0, x1, y1), dx, dy = box_rect(reg), 0, 0
            out.append(((max(0, x0 + dx), max(0, y0 + dy), min(320, x1 + dx), min(400, y1 + dy)), c, a))
        return out

    @staticmethod
    def spec_boxes(reg, fx0, fy0, fw, fh):
        """watching the host: his cockpit outside its 3D window in tiles, and what CLEAR empties within it"""
        boxes = []
        for x0, y0, x1, y1 in ((0, 0, 320, fy0), (0, fy0 + fh, 320, 400), (0, fy0, fx0, fy0 + fh), (fx0 + fw, fy0, 320, fy0 + fh)):
            for y in range(max(0, y0), min(400, y1), PANEL_TILE):
                for x in range(max(0, x0), min(320, x1), PANEL_TILE):
                    boxes.append((x, y, min(x + PANEL_TILE, x1), min(y + PANEL_TILE, y1)))
        for (x0, y0, x1, y1), _, _ in Guest.clear_boxes(reg):
            if x0 < fx0 + fw and x1 > fx0 and y0 < fy0 + fh and y1 > fy0:
                boxes.append((x0, y0, x1, y1))
        return boxes

    @staticmethod
    def panel_clock(b, radar):
        """which clock a tile of his cockpit is sent on (spec_panels): 0 every PANEL_FAST s, the top (compass, bars)
        and the radar (the map panel, radar: x0, y0, x1, y1; it lagged half a second behind his turns), else 1"""
        x0, y0, x1, y1 = b
        if y1 <= PANEL_TOP:
            return 0
        rx0, ry0, rx1, ry1 = radar
        return 0 if x0 < rx1 and rx0 < x1 and y0 < ry1 and ry0 < y1 else 1

    def spec_panels(self):
        """watching the host: his cockpit live, each part as it changes (see PANEL_FAST)"""
        src = self.hud_src() if self.hud_src else None
        if not src:
            return
        scr, _, (fx0, fy0, fw, fh), _ = src[:4]
        if fw < 100 or fh < 100 or fh > 300 or struct.unpack('<I', self.g.read(BIG_MAP, 4))[0]:
            return                                             # (not the cockpit: as cockpit())
        now = time.time()
        full = now - self.hz_low_t < GCK_SLOW                  # (online, his link full)
        heads, data = [], []
        # the top and the rest each as one picture: all their tiles that changed go together. Each tile on its own
        # clock, the compass came out of two moments while the host turned ("WW ... EE", 07/12/2026)
        due = [now - self.gpn_t[k] >= gap for k, gap in enumerate((PANEL_FAST, PANEL_FULL if full else PANEL_SLOW))]
        reg = self.regions()
        radar = self.clear_boxes(reg)[2][0]                    # (the map panel's box where this cockpit has it)
        for b in self.spec_boxes(reg, fx0, fy0, fw, fh):
            x0, y0, x1, y1 = b
            if x1 <= x0 or y1 <= y0:
                continue
            px = scr[y0:y1, x0:x1].tobytes()
            last = self.gpn_last.get(b)
            k = self.panel_clock(b, radar)
            if last is not None and (last == px or not due[k]):
                continue
            if len(heads) == 255:
                break                                          # (the rest with the next one)
            self.gpn_last[b] = px
            heads.append(struct.pack('<4h', x0, y0, x1 - x0, y1 - y0))
            data.append(px)
            self.gpn_t[k] = now
        if heads:
            pk = b'GPN' + bytes([len(heads)]) + b''.join(heads) + zlib.compress(b''.join(data), 6)
            self.s.sendto(pk, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))
            if not self.gpn_said:
                self.gpn_said = True
                print('coop: %s the host\'s panels for his window, live (%d bytes)' % (time.strftime('%H:%M:%S'), len(pk)),
                      flush=True)

    def clock_box(self, key, reg):
        """the clock's box (x0, y0, x1, y1) on that cockpit: the biggest piece of the live part learnt (ck_live) within
        CLOCK_AREA, grown as cockpit() grows it, clear of the 3D window and of CLEAR's boxes; None: nothing learnt there"""
        import numpy as np
        m = self.ck_live.get(key)
        if m is None:
            return None
        n = int(m.sum())
        if self.clk_box is not None and self.clk_box[:2] == (key, n):
            return self.clk_box[2]
        fx0, fy0, fw, fh = key[:4]
        ax0, ay0, ax1, ay1 = CLOCK_AREA
        live = self.ck_outside(m, reg, fx0, fy0, fw, fh)[ay0:ay1, ax0:ax1]
        grown = self.ck_outside(self.ck_grow(m), reg, fx0, fy0, fw, fh)[ay0:ay1, ax0:ax1]
        box = None
        if live.any():
            h, w = grown.shape                                 # (its pieces, 4-joined: the grown part joins the digits)
            lab = np.zeros((h, w), np.int32)
            best, best_n, k = 0, 0, 0
            for y, x in zip(*np.nonzero(grown)):
                if lab[y, x]:
                    continue
                k += 1
                lab[y, x], todo, cnt = k, [(y, x)], 0
                while todo:
                    cy, cx = todo.pop()
                    cnt += bool(live[cy, cx])
                    for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                        if 0 <= ny < h and 0 <= nx < w and grown[ny, nx] and not lab[ny, nx]:
                            lab[ny, nx] = k
                            todo.append((ny, nx))
                if cnt > best_n:
                    best, best_n = k, cnt
            bad = [(fx0, fy0, fx0 + fw, fy0 + fh)] + [q for q, _, _ in self.clear_boxes(reg)]
            for part in (lab == best, (lab == best) & live):   # (grown; else its live pixels alone)
                ys, xs = np.nonzero(part)
                if not len(ys):
                    continue
                b = (ax0 + int(xs.min()), ay0 + int(ys.min()), ax0 + int(xs.max()) + 1, ay0 + int(ys.max()) + 1)
                if not any(b[0] < q[2] and q[0] < b[2] and b[1] < q[3] and q[1] < b[3] for q in bad):
                    box = b
                    break
        self.clk_box = (key, n, box)
        return box

    def clock_tile(self, now):
        """with a suit of his: the host's clock as a 'GPN' tile when it changed (CLOCK_TILE)"""
        if not CLOCK_TILE or not CK_LIVE or self.state != OK or now - self.clk_t < CLOCK_CHECK or not self.hud_src:
            return
        self.clk_t = now
        src = self.hud_src()
        if not src or src[0].shape != (400, 320):
            return
        scr, (fx0, fy0, fw, fh) = src[0], src[2]
        try:
            if fw < 100 or fh < 100 or fh > 300 or self.host_around():
                return                                         # (not the cockpit: as cockpit(); his full view, G: no
                                                               # clock on his screen, the guest's tile holds; his 360
                                                               # view, AROUND_MODES: another cockpit, the tile holds)
            reg = self.regions()
            key = (fx0, fy0, fw, fh, tuple(tuple(int(v) for v in r[:4]) for r in reg))
            box = self.clock_box(key, reg)                     # (his map in his HUD, BIG_MAP: over the 3D window only;
                                                               # its frame as the cockpit's, the clock still read there;
                                                               # another frame: no box learnt for it, nothing)
            if box is None:
                return
            x0, y0, x1, y1 = box
            me = host_entity(self.g, self.pid_addr)
            cur, mx = self.health(me)
            whole = cur >= mx and self.armour(me) >= self.armour_max(me)
        except (OSError, struct.error):
            return
        if whole or not CLEAN_COCKPIT:
            px = scr[y0:y1, x0:x1]
        else:                                                  # (his damage: as cockpit() with the clean copy)
            if not self.ck_votes(scr):
                return                                         # (fewer than three screens yet: nothing, his last tile
                                                               # stays; never the host's hit on it)
            live = self.ck_majority(scr)[y0:y1, x0:x1]
            if key in self.ck_clean:
                px = self.ck_clean[key][0][y0:y1, x0:x1].copy()
                keep = self.ck_grow(self.ck_live[key])[y0:y1, x0:x1]
                px[keep] = live[keep]
            else:
                px = live
        raw = px.tobytes()
        if self.clk_last == (box, raw):
            return
        self.clk_last = (box, raw)
        pk = b'GPC' + bytes([1]) + struct.pack('<4h', x0, y0, x1 - x0, y1 - y0) + zlib.compress(raw, 6)
        self.s.sendto(pk, ('127.0.0.1', REMOTE_VIEW if self.remote else HUD_PORT))
        if not getattr(self, 'clk_said', False):
            self.clk_said = True
            print("coop: %s the host's clock for his cockpit, live (%d, %d, %d x %d: %d bytes)" % (
                time.strftime('%H:%M:%S'), x0, y0, x1 - x0, y1 - y0, len(pk)), flush=True)

    def pal_watch(self):
        """the host's palette in the bridge's last picture: still once its brightness has not moved for PAL_STILL s"""
        src = self.hud_src() if self.hud_src else None
        if not src or len(src) < 4 or len(src[3]) != 768:
            return
        lvl, now = sum(src[3]), time.time()
        if self.pal_lvl is None or abs(lvl - self.pal_lvl) > PAL_MOVE * max(lvl, self.pal_lvl, 1):
            self.pal_lvl, self.pal_t = lvl, now
        elif now - self.pal_t >= PAL_STILL and lvl >= PAL_DARK:
            if self.pal_ok is None or abs(lvl - sum(self.pal_ok)) > PAL_RESEND * lvl:
                print('coop: %s cockpit palette still (%d)' % (time.strftime('%H:%M:%S'), lvl), flush=True)
            self.pal_ok = src[3]                               # (a few of its colours turn: the same brightness)

    @staticmethod
    def pal_resend_due(moved, now, last_t, lvl=None, last_lvl=None):
        """a cockpit picture for a moved palette (pal_moved) now. The same still palette as the last one sent for it
        (lvl, last_lvl: their sums; that picture did not take: too big, not sent): at most one every PAL_GCK_GAP s.
        Another still palette (a short fade: dark and still, then bright again): at once"""
        if not moved:
            return False
        if lvl is not None and (last_lvl is None or abs(lvl - last_lvl) > PAL_RESEND * max(lvl, 1)):
            return True
        return now - last_t >= PAL_GCK_GAP

    def pal_moved(self):
        """a still palette other than the one his cockpit was last sent in: the host's screen is back (or another)"""
        return self.pal_ok is not None and self.gck_lvl is not None and \
            abs(sum(self.pal_ok) - self.gck_lvl) > PAL_RESEND * max(self.gck_lvl, 1)

    def step(self, body, joints, arts=(), cam=None, seen=None, alarm=0, clock=None):
        # cam: the bridge's main view (x, y, z, heading, pitch): the spectator's; seen: the entity it is seen from (the
        # host, or his drone); alarm: the mission's alarm byte; clock: the game's clock when body was read. The views
        # end as the host's: the entity whose body the view hides, then the alarm (the type-57 lamps); then the stamp
        g, M = self.g, self.master
        self.walking = False
        host_state.tick(self)                                  # where the host's game is, for his window (host_state.py)
        coop_music.tick(self)                                  # the game's music, for his window (coop_music.py)
        coop_build.tick(self)                                  # an older TN+ coop build said to both windows (coop_build.py)
        if not self.ready:
            self.ready = g.read(CAVE, 4) != bytes(4)
            if self.ready:
                print('coop : code in place', flush=True)
            elif not self.ready_said and time.time() - self.ready_t > CAVE_WAIT:
                self.ready_said = True
                print('coop : NOT in place after %d s (start the game with TN+ Coop, %s)' % (CAVE_WAIT, 'French game: TN+ coop9.1 or later'
                      if game_addr.french() else 'English game'), flush=True)
            if not self.ready:
                return
        me = host_entity(self.g, self.pid_addr)
        self.host_marker(g.read(M + me * 0x25, 2) == b'\x01\x01')
        if g.read(M + me * 0x25, 2) != b'\x01\x01':          # not in a mission
            if self.gid:
                self.take(0)
            self.squad, self.state = [], OK
            self.read_input(False)                             # no stale look / F8 at the next mission start
            self.lobby_step(False)
            return
        if not self.joined:                                    # online, nobody joined (or he left): the squad stays the
            if self.gid:                                       # game's (a teammate held for "Player 2" stood still)
                self.take(0)
                self.state = OK
            self.read_input(False)
            return
        if self.state == OK and not self.alive(self.gid):
            if self.gid:                                       # his suit is destroyed: a few seconds, then the next one
                ev, was = self.evac(self.gid), self.gid
                self.take(0)
                self.down_gid = was
                self.state, self.down_t = (EVAC, time.time() + EVAC_WAIT - 3.0) if ev else (DOWN, time.time())
                print('guest: %s %s (entity %d)' % (time.strftime('%H:%M:%S'), 'suit in EVAC MODE: the game flies it out'
                                                     if ev else 'suit destroyed', was), flush=True)
            else:
                self.take(self.pick(me))
                if not self.gid:                               # no teammate yet: the host's view, try again
                    self.state, self.down_t = SPECTATE, time.time() - 3.0
        if self.state == DOWN and self.down_gid and self.evac(self.down_gid):
            self.state, self.down_t = EVAC, time.time() + EVAC_WAIT - 3.0   # (his armour gave out first: then the game
            print('guest: %s suit in EVAC MODE: the game flies it out (entity %d)' % (   # flew it out)
                time.strftime('%H:%M:%S'), self.down_gid), flush=True)
            self.down_gid = 0
        if self.state != OK and time.time() - self.down_t > 3.0:
            gid = self.pick(me)
            if gid:
                self.take(gid)
            else:
                self.state = SPECTATE                          # no teammate left: the host's view
        if self.next and self.state == OK:
            self.next = False
            gid = self.pick(me, self.gid)
            if gid and gid != self.gid:
                self.take(gid)
        self.next = False
        if self.want:                                          # 'T': the squadmate he named (his COMM panel's right click)
            e, self.want = self.want, 0
            if self.state == OK and not self.versus and e != self.gid and e in self.squad_now(me):
                print('guest: takes the squadmate he named', e, flush=True)
                self.take(e)
        self.hud()
        try:
            self.sounds(me)
        except (OSError, struct.error):
            pass
        self.tag.retry()
        self.lobby_step(True)
        if self.versus and self.state == OK:
            self.versus_hits(me)
        elif self.state == OK:
            self.unit_hits.tick()                              # his shots on the unit he aims at (coop_unit_hits.py)
        turn = self.read_input(self.state == OK)
        self.equip.tick(self.state == OK)
        self.task.tick(self.state == OK)                       # his specialist's task (coop_task.py)
        if self.state != OK:                                   # the guest watches through the host's eyes
            x, t = self.host_look_down
            if time.time() - t < 0.5 or x:                     # (his look past the game's limit: 'HLDN', look_down.gd;
                self.relay(b'HLDN' + struct.pack('<f', x if time.time() - t < 0.5 else 0.0))   # 0 once it stops)
                if time.time() - t >= 0.5:
                    self.host_look_down = (0.0, 0.0)
            self.send(struct.pack('<6f2i', *(cam or self.host_cam(me)), self.fov_now(), len(body), me) +
                      b''.join(body) + struct.pack('<i', len(joints)) + b''.join(joints) +
                      struct.pack('<i', len(arts)) + b''.join(arts) + struct.pack('<2i', seen or me, 1 if alarm else 0) +
                      self.stamp(clock, False))
            return
        eg = M + self.gid * 0x25
        try:
            self.zones.tick()                                  # the mission's zones see his suit (coop_zones.py)
        except (OSError, struct.error):
            pass
        self.bound_tick()
        k = lambda sc: 1 if sc in self.keys else 0
        fwd, side, fire = (k(0x11) or 0.5 * k(STOP_KEY)) - k(0x1F), k(0x20) - k(0x1E), self.fire   # (STOP_KEY: see STOP_ON)
        p = None if self.remote else pad()        # online: the guest's own window only
        if p:                                                  # gamepad
            fwd = max(-1.0, min(1.0, fwd + axis(p.ly)))
            side = max(-1.0, min(1.0, side + axis(p.lx)))
            turn += axis(p.rx) * 600
            self.pitch = max(-0.9, min(0.9, self.pitch + axis(p.ry) * 0.03))
            fire = fire or p.rt > 64
        pad_jets = False
        if self.remote and self.rpad and time.time() - self.rpad_t < 0.3:   # online gamepad, same as the local one
            lx, ly, rx, ry, pf, pj = self.rpad
            fwd = max(-1.0, min(1.0, fwd + ly))
            side = max(-1.0, min(1.0, side + lx))
            turn += rx * 600
            self.pitch = max(-0.9, min(0.9, self.pitch + ry * 0.03))
            fire = fire or pf
            pad_jets = pj
        self.crouch.tick(bool(fwd or side))                    # (he walks: up, coop_crouch.py)
        self.walking = bool(fwd or side)                       # (coop_perf.py: walking or standing)
        gd = self.heading_guard()                              # (his last turn: kept by the game? heading_guard.py)
        if gd.vals:
            gd.step(gd.addr == eg + 0x1B)
        if turn:
            gd.turn(eg + 0x1B, int(turn))
        c = bytearray(0x28)
        struct.pack_into('<ii', c, 0, int(fwd * 0x10000), int(side * 0x10000))
        g.write(G_CTRL, bytes(c))
        self.push(0x39 in self.keys or bool(p and p.lt > 64) or pad_jets)   # Space / left trigger
        c0 = self.clock() if EYE_LOG or (EYE_FRESH and clock is not None) else -1
        gx, gy, gz = (self.i32(eg + o) / 65536 for o in (0x0F, 0x13, 0x17))
        gh = self.u16(eg + 0x1B) / 65536 * 2 * math.pi
        # aim: 30 units along the guest's view, or his locked target; held = a request every frame (the weapon's
        # reload sets the pace)
        eye = (gx, gy, self.game_eye(self.gid)[2])         # (the game's eye is up to 0.04 ahead: left out)
        c1 = self.clock() if c0 >= 0 else -2
        view = (math.cos(gh) * math.cos(self.pitch), math.sin(gh) * math.cos(self.pitch), math.sin(self.pitch))
        coop_gun_flash.note(eye, gh, self.pitch)               # (his eye of each turn: his gun's piece, coop_gun_flash.py)
        if coop_shot_log.PATH:                                 # (tests: TN_COOP_SHOTLOG, coop_shot_log.py)
            coop_shot_log.views(cam or self.host_cam(me), (*eye, gh, self.pitch))
            coop_shot_log.tick(self, me)
        if self.lock_req:
            # (the game's click, 0x269F28 -> 0x262D4C: the unit under it becomes the target, locked or not; nothing
            # under it: the target is dropped)
            self.lock_req = False
            was = self.lock
            self.lock = self.pick_target(me, eye, view, self.lock_seen)
            if was and not self.lock:
                print('guest: lock cleared (%d: nothing under his crosshair)' % was, flush=True)
            self.lock_seen = []
        if self.lock_step:                                     # the game's next / previous target keys (T, Y): the
            seen = [i for _, i in self.in_view(me, eye, view)]   # next one to the right / left of his target, round
            if seen:
                k = seen.index(self.lock) if self.lock in seen else (-1 if self.lock_step > 0 else 0)
                self.lock = seen[(k + self.lock_step) % len(seen)]
                print('guest: lock', self.lock, '(next)' if self.lock_step > 0 else '(previous)', flush=True)
            self.lock_step = 0
        aim, tent, box = None, 0, ''
        if self.lock:
            t = self.target_pos(self.lock)
            if t is None:
                print('guest: lock lost (%d: gone)' % self.lock, flush=True)
                self.lock = 0                                  # (destroyed: the game's callback clears its target too)
            else:
                side, up = self.off_aim(eye, view, t)
                if side < LOCK_KEEP and up < LOCK_KEEP_V:
                    # (and the unit itself, for the game, while his crosshair is on its box: coop_target.py, BOX_X)
                    box = self.on_box(self.lock, eye, view, t)
                    aim, tent = t, self.lock if box else 0
                elif (side > LOCK_PICK or up > LOCK_PICK_V) and math.dist(t[:2], eye[:2]) > self.sensor():
                    print('guest: lock lost (%d: off his view, out of his sensor range)' % self.lock, flush=True)
                    self.lock = 0                              # (the game's rule: off its screen and out of range)
        self.test_ctl()
        if aim is None and fire and self.aim_on:               # what his crosshair is on: in his own picture (his window's
            s = self.suit(self.gid)                            # pick, coop_aim.from_pick), else cast here (coop_aim.py)
            wt = g.read(s + SLOTS + SLOT_N * (g.read(s + SEL, 1)[0] & 3), 1)[0]
            reach = self.u16(W_RANGE + W_N * wt)
            got = None
            if self.pick_on and self.gpick and time.time() - self.gpick[0] < PICK_FRESH:
                got = self.aimer.from_pick(self.gpick[1], eye, view, reach, (self.gid,), time.time())
            aim, what = got or self.aimer.point(eye, view, reach, (self.gid,), time.time())
        elif aim is not None:
            what = 'lock %d' % self.lock
        else:
            what = 'view 30'
        if aim is None:
            aim = tuple(e + v * 30 for e, v in zip(eye, view))
        game_tgt = self.tgt.aim(tent, self.versus)             # his lock as the target of his shot (TN+ coop6)
        if fire:
            self.unit_hits.aimed(what, game_tgt)               # (the game hits a target it has itself)
        if fire and AIM_LOG:
            print('aim: %.3f eye %.3f %.3f %.3f view %.4f %.4f %.4f aim %.3f %.3f %.3f -> %s at %.2f%s%s' % (
                time.time(), *eye, *view, *aim, what, math.dist(eye, aim), ' (the game\'s target)' if game_tgt else '',
                ' [his crosshair: %s]' % (box or 'off its box') if what.startswith('lock') else ''), flush=True)
        g.write(G_TGT, struct.pack('<3i', *(int(v * 65536) for v in aim)))
        if fire:
            g.write(G_FIRE, b'\x01')
        self.laser_off(self.gid, bool(fire))
        # the host's suit: the game never poses it in the cockpit view, its joints there are stale (they folded it
        # out of sight): left out; the learnt walk / rest pose instead, else the viewer's default pose
        joints = [j for j in joints if struct.unpack_from('<i', j)[0] != me]
        if self.anim:
            now = time.time()
            top = lambda j: max(struct.unpack_from('<48f', j, 8)[1::3])   # record: index, foot height, 48 floats
            hmax = max(map(top, joints)) if joints else 0
            up = {struct.unpack_from('<i', j)[0]: struct.unpack_from('<48f', j, 8) for j in joints if top(j) > 0.8 * hmax}
            where = lambda i: (self.i32(M + 0x25 * i + 0x0F) / 65536, self.i32(M + 0x25 * i + 0x13) / 65536,
                               self.u16(M + 0x25 * i + 0x1B) / 65536 * 2 * math.pi)
            self.anim.learn(up, where, now)
            pose = self.anim.host(*where(me), now)
            if pose:
                # after the index: the height of the feet in the world (the game's entity height minus its 0.12)
                joints = joints + [struct.pack('<if', me, self.i32(M + 0x25 * me + 0x17) / 65536 - 0.12) + pose]
        dv = self.equip.camera((*eye, gh, self.pitch))         # his view through his drone: from it, the drone hidden
        fresh = EYE_FRESH and clock is not None and c0 == c1 == clock & 0xFFFFFFFF   # (his place read after the table's,
        ceye = eye if fresh else self.picture_eye(body, eye, gz) if STAMP_ON else eye   # in the same step of the game)
        if EYE_LOG:                                            # (test only: TN_JITTER_EYE)
            bz = [struct.unpack_from('<3f', r, 16) for r in body if r[:4] == struct.pack('<i', self.gid)]
            EYE_LOG.write('E %.6f %d %d %d %.5f %.5f %.5f %s %.5f %.5f %.5f %s %.5f %.5f\n' % (
                time.perf_counter(), clock if clock is not None else -1, c0, c1, gx, gy, gz,
                '%.5f %.5f %.5f' % getattr(self, 'eye_dbg', (0.0, 0.0, 0.0)), self.eyes.get(self.gid, (0, 0, -1))[2],
                eye[2], ceye[2], '%.5f %.5f %.5f' % bz[0] if bz else '0 0 0', ceye[0], ceye[1]))
            self.eye_dbg = (0.0, 0.0, 0.0)
        view = (struct.pack('<6f2i', *(dv[:5] if dv else (*ceye, gh, self.pitch)), (self.fov_rest or self.fov_now)(), len(body), self.gid) +
                b''.join(body) + struct.pack('<i', len(joints)) + b''.join(joints) +
                struct.pack('<i', len(arts)) + b''.join(arts) + struct.pack('<2i', dv[5] if dv else self.gid, 1 if alarm else 0) +
                self.stamp(clock, not dv))
        self.send(view)

    def picture_eye(self, body, eye, gz):
        """his eye where his suit is in body (the entities as the bridge read them with the clock of the stamp): his
        camera and the units of a view from the same picture of the game (his suit read again here was a picture
        newer now and then: his view stepped against the units). The eye's height over the suit as the game has it now"""
        key = struct.pack('<i', self.gid)
        for r in body:
            if r[:4] == key:
                x, y, z = struct.unpack_from('<3f', r, 16)
                return (x, y, z + (eye[2] - gz))
        return eye

    def stamp(self, clock, own):
        """the view's stamp ('GSTP', after an empty list of limb references: see STAMP_ON)"""
        if not STAMP_ON:
            return b''
        flags = (1 if own else 0) | (2 if self.look_num else 0) | (4 if clock is not None else 0)
        return struct.pack('<i', 0) + b'GSTP' + struct.pack('<IHBBff', (clock or 0) & 0xffffffff, self.look_ack, flags, 0,
                                                            self.sens_x / 65536 * 2 * math.pi, self.look_k)

    def resync(self, pk):
        # 'R': the guest's decor table is not ours (it joined late), or it just connected (coop_net.gd)
        if pk[:1] == b'R' and self.enc and time.time() - self.resync_t > 0.5:
            self.resync_t = time.time()
            self.enc.resync()
            self.taken_t = time.time()                     # and his cockpit again
            self.fxr.resync()                              # and the ground tiles whole

    def cockpit_again(self):
        """'CKQ' from his window (coop_hud.gd _ck_ask): the cockpit sent at the next HUD tick, not 15 to 60 s later
        (sent at once only as a teammate is taken: a HUD dropped mid-mission or a rejoin waited for the next one).
        CKQ_GAP s apart at most"""
        now = time.time()
        if now - getattr(self, 'ckq_t', -1e9) >= CKQ_GAP:
            self.ckq_t = now
            self.tpl_t = 0.0
            print('coop: %s his window asks for the cockpit again' % time.strftime('%H:%M:%S'), flush=True)

    def read_input(self, active):
        """the guest window: keys, mouse, buttons, online gamepad; returns the turn. Key and button releases count
        even while he has no suit (else a key let go while down stays held on the next teammate); look and F8 do not"""
        turn = 0
        for _ in range(512):
            try:
                pk, _ = self.rx.recvfrom(16384)
            except BlockingIOError:
                break
            except OSError:                                    # a datagram over 16 KB (WSAEMSGSIZE): dropped
                continue
            if pk == b'X':                                     # he left (coop_net.gd): his teammate back to the game
                if self.joined:
                    self.joined, self.join_t = False, time.monotonic()   # (join_t: the bridge's keep_front log)
                    print('guest: left', flush=True)
                self.let_go()
                sv = coop_skip.of(self)                        # (his vote to skip a video goes with him)
                if sv is not None:
                    sv.guest_left()
                self.x_t = time.monotonic()
                self.hz_cap, self.hz_low_t = None, -1e9        # (the view rate his link carried goes with him)
                continue
            if pk[:3] == b'VHZ' and len(pk) >= 4:              # the view rate his link carries (the host's coop_net.gd)
                self.view_rate(pk[3])
                continue
            if pk == b'CKQ':                                   # his window has no cockpit picture in the mission (its
                self.cockpit_again()                           # HUD dropped, a rejoin): at the next HUD tick
                continue
            if not self.joined:
                # after his 'X' (he closed, or the host's lobby changed), a mouse or pad packet sent before it can come
                # after it (not ordered over Steam): it took his teammate back for a second (13/12/2026). A real return
                # starts with the host window's 'R' (each accepted HELLO). TN_COOP_X_GUARD=0: as before.
                if X_GUARD and pk != b'R' and time.monotonic() - self.x_t < 3.0:   # (only the 1-byte 'R': not a menu drag)
                    continue
                self.joined, self.join_t = True, time.monotonic()
                print('guest: joined', flush=True)
            self.resync(pk)
            if pk[:1] == b'K' and len(pk) >= 4:
                sc, down = struct.unpack('<HB', pk[1:4])
                if sc == F8 and down and active:
                    self.next = True
                if sc in WEAPON_KEYS and down and active and self.gid:
                    self.select_weapon(WEAPON_KEYS[sc])
                if sc in TARGET_KEYS and down and active:
                    self.lock_step = TARGET_KEYS[sc]
                if sc == DROPSHIP and down and active:
                    self.call_dropship()
                self.equip.key(sc, down, active)               # 5 his A.S.F., Ctrl+Home his drone back
                self.crouch.key(sc, down, active)              # his Crouch key (coop_crouch.py)
                self.task.key(sc, down, active)                # his task key (coop_task.py)
                if sc in SHIFT:
                    self.shift = bool(down)
                elif sc in JUMP_DIR and not down:
                    self.held.pop(sc, None)
                elif sc in JUMP_DIR and sc not in self.held:
                    self.held[sc] = [time.time()] * 2
                    if active and self.shift and not self.run.on():   # (his run on: no Bound, coop_run.py)
                        self.jump(JUMP_DIR[sc])
                if sc == 0x39 and down and active and sc not in self.keys:   # Space pressed while he walks: the
                    k = lambda c: 1 if c in self.keys else 0                 # game's small push (coop_space_push.py)
                    coop_space_push.press(self, (k(0x11) or k(STOP_KEY)) - k(0x1F), k(0x20) - k(0x1E))
                if sc in KEYS:
                    (self.keys.add if down else self.keys.discard)(sc)
            elif pk[:1] == b'M' and len(pk) >= 5:
                dx, dy = struct.unpack('<hh', pk[1:5])
                lim = LOOK_MAX
                if len(pk) >= 7:                               # (newer windows: its number, in the stamp of the next
                    n = struct.unpack_from('<H', pk, 5)[0]     # view; taken or not: without his suit his window does
                    back = (self.look_ack - n) & 0xffff        # not turn by itself, flags; far back: his window again)
                    again = 1000 < back < 0x8000
                    newer = not self.look_num or (n - self.look_ack) & 0xffff < 0x8000 or again
                    tot = struct.unpack_from('<ii', pk, 7) if len(pk) >= 15 else None
                    if tot is not None and not newer:
                        dx = dy = 0                            # (already in a newer one's totals)
                    elif tot is not None and self.look_tot is not None and self.look_num and not again:
                        # his totals: a move lost on the way is taken with this one (online his mouse moves go
                        # unreliable: a lost one was a turn the game never made)
                        lim = LOOK_MAX * max(1, (n - self.look_ack) & 0xffff)
                        dx, dy = (((t - t0 + 0x80000000) & 0xffffffff) - 0x80000000 for t, t0 in zip(tot, self.look_tot))
                    if newer:
                        self.look_ack, self.look_num = n, True
                        if tot is not None:
                            self.look_tot = tot
                k = LOOK_PITCH_HOST if STAMP_ON and len(pk) >= 16 and pk[15] & 1 else LOOK_PITCH   # (LOOK_PITCH_HOST)
                if k != self.look_k:
                    self.look_k = k
                    print('guest: his look up / down %.6f rad a mouse count%s' % (
                        k, ' (as the host\'s)' if k == LOOK_PITCH_HOST else ' (an older window)'), flush=True)
                if active:
                    dx, dy = (max(-lim, min(lim, v)) for v in (dx, dy))
                    turn += dx * self.sens_x
                    self.pitch = max(-PITCH_LIM, min(PITCH_LIM, self.pitch - dy * self.look_k))
            elif pk[:1] == b'B' and len(pk) >= 3 and pk[1] == 2:
                if pk[2] and active:                           # (then the units his window drew under his crosshair)
                    self.lock_req = True
                    self.lock_seen = list(struct.unpack('<%dH' % ((len(pk) - 3) // 2), pk[3:3 + (len(pk) - 3) // 2 * 2]))
            elif pk[:1] == b'B' and len(pk) >= 3 and pk[1] == 1:
                self.fire = bool(pk[2])
                self.gpick = (time.time(), pk[3:18]) if pk[2] and len(pk) >= 18 else None   # (newer windows: his pick)
            elif pk[:1] == b'F' and len(pk) == 16:               # what his crosshair is on while he fires (coop_fire_pick.gd)
                self.gpick = (time.time(), pk[1:16])
            elif pk[:1] == b'C' and len(pk) >= 3 and pk[1] == 1 and not pk[2]:
                self.fire = False                              # (the left button let go with his mouse freed)
            elif pk[:1] == b'E' and len(pk) >= 2:                # his drone / A.S.F. (guest_equipment.py)
                self.equip.message(pk, active)
            elif pk[:1] == b'T' and len(pk) >= 3:                # the squadmate he named (coop_info.gd take)
                if active:
                    self.want = struct.unpack('<H', pk[1:3])[0]
            elif pk[:1] == b'W' and len(pk) == 9:                # his map marker: put there, or (x = 0) taken away
                x, y = struct.unpack('<2f', pk[1:])
                self.gnav = (x, y) if active and 1.0 <= x <= 511.0 and 1.0 <= y <= 511.0 else None
            elif pk[:1] == b'N' and len(pk) > 1:                 # his Steam name (host coop_net.gd): on the host's HUD
                name = pk[1:33].decode('utf-8', 'ignore')
                if name != self.name:
                    self.name = name
                    if self.gid and self.state == OK:
                        self.tag.put(self.gid, name, self.face)
            elif pk[:1] == b'A' and len(pk) == 1 + 21 * 27 * 3 and pk[1:] != self.face:   # his avatar (coop_net.gd)
                self.face = pk[1:]
                if self.gid and self.state == OK:
                    self.tag.put(self.gid, self.name, self.face)
            elif pk[:1] == b'Q' and len(pk) == 1 + 64 * 64 * 3:     # his avatar, 64 x 64 (host coop_net.gd): the lobby
                self.lobby.guest_face = pk[1:]
            elif pk[:1] == b'L' and len(pk) > 1:                 # lobby request (his window's coop_hud.gd): JSON
                try:
                    self.lobby_msgs.append(json.loads(pk[1:].decode('utf-8')))
                except ValueError:
                    pass
            elif pk[:3] == b'SKV' and len(pk) >= 6:              # his window votes to skip the game's video (coop_skip.py)
                sv = coop_skip.of(self)
                if sv is not None:
                    sv.guest_msg(pk)
            elif pk[:3] == b'SPM' and len(pk) >= 4:              # his window draws the host's marks (coop_hud.gd)
                self.spec_marks_t = time.time() if pk[3] else 0.0
            elif pk[:4] == RUN_TAG:                              # his launcher's run choice (scripts/coop_run.gd)
                self.run.message(pk)
            elif pk[:1] == b'P' and len(pk) >= 6 and self.remote:   # online gamepad (coop_net.gd)
                lx, ly, rx, ry, f = struct.unpack('<bbbbB', pk[1:6])
                self.rpad = tuple(max(-1.0, min(1.0, v / 127)) for v in (lx, ly, rx, ry)) + (bool(f & 1), bool(f & 8))
                if f & 2 and not self.pad_jump:                 # button A: jump where the left stick points
                    self.pad_t = [time.time()] * 2
                    if active:
                        self.jump(self.pad_angle())
                self.pad_jump = bool(f & 2)
                if f & 4 and not self.pad_lock and active:
                    self.lock_req = True
                self.pad_lock = bool(f & 4)
                self.rpad_t = time.time()
        return turn

    def let_go(self):
        """he left, or stopped answering ('X' from the host's coop_net.gd): nothing of his stays held for the suit he
        takes when he comes back (his keys, Shift and the Bound's repeats of his held move keys, the jets, his gamepad,
        his fire, a lock or a teammate asked for); his map marker goes with him"""
        if self.gid:
            self.left_gid, self.left_t = self.gid, time.time()
        self.gnav, self.fire, self.gpick = None, False, None
        self.keys.clear()
        self.shift, self.held, self.pad_jump, self.pad_lock, self.rpad = False, {}, False, False, None
        self.lock_req, self.lock_step, self.next, self.want = False, 0, False, 0
        self.run.forget()                                      # (his run choice: his window says it again)
        self.crouch.hold = False                               # (his Crouch key held: let go with the rest, and
        self.crouch.drop()                                     # his suit standing again, coop_crouch.py)
        self.task.drop()                                       # (his brain's stuck mark put back, coop_task.py)

    def pad_angle(self):
        return math.atan2(self.rpad[0], self.rpad[1]) if abs(self.rpad[0]) + abs(self.rpad[1]) > 0.3 else 0.0

    def smoke(self, clouds):
        """Smoke grenades' clouds (live_bridge.py fumees) for the guest's window: at most 40 particles a cloud. Local:
        'SMKC' as the bridge sends it, 20 a second. Online: 'SMK' + zlib, 5 a second (his viewer keeps the screen
        thick by itself between them); one empty message when they are over."""
        if not clouds and not self.smoke_on:
            return
        now = time.time()
        if self.remote and clouds and now - self.smoke_t < 0.2:
            return
        self.smoke_t, self.smoke_on = now, bool(clouds)
        out = []
        for c in clouds:
            n = struct.unpack_from('<H', c, 16)[0]
            keep = range(0, n, max(1, -(-n // 40)))
            out.append(c[:16] + struct.pack('<H', len(keep)) + b''.join(c[18 + 14 * k:32 + 14 * k] for k in keep))
        body = bytes([len(out)]) + b''.join(out)
        if self.remote:
            self.s.sendto(b'SMK' + zlib.compress(body, 6), ('127.0.0.1', REMOTE_VIEW))
        else:
            self.s.sendto(b'SMKC' + body, ('127.0.0.1', LIVE_PORT))

    def weather(self, pk):
        """The weather ('WTHR', live_bridge.py meteo) for the guest's window: local as it is; online 'WTH' when it
        changes, else every 2 s (a joining guest gets it)."""
        if not self.remote:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))
            return
        if pk != self.weather_pk or time.time() - self.weather_t > 2.0:
            self.weather_pk, self.weather_t = pk, time.time()
            self.s.sendto(b'WTH' + pk[4:], ('127.0.0.1', REMOTE_VIEW))

    def relay(self, pk, force=False):
        """What the bridge sends the host's window about his picture and the guest's needs as well: the sky's drift
        and sway (SKYO), the waypoint (WAYP), the haze (HAZE), the soldiers' bone lengths, arms and walks (SLEN, ARMS,
        GAIT), a building's pieces (DEBR). Local: as it is. Online: 'LIV' + the packet (coop_net.gd hands the listed
        ones to his viewer), when it changes, at most RELAY_GAP a second, and every 2 s (RELAY_KEEP)."""
        if not self.remote:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))
            return
        tag, now = pk[:4], time.time()
        gap = RELAY_GAP.get(tag)
        if gap is None:
            return
        last, t = self.relayed.get(tag, (b'', 0.0))
        if (pk != last and (now - t >= gap or force)) or now - t >= RELAY_KEEP.get(tag, 2.0):
            self.relayed[tag] = (pk, now)
            self.s.sendto(b'LIV' + pk, ('127.0.0.1', REMOTE_VIEW))

    def fx29(self, pk=None):
        """What each 6/29 is when not a shot's dust ('FX29', live_bridge.py sortes_29: a jetpack's trail, a tree's
        smoke) for the guest's window: local as it is; online 'FXS', reliable, at most 20 a second (his views come at
        that rate), the last one once it is due. pk None: only what is due (called with each view)."""
        if pk is not None:
            self.fx_pk = pk
        if not self.remote:
            if pk is not None:
                self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))
            return
        now = time.time()
        if self.fx_pk != self.fx_sent and now - self.fx_t >= 0.05:
            self.fx_sent, self.fx_t = self.fx_pk, now
            self.s.sendto(b'FXS' + self.fx_pk[4:], ('127.0.0.1', REMOTE_VIEW))

    def beams(self, pk):
        """The game's beams ('BEAM', live_bridge.py rayons: the two ends and the colour of each 6/28) for the guest's
        window: local as they are; online 'BMS' with his next view (extras): a beam lives one to three pictures of
        the game, he gets those of the moment his view is made, and 'BMX' the ones that came and went between two
        of his views (extras). Returns the packet with his gun's piece added (coop_gun_flash.py), which the host's
        window draws too."""
        coop_shot_log.beams(pk)
        if self.gid and self.state == OK and coop_gun_flash.ON:   # his own beam from his gun (coop_gun_flash.py)
            try:
                e = self.master + 0x25 * self.gid
                eye = (self.i32(e + 0x0F) / 65536, self.i32(e + 0x13) / 65536, self.game_eye(self.gid)[2])
                now, lz = time.time(), getattr(self, 'gf_z', None)   # (his vertical speed: coop_gun_flash.up_for)
                if coop_gun_flash.HIST:                        # (over his eyes of each turn: the first shot of a jump
                    vz = coop_gun_flash.vz_now(now)            # had none before, its last call too old)
                else:
                    vz = (eye[2] - lz[0]) / (now - lz[1]) if lz and 0.0 < now - lz[1] < 0.2 else 0.0
                self.gf_z = (eye[2], now)
                bolts = None                                   # (his own shots: only their chains, coop_gun_flash.OWN)
                if coop_gun_flash.OWN and len(pk) >= 6 and struct.unpack_from('<H', pk, 4)[0]:   # (no beam: no read)
                    bolts = coop_gun_flash.own_bolts(self.g.read(self.master, 0x25 * self.nent) or b'', self.nent,
                                                     self.g.read(coop_shot_log.PROJ, coop_gun_flash.PROJ_N * 400) or b'', self.gid)
                pk = coop_gun_flash.add(pk, eye, self.u16(e + 0x1B) / 65536 * 2 * math.pi, self.pitch,
                                        coop_gun_flash.up_for(vz), bolts=bolts)
            except (OSError, struct.error):
                pass
        if self.remote:
            self.beam_pk = pk
            if len(pk) >= 6 and len(pk) == 6 + 29 * struct.unpack_from('<H', pk, 4)[0] and len(self.beam_seen) < BEAM_SEEN_MAX:
                now = time.time()
                for o in range(6, len(pk), 29):
                    if struct.unpack_from('<i', pk, o)[0] < coop_gun_flash.GUN_ID:   # (his gun's piece: sent again
                        self.beam_seen[pk[o:o + 28]] = (now, pk[o:o + 29])            # with each packet while it lasts)
        else:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))
        return pk

    def mute_gid(self):
        """the suit whose squadmate lines are not his to hear nor read (MUTE_OWN_SUIT): the one he drives, or 0"""
        return (self.gid or 0) if MUTE_OWN_SUIT else 0

    def spec_marks_on(self):
        """Watching the host, his window draws the host's lock and brackets on its own 3D every frame (coop_hud.gd,
        asked by 'SPM' every 2 s): the host's bridge then hides them from the host's screen it sends him (GPW), as it
        does for the host's own window (hud_drawn_marks). They were the game's pixels, 4 updates a second and behind
        the view as the host turned (12/12/2026). An older window never asks: the game's marks as before.
        TN_COOP_SPEC_MARKS=0: not done."""
        return SPEC_MARKS and self.state != OK and time.time() - self.spec_marks_t < 5.0

    def subv(self, pk):
        """The host's side views ('SUBV', live_bridge.py: the drone's camera, the VIEW page's squadmate, his own view in
        the drone's panel, the 360 view's mirrors) for a guest who watches through his eyes (no suit of his). He had
        the game's own small picture of them, sent as tiles of the host's screen twice a second (spec_panels): blocky
        and jerky (12/12/2026). His window draws them itself as the host's does (viewer.gd _sub_views over his
        cockpit). Not the target camera (2: its own rules) nor the map's own view (8). Local: as it comes; online
        'SBV' with each view (extras). TN_COOP_SPEC_SUBV=0: not sent."""
        if self.state == OK or not SPEC_SUBV or len(pk) < 5:
            self.subv_pk = None
            return
        n = pk[4]
        if len(pk) < 5 + 37 * n:
            return
        keep = [pk[5 + 37 * j:5 + 37 * j + 37] for j in range(n) if pk[5 + 37 * j] & 0x7F in SUBV_PANELS]
        out = b'SUBV' + bytes([len(keep)]) + b''.join(keep) + b'\0\0'   # (no target camera: no locked target)
        if not self.remote:
            self.s.sendto(out, ('127.0.0.1', LIVE_PORT))
            return
        self.subv_pk = (time.time(), out)

    def dust(self, pk):
        """The shots' dust ('PART', live_bridge.py poussieres: each particle's place and colour) for the guest's
        window: local as it is; online 'PTS' + zlib with his views (extras), at most 10 a second and 300 particles."""
        if self.remote:
            self.part_pk = pk
        else:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))

    def anims(self, pk):
        """the animated effects' frames ('ANIM', live_bridge.py animations) for the guest's window: local as they are;
        online 'ANM' with his views (coop_fx_relay.py)"""
        if self.remote:
            self.fxr.anims(pk)
        else:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))

    def bolts(self, pk):
        """the SIR's lightning ('BOLT', live_bridge.py eclairs): local as it is; online 'BLT' with his views"""
        if self.remote:
            self.fxr.bolts(pk)
        else:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))

    def tiles(self, pk):
        """the ground tiles as the game holds them ('TEXL', live_bridge.py tuiles_sol: the snow settling on them):
        local as they are; online 'TXL', the pairs that changed (coop_fx_relay.py)"""
        if self.remote:
            self.fxr.texl(pk)
        else:
            self.s.sendto(pk, ('127.0.0.1', LIVE_PORT))

    def extras(self, now):
        """online, with each view: the beams and the dust of that moment (an empty one once they are over), and the
        effects' frames, the lightning and the ground tiles due (coop_fx_relay.py)"""
        pk = self.beam_pk
        cur = set()                                            # (the beams that go in this view's 'BMS')
        if pk is not None and len(pk) == 6 + 29 * struct.unpack_from('<H', pk, 4)[0]:
            rows = [pk[o:o + 29] for o in range(6, len(pk), 29)]
            if len(pk) > 6 or pk != self.beam_sent:
                self.beam_sent = pk
                # (40 beams fit an unreliable packet: his gun's pieces first, coop_gun_flash.py puts them at the end)
                rows.sort(key=lambda r: struct.unpack_from('<i', r)[0] < coop_gun_flash.GUN_ID)
                n = min(40, len(rows))
                cur = set(r[:28] for r in rows[:n])
                self.s.sendto(b'BMS' + struct.pack('<H', n) + b''.join(rows[:n]), ('127.0.0.1', REMOTE_VIEW))
        # the beams that came and went since his last view (75 % of a laser's pieces live one picture of the game,
        # 12-14 ms; his views come every 25 ms: he got two thirds of them, a laser's chain with holes and shots with
        # no line at the gun, 12/12/2026): drawn once by his window (viewer.gd 'BEAX'; an older window drops 'BMX').
        # The newest first, at most 40. TN_COOP_BEAMS_MISSED=0: not sent
        if self.subv_pk is not None and self.state != OK and now - self.subv_pk[0] < 0.3:
            self.s.sendto(b'SBV' + self.subv_pk[1][4:], ('127.0.0.1', REMOTE_VIEW))   # (his side views: subv)
        # (none from before a gap in his views; none that his last view's 'BMS' already had: drawn then, a beam that
        # lived on a picture past that view came back here and was drawn twice)
        missed = [r for k, (t, r) in self.beam_seen.items() if k not in cur and k not in self.beam_drawn and now - t < 0.25]
        self.beam_seen, self.beam_drawn = {}, cur
        if missed and BEAMS_MISSED:
            missed = missed[::-1][:40]
            self.s.sendto(b'BMX' + struct.pack('<H', len(missed)) + b''.join(missed), ('127.0.0.1', REMOTE_VIEW))
        pk = self.part_pk
        if pk is not None and (len(pk) > 6 or pk != self.part_sent) and pk is not self.part_sent:
            # with each view while it fits Steam's fast path (PTS_FAST): a shot's dust is 8 to 32 particles (under 500
            # bytes); 10 a second it went by jerks next to his gun. A fight's hundreds: 10 a second, as before
            n = min(300, struct.unpack_from('<H', pk, 4)[0])
            z = zlib.compress(struct.pack('<H', n) + pk[6:6 + 14 * n], 1)
            if len(z) + 3 <= PTS_FAST or now - self.part_t >= max(0.1, 4.0 / self.hz()):   # (a slow link: less often)
                self.part_sent, self.part_t = pk, now
                self.s.sendto(b'PTS' + z, ('127.0.0.1', REMOTE_VIEW))
        for m in self.fxr.with_view(now) + self.fxr.tiles_now(now):   # effects' frames, lightning, ground tiles
            self.s.sendto(m, ('127.0.0.1', REMOTE_VIEW))
        said = self.fxr.report(now)
        if said:
            print('coop: online effects sent, last minute: %s' % said, flush=True)

    def test_ctl(self):
        """tests (TN_COOP_TEST_CTL = a file, read again when it changes): 'aim=0|1 pick=0|1 hits=0|1 target=0|1 delay=MS', the last his
        views held back that long (the local guest window standing for one over Steam); 'jitter=MS' that much more or
        less at random each (kept in order, as one link keeps them), 'hz=N' only N views a second (online: --view-hz)"""
        f = os.environ.get('TN_COOP_TEST_CTL')
        if not f:
            return
        try:
            mt = os.stat(f).st_mtime_ns
            if mt == self.ctl_t:
                return
            kv = dict(w.split('=', 1) for w in open(f).read().split() if '=' in w)
        except OSError:
            return
        self.ctl_t = mt
        self.aim_on = kv.get('aim', '1') != '0'
        self.pick_on = kv.get('pick', '1') != '0'
        self.view_delay = float(kv.get('delay', '0')) / 1000
        self.view_jitter = float(kv.get('jitter', '0')) / 1000
        self.test_hz = float(kv.get('hz', '0'))
        self.unit_hits.on = kv.get('hits', '1' if UNIT_HITS_ON else '0') != '0'
        self.zones.on = kv.get('zones', '1' if coop_zones.ON else '0') != '0'
        self.tgt.on = kv.get('target', '1' if TARGET_ON else '0') != '0'

    def hz(self):
        """online: views a second now (view_hz, or less while his link is full)"""
        return min(self.view_hz, self.hz_cap) if self.hz_cap else self.view_hz

    def view_rate(self, hz):
        """'VHZ': the view rate his link carries (the host's coop_net.gd, coop_rate.gd)"""
        hz = max(1, int(hz))
        if hz != self.hz_cap and time.time() - self.hz_said >= 5.0 and (self.hz_cap or hz < self.view_hz):
            self.hz_said = time.time()
            print('coop: %s views to the guest: %d a second (his link)' % (time.strftime('%H:%M:%S'), min(hz, self.view_hz)), flush=True)
        self.hz_cap = hz
        if hz < self.view_hz:
            self.hz_low_t = time.time()

    def send(self, view):
        if not self.remote:
            if self.view_delay > 0 or self.held_views or self.test_hz:   # (tests: TN_COOP_TEST_CTL delay)
                now = time.time()
                if not self.test_hz or now - self.sent_t >= 1 / self.test_hz:
                    if self.test_hz:
                        self.sent_t = max(self.sent_t + 1 / self.test_hz, now - 1 / self.test_hz)
                    at = now + max(0.0, self.view_delay + random.uniform(-self.view_jitter, self.view_jitter))
                    self.held_views.append((max(at, self.held_views[-1][0]) if self.held_views else at, view))
                while self.held_views and self.held_views[0][0] <= now:
                    self.s.sendto(self.held_views.pop(0)[1], ('127.0.0.1', LIVE_PORT))
                return
            self.s.sendto(view, ('127.0.0.1', LIVE_PORT))
            return
        now = time.time()
        if not self.pace.due(self.hz()):                      # online: view_hz views a second (--view-hz), or fewer
            return                                            # (his link: 'VHZ'), on the beat (bridge_beat.py)
        self.fx29()                                           # a 6/29 sort held back by the 20 a second
        self.extras(now)                                      # the beams and the dust of this moment
        for m in self.enc.encode(view, now):
            self.s.sendto(m, ('127.0.0.1', REMOTE_VIEW))


coop_guard.protect(Guest)            # (coop_guard.py: the methods the bridge calls, an error logged and survived)
