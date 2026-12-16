K := $(shell command -v k 2>/dev/null || echo $(HOME)/.local/bin/k)
TESTS := $(patsubst tests/%.k,%,$(wildcard tests/*_test.k))
# Include directory mtimes so removing a source also invalidates the cache.
K_SOURCES := kgame.k k.kcl $(shell find src vendor -type d -o -name '*.k' -o -name '*.kcl' -o -name '*.build')
K_SOURCES += assets/icons/market.pngs assets/market-packages.tsv $(shell find assets/game -type f)
AGENT_DESKTOP ?= $(shell command -v agent-desktop 2>/dev/null || echo $(CURDIR)/target/photo/agent/agent-desktop)
TEST_ENV = env -u ANTHROPIC_API_KEY -u OPENAI_API_KEY -u OPENROUTER_API_KEY -u DEEPSEEK_API_KEY -u GEMINI_API_KEY \
	-u KAR_CHAT_DIR -u GROK_HOME -u GITHUB_TOKEN -u GH_TOKEN -u KGAME_GITHUB_CLIENT_ID -u LINEAR_API_KEY \
	-u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE -u GIT_COMMON_DIR -u GIT_OBJECT_DIRECTORY \
	-u GIT_ALTERNATE_OBJECT_DIRECTORIES -u GIT_CONFIG_COUNT -u GIT_CONFIG_PARAMETERS \
	GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null KGAME_MARKET_OFFLINE=1

.PHONY: check build run smoke test $(TESTS) cli-test desktop-test desktop-driver screenshots app install clean

check:
	$(K) check main.k

build:
	mkdir -p target
	$(K) build -O2 main.k -o target/kgame

run: build
	./target/kgame

# Each invocation owns a fresh profile, even if the previous run aborted.
define run_isolated
	@mkdir -p target/test-home
	@profile=$$(mktemp -d "$(CURDIR)/target/test-home/$@.XXXXXXXX") && \
		$(TEST_ENV) HOME="$$profile" CODEX_HOME="$$profile/.codex" CLAUDE_CONFIG_DIR="$$profile/.claude" $(1)
endef

smoke: build
	$(call run_isolated,./target/kgame --smoke)

test: $(TESTS)
	@echo "PASS $(words $(TESTS)) pure K suites"

# Reuse unchanged binaries only. Tests always execute. Use make -B test
# after switching compilers, changing flags or upgrading external libraries.
$(TESTS): %: target/%
	@echo "RUN $@"
	$(call run_isolated,./$<)

target/github_auth_test: tests/kstudio_fixture.k tests/project_store_fixture.k tests/project_github_fixture.k tests/project_dialog_fixture.k
target/inspector_test: tests/apps_launcher_fixture.k tests/context_usage_fixture.k
target/browser_test: $(wildcard tests/browser_*fixture.k)
target/providers_git_test: tests/chat_git_fixture.k tests/grok_login_fixture.k tests/messages_cli_fixture.k tests/codex_stream_fixture.k
target/model_menu_test: tests/grok_models_fixture.k

$(addprefix target/,$(TESTS)): target/%: tests/%.k $(K_SOURCES) $(K)
	mkdir -p target
	$(K) build --debug $(TEST_KFLAGS) "$<" -o "$@"

cli-test: build
	bash tests/kar_cli_e2e.sh

desktop-driver: target/desktop_visual

target/desktop_visual: tests/desktop_visual.k tests/desktop_suite.k $(K_SOURCES) $(K)
	mkdir -p target
	$(K) build --debug $(TEST_KFLAGS) "$<" -o "$@"

desktop-test: build desktop-driver
	bash scripts/macos-kgame-app.sh --review
	$(TEST_ENV) ./target/desktop_visual --suite "$(AGENT_DESKTOP)" "$(CURDIR)/target" $(SCENARIO)

app: build
	bash scripts/macos-kgame-app.sh

install: app
	rm -rf /Applications/Kgame.app
	cp -R target/Kgame.app /Applications/Kgame.app
	codesign --verify --deep --strict /Applications/Kgame.app

clean:
	rm -rf target/kgame target/ui_gpu_test target/Kgame.app target/desktop_visual $(addprefix target/,$(TESTS))
