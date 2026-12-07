extends CanvasLayer
# The demo player's bar (live/demo_tape.py feeds Uplink a recorded film of the world, no game behind): play / pause,
# a time line to click or drag, 5 seconds back and forth, the speed. Its orders go to demo_tape.py (port 47826).
#   Space: play / pause     Left, Right: 5 s back / on (Shift: 30 s)     Up, Down: faster / slower     Home: the start
#   Tab: the bar hidden / shown
const ORANGE := Color8(232, 134, 42)
const PANEL := Color(0.05, 0.10, 0.094, 0.92)
const LINE := Color8(29, 53, 49)
const TEXT := Color8(214, 226, 220)
const DIM := Color8(122, 150, 142)
const SPEEDS := [0.25, 0.5, 1.0, 2.0, 4.0]

var v: Node = null
var udp := PacketPeerUDP.new()
var k := 1.0
var pos := 0.0
var length := 1.0
var paused := false
var speed := 1.0
var bar: HSlider = null
var play_btn: Button = null
var time_lab: Label = null
var speed_btns: Array = []
var dragging := false
var panel: PanelContainer = null
var seen := false


func _ready() -> void:
	layer = 119
	process_mode = Node.PROCESS_MODE_ALWAYS
	udp.set_dest_address("127.0.0.1", 47826)
	k = clampf(get_viewport().get_visible_rect().size.y / 900.0, 0.75, 2.5)
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = LINE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(roundi(6 * k))
	sb.set_content_margin_all(10 * k)
	panel.add_theme_stylebox_override("panel", sb)
	panel.visible = false
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", roundi(6 * k))
	panel.add_child(col)
	bar = HSlider.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.01
	bar.custom_minimum_size = Vector2(0, 22) * k
	bar.focus_mode = Control.FOCUS_NONE
	bar.drag_started.connect(func(): dragging = true)
	bar.drag_ended.connect(func(_changed: bool):
		dragging = false
		_seek(bar.value))
	bar.gui_input.connect(func(e: InputEvent):                # (a plain click on the line, no drag)
		if e is InputEventMouseButton and not e.pressed and e.button_index == MOUSE_BUTTON_LEFT and not dragging:
			_seek(bar.value))
	col.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(8 * k))
	col.add_child(row)
	play_btn = _btn(row, "Pause", 92, func(): _pause(not paused))
	_btn(row, "<< 5 s", 78, func(): _rel(-5.0))
	_btn(row, "5 s >>", 78, func(): _rel(5.0))
	time_lab = Label.new()
	time_lab.add_theme_font_size_override("font_size", roundi(16 * k))
	time_lab.add_theme_color_override("font_color", TEXT)
	time_lab.custom_minimum_size = Vector2(150, 0) * k
	time_lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(time_lab)
	var sp := Label.new()
	sp.text = "Speed"
	sp.add_theme_font_size_override("font_size", roundi(14 * k))
	sp.add_theme_color_override("font_color", DIM)
	row.add_child(sp)
	for s in SPEEDS:
		var val: float = s
		speed_btns.append(_btn(row, ("x%s" % val).replace(".0", ""), 58, func(): _speed(val)))
	var hint := Label.new()
	hint.text = "Space: pause   ·   Left / Right: 5 s (Shift: 30 s)   ·   Up / Down: speed   ·   Tab: hide this bar"
	hint.add_theme_font_size_override("font_size", roundi(12 * k))
	hint.add_theme_color_override("font_color", DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.clip_text = true
	row.add_child(hint)
	_place()
	get_viewport().size_changed.connect(_place)


func _btn(parent: Control, text: String, w: float, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 30) * k
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", roundi(14 * k))
	b.pressed.connect(f)
	parent.add_child(b)
	return b


func _place() -> void:
	var s := get_viewport().get_visible_rect().size
	panel.size = Vector2(s.x - 40.0 * k, 0)
	panel.position = Vector2(20.0 * k, s.y - 96.0 * k)


func _send(tag: String, value: float) -> void:
	var p := tag.to_ascii_buffer()
	p.resize(8)
	p.encode_float(4, value)
	udp.put_packet(p)


func _pause(on: bool) -> void:
	var p := "TPAU".to_ascii_buffer()
	p.append(1 if on else 0)
	udp.put_packet(p)
	paused = on


func _seek(t: float) -> void:
	_send("TSEK", t)
	pos = t


func _rel(d: float) -> void:
	_send("TREL", d)


func _speed(s: float) -> void:
	_send("TSPD", s)
	speed = s


func _clock(t: float) -> String:
	return "%d:%02d" % [int(t) / 60, int(t) % 60]


# demo_tape.py's 'TAPE': where the film is
func status(p: float, l: float, pa: bool, s: float) -> void:
	pos = p
	length = maxf(l, 0.1)
	paused = pa
	speed = s
	if not seen:
		seen = true
		panel.visible = true
	bar.max_value = length
	if not dragging:
		bar.set_value_no_signal(pos)
	play_btn.text = "Play" if paused else "Pause"
	time_lab.text = "%s / %s" % [_clock(bar.value if dragging else pos), _clock(length)]
	for i in speed_btns.size():
		speed_btns[i].add_theme_color_override("font_color", ORANGE if is_equal_approx(SPEEDS[i], speed) else TEXT)


func _input(event: InputEvent) -> void:
	if not seen or not (event is InputEventKey) or not event.pressed:
		return
	var kc: int = event.physical_keycode
	var used := true
	if kc == KEY_SPACE and not event.echo:
		_pause(not paused)
	elif kc == KEY_LEFT:
		_rel(-30.0 if event.shift_pressed else -5.0)
	elif kc == KEY_RIGHT:
		_rel(30.0 if event.shift_pressed else 5.0)
	elif kc == KEY_TAB and not event.echo:
		panel.visible = not panel.visible
	elif kc == KEY_HOME and not event.echo:
		_seek(0.0)
	elif (kc == KEY_UP or kc == KEY_DOWN) and not event.echo:
		var i := SPEEDS.find(speed)
		if i < 0:
			i = 2
		_speed(SPEEDS[clampi(i + (1 if kc == KEY_UP else -1), 0, SPEEDS.size() - 1)])
	else:
		used = false
	if used:
		get_viewport().set_input_as_handled()
