extends Node3D
## Экран режима «Последний выживший» на одном устройстве: поле 22×16, пешки, карты в руке.
## Вся логика — в rules.gd; здесь только показ и ввод.

signal exit_to_menu
signal restart_game

const Rules = preload("res://scripts/chess/rules.gd")
const Models = preload("res://scripts/world/models.gd")
const Fx = preload("res://scripts/chess/fx.gd")
const Themes = preload("res://scripts/chess/themes.gd")

const TIER_COL := [Color("a8612f"), Color("8c9fc0"), Color("f4c430")]
const SAFE_COL := Color("2fbf8f")
const BOARD_WHITE := Color("d8d4c8")   # пока клетку не открыли, поле выглядит шахматной доской
const BOARD_BLACK := Color("34323b")
const REACH_COL := Color(0.2, 0.65, 1.0, 0.6)
const GROUP_COL := {"Ближняя атака": Color("9c3b2e"), "Дальняя атака": Color("a0621f"), "Массовая атака": Color("8a2f66"),
	"Заклинание": Color("4b3a9e"), "Лечение": Color("2f7a45"), "Защита": Color("2b5d8a"), "Передвижение": Color("5d6b1f"), "Редкая": Color("9a7a10")}
const DIR_NAMES := {Vector2i(1, 0): "Вправо →", Vector2i(-1, 0): "← Влево", Vector2i(0, 1): "Вниз ↓", Vector2i(0, -1): "Вверх ↑"}

var cfg: Dictionary = {}
var r                                  # rules.gd
var pawns: Array = []
var tags: Array = []
var cells_mm: MultiMesh
var hl_mm: MultiMesh
var owner_mm: MultiMesh                 # метка игрока на открытой клетке
var cam: Camera3D
var cam_focus := Vector3.ZERO
var cam_goal := Vector3.ZERO
var cam_dist := 9.5
var busy := false
var waiting := true                    # экран «передай устройство»
var sel := -1                          # выбранная карта в руке
var first_target := -1                 # первая цель «Рикошета»
var lit: Array = []                    # подсвеченные клетки

var ui: CanvasLayer
var root: Control
var info_lbl: Label
var hp_bar: ProgressBar
var fx_lbl: Label
var turn_lbl: Label
var score_box: HFlowContainer    # здоровье всех игроков сверху
var log_lbl: Label
var log_lines: Array = []
var hint_lbl: Label
var actions: HBoxContainer
var hand_box: HBoxContainer
var bottom: PanelContainer
var card_panel: PanelContainer
var card_box: VBoxContainer
var overlay: ColorRect
var overlay_box: VBoxContainer

# сеть и зритель
var net := false
var spectator := false
var my_seat := -1
var my_seats: Array = []          # все места, за которые играют с этого телефона
var _last_local := -1             # кто из них держал телефон последним
var _queue: Array = []          # действия, пришедшие по сети, по порядку
var _last_seq := 0
var _sent := false              # свой ход отправлен, ждём его обратно от сервера
var _replaying := false
var _offline := {}
var _seats := {}                # cid → место
# камера
var fx                          # анимации карт
var drone := false              # ближний пролёт во время атак (у зрителя)
var cine := false
var _cine_eye := Vector3.ZERO
var _cine_look := Vector3.ZERO
var _look := Vector3.ZERO
var yaw := 0.0
var _shake := 0.0
var turn_log: Array = []        # что случилось за ход: для зрителя
var journal: Label
var journal_title: Label
var drone_btn: Button

var theme_id := "classic"
var frames_mm: MultiMesh        # рамки открытых клеток на пёстрых полях

var _press := false
var _drag := false
var _press_pos := Vector2.ZERO
var _touches := {}
var _pinch := 0.0

func _ready() -> void:
	net = cfg.get("net", false)
	spectator = cfg.get("spectator", false)
	my_seat = int(cfg.get("my_seat", -1))
	my_seats = cfg.get("my_seats", [my_seat] if my_seat >= 0 else [])
	_replaying = cfg.get("replay", false)
	var looks := DB.unique_looks(cfg["players"])
	for i in cfg["players"].size():
		var pl: Dictionary = cfg["players"][i]
		_seats[int(pl.get("cid", -1))] = i
		pl["hero"] = looks[i]
	r = Rules.new()
	var seed_: int = cfg.get("seed", randi() % 1000000)
	r.setup(cfg["players"], seed_, DB.die_faces(cfg.get("die", "D6")))
	_build_world()
	_build_ui()
	r.events.clear()
	cam_goal = _pos(r.me()["pos"])
	cam_focus = cam_goal
	_say("Партия началась. Код поля: %d" % seed_)
	if "--arenanet" in OS.get_cmdline_user_args():
		# проверка сети: всем одинаково раздаём атаки и ставим пешки рядом, до первых действий из сети
		r.players[0]["pos"] = Vector2i(6, 6)
		r.players[1]["pos"] = Vector2i(8, 6)
		r.players[0]["hand"] = [25, 36, 39]
		r.players[1]["hand"] = [27, 45, 60]
	if not net:
		_show_pass()
		return
	overlay.visible = false
	waiting = false
	Net.act.connect(_on_act)
	Net.status.connect(_on_status)
	for e in Net.acts_log:
		_on_act(e)
	_new_turn()
	if not _maybe_pass():
		_refresh()

func _exit_tree() -> void:
	Engine.time_scale = 1.0
	if not net:
		return
	if Net.act.is_connected(_on_act):
		Net.act.disconnect(_on_act)
		Net.status.disconnect(_on_status)
	if r.over:
		Net.leave()
	else:
		Net.pause()      # вышли посреди партии: можно вернуться из окна «По сети»

func _on_status(text: String) -> void:
	_say(text)

func _on_act(m: Dictionary) -> void:
	var seq := int(m.get("seq", 0))
	if seq <= _last_seq:
		return
	_last_seq = seq
	_queue.append(m)

## Мой ли сейчас ход (на одном устройстве — всегда «мой»).
func _mine() -> bool:
	return not net or (not spectator and r.cur in my_seats and not _replaying)

## Чью руку и здоровье показывать на этом устройстве.
func _view() -> int:
	if not net or my_seat < 0 or r.cur in my_seats:
		return r.cur
	return _last_local if _last_local >= 0 else my_seat

## Берём очередное действие из сети, когда закончилось предыдущее.
func _pump() -> void:
	if busy or r.over:
		return
	if _queue.is_empty():
		Engine.time_scale = 1.0
		if _replaying and Net.caught:
			_replaying = false
			_settle()
			_focus()
			if not _maybe_pass():
				_refresh()
		return
	Engine.time_scale = 2.5 if _queue.size() > 6 and not _replaying else 1.0
	var m: Dictionary = _queue.pop_front()
	var a: Dictionary = m["a"]
	if str(a.get("k", "")) == "presence":
		var seat: int = _seats.get(int(a["cid"]), -1)
		if seat >= 0:
			if bool(a["online"]):
				_offline.erase(seat)
			else:
				_offline[seat] = true
				_say("%s: пропала связь." % r.players[seat]["name"])
		_refresh()
		return
	var seat2: int = _seats.get(int(m.get("cid", -1)), -1)
	if seat2 in my_seats:
		_sent = false
	var cmd: Dictionary = Rules.decode(a)
	if cmd.get("c", "") == "skip":
		if not _offline.has(r.cur):
			return
	elif seat2 != r.cur:
		return
	await _run(cmd)

# ================================================================ МИР
func _pos(c: Vector2i) -> Vector3:
	return Vector3(c.x - (Rules.W - 1) * 0.5, 0.0, c.y - (Rules.H - 1) * 0.5)

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	theme_id = str(cfg.get("map", "classic"))
	env.background_color = Themes.background(theme_id)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.7, 0.85)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	fx = Fx.new()
	add_child(fx)
	fx.shake.connect(func(power): _shake = maxf(_shake, power))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 28, 0)
	sun.light_energy = 0.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40
	add_child(sun)
	Themes.decorate(self, theme_id, Rules.W, Rules.H)
	cells_mm = _multi(Models.box(Vector3(0.94, 0.14, 0.94)), Rules.W * Rules.H, false)
	for y in Rules.H:
		for x in Rules.W:
			cells_mm.set_instance_transform(y * Rules.W + x, Transform3D(Basis(), _pos(Vector2i(x, y)) + Vector3(0, -0.07, 0)))
	if theme_id == "neon":
		# цвет клеток не должен гаснуть в темноте
		(get_child(get_child_count() - 1) as MultiMeshInstance3D).material_override.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var frame := TorusMesh.new()
	frame.inner_radius = 0.36
	frame.outer_radius = 0.45
	frame.rings = 4
	frame.ring_segments = 4
	frames_mm = _multi(frame, Rules.W * Rules.H, false)
	for i in Rules.W * Rules.H:
		frames_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	hl_mm = _multi(Models.box(Vector3(0.8, 0.02, 0.8)), Rules.W * Rules.H, true)
	var dot_mesh := CylinderMesh.new()
	dot_mesh.top_radius = 0.17
	dot_mesh.bottom_radius = 0.17
	dot_mesh.height = 0.02
	owner_mm = _multi(dot_mesh, Rules.W * Rules.H, false)
	for i in Rules.W * Rules.H:
		owner_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	_paint_cells()
	var sl := Label3D.new()
	sl.text = "СЕЙФ-ЗОНА"
	sl.font = Style.font_bold
	sl.font_size = 56
	sl.pixel_size = 0.005
	sl.rotation_degrees.x = -90
	sl.position = Vector3(0, 0.03, 0)
	add_child(sl)
	for i in r.players.size():
		var p: Dictionary = r.players[i]
		var node: Node3D = Models.hero(DB.heroes[p["hero"]])
		node.position = _pos(p["pos"]) + _offset(i)
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.3
		tm.outer_radius = 0.38
		ring.mesh = tm
		ring.material_override = Models.mat(DB.pawn_color(p["hero"]), 1.2)
		ring.scale = Vector3(1, 0.25, 1)
		ring.position.y = 0.02
		node.add_child(ring)
		var tag := Label3D.new()
		tag.font = Style.font_bold
		tag.font_size = 40
		tag.outline_size = 12
		tag.modulate = DB.label_color(DB.pawn_color(p["hero"]))
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.pixel_size = 0.004
		tag.position = Vector3(0, 1.32, 0)
		node.add_child(tag)
		add_child(node)
		pawns.append(node)
		tags.append(tag)
	_update_tags()
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 200
	add_child(cam)
	cam.make_current()

func _multi(mesh: Mesh, n: int, glow: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = n
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.75
	if glow:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		m.vertex_color_is_srgb = true
	mi.material_override = m
	add_child(mi)
	if glow:
		for i in n:
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	return mm

func _paint_cells() -> void:
	for y in Rules.H:
		for x in Rules.W:
			var c := Vector2i(x, y)
			var i := y * Rules.W + x
			var col: Color = Themes.cell(theme_id, x, y)
			if Rules.in_safe(c):
				col = SAFE_COL if theme_id == "classic" else Themes.safe(theme_id)
				if (x + y) % 2 != 0:
					col = col.darkened(0.16)
			elif r.used.has(c):
				# клетка открылась: видно медь, серебро или золото и кто на ней был
				col = TIER_COL[r.tier[c]]
				owner_mm.set_instance_transform(i, Transform3D(Basis(), _pos(c) + Vector3(0, 0.012, 0)))
				owner_mm.set_instance_color(i, DB.pawn_color(r.players[r.used[c]]["hero"]))
				if theme_id != "classic":
					frames_mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, PI * 0.25).scaled(Vector3(1.0, 0.15, 1.0)), _pos(c) + Vector3(0, 0.014, 0)))
					frames_mm.set_instance_color(i, Color.WHITE)
			cells_mm.set_instance_color(i, col)

func _highlight(cells: Array, col: Color) -> void:
	for c in lit:
		hl_mm.set_instance_transform(c.y * Rules.W + c.x, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
	lit = []
	for c in cells:
		if not Rules.inb(c):
			continue
		var i: int = c.y * Rules.W + c.x
		hl_mm.set_instance_transform(i, Transform3D(Basis(), _pos(c) + Vector3(0, 0.02, 0)))
		hl_mm.set_instance_color(i, col)
		lit.append(c)

## Несколько пешек на одной клетке расставляем по кругу, чтобы всех было видно.
func _offset(i: int) -> Vector3:
	var p: Dictionary = r.players[i]
	var mates: Array = []
	for j in r.players.size():
		if r.players[j]["alive"] and r.players[j]["pos"] == p["pos"]:
			mates.append(j)
	if mates.size() < 2:
		return Vector3.ZERO
	var a := TAU * mates.find(i) / mates.size()
	return Vector3(cos(a), 0, sin(a)) * 0.27

func _settle() -> void:
	for i in pawns.size():
		var p: Dictionary = r.players[i]
		pawns[i].visible = p["alive"]
		pawns[i].position = _pos(p["pos"]) + _offset(i)

func _update_tags() -> void:
	if score_box:
		_refresh_score()
	for i in tags.size():
		var p: Dictionary = r.players[i]
		tags[i].text = "%s  ♥%d" % [p["name"], p["hp"]]

func _process(delta: float) -> void:
	if net:
		_pump()
	cam_focus = cam_focus.lerp(cam_goal, minf(delta * 5.0, 1.0))
	if spectator:
		yaw += delta * 0.09        # камера зрителя потихоньку кружит вокруг того, кто ходит
	var pitch := deg_to_rad(50.0)
	var eye := cam_focus + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * cam_dist
	var look := cam_focus + Vector3(sin(yaw), 0, cos(yaw)) * 0.6
	if cine:
		eye = _cine_eye
		look = _cine_look
	var k := 1.0 - exp(-delta * (5.0 if cine else 9.0))
	cam.position = eye if cam.position == Vector3.ZERO else cam.position.lerp(eye, k)
	_look = _look.lerp(look, k)
	cam.look_at(_look)
	_shake = maxf(0.0, _shake - delta * 0.45)
	cam.h_offset = randf_range(-_shake, _shake)
	cam.v_offset = randf_range(-_shake, _shake)
	# на общем плане имена и здоровье крупнее, чтобы читались
	var near_k := 0.55 if cine else maxf(1.0, cam_dist / 11.0)
	for tag in tags:
		tag.pixel_size = 0.004 * near_k

# ================================================================ ИНТЕРФЕЙС
func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	root = Control.new()
	root.theme = Style.theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)
	# кто ходит
	var me_panel := PanelContainer.new()
	me_panel.position = Vector2(12, 10)
	me_panel.custom_minimum_size.x = 310
	root.add_child(me_panel)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 4)
	me_panel.add_child(mv)
	info_lbl = Style.label("", 24, Style.GOLD, Style.font_title)
	mv.add_child(info_lbl)
	hp_bar = ProgressBar.new()
	hp_bar.max_value = Rules.MAX_HP
	hp_bar.show_percentage = false
	hp_bar.custom_minimum_size.y = 14
	mv.add_child(hp_bar)
	fx_lbl = Style.label("", 15, Style.TEAL)
	fx_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fx_lbl.custom_minimum_size.x = 290
	mv.add_child(fx_lbl)
	turn_lbl = Style.outlined(Style.label("", 22, Style.PARCH, Style.font_bold), 6)
	turn_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	turn_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	turn_lbl.offset_top = 14
	root.add_child(turn_lbl)
	score_box = HFlowContainer.new()
	score_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	score_box.offset_left = 334
	score_box.offset_right = -14
	score_box.offset_top = 64
	score_box.alignment = FlowContainer.ALIGNMENT_CENTER
	score_box.add_theme_constant_override("h_separation", 6)
	score_box.add_theme_constant_override("v_separation", 6)
	score_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(score_box)
	var tr := HBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.offset_right = -12
	tr.offset_top = 10
	root.add_child(tr)
	if spectator:
		drone_btn = Style.glass_button(Style.button("", 19, 150))
		drone_btn.pressed.connect(func():
			Settings.play("click")
			drone = not drone
			_drone_text())
		tr.add_child(drone_btn)
		_drone_text()
	for it in [["Всё поле", _overview], ["К пешке", func(): _focus()], ["?", _show_help], ["Меню", _ask_menu]]:
		var b := Style.glass_button(Style.button(it[0], 19, 48))
		b.pressed.connect(it[1])
		tr.add_child(b)
	log_lbl = Style.outlined(Style.label("", 15, Style.PARCH), 5)
	log_lbl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	log_lbl.offset_left = -330
	log_lbl.offset_right = -12
	log_lbl.offset_top = 152
	log_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	log_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(log_lbl)
	# низ: подсказка, действия, карты
	bottom = PanelContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 10
	bottom.offset_right = -10
	bottom.offset_bottom = -8
	root.add_child(bottom)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 6)
	bottom.add_child(bv)
	var ar := HBoxContainer.new()
	bv.add_child(ar)
	hint_lbl = Style.label("", 19, Style.PARCH, Style.font_bold)
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ar.add_child(hint_lbl)
	actions = HBoxContainer.new()
	ar.add_child(actions)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 92
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bv.add_child(sc)
	hand_box = HBoxContainer.new()
	sc.add_child(hand_box)
	if spectator:
		var jp := PanelContainer.new()
		jp.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		jp.grow_vertical = Control.GROW_DIRECTION_BEGIN
		jp.offset_left = 12
		jp.offset_bottom = -10
		jp.custom_minimum_size.x = 420
		root.add_child(jp)
		var jv := VBoxContainer.new()
		jp.add_child(jv)
		journal_title = Style.label("", 24, Style.GOLD, Style.font_title)
		jv.add_child(journal_title)
		journal = Style.label("", 18, Style.PARCH)
		journal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		journal.custom_minimum_size.x = 400
		jv.add_child(journal)
		log_lbl.visible = false
	# описание выбранной карты
	card_panel = PanelContainer.new()
	card_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	card_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	card_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	card_panel.offset_right = -12
	card_panel.custom_minimum_size.x = 330
	card_panel.visible = false
	root.add_child(card_panel)
	card_box = VBoxContainer.new()
	card_panel.add_child(card_box)
	overlay = ColorRect.new()
	overlay.color = Color(0.03, 0.03, 0.07, 0.86)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(overlay)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(cc)
	overlay_box = VBoxContainer.new()
	overlay_box.add_theme_constant_override("separation", 16)
	cc.add_child(overlay_box)

func _overlay(title: String, text: String, buttons: Array) -> void:
	for c in overlay_box.get_children():
		c.queue_free()
	var t := Style.label(title, 46, Style.GOLD, Style.font_title)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_box.add_child(t)
	if text != "":
		var l := Style.label(text, 21, Style.PARCH)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 760
		overlay_box.add_child(l)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	overlay_box.add_child(h)
	for it in buttons:
		var b := Style.button(it[0], 28, 220)
		b.pressed.connect(it[1])
		h.add_child(b)
	overlay.visible = true

## По сети с одного телефона играют несколько человек: перед ходом следующего просим передать телефон.
func _maybe_pass() -> bool:
	if not net or spectator or my_seats.size() < 2 or _replaying or r.over:
		return false
	if not r.cur in my_seats or r.cur == _last_local:
		return false
	_last_local = r.cur
	_show_pass()
	return true

## Между ходами прячем чужие карты: играют на одном устройстве.
func _show_pass() -> void:
	waiting = true
	card_panel.visible = false
	sel = -1
	_highlight([], Color.WHITE)
	_refresh()
	var p: Dictionary = r.me()
	_overlay("Ходит %s" % p["name"], "%s. Передайте устройство и не подглядывайте в чужие карты." % DB.heroes[p["hero"]]["title"],
		[["Я готов", func():
			Settings.play("click")
			overlay.visible = false
			waiting = false
			_focus()
			_refresh()]])

func _show_help() -> void:
	_overlay("Правила", "Брось кубик: выпавшее число — это сколько шагов надо сделать. Шагай по одной клетке вверх, вниз, влево или вправо, куда угодно, хоть назад. Кнопка «Вернуться на место» возвращает туда, откуда начал, — можно пройти заново. Карты за клетку даются, когда нажмёшь «Закончить ходить». Атаковать можно до броска кубика или после ходьбы. Края поля соединены, но через край бить нельзя.\nКарты даются за клетку, где закончился ход: медная — 1, серебряная — 2, золотая — 3. Каждая клетка даёт карты один раз, и только тогда открывается её цвет.\nЗа ход можно атаковать сколько угодно и сыграть ещё одну карту другого вида, до броска или после ходьбы.\n«Взрыв» и «Ледяной взрыв» можно направить в пустую клетку между целями: достанет всех соседей, но каждому половину урона.\nЗащита действует до твоего следующего хода. В сейф-зоне в центре нельзя ни получить урон, ни атаковать.\nПобеждает последний выживший.",
		[["Понятно", func():
			overlay.visible = false
			if waiting:
				_show_pass()]])

func _ask_menu() -> void:
	_overlay("Выйти в меню?", "В сетевую партию можно вернуться из окна «По сети»." if net else "Эта партия не сохранится.", [["Выйти", func(): exit_to_menu.emit()], ["Остаться", func():
		overlay.visible = false
		if waiting:
			_show_pass()]])

func _drone_text() -> void:
	drone_btn.text = "Дрон: вкл" if drone else "Дрон: выкл"

func _new_turn() -> void:
	turn_log = []
	if journal_title:
		journal_title.text = "Ходит %s" % r.me()["name"]
		journal.text = ""

func _say(text: String) -> void:
	if journal:
		turn_log.append(text)
		while turn_log.size() > 6:
			turn_log.pop_front()
		journal.text = "\n".join(turn_log)
	log_lines.append(text)
	while log_lines.size() > 8:
		log_lines.pop_front()
	log_lbl.text = "\n".join(log_lines)

func _effects(p: Dictionary) -> String:
	var st: Dictionary = p["st"]
	var out: Array = []
	if st.get("cancel", 0) > 0: out.append("отменит атаку ×%d" % st["cancel"])
	if st.get("pool", 0) > 0: out.append("щит %d" % st["pool"])
	if st.get("iron", 0) > 0: out.append("броня −%d" % st["iron"])
	if st.get("stance", 0) > 0: out.append("стойка −%d" % st["stance"])
	if st.get("dome", 0) > 0: out.append("купол")
	if st.get("invis", false): out.append("невидим")
	if st.get("intercept", 0) > 0: out.append("перехват")
	if st.get("thorns", 0) > 0 or st.get("reflect", 0) > 0: out.append("вернёт урон")
	if st.get("chance", 0) > 0: out.append("второй шанс")
	if st.get("laststand", 0) > 0: out.append("последний рубеж")
	if st.get("boost", 0) > 0: out.append("атака +%d" % st["boost"])
	if st.get("double", false): out.append("двойной урон")
	if st.get("weak", 0) > 0: out.append("проклят: атака −%d" % st["weak"])
	if p != r.me():
		return ", ".join(out)
	if int(r.t["slow"]) > 0: out.append("замедлен на %d" % r.t["slow"])
	if int(r.t["skip"]) > 0: out.append("не может идти")
	if not (r.t["grab"] as Dictionary).is_empty(): out.append("схвачен")
	return ", ".join(out)

func _refresh() -> void:
	var p: Dictionary = r.players[_view()]
	info_lbl.text = "%s  %d/%d" % [p["name"], p["hp"], Rules.MAX_HP]
	hp_bar.value = p["hp"]
	fx_lbl.text = _effects(p)
	fx_lbl.visible = fx_lbl.text != ""
	_refresh_score()
	turn_lbl.text = "Ход %d" % r.turn_no
	if net:
		turn_lbl.text += "  •  твой ход" if _mine() else "  •  ходит %s" % r.me()["name"]
	_update_tags()
	_paint_cells()
	# если на телефоне несколько игроков, во время чужого хода карты не показываем
	bottom.visible = not waiting and not spectator and not (net and my_seats.size() > 1 and not r.cur in my_seats)
	_refresh_hand()
	_refresh_actions()

## Табло: клетка цвета игрока, имя, здоровье и число карт. Того, кто ходит, обводим.
func _refresh_score() -> void:
	for c in score_box.get_children():
		c.queue_free()
	for i in r.players.size():
		var q: Dictionary = r.players[i]
		var col: Color = DB.pawn_color(q["hero"])
		var turn: bool = i == r.cur and q["alive"]
		var chip := PanelContainer.new()
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_theme_stylebox_override("panel", Style.sb(Color(0.08, 0.06, 0.05, 0.88), Style.GOLD if turn else Color(col, 0.6), 3 if turn else 1, 10, 5))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		chip.add_child(h)
		var box := Panel.new()
		box.custom_minimum_size = Vector2(22, 22)
		box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_theme_stylebox_override("panel", Style.sb(col, Color.WHITE, 2, 4, 0))
		h.add_child(box)
		var text: String = "%s  ♥%d" % [q["name"], q["hp"]] if q["alive"] else "%s  выбыл" % q["name"]
		h.add_child(Style.label(text, 18, Style.PARCH if q["alive"] else Color(Style.PARCH, 0.45), Style.font_bold))
		if q["alive"]:
			h.add_child(Style.label("карт %d" % q["hand"].size(), 13, Color(Style.PARCH, 0.6)))
		score_box.add_child(chip)

func _refresh_hand() -> void:
	for c in hand_box.get_children():
		c.queue_free()
	var hand: Array = r.players[_view()]["hand"]
	for h in hand.size():
		var card: Dictionary = r.cards[hand[h]]
		var can: bool = _mine() and r.why_not(hand[h]) == ""
		var b := Style.button("%s\n%s" % [card["name"], card["group"]], 16, 172)
		b.custom_minimum_size.y = 78
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var col: Color = GROUP_COL[card["group"]]
		if not can:
			col = col.darkened(0.55)
		var box := Style.btn_sb(col, Color.WHITE if h == sel else Color(Style.GOLD, 0.7 if can else 0.25), false, 12, 6)
		for s in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(s, box)
		b.pressed.connect(func(): _select(h))
		b.mouse_filter = Control.MOUSE_FILTER_PASS      # чтобы руку можно было листать пальцем
		hand_box.add_child(b)
	if hand.is_empty():
		hand_box.add_child(Style.label("Карт нет. Закончи ход на клетке, чтобы получить.", 18, Color(Style.PARCH, 0.7)))

func _button(text: String, f: Callable) -> Button:
	var b := Style.button(text, 22, 150)
	b.pressed.connect(f)
	actions.add_child(b)
	return b

func _refresh_actions() -> void:
	for c in actions.get_children():
		c.queue_free()
	if waiting or r.over or spectator:
		return
	var t: Dictionary = r.t
	if not _mine() or _sent:
		_highlight([], Color.WHITE)
		hint_lbl.text = "Отправляю ход…" if _sent else "Ходит %s. Подожди своей очереди." % r.me()["name"]
		if _offline.has(r.cur):
			hint_lbl.text = "%s без связи." % r.me()["name"]
			_button("Пропустить его ход", func(): Net.send_act({"c": "skip"}))
		return
	if sel >= 0:
		hint_lbl.text = "Выбери цель подсвеченной картой."
		return
	_highlight([], Color.WHITE)
	if not (t["choices"] as Array).is_empty():
		hint_lbl.text = "Два броска: выбери, какой взять."
		for i in 2:
			_button("Взять %d" % t["choices"][i], func(): _do({"c": "choose", "i": i}))
	elif not (t["extra"] as Array).is_empty():
		hint_lbl.text = "Дополнительное перемещение: нажми на клетку."
		_highlight(r.extra_targets(), Color(0.4, 0.8, 1.0, 0.55))
		_button("Пропустить", func(): _do({"c": "skip_step"}))
	elif not t["rolled"]:
		hint_lbl.text = "Можно сыграть карту, потом брось кубик."
		_button("Бросить кубик", func():
			Settings.play("dice")
			_do({"c": "roll"}))
	elif not t["moved"]:
		var left := int(t["left"])
		if left > 0:
			hint_lbl.text = "Выпало %d. Осталось шагов: %d. Нажимай на соседнюю клетку." % [t["roll"], left]
			_highlight(r.move_targets(), Themes.reach(theme_id, REACH_COL))
		else:
			hint_lbl.text = "Все шаги сделаны. Закончи ходить или вернись и пройди иначе."
			_highlight([], Color.WHITE)
		var back := _button("Вернуться на место", func(): _do({"c": "back"}))
		back.disabled = left >= int(t["steps"])
		var done := _button("Закончить ходить", func(): _do({"c": "finish"}))
		done.disabled = left > 0
	else:
		hint_lbl.text = "Можно сыграть карту и закончить ход."
		_button("Закончить ход", func(): _do({"c": "end"}))

# ================================================================ КАРТА И ЦЕЛЬ
func _select(h: int) -> void:
	if busy or waiting:
		return
	Settings.play("click")
	sel = -1 if sel == h else h
	first_target = -1
	_refresh_hand()
	_show_card()

func _show_card() -> void:
	for c in card_box.get_children():
		c.queue_free()
	card_panel.visible = sel >= 0
	if sel < 0:
		_refresh_actions()
		return
	var n: int = r.players[_view()]["hand"][sel]
	var card: Dictionary = r.cards[n]
	card_box.add_child(Style.label("№%d  %s" % [card["n"], card["group"]], 15, Color(Style.PARCH, 0.7)))
	var t := Style.label(card["name"], 28, Style.GOLD, Style.font_title)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size.x = 300
	card_box.add_child(t)
	var d := Style.label(card["text"], 18, Style.PARCH)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size.x = 300
	card_box.add_child(d)
	var why: String = r.why_not(n) if _mine() and not _sent else "Сейчас не твой ход"
	_highlight([], Color.WHITE)
	if why != "":
		var w := Style.label(why, 18, Color("ff9a8a"), Style.font_bold)
		w.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		w.custom_minimum_size.x = 300
		card_box.add_child(w)
	else:
		var tg: Array = r.targets(n, first_target)
		if tg == [null]:
			_card_button("Разыграть", func(): _play(null))
		elif card["target"] in ["enemy", "splash", "two", "avenge"]:
			if card["target"] == "two":
				card_box.add_child(Style.label("Первая цель:" if first_target < 0 else "Вторая цель:", 17, Style.TEAL))
			var cells: Array = []
			for j in tg:
				cells.append(r.players[j]["pos"])
				_card_button("%s  ♥%d" % [r.players[j]["name"], r.players[j]["hp"]], func(): _pick_player(j))
			_highlight(cells, Color(1, 0.25, 0.2, 0.65))
		elif card["target"] == "dir":
			var cells2: Array = []
			for dv in tg:
				_card_button(DIR_NAMES[dv], func(): _play(dv))
				for k in range(1, int(card["range"]) + 1):
					cells2.append(r.me()["pos"] + dv * k)
			_highlight(cells2, Color(1, 0.45, 0.15, 0.6))
		else:
			var hint := "Нажми на подсвеченную клетку."
			if r.splits(card):
				hint += "\nФиолетовая — прямое попадание, оранжевая — между целями: каждой по половине."
			var hl := Style.label(hint, 17, Style.TEAL)
			hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hl.custom_minimum_size.x = 300
			card_box.add_child(hl)
			_highlight(tg, Color(0.7, 0.45, 1.0, 0.6))
			for c in tg:
				if r.is_between(card, c):
					hl_mm.set_instance_color(c.y * Rules.W + c.x, Color(1.0, 0.55, 0.05, 0.85))
	_card_button("Отмена", func(): _select(sel))
	_refresh_actions()

func _card_button(text: String, f: Callable) -> void:
	var b := Style.button(text, 20)
	b.pressed.connect(f)
	card_box.add_child(b)

func _pick_player(j: int) -> void:
	var card: Dictionary = r.cards[r.me()["hand"][sel]]
	if card["target"] == "two":
		if first_target < 0:
			first_target = j
			_show_card()
			return
		_play(first_target, j)
		return
	_play(j)

func _play(tg: Variant, tg2: Variant = null) -> void:
	var a := {"c": "play", "h": sel, "target": tg, "target2": tg2}
	sel = -1
	first_target = -1
	card_panel.visible = false
	_do(a)

# ================================================================ ХОД И АНИМАЦИИ
func _do(a: Dictionary) -> void:
	if busy or waiting:
		return
	if net:
		if not _mine() or _sent:
			return
		_sent = true
		Net.send_act(Rules.encode(a), int(cfg["players"][r.cur].get("cid", 0)))
		_refresh()
		return
	await _run(a)

## Выполнить действие и показать, что произошло.
func _run(a: Dictionary) -> void:
	busy = true
	_highlight([], Color.WHITE)
	var before: int = r.turn_no
	var who: int = r.cur
	if r.apply(a):
		if _replaying:
			for e in r.events:
				if e["e"] == "log":
					_say(e["text"])
				elif e["e"] == "turn":
					_new_turn()
			r.events.clear()
		else:
			await _show_events()
	cine = false
	busy = false
	_settle()
	_update_tags()
	var changed: bool = r.turn_no != before or r.cur != who or a.get("c") == "end"
	if r.over:
		_finish()
	elif changed and not net:
		_show_pass()
	else:
		if changed:
			sel = -1
			card_panel.visible = false
			if not _replaying:
				_focus()
				if _mine():
					Settings.play("chest")
		if not (changed and _maybe_pass()):
			_refresh()

func _show_events() -> void:
	var ev: Array = r.events.duplicate()
	r.events.clear()
	bottom.visible = false
	for e in ev:
		match e["e"]:
			"turn":
				if net:
					_new_turn()
			"roll":
				if net:
					_say("%s бросает кубик: %d." % [r.players[e["p"]]["name"], e["roll"]])
			"log":
				_say(e["text"])
			"move":
				await _walk(e["p"], e["from"], e["to"])
			"jump":
				await _hop(e["p"], e["to"], 0.45)
			"shove":
				await _hop(e["p"], e["to"], 0.25)
			"card":
				await _card_effect(e)
			"dmg":
				Settings.play("hit")
				pawns[e["p"]].emote("hurt")
				_float(e["p"], "−%d" % e["n"], Color("ff5a4a"))
				_update_tags()
				await _wait(0.5 if cine else 0.35)
			"heal":
				pawns[e["p"]].emote("happy")
				_float(e["p"], "+%d" % e["n"], Color("7dff8a"))
				_update_tags()
				await _wait(0.3)
			"block":
				Settings.play("block")
				_float(e["p"], "щит!", Color("8fd0ff"))
				fx.ring(pawns[e["p"]].position, Color("8fd0ff"), 0.9)
				await _wait(0.35)
			"reward":
				Settings.play("chest")
				_paint_cells()
				pawns[e["p"]].emote("wow")
				_float(e["p"], "+%d карт" % e["n"], TIER_COL[e["tier"]].lightened(0.3))
				fx.ring(_pos(e["cell"]), TIER_COL[e["tier"]].lightened(0.2), 0.9)
				await _wait(0.45)
			"out":
				pawns[e["p"]].emote("sad")
				var tw := create_tween()
				tw.tween_property(pawns[e["p"]], "rotation:z", PI * 0.5, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
				await tw.finished
				await _wait(0.4)
				pawns[e["p"]].visible = false

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _walk(i: int, from: Vector2i, to: Vector2i) -> void:
	var node: Node3D = pawns[i]
	if Rules.shot_dist(from, to) > 1:
		node.position = _pos(to)      # ушёл за край — появился с другой стороны
	else:
		var d := to - from
		node.walking = true
		node.rotation.y = atan2(float(d.x), float(d.y))
		var tw := create_tween()
		tw.tween_property(node, "position", _pos(to), 0.13)
		await tw.finished
		node.walking = false
	cam_goal = _pos(to)
	node.rotation.y = 0.0

func _hop(i: int, to: Vector2i, dur: float) -> void:
	var node: Node3D = pawns[i]
	var a := node.position
	var b := _pos(to)
	var tw := create_tween()
	tw.tween_method(func(k: float): node.position = a.lerp(b, k) + Vector3(0, sin(k * PI) * 1.2, 0), 0.0, 1.0, dur)
	cam_goal = b
	await tw.finished

func _card_effect(e: Dictionary) -> void:
	var card: Dictionary = r.cards[e["card"]]
	var n: int = card["n"]
	var i: int = e["p"]
	var me: Node3D = pawns[i]
	_banner(card["name"], GROUP_COL[card["group"]].lightened(0.45))
	var goals: Array = []
	var tg: Variant = e["target"]
	if typeof(tg) == TYPE_INT:
		goals.append(pawns[tg].position)
		if e["target2"] != null:
			goals.append(pawns[e["target2"]].position)
	elif typeof(tg) == TYPE_VECTOR2I:
		if card["target"] == "dir":
			for k in range(1, int(card["range"]) + 1):
				var c: Vector2i = r.players[i]["pos"] + tg * k
				if Rules.inb(c):
					goals.append(_pos(c))
		elif card["op"] == "hit":
			goals.append(_pos(tg))
	elif card["target"] in ["same", "near", "all"]:
		# удар по всем вокруг: целимся в тех, кого он достаёт
		for j in r.players.size():
			if j != i and pawns[j].visible:
				var d: int = Rules.shot_dist(r.players[i]["pos"], r.players[j]["pos"])
				if card["target"] == "all" or d <= int(card.get("range", 0)):
					goals.append(pawns[j].position)
		if goals.is_empty():
			goals.append(me.position)
	var attack: bool = Fx.STYLE.has(n) and not goals.is_empty()
	me.emote("angry" if attack else "happy")
	Settings.play("hit" if card["group"] == "Ближняя атака" else "magic")
	if attack and drone and _queue.size() <= 6:
		await _drone_shot(n, card, me, goals)
	else:
		fx.speed = 1.0
		await fx.play(n, card["group"], me, goals, card["target"] == "all")

## Пролёт дрона: из-за плеча атакующего, сбоку на замахе и вплотную к цели в момент удара.
## Камеру только переставляем: партия на других устройствах при этом не останавливается.
func _drone_shot(n: int, card: Dictionary, me: Node3D, goals: Array) -> void:
	var a: Vector3 = me.position
	var b := Vector3.ZERO
	for g in goals:
		b += g
	b /= goals.size()
	var far: Vector3 = goals[0]
	var dir := far - a
	dir.y = 0
	dir = dir.normalized() if dir.length() > 0.05 else Vector3(0, 0, -1)
	var side := dir.cross(Vector3.UP).normalized()
	if side.z < 0.0:
		side = -side
	var up := Vector3.UP
	var dist := a.distance_to(b)
	cine = true
	_bars(true)
	# 1) из-за плеча
	_cine_eye = a - dir * 1.7 + side * 0.9 + up * 1.35
	_cine_look = a + dir * 0.8 + up * 0.55
	await _wait(0.75)
	# 2) облёт по дуге, пока летит удар
	var mid := (a + b) * 0.5
	var wide: bool = card["target"] == "all"
	var radius := 9.0 if wide else clampf(dist * 0.75 + 1.6, 2.4, 6.5)
	var height := 4.5 if wide else 0.9 + dist * 0.18
	var start := atan2(side.x, side.z) - 0.55
	var orbit := create_tween()
	orbit.tween_method(func(k: float):
		var ang := start + k * 1.4
		_cine_eye = mid + Vector3(sin(ang), 0, cos(ang)) * radius + up * height
		_cine_look = mid.lerp(b, k * 0.5) + up * 0.5, 0.0, 1.0, 2.2)
	fx.speed = 1.6
	await fx.play(n, card["group"], me, goals, wide)
	orbit.kill()
	# 3) крупно на цель
	if not wide:
		_cine_eye = far + side * 1.5 - dir * 0.7 + up * 1.05
		_cine_look = far + up * 0.6
	fx.speed = 1.0
	await _wait(0.55)
	_bars(false)

## Кинополосы сверху и снизу на время пролёта.
func _bars(on: bool) -> void:
	for c in get_tree().get_nodes_in_group("cine_bar"):
		c.queue_free()
	if not on:
		return
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		if top:
			bar.offset_bottom = 44
		else:
			bar.offset_top = -44
		bar.add_to_group("cine_bar")
		ui.add_child(bar)
		ui.move_child(bar, 0)

func _float(i: int, text: String, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = Style.font_title
	l.font_size = 72
	l.outline_size = 18
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.005
	l.position = pawns[i].position + Vector3(0, 1.5, 0)
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", 2.4, 0.9)
	tw.tween_callback(l.queue_free)

func _banner(text: String, col: Color) -> void:
	var l := Style.outlined(Style.label(text, 42, col, Style.font_title), 10)
	l.set_anchors_preset(Control.PRESET_CENTER_TOP)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.offset_top = 90
	root.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.3)
	tw.tween_callback(l.queue_free)

func _finish() -> void:
	_refresh()
	bottom.visible = false
	Settings.play("victory", 0.0)
	var w: Dictionary = r.players[r.winner]
	cine = false
	DB.last_winner_slot = int(cfg["players"][r.winner].get("slot", r.winner))
	if w["alive"]:
		pawns[r.winner].emote("cheer", 30.0)
	cam_goal = pawns[r.winner].position
	cam_dist = 6.0
	await _wait(2.0)
	_overlay("Победа: %s!" % w["name"], "Последний выживший. Ходов в партии: %d." % r.turn_no,
		[["В меню", func(): exit_to_menu.emit()]] if net else [["Ещё раз", func(): restart_game.emit()], ["В меню", func(): exit_to_menu.emit()]])

# ================================================================ КАМЕРА И НАЖАТИЯ
func _focus() -> void:
	cam_dist = 9.5
	cam_goal = _pos(r.players[r.cur]["pos"])

func _overview() -> void:
	cam_dist = 26.0
	cam_goal = Vector3(0, 0, 0.8)

func _cell_at(sp: Vector2) -> Vector2i:
	var o := cam.project_ray_origin(sp)
	var d := cam.project_ray_normal(sp)
	if absf(d.y) < 0.001:
		return Vector2i(-1, -1)
	var hit := o + d * (-o.y / d.y)
	return Vector2i(roundi(hit.x + (Rules.W - 1) * 0.5), roundi(hit.z + (Rules.H - 1) * 0.5))

func _on_tap(sp: Vector2) -> void:
	if busy or waiting or r.over or not _mine() or _sent:
		return
	var c := _cell_at(sp)
	if not Rules.inb(c):
		return
	if sel >= 0:
		var n: int = r.me()["hand"][sel]
		var card: Dictionary = r.cards[n]
		if r.why_not(n) != "":
			return
		var tg: Array = r.targets(n, first_target)
		if card["target"] == "cell" and tg.has(c):
			_play(c)
		elif card["target"] in ["enemy", "splash", "two", "avenge"]:
			for j in tg:
				if r.players[j]["pos"] == c:
					_pick_player(j)
					return
		elif card["target"] == "dir":
			for dv in tg:
				for k in range(1, int(card["range"]) + 1):
					if r.me()["pos"] + dv * k == c:
						_play(dv)
						return
	elif not (r.t["extra"] as Array).is_empty():
		if r.extra_targets().has(c):
			_do({"c": "step", "to": c})
	elif r.t["rolled"] and not r.t["moved"] and int(r.t["left"]) > 0 and r.move_targets().has(c):
		_do({"c": "move", "to": c})

func _zoom(f: float) -> void:
	cam_dist = clampf(cam_dist * f, 5.0, 28.0)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
		else:
			_touches.erase(e.index)
		if _touches.size() == 2:
			var ps := _touches.values()
			_pinch = (ps[0] as Vector2).distance_to(ps[1])
			_press = false
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() == 2:
			var ps := _touches.values()
			var d := (ps[0] as Vector2).distance_to(ps[1])
			if _pinch > 0.0 and d > 0.0:
				_zoom(_pinch / d)
			_pinch = d
			_press = false
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_press = true
				_drag = false
				_press_pos = e.position
			else:
				if _press and not _drag:
					_on_tap(e.position)
				_press = false
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom(0.9)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom(1.1)
	elif e is InputEventMouseMotion and _press:
		if not _drag and e.position.distance_to(_press_pos) > 14.0:
			_drag = true
		if _drag and _touches.size() < 2:
			var k := cam_dist * 0.0014
			cam_goal -= Vector3(e.relative.x * k, 0, e.relative.y * k * 1.2)
			cam_goal.x = clampf(cam_goal.x, -12.0, 12.0)
			cam_goal.z = clampf(cam_goal.z, -9.0, 9.0)
			cam_focus = cam_goal
	elif e is InputEventMagnifyGesture:
		_zoom(1.0 / e.factor)
