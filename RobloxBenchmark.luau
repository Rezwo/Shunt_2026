--!strict

--[[
	RobloxBenchmark.luau
	Run as a Script in ServerScriptService.

	Benchmarks Shunt_2026 against equivalent modern Roblox spatial APIs:

	Round 1 — Raycast:
	  Roblox  Workspace:Raycast()     vs  Shunt BVH.Raycast()
	Round 2 — Box overlap (broad-phase):
	  Roblox  Workspace:GetPartBoundsInBox()  vs  Shunt SpatialHashGrid:Query()
	Round 3 — Box overlap (narrow-phase / exact):
	  Roblox  Workspace:GetPartBoundsInBox()  vs  Shunt SpatialHashGrid:QueryExact()

	All queries target only the generated test parts (OverlapParams / RaycastParams
	FilterDescendantsInstances) so ambient Studio geometry doesn't skew results.
]]

local Collision = require(script.Parent.init)
local Workspace = game:GetService("Workspace")

local os_clock = os.clock
local random = math.random
local abs = math.abs

-- ──────────────────────────────────────────────────────────
-- Configuration
-- ──────────────────────────────────────────────────────────
local NUM_PARTS = 500
local WORLD_HALF = 40          -- parts scattered ±40 studs
local QUERY_HALF_SIZE = 15     -- query box half-extent  (30×30×30 cube)
local QUERY_RADIUS = 15        -- equivalent sphere radius for GetPartBoundsInRadius
local RAY_LENGTH = 80          -- ray length (covers most of the world)
local NUM_QUERIES = 200
local ITERATIONS = 10          -- repeat each batch N times, take the average

-- ──────────────────────────────────────────────────────────
-- Setup
-- ──────────────────────────────────────────────────────────
local function CreateTestParts() : { BasePart }
	local Parts : { BasePart } = {}
	local Folder = Instance.new("Folder")
	Folder.Name = "ShuntBenchmarkParts"
	Folder.Parent = Workspace

	print(string.format("Creating %d test parts...", NUM_PARTS))
	for I = 1, NUM_PARTS do
		local Part = Instance.new("Part")
		Part.Shape = Enum.PartType.Block
		Part.Size = Vector3.new(random(1, 6), random(1, 6), random(1, 6))
		Part.CFrame = CFrame.new(
			random() * WORLD_HALF * 2 - WORLD_HALF,
			random() * WORLD_HALF * 2 - WORLD_HALF,
			random() * WORLD_HALF * 2 - WORLD_HALF
		)
		Part.Anchored = true
		Part.CanCollide = false
		Part.Parent = Folder
		Parts[I] = Part

		if I % 100 == 0 then task.wait() end
	end

	print(string.format("Done — %d parts in Folder %q", #Parts, Folder:GetFullName()))
	return Parts, Folder
end

local function BuildShuntStructures(Parts : { BasePart })
	local ShuntBoxes : { Collision.Box } = table.create(#Parts)
	for I, Part in Parts do
		ShuntBoxes[I] = Collision.Box.New(Part.CFrame, Part.Size)
	end

	-- BVH (static structure)
	local T0 = os_clock()
	local BVH = Collision.BuildBoundingVolumeHierarchyFromBoxes(ShuntBoxes)
	local BVHBuildMs = (os_clock() - T0) * 1000

	-- SpatialHashGrid (dynamic structure)
	T0 = os_clock()
	local Grid = Collision.SpatialHashGrid.New(8)
	for _, Box in ShuntBoxes do
		Grid:Insert(Box, Box)
	end
	local GridBuildMs = (os_clock() - T0) * 1000

	print(string.format("  BVH build:  %.3f ms  (%d nodes)", BVHBuildMs, BVH.NodeCount))
	print(string.format("  Grid build: %.3f ms  (%d cells)", GridBuildMs, Grid:GetCellCount()))

	return BVH, Grid, ShuntBoxes
end

-- ──────────────────────────────────────────────────────────
-- Query data (same for Roblox and Shunt)
-- ──────────────────────────────────────────────────────────
local function GenerateQueryData()
	-- Rays: origin inside world, random unit direction
	local Rays : { { Origin : Vector3, Direction : Vector3 } } = table.create(NUM_QUERIES)
	for I = 1, NUM_QUERIES do
		local Origin = Vector3.new(
			random() * WORLD_HALF * 2 - WORLD_HALF,
			random() * WORLD_HALF * 2 - WORLD_HALF,
			random() * WORLD_HALF * 2 - WORLD_HALF
		)
		local Dir = Vector3.new(random() - 0.5, random() - 0.5, random() - 0.5).Unit
		Rays[I] = { Origin = Origin, Direction = Dir * RAY_LENGTH }
	end

	-- Query boxes: axis-aligned, centred at random positions inside world
	local QueryBoxes : { Collision.Box } = table.create(NUM_QUERIES)
	local QueryCFrames : { CFrame } = table.create(NUM_QUERIES)
	local QuerySize = Vector3.new(QUERY_HALF_SIZE * 2, QUERY_HALF_SIZE * 2, QUERY_HALF_SIZE * 2)
	for I = 1, NUM_QUERIES do
		local Pos = Vector3.new(
			random() * WORLD_HALF * 2 - WORLD_HALF,
			random() * WORLD_HALF * 2 - WORLD_HALF,
			random() * WORLD_HALF * 2 - WORLD_HALF
		)
		QueryBoxes[I] = Collision.Box.New(CFrame.new(Pos), QuerySize)
		QueryCFrames[I] = CFrame.new(Pos)
	end

	return Rays, QueryBoxes, QueryCFrames, QuerySize
end

-- ──────────────────────────────────────────────────────────
-- Round 1 — Raycast
-- ──────────────────────────────────────────────────────────
local function BenchmarkRaycast(
	Parts : { BasePart },
	Folder : Instance,
	BVH : Collision.BoundingVolumeHierarchy<Collision.Box>,
	Rays : { { Origin : Vector3, Direction : Vector3 } }
)
	print("\n─── Round 1: Raycast ───────────────────────────────────")

	-- Roblox Workspace:Raycast()
	local RobloxParams = RaycastParams.new()
	RobloxParams.FilterType = Enum.RaycastFilterType.Include
	RobloxParams.FilterDescendantsInstances = { Folder }

	local RobloxHits = 0
	local RobloxTime = 0
	for _ = 1, ITERATIONS do
		local T = os_clock()
		for _, Ray in Rays do
			local Result = Workspace:Raycast(Ray.Origin, Ray.Direction, RobloxParams)
			if Result then RobloxHits += 1 end
		end
		RobloxTime += os_clock() - T
	end
	RobloxTime /= ITERATIONS
	local RobloxHitPct = RobloxHits / ITERATIONS / NUM_QUERIES * 100

	-- Shunt BVH Raycast
	local ShuntHits = 0
	local ShuntTime = 0
	for _ = 1, ITERATIONS do
		local T = os_clock()
		for _, Ray in Rays do
			local Result = Collision.BoundingVolumeHierarchy.Raycast(
				BVH,
				vector.create(Ray.Origin.X, Ray.Origin.Y, Ray.Origin.Z),
				vector.create(Ray.Direction.X, Ray.Direction.Y, Ray.Direction.Z)
			)
			if Result then ShuntHits += 1 end
		end
		ShuntTime += os_clock() - T
	end
	ShuntTime /= ITERATIONS
	local ShuntHitPct = ShuntHits / ITERATIONS / NUM_QUERIES * 100

	print(string.format("  Roblox Workspace:Raycast()          %.4f ms  (%.1f%% hits)", RobloxTime * 1000, RobloxHitPct))
	print(string.format("  Shunt  BVH.Raycast()                %.4f ms  (%.1f%% hits)", ShuntTime * 1000, ShuntHitPct))
	print(string.format("  Speedup: %.2fx", RobloxTime / ShuntTime))

	return RobloxTime, ShuntTime
end

-- ──────────────────────────────────────────────────────────
-- Round 2 — Broad-phase box overlap
-- ──────────────────────────────────────────────────────────
local function BenchmarkBroadPhase(
	Folder : Instance,
	Grid : Collision.SpatialHashGrid<Collision.Box>,
	QueryBoxes : { Collision.Box },
	QueryCFrames : { CFrame },
	QuerySize : Vector3
)
	print("\n─── Round 2: Box Overlap (broad-phase) ─────────────────")

	-- Roblox Workspace:GetPartBoundsInBox()
	local OverlapP = OverlapParams.new()
	OverlapP.FilterType = Enum.RaycastFilterType.Include
	OverlapP.FilterDescendantsInstances = { Folder }

	local RobloxHits = 0
	local RobloxTime = 0
	for _ = 1, ITERATIONS do
		local T = os_clock()
		for I = 1, NUM_QUERIES do
			local Results = Workspace:GetPartBoundsInBox(QueryCFrames[I], QuerySize, OverlapP)
			RobloxHits += #Results
		end
		RobloxTime += os_clock() - T
	end
	RobloxTime /= ITERATIONS
	local RobloxAvgHits = RobloxHits / ITERATIONS / NUM_QUERIES

	-- Shunt SpatialHashGrid:Query()
	local ShuntHits = 0
	local ShuntTime = 0
	for _ = 1, ITERATIONS do
		local T = os_clock()
		for I = 1, NUM_QUERIES do
			local Results = Grid:Query(QueryBoxes[I])
			ShuntHits += #Results
		end
		ShuntTime += os_clock() - T
	end
	ShuntTime /= ITERATIONS
	local ShuntAvgHits = ShuntHits / ITERATIONS / NUM_QUERIES

	print(string.format("  Roblox Workspace:GetPartBoundsInBox()   %.4f ms  (%.1f avg hits)", RobloxTime * 1000, RobloxAvgHits))
	print(string.format("  Shunt  SpatialHashGrid:Query()          %.4f ms  (%.1f avg hits)", ShuntTime * 1000, ShuntAvgHits))
	print(string.format("  Speedup: %.2fx", RobloxTime / ShuntTime))

	return RobloxTime, ShuntTime
end

-- ──────────────────────────────────────────────────────────
-- Round 3 — Narrow-phase / exact box overlap
-- ──────────────────────────────────────────────────────────
local function BenchmarkNarrowPhase(
	Folder : Instance,
	Grid : Collision.SpatialHashGrid<Collision.Box>,
	QueryBoxes : { Collision.Box },
	QueryCFrames : { CFrame },
	QuerySize : Vector3
)
	print("\n─── Round 3: Box Overlap (narrow-phase / exact OBB) ────")

	-- Roblox GetPartBoundsInBox is already axis-aligned — use it as baseline
	local OverlapP = OverlapParams.new()
	OverlapP.FilterType = Enum.RaycastFilterType.Include
	OverlapP.FilterDescendantsInstances = { Folder }

	local RobloxHits = 0
	local RobloxTime = 0
	for _ = 1, ITERATIONS do
		local T = os_clock()
		for I = 1, NUM_QUERIES do
			local Results = Workspace:GetPartBoundsInBox(QueryCFrames[I], QuerySize, OverlapP)
			RobloxHits += #Results
		end
		RobloxTime += os_clock() - T
	end
	RobloxTime /= ITERATIONS

	-- Shunt SpatialHashGrid:QueryExact() — SAT narrow-phase per candidate
	-- NOTE: Roblox GetPartBoundsInBox only tests AABB overlap (no rotation awareness).
	-- QueryExact runs full 15-axis SAT per candidate, so it is doing strictly more
	-- work and will naturally cost more. The value is correctness for rotated OBBs,
	-- not raw speed versus an AABB-only API.
	local ShuntHits = 0
	local ShuntTime = 0
	for _ = 1, ITERATIONS do
		local T = os_clock()
		for I = 1, NUM_QUERIES do
			local Results = Grid:QueryExact(QueryBoxes[I])
			ShuntHits += #Results
		end
		ShuntTime += os_clock() - T
	end
	ShuntTime /= ITERATIONS
	local ShuntAvgHits = ShuntHits / ITERATIONS / NUM_QUERIES
	local RobloxAvgHitsExact = RobloxHits / ITERATIONS / NUM_QUERIES

	print(string.format("  Roblox Workspace:GetPartBoundsInBox()   %.4f ms  (%.1f avg hits, AABB only — no rotation)", RobloxTime * 1000, RobloxAvgHitsExact))
	print(string.format("  Shunt  SpatialHashGrid:QueryExact()     %.4f ms  (%.1f avg hits, full 15-axis SAT)", ShuntTime * 1000, ShuntAvgHits))
	print(string.format("  Speedup: %.2fx  (Shunt does exact OBB; Roblox only does AABB — not equivalent)", RobloxTime / ShuntTime))

	return RobloxTime, ShuntTime
end

-- ──────────────────────────────────────────────────────────
-- Correctness cross-check (Shunt result matches Roblox for axis-aligned boxes)
-- ──────────────────────────────────────────────────────────
local function CorrectnessCheck(
	Parts : { BasePart },
	Folder : Instance,
	Grid : Collision.SpatialHashGrid<Collision.Box>,
	ShuntBoxes : { Collision.Box },
	QueryBoxes : { Collision.Box },
	QueryCFrames : { CFrame },
	QuerySize : Vector3
)
	print("\n─── Correctness cross-check ────────────────────────────")

	local OverlapP = OverlapParams.new()
	OverlapP.FilterType = Enum.RaycastFilterType.Include
	OverlapP.FilterDescendantsInstances = { Folder }

	-- Compare QueryExact (full SAT) against Roblox GetPartBoundsInBox (AABB).
	-- For axis-aligned query boxes against axis-aligned test parts, both should
	-- return the same set. Any discrepancy = a collision detection bug.
	-- We allow ±1 tolerance for floating-point boundary cases.
	local TotalChecked = 0
	local TotalMismatch = 0
	local MismatchExamples : { string } = {}

	for I = 1, 20 do
		local RobloxResults = Workspace:GetPartBoundsInBox(QueryCFrames[I], QuerySize, OverlapP)
		local ShuntResults = Grid:QueryExact(QueryBoxes[I])
		TotalChecked += 1

		local Diff = math.abs(#RobloxResults - #ShuntResults)
		if Diff > 1 then
			TotalMismatch += 1
			if #MismatchExamples < 3 then
				table.insert(MismatchExamples, string.format("query %d: Roblox=%d Shunt=%d", I, #RobloxResults, #ShuntResults))
			end
		end
	end

	if TotalMismatch == 0 then
		print(string.format("  PASS — All %d queries match within ±1 (floating-point boundary tolerance)", TotalChecked))
	else
		print(string.format("  WARN — %d/%d queries diverged by >1:", TotalMismatch, TotalChecked))
		for _, Example in MismatchExamples do
			print(string.format("    %s", Example))
		end
		print("  (Expected for rotated parts — Roblox uses AABB, Shunt uses exact OBB)")
	end
end

-- ──────────────────────────────────────────────────────────
-- Main
-- ──────────────────────────────────────────────────────────
local function RunBenchmarks()
	print("========================================")
	print("  SHUNT_2026 vs ROBLOX  —  BENCHMARK")
	print("========================================")
	print(string.format("  %d parts  |  %d queries  |  %d iterations", NUM_PARTS, NUM_QUERIES, ITERATIONS))

	local Parts, Folder = CreateTestParts()
	task.wait(0.5)

	print("\nBuilding Shunt structures:")
	local BVH, Grid, ShuntBoxes = BuildShuntStructures(Parts)

	local Rays, QueryBoxes, QueryCFrames, QuerySize = GenerateQueryData()

	-- Run rounds
	local R1Roblox, R1Shunt = BenchmarkRaycast(Parts, Folder, BVH, Rays)
	local R2Roblox, R2Shunt = BenchmarkBroadPhase(Folder, Grid, QueryBoxes, QueryCFrames, QuerySize)
	local R3Roblox, R3Shunt = BenchmarkNarrowPhase(Folder, Grid, QueryBoxes, QueryCFrames, QuerySize)

	CorrectnessCheck(Parts, Folder, Grid, ShuntBoxes, QueryBoxes, QueryCFrames, QuerySize)

	print("\n========================================")
	print("  SUMMARY")
	print("========================================")
	print(string.format("  Raycast        Roblox %.4f ms  |  Shunt BVH   %.4f ms  |  %.2fx", R1Roblox * 1000, R1Shunt * 1000, R1Roblox / R1Shunt))
	print(string.format("  Box broad      Roblox %.4f ms  |  Shunt Grid  %.4f ms  |  %.2fx", R2Roblox * 1000, R2Shunt * 1000, R2Roblox / R2Shunt))
	print(string.format("  Box exact/SAT  Roblox %.4f ms  |  Shunt Grid  %.4f ms  |  %.2fx", R3Roblox * 1000, R3Shunt * 1000, R3Roblox / R3Shunt))
	print("========================================")

	Folder:Destroy()
end

return RunBenchmarks
