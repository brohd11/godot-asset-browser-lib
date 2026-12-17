extends SceneTree

const SUITES = [
	preload("res://addons/_lib/asset_browser/_export_ignore/test/browser_test.gd"),
	preload("res://addons/_lib/asset_browser/_export_ignore/test/collections_test.gd"),
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var failed = false
	for suite in SUITES:
		var report: Dictionary = await suite.run_tests()
		for line in report.get("output", []):
			print(line)
		failed = failed or not report.get("completed", false) or report.get("result", 1) != 0
	quit(1 if failed else 0)
