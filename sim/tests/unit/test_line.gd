extends GutTest
## The main scene's wiring: a --mock instance that cannot listen must not
## drive another process's plant through the port that process owns.

const PORT: int = 15022

var other: ModbusServer


func before_each() -> void:
	other = ModbusServer.new()


func after_each() -> void:
	other.stop()


func _line(args: PackedStringArray) -> Line:
	var line: Line = autofree(Line.new())
	line.setup(args)
	return line


func test_mock_starts_when_listening() -> void:
	var line: Line = _line(PackedStringArray(["--mock", "--port=%d" % PORT]))
	assert_not_null(line.mock)
	line.server.stop()


func test_no_mock_when_port_taken() -> void:
	assert_eq(other.listen(PORT), OK)
	var line: Line = _line(PackedStringArray(["--mock", "--port=%d" % PORT]))
	assert_push_error("cannot listen")
	assert_null(line.mock, "the mock would drive the other instance's plant")
	assert_string_contains(line.status_text(), "mock PLC not started")


func test_parse_args() -> void:
	assert_eq(
		Line.parse_args(PackedStringArray(["--mock", "--port=1502", "plain"])),
		{"mock": "", "port": "1502"}
	)


func test_credit_sits_in_the_bottom_right_corner() -> void:
	var line: Line = autofree(Line.new())
	line.add_credit()
	var credit: Control = line.find_child("KuhyCredit", true, false)
	assert_not_null(credit)
	assert_eq(credit.name, &"KuhyCredit")
	assert_eq(credit.position, Vector2(1280 - 64, 720 - 64))


func _tip_at(line: Line, at: Vector2) -> String:
	for child: Node in line.get_children():
		var spot: Control = child as Control
		if spot != null and spot.get_rect().has_point(at):
			return spot.tooltip_text
	return ""


func test_sensors_and_pusher_name_themselves_on_hover() -> void:
	var line: Line = autofree(Line.new())
	line.add_tooltips()
	var points: PackedVector2Array = PlantPainter.sensor_points()
	assert_eq(points.size(), Line.SENSOR_TIPS.size())
	for i: int in range(points.size()):
		assert_eq(_tip_at(line, points[i]), Line.SENSOR_TIPS[i])
	for stroke: float in [0.0, 1.0]:
		assert_eq(_tip_at(line, PlantPainter.pusher_face(stroke).get_center()), Line.PUSHER_TIP)


func test_tooltips_are_one_new_word_and_let_clicks_through() -> void:
	var line: Line = autofree(Line.new())
	line.add_tooltips()
	var word: RegEx = RegEx.create_from_string("^[A-Za-z][A-Za-z-]{0,19}$")
	var painted: PackedStringArray = ["main belt", "side belt", "start s", "stop x", "e-stop e"]
	painted.append_array(["run", "fault"])
	assert_eq(line.get_child_count(), Line.SENSOR_TIPS.size() + 1)
	for child: Node in line.get_children():
		var spot: Control = child as Control
		assert_not_null(word.search(spot.tooltip_text), spot.tooltip_text)
		assert_false(spot.tooltip_text.to_lower() in painted, spot.tooltip_text)
		assert_eq(spot.accessibility_name, spot.tooltip_text)
		assert_eq(spot.mouse_filter, Control.MOUSE_FILTER_PASS)
