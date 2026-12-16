"""Units that get stuck: three code patches written into the game's memory by the bridge (host / solo only).

  P1 plants   (TN_UNIT_PLANTS):  a soldier of the AI never takes a tree or a bush as his ground (it pushes him off
               instead). Two wrappers + a shared tail written over the dead routine interact_29775C, the two calls in
               FF_terrain (entity objects, tile objects) pointed at them. Acts only when FF_terrain was called by EDMS
               (return-address gate) and when its enable byte is 1. The enable byte sits in the dead routine's spare
               bytes after the cave (never executed): the only switch once the code is in. The cave goes in with it at
               0 and it is set only once S1 and S2 are in; from the cave's write on, the bridge's exit (and a co-op
               guest joining, or an error during the install) sets it to 0 again. A bridge that installs nothing (demo,
               co-op guest at start) sets it to 0 too when it finds the cave there (disable()).
               The player's own squadmates go through them instead (TN_UNIT_SQUAD=0: pushed off as the others):
               walking into a plant held them 2 seconds at a time, until the stuck check's jump (measured in
               mission 13, 15/12/2026; mission 16's woods, following him: 6 units behind instead of 10). Their entity numbers are kept in 4 words of the cave by squad().
  P2 unstick  (TN_UNIT_UNSTICK): the 2-second stuck check sidesteps twice (one side, then the other) before the
               game's own jump, and the count starts again after each jump (cave over the dead ailow_24EA04, its call
               to the jump pointed at it); soldiers keep the away point the game computed after touching an object
               instead of a random jitter (P2b-S; vehicles keep the jitter).
  P3 spacing  (TN_UNIT_SPACING): the formation places of soldiers' squads twice as far apart (table 0x25AB88:
               column 0.5 square instead of 0.25), vehicles' columns kept (their multiplier halved), the mission-start
               spawn of missions 0x1D / 0x2E kept (pointed at the table's fallback rows), and a place on an impassable
               square sent to the fallback (signed jg -> unsigned ja on the step cost, whose 'impassable' is -1).

Each switch: '1' or '0' (not installed); P1 on unless told otherwise, P2 and P3 off (15/12/2026: no gain measured, left
for tests). Parts, for tests (default '1'): TN_UNIT_SPACING_D=0 installs P3
without D (the 1996 signed test kept), TN_UNIT_UNSTICK_AWAY=0 installs P2 without P2b-S (the random jitter kept). A part
already written in this DOSBox session stays counted (code is never taken out). TN_UNIT_COUNT=1 (tests only): counters where P1's tail acts and
where P2's sidestep and jump paths run, their addresses printed; unset, the bytes written are the verified ones.

DOSBox Staging runs the game with core=auto: its dynamic core keeps the code it has translated and does not see
bytes written into it from outside. So the code goes in once per DOSBox session, before the game's first mission,
never taken out (a stale translation calling restored bytes could crash the game), and if a mission has already run
in this DOSBox and the code is not ours yet, nothing is written. A bridge started again on code that is already ours
takes it as it is and only sets P1's enable byte.

'A mission has already run': FFLoadMission (script native 37, the only loader of a mission: missN.res or the Random
Scenario Builder's file; saved games hold the campaign, never a mission) copies the mission file's name into
mission_file_name (EN 0x3705EE, FR 0x37069E, found here by its code). That buffer is in the zero-filled part of the
data object and nothing else writes it, so it is empty from the game's start until the first mission loads, and
FFLoadMission runs before MissionSetup and before any frame of that mission. Cross-check: the player's entity record
(the table and the player's number, found by the code below) is not in use either.

Every byte is built from signatures searched only in the code object [0x244000, 0x354940) of the live memory, with
the designers' checks: one hit each, rel32 targets on the routines found by their own signatures, the dead routines'
bytes checked against their original sha256 (EN / FR builds) before anything is written, wildcarded dwords relocated.
Any failure: that patch is not written (a line says why); any exception: the rest is not written (but P1's enable byte,
set to 0), the bridge goes on. The mission check is made again right before the first call site is written.
Builders and tests: the design team's scripts (collide_design, adv/) and impl/test_unit_fix.py.
"""
import atexit
import hashlib
import os
import re
import struct

CODE_LO, CODE_HI = 0x244000, 0x354940     # the code object (0x354950: a small object, not searched)
DATA_LO, DATA_HI = 0x355000, 0x480000


def _rx(sig):
    s = sig.replace(' ', '')
    out = b''
    for i in range(0, len(s), 2):
        h = s[i:i + 2]
        out += b'.' if h == '..' else re.escape(bytes.fromhex(h))
    return re.compile(out, re.S)


def _wild(sig):
    """offsets of a signature's wildcarded dwords"""
    return [m.start() // 2 for m in re.finditer(r'\.{8}', sig.replace(' ', ''))]


def _u32(b, o=0):
    return struct.unpack_from('<I', b, o)[0]


def _rel(site, target):
    """e8 / e9 rel32 for an instruction at site (5 bytes)"""
    return struct.pack('<i', target - (site + 5))


def _tgt(b, site):
    """where the 5-byte call / jmp b (read at site) goes"""
    return site + 5 + struct.unpack_from('<i', b, 1)[0]


class Refused(Exception):
    pass


def _need(cond, why):
    if not cond:
        raise Refused(why)


# ------------------------------------------------------------------------------------------------ signatures
# P1 (adv/build_final.py, sigs.py, edms_sig.py)
SIG_S1 = '8b8c24c4000000 89f0 e8........ 84c0 7442 8b44242c 8b4c2444 8b7c2448'          # call at +9
SIG_S2 = '89c8 8b9c24d8000000 8b8c24d4000000 e8........ 84c0 746f 8b44242c'            # call at +0x10
SIG_S3 = '51 56 57 55 83ec40 89d5 89d9 0fbfd0 8d3cd500000000 01d7 c1e702 01d7 31f6'     # interact_29775C (dead)
SIG_OBJINT = '56 57 55 83ec04 89d6 89df 890c24 0fbfd8 8d04dd00000000 01d8 c1e002 01d8 05........ 8d500f 8a6801 8a4802'
SIG_TILEINT = '56 57 55 83ec04 89d6 25ffff0000 890424 89c2 c1e003 29d0 c1e002 01d0 05........ 8a7001 8a10'
SIG_CALLER = '8b84242c010000 8b4030 a3........ 31c0 a0........ 8bb424ac000000'
SIG_PHYS_PLAYER = '52 83f801 7c1c 668b15........ 668b0445........ 6639d0 7408 98 31d2'
SIG_SHAPE_R = '89c1 8b7500 8b3d........ 29f1 89c3 39f9 7e0b'
SIG_EDMS = '56 55 89e5 8b750c 56 81e1ff000000 8b1b 8b12 8b00 e8........ 5d 5e c20400'       # EDMS_RET = +0x19
SIG_FFT = '56 57 55 81ec1c010000 89c6 89d7 899c2494000000 888c2404010000'                # FF_terrain
NENT = 300                              # the entity table's records (0x25 bytes each)
P1_DEAD = 0x1C8                         # interact_29775C up to ObjectInteraction, which follows it
P1_TILE, P1_FLAG, P1_CNT, P1_SQUAD = 0x6C, 0x1C4, 0x1C0, 0x1B8
P1_SHA = {'EN': '26844ac0823d264c29746d11a61b705a88482ed53835ee7b61c4bf2c38d335f5',
          'FR': 'a9a9b5adce1379362a3ebe7d43364ba3bbed445f04d5df18a19aeb428e906681'}
# cave2 with the enable byte at CAVE + 0x1C4 (adv/cave2.py + build_final.py; keystone-built, the per-edition
# fields zeroed: impl/gen_templates.py). Fields: (offset, name, kind, addend); 'rel' = name - (cave + offset + 4)
P1_TPL = bytes.fromhex(
    '55575653515289c6ff742428ff742428ff742428ff742428e8000000000fbfee6bed2581c500000000807d0100753481bc245401000000'
    '00000075270fb64d0283c50fff742424ff742424ff742424ff742410ff742418ff742414e87c00000083c4185a595b5e5f5dc2100055'
    '575653515289c6ff74242cff74242cff74242cff74242cff74242ce8000000000fb7ee6bed1d81c500000000807d0000753481bc2458'
    '0100000000000075270fb64d018b2c24ff742428ff742428ff742428ff742428ff742414ff74241ce80c00000083c4185a595b5e5f5d'
    'c21400803d00000000000f84b700000083f9400f83ae000000ba1f3e000083f9207205ba00e010000fa3ca0f83960000008b0d000000'
    '0083f95f0f87870000000fbf0c4d00000000663b0d0000000074766bc92580b90000000001756a8b4c24188039007461c6010084c075'
    '5a8b4c24148b54240c3b51087f4d8b7424042b75008b5c24082b5d0489f09931d029d089c189d89931d029d08b5424108b3d00000000'
    '39c17c0f85f67d02f7df893a31ff897a04eb0d85db7d02f7df897a0431ff893a897a08b001c3')
P1_FIELDS = [(0x19, 'OBJINT', 'rel', 0), (0x25, 'ENT', 'abs', 0), (0x36, 'EDMS_RET', 'abs', 0),
             (0x89, 'TILEINT', 'rel', 0), (0x95, 'TT', 'abs', 0), (0xA6, 'EDMS_RET', 'abs', 0),
             (0xDE, 'CAVE', 'abs', P1_FLAG), (0x10C, 'CALLER', 'abs', 0), (0x11D, 'PHYS_ENT', 'abs', 0),
             (0x124, 'PLAYER', 'abs', 0), (0x12F, 'ENT', 'abs', 1), (0x177, 'SHAPE_R', 'abs', 0)]
# ... and with 'inc dword [CAVE + 0x1C0]' right after the tail clears the hit byte (TN_UNIT_COUNT=1)
P1C_TPL = bytes.fromhex(
    '55575653515289c6ff742428ff742428ff742428ff742428e8000000000fbfee6bed2581c500000000807d0100753481bc245401000000'
    '00000075270fb64d0283c50fff742424ff742424ff742424ff742410ff742418ff742414e87c00000083c4185a595b5e5f5dc2100055'
    '575653515289c6ff74242cff74242cff74242cff74242cff74242ce8000000000fb7ee6bed1d81c500000000807d0000753481bc2458'
    '0100000000000075270fb64d018b2c24ff742428ff742428ff742428ff742428ff742414ff74241ce80c00000083c4185a595b5e5f5d'
    'c21400803d00000000000f84bd00000083f9400f83b4000000ba1f3e000083f9207205ba00e010000fa3ca0f839c0000008b0d000000'
    '0083f95f0f878d0000000fbf0c4d00000000663b0d00000000747c6bc92580b9000000000175708b4c24188039007467c60100ff0500'
    '00000084c0755a8b4c24148b54240c3b51087f4d8b7424042b75008b5c24082b5d0489f09931d029d089c189d89931d029d08b542410'
    '8b3d0000000039c17c0f85f67d02f7df893a31ff897a04eb0d85db7d02f7df897a0431ff893a897a08b001c3')
P1C_FIELDS = P1_FIELDS[:11] + [(0x144, 'CAVE', 'abs', P1_CNT), (0x17D, 'SHAPE_R', 'abs', 0)]
# ... and the two with the player's squad let through (what is installed now; those above are only told apart from
# unknown bytes, when an older bridge put them in this DOSBox): the tail looks the soldier up in 4 entity numbers at
# CAVE + 0x1B8 (squad(); 0xFFFF: none) and for them answers 'nothing there' (no push, not his ground)
P1S_TPL = bytes.fromhex(
    '55575653515289c6ff742428ff742428ff742428ff742428e8000000000fbfee6bed2581c500000000807d0100753481bc24540100000000'
    '000075270fb64d0283c50fff742424ff742424ff742424ff742410ff742418ff742414e88600000083c4185a595b5e5f5dc2100055575653'
    '515289c6ff74242cff74242cff74242cff74242cff74242ce8000000000fb7ee6bed1d81c500000000807d0000753481bc24580100000000'
    '000075270fb64d018b2c24ff742428ff742428ff742428ff742428ff742414ff74241ce81600000083c4185a595b5e5f5dc214008b4c2418'
    'c6010031c0c3803d000000000074f683f94073f1ba1f3e000083f9207205ba00e010000fa3ca73dd8b0d0000000083f95f77d20fbf0c4d00'
    '000000663b0d0000000074c189c6916a0459bf00000000f266af74a89189f06bc92580b9000000000175a28b4c24188039007461c6010084'
    'c0755a8b4c24148b54240c3b51087f4d8b7424042b75008b5c24082b5d0489f09931d029d089c189d89931d029d08b5424108b3d00000000'
    '39c17c0f85f67d02f7df893a31ff897a04eb0d85db7d02f7df897a0431ff893a897a08b001c3')
P1S_FIELDS = [(0x19, 'OBJINT', 'rel', 0), (0x25, 'ENT', 'abs', 0), (0x36, 'EDMS_RET', 'abs', 0),
              (0x89, 'TILEINT', 'rel', 0), (0x95, 'TT', 'abs', 0), (0xA6, 'EDMS_RET', 'abs', 0),
              (0xE8, 'CAVE', 'abs', P1_FLAG), (0x10A, 'CALLER', 'abs', 0), (0x117, 'PHYS_ENT', 'abs', 0),
              (0x11E, 'PLAYER', 'abs', 0), (0x12B, 'CAVE', 'abs', P1_SQUAD), (0x13C, 'ENT', 'abs', 1),
              (0x184, 'SHAPE_R', 'abs', 0)]
P1SC_TPL = bytes.fromhex(
    '55575653515289c6ff742428ff742428ff742428ff742428e8000000000fbfee6bed2581c500000000807d0100753481bc24540100000000'
    '000075270fb64d0283c50fff742424ff742424ff742424ff742410ff742418ff742414e88c00000083c4185a595b5e5f5dc2100055575653'
    '515289c6ff74242cff74242cff74242cff74242cff74242ce8000000000fb7ee6bed1d81c500000000807d0000753481bc24580100000000'
    '000075270fb64d018b2c24ff742428ff742428ff742428ff742428ff742414ff74241ce81c00000083c4185a595b5e5f5dc214008b4c2418'
    'c6010031c0ff0500000000c3803d000000000074f683f94073f1ba1f3e000083f9207205ba00e010000fa3ca73dd8b0d0000000083f95f77'
    'd20fbf0c4d00000000663b0d0000000074c189c6916a0459bf00000000f266af74a29189f06bc92580b9000000000175a28b4c2418803900'
    '7461c6010084c0755a8b4c24148b54240c3b51087f4d8b7424042b75008b5c24082b5d0489f09931d029d089c189d89931d029d08b542410'
    '8b3d0000000039c17c0f85f67d02f7df893a31ff897a04eb0d85db7d02f7df897a0431ff893a897a08b001c3')
P1SC_FIELDS = [(0x19, 'OBJINT', 'rel', 0), (0x25, 'ENT', 'abs', 0), (0x36, 'EDMS_RET', 'abs', 0),
              (0x89, 'TILEINT', 'rel', 0), (0x95, 'TT', 'abs', 0), (0xA6, 'EDMS_RET', 'abs', 0),
              (0xE7, 'CAVE', 'abs', P1_CNT), (0xEE, 'CAVE', 'abs', P1_FLAG), (0x110, 'CALLER', 'abs', 0),
              (0x11D, 'PHYS_ENT', 'abs', 0), (0x124, 'PLAYER', 'abs', 0), (0x131, 'CAVE', 'abs', P1_SQUAD),
              (0x142, 'ENT', 'abs', 1), (0x18A, 'SHAPE_R', 'abs', 0)]

# P2 (verified, corrected: sites of journal result 11)
SIG_P2_CALL = ('8b 43 09 c1 f8 10 e8 ........ c6 04 24 01 80 3c 24 00 74 43 8b 53 09 a1 ........ c1 fa 10 89 83 25 01'
               ' 00 00')                                                               # call at +6, game_time at +0x19
SIG_PHYS = '53 51 52 56 57 83ec40 89c6 0fbfc8 8d1ccd00000000 01cb c1e302 01cb 80bb........01 0f85........ 80bb........09'
SIG_P2C = '66 89 85 ce 00 00 00 eb 2f 8b 45 09 c1 f8 10 e8 ........ eb 2d ba 0a 00 00 00'   # read only: call at +0xF
SIG_P2_CAVE = ('53 51 52 8b 50 09 c1 fa 10 8d 04 d5 00 00 00 00 01 d0 c1 e0 02 01 c2 8b 9a ........ 8d 04 9d 00 00 00'
               ' 00 29 d8 c1 e0 03 c1 f8 10 89 c1 8b 82 ........ c1 f8 10 8b 92 ........ 8d 1c 85 00 00 00 00 a1 ........'
               ' c1 fa 10 01 c3 8d 04 95 00 00 00 00 29 d0 8b 93 4e 08 00 00 66 8b 44 02 01 66 c1 f8 04 98 0f bf d1 83'
               ' c0 08 39 c2 0f 9f c0 5a 59 5b c3')                                   # ailow_24EA04 (dead), 118 bytes
SIG_P2BS = ('89 54 24 24 8b 46 09 c1 f8 10 8d 0c c5 00 00 00 00 01 c1 bb ff 7f 00 00 c1 e1 02 31 d2 01 c1 b8 ........'
            ' e8 ........ 83 e0 03 48 8b 91 ........ c1 e0 10 01 c2 89 54 24 20')
SIG_P2BS_NEW = ('89 54 24 24 80 7e 0d 01 0f 84 ........ bb ff 7f 00 00 31 d2 8d b6 00 00 00 00 8d 74 26 00 b8 ........'
                ' e8 ........ 83 e0 03 48 8b 91 ........ c1 e0 10 01 c2 89 54 24 20')
SIG_JY = '83 e0 03 48 8b 91 ........ c1 e0 10 01 c2 89 54 24 24 eb ..'                 # at P2BS + 0x61
P2BS_OLD = bytes.fromhex('8b4609c1f8108d0cc50000000001c1bbff7f0000c1e10231d201c1')    # the 27 bytes at P2BS + 4
P2_CAVE_FROM_BS = 0x2E8                  # ailow_24EA04 = P2BS signature - 0x2E8 (both builds)
P2_LEN = 118
P2_SHA = {'EN': '1c6337f6c18a5aa013bd3eea6c796528f31ef4586f0a1b294c7c36fdd9c61887',
          'FR': '170e6b830e26b6da2393a037e40cd6186b845406dc13c82a948a5fe5929f9718'}
P2_TPL = bytes.fromhex(
    '80bb160100000075618b93290100008b8b2101000089d729cfc1ef0e740230c9fec1899321010000888b2101000080f90277378993bf'
    '0000008b83a50000008b93a900000072168bbb2d010000f7d88d04788bbb31010000f7da8d147a8983b70000008993bb000000c3c683'
    '2101000000e900000000')
P2_FIELDS = [(0x72, 'PHYS', 'rel', 0)]
# count variant: the same logic with the brain's fields reached through esi = ebx + 0xC0 (disp8: room for the two
# counters; esi is free there, ailow_24D750 only pops it after the call), counters at CAVE + 0x68 / + 0x6C
P2_CNT_S, P2_CNT_J = 0x68, 0x6C
P2C_TPL = bytes.fromhex(
    '8db3c0000000807e560075468b56698b4e6189d729cfc1ef0e740230c9fec1895661884e6180f90277288956ff8b46e58b56e972108b'
    '7e6df7d88d04788b7e71f7da8d147a8946f78956fbff0500000000c3c6466100ff0500000000e900000000')
P2C_FIELDS = [(0x4D, 'CAVE', 'abs', P2_CNT_S), (0x58, 'CAVE', 'abs', P2_CNT_J), (0x5D, 'PHYS', 'rel', 0)]

# P3 (verified: journal result 9; p3sig.py / p3build.py), narrowed after the scripted-paths audit: only the column rows
# (8-12) are doubled. Doubling the stopped rows (2-6) put rank 3 of a 3-soldier enemy patrol 2 squares off on both axes,
# so its waypoint test (fast_pyth <= 2, aisqbhv.c:583) failed and the patrol paused or halted. Stopped squads, the
# fallback rows (19-24) and the mission-start spawn (site C) stay as in 1996; B keeps vehicle columns, D stays.
_ROWS = [(0xC35B, 0), (0, 0), (-0x8000, 0x8000), (-0x8000, -0x8000), (0x8000, 0x8000), (0x8000, -0x8000), (0, -0x8000),
         (0, 0), (-0x4000, 0), (-0x8000, 0), (-0xC000, 0), (-0x10000, 0), (-0x14000, 0), (0, 0), (0, -0xA0000),
         (0, 0xA0000), (0x50000, -0x140000), (0x50000, 0x140000), (-0x50000, 0), (0, 0), (-0x4000, 0x4000),
         (-0x4000, -0x4000), (0x4000, 0x4000), (0x4000, -0x4000), (0, -0x4000)]
_NEW = [((x * 2, y * 2) if i in range(8, 13) else (x, y)) for i, (x, y) in enumerate(_ROWS)]
TABLE_OLD = b''.join(struct.pack('<2i', *r) for r in _ROWS)       # 200 bytes from 0x25AB88 (row 0: code's tail)
TABLE_NEW = b''.join(struct.pack('<2i', *r) for r in _NEW)
assert _NEW[:8] == _ROWS[:8] and _NEW[13:] == _ROWS[13:] and TABLE_OLD[:8] == TABLE_NEW[:8]
SIG_B = '8b9cd0........ 8b94d0........ b8 0000..00 668b4c2430 f7ea 0facd010 89da 89cb 89f9'   # +0x11: 0x0C / 0x06
SIG_C = '8b442410 8b98........ 8b90........ 8b8f........ 8bbf........ 01d9 01d7'              # dwords +6, +0xC
SIG_D = '8b4c24209931d029d06683f964..0583f8147e30'                                           # +0xD: 7F / 77

# mission_file_name (FFLoadMission: sprintf / strcpy of the mission file's name)
SIG_MIS = 'b8........ bf........ 31d2 31db be........ e8........ 8d542420 a3........ 57 8a06 8807 3c00'


def fill(tpl, fields, p):
    b = bytearray(tpl)
    for o, n, k, d in fields:
        v = p[n] - (p['CAVE'] + o + 4) if k == 'rel' else p[n] + d
        struct.pack_into('<I', b, o, v & 0xFFFFFFFF)
    return bytes(b)


# ------------------------------------------------------------------------------------------------ the memory
class _Mem:
    def __init__(self, g):
        self.g = g
        self.code = g.read(CODE_LO, CODE_HI - CODE_LO)
        _need(self.code is not None and len(self.code) == CODE_HI - CODE_LO, 'the code object does not read')

    def find(self, sig):
        return [CODE_LO + m.start() for m in _rx(sig).finditer(self.code)]

    def one(self, sig, what):
        h = self.find(sig)
        _need(len(h) == 1, '%s: %d hits' % (what, len(h)))
        return h[0]

    def rd(self, a, n):
        if CODE_LO <= a and a + n <= CODE_HI:
            return self.code[a - CODE_LO:a - CODE_LO + n]
        r = self.g.read(a, n)
        _need(r is not None and len(r) == n, 'unreadable %#x' % a)
        return r

    def u32(self, a):
        return _u32(self.rd(a, 4))


def _data(*vals):
    for v in vals:
        _need(DATA_LO <= v < DATA_HI, 'address %#x is not the relocated data' % v)


def _code(*vals):
    for v in vals:
        _need(CODE_LO <= v < CODE_HI, 'address %#x is not in the code' % v)


class Plan:
    """a patch: its sites, each 'orig' or 'ours', and the writes that would complete it (in order)"""

    def __init__(self, name):
        self.name, self.sites, self.writes, self.info, self.counters = name, [], [], {}, {}

    def site(self, label, addr, state, new):
        self.sites.append((label, addr, state))
        if state == 'orig':
            self.writes.append((label, addr, new))

    def state(self):
        st = {s for _, _, s in self.sites}
        return 'ours' if st == {'ours'} else 'orig' if st == {'orig'} else 'partial'


# ------------------------------------------------------------------------------------------------ P1
def plan_plants(m, count):
    P = Plan('plants')
    s1 = m.one(SIG_S1, 'P1 S1') + 9
    s2 = m.one(SIG_S2, 'P1 S2') + 0x10
    oi = m.one(SIG_OBJINT, 'ObjectInteraction')
    ti = m.one(SIG_TILEINT, 'ObjectTiledInteraction')
    cl = m.one(SIG_CALLER, 'ff_cache caller')
    pp = m.one(SIG_PHYS_PLAYER, 'player / phys_ent')
    sr = m.one(SIG_SHAPE_R, 'shape radius')
    fft = m.one(SIG_FFT, 'FF_terrain')
    ed = m.one(SIG_EDMS, 'EDMS ff_terrain')
    _need(_tgt(m.rd(ed + 0x14, 5), ed + 0x14) == fft, 'the EDMS call does not reach FF_terrain')
    _need(fft < s1 < s2 < fft + 0x1000, 'S1 / S2 are not in FF_terrain')
    cave = oi - P1_DEAD
    h = m.find(SIG_S3)
    _need(h in ([], [cave]), 'interact_29775C is not right before ObjectInteraction (%s)' % [hex(a) for a in h])
    p = dict(CAVE=cave, OBJINT=oi, TILEINT=ti, ENT=m.u32(oi + 0x1F), TT=m.u32(ti + 0x1D), CALLER=m.u32(cl + 0x0B),
             PLAYER=m.u32(pp + 9), PHYS_ENT=m.u32(pp + 0x11), SHAPE_R=m.u32(sr + 7), EDMS_RET=ed + 0x19)
    _data(p['ENT'], p['TT'], p['CALLER'], p['PLAYER'], p['PHYS_ENT'], p['SHAPE_R'], m.u32(cl + 0x12))
    blobs = {'': fill(P1S_TPL, P1S_FIELDS, p), 'count': fill(P1SC_TPL, P1SC_FIELDS, p),
             'old': fill(P1_TPL, P1_FIELDS, p), 'old count': fill(P1C_TPL, P1C_FIELDS, p)}
    want = 'count' if count else ''
    cur = m.rd(cave, P1_DEAD)
    sha = hashlib.sha256(cur).hexdigest()
    new = bytearray(cur)
    new[:len(blobs[want])] = blobs[want]
    if count: new[P1_CNT:P1_CNT + 4] = bytes(4)
    new[P1_SQUAD:P1_SQUAD + 8] = b'\xff' * 8
    new[P1_FLAG] = 0                    # (set after S1 / S2: install())
    new = bytes(new[:P1_FLAG + 1])
    if sha in P1_SHA.values():
        P.info['edition'] = [k for k, v in P1_SHA.items() if v == sha][0]
        P.site('cave', cave, 'orig', new)
        P.info['variant'] = want
    else:
        live = [k for k, b in blobs.items() if cur[:len(b)] == b]
        _need(live, 'interact_29775C holds unknown bytes (sha %s)' % sha[:16])
        P.site('cave', cave, 'ours', None)
        P.info['variant'] = live[0]
    t1 = _tgt(m.rd(s1, 5), s1)
    _need(t1 in (oi, cave), 'S1 calls %#x (neither ObjectInteraction nor the cave)' % t1)
    P.site('S1', s1, 'orig' if t1 == oi else 'ours', b'\xe8' + _rel(s1, cave))
    t2 = _tgt(m.rd(s2, 5), s2)
    _need(t2 in (ti, cave + P1_TILE), 'S2 calls %#x (neither ObjectTiledInteraction nor the cave)' % t2)
    P.site('S2', s2, 'orig' if t2 == ti else 'ours', b'\xe8' + _rel(s2, cave + P1_TILE))
    P.info.update(cave=cave, flag=cave + P1_FLAG, blob=blobs[P.info['variant']], params=p)
    if 'count' in P.info['variant']: P.counters['plants'] = cave + P1_CNT
    P.info['squad'] = None if 'old' in P.info['variant'] else cave + P1_SQUAD
    P.text = 'cave %#x, S1 %#x, S2 %#x, enable byte %#x' % (cave, s1, s2, cave + P1_FLAG)
    return P


# ------------------------------------------------------------------------------------------------ P2
def plan_unstick(m, count, ent=None, keep_away=True):
    P = Plan('unstick')
    cs = m.one(SIG_P2_CALL, 'P2 call site')
    site = cs + 6
    _data(m.u32(cs + 0x19))
    phys = m.one(SIG_PHYS, 'physics_2D467C (the jump)')
    _data(m.u32(phys + 0x1D), m.u32(phys + 0x2A))
    if ent is not None:
        _need((m.u32(phys + 0x1D), m.u32(phys + 0x2A)) == (ent + 1, ent + 2), 'the jump does not read the entities')
    h = m.find(SIG_P2C)
    _need(len(h) <= 1, 'P2c: %d hits' % len(h))
    if h:
        _need(_tgt(m.rd(h[0] + 0xF, 5), h[0] + 0xF) == phys, "the lost-target die does not call the jump")
    bo, bn = m.find(SIG_P2BS), m.find(SIG_P2BS_NEW)
    _need(len(bo) + len(bn) == 1, 'P2b-S: %d + %d hits' % (len(bo), len(bn)))
    bs = (bo + bn)[0]
    _data(m.u32(bs + 0x20))
    _code(_tgt(m.rd(bs + 0x24, 5), bs + 0x24))
    _data(m.u32(bs + 0x2F))
    jy = bs + 0x61
    _need(_rx(SIG_JY).match(m.rd(jy, 0x15)) is not None, 'the jitter y store is not after P2b-S')
    _data(m.u32(jy + 6))
    away = jy + 0x15 + struct.unpack('<b', m.rd(jy + 0x14, 1))[0]          # where both paths meet (0x24ED81)
    _need(bs + 0x3D <= away < bs + 0x100, 'the away point code is not where expected (%#x)' % away)
    newbs = bytes.fromhex('807e0d010f84') + struct.pack('<i', away - (bs + 8 + 6)) + bytes.fromhex(
        'bbff7f000031d28db6000000008d742600')
    assert len(newbs) == 27
    cave = bs - P2_CAVE_FROM_BS
    h = m.find(SIG_P2_CAVE)
    _need(h in ([], [cave]), 'ailow_24EA04 is not where expected (%s)' % [hex(a) for a in h])
    p = dict(CAVE=cave, PHYS=phys)
    blobs = {'': fill(P2_TPL, P2_FIELDS, p), 'count': fill(P2C_TPL, P2C_FIELDS, p)}
    want = 'count' if count else ''
    cur = m.rd(cave, P2_LEN)
    sha = hashlib.sha256(cur).hexdigest()
    if sha in P2_SHA.values():
        _need(_rx(SIG_P2_CAVE).fullmatch(cur) is not None, 'ailow_24EA04: signature')
        _data(*[_u32(cur, o) for o in _wild(SIG_P2_CAVE)])
        P.info['edition'] = [k for k, v in P2_SHA.items() if v == sha][0]
        new = bytearray(cur)
        new[:len(blobs[want])] = blobs[want]
        if count: new[P2_CNT_S:P2_CNT_J + 4] = bytes(8)
        P.site('cave', cave, 'orig', bytes(new))
        P.info['variant'] = want
    else:
        live = [k for k, b in blobs.items() if cur[:len(b)] == b]
        _need(live, 'ailow_24EA04 holds unknown bytes (sha %s)' % sha[:16])
        P.site('cave', cave, 'ours', None)
        P.info['variant'] = live[0]
    t = _tgt(m.rd(site, 5), site)
    _need(t in (phys, cave), 'the stuck check calls %#x (neither the jump nor the cave)' % t)
    P.site('call', site, 'orig' if t == phys else 'ours', b'\xe8' + _rel(site, cave))
    cur = m.rd(bs + 4, 27)
    _need(cur in (P2BS_OLD, newbs), 'P2b-S: unknown bytes')
    if keep_away or cur == newbs:
        P.site('P2b-S', bs + 4, 'orig' if cur == P2BS_OLD else 'ours', newbs)
    if P.info['variant'] == 'count':
        P.counters['sidestep'], P.counters['jump'] = cave + P2_CNT_S, cave + P2_CNT_J
    P.info.update(cave=cave, blob=blobs[P.info['variant']])
    P.text = 'cave %#x, call %#x, P2b-S %#x%s' % (cave, site, bs + 4, '' if keep_away or cur == newbs else ' (not written)')
    return P


# ------------------------------------------------------------------------------------------------ P3
def plan_spacing(m, d_on=True):
    P = Plan('spacing')
    to = [CODE_LO + x.start() for x in re.finditer(re.escape(TABLE_OLD), m.code)]
    tn = [CODE_LO + x.start() for x in re.finditer(re.escape(TABLE_NEW), m.code)]
    _need(len(to) + len(tn) == 1, 'formation table: %d + %d hits' % (len(to), len(tn)))
    ta = (to + tn)[0]
    b = m.one(SIG_B, 'P3 B (vehicle multiplier)')
    _need((m.u32(b + 3), m.u32(b + 10)) == (ta + 4, ta), 'P3 B does not read the table')
    d = m.one(SIG_D, 'P3 D (fallback test)')
    _need(0 < d - b < 0x400, 'P3 B and D are not in the same routine')
    cb, cd = m.rd(b + 0x11, 1)[0], m.rd(d + 0xD, 1)[0]
    _need(cb in (0x0C, 0x06) and cd in (0x7F, 0x77), 'P3 B / D: unknown bytes')
    # order: B, D, then the table last (only with the two)
    P.site('B', b + 0x11, 'orig' if cb == 0x0C else 'ours', b'\x06')
    if d_on or cd == 0x77:
        P.site('D', d + 0xD, 'orig' if cd == 0x7F else 'ours', b'\x77')
    P.site('A', ta + 8, 'orig' if to else 'ours', TABLE_NEW[8:])
    P.text = 'table %#x, B %#x, D %#x%s' % (ta + 8, b + 0x11, d + 0xD, '' if d_on or cd == 0x77 else ' (not written)')
    return P


# ------------------------------------------------------------------------------------------------ install
def mission_ran(m, ent=None, player=None):
    """(True / False, why): has a mission been loaded in this DOSBox session?"""
    s = m.one(SIG_MIS, "FFLoadMission's copy of the mission name")
    name, o1, o2 = m.u32(s + 6), m.u32(s + 1), m.u32(s + 0xF)
    _data(name, o1, m.u32(s + 0x1D))
    _need(o1 == o2, 'FFLoadMission: two buffers')
    nm = m.rd(name, 16)
    if nm[0]:
        return True, 'mission %s loaded (%#x)' % (nm.split(b'\0')[0].decode('ascii', 'replace'), name)
    if ent is not None and player is not None:
        pid = struct.unpack('<h', m.rd(player, 2))[0]
        if pid < 0 or pid >= NENT or m.rd(ent + 0x25 * pid, 1)[0]:
            return True, "the player's entity %d is in use (mission name %#x empty)" % (pid, name)
    return False, 'no mission yet (mission name %#x empty)' % name


state = {'flag': None, 'g': None, 'blob': None, 'cave': None, 'squad': None, 'mates': None}
_exit = {'registered': False}


def _track(g, pl, register_exit=True):
    """P1's cave is ours in this memory: its enable byte managed from now on (bridge exit, co-op guest, error)"""
    state.update(g=g, flag=pl.info['flag'], blob=pl.info['blob'], cave=pl.info['cave'],
                 squad=pl.info['squad'], mates=None)
    if register_exit and not _exit['registered']:
        atexit.register(shutdown)
        _exit['registered'] = True


def _flag_set(g, v):
    """P1's enable byte, only where the cave is ours (read again first). 'changed' / 'same' / None (not set)"""
    a = state['flag']
    if a is None: return None
    try:
        if g.read(state['cave'], 32) != state['blob'][:32]: return None
        if g.read(a, 1) == bytes([v]): return 'same'
        g.write(a, bytes([v]))
        return 'changed' if g.read(a, 1) == bytes([v]) else None
    except BaseException:
        return None


def shutdown():
    """the bridge ends: P1 off (its enable byte), nothing else touched"""
    if state['g'] is not None: _flag_set(state['g'], 0)


def squad(entities):
    """the player's squadmates (entity numbers), whom plants let through (P1's cave with its table, only where it is
    ours and on): written when they change. The bridge calls it once a second, with none outside a mission."""
    a = state['squad']
    new = tuple(sorted(int(e) for e in entities if 0 < e < NENT))[:4]
    if a is None or new == state['mates']: return
    if os.environ.get('TN_UNIT_SQUAD') == '0': new = ()
    try:
        if state['g'].read(state['cave'], 32) != state['blob'][:32]: return
        state['g'].write(a, struct.pack('<4H', *(new + (0xFFFF,) * (4 - len(new)))))
        state['mates'] = new
    except Exception:
        pass


def _find_off(g):
    """P1's cave found as plan_plants finds it (ObjectInteraction - 0x1C8, its bytes ours): its enable byte to 0.
    'changed' / 'same' / None (enable byte not set) / '' (no cave of ours in this memory). Writes nothing else."""
    try:
        pl = plan_plants(_Mem(g), False)
    except Refused:
        return ''
    if ('cave', pl.info['cave'], 'ours') not in pl.sites: return ''
    _track(g, pl, register_exit=False)
    return _flag_set(g, 0)


def disable(g, why, log=print):
    """a bridge that installs nothing (demo, co-op guest at start): if P1's code is already in from an earlier bridge
    (its exit skipped, or an install cut short), its enable byte to 0. Nothing else written; never raises."""
    try:
        r = _find_off(g)
        msg = {'': '', 'changed': '; plants code found, switched off', 'same': '; plants code found, already off'}.get(
            r, '; plants code found, ENABLE BYTE NOT SET')
    except KeyboardInterrupt:
        raise
    except BaseException as ex:
        msg = '; plants: cannot check (%r)' % (ex,)
    line = 'units: nothing installed (%s)%s' % (why, msg)
    try:
        log(line, flush=True)
    except TypeError:
        log(line)
    return line


def coop_started(g, log=print):
    """a co-op guest joined after the start (the viewer's Host online): P1 off for the rest of the session, as a
    bridge started with a guest never installs it (P2 / P3 stay: code is never taken out in a session)"""
    try:
        r = _flag_set(g, 0) if state['flag'] is not None else _find_off(g)
    except KeyboardInterrupt:
        raise
    except BaseException:
        r = None
    if r == 'changed':
        log('units: plants switched off (co-op guest)', flush=True)
    elif r is None:
        log('units: plants enable byte NOT SET to 0 (co-op guest)', flush=True)


def _sw(env, k, on='1'):
    return env.get(k, on) != '0'


def install(g, env=None, log=print, register_exit=True):
    """once per bridge start. Returns {'line': the start line, 'patches': {name: result}, 'counters': {...}}"""
    env = os.environ if env is None else env
    want = {'plants': _sw(env, 'TN_UNIT_PLANTS'), 'unstick': _sw(env, 'TN_UNIT_UNSTICK', '0'),
            'spacing': _sw(env, 'TN_UNIT_SPACING', '0')}
    count = env.get('TN_UNIT_COUNT') == '1'
    away, d_on = _sw(env, 'TN_UNIT_UNSTICK_AWAY'), _sw(env, 'TN_UNIT_SPACING_D')
    res, counters, done = {}, {}, []
    out = {'patches': res, 'counters': counters, 'written': done}
    todo, written = [], {}                    # (also for the error line)
    try:
        m = _Mem(g)
        plans = {}
        for name, mk in (('plants', lambda: plan_plants(m, count)),
                         ('unstick', lambda: plan_unstick(m, count, plans['plants'].info['params']['ENT']
                                                          if 'plants' in plans else None, away)),
                         ('spacing', lambda: plan_spacing(m, d_on))):
            try:
                plans[name] = mk()
            except Refused as ex:
                res[name] = 'skipped: %s' % ex
        eds = {pl.info['edition'] for pl in plans.values() if 'edition' in pl.info}
        if len(eds) > 1:
            for n in ('plants', 'unstick'):
                if n in plans: del plans[n]; res[n] = 'skipped: the dead routines are of two builds %s' % sorted(eds)
        pp = plans['plants'].info['params'] if 'plants' in plans else {}

        def check_mission():
            try:
                return mission_ran(m, pp.get('ENT'), pp.get('PLAYER'))
            except Refused as ex:
                return True, 'cannot tell whether a mission ran (%s)' % ex
        ran, why = check_mission()
        pl = plans.get('plants')
        if pl is not None and ('cave', pl.info['cave'], 'ours') in pl.sites:
            _track(g, pl, register_exit)       # (its enable byte may be 1 from a bridge whose exit was skipped)
        # what to write: whole patches only, caves first, call sites next, the table last
        for name in ('plants', 'unstick', 'spacing'):
            pl = plans.get(name)
            if pl is None: continue
            st = pl.state()
            if st == 'ours':
                res[name] = 'already in place (%s)' % pl.text
            elif not want[name]:
                res[name] = 'skipped: off' + (' (part of it is in place: %s)' % pl.text if st == 'partial' else '')
                continue
            elif ran:
                res[name] = 'skipped: %s, its code %s' % (why, 'only partly in place' if st == 'partial' else 'not ours')
                continue
            else:
                todo.append(pl)
            counters.update(pl.counters)
        order = []
        for pl in todo:                       # (caves of P1 / P2 first)
            order += [(pl, w) for w in pl.writes if w[0] == 'cave']
        for pl in todo:
            order += [(pl, w) for w in pl.writes if w[0] != 'cave']
        failed, stopped, rechecked = set(), None, False
        for pl, (label, addr, data) in order:
            if pl.name in failed: continue
            if label != 'cave' and not rechecked:   # (a mission loading meanwhile: no call site written)
                rechecked = True
                ran2, why2 = check_mission()
                if ran2:
                    stopped = why2
                    break
            g.write(addr, data)
            back = g.read(addr, len(data))
            if back != data:
                failed.add(pl.name)
                res[pl.name] = 'FAILED: %s at %#x did not read back (stopped there%s)' % (
                    label, addr, '; written: ' + ', '.join(written[pl.name]) if written.get(pl.name) else '')
                continue
            done.append('%s %s %#x' % (pl.name, label, addr))
            written.setdefault(pl.name, []).append(label)
            if pl.name == 'plants' and label == 'cave':
                _track(g, pl, register_exit)   # (written with its enable byte at 0)
        for pl in todo:
            if pl.name in failed: continue
            if stopped:
                res[pl.name] = 'STOPPED before its call sites (written: %s)' % (
                    ', '.join(written.get(pl.name, [])) or 'nothing')
            else:
                res[pl.name] = ('installed (%s)' if pl.state() == 'orig' else 'completed (%s)') % pl.text
        # P1's enable byte: the only switch, wherever its cave was ours before (S1 / S2 may then call it, even half put
        # in) or it went in whole now; a cave written now with S1 / S2 not both in keeps its 0
        pl = plans.get('plants')
        if pl is not None and ((pl in todo and 'plants' not in failed and not stopped)
                               or ('cave', pl.info['cave'], 'ours') in pl.sites):
            if _flag_set(g, 1 if want['plants'] else 0):
                res['plants'] += ', on' if want['plants'] else ', switched off (TN_UNIT_PLANTS=0)'
            else:
                res['plants'] += ', ENABLE BYTE NOT SET'
        elif pl is not None and pl in todo and state['flag'] is not None:
            res['plants'] += ', enable byte %s' % ('0' if _flag_set(g, 0) else 'NOT SET')
        elif pl is not None and pl not in todo and pl.state() == 'partial':
            res['plants'] += ' (WARNING: S1 / S2 call a cave that is not there)'
        # read everything back
        for pl in plans.values():
            if pl.name in res and (res[pl.name].startswith(('installed', 'completed', 'already'))):
                again = {'plants': lambda: plan_plants(_Mem(g), count),
                         'unstick': lambda: plan_unstick(_Mem(g), count, keep_away=away),
                         'spacing': lambda: plan_spacing(_Mem(g), d_on)}
                try:
                    st = again[pl.name]().state()
                except Refused as ex:
                    st = 'unreadable: %s' % ex
                if st != 'ours':
                    res[pl.name] += ' - READ BACK: %s' % st
        out['mission'] = why + (', then %s during the install' % stopped if stopped else '')
    except KeyboardInterrupt:
        raise
    except BaseException as ex:                # (nothing more is written but P1 off; the bridge goes on)
        out['error'] = repr(ex)
        for pl in todo:
            if pl.name in res: continue
            w = written.get(pl.name, [])
            res[pl.name] = ('%s (%s)' % ('installed' if pl.state() == 'orig' else 'completed', pl.text)
                            if len(w) == len(pl.writes) else 'INTERRUPTED (written: %s)' % (', '.join(w) or 'nothing'))
        if state['flag'] is not None:          # P1's cave is ours here: off, whatever was written of the rest
            r = _flag_set(g, 0)
            res['plants'] = res.get('plants', '-') + (', enable byte 0' if r else ', ENABLE BYTE NOT SET')
    line = 'units: ' + ' | '.join('%s %s' % (k, res.get(k, '-')) for k in ('plants', 'unstick', 'spacing'))
    if counters:
        line += ' | counters: ' + ', '.join('%s %#x' % kv for kv in sorted(counters.items()))
    if 'mission' in out: line += ' | ' + out['mission']
    if 'error' in out:
        line += ' | ERROR %s: nothing more written%s%s' % (
            out['error'], " but P1's enable byte" if state['flag'] is not None else '',
            (' (written before: %s)' % ', '.join(done)) if done else '')
    out['line'] = line
    try:
        log(line, flush=True)
    except TypeError:
        log(line)
    return out
