extends RefCounted
## Bakes the mall into WorldBake.PATH (see world_bake.gd). Windowed: the textures are drawn on the GPU.
##   make bake
func run(root: Node, args: Array):
	var path: String = args[0] if args.size() else WorldBake.PATH
	var err = await WorldBake.bake(root, path)
	print("BAKE ", "OK" if err == OK else "FAILED")
	return 0 if err == OK else 1
