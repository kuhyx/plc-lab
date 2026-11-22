class_name Line
extends Node2D
## The sorting line scene: the plant model, its Modbus server, and (with
## --mock) a built-in PLC. Run: godot --path sim -- [--mock] [--port=N]
## [--seed=N] [--boxes=N] [--autostart]. Keys: S start, X stop (both held),
## E e-stop toggle. --autostart holds start for the first AUTOSTART_TICKS.

const MOCK_EVERY_TICKS: int = 3  # ~50 ms scan at 60 physics ticks/s
const AUTOSTART_TICKS: int = 15

## The shared kuhy credit logo, inset from the window's bottom-right corner.
const CREDIT_SCENE: PackedScene = preload("res://addons/kuhy_credit/kuhy_credit.tscn")
const CREDIT_INSET: int = 16
## One-word hover names for the unlabelled graphics, in sensor_points() order.
## The panel buttons and lamps already have painted labels, so they get none.
const SENSOR_TIPS: PackedStringArray = ["Low-beam", "High-beam", "Diverter-beam", "Exit-beam"]
const PUSHER_TIP: String = "Pusher"
const SENSOR_SPOT: float = 20.0

var model: PlantModel
var server: ModbusServer = ModbusServer.new()
var mock: MockPlc = null
var port: int = IoMap.PORT

var _tick: int = 0
var _listen_error: Error = OK
var _autostart: bool = false


func _ready() -> void:
	setup(OS.get_cmdline_user_args())
	add_credit()
	add_tooltips()


## Puts the kuhy credit in a CanvasLayer so it stays fixed in the corner.
func add_credit() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "CreditLayer"
	add_child(layer)
	var credit: Control = CREDIT_SCENE.instantiate() as Control
	credit.name = "KuhyCredit"
	var view_width: int = ProjectSettings.get_setting("display/window/size/viewport_width", 1280)
	var view_height: int = ProjectSettings.get_setting("display/window/size/viewport_height", 720)
	var view: Vector2 = Vector2(view_width, view_height)
	var logo_size: int = credit.get("logo_size")
	var edge: int = logo_size + CREDIT_INSET
	credit.position = view - Vector2(edge, edge)
	layer.add_child(credit)


## Invisible hover spots over the photo-eyes and the pusher's stroke.
## MOUSE_FILTER_PASS lets clicks on to _unhandled_input.
func add_tooltips() -> void:
	var points: PackedVector2Array = PlantPainter.sensor_points()
	var half: Vector2 = Vector2.ONE * SENSOR_SPOT / 2.0
	for i: int in range(points.size()):
		_add_tip("TipSensor%d" % i, SENSOR_TIPS[i], Rect2(points[i] - half, half * 2.0))
	_add_tip("TipPusher", PUSHER_TIP, PlantPainter.pusher_area())


func _add_tip(node_name: String, word: String, area: Rect2) -> void:
	var spot: Control = Control.new()
	spot.name = node_name
	spot.tooltip_text = word
	spot.accessibility_name = word
	spot.mouse_filter = Control.MOUSE_FILTER_PASS
	spot.position = area.position
	spot.size = area.size
	add_child(spot)


## Builds the plant, listens, and (with --mock) starts the mock PLC.
func setup(args: PackedStringArray) -> void:
	var options: Dictionary[String, String] = parse_args(args)
	port = _int_option(options, "port", IoMap.PORT)
	model = PlantModel.new(_int_option(options, "seed", 1), _int_option(options, "boxes", 0))
	_listen_error = server.listen(port)
	if _listen_error != OK:
		push_error("cannot listen on 127.0.0.1:%d (%s)" % [port, error_string(_listen_error)])
	_autostart = options.has("autostart")
	# Without our own server, the mock would reach whichever process owns the
	# port (e.g. a second instance driving the first one's plant).
	if options.has("mock") and _listen_error == OK:
		mock = MockPlc.new()
		var err: Error = mock.connect_to("127.0.0.1", port)
		if err != OK:
			push_error("mock PLC cannot connect: %s" % error_string(err))


func _exit_tree() -> void:
	server.stop()
	print(
		(
			"sorting line: spawned %d, exits %s, missorted %d, jammed %d, on belts %d, requests %d"
			% [
				model.spawned,
				model.exits,
				model.missorted(),
				model.jammed(),
				model.boxes.size(),
				server.requests
			]
		)
	)


func _physics_process(delta: float) -> void:
	_tick += 1
	if _autostart and _tick <= AUTOSTART_TICKS:
		model.start_pressed = _tick < AUTOSTART_TICKS
	server.poll(delta)
	if mock != null and _tick % MOCK_EVERY_TICKS == 0:
		mock.cycle(server.poll)
	model.apply_coils(server.coils, server.is_online())
	model.step(delta)
	server.inputs = model.inputs()
	queue_redraw()


func _draw() -> void:
	PlantPainter.draw(self, model, status_text())


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and not key.echo:
		match key.physical_keycode:
			KEY_S:
				model.start_pressed = key.pressed
			KEY_X:
				model.stop_pressed = key.pressed
			KEY_E:
				if key.pressed:
					model.estop_latched = not model.estop_latched
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		_click(click.position, click.pressed)


func status_text() -> String:
	if _listen_error != OK:
		return (
			"cannot listen on 127.0.0.1:%d: %s; mock PLC not started"
			% [port, error_string(_listen_error)]
		)
	if server.is_online():
		return (
			"PLC online (%s) on 127.0.0.1:%d" % ["mock" if mock != null else "Modbus master", port]
		)
	return "PLC offline: every actuator off; waiting for a Modbus master on 127.0.0.1:%d" % port


## `--mock --port=1502` -> {"mock": "", "port": "1502"}.
static func parse_args(args: PackedStringArray) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for arg: String in args:
		if not arg.begins_with("--"):
			continue
		var parts: PackedStringArray = arg.substr(2).split("=", true, 1)
		out[parts[0]] = parts[1] if parts.size() > 1 else ""
	return out


static func _int_option(options: Dictionary[String, String], key: String, fallback: int) -> int:
	return options[key].to_int() if options.has(key) else fallback


func _click(at: Vector2, pressed: bool) -> void:
	if at.distance_to(PlantPainter.START_AT) <= PlantPainter.BUTTON_R:
		model.start_pressed = pressed
	elif at.distance_to(PlantPainter.STOP_AT) <= PlantPainter.BUTTON_R:
		model.stop_pressed = pressed
	elif pressed and at.distance_to(PlantPainter.ESTOP_AT) <= PlantPainter.BUTTON_R:
		model.estop_latched = not model.estop_latched
	else:
		model.start_pressed = false
		model.stop_pressed = false
