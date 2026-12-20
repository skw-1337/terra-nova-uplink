extends CanvasLayer
# Demos and the benchmark (live/demo.py: the game's own recorder). The bridge says what the game is doing ('DEMO':
# 0 nothing, 1 recording, 2 playing back, with the game's clock); a small badge shows it.
# TN_BENCH = a file: the benchmark. While the demo plays, every frame Uplink draws is timed; when the demo ends the
# figures are worked out, written to the file (JSON) and shown: frames a second (average, 1 % low, 0.1 % low, lowest,
# highest), the frame times as a graph, what the game itself drew, and the PC and settings they were taken on.
# The frame limit is lifted for the run (the figures are the PC's, not the limit's) and put back after.
#   1 % low: the average of the slowest 1 % of the frames, as frames a second (what stutters feel like)
const ORANGE := Color8(232, 134, 42)
const PANEL := Color(0.05, 0.10, 0.094, 0.96)
const LINE := Color8(29, 53, 49)
const TEXT := Color8(214, 226, 220)
const DIM := Color8(122, 150, 142)
const GREEN := Color8(118, 230, 0)
const RED := Color8(236, 72, 60)
const BLUE := Color8(96, 170, 255)

var v: Node = null
var state := 0
var out_file := ""
var title := ""
var k := 1.0
var badge := Label.new()
var running := false
var done := false
var times := PackedFloat32Array()       # each frame's time, ms
var last_us := 0
var t_start := 0
var clock0 := 0
var clock1 := 0
var game0 := 0
var cap := 0
var cover: ColorRect = null                  # the film benchmark's loading: black until the film runs
var cover_us := 0
var vsync := DisplayServer.VSYNC_ENABLED     # the screen's sync, off for the run (it holds the rate at the screen's)
var game_times := PackedFloat32Array()  # the game's own pictures (DOSBox): the time each took, ms
var game_last := 0
var game_us := 0
var close_btn: Button = null
var was_captured := false
var warm := false                       # the first 2 s are not counted (the mission's loading hitch)
var panel: PanelContainer = null
var result := {}
# TN_BENCH_FILM: the benchmark on the film (live/demo_tape.py play --bench): Uplink alone replays the recorded fight,
# no game runs. The film waits until Uplink's map is loaded (viewer.gd sends 'TGO'); its place comes with 'TAPE'
var film := false
var film_at := -1.0                     # the film's second, as last told
var film_begin := -1.0                  # where the film was when the measure began (late = not the whole fight)
# While it runs: a strip at the bottom of the picture: how far the run is (a bar, the time over the whole), the frames
# a second right now, the average so far, and the curve as it is drawn (one point each half second). Redrawn twice a
# second only, so that it weighs nothing in what it measures.
var strip: Control = null
var fps_was := false
var film_len := 0.0
var live := PackedFloat32Array()        # frames a second, one value each half second of the run
var live_n := 0
var live_ms := 0.0
var live_sum := 0.0                     # the whole run so far: frames, ms
var live_frames := 0


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	out_file = OS.get_environment("TN_BENCH")
	title = OS.get_environment("TN_BENCH_TITLE")
	k = clampf(get_viewport().get_visible_rect().size.y / 900.0, 0.75, 2.5)
	badge.position = Vector2(14, 44) * k
	badge.add_theme_font_size_override("font_size", roundi(17 * k))
	badge.add_theme_color_override("font_outline_color", Color.BLACK)
	badge.add_theme_constant_override("outline_size", 4)
	badge.visible = false
	add_child(badge)
	film = OS.get_environment("TN_BENCH_FILM") != ""
	if film:
		# the film's loading: black under its line of text until the film runs (the mission's map, then its first
		# objects, used to pop on the screen one after the other), then the view fades in (_process)
		cover = ColorRect.new()
		cover.color = Color.BLACK
		cover.set_anchors_preset(Control.PRESET_FULL_RECT)
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(cover)
		move_child(cover, 0)
		badge.text = "▶  BENCHMARK  ·  loading the recorded fight"
		badge.add_theme_color_override("font_color", GREEN)
		badge.visible = true


# the film's place, ten times a second (viewer.gd, 'TAPE'). The film benchmark is measured on the film itself, from
# its first running second to its end: a film recorded while its mission was being recorded says "recording" in its
# 'DEMO' packets, one of a demo played says "playing", and neither says when the film ends
func tape(at: float, length: float = 0.0, paused: bool = false) -> void:
	film_at = at
	if length > 1.0:
		film_len = length
	if not film or out_file == "" or done:
		return
	if not running and not paused:
		_begin(0)
		cover_us = Time.get_ticks_usec()
	elif running and length > 1.0 and at >= length - 0.5:
		_end(0)
	if running:
		badge.visible = false                        # (the strip at the bottom says it, _strip_draw)
		if live.is_empty() and strip != null:
			strip.queue_redraw()                     # (its first seconds: the bar, before the first figure)


# the bridge's 'DEMO' packet
func packet(st: int, clock: int) -> void:
	if film:                                         # (the film's own 'DEMO' packets: tape() measures, see there)
		return
	if st != state:
		if st == 2 and out_file != "" and not done:
			_begin(clock)
		elif state == 2 and running:
			_end(clock)
		state = st
	clock1 = clock
	badge.visible = (st != 0 or (film and not done)) and panel == null
	if st == 1:
		badge.text = "●  RECORDING A DEMO"
		badge.add_theme_color_override("font_color", RED)
	elif st == 2:
		badge.text = ("▶  BENCHMARK  %d s" % int((Time.get_ticks_usec() - t_start) / 1000000.0)) if running else "▶  DEMO PLAYING"
		badge.add_theme_color_override("font_color", GREEN)


func _begin(clock: int) -> void:
	running = true
	times.clear()
	game_times.clear()
	was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	cap = Engine.max_fps
	Engine.max_fps = 0
	vsync = DisplayServer.window_get_vsync_mode()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	last_us = Time.get_ticks_usec()
	t_start = last_us
	clock0 = clock
	warm = true
	game0 = int(v.get("gt_c")) if v != null else 0
	film_begin = film_at
	live.clear()
	live_n = 0
	live_ms = 0.0
	live_sum = 0.0
	live_frames = 0
	if strip == null:
		strip = Control.new()
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strip.set_anchors_preset(Control.PRESET_FULL_RECT)
		strip.draw.connect(_strip_draw)
		add_child(strip)
	strip.visible = true
	if v != null and v.get("fps_label") != null:     # Uplink's own frame counter: off for the run (one figure, the strip's)
		fps_was = v.fps_label.visible
		v.fps_label.visible = false
	print("benchmark: started", (" (film at %.1f s)" % film_at) if film else "")


func _process(_dt: float) -> void:
	if panel != null and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if cover != null and cover_us > 0:                       # the film runs: its picture in, over 0.4 s
		var ca := 1.0 - clampf((Time.get_ticks_usec() - cover_us - 200000) / 400000.0, 0.0, 1.0)
		cover.color.a = ca
		if ca <= 0.0:
			cover.queue_free()
			cover = null
	if not running:
		return
	var now := Time.get_ticks_usec()
	if warm:
		if now - t_start >= 2000000:
			warm = false
			game0 = int(v.get("gt_c")) if v != null else 0
			game_last = game0
			game_us = now
		last_us = now
		return
	if v != null and not film:                              # the game's pictures since the last frame: their time, shared
		var gc := int(v.get("gt_c"))
		if gc != game_last:
			var k_n := clampi(gc - game_last, 1, 20)
			for i in k_n:
				game_times.append((now - game_us) / 1000.0 / k_n)
			game_last = gc
			game_us = now
	var ms := (now - last_us) / 1000.0
	times.append(ms)
	last_us = now
	live_n += 1
	live_ms += ms
	live_frames += 1
	live_sum += ms
	if live_ms >= 500.0:
		live.append(live_n * 1000.0 / live_ms)
		live_n = 0
		live_ms = 0.0
		if strip != null:
			strip.queue_redraw()


func _mmss(sec: float) -> String:
	return "%d:%02d" % [int(sec) / 60, int(sec) % 60]


func _strip_draw() -> void:
	if not running or panel != null:
		return
	var font := ThemeDB.fallback_font
	var scr := strip.size
	var w := minf(scr.x - 40.0 * k, 760.0 * k)
	var h := 104.0 * k
	var box := Rect2((scr.x - w) / 2.0, scr.y - h - 22.0 * k, w, h)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.06, 0.055, 0.82)
	sb.border_color = Color(0.2, 0.34, 0.3, 0.9)
	sb.set_border_width_all(maxi(1, roundi(k)))
	sb.set_corner_radius_all(roundi(8 * k))
	strip.draw_style_box(sb, box)
	var pad := 14.0 * k
	var dim := Color(0.55, 0.66, 0.62)
	var ink := Color(0.86, 0.91, 0.88)
	# the first line: what runs, the time over the whole
	var name_s := "BENCHMARK" + ("  ·  " + title if title != "" else "")
	strip.draw_string(font, box.position + Vector2(pad, 22.0 * k), name_s, HORIZONTAL_ALIGNMENT_LEFT, w * 0.6, roundi(13 * k), GREEN)
	var done_s := film_at if film and film_len > 1.0 else (Time.get_ticks_usec() - t_start) / 1000000.0
	var time_s := (_mmss(done_s) + " / " + _mmss(film_len)) if film and film_len > 1.0 else _mmss(done_s)
	strip.draw_string(font, box.position + Vector2(w * 0.5, 22.0 * k), time_s, HORIZONTAL_ALIGNMENT_RIGHT, w * 0.5 - pad, roundi(13 * k), ink)
	# the bar
	var share := clampf(done_s / film_len, 0.0, 1.0) if film and film_len > 1.0 else 0.0
	var bar := Rect2(box.position + Vector2(pad, 30.0 * k), Vector2(w - 2.0 * pad, 5.0 * k))
	strip.draw_rect(bar, Color(0.14, 0.2, 0.19))
	if share > 0.0:
		strip.draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), GREEN)
	# the frames a second now and so far
	var now_fps := live[live.size() - 1] if live.size() > 0 else 0.0
	var avg := live_frames * 1000.0 / live_sum if live_sum > 0.0 else 0.0
	var left_w := 150.0 * k
	strip.draw_string(font, box.position + Vector2(pad, 74.0 * k), ("%d" % roundi(now_fps)) if live.size() > 0 else "…", HORIZONTAL_ALIGNMENT_LEFT, left_w, roundi(30 * k), ink)
	strip.draw_string(font, box.position + Vector2(pad, 92.0 * k), "fps now   ·   average %d" % roundi(avg), HORIZONTAL_ALIGNMENT_LEFT, left_w + 60.0 * k, roundi(11 * k), dim)
	# the curve so far: the whole run's width, filled as it goes
	var plot := Rect2(box.position + Vector2(pad + left_w + 66.0 * k, 44.0 * k), Vector2(w - 2.0 * pad - left_w - 66.0 * k, h - 54.0 * k))
	strip.draw_line(Vector2(plot.position.x, plot.end.y), plot.end, Color(0.2, 0.3, 0.28), maxf(1.0, k))
	if live.size() >= 2:
		var top := 1.0
		for f in live:
			top = maxf(top, f)
		top *= 1.12
		var slots := maxi(live.size(), int(film_len * 2.0) if film and film_len > 1.0 else live.size())
		var pts := PackedVector2Array()
		for i in live.size():
			pts.append(Vector2(plot.position.x + plot.size.x * i / maxf(slots - 1, 1), plot.end.y - plot.size.y * minf(live[i], top) / top))
		var ay := plot.end.y - plot.size.y * avg / top
		strip.draw_dashed_line(Vector2(plot.position.x, ay), Vector2(plot.end.x, ay), Color(0.55, 0.66, 0.62, 0.7), maxf(1.0, k), 5.0 * k)
		strip.draw_polyline(pts, GREEN, maxf(1.5, 1.6 * k), true)
		strip.draw_string(font, Vector2(plot.position.x - 62.0 * k, plot.position.y + 9.0 * k), "%d" % roundi(top), HORIZONTAL_ALIGNMENT_RIGHT, 56.0 * k, roundi(10 * k), dim)
		strip.draw_string(font, Vector2(plot.position.x - 62.0 * k, plot.end.y), "0", HORIZONTAL_ALIGNMENT_RIGHT, 56.0 * k, roundi(10 * k), dim)


func _end(clock: int) -> void:
	running = false
	if strip != null:
		strip.visible = false
	if v != null and v.get("fps_label") != null:
		v.fps_label.visible = fps_was                # (his counter as it was: the mission goes on; a film's Uplink
		                                             # mostly closes, but stays open after a run too short to measure)
	if v != null and not film and OS.get_environment("TN_OLDSCHOOL") == "1" and v.get("oldschool_rect") != null and v.oldschool_rect != null and v.oldschool_key != "":
		v.oldschool_rect.visible = true              # (and his old school look, off for the run: back)
		v._apply_look()
	done = true
	Engine.max_fps = cap
	DisplayServer.window_set_vsync_mode(vsync)
	var n := times.size()
	if n < 30:
		print("benchmark: too short (%d frames)" % n)
		return
	var total := 0.0
	for t in times:
		total += t
	var sorted := times.duplicate()
	sorted.sort()                                          # (fastest first)
	var low := func(share: float) -> float:
		var m: int = maxi(1, int(n * share))
		var s := 0.0
		for i in m:
			s += sorted[n - 1 - i]
		return 1000.0 / (s / m)
	var game_n := (int(v.get("gt_c")) - game0) if v != null and not film else 0   # (a film's are the recording PC's)
	var win := get_window()
	var dlss := ""
	if Engine.has_singleton("LatencyUpscaling"):
		dlss = str(Engine.get_singleton("LatencyUpscaling").get_dlss_status())
	result = {
		"title": title, "seconds": snappedf(total / 1000.0, 0.1), "frames": n,
		"fps_avg": snappedf(n * 1000.0 / total, 0.1), "fps_low1": snappedf(low.call(0.01), 0.1), "fps_low01": snappedf(low.call(0.001), 0.1),
		"fps_min": snappedf(1000.0 / sorted[n - 1], 0.1), "fps_max": snappedf(1000.0 / maxf(sorted[0], 0.01), 0.1),
		"ms_avg": snappedf(total / n, 0.01), "ms_p99": snappedf(sorted[mini(n - 1, int(n * 0.99))], 0.01), "ms_worst": snappedf(sorted[n - 1], 0.01),
		"game_fps": snappedf(game_n * 1000.0 / total, 0.1) if game_n > 0 else 0.0,
		"game_clock": [clock0, clock],
		"gpu": RenderingServer.get_video_adapter_name(), "cpu": OS.get_processor_name(), "threads": OS.get_processor_count(),
		"size": "%d x %d" % [win.size.x, win.size.y], "fullscreen": win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN,
		"uplink": str(ProjectSettings.get_setting("application/config/version", "")), "preset": OS.get_environment("TN_GFX_PRESET"),
		"old_school": bool(v.oldschool_rect != null and v.oldschool_rect.visible) if v != null and v.get("oldschool_rect") != null else false,
		"dlss": dlss, "frame_limit_lifted": cap, "vsync_lifted": vsync != DisplayServer.VSYNC_DISABLED, "date": Time.get_datetime_string_from_system(false, true),
	}
	# the graph: both curves on one scale, in frames a second, by time (240 slices of the run): each slice's average
	# (the line) and its slowest frame (the faint line under it)
	result["source"] = "film" if film else "game"            # (film: Uplink alone, the game was not running)
	if film:
		result["valid"] = film_begin < 2.5 and float(result["seconds"]) > 30.0
	var ser := _series(times, total)
	result["graph_slice_s"] = snappedf(total / 1000.0 / SLICES, 0.001)
	result["graph_fps"] = _round_list(ser[0])
	result["graph_fps_low"] = _round_list(ser[1])
	var gser := [PackedFloat32Array(), PackedFloat32Array()]
	var gn := game_times.size()
	if gn >= 30:
		var gs := game_times.duplicate()
		gs.sort()
		var gm: int = maxi(1, int(gn * 0.01))
		var gsum := 0.0
		for i in gm:
			gsum += gs[gn - 1 - i]
		result["game_fps_low1"] = snappedf(1000.0 / (gsum / gm), 0.1)
		result["game_ms_worst"] = snappedf(float(gs[gn - 1]), 0.01)
		var gtotal := 0.0
		for x in game_times:
			gtotal += x
		gser = _series(game_times, gtotal)
		result["game_graph_fps"] = _round_list(gser[0])
		result["game_graph_fps_low"] = _round_list(gser[1])
	if out_file != "":
		var f := FileAccess.open(out_file, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(result, " "))
			f.close()
	print("benchmark: %s fps average, %s 1%% low, %d frames in %s s" % [result["fps_avg"], result["fps_low1"], n, result["seconds"]])
	_show(ser, gser)


const SLICES := 240


# [average frames a second of each slice of time, the slowest frame of each as frames a second]; a slice with no frame
# (one frame longer than a slice) takes that frame's rate
func _series(ms: PackedFloat32Array, total: float) -> Array:
	var sum := PackedFloat32Array()
	var cnt := PackedInt32Array()
	var worst := PackedFloat32Array()
	sum.resize(SLICES)
	cnt.resize(SLICES)
	worst.resize(SLICES)
	var at := 0.0
	for x in ms:
		var s := clampi(int(at / total * SLICES), 0, SLICES - 1)
		var e := clampi(int((at + x) / total * SLICES), 0, SLICES - 1)
		for q in range(s, e + 1):
			worst[q] = maxf(worst[q], x)
		sum[s] += x
		cnt[s] += 1
		at += x
	var avg := PackedFloat32Array()
	var low := PackedFloat32Array()
	for q in SLICES:
		var w := maxf(worst[q], 0.01)
		low.append(1000.0 / w)
		avg.append(maxf(cnt[q] * 1000.0 / sum[q], 1000.0 / w) if cnt[q] > 0 and sum[q] > 0.0 else 1000.0 / w)
	return [avg, low]


func _round_list(a: PackedFloat32Array) -> Array:
	var out: Array = []
	for x in a:
		out.append(snappedf(float(x), 0.1))
	return out


func _lab(parent: Control, text: String, size: float, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", roundi(size * k))
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


# one chart, one scale: frames a second (up is better) against the run's seconds; a curve = [average, slowest] by slice
func _chart(parent: Control, curves: Array, secs: float) -> void:
	var g := Control.new()
	g.custom_minimum_size = Vector2(836, 250) * k
	var font := ThemeDB.fallback_font
	var fs := roundi(12 * k)
	g.draw.connect(func():
		var left := 44.0 * k
		var bottom := 20.0 * k
		var w := g.size.x - left
		var h := g.size.y - bottom
		var top := 30.0
		for c in curves:
			for x in c["avg"]:
				top = maxf(top, x)
		var step := 10.0
		for s in [10.0, 20.0, 30.0, 60.0, 120.0, 240.0, 480.0]:
			step = s
			if top / s <= 5.0:
				break
		top = ceilf(top * 1.04 / step) * step
		g.draw_rect(Rect2(left, 0, w, h), Color(0, 0, 0, 0.35))
		var y := 0.0
		while y <= top + 0.1:                                   # the scale: a line and its number
			var py := h - h * y / top
			g.draw_line(Vector2(left, py), Vector2(left + w, py), Color(1, 1, 1, 0.10 if y > 0.0 else 0.25))
			g.draw_string(font, Vector2(0, py + fs * 0.35), str(int(y)), HORIZONTAL_ALIGNMENT_RIGHT, left - 6.0 * k, fs, DIM)
			y += step
		var tstep := 10.0 if secs <= 70.0 else 20.0 if secs <= 150.0 else 60.0
		var ts := 0.0
		while ts <= secs:                                       # the seconds
			var px := left + w * ts / secs
			g.draw_line(Vector2(px, h), Vector2(px, h + 4.0 * k), Color(1, 1, 1, 0.25))
			g.draw_string(font, Vector2(px - 20.0 * k, h + bottom - 3.0 * k), "%d s" % int(ts), HORIZONTAL_ALIGNMENT_CENTER, 40.0 * k, fs, DIM)
			ts += tstep
		for c in curves:
			var n: int = c["avg"].size()
			if n < 2:
				continue
			var lows := PackedVector2Array()
			var avgs := PackedVector2Array()
			for i in n:
				var px := left + w * (i + 0.5) / n
				lows.append(Vector2(px, h - h * minf(c["low"][i], top) / top))
				avgs.append(Vector2(px, h - h * minf(c["avg"][i], top) / top))
			g.draw_polyline(lows, Color(c["colour"], 0.30), maxf(1.0, k), true)
			g.draw_polyline(avgs, c["colour"], maxf(2.0, 2.2 * k), true))
	parent.add_child(g)


func _legend(parent: Control, colour: Color, text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(8 * k))
	parent.add_child(row)
	var chip := ColorRect.new()
	chip.color = colour
	chip.custom_minimum_size = Vector2(18, 4) * k
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(chip)
	_lab(row, text, 14, TEXT)


func _close() -> void:
	if film:                                # (a film: nothing to go back to, Uplink closes)
		get_tree().quit()
		return
	if panel == null:
		return
	panel.queue_free()
	panel = null
	close_btn = null
	if was_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# the panel is up: the mouse is the panel's, not the game's (a click would fire, or take the mouse back for the look).
# Close: its button, or Enter, Space, Esc
func _input(event: InputEvent) -> void:
	if panel == null:
		if film and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()   # (a film has no Esc menu: Esc closes the benchmark)
			get_tree().quit()
		return
	if event is InputEventMouseButton:
		get_viewport().set_input_as_handled()
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT and close_btn != null and close_btn.get_global_rect().has_point(event.position):
			_close()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
		get_viewport().set_input_as_handled()
		_close()


func _show(ser: Array, gser: Array) -> void:
	badge.visible = false
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.border_color = LINE
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(roundi(6 * k))
	sb.set_content_margin_all(22 * k)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(880, 0) * k
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", roundi(8 * k))
	panel.add_child(col)
	_lab(col, "BENCHMARK" + ("  ·  " + title if title != "" else ""), 22, ORANGE)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", roundi(34 * k))
	col.add_child(top)
	var big := VBoxContainer.new()
	top.add_child(big)
	_lab(big, str(result["fps_avg"]), 64, TEXT)
	_lab(big, "frames a second, average", 15, DIM)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", roundi(26 * k))
	grid.add_theme_constant_override("v_separation", roundi(4 * k))
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(grid)
	for cell in [["1 % low", result["fps_low1"]], ["0.1 % low", result["fps_low01"]], ["Lowest", result["fps_min"]], ["Highest", result["fps_max"]]]:
		var c := VBoxContainer.new()
		grid.add_child(c)
		_lab(c, str(cell[1]), 28, TEXT)
		_lab(c, str(cell[0]), 14, DIM)
	_lab(col, "Frames a second during the run: higher and flatter is better. Thick line: the average; faint line: the slowest frame.", 14, DIM)
	var curves: Array = [{"avg": ser[0], "low": ser[1], "colour": GREEN}]
	if film:
		_legend(col, GREEN, "Uplink alone, on the recorded fight (the game is not running):  %s on average, 1 %% low %s" % [result["fps_avg"], result["fps_low1"]])
		if not bool(result.get("valid", true)):
			_lab(col, "The film did not start from its beginning: these figures are not the whole fight. Run it again.", 14, RED)
	else:
		_legend(col, GREEN, "Uplink (what your screen shows):  %s on average, 1 %% low %s" % [result["fps_avg"], result["fps_low1"]])
	if gser[0].size() > 1:
		curves.append({"avg": gser[0], "low": gser[1], "colour": BLUE})
		_legend(col, BLUE, "The game itself (Terra Nova in DOSBox, with Terra Nova Plus):  %s on average, 1 %% low %s" % [result["game_fps"], result["game_fps_low1"]])
	_chart(col, curves, float(result["seconds"]))
	_lab(col, "%s frames in %s s   ·   average %s ms, 99 %% under %s ms, slowest %s ms%s" % [
		result["frames"], result["seconds"], result["ms_avg"], result["ms_p99"], result["ms_worst"],
		"" if film else "   ·   the game itself: %s pictures a second" % result["game_fps"]], 14, TEXT)
	var sys := "%s   ·   %s (%d threads)\n%s%s   ·   Uplink %s%s%s%s" % [result["gpu"], result["cpu"], result["threads"], result["size"],
		" fullscreen" if result["fullscreen"] else " window", result["uplink"],
		("   ·   " + str(result["preset"]) + " preset") if str(result["preset"]) != "" else "",
		"   ·   old school look" if result["old_school"] else "",
		("   ·   DLSS " + str(result["dlss"])) if str(result["dlss"]) != "" else ""]
	_lab(col, sys, 13, DIM)
	if film:
		_lab(col, "The frame limit and the screen's sync were lifted for the run. With the game running, a mission is a little lower:\na demo of yours measures that (launcher: Settings, More…, Demos and benchmark). Saved for the launcher: Settings, Results.", 13, DIM)
	else:
		_lab(col, "The frame limit and the screen's sync were lifted for the run. You have the controls again. Saved for the launcher: Settings, Results.", 13, DIM)
	var b := Button.new()
	b.text = "Close  (Enter)"
	b.custom_minimum_size = Vector2(180, 38) * k
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.add_theme_font_size_override("font_size", roundi(17 * k))
	b.pressed.connect(_close)
	close_btn = b
	col.add_child(b)
	await get_tree().process_frame
	await get_tree().process_frame
	if panel != null:
		panel.position = (get_viewport().get_visible_rect().size - panel.size) / 2.0
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if OS.get_environment("TN_BENCH_SHOT") != "":           # (a test's picture of the result)
			await get_tree().create_timer(0.5).timeout
			get_viewport().get_texture().get_image().save_png(OS.get_environment("TN_BENCH_SHOT"))
			if close_btn != null:                               # (and a click on Close, as the mouse would send it)
				for down in [true, false]:
					if close_btn == null:                       # (the press closed it already)
						break
					var ev := InputEventMouseButton.new()
					ev.button_index = MOUSE_BUTTON_LEFT
					ev.pressed = down
					ev.position = close_btn.get_global_rect().get_center()
					ev.global_position = ev.position
					Input.parse_input_event(ev)
					await get_tree().process_frame
				await get_tree().create_timer(0.5).timeout
				print("benchmark: after the click on Close, panel ", "still there" if panel != null else "closed", ", mouse mode ", Input.mouse_mode)
				get_viewport().get_texture().get_image().save_png(OS.get_environment("TN_BENCH_SHOT").replace(".png", "_closed.png"))
