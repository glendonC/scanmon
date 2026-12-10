extends RefCounted
## World content palette for the Local Tactical Map and the World Atlas 3D scenes.
##
## These are colors of the 3D world itself (habitat light pillars, district ground frames, avenue
## ribbons, live beacon pins, atlas sky, fog and sun, the cloud dive veil). They are content, not
## chrome: the 2D map chrome draws only from ScanmonDS. Kept here so `ui/nyc_map_intro.gd` stays a
## clean unified UI file.

const WHITE: Color = Color(1.0, 1.0, 1.0, 1.0)

# Habitat and district light pillars (3D)
const PILLAR_FOUNTAIN: Color = Color("#E85D35")
const PILLAR_ARCH: Color = Color("#E6A832")
const PILLAR_VOLTCOIL: Color = Color("#4B83E8")
const PILLAR_SOHO: Color = Color("#52C9E8")
const PILLAR_WEST_VILLAGE: Color = Color("#3CC88C")
const PILLAR_ASTOR: Color = Color("#8B7BF0")

# Live 3D beacon pins
const BEACON_TRAINER: Color = Color("#F5B041")
const BEACON_PEER: Color = Color("#34E89E")
const BEACON_SPIRE: Color = Color(0.96, 0.72, 0.28, 0.58)
const BEACON_DIAMOND: Color = Color(1.0, 0.86, 0.50, 0.96)
const BEACON_RING: Color = Color(0.96, 0.78, 0.36, 0.75)

# District ground frames and avenue ribbons
const FRAME_WEST_VILLAGE: Color = Color(0.31, 0.82, 0.61, 0.72)
const FRAME_AMBER: Color = Color(0.95, 0.60, 0.36, 0.80)
const FRAME_ASTOR: Color = Color(0.61, 0.48, 1.0, 0.74)
const FRAME_CYAN: Color = Color(0.32, 0.84, 0.98, 0.80)
const AVENUE: Color = Color(0.56, 0.90, 1.0, 0.62)
const SPINE: Color = Color(1.0, 0.78, 0.42, 0.85)
const RIBBON_VOLTCOIL: Color = Color(0.32, 0.66, 1.0, 0.90)
const RIBBON_WEST_VILLAGE: Color = Color(0.36, 0.86, 0.68, 0.82)
const RIBBON_ASTOR: Color = Color(0.68, 0.54, 1.0, 0.82)
const GROUND_BAND_BOTTOM: Color = Color(0.11, 0.17, 0.25, 1.0)
const GROUND_BAND_TOP: Color = Color(0.24, 0.42, 0.58, 1.0)

# Environment
const TACTICAL_FOG: Color = Color("#1A2B40")
const DEFAULT_FOG: Color = Color("#DCE8F2")
const DEFAULT_SUN: Color = Color("#FFF4E2")
const ATLAS_FOG: Color = Color("#F8CDA6")
const ATLAS_SUN: Color = Color("#FFDEB0")
const ATLAS_SKY_TOP: Color = Color("#3E6BC8")
const ATLAS_SKY_MID: Color = Color("#8AB6EE")
const ATLAS_SKY_HORIZON: Color = Color("#FFD6A8")
const ATLAS_GROUND_HORIZON: Color = Color("#F5C8A2")
const ATLAS_GROUND_BOTTOM: Color = Color("#9896C4")
const ATLAS_CLOUD_LIT: Color = Color("#FFF4DE")
const ATLAS_CLOUD_SHADOW: Color = Color("#989CC8")

# Warm cloud veil shown while diving through the cloud sea into a city
const CLOUD_DIVE_VEIL: Color = Color(1.0, 0.92, 0.80, 0.0)
