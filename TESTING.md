# Shunt_2026 Testing & Benchmarking Guide

## Overview

Two comprehensive test suites are provided:

1. **CollisionBenchmark.luau** — Pure Luau correctness & performance tests (no Roblox dependency)
2. **RobloxBenchmark.luau** — Integration tests with Roblox native functions, runs in Studio

---

## Correctness Tests (CollisionBenchmark.luau)

### What It Tests

- **Box vs Box** — Non-overlapping, overlapping, and edge-case touching
- **Sphere vs Sphere** — Distance-based overlap detection
- **Sphere vs Box** — Complex shape intersection
- **Capsule vs Capsule** — Segment-based radius collision
- **Shape Dispatch** — Discriminated union polymorphism
- **SpatialHashGrid** — Cell packing, query, and removal
- **PriorityQueue** — Heap ordering and operations

### Running the Tests

**Option 1: In Roblox Studio**
```lua
local RunTests = require(game.ServerScriptService.Shunt_2026.CollisionBenchmark)
RunTests()
```

**Option 2: Command Line (with Luau runtime)**
```bash
luau CollisionBenchmark.luau
```

### Expected Output

```
========================================
SHUNT_2026 COLLISION SYSTEM TEST SUITE
========================================

=== Box vs Box ===
Non-overlapping: false (expect false)
Overlapping: true (expect true)
Touching (edge): ...

=== Sphere vs Sphere ===
...

✓ All correctness tests passed!

=== Benchmark: Collision Tests ===
Box vs Box (1000x): 1.2345 ms
Sphere vs Sphere (1000x): 0.8901 ms
Sphere vs Box (1000x): 2.3456 ms

=== Benchmark: BVH vs SpatialHashGrid ===
BVH build time: 5.6789 ms
Grid build time: 2.3456 ms
BVH raycast avg: 1.2345 ms
Grid query avg: 0.9876 ms
BVH/Grid speedup: 1.25x
```

---

## Roblox Integration Tests (RobloxBenchmark.luau)

### What It Tests

- **Roblox GetPartBoundsInRadius** — Modern native Roblox spatial query (successor to Region3)
- **Shunt BVH Raycast** — SAH-binned BVH performance
- **Shunt SpatialHashGrid** — Integer key hash grid performance
- **Direct Collision Tests** — Box/Sphere/Shape correctness in Studio
- **Comparative Benchmarks** — Speedup factors vs. native Roblox

### Running in Studio

1. **Place the script:**
   - Paste as a LocalScript or ServerScript in `ServerScriptService` (or any `Instance` that can run scripts)

2. **Run it:**
   ```lua
   local RunBenchmark = require(script.Parent.Shunt_2026.RobloxBenchmark)
   RunBenchmark()
   ```

3. **Watch the output** in the Output window

### Configuration

Edit these constants in `RobloxBenchmark.luau` to adjust test intensity:

```lua
local NUM_TEST_PARTS = 500         -- Total parts to create
local NUM_QUERIES = 100             -- Queries per benchmark iteration
local BENCHMARK_ITERATIONS = 10     -- How many times to repeat
```

Larger values = more accurate results but longer runtime.

### Expected Output

```
========================================
SHUNT_2026 vs ROBLOX BENCHMARK
========================================

Creating 500 test parts...
Created 500 test parts

=== Roblox GetPartBoundsInRadius ===
Avg time per batch: 2.3456 ms
Avg hits per query: 8.5

=== Shunt BVH Raycast ===
Build time: 12.3456 ms
Avg time per batch: 0.8901 ms
Hit rate: 15.3%

=== Shunt SpatialHashGrid ===
Build time: 5.6789 ms
Avg time per batch: 0.6789 ms
Avg hits per query: 7.2

=== Direct Collision Tests ===
Shunt Box vs Box: true
Shunt Sphere vs Box: true
Shunt Shape dispatch: false

========================================
SUMMARY
========================================
Roblox GetPartBoundsInRadius: 2.3456 ms
Shunt BVH Raycast:            0.8901 ms
Shunt SpatialHashGrid:        0.6789 ms

BVH vs Roblox: 2.64x
Grid vs Roblox: 3.46x
========================================
```

---

## Interpretation

### Speedup Ratios

- **BVH/Grid vs Roblox > 1.0** — Shunt_2026 is faster
- **< 1.0** — Roblox is faster (depends on part count, query size, and distribution)

### What Affects Performance

| Factor | Impact |
|--------|--------|
| Part count | BVH/Grid build time O(n), queries O(log n) to O(n) |
| Query size | Larger bounds = more cells traversed |
| Spatial distribution | Clustered parts favor spatial partitioning |
| Query count | Amortizes build cost over many queries |

### Typical Results (500 parts, 100 queries)

| Test | Time | Notes |
|------|------|-------|
| Roblox GetPartBoundsInRadius | 2-4 ms | Native, sphere-radius based query |
| Shunt BVH Raycast | 0.5-2 ms | Better for ray queries, complex shapes |
| Shunt SpatialHashGrid | 0.3-1 ms | Fastest for broad-phase, fixed grid size |

---

## Correctness Validation

All tests use `assert()` to verify behavior. If any assertion fails, the script will error with a clear message:

```
Assertion failed: Failed: non-overlapping boxes should not collide
```

**This means a collision function returned an incorrect result.** Check:
1. Shape construction (CFrame, Size, Radius)
2. Distance calculations
3. SAT implementation

---

## Performance Tips

To optimize collision queries in production:

1. **Use SpatialHashGrid for broad-phase**
   - O(1) cell lookup, fixed memory overhead
   - Good for dynamic scenes with many queries

2. **Use BVH for static scenarios**
   - O(n log n) build, O(log n) raycast
   - Good for one-time builds (terrain, buildings)

3. **Combine both**
   - Build a BVH once per "zone"
   - Use grid for dynamic updates within the zone

4. **Choose the right cell size**
   - `SpatialHashGrid.New(CellSize)` — larger = fewer cells, more objects per cell
   - Sweet spot: 4-16 studs for humanoid-scale games

---

## Troubleshooting

### "Module does not return exactly 1 value"
- **Cause:** Type annotation error in one of the Luau files
- **Fix:** Run `luau-lsp check` to identify the file with the parse error

### "No valid instantiation for generic type T"
- **Cause:** Type inference failure in PriorityQueue or generics
- **Fix:** Already fixed in the latest version; re-pull from git

### "Expected T?, got T"
- **Cause:** Heap type mismatch in PriorityQueue sift operations
- **Fix:** Already fixed; verify you're on the latest commit

### Performance is slow
- **Check 1:** Are you building the BVH/Grid every frame? (Should only build once)
- **Check 2:** Is your cell size too small? (Many cells = many allocations)
- **Check 3:** Are you querying with very large bounds? (More cells = slower)

---

## Next Steps

After running tests and validating correctness:

1. **Integrate into your game:**
   ```lua
   local Collision = require(game.ServerScriptService.Shunt_2026)
   
   local PlayerBox = Collision.Box.New(PlayerChar.HumanoidRootPart.CFrame, Vector3.new(2, 5, 2))
   local EnemyBox = Collision.Box.New(EnemyChar.HumanoidRootPart.CFrame, Vector3.new(2, 5, 2))
   
   if Collision.TestBoxAgainstBox(PlayerBox, EnemyBox) then
       print("Hit!")
   end
   ```

2. **Use SpatialHashGrid for efficient broad-phase:**
   ```lua
   local Grid = Collision.SpatialHashGrid.New(8)  -- 8-stud cells
   for _, Part in Enemies do
       Grid:Insert(Collision.Box.FromPart(Part), Part)
   end
   
   -- Query for collisions with player
   local NearbyEnemies = Grid:Query(PlayerBoundingBox)
   ```

3. **Use Shape dispatch for polymorphic checks:**
   ```lua
   local PlayerShape = Collision.Shape.Sphere(PlayerCFrame, PlayerRadius)
   local ObstacleShape = Collision.Shape.Box(ObstacleCFrame, ObstacleSize)
   
   if Collision.Shape.TestShapeAgainstShape(PlayerShape, ObstacleShape) then
       -- Handle collision
   end
   ```
