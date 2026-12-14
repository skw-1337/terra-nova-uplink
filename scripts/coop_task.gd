# Co-op: the guest's specialist task, shown in both windows (live/coop_task.py). The host's bridge reads it in the
# game (the AI group of the suit the guest drives: the task the host ordered, its state, the game's own timer) and
# sends 'GTK' to the guest's window (coop_hud.gd: online through the host window's coop_net.gd) and 'GTSK' to the
# host's (viewer.gd), 4 a second while there is something to show:
#   version 1 (u8) + state (u8: 0 none, 1 go there, 2 near: press the key, 3 at work, 4 done, 5 the key pressed but the
#   game did not start it, 6 cut short, 7 the time ran out but the game skipped it: target or worker gone) + the task's code (u8) + progress (u16, per mille) + seconds left (u16, tenths)
#   + the key's name (u8 length + ASCII)
# A dark box at the top of the window, under the modes' notice (mode_toast.gd): what the task is and what to do, and a
# bar while the game counts the work. The guest reads "Repair: walk to the target", "... press K", "Repair 40 %"; the
# host reads the same about his teammate ("Guest: Repair 40 %"). Hidden when no packet came for STALE_S, in photo mode,
# and with state 0. TN_COOP_TASK=0 on the host: no packet, nothing shown.
# On a French game the texts are French ("Réparation : appuyez sur K"): each window its own game's language, as the
# subtitles and the pause note (viewer.gd _own_french: its RESGAME.RES items; the guest's coop_hud.gd is the viewer's
# child, so the box asks the first parent that has it).
extends CanvasLayer

const BLUE := Color8(61, 139, 240)
const ORANGE := Color8(232, 134, 42)
const GREEN := Color8(90, 200, 110)
const RED := Color8(220, 80, 70)
const STALE_S := 1.5
const NAMES := {0x34: "Repair", 0x19: "Place charge", 0x42: "Place charge", 0x3C: "Electronics", 0x3D: "Electronics",
		9: "Fly aircraft"}
const NAMES_FR := {0x34: "Réparation", 0x19: "Pose de charge", 0x42: "Pose de charge", 0x3C: "Électronique",
		0x3D: "Électronique", 9: "Pilotage"}

var v: Node
var host := false                      # the host's window: about his teammate
var box: PanelContainer
var label: Label
var bar: ProgressBar
var sb: StyleBoxFlat
var seen := -100.0
var clock := 0.0
var st := {"state": 0, "code": 0, "permille": 0, "left": 0, "key": "K"}
var fr := -1                           # this window's game in French (1) or not (0); -1 not asked yet


# the packet's body from offset off (after its tag); false: too short or another version
static func parse(pk: PackedByteArray, off: int) -> Dictionary:
	if pk.size() < off + 8 or pk[off] != 1:
		return {}
	var n: int = pk[off + 7]
	if pk.size() < off + 8 + n:
		return {}
	return {"state": int(pk[off + 1]), "code": int(pk[off + 2]), "permille": pk.decode_u16(off + 3),
			"left": pk.decode_u16(off + 5), "key": pk.slice(off + 8, off + 8 + n).get_string_from_ascii()}


# what the box says for a state (host: about the guest; french: the window's game is the French one)
static func text(s: Dictionary, for_host: bool, french := false) -> String:
	if french:
		return text_fr(s, for_host)
	var what: String = NAMES.get(int(s.get("code", 0)), "Task")
	var who := "Guest: " if for_host else ""
	match int(s.get("state", 0)):
		1:
			return who + what + (": he must walk to the target" if for_host else ": walk to the target")
		2:
			return who + what + (": near the target (his key %s)" % s["key"] if for_host else ": press %s" % s["key"])
		3:
			return who + what + "  %d %%  (%.1f s)" % [int(s["permille"]) / 10, int(s["left"]) / 10.0]
		4:
			return who + what + ": done"
		5:
			return who + what + (": not started, closer to the target" if not for_host else ": not started yet")
		6:
			return who + what + ": cut short"
		7:
			return who + what + ": target lost, not done"
	return ""


static func text_fr(s: Dictionary, for_host: bool) -> String:
	var what: String = NAMES_FR.get(int(s.get("code", 0)), "Tâche")
	var who := "Invité : " if for_host else ""
	match int(s.get("state", 0)):
		1:
			return who + what + (" : il doit aller à la cible" if for_host else " : allez jusqu'à la cible")
		2:
			return who + what + (" : près de la cible (sa touche %s)" % s["key"] if for_host else " : appuyez sur %s" % s["key"])
		3:
			return who + what + ("  %d %%  (%.1f s)" % [int(s["permille"]) / 10, int(s["left"]) / 10.0]).replace(".", ",")
		4:
			return who + what + " : terminé"
		5:
			return who + what + (" : pas lancé, approchez-vous de la cible" if not for_host else " : pas encore lancé")
		6:
			return who + what + " : interrompu"
		7:
			return who + what + " : cible perdue, non fait"
	return ""


# this window's game in French: the first parent that knows it (viewer.gd _own_french), asked once
func _french() -> bool:
	if fr < 0:
		fr = 0
		var n := get_parent()
		while n != null:
			if n.has_method("_own_french"):
				fr = 1 if n._own_french() else 0
				break
			n = n.get_parent()
	return fr == 1


func _ready() -> void:
	v = get_parent()
	layer = 20
	box = PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.visible = false
	sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.07, 0.07, 0.78)
	sb.set_corner_radius_all(8)
	box.add_theme_stylebox_override("panel", sb)
	add_child(box)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(col)
	label = Label.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = 600
	label.add_theme_font_override("font", f)
	label.add_theme_color_override("font_color", Color(0.93, 0.95, 0.93))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(label)
	bar = ProgressBar.new()
	bar.min_value = 0
	bar.max_value = 1000
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bar)


func feed(pk: PackedByteArray, off: int) -> void:
	var s := parse(pk, off)
	if s.is_empty():
		return
	st = s
	seen = clock
	_show()


func _show() -> void:
	if box == null:
		return
	var t := text(st, host, _french())
	if t == "" or clock - seen > STALE_S or _photo():
		box.visible = false
		return
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var k := clampf(vs.y / 1080.0, 0.75, 2.2)
	var state := int(st["state"])
	var accent: Color = GREEN if state == 4 else RED if state == 5 or state == 6 or state == 7 else BLUE if not host else ORANGE
	sb.border_color = Color(accent, 0.9)
	sb.set_border_width_all(0)
	sb.border_width_left = maxi(2, roundi(3 * k))
	sb.border_width_right = sb.border_width_left
	sb.content_margin_left = 14 * k
	sb.content_margin_right = 14 * k
	sb.content_margin_top = 5 * k
	sb.content_margin_bottom = 6 * k
	label.add_theme_font_size_override("font_size", maxi(12, roundi(17 * k)))
	label.text = t
	bar.visible = state == 3 or state == 4
	bar.value = int(st["permille"]) if state == 3 else 1000
	bar.custom_minimum_size = Vector2(220 * k, maxf(6.0, 8 * k))
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	bar.add_theme_stylebox_override("fill", fill)
	box.visible = true
	box.reset_size()
	box.size = box.get_combined_minimum_size()
	box.position = Vector2(roundf(vs.x * 0.5 - box.size.x * 0.5), roundf(vs.y * 0.16))


func _process(delta: float) -> void:
	clock += delta
	if box != null and box.visible and (clock - seen > STALE_S or _photo()):
		box.visible = false


func _photo() -> bool:
	if v == null:
		return false
	var p = v.get("photo_on")
	return p is bool and p
