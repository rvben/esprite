BUILD   ?= build
RELEASE ?= build-release
PREFIX  ?= /usr/local
TARGET  ?= waveshare_amoled_18

# Optional path to the agentgauge firmware source; the CMake default is the
# ../agentgauge sibling checkout's firmware/src. agentgauge's own Makefile
# points this at its checkout when building esprite as a test harness.
CMAKE_ARGS := -DCMAKE_BUILD_TYPE=Debug
ifdef AGENTGAUGE_SRC
CMAKE_ARGS += -DAGENTGAUGE_SRC=$(AGENTGAUGE_SRC)
endif

.PHONY: configure build test consumer-test screenshot scenario goldens release install dist clean qemu-fetch qemu-ci-deps qemu-fixtures qemu-rgb-fixture qemu-lvgl-fixture qemu-test qemu-goldens

configure:
	cmake -S . -B $(BUILD) $(CMAKE_ARGS)

build: configure
	cmake --build $(BUILD) -j

# Optimized binary in $(RELEASE)/esprite.
release:
	cmake -S . -B $(RELEASE) -DCMAKE_BUILD_TYPE=Release
	cmake --build $(RELEASE) -j

# Install the release binary to $(PREFIX)/bin (override PREFIX=~/.local).
install: release
	cmake --install $(RELEASE) --prefix $(PREFIX)

# Distributable tarball in dist/: esprite-<version>-<os>-<arch>.tar.gz with the
# optimized binary, LICENSE, and README. Version comes from the binary itself.
dist: release
	@set -e; \
	VERSION=$$($(RELEASE)/esprite --version | sed 's/.*"version":"\([^"]*\)".*/\1/'); \
	OS=$$(uname -s | tr '[:upper:]' '[:lower:]'); ARCH=$$(uname -m); \
	NAME=esprite-$$VERSION-$$OS-$$ARCH; \
	rm -rf dist/$$NAME; mkdir -p dist/$$NAME; \
	cp $(RELEASE)/esprite LICENSE README.md dist/$$NAME/; \
	mkdir -p dist/$$NAME/examples/html-studio; \
	cp examples/html-studio/*.py examples/html-studio/*.html examples/html-studio/*.css examples/html-studio/*.js examples/html-studio/README.md dist/$$NAME/examples/html-studio/; \
	tar -czf dist/$$NAME.tar.gz -C dist $$NAME; \
	rm -rf dist/$$NAME; \
	echo "dist/$$NAME.tar.gz"

# Unit tests (sim_tests) and target integration tests (sim_itests).
test: build
	ctest --test-dir $(BUILD) --output-on-failure --timeout 90

# A throwaway Linux compiler for the independent board check. The complete
# build and release keep the system toolchain.
.PHONY: test-ftlc-linux
test-ftlc-linux:
	@set -eu; \
	  test "$$(uname -sm)" = "Linux x86_64"; \
	  tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	  curl -fsSL --max-time 60 https://rysana.com/ftlc/releases/0.5.6/ftlc-x64-linux -o "$$tmp/ftlc"; \
	  echo "91c97fe194d2c23e0bd867b0983c1918a4f867c1cc067c904f2a988d5a6b2004  $$tmp/ftlc" | sha256sum -c -; \
	  chmod +x "$$tmp/ftlc"; \
	  FTLC="$$tmp/ftlc" sh tools/test-ftlc.sh

.PHONY: test-ftlc
test-ftlc:
	sh tools/test-ftlc.sh

# Build a throwaway consumer project that FetchContents esprite and produces a
# per-project runner, proving esprite is consumable as a dependency.
consumer-test:
	bash tests/fixtures/consumer/run_consumer_build.sh

# One-shot screenshot of a target: make screenshot TARGET=sample_gfx
screenshot: build
	$(BUILD)/esprite screenshot --target $(TARGET) $(TARGET).png
	@echo "wrote $(TARGET).png"

# Run a target's JSON scenario (emits PNGs into the current directory).
scenario: build
	$(BUILD)/esprite scenario scenarios/$(TARGET).json

# Regenerate golden screenshots for a target into goldens/.
goldens: build
	mkdir -p goldens
	cd goldens && ../$(BUILD)/esprite scenario ../scenarios/$(TARGET).json

clean:
	rm -rf $(BUILD) $(RELEASE)

# Download prebuilt Espressif QEMU (qemu-system-riscv32, qemu-system-xtensa)
# into .qemu/; writes .qemu/env.sh with ESPRITE_QEMU_RISCV32/XTENSA paths.
qemu-fetch:
	bash tools/qemu/fetch-qemu.sh

# Install the runtime libraries the prebuilt emulator needs (Debian/Ubuntu,
# uses sudo apt-get); see the script for how the list is derived.
qemu-ci-deps:
	bash tools/qemu/ci-deps.sh

# Build QEMU test flash images (needs docker + arduino-cli): tests/fixtures/qemu/
qemu-fixtures:
	bash tools/qemu/build-fixtures.sh
	bash tools/qemu/build-lvgl-fixture.sh

# One fixture each, as the QEMU workflow builds them on a cache miss.
qemu-rgb-fixture:
	bash tools/qemu/build-rgb-fixture.sh

qemu-lvgl-fixture:
	bash tools/qemu/build-lvgl-fixture.sh

# Regenerate the emulator golden screenshots from the fixture scenarios
# (needs qemu-fetch + qemu-fixtures). Eyeball the PNGs before committing:
# the gated tests compare byte-exact.
qemu-goldens: build
	mkdir -p tests/goldens/qemu
	cd tests/goldens/qemu && . ../../../.qemu/env.sh && \
	  ESPRITE_QEMU_IMAGE=$(CURDIR)/tests/fixtures/qemu/rgb_c3.bin \
	  ../../../$(BUILD)/esprite scenario ../../../scenarios/qemu_esp32c3_rgb.json
	cd tests/goldens/qemu && . ../../../.qemu/env.sh && \
	  ESPRITE_QEMU_IMAGE=$(CURDIR)/tests/fixtures/qemu/lvgl_c3.bin \
	  ../../../$(BUILD)/esprite scenario ../../../scenarios/qemu_esp32c3_rgb_lvgl.json

# Run the gated emulator integration tests (needs qemu-fetch + qemu-fixtures
# to have been run first; sources .qemu/env.sh for ESPRITE_QEMU_RISCV32/XTENSA).
# --repeat until-pass:2 tolerates one transient retry: the xtensa case runs
# wall-clock and can miss its pump deadline under host load. A persistent
# failure (fails both attempts) still fails the gate.
qemu-test: build
	. .qemu/env.sh && ctest --test-dir $(BUILD) -R sim_itests_qemu --output-on-failure --repeat until-pass:2
