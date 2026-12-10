#import <AVFoundation/AVFoundation.h>
#import <CoreLocation/CoreLocation.h>
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>

#include "ScanmonCapturePlugin.h"

// Swift-generated Objective-C interface for `ScanmonCaptureBridge.swift`
#import "ScanmonCaptureBridge-Swift.h"

// -----------------------------------------------------------------------------
// Official Godot 4.7.2 GDExtension C ABI Bridge (Zero Synthetic C++ Stubs)
// -----------------------------------------------------------------------------
// Exact Godot 4.7.2.stable arm64 (`float_64`) method bind hashes (verified via
// `godot --headless --dump-extension-api`):
//   - Engine.register_singleton(name: StringName, instance: Object) -> 965313290
//   - Engine.unregister_singleton(name: StringName)                 -> 3304788590
//   - Object.call_deferred(method: StringName, ...)                 -> 3400424181
//   - Object.notification(what: int, reversed: bool = false)        -> 4023243586
//   - PackedByteArray.resize(new_size: int) -> int                  -> 848867239
// -----------------------------------------------------------------------------

namespace {

constexpr GDExtensionInt kHashEngineRegisterSingleton = 965313290;
constexpr GDExtensionInt kHashEngineUnregisterSingleton = 3304788590;
constexpr GDExtensionInt kHashObjectCallDeferred = 3400424181;
constexpr GDExtensionInt kHashObjectNotification = 4023243586;
constexpr GDExtensionInt kHashPackedByteArrayResize = 848867239;
constexpr GDExtensionInt kNotificationPostinitialize = 0;

// Opaque 8-byte-aligned backing storage matching Godot 4.7.2 64-bit ABI
// (String=8B, StringName=8B, PackedByteArray=16B, Variant=24B..40B).
struct alignas(8) GDStringStorage {
	uint8_t bytes[16];
};

struct alignas(8) GDStringNameStorage {
	uint8_t bytes[16];
};

struct alignas(8) GDPackedByteArrayStorage {
	uint8_t bytes[32];
};

struct alignas(8) GDVariantStorage {
	uint8_t bytes[48];
};

struct GDExtensionAPI {
	GDExtensionInterfaceStringNewWithUtf8Chars string_new_with_utf8_chars = nullptr;
	GDExtensionInterfaceStringToUtf8Chars string_to_utf8_chars = nullptr;
	GDExtensionInterfaceStringNameNewWithUtf8Chars string_name_new_with_utf8_chars = nullptr;

	GDExtensionInterfaceVariantNewNil variant_new_nil = nullptr;
	GDExtensionInterfaceVariantDestroy variant_destroy = nullptr;
	GDExtensionInterfaceVariantGetType variant_get_type = nullptr;
	GDExtensionInterfaceGetVariantFromTypeConstructor get_variant_from_type_constructor = nullptr;
	GDExtensionInterfaceGetVariantToTypeConstructor get_variant_to_type_constructor = nullptr;
	GDExtensionInterfaceVariantGetPtrConstructor variant_get_ptr_constructor = nullptr;
	GDExtensionInterfaceVariantGetPtrDestructor variant_get_ptr_destructor = nullptr;
	GDExtensionInterfaceVariantGetPtrBuiltinMethod variant_get_ptr_builtin_method = nullptr;
	GDExtensionInterfacePackedByteArrayOperatorIndex packed_byte_array_operator_index = nullptr;

	GDExtensionInterfaceClassdbRegisterExtensionClass6 classdb_register_extension_class6 = nullptr;
	GDExtensionInterfaceClassdbRegisterExtensionClass4 classdb_register_extension_class4 = nullptr;
	GDExtensionInterfaceClassdbRegisterExtensionClassMethod classdb_register_extension_class_method = nullptr;
	GDExtensionInterfaceClassdbRegisterExtensionClassSignal classdb_register_extension_class_signal = nullptr;
	GDExtensionInterfaceClassdbUnregisterExtensionClass classdb_unregister_extension_class = nullptr;
	GDExtensionInterfaceClassdbConstructObject3 classdb_construct_object3 = nullptr;
	GDExtensionInterfaceClassdbConstructObject2 classdb_construct_object2 = nullptr;
	GDExtensionInterfaceClassdbGetMethodBind classdb_get_method_bind = nullptr;

	GDExtensionInterfaceObjectSetInstance object_set_instance = nullptr;
	GDExtensionInterfaceObjectMethodBindCall object_method_bind_call = nullptr;
	GDExtensionInterfaceObjectMethodBindPtrcall object_method_bind_ptrcall = nullptr;
	GDExtensionInterfaceObjectDestroy object_destroy = nullptr;
	GDExtensionInterfaceGlobalGetSingleton global_get_singleton = nullptr;

	// Cached type/variant converters & destructors
	GDExtensionPtrConstructor pba_default_ctor = nullptr;
	GDExtensionPtrDestructor string_dtor = nullptr;
	GDExtensionPtrDestructor string_name_dtor = nullptr;
	GDExtensionPtrDestructor pba_dtor = nullptr;
	GDExtensionPtrBuiltInMethod pba_resize_method = nullptr;

	GDExtensionVariantFromTypeConstructorFunc variant_from_bool = nullptr;
	GDExtensionVariantFromTypeConstructorFunc variant_from_float = nullptr;
	GDExtensionVariantFromTypeConstructorFunc variant_from_string = nullptr;
	GDExtensionVariantFromTypeConstructorFunc variant_from_string_name = nullptr;
	GDExtensionVariantFromTypeConstructorFunc variant_from_pba = nullptr;
	GDExtensionVariantFromTypeConstructorFunc variant_from_object = nullptr;

	GDExtensionTypeFromVariantConstructorFunc variant_to_int = nullptr;
	GDExtensionTypeFromVariantConstructorFunc variant_to_float = nullptr;
	GDExtensionTypeFromVariantConstructorFunc variant_to_string = nullptr;

	// Cached engine MethodBinds
	GDExtensionMethodBindPtr mb_engine_register_singleton = nullptr;
	GDExtensionMethodBindPtr mb_engine_unregister_singleton = nullptr;
	GDExtensionMethodBindPtr mb_object_call_deferred = nullptr;
	GDExtensionMethodBindPtr mb_object_notification = nullptr;
};

GDExtensionAPI g_api{};
GDExtensionClassLibraryPtr g_library = nullptr;

template <typename Fn>
Fn load_proc(GDExtensionInterfaceGetProcAddress p_get_proc, const char *p_name) {
	return reinterpret_cast<Fn>(p_get_proc(p_name));
}

struct ScopedString {
	GDStringStorage storage{};
	bool valid = false;

	explicit ScopedString(const char *p_utf8) {
		if (g_api.string_new_with_utf8_chars != nullptr) {
			g_api.string_new_with_utf8_chars(&storage, p_utf8 != nullptr ? p_utf8 : "");
			valid = true;
		}
	}

	~ScopedString() {
		if (valid && g_api.string_dtor != nullptr) {
			g_api.string_dtor(&storage);
		}
	}

	GDExtensionStringPtr ptr() { return &storage; }
	GDExtensionConstStringPtr cptr() const { return &storage; }

	ScopedString(const ScopedString &) = delete;
	ScopedString &operator=(const ScopedString &) = delete;
};

struct ScopedStringName {
	GDStringNameStorage storage{};
	bool valid = false;

	explicit ScopedStringName(const char *p_utf8) {
		if (g_api.string_name_new_with_utf8_chars != nullptr) {
			g_api.string_name_new_with_utf8_chars(&storage, p_utf8 != nullptr ? p_utf8 : "");
			valid = true;
		}
	}

	~ScopedStringName() {
		if (valid && g_api.string_name_dtor != nullptr) {
			g_api.string_name_dtor(&storage);
		}
	}

	GDExtensionStringNamePtr ptr() { return &storage; }
	GDExtensionConstStringNamePtr cptr() const { return &storage; }

	ScopedStringName(const ScopedStringName &) = delete;
	ScopedStringName &operator=(const ScopedStringName &) = delete;
};

struct ScopedPackedByteArray {
	GDPackedByteArrayStorage storage{};
	bool valid = false;

	ScopedPackedByteArray() {
		if (g_api.pba_default_ctor != nullptr) {
			g_api.pba_default_ctor(&storage, nullptr);
			valid = true;
		}
	}

	~ScopedPackedByteArray() {
		if (valid && g_api.pba_dtor != nullptr) {
			g_api.pba_dtor(&storage);
		}
	}

	bool resize_and_copy(const void *p_src, size_t p_len) {
		if (!valid || g_api.pba_resize_method == nullptr) {
			return false;
		}
		if (p_len == 0 || p_src == nullptr) {
			return true;
		}
		GDExtensionInt new_size = static_cast<GDExtensionInt>(p_len);
		const GDExtensionConstTypePtr resize_args[1] = { &new_size };
		GDExtensionInt resize_ret = 0;
		g_api.pba_resize_method(&storage, resize_args, &resize_ret, 1);
		if (resize_ret != 0 || g_api.packed_byte_array_operator_index == nullptr) {
			return false;
		}
		uint8_t *dst = g_api.packed_byte_array_operator_index(&storage, 0);
		if (dst == nullptr) {
			return false;
		}
		std::memcpy(dst, p_src, p_len);
		return true;
	}

	GDExtensionTypePtr ptr() { return &storage; }

	ScopedPackedByteArray(const ScopedPackedByteArray &) = delete;
	ScopedPackedByteArray &operator=(const ScopedPackedByteArray &) = delete;
};

struct ScopedVariant {
	GDVariantStorage storage{};
	bool valid = false;

	ScopedVariant() {
		if (g_api.variant_new_nil != nullptr) {
			g_api.variant_new_nil(&storage);
			valid = true;
		}
	}

	~ScopedVariant() {
		if (valid && g_api.variant_destroy != nullptr) {
			g_api.variant_destroy(&storage);
		}
	}

	void set_from_bool(bool p_val) {
		reset_nil();
		if (g_api.variant_from_bool != nullptr) {
			GDExtensionBool b = p_val ? 1 : 0;
			g_api.variant_from_bool(&storage, &b);
			valid = true;
		}
	}

	void set_from_double(double p_val) {
		reset_nil();
		if (g_api.variant_from_float != nullptr) {
			double d = p_val;
			g_api.variant_from_float(&storage, &d);
			valid = true;
		}
	}

	void set_from_string(ScopedString &p_str) {
		reset_nil();
		if (g_api.variant_from_string != nullptr) {
			g_api.variant_from_string(&storage, p_str.ptr());
			valid = true;
		}
	}

	void set_from_string_name(ScopedStringName &p_sn) {
		reset_nil();
		if (g_api.variant_from_string_name != nullptr) {
			g_api.variant_from_string_name(&storage, p_sn.ptr());
			valid = true;
		}
	}

	void set_from_pba(ScopedPackedByteArray &p_pba) {
		reset_nil();
		if (g_api.variant_from_pba != nullptr) {
			g_api.variant_from_pba(&storage, p_pba.ptr());
			valid = true;
		}
	}

	void set_from_object(GDExtensionObjectPtr p_obj) {
		reset_nil();
		if (g_api.variant_from_object != nullptr) {
			GDExtensionObjectPtr obj = p_obj;
			g_api.variant_from_object(&storage, &obj);
			valid = true;
		}
	}

	GDExtensionVariantPtr ptr() { return &storage; }
	GDExtensionConstVariantPtr cptr() const { return &storage; }

private:
	void reset_nil() {
		if (valid && g_api.variant_destroy != nullptr) {
			g_api.variant_destroy(&storage);
			valid = false;
		}
	}

	ScopedVariant(const ScopedVariant &) = delete;
	ScopedVariant &operator=(const ScopedVariant &) = delete;
};

std::string gd_string_to_std_utf8(GDExtensionConstStringPtr p_str) {
	if (p_str == nullptr || g_api.string_to_utf8_chars == nullptr) {
		return "";
	}
	const GDExtensionInt utf8_len = g_api.string_to_utf8_chars(p_str, nullptr, 0);
	if (utf8_len <= 0) {
		return "";
	}
	std::string out(static_cast<size_t>(utf8_len), '\0');
	g_api.string_to_utf8_chars(p_str, out.data(), utf8_len);
	return out;
}

class ScanmonCapturePluginInstance;

} // namespace

@interface ScanmonCapturePluginDelegateAdapter : NSObject <ScanmonCaptureBridgeDelegate> {
	ScanmonCapturePluginInstance *_owner;
}
- (instancetype)initWithOwner:(ScanmonCapturePluginInstance *)owner;
- (void)detachOwner;
@end

namespace {

class ScanmonCapturePluginInstance {
public:
	GDExtensionObjectPtr godot_object = nullptr;
	void *delegate_adapter = nullptr;

	explicit ScanmonCapturePluginInstance(GDExtensionObjectPtr p_obj) : godot_object(p_obj) {
		ScanmonCapturePluginDelegateAdapter *adapter =
			[[ScanmonCapturePluginDelegateAdapter alloc] initWithOwner:this];
		delegate_adapter = (__bridge_retained void *)adapter;
		[ScanmonCaptureBridge shared].delegate = adapter;
	}

	~ScanmonCapturePluginInstance() {
		[[ScanmonCaptureBridge shared] releaseCameraImmediately];
		[ScanmonCaptureBridge shared].delegate = nil;

		if (delegate_adapter != nullptr) {
			ScanmonCapturePluginDelegateAdapter *adapter =
				(__bridge_transfer ScanmonCapturePluginDelegateAdapter *)delegate_adapter;
			delegate_adapter = nullptr;
			[adapter detachOwner];
		}
		godot_object = nullptr;
	}

	void start_camera_session() {
		[[ScanmonCaptureBridge shared] startCameraSession];
	}

	void release_camera_immediately() {
		[[ScanmonCaptureBridge shared] releaseCameraImmediately];
	}

	void capture_sanitized_frame() {
		[[ScanmonCaptureBridge shared] captureSanitizedFrame];
	}

	void trigger_haptic(const std::string &p_kind) {
		NSString *ns_kind = [NSString stringWithUTF8String:p_kind.c_str()];
		[[ScanmonCaptureBridge shared] triggerHaptic:(ns_kind != nil ? ns_kind : @"light")];
	}

	void update_current_speed_mps(double p_speed_mps) {
		[[ScanmonCaptureBridge shared] updateCurrentSpeedMetersPerSecond:p_speed_mps];
	}

	bool is_lidar_supported() const {
		return [ScanmonCaptureBridge shared].supportsLiDARSingleOwnerAR == YES;
	}

	void emit_capture_completed(NSData *p_jpeg_data, float p_scale_cm_hint, bool p_sensor_depth_available) {
		if (godot_object == nullptr || g_api.mb_object_call_deferred == nullptr ||
			g_api.object_method_bind_call == nullptr) {
			return;
		}
		ScopedStringName sn_emit_signal("emit_signal");
		ScopedStringName sn_signal("capture_completed");
		ScopedPackedByteArray pba;
		if (p_jpeg_data != nil && p_jpeg_data.length > 0 && p_jpeg_data.bytes != nullptr) {
			pba.resize_and_copy(p_jpeg_data.bytes, static_cast<size_t>(p_jpeg_data.length));
		}

		ScopedVariant v_method;
		v_method.set_from_string_name(sn_emit_signal);
		ScopedVariant v_signal;
		v_signal.set_from_string_name(sn_signal);
		ScopedVariant v_bytes;
		v_bytes.set_from_pba(pba);
		ScopedVariant v_scale;
		v_scale.set_from_double(static_cast<double>(p_scale_cm_hint));
		ScopedVariant v_depth;
		v_depth.set_from_bool(p_sensor_depth_available);

		const GDExtensionConstVariantPtr args[5] = {
			v_method.cptr(),
			v_signal.cptr(),
			v_bytes.cptr(),
			v_scale.cptr(),
			v_depth.cptr(),
		};
		ScopedVariant ret;
		GDExtensionCallError call_err{};
		g_api.object_method_bind_call(
			g_api.mb_object_call_deferred,
			godot_object,
			args,
			5,
			ret.ptr(),
			&call_err
		);
	}

	void emit_capture_rejected(const char *p_reason_utf8) {
		if (godot_object == nullptr || g_api.mb_object_call_deferred == nullptr ||
			g_api.object_method_bind_call == nullptr) {
			return;
		}
		ScopedStringName sn_emit_signal("emit_signal");
		ScopedStringName sn_signal("capture_rejected");
		ScopedString gd_reason(p_reason_utf8 != nullptr ? p_reason_utf8 : "policy_blocked");

		ScopedVariant v_method;
		v_method.set_from_string_name(sn_emit_signal);
		ScopedVariant v_signal;
		v_signal.set_from_string_name(sn_signal);
		ScopedVariant v_reason;
		v_reason.set_from_string(gd_reason);

		const GDExtensionConstVariantPtr args[3] = {
			v_method.cptr(),
			v_signal.cptr(),
			v_reason.cptr(),
		};
		ScopedVariant ret;
		GDExtensionCallError call_err{};
		g_api.object_method_bind_call(
			g_api.mb_object_call_deferred,
			godot_object,
			args,
			3,
			ret.ptr(),
			&call_err
		);
	}
};

GDExtensionObjectPtr g_singleton_godot_obj = nullptr;

// -----------------------------------------------------------------------------
// GDExtension Class Lifecycle Callbacks
// -----------------------------------------------------------------------------

GDExtensionObjectPtr create_plugin_instance(void *p_class_userdata, GDExtensionBool p_notify_postinitialize) {
	(void)p_class_userdata;
	ScopedStringName sn_parent("Object");
	ScopedStringName sn_class("ScanmonCapturePlugin");

	GDExtensionObjectPtr obj = nullptr;
	if (g_api.classdb_construct_object3 != nullptr) {
		obj = g_api.classdb_construct_object3(sn_parent.cptr());
	} else if (g_api.classdb_construct_object2 != nullptr) {
		obj = g_api.classdb_construct_object2(sn_parent.cptr());
	}
	if (obj == nullptr) {
		return nullptr;
	}

	auto *instance = new ScanmonCapturePluginInstance(obj);
	g_api.object_set_instance(obj, sn_class.cptr(), instance);

	if (p_notify_postinitialize && g_api.mb_object_notification != nullptr &&
		g_api.object_method_bind_ptrcall != nullptr) {
		GDExtensionInt what = kNotificationPostinitialize;
		GDExtensionBool reversed = 0;
		const GDExtensionConstTypePtr args[2] = { &what, &reversed };
		g_api.object_method_bind_ptrcall(g_api.mb_object_notification, obj, args, nullptr);
	}
	return obj;
}

void free_plugin_instance(void *p_class_userdata, GDExtensionClassInstancePtr p_instance) {
	(void)p_class_userdata;
	auto *instance = static_cast<ScanmonCapturePluginInstance *>(p_instance);
	delete instance;
}

// -----------------------------------------------------------------------------
// GDExtension Bound Method Trampolines (Variant call + fast ptrcall)
// -----------------------------------------------------------------------------

enum MethodId : uintptr_t {
	kMethodStartCamera = 1,
	kMethodReleaseCamera = 2,
	kMethodCaptureFrame = 3,
	kMethodTriggerHaptic = 4,
	kMethodUpdateSpeed = 5,
	kMethodIsLiDARSupported = 6,
};

void plugin_method_call(
	void *p_method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstVariantPtr *p_args,
	GDExtensionInt p_argument_count,
	GDExtensionVariantPtr r_return,
	GDExtensionCallError *r_error
) {
	if (r_error != nullptr) {
		r_error->error = GDEXTENSION_CALL_OK;
		r_error->argument = 0;
		r_error->expected = 0;
	}
	auto *inst = static_cast<ScanmonCapturePluginInstance *>(p_instance);
	if (inst == nullptr) {
		if (r_error != nullptr) {
			r_error->error = GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL;
		}
		return;
	}

	const auto method_id = static_cast<MethodId>(reinterpret_cast<uintptr_t>(p_method_userdata));
	switch (method_id) {
		case kMethodStartCamera:
			inst->start_camera_session();
			return;
		case kMethodReleaseCamera:
			inst->release_camera_immediately();
			return;
		case kMethodCaptureFrame:
			inst->capture_sanitized_frame();
			return;
		case kMethodTriggerHaptic: {
			if (p_argument_count < 1 || p_args == nullptr) {
				if (r_error != nullptr) {
					r_error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
					r_error->expected = 1;
				}
				return;
			}
			std::string kind = "light";
			if (g_api.variant_get_type != nullptr &&
				g_api.variant_get_type(p_args[0]) == GDEXTENSION_VARIANT_TYPE_STRING &&
				g_api.variant_to_string != nullptr) {
				GDStringStorage raw_str{};
				g_api.variant_to_string(&raw_str, const_cast<GDExtensionVariantPtr>(p_args[0]));
				kind = gd_string_to_std_utf8(&raw_str);
				if (g_api.string_dtor != nullptr) {
					g_api.string_dtor(&raw_str);
				}
			}
			inst->trigger_haptic(kind);
			return;
		}
		case kMethodUpdateSpeed: {
			if (p_argument_count < 1 || p_args == nullptr) {
				if (r_error != nullptr) {
					r_error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
					r_error->expected = 1;
				}
				return;
			}
			double speed_mps = 0.0;
			if (g_api.variant_get_type != nullptr) {
				const GDExtensionVariantType vtype = g_api.variant_get_type(p_args[0]);
				if (vtype == GDEXTENSION_VARIANT_TYPE_FLOAT && g_api.variant_to_float != nullptr) {
					g_api.variant_to_float(&speed_mps, const_cast<GDExtensionVariantPtr>(p_args[0]));
				} else if (vtype == GDEXTENSION_VARIANT_TYPE_INT && g_api.variant_to_int != nullptr) {
					GDExtensionInt speed_int = 0;
					g_api.variant_to_int(&speed_int, const_cast<GDExtensionVariantPtr>(p_args[0]));
					speed_mps = static_cast<double>(speed_int);
				}
			}
			inst->update_current_speed_mps(speed_mps);
			return;
		}
		case kMethodIsLiDARSupported: {
			GDExtensionBool supported = inst->is_lidar_supported() ? 1 : 0;
			if (r_return != nullptr && g_api.variant_from_bool != nullptr) {
				if (g_api.variant_destroy != nullptr) {
					g_api.variant_destroy(r_return);
				}
				g_api.variant_from_bool(r_return, &supported);
			}
			return;
		}
	}
}

void plugin_method_ptrcall(
	void *p_method_userdata,
	GDExtensionClassInstancePtr p_instance,
	const GDExtensionConstTypePtr *p_args,
	GDExtensionTypePtr r_ret
) {
	auto *inst = static_cast<ScanmonCapturePluginInstance *>(p_instance);
	if (inst == nullptr) {
		return;
	}
	const auto method_id = static_cast<MethodId>(reinterpret_cast<uintptr_t>(p_method_userdata));
	switch (method_id) {
		case kMethodStartCamera:
			inst->start_camera_session();
			return;
		case kMethodReleaseCamera:
			inst->release_camera_immediately();
			return;
		case kMethodCaptureFrame:
			inst->capture_sanitized_frame();
			return;
		case kMethodTriggerHaptic: {
			std::string kind = "light";
			if (p_args != nullptr && p_args[0] != nullptr) {
				kind = gd_string_to_std_utf8(static_cast<GDExtensionConstStringPtr>(p_args[0]));
			}
			inst->trigger_haptic(kind);
			return;
		}
		case kMethodUpdateSpeed: {
			if (p_args != nullptr && p_args[0] != nullptr) {
				const double speed = *static_cast<const double *>(p_args[0]);
				inst->update_current_speed_mps(speed);
			}
			return;
		}
		case kMethodIsLiDARSupported: {
			if (r_ret != nullptr) {
				*static_cast<GDExtensionBool *>(r_ret) = inst->is_lidar_supported() ? 1 : 0;
			}
			return;
		}
	}
}

void register_void_method(
	const ScopedStringName &p_class_name,
	const char *p_method_name,
	MethodId p_method_id,
	uint32_t p_arg_count,
	GDExtensionPropertyInfo *p_args_info,
	GDExtensionClassMethodArgumentMetadata *p_args_meta
) {
	ScopedStringName sn_method(p_method_name);
	GDExtensionClassMethodInfo info{};
	info.name = sn_method.ptr();
	info.method_userdata = reinterpret_cast<void *>(static_cast<uintptr_t>(p_method_id));
	info.call_func = plugin_method_call;
	info.ptrcall_func = plugin_method_ptrcall;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = 0;
	info.argument_count = p_arg_count;
	info.arguments_info = p_args_info;
	info.arguments_metadata = p_args_meta;
	g_api.classdb_register_extension_class_method(g_library, p_class_name.cptr(), &info);
}

void register_bool_const_method(
	const ScopedStringName &p_class_name,
	const char *p_method_name,
	MethodId p_method_id
) {
	ScopedStringName sn_method(p_method_name);
	ScopedStringName sn_empty("");
	ScopedString s_empty("");
	GDExtensionPropertyInfo ret_info{};
	ret_info.type = GDEXTENSION_VARIANT_TYPE_BOOL;
	ret_info.name = sn_empty.ptr();
	ret_info.class_name = sn_empty.ptr();
	ret_info.hint = 0;
	ret_info.hint_string = s_empty.ptr();
	ret_info.usage = 0;

	GDExtensionClassMethodInfo info{};
	info.name = sn_method.ptr();
	info.method_userdata = reinterpret_cast<void *>(static_cast<uintptr_t>(p_method_id));
	info.call_func = plugin_method_call;
	info.ptrcall_func = plugin_method_ptrcall;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT | GDEXTENSION_METHOD_FLAG_CONST;
	info.has_return_value = 1;
	info.return_value_info = &ret_info;
	info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	g_api.classdb_register_extension_class_method(g_library, p_class_name.cptr(), &info);
}

void initialize_scanmon_extension(void *p_userdata, GDExtensionInitializationLevel p_level) {
	(void)p_userdata;
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}

	ScopedStringName sn_class("ScanmonCapturePlugin");
	ScopedStringName sn_parent("Object");
	ScopedStringName sn_empty("");
	ScopedString s_empty("");

	if (g_api.classdb_register_extension_class6 != nullptr) {
		GDExtensionClassCreationInfo6 ci6{};
		ci6.is_virtual = 0;
		ci6.is_abstract = 0;
		ci6.is_exposed = 1;
		ci6.is_runtime = 0;
		ci6.create_instance_func = create_plugin_instance;
		ci6.free_instance_func = free_plugin_instance;
		g_api.classdb_register_extension_class6(g_library, sn_class.cptr(), sn_parent.cptr(), &ci6);
	} else if (g_api.classdb_register_extension_class4 != nullptr) {
		GDExtensionClassCreationInfo4 ci4{};
		ci4.is_virtual = 0;
		ci4.is_abstract = 0;
		ci4.is_exposed = 1;
		ci4.is_runtime = 0;
		ci4.create_instance_func = create_plugin_instance;
		ci4.free_instance_func = free_plugin_instance;
		g_api.classdb_register_extension_class4(g_library, sn_class.cptr(), sn_parent.cptr(), &ci4);
	}

	// Register all 6 PlatformBridge methods
	register_void_method(sn_class, "startCameraSession", kMethodStartCamera, 0, nullptr, nullptr);
	register_void_method(sn_class, "releaseCameraImmediately", kMethodReleaseCamera, 0, nullptr, nullptr);
	register_void_method(sn_class, "captureSanitizedFrame", kMethodCaptureFrame, 0, nullptr, nullptr);

	{
		ScopedStringName sn_arg_kind("kind");
		GDExtensionPropertyInfo arg_info{};
		arg_info.type = GDEXTENSION_VARIANT_TYPE_STRING;
		arg_info.name = sn_arg_kind.ptr();
		arg_info.class_name = sn_empty.ptr();
		arg_info.hint = 0;
		arg_info.hint_string = s_empty.ptr();
		arg_info.usage = 0;
		GDExtensionClassMethodArgumentMetadata arg_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
		register_void_method(sn_class, "triggerHaptic", kMethodTriggerHaptic, 1, &arg_info, &arg_meta);
	}

	{
		ScopedStringName sn_arg_speed("speed_mps");
		GDExtensionPropertyInfo arg_info{};
		arg_info.type = GDEXTENSION_VARIANT_TYPE_FLOAT;
		arg_info.name = sn_arg_speed.ptr();
		arg_info.class_name = sn_empty.ptr();
		arg_info.hint = 0;
		arg_info.hint_string = s_empty.ptr();
		arg_info.usage = 0;
		GDExtensionClassMethodArgumentMetadata arg_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_REAL_IS_DOUBLE;
		register_void_method(
			sn_class,
			"updateCurrentSpeedMetersPerSecond",
			kMethodUpdateSpeed,
			1,
			&arg_info,
			&arg_meta
		);
	}

	register_bool_const_method(sn_class, "isLiDARSupported", kMethodIsLiDARSupported);

	// Register both PlatformBridge signals
	{
		ScopedStringName sn_sig_completed("capture_completed");
		ScopedStringName sn_jpeg("jpeg_bytes");
		ScopedStringName sn_scale("scale_cm_hint");
		ScopedStringName sn_depth("sensor_depth_available");
		GDExtensionPropertyInfo sig_args[3]{};
		sig_args[0].type = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
		sig_args[0].name = sn_jpeg.ptr();
		sig_args[0].class_name = sn_empty.ptr();
		sig_args[0].hint_string = s_empty.ptr();
		sig_args[1].type = GDEXTENSION_VARIANT_TYPE_FLOAT;
		sig_args[1].name = sn_scale.ptr();
		sig_args[1].class_name = sn_empty.ptr();
		sig_args[1].hint_string = s_empty.ptr();
		sig_args[2].type = GDEXTENSION_VARIANT_TYPE_BOOL;
		sig_args[2].name = sn_depth.ptr();
		sig_args[2].class_name = sn_empty.ptr();
		sig_args[2].hint_string = s_empty.ptr();
		g_api.classdb_register_extension_class_signal(
			g_library,
			sn_class.cptr(),
			sn_sig_completed.cptr(),
			sig_args,
			3
		);
	}

	{
		ScopedStringName sn_sig_rejected("capture_rejected");
		ScopedStringName sn_reason("reason");
		GDExtensionPropertyInfo sig_arg{};
		sig_arg.type = GDEXTENSION_VARIANT_TYPE_STRING;
		sig_arg.name = sn_reason.ptr();
		sig_arg.class_name = sn_empty.ptr();
		sig_arg.hint_string = s_empty.ptr();
		g_api.classdb_register_extension_class_signal(
			g_library,
			sn_class.cptr(),
			sn_sig_rejected.cptr(),
			&sig_arg,
			1
		);
	}

	// Instantiate and register Engine singleton `ScanmonCaptureBridge`
	if (g_singleton_godot_obj == nullptr && g_api.global_get_singleton != nullptr &&
		g_api.mb_engine_register_singleton != nullptr && g_api.object_method_bind_call != nullptr) {
		g_singleton_godot_obj = create_plugin_instance(nullptr, 1);
		if (g_singleton_godot_obj != nullptr) {
			ScopedStringName sn_engine("Engine");
			GDExtensionObjectPtr engine = g_api.global_get_singleton(sn_engine.cptr());
			if (engine != nullptr) {
				ScopedStringName sn_singleton("ScanmonCaptureBridge");
				ScopedVariant v_name;
				v_name.set_from_string_name(sn_singleton);
				ScopedVariant v_obj;
				v_obj.set_from_object(g_singleton_godot_obj);
				const GDExtensionConstVariantPtr args[2] = { v_name.cptr(), v_obj.cptr() };
				ScopedVariant ret;
				GDExtensionCallError err{};
				g_api.object_method_bind_call(
					g_api.mb_engine_register_singleton,
					engine,
					args,
					2,
					ret.ptr(),
					&err
				);
			}
		}
	}
}

void deinitialize_scanmon_extension(void *p_userdata, GDExtensionInitializationLevel p_level) {
	(void)p_userdata;
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}

	if (g_singleton_godot_obj != nullptr) {
		if (g_api.global_get_singleton != nullptr && g_api.mb_engine_unregister_singleton != nullptr &&
			g_api.object_method_bind_call != nullptr) {
			ScopedStringName sn_engine("Engine");
			GDExtensionObjectPtr engine = g_api.global_get_singleton(sn_engine.cptr());
			if (engine != nullptr) {
				ScopedStringName sn_singleton("ScanmonCaptureBridge");
				ScopedVariant v_name;
				v_name.set_from_string_name(sn_singleton);
				const GDExtensionConstVariantPtr args[1] = { v_name.cptr() };
				ScopedVariant ret;
				GDExtensionCallError err{};
				g_api.object_method_bind_call(
					g_api.mb_engine_unregister_singleton,
					engine,
					args,
					1,
					ret.ptr(),
					&err
				);
			}
		}
		if (g_api.object_destroy != nullptr) {
			g_api.object_destroy(g_singleton_godot_obj);
		}
		g_singleton_godot_obj = nullptr;
	}

	if (g_api.classdb_unregister_extension_class != nullptr) {
		ScopedStringName sn_class("ScanmonCapturePlugin");
		g_api.classdb_unregister_extension_class(g_library, sn_class.cptr());
	}
}

} // namespace

@implementation ScanmonCapturePluginDelegateAdapter

- (instancetype)initWithOwner:(ScanmonCapturePluginInstance *)owner {
	self = [super init];
	if (self != nil) {
		_owner = owner;
	}
	return self;
}

- (void)detachOwner {
	@synchronized(self) {
		_owner = nullptr;
	}
}

- (void)scanmonCaptureBridge:(ScanmonCaptureBridge *)bridge
		  didCompleteCapture:(NSData *)jpegData
				 scaleCmHint:(float)scaleCmHint
		sensorDepthAvailable:(BOOL)sensorDepthAvailable {
	(void)bridge;
	ScanmonCapturePluginInstance *target = nullptr;
	@synchronized(self) {
		target = _owner;
	}
	if (target == nullptr) {
		return;
	}
	target->emit_capture_completed(jpegData, scaleCmHint, sensorDepthAvailable == YES);
}

- (void)scanmonCaptureBridge:(ScanmonCaptureBridge *)bridge
			didRejectCapture:(NSString *)reason {
	(void)bridge;
	ScanmonCapturePluginInstance *target = nullptr;
	@synchronized(self) {
		target = _owner;
	}
	if (target == nullptr) {
		return;
	}
	const char *utf8 = reason != nil ? reason.UTF8String : "policy_blocked";
	target->emit_capture_rejected(utf8 != nullptr ? utf8 : "policy_blocked");
}

@end

extern "C" GDExtensionBool scanmon_capture_gdextension_entry(
	GDExtensionInterfaceGetProcAddress p_get_proc_address,
	GDExtensionClassLibraryPtr p_library,
	GDExtensionInitialization *r_initialization
) {
	if (p_get_proc_address == nullptr || p_library == nullptr || r_initialization == nullptr) {
		return 0;
	}

	g_api = GDExtensionAPI{};
	g_library = p_library;

	g_api.string_new_with_utf8_chars = load_proc<GDExtensionInterfaceStringNewWithUtf8Chars>(
		p_get_proc_address, "string_new_with_utf8_chars"
	);
	g_api.string_to_utf8_chars = load_proc<GDExtensionInterfaceStringToUtf8Chars>(
		p_get_proc_address, "string_to_utf8_chars"
	);
	g_api.string_name_new_with_utf8_chars = load_proc<GDExtensionInterfaceStringNameNewWithUtf8Chars>(
		p_get_proc_address, "string_name_new_with_utf8_chars"
	);

	g_api.variant_new_nil = load_proc<GDExtensionInterfaceVariantNewNil>(
		p_get_proc_address, "variant_new_nil"
	);
	g_api.variant_destroy = load_proc<GDExtensionInterfaceVariantDestroy>(
		p_get_proc_address, "variant_destroy"
	);
	g_api.variant_get_type = load_proc<GDExtensionInterfaceVariantGetType>(
		p_get_proc_address, "variant_get_type"
	);
	g_api.get_variant_from_type_constructor = load_proc<GDExtensionInterfaceGetVariantFromTypeConstructor>(
		p_get_proc_address, "get_variant_from_type_constructor"
	);
	g_api.get_variant_to_type_constructor = load_proc<GDExtensionInterfaceGetVariantToTypeConstructor>(
		p_get_proc_address, "get_variant_to_type_constructor"
	);
	g_api.variant_get_ptr_constructor = load_proc<GDExtensionInterfaceVariantGetPtrConstructor>(
		p_get_proc_address, "variant_get_ptr_constructor"
	);
	g_api.variant_get_ptr_destructor = load_proc<GDExtensionInterfaceVariantGetPtrDestructor>(
		p_get_proc_address, "variant_get_ptr_destructor"
	);
	g_api.variant_get_ptr_builtin_method = load_proc<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(
		p_get_proc_address, "variant_get_ptr_builtin_method"
	);
	g_api.packed_byte_array_operator_index = load_proc<GDExtensionInterfacePackedByteArrayOperatorIndex>(
		p_get_proc_address, "packed_byte_array_operator_index"
	);

	g_api.classdb_register_extension_class6 = load_proc<GDExtensionInterfaceClassdbRegisterExtensionClass6>(
		p_get_proc_address, "classdb_register_extension_class6"
	);
	g_api.classdb_register_extension_class4 = load_proc<GDExtensionInterfaceClassdbRegisterExtensionClass4>(
		p_get_proc_address, "classdb_register_extension_class4"
	);
	g_api.classdb_register_extension_class_method = load_proc<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
		p_get_proc_address, "classdb_register_extension_class_method"
	);
	g_api.classdb_register_extension_class_signal = load_proc<GDExtensionInterfaceClassdbRegisterExtensionClassSignal>(
		p_get_proc_address, "classdb_register_extension_class_signal"
	);
	g_api.classdb_unregister_extension_class = load_proc<GDExtensionInterfaceClassdbUnregisterExtensionClass>(
		p_get_proc_address, "classdb_unregister_extension_class"
	);
	g_api.classdb_construct_object3 = load_proc<GDExtensionInterfaceClassdbConstructObject3>(
		p_get_proc_address, "classdb_construct_object3"
	);
	g_api.classdb_construct_object2 = load_proc<GDExtensionInterfaceClassdbConstructObject2>(
		p_get_proc_address, "classdb_construct_object2"
	);
	g_api.classdb_get_method_bind = load_proc<GDExtensionInterfaceClassdbGetMethodBind>(
		p_get_proc_address, "classdb_get_method_bind"
	);

	g_api.object_set_instance = load_proc<GDExtensionInterfaceObjectSetInstance>(
		p_get_proc_address, "object_set_instance"
	);
	g_api.object_method_bind_call = load_proc<GDExtensionInterfaceObjectMethodBindCall>(
		p_get_proc_address, "object_method_bind_call"
	);
	g_api.object_method_bind_ptrcall = load_proc<GDExtensionInterfaceObjectMethodBindPtrcall>(
		p_get_proc_address, "object_method_bind_ptrcall"
	);
	g_api.object_destroy = load_proc<GDExtensionInterfaceObjectDestroy>(
		p_get_proc_address, "object_destroy"
	);
	g_api.global_get_singleton = load_proc<GDExtensionInterfaceGlobalGetSingleton>(
		p_get_proc_address, "global_get_singleton"
	);

	if (g_api.string_new_with_utf8_chars == nullptr || g_api.string_name_new_with_utf8_chars == nullptr ||
		g_api.get_variant_from_type_constructor == nullptr || g_api.variant_get_ptr_destructor == nullptr ||
		g_api.classdb_get_method_bind == nullptr || g_api.object_set_instance == nullptr) {
		return 0;
	}

	g_api.pba_default_ctor = g_api.variant_get_ptr_constructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
	g_api.string_dtor = g_api.variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
	g_api.string_name_dtor = g_api.variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
	g_api.pba_dtor = g_api.variant_get_ptr_destructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);

	g_api.variant_from_bool = g_api.get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_BOOL);
	g_api.variant_from_float = g_api.get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_FLOAT);
	g_api.variant_from_string = g_api.get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING);
	g_api.variant_from_string_name = g_api.get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
	g_api.variant_from_pba = g_api.get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	g_api.variant_from_object = g_api.get_variant_from_type_constructor(GDEXTENSION_VARIANT_TYPE_OBJECT);

	g_api.variant_to_int = g_api.get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_INT);
	g_api.variant_to_float = g_api.get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_FLOAT);
	g_api.variant_to_string = g_api.get_variant_to_type_constructor(GDEXTENSION_VARIANT_TYPE_STRING);

	{
		ScopedStringName sn_resize("resize");
		g_api.pba_resize_method = g_api.variant_get_ptr_builtin_method(
			GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY,
			sn_resize.cptr(),
			kHashPackedByteArrayResize
		);
	}

	{
		ScopedStringName sn_engine("Engine");
		ScopedStringName sn_reg("register_singleton");
		ScopedStringName sn_unreg("unregister_singleton");
		ScopedStringName sn_object("Object");
		ScopedStringName sn_call_deferred("call_deferred");
		ScopedStringName sn_notification("notification");

		g_api.mb_engine_register_singleton = g_api.classdb_get_method_bind(
			sn_engine.cptr(), sn_reg.cptr(), kHashEngineRegisterSingleton
		);
		g_api.mb_engine_unregister_singleton = g_api.classdb_get_method_bind(
			sn_engine.cptr(), sn_unreg.cptr(), kHashEngineUnregisterSingleton
		);
		g_api.mb_object_call_deferred = g_api.classdb_get_method_bind(
			sn_object.cptr(), sn_call_deferred.cptr(), kHashObjectCallDeferred
		);
		g_api.mb_object_notification = g_api.classdb_get_method_bind(
			sn_object.cptr(), sn_notification.cptr(), kHashObjectNotification
		);
	}

	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = nullptr;
	r_initialization->initialize = initialize_scanmon_extension;
	r_initialization->deinitialize = deinitialize_scanmon_extension;
	return 1;
}
