extends "res://tests/GameplayTestBase.gd"

# Real input events (finger, mouse, gamepad) pushed through the viewport, as on a Steam Deck

const START = Vector2(285, 600)


func _game(experienced: bool = true) -> Node:
	var deck = {PHASES[0]: [_make_card("A", PHASES[0]), _make_card("B", PHASES[0])]}
	var main = await _make_main({"has_reached_phase_5": experienced}, deck)
	watch_signals(main.card_deck)
	return main


func _send(event: InputEvent) -> void:
	get_viewport().push_input(event, true)


func _touch(pos: Vector2, pressed: bool, index: int = 0, canceled: bool = false) -> void:
	var event = InputEventScreenTouch.new()
	event.index = index
	event.position = pos
	event.pressed = pressed
	event.canceled = canceled
	_send(event)


func _drag(pos: Vector2, index: int = 0) -> void:
	var event = InputEventScreenDrag.new()
	event.index = index
	event.position = pos
	_send(event)


func _finger_swipe(dx: float) -> void:
	_touch(START, true)
	_drag(START + Vector2(dx, 0))
	_touch(START + Vector2(dx, 0), false)


func _gamepad_a() -> void:
	var event = InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_A
	event.pressed = true
	_send(event)
	await wait_frames(2)


func _assert_choices(main: Node, count: int) -> void:
	await wait_seconds(0.8)  # burn animation before choice_made
	assert_signal_emit_count(main.card_deck, "choice_made", count)


func test_D01_swipe_doigt_droite():
	var main = await _game()
	_finger_swipe(80)
	await _assert_choices(main, 1)
	assert_signal_emitted_with_parameters(main.card_deck, "choice_made", ["B"])


func test_D02_swipe_doigt_gauche():
	var main = await _game()
	_finger_swipe(-80)
	await _assert_choices(main, 1)
	assert_signal_emitted_with_parameters(main.card_deck, "choice_made", ["A"])


func test_D03_petit_geste_ignore():
	var main = await _game()
	_finger_swipe(10)
	await _assert_choices(main, 0)


func test_D04_deuxieme_doigt_ignore():
	var main = await _game()
	_touch(START, true, 0)
	_touch(START, true, 1)
	_drag(START + Vector2(80, 0), 1)
	_touch(START + Vector2(80, 0), false, 1)
	await _assert_choices(main, 0)


func test_D05_toucher_annule():
	var main = await _game()
	_touch(START, true)
	_drag(START + Vector2(80, 0))
	_touch(START + Vector2(80, 0), false, 0, true)
	await _assert_choices(main, 0)


func test_D06_double_swipe_rapide_un_seul_choix():
	var main = await _game()
	_finger_swipe(80)
	_finger_swipe(80)
	await _assert_choices(main, 1)


func test_D07_souris_emulee_ignoree():
	var main = await _game()
	var event = InputEventMouseButton.new()
	event.device = InputEvent.DEVICE_ID_EMULATION
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = START
	event.pressed = true
	_send(event)
	assert_false(main.card_deck.dragging)


func test_D08_souris_toujours_fonctionnelle():
	var main = await _game()
	var press = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = START
	press.pressed = true
	_send(press)
	var motion = InputEventMouseMotion.new()
	motion.position = START + Vector2(80, 0)
	_send(motion)
	var release = press.duplicate()
	release.position = motion.position
	release.pressed = false
	_send(release)
	await _assert_choices(main, 1)


func test_D09_pas_de_swipe_derriere_le_tuto():
	var main = await _game(false)
	_finger_swipe(80)
	await _assert_choices(main, 0)


func test_D10_manette_passe_le_tuto():
	var main = await _game(false)
	for i in 3:
		await _gamepad_a()
	assert_false(main.get_node("help_3").visible)
	assert_false(main.card_deck.tutorial_locked)
	_finger_swipe(80)
	await _assert_choices(main, 1)


func test_D11_manette_ferme_la_carte_de_message():
	var deck = {PHASES[0]: [_make_card("A", PHASES[0])], PHASES[1]: [_make_card("B", PHASES[1])]}
	var main = await _make_main({"has_reached_phase_5": true}, deck)
	await _swipe(main, "A")
	assert_true(main.card_deck.is_message_displayed())
	await _gamepad_a()
	assert_false(main.card_deck.is_message_displayed())
	await wait_seconds(1.0)


func test_D12_swipe_en_mode_portrait_steam_deck():
	var window = get_window()
	var saved = [window.content_scale_size, window.content_scale_mode, window.content_scale_aspect]
	var main = await _game()
	main._apply_portrait_layout(90)
	# The player's "right" is the bottom of the landscape screen
	var start = Vector2(1080 - START.y, START.x)
	_touch(start, true)
	_drag(start + Vector2(0, 80))
	_touch(start + Vector2(0, 80), false)
	await _assert_choices(main, 1)
	assert_signal_emitted_with_parameters(main.card_deck, "choice_made", ["B"])
	window.content_scale_size = saved[0]
	window.content_scale_mode = saved[1]
	window.content_scale_aspect = saved[2]
