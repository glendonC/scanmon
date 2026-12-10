#pragma once

// Official Godot 4.7.2 GDExtension C ABI interface (dumped directly via
// `godot --headless --dump-gdextension-interface`). Zero synthetic C++ stubs.
#include "godot_interface/gdextension_interface.h"

// Godot 4.7.2 Native iOS GDExtension Singleton (`ScanmonCaptureBridge`).
// Bridges GDScript `PlatformBridge` <-> Swift 6 `ScanmonCaptureBridge` (ARKit LiDAR
// single-owner capture, on-device Vision / SensitiveContentAnalysis privacy gate,
// `#808080` matte foreground isolation, driving speed lock, and CoreHaptics).

#ifdef __cplusplus
extern "C" {
#endif

// Official Godot 4.7.2 GDExtension entry point symbol referenced by
// `res://ios/plugins/scanmon_capture.gdextension`.
GDExtensionBool scanmon_capture_gdextension_entry(
	GDExtensionInterfaceGetProcAddress p_get_proc_address,
	GDExtensionClassLibraryPtr p_library,
	GDExtensionInitialization *r_initialization
);

#ifdef __cplusplus
}
#endif
