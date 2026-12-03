extends Node

const DEFAULT_PORT := 9080
const DEFAULT_SERVER_URL := "ws://127.0.0.1:9080" # Remplace par wss://... en ligne

@export var car_scene: PackedScene = preload("res://voiture.tscn")
@export var spawn_height := 2.0
@export var spawn_spread := 3.0

var _players_root: Node = null
var _ui_layer: CanvasLayer = null
var _url_input: LineEdit = null
var _status_label: Label = null
var _spawn_index := 0

func _ready() -> void:
	_players_root = Node3D.new()
	_players_root.name = "Players"
	add_child(_players_root)

	_build_simple_ui()
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func _build_simple_ui() -> void:
	_ui_layer = CanvasLayer.new()
	add_child(_ui_layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	_ui_layer.add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	_url_input = LineEdit.new()
	_url_input.text = DEFAULT_SERVER_URL
	_url_input.custom_minimum_size = Vector2(260, 0)
	vbox.add_child(_url_input)

	var hbox := HBoxContainer.new()
	vbox.add_child(hbox)

	var host_btn := Button.new()
	host_btn.text = "Héberger"
	host_btn.pressed.connect(host_game)
	hbox.add_child(host_btn)

	var join_btn := Button.new()
	join_btn.text = "Rejoindre"
	join_btn.pressed.connect(func() -> void: join_game(_url_input.text.strip_edges()))
	hbox.add_child(join_btn)

	_status_label = Label.new()
	_status_label.text = "Déconnecté"
	vbox.add_child(_status_label)

func host_game() -> void:
	_reset_peer()
	var peer := WebSocketMultiplayerPeer.new()
	var err: Error = peer.create_server(DEFAULT_PORT)
	if err != OK:
		_status_label.text = "Erreur host (%s)" % err
		return

	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_status_label.text = "Héberge sur port %d (ID 1)" % DEFAULT_PORT
	_spawn_player(1)

func join_game(url: String) -> void:
	if url.is_empty():
		return
	_reset_peer()
	var peer := WebSocketMultiplayerPeer.new()
	var err: Error = peer.create_client(url)
	if err != OK:
		_status_label.text = "Erreur URL (%s)" % err
		return

	multiplayer.multiplayer_peer = peer
	_status_label.text = "Connexion à %s..." % url

func _reset_peer() -> void:
	if multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.disconnect(_on_peer_connected)
	if multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.disconnect(_on_peer_disconnected)
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

	for child in _players_root.get_children():
		child.queue_free()
	_spawn_index = 0

func _on_connected_to_server() -> void:
	var my_id: int = multiplayer.get_unique_id()
	_status_label.text = "Connecté (ID %d)" % my_id
	_spawn_player(my_id)

func _on_connection_failed() -> void:
	_status_label.text = "Échec de connexion"

func _on_server_disconnected() -> void:
	_status_label.text = "Serveur déconnecté"
	_reset_peer()

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_spawn_player(id)
		# Demande aux clients existants de créer le nouveau joueur chez eux
		_rpc_spawn_player.rpc(id, _spawn_index - 1)

func _on_peer_disconnected(id: int) -> void:
	_remove_player(id)
	if multiplayer.is_server():
		_rpc_remove_player.rpc(id)

@rpc("authority", "reliable")
func _rpc_spawn_player(id: int, idx: int) -> void:
	if _players_root.has_node(str(id)):
		return
	_spawn_player_at(id, idx)

@rpc("authority", "reliable")
func _rpc_remove_player(id: int) -> void:
	_remove_player(id)

func _spawn_player(id: int) -> void:
	if _players_root.has_node(str(id)):
		return
	var idx := _spawn_index
	_spawn_index += 1
	_spawn_player_at(id, idx)

func _spawn_player_at(id: int, idx: int) -> void:
	if car_scene == null:
		return
	var car := car_scene.instantiate()
	car.name = str(id)
	car.set_multiplayer_authority(id)
	car.position = Vector3(idx * spawn_spread, spawn_height, 0.0)
	_players_root.add_child(car)

func _remove_player(id: int) -> void:
	var player := _players_root.get_node_or_null(str(id))
	if player != null:
		player.queue_free()
