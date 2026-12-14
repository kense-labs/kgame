K ?= k
K_MACOS ?= $(K)
JAVA ?= java
TLA2TOOLS_JAR ?= tla2tools.jar
TESTS = enterprise_e2e styled_text globals_appearance styled_parity drag_drop element_actions overlay frame_callbacks state_frame keyed identity composition margins view_events browser_accessibility accessible_number aria decoration mapped_input element_input flex_box label_flow text_style opacity tab virtual_list virtual_rows scroll prepaint routed_input elements color keymap key_router animation animation_player spring spring_player pnm clipboard_image image_cache tiff bitmap webp gif jpeg image_player render_image quad box_shadow devanagari normalize equivalence mapped gvar variation cff collection cursive arabic visual_label file_drop menu clipboard cursor assets atlas clip document editor events executor fallback font grid ime inspect interaction kgpui label list path position query recycle routing semantics shaping shutdown stamp svg text touch unicode visual
MODELS = $(basename $(notdir $(wildcard verification/*.tla)))

.PHONY: test check boundaries desktop macos macos-desktop formal bench
test: check
	@mkdir -p target
	$(K) --debug tests/composition_browser.k > target/composition.html
	$(K) --debug tests/opacity_browser.k > target/opacity_browser.txt
	cmp tests/opacity_browser.txt target/opacity_browser.txt
	$(K) --debug tests/text_style_browser.k > target/text_style_browser.txt
	cmp tests/text_style_browser.txt target/text_style_browser.txt
	$(K) --debug tests/label_flow_browser.k > target/label_flow_browser.txt
	cmp tests/label_flow_browser.txt target/label_flow_browser.txt
	$(K) --debug tests/flex_box_browser.k > target/flex_box_browser.txt
	grep -Fq "48.0 41.0 90.0 42.0 48.0 41.0 90.0 42.0 34 68 102 fill " target/flex_box_browser.txt
	@set -e; for test in $(TESTS); do echo "$$test"; $(K) --debug tests/$$test.k; done
	$(K) build tests/color_roundtrip.k -o target/color-roundtrip
	target/color-roundtrip
	$(K) build --debug tests/worker.k -o target/worker
	target/worker
	$(K) build --debug tests/image_worker.k -o target/image-worker
	target/image-worker
	$(K) --debug tests/bidi.k < tests/bidi_cases.txt
	gzip -dc tests/line_cases.gz > target/line.txt
	$(K) --debug tests/line.k < target/line.txt
	gzip -dc tests/reorder_cases.txt.gz > target/reorder.txt
	$(K) build tests/reorder.k -o target/reorder
	target/reorder < target/reorder.txt
	gzip -dc tests/normalization.gz > target/normalization.txt
	$(K) build tests/normalization.k -o target/normalization
	target/normalization < target/normalization.txt
	gzip -dc tests/png_cases.gz > target/png.txt
	gzip -dc tests/png_expected.gz > target/expected.txt
	$(K) --debug tests/png.k < target/png.txt > target/actual.txt
	cmp target/expected.txt target/actual.txt
	gzip -dc tests/tiff_cases.gz > target/tiff.txt
	$(K) --debug tests/tiff_cases.k < target/tiff.txt
	gzip -dc tests/bitmap_cases.gz > target/bitmap.txt
	$(K) --debug tests/bitmap_cases.k < target/bitmap.txt
	gzip -dc tests/webp_cases.gz > target/webp_cases.txt
	$(K) --debug tests/webp_cases.k < target/webp_cases.txt
	gzip -dc tests/orientation.gz > target/orientation.txt
	$(K) --debug tests/orientation.k < target/orientation.txt
	gzip -dc tests/gif_cases.gz > target/gif.txt
	$(K) --debug tests/gif_cases.k < target/gif.txt
	gzip -dc tests/jpeg_cases.gz > target/jpeg.txt
	$(K) --debug tests/jpeg_cases.k < target/jpeg.txt
	gzip -dc tests/apng_cases.gz > target/apng.txt
	$(K) --debug tests/apng.k < target/apng.txt

check: boundaries
	$(K) format --check *.k domain application presentation infrastructure/*.k infrastructure/macos/runtime.k infrastructure/macos/sdl.k infrastructure/macos/accessibility.k infrastructure/macos/dock.k infrastructure/macos/menu.k infrastructure/macos/window_host.k infrastructure/macos/pasteboard.k infrastructure/macos/input.k infrastructure/macos/file_drop.k infrastructure/macos/visibility.k infrastructure/macos/geometry.k infrastructure/win32/runtime.k infrastructure/win32/clipboard.k infrastructure/win32/geometry.k infrastructure/win32/visibility.k infrastructure/win32/menu.k $(filter-out tests/ime_macos.k tests/file_drop_macos.k,$(wildcard tests/*.k)) examples verification

boundaries:
	$(K) --debug verification/layers.k -- *.k $$(find domain application presentation infrastructure -name '*.k' -type f)
	@set -eu; work=$$(mktemp -d); trap 'rm -rf "$$work"' EXIT; \
	  mkdir "$$work/kgpui"; \
	  cp -R domain application presentation domain.k application.k presentation.k tests "$$work/kgpui"; \
	  cd "$$work/kgpui"; \
	  probe() { entry=$$1; shift; printf 'namespace kgpui;\nimport %s;\n' "$$entry" >kgpui.k; \
	    for test in "$$@"; do $(K) check "tests/$$test.k"; done; }; \
	  probe domain.state state_frame events; \
	  probe domain.shared normalize normalization; \
	  probe domain.editing unicode editor ime reorder; \
	  probe domain.graphics color color_roundtrip pnm tiff tiff_cases bitmap bitmap_cases webp webp_cases orientation gif gif_cases jpeg jpeg_cases apng cff atlas document shaping svg; \
	  probe domain.typography devanagari equivalence fallback visual_label arabic cursive collection variation gvar mapped; \
	  probe domain.layout virtual_list scroll line grid list query; \
	  probe domain.interaction tab keymap animation spring position touch; \
	  probe domain recycle; \
	  probe application globals_appearance frame_callbacks view_events accessible_number mapped_input routed_input key_router animation_player spring_player clipboard_image image_cache image_player file_drop menu clipboard cursor executor shutdown semantics interaction routing; \
	  probe presentation styled_text styled_parity keyed identity composition margins aria decoration flex_box label_flow text_style opacity virtual_rows prepaint elements render_image quad box_shadow stamp assets font label text visual bidi inspect path

macos:
	@mkdir -p target
	$(K_MACOS) format --check macos.k macos_windows.k macos_ime.k infrastructure/macos tests/geometry_macos.k tests/visibility_macos.k tests/file_drop_macos.k tests/accessibility_macos.k tests/accessibility_gpu.k tests/window_accessibility.k tests/ime_macos.k tests/window_ime.k tests/window_menus.k tests/pasteboard.k tests/menu_macos.k tests/dock_macos.k examples/menu.k
	$(K_MACOS) --debug tests/accessibility_macos.k
	$(K_MACOS) build tests/accessibility_macos.k -o target/accessibility-macos
	target/accessibility-macos
	$(K_MACOS) --debug tests/dock_macos.k
	$(K_MACOS) build tests/dock_macos.k -o target/dock-macos
	target/dock-macos
	$(K_MACOS) --debug tests/menu_macos.k
	$(K_MACOS) build tests/menu_macos.k -o target/menu-macos
	target/menu-macos
	$(K_MACOS) --debug tests/pasteboard.k
	$(K_MACOS) build tests/pasteboard.k -o target/pasteboard
	target/pasteboard --cross-process

macos-desktop:
	@mkdir -p target
	@set -eu; work=$$(mktemp -d); trap 'rm -rf "$$work"' EXIT; \
	  if test -n "$(GFX_PACKAGE)"; then \
	    mkdir "$$work/app" "$$work/ui"; ln -s "$$PWD" "$$work/kgpui"; \
	    ln -s "$$(cd "$(GFX_PACKAGE)" && pwd)" "$$work/gfx"; cp "$$work/gfx/ui.k" "$$work/ui/"; \
	  fi; \
	  for program in tests/geometry_macos.k tests/visibility_macos.k tests/file_drop_macos.k tests/window_accessibility.k tests/accessibility_gpu.k tests/window_ime.k tests/ime_macos.k tests/pasteboard_gpu.k examples/menu.k tests/window_menus.k; do \
	    source="$$program"; output="target/$$(basename "$$program" .k)-mac"; \
	    if test -n "$(GFX_PACKAGE)"; then \
	      source="$$work/app/$$(basename "$$program")"; \
	      sed 's|from "\.\."|from "../kgpui"|; s|import gfx;|import gfx from "../gfx"; import ui from "../ui";|' "$$program" > "$$source"; \
	    fi; \
	    $(K_MACOS) build --debug "$$source" -o "$$output"; "$$output" --smoke; \
	  done

desktop:
	@mkdir -p target
	$(K) build --debug tests/clipboard_windows.k -o target/clipboard-windows
	target/clipboard-windows
	$(K) --debug tests/menu_wire.k
	$(K) --debug tests/ime_wire.k
	$(K) --debug tests/accessibility_wire.k
	$(K) --debug tests/file_wire.k
	$(K) --debug tests/geometry_wire.k
	$(K) build --debug tests/visibility_windows.k -o target/visibility-windows
	target/visibility-windows
	$(K) build --debug tests/windows.k -o target/windows
	target/windows
	$(K) build --debug examples/windows.k -o target/windows-example
	target/windows-example --smoke
	$(K) --debug tests/keymap_gpu.k
	$(K) --debug tests/view_events_gpu.k
	$(K) --debug tests/element_input_gpu.k
	$(K) --debug tests/routed_gpu.k
	$(K) --debug tests/enterprise_e2e_gpu.k
	$(K) --debug tests/styled_text_gpu.k
	$(K) --debug tests/globals_appearance_gpu.k
	$(K) --debug tests/styled_parity_gpu.k
	$(K) --debug tests/drag_drop_gpu.k
	$(K) --debug tests/element_actions_gpu.k
	$(K) --debug tests/overlay_gpu.k
	$(K) --debug tests/frame_callbacks_gpu.k
	$(K) --debug tests/keyed_gpu.k
	$(K) --debug tests/identity_gpu.k
	$(K) --debug tests/composition_gpu.k
	$(K) --debug tests/margins_gpu.k
	$(K) --debug tests/flex_box_gpu.k
	$(K) --debug tests/label_flow_gpu.k
	$(K) --debug tests/text_style_gpu.k
	$(K) --debug tests/opacity_gpu.k
	$(K) --debug tests/tab_gpu.k
	$(K) --debug tests/scroll_gpu.k
	$(K) --debug tests/input_events.k
	$(K) --debug tests/cursor_gpu.k
	$(K) --debug tests/tiff_gpu.k
	$(K) --debug tests/bitmap_gpu.k
	$(K) --debug tests/webp_gpu.k
	$(K) --debug tests/animation_gpu.k
	$(K) --debug tests/spring_gpu.k
	$(K) --debug tests/image_cache_gpu.k
	$(K) --debug tests/gif_gpu.k
	$(K) --debug tests/jpeg_gpu.k
	$(K) --debug tests/image_gpu.k
	$(K) --debug tests/color_gpu.k
	$(K) --debug tests/quad_gpu.k
	$(K) --debug tests/box_shadow_gpu.k
	$(K) --debug tests/decoration_gpu.k
	$(K) --debug tests/atlas_gpu.k
	$(K) --debug tests/visual_label_gpu.k
	$(K) --debug tests/refresh.k
	$(K) --debug examples/counter.k -- --smoke
	$(K) --debug examples/elements.k -- --smoke
	$(K) --debug examples/prepaint.k -- --smoke
	$(K) --debug examples/virtual_list.k -- --smoke

bench:
	@mkdir -p target
	$(K) build tests/bench.k -o target/bench
	target/bench

formal:
	@mkdir -p target
	@set -eu; work=$$(mktemp -d); trap 'rm -rf "$$work"' EXIT; \
	for model in $(MODELS); do \
	  echo "$$model"; \
	  $(JAVA) "-Djava.io.tmpdir=$$work" -XX:+UseParallelGC -Xmx512m -cp "$(TLA2TOOLS_JAR)" tlc2.TLC \
	    -workers 1 -metadir "$$work/$$model-states" -config "verification/$$model.cfg" "verification/$$model.tla" > "$$work/$$model.log" 2>&1 || { cp "$$work/$$model.log" target/; cat "$$work/$$model.log"; exit 1; }; \
	  cp "$$work/$$model.log" target/; \
	  grep -E "^[0-9]+ states generated, [0-9]+ distinct states found" "$$work/$$model.log"; \
	done

Z3 ?= z3
.PHONY: formal-revision
formal-revision:
	@test "$$($(Z3) verification/ImageRevision.smt2)" = unsat

.PHONY: formal-icon
formal-icon:
	@test "$$($(Z3) verification/IconChoice.smt2)" = unsat

.PHONY: formal-pnm
formal-pnm:
	@test "$$($(Z3) verification/Pnm.smt2)" = unsat

.PHONY: formal-spring
formal-spring:
	@test "$$($(Z3) verification/SpringEnergy.smt2)" = unsat

.PHONY: formal-animation
formal-animation:
	@test "$$($(Z3) verification/PhaseRatio.smt2)" = unsat
	@test "$$($(Z3) verification/StepDeadline.smt2)" = "$$(printf 'unsat\nunsat')"

.PHONY: formal-color
formal-color:
	@test "$$($(Z3) verification/Hsla.smt2)" = unsat

.PHONY: formal-scroll
formal-scroll:
	@test "$$($(Z3) verification/ScrollReveal.smt2)" = "$$(printf 'unsat\nunsat')"

.PHONY: formal-list
formal-list:
	@test "$$($(Z3) verification/ListAlignment.smt2)" = "$$(printf 'unsat\nunsat')"

.PHONY: formal-tab
formal-tab:
	@test "$$($(Z3) verification/TabDistance.smt2)" = unsat

.PHONY: formal-opacity
formal-opacity:
	@test "$$($(Z3) verification/Opacity.smt2)" = unsat

.PHONY: formal-weight
formal-weight:
	@test "$$($(Z3) verification/WeightRank.smt2)" = unsat

.PHONY: formal-label
formal-label:
	@test "$$($(Z3) verification/LabelOffset.smt2)" = unsat

.PHONY: formal-flex
formal-flex:
	@test "$$($(Z3) verification/FlexBox.smt2)" = "$$(printf 'unsat\nunsat')"

.PHONY: formal-margins
formal-margins:
	@test "$$($(Z3) verification/Margins.smt2)" = "$$(printf 'unsat\nunsat\nunsat')"

.PHONY: formal-listeners
formal-listeners:
	@test "$$($(Z3) verification/OutsideListener.smt2)" = unsat

.PHONY: formal-overlay
formal-overlay:
	@test "$$($(Z3) verification/AnchoredOverlay.smt2)" = "$$(printf 'unsat\nunsat\nunsat\nunsat')"

.PHONY: formal-drag
formal-drag:
	@test "$$($(Z3) verification/DragThreshold.smt2)" = "$$(printf 'unsat\nunsat\nunsat')"

.PHONY: formal-styled-text
formal-styled-text:
	@test "$$($(Z3) verification/StyledText.smt2)" = "$$(printf 'unsat\nunsat\nunsat')"

.PHONY: formal-win32
formal-win32:
	@test "$$($(Z3) verification/Win32Utf16.smt2)" = "$$(printf 'unsat\nunsat')"


.PHONY: browser-accessibility
browser-accessibility:
	@mkdir -p target
	$(K) build --debug tests/browser_accessibility.k -o target/ax
	$(K) build --target wasm32-wasip1 tests/browser_accessibility.k -o target/ax.wasm
	node verification/browser_accessibility.cjs target/ax target/ax.wasm

.PHONY: browser-composition
browser-composition:
	@mkdir -p target
	$(K) build --debug tests/composition_browser.k -o target/groups
	$(K) build --target wasm32-wasip1 tests/composition_browser.k -o target/groups.wasm
	node verification/browser_accessibility.cjs target/groups target/groups.wasm groups
