extends Node

const DEFAULT_SERVER_URL := "ws://127.0.0.1:9080" # En ligne : wss://ton-serveur.onrender.com

@export var car_scene: PackedScene = preload("res://voiture.tscn")
@export var spawn_height := 2.0
@export var spawn_spread := 3.0
@export var send_rate := 0.05

var _ws := WebSocketPeer.new()
var _my_id := -1
var _connected := false
var _send_timer := 0.0

var _players_root: Node3D = null
var _cars: Dictionary = {} # int -> Node3D
var _url_input: LineEdit = null
var _status_label: Label = null

func _ready() -> void:
	_players_root = Node3D.new()
	_players_root.name = "Players"
	add_child(_players_root)
	_build_ui()

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	_url_input = LineEdit.new()
	_url_input.text = DEFAULT_SERVER_URL
	_url_input.custom_minimum_size = Vector2(260, 0)
	vbox.add_child(_url_input)

	var join_btn := Button.new()
	join_btn.text = "Connexion"
	join_btn.pressed.connect(func() -> void: connect_to_relay(_url_input.text.strip_edges()))
	vbox.add_child(join_btn)

	_status_label = Label.new()
	_status_label.text = "Déconnecté"
	vbox.add_child(_status_label)

func connect_to_relay(url: String) -> void:
	if url.is_empty():
		return
	_clear_players()
	_ws = WebSocketPeer.new()
	var err: Error = _ws.connect_to_url(url)
	if err != OK:
		_status_label.text = "Erreur connexion (%s)" % err
		return
	_connected = false
	_status_label.text = "Connexion..."

func _process(delta: float) -> void:
	_ws.poll()
	var state := _ws.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			_status_label.text = "Connecté..."

		while _ws.get_available_packet_count() > 0:
			var pkt: PackedByteArray = _ws.get_packet()
			_handle_message(pkt.get_string_from_utf8())

		_send_local_state(delta)

	elif state == WebSocketPeer.STATE_CLOSING:
		_status_label.text = "Fermeture..."

	elif state == WebSocketPeer.STATE_CLOSED:
		if _connected:
			_connected = false
			_my_id = -1
			_clear_players()
			_status_label.text = "Déconnecté"

func _handle_message(text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var msg: Dictionary = parsed
	var msg_type: String = str(msg.get("type", ""))

	if msg_type == "welcome":
		_my_id = int(msg.get("id", -1))
		_status_label.text = "Connecté (ID %d)" % _my_id
		_spawn_car(_my_id, true)
		var peers: Array = msg.get("peers", [])
		for p in peers:
			_spawn_car(int(p), false)

	elif msg_type == "peer_joined":
		var peer_id: int = int(msg.get("id", -1))
		if peer_id != _my_id:
			_spawn_car(peer_id, false)

	elif msg_type == "peer_left":
		var peer_id: int = int(msg.get("id", -1))
		_remove_car(peer_id)

	elif msg_type == "state":
		var peer_id: int = int(msg.get("id", -1))
		if peer_id == _my_id or not _cars.has(peer_id):
			return
		var car: Node3D = _cars[peer_id]
		var target_pos := Vector3(float(msg.get("x", 0.0)), float(msg.get("y", 0.0)), float(msg.get("z", 0.0)))
		var target_rot_y: float = float(msg.get("rot_y", 0.0))
		if car.has_method("set_remote_state"):
			car.set_remote_state(target_pos, target_rot_y)
		else:
			car.global_position = target_pos
			car.rotation.y = target_rot_y

func _send_local_state(delta: float) -> void:
	if _my_id == -1 or not _cars.has(_my_id):
		return
	_send_timer += delta
	if _send_timer < send_rate:
		return
	_send_timer = 0.0

	var my_car: Node3D = _cars[_my_id]
	var data := {
		"type": "state",
		"x": my_car.global_position.x,
		"y": my_car.global_position.y,
		"z": my_car.global_position.z,
		"rot_y": my_car.rotation.y,
	}
	_ws.send_text(JSON.stringify(data))

func _spawn_car(id: int, is_local: bool) -> void:
	if _cars.has(id) or car_scene == null:
		return
	var car: Node3D = car_scene.instantiate()
	car.name = "Luge_%d" % id
	car.position = Vector3((id % 5) * spawn_spread, spawn_height, 0.0)
	if car.has_method("setup_player"):
		car.setup_player(is_local)
	_players_root.add_child(car)
	_cars[id] = car

func _remove_car(id: int) -> void:
	if not _cars.has(id):
		return
	var car: Node3D = _cars[id]
	_cars.erase(id)
	if is_instance_valid(car):
		car.queue_free()

func _clear_players() -> void:
	for car in _cars.values():
		if is_instance_valid(car):
			car.queue_free()
	_cars.clear()
