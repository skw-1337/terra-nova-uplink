# What the bridge sends to the window (viewer.gd, hud_udp), taken off Windows' hands as it comes, by a thread of its own.
# Windows keeps 64 KB of it at most, and the window only looked once a picture: a page of the game (640 x 480: 6 packets of
# 60 000 bytes, 8 ms apart) had to be read as it came. At 30 pictures a second (a frame limit, a slow PC) none came whole,
# and the window stayed black where the game showed its menu. Measured, 12 pages sent: 12 whole at 60 pictures a second, 6
# at 50, 2 at 45, 0 to 2 at 40, none at 35 and under; with the thread, 12 at every rate tried, 20 to 144.
# Now they wait in the socket's own memory (4 MB) until the window takes them.
extends Node

const MANY := 48                             # packets waiting (65 000 bytes at most each): enough, the next ones stay with
                                             # Windows, which forgets them, until the window comes (a map loading takes seconds)
var sock: PacketPeerUDP
var lock := Mutex.new()                      # (a socket is not made for two threads at once)
var worker: Thread = null
var over := false
var waiting := 0


func start(s: PacketPeerUDP) -> void:
	sock = s
	worker = Thread.new()
	worker.start(func() -> void:             # (not one of this node's functions: it could not be freed while that runs)
		while not over:
			lock.lock()
			if waiting < MANY:
				waiting = sock.get_available_packet_count()    # (that call reads all that has come)
			lock.unlock()
			OS.delay_msec(4))


# all that has come since the last picture, oldest first
func take() -> Array[PackedByteArray]:
	lock.lock()
	var out := all_of(sock)
	waiting = 0
	lock.unlock()
	return out


# all that waits on a socket, oldest first
static func all_of(s: PacketPeerUDP) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	while s.get_available_packet_count() > 0:
		out.append(s.get_packet())
	return out


# the thread ends with the node, however it goes: one left running would keep the program from closing
func _notification(what: int) -> void:
	if (what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE) and worker != null:
		over = true
		worker.wait_to_finish()
		worker = null
