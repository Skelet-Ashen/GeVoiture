extends CharacterBody3D

@export_group("Déplacement & Élan")
@export var push_accel := 14.0      # Poussée vers l'avant (ui_up)
@export var max_speed := 22.0       # Vitesse max en poussant
@export var glide_drag := 1.2       # Très faible frottement : garde la vitesse sur la neige
@export var brake_force := 26.0     # Freinage (ui_down ou ui_accept / Espace)

@export_group("Tremplins & Gravité")
@export var ramp_launch_mult := 1.1 # Multiplicateur de hauteur en sortant d'un tremplin
@export var air_gravity_mult := 0.45 # Gravité en l'air (plus bas = saut plus long / planant)
@export var max_fall_speed := 25.0  # Vitesse max de chute

@export_group("Rotation (axe Y)")
@export var spin_speed := 3.2       # Vitesse de rotation sur elle-même (rad/s)
@export var spin_smooth := 10.0     # Douceur de démarrage/arrêt de la rotation

@export_group("Multijoueur")
@export var net_send_interval := 0.05

var _current_spin := 0.0
var _was_on_floor := false
var _last_floor_normal := Vector3.UP
var _net_timer := 0.0
var _target_pos := Vector3.ZERO
var _target_rot_y := 0.0

@onready var _camera: Camera3D = get_node_or_null("Camera3D")

func _ready() -> void:
	if _camera != null:
		_camera.current = is_multiplayer_authority()
	_target_pos = global_position
	_target_rot_y = rotation.y

func _physics_process(delta: float) -> void:
	if not is_local_player:
		global_position = global_position.lerp(_remote_pos, clampf(delta * 15.0, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, _remote_rot_y, clampf(delta * 15.0, 0.0, 1.0))
		return

	var steer: float = Input.get_axis("ui_left", "ui_right")
	var push_input: float = Input.get_axis("ui_up", "ui_down") # -1 = avancer, +1 = freiner
	var is_braking: bool = push_input > 0.0 or Input.is_action_pressed("ui_accept")

	# 1. Rotation sur l'axe vertical (Y)
	var target_spin: float = -steer * spin_speed
	_current_spin = move_toward(_current_spin, target_spin, spin_smooth * delta)
	rotate_y(_current_spin * delta)

	# 2. Vitesse horizontale actuelle
	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var forward_dir: Vector3 = -transform.basis.z
	forward_dir.y = 0.0
	forward_dir = forward_dir.normalized()

	# 3. Poussée vers l'avant (seulement au sol, ou garde un léger contrôle si tu veux)
	if push_input < 0.0 and is_on_floor():
		var push_strength: float = -push_input * push_accel
		horiz_vel += forward_dir * push_strength * delta
		if horiz_vel.length() > max_speed:
			horiz_vel = horiz_vel.normalized() * max_speed

	# 4. Freinage (au sol uniquement) ou glisse naturelle
	if is_braking and is_on_floor():
		var speed: float = horiz_vel.length()
		var new_speed: float = maxf(speed - brake_force * delta, 0.0)
		horiz_vel = horiz_vel.normalized() * new_speed if speed > 0.001 else Vector3.ZERO
	elif is_on_floor():
		horiz_vel = horiz_vel.move_toward(Vector3.ZERO, glide_drag * delta)

	# 5. Gestion sol / décollage tremplin / gravité en l'air
	if is_on_floor():
		_was_on_floor = true
		_last_floor_normal = get_floor_normal()
		# On projette la vitesse le long de la pente du tremplin pour monter proprement
		var slope_up_speed: float = _compute_ramp_vertical_speed(horiz_vel, _last_floor_normal)
		velocity.y = maxf(slope_up_speed, -1.0)
	else:
		# Au moment exact où on quitte le tremplin en montant : impulsion verticale !
		if _was_on_floor:
			_was_on_floor = false
			var launch_vy: float = _compute_ramp_vertical_speed(horiz_vel, _last_floor_normal)
			if launch_vy > 0.5:
				velocity.y = launch_vy * ramp_launch_mult

		# Chute avec gravité allégée pour des sauts amples
		velocity.y += (get_gravity().y * air_gravity_mult) * delta
		velocity.y = maxf(velocity.y, -max_fall_speed)

	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.z

	move_and_slide()

	if multiplayer.has_multiplayer_peer() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_net_timer += delta
		if _net_timer >= net_send_interval:
			_net_timer = 0.0
			_sync_transform.rpc(global_position, rotation.y)

@rpc("any_peer", "unreliable")
func _sync_transform(pos: Vector3, rot_y: float) -> void:
	if is_multiplayer_authority():
		return
	_target_pos = pos
	_target_rot_y = rot_y

func _compute_ramp_vertical_speed(horiz_vel: Vector3, floor_normal: Vector3) -> float:
	# Si le sol est plat (normal.y proche de 1), pas d'impulsion verticale
	if floor_normal.y >= 0.99 or floor_normal.y <= 0.1:
		return 0.0
	# La pente monte dans la direction opposée à la composante horizontale de la normale
	var uphill_dir: Vector3 = Vector3(-floor_normal.x, 0.0, -floor_normal.z).normalized()
	var speed_up_ramp: float = horiz_vel.dot(uphill_dir)
	if speed_up_ramp <= 0.0:
		return 0.0
	# Pente = sin(angle) / cos(angle) = sqrt(1 - ny^2) / ny
	var slope_ratio: float = sqrt(maxf(1.0 - floor_normal.y * floor_normal.y, 0.0)) / floor_normal.y
	return speed_up_ramp * slope_ratio

var is_local_player := true
var _remote_pos := Vector3.ZERO
var _remote_rot_y := 0.0

func setup_player(local: bool) -> void:
	is_local_player = local
	if _camera != null:
		_camera.current = is_local_player
	_remote_pos = global_position
	_remote_rot_y = rotation.y

func set_remote_state(pos: Vector3, rot_y: float) -> void:
	_remote_pos = pos
	_remote_rot_y = rot_y
