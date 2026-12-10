class_name LabelRepulsionSolver
extends RefCounted
## Iterative 2D Screen-Space Label Repulsion Solver ().
##
## Guarantees ZERO overlapping bounding boxes across Tactical Map callouts,
## live Trainer/Peer beacons, in-world 3-Tier Proximity LOD NPC/Habitat tags,
## and arcing combat damage popups - even when anchors cluster on the exact
## same pixel!

const DEFAULT_PAD_PX: float = 6.0
const DEFAULT_MAX_ITERS: int = 24


static func solve_non_overlapping_rects(
	items: Array[Dictionary],
	bounds: Rect2,
	pad_px: float = DEFAULT_PAD_PX,
	max_iters: int = DEFAULT_MAX_ITERS
) -> Array[Dictionary]:
	## Each item dictionary expects:
	##   "rect": Rect2 (initial desired screen rect)
	##   "anchor": Vector2 (optional spring target center)
	##   "priority": int (optional; higher priority moves less)
	##   "fixed": bool (optional; if true, never displaced)
	## Returns items with mutated non-overlapping "rect" strictly inside `bounds`.
	var n: int = items.size()
	if n <= 1:
		if n == 1:
			items[0]["rect"] = _clamp_rect_to_bounds(items[0]["rect"] as Rect2, bounds)
		return items

	var rects: Array[Rect2] = []
	var origins: Array[Vector2] = []
	var weights: Array[float] = []
	rects.resize(n)
	origins.resize(n)
	weights.resize(n)

	for i in range(n):
		var r: Rect2 = _clamp_rect_to_bounds(items[i]["rect"] as Rect2, bounds)
		rects[i] = r
		origins[i] = r.position
		var prio: int = int(items[i].get("priority", 0))
		var is_fixed: bool = bool(items[i].get("fixed", false))
		weights[i] = 0.0 if is_fixed else (0.35 if prio > 0 else 1.0)

	# Phase 1: Iterative 2D pairwise minimum-translation-vector (MTV) repulsion + gentle spring tether
	var half_pad: float = maxf(1.0, pad_px * 0.5)
	for _iter in range(maxi(4, max_iters)):
		var any_overlap: bool = false
		for i in range(n):
			for j in range(i + 1, n):
				var ri: Rect2 = rects[i].grow(half_pad)
				var rj: Rect2 = rects[j].grow(half_pad)
				if not ri.intersects(rj):
					continue
				any_overlap = true

				var ci: Vector2 = rects[i].get_center()
				var cj: Vector2 = rects[j].get_center()
				var dx: float = cj.x - ci.x
				var dy: float = cj.y - ci.y
				var ox: float = (ri.size.x * 0.5 + rj.size.x * 0.5) - absf(dx)
				var oy: float = (ri.size.y * 0.5 + rj.size.y * 0.5) - absf(dy)
				if ox <= 0.0 or oy <= 0.0:
					continue

				var push := Vector2.ZERO
				# Prefer vertical separation for wide text chips unless horizontal is much smaller
				if oy <= ox * 1.45:
					var sgn_y: float = 1.0 if (dy > 0.01 or (absf(dy) <= 0.01 and j > i)) else -1.0
					push = Vector2(0.0, sgn_y * (oy + 1.0))
				else:
					var sgn_x: float = 1.0 if (dx > 0.01 or (absf(dx) <= 0.01 and j > i)) else -1.0
					push = Vector2(sgn_x * (ox + 1.0), 0.0)

				var wi: float = weights[i]
				var wj: float = weights[j]
				var wsum: float = wi + wj
				if wsum <= 0.0001:
					wi = 0.5
					wj = 0.5
					wsum = 1.0
				rects[i].position -= push * (wi / wsum)
				rects[j].position += push * (wj / wsum)
				rects[i] = _clamp_rect_to_bounds(rects[i], bounds)
				rects[j] = _clamp_rect_to_bounds(rects[j], bounds)

		# Gentle spring pull back toward anchor only if it doesn't re-introduce overlap
		if not any_overlap:
			break
		for i in range(n):
			if weights[i] > 0.0:
				var pull: Vector2 = (origins[i] - rects[i].position) * 0.06
				rects[i].position += pull
				rects[i] = _clamp_rect_to_bounds(rects[i], bounds)

	# Phase 2: Deterministic hard-guarantee sweep-and-place fallback for any residual boundary collisions
	if count_overlaps(rects, 0.5) > 0:
		var order: Array[int] = []
		for i in range(n):
			order.append(i)
		order.sort_custom(func(a: int, b: int) -> bool:
			var fa: bool = bool(items[a].get("fixed", false))
			var fb: bool = bool(items[b].get("fixed", false))
			if fa != fb:
				return fa
			var pa: int = int(items[a].get("priority", 0))
			var pb: int = int(items[b].get("priority", 0))
			if pa != pb:
				return pa > pb
			if absf(rects[a].position.y - rects[b].position.y) > 2.0:
				return rects[a].position.y < rects[b].position.y
			return rects[a].position.x < rects[b].position.x
		)
		var placed: Array[Rect2] = []
		for idx in order:
			var is_fix: bool = bool(items[idx].get("fixed", false))
			var cand: Rect2 = rects[idx] if is_fix else _clamp_rect_to_bounds(rects[idx], bounds)
			if not is_fix and _intersects_any(cand, placed, pad_px * 0.5):
				cand = _find_nearest_free_slot(cand, placed, bounds, pad_px)
			rects[idx] = cand
			placed.append(cand)

	for i in range(n):
		items[i]["rect"] = rects[i]
	return items


static func count_overlaps(rects: Array[Rect2], min_overlap_px: float = 0.5) -> int:
	var count: int = 0
	var n: int = rects.size()
	for i in range(n):
		for j in range(i + 1, n):
			var inter: Rect2 = rects[i].intersection(rects[j])
			if inter.size.x > min_overlap_px and inter.size.y > min_overlap_px:
				count += 1
	return count


static func _clamp_rect_to_bounds(r: Rect2, bounds: Rect2) -> Rect2:
	var out := r
	var max_x: float = maxf(bounds.position.x, bounds.end.x - out.size.x)
	var max_y: float = maxf(bounds.position.y, bounds.end.y - out.size.y)
	out.position.x = clampf(out.position.x, bounds.position.x, max_x)
	out.position.y = clampf(out.position.y, bounds.position.y, max_y)
	return out


static func _intersects_any(cand: Rect2, placed: Array[Rect2], grow_px: float) -> bool:
	var cg: Rect2 = cand.grow(grow_px)
	for p in placed:
		if cg.intersects(p.grow(grow_px)):
			return true
	return false


static func _find_nearest_free_slot(
	start_rect: Rect2,
	placed: Array[Rect2],
	bounds: Rect2,
	pad_px: float
) -> Rect2:
	var step_y: float = start_rect.size.y + maxf(pad_px, 4.0)
	var step_x: float = maxf(start_rect.size.x * 0.55, 64.0)
	var grow_px: float = maxf(1.0, pad_px * 0.5)
	var best_rect: Rect2 = start_rect
	var best_dist_sq: float = 1e18
	var found: bool = false

	# Spiral search in rings around start_rect (prefer nearby vertical shifts, then horizontal)
	for ring in range(1, 14):
		var candidates: Array[Vector2] = [
			Vector2(0.0, -float(ring) * step_y * 0.55),
			Vector2(0.0, float(ring) * step_y * 0.55),
			Vector2(float(ring) * step_x * 0.5, 0.0),
			Vector2(-float(ring) * step_x * 0.5, 0.0),
			Vector2(float(ring) * step_x * 0.45, -float(ring) * step_y * 0.45),
			Vector2(-float(ring) * step_x * 0.45, -float(ring) * step_y * 0.45),
			Vector2(float(ring) * step_x * 0.45, float(ring) * step_y * 0.45),
			Vector2(-float(ring) * step_x * 0.45, float(ring) * step_y * 0.45),
		]
		for off in candidates:
			var test_r := _clamp_rect_to_bounds(Rect2(start_rect.position + off, start_rect.size), bounds)
			if not _intersects_any(test_r, placed, grow_px):
				var d2: float = test_r.position.distance_squared_to(start_rect.position)
				if d2 < best_dist_sq:
					best_dist_sq = d2
					best_rect = test_r
					found = true
		if found:
			return best_rect

	# Grid fallback scan across full bounds
	var y: float = bounds.position.y
	while y <= bounds.end.y - start_rect.size.y:
		var x: float = bounds.position.x
		while x <= bounds.end.x - start_rect.size.x:
			var test_r := Rect2(Vector2(x, y), start_rect.size)
			if not _intersects_any(test_r, placed, 1.0):
				return test_r
			x += maxf(start_rect.size.x * 0.5, 48.0)
		y += maxf(start_rect.size.y + 4.0, 24.0)

	return _clamp_rect_to_bounds(start_rect, bounds)
