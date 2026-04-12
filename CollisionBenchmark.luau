--!strict
--!optimize 2

local Collision = require(script.Parent.init)

local sqrt = math.sqrt
local random = math.random
local floor = math.floor
local os_clock = os.clock

-- Test Configuration
local TEST_CONFIG = {
	NumPrimitives = 1000,
	WorldBounds = Vector3.new(100, 100, 100),
	NumQueries = 100,
	BenchmarkIterations = 5,
}

-- Helper: Generate random box
local function GenerateRandomBox() : Collision.Box
	local Size = Vector3.new(random(1, 5), random(1, 5), random(1, 5))
	local Pos = Vector3.new(
		random() * TEST_CONFIG.WorldBounds.X - TEST_CONFIG.WorldBounds.X / 2,
		random() * TEST_CONFIG.WorldBounds.Y - TEST_CONFIG.WorldBounds.Y / 2,
		random() * TEST_CONFIG.WorldBounds.Z - TEST_CONFIG.WorldBounds.Z / 2
	)
	return Collision.Box.New(CFrame.new(Pos), Size)
end

-- Helper: Generate random sphere
local function GenerateRandomSphere() : Collision.Sphere
	local Radius = random(1, 5)
	local Pos = Vector3.new(
		random() * TEST_CONFIG.WorldBounds.X - TEST_CONFIG.WorldBounds.X / 2,
		random() * TEST_CONFIG.WorldBounds.Y - TEST_CONFIG.WorldBounds.Y / 2,
		random() * TEST_CONFIG.WorldBounds.Z - TEST_CONFIG.WorldBounds.Z / 2
	)
	return Collision.Sphere.New(CFrame.new(Pos), Radius)
end

-- ============ CORRECTNESS TESTS ============

local function TestBoxVsBox()
	print("\n=== Box vs Box ===")

	-- Test 1: Non-overlapping boxes
	local Box1 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	local Box2 = Collision.Box.New(CFrame.new(5, 0, 0), Vector3.new(2, 2, 2))
	local Hit = Collision.TestBoxAgainstBox(Box1, Box2)
	print(string.format("Non-overlapping: %s (expect false)", tostring(Hit)))
	assert(not Hit, "Failed: non-overlapping boxes should not collide")

	-- Test 2: Overlapping boxes
	local Box3 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	local Box4 = Collision.Box.New(CFrame.new(1, 0, 0), Vector3.new(2, 2, 2))
	Hit = Collision.TestBoxAgainstBox(Box3, Box4)
	print(string.format("Overlapping: %s (expect true)", tostring(Hit)))
	assert(Hit, "Failed: overlapping boxes should collide")

	-- Test 3: Touching boxes (edge case)
	local Box5 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	local Box6 = Collision.Box.New(CFrame.new(2, 0, 0), Vector3.new(2, 2, 2))
	Hit = Collision.TestBoxAgainstBox(Box5, Box6)
	print(string.format("Touching (edge): %s", tostring(Hit)))
end

local function TestSphereVsSphere()
	print("\n=== Sphere vs Sphere ===")

	-- Test 1: Non-overlapping spheres
	local Sphere1 = Collision.Sphere.New(CFrame.new(0, 0, 0), 1)
	local Sphere2 = Collision.Sphere.New(CFrame.new(5, 0, 0), 1)
	local Hit = Collision.TestSphereAgainstSphere(Sphere1, Sphere2)
	print(string.format("Non-overlapping: %s (expect false)", tostring(Hit)))
	assert(not Hit, "Failed: non-overlapping spheres should not collide")

	-- Test 2: Overlapping spheres
	local Sphere3 = Collision.Sphere.New(CFrame.new(0, 0, 0), 2)
	local Sphere4 = Collision.Sphere.New(CFrame.new(2, 0, 0), 2)
	Hit = Collision.TestSphereAgainstSphere(Sphere3, Sphere4)
	print(string.format("Overlapping: %s (expect true)", tostring(Hit)))
	assert(Hit, "Failed: overlapping spheres should collide")

	-- Test 3: Just touching spheres
	local Sphere5 = Collision.Sphere.New(CFrame.new(0, 0, 0), 1)
	local Sphere6 = Collision.Sphere.New(CFrame.new(2, 0, 0), 1)
	Hit = Collision.TestSphereAgainstSphere(Sphere5, Sphere6)
	print(string.format("Just touching: %s", tostring(Hit)))
end

local function TestSphereVsBox()
	print("\n=== Sphere vs Box ===")

	-- Test 1: Sphere completely outside box
	local Sphere1 = Collision.Sphere.New(CFrame.new(10, 0, 0), 1)
	local Box1 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	local Hit = Collision.TestSphereAgainstBox(Sphere1.Position, Sphere1.Radius, Box1)
	print(string.format("Outside: %s (expect false)", tostring(Hit)))
	assert(not Hit, "Failed: sphere outside box should not collide")

	-- Test 2: Sphere inside box
	local Sphere2 = Collision.Sphere.New(CFrame.new(0, 0, 0), 0.5)
	local Box2 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	Hit = Collision.TestSphereAgainstBox(Sphere2.Position, Sphere2.Radius, Box2)
	print(string.format("Inside: %s (expect true)", tostring(Hit)))
	assert(Hit, "Failed: sphere inside box should collide")

	-- Test 3: Sphere overlapping box edge
	local Sphere3 = Collision.Sphere.New(CFrame.new(1.5, 0, 0), 0.7)
	local Box3 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	Hit = Collision.TestSphereAgainstBox(Sphere3.Position, Sphere3.Radius, Box3)
	print(string.format("Overlapping edge: %s (expect true)", tostring(Hit)))
	assert(Hit, "Failed: sphere overlapping box should collide")
end

local function TestCapsuleVsCapsule()
	print("\n=== Capsule vs Capsule ===")

	-- Test 1: Non-overlapping capsules
	local Capsule1 = Collision.Capsule.New(CFrame.new(0, 0, 0), 2, 0.5)
	local Capsule2 = Collision.Capsule.New(CFrame.new(10, 0, 0), 2, 0.5)
	local Hit = Collision.TestCapsuleAgainstCapsule(Capsule1, Capsule2)
	print(string.format("Non-overlapping: %s (expect false)", tostring(Hit)))
	assert(not Hit, "Failed: non-overlapping capsules should not collide")

	-- Test 2: Overlapping capsules
	local Capsule3 = Collision.Capsule.New(CFrame.new(0, 0, 0), 2, 1)
	local Capsule4 = Collision.Capsule.New(CFrame.new(1, 0, 0), 2, 1)
	Hit = Collision.TestCapsuleAgainstCapsule(Capsule3, Capsule4)
	print(string.format("Overlapping: %s (expect true)", tostring(Hit)))
	assert(Hit, "Failed: overlapping capsules should collide")
end

local function TestShapeDispatch()
	print("\n=== Shape Dispatch ===")

	local BoxShape = Collision.Shape.Box(CFrame.new(0, 0, 0), Vector3.new(2, 2, 2))
	local SphereShape = Collision.Shape.Sphere(CFrame.new(1, 0, 0), 1.5)

	-- Test dispatch routing
	local Hit = Collision.Shape.TestShapeAgainstShape(BoxShape, SphereShape)
	print(string.format("Shape dispatch (Box vs Sphere): %s (expect true)", tostring(Hit)))
	assert(Hit, "Failed: shape dispatch should work")

	-- Test type narrowing
	if BoxShape.Kind == "Box" then
		local Size = BoxShape.Size
		print(string.format("Type narrowing works: Box Size = %s", tostring(Size)))
	end
end

local function TestSpatialHashGrid()
	print("\n=== Spatial Hash Grid ===")

	local Grid = Collision.SpatialHashGrid.New(4)

	-- Add some boxes
	local Box1 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(1, 1, 1))
	local Box2 = Collision.Box.New(CFrame.new(2, 0, 0), Vector3.new(1, 1, 1))
	local Box3 = Collision.Box.New(CFrame.new(10, 0, 0), Vector3.new(1, 1, 1))

	Grid:Insert(Box1, "box1")
	Grid:Insert(Box2, "box2")
	Grid:Insert(Box3, "box3")

	print(string.format("Cells occupied: %d (expect 3)", Grid:GetCellCount()))

	-- Query near origin
	local QueryBox = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(5, 5, 5))
	local Results = Grid:Query(QueryBox)
	print(string.format("Query results: %d items (expect 2)", #Results))
	assert(#Results == 2, "Failed: query should find 2 boxes")

	-- Test exact collision query
	local ExactResults = Grid:QueryExact(QueryBox)
	print(string.format("Exact query results: %d items (expect 2)", #ExactResults))

	-- Test removal
	Grid:Remove(Box1, "box1")
	print(string.format("After removal: %d cells", Grid:GetCellCount()))

	Grid:Clear()
	print(string.format("After clear: %d cells (expect 0)", Grid:GetCellCount()))
	assert(Grid:GetCellCount() == 0, "Failed: grid should be empty")
end

local function TestPriorityQueue()
	print("\n=== Priority Queue ===")

	local PQ = Collision.PriorityQueue.New(function(A : number, B : number) return A < B end)

	-- Insert in random order
	local Values = { 5, 2, 8, 1, 9, 3 }
	for _, V in Values do
		PQ:Insert(V)
	end

	-- Pop in sorted order
	local Sorted = {}
	while not PQ:IsEmpty() do
		table.insert(Sorted, PQ:Pop())
	end

	print(string.format("Popped order: %s", table.concat(Sorted, ", ")))
	print(string.format("Expected: 1, 2, 3, 5, 8, 9"))

	-- Verify sorting
	for I = 1, #Sorted - 1 do
		assert(Sorted[I] <= Sorted[I + 1], "Failed: priority queue not in sorted order")
	end

	print("Priority queue ordering: PASS")
end

-- ============ BENCHMARK ============

local function BenchmarkBVHVsSpatialHash()
	print("\n=== Benchmark: BVH vs SpatialHashGrid ===")

	-- Generate random boxes
	print("Generating " .. TEST_CONFIG.NumPrimitives .. " random boxes...")
	local Boxes = {}
	for _ = 1, TEST_CONFIG.NumPrimitives do
		table.insert(Boxes, GenerateRandomBox())
	end

	-- Build BVH
	print("Building BVH...")
	local BVHStart = os_clock()
	local Primitives = {}
	for Index, Box in Boxes do
		Primitives[Index] = Collision.BoundingVolumeHierarchy.CreatePrimitiveFromBox(Box, Box)
	end
	local BVH = Collision.BoundingVolumeHierarchy.Build(Primitives)
	local BVHBuildTime = os_clock() - BVHStart
	print(string.format("BVH build time: %.4f ms", BVHBuildTime * 1000))

	-- Build SpatialHashGrid
	print("Building SpatialHashGrid...")
	local GridStart = os_clock()
	local Grid = Collision.SpatialHashGrid.New(8)
	for _, Box in Boxes do
		Grid:Insert(Box, Box)
	end
	local GridBuildTime = os_clock() - GridStart
	print(string.format("Grid build time: %.4f ms", GridBuildTime * 1000))

	-- Benchmark queries
	print("\nRunning " .. TEST_CONFIG.NumQueries .. " random queries...")
	local QueryBoxes = {}
	for _ = 1, TEST_CONFIG.NumQueries do
		table.insert(QueryBoxes, GenerateRandomBox())
	end

	-- BVH Query Benchmark
	local BVHQueryTime = 0
	local BVHTotalResults = 0
	for _ = 1, TEST_CONFIG.BenchmarkIterations do
		local Start = os_clock()
		for _, QueryBox in QueryBoxes do
			local Results = Collision.BoundingVolumeHierarchy.Raycast(BVH, vector_create(QueryBox.Position.X, QueryBox.Position.Y, QueryBox.Position.Z), vector_create(1, 0, 0))
			if Results then
				BVHTotalResults += 1
			end
		end
		BVHQueryTime += os_clock() - Start
	end
	BVHQueryTime /= TEST_CONFIG.BenchmarkIterations
	print(string.format("BVH raycast avg: %.4f ms", BVHQueryTime * 1000))

	-- SpatialHashGrid Query Benchmark
	local GridQueryTime = 0
	local GridTotalResults = 0
	for _ = 1, TEST_CONFIG.BenchmarkIterations do
		local Start = os_clock()
		for _, QueryBox in QueryBoxes do
			local Results = Grid:Query(QueryBox)
			GridTotalResults += #Results
		end
		GridQueryTime += os_clock() - Start
	end
	GridQueryTime /= TEST_CONFIG.BenchmarkIterations
	print(string.format("Grid query avg: %.4f ms", GridQueryTime * 1000))

	print(string.format("\nBVH/Grid speedup: %.2fx", GridQueryTime / BVHQueryTime))
end

local function BenchmarkCollisionTests()
	print("\n=== Benchmark: Collision Tests ===")

	-- Generate test primitives
	local Boxes = {}
	local Spheres = {}
	for _ = 1, 100 do
		table.insert(Boxes, GenerateRandomBox())
		table.insert(Spheres, GenerateRandomSphere())
	end

	-- Box vs Box
	local Start = os_clock()
	for _ = 1, 1000 do
		local B1 = Boxes[floor(random() * #Boxes) + 1]
		local B2 = Boxes[floor(random() * #Boxes) + 1]
		Collision.TestBoxAgainstBox(B1, B2)
	end
	local BoxTime = os_clock() - Start
	print(string.format("Box vs Box (1000x): %.4f ms", BoxTime * 1000))

	-- Sphere vs Sphere
	Start = os_clock()
	for _ = 1, 1000 do
		local S1 = Spheres[floor(random() * #Spheres) + 1]
		local S2 = Spheres[floor(random() * #Spheres) + 1]
		Collision.TestSphereAgainstSphere(S1, S2)
	end
	local SphereTime = os_clock() - Start
	print(string.format("Sphere vs Sphere (1000x): %.4f ms", SphereTime * 1000))

	-- Sphere vs Box
	Start = os_clock()
	for _ = 1, 1000 do
		local S = Spheres[floor(random() * #Spheres) + 1]
		local B = Boxes[floor(random() * #Boxes) + 1]
		Collision.TestSphereAgainstBox(S.Position, S.Radius, B)
	end
	local SphereBoxTime = os_clock() - Start
	print(string.format("Sphere vs Box (1000x): %.4f ms", SphereBoxTime * 1000))
end

-- ============ MAIN ============

local function RunAllTests()
	print("========================================")
	print("SHUNT_2026 COLLISION SYSTEM TEST SUITE")
	print("========================================")

	-- Correctness Tests
	TestBoxVsBox()
	TestSphereVsSphere()
	TestSphereVsBox()
	TestCapsuleVsCapsule()
	TestShapeDispatch()
	TestSpatialHashGrid()
	TestPriorityQueue()

	print("\n✓ All correctness tests passed!")

	-- Benchmarks
	BenchmarkCollisionTests()
	BenchmarkBVHVsSpatialHash()

	print("\n========================================")
	print("TEST SUITE COMPLETE")
	print("========================================")
end

return RunAllTests
