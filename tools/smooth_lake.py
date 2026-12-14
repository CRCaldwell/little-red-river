"""Smooth a lake outline for small icons (pure Python, no numpy).

Rasterize the shoreline, apply a morphological closing then a small opening
to merge creek arms into one shape, keep the largest blob, trace its edge with marching
squares, then simplify and round the corners with Chaikin smoothing.
"""
import math

def _raster(ring, x0, y0, cell, W, H):
    grid = [[0] * W for _ in range(H)]
    n = len(ring)
    for j in range(H):
        y = y0 + (j + 0.5) * cell
        xs = []
        for i in range(n):
            (ax, ay), (bx, by) = ring[i], ring[(i + 1) % n]
            if (ay <= y < by) or (by <= y < ay):
                xs.append(ax + (y - ay) * (bx - ax) / (by - ay))
        xs.sort()
        row = grid[j]
        for a, b in zip(xs[::2], xs[1::2]):
            i0 = max(0, int(math.ceil((a - x0) / cell - 0.5)))
            i1 = min(W - 1, int(math.floor((b - x0) / cell - 0.5)))
            for i in range(i0, i1 + 1):
                row[i] = 1
    return grid

def _disk(r):
    return [(dx, dy) for dy in range(-r, r + 1) for dx in range(-r, r + 1) if dx * dx + dy * dy <= r * r]

def _morph(grid, r, erode):
    H, W = len(grid), len(grid[0])
    off = _disk(r)
    out = [[0] * W for _ in range(H)]
    for j in range(H):
        for i in range(W):
            if erode:
                v = 1
                for dx, dy in off:
                    x, y = i + dx, j + dy
                    if not (0 <= x < W and 0 <= y < H) or not grid[y][x]:
                        v = 0; break
            else:
                v = 0
                for dx, dy in off:
                    x, y = i + dx, j + dy
                    if 0 <= x < W and 0 <= y < H and grid[y][x]:
                        v = 1; break
            out[j][i] = v
    return out

def _largest(grid):
    H, W = len(grid), len(grid[0])
    seen = [[0] * W for _ in range(H)]
    best = []
    for j in range(H):
        for i in range(W):
            if grid[j][i] and not seen[j][i]:
                comp, stack = [], [(i, j)]
                seen[j][i] = 1
                while stack:
                    x, y = stack.pop(); comp.append((x, y))
                    for nx, ny in ((x+1,y),(x-1,y),(x,y+1),(x,y-1)):
                        if 0 <= nx < W and 0 <= ny < H and grid[ny][nx] and not seen[ny][nx]:
                            seen[ny][nx] = 1; stack.append((nx, ny))
                if len(comp) > len(best):
                    best = comp
    out = [[0] * W for _ in range(H)]
    for x, y in best:
        out[y][x] = 1
    return out

def _trace(grid):
    """Outer boundary of a binary grid as a loop of cell-corner points."""
    H, W = len(grid), len(grid[0])
    g = lambda i, j: 1 if 0 <= i < W and 0 <= j < H and grid[j][i] else 0
    edges = {}
    for j in range(-1, H):
        for i in range(-1, W):
            # Directed edges with the filled cell on the left.
            if g(i, j) and not g(i, j - 1): edges[(i + 1, j)] = (i, j)          # top edge, going left
            if g(i, j) and not g(i, j + 1): edges[(i, j + 1)] = (i + 1, j + 1)  # bottom edge, going right
            if g(i, j) and not g(i - 1, j): edges[(i, j)] = (i, j + 1)          # left edge, going down
            if g(i, j) and not g(i + 1, j): edges[(i + 1, j + 1)] = (i + 1, j)  # right edge, going up
    loops = []
    while edges:
        start, _ = next(iter(edges.items()))
        loop, p = [start], edges.pop(start)
        while p != start and p in edges:
            loop.append(p); p = edges.pop(p)
        loops.append(loop)
    return max(loops, key=len) if loops else []

def chaikin(ring, n=2):
    for _ in range(n):
        out = []
        for i in range(len(ring)):
            (ax, ay), (bx, by) = ring[i], ring[(i + 1) % len(ring)]
            out += [(0.75 * ax + 0.25 * bx, 0.75 * ay + 0.25 * by), (0.25 * ax + 0.75 * bx, 0.25 * ay + 0.75 * by)]
        ring = out
    return ring

def smooth_lake(ring, simplify, cells=260, close_frac=0.03, open_frac=0.006, target=90):
    """ring: [(lon, lat)]. Returns a smoothed ring in lon/lat."""
    k = math.cos(math.radians(sum(p[1] for p in ring) / len(ring)))
    pts = [(x * k, y) for x, y in ring]                      # equal-area-ish units
    xs, ys = [p[0] for p in pts], [p[1] for p in pts]
    span = max(max(xs) - min(xs), max(ys) - min(ys))
    cell = span / cells
    pad = 6
    x0, y0 = min(xs) - pad * cell, min(ys) - pad * cell
    W = int((max(xs) - x0) / cell) + pad + 1
    H = int((max(ys) - y0) / cell) + pad + 1
    grid = _raster(pts, x0, y0, cell, W, H)
    # Closing (grow, then shrink) fills the gaps between creek arms so the lake
    # reads as one shape; a small opening then trims the leftover whiskers.
    rc = max(1, round(cells * close_frac))
    grid = _morph(_morph(grid, rc, False), rc, True)
    ro = max(1, round(cells * open_frac))
    grid = _largest(_morph(_morph(grid, ro, True), ro, False))
    loop = _trace(grid)
    if not loop:
        return ring
    out = [((x0 + i * cell) / k, y0 + j * cell) for i, j in loop]
    out = simplify(out, target)
    return chaikin(out, 2)
