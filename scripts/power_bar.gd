class_name PowerBarControl
extends Control

# E9 (phase 20): the live army-balance bar. A single top-center strip whose
# blue/red split moves with each side's total remaining strength (living
# soldiers' max health plus buildings' current health), with the exact
# percentages printed between them. Updates are cheap O(n) sums every 0.5
# simulated seconds from the game's _process.

const BAR_WIDTH := 340.0
const BAR_HEIGHT := 16.0

var blue_rect: ColorRect = null
var red_rect: ColorRect = null
var ratio_label: Label = null
var built := false

func setup() -> void:
	if built:return
	built = true
	custom_minimum_size = Vector2(BAR_WIDTH, BAR_HEIGHT + 18.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	blue_rect = ColorRect.new()
	blue_rect.color = Color(0.30,0.55,0.92)
	blue_rect.position = Vector2(0,0)
	blue_rect.size = Vector2(BAR_WIDTH/2.0,BAR_HEIGHT)
	blue_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(blue_rect)
	red_rect = ColorRect.new()
	red_rect.color = Color(0.88,0.36,0.30)
	red_rect.position = Vector2(BAR_WIDTH/2.0,0)
	red_rect.size = Vector2(BAR_WIDTH/2.0,BAR_HEIGHT)
	red_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(red_rect)
	ratio_label = Label.new()
	ratio_label.name = "PowerRatioLabel"
	ratio_label.position = Vector2(0,BAR_HEIGHT+2.0)
	ratio_label.add_theme_font_size_override("font_size",12)
	ratio_label.add_theme_color_override("font_color",Color(0.95,0.93,0.85))
	ratio_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ratio_label)
	update_strengths(1.0,1.0)

# Both sides enter as raw strength numbers; the bar splits proportionally.
func update_strengths(strength0:float, strength1:float) -> void:
	if not built:return
	var s0:=maxf(0.0,strength0)
	var s1:=maxf(0.0,strength1)
	var total:=s0+s1
	var fraction:float=0.5
	var percent0:int=50
	var percent1:int=50
	if total>0.0:
		fraction=s0/total
		percent0=roundi(fraction*100.0)
		percent1=100-percent0
	blue_rect.size=Vector2(BAR_WIDTH*fraction,BAR_HEIGHT)
	red_rect.position=Vector2(BAR_WIDTH*fraction,0)
	red_rect.size=Vector2(BAR_WIDTH*(1.0-fraction),BAR_HEIGHT)
	ratio_label.text="%d%%  -  %d%%"%[percent0,percent1]
