# Closing Time: shortcuts. Run `make` (or `make help`) for the list.

SHELL   := /bin/bash
GODOT   ?= godot
BLENDER ?= $(shell command -v blender 2>/dev/null || echo /Applications/Blender.app/Contents/MacOS/Blender)
PORT    ?= 8765
OUT     ?= /tmp/closing-time-shots

PROJECT := godot
RUN      = $(GODOT) --path $(PROJECT)
TEST     = $(GODOT) --headless --path $(PROJECT) res://tests/runner.tscn --
SHOT     = $(GODOT) --audio-driver Dummy --path $(PROJECT) res://tests/runner.tscn --

# headless suites that `make test` runs, in order (screenshot and measuring tools: godot/tests/tools)
TESTS ?= core lion lion_face audio cage bugs bugs2 bugs3 fall puzzle_logic puzzle_ui save world_parts nav models game lockdoor hunger circle yell prologue cutscene parking weather \
         player city cpu hud settings textures world menu perf bake

LION_V2  := models/lion_v2
LION_BLEND := $(LION_V2)/lion_v2_master.blend

.DEFAULT_GOAL := help
.PHONY: help play editor web bake test test-% shots cutscene-shots lion-shots lion-model lion-anim lion-export lion models clean-shots

help: ## show this list
	@grep -E '^[a-zA-Z_%-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*## "}{printf "  make %-14s %s\n", $$1, $$2}'

play: ## play the game (Godot)
	$(RUN)

editor: ## open the Godot editor
	$(GODOT) -e --path $(PROJECT)

bake: ## build the mall once and save it (godot/baked/mall.scn): the game then loads it in ~0.9 s instead of building it in ~4 s. Run after changing the world scripts or models (the game builds it while the bake is stale)
	$(SHOT) res://tests/tools/bake_world.gd

web: ## serve the browser version at http://localhost:8765 (PORT=... to change)
	@echo "open http://localhost:$(PORT)"
	python3 -m http.server $(PORT)

test: ## run the headless test suites (TESTS="lion cage" to pick)
	@fail=""; for t in $(TESTS); do \
		$(MAKE) --no-print-directory test-$$t || fail="$$fail $$t"; \
	done; \
	if [ -n "$$fail" ]; then echo "FAILED:$$fail"; exit 1; else echo "all passed: $(TESTS)"; fi

# a GDScript error doesn't change Godot's exit code, so the output is scanned for one
test-%: ## run one suite, e.g. make test-lion
	@echo "== $*"
	@[ -f $(PROJECT)/tests/$*_test.gd ] || { echo "!! no such suite: $(PROJECT)/tests/$*_test.gd"; exit 1; }
	@mkdir -p $(OUT)
	@log=$$(mktemp); \
	$(TEST) res://tests/$*_test.gd $(if $(filter game,$*),$(OUT) noshots) 2>&1 | tee $$log; \
	code=$${PIPESTATUS[0]}; \
	if [ $$code -ne 0 ] || grep -qE 'SCRIPT ERROR|Parse Error|FAIL[^S]' $$log; then rm -f $$log; echo "!! $* failed"; exit 1; fi; \
	rm -f $$log

shots: ## windowed, muted screenshots of the lion poses and the cage (OUT=dir, default /tmp/closing-time-shots)
	@mkdir -p $(OUT)
	$(SHOT) res://tests/tools/lion_v2_shot.gd $(OUT)
	$(SHOT) res://tests/tools/cage_shot.gd $(OUT)
	@echo "shots in $(OUT)"

cutscene-shots: ## windowed, muted: a frame of each beat of the power-on cutscene, and the security monitor's picture
	@mkdir -p $(OUT)
	$(SHOT) res://tests/tools/cutscene_shot.gd $(OUT)
	@echo "shots in $(OUT)"

lion-shots: ## only the lion pose sheet (POSES=kill,roar to pick)
	@mkdir -p $(OUT)
	$(SHOT) res://tests/tools/lion_v2_shot.gd $(OUT) $(POSES)

lion-model: ## Blender: rebuild the lion_v2 mesh and rig from the old lion.glb
	$(BLENDER) --background --python $(LION_V2)/build/01_model.py -- $(PROJECT)/assets/lion.glb $(LION_BLEND)

lion-anim: ## Blender: rebuild the lion_v2 clips (CLIPS=roar,maul to pick)
	$(BLENDER) --background --python $(LION_V2)/build/02_anim.py -- $(LION_BLEND) - $(CLIPS)

lion-export: ## Blender: export lion_v2.glb into the Godot assets
	$(BLENDER) --background --python $(LION_V2)/build/03_export.py -- $(LION_BLEND) $(PROJECT)/assets/lion_v2.glb

lion: lion-model lion-anim lion-export ## full lion_v2 rebuild (model, clips, export)

models: ## rebuild the mannequins, helicopter and player from models/src (Blender), then re-import
	$(BLENDER) --background --python tools/models/build_models.py
	$(GODOT) --headless --path $(PROJECT) --import

clean-shots: ## delete the screenshot folder OUT
	rm -rf $(OUT)
