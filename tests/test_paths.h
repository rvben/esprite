#pragma once

// The standalone board runner works inside its own disposable directory.
// Keep the usual artifact locations for CTest.
#ifdef ESPRITE_PRIVATE_TEST_DIR
#define ESPRITE_TEST_DIR "."
#else
#define ESPRITE_TEST_DIR "/tmp"
#endif
