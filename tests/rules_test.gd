extends SceneTree
## Проверка правил без графики: godot --headless -s tests/rules_test.gd
## 1) точечные проверки правил сына; 2) сотни партий ботами: каждая карта должна разыгрываться без сбоев.

const Rules = preload("res://scripts/chess/rules.gd")
var fails := 0
var DB_DICE: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards.json"))["dice"]

func check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", what)

func game(n := 2, seed_ := 1):
	var g = Rules.new()
	var list: Array = []
	for i in n:
		list.append({"name": "P%d" % i, "hero": i})
	g.setup(list, seed_)
	return g

## Дать игроку i карту с номером num (как в файле сына).
func give(g, i: int, num: int) -> int:
	g.players[i]["hand"].append(num - 1)
	return g.players[i]["hand"].size() - 1

func play(g, num: int, tg = null) -> bool:
	return g.apply({"c": "play", "h": give(g, g.cur, num), "target": tg})

func near(g) -> void:
	g.players[0]["pos"] = Vector2i(3, 3)
	g.players[1]["pos"] = Vector2i(4, 3)

func _between() -> void:
	for it in [[37, 4], [43, 3]]:
		var g = game(3)
		g.players[0]["pos"] = Vector2i(5, 5)
		g.players[1]["pos"] = Vector2i(6, 5)
		g.players[2]["pos"] = Vector2i(8, 5)
		var h := give(g, 0, it[0])
		var n: int = it[0] - 1
		var mid := Vector2i(7, 5)
		check(g.targets(n).has(mid), "можно ударить между целями")
		check(g.is_between(g.cards[n], mid) and not g.is_between(g.cards[n], Vector2i(8, 5)), "что считается «между»")
		check(not g.targets(n).has(Vector2i(9, 5)), "рядом только с одной целью нельзя")
		check(g.apply({"c": "play", "h": h, "target": mid}), "удар между")
		var half := ceili(it[1] / 2.0)
		check(g.players[1]["hp"] == 20 - half and g.players[2]["hp"] == 20 - half, "каждому половина (№%d)" % it[0])
	var g2 = game(3)
	g2.players[0]["pos"] = Vector2i(5, 5)
	g2.players[1]["pos"] = Vector2i(6, 5)
	g2.players[2]["pos"] = Vector2i(8, 5)
	check(play(g2, 37, Vector2i(6, 5)), "прямое попадание")
	check(g2.players[1]["hp"] == 16 and g2.players[2]["hp"] == 20, "прямое — полный урон по клетке")

func _colors() -> void:
	var db = load("res://scripts/autoload/db.gd").new()
	var list: Array = [{"hero": 0}, {"hero": 0}, {"hero": db.look(3, "e8483f", 2)}, {"hero": db.look(1, "e8493f", 0)}]
	var looks: Array = db.unique_looks(list)
	for i in looks.size():
		for j in i:
			check(db.color_diff(db.pawn_color(looks[i]), db.pawn_color(looks[j])) >= db.MIN_COLOR_DIFF, "цвета различаются %d %d" % [i, j])
	check(db.heroes[looks[2]].get("skin", 0) == 2, "скин сохраняется при замене цвета")
	db.free()

func _initialize() -> void:
	_colors()
	_between()
	_rules()
	_bots()
	print("RULES TEST fails=", fails)
	quit(1 if fails > 0 else 0)

func _rules() -> void:
	var g = game()
	var counts := [0, 0, 0]
	for c in g.tier:
		counts[g.tier[c]] += 1
	check(counts[2] == 10, "10 золотых клеток")
	check(counts[1] == 85, "серебряных четверть остальных: %d" % counts[1])
	check(g.deck.filter(func(x): return x >= 90).size() == 10, "ровно 10 редких карт на поле")
	check(g.tier.size() == 22 * 16 - 4, "сейф-зона без карт")
	# выпавшее число — количество шагов, каждый шаг на соседнюю клетку
	g.apply({"c": "roll"})
	var from: Vector2i = g.me()["pos"]
	var steps: int = g.t["steps"]
	check(g.move_targets().size() == 4, "четыре соседние клетки")
	check(not g.apply({"c": "move", "to": Rules.wrap_cell(from + Vector2i(1, 1))}), "по диагонали нельзя")
	for k in steps:
		check(not g.t["moved"], "остались шаги")
		# туда-обратно тоже можно
		var next: Vector2i = Rules.wrap_cell(from + Vector2i(1, 0)) if k % 2 == 0 else from
		check(g.apply({"c": "move", "to": next}), "шаг %d" % k)
	check(not g.t["moved"] and g.t["left"] == 0, "все шаги сделаны, ходьба ещё не закончена")
	check(g.apply({"c": "back"}) and g.me()["pos"] == from and g.t["left"] == steps, "вернуться на место")
	check(not g.apply({"c": "back"}), "уже на месте")
	check(not g.apply({"c": "finish"}), "закончить можно только после всех шагов")
	for k in steps:
		g.apply({"c": "move", "to": Rules.wrap_cell(from + Vector2i(1, 0)) if k % 2 == 0 else from})
	check(g.apply({"c": "finish"}) and g.t["moved"], "закончил ходить")
	check(not g.apply({"c": "back"}), "после этого не вернуться")
	check(not g.apply({"c": "move", "to": from}), "лишний шаг нельзя")
	g = game()
	g.apply({"c": "roll"})
	check(not g.apply({"c": "end"}), "нельзя закончить ход, не сходив")
	# края соединены для ходьбы, но не для атак
	check(Rules.walk_dist(Vector2i(0, 0), Vector2i(21, 15)) == 2, "ходьба через край")
	check(Rules.shot_dist(Vector2i(0, 0), Vector2i(21, 15)) == 36, "через край не бьют")
	# атака и ещё одна карта
	g = game()
	near(g)
	check(play(g, 3, 1), "меч")
	check(g.players[1]["hp"] == 16, "меч: −4")
	check(play(g, 1, 1) and g.players[1]["hp"] == 14, "атак сколько угодно")
	g.players[0]["hp"] = 10
	check(play(g, 61), "аптечка после атаки")
	check(g.players[0]["hp"] == 13, "аптечка +3")
	check(not play(g, 61), "вторую неатакующую карту нельзя")
	for d in DB_DICE:
		var f: Array = DB_DICE[d]["faces"]
		check(f.size() == int(str(d).substr(1)) and int(f[0]) == 1 and int(f[-1]) == f.size(), "кубик %s от 1" % d)
	# нельзя атаковать во время шагов, можно в конце
	g = game()
	near(g)
	g.apply({"c": "roll"})
	check(not play(g, 1, 1), "во время шагов нельзя")
	# сейф-зона
	g = game()
	near(g)
	g.players[1]["pos"] = Vector2i(10, 8)
	g.players[0]["pos"] = Vector2i(9, 8)
	check(not play(g, 1, 1), "в сейф-зоне урон не получить")
	g.players[0]["pos"] = Vector2i(10, 8)
	g.players[1]["pos"] = Vector2i(9, 8)
	check(not play(g, 1, 1), "из сейф-зоны не атаковать")
	# защита действует до своего следующего хода
	g = game()
	near(g)
	g.players[1]["st"]["iron"] = 5
	play(g, 4, 1)
	check(g.players[1]["hp"] == 19, "железная защита −5")
	g = game()
	near(g)
	g.cur = 1
	g._begin_turn()
	play(g, 75)
	g.cur = 0
	g._begin_turn()
	play(g, 7, 1)
	check(g.players[1]["hp"] == 20, "уклонение")
	g.cur = 1
	g._begin_turn()
	check(not g.players[1]["st"].has("cancel"), "защита снята в начале своего хода")
	# рукоять пробивает защиту, последний рубеж
	g = game()
	near(g)
	g.players[1]["st"]["cancel"] = 1
	play(g, 13, 1)
	check(g.players[1]["hp"] == 18, "рукоять игнорирует защиту")
	g = game()
	near(g)
	g.players[1]["hp"] = 3
	g.players[1]["st"]["laststand"] = 1
	play(g, 7, 1)
	check(g.players[1]["hp"] == 1 and g.players[1]["alive"], "последний рубеж")
	# победа
	g = game()
	near(g)
	g.players[1]["hp"] = 2
	play(g, 1, 1)
	check(g.over and g.winner == 0, "последний выживший")
	# карта за клетку — только в конце хода и один раз
	g = game()
	g.apply({"c": "roll"})
	while g.t["left"] > 1:
		g.apply({"c": "move", "to": g.move_targets()[0]})
	var to: Vector2i = g.move_targets()[0]
	var was: int = g.me()["hand"].size()
	var need: int = int(g.tier.get(to, -1)) + 1
	g.apply({"c": "move", "to": to})
	check(g.players[0]["hand"].size() == was, "до кнопки карты не дают")
	g.apply({"c": "finish"})
	check(g.players[0]["hand"].size() == was + need, "карты по цвету клетки")
	check(g.used.get(to, -1) == 0 or need == 0, "клетка помечена")

func _bots() -> void:
	var played := {}
	var finished := 0
	var turns := 0
	var rnd := RandomNumberGenerator.new()
	for s in 600:
		rnd.seed = s
		var g = game(2 + s % 5, 1000 + s)
		var guard := 0
		while not g.over and guard < 4000:
			guard += 1
			_bot_step(g, rnd, played)
			g.events.clear()
			for p in g.players:
				check(p["hp"] >= 0 and p["hp"] <= 20, "здоровье в пределах")
				check(Rules.inb(p["pos"]), "пешка на поле")
			if fails > 0:
				print("seed ", s)
				return
		if g.over:
			finished += 1
			turns += g.turn_no
		else:
			var info: Array = []
			for p in g.players:
				if p["alive"]:
					var atk: int = p["hand"].filter(func(n): return g.cards[n].get("atk", false)).size()
					info.append("%s hp=%d карт=%d атак=%d pos=%s" % [p["name"], p["hp"], p["hand"].size(), atk, p["pos"]])
			print("не закончилась: seed=", s, " ходов=", g.turn_no, " колода=", g.deck.size(), " ", info)
	var missing: Array = []
	for n in range(1, 101):
		if not played.has(n - 1):
			missing.append(n)
	print("партий закончено: %d из 600, ходов в среднем: %d" % [finished, turns / maxi(1, finished)])
	print("карт разыграно: %d из 100, не сыграны: %s" % [played.size(), missing])

func _try_cards(g, rnd: RandomNumberGenerator, played: Dictionary) -> bool:
	var hand: Array = g.me()["hand"]
	var order := range(hand.size())
	var start := rnd.randi_range(0, maxi(0, order.size() - 1))
	for k in order.size():
		var h: int = (start + k) % order.size()
		var n: int = hand[h]
		if g.why_not(n) != "":
			continue
		var tg = g.targets(n)[rnd.randi_range(0, g.targets(n).size() - 1)]
		var a := {"c": "play", "h": h, "target": tg}
		if g.cards[n]["target"] == "two":
			var second: Array = g.targets(n, tg)
			a["target2"] = second[rnd.randi_range(0, second.size() - 1)]
		var ok: bool = g.apply(a)
		check(ok, "карта %d не разыгралась, хотя разрешена" % (n + 1))
		played[n] = true
		return true
	return false

func _bot_step(g, rnd: RandomNumberGenerator, played: Dictionary) -> void:
	if not (g.t["choices"] as Array).is_empty():
		g.apply({"c": "choose", "i": rnd.randi_range(0, 1)})
		return
	if not (g.t["extra"] as Array).is_empty():
		var x: Array = g.extra_targets()
		g.apply({"c": "step", "to": x[rnd.randi_range(0, x.size() - 1)]})
		return
	if not g.t["rolled"]:
		if rnd.randf() < 0.5 and _try_cards(g, rnd, played):
			return
		g.apply({"c": "roll"})
		return
	if not g.t["moved"]:
		# бот идёт к ближайшему сопернику
		if int(g.t["left"]) <= 0:
			g.apply({"c": "finish"})
			return
		var best: Array = []
		var bd := 999
		for c in g.move_targets():
			var d := 999
			for j in g.players.size():
				if j != g.cur and g.players[j]["alive"]:
					d = mini(d, Rules.shot_dist(c, g.players[j]["pos"]))
			d += rnd.randi_range(0, 3)
			if d < bd:
				bd = d
				best = [c]
		g.apply({"c": "move", "to": best[0]})
		return
	if _try_cards(g, rnd, played):
		return
	g.apply({"c": "end"})
