--!strict

-- Run this as a LocalScript or ServerScript in Roblox Studio
-- It benchmarks Shunt_2026 collision detection against Roblox native functions

local Collision = require(script.Parent.init)

local os_clock = os.clock
local random = math.random
local floor = math.floor
local sqrt = math.sqrt

-- Configuration
local NUM_TEST_PARTS = 500
local NUM_QUERIES = 100
local BENCHMARK_ITERATIONS = 10

-- Create test parts in the workspace
local function CreateTestParts() : { BasePart }
	local Parts = {}
	local Workspace = game:GetService("Workspace")

	print("Creating " .. NUM_TEST_PARTS .. " test parts...")

	for I = 1, NUM_TEST_PARTS do
		local Part = Instance.new("Part")
		Part.Shape = Enum.PartType.Block
		Part.Size = Vector3.new(random(1, 5), random(1, 5), random(1, 5))
		Part.Position = Vector3.new(
			random() * 100 - 50,
			random() * 100 - 50,
			random() * 100 - 50
		)
		Part.CanCollide = false
		Part.Parent = Workspace
		table.insert(Parts, Part)

		-- Yield every 50 parts to avoid script timeout
		if I % 50 == 0 then
			task.wait()
		end
	end

	print("Created " .. #Parts .. " test parts")
	return Parts
end

-- Convert Roblox Part to Shunt Box
local function PartToShuntBox(Part : BasePart) : Collision.Box
	return Collision.Box.New(Part.CFrame, Part.Size)
end

-- Benchmark: Roblox FindPartBoundsInRadius
local function BenchmarkRobloxFindBoundsInRadius(TestParts : { BasePart })
	print("\n=== Roblox FindPartBoundsInRadius ===")

	local Region3 = Region3.new(Vector3.new(-50, -50, -50), Vector3.new(50, 50, 50))
	Region3 = Region3:ExpandToGrid(4)

	local QueryPositions = {}
	for _ = 1, NUM_QUERIES do
		table.insert(QueryPositions, Vector3.new(
			random() * 100 - 50,
			random() * 100 - 50,
			random() * 100 - 50
		))
	end

	local TotalTime = 0
	local TotalHits = 0

	for _ = 1, BENCHMARK_ITERATIONS do
		local Start = os_clock()
		for _, Pos in QueryPositions do
			local Hits = Region3:FindPartBoundsInRadius(Pos, 10)
			TotalHits += #Hits
		end
		TotalTime += os_clock() - Start
	end

	TotalTime /= BENCHMARK_ITERATIONS
	print(string.format("Avg time per batch: %.4f ms", TotalTime * 1000))
	print(string.format("Avg hits per query: %.1f", TotalHits / (BENCHMARK_ITERATIONS * NUM_QUERIES)))

	return TotalTime
end

-- Benchmark: Shunt BVH Raycast
local function BenchmarkShuntBVHRaycast(TestParts : { BasePart })
	print("\n=== Shunt BVH Raycast ===")

	-- Convert parts to Shunt boxes
	local ShuntBoxes = {}
	for _, Part in TestParts do
		table.insert(ShuntBoxes, PartToShuntBox(Part))
	end

	-- Build BVH
	print("Building BVH...")
	local BVHStart = os_clock()
	local BVH = Collision.BuildBoundingVolumeHierarchyFromBoxes(ShuntBoxes)
	local BVHBuildTime = os_clock() - BVHStart
	print(string.format("Build time: %.4f ms", BVHBuildTime * 1000))

	-- Generate query rays
	local QueryRays = {}
	for _ = 1, NUM_QUERIES do
		local Pos = Vector3.new(
			random() * 100 - 50,
			random() * 100 - 50,
			random() * 100 - 50
		)
		local Dir = Vector3.new(random() - 0.5, random() - 0.5, random() - 0.5).Unit
		table.insert(QueryRays, { Origin = Pos, Direction = Dir })
	end

	local TotalTime = 0
	local TotalHits = 0

	for _ = 1, BENCHMARK_ITERATIONS do
		local Start = os_clock()
		for _, Ray in QueryRays do
			local Hit = Collision.BoundingVolumeHierarchy.Raycast(
				BVH,
				vector.create(Ray.Origin.X, Ray.Origin.Y, Ray.Origin.Z),
				vector.create(Ray.Direction.X, Ray.Direction.Y, Ray.Direction.Z)
			)
			if Hit then
				TotalHits += 1
			end
		end
		TotalTime += os_clock() - Start
	end

	TotalTime /= BENCHMARK_ITERATIONS
	print(string.format("Avg time per batch: %.4f ms", TotalTime * 1000))
	print(string.format("Hit rate: %.1f%%", (TotalHits / (BENCHMARK_ITERATIONS * NUM_QUERIES)) * 100))

	return TotalTime
end

-- Benchmark: Shunt SpatialHashGrid
local function BenchmarkShuntSpatialHashGrid(TestParts : { BasePart })
	print("\n=== Shunt SpatialHashGrid ===")

	-- Convert parts to Shunt boxes
	local ShuntBoxes = {}
	for _, Part in TestParts do
		table.insert(ShuntBoxes, PartToShuntBox(Part))
	end

	-- Build grid
	print("Building SpatialHashGrid...")
	local GridStart = os_clock()
	local Grid = Collision.SpatialHashGrid.New(8)
	for _, Box in ShuntBoxes do
		Grid:Insert(Box, Box)
	end
	local GridBuildTime = os_clock() - GridStart
	print(string.format("Build time: %.4f ms", GridBuildTime * 1000))

	-- Generate query boxes
	local QueryBoxes = {}
	for _ = 1, NUM_QUERIES do
		local Pos = Vector3.new(
			random() * 100 - 50,
			random() * 100 - 50,
			random() * 100 - 50
		)
		table.insert(QueryBoxes, Collision.Box.New(CFrame.new(Pos), Vector3.new(20, 20, 20)))
	end

	local TotalTime = 0
	local TotalHits = 0

	for _ = 1, BENCHMARK_ITERATIONS do
		local Start = os_clock()
		for _, QueryBox in QueryBoxes do
			local Results = Grid:Query(QueryBox)
			TotalHits += #Results
		end
		TotalTime += os_clock() - Start
	end

	TotalTime /= BENCHMARK_ITERATIONS
	print(string.format("Avg time per batch: %.4f ms", TotalTime * 1000))
	print(string.format("Avg hits per query: %.1f", TotalHits / (BENCHMARK_ITERATIONS * NUM_QUERIES)))

	return TotalTime
end

-- Direct collision test vs Roblox Humanoid:FindPartOnRay
local function TestDirectCollisions(TestParts : { BasePart })
	print("\n=== Direct Collision Tests ===")

	-- Test Box vs Box (Shunt)
	local Box1 = PartToShuntBox(TestParts[1])
	local Box2 = PartToShuntBox(TestParts[2])
	local ShuntBoxHit = Collision.TestBoxAgainstBox(Box1, Box2)
	print(string.format("Shunt Box vs Box: %s", tostring(ShuntBoxHit)))

	-- Test Sphere vs Box (Shunt)
	local Sphere = Collision.Sphere.New(TestParts[1].CFrame, 5)
	local SphereBoxHit = Collision.TestSphereAgainstBox(Sphere.Position, Sphere.Radius, Box2)
	print(string.format("Shunt Sphere vs Box: %s", tostring(SphereBoxHit)))

	-- Test shape dispatch
	local BoxShape = Collision.Shape.Box(TestParts[1].CFrame, TestParts[1].Size)
	local CapsuleShape = Collision.Shape.Capsule(TestParts[2].CFrame, 4, 2)
	local ShapeHit = Collision.Shape.TestShapeAgainstShape(BoxShape, CapsuleShape)
	print(string.format("Shunt Shape dispatch: %s", tostring(ShapeHit)))
end

-- Main benchmark function
local function RunBenchmarks()
	print("========================================")
	print("SHUNT_2026 vs ROBLOX BENCHMARK")
	print("========================================\n")

	-- Create test environment
	local TestParts = CreateTestParts()
	task.wait(1) -- Give physics time to settle

	-- Run benchmarks
	local RobloxTime = BenchmarkRobloxFindBoundsInRadius(TestParts)
	local BVHTime = BenchmarkShuntBVHRaycast(TestParts)
	local GridTime = BenchmarkShuntSpatialHashGrid(TestParts)

	-- Direct collision tests
	TestDirectCollisions(TestParts)

	-- Print summary
	print("\n========================================")
	print("SUMMARY")
	print("========================================")
	print(string.format("Roblox FindBoundsInRadius: %.4f ms", RobloxTime * 1000))
	print(string.format("Shunt BVH Raycast:         %.4f ms", BVHTime * 1000))
	print(string.format("Shunt SpatialHashGrid:     %.4f ms", GridTime * 1000))
	print(string.format("\nBVH vs Roblox: %.2fx", RobloxTime / BVHTime))
	print(string.format("Grid vs Roblox: %.2fx", RobloxTime / GridTime))
	print("========================================")

	-- Cleanup
	for _, Part in TestParts do
		Part:Destroy()
	end
end

return RunBenchmarks
