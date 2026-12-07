extends RefCounted
# Market exchange window UI + logic extracted from game.gd. Owns no state;
# all widgets and resources live on `game` exactly as before.
var game:Node2D

func open_market_window()->void:
	if game.market_window_open:return
	game.market_window_open=true
	game.market_panel=PanelContainer.new()
	game.market_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	game.market_panel.position=Vector2(-210,-175)
	game.market_panel.size=Vector2(420,350)
	game.market_panel.custom_minimum_size=Vector2(420,350)
	game.market_panel.z_index=200
	game.market_panel.add_theme_stylebox_override("panel",game.make_panel_style())
	game.hud.add_child(game.market_panel)
	var v=VBoxContainer.new()
	v.add_theme_constant_override("separation",8)
	game.market_panel.add_child(v)
	var title=Label.new()
	var market_level=game.selected_building.building_upgrade_level if is_instance_valid(game.selected_building) else 1
	title.text="MARKET — LEVEL %d" % market_level
	title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var market_info=Label.new()
	market_info.text="Level 2 bonus: +20% when buying Gold or Stone." if market_level>=2 else "Standard exchange rates."
	market_info.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(market_info)
	var sell_row=HBoxContainer.new()
	v.add_child(sell_row)
	var sell_label=Label.new()
	sell_label.text="Sell:"
	sell_row.add_child(sell_label)
	game.market_sell_option=OptionButton.new()
	for resource in ["food","wood","stone","gold"]:
		game.market_sell_option.add_item(resource.capitalize())
	sell_row.add_child(game.market_sell_option)
	var buy_row=HBoxContainer.new()
	v.add_child(buy_row)
	var buy_label=Label.new()
	buy_label.text="Buy:"
	buy_row.add_child(buy_label)
	game.market_buy_option=OptionButton.new()
	for resource in ["food","wood","stone","gold"]:
		game.market_buy_option.add_item(resource.capitalize())
	game.market_buy_option.select(1)
	buy_row.add_child(game.market_buy_option)
	var amount_row=HBoxContainer.new()
	v.add_child(amount_row)
	var amount_label=Label.new()
	amount_label.text="Amount to sell (min 10):"
	amount_row.add_child(amount_label)
	game.market_amount_spin=SpinBox.new()
	game.market_amount_spin.min_value=10
	game.market_amount_spin.max_value=max(10,game.resources["food"])
	game.market_amount_spin.value=10
	game.market_amount_spin.step=1
	game.market_amount_spin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	amount_row.add_child(game.market_amount_spin)
	var subtract_10_button=Button.new()
	subtract_10_button.text="-10"
	subtract_10_button.pressed.connect(func(): adjust_market_amount(-10))
	amount_row.add_child(subtract_10_button)
	var add_10_button=Button.new()
	add_10_button.text="+10"
	add_10_button.pressed.connect(func(): adjust_market_amount(10))
	amount_row.add_child(add_10_button)
	var subtract_100_button=Button.new()
	subtract_100_button.text="-100"
	subtract_100_button.pressed.connect(func(): adjust_market_amount(-100))
	amount_row.add_child(subtract_100_button)
	var add_100_button=Button.new()
	add_100_button.text="+100"
	add_100_button.pressed.connect(func(): adjust_market_amount(100))
	amount_row.add_child(add_100_button)
	game.market_preview_label=Label.new()
	game.market_preview_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(game.market_preview_label)
	var market_upgrade_button=Button.new()
	market_upgrade_button.text="Upgrade Market (L2) — 120W 80G 60S"
	market_upgrade_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	market_upgrade_button.visible=market_level<2 and is_instance_valid(game.selected_building) and game.selected_building.is_complete and not game.selected_building.is_upgrading and game.find_town_center_level()>=2
	market_upgrade_button.pressed.connect(upgrade_market_from_window)
	v.add_child(market_upgrade_button)
	var action_row=HBoxContainer.new()
	v.add_child(action_row)
	var exchange_button=Button.new()
	exchange_button.text="Exchange"
	exchange_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	exchange_button.pressed.connect(execute_market_exchange)
	action_row.add_child(exchange_button)
	var close_button=Button.new()
	close_button.text="Close"
	close_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	close_button.pressed.connect(close_market_window)
	action_row.add_child(close_button)
	game.market_sell_option.item_selected.connect(update_market_preview)
	game.market_buy_option.item_selected.connect(update_market_preview)
	game.market_amount_spin.value_changed.connect(update_market_preview)
	update_market_preview(0)

func upgrade_market_from_window()->void:
	close_market_window()
	game.upgrade_selected_building()

func close_market_window()->void:
	game.market_window_open=false
	if is_instance_valid(game.market_panel):
		game.market_panel.queue_free()
	game.market_panel=null

func market_resource_name(index:int)->String:
	return ["food","wood","stone","gold"][index]

func adjust_market_amount(delta:int)->void:
	if not is_instance_valid(game.market_amount_spin):return
	var sell_type=market_resource_name(game.market_sell_option.selected)
	game.market_amount_spin.max_value=max(10,int(game.resources[sell_type]))
	game.market_amount_spin.value=clamp(game.market_amount_spin.value+delta,10,game.market_amount_spin.max_value)
	update_market_preview(0)

func market_received_amount(sell_type:String,buy_type:String,amount:int)->int:
	var received=float(amount)*game.MARKET_PRICES[sell_type]/game.MARKET_PRICES[buy_type]
	if is_instance_valid(game.selected_building) and game.selected_building.building_type=="Market" and game.selected_building.building_upgrade_level>=2 and buy_type in ["gold","stone"]:
		received*=1.2
	return int(floor(received))

func update_market_preview(_value:float)->void:
	if not is_instance_valid(game.market_preview_label):return
	var sell_type=market_resource_name(game.market_sell_option.selected)
	var buy_type=market_resource_name(game.market_buy_option.selected)
	var amount=int(game.market_amount_spin.value)
	if sell_type==buy_type:
		game.market_preview_label.text="Choose two different game.resources."
		return
	var received=market_received_amount(sell_type,buy_type,amount)
	game.market_preview_label.text="You receive: %d %s\nOwned: %d %s" % [received,buy_type.capitalize(),game.resources[sell_type],sell_type.capitalize()]
	game.market_amount_spin.max_value=max(10,int(game.resources[sell_type]))

func execute_market_exchange()->void:
	var sell_type=market_resource_name(game.market_sell_option.selected)
	var buy_type=market_resource_name(game.market_buy_option.selected)
	var amount=int(game.market_amount_spin.value)
	if sell_type==buy_type:
		game.market_preview_label.text="Choose two different game.resources."
		return
	if amount<game.MARKET_MIN_AMOUNT:
		game.market_preview_label.text="Minimum sale is 10 game.units."
		return
	if amount>int(game.resources.get(sell_type,0)):
		game.market_preview_label.text="Not enough %s." % sell_type.capitalize()
		return
	var received=market_received_amount(sell_type,buy_type,amount)
	if received<1:
		game.market_preview_label.text="Exchange amount is too small."
		return
	var total=int(game.resources.food)+int(game.resources.wood)+int(game.resources.gold)+int(game.resources.stone)
	if total-amount+received>game.storage_capacity:
		game.market_preview_label.text="Storage limit would be exceeded."
		return
	game.resources[sell_type]-=amount
	game.resources[buy_type]+=received
	game.update_status()
	update_market_preview(0)
	game.market_preview_label.text="Exchange successful: %d %s for %d %s." % [amount,sell_type.capitalize(),received,buy_type.capitalize()]
