extends RefCounted
## Helpers for visual tests: save a screenshot of the main viewport.
## Headless runs draw nothing (frame_post_draw never fires), so they skip the shot instead of
## waiting for ever; the rest of the test still runs.
static func save(node: Node, path: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("SHOT skipped (headless) ", path)
		return
	await RenderingServer.frame_post_draw
	var img := node.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SHOT ", path)
