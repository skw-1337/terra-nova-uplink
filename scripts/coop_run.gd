# The co-op guest's run: his own launcher's "Run instead of Bound" (TN_RUN; his settings are his, not the host's), told
# to the host's bridge every 2 s on the play port as 'GRUN' + flags (bit 0: run). Online it goes through both
# coop_net.gd as his other input. The bridge (live/coop_run.py) runs his suit while he holds Shift when the host's
# TN+ coop build allows it (coop7); an older bridge ignores the packet, and his Shift stays the game's Bound.
extends Node

const EVERY := 2.0
var hud: Node                          # coop_hud.gd: its lobby's socket to the play port
var run := OS.get_environment("TN_RUN") == "1"
var t := EVERY                         # (the first one at once)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # (said on, whatever his window shows)


func _process(delta: float) -> void:
	t += delta
	if t < EVERY or hud == null or hud.lobby == null:
		return
	t = 0.0
	hud.lobby.out.put_packet(PackedByteArray([0x47, 0x52, 0x55, 0x4E, 1 if run else 0]))   # 'GRUN'
