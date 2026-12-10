#include "godot_interface/gdextension_interface.h"

/*
 * Desktop (macOS) GDExtension entry shim for `res://ios/plugins/scanmon_capture.gdextension`.
 * Keeps `godot --headless` and macOS Metal 4.0 desktop sessions 100% error-free while leaving
 * `Engine.has_singleton("ScanmonCaptureBridge") == false` so `PlatformBridge` uses its desktop
 * fallback. On iOS (`iphoneos` / `iphonesimulator`), Godot links `ScanmonCapturePlugin.xcframework`.
 */

static void noop_init(void *p_userdata, GDExtensionInitializationLevel p_level) {
	(void)p_userdata;
	(void)p_level;
}

static void noop_deinit(void *p_userdata, GDExtensionInitializationLevel p_level) {
	(void)p_userdata;
	(void)p_level;
}

GDExtensionBool scanmon_capture_gdextension_entry(
	GDExtensionInterfaceGetProcAddress p_get_proc_address,
	GDExtensionClassLibraryPtr p_library,
	GDExtensionInitialization *r_initialization
) {
	(void)p_get_proc_address;
	(void)p_library;
	if (r_initialization == NULL) {
		return 0;
	}
	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = NULL;
	r_initialization->initialize = noop_init;
	r_initialization->deinitialize = noop_deinit;
	return 1;
}
