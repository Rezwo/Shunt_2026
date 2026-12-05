# Shunt

A collision-detection and geometric-query library for Roblox, implemented in Luau.

Shunt brings together primitive collision tests, convex queries, spatial acceleration structures, and debugging utilities behind a single module.

## Capabilities

### Collision primitives

The library includes geometry and collision support for:

- boxes;
- spheres;
- capsules;
- cylinders.

It provides intersection tests and, for supported pairs, penetration/contact information and ray-query operations.

### Convex collision

The implementation includes a convex support-function solver and a Separating Axis Theorem implementation. Primitive-specific routines use bounding-radius checks as an inexpensive rejection step before more expensive tests.

### Broadphase structures

Shunt contains several ways to reduce the number of candidate pairs:

- **Bounding Volume Hierarchy (BVH)**
- **Spatial hash grid**
- **Sweep and prune**
- **Priority queue utilities**

These structures are useful in different scene distributions and update patterns; benchmark them against the workload you actually need.

### Debugging and examples

The repository includes debug visualization, examples, a showcase, and benchmark scripts to make geometric behaviour easier to inspect.

## Example

The module exposes primitive constructors and broadphase utilities through its root module:

```lua
local Collision = require(path.to.Shunt)

local boxA = Collision.Box.New(
    CFrame.new(0, 0, 0),
    Vector3.new(4, 4, 4)
)

local boxB = Collision.Box.New(
    CFrame.new(3, 0, 0),
    Vector3.new(4, 4, 4)
)

local broadPhase = Collision.SweepAndPrune.New()
broadPhase:Insert(boxA, "A")
broadPhase:Insert(boxB, "B")

local candidatePairs = broadPhase:GetPairs()
```

The broadphase produces candidate pairs; use the relevant narrowphase test to determine actual geometric contact.

## Validation

`Tests.luau` contains regression checks for sweep-and-prune behaviour, pair generation, updates, duplicate insertion, and batch operations, alongside geometry-related cases.

`Benchmarks.luau` and `RobloxBenchmark.luau` provide benchmark entry points. Benchmark results depend on the Roblox runtime, hardware, scene shape, and object count; no universal performance claim is made here.

## Implementation notes

- Strict Luau annotations are used throughout the library.
- Native vector operations and Luau optimization directives are used in performance-sensitive paths.
- Broadphase and narrowphase responsibilities are kept separate.
- Debugging and visualization helpers are included alongside the core algorithms.

## Status

Shunt is an evolving project. Collision algorithms have edge cases involving degeneracy, near-contact geometry, and floating-point precision. Validate the specific shape combinations and query patterns required by your experience before using it as a production physics foundation.

## Repository

[Source code](https://github.com/Rezwo/Shunt_2026)
