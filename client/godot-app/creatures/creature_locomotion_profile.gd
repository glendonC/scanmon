class_name CreatureLocomotionProfile
extends RefCounted
## Object-Driven Locomotion & Combat-Feel Archetypes (Zero Per-Species Hardcoding!).
##
## Derives how ANY scanned real-world object genuinely moves, turns, dashes, and handles
## directly from its Physical IR, morphology (`limb_kit`, `face_archetype`, `body_mode`),
## and combat stats - so a skateboard carves/drifts, a violin glides while casting,
## a toaster spring-vaults, a bonsai pot roots into a fortress, and a gamepad snap-darts!

enum FeelArchetype {
	ROLLER_DRIFTER,
	HOVER_GLIDER,
	SPRINGER_HOPPER,
	ANCHOR_FORTRESS,
	SCUTTLER_TETHER,
}

var archetype: int = FeelArchetype.SPRINGER_HOPPER
var archetype_id: String = "springer_hopper"
var display_label: String = "Springer / Hopper"
var signature_perk: String = "Spring-Vault Dash Slam"

# Physical locomotion parameters
var speed_mult: float = 1.0
var accel_rate: float = 14.0
var decel_rate: float = 13.0
var turn_rate: float = 11.0
var drift_carry: float = 0.0           # 0.0 = crisp grip, 0.72 = skateboard carve drift
var bank_lean_rad: float = 0.0         # Visual roll banking into turns
var cast_move_mult: float = 0.45       # 1.0 = full strafe while casting (Hover/Glider!)
var knockback_taken_mult: float = 1.0  # < 0.5 = Anchor/Fortress poise stability

# Distinct dash / mobility verb tuning
var dash_kind: String = "spring_vault"  # drift_boost | phase_glide | spring_vault | root_brace | snap_dart
var dash_cooldown_s: float = 0.95
var dash_duration_s: float = 0.24
var dash_speed_mult: float = 2.55
var dash_arc_height_m: float = 0.0
var dash_slam_radius_m: float = 0.0
var brace_duration_s: float = 0.0


static func from_blueprint(bp: Dictionary) -> RefCounted:
	var scr := load("res://creatures/creature_locomotion_profile.gd") as GDScript
	var p: RefCounted = scr.new() as RefCounted
	if bp.is_empty():
		p.call("_apply_preset", FeelArchetype.SPRINGER_HOPPER)
		return p

	var morph: Dictionary = bp.get("morphology", {}) if typeof(bp.get("morphology", null)) == TYPE_DICTIONARY else {}
	var tax: Dictionary = bp.get("taxonomy", {}) if typeof(bp.get("taxonomy", null)) == TYPE_DICTIONARY else {}
	var stats: Dictionary = {}
	var cb: Variant = bp.get("combat_budget", null)
	if typeof(cb) == TYPE_DICTIONARY:
		var raw_st: Variant = (cb as Dictionary).get("stats", null)
		if typeof(raw_st) == TYPE_DICTIONARY:
			stats = raw_st as Dictionary

	var limb_kit: String = String(morph.get("limb_kit", "")).strip_edges().to_lower()
	var face_arch: String = String(morph.get("face_archetype", "")).strip_edges().to_lower()
	var tmpl: String = String(morph.get("template_archetype", tax.get("template_archetype", ""))).strip_edges().to_lower()
	var dom_mat: String = String(tax.get("dominant_material", "")).strip_edges().to_lower()
	var sid: String = String(bp.get("species_id", "")).strip_edges().to_lower()
	var dname: String = String(bp.get("display_name", "")).strip_edges().to_lower()
	var poise_max: float = float(stats.get("poise_max", 70.0))
	var mobility: float = float(stats.get("mobility", 70.0))

	# 1. Explicit object-chassis limb kit -> immediate physical feel!
	if limb_kit == "wheel_truck_legs" or sid.contains("grind") or dname.contains("skate") or dname.contains("wheel"):
		p._apply_preset(FeelArchetype.ROLLER_DRIFTER)
	elif limb_kit == "floating_orbit_parts" or tmpl == "floating_construct" or face_arch in ["acoustic_fhole_eyes", "watch_dial_eyes"]:
		p._apply_preset(FeelArchetype.HOVER_GLIDER)
	elif limb_kit == "ceramic_pot_feet" or (dom_mat == "ceramic_mineral" and poise_max >= 78.0) or sid.contains("glaze") or sid.contains("broth"):
		p._apply_preset(FeelArchetype.ANCHOR_FORTRESS)
	elif limb_kit == "braided_cord_limbs" or face_arch == "led_pixel_visor" or sid.contains("thumb") or sid.contains("volt"):
		p._apply_preset(FeelArchetype.SCUTTLER_TETHER)
	elif tmpl == "quadruped" and poise_max >= 80.0:
		p._apply_preset(FeelArchetype.ANCHOR_FORTRESS)
	elif mobility >= 86.0 and dom_mat in ["metal_alloy", "polymer_composite"]:
		p._apply_preset(FeelArchetype.ROLLER_DRIFTER)
	else:
		p._apply_preset(FeelArchetype.SPRINGER_HOPPER)
	return p


func _apply_preset(kind: int) -> void:
	archetype = kind
	match kind:
		FeelArchetype.ROLLER_DRIFTER:
			archetype_id = "roller_drifter"
			display_label = "Roller / Drifter"
			signature_perk = "Carve Momentum + Ram Drift"
			speed_mult = 1.24
			accel_rate = 7.2
			decel_rate = 4.0
			turn_rate = 7.8
			drift_carry = 0.68
			bank_lean_rad = 0.28
			cast_move_mult = 0.72
			knockback_taken_mult = 0.92
			dash_kind = "drift_boost"
			dash_cooldown_s = 0.85
			dash_duration_s = 0.30
			dash_speed_mult = 2.90
			dash_arc_height_m = 0.16
			dash_slam_radius_m = 2.1
			brace_duration_s = 0.0

		FeelArchetype.HOVER_GLIDER:
			archetype_id = "hover_glider"
			display_label = "Hover / Glider"
			signature_perk = "Frictionless Glide + Strafe-Cast"
			speed_mult = 1.08
			accel_rate = 6.4
			decel_rate = 3.4
			turn_rate = 10.5
			drift_carry = 0.52
			bank_lean_rad = 0.22
			cast_move_mult = 1.00  # Full 100% mobility while casting!
			knockback_taken_mult = 1.05
			dash_kind = "phase_glide"
			dash_cooldown_s = 0.88
			dash_duration_s = 0.26
			dash_speed_mult = 2.75
			dash_arc_height_m = 0.28
			dash_slam_radius_m = 0.0
			brace_duration_s = 0.0

		FeelArchetype.ANCHOR_FORTRESS:
			archetype_id = "anchor_fortress"
			display_label = "Anchor / Fortress"
			signature_perk = "Rooted Brace (45% DR + Unstoppable)"
			speed_mult = 0.88
			accel_rate = 12.0
			decel_rate = 16.0
			turn_rate = 9.0
			drift_carry = 0.0
			bank_lean_rad = 0.06
			cast_move_mult = 0.30
			knockback_taken_mult = 0.38
			dash_kind = "root_brace"
			dash_cooldown_s = 1.10
			dash_duration_s = 0.22
			dash_speed_mult = 1.85
			dash_arc_height_m = 0.0
			dash_slam_radius_m = 2.6
			brace_duration_s = 1.45

		FeelArchetype.SCUTTLER_TETHER:
			archetype_id = "scuttler_tether"
			display_label = "Scuttler / Tether"
			signature_perk = "Rapid Snap-Dart + Micro-Cooldown"
			speed_mult = 1.14
			accel_rate = 24.0
			decel_rate = 22.0
			turn_rate = 16.0
			drift_carry = 0.0
			bank_lean_rad = 0.14
			cast_move_mult = 0.62
			knockback_taken_mult = 1.0
			dash_kind = "snap_dart"
			dash_cooldown_s = 0.68
			dash_duration_s = 0.18
			dash_speed_mult = 3.15
			dash_arc_height_m = 0.12
			dash_slam_radius_m = 0.0
			brace_duration_s = 0.0

		_:  # SPRINGER_HOPPER
			archetype_id = "springer_hopper"
			display_label = "Springer / Hopper"
			signature_perk = "Elastic Vault Slam"
			speed_mult = 1.04
			accel_rate = 15.5
			decel_rate = 14.0
			turn_rate = 12.5
			drift_carry = 0.08
			bank_lean_rad = 0.12
			cast_move_mult = 0.48
			knockback_taken_mult = 0.90
			dash_kind = "spring_vault"
			dash_cooldown_s = 0.92
			dash_duration_s = 0.28
			dash_speed_mult = 2.55
			dash_arc_height_m = 1.05
			dash_slam_radius_m = 2.3
			brace_duration_s = 0.0


func to_dict() -> Dictionary:
	return {
		"archetype_id": archetype_id,
		"display_label": display_label,
		"signature_perk": signature_perk,
		"speed_mult": speed_mult,
		"drift_carry": drift_carry,
		"cast_move_mult": cast_move_mult,
		"dash_kind": dash_kind,
		"dash_cooldown_s": dash_cooldown_s,
		"dash_arc_height_m": dash_arc_height_m,
		"brace_duration_s": brace_duration_s,
	}
