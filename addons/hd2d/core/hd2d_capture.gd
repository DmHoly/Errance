class_name HD2DCapture
extends Node
## Captures d'écran réelles du moteur, pilotées en ligne de commande :
##   godot --path . -- --capture=captures --shots=day:11,dusk:18.5,night:22
## Les arguments se lisent après « -- ». Sans --capture, ce nœud ne fait rien.

var _apply: Callable            ## (heure: float) -> void, fourni par la scène

func run_if_requested(apply_hour: Callable) -> void:
	var out := ""
	var shots := "day:11"
	var wait_frames := 40
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture="):
			out = a.substr(10)
		elif a.begins_with("--shots="):
			shots = a.substr(8)
		elif a.begins_with("--wait="):
			wait_frames = int(a.substr(7))
	if out == "":
		return
	_apply = apply_hour
	_capture(out, shots, wait_frames)


func _capture(out: String, shots: String, wait_frames: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out))
	for s in shots.split(","):
		var parts := s.split(":")
		_apply.call(float(parts[1]))
		for i in wait_frames:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var path := ProjectSettings.globalize_path("res://%s/%s.png" % [out, parts[0]])
		img.save_png(path)
		print("capture ", path, " ", img.get_size())
	get_tree().quit()
