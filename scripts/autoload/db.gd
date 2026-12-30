extends Node
## Все данные игры: карты из data/cards.json + герои.

var traps: Array = []
var summons: Array = []
var dice: Dictionary = {}
var dice_order: Array = ["D6", "D8", "D10", "D12", "D20"]
var trap_cost: Dictionary = {}
var beasts: Dictionary = {}
var items: Dictionary = {}

## Кто победил в прошлой партии (индекс слота) — получает питомца.
var last_winner_slot: int = -1
## Настройки последней партии (чтобы «Ещё партия» сохраняла игроков).
var last_config: Dictionary = {}

const PLAYER_COLORS: Array = [
	Color("e8483f"), Color("3d8bff"), Color("3fbf5f"), Color("f2c12e"), Color("a45ee5"),
	Color("ff8a2a"), Color("2fd0c8"), Color("ff6fb5"), Color("9be04a"), Color("c9c9c9"),
]
const TEAM_COLORS: Array = [Color("e8483f"), Color("3d8bff")]

## 10 пешек: номер пешки — это её цвет. Имя подставляется игроку по умолчанию.
var heroes: Array = [
	{"name": "Тимур", "title": "Красная пешка", "color": "e8483f"},
	{"name": "Ая", "title": "Синяя пешка", "color": "3d8bff"},
	{"name": "Мира", "title": "Зелёная пешка", "color": "3fbf5f"},
	{"name": "Данияр", "title": "Жёлтая пешка", "color": "f2c12e"},
	{"name": "Лея", "title": "Фиолетовая пешка", "color": "a45ee5"},
	{"name": "Макс", "title": "Оранжевая пешка", "color": "ff8a2a"},
	{"name": "Ника", "title": "Бирюзовая пешка", "color": "2fd0c8"},
	{"name": "Егор", "title": "Розовая пешка", "color": "ff6fb5"},
	{"name": "Алиса", "title": "Белая пешка", "color": "f1ece0"},
	{"name": "Арсен", "title": "Чёрная пешка", "color": "34313f"},
]

const BASE_HEROES := 10                       # столько обычных цветов; дальше — придуманные игроками
const SKINS: Array = ["Обычный", "Неоновый", "Новогодний"]
const MAPS: Array = [["classic", "Шахматы"], ["newyear", "Новогодняя"], ["neon", "Неоновая"]]
var _looks := {}

## Номер облика пешки: обычный цвет или свой цвет и скин. Только внешний вид, на правила не влияет.
func look(hero: int, color: String = "", skin: int = 0) -> int:
	var base := posmod(hero, BASE_HEROES)
	skin = clampi(skin, 0, SKINS.size() - 1)
	if color != "" and not Color.html_is_valid(color):
		color = ""
	if color == "" and skin == 0:
		return base
	var key := "%d|%s|%d" % [base, color, skin]
	if not _looks.has(key):
		var pr: Dictionary = heroes[base].duplicate()
		if color != "":
			pr["color"] = color
			pr["title"] = "Своя пешка"
		pr["skin"] = skin
		_looks[key] = heroes.size()
		heroes.append(pr)
	return _looks[key]

## Одинаковые цвета пешек запрещены: отличие должно быть хотя бы в 1%.
const MIN_COLOR_DIFF := 0.01

func color_diff(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length() / sqrt(3.0)

func color_taken(c: Color, taken: Array) -> bool:
	return taken.any(func(t): return color_diff(c, t) < MIN_COLOR_DIFF)

## Облики участников партии: кому достался уже занятый цвет, тот получает следующий свободный
## (скин остаётся). На всех устройствах получается одинаково.
func unique_looks(list: Array) -> Array:
	var taken: Array = []
	var out: Array = []
	for pl in list:
		var h := int(pl["hero"])
		if color_taken(pawn_color(h), taken):
			var skin := int(heroes[posmod(h, heroes.size())].get("skin", 0))
			for k in range(1, BASE_HEROES + 1):
				var other := posmod(h + k, BASE_HEROES)
				if not color_taken(pawn_color(other), taken):
					h = look(other, "", skin)
					break
		taken.append(pawn_color(h))
		out.append(h)
	return out

## Способности на выбор при старте.
const ABILITIES: Array = [
	{"id": "eye", "name": "Зоркий глаз", "text": "+1 к обзору: видишь соперников, зверей и осколки дальше"},
	{"id": "feet", "name": "Быстрые ноги", "text": "+1 шаг каждый ход"},
	{"id": "tough", "name": "Крепкий", "text": "+6 к здоровью"},
	{"id": "trapper", "name": "Мастер ловушек", "text": "Ловушки на 1 шаг дешевле и 2 лишние карты ловушек на старте"},
	{"id": "beast", "name": "Друг зверей", "text": "Волк приручается за 1 мясо, призывы на 1 шаг дешевле, на старте мясо"},
	{"id": "agile", "name": "Ловкач", "text": "В бою легче поймать щитом атаку, а блок даёт +3 вместо +2"},
	{"id": "seeker", "name": "Чутьё на кристаллы", "text": "Осколки видно на 3 клетки дальше"},
	{"id": "lucky", "name": "Везунчик", "text": "Раз за ход можно перебросить кубик, пока не сделал шаг"},
]

func pawn_color(hero: int) -> Color:
	return Color(heroes[posmod(hero, heroes.size())]["color"])

## Цвет для подписей и точек: тёмную пешку подсвечиваем, чтобы буквы читались.
func label_color(c: Color) -> Color:
	return c.lightened(0.55) if c.get_luminance() < 0.3 else c.lightened(0.3)

func ability(i: int) -> Dictionary:
	return ABILITIES[posmod(i, ABILITIES.size())]

func summon_idx(id: String) -> int:
	for i in summons.size():
		if summons[i]["id"] == id:
			return i
	return 0

func _ready() -> void:
	load_cards()

func load_cards() -> void:
	var f := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if f == null:
		push_error("Не найден data/cards.json")
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		push_error("Ошибка в data/cards.json")
		return
	traps = d["traps"]
	summons = d["summons"]
	dice = d["dice"]
	trap_cost = d["trap_cost"]
	beasts = d["beasts"]
	items = d["items"]
	base_traps = traps.duplicate(true)
	base_beasts = beasts.duplicate(true)
	_apply_overrides()

func die_faces(die: String) -> Array:
	return dice[die]["faces"]

func die_range_text(die: String) -> String:
	var f: Array = die_faces(die)
	var lo := 999
	var hi := 0
	for v in f:
		lo = mini(lo, int(v))
		hi = maxi(hi, int(v))
	return "%d–%d" % [lo, hi]

func die_avg(die: String) -> float:
	var f: Array = die_faces(die)
	var s := 0.0
	for v in f:
		s += float(v)
	return s / f.size()

func trap_price(card_idx: int) -> int:
	var c: Dictionary = traps[card_idx]
	if c.has("cost"):
		return int(c["cost"])
	return int(trap_cost.get(c["type"], 3))

# ================================================================ РЕДАКТОР БАЛАНСА
## Изменения из редактора хранятся отдельно, исходные карты сына не трогаются.
const OVERRIDE_PATH := "user://cards_override.json"
var base_traps: Array = []
var base_beasts: Dictionary = {}

## Какие числа можно менять и в каких пределах (насколько вверх/вниз от исходного и абсолютный предел).
const FX_LIMITS := {
	"dmg": {"name": "Урон", "min": 0, "max": 5, "delta": 2, "w": 1.0},
	"dot": {"name": "Урон в следующий ход", "min": 0, "max": 2, "delta": 1, "w": 1.0},
	"slow": {"name": "Минус шагов в следующий ход", "min": 0, "max": 3, "delta": 1, "w": 0.7},
	"back": {"name": "Отбросить назад на клеток", "min": 1, "max": 3, "delta": 1, "w": 0.7},
	"heal_owner": {"name": "Лечение хозяина", "min": 0, "max": 3, "delta": 1, "w": 0.8},
	"mark": {"name": "Хозяин видит жертву, ходов", "min": 1, "max": 3, "delta": 1, "w": 0.5},
	"vuln": {"name": "Атаки сильнее, ходов", "min": 1, "max": 3, "delta": 1, "w": 1.0},
}
const FX_FIXED_POWER := {"skip_move": 2.0, "skip_turn": 3.0, "steal_card": 1.5, "lose_card": 1.5,
	"swap_card": 1.0, "teleport": 2.0, "block_traps": 1.0, "block_summon": 1.0}
const BEAST_LIMITS := {
	"power": {"name": "Сила (сколько выбросить)", "min": 2, "max": 6, "delta": 1},
	"dmg": {"name": "Урон по герою", "min": 1, "max": 4, "delta": 1},
	"hits": {"name": "Сколько ударов выдержит", "min": 1, "max": 3, "delta": 1},
}

## Значения храним как float (как их читает JSON), чтобы сравнение с исходником было честным.
func set_fx(i: int, key: String, v: int) -> void:
	var lim := fx_limits(i, key)
	traps[i]["fx"][key] = float(clampi(v, lim.x, lim.y))
	save_overrides()

func set_beast(kind: String, key: String, v: int) -> void:
	var lim := beast_limits(kind, key)
	beasts[kind][key] = float(clampi(v, lim.x, lim.y))
	save_overrides()

func fx_power(fx: Dictionary) -> float:
	var pw := 0.0
	for k in fx:
		if FX_LIMITS.has(k):
			pw += float(fx[k]) * float(FX_LIMITS[k]["w"])
		elif FX_FIXED_POWER.has(k):
			pw += float(FX_FIXED_POWER[k])
	return pw

## Цена растёт вместе с силой карты — так «карта-бог» становится слишком дорогой.
func auto_cost(i: int) -> int:
	var base: Dictionary = base_traps[i]
	var cur: Dictionary = traps[i]
	var bc := int(trap_cost.get(base["type"], 3))
	var diff := fx_power(cur["fx"]) - fx_power(base["fx"])
	return clampi(bc + int(round(diff * 0.8)), 1, 7)

func fx_limits(i: int, key: String) -> Vector2i:
	var lim: Dictionary = FX_LIMITS[key]
	var orig := int(base_traps[i]["fx"].get(key, 0))
	return Vector2i(maxi(int(lim["min"]), orig - int(lim["delta"])), mini(int(lim["max"]), orig + int(lim["delta"])))

func beast_limits(kind: String, key: String) -> Vector2i:
	var lim: Dictionary = BEAST_LIMITS[key]
	var orig := int(base_beasts[kind][key])
	return Vector2i(maxi(int(lim["min"]), orig - int(lim["delta"])), mini(int(lim["max"]), orig + int(lim["delta"])))

## Описание карты по её числам (для изменённых карт).
func fx_text(fx: Dictionary) -> String:
	var parts: Array = []
	if int(fx.get("dmg", 0)) > 0:
		parts.append("%d урона" % int(fx["dmg"]))
	if int(fx.get("dot", 0)) > 0:
		parts.append("ещё %d в следующий ход" % int(fx["dot"]))
	if fx.has("skip_move"):
		parts.append("нельзя двигаться следующий ход")
	if int(fx.get("slow", 0)) > 0:
		parts.append("−%d клетки в следующий ход" % int(fx["slow"]))
	if fx.has("back"):
		parts.append("назад на %d клетки" % int(fx["back"]))
	if fx.has("skip_turn"):
		parts.append("пропуск хода")
	if int(fx.get("heal_owner", 0)) > 0:
		parts.append("владелец +%d HP" % int(fx["heal_owner"]))
	if fx.has("steal_card"):
		parts.append("владелец забирает карту")
	if fx.has("lose_card"):
		parts.append("потеря случайной карты")
	if fx.has("swap_card"):
		parts.append("замена карты")
	if fx.has("mark"):
		parts.append("владелец видит игрока %d хода" % int(fx["mark"]))
	if fx.has("vuln"):
		parts.append("атаки сильнее %d хода" % int(fx["vuln"]))
	if fx.has("teleport"):
		parts.append("перенос в случайное место")
	if fx.has("block_traps"):
		parts.append("нельзя ставить ловушки")
	if fx.has("block_summon"):
		parts.append("нельзя призывать")
	var t := ", ".join(parts)
	return t.left(1).to_upper() + t.substr(1) if t != "" else "Без эффекта"

func _apply_overrides() -> void:
	if not FileAccess.file_exists(OVERRIDE_PATH):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(OVERRIDE_PATH))
	if typeof(d) != TYPE_DICTIONARY:
		return
	apply_balance(d)

## Сетевая игра: у всех должен быть баланс хозяина комнаты (без записи на диск).
func balance_dict() -> Dictionary:
	var ot := {}
	for i in traps.size():
		var c: Dictionary = traps[i]
		var b: Dictionary = base_traps[i]
		if c["name"] != b["name"] or c["fx"] != b["fx"]:
			ot[str(i)] = {"name": c["name"], "fx": c["fx"]}
	var ob := {}
	for kind in beasts:
		var diff := {}
		for bk in BEAST_LIMITS:
			if int(beasts[kind][bk]) != int(base_beasts[kind][bk]):
				diff[bk] = int(beasts[kind][bk])
		if not diff.is_empty():
			ob[kind] = diff
	return {"traps": ot, "beasts": ob}

func use_balance(d: Dictionary) -> void:
	traps = base_traps.duplicate(true)
	beasts = base_beasts.duplicate(true)
	apply_balance(d)

func restore_own_balance() -> void:
	traps = base_traps.duplicate(true)
	beasts = base_beasts.duplicate(true)
	_apply_overrides()

func apply_balance(d: Dictionary) -> void:
	var ot: Dictionary = d.get("traps", {})
	for k in ot:
		var i := int(k)
		if i < 0 or i >= traps.size():
			continue
		var o: Dictionary = ot[k]
		var c: Dictionary = traps[i]
		if o.has("name"):
			c["name"] = str(o["name"]).left(30)
		for fk in o.get("fx", {}):
			if FX_LIMITS.has(fk) and c["fx"].has(fk):
				var lim := fx_limits(i, fk)
				c["fx"][fk] = float(clampi(int(o["fx"][fk]), lim.x, lim.y))
		c["text"] = fx_text(c["fx"]) if c["fx"] != base_traps[i]["fx"] else base_traps[i]["text"]
		c["cost"] = auto_cost(i)
	var ob: Dictionary = d.get("beasts", {})
	for kind in ob:
		if not beasts.has(kind):
			continue
		for bk in ob[kind]:
			if BEAST_LIMITS.has(bk):
				var lim := beast_limits(kind, bk)
				beasts[kind][bk] = float(clampi(int(ob[kind][bk]), lim.x, lim.y))

func save_overrides() -> void:
	var ot := {}
	for i in traps.size():
		var c: Dictionary = traps[i]
		var b: Dictionary = base_traps[i]
		if c["name"] != b["name"] or c["fx"] != b["fx"]:
			ot[str(i)] = {"name": c["name"], "fx": c["fx"]}
		c["text"] = fx_text(c["fx"]) if c["fx"] != b["fx"] else b["text"]
		if c["fx"] != b["fx"]:
			c["cost"] = auto_cost(i)
		else:
			c.erase("cost")
	var ob := {}
	for kind in beasts:
		var diff := {}
		for bk in BEAST_LIMITS:
			if int(beasts[kind][bk]) != int(base_beasts[kind][bk]):
				diff[bk] = int(beasts[kind][bk])
		if not diff.is_empty():
			ob[kind] = diff
	var f := FileAccess.open(OVERRIDE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"traps": ot, "beasts": ob}, "  "))

func reset_trap(i: int) -> void:
	traps[i] = base_traps[i].duplicate(true)
	save_overrides()

func reset_beast(kind: String) -> void:
	beasts[kind] = base_beasts[kind].duplicate(true)
	save_overrides()

func reset_all() -> void:
	traps = base_traps.duplicate(true)
	beasts = base_beasts.duplicate(true)
	save_overrides()

func random_trap(rng: RandomNumberGenerator) -> int:
	# Редкие попадаются реже
	while true:
		var i := rng.randi_range(0, traps.size() - 1)
		if traps[i]["type"] != "Редкая" or rng.randf() < 0.35:
			return i
	return 0
