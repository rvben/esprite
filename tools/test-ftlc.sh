#!/bin/sh
# Build the self-contained board tests directly from source. FTLC takes all
# translation units together, so no CMake archives or downloads are needed.
set -eu
unset CDPATH
cd "$(dirname "$0")/.."
compiler=${FTLC:-ftlc}
if ! command -v "$compiler" >/dev/null; then
    echo "test-ftlc: $compiler not found, set FTLC to the compiler path" >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Match the per-sketch entry point definitions in targets/*/CMakeLists.txt.
sketch() {
    cat >"$work/$1.cpp" <<END
#define setup ${2}_setup
#define loop ${2}_loop
#include "targets/$1/sketch.cpp"
END
}
sketch sample_gfx samplegfx
sketch cyd cyd
sketch cyd_tft cydtft

"$compiler" -std=c++17 -O0 -g -DESPRITE_PRIVATE_TEST_DIR -include stddef.h \
    -I. -Icore -Ithird_party -Ishims/arduino -Ishims/net -Ishims/esp \
    -Iperipherals/display -Iperipherals/gfx -Iperipherals/ble \
    -Iperipherals/input -Iperipherals/tft_espi \
    -Ibackends/qemu backends/qemu/screendump.cpp \
    core/runtime.cpp core/target.cpp shims/esp/preferences.cpp \
    shims/arduino/arduino_clock.cpp shims/arduino/serial.cpp \
    peripherals/display/framebuffer.cpp peripherals/display/screenshot.cpp \
    peripherals/display/window_layout.cpp peripherals/gfx/arduino_gfx.cpp \
    peripherals/input/sim_input.cpp peripherals/tft_espi/tft_espi.cpp \
    peripherals/ble/sim_ble.cpp \
    "$work/sample_gfx.cpp" targets/sample_gfx/board.cpp \
    "$work/cyd.cpp" targets/cyd/board.cpp \
    "$work/cyd_tft.cpp" targets/cyd_tft/board.cpp \
    tests/test_target.cpp tests/test_wifimanager.cpp tests/test_qemu_screendump.cpp \
    tests/test_smoke.cpp tests/test_arduino.cpp tests/test_ble.cpp \
    tests/test_framebuffer.cpp tests/test_heapcaps.cpp tests/test_prefs.cpp \
    tests/test_screenshot.cpp tests/test_serial.cpp tests/test_tft_espi.cpp \
    tests/test_window_layout.cpp tests/test_gfx.cpp tests/itest_sample_gfx.cpp \
    -o "$work/board-tests"
(cd "$work" && ESPRITE_HTTP_PORT=0 ./board-tests)
