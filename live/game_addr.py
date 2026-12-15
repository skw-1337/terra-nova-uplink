# The game's addresses the co-op code uses, for the English exe (v1.09, Steam and GOG in English: the addresses the
# modules are written with) and the French one (GOG francised, its own __FF.EXE). live_bridge.py tells them apart
# by its "camera" code signature (the entity table at 0x3C3240 or 0x3C32F0) and calls use_french() at once, before
# any co-op module is imported: each module then takes its addresses through ga() as it is imported.
#   PBA = ga(0x3A5608)          0x3A5608 on the English exe, 0x3A56B8 on the French one
# The French data are NOT all 0xB0 further: the exe's data sections were laid out again around text of other lengths
# (+0x1C, +0x20, +0xA8... below 0x36F000; a few variables in another order further up). Each French address below
# was checked on both executables (12/12/2026): code by its bytes around it, data by the game's own instructions that
# use it (an address the game's code holds exactly, or between two that it holds with the same shift); arrays read
# with an index were checked over their whole span. An address with no entry here raises at import on the French exe:
# add it (with how it was checked), never a guessed +0xB0. Addresses in TN+'s own zone (0x465024-0x46D024: the HD
# data, the key code, the co-op cave 0x46B040 and its data page 0x46C000) are the same in both exes: ga() leaves them.
# test_game_addr.py: every address the co-op modules hold has its entry, the English ones are unchanged.

ZONE = (0x465024, 0x46D024)

# English -> French (shifts other than +0xB0 noted)
FRENCH = {
    0x249EFC: 0x249EFC,   # TN+ coop hook: the AI loop's call  (code, +0x0)
    0x24DF10: 0x24DF10,   # AI: a soldier's update (TN+ cave)  (code, +0x0)
    0x266618: 0x266628,   # MOVE  (code, +0x10)
    0x2837B4: 0x2837B4,   # LAUNCH  (code, +0x0)
    0x2894A0: 0x2894A0,   # PUT_AWAY  (code, +0x0)
    0x28A878: 0x28A878,   # FIRE (TN+ cave)  (code, +0x0)
    0x28F7CA: 0x28F7CA,   # VOICE_PIECE (TN+ coop hook)  (code, +0x0)
    0x29055D: 0x29055D,   # SND_PIECE (TN+ coop hook)  (code, +0x0)
    0x292248: 0x292248,   # ASF_USE  (code, +0x0)
    0x292970: 0x292970,   # ASF_SWITCH  (code, +0x0)
    0x2CEC20: 0x2CECB0,   # VOICE: the suit's voice (TN+ cave)  (code, +0x90)
    0x2D390B: 0x2D399B,   # TN+ coop hook: the control pass call  (code, +0x90)
    0x2D64E8: 0x2D6578,   # HIT (TN+ cave)  (code, +0x90)
    0x2D7960: 0x2D79F0,   # APPLY: the control pass (TN+ cave)  (code, +0x90)
    0x2EC820: 0x2ECA00,   # DRAIN (TN+ cave)  (code, +0x1e0)
    0x2F0CA5: 0x2F0E95,   # JUMP (TN+ cave; one of three identical wrappers, by its table and callee)  (code, +0x1f0)
    0x359708: 0x359724,   # MISSION, MISSION_NO  (+0x1c)
    0x35982D: 0x35984D,   # VOICE_MAX, VOICE_SLOTS  (+0x20)
    0x35982E: 0x35984E,   # DRIVER  (+0x20)
    0x35982F: 0x35984F,   # SFX_VOLUME  (+0x20)
    0x359832: 0x359852,   # MUSIC_VOL  (+0x20)
    0x359858: 0x359878,   # HIT_SOUNDS  (+0x20)
    0x35A540: 0x35A560,   # BIG_PANELS  (+0x20)
    0x35A544: 0x35A564,   # MAP_ROWS  (+0x20)
    0x35A95C: 0x35A97C,   # ABORTED  (+0x20)
    0x35AEB4: 0x35AED4,   # SLOPE  (+0x20)
    0x35B3ED: 0x35B40D,   # SQUAD_COL, SQUAD_COLOURS  (+0x20)
    0x35B77C: 0x35B79C,   # VOICE_HUSH  (+0x20)
    0x35B8B0: 0x35B8D0,   # ON_WATER  (+0x20)
    0x35BA8C: 0x35BAAC,   # ON_GROUND  (+0x20)
    0x35BC68: 0x35BC88,   # ON_UNIT  (+0x20)
    0x35BE60: 0x35BE80,   # CLASS_SOUND  (+0x20)
    0x35BE7A: 0x35BE9A,   # DESTROY  (+0x20)
    0x35BE84: 0x35BEA4,   # DESTROY_N  (+0x20)
    0x35BF60: 0x35BF80,   # ONE_SHOT  (+0x20)
    0x35BF64: 0x35BF84,   # NO_CLICK  (+0x20)
    0x35BFB4: 0x35BFD4,   # TILES  (+0x20)
    0x35CD9C: 0x35CDBC,   # RSB, RSB_FLAG  (+0x20)
    0x35CF20: 0x35CF40,   # HOST_COL  (+0x20)
    0x35D0F0: 0x35D110,   # N_WEAPONS  (+0x20)
    0x35D0F1: 0x35D111,   # N_ASF  (+0x20)
    0x35D0F2: 0x35D112,   # N_SUITS  (+0x20)
    0x35DA84: 0x35DAA4,   # SPEECH  (+0x20)
    0x35DBE8: 0x35DC08,   # SCRIPT_VAR20  (+0x20)
    0x35ED3C: 0x35ED5C,   # TIM (0x10 bytes)  (+0x20)
    0x35F544: 0x35F5EC,   # SLOPE_OFF  (+0xa8)
    0x36F4B4: 0x36F564,   # TASK
    0x36F50A: 0x36F5BA,   # HMAP
    0x370738: 0x3707E8,   # VOICES
    0x3804F0: 0x3805A0,   # GROUPS
    0x380599: 0x380649,   # GROUPS
    0x3832F0: 0x3833A0,   # AI_REC, BRAINS
    0x3832F1: 0x3833A1,   # BRAINS+1
    0x3832F5: 0x3833A5,   # AI_SIDE, BRAIN_SIDE
    0x389DC8: 0x389E78,   # TINT_WAIT
    0x389DD0: 0x389E80,   # TINT_BAD
    0x389DF8: 0x389EAC,   # REGIONS  (+0xb4)
    0x389F38: 0x389FE8,   # HUD_REGIONS
    0x38FB20: 0x38FBD0,   # BIG_MAP, FULL_MAP
    0x38FBFE: 0x38FCAE,   # BOX_ROWS_FLAG
    0x38FC00: 0x38FCB0,   # PANELS
    0x38FFF0: 0x3900A0,   # NAV
    0x390320: 0x3903D0,   # LOCKS (the pilot locks: its 6 uses 0x27934F..0x2BB665 hold 0x3903D0 at +0x10 / +0x1C)
    0x390328: 0x3903D8,   # ASF_DEFAULT
    0x390348: 0x3903F8,   # ROWS
    0x39034D: 0x3903FD,   # SPECIALTY
    0x391E50: 0x391F00,   # PILOTS, SQUAD
    0x391F18: 0x391FC8,   # PILOT_END
    0x391F4D: 0x391FFD,   # ID2ROW, PILOT_REC
    0x392170: 0x392220,   # WAYPOINTS
    0x395110: 0x3951C0,   # W_TABLE
    0x395111: 0x3951C1,   # TWO_SLOT, W_TWO
    0x39511A: 0x3951CA,   # W_AMMO
    0x39511C: 0x3951CC,   # WPN_FULL, W_HEALTH
    0x39511E: 0x3951CE,   # W_RANGE
    0x395124: 0x3951D4,   # W_DELAY
    0x395128: 0x3951D8,   # W_SOUNDS
    0x395BE7: 0x395C97,   # SUIT_SENSE
    0x3960C4: 0x396174,   # LOCK_FLAG
    0x3960C5: 0x396175,   # DECOR_MAX (the lock bar's scenery max: u16 operand at 0x26AB6A / FR 0x26AB7A)
    0x396868: 0x396918,   # DRONE, DRONES, OBJ_SPECIAL
    0x397C90: 0x397D40,   # DRONE_TGT
    0x39A510: 0x39A5C0,   # NOTES
    0x39A518: 0x39A5C8,   # NOTES_END
    0x39BDF0: 0x39BEA0,   # PROJ
    0x39C750: 0x39C800,   # objects of class 4 (records)
    0x39E590: 0x39E640,   # objects of class 3 (records)
    0x3A19E8: 0x3A1A98,   # objects of class 2 (records)
    0x3A5608: 0x3A56B8,   # PBA, SUITS
    0x3BA087: 0x3BA137,   # DECOR_HP (the lock bar's scenery hp: u16 operand at 0x26AB3F / FR 0x26AB4F)
    0x3C3240: 0x3C32F0,   # M, MASTER +0
    0x3C3241: 0x3C32F1,   # MASTER +1
    0x3C3243: 0x3C32F3,   # MASTER +3
    0x3C3261: 0x3C3311,   # MASTER +0x21 (brain)
    0x3C3262: 0x3C3312,   # MASTER +0x22 (body)
    0x3C5DD0: 0x3C5E80,   # CLASS_TABLE, FOOTPRINTS
    0x41DA28: 0x41DAD8,   # TILE_KIND
    0x41DD58: 0x41DE08,   # TILE_MAP
    0x41DD84: 0x41DE34,   # TILE_WET
    0x42015A: 0x42020A,   # IFF_ALL
    0x428BF0: 0x428CA0,   # NOTE
    0x43D2F8: 0x43D3A8,   # ASF_OVERRIDE
    0x43D2FC: 0x43D3AC,   # LIST
    0x43D468: 0x43D51A,   # LIST_COUNT (the squad's size)  (+0xb2)
    0x43E61D: 0x43E6CD,   # STATUS
    0x43E637: 0x43E6E7,   # BUILT (the lock table's mission: read at 0x2792EB / FR 0x2792FB as dword 0x43E634 / 0x43E6E4 >> 24, written at 0x27930B / FR 0x27931B)
    0x440978: 0x440A28,   # OBJ_PTR, STATS
    0x4412B0: 0x441360,   # ASFS
    0x4412BC: 0x44136C,   # SUITS
    0x4412BF: 0x44136F,   # WEAPONS
    0x44134E: 0x4413FE,   # IDV
    0x441350: 0x441400,   # player entity word
    0x441352: 0x441402,   # VIEW / suit word
    0x441355: 0x441405,   # HEADYAW
    0x441357: 0x441407,   # HEADPITCH
    0x442439: 0x4424E9,   # ENERGY_F
    0x442870: 0x442920,   # ASF_FULL
    0x442F18: 0x442FC8,   # RSB_INDEX
    0x44B9E4: 0x44BA94,   # SLOTS (squad_pace: a body handle's slot; by the code that uses it, 15/12/2026)
    0x44F2EC: 0x44F39C,   # BODIES (squad_pace: 96 bodies of 0xA0 bytes; the same)
    0x4465F0: 0x4466A0,   # SUM (0x28 bytes)
    0x446690: 0x446740,   # SLOTS (0x78 bytes)
    0x446AE8: 0x446B98,   # CLOCK
    0x447090: 0x447140,   # POPUP
    0x44AE90: 0x44AF40,   # PAL, PALETTE
    0x44B600: 0x44B6B0,   # SAMPLES
    0x44B800: 0x44B8B0,   # SLOTS
    0x44B8E8: 0x44B998,   # HANDLES
    0x44B950: 0x44BA00,   # SLOT_N
    0x44B9E4: 0x44BA94,   # BODY_SLOT
    0x44E0DD: 0x44E18D,   # BODY_STATE
    0x44F2EC: 0x44F39C,   # PHYS (bodies, 0xA0 each: +0x38/+0x3C/+0x40 the push the knockback adds; the imm32 of
                          # 0x313B30 / FR 0x313DB0, the add of 0x2F0CA5 / FR 0x2F0E95, same 41 bytes otherwise)
}

_french = False
_used = set()                   # addresses handed out (use_french after that would leave them English)


def use_french(on):
    """the game that runs is the French exe (live_bridge.py, at start, before the co-op modules are imported)"""
    global _french
    on = bool(on)
    if on != _french and _used:
        raise RuntimeError('game_addr: the exe\'s language set after %d addresses were taken (%s...)' % (
            len(_used), ', '.join('%#x' % a for a in sorted(_used)[:4])))
    _french = on


def french():
    return _french


def ga(en):
    """the game address that holds what en holds in the English exe, in the exe that runs"""
    _used.add(en)
    if not _french or ZONE[0] <= en < ZONE[1]:
        return en
    try:
        return FRENCH[en]
    except KeyError:
        raise KeyError('game_addr: no French address for %#x' % en) from None
