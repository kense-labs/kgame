K := $(shell command -v k 2>/dev/null || echo $(HOME)/.local/bin/k)
TESTS := $(patsubst tests/%.k,%,$(wildcard tests/*_test.k))
AGENT_DESKTOP ?= $(shell command -v agent-desktop 2>/dev/null || echo $(CURDIR)/target/photo/agent/agent-desktop)
TEST_ENV = env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u OPENROUTER_API_KEY -u DEEPSEEK_API_KEY -u GEMINI_API_KEY -u KAR_CHAT_DIR

.PHONY: check build run smoke test $(TESTS) desktop-test screenshots app install clean

check:
	$(K) check main.k

build:
	mkdir -p target
	$(K) build -O2 main.k -o target/kwrok

run: build
	./target/kwrok

smoke: build
	mkdir -p target/test-home/smoke
	$(TEST_ENV) HOME="$(CURDIR)/target/test-home/smoke" ./target/kwrok --smoke

test: $(TESTS)
	@echo "PASS $(words $(TESTS)) pure K suites"

$(TESTS): %: tests/%.k
	mkdir -p "target/test-home/$@"
	$(K) build --debug "$<" -o "target/$@"
	$(TEST_ENV) HOME="$(CURDIR)/target/test-home/$@" ./target/$@

desktop-test: build
	bash scripts/macos-kwrok-app.sh --review
	$(K) build --debug tests/desktop_visual.k -o target/desktop_visual
	$(TEST_ENV) ./target/desktop_visual --suite "$(AGENT_DESKTOP)" "$(CURDIR)/target" $(SCENARIO)

app: build
	bash scripts/macos-kwrok-app.sh

install: app
	rm -rf /Applications/Kwork.app
	cp -R target/Kwork.app /Applications/Kwork.app
	codesign --verify --deep --strict /Applications/Kwork.app

clean:
	rm -rf target/kwrok target/ui_gpu_test target/Kwork.app
