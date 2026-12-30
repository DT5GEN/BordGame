extends Control
## Окошко «свой цвет»: круг цветов и ползунок темнее–светлее. Появляется поверх меню.

signal picked(color_hex: String)      # "" — вернуть обычный цвет пешки

var picker: ColorPicker
var check := Callable()      # возвращает объяснение, если цвет брать нельзя
var warn: Label

static func open(owner_node: Node, current: Color, on_pick: Callable, check_color := Callable()) -> void:
	var p = load("res://scripts/ui/look_picker.gd").new()
	p.check = check_color
	p.picked.connect(on_pick)
	owner_node.add_child(p)
	p.picker.color = current

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Style.theme
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.7)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var panel := PanelContainer.new()
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	v.add_child(Style.label("Цвет пешки", 30, Style.GOLD, Style.font_title))
	picker = ColorPicker.new()
	picker.picker_shape = ColorPicker.SHAPE_VHS_CIRCLE     # круг цветов и ползунок яркости
	picker.edit_alpha = false
	picker.presets_visible = false
	picker.sampler_visible = false
	picker.color_modes_visible = false
	picker.sliders_visible = false
	picker.hex_visible = false
	v.add_child(picker)
	warn = Style.label("", 17, Color("ff9a8a"), Style.font_bold)
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warn.custom_minimum_size.x = 360
	warn.visible = false
	v.add_child(warn)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var ok := Style.button("Готово", 24, 160)
	ok.pressed.connect(func():
		var why: String = check.call(picker.color) if check.is_valid() else ""
		if why != "":
			warn.text = why
			warn.visible = true
			return
		picked.emit(picker.color.to_html(false))
		queue_free())
	h.add_child(ok)
	var reset := Style.button("Обычный", 20, 140)
	reset.pressed.connect(func():
		picked.emit("")
		queue_free())
	h.add_child(reset)
	var cancel := Style.button("Отмена", 20, 130)
	cancel.pressed.connect(queue_free)
	h.add_child(cancel)
