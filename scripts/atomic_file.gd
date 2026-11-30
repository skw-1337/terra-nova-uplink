# Files in Uplink's user folder that two Uplink windows can share (the co-op host and a guest started on the same PC,
# or two copies at once): each is written under a name of its own (".part" + the process id) and then renamed onto
# the real name, so that the other window never reads half a file, nor two windows write into the same one. The
# mission editor's files are replaced the same way (replace()).
extends RefCounted


static func tmp_name(dst: String) -> String:
	return "%s.part%d" % [dst, OS.get_process_id()]


# Puts the finished temporary file in place. When the rename fails (the other window holds the file open, having
# written it first): the temporary file is dropped and the one already there is kept.
static func commit(tmp: String, dst: String) -> bool:
	tmp = ProjectSettings.globalize_path(tmp)
	dst = ProjectSettings.globalize_path(dst)
	if DirAccess.rename_absolute(tmp, dst) == OK:
		return true
	DirAccess.remove_absolute(tmp)
	return FileAccess.file_exists(dst)


# A game data file replaced whole: written beside it as <dst>.tmp, read back (a write cut short by a full disk says
# nothing), then renamed onto dst, never copied over it (a copy cut short would leave dst half written). "" or what
# went wrong, dst then as it was and no .tmp left; the .tmp stays only if the rename lost dst on the way (then it is
# the only copy, and said).
static func replace(dst: String, data: PackedByteArray) -> String:
	var tmp := dst + ".tmp"
	var had := FileAccess.file_exists(dst)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "%s could not be written (is the folder write-protected?)" % tmp.get_file()
	f.store_buffer(data)
	f.close()
	if FileAccess.get_file_as_bytes(tmp) != data:
		DirAccess.remove_absolute(tmp)
		return "%s was not written whole (disk full?)" % tmp.get_file()
	if DirAccess.rename_absolute(tmp, dst) == OK:
		return "" if FileAccess.get_file_as_bytes(dst) == data else "%s was not written whole" % dst.get_file()
	for i in 5:                                      # (Godot on Windows removes dst before the move: tried again a moment later)
		if FileAccess.file_exists(dst) or not had:
			break
		OS.delay_msec(100)
		if DirAccess.rename_absolute(tmp, dst) == OK:
			return "" if FileAccess.get_file_as_bytes(dst) == data else "%s was not written whole" % dst.get_file()
	if FileAccess.file_exists(dst) or not had:
		DirAccess.remove_absolute(tmp)
		return "%s could not be replaced (in use?): left as it was" % dst.get_file()
	return "%s could not be replaced (the new version is in %s)" % [dst.get_file(), tmp.get_file()]


static func write_bytes(dst: String, data: PackedByteArray) -> bool:
	var tmp := tmp_name(dst)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	return commit(tmp, dst)
