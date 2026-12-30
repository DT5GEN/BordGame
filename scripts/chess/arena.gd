extends Node3D
## Экран режима «Последний выживший» на одном устройстве: поле 22×16, пешки, карты в руке.
## Вся логика — в rules.gd; здесь только показ и ввод.

signal exit_to_menu
signal restart_game

const Rules = preload("res://scripts/chess/rules.gd")
const Models = preload("res://scripts/world/models.gd")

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
var list_lbl: RichTextLabel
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

var _press := false
var _drag := false
var _press_pos := Vector2.ZERO
var _touches := {}
var _pinch := 0.0

func _ready() -> void:
	r = Rules.new()
	var seed_: int = cfg.get("seed", randi() % 1000000)
	r.setup(cfg["players"], seed_, DB.die_faces(cfg.get("die", "D6")))
	_build_world()
	_build_ui()
	r.events.clear()
	cam_goal = _pos(r.me()["pos"])
	cam_focus = cam_goal
	_say("Партия началась. Код поля: %d" % seed_)
	_show_pass()

# ================================================================ МИР
func _pos(c: Vector2i) -> Vector3:
	return Vector3(c.x - (Rules.W - 1) * 0.5, 0.0, c.y - (Rules.H - 1) * 0.5)

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("141a2e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.7, 0.85)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 28, 0)
	sun.light_energy = 0.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40
	add_child(sun)
	Models.add(self, Models.box(Vector3(Rules.W + 0.5, 0.5, Rules.H + 0.5)), Color("2a1c14"), Vector3(0, -0.34, 0))
	cells_mm = _multi(Models.box(Vector3(0.94, 0.14, 0.94)), Rules.W * Rules.H, false)
	for y in Rules.H:
		for x in Rules.W:
			cells_mm.set_instance_transform(y * Rules.W + x, Transform3D(Basis(), _pos(Vector2i(x, y)) + Vector3(0, -0.07, 0)))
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
			var col: Color = BOARD_WHITE if (x + y) % 2 == 0 else BOARD_BLACK
			if Rules.in_safe(c):
				col = SAFE_COL if (x + y) % 2 == 0 else SAFE_COL.darkened(0.16)
			elif r.used.has(c):
				# клетка открылась: видно медь, серебро или золото и кто на ней был
				col = TIER_COL[r.tier[c]]
				owner_mm.set_instance_transform(i, Transform3D(Basis(), _pos(c) + Vector3(0, 0.012, 0)))
				owner_mm.set_instance_color(i, DB.pawn_color(r.players[r.used[c]]["hero"]))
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
	for i in tags.size():
		var p: Dictionary = r.players[i]
		tags[i].text = "%s  ♥%d" % [p["name"], p["hp"]]

func _process(delta: float) -> void:
	cam_focus = cam_focus.lerp(cam_goal, minf(delta * 5.0, 1.0))
	cam.position = cam_focus + Vector3(0, sin(deg_to_rad(50.0)), cos(deg_to_rad(50.0))) * cam_dist
	cam.look_at(cam_focus + Vector3(0, 0, 0.6))
	# на общем плане имена и здоровье крупнее, чтобы читались
	for tag in tags:
		tag.pixel_size = 0.004 * maxf(1.0, cam_dist / 11.0)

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
	list_lbl = RichTextLabel.new()
	list_lbl.bbcode_enabled = true
	list_lbl.fit_content = true
	list_lbl.scroll_active = false
	list_lbl.custom_minimum_size.x = 290
	list_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list_lbl.add_theme_font_size_override("normal_font_size", 16)
	mv.add_child(list_lbl)
	turn_lbl = Style.outlined(Style.label("", 22, Style.PARCH, Style.font_bold), 6)
	turn_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	turn_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	turn_lbl.offset_top = 14
	root.add_child(turn_lbl)
	var tr := HBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.offset_right = -12
	tr.offset_top = 10
	root.add_child(tr)
	for it in [["Всё поле", _overview], ["К пешке", func(): _focus()], ["?", _show_help], ["Меню", _ask_menu]]:
		var b := Style.glass_button(Style.button(it[0], 19, 48))
		b.pressed.connect(it[1])
		tr.add_child(b)
	log_lbl = Style.outlined(Style.label("", 15, Style.PARCH), 5)
	log_lbl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	log_lbl.offset_left = -330
	log_lbl.offset_right = -12
	log_lbl.offset_top = 70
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
	_overlay("Правила", "Брось кубик и сделай все шаги: можно ходить вперёд и назад, поэтому годятся подсвеченные клетки. Края поля соединены, но через край бить нельзя.\nКарты даются за клетку, где закончился ход: медная — 1, серебряная — 2, золотая — 3. Каждая клетка даёт карты один раз, и только тогда открывается её цвет.\nЗа ход можно атаковать сколько угодно и сыграть ещё одну карту другого вида, до броска или после ходьбы.\nЗащита действует до твоего следующего хода. В сейф-зоне в центре нельзя ни получить урон, ни атаковать.\nПобеждает последний выживший.",
		[["Понятно", func():
			overlay.visible = false
			if waiting:
				_show_pass()]])

func _ask_menu() -> void:
	_overlay("Выйти в меню?", "Эта партия не сохранится.", [["Выйти", func(): exit_to_menu.emit()], ["Остаться", func():
		overlay.visible = false
		if waiting:
			_show_pass()]])

func _say(text: String) -> void:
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
	if int(r.t["slow"]) > 0: out.append("замедлен на %d" % r.t["slow"])
	if int(r.t["skip"]) > 0: out.append("не может идти")
	if not (r.t["grab"] as Dictionary).is_empty(): out.append("схвачен")
	return ", ".join(out)

func _refresh() -> void:
	var p: Dictionary = r.me()
	info_lbl.text = "%s  %d/%d" % [p["name"], p["hp"], Rules.MAX_HP]
	hp_bar.value = p["hp"]
	fx_lbl.text = _effects(p)
	fx_lbl.visible = fx_lbl.text != ""
	var rows := ""
	for i in r.players.size():
		var q: Dictionary = r.players[i]
		var col := DB.label_color(DB.pawn_color(q["hero"])).to_html(false)
		var state: String = "♥%d  карт %d" % [q["hp"], q["hand"].size()] if q["alive"] else "выбыл"
		rows += "[color=#%s]● %s[/color]  %s\n" % [col, q["name"], state]
	list_lbl.text = rows.strip_edges()
	turn_lbl.text = "Ход %d" % r.turn_no
	_update_tags()
	_paint_cells()
	bottom.visible = not waiting
	_refresh_hand()
	_refresh_actions()

func _refresh_hand() -> void:
	for c in hand_box.get_children():
		c.queue_free()
	var hand: Array = r.me()["hand"]
	for h in hand.size():
		var card: Dictionary = r.cards[hand[h]]
		var can: bool = r.why_not(hand[h]) == ""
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
	if waiting or r.over:
		return
	var t: Dictionary = r.t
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
		hint_lbl.text = "Выпало %d, шагов: %d. Нажми на подсвеченную клетку." % [t["roll"], t["steps"]]
		_highlight(r.move_targets(), REACH_COL)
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
	var n: int = r.me()["hand"][sel]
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
	var why: String = r.why_not(n)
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
			card_box.add_child(Style.label("Нажми на подсвеченную клетку.", 17, Style.TEAL))
			_highlight(tg, Color(0.7, 0.45, 1.0, 0.5))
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
	busy = true
	_highlight([], Color.WHITE)
	var before: int = r.turn_no
	var who: int = r.cur
	if r.apply(a):
		await _show_events()
	busy = false
	_settle()
	if r.over:
		_finish()
	elif r.turn_no != before or r.cur != who or a.get("c") == "end":
		_show_pass()
	else:
		_refresh()

func _show_events() -> void:
	var ev: Array = r.events.duplicate()
	r.events.clear()
	bottom.visible = false
	for e in ev:
		match e["e"]:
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
				await _wait(0.35)
			"heal":
				pawns[e["p"]].emote("happy")
				_float(e["p"], "+%d" % e["n"], Color("7dff8a"))
				_update_tags()
				await _wait(0.3)
			"block":
				Settings.play("block")
				_float(e["p"], "щит!", Color("8fd0ff"))
				_ring(pawns[e["p"]].position, Color("8fd0ff"), 0.9)
				await _wait(0.35)
			"reward":
				Settings.play("chest")
				pawns[e["p"]].emote("wow")
				_float(e["p"], "+%d карт" % e["n"], TIER_COL[e["tier"]].lightened(0.3))
				_ring(_pos(e["cell"]), TIER_COL[e["tier"]].lightened(0.2), 0.9)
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
	var c := from
	var guard := 0
	node.walking = true
	while c != to and guard < 60:
		guard += 1
		var dx := posmod(to.x - c.x + Rules.W / 2, Rules.W) - Rules.W / 2
		var dy := posmod(to.y - c.y + Rules.H / 2, Rules.H) - Rules.H / 2
		var step := Vector2i(signi(dx), 0) if dx != 0 else Vector2i(0, signi(dy))
		var nxt: Vector2i = Rules.wrap_cell(c + step)
		if Rules.shot_dist(c, nxt) > 1:
			node.position = _pos(nxt)      # ушёл за край — появился с другой стороны
		else:
			node.rotation.y = atan2(float(step.x), float(step.y))
			var tw := create_tween()
			tw.tween_property(node, "position", _pos(nxt), 0.13)
			await tw.finished
		c = nxt
		cam_goal = _pos(c)
	node.walking = false
	node.rotation.y = 0.0
	node.position = _pos(to)

func _hop(i: int, to: Vector2i, dur: float) -> void:
	var node: Node3D = pawns[i]
	var a := node.position
	var b := _pos(to)
	var tw := create_tween()
	tw.tween_method(func(k: float): node.position = a.lerp(b, k) + Vector3(0, sin(k * PI) * 1.2, 0), 0.0, 1.0, dur)
	cam_goal = b
	await tw.finished

## Простые эффекты по группам карт; отдельные анимации для каждой карты — следующий этап.
func _card_effect(e: Dictionary) -> void:
	var card: Dictionary = r.cards[e["card"]]
	var me: Node3D = pawns[e["p"]]
	var col: Color = GROUP_COL[card["group"]].lightened(0.45)
	_banner(card["name"], col)
	var goals: Array = []
	var tg: Variant = e["target"]
	if typeof(tg) == TYPE_INT:
		goals.append(pawns[tg].position)
		if e["target2"] != null:
			goals.append(pawns[e["target2"]].position)
	elif typeof(tg) == TYPE_VECTOR2I:
		if card["target"] == "dir":
			for k in range(1, int(card["range"]) + 1):
				goals.append(_pos(r.players[e["p"]]["pos"] + tg * k))
		elif card["op"] == "hit":
			goals.append(_pos(tg))
	me.emote("angry" if card.get("atk", false) else "happy")
	if goals.is_empty():
		_ring(me.position, col, 2.6 if card.get("mass", false) else 1.1)
		Settings.play("magic")
		await _wait(0.5)
		return
	var melee: bool = card["group"] == "Ближняя атака"
	for g in goals:
		if melee:
			var home := me.position
			var tw := create_tween()
			tw.tween_property(me, "position", home.lerp(g, 0.6) + Vector3(0, 0.35, 0), 0.14)
			tw.tween_property(me, "position", home, 0.16)
			await tw.finished
		else:
			var ball := Models.add(self, Models.sphere(0.16, 12), col, me.position + Vector3(0, 0.75, 0), Vector3.ONE, Vector3.ZERO, 2.0, false)
			var from := ball.position
			var to: Vector3 = g + Vector3(0, 0.5, 0)
			var tw2 := create_tween()
			tw2.tween_method(func(k: float): ball.position = from.lerp(to, k) + Vector3(0, sin(k * PI) * 0.9, 0), 0.0, 1.0, 0.3 if goals.size() < 3 else 0.12)
			await tw2.finished
			ball.queue_free()
		_ring(g, col, 1.6 if card.get("mass", false) else 0.8)
	await _wait(0.15)

func _ring(at: Vector3, col: Color, size: float) -> void:
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.42
	tm.outer_radius = 0.5
	m.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	m.material_override = mat
	m.position = at + Vector3(0, 0.15, 0)
	m.scale = Vector3(0.2, 0.4, 0.2)
	add_child(m)
	var tw := m.create_tween()
	tw.tween_property(m, "scale", Vector3(size * 1.6, 0.4, size * 1.6), 0.5)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.5)
	tw.tween_callback(m.queue_free)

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
	DB.last_winner_slot = int(cfg["players"][r.winner].get("slot", r.winner))
	if w["alive"]:
		pawns[r.winner].emote("cheer", 30.0)
	cam_goal = pawns[r.winner].position
	cam_dist = 6.0
	await _wait(2.0)
	_overlay("Победа: %s!" % w["name"], "Последний выживший. Ходов в партии: %d." % r.turn_no,
		[["Ещё раз", func(): restart_game.emit()], ["В меню", func(): exit_to_menu.emit()]])

# ================================================================ КАМЕРА И НАЖАТИЯ
func _focus() -> void:
	cam_dist = 9.5
	cam_goal = _pos(r.me()["pos"])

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
	if busy or waiting or r.over:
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
	elif r.t["rolled"] and not r.t["moved"] and r.move_targets().has(c):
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
