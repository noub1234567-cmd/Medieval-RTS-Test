extends Node2D

var area_center:=Vector2.ZERO
var area_radius:=220.0
var area_visible:=false


func show_area(center:Vector2,radius:float)->void:
	area_center=center
	area_radius=radius
	area_visible=true
	queue_redraw()


func clear_area()->void:
	area_visible=false
	queue_redraw()


func _draw()->void:
	if not area_visible:return
	draw_circle(area_center,area_radius,Color(1.0,0.35,0.12,0.10))
	draw_arc(area_center,area_radius,0.0,TAU,96,Color(1.0,0.45,0.18,0.95),3.0,true)
	draw_circle(area_center,5.0,Color(1.0,0.9,0.35,1.0))
