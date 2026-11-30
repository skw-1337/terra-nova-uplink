# The mission editor's sandbox: a copy of the game's TNOVA\DATA that the editor reads and writes, so the game itself
# is never changed. Laid out as <sandbox>/TNOVA/DATA: the launcher lays that folder over the game in DOSBox to play a
# mission of it ("Play this mission"). The maps, the demos and the CD image stay read from the game; the grounds the
# editor's ground tool makes go into <sandbox>/TNOVA/MAPS (editor_terrain.gd), which nothing here ever touches.
# <sandbox>/uplink-sandbox.json remembers, for each file copied from the game, the game's file as it was (size, time)
# and the copy as it was made (md5). At the next start a game file that changed (an update, a repair, franciser) is
# copied again, unless the player changed the copy since: then the copy is kept and said. A game file that is gone
# takes its unchanged copy with it. Uplink's own side files (*.uplink-*, uplink-scripts.json, *.tmp, *.old) are
# never copied from the game.
# An earlier beta of the editor saved into the game itself (MISSn.RES beside MISSn.RES.uplink-original, ...):
# restore_game() copies that work into the sandbox first, then puts the game's own files back.
extends RefCounted

const ResFile := preload("res://scripts/res_file.gd")
const AtomicFile := preload("res://scripts/atomic_file.gd")

const MANIFEST := "uplink-sandbox.json"
const REGISTRY := "uplink-scripts.json"        # (mission_build.gd's)
const SIDE := ".uplink-"
const MARK := ".uplink-new"                    # (mission_new.gd's: a mission file Uplink wrote, in slot 18 or 28)
const SLOT_FILES := ["MISS18.RES", "MISS28.RES"]


# the sandbox of a game folder, by name: "steam", "gog", else "game-" and 8 hex of the folder's path
static func key_for(game_root: String) -> String:
	var low := game_root.replace("/", "\\").trim_suffix("\\").to_lower()
	if low.contains("steamapps"):
		return "steam"
	if low.contains("gog"):
		return "gog"
	return "game-" + low.md5_text().substr(0, 8)


# where the sandbox is when the launcher gave none (the .bat, a run from the Godot project)
static func default_dir(game_root: String) -> String:
	return ProjectSettings.globalize_path("user://editor_sandbox").path_join(key_for(game_root))


static func data_of(sandbox: String) -> String:
	return sandbox.path_join("TNOVA/DATA")


# a file of Uplink's own, never one of the game's
static func is_side_file(name: String) -> bool:
	var l := name.to_lower()
	return l.contains(SIDE) or l == REGISTRY or l == MANIFEST or l.ends_with(".tmp") or l.ends_with(".old")


static func _norm(p: String) -> String:
	return p.replace("\\", "/").simplify_path().trim_suffix("/").to_lower() + "/"


# "" when the sandbox can be there: an absolute folder that is neither in the game's folder nor holds it
static func place_error(sandbox: String, game_root: String) -> String:
	if sandbox == "" or not sandbox.is_absolute_path():
		return "no folder for it"
	var s := _norm(sandbox)
	var g := _norm(game_root)
	if s.begins_with(g) or g.begins_with(s):
		return "its folder (%s) is the game's own" % sandbox
	return ""


static func read_manifest(sandbox: String) -> Dictionary:
	var p := sandbox.path_join(MANIFEST)
	var j = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	if not (j is Dictionary) or not (j.get("files") is Dictionary):
		return {"version": 1, "files": {}}
	return j


static func _write_manifest(sandbox: String, man: Dictionary) -> bool:
	return AtomicFile.write_bytes(sandbox.path_join(MANIFEST), JSON.stringify(man, "\t", true).to_utf8_buffer())


# the game's file as it is now: {"size", "time"}
static func _stat(p: String) -> Dictionary:
	var f := FileAccess.open(p, FileAccess.READ)
	return {"size": f.get_length() if f != null else -1, "time": FileAccess.get_modified_time(p)}


# a copy written under another name, read back, then renamed onto the target (atomic_file.gd replace(): if the
# rename lost the target on the way, the new copy is kept beside it and said): "" or what went wrong
static func _copy(from: String, to: String) -> String:
	var d := FileAccess.get_file_as_bytes(from)
	if d.is_empty() and FileAccess.open(from, FileAccess.READ) == null:
		return "%s can't be read" % from.get_file()
	return AtomicFile.replace(to, d)


# a mission file Uplink's beta wrote into the game (slot 18 or 28, marked): never one of the game's
static func _uplinks_own(dir: String, name: String) -> bool:
	return SLOT_FILES.has(name.to_upper()) and FileAccess.file_exists(dir.path_join(name) + MARK)


# The sandbox made or brought up to date from the game's DATA folder:
#   {"error": "" or why there is none, "copied", "recopied", "removed": counts, "kept": [warnings], "legacy": bool}
# legacy: the game's folder holds side files of an earlier beta (the editor offers to put the game's files back).
static func prepare(sandbox: String, game_data: String) -> Dictionary:
	var out := {"error": "", "copied": 0, "recopied": 0, "removed": 0, "kept": [], "legacy": false}
	var dd := data_of(sandbox)
	DirAccess.make_dir_recursive_absolute(dd)
	if not DirAccess.dir_exists_absolute(dd):
		out["error"] = "%s can't be made" % dd
		return out
	var real := DirAccess.get_files_at(game_data)
	if real.is_empty():
		out["error"] = "the game's folder %s can't be read" % game_data
		return out
	var man := read_manifest(sandbox)
	var files: Dictionary = man["files"]
	man["game"] = game_data
	var seen := {}
	var sides := []                                  # (the sandbox's side files: those of a file copied again go with it)
	for n in DirAccess.get_files_at(dd):
		if n.to_lower().contains(SIDE):
			sides.append(n)
	for name in real:
		if is_side_file(name) or _uplinks_own(game_data, name):
			out["legacy"] = out["legacy"] or name.to_lower().contains(SIDE) or name.to_lower() == REGISTRY
			continue
		seen[name.to_upper()] = true
		var rp := game_data.path_join(name)
		var sp := dd.path_join(name)
		var st := _stat(rp)
		var e = files.get(name)
		var copy := false
		if not FileAccess.file_exists(sp):
			copy = true
		elif e is Dictionary:
			if int(e.get("size", -2)) == st["size"] and int(e.get("time", -2)) == st["time"]:
				continue
			if FileAccess.get_md5(sp) == str(e.get("md5", "")):
				copy = true                          # (the copy is as made: the game's new file takes its place)
			else:
				out["kept"].append("%s: the game's file changed, your edited copy is kept (Reset takes the game's)" % name)
				continue
		else:                                        # a copy the manifest does not know (put there by restore_game):
			st["md5"] = FileAccess.get_md5(ResFile.original_path(rp))   # the game's file is what it is told from
			files[name] = st
			continue
		# the game's own file (its kept original when the beta changed it in the game itself)
		var err := _copy(ResFile.original_path(rp), sp)
		if err != "":
			out["error"] = err
			_write_manifest(sandbox, man)
			return out
		st["md5"] = FileAccess.get_md5(sp)
		out["recopied" if e is Dictionary else "copied"] += 1
		files[name] = st
		for n in sides:                              # (a kept original of the old version would come back with the next script)
			if n.to_lower().begins_with(name.to_lower() + SIDE):
				DirAccess.remove_absolute(dd.path_join(n))
	for name in files.keys():
		if seen.has(str(name).to_upper()):
			continue
		var sp := dd.path_join(name)
		if not FileAccess.file_exists(sp) or FileAccess.get_md5(sp) == str(files[name].get("md5", "")):
			DirAccess.remove_absolute(sp)
			files.erase(name)
			out["removed"] += 1
		else:
			out["kept"].append("%s: the game no longer has it, your edited copy is kept" % name)
	if not _write_manifest(sandbox, man):
		out["error"] = "%s can't be written" % sandbox.path_join(MANIFEST)
	return out


# the side files an earlier beta left in the game's DATA folder
static func legacy_files(game_data: String) -> Array:
	var out := []
	for name in DirAccess.get_files_at(game_data):
		if name.to_lower().contains(SIDE) or name.to_lower() == REGISTRY:
			out.append(name)
	return out


# The game's DATA folder as the game shipped it, after an earlier beta edited it in place. First its work goes into
# the sandbox (each file it changed or made, with its side files), unless the sandbox's copy was changed since (newer
# work: kept); then each changed file gets its kept original back, the missions it made in slots 18 / 28 go, and
# every side file goes. {"error": "" or what was left as it is, "seeded": [...], "kept": [...], "restored": [...]}
static func restore_game(sandbox: String, game_data: String) -> Dictionary:
	var out := {"error": "", "seeded": [], "kept": [], "restored": []}
	var dd := data_of(sandbox)
	var names := DirAccess.get_files_at(game_data)
	var man := read_manifest(sandbox)
	var files: Dictionary = man["files"]
	var bases := {}
	for n in names:
		var i := n.to_lower().find(SIDE)
		if i > 0:
			bases[n.substr(0, i)] = true
	var errors := []
	var reg := game_data.path_join(REGISTRY)
	# 1. the beta's work into the sandbox
	for b in bases:
		var rp := game_data.path_join(b)
		var sp := dd.path_join(b)
		var e = files.get(b)
		if not FileAccess.file_exists(rp):
			continue                                 # (no work of the beta's left in it: only its original to put back)
		if FileAccess.file_exists(sp) and not (e is Dictionary and FileAccess.get_md5(sp) == str(e.get("md5", ""))):
			out["kept"].append(b)                    # (newer work in the sandbox: the game's version stays in the game)
			continue
		var err := _copy(rp, sp)
		for n in DirAccess.get_files_at(dd):            # (the sandbox's own side files of it: the beta's replace them)
			if err == "" and n.to_lower().begins_with(b.to_lower() + SIDE):
				DirAccess.remove_absolute(dd.path_join(n))
		for n in names:
			var l := n.to_lower()
			if err == "" and l.begins_with(b.to_lower() + SIDE) and not l.ends_with(".tmp") and not l.ends_with(".old"):
				err = _copy(game_data.path_join(n), dd.path_join(n))
		if err == "" and b.to_upper() == "RESBABL2.RES" and FileAccess.file_exists(reg):
			err = _copy(reg, dd.path_join(REGISTRY))
		if err != "":
			out["error"] = "the game was not touched: %s" % err
			return out
		out["seeded"].append(b)
	var babl := ""                                   # (RESBABL2.RES as the game's folder spells it, when the beta changed it)
	for b in bases:
		if b.to_upper() == "RESBABL2.RES":
			babl = b
	if babl == "" and FileAccess.file_exists(reg) and not FileAccess.file_exists(dd.path_join(REGISTRY)):
		var err := _copy(reg, dd.path_join(REGISTRY))   # (script parts without a changed RESBABL2: kept all the same)
		if err != "":
			out["error"] = "the game was not touched: %s" % err
			return out
	# 2. the game's own files back (not those whose sandbox copy was changed since: the beta's version stays in the game)
	var failed := {}
	for b in out["kept"]:
		failed[b] = true
	if not out["kept"].is_empty():
		errors.append("left in the game as the beta made them, your sandbox copies were changed since: %s" % ", ".join(out["kept"]))
	for b in bases:
		var rp := game_data.path_join(b)
		if failed.has(b):
			continue
		if _uplinks_own(game_data, b):
			if FileAccess.file_exists(rp) and DirAccess.remove_absolute(rp) != OK:
				errors.append("%s could not be removed" % b)
				failed[b] = true
				continue
		elif FileAccess.file_exists(rp + ResFile.ORIGINAL):
			var o := rp + ResFile.ORIGINAL
			if ResFile.parse(FileAccess.get_file_as_bytes(o)).is_empty():
				errors.append("%s is damaged: left as it is" % o.get_file())
				failed[b] = true
				continue
			var err := _copy(o, rp)
			if err != "" and not FileAccess.file_exists(rp):
				err += "; the game has no %s now: press Put the game's files back again" % b
			if err != "":
				errors.append(err)
				failed[b] = true
				continue
		out["restored"].append(b)
		for n in names:
			if n.to_lower().begins_with(b.to_lower() + SIDE):
				DirAccess.remove_absolute(game_data.path_join(n))
	# the script parts go from the game only once the sandbox has them and the game's RESBABL2 is its own again
	if FileAccess.file_exists(reg) and not (babl != "" and failed.has(babl)):
		if FileAccess.get_file_as_bytes(dd.path_join(REGISTRY)) == FileAccess.get_file_as_bytes(reg):
			DirAccess.remove_absolute(reg)
		else:
			errors.append("%s was left in the game (your sandbox has script parts of its own)" % REGISTRY)
	# 3. the sandbox's copies are now told from the game's files as they are back (a kept one stays as it was told)
	for b in bases:
		var rp := game_data.path_join(b)
		if out["kept"].has(b):
			continue
		if FileAccess.file_exists(rp) and not _uplinks_own(game_data, b):
			var st := _stat(rp)
			st["md5"] = FileAccess.get_md5(rp)
			files[b] = st
		else:
			files.erase(b)
	_write_manifest(sandbox, man)
	out["error"] = "; ".join(errors)
	return out


# One file of the sandbox back to the game's own (its kept original when the beta changed it in the game): "" or
# what went wrong
static func reset_file(sandbox: String, game_data: String, name: String) -> String:
	var rp := game_data.path_join(name)
	if not FileAccess.file_exists(rp):
		return "the game has no %s" % name
	var src := ResFile.original_path(rp)
	var sp := data_of(sandbox).path_join(name)
	var err := _copy(src, sp)
	if err != "":
		return err
	var man := read_manifest(sandbox)
	var st := _stat(rp)
	st["md5"] = FileAccess.get_md5(sp)
	man["files"][name] = st
	_write_manifest(sandbox, man)
	return ""
