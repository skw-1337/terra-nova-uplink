# Coop lobby, the guest's side of the game's Mission Outfitting screen. The host's live/coop_lobby.py sends 'GLB' +
# JSON twice a second (through coop_hud.gd): the 4 squad columns (pilot, suit, weapons, ASF), the pilots and their
# status, the items the mission allows (with the game's spec lines) and the suits each can go with, the screen's
# palette, the operation's name and note, its mission file, the column the host clicked last, ready and the chat.
# The guest takes a teammate's column (2 to 4), picks its pilot and loadout; each choice goes to the host's bridge
# as 'L' + JSON on the play port (127.0.0.1:47834, online through coop_net.gd), which checks it against the game's
# rules and writes it: the host sees it at once on his own outfitting screen, with the guest's Steam name and face
# on that column. In a mission, the guest gets that teammate. The host can lock the column.
# Drawn like the game's screen: the pilots' portraits (RESBASE.RES 211, 128 x 128, in the screen's palette), blue
# plates for the AI, red for the players, both players' Steam names and avatars, the link; the game's menu sounds
# (RESSOUND.RES 1937 open, 1927 pick); a briefing panel with the mission's map from above; 3 saved loadouts.
# While the host watches the briefing, its text (host_state.gd, set_briefing) goes in that panel, under the columns:
# over the window it covered the columns and the loadout (13/12/2026). A pilot the mission placed itself (red on the
# game's screen, the column's "fixed") can't be changed; a one-man mission has no loadout nor READY of his.
# Covered (the host's video over the window, coop_movie.gd, which lets the clicks through) it takes no click nor key:
# a click there to skip the video was a click on LEAVE or READY under it (13/12/2026: READY lost as mission 5 began,
# column 3 left as mission 8 began, the guest then drove the squad's first suit). Hidden once the host's mission is
# launching (host_state.gd LAUNCH): nothing of it is his to change any more (the host's bridge refuses it too,
# coop_lobby.py launching), and it flashed for 4 frames between the launch's video and the loading screen.
# The host's line (where his game is, host_state.gd) has its own row under the title while the lobby is up: floating
# over the window it covered the orange help line and the READY badge (13/12/2026).
# Before the host's outfitting screen, the squad table may have no column on (the mission before's, not set yet): no
# columns then, nor a loadout of placeholder gear, but a line that the columns come with his outfitting screen.
extends CanvasLayer

const LGRes = preload("res://scripts/lgres.gd")
const TNObjects = preload("res://scripts/tn_objects.gd")
const PLAY_PORT := 47834
const TIMEOUT := 3.0
const SLOT_NAMES := ["Left arm 1", "Left arm 2", "Right arm 1", "Right arm 2"]
const STATUS_SHORT := ["", "Injured", "Away", "In squad"]
const PORTRAITS := 211               # RESBASE.RES: 33 portraits, by pilot (the names' order, RESGAME 364)
const SND_OPEN := 1937               # RESSOUND.RES: the outfitting screen's sounds (0x2B9A4B, 0x2B98E1)
const SND_PICK := 1927
const LOADOUTS := "user://coop_loadouts.json"
var loadouts_file := LOADOUTS        # (live/test_coop_lobby.gd points it at its own file)

const BG := Color(0.02, 0.035, 0.04, 0.97)
const PANEL := Color(0.05, 0.08, 0.09)
const FRAME := Color(0.24, 0.32, 0.35)
const FRAME_HI := Color(0.95, 0.70, 0.19)
const BLUE := Color(0.11, 0.22, 0.80)
const RED := Color(0.75, 0.12, 0.09)
const GREEN := Color(0.10, 0.55, 0.22)
const AMBER := Color(0.95, 0.70, 0.19)
const TEXT := Color(0.90, 0.93, 0.92)
const DIM := Color(0.50, 0.58, 0.58)
const LED_OK := Color(0.35, 1.0, 0.45)
const LED_WARN := Color(1.0, 0.75, 0.25)
const LED_BAD := Color(1.0, 0.35, 0.3)

var out := PacketPeerUDP.new()
var play_port := PLAY_PORT          # tests: another port
var st := {}
var last := -100.0
var clock := 0.0
var shown := false
var built_sig := ""
var chat_seen := -1
var pal := PackedColorArray()
var portraits := {}                 # pilot -> texture (in the palette last received)
var base_res = null
var sound_res = null
var sounds := {}
var player: AudioStreamPlayer
var mate_name := "Host"
var mate_face: Texture2D
var self_name := "You"
var self_face: Texture2D
var msn_asked := ""

var root: Control
var title: Label
var info: Label
var link_led: ColorRect
var link_label: Label
var cols_box: HBoxContainer
var picker: HBoxContainer
var pilots_list: ItemList
var suit_opt: OptionButton
var slot_opts := []
var asf_opt: OptionButton
var asf_note: Label
var spec_label: Label
var ready_btn: Button
var save_btns := []
var load_btns := []
var brief_title: Label
var note_label: Label
var chat_log: Label
var chat_edit: LineEdit
var map_view: SubViewport
var map_cam: Camera3D
var map_rect: TextureRect
var loadout_panel: Control
var brief_scroll: ScrollContainer
var brief_text: Label
var busy := false                      # filling the controls: their signals are not choices
# The host can't start the mission while we are not READY (his bridge keeps his Outfit Complete from his game:
# coop_lobby.py start_hold). The state's 'hold' says it ("ready": our column, not READY; "column": none taken yet in
# a mission for more); its 'refused' counts the host's tries: READY flashes a few seconds at each new one
var refused_seen := -1                 # (-1: no state yet: a count already there is not a new try)
var flash_until := -100.0
const FLASH_S := 4.0
var host_line: Label                   # where the host's game is (host_state.gd set_host_line), under the title
var shield: Control                    # over the lobby while it is covered (_covered): its clicks stop there
var covered := false
# The mouse's arrow, made visible as the lobby shows: not while the host's video covers it (coop_movie.gd hides the
# arrow over its video; forced visible here it showed over the video; v5.6 review, 14/12/2026): once it no longer does
var pointer_due := false
var join_t := -100.0                   # our last TAKE THIS COLUMN: a LEAVE right after it is the same double click
const LEAVE_AFTER_JOIN := 1.0          # (the column's card is built again with LEAVE where TAKE was)
const HOST_LAUNCH := 8                 # host_state.gd LAUNCH
const MAP_CAM_Y := 2000.0              # the briefing map's camera: over any ground (at 200 it showed a plain square)
var map_ok := false                    # the map loaded is this mission's: the briefing's view of it shown


func _ready() -> void:
	layer = 20
	out.set_dest_address("127.0.0.1", play_port)
	player = AudioStreamPlayer.new()
	player.volume_db = -6.0
	add_child(player)
	root = PanelContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_stylebox_override("panel", _box(BG, FRAME, 0))
	add_child(root)
	var m := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + s, 12)
	root.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)
	# top bar: the screen's title and the operation, the link to the host
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _box(Color(0, 0, 0), FRAME, 2, 6))
	v.add_child(bar)
	var bh := HBoxContainer.new()
	bar.add_child(bh)
	title = _label("M I S S I O N   O U T F I T T I N G", 20, TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(title)
	var link := HBoxContainer.new()
	link.add_theme_constant_override("separation", 8)
	bh.add_child(link)
	link_led = ColorRect.new()
	link_led.custom_minimum_size = Vector2(12, 12)
	link_led.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	link.add_child(link_led)
	link_label = _label("", 15, DIM)
	link.add_child(link_label)
	var room := Control.new()
	room.custom_minimum_size = Vector2(90, 0)       # the window's fps counter, top right
	link.add_child(room)
	host_line = _label("", 15, Color.WHITE)
	var hsb := _box(Color(0.05, 0.10, 0.094, 0.88), Color8(61, 139, 240), 0, 4)
	hsb.border_width_bottom = 2
	host_line.add_theme_stylebox_override("normal", hsb)
	host_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	host_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host_line.visible = false
	v.add_child(host_line)
	info = _label("", 15, AMBER)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info)
	cols_box = HBoxContainer.new()
	cols_box.add_theme_constant_override("separation", 10)
	v.add_child(cols_box)
	# under the columns: personnel, loadout, briefing
	picker = HBoxContainer.new()
	picker.add_theme_constant_override("separation", 10)
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(picker)
	_build_personnel()
	_build_loadout()
	_build_briefing()
	shield = Control.new()                          # (over everything of the lobby, in its own layer)
	shield.mouse_filter = Control.MOUSE_FILTER_STOP
	shield.visible = false
	root.add_child(shield)
	root.visible = false


func _panel(t: String, stretch: float) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(PANEL, FRAME, 2, 8))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = stretch
	picker.add_child(p)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 4)
	p.add_child(pv)
	pv.add_child(_label(t, 14, AMBER))
	return pv


func _build_personnel() -> void:
	var pv := _panel("REVIEW PERSONNEL", 1.0)
	pilots_list = ItemList.new()
	pilots_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pilots_list.fixed_icon_size = Vector2i(24, 24)
	pilots_list.add_theme_stylebox_override("panel", _box(Color(0, 0, 0), FRAME, 1, 4))
	pilots_list.add_theme_color_override("font_color", TEXT)
	pilots_list.add_theme_color_override("font_disabled_color", DIM)
	pilots_list.add_theme_font_size_override("font_size", 14)
	pilots_list.item_selected.connect(_on_pilot)
	pilots_list.focus_mode = Control.FOCUS_NONE      # (its arrow keys pick a pilot: never a key meant for a video)
	pv.add_child(pilots_list)


func _build_loadout() -> void:
	var lvb := _panel("LOADOUT", 1.2)
	loadout_panel = lvb.get_parent()
	var lv := GridContainer.new()
	lv.columns = 2
	lv.add_theme_constant_override("h_separation", 8)
	lv.add_theme_constant_override("v_separation", 2)
	lvb.add_child(lv)
	lv.add_child(_label("Suit", 14, DIM))
	suit_opt = _option()
	suit_opt.item_selected.connect(func(i): _send_item("suit", suit_opt, i))
	lv.add_child(suit_opt)
	for k in 4:
		lv.add_child(_label(SLOT_NAMES[k], 14, DIM))
		var o := _option()
		o.item_selected.connect(func(i): _on_weapon(k, i))
		slot_opts.append(o)
		lv.add_child(o)
	lv.add_child(_label("A.S.F.", 14, DIM))
	asf_opt = _option()
	asf_opt.item_selected.connect(func(i): _send_item("asf", asf_opt, i))
	lv.add_child(asf_opt)
	asf_note = _label("", 11, DIM)
	lvb.add_child(asf_note)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spec_label = _label("", 11, Color(0.72, 0.8, 0.78))
	spec_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lvb.add_child(spec_label)
	lvb.add_child(gap)
	var fav := HBoxContainer.new()
	fav.add_theme_constant_override("separation", 4)
	lvb.add_child(fav)
	fav.add_child(_label("Saved", 13, DIM))
	for n in 3:
		var sb := _small_button("SAVE %d" % (n + 1))
		sb.pressed.connect(_save_loadout.bind(n))
		save_btns.append(sb)
		fav.add_child(sb)
	for n in 3:
		var lb := _small_button("LOAD %d" % (n + 1))
		lb.pressed.connect(_load_loadout.bind(n))
		load_btns.append(lb)
		fav.add_child(lb)
	ready_btn = _button("READY", GREEN)
	ready_btn.toggle_mode = true
	ready_btn.toggled.connect(_on_ready)
	lvb.add_child(ready_btn)


func _build_briefing() -> void:
	var bv := _panel("BRIEFING", 1.3)
	brief_title = _label("", 15, TEXT)
	bv.add_child(brief_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bv.add_child(row)
	map_view = SubViewport.new()
	map_view.size = Vector2i(120, 120)
	map_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(map_view)
	map_cam = Camera3D.new()
	map_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	map_cam.size = 360.0
	map_cam.far = MAP_CAM_Y + 2000.0
	if _viewer() and _viewer().has_method("env_nofog"):
		map_cam.environment = _viewer().env_nofog()     # (200 above the map: the live view's fog would cover it)
	map_cam.cull_mask = 0xFFFFF & ~(1 << 16)         # nor the haze of the ground (the viewer's NO_HAZE_LAYER)
	map_view.add_child(map_cam)
	var mf := PanelContainer.new()
	mf.add_theme_stylebox_override("panel", _box(Color(0, 0, 0), FRAME, 1, 1))
	row.add_child(mf)
	map_rect = TextureRect.new()
	map_rect.custom_minimum_size = Vector2(120, 120)
	map_rect.texture = map_view.get_texture()
	map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mf.add_child(map_rect)
	note_label = _label("", 11, Color(0.75, 0.82, 0.8))
	note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_label.custom_minimum_size = Vector2(140, 0)
	row.add_child(note_label)
	brief_scroll = ScrollContainer.new()             # the host's briefing (its text), while he watches it
	brief_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	brief_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	brief_scroll.size_flags_stretch_ratio = 3.0
	brief_scroll.visible = false
	bv.add_child(brief_scroll)
	brief_text = _label("", 13, Color(0.84, 0.89, 0.86))
	brief_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brief_scroll.add_child(brief_text)
	bv.add_child(_label("CHAT", 13, AMBER))
	chat_log = _label("", 13, TEXT)
	chat_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	chat_log.clip_text = true
	bv.add_child(chat_log)
	chat_edit = LineEdit.new()
	chat_edit.placeholder_text = "Message to the host (Enter)"
	chat_edit.max_length = 120
	chat_edit.add_theme_stylebox_override("normal", _box(Color(0, 0, 0), FRAME, 1, 4))
	chat_edit.text_submitted.connect(_on_chat)
	bv.add_child(chat_edit)


# ---- look
func _box(bg: Color, border: Color, width: int, pad: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_content_margin_all(pad)
	return sb


func _label(t: String, size: int = 15, col: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _plate(t: String, col: Color, size: int = 12) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(col, col.lightened(0.25), 1, 1))
	var l := _label(t, size, Color.WHITE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.clip_text = true
	p.add_child(l)
	return p


func _option() -> OptionButton:
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(190, 0)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.add_theme_font_size_override("font_size", 13)
	o.add_theme_stylebox_override("normal", _box(BLUE, BLUE.lightened(0.25), 1, 2))
	o.add_theme_stylebox_override("hover", _box(BLUE.lightened(0.12), AMBER, 1, 3))
	o.add_theme_stylebox_override("pressed", _box(BLUE.darkened(0.2), AMBER, 1, 3))
	o.add_theme_stylebox_override("disabled", _box(Color(0.12, 0.15, 0.2), FRAME, 1, 3))
	o.add_theme_color_override("font_color", Color.WHITE)
	o.add_theme_color_override("font_disabled_color", DIM)
	o.pressed.connect(func(): _sound(SND_OPEN))
	o.focus_mode = Control.FOCUS_NONE                # (Space or Enter meant for a video: never one of these)
	return o


func _button(t: String, col: Color) -> Button:
	var b := Button.new()
	b.text = t
	b.add_theme_stylebox_override("normal", _box(col.darkened(0.35), col, 2, 4))
	b.add_theme_stylebox_override("hover", _box(col.darkened(0.15), AMBER, 2, 4))
	b.add_theme_stylebox_override("pressed", _box(col.lightened(0.1), AMBER, 2, 4))
	b.add_theme_stylebox_override("disabled", _box(Color(0.1, 0.12, 0.13), FRAME, 2, 4))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.focus_mode = Control.FOCUS_NONE                # (Space or Enter meant for a video: never READY nor LEAVE)
	return b


func _small_button(t: String) -> Button:
	var b := _button(t, FRAME)
	b.add_theme_font_size_override("font_size", 12)
	return b


# ---- sounds (the game's VOC files: 8-bit unsigned PCM blocks)
func _sound(id: int) -> void:
	if not sounds.has(id):
		sounds[id] = _voc(id)
	if sounds[id]:
		player.stream = sounds[id]
		player.play()


func _voc(id: int) -> AudioStreamWAV:
	if sound_res == null:
		var vp := _viewer()
		if vp and "data" in vp:
			sound_res = LGRes.open(vp.data.data_dir().path_join("RESSOUND.RES"))
	if sound_res == null or not sound_res.has(id):
		return null
	var d: PackedByteArray = sound_res.data(id)
	if d.size() < 0x20 or d.slice(0, 19).get_string_from_ascii() != "Creative Voice File":
		return null
	var p := d.decode_u16(0x14)
	var pcm := PackedByteArray()
	var rate := 11025
	while p + 4 <= d.size():
		var typ := d[p]
		if typ == 0:
			break
		var n := d[p + 1] | (d[p + 2] << 8) | (d[p + 3] << 16)
		if typ == 1 and n > 2:
			rate = int(1000000.0 / (256 - d[p + 4]))
			pcm.append_array(d.slice(p + 6, p + 4 + n))
		elif typ == 2:
			pcm.append_array(d.slice(p + 4, p + 4 + n))
		p += 4 + n
	for i in pcm.size():
		pcm[i] = (pcm[i] - 128) & 0xFF                # unsigned -> signed
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = rate
	s.data = pcm
	return s


# ---- the players' Steam names and faces (coop_hud.gd <- coop_net.gd), the portraits
func set_mate(mate: String, face: Image) -> void:
	mate_name = mate
	if face:
		mate_face = ImageTexture.create_from_image(face)
	built_sig = ""


func set_self(me: String, face: Image) -> void:
	self_name = me
	if face:
		self_face = ImageTexture.create_from_image(face)
	built_sig = ""


func _viewer() -> Node:
	return get_parent().get_parent() if get_parent() else null


func _portrait(pilot: int) -> Texture2D:
	if pal.is_empty() or pilot < 0 or pilot >= 33:
		return null
	if portraits.has(pilot):
		return portraits[pilot]
	var tex: Texture2D = null
	if base_res == null:
		var vp := _viewer()
		if vp and "data" in vp:
			base_res = LGRes.open(vp.data.data_dir().path_join("RESBASE.RES"))
	if base_res and base_res.has(PORTRAITS):
		var fr: Array = LGRes.frames(base_res.data(PORTRAITS))
		if pilot < fr.size():
			var img: Image = TNObjects._bitmap(fr[pilot], pal)
			if img:
				tex = ImageTexture.create_from_image(img)
	portraits[pilot] = tex
	return tex


func _link() -> Node:
	var vp := _viewer()
	if vp:
		for n in vp.get_children():
			if "ping_ms" in n and "peer" in n:
				return n
	return null


# ---- packets
# from coop_hud.gd: a 'GLB' packet
func feed(pk: PackedByteArray) -> void:
	var j = JSON.parse_string(pk.slice(3).get_string_from_utf8())
	if typeof(j) != TYPE_DICTIONARY:
		return
	if j.has("pal"):
		var raw := Marshalls.base64_to_raw(str(j["pal"]))
		if raw.size() == 768:
			var p := PackedColorArray()
			p.resize(256)
			for i in 256:
				p[i] = Color8(raw[3 * i], raw[3 * i + 1], raw[3 * i + 2])
			if p != pal:
				pal = p
				portraits.clear()
				built_sig = ""
	st = j
	last = clock
	var refused := int(st.get("refused", 0))
	if refused_seen >= 0 and refused > refused_seen and str(st.get("hold", "")) != "":
		flash_until = clock + FLASH_S                # (the host just tried to start: he waits for us)
	refused_seen = refused
	var hs := _host_state()
	if hs and hs.has_method("host_name"):           # the mission's name in the host's language, for his banner
		hs.host_name(str(st.get("msnfile", "")), str(st.get("op", "")))
	if hs and hs.has_method("host_squad"):           # (a one-man mission: his banner says so, not "take a column")
		hs.host_squad(int(st.get("squad", 0)))
	if hs and hs.has_method("host_versus"):          # (versus: no column asked of him)
		hs.host_versus(bool(st.get("versus", false)))
	_refresh()
	_chat_refresh()
	_mission_map()


func _process(delta: float) -> void:
	clock += delta
	var want: bool = not st.is_empty() and clock - last < TIMEOUT and not bool(st.get("mission", false)) and not _host_playing() \
		and not _host_launching()
	if want != shown:
		shown = want
		root.visible = want
		pointer_due = want                           # (the arrow: shown once nothing covers the lobby)
	var cover := shown and _covered()
	if cover != covered:
		covered = cover
		shield.visible = cover
		if cover:
			_drop_focus()
	if pointer_due and shown and not covered:
		pointer_due = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not shown:
		return
	var flash := clock < flash_until and str(st.get("hold", "")) != ""
	ready_btn.modulate = Color(1.6, 1.6, 0.6) if flash and fmod(clock, 0.5) < 0.25 else Color.WHITE
	var n := _link()
	if n == null or not n.steam:
		link_led.color = LED_OK
		link_label.text = "LOCAL LINK"
	elif int(n.peer) == 0:
		link_led.color = LED_BAD if fmod(clock, 1.0) < 0.5 else Color(0.2, 0.05, 0.05)
		link_label.text = "NO LINK"
	else:
		var ms := int(n.ping_ms)
		link_led.color = LED_OK if ms >= 0 and ms < 100 else LED_WARN if ms >= 0 and ms < 200 else LED_BAD
		link_label.text = "LINK  %s  ·  %s" % ["%d ms" % ms if ms >= 0 else "...", mate_name]
	_map_aim()


# The host's game is in its mission (host_state.gd's 'HST', sent as soon as it changes): the outfitting screen goes at
# once. The lobby's own state says so only every 3 s in a mission (an older host's bridge): the screen stayed over his
# first view of the mission for 1.5 to 2.5 s
const HOST_IN_MISSION := [9, 10]                     # host_state.gd MISSION_ON, PAUSED
var host_state_node: Node
var host_state_look := -100.0                        # (looked for once a second while there is none)


func _host_playing() -> bool:
	var hs := _host_state()
	if hs == null:
		return false
	return int(hs.state) in HOST_IN_MISSION and float(hs.clock) - float(hs.last) < 6.0


# the host's mission is launching (Outfit Complete went: its video, the mission loading)
func _host_launching() -> bool:
	var hs := _host_state()
	return hs != null and int(hs.state) == HOST_LAUNCH and float(hs.clock) - float(hs.last) < 6.0


# something of the host's over the lobby that lets the clicks through: his video (coop_movie.gd)
func _covered() -> bool:
	var hs := _host_state()
	if hs == null:
		return false
	var mn = hs.get("movie_node")
	return mn != null and is_instance_valid(mn) and mn.has_method("is_playing") and mn.is_playing()


# a control of the lobby with the keys (the chat line): let go, as the lobby is covered or goes
func _drop_focus() -> void:
	var f := root.get_viewport().gui_get_focus_owner() if root.is_inside_tree() else null
	if f and root.is_ancestor_of(f):
		f.release_focus()


# where the host's game is (host_state.gd, while the lobby is up): in its own row under the title ("" none)
func set_host_line(t: String) -> void:
	if host_line.text != t:
		host_line.text = t
	host_line.visible = t != ""


# host_state.gd's node (null: none yet; looked for once a second meanwhile)
func _host_state() -> Node:
	if host_state_node == null or not is_instance_valid(host_state_node):
		host_state_node = null
		if clock - host_state_look < 1.0:
			return null
		host_state_look = clock
		var vp := _viewer()
		if vp == null:
			return null
		for n in vp.get_children():
			if "movie_node" in n and "state" in n and "last" in n and "clock" in n:
				host_state_node = n
				break
	return host_state_node


func _send(msg: Dictionary) -> void:
	out.put_packet(("L" + JSON.stringify(msg)).to_utf8_buffer())


func _refresh() -> void:
	# twice a second the same state: rebuilt only when it changed (else an open drop-down would close)
	var sig := JSON.stringify([st.get("cols"), st.get("col"), st.get("locked"), st.get("outfit"), st.get("pilots"),
		st.get("suits"), st.get("weapons"), st.get("asf"), st.get("ready"), st.get("host_col"), st.get("op"),
		st.get("squad"), st.get("names"), st.get("hold"), st.get("versus")])
	if sig == built_sig:
		return
	built_sig = sig
	busy = true
	var col := int(st.get("col", 0))
	var locked: bool = st.get("locked", false)
	var op := str(st.get("op", ""))
	title.text = "M I S S I O N   O U T F I T T I N G" + ("     " + op if op != "" else "")
	brief_title.text = op
	note_label.text = " ".join(str(st.get("note", "")).split("\n"))   # the game's line breaks: one paragraph
	var cols: Array = st.get("cols", [])
	if col > 0 and (col >= cols.size() or not int(cols[col].get("on", 1))):
		col = 0                                       # (his column is none of the table's now: not set yet)
	info.text = info_text(st, col, locked)
	for c in cols_box.get_children():
		c.queue_free()
	var host_col: int = int(st.get("host_col", -1)) if st.get("outfit", false) else -1
	for i in cols.size():
		if not int(cols[i].get("on", 1)):                # a slot this mission doesn't have (3-man squads)
			continue
		cols_box.add_child(_column_card(i, cols[i], col if col > 0 else -1, locked, i == host_col and (i != col or locked)))   # -1: none taken
		# (the host's last clicked column on his screen; his clicks on the guest's own column change nothing unless
		# he locked it: coop_lobby.py guard, so no "editing" mark there)
	picker.visible = true
	# (nothing of his to outfit nor confirm: a one-man mission, he follows the host; or no column on yet)
	loadout_panel.visible = not one_man(st) and not versus(st) and (cols_on(st) or st.get("outfit", false))
	_fill_picker(cols[col] if col > 0 and col < cols.size() else {}, locked, col > 0)
	busy = false


# the line over the columns: where we are, and what the host waits for ('hold': his Outfit Complete waits for us,
# coop_lobby.py start_hold: he can't start the mission before)
static func info_text(st: Dictionary, col: int, locked: bool) -> String:
	var hold := str(st.get("hold", ""))
	var t := ""
	if versus(st):
		return "Versus: you fight the host's squad with a suit of the other side.  Its columns are his."
	if one_man(st):
		return "A one-man mission: no teammate's column to take.  You follow the host."
	elif not st.get("outfit", false) and not cols_on(st):
		return "Waiting for the host's Mission Outfitting screen: the columns of this mission come with it."
	elif not st.get("outfit", false):
		return "Waiting for the host's Mission Outfitting screen.  You can already take a column."
	elif col and hold == "ready":
		t = "Column %d is yours.  The host is waiting for you: press READY once your loadout is set (the mission can't start before)." % (col + 1)
	elif col and locked:
		t = "Column %d is yours.  The host has locked it." % (col + 1)
	elif col:
		t = "Column %d is yours.  The host sees your name and choices on his screen.  Outfit Complete is his." % (col + 1)
	elif hold == "column":
		return "Take a teammate's column and press READY: the host is waiting for you (the mission can't start before)."
	else:
		return "Take a teammate's column: you play him in the mission."
	if col < cols_n(st) and int(st["cols"][col].get("fixed", 0)):
		t += "  Its pilot is the mission's: he stays."
	return t


# a one-man mission, as the host's bridge says it ("squad": coop_lobby.py squad_size, the game's RESMISS 1702 table;
# 0 or absent: not known, a generated mission or an older host). Not from the columns' flags: before the host's
# outfitting screen they may all read off without the mission being a one-man one
static func one_man(s: Dictionary) -> bool:
	return int(s.get("squad", 0)) == 1


# the versus mode, as the host's bridge says it ("versus": coop_lobby.py; absent: an older host, not versus): his suit
# is one of the other side's, the squad's columns are none of his (no column to take, nothing asked of him)
static func versus(s: Dictionary) -> bool:
	return bool(s.get("versus", false))


static func cols_n(s: Dictionary) -> int:
	return (s.get("cols", []) as Array).size()


# a teammate's column on in the state (the host's bridge sends a column this mission has not as off)
static func cols_on(s: Dictionary) -> bool:
	var cols: Array = s.get("cols", [])
	for i in range(1, cols.size()):
		if int(cols[i].get("on", 1)):
			return true
	return false


func _column_card(i: int, c: Dictionary, mine: int, locked: bool, editing: bool) -> Control:
	var player := i == 0 or i == mine
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", _box(PANEL, FRAME_HI if i == mine else FRAME, 2, 6))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	p.add_child(v)
	# the portrait, its specialty under it as in the game; the column the host is on
	var top := Control.new()
	top.custom_minimum_size = Vector2(0, 64)
	v.add_child(top)
	var pic := TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = _portrait(int(c.get("pilot", -1)))
	top.add_child(pic)
	if editing:
		var tag := _plate("HOST EDITING", AMBER.darkened(0.3), 11)
		tag.position = Vector2(4, 4)
		tag.size = Vector2(96, 18)
		top.add_child(tag)
	if i == mine and st.get("ready", false):
		var rd := _plate("READY", GREEN, 11)
		rd.anchor_left = 1.0
		rd.anchor_right = 1.0
		rd.offset_left = -60
		rd.offset_right = -4
		rd.offset_top = 4
		rd.offset_bottom = 22
		top.add_child(rd)
	var fixed := i > 0 and int(c.get("fixed", 0)) != 0      # placed by the mission: red on the game's screen
	var spec := _label(str(c.get("spec", "")) + ("  ·  fixed" if fixed else ""), 13, LED_BAD if fixed else DIM)
	spec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(spec)
	var name_plate := _plate(str(c.get("name", "?")), RED if player or fixed else BLUE, 14)
	if fixed:
		name_plate.tooltip_text = "The mission needs this pilot: he can't be changed (as on the game's screen)"
	v.add_child(name_plate)
	# who plays it: the host's and the guest's Steam names and faces
	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 6)
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	var face: Texture2D = mate_face if i == 0 else self_face if i == mine else null
	if face:
		var av := TextureRect.new()
		av.custom_minimum_size = Vector2(36, 24)
		av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		av.texture = face
		who.add_child(av)
	who.add_child(_label(mate_name if i == 0 else self_name if i == mine else "AI squadmate", 13,
		AMBER if player else DIM))
	v.add_child(who)
	v.add_child(_plate(_suit_name(int(c.get("suit", 0))), BLUE))
	var w: Array = c.get("w", [0, 0, 0, 0])
	for arm in [0, 2]:
		v.add_child(_plate(_weapon_name(int(w[arm])), BLUE))
		if not (int(w[arm + 1]) == 0 and int(w[arm]) != 0):       # a two-slot weapon: one plate for the arm
			v.add_child(_plate(_weapon_name(int(w[arm + 1])), BLUE))
	var asf := int(c.get("asf", 0))
	v.add_child(_plate(_asf_name(asf), RED if asf < 2 else BLUE))
	if versus(st):
		pass                                           # (versus: no column of the squad is his)
	elif i > 0 and i != mine and not (locked and mine > 0):
		var b := _button("TAKE THIS COLUMN", BLUE)
		b.pressed.connect(func(): _sound(SND_PICK); join_t = clock; _send({"act": "join", "col": i}))
		v.add_child(b)
	elif i == mine and not locked:
		var b := _button("LEAVE", RED)
		b.pressed.connect(func():
			if clock - join_t < LEAVE_AFTER_JOIN:
				return                                 # (the second click of a double click on TAKE THIS COLUMN)
			_sound(SND_OPEN)
			_send({"act": "leave"}))
		v.add_child(b)
	return p


func _item(list: String, id: int) -> Array:
	for it in st.get(list, []):
		if int(it[0]) == id:
			return it
	return []


func _weapon_name(id: int) -> String:
	var it := _item("weapons", id)
	if it.size() > 1:
		return it[1]
	return "-" if id == 0 else str(st.get("names", {}).get("w", {}).get(str(id), "#%d" % id))   # (not in the mission's list)


func _suit_name(id: int) -> String:
	var it := _item("suits", id)
	return it[1] if it.size() > 1 else str(st.get("names", {}).get("s", {}).get(str(id), "Suit %d" % id))


func _asf_name(id: int) -> String:
	if id == 0:
		return st.get("fixed_asf", {}).get("Demolitions", "Demolition Pack")
	if id == 1:
		return st.get("fixed_asf", {}).get("Repair", "PBA Repair Pack")
	var it := _item("asf", id)
	return it[1] if it.size() > 1 else "#%d" % id


func _fill_picker(c: Dictionary, locked: bool, mine: bool) -> void:
	pilots_list.clear()
	var pilot_fixed := mine and int(c.get("fixed", 0)) != 0   # (his column's pilot placed by the mission: kept)
	for p in st.get("pilots", []):
		var free: bool = int(p["status"]) == 0
		var idx := pilots_list.add_item("%s  ·  %s%s" % [p["name"], p["spec"], "" if free else "  ·  " + STATUS_SHORT[clampi(int(p["status"]), 0, 3)]],
			_portrait(int(p["id"])))
		pilots_list.set_item_metadata(idx, int(p["row"]))
		pilots_list.set_item_disabled(idx, not free or locked or not mine or pilot_fixed)
		if mine and p["name"] == c.get("name", ""):
			pilots_list.set_item_custom_fg_color(idx, AMBER)
		elif int(p["status"]) == 1:
			pilots_list.set_item_custom_fg_color(idx, LED_BAD.darkened(0.2))
		elif int(p["status"]) == 2:
			pilots_list.set_item_custom_fg_color(idx, LED_WARN.darkened(0.3))
	pilots_list.tooltip_text = "The mission needs this column's pilot: he can't be changed" if pilot_fixed else ""
	var off := locked or not mine
	var suit := int(c.get("suit", 0))
	suit_opt.clear()
	for s in st.get("suits", []):
		suit_opt.add_item(s[1], int(s[0]))
		suit_opt.set_item_tooltip(suit_opt.item_count - 1, str(s[2]) if s.size() > 2 else "")
		if int(s[0]) == suit:
			suit_opt.select(suit_opt.item_count - 1)
	suit_opt.disabled = off
	var w: Array = c.get("w", [0, 0, 0, 0])
	for k in 4:
		var o: OptionButton = slot_opts[k]
		o.clear()
		var arm := k / 2 * 2
		var both: bool = int(w[arm + 1]) == 0 and int(w[arm]) != 0
		for it in st.get("weapons", []):
			var id := int(it[0])
			if (int(it[2]) >> suit) & 1 == 0 or (int(it[3]) == 1 and suit == 0):
				continue                            # not with this suit
			o.add_item(it[1] + (" (both slots)" if int(it[3]) == 1 else ""), id)
			o.set_item_tooltip(o.item_count - 1, str(it[4]) if it.size() > 4 else "")
			if id == int(w[arm if both else k]):
				o.select(o.item_count - 1)
		o.disabled = off or (both and k == arm + 1)
	var fixed: bool = int(c.get("asf", 0)) < 2
	asf_opt.clear()
	if fixed or not mine:
		asf_opt.add_item(_asf_name(int(c.get("asf", 0))), int(c.get("asf", 0)))
		asf_note.text = "Comes with the pilot's specialty" if mine and fixed else ""
	else:
		asf_note.text = ""
		for a in st.get("asf", []):
			if (int(a[2]) >> suit) & 1 == 0:
				continue
			asf_opt.add_item(a[1], int(a[0]))
			if int(a[0]) == int(c.get("asf", 0)):
				asf_opt.select(asf_opt.item_count - 1)
	asf_opt.disabled = off or fixed
	# the game's spec lines for what he carries
	var si := _item("suits", suit)
	spec_label.text = str(si[2]) if mine and si.size() > 2 else ""
	for k in 4:                                       # each weapon's line: on its drop-down
		var it := _item("weapons", int(w[k]))
		slot_opts[k].tooltip_text = str(it[4]) if it.size() > 4 else ""
	for b in save_btns + load_btns:
		b.disabled = off
	ready_btn.disabled = not mine
	ready_btn.set_pressed_no_signal(bool(st.get("ready", false)))
	ready_btn.text = "READY  ✓" if st.get("ready", false) else "READY"


# ---- the host's briefing text (host_state.gd, while he watches it): in the briefing panel, never over the columns;
# "" takes it away
func set_briefing(text: String) -> void:
	text = text.strip_edges()
	if brief_text.text != text:
		brief_text.text = text
		brief_scroll.scroll_vertical = 0
	brief_scroll.visible = text != ""
	note_label.visible = text == ""                    # (the outfitting screen's note: not there yet anyway)


# ---- the briefing: the mission's map from above (the viewer loads the host's mission), the chat
func _mission_map() -> void:
	var f := str(st.get("msnfile", ""))
	var vp := _viewer()
	map_ok = false
	if f == "" or vp == null or not vp.has_method("_load_by_label") or not ("current" in vp):
		return
	map_view.world_3d = vp.get_viewport().world_3d
	var cur: Dictionary = vp.current
	var loaded := not cur.is_empty() and str(cur["entry"]["file"]).get_file().to_upper() == f.to_upper()
	map_ok = loaded                                    # (else the view shows the map before, or none yet)
	if not loaded and not map_wanted(f, _net_target(vp)):
		return                                         # (the host's game on another map: coop_net.gd loads that one)
	if not loaded and msn_asked != f:
		msn_asked = f                                  # once: loading takes a while
		for n in vp.get_children():                    # (the host told first: this window frozen by the load a
			if n.has_method("load_told"):              # while is not a guest gone, coop_net.gd LOAD_GRACE_S)
				n.load_told()
		vp._load_by_label(f)


# the lobby's mission file is loaded here unless the host's game is known to be on another map (coop_net.gd map_target:
# 'HST' / 'MSN'), e.g. a guest who joined mid-mission while the lobby still names the next one: no load back and forth
static func map_wanted(f: String, target: String) -> bool:
	return target.strip_edges() == "" or target.strip_edges().get_file().to_upper() == f.strip_edges().get_file().to_upper()


func _net_target(vp: Node) -> String:
	for n in vp.get_children():
		if n.has_method("map_target"):
			return str(n.map_target())
	return ""


func _map_aim() -> void:
	var vp := _viewer()
	if vp == null or not ("current" in vp) or vp.current.is_empty() or not map_ok:
		map_rect.texture = null                        # (black, its frame kept: no other mission's view)
		return
	var ents: Array = vp.current["mission"]["entities"]
	var sum := Vector2.ZERO
	var n := 0
	for e in ents:
		if int(e["cls"]) == 1:                         # the suits: where the squad starts
			sum += Vector2(e["x"], e["y"])
			n += 1
	if n == 0:
		map_rect.texture = null
		return
	var c := sum / n
	map_cam.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(c.x, MAP_CAM_Y, c.y))   # (its camera has no fog: env_nofog)
	if map_rect.texture == null:
		map_rect.texture = map_view.get_texture()


func _chat_refresh() -> void:
	var lines := []
	var top := -1
	for c in st.get("chat", []):
		top = maxi(top, int(c[0]))
		lines.append("%s: %s" % [mate_name if c[1] == "host" else self_name, c[2]])
	chat_log.text = "\n".join(lines.slice(-4))
	if chat_seen >= 0 and top > chat_seen and shown:
		_sound(SND_PICK)                               # a new line
	chat_seen = maxi(chat_seen, top)


func _on_chat(t: String) -> void:
	chat_edit.clear()
	if t.strip_edges() != "":
		_send({"act": "chat", "text": t.strip_edges()})


# ---- choices
func _on_ready(on: bool) -> void:
	if busy:
		return
	_sound(SND_PICK)
	_send({"act": "ready", "on": on})
	built_sig = ""                                     # (the host's answer sets the button again, refused or not)


func _on_pilot(i: int) -> void:
	if busy:
		return
	_sound(SND_PICK)
	_send({"act": "pilot", "row": int(pilots_list.get_item_metadata(i))})


func _on_weapon(k: int, i: int) -> void:
	if busy:
		return
	_sound(SND_PICK)
	_send({"act": "weapon", "slot": k, "id": slot_opts[k].get_item_id(i)})


func _send_item(act: String, o: OptionButton, i: int) -> void:
	if busy:
		return
	_sound(SND_PICK)
	_send({"act": act, "id": o.get_item_id(i)})


# ---- saved loadouts (this PC): suit, the 4 weapon slots, the ASF
func _loadouts() -> Array:
	var a = JSON.parse_string(FileAccess.get_file_as_string(loadouts_file)) if FileAccess.file_exists(loadouts_file) else null
	return a if typeof(a) == TYPE_ARRAY and a.size() == 3 else [null, null, null]


func _save_loadout(n: int) -> void:
	var col := int(st.get("col", 0))
	var cols: Array = st.get("cols", [])
	if col <= 0 or col >= cols.size():
		return
	var c: Dictionary = cols[col]
	var a := _loadouts()
	a[n] = {"suit": int(c["suit"]), "w": c["w"], "asf": int(c["asf"])}
	var f := FileAccess.open(loadouts_file, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(a))
	_sound(SND_PICK)
	info.text = "Loadout saved in %d." % (n + 1)


func _load_loadout(n: int) -> void:
	var l = _loadouts()[n]
	if typeof(l) != TYPE_DICTIONARY:
		info.text = "Nothing saved in %d yet." % (n + 1)
		return
	_sound(SND_PICK)
	_send({"act": "suit", "id": int(l["suit"])})      # the bridge takes them in order: suit, arms, then the ASF
	var w: Array = l["w"]
	for arm in [0, 2]:
		_send({"act": "weapon", "slot": arm, "id": int(w[arm])})
		if int(w[arm + 1]) != 0:
			_send({"act": "weapon", "slot": arm + 1, "id": int(w[arm + 1])})
	if int(l["asf"]) >= 2:
		_send({"act": "asf", "id": int(l["asf"])})
