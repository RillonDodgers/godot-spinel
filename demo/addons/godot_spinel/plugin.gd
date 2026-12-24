@tool
extends EditorPlugin

func _build() -> bool:
	var output := []
	var builder := ProjectSettings.globalize_path("res://").path_join("../build.sh")
	var status := OS.execute("bash", [builder], output, true)
	if status != 0:
		push_error("Spinel build failed\n" + "\n".join(output))
		return false
	return true
