extends Node
class_name AIPlayerController

signal move_command(direction: Vector2)
signal shoot_command

@export var player: Player
@export var reaction_time: float = 0.15
@export var aggressive_mode: bool = false
@export var dodge_distance: float = 80.0

var _path: Array[Vector2] = []
var _current_path_index: int = 0
var _reaction_timer: float = 0.0
var _shoot_cooldown: float = 0.0
var _last_position: Vector2

enum State {
	IDLE,
	DODGING,
	ATTACKING,
	COLLECTING_POWERUP
}

var _current_state: State = State.IDLE
var _target_position: Vector2
var _enabled: bool = false

func _ready() -> void:
	if player:
		_last_position = player.global_position

func enable_ai() -> void:
	_enabled = true
	set_process(true)

func disable_ai() -> void:
	_enabled = false
	set_process(false)

func _process(delta: float) -> void:
	if not _enabled or not player or not is_instance_valid(player):
		return
	
	_reaction_timer -= delta
	_shoot_cooldown -= delta
	
	if _reaction_timer > 0:
		return
	
	_reaction_timer = reaction_time
	
	# Analyze situation
	analyze_and_decide()
	
	# Execute movement
	execute_movement(delta)
	
	# Execute shooting
	execute_shooting()

func analyze_and_decide() -> void:
	var threats = get_immediate_threats()
	var powerups = get_nearby_powerups()
	
	# Priority 1: Dodge immediate threats
	if threats.size() > 0:
		var closest_threat = get_closest_threat(threats)
		if player.global_position.distance_to(closest_threat.global_position) < dodge_distance:
			_current_state = State.DODGING
			_target_position = calculate_dodge_position(closest_threat)
			recalculate_path()
			return
	
	# Priority 2: Collect nearby powerups
	if powerups.size() > 0 and randf() < 0.7:
		_current_state = State.COLLECTING_POWERUP
		_target_position = powerups[0].global_position
		recalculate_path()
		return
	
	# Priority 3: Offensive positioning or patrol
	if aggressive_mode:
		_current_state = State.ATTACKING
		_target_position = get_aggressive_position()
	else:
		_current_state = State.IDLE
		_target_position = get_patrol_position()
	
	# Recalculate path if target changed significantly
	if _last_position.distance_to(_target_position) > 50.0:
		recalculate_path()
		_last_position = _target_position

func get_immediate_threats() -> Array:
	var threats = []
	
	# Get bullets
	var bullets = get_tree().get_nodes_in_group("enemy_bullets")
	for bullet in bullets:
		if bullet and is_instance_valid(bullet):
			if bullet.global_position.distance_to(player.global_position) < 200.0:
				threats.append(bullet)
	
	# Get enemies
	var enemies = get_tree().get_nodes_in_group("enemies")
	for enemy in enemies:
		if enemy and is_instance_valid(enemy):
			if enemy.global_position.distance_to(player.global_position) < 150.0:
				threats.append(enemy)
	
	# Get homing missiles
	var missiles = get_tree().get_nodes_in_group("homing_missiles")
	for missile in missiles:
		if missile and is_instance_valid(missile):
			threats.append(missile)
	
	return threats

func get_closest_threat(threats: Array) -> Node2D:
	var closest = threats[0]
	var min_distance = player.global_position.distance_to(closest.global_position)
	
	for threat in threats:
		var dist = player.global_position.distance_to(threat.global_position)
		if dist < min_distance:
			min_distance = dist
			closest = threat
	 
	return closest

func calculate_dodge_position(threat: Node2D) -> Vector2:
	# Calculate perpendicular dodge direction
	var threat_dir = (threat.global_position - player.global_position).normalized()
	
	# Try perpendicular directions
	var dodge_options = [
		threat_dir.rotated(PI / 2),
		threat_dir.rotated(-PI / 2),
		-threat_dir
	]
	
	var viewport = player.get_viewport_rect()
	var best_dodge = player.global_position
	var best_score = -INF
	
	for dodge_dir in dodge_options:
		var potential_pos = player.global_position + dodge_dir * dodge_distance
		
		# Check if in bounds
		if potential_pos.x < 16 or potential_pos.x > viewport.size.x - 16:
			continue
		if potential_pos.y < 16 or potential_pos.y > viewport.size.y - 16:
			continue
		
		# Score based on distance from threats
		var score = 0.0
		for t in get_immediate_threats():
			if t and is_instance_valid(t):
				score += potential_pos.distance_to(t.global_position)
		
		if score > best_score:
			best_score = score
			best_dodge = potential_pos
	
	return best_dodge

func get_nearby_powerups() -> Array:
	var powerups = []
	var all_powerups = get_tree().get_nodes_in_group("powerups")
	
	for pu in all_powerups:
		if pu and is_instance_valid(pu):
			if pu.global_position.distance_to(player.global_position) < 150.0:
				powerups.append(pu)
	
	# Sort by distance
	powerups.sort_custom(func(a, b): 
		return a.global_position.distance_to(player.global_position) < b.global_position.distance_to(player.global_position)
	)
	
	return powerups

func get_aggressive_position() -> Vector2:
	var enemies = get_tree().get_nodes_in_group("enemies")
	if enemies.size() > 0:
		var target_enemy = enemies[randi() % enemies.size()]
		if is_instance_valid(target_enemy):
			# Position below enemy for shooting
			return Vector2(target_enemy.global_position.x, player.global_position.y)
	
	return get_patrol_position()

func get_patrol_position() -> Vector2:
	var viewport = player.get_viewport_rect()
	return Vector2(
		randf_range(100, viewport.size.x - 100),
		randf_range(viewport.size.y * 0.6, viewport.size.y - 50)
	)

func recalculate_path() -> void:
	var obstacles = get_immediate_threats()
	var viewport = player.get_viewport_rect()
	_path = AIUtils.astar_pathfind(
		player.global_position,
		_target_position,
		obstacles,
		20.0,
		viewport.size
	)
	_current_path_index = 0
	 

func execute_movement(delta: float) -> void:
	if _path.size() == 0:
		return
	
	if _current_path_index >= _path.size():
		_path.clear()
		return
	
	var target = _path[_current_path_index]
	var direction = (target - player.global_position).normalized()
	
	# Check if reached current waypoint
	if player.global_position.distance_to(target) < 15.0:
		_current_path_index += 1
		if _current_path_index >= _path.size():
			_path.clear()
			return
	
	move_command.emit(direction)

func execute_shooting() -> void:
	if _shoot_cooldown > 0:
		return
	
	var enemies = get_tree().get_nodes_in_group("enemies")
	var can_shoot = false
	
	# Check if any enemy is in front
	for enemy in enemies:
		if enemy and is_instance_valid(enemy):
			if abs(enemy.global_position.x - player.global_position.x) < 30.0:
				if enemy.global_position.y < player.global_position.y:
					can_shoot = true
					break
	
	# Shoot periodically even if no target (suppressing fire)
	if can_shoot or (_current_state == State.ATTACKING and randf() < 0.3):
		shoot_command.emit()
		_shoot_cooldown = 0.3
		
