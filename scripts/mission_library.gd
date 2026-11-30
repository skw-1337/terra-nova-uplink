# The player's own missions beyond the game's two free slots: a library of creations (.tnmod, mission_mod.gd: the
# changes only), played one at a time through a slot.
# The game has room for two missions of the player's own: 18 and 28 are the only numbers with a script module, a
# name and objective lines but no mission file (40 and 41 run mission 1's script; the exe also tests about 200
# mission numbers in its own code). So more missions are not more slots: every mission of one's own is kept here,
# and the one to play or change is put into a slot first (the slot's own mission is in the library already: each
# save of a mission of one's own writes it here too). The game's files stay restorable as before: the slot's
# mission comes and goes with mission_new.gd (RESGAME, RESMISS, RESPTERM kept as .uplink-original), its script
# with mission_build.gd, its ground with map_edit.gd (MAPS\UPLnn.RES).
# Where: TN_LIBRARY_DIR when set (the tests), else user://missions (Uplink's own folder, not the game's).
extends RefCounted

const Mod := preload("res://scripts/mission_mod.gd")


static func dir() -> String:
	var d := OS.get_environment("TN_LIBRARY_DIR")
	if d == "":
		d = "user://missions"
	DirAccess.make_dir_recursive_absolute(d)
	return d


# a name that is a file name on every system
static func _file_name(name: String, id: String) -> String:
	var out := ""
	for c in name.substr(0, 40):
		out += c if c.is_valid_identifier() or c in "0123456789 -" else "_"
	out = out.strip_edges()
	return "%s (%s).%s" % [out if out != "" else "mission", id, Mod.EXT]


# every creation of the library: [{"file", "name", "slot", "id", "what"}], by name
static func list() -> Array:
	var out := []
	var d := dir()
	for f in DirAccess.get_files_at(d):
		if f.get_extension().to_lower() != Mod.EXT:
			continue
		var mod := read(d.path_join(f))
		if mod.has("error") or not (mod.get("new") is Dictionary):
			continue
		var np: Dictionary = mod["new"]
		out.append({"file": f, "name": str(np.get("name", f.get_basename())), "slot": int(np.get("slot", 18)),
			"id": str(np.get("lib", "")), "what": Mod.summary(mod)})
	out.sort_custom(func(a, b): return a["name"].naturalnocasecmp_to(b["name"]) < 0)
	return out


static func read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > Mod.MAX_TEXT:
		return {"error": "%s can't be read" % path.get_file()}
	return Mod.from_text(f.get_as_text())


# a creation that is a mission of one's own written into the library (the one with the same id replaced): its file
# name, or "" (error: why)
static func keep(mod: Dictionary, error: Array) -> String:
	var np = mod.get("new")
	if not (np is Dictionary) or str(np.get("lib", "")) == "":
		error.append("only a mission of your own goes into the library")
		return ""
	var d := dir()
	var id := str(np["lib"])
	for e in list():
		if e["id"] == id:
			DirAccess.remove_absolute(d.path_join(e["file"]))
	var name := _file_name(str(np.get("name", "")), id)
	var f := FileAccess.open(d.path_join(name), FileAccess.WRITE)
	if f == null:
		error.append("%s could not be written" % name)
		return ""
	f.store_string(Mod.to_json(mod))
	f.close()
	return name


static func remove(file: String) -> String:
	var p := dir().path_join(file.get_file())
	if not FileAccess.file_exists(p):
		return ""
	return "" if DirAccess.remove_absolute(p) == OK else "%s could not be removed" % file


# the same creation for another slot (its file, its script's blocks): the slot a library mission goes into is the
# one that is free, or the one whose mission goes back to the library
static func for_slot(mod: Dictionary, slot: int) -> Dictionary:
	var m: Dictionary = mod.duplicate(true)
	m["new"]["slot"] = slot
	m["base"]["file"] = "MISS%d.RES" % slot
	var s = m.get("script")
	if s is Dictionary:
		for b in s.get("build", []):
			if b is Dictionary:
				b["mission"] = slot
	return m


static func new_id() -> String:
	return "%x%04x" % [int(Time.get_unix_time_from_system()), randi() & 0xFFFF]
