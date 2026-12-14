# Co-op: the vote to skip one of the game's videos, in both windows (live/coop_skip.py: the host's bridge runs it and
# skips the video in his game once both players have pressed). A small line at the bottom of the window, over the
# video: "Press SPACE to skip the video  0/2", then who is waited for, "Skipping...", or "This video can't be skipped"
# (the game plays some of its videos to their end whatever is pressed).
# Host: made by coop_net.gd, fed the bridge's 'SKP' as they go by to the guest; his presses are the bridge's to read
# (his keys and buttons go to the game through it: SPACE, Enter or the left button is his vote there).
# Guest: made by host_state.gd, fed the 'SKP' its coop_net.gd passes on; his vote here (SPACE, Enter or the gamepad's
# A, while the line shows, Uplink's menu is closed and nothing of coop_net.gd's has the keys: its chat or search; never a
# click, which only focuses the window or clicks the chat) goes to the host as 'SKV' through his window's
# play port (coop_net.gd sends it reliable). Said again twice a second while the vote is open (a lost or late one
# changes nothing: the host counts each vote once, by its number), and 'SKV' + 0 + 0 every 2 s while the host is heard:
# the host then knows this window votes (an older guest's never says it: the host skips alone, as before).
extends Node

const PLAY_PORT := 47834
const OPEN := 1
const HOST := 2
const GUEST := 4
const SENT := 8
const CANT := 16
const ALONE := 32                                   # the host skipped alone (his vote key twice, or Esc held)
const FREE := 64                                    # held long enough: the host's own press skips it, as before
const BLUE := Color8(61, 139, 240)
const ORANGE := Color8(232, 134, 42)
const STALE := 1.5                                  # no 'SKP' that long: the line goes (the host's window closed...)
const CANT_S := 3.0

var v: Node                                         # the viewer (Uplink's menu: not while it is open)
var host_side := false
var mate := ""                                      # host: the guest's name
var play_port := PLAY_PORT                          # (tests: another port)
var host_heard := Callable()                        # guest: true while the host's game is heard (host_state.gd)
var out := PacketPeerUDP.new()
var layer: CanvasLayer
var label: Label
var num := 0                                        # the vote's number (0: none open)
var flags := 0
var name_ := ""
var seen := -100.0
var clock := 0.0
var voted := 0                                      # guest: the vote he pressed for
var said_t := -100.0
var beat_t := -100.0
var cant_t := -100.0
var cant_of := 0


func _ready() -> void:
	if v == null:
		v = get_parent().get("v") if get_parent().get("v") != null else get_parent()
	out.set_dest_address("127.0.0.1", play_port)
	layer = CanvasLayer.new()
	layer.layer = 28                                # over the guest's video (coop_movie.gd 27), under Uplink's menu
	add_child(layer)
	label = Label.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = 600
	label.add_theme_font_override("font", f)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.visible = false
	layer.add_child(label)


# 'SKP' + version + number (u16) + flags (u8) + the video (8 bytes)
func feed(pk: PackedByteArray) -> void:
	if pk.size() < 15 or pk.slice(0, 3).get_string_from_ascii() != "SKP" or pk[3] < 1:
		return
	var n := pk.decode_u16(4)
	var fl: int = pk[6]
	seen = clock
	if fl & CANT and n != cant_of:
		cant_of = n
		cant_t = clock
	if fl & OPEN == 0:
		num = 0
		flags = 0
		return
	if n != num:
		num = n
		voted = 0
		said_t = -100.0                             # (a new vote: his window says at once that it sees it)
	flags = fl
	name_ = pk.slice(7, 15).get_string_from_ascii()


func _open() -> bool:
	return num != 0 and flags & OPEN != 0 and clock - seen < STALE


func _menu_open() -> bool:
	var m = v.get("uplink_menu") if v != null else null
	return m != null and m.has_method("is_open") and m.is_open()


# coop_net.gd's chat or search has the keys (as uplink_menu.gd _typing): his Enter or SPACE is typed there, no vote
func _typing() -> bool:
	if v == null:
		return false
	for n in v.get_children():
		if n.has_method("wants_keys") and n.wants_keys():
			return true
	return false


func _input(event: InputEvent) -> void:
	if host_side or not _open() or (flags & (SENT | CANT | ALONE)) != 0 or voted == num or _menu_open() or _typing():
		return
	var press := false
	if event is InputEventKey and event.pressed and not event.echo:
		press = event.physical_keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
	elif event is InputEventJoypadButton and event.pressed:
		press = event.button_index == JOY_BUTTON_A
	if press:
		voted = num
		_say()
		print("coop skip: vote %d, pressed (%s)" % [num, name_])


func _say() -> void:
	said_t = clock
	out.put_packet(vote_packet(num, voted == num and num != 0))


static func vote_packet(n: int, want: bool) -> PackedByteArray:
	var b := "SKV".to_ascii_buffer()
	b.resize(6)
	b.encode_u16(3, n & 0xFFFF)
	b[5] = 1 if want else 0
	return b


# the line's words ("" none)
static func words(fl: int, host: bool, mate_name: String) -> String:
	if fl & CANT:
		return "This video can't be skipped."
	if fl & OPEN == 0:
		return ""
	if fl & ALONE:
		return "You skipped the video." if host else "The host skipped."
	var n := (1 if fl & HOST else 0) + (1 if fl & GUEST else 0)
	if fl & SENT:
		return "Skipping...   %d/2" % n if n == 2 else "Skipping..."
	var other := (mate_name if mate_name != "" else "your friend") if host else "the host"
	var key := "SPACE" if host else "SPACE (pad: A)"
	var mine := fl & (HOST if host else GUEST) != 0
	var theirs := fl & (GUEST if host else HOST) != 0
	if fl & FREE:
		return "Press SPACE to skip the video" if host else "The host can skip the video now"
	if mine:
		return "Waiting for %s to skip   %d/2%s" % [other, n, "   (SPACE again: skip alone)" if host else ""]
	if theirs:
		return "%s wants to skip: press %s   %d/2" % [other if host else "The host", key, n]
	return "Press %s to skip the video   0/2" % key


func _process(delta: float) -> void:
	clock += delta
	if num != 0 and clock - seen >= STALE:
		num = 0                                     # (the host's line gone: his press forgotten with it, never counted
		voted = 0                                   # for a vote of the same number from a bridge started again)
		flags = 0
	if not host_side:
		if _open():
			if clock - said_t >= 0.5:
				_say()
		elif clock - beat_t >= 2.0 and (not host_heard.is_valid() or bool(host_heard.call())):
			beat_t = clock
			out.put_packet(vote_packet(0, false))
	var fl := flags if _open() else 0
	if fl & OPEN and voted == num and num != 0 and not host_side:
		fl |= GUEST                                 # (his own press shown at once, before the host's answer)
	if clock - cant_t < CANT_S and clock - seen < STALE + CANT_S:
		fl |= CANT
	var t := words(fl, host_side, mate)
	if label == null:
		return                                      # (not in a tree yet: nothing to show)
	label.visible = t != ""
	if t == "":
		return
	label.text = t
	var vs: Vector2 = get_viewport().get_visible_rect().size
	var k := clampf(vs.y / 1080.0, 0.7, 2.2)
	label.add_theme_font_size_override("font_size", maxi(12, roundi(22 * k)))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.10, 0.094, 0.88)
	sb.border_color = ORANGE if (fl & (HOST | GUEST)) != 0 and (fl & (SENT | CANT)) == 0 else BLUE
	sb.border_width_top = maxi(2, roundi(3 * k))
	sb.set_corner_radius_all(roundi(4 * k))
	sb.content_margin_left = 18 * k
	sb.content_margin_right = 18 * k
	sb.content_margin_top = 8 * k
	sb.content_margin_bottom = 8 * k
	label.add_theme_stylebox_override("normal", sb)
	label.reset_size()
	label.position = Vector2(roundf((vs.x - label.size.x) * 0.5), roundf(vs.y * 0.9 - label.size.y))
