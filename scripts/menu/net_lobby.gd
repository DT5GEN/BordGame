extends Control
## Игра по сети: создать комнату, войти по коду, собрать игроков и начать.

signal start_requested(cfg: Dictionary)
signal closed

const SIZES := [["Малая", Vector2i(18, 38)], ["Средняя", Vector2i(24, 50)], ["Большая", Vector2i(36, 96)]]

var server_edit: LineEdit
var name_edit: LineEdit
var code_edit: LineEdit
var status: Label
var panel_enter: VBoxContainer
var panel_room: VBoxContainer
var room_title: Label
var players_box: HFlowContainer
var back_row: HBoxContainer
var host_box: VBoxContainer
var size_btns: Array = []
var die_btns := {}
var team_cb: CheckBox
var camp_cb: CheckBox
var camp_on := false
var start_btn: Button
var hero := randi() % 10
var ability := 0
var team := 0
var hero_btn: Button
var ab_btn: Button
var team_btn: Button
var size_idx := 1
var die := "D6"
var team_mode := false
var rejoin_btn: Button
const LookPicker = preload("res://scripts/ui/look_picker.gd")

var color_hex := ""
var skin := 0
var skin_btns: Array = []
var map := "classic"
var map_btns := {}
var map_row: HBoxContainer
var mode := "shards"
var mode_btns := {}
var shards_only: Array = []
var watch_lbl: Label
var me_row: HBoxContainer
var hint_lbl: Label
var local_row: HBoxContainer       # «ещё один игрок на этом телефоне»
var local_edit: LineEdit

func _ready() -> void:
	theme = Style.theme
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.03, 0.05, 0.94)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", Style.sb(Style.GLASS_DARK, Style.GOLD, 2, 18, 18))
	pc.custom_minimum_size = Vector2(860, 0)
	center.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var t := Style.label("Игра по сети", 40, Style.GOLD, Style.font_title)
	v.add_child(t)
	var sh := HBoxContainer.new()
	v.add_child(sh)
	sh.add_child(Style.label("Сервер:", 20, Style.PARCH, Style.font_bold))
	server_edit = LineEdit.new()
	server_edit.placeholder_text = "например 12.34.56.78:7777"
	server_edit.custom_minimum_size = Vector2(380, 0)
	server_edit.add_theme_font_size_override("font_size", 20)
	sh.add_child(server_edit)
	status = Style.label("", 18, Style.TEAL, Style.font_bold)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 800
	v.add_child(status)
	_build_enter(v)
	_build_room(v)
	var bh := HBoxContainer.new()
	back_row = bh
	v.add_child(bh)
	var back := Style.button("Назад", 20, 140)
	back.pressed.connect(close)
	bh.add_child(back)

func _build_enter(parent: VBoxContainer) -> void:
	panel_enter = VBoxContainer.new()
	panel_enter.add_theme_constant_override("separation", 10)
	parent.add_child(panel_enter)
	var h1 := HBoxContainer.new()
	h1.add_theme_constant_override("separation", 10)
	panel_enter.add_child(h1)
	h1.add_child(Style.label("Твоё имя:", 20, Style.PARCH, Style.font_bold))
	name_edit = LineEdit.new()
	name_edit.max_length = 14
	name_edit.custom_minimum_size = Vector2(220, 0)
	name_edit.add_theme_font_size_override("font_size", 20)
	h1.add_child(name_edit)
	hero_btn = Style.button("", 18, 220)
	hero_btn.pressed.connect(func():
		hero = (hero + 1) % DB.BASE_HEROES
		color_hex = ""
		_upd_profile())
	h1.add_child(hero_btn)
	_look_buttons(h1)
	ab_btn = Style.button("", 18, 260)
	ab_btn.pressed.connect(func():
		ability = (ability + 1) % DB.ABILITIES.size()
		_upd_profile())
	h1.add_child(ab_btn)
	var h2 := HBoxContainer.new()
	h2.add_theme_constant_override("separation", 10)
	panel_enter.add_child(h2)
	var mk := Style.button("Создать комнату", 24, 260)
	mk.add_theme_stylebox_override("normal", Style.sb(Color("2f5a3a"), Style.GOLD, 2, 12, 10))
	mk.pressed.connect(_create)
	h2.add_child(mk)
	h2.add_child(Style.label("или код:", 20, Style.PARCH, Style.font_bold))
	code_edit = LineEdit.new()
	code_edit.max_length = 4
	code_edit.placeholder_text = "ABCD"
	code_edit.custom_minimum_size = Vector2(120, 0)
	code_edit.add_theme_font_size_override("font_size", 26)
	code_edit.text_changed.connect(func(tx): 
		var up: String = tx.to_upper()
		if up != tx:
			var cp := code_edit.caret_column
			code_edit.text = up
			code_edit.caret_column = cp)
	h2.add_child(code_edit)
	var jn := Style.button("Войти", 24, 140)
	jn.pressed.connect(_join)
	h2.add_child(jn)
	var wt := Style.button("Смотреть (зритель)", 22, 240)
	wt.add_theme_stylebox_override("normal", Style.sb(Color("3a3470"), Style.GOLD, 2, 12, 10))
	wt.pressed.connect(func(): _join(true))
	h2.add_child(wt)
	rejoin_btn = Style.button("Вернуться в начатую игру", 20, 300)
	rejoin_btn.pressed.connect(func():
		_set_status("Возвращаюсь в игру…")
		Net.rejoin())
	panel_enter.add_child(rejoin_btn)

func _build_room(parent: VBoxContainer) -> void:
	panel_room = VBoxContainer.new()
	panel_room.add_theme_constant_override("separation", 8)
	panel_room.visible = false
	parent.add_child(panel_room)
	room_title = Style.label("", 34, Style.GOLD, Style.font_title)
	panel_room.add_child(room_title)
	panel_room.add_child(Style.label("Скажи друзьям этот код: они нажимают «Войти» и вводят его.", 18, Color(Style.PARCH, 0.8)))
	watch_lbl = Style.label("", 18, Style.TEAL, Style.font_bold)
	panel_room.add_child(watch_lbl)
	players_box = HFlowContainer.new()
	players_box.add_theme_constant_override("h_separation", 28)
	players_box.add_theme_constant_override("v_separation", 4)
	panel_room.add_child(players_box)
	var me := HBoxContainer.new()
	me_row = me
	me.add_theme_constant_override("separation", 10)
	panel_room.add_child(me)
	me.add_child(Style.label("Я:", 18, Style.PARCH, Style.font_bold))
	var hb := Style.button("", 17, 200)
	hb.pressed.connect(func():
		hero = (hero + 1) % DB.BASE_HEROES
		color_hex = ""
		_upd_profile())
	me.add_child(hb)
	_look_buttons(me)
	var ab2 := Style.button("", 17, 250)
	ab2.pressed.connect(func():
		ability = (ability + 1) % DB.ABILITIES.size()
		_upd_profile())
	me.add_child(ab2)
	team_btn = Style.button("", 17, 150)
	team_btn.pressed.connect(func():
		team = 1 - team
		_upd_profile())
	me.add_child(team_btn)
	hero_btn.set_meta("room_btn", hb)
	ab_btn.set_meta("room_btn", ab2)
	local_row = HBoxContainer.new()
	local_row.add_theme_constant_override("separation", 10)
	panel_room.add_child(local_row)
	local_row.add_child(Style.label("Ещё игрок на этом телефоне:", 18, Style.PARCH, Style.font_bold))
	local_edit = LineEdit.new()
	local_edit.placeholder_text = "имя"
	local_edit.max_length = 14
	local_edit.custom_minimum_size = Vector2(220, 0)
	local_edit.add_theme_font_size_override("font_size", 20)
	local_row.add_child(local_edit)
	var add := Style.button("+ Добавить", 18, 160)
	add.pressed.connect(_add_local)
	local_row.add_child(add)
	host_box = VBoxContainer.new()
	host_box.add_theme_constant_override("separation", 6)
	panel_room.add_child(host_box)
	var mh := HBoxContainer.new()
	mh.add_theme_constant_override("separation", 8)
	host_box.add_child(mh)
	mh.add_child(Style.label("Режим:", 18, Style.PARCH, Style.font_bold))
	for it in [["shards", "Осколки Долины"], ["survivor", "Последний выживший"]]:
		var mb := Style.button(it[1], 17)
		mb.toggle_mode = true
		mb.pressed.connect(func():
			mode = it[0]
			_mode_ui()
			_push_cfg())
		mh.add_child(mb)
		mode_btns[it[0]] = mb
	map_row = HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 8)
	host_box.add_child(map_row)
	map_row.add_child(Style.label("Поле:", 18, Style.PARCH, Style.font_bold))
	for it in DB.MAPS:
		var pb := Style.button(it[1], 17)
		pb.toggle_mode = true
		pb.pressed.connect(func():
			map = it[0]
			_mode_ui()
			_push_cfg())
		map_row.add_child(pb)
		map_btns[it[0]] = pb
	var sz := HBoxContainer.new()
	sz.add_theme_constant_override("separation", 8)
	host_box.add_child(sz)
	var map_lbl := Style.label("Карта:", 18, Style.PARCH, Style.font_bold)
	sz.add_child(map_lbl)
	shards_only.append(map_lbl)
	for i in SIZES.size():
		var b := Style.button(SIZES[i][0], 17)
		b.toggle_mode = true
		b.pressed.connect(func():
			size_idx = i
			_push_cfg())
		sz.add_child(b)
		size_btns.append(b)
		shards_only.append(b)
	sz.add_child(Style.label("  Кубик:", 18, Style.PARCH, Style.font_bold))
	for d in DB.dice_order:
		var b2 := Style.button(d, 17)
		b2.toggle_mode = true
		b2.pressed.connect(func():
			die = d
			_push_cfg())
		sz.add_child(b2)
		die_btns[d] = b2
	team_cb = CheckBox.new()
	team_cb.text = "Командная игра (Красные против Синих)"
	team_cb.add_theme_font_size_override("font_size", 18)
	team_cb.toggled.connect(func(on):
		team_mode = on
		_push_cfg())
	host_box.add_child(team_cb)
	camp_cb = CheckBox.new()
	camp_cb.text = "Кампания: Лето, Осень, Зима и дракон"
	camp_cb.add_theme_font_size_override("font_size", 18)
	camp_cb.toggled.connect(func(on):
		camp_on = on
		_push_cfg())
	host_box.add_child(camp_cb)
	shards_only.append(camp_cb)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 10)
	panel_room.add_child(bh)
	start_btn = Style.button("Начать игру!", 30, 260)
	start_btn.add_theme_font_override("font", Style.font_title)
	start_btn.add_theme_stylebox_override("normal", Style.sb(Color("8a3b1f"), Style.GOLD, 3, 16, 12))
	start_btn.pressed.connect(func(): Net.start_game())
	bh.add_child(start_btn)
	var lv := Style.button("Выйти из комнаты", 19)
	lv.pressed.connect(func():
		Net.leave()
		_show_enter())
	bh.add_child(lv)
	var to_menu := Style.button("В меню", 19)
	to_menu.pressed.connect(close)
	bh.add_child(to_menu)

# ------------------------------------------------------------------ открытие
func _look_buttons(row: HBoxContainer) -> void:
	var cb := Style.button("Цвет…", 17)
	cb.pressed.connect(func():
		var now := Color(color_hex) if color_hex != "" else DB.pawn_color(hero)
		LookPicker.open(self, now, func(hex):
			color_hex = hex
			_upd_profile(), func(c: Color) -> String:
			for pl in Net.lobby_data.get("players", []):
				if int(pl["cid"]) != Net.cid:
					var own := str(pl.get("color", ""))
					var other := Color(own) if own != "" else DB.pawn_color(int(pl["hero"]))
					if DB.color_diff(c, other) < DB.MIN_COLOR_DIFF:
						return "Такой цвет уже у игрока «%s». Нужно отличие хотя бы в 1%%." % pl["name"]
			return ""))
	row.add_child(cb)
	var sb := Style.button("", 17)
	sb.pressed.connect(func():
		skin = (skin + 1) % DB.SKINS.size()
		_upd_profile())
	row.add_child(sb)
	skin_btns.append(sb)

func _mode_ui() -> void:
	map_row.visible = mode == "survivor"
	for m in map_btns:
		map_btns[m].set_pressed_no_signal(m == map)
		map_btns[m].disabled = not Net.host
	for k in mode_btns:
		mode_btns[k].set_pressed_no_signal(k == mode)
		mode_btns[k].disabled = not Net.host
	for c in shards_only:
		c.visible = mode == "shards"
	team_cb.visible = mode == "shards"
	ab_btn.get_meta("room_btn").visible = mode == "shards" and not Net.spectator

func open() -> void:
	visible = true
	move_to_front()
	server_edit.text = Net.saved_url()
	var def := str(Net.default_server().get("url", ""))
	if def != "":
		server_edit.placeholder_text = "наш сервер: " + def
	if name_edit.text == "":
		name_edit.text = str(Settings.get_meta("net_name", ""))
	_connect_signals()
	rejoin_btn.visible = not Net.saved_session().is_empty()
	if Net.room != "" and Net.state == "open":
		_show_room()
	else:
		_show_enter()
	_upd_profile()
	_set_status("")

func close() -> void:
	visible = false
	closed.emit()

func _connect_signals() -> void:
	if not Net.lobby.is_connected(_on_lobby):
		Net.lobby.connect(_on_lobby)
		Net.started.connect(_on_started)
		Net.error.connect(_on_error)
		Net.status.connect(_set_status)

func _exit_tree() -> void:
	if Net.lobby.is_connected(_on_lobby):
		Net.lobby.disconnect(_on_lobby)
		Net.started.disconnect(_on_started)
		Net.error.disconnect(_on_error)
		Net.status.disconnect(_set_status)

func _set_status(t: String) -> void:
	status.text = t

func _show_enter() -> void:
	back_row.visible = true
	panel_enter.visible = true
	panel_room.visible = false

func _show_room() -> void:
	back_row.visible = false
	panel_enter.visible = false
	panel_room.visible = true

func _profile() -> Dictionary:
	var nm := name_edit.text.strip_edges()
	if nm == "":
		nm = DB.heroes[hero]["name"]
	return {"name": nm, "hero": hero, "color": color_hex, "skin": skin, "ability": ability, "team": team}

func _upd_profile() -> void:
	var hn: String = "Своя пешка" if color_hex != "" else DB.heroes[hero]["title"]
	for sbtn in skin_btns:
		sbtn.text = "Скин: " + DB.SKINS[skin]
	var an: String = DB.ABILITIES[ability]["name"]
	for b in [hero_btn, hero_btn.get_meta("room_btn")]:
		b.text = hn
	for b2 in [ab_btn, ab_btn.get_meta("room_btn")]:
		b2.text = "Способность: " + an
	team_btn.text = "Команда: " + ["Красные", "Синие"][team]
	if panel_room.visible and Net.state == "open":
		Net.set_profile(_profile())

## Второй (третий…) игрок с этого же телефона: берёт свободный цвет.
func _add_local() -> void:
	if Net.server_ver < 3:
		_set_status("⚠ На сервере старая версия: обновите oskolki_server.py.")
		return
	var players: Array = Net.lobby_data.get("players", [])
	var used: Array = players.map(func(x): return int(x["hero"]))
	var free := 0
	while used.has(free) and free < DB.BASE_HEROES - 1:
		free += 1
	var nm := local_edit.text.strip_edges()
	if nm == "":
		nm = "Игрок %d" % (players.size() + 1)
	local_edit.text = ""
	Net.add_local({"name": nm, "hero": free, "color": "", "skin": skin, "ability": 0, "team": 0})

func _cfg() -> Dictionary:
	return {"mode": mode, "map": map, "size_idx": size_idx, "die": die, "team_mode": team_mode, "camp": camp_on, "balance": DB.balance_dict()}

func _push_cfg() -> void:
	if Net.host:
		Net.set_cfg(_cfg())

func _go_url() -> String:
	var u := Net.normalize(server_edit.text)
	if u == "":
		_set_status("Впиши адрес сервера (его даёт тот, кто его запустил).")
		return ""
	Net.save_url(server_edit.text.strip_edges())
	return u

func _create() -> void:
	var u := _go_url()
	if u == "":
		return
	Settings.set_meta("net_name", name_edit.text)
	_set_status("Создаю комнату…")
	Net.create_room(u, _profile(), _cfg())

func _join(watch := false) -> void:
	var u := _go_url()
	if u == "":
		return
	var code := code_edit.text.strip_edges().to_upper()
	if code.length() != 4:
		_set_status("Код комнаты — 4 буквы.")
		return
	Settings.set_meta("net_name", name_edit.text)
	_set_status("Вхожу в комнату %s…" % code)
	Net.join_room(u, code, _profile(), watch)

func _on_error(t: String) -> void:
	_set_status("⚠ " + t)
	if Net.state != "open" or Net.room == "":
		_show_enter()

# ------------------------------------------------------------------ комната
func _on_lobby(d: Dictionary) -> void:
	if not visible:
		return
	_show_room()
	room_title.text = "Комната: %s" % d["room"]
	var cfg: Dictionary = d.get("cfg", {})
	if not Net.host:
		size_idx = int(cfg.get("size_idx", size_idx))
		die = str(cfg.get("die", die))
		team_mode = bool(cfg.get("team_mode", team_mode))
		team_cb.set_pressed_no_signal(team_mode)
		camp_on = bool(cfg.get("camp", camp_on))
		camp_cb.set_pressed_no_signal(camp_on)
		mode = str(cfg.get("mode", mode))
		map = str(cfg.get("map", map))
	for i in size_btns.size():
		size_btns[i].set_pressed_no_signal(i == size_idx)
		size_btns[i].disabled = not Net.host
	for k in die_btns:
		die_btns[k].set_pressed_no_signal(k == die)
		die_btns[k].disabled = not Net.host
	team_cb.disabled = not Net.host
	camp_cb.disabled = not Net.host
	team_btn.visible = team_mode and mode == "shards"
	_mode_ui()
	me_row.visible = not Net.spectator
	var watchers := int(d.get("spectators", 0))
	watch_lbl.text = "Ты зритель: ждём, когда игроки начнут." if Net.spectator else ("Зрителей: %d" % watchers if watchers > 0 else "")
	for c in players_box.get_children():
		c.queue_free()
	var host_id := int(d.get("host", -1))
	for pl in d["players"]:
		var l := Style.label("%s%s — %s, %s%s" % ["★ " if int(pl["cid"]) == host_id else "", pl["name"], DB.heroes[int(pl["hero"])]["title"], DB.ABILITIES[int(pl["ability"])]["name"], (", " + ["Красные", "Синие"][int(pl["team"])]) if team_mode and mode == "shards" else ""], 20, Style.PARCH if pl["online"] else Color(Style.PARCH, 0.4), Style.font_bold)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 10)
		players_box.add_child(line)
		line.add_child(l)
		if int(pl.get("owner", 0)) == Net.cid:
			var rm := Style.button("убрать", 15)
			var gid := int(pl["cid"])
			rm.pressed.connect(func(): Net.remove_local(gid))
			line.add_child(rm)
	local_row.visible = not Net.spectator and mode == "survivor"
	var shared: bool = d["players"].any(func(x): return int(x.get("owner", 0)) != 0)
	start_btn.visible = Net.host and not Net.spectator
	start_btn.disabled = d["players"].size() < 2
	start_btn.text = "Начать игру!" if d["players"].size() >= 2 else "Ждём друзей…"
	if shared and mode == "shards":
		start_btn.disabled = true
		start_btn.text = "Уберите второго игрока"
		_set_status("⚠ В «Осколках Долины» на одном телефоне только один игрок.")
	host_box.visible = not Net.spectator
	if Net.host and cfg.is_empty():
		_push_cfg()

func _on_started(d: Dictionary) -> void:
	visible = false
	var cfg0: Dictionary = d.get("cfg", {})
	if cfg0.has("balance"):
		DB.use_balance(cfg0["balance"])
	var list: Array = []
	var my := -1
	var mine: Array = []
	for i in d["seats"].size():
		var s: Dictionary = d["seats"][i]
		if int(s["cid"]) == Net.cid:
			my = i
		if int(s["cid"]) == Net.cid or int(s.get("owner", 0)) == Net.cid:
			mine.append(i)
		list.append({"name": s["name"], "hero": DB.look(int(s["hero"]), str(s.get("color", "")), int(s.get("skin", 0))), "pet": false, "slot": i, "team": int(s["team"]), "ability": int(s["ability"]), "cid": int(s["cid"])})
	var cfg := {"players": list, "size": SIZES[clampi(int(cfg0.get("size_idx", 1)), 0, SIZES.size() - 1)][1],
		"show_rules": false, "team_mode": bool(cfg0.get("team_mode", false)), "die": str(cfg0.get("die", "D6")),
		"seed": int(d["seed"]), "net": true, "my_seat": my, "replay": bool(d.get("replay", false))}
	if bool(cfg0.get("camp", false)):
		cfg["camp"] = {"chapter": 0, "scores": [], "wins": []}
	if str(cfg0.get("mode", "shards")) == "survivor":
		cfg = {"mode": "survivor", "map": str(cfg0.get("map", "classic")), "players": list, "die": str(cfg0.get("die", "D6")), "seed": int(d["seed"]),
			"net": true, "my_seat": my, "my_seats": mine, "spectator": Net.spectator, "replay": bool(d.get("replay", false))}
	elif Net.spectator:
		Net.leave()
		visible = true
		_show_enter()
		_set_status("⚠ Зритель пока работает только в «Последнем выжившем».")
		return
	start_requested.emit(cfg)
