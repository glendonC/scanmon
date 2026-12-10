"""Geodetic WGS84 -> local-ENU projection and 2D XZ computational geometry.

Coordinate Convention (Godot 4.7 right-handed local-ENU):
  +X = East (meters)
  +Y = Up (meters)
  +Z = South (meters, i.e. -North)
"""

from __future__ import annotations

import math
from collections import deque
from typing import Iterable, Sequence

# WGS84 ellipsoid constants
_WGS84_A = 6378137.0
_WGS84_F = 1.0 / 298.257223563
_WGS84_E2 = _WGS84_F * (2.0 - _WGS84_F)

Point2D = tuple[float, float]


def _geodetic_to_ecef(lat_deg: float, lon_deg: float) -> tuple[float, float, float]:
    lat = math.radians(lat_deg)
    lon = math.radians(lon_deg)
    sin_lat = math.sin(lat)
    cos_lat = math.cos(lat)
    sin_lon = math.sin(lon)
    cos_lon = math.cos(lon)
    n = _WGS84_A / math.sqrt(1.0 - _WGS84_E2 * sin_lat * sin_lat)
    x = n * cos_lat * cos_lon
    y = n * cos_lat * sin_lon
    z = n * (1.0 - _WGS84_E2) * sin_lat
    return x, y, z


class LocalEnuProjector:
    """Exact WGS84 ECEF -> local-ENU (x_east, z_south) projector."""

    def __init__(self, origin_lat: float, origin_lon: float) -> None:
        self.origin_lat = origin_lat
        self.origin_lon = origin_lon
        self._x0, self._y0, self._z0 = _geodetic_to_ecef(origin_lat, origin_lon)
        lat0 = math.radians(origin_lat)
        lon0 = math.radians(origin_lon)
        self._sin_lat0 = math.sin(lat0)
        self._cos_lat0 = math.cos(lat0)
        self._sin_lon0 = math.sin(lon0)
        self._cos_lon0 = math.cos(lon0)

    def project(self, lat_deg: float, lon_deg: float) -> Point2D:
        """Project WGS84 (lat, lon) to local-ENU (x_east, z_south) in meters."""
        x, y, z = _geodetic_to_ecef(lat_deg, lon_deg)
        dx = x - self._x0
        dy = y - self._y0
        dz = z - self._z0

        east = -self._sin_lon0 * dx + self._cos_lon0 * dy
        north = (
            -self._sin_lat0 * self._cos_lon0 * dx
            - self._sin_lat0 * self._sin_lon0 * dy
            + self._cos_lat0 * dz
        )
        return (east, -north)


def compute_fetch_bbox_wgs84(
    origins: Sequence[tuple[float, float]],
    half_extent_m: float,
    margin_m: float = 80.0,
) -> dict[str, float]:
    """Compute a conservative WGS84 bounding box covering all chunk centers + margin."""
    min_lat = min(lat for lat, _ in origins)
    max_lat = max(lat for lat, _ in origins)
    min_lon = min(lon for _, lon in origins)
    max_lon = max(lon for _, lon in origins)

    mean_lat = math.radians(0.5 * (min_lat + max_lat))
    sin_lat = math.sin(mean_lat)
    denom = math.sqrt(1.0 - _WGS84_E2 * sin_lat * sin_lat)
    m_rad = _WGS84_A * (1.0 - _WGS84_E2) / (denom ** 3)
    n_rad = _WGS84_A / denom

    meters_per_deg_lat = m_rad * math.pi / 180.0
    meters_per_deg_lon = n_rad * math.cos(mean_lat) * math.pi / 180.0

    pad_m = half_extent_m + margin_m
    d_lat = pad_m / meters_per_deg_lat
    d_lon = pad_m / meters_per_deg_lon

    return {
        "min_lat": round(min_lat - d_lat, 6),
        "max_lat": round(max_lat + d_lat, 6),
        "min_lon": round(min_lon - d_lon, 6),
        "max_lon": round(max_lon + d_lon, 6),
    }


def polygon_signed_area(ring: Sequence[Point2D]) -> float:
    """Shoelace signed area in (x, z) coordinates."""
    n = len(ring)
    if n < 3:
        return 0.0
    acc = 0.0
    for i in range(n):
        x1, z1 = ring[i]
        x2, z2 = ring[(i + 1) % n]
        acc += x1 * z2 - x2 * z1
    return 0.5 * acc


def polygon_area(ring: Sequence[Point2D]) -> float:
    return abs(polygon_signed_area(ring))


def polygon_centroid(ring: Sequence[Point2D]) -> Point2D:
    """Area-weighted centroid (falls back to vertex average if degenerate)."""
    n = len(ring)
    if n == 0:
        return (0.0, 0.0)
    signed_a = polygon_signed_area(ring)
    if abs(signed_a) < 1e-9:
        return (
            sum(p[0] for p in ring) / n,
            sum(p[1] for p in ring) / n,
        )
    cx = 0.0
    cz = 0.0
    for i in range(n):
        x1, z1 = ring[i]
        x2, z2 = ring[(i + 1) % n]
        cross = x1 * z2 - x2 * z1
        cx += (x1 + x2) * cross
        cz += (z1 + z2) * cross
    factor = 1.0 / (6.0 * signed_a)
    return (cx * factor, cz * factor)


def polygon_bounds(ring: Sequence[Point2D]) -> tuple[float, float, float, float]:
    xs = [p[0] for p in ring]
    zs = [p[1] for p in ring]
    return (min(xs), min(zs), max(xs), max(zs))


def dedupe_ring(ring: Sequence[Point2D], eps: float = 1e-4) -> list[Point2D]:
    """Strip consecutive duplicate vertices and redundant closing vertex."""
    pts: list[Point2D] = []
    eps2 = eps * eps
    for x, z in ring:
        if not pts:
            pts.append((x, z))
        else:
            dx = x - pts[-1][0]
            dz = z - pts[-1][1]
            if dx * dx + dz * dz > eps2:
                pts.append((x, z))
    while len(pts) >= 2:
        dx = pts[0][0] - pts[-1][0]
        dz = pts[0][1] - pts[-1][1]
        if dx * dx + dz * dz <= eps2:
            pts.pop()
        else:
            break
    return pts


def canonicalize_ring(ring: Sequence[Point2D]) -> list[Point2D]:
    """Deduplicate and enforce consistent Godot top-down CCW winding (+Y normal)."""
    pts = dedupe_ring(ring)
    if len(pts) < 3:
        return pts
    # In (x_east, z_south), cross((0,0,1), (1,0,0)) = (0,+1,0) has negative 2D shoelace area.
    if polygon_signed_area(pts) > 0.0:
        pts.reverse()
    return pts


def _clip_half_plane(
    poly: Sequence[Point2D],
    inside_fn,
    intersect_fn,
) -> list[Point2D]:
    if not poly:
        return []
    out: list[Point2D] = []
    prev = poly[-1]
    prev_in = inside_fn(prev)
    for curr in poly:
        curr_in = inside_fn(curr)
        if curr_in:
            if not prev_in:
                out.append(intersect_fn(prev, curr))
            out.append(curr)
        elif prev_in:
            out.append(intersect_fn(prev, curr))
        prev = curr
        prev_in = curr_in
    return out


def clip_polygon_aabb(
    ring: Sequence[Point2D],
    min_x: float,
    min_z: float,
    max_x: float,
    max_z: float,
) -> list[Point2D]:
    """Sutherland-Hodgman clip against axis-aligned rectangle [min_x, max_x] x [min_z, max_z]."""
    pts = dedupe_ring(ring)
    if len(pts) < 3:
        return []

    def intersect_x(p1: Point2D, p2: Point2D, bound_x: float) -> Point2D:
        dx = p2[0] - p1[0]
        if abs(dx) < 1e-12:
            return (bound_x, p1[1])
        t = (bound_x - p1[0]) / dx
        return (bound_x, p1[1] + t * (p2[1] - p1[1]))

    def intersect_z(p1: Point2D, p2: Point2D, bound_z: float) -> Point2D:
        dz = p2[1] - p1[1]
        if abs(dz) < 1e-12:
            return (p1[0], bound_z)
        t = (bound_z - p1[1]) / dz
        return (p1[0] + t * (p2[0] - p1[0]), bound_z)

    pts = _clip_half_plane(pts, lambda p: p[0] >= min_x, lambda a, b: intersect_x(a, b, min_x))
    pts = _clip_half_plane(pts, lambda p: p[0] <= max_x, lambda a, b: intersect_x(a, b, max_x))
    pts = _clip_half_plane(pts, lambda p: p[1] >= min_z, lambda a, b: intersect_z(a, b, min_z))
    pts = _clip_half_plane(pts, lambda p: p[1] <= max_z, lambda a, b: intersect_z(a, b, max_z))

    # Clamp against tiny floating-point overshoot
    clamped = [
        (min(max_x, max(min_x, x)), min(max_z, max(min_z, z)))
        for x, z in pts
    ]
    return canonicalize_ring(clamped)


def _point_to_segment_distance(p: Point2D, a: Point2D, b: Point2D) -> float:
    ax, az = a
    bx, bz = b
    px, pz = p
    dx = bx - ax
    dz = bz - az
    len2 = dx * dx + dz * dz
    if len2 < 1e-12:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / len2))
    proj_x = ax + t * dx
    proj_z = az + t * dz
    return math.hypot(px - proj_x, pz - proj_z)


def simplify_polygon_collinear(
    ring: Sequence[Point2D],
    collinear_tol_m: float = 0.20,
    min_edge_m: float = 0.20,
    min_area_retention: float = 0.96,
) -> list[Point2D]:
    """Prune nearly-collinear photogrammetric wall vertices while preserving corners & area."""
    pts = canonicalize_ring(ring)
    if len(pts) <= 3:
        return pts

    orig_area = polygon_area(pts)
    if orig_area < 1e-6:
        return pts

    # Pass 1: Remove backtrack spikes & micro-edges/collinear vertices iteratively
    # choosing the lowest-deviation vertex first (Visvalingam-Whyatt style) so
    # architectural setbacks and corners are preserved cleanly.
    work = list(pts)
    while len(work) > 3:
        best_idx = -1
        best_dev = float("inf")
        n = len(work)
        for i in range(n):
            a = work[(i - 1) % n]
            b = work[i]
            c = work[(i + 1) % n]
            dev = _point_to_segment_distance(b, a, c)
            edge_ab = math.hypot(b[0] - a[0], b[1] - a[1])
            edge_bc = math.hypot(c[0] - b[0], c[1] - b[1])
            if dev <= collinear_tol_m or min(edge_ab, edge_bc) < min_edge_m:
                if dev < best_dev:
                    best_dev = dev
                    best_idx = i
        if best_idx == -1:
            break
        candidate = work[:best_idx] + work[best_idx + 1 :]
        cand_area = polygon_area(candidate)
        if cand_area < orig_area * min_area_retention:
            # Stop pruning if removing even the smallest-deviation point alters area too much
            break
        work = candidate

    return canonicalize_ring(work)


def point_in_polygon(px: float, pz: float, ring: Sequence[Point2D]) -> bool:
    """Ray-casting point-in-polygon test (boundary-inclusive via small tolerance)."""
    n = len(ring)
    if n < 3:
        return False
    inside = False
    j = n - 1
    for i in range(n):
        xi, zi = ring[i]
        xj, zj = ring[j]
        if ((zi > pz) != (zj > pz)) and (
            px < (xj - xi) * (pz - zi) / ((zj - zi) + 1e-18) + xi
        ):
            inside = not inside
        j = i
    return inside


def _orient(a: Point2D, b: Point2D, c: Point2D) -> float:
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def _on_segment(a: Point2D, b: Point2D, p: Point2D, eps: float = 1e-9) -> bool:
    return (
        min(a[0], b[0]) - eps <= p[0] <= max(a[0], b[0]) + eps
        and min(a[1], b[1]) - eps <= p[1] <= max(a[1], b[1]) + eps
    )


def segments_intersect(a: Point2D, b: Point2D, c: Point2D, d: Point2D) -> bool:
    o1 = _orient(a, b, c)
    o2 = _orient(a, b, d)
    o3 = _orient(c, d, a)
    o4 = _orient(c, d, b)
    if (o1 > 0) != (o2 > 0) and (o3 > 0) != (o4 > 0):
        return True
    eps = 1e-9
    if abs(o1) <= eps and _on_segment(a, b, c):
        return True
    if abs(o2) <= eps and _on_segment(a, b, d):
        return True
    if abs(o3) <= eps and _on_segment(c, d, a):
        return True
    if abs(o4) <= eps and _on_segment(c, d, b):
        return True
    return False


def polygon_intersects_aabb(
    ring: Sequence[Point2D],
    min_x: float,
    min_z: float,
    max_x: float,
    max_z: float,
) -> bool:
    """Exact polygon vs axis-aligned rectangle intersection test."""
    if len(ring) < 3:
        return False
    p_min_x, p_min_z, p_max_x, p_max_z = polygon_bounds(ring)
    if p_max_x < min_x or p_min_x > max_x or p_max_z < min_z or p_min_z > max_z:
        return False

    # 1. Any polygon vertex inside AABB
    for x, z in ring:
        if min_x <= x <= max_x and min_z <= z <= max_z:
            return True

    # 2. Any AABB corner inside polygon
    corners: tuple[Point2D, ...] = (
        (min_x, min_z),
        (max_x, min_z),
        (max_x, max_z),
        (min_x, max_z),
    )
    for cx, cz in corners:
        if point_in_polygon(cx, cz, ring):
            return True

    # 3. Any polygon edge crosses any AABB edge
    box_edges = (
        (corners[0], corners[1]),
        (corners[1], corners[2]),
        (corners[2], corners[3]),
        (corners[3], corners[0]),
    )
    n = len(ring)
    for i in range(n):
        p1 = ring[i]
        p2 = ring[(i + 1) % n]
        for b1, b2 in box_edges:
            if segments_intersect(p1, p2, b1, b2):
                return True
    return False


def _largest_rectangle_in_mask(mask: list[list[bool]]) -> tuple[int, int, int, int, int]:
    """Find largest all-True axis-aligned rectangle (area, r0, c0, r1_excl, c1_excl)."""
    rows = len(mask)
    cols = len(mask[0]) if rows else 0
    heights = [0] * (cols + 1)
    best_area = 0
    best_rect = (0, 0, 0, 0, 0)

    for r in range(rows):
        row = mask[r]
        for c in range(cols):
            heights[c] = heights[c] + 1 if row[c] else 0
        heights[cols] = 0

        stack: list[int] = []
        for c in range(cols + 1):
            h = heights[c]
            while stack and heights[stack[-1]] > h:
                top_h = heights[stack.pop()]
                left = stack[-1] + 1 if stack else 0
                width = c - left
                area = top_h * width
                if area > best_area:
                    best_area = area
                    best_rect = (area, r - top_h + 1, left, r + 1, c)
            stack.append(c)

    return best_rect


def synthesize_walkable_zones(
    building_rings: Sequence[Sequence[Point2D]],
    park_rings: Sequence[Sequence[Point2D]],
    half_extent_m: float = 128.0,
    cell_size_m: float = 4.0,
    building_clearance_m: float = 0.5,
    min_courtyard_area_m2: float = 160.0,
    min_zone_area_m2: float = 32.0,
) -> list[dict[str, object]]:
    """Synthesize strictly non-overlapping data-driven walkable zones from negative space.

    Never reads visual meshes; derives directly from NYC parks & building footprints:
      1. Marks all grid cells overlapping any building (+ clearance) as BLOCKED.
      2. Discards small enclosed building courtyards (< min_courtyard_area_m2).
      3. Classifies remaining walkable cells into:
           - 'park_plaza' (inside NYC Parks polygons)
           - 'sidewalk' (adjacent <= 1 cell / 4m to building frontage or park perimeter)
           - 'crosswalk' (open street crossing corridors connecting sidewalks)
      4. Decomposes each class into strictly disjoint maximal rectangles.
    """
    grid_n = int(round((2.0 * half_extent_m) / cell_size_m))
    origin = -half_extent_m

    # Cell codes: 0 = open street, 1 = blocked (building), 2 = park_plaza, 3 = sidewalk, 4 = crosswalk
    grid: list[list[int]] = [[0] * grid_n for _ in range(grid_n)]

    # 1. Rasterize buildings with clearance margin
    for ring in building_rings:
        if len(ring) < 3:
            continue
        b_min_x, b_min_z, b_max_x, b_max_z = polygon_bounds(ring)
        c0 = max(0, int(math.floor((b_min_x - building_clearance_m - origin) / cell_size_m)))
        c1 = min(grid_n - 1, int(math.floor((b_max_x + building_clearance_m - origin) / cell_size_m)))
        r0 = max(0, int(math.floor((b_min_z - building_clearance_m - origin) / cell_size_m)))
        r1 = min(grid_n - 1, int(math.floor((b_max_z + building_clearance_m - origin) / cell_size_m)))
        for r in range(r0, r1 + 1):
            cz0 = origin + r * cell_size_m - building_clearance_m
            cz1 = origin + (r + 1) * cell_size_m + building_clearance_m
            for c in range(c0, c1 + 1):
                if grid[r][c] == 1:
                    continue
                cx0 = origin + c * cell_size_m - building_clearance_m
                cx1 = origin + (c + 1) * cell_size_m + building_clearance_m
                if polygon_intersects_aabb(ring, cx0, cz0, cx1, cz1):
                    grid[r][c] = 1

    # 2. Mark park plaza cells (open cells whose center is inside a park polygon)
    for ring in park_rings:
        if len(ring) < 3:
            continue
        p_min_x, p_min_z, p_max_x, p_max_z = polygon_bounds(ring)
        c0 = max(0, int(math.floor((p_min_x - origin) / cell_size_m)))
        c1 = min(grid_n - 1, int(math.floor((p_max_x - origin) / cell_size_m)))
        r0 = max(0, int(math.floor((p_min_z - origin) / cell_size_m)))
        r1 = min(grid_n - 1, int(math.floor((p_max_z - origin) / cell_size_m)))
        for r in range(r0, r1 + 1):
            cz = origin + (r + 0.5) * cell_size_m
            for c in range(c0, c1 + 1):
                if grid[r][c] == 1:
                    continue
                cx = origin + (c + 0.5) * cell_size_m
                if point_in_polygon(cx, cz, ring):
                    grid[r][c] = 2

    # 3. Drop tiny enclosed interior building courtyards (not touching border or park)
    visited = [[False] * grid_n for _ in range(grid_n)]
    cell_area = cell_size_m * cell_size_m
    min_courtyard_cells = max(1, int(math.ceil(min_courtyard_area_m2 / cell_area)))

    for r in range(grid_n):
        for c in range(grid_n):
            if grid[r][c] != 0 or visited[r][c]:
                continue
            comp: list[tuple[int, int]] = []
            touches_open_world = False
            q: deque[tuple[int, int]] = deque([(r, c)])
            visited[r][c] = True
            while q:
                cr, cc = q.popleft()
                comp.append((cr, cc))
                if cr == 0 or cr == grid_n - 1 or cc == 0 or cc == grid_n - 1:
                    touches_open_world = True
                for dr, dc in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    nr, nc = cr + dr, cc + dc
                    if 0 <= nr < grid_n and 0 <= nc < grid_n:
                        if grid[nr][nc] == 2:
                            touches_open_world = True
                        elif grid[nr][nc] == 0 and not visited[nr][nc]:
                            visited[nr][nc] = True
                            q.append((nr, nc))
            if not touches_open_world and len(comp) < min_courtyard_cells:
                for cr, cc in comp:
                    grid[cr][cc] = 1  # Exclude walled-in micro-courtyard

    # 4. Classify remaining open street cells into sidewalk vs crosswalk corridors
    for r in range(grid_n):
        for c in range(grid_n):
            if grid[r][c] != 0:
                continue
            adj_building_or_park = False
            for dr in (-1, 0, 1):
                for dc in (-1, 0, 1):
                    if dr == 0 and dc == 0:
                        continue
                    nr, nc = r + dr, c + dc
                    if 0 <= nr < grid_n and 0 <= nc < grid_n:
                        if grid[nr][nc] in (1, 2):
                            adj_building_or_park = True
                            break
                if adj_building_or_park:
                    break
            grid[r][c] = 3 if adj_building_or_park else 4

    # 5. Extract strictly disjoint maximal rectangles per class
    zones: list[dict[str, object]] = []
    min_rect_cells = max(1, int(math.ceil(min_zone_area_m2 / cell_area)))
    class_specs = (
        (2, "park_plaza"),
        (3, "sidewalk"),
        (4, "crosswalk"),
    )

    zone_counter = 0
    for code, kind in class_specs:
        mask = [[grid[r][c] == code for c in range(grid_n)] for r in range(grid_n)]
        while True:
            area_cells, r0, c0, r1, c1 = _largest_rectangle_in_mask(mask)
            if area_cells < min_rect_cells:
                break
            for r in range(r0, r1):
                for c in range(c0, c1):
                    mask[r][c] = False
            min_x = round(origin + c0 * cell_size_m, 3)
            max_x = round(origin + c1 * cell_size_m, 3)
            min_z = round(origin + r0 * cell_size_m, 3)
            max_z = round(origin + r1 * cell_size_m, 3)
            zone_counter += 1
            zones.append(
                {
                    "id": f"wz_{kind}_{zone_counter:03d}",
                    "kind": kind,
                    "bounds_xz": [min_x, min_z, max_x, max_z],
                }
            )

    return zones
