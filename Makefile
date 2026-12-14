K := $(shell command -v k 2>/dev/null || echo $(HOME)/.local/bin/k)

.PHONY: check build run smoke test screenshots app install clean

check:
	$(K) check main.k

build:
	mkdir -p target
	$(K) build -O2 main.k -o target/kwrok

run: build
	./target/kwrok

smoke: build
	mkdir -p target/test-home
	HOME="$(CURDIR)/target/test-home" ./target/kwrok --smoke

test:
	mkdir -p target/test-home
	$(K) build --debug tests/automation_test.k -o target/automation_test && HOME="$(CURDIR)/target/test-home" ./target/automation_test
	$(K) build --debug tests/browser_test.k -o target/browser_test && HOME="$(CURDIR)/target/test-home" ./target/browser_test
	$(K) build --debug tests/navigation_test.k -o target/navigation_test && HOME="$(CURDIR)/target/test-home" ./target/navigation_test
	$(K) build --debug tests/editor_test.k -o target/editor_test && HOME="$(CURDIR)/target/test-home" ./target/editor_test
	$(K) build --debug tests/kar_store_test.k -o target/kar_store_test && HOME="$(CURDIR)/target/test-home" ./target/kar_store_test
	$(K) build --debug tests/pty_test.k -o target/pty_test && HOME="$(CURDIR)/target/test-home" ./target/pty_test
	$(K) build --debug tests/providers_git_test.k -o target/providers_git_test && HOME="$(CURDIR)/target/test-home" ./target/providers_git_test
	$(K) build --debug tests/motion_ui_gpu_test.k -o target/motion_ui_gpu_test && HOME="$(CURDIR)/target/test-home" ./target/motion_ui_gpu_test
	$(K) build --debug tests/composer_test.k -o target/composer_test && HOME="$(CURDIR)/target/test-home" ./target/composer_test
	$(K) build --debug tests/composer_menu_test.k -o target/composer_menu_test && HOME="$(CURDIR)/target/test-home" ./target/composer_menu_test
	$(K) build --debug tests/chat_preferences_test.k -o target/chat_preferences_test && HOME="$(CURDIR)/target/test-home" ./target/chat_preferences_test
	$(K) build --debug tests/speech_test.k -o target/speech_test && HOME="$(CURDIR)/target/test-home" ./target/speech_test
	$(K) build --debug tests/voice_output_test.k -o target/voice_output_test && HOME="$(CURDIR)/target/test-home" ./target/voice_output_test
	$(K) build --debug tests/voice_test.k -o target/voice_test && HOME="$(CURDIR)/target/test-home" ./target/voice_test
	$(K) build --debug tests/composer_hints_test.k -o target/composer_hints_test && HOME="$(CURDIR)/target/test-home" ./target/composer_hints_test
	$(K) build --debug tests/turn_files_test.k -o target/turn_files_test && HOME="$(CURDIR)/target/test-home" ./target/turn_files_test
	$(K) build --debug tests/attachment_input_test.k -o target/attachment_input_test && HOME="$(CURDIR)/target/test-home" ./target/attachment_input_test
	$(K) build --debug tests/attachments_test.k -o target/attachments_test && HOME="$(CURDIR)/target/test-home" ./target/attachments_test
	$(K) build --debug tests/mentions_test.k -o target/mentions_test && HOME="$(CURDIR)/target/test-home" ./target/mentions_test
	$(K) build --debug tests/inline_files_test.k -o target/inline_files_test && HOME="$(CURDIR)/target/test-home" ./target/inline_files_test
	$(K) build --debug tests/inspector_test.k -o target/inspector_test && HOME="$(CURDIR)/target/test-home" ./target/inspector_test
	$(K) build --debug tests/window_resize_test.k -o target/window_resize_test && HOME="$(CURDIR)/target/test-home" ./target/window_resize_test
	$(K) build --debug tests/plan_payload_test.k -o target/plan_payload_test && HOME="$(CURDIR)/target/test-home" ./target/plan_payload_test
	$(K) build --debug tests/model_menu_test.k -o target/model_menu_test && HOME="$(CURDIR)/target/test-home" ./target/model_menu_test
	$(K) build --debug tests/grok_popovers_test.k -o target/grok_popovers_test && HOME="$(CURDIR)/target/test-home" ./target/grok_popovers_test
	$(K) build --debug tests/resize_input_test.k -o target/resize_input_test && HOME="$(CURDIR)/target/test-home" ./target/resize_input_test

app: build
	bash scripts/macos-kwrok-app.sh

install: app
	rm -rf /Applications/Kwork.app
	cp -R target/Kwork.app /Applications/Kwork.app
	codesign --verify --deep --strict /Applications/Kwork.app

clean:
	rm -rf target/kwrok target/ui_gpu_test target/Kwork.app
