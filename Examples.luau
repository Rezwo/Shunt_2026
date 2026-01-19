--!strict
--[[
	Collision Library Examples
	
	Demonstrates usage of the collision library including:
	- Basic box collision
	- Separating Axis Theorem direct usage
	- Spatial Hash Grid broad-phase
	- Bounding Volume Hierarchy queries
	- Raycasting
	- Penetration depth calculation
]]

local Collision = require(script.Parent)

--============================================================================
-- Basic Collision Example
--============================================================================

local function BasicCollisionExample() : ()
	-- Create two boxes
	local BoxA : Collision.Box = Collision.Box.New(
		CFrame.new(0, 0, 0),
		Vector3.new(4, 4, 4)
	)

	local BoxB : Collision.Box = Collision.Box.New(
		CFrame.new(3, 0, 0),
		Vector3.new(4, 4, 4)
	)

	-- Test collision
	local IsColliding : boolean = Collision.TestBoxAgainstBox(BoxA, BoxB)
	print(`Basic collision test: {IsColliding}`)

	-- Move BoxB away
	BoxB:UpdateCoordinateFrame(CFrame.new(10, 0, 0))
	IsColliding = Collision.TestBoxAgainstBox(BoxA, BoxB)
	print(`After moving apart: {IsColliding}`)
end

--============================================================================
-- Part Collision Example
--============================================================================

local function PartCollisionExample() : ()
	-- This would be used in Roblox with actual BaseParts
	-- local PartA : BasePart = workspace.PartA
	-- local PartB : BasePart = workspace.PartB

	-- local BoxA : Collision.Box = Collision.Box.FromPart(PartA)
	-- local BoxB : Collision.Box = Collision.Box.FromPart(PartB)

	-- local IsColliding : boolean = Collision.TestBoxAgainstBox(BoxA, BoxB)

	print("Part collision example (requires actual Roblox parts)")
end

--============================================================================
-- Raw Separating Axis Theorem Example
--============================================================================

local function RawSeparatingAxisTheoremExample() : ()
	-- You can use GetBoxData directly if you want to manage data yourself
	local CoordinateFrameA : CFrame = CFrame.new(0, 0, 0)
	local SizeA : Vector3 = Vector3.new(4, 4, 4)  -- Cubes work correctly!
	local VerticesA : { Vector3 }, AxesA : { Collision.Axis } = Collision.Box.GetBoxData(CoordinateFrameA, SizeA)

	local CoordinateFrameB : CFrame = CFrame.new(3, 0, 0)
	local SizeB : Vector3 = Vector3.new(4, 4, 4)
	local VerticesB : { Vector3 }, AxesB : { Collision.Axis } = Collision.Box.GetBoxData(CoordinateFrameB, SizeB)

	-- Direct Separating Axis Theorem test
	local IsColliding : boolean = Collision.SeparatingAxisTheorem.Test(
		CoordinateFrameA, VerticesA, AxesA,
		CoordinateFrameB, VerticesB, AxesB
	)

	print(`Raw Separating Axis Theorem test: {IsColliding}`)
end

--============================================================================
-- Spatial Hash Grid Example
--============================================================================

local function SpatialHashGridExample() : ()
	-- Create a spatial hash grid with cell size 5.5
	local Grid : Collision.SpatialHashGrid<string> = Collision.SpatialHashGrid.New(5.5)

	-- Create some boxes and insert them
	local BoxA : Collision.Box = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(2, 5, 1))
	local BoxB : Collision.Box = Collision.Box.New(CFrame.new(3, 0, 0), Vector3.new(2, 2, 2))
	local BoxC : Collision.Box = Collision.Box.New(CFrame.new(100, 0, 0), Vector3.new(2, 2, 2))

	Grid:Insert(BoxA, "ObjectA")
	Grid:Insert(BoxB, "ObjectB")
	Grid:Insert(BoxC, "ObjectC")

	print(`Grid cell count: {Grid:GetCellCount()}`)

	-- Query near BoxA (broad-phase only)
	local NearbyObjects : { string } = Grid:Query(BoxA)
	print(`Nearby objects (broad-phase): {table.concat(NearbyObjects, ", ")}`)

	-- Query with exact Separating Axis Theorem test
	local CollidingObjects : { string } = Grid:QueryExact(BoxA)
	print(`Colliding objects (exact): {table.concat(CollidingObjects, ", ")}`)
end

--============================================================================
-- Query Examples
--============================================================================

local function QueryExamples() : ()
	local Box : Collision.Box = Collision.Box.New(
		CFrame.new(0, 0, 0),
		Vector3.new(4, 4, 4)
	)

	-- Point inside test
	local PointInside : boolean = Collision.TestPointInsideBox(Vector3.new(1, 1, 1), Box)
	local PointOutside : boolean = Collision.TestPointInsideBox(Vector3.new(10, 0, 0), Box)
	print(`Point inside: {PointInside}, Point outside: {PointOutside}`)

	-- Sphere collision test
	local SphereColliding : boolean = Collision.TestSphereAgainstBox(Vector3.new(3, 0, 0), 2, Box)
	local SphereNotColliding : boolean = Collision.TestSphereAgainstBox(Vector3.new(10, 0, 0), 2, Box)
	print(`Sphere colliding: {SphereColliding}, Sphere not colliding: {SphereNotColliding}`)
end

--============================================================================
-- Raycast Example
--============================================================================

local function RaycastExample() : ()
	local Box : Collision.Box = Collision.Box.New(
		CFrame.new(5, 0, 0),
		Vector3.new(2, 2, 2)
	)

	-- Ray from origin pointing right
	local HitDistance : number? = Collision.RaycastAgainstBox(
		Vector3.new(0, 0, 0),
		Vector3.new(1, 0, 0),
		Box
	)

	if HitDistance then
		print(`Ray hit at distance: {HitDistance}`)
	else
		print("Ray missed")
	end

	-- Ray pointing away
	local MissDistance : number? = Collision.RaycastAgainstBox(
		Vector3.new(0, 0, 0),
		Vector3.new(-1, 0, 0),
		Box
	)

	print(`Ray pointing away: {if MissDistance then "hit" else "missed"}`)
end

--============================================================================
-- Penetration Depth Example
--============================================================================

local function PenetrationDepthExample() : ()
	local BoxA : Collision.Box = Collision.Box.New(
		CFrame.new(0, 0, 0),
		Vector3.new(4, 4, 4)  -- Cubes work correctly!
	)

	local BoxB : Collision.Box = Collision.Box.New(
		CFrame.new(3, 0, 0),
		Vector3.new(4, 4, 4)
	)

	local IsColliding : boolean, Depth : number?, Axis : Vector3? = Collision.SeparatingAxisTheorem.TestWithPenetration(
		BoxA.CoordinateFrame, BoxA.Vertices, BoxA.Axes,
		BoxB.CoordinateFrame, BoxB.Vertices, BoxB.Axes
	)

	if IsColliding and Depth and Axis then
		print("Collision detected!")
		print(`Penetration depth: {Depth}`)
		print(`Separation axis: {Axis}`)

		-- To separate the boxes, move BoxB by: Axis * Depth
		local Separation : Vector3 = Axis * Depth
		print(`Move BoxB by: {Separation} to separate`)
	end
end

--============================================================================
-- Bounding Volume Hierarchy Example
--============================================================================

local function BoundingVolumeHierarchyExample() : ()
	-- Create many boxes in random positions
	local Boxes : { Collision.Box } = {}
	local BoxCount : number = 1000

	for Index = 1, BoxCount do
		local NewBox : Collision.Box = Collision.Box.New(
			CFrame.new(
				math.random(-100, 100),
				math.random(-100, 100),
				math.random(-100, 100)
			) * CFrame.Angles(
				math.random() * math.pi,
				math.random() * math.pi,
				math.random() * math.pi
			),
			Vector3.new(
				math.random(1, 5),
				math.random(1, 5),
				math.random(1, 5)
			)
		)
		Boxes[Index] = NewBox
	end

	-- Build Bounding Volume Hierarchy from boxes
	local StartTime : number = os.clock()
	local Hierarchy : Collision.BoundingVolumeHierarchy<Collision.Box> = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local BuildTime : number = os.clock() - StartTime

	print(string.format("Built Bounding Volume Hierarchy with %d boxes in %.2fms", BoxCount, BuildTime * 1000))

	-- Get statistics
	local Statistics : Collision.BoundingVolumeHierarchyStatistics = Collision.BoundingVolumeHierarchy.GetStatistics(Hierarchy)
	print(`  Nodes: {Statistics.NodeCount}`)
	print(`  Leaves: {Statistics.LeafCount}`)
	print(`  Maximum depth: {Statistics.MaximumDepth}`)
	print(string.format("  Average leaf size: %.2f", Statistics.AverageLeafSize))

	-- Query with a box
	local QueryBox : Collision.Box = Collision.Box.New(
		CFrame.new(0, 0, 0),
		Vector3.new(20, 20, 20)
	)

	StartTime = os.clock()
	local Candidates : { Collision.Box } = Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
	local QueryTime : number = os.clock() - StartTime

	print(string.format("Query found %d candidates in %.2fµs", #Candidates, QueryTime * 1000000))

	-- Query with exact Separating Axis Theorem test
	StartTime = os.clock()
	local ExactResults : { Collision.Box } = Collision.QueryBoundingVolumeHierarchyExact(Hierarchy, QueryBox, function(Box : Collision.Box) : Collision.Box
		return Box
	end)
	local ExactTime : number = os.clock() - StartTime

	print(string.format("Exact query found %d collisions in %.2fµs", #ExactResults, ExactTime * 1000000))

	-- Sphere query
	StartTime = os.clock()
	local SphereHits : { Collision.Box } = Collision.QueryBoundingVolumeHierarchyWithSphere(Hierarchy, Vector3.new(0, 0, 0), 15)
	local SphereTime : number = os.clock() - StartTime

	print(string.format("Sphere query found %d hits in %.2fµs", #SphereHits, SphereTime * 1000000))

	-- Raycast
	StartTime = os.clock()
	local RayHit : Collision.RaycastHit<Collision.Box>? = Collision.RaycastAgainstBoundingVolumeHierarchy(
		Hierarchy,
		Vector3.new(-100, 0, 0),
		Vector3.new(1, 0, 0),
		200
	)
	local RayTime : number = os.clock() - StartTime

	if RayHit then
		print(string.format("Raycast hit at distance %.2f in %.2fµs", RayHit.Distance, RayTime * 1000000))
	else
		print(string.format("Raycast missed in %.2fµs", RayTime * 1000000))
	end
end

--============================================================================
-- Bounding Volume Hierarchy vs Spatial Hash Grid Comparison
--============================================================================

local function BoundingVolumeHierarchyVersusSpatialHashGridComparison() : ()
	print("\n=== Bounding Volume Hierarchy vs Spatial Hash Grid Comparison ===\n")

	local BoxCount : number = 5000
	local Boxes : { Collision.Box } = {}

	-- Create boxes with non-uniform distribution (clustered)
	for Index = 1, BoxCount do
		-- Create clusters
		local ClusterX : number = math.floor(math.random(0, 4)) * 50
		local ClusterY : number = math.floor(math.random(0, 4)) * 50
		local ClusterZ : number = math.floor(math.random(0, 4)) * 50

		local NewBox : Collision.Box = Collision.Box.New(
			CFrame.new(
				ClusterX + math.random(-20, 20),
				ClusterY + math.random(-20, 20),
				ClusterZ + math.random(-20, 20)
			),
			Vector3.new(2, 2, 2)
		)
		Boxes[Index] = NewBox
	end

	-- Build Bounding Volume Hierarchy
	local StartTime : number = os.clock()
	local Hierarchy : Collision.BoundingVolumeHierarchy<Collision.Box> = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local HierarchyBuildTime : number = os.clock() - StartTime

	-- Build Spatial Hash Grid
	StartTime = os.clock()
	local Grid : Collision.SpatialHashGrid<number> = Collision.SpatialHashGrid.New(5.5)
	for Index, Box in Boxes do
		Grid:Insert(Box, Index)
	end
	local GridBuildTime : number = os.clock() - StartTime

	print(`Build times for {BoxCount} boxes:`)
	print(string.format("  Bounding Volume Hierarchy: %.2fms", HierarchyBuildTime * 1000))
	print(string.format("  Spatial Hash Grid: %.2fms", GridBuildTime * 1000))

	-- Query comparison
	local QueryBox : Collision.Box = Collision.Box.New(
		CFrame.new(100, 100, 100),
		Vector3.new(30, 30, 30)
	)

	local Iterations : number = 1000

	-- Bounding Volume Hierarchy queries
	StartTime = os.clock()
	local HierarchyResults : number = 0
	for _ = 1, Iterations do
		HierarchyResults = #Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
	end
	local HierarchyQueryTime : number = (os.clock() - StartTime) / Iterations

	-- Spatial Hash Grid queries
	StartTime = os.clock()
	local GridResults : number = 0
	for _ = 1, Iterations do
		GridResults = #Grid:Query(QueryBox)
	end
	local GridQueryTime : number = (os.clock() - StartTime) / Iterations

	print(`\nQuery times (average of {Iterations} iterations):`)
	print(string.format("  Bounding Volume Hierarchy: %.2fµs (%d candidates)", HierarchyQueryTime * 1000000, HierarchyResults))
	print(string.format("  Spatial Hash Grid: %.2fµs (%d candidates)", GridQueryTime * 1000000, GridResults))
	print(string.format("  Bounding Volume Hierarchy is %.1fx faster", GridQueryTime / HierarchyQueryTime))

	-- Raycast comparison
	local Origin : Vector3 = Vector3.new(-100, 100, 100)
	local Direction : Vector3 = Vector3.new(1, 0, 0)

	StartTime = os.clock()
	for _ = 1, Iterations do
		Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, Origin, Direction, 300)
	end
	local HierarchyRayTime : number = (os.clock() - StartTime) / Iterations

	print(`\nRaycast times (average of {Iterations} iterations):`)
	print(string.format("  Bounding Volume Hierarchy: %.2fµs", HierarchyRayTime * 1000000))
	print(`  (Spatial Hash Grid doesn't support raycasting)`)
end

--============================================================================
-- Export Examples
--============================================================================

return {
	BasicCollision = BasicCollisionExample,
	PartCollision = PartCollisionExample,
	RawSeparatingAxisTheorem = RawSeparatingAxisTheoremExample,
	SpatialHashGrid = SpatialHashGridExample,
	Queries = QueryExamples,
	Raycast = RaycastExample,
	PenetrationDepth = PenetrationDepthExample,
	BoundingVolumeHierarchy = BoundingVolumeHierarchyExample,
	BoundingVolumeHierarchyVersusSpatialHashGrid = BoundingVolumeHierarchyVersusSpatialHashGridComparison,
}