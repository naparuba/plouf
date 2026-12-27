extends Node2D

signal choice_made(direction: String)
signal choice_preview(direction: String)
signal global_message_read()

@export var max_drag_distance := 75.0
@export var max_rotation_degrees := 15.0
@export var reject_threshold := 50.0

var STACK_OFFSET = 5  # each card have a x,y = 5 offset
@onready var current_card := $CurrentCard

var dragging := false
var drag_start_pos := Vector2.ZERO
var last_preview_direction := "" # do not spam preview signal

@onready var choice_overlay = $CurrentCard/ChoiceOverlay
@onready var polygon  = $CurrentCard/ChoiceOverlay/Polygon
@onready var choice_label = $CurrentCard/ChoiceOverlay/Label

@onready var sprite_2d : Sprite2D = $CurrentCard/Sprite2D


var current_character_texture = null
var current_background_texture = null
var current_choice_a_txt = ''
var current_choice_b_txt = ''

var are_interaction_enabled = false
# Set by main while the tutorial is on screen: the card must not move behind it
var tutorial_locked := false
# Finger currently dragging the card (-1: none). Other fingers are ignored.
var active_touch_index := -1
# Stick directions seen by the player, changed when the Deck is held upright
var stick_left := "ui_left"
var stick_right := "ui_right"

# Border for cards
var border_color_huge_impact_color = Color("#8c5bf1")  # dark purple

# Joystick part
var joystick_drag_x := 0.0
var joystick_direction := 0
var joystick_drag_speed := 200.0
var joystick_released := true

func _ready() -> void:
	# Overlay
	choice_overlay.visible = false
	choice_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	choice_overlay.anchor_left = 0.0
	choice_overlay.anchor_top = 0.0
	choice_overlay.anchor_right = 1.0
	choice_overlay.anchor_bottom = 0.0
	choice_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice_overlay.size_flags_vertical = Control.SIZE_FILL
	choice_overlay.custom_minimum_size = Vector2(0, 50)  # Hauteur du bandeau
	
	# Label for text A/B
	choice_label.text = ""
	choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	choice_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	choice_label.anchor_left = 0.0
	choice_label.anchor_top = 0.0
	choice_label.anchor_right = 1.0
	choice_label.anchor_bottom = 1.0
	choice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	choice_label.autowrap_mode = TextServer.AUTOWRAP_OFF

	# Give myself to rush so to can callback myself
	$Rush.set_parent(self)
	
	$GlobalMessages.visible = false
	

func set_stick_rotation(degrees: int) -> void:
	stick_left = "ui_up" if degrees == 90 else "ui_down"
	stick_right = "ui_down" if degrees == 90 else "ui_up"


func _can_interact() -> bool:
	return are_interaction_enabled and not tutorial_locked


func _input(event):
	if not _can_interact():
		return

	# Finger (Steam Deck touchscreen, phones)
	if event is InputEventScreenTouch:
		if event.pressed:
			if active_touch_index == -1 and not dragging:
				active_touch_index = event.index
				_start_drag(_to_canvas(event.position))
		elif event.index == active_touch_index:
			active_touch_index = -1
			if event.canceled:
				_cancel_drag()
			else:
				_update_drag(_to_canvas(event.position))
				_end_drag()
	elif event is InputEventScreenDrag:
		if event.index == active_touch_index:
			_update_drag(_to_canvas(event.position))
	# Real mouse. Mouse events emulated from touch are skipped: the finger is handled above
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_start_drag(_to_canvas(event.position))
			elif dragging:
				_end_drag()
	elif event is InputEventMouseMotion and dragging and event.device != InputEvent.DEVICE_ID_EMULATION:
		_update_drag(_to_canvas(event.position))

	# Validate the card if X or A (and the card is swipe enought)
	elif event is InputEventJoypadButton:
		if event.pressed and (event.button_index == JOY_BUTTON_A or event.button_index == JOY_BUTTON_X):
			print('BUTTON A IS PRESSED')
			_handle_release()


func _to_canvas(screen_position: Vector2) -> Vector2:
	return get_canvas_transform().affine_inverse() * screen_position


func _start_drag(pos: Vector2) -> void:
	dragging = true
	drag_start_pos = pos


func _update_drag(pos: Vector2) -> void:
	var delta_x = clamp(pos.x - drag_start_pos.x, -max_drag_distance, max_drag_distance)

	# We are moving faster than the real move, like in the origina title
	delta_x *= 2

	current_card.position.x = delta_x
	current_card.rotation_degrees = (delta_x / max_drag_distance) * max_rotation_degrees

	_update_choice_overlay(delta_x)
	_handle_drag_preview(delta_x)


func _end_drag() -> void:
	dragging = false
	_handle_release()


# The system took the touch away (notification, Steam overlay...): no choice is made
func _cancel_drag() -> void:
	dragging = false
	_handle_drag_preview(0.0)
	choice_overlay.visible = false
	reset_card()


# joystick management
func _process(delta):  
	if not _can_interact():
		return

	var axis_x = Input.get_action_strength(stick_right) - Input.get_action_strength(stick_left)

	# Stick analogique ou touches directionnelles
	if abs(axis_x) > 0.1:
		print('STICK >0.1')
		joystick_direction = sign(axis_x)
		joystick_drag_x += joystick_direction * joystick_drag_speed * delta
		joystick_drag_x = clamp(joystick_drag_x, -max_drag_distance, max_drag_distance)

		current_card.position.x = joystick_drag_x * 2  # *2 comme avec la souris
		current_card.rotation_degrees = (joystick_drag_x / max_drag_distance) * max_rotation_degrees

		_update_choice_overlay(joystick_drag_x)
		_handle_drag_preview(joystick_drag_x)

		if Input.is_action_just_pressed("ui_accept"):
			self._handle_joystick_release()

		joystick_released = false
	else:
		# Si on relâche le stick (ou ne touche rien)
		if not joystick_released and Input.is_action_just_pressed("ui_accept"):
			_handle_joystick_release()
		elif not dragging:  # si on n’est pas en train de drag à la souris
			# revient progressivement au centre
			joystick_drag_x = lerp(joystick_drag_x, 0.0, delta * 8)
			current_card.position.x = joystick_drag_x * 2
			current_card.rotation_degrees = (joystick_drag_x / max_drag_distance) * max_rotation_degrees
			_update_choice_overlay(joystick_drag_x)

		joystick_released = true


func _handle_joystick_release():
	if abs(joystick_drag_x) > reject_threshold:
		var direction = "B" if joystick_drag_x > 0 else "A"
		on_choice(direction)
	else:
		reset_card()
	choice_overlay.visible = false
	joystick_drag_x = 0.0


func _clear_deck():
	for child in $Deck.get_children():
		$Deck.remove_child(child)
		child.queue_free()


func _get_final_stack_position(i: int, count: int) -> Vector2:
	return Vector2(-(count - i - 1) * STACK_OFFSET, (count - i - 1) * STACK_OFFSET)


func _create_card_sprite(i: int, count: int, huge_impact_card_index: int, start_pos: Vector2) -> Sprite2D:
	var tex = preload("res://images/FADED.png")
	var shader = preload("res://shaders/card_in_deck.gdshader")
	var script := preload("res://one_card_deck.gd")

	var sprite = Sprite2D.new()
	sprite.texture = tex
	sprite.set_script(script)
	sprite.set_parent(self)
	sprite.position = start_pos
	sprite.scale = Vector2(0.2, 0.2)

	var mat = ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("corner_radius_px", 20)
	mat.set_shader_parameter("border_thickness", 2.0)

	if (count - i - 1) == huge_impact_card_index:
		mat.set_shader_parameter("border_color", border_color_huge_impact_color)

	sprite.material = mat
	return sprite


func stack_cards(count: int, huge_impact_card_index: int) -> Tween:
	print('CARD_DECK:: stack_cards %d with huge impact index: %d' % [count, huge_impact_card_index])
	self.disable_interaction()

	_clear_deck()
	SoundManager.play_sound('stack_cards')

	var tween = create_tween()
	var off_screen_position = Vector2(-500, 200)

	for i in count:
		var sprite = _create_card_sprite(i, count, huge_impact_card_index, off_screen_position)
		$Deck.add_child(sprite)

		var final_position = _get_final_stack_position(i, count)
		var move_duration_ratio = float(count) / (i + 1)

		tween.parallel().tween_property(sprite, 'position', final_position, 0.5 / move_duration_ratio)
		tween.parallel().tween_property(sprite, 'scale', Vector2(1.0, 1.0), 0.5 / move_duration_ratio)

	return tween

	
func __get_top_deck_card():
	var deck = $Deck
	var card = null
	# First clean Deck object to be sure it's void
	for c in deck.get_children():
		card = c
	return card
	
func _flip_top_deck_card():
	print('DECK:: _flip_top_deck_card')
	var deck = $Deck
	var card = self.__get_top_deck_card()
	
	if card:
		card.flip_card(current_character_texture, current_background_texture)
		SoundManager.play_sound('card_flip')
	
# the top deck card is flip, we can display the interactive one, and drop the top desk card
func flip_top_deck_card_done():  
	print('CARD_DECK:: flip_top_deck_card_done ')
	
	current_card.visible = true
	
	# drop the top card: the last one
	var card = __get_top_deck_card()
	if card:
		card.queue_free()
	
	# We are done with the flip, we can reenable interaction
	self.enable_interaction()
	
	
# At startup, during the tuto, we are disabling the interaction so the user don't skip tuto without reading
func enable_interaction():
	print('CARD_DECK:: enable_interaction ')
	self.are_interaction_enabled = true
	

func disable_interaction():
	print('CARD_DECK:: disable_interaction ')
	self.are_interaction_enabled = false
	dragging = false
	active_touch_index = -1


func _update_overlay_size():
	var sprite: Sprite2D = current_card.get_node("Sprite2D")
	if not sprite.texture:
		return
	
	var size = sprite.texture.get_size() * sprite.scale  # Taille après scaling
	var width = size.x
	var height = 50.0  # Hauteur du bandeau
	
	choice_overlay.position = Vector2(-width/2, -size.y/2)  # Coller en haut du sprite

	# Générer les points du trapèze de base (rectangle au départ)
	var points = [
		Vector2(0, 0),          # Haut gauche
		Vector2(width, 0),      # Haut droite
		Vector2(width, height), # Bas droite
		Vector2(0, height)      # Bas gauche
	]
	
	polygon.polygon = points
	polygon.color = Color(0, 0, 0, 0.8)  # Noir semi-transparent

	choice_label.position = Vector2(0, 0)
	choice_label.size = Vector2(width, height)

func _update_choice_overlay(delta_x: float) -> void:
	var threshold_show = 20.0  # Début d'apparition

	if abs(delta_x) <= threshold_show:
		choice_overlay.visible = false
		return

	choice_overlay.visible = true
	choice_label.text = current_choice_b_txt if delta_x > 0 else current_choice_a_txt
	
	# Alpha is max at the middle of the max drag so it can be read early but still with a progressive look
	var alpha = clamp(2 * abs(delta_x) / max_drag_distance, 0.0, 1.0)
	choice_overlay.modulate.a = alpha
	
	# Let the label be horizontal
	choice_label.rotation_degrees = -current_card.rotation_degrees

	# Déformer le bas du polygone pour rester horizontal
	var sprite: Sprite2D = current_card.get_node("Sprite2D")
	var size = Vector2(100, 100)
	if sprite.texture:
		size = sprite.texture.get_size() * sprite.scale
	var width = size.x
	var height = 50.0
	
	var rotation_rad = deg_to_rad(current_card.rotation_degrees)
	var offset = tan(rotation_rad) * width
	var points = []
	if delta_x > 0:  # B => right
		# Points mis à jour
		points = [
			Vector2(0, 10),                # Haut gauche, rounded
			Vector2(10, 0),
			
			Vector2(width-10, 0),            # Haut droite rounded
			Vector2(width, 10),          
			
			Vector2(width , height), # Bas droite décalé
			Vector2(0, height + offset)         # Bas gauche décalé
		]
		
		# Update label on the good place
		choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice_label.position = Vector2(0, offset)  # En haut à droite
		choice_label.size = Vector2(width-10, height-20)
		
	else: # A => left
		points = [
			Vector2(0, 10),                # Haut gauche rounded
			Vector2(10, 0),
			
			Vector2(width-10, 0),            # Haut droite
			Vector2(width, 10),
			
			Vector2(width , height - offset), # Bas droite décalé
			Vector2(0, height)         # Bas gauche décalé
		]
		choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		choice_label.position = Vector2(10, 0)  # En haut à gauche
		choice_label.size = Vector2(width-20, height - 20)  #TODO: BUG HERE, do not offset?
	
	polygon.polygon = points


func _handle_drag_preview(delta_x: float) -> void:
	var new_direction = ""
	if abs(delta_x) > reject_threshold * 0.5: # 🔥 Seuil pour commencer à preview
		new_direction = "B" if delta_x > 0 else "A"

	if new_direction != last_preview_direction:
		last_preview_direction = new_direction
		if new_direction != "":
			emit_signal("choice_preview", new_direction)
		else:
			emit_signal("choice_preview", "none") # 🔥 aucun choix clair (optionnel)

func _handle_release():
	print('CARD_DECK:: _handle_release ')
	var delta_x = current_card.position.x
	_handle_drag_preview(0.0)  # finger is gone: hide the preview
	if abs(delta_x) > reject_threshold:
		var direction = "B" if delta_x > 0 else "A"
		on_choice(direction)
	else:
		reset_card()
	choice_overlay.visible = false


func reset_card():
	var tween = create_tween()
	# Parallel: both tween are in the same time
	tween.parallel().tween_property(current_card, "position", Vector2.ZERO, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(current_card, "rotation_degrees", 0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func on_choice(direction: String):
	print('CARD_DECK:: on_choice '+ direction)
	# One choice by card: ignore any input during the burn animation
	disable_interaction()
		# Calculer la direction à partir de la position de la carte
	var target_x = current_card.position.x
	var target_y = 600  # Ajouter un mouvement vers le bas pour donner l'effet de chute
	var rotation_angle = 120  # La carte tournera de 60 degrés
	
	# Based on direction, we must rotate in a oposite way
	if direction == "A":
		rotation_angle *= -1

	# Créer une référence au shader
	var sprite: Sprite2D = current_card.get_node("Sprite2D")
	var shader_material = sprite.material as ShaderMaterial


	# Créer un tween pour animer la carte
	var tween = create_tween()
	
	# Burning effect, stop at the middle, but quickly
	tween.parallel().tween_property(sprite_2d.material, 'shader_parameter/radius', 1.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	# To the bottom and rotating, like a droping card
	tween.parallel().tween_property(current_card, "position", Vector2(target_x, target_y), 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(current_card, "rotation_degrees", rotation_angle, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	
	# Callback pour signaler que le choix a été effectué
	tween.tween_callback(Callable(self, "_emit_choice").bind(direction))
	

func _emit_choice(direction):
	print('CARD_DECK:: choice_made '+ direction)
	emit_signal("choice_made", direction)


func _resize_sprite_to_fit(sprite: Sprite2D) -> void:
	if not sprite.texture:
		return
	
	var max_width = 300.0
	var max_height = 300.0
	var tex_size = sprite.texture.get_size()

	var scale_factor = min(max_width / tex_size.x, max_height / tex_size.y)

	sprite.scale = Vector2(scale_factor, scale_factor)


# Main call from Main.gd
func set_card_data(character_texture: Texture2D, background_texture:Texture2D, choice_a_txt: String, choice_b_txt: String, global_message: String, is_ending_message: bool, is_huge_impact: bool):
	print('CARD_DECK:: set_card_data:: '+ choice_a_txt)
	var sprite_current := current_card.get_node("Sprite2D")
	
	# We don't want to interact or even show the card until all animations are done
	self.disable_interaction()
	
	current_card.visible = false  # will be shown when top card flip will be done
	
	if not is_ending_message:
		$CurrentCard/GlobalMessage.text = global_message
	else:
		$CurrentCard/GlobalMessage.text = ""
		$CurrentCard/EndingMessage.text = global_message
		
	if character_texture != null:
		sprite_current.texture = character_texture
	else:  # message card, don't care about sprite_texture
		sprite_current.texture = background_texture
	
	current_character_texture = character_texture
	current_background_texture = background_texture
	
	print('DECK:: Give backtexture ', background_texture)
	sprite_2d.material.set_shader_parameter('backTexture', background_texture)
	
	# Reset the burning shader
	sprite_2d.material.set_shader_parameter('radius', 0.0)
	# Make the bruning starting point random
	sprite_2d.material.set_shader_parameter('position', Vector2(randf(), randf()))
	
	# Manage huge impact => border size & color
	if is_huge_impact:
		sprite_2d.material.set_shader_parameter('border_width_px', 5.0)  # large
		sprite_2d.material.set_shader_parameter('border_color', border_color_huge_impact_color)  # dark purple as in the background
	else:
		sprite_2d.material.set_shader_parameter('border_width_px', 2.0)  # thin
		sprite_2d.material.set_shader_parameter('border_color', Color("black"))
	
	# Redimensionner les sprites
	_resize_sprite_to_fit(sprite_current)
	
	_update_overlay_size()	# Let the choice overlay be the same size

	current_card.position = Vector2.ZERO
	current_card.rotation_degrees = 0
	current_card.scale = Vector2.ONE
	current_card.modulate.a = 1.0
	
	# Update text
	current_choice_a_txt = choice_a_txt
	current_choice_b_txt = choice_b_txt
	
	print('DECK:: GLOBAL MESSAGE ',global_message)
	# Now we will:
	# 1- move all remaining card to one step higher, but NOT the top one
	# 2- that is flipping directly
	_move_up_bottom_cards()
	_flip_top_deck_card()

func _move_up_bottom_cards():
	print('DECK:: _move_up_bottom_cards')
	var deck = $Deck
	var top_card = self.__get_top_deck_card()
	var tween = null
	var nb = 0
	for c in deck.get_children():
		nb += 1
		if c == top_card:  # the top card is flipping, so avoid to touch it
			print('TOP CARD BEFORE MOVING: ', c.position)
			continue
		if tween == null:
			tween = create_tween()
		var new_pos = Vector2(c.position.x+STACK_OFFSET, c.position.y-STACK_OFFSET)
		print('DESK:: stack:: before moving ', str(nb),c.position, ' => ', new_pos)
		tween.parallel().tween_property(c, 'position', new_pos, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	#tween.connect("finished", Callable(self, "_flip_top_deck_card"))

### Impacts:
func set_grey():
	print('DECK:: set_grey')
	var tween = create_tween()
	tween.parallel().tween_property(sprite_2d.material, 'shader_parameter/grayness_strength', 1.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
			
func unset_grey():
	print('DECK:: unset_grey')
	var tween = create_tween()
	tween.parallel().tween_property(sprite_2d.material, 'shader_parameter/grayness_strength', 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)


func set_text_wobby():
	print('DECK:: set_text_wobby')
	var tween = create_tween()
	tween.parallel().tween_property(choice_label.material, 'shader_parameter/deform_strength', 0.5, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
			
func unset_text_wobby():
	print('DECK:: unset_text_wobby')
	var tween = create_tween()
	tween.parallel().tween_property(choice_label.material, 'shader_parameter/deform_strength', 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	
func set_text_raw():
	print('DECK:: set_text_raw')
	var tween = create_tween()
	tween.parallel().tween_property(choice_label.material, 'shader_parameter/pixel_size', 150, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
			
func unset_text_raw():
	print('DECK:: unset_text_raw')
	var tween = create_tween()
	tween.parallel().tween_property(choice_label.material, 'shader_parameter/pixel_size', 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	

func set_rush():
	$Rush.start()
	
func unset_rush():
	$Rush.stop()


func callback_rush_timeout():
	current_choice_a_txt = 'RUSH! Plus le temps de réfléchir!'
	current_choice_b_txt = current_choice_a_txt
	choice_label.text = current_choice_a_txt


func _hide_message_backs():
	var backs = $GlobalMessages/message_backs
	var sons = backs.get_children()
	for son in sons:
		son.visible = false


func _show_back_message(which:String, message: String):
	_hide_message_backs()  # first hide others :)
	var backs = $GlobalMessages/message_backs
	var back = backs.find_child(which)
	var label = back.find_child('label')
	label.text = message
	back.visible = true  # show the one you want


func display_message(message: String, message_type: String = "info", 
					 tex: Texture2D = null, color: Color = Color("#b0b0b0")):
	print('DECK:: display_message [%s]' % message_type)
	self.disable_interaction()

	_show_back_message(message_type, message)
	
	# Gestion du sprite si une texture est fournie
	if tex != null:
		$GlobalMessages/sprite.texture = tex
		$GlobalMessages/sprite.visible = true
	else:
		$GlobalMessages/sprite.visible = false
	
	$GlobalMessages.visible = true
	


func display_gameover_message(message:String, tex: Texture2D):
	display_message(message, "gameover", tex)
	

func display_next_phase_message(message:String):
	display_message(message, "next_phase")
	

func display_win_message(message:String, tex: Texture2D):
	display_message(message, "win", tex)
	

func is_message_displayed() -> bool:
	return $GlobalMessages.visible


func _on_global_messages_pressed() -> void:
	print('DECK:: _on_global_messages_pressed')
	$GlobalMessages.visible = false
	
	# NOTE: we are NOT enabling the interaction, will be done when card flip will be done
	
	emit_signal("global_message_read")
