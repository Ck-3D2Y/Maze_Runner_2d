extends Node2D

# Maze Runner 2D — Gambler's Jam Edition (Godot 4.3)
# Procedural maze generator, Red-Hat Blue-Hoodie runner drawn in _draw(),
# Cranked to 11 overdrive dial, Wall Bombs [B], and Gambler's Slots [4].

@onready var bg_art: TextureRect = $BackgroundLayer/BgArt
@onready var stats_label: Label = $HUD/TopBar/HBox/StatsLabel
@onready var overlay: CenterContainer = $HUD/Overlay
@onready var title_label: Label = $HUD/Overlay/Panel/VBox/TitleLabel
@onready var desc_label: Label = $HUD/Overlay/Panel/VBox/DescLabel
@onready var perk_box: VBoxContainer = $HUD/Overlay/Panel/VBox/PerkBox
@onready var perk_btns: Array[Button] = [
	$HUD/Overlay/Panel/VBox/PerkBox/Perk1,
	$HUD/Overlay/Panel/VBox/PerkBox/Perk2,
	$HUD/Overlay/Panel/VBox/PerkBox/Perk3,
]
@onready var spin_btn: Button = $HUD/Overlay/Panel/VBox/PerkBox/SpinBtn
@onready var slot_label: Label = $HUD/Overlay/Panel/VBox/PerkBox/SlotLabel
@onready var play_btn: Button = $HUD/Overlay/Panel/VBox/PlayBtn

const BOARD_SIZE := 580.0

var running := false
var picking_perk := false
var level := 1
var score := 0
var elapsed := 0.0

var cols := 11
var rows := 11
var grid: Array = []
var visited := {}
var gems: Array[Vector2i] = []
var key_pos := Vector2i.ZERO
var has_key := false
var exit_pos := Vector2i.ZERO

var player_pos := Vector2(1.5, 1.5)
var player_radius := 0.3
var base_speed := 4.8
var stamina := 1.0
var stamina_drain := 0.45
var crank := 1
var crank_timer := 0.0
var bombs := 1
var has_radar := false
var gem_magnet := false
var active_perks: Array = []

var perk_pool := [
	{"name": "TURBO BOOTS (+18% Speed)", "id": "speed"},
	{"name": "LUNG CAPACITY (Better Sprint)", "id": "stamina"},
	{"name": "KEY RADAR (Compass Arrow)", "id": "radar"},
	{"name": "GEM MAGNET (Auto-Collect)", "id": "magnet"},
	{"name": "WALL BOMBS (+2 Bombs [B])", "id": "bombs"},
]

func _ready() -> void:
	if ResourceLoader.exists("res://bg.jpg"):
		bg_art.texture = load("res://bg.jpg")
	else:
		var img := Image.load_from_file(ProjectSettings.globalize_path("res://bg.jpg"))
		if img != null:
			bg_art.texture = ImageTexture.create_from_image(img)
	play_btn.pressed.connect(func(): start_run(false))
	spin_btn.pressed.connect(_on_spin_slots)
	for i in range(3):
		var idx := i
		perk_btns[i].pressed.connect(func(): _pick_perk(idx))
	build_maze(1)

func build_maze(lvl: int) -> void:
	var size := mini(25, 9 + lvl * 2)
	cols = size
	rows = size
	grid.clear()
	for y in range(size):
		var row := []
		row.resize(size)
		row.fill(1)
		grid.append(row)
	visited.clear()
	gems.clear()
	has_key = false

	_carve(1, 1)

	var open_cells: Array[Dictionary] = []
	for y in range(1, size - 1):
		for x in range(1, size - 1):
			if grid[y][x] == 0 and not (x == 1 and y == 1):
				var d := Vector2(x - 1, y - 1).length()
				open_cells.append({"pos": Vector2i(x, y), "dist": d})

	open_cells.sort_custom(func(a, b): return a["dist"] > b["dist"])
	exit_pos = open_cells[0]["pos"]

	var k_start := int(open_cells.size() * 0.25)
	var k_end := maxi(k_start + 1, int(open_cells.size() * 0.65))
	key_pos = open_cells[randi_range(k_start, mini(k_end, open_cells.size() - 1))]["pos"]

	var gem_target := mini(10, 3 + lvl)
	var tries := 0
	while gems.size() < gem_target and tries < 200:
		tries += 1
		var c: Vector2i = open_cells[randi() % open_cells.size()]["pos"]
		if c != exit_pos and c != key_pos and not gems.has(c):
			gems.append(c)

	player_pos = Vector2(1.5, 1.5)
	stamina = 1.0
	visited[Vector2i(1, 1)] = true
	_update_hud()
	queue_redraw()

func _carve(cx: int, cy: int) -> void:
	grid[cy][cx] = 0
	var dirs: Array[Vector2i] = [Vector2i(0, -2), Vector2i(2, 0), Vector2i(0, 2), Vector2i(-2, 0)]
	dirs.shuffle()
	for d: Vector2i in dirs:
		var nx: int = cx + d.x
		var ny: int = cy + d.y
		if nx > 0 and ny > 0 and nx < cols - 1 and ny < rows - 1 and grid[ny][nx] == 1:
			grid[cy + d.y / 2][cx + d.x / 2] = 0
			_carve(nx, ny)

func start_run(reset_all: bool) -> void:
	if reset_all:
		level = 1
		score = 0
		base_speed = 4.8
		stamina_drain = 0.45
		crank = 1
		bombs = 1
		has_radar = false
		gem_magnet = false
	elapsed = 0.0
	build_maze(level)
	running = true
	picking_perk = false
	overlay.visible = false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if picking_perk:
			if event.keycode == KEY_1: _pick_perk(0)
			elif event.keycode == KEY_2: _pick_perk(1)
			elif event.keycode == KEY_3: _pick_perk(2)
			elif event.keycode == KEY_4: _on_spin_slots()
			return
		if event.keycode == KEY_B and running:
			_use_bomb()
		elif event.keycode == KEY_R:
			start_run(true)

func _process(delta: float) -> void:
	if not running:
		return
	var dt := minf(0.05, delta)
	elapsed += dt

	if crank > 1:
		crank_timer -= dt
		if crank_timer <= 0.0:
			crank -= 1
			crank_timer = 3.5

	if gem_magnet:
		for i in range(gems.size() - 1, -1, -1):
			var g := gems[i]
			if Vector2(g.x + 0.5, g.y + 0.5).distance_to(player_pos) < 2.6:
				gems.remove_at(i)
				score += 200 if crank >= 11 else 100
				_add_crank(2)

	var mv := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): mv.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): mv.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): mv.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): mv.x += 1

	var moving := mv.length_squared() > 0.0
	var cranked_11 := crank >= 11
	var sprinting := moving and Input.is_key_pressed(KEY_SHIFT) and (cranked_11 or stamina > 0.05)

	if sprinting and not cranked_11:
		stamina = maxf(0.0, stamina - dt * stamina_drain)
	else:
		stamina = minf(1.0, stamina + dt * 0.28)

	if moving:
		var boost := 1.0 + (crank - 1) * 0.045
		var spd := base_speed * boost * (1.6 if sprinting else 1.0)
		var step := mv.normalized() * spd * dt
		_move_player(step.x, step.y)

	_update_hud()
	queue_redraw()

func _is_wall(tx: int, ty: int) -> bool:
	if tx < 0 or ty < 0 or tx >= cols or ty >= rows:
		return true
	return grid[ty][tx] == 1

func _collides(px: float, py: float) -> bool:
	var r := player_radius
	for ty in range(int(floor(py - r)), int(floor(py + r)) + 1):
		for tx in range(int(floor(px - r)), int(floor(px + r)) + 1):
			if _is_wall(tx, ty):
				return true
	return false

func _move_player(dx: float, dy: float) -> void:
	if not _collides(player_pos.x + dx, player_pos.y):
		player_pos.x += dx
	if not _collides(player_pos.x, player_pos.y + dy):
		player_pos.y += dy

	var cell := Vector2i(int(floor(player_pos.x)), int(floor(player_pos.y)))
	visited[cell] = true

	var gi := gems.find(cell)
	if gi != -1:
		gems.remove_at(gi)
		score += 200 if crank >= 11 else 100
		_add_crank(2)

	if not has_key and cell == key_pos:
		has_key = true
		score += 250
		_add_crank(3)

	if has_key and cell == exit_pos:
		running = false
		var bonus := maxi(50, int(round(500.0 - elapsed * 10.0)))
		score += bonus
		_add_crank(2)
		level += 1
		_open_perk_overlay(bonus)

func _add_crank(amount: int) -> void:
	crank = mini(11, crank + amount)
	crank_timer = 6.0

func _use_bomb() -> void:
	if bombs <= 0:
		return
	var cell := Vector2i(int(floor(player_pos.x)), int(floor(player_pos.y)))
	var blasted := false
	var cardinals: Array[Vector2i] = [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]
	for d: Vector2i in cardinals:
		var n: Vector2i = cell + d
		if n.x > 0 and n.y > 0 and n.x < cols - 1 and n.y < rows - 1 and grid[n.y][n.x] == 1:
			grid[n.y][n.x] = 0
			blasted = true
	if blasted:
		bombs -= 1
		_add_crank(1)
		_update_hud()
		queue_redraw()

func _open_perk_overlay(bonus: int) -> void:
	picking_perk = true
	title_label.text = "LEVEL %d CLEAR!" % (level - 1)
	desc_label.text = "Time bonus: +%d | Score: %d — Pick a power-up or spin the Slots!" % [bonus, score]
	var pool := perk_pool.duplicate()
	pool.shuffle()
	active_perks = pool.slice(0, 3)
	for i in range(3):
		perk_btns[i].text = "[%d] %s" % [i + 1, active_perks[i]["name"]]
		perk_btns[i].disabled = false
	spin_btn.disabled = false
	slot_label.text = "[ ? ] [ ? ] [ ? ] — Match 2 or 3 to win, no match = BUST!"
	perk_box.visible = true
	play_btn.visible = false
	overlay.visible = true

func _apply_perk_id(pid: String) -> void:
	match pid:
		"speed": base_speed *= 1.18
		"stamina": stamina_drain *= 0.65
		"radar": has_radar = true
		"magnet": gem_magnet = true
		"bombs": bombs += 2

func _pick_perk(idx: int) -> void:
	if not picking_perk:
		return
	_apply_perk_id(active_perks[idx]["id"])
	perk_box.visible = false
	play_btn.visible = true
	start_run(false)

func _on_spin_slots() -> void:
	if not picking_perk:
		return
	spin_btn.disabled = true
	for b in perk_btns:
		b.disabled = true

	var syms := ["7", "ZAP", "STAR", "BOMB", "SKULL"]
	var a: String = syms[randi() % syms.size()]
	var b: String = syms[randi() % syms.size()]
	var c: String = syms[randi() % syms.size()]

	var msg := "BUST! No match — empty-handed!"
	if a == b and b == c:
		if a == "7":
			crank = 11; score += 2000; base_speed *= 1.25
			msg = "TRIPLE 7s! Crank 11 + 2,000 Score + 25% Speed!"
		elif a == "ZAP":
			base_speed *= 1.35; stamina_drain *= 0.4
			msg = "TRIPLE ZAP! +35% Speed & Better Sprint!"
		elif a == "STAR":
			has_radar = true; gem_magnet = true
			msg = "TRIPLE STARS! Key Radar + Gem Magnet!"
		elif a == "BOMB":
			bombs += 5
			msg = "TRIPLE BOMBS! +5 Wall Bombs!"
		else:
			score += 2500; crank = 11; base_speed *= 0.85
			msg = "CURSED SKULLS! +2,500 Score & Crank 11!"
	elif a == b or b == c or a == c:
		var pair := a if (a == b or a == c) else b
		if pair == "7": _add_crank(5); score += 750; msg = "PAIR OF 7s! +5 Crank & +750 Score!"
		elif pair == "ZAP": base_speed *= 1.18; msg = "PAIR OF ZAP! +18% Speed!"
		elif pair == "STAR": has_radar = true; msg = "PAIR OF STARS! Key Radar Unlocked!"
		elif pair == "BOMB": bombs += 2; msg = "PAIR OF BOMBS! +2 Wall Bombs!"
		else: score += 1000; bombs = maxi(0, bombs - 1); msg = "PAIR OF SKULLS! +1,000 Score, -1 Bomb!"

	slot_label.text = "[ %s ] [ %s ] [ %s ] — %s" % [a, b, c, msg]
	await get_tree().create_timer(1.2).timeout
	perk_box.visible = false
	play_btn.visible = true
	start_run(false)

func _update_hud() -> void:
	stats_label.text = "LEVEL: %d   TIME: %.1fs   SCORE: %d   KEY: %s   CRANK: %d/11   BOMBS [B]: %d   SPRINT: %d%%" % [
		level, elapsed, score, ("YES!" if has_key else "NO"), crank, bombs, int(round(stamina * 100))
	]

func _draw() -> void:
	var vp := get_viewport_rect().size
	var origin := Vector2((vp.x - BOARD_SIZE) * 0.5, (vp.y - BOARD_SIZE) * 0.5 + 28.0)
	var ts := BOARD_SIZE / float(cols)

	# Gold border + dark maze backing
	draw_rect(Rect2(origin - Vector2(6, 6), Vector2(BOARD_SIZE + 12, BOARD_SIZE + 12)), Color("#ffbd01"))
	draw_rect(Rect2(origin, Vector2(BOARD_SIZE, BOARD_SIZE)), Color(0.07, 0.05, 0.11, 0.9))

	for y in range(rows):
		for x in range(cols):
			var pos := origin + Vector2(x * ts, y * ts)
			if grid[y][x] == 1:
				draw_rect(Rect2(pos, Vector2(ts, ts)), Color("#3b2459"))
				draw_rect(Rect2(pos + Vector2(2, 2), Vector2(ts - 4, maxf(3.0, ts * 0.22))), Color("#53357a"))
			else:
				draw_rect(Rect2(pos, Vector2(ts, ts)), Color("#1d152e"))
				if visited.has(Vector2i(x, y)):
					var d := maxf(4.0, ts * 0.16)
					draw_rect(Rect2(pos + Vector2((ts - d) * 0.5, (ts - d) * 0.5), Vector2(d, d)), Color("#362754"))

	# Exit Door
	var ex := origin + Vector2(exit_pos.x * ts, exit_pos.y * ts)
	draw_rect(Rect2(ex + Vector2(ts * 0.15, ts * 0.12), Vector2(ts * 0.7, ts * 0.76)), Color("#4ade80") if has_key else Color("#7f3340"))
	draw_rect(Rect2(ex + Vector2(ts * 0.28, ts * 0.24), Vector2(ts * 0.44, ts * 0.52)), Color("#0a0712"))

	# Golden Key
	if not has_key:
		var kp := origin + Vector2((key_pos.x + 0.5) * ts, (key_pos.y + 0.5) * ts)
		draw_rect(Rect2(kp - Vector2(ts * 0.2, ts * 0.1), Vector2(ts * 0.4, ts * 0.18)), Color("#ffbd01"))
		draw_rect(Rect2(kp - Vector2(ts * 0.22, ts * 0.18), Vector2(ts * 0.18, ts * 0.34)), Color("#ffbd01"))

	# Gems
	for g in gems:
		var gp := origin + Vector2((g.x + 0.5) * ts, (g.y + 0.5) * ts)
		var gs := ts * 0.26
		draw_rect(Rect2(gp - Vector2(gs * 0.5, gs * 0.5), Vector2(gs, gs)), Color("#38bdf8"))

	# Red-Hat Blue-Hoodie Pixel Character
	var pl := origin + player_pos * ts
	var s := ts * 0.88
	var tl := pl - Vector2(s * 0.5, s * 0.5)
	var p := func(rx: float, ry: float, rw: float, rh: float, col: Color):
		draw_rect(Rect2(tl + Vector2(rx * s, ry * s), Vector2(maxf(1.0, rw * s), maxf(1.0, rh * s))), col)

	p.call(0.18, 0.44, 0.64, 0.36, Color.WHITE)
	p.call(0.29, 0.76, 0.14, 0.20, Color("#111116"))
	p.call(0.57, 0.76, 0.14, 0.20, Color("#111116"))
	p.call(0.22, 0.48, 0.56, 0.30, Color("#0d35f2"))
	p.call(0.40, 0.54, 0.06, 0.08, Color.WHITE)
	p.call(0.54, 0.54, 0.06, 0.08, Color.WHITE)
	p.call(0.38, 0.66, 0.24, 0.04, Color.WHITE)
	p.call(0.30, 0.24, 0.40, 0.24, Color("#edd2aa"))
	p.call(0.37, 0.30, 0.07, 0.07, Color("#111116"))
	p.call(0.56, 0.30, 0.07, 0.07, Color("#111116"))
	p.call(0.38, 0.40, 0.24, 0.035, Color("#111116"))
	p.call(0.52, 0.43, 0.07, 0.045, Color("#111116"))
	p.call(0.32, 0.18, 0.36, 0.08, Color("#c91f16"))
	p.call(0.38, 0.10, 0.24, 0.09, Color("#c91f16"))
	p.call(0.44, 0.03, 0.12, 0.08, Color("#c91f16"))
	p.call(0.47, 0.00, 0.06, 0.04, Color("#a5f3fc"))

	if has_radar:
		var tgt := exit_pos if has_key else key_pos
		var ang := Vector2(tgt.x + 0.5 - player_pos.x, tgt.y + 0.5 - player_pos.y).angle()
		var rp := pl + Vector2(cos(ang), sin(ang)) * ts * 0.55 - Vector2(4, 4)
		draw_rect(Rect2(rp, Vector2(8, 8)), Color("#4ade80") if has_key else Color("#ffbd01"))
