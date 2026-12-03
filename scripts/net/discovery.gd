class_name LanDiscovery
extends Node
## LAN server discovery over UDP broadcast (port Net.DISCOVERY_PORT = 24566).
##
## HOST side:   advertise(info)  -> sends a beacon ~1 Hz to 255.255.255.255 (+ 127.0.0.1 for same-machine play)
##              update_info(info) / stop_advertising()
##              info keys: name, players, max, version, in_game, port
## CLIENT side: listen() -> emits servers_found(list) whenever the list changes (and at least every second while listening)
##              list items: {ip, name, players, max, version, in_game, port, compatible}
##              servers are dropped 3 s after their last beacon.  stop_listening()
## A beacon is JSON: {"magic": "REDLINE", ...info}.  Several hosts on one LAN are all listed (keyed by ip:port).
##
## Net.start_discovery()/stop_discovery() delegate here (see dev-docs/CONTRACTS_0.4_NET.md).

signal servers_found(list: Array)

const MAGIC := "REDLINE"
const PORT := 24566
const BEACON_INTERVAL := 1.0
const EXPIRE := 3.0

var port := PORT
var version := ""                       # our protocol version (for "compatible")
var extra_targets: Array[String] = ["127.0.0.1"]   # unicast targets besides broadcast (same-machine testing)

var _tx: PacketPeerUDP
var _rx: PacketPeerUDP
var _info := {}
var _beacon_t := 0.0
var _emit_t := 0.0
var _servers := {}                      # "ip:port" -> server dict + "_seen" (msec)
var _last_sig := ""

func _init() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var net: Node = tree.root.get_node_or_null("Net") if tree != null else null
	if net != null and "PROTOCOL_VERSION" in net:
		version = net.PROTOCOL_VERSION
	if net != null and "DISCOVERY_PORT" in net:
		port = net.DISCOVERY_PORT

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

# ------------------------------------------------------------------ host
func advertise(info: Dictionary) -> void:
	_info = info.duplicate()
	if _tx == null:
		_tx = PacketPeerUDP.new()
		_tx.set_broadcast_enabled(true)
	_beacon_t = 0.0   # send right away
	set_process(true)

func update_info(info: Dictionary) -> void:
	_info.merge(info, true)

func is_advertising() -> bool:
	return _tx != null

func stop_advertising() -> void:
	if _tx != null:
		_tx.close()
	_tx = null

func _send_beacon() -> void:
	var payload := _info.duplicate()
	payload["magic"] = MAGIC
	if not payload.has("version"):
		payload["version"] = version
	var bytes := JSON.stringify(payload).to_utf8_buffer()
	for target in ["255.255.255.255"] + extra_targets:
		_tx.set_dest_address(target, port)
		_tx.put_packet(bytes)

# ------------------------------------------------------------------ client
## Starts listening for beacons. Returns OK or the bind error (e.g. the port is taken by another listener).
func listen() -> Error:
	if _rx != null:
		return OK
	_rx = PacketPeerUDP.new()
	var err := _rx.bind(port, "*")
	if err != OK:
		_rx = null
		return err
	_servers.clear()
	_last_sig = ""
	_emit_t = 0.0
	set_process(true)
	return OK

func is_listening() -> bool:
	return _rx != null

func stop_listening() -> void:
	if _rx != null:
		_rx.close()
	_rx = null
	_servers.clear()

func servers() -> Array:
	var out := []
	for k in _servers:
		var s: Dictionary = _servers[k].duplicate()
		s.erase("_seen")
		out.append(s)
	out.sort_custom(func(a, b): return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	return out

func _receive() -> void:
	while _rx.get_available_packet_count() > 0:
		var pkt := _rx.get_packet()
		var ip := _rx.get_packet_ip()
		var data = JSON.parse_string(pkt.get_string_from_utf8())
		if typeof(data) != TYPE_DICTIONARY or data.get("magic", "") != MAGIC:
			continue
		var game_port := int(data.get("port", 24565))
		# the same host reached through broadcast AND loopback: prefer the real LAN address
		if ip == "127.0.0.1" or ip.begins_with("::ffff:127."):
			var dup := false
			for k in _servers:
				if int(_servers[k]["port"]) == game_port and str(_servers[k]["name"]) == str(data.get("name", "")) \
						and _servers[k]["ip"] != "127.0.0.1":
					dup = true
			if dup:
				continue
			ip = "127.0.0.1"
		else:
			# a LAN beacon replaces a loopback entry of the same host
			var lo := "127.0.0.1:%d" % game_port
			if _servers.has(lo) and str(_servers[lo]["name"]) == str(data.get("name", "")):
				_servers.erase(lo)
		var key := "%s:%d" % [ip, game_port]
		var ver := str(data.get("version", ""))
		_servers[key] = {
			"ip": ip,
			"port": game_port,
			"name": str(data.get("name", "HOST")).substr(0, 24),
			"players": int(data.get("players", 1)),
			"max": int(data.get("max", 4)),
			"version": ver,
			"in_game": bool(data.get("in_game", false)),
			"compatible": version == "" or ver == version,
			"_seen": Time.get_ticks_msec(),
		}

func _expire() -> void:
	var now := Time.get_ticks_msec()
	for k in _servers.keys():
		if now - int(_servers[k]["_seen"]) > int(EXPIRE * 1000.0):
			_servers.erase(k)

# ------------------------------------------------------------------ loop
func _process(delta: float) -> void:
	if _tx == null and _rx == null:
		set_process(false)
		return
	if _tx != null:
		_beacon_t -= delta
		if _beacon_t <= 0.0:
			_beacon_t = BEACON_INTERVAL
			_send_beacon()
	if _rx != null:
		_receive()
		_expire()
		_emit_t -= delta
		var list := servers()
		var sig := JSON.stringify(list)
		if sig != _last_sig or _emit_t <= 0.0:
			_last_sig = sig
			_emit_t = 1.0
			servers_found.emit(list)

func _exit_tree() -> void:
	stop_advertising()
	stop_listening()
