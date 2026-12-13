# The tests' safety catch (13/12/2026: a test overwrote the owner's real walk_anim.json, others could write his
# coop_loadouts.json, coop_recent.json or a game folder's missions). Every test that puts a node in the tree, touches
# user:// or writes in a game folder calls it first:
#   const TestGuard := preload("res://live/test_guard.gd")
#   if TestGuard.stop(self): return                     (game folder too: TestGuard.stop(self, game))
# It refuses (prints REFUSED, exit 2) unless Godot's user folder is a private one under TEMP / TMP (APPDATA and
# LOCALAPPDATA set to a temporary folder) or the run is on a CI runner (CI set); and a game folder unless it holds
# TNOVA/.uplink-test-fake, which only the fixtures write (make_fake_game here, live/test_guard.py fake-game), and is
# not a real-looking place (Program Files, steamapps, GOG...). Its Python twin: live/test_guard.py.
# Run on its own it proves each refusal on real-looking paths (writes only in a folder under TEMP, removed after):
#   godot --headless --path . --script res://live/test_guard.gd
extends SceneTree

const MARK := "TNOVA/.uplink-test-fake"

static var _fails := 0
static var _checks := 0


static func _norm(p: String) -> String:
	return p.replace("\\", "/").to_lower().trim_suffix("/")


# TEMP / TMP of this run, kept only when they look like a temporary folder (not a drive's root, "temp" or "tmp" in it)
static func temp_roots(env: Array = []) -> PackedStringArray:
	var out := PackedStringArray()
	for t in (env if not env.is_empty() else [OS.get_environment("TEMP"), OS.get_environment("TMP")]):
		var n := _norm(str(t))
		if n.length() > 3 and (n.contains("temp") or n.contains("tmp")) and not n in out:
			out.append(n)
	return out


static func is_private(p: String, roots: PackedStringArray = temp_roots()) -> bool:
	var n := _norm(p)
	for r in roots:
		if n.begins_with(r + "/"):
			return true
	return false


static func real_looking(p: String) -> bool:
	var n := _norm(p)
	for w in ["program files", "steamapps", "gog galaxy", "/gog games", "app_userdata/terra nova uplink", "uplinklauncher"]:
		if n.contains(w):
			return true
	return false


# "" when Godot's user folder `ud` may be written: on a CI runner, or a private folder under TEMP (and not the app's)
static func user_dir_error(ud: String = OS.get_user_data_dir(), ci: String = OS.get_environment("CI"),
		roots: PackedStringArray = temp_roots()) -> String:
	if ci != "":
		return ""
	if is_private(ud, roots) and not real_looking(ud.get_base_dir().get_base_dir()):
		return ""
	return "Godot's user folder is %s: run with APPDATA (and LOCALAPPDATA) set to a temporary folder" % ud


# "" when `game` is a fake game a fixture made (its marker), never a real-looking place
static func game_dir_error(game: String) -> String:
	var g := game.replace("\\", "/").trim_suffix("/")
	if g == "":
		return "no game folder given (TN_GAME_DIR): a fake one made by the fixtures is needed"
	if real_looking(g):
		return "%s looks like a real game folder: never written by a test" % g
	if not FileAccess.file_exists(g.path_join(MARK)):
		return "%s has no %s: not a fake game made by the fixtures (python live/test_guard.py fake-game SRC DST)" % [g, MARK]
	return ""


# the fixtures' marker in a new (or empty) folder under TEMP: "" or why not
static func make_fake_game(dir: String, roots: PackedStringArray = temp_roots()) -> String:
	var d := dir.replace("\\", "/").trim_suffix("/")
	if real_looking(d) or not is_private(d, roots):
		return "%s: a fake game is only made in a folder under TEMP" % d
	if DirAccess.dir_exists_absolute(d) and (DirAccess.get_files_at(d).size() > 0 or DirAccess.get_directories_at(d).size() > 0):
		return "%s is not empty: a fake game is made in a new folder" % d
	DirAccess.make_dir_recursive_absolute(d.path_join("TNOVA"))
	var f := FileAccess.open(d.path_join(MARK), FileAccess.WRITE)
	if f == null:
		return "%s: the marker could not be written" % d
	f.store_line("a fake game made by a test fixture (live/test_guard.gd): tests may write here")
	f.close()
	return ""


# The test's first line. true = refused (REFUSED printed, the tree quits with 2): the test returns at once.
static func stop(tree: SceneTree, game := "<none>") -> bool:
	var why := user_dir_error()
	if why == "" and game != "<none>":
		why = game_dir_error(game)
	if why == "":
		return false
	print("REFUSED: " + why)
	tree.quit(2)
	return true


# ---- run on its own: each refusal proved
static func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print(("ok   " if ok else "FAIL ") + what)


func _initialize() -> void:
	var tmp := PackedStringArray(["c:/users/someone/appdata/local/temp"])
	var real_ud := "C:/Users/someone/AppData/Roaming/Godot/app_userdata/Terra Nova Uplink"
	_check(user_dir_error(real_ud, "", tmp) != "", "the player's real user folder: refused")
	_check(user_dir_error("C:\\Users\\someone\\AppData\\Roaming\\Godot\\app_userdata\\Terra Nova Uplink", "", tmp) != "",
		"... written with backslashes: refused")
	_check(user_dir_error("C:/Users/someone/AppData/Local/Temp/t1/Godot/app_userdata/Terra Nova Uplink", "", tmp) == "",
		"a user folder under TEMP (APPDATA set to a temporary folder): allowed")
	_check(user_dir_error(real_ud, "true", tmp) == "", "a CI runner: allowed")
	_check(user_dir_error(real_ud, "", temp_roots(["C:\\", "C:/Users/someone/AppData"])) != "",
		"TEMP set to a drive's root or a folder that is not a temporary one: refused")
	_check(user_dir_error("C:/Users/someone/AppData/Local/Temp/UplinkLauncher/x/app_userdata/Terra Nova Uplink", "", tmp) != "",
		"an Uplink install under TEMP: refused")
	for g in ["C:/Program Files (x86)/GOG Galaxy/Games/Terra Nova Strike Force Centauri",
			"C:/Program Files (x86)/Steam/steamapps/common/Terra Nova Strike Force Centauri",
			"D:/SteamLibrary/steamapps/common/Terra Nova Strike Force Centauri", ""]:
		_check(game_dir_error(g) != "", "game folder '%s': refused (%s)" % [g, game_dir_error(g)])
	var base := OS.get_environment("TEMP").replace("\\", "/").path_join("uplink_guard_proof_%d" % Time.get_ticks_usec())
	var fake := base.path_join("fake")
	var plain := base.path_join("plain")
	DirAccess.make_dir_recursive_absolute(plain.path_join("TNOVA/DATA"))
	_check(game_dir_error(plain) != "", "a copy under TEMP without the fixtures' marker: refused")
	_check(make_fake_game(fake) == "" and game_dir_error(fake) == "", "a fake game made by make_fake_game: allowed")
	_check(make_fake_game(plain) != "", "make_fake_game in a folder that is not empty: refused")
	_check(make_fake_game("C:/Program Files (x86)/GOG Galaxy/Games/Terra Nova Strike Force Centauri") != ""
		and make_fake_game("C:/Users/someone/Games/TN") != "", "make_fake_game in a real-looking or non-temporary place: refused")
	DirAccess.remove_absolute(fake.path_join(MARK))
	for d in [fake.path_join("TNOVA"), fake, plain.path_join("TNOVA/DATA"), plain.path_join("TNOVA"), plain, base]:
		DirAccess.remove_absolute(d)
	_check(not DirAccess.dir_exists_absolute(base), "its own folder removed")
	print("%d / %d checks passed" % [_checks - _fails, _checks])
	quit(1 if _fails else 0)
