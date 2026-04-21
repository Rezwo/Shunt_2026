--!strict
--[[
	Collision Library Examples

	Demonstrates usage of the collision library including:
	- Basic box collision
	- Capsule (pill) collision
	- Cylinder collision
	- Mixed shape collisions
	- Separating Axis Theorem direct usage
	- Spatial Hash Grid broad-phase
	- Sweep and prune broad-phase
	- Bounding Volume Hierarchy queries
	- Raycasting (box, capsule, cylinder)
	- Generic shape result queries backed by the convex fallback solver
	- Penetration depth calculation
	- Debug visualization
]]

local Collision = require(script.Parent)
local Debug = Collision.Debug

local COLLIDING_COLOR : Color3 = Color3.fromRGB(255, 0, 0)
local NOT_COLLIDING_COLOR : Color3 = Color3.fromRGB(0, 255, 0)

--============================================================================
-- Basic Collision Example
--============================================================================

local function BasicCollisionExample() : ()
	local BoxA : Collision.Box = Collision.Box.New(
		CFrame.new(0, 0, 0),
		Vector3.new(4, 4, 4)
	)

	local BoxB : Collision.Box = Collision.Box.New(
		CFrame.new(3, 0, 0),
		Vector3.new(4, 4, 4)
	)

	local IsColliding : boolean = Collision.TestBoxAgainstBox(BoxA, BoxB)
	print(`Basic collision test: {IsColliding}`)

	Debug.DrawBox(BoxA, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawBox(BoxB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	BoxB:UpdateCoordinateFrame(CFrame.new(10, 0, 0))
	IsColliding = Collision.TestBoxAgainstBox(BoxA, BoxB)
	print(`After moving apart: {IsColliding}`)

	Debug.DrawBox(BoxB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
end

--============================================================================
-- Capsule Collision Example
--============================================================================

local function CapsuleCollisionExample() : ()
	print("\n=== Capsule Collision Example ===\n")

	local CapsuleA : Collision.Capsule = Collision.Capsule.New(
		CFrame.new(0, 10, 0),
		4,
		1
	)

	local CapsuleB : Collision.Capsule = Collision.Capsule.New(
		CFrame.new(2.5, 10, 0),
		4,
		1
	)

	local IsColliding : boolean = Collision.TestCapsuleAgainstCapsule(CapsuleA, CapsuleB)
	print(`Capsule collision test: {IsColliding}`)

	Debug.DrawCapsule(CapsuleA, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawCapsule(CapsuleB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	CapsuleB:UpdateCoordinateFrame(CFrame.new(10, 10, 0))
	IsColliding = Collision.TestCapsuleAgainstCapsule(CapsuleA, CapsuleB)
	print(`After moving apart: {IsColliding}`)

	Debug.DrawCapsule(CapsuleB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	local CapsuleC : Collision.Capsule = Collision.Capsule.FromPoints(
		Vector3.new(0, 8, 5),
		Vector3.new(0, 12, 5),
		0.5
	)
	print(`CapsuleC position: {CapsuleC.Position}, height: {CapsuleC.Height}, radius: {CapsuleC.Radius}`)

	Debug.DrawCapsule(CapsuleC, Color3.fromRGB(0, 162, 255))

	local SphereCenter : Vector3 = Vector3.new(2, 10, 0)
	local SphereRadius : number = 1
	local SphereHit : boolean = Collision.TestCapsuleAgainstSphere(CapsuleA, SphereCenter, SphereRadius)
	print(`Capsule vs sphere (touching): {SphereHit}`)

	Debug.DrawSphere(SphereCenter, SphereRadius, if SphereHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	local SphereCenter2 : Vector3 = Vector3.new(10, 10, 5)
	SphereHit = Collision.TestCapsuleAgainstSphere(CapsuleA, SphereCenter2, SphereRadius)
	print(`Capsule vs sphere (apart): {SphereHit}`)

	Debug.DrawSphere(SphereCenter2, SphereRadius, if SphereHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
end

--============================================================================
-- Cylinder Collision Example
--============================================================================

local function CylinderCollisionExample() : ()
	print("\n=== Cylinder Collision Example ===\n")

	local CylinderA : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(0, 20, 0),
		4,
		1
	)

	local CylinderB : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(2.5, 20, 0),
		4,
		1
	)

	local IsColliding : boolean = Collision.TestCylinderAgainstCylinder(CylinderA, CylinderB)
	print(`Cylinder collision test: {IsColliding}`)

	Debug.DrawCylinder(CylinderA, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawCylinder(CylinderB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	CylinderB:UpdateCoordinateFrame(CFrame.new(10, 20, 0))
	IsColliding = Collision.TestCylinderAgainstCylinder(CylinderA, CylinderB)
	print(`After moving apart: {IsColliding}`)

	Debug.DrawCylinder(CylinderB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	local SphereCenter : Vector3 = Vector3.new(2, 20, 0)
	local SphereRadius : number = 1
	local SphereHit : boolean = Collision.TestCylinderAgainstSphere(CylinderA, SphereCenter, SphereRadius)
	print(`Cylinder vs sphere (touching): {SphereHit}`)

	Debug.DrawSphere(SphereCenter, SphereRadius, if SphereHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	local SphereCenter2 : Vector3 = Vector3.new(10, 20, 5)
	SphereHit = Collision.TestCylinderAgainstSphere(CylinderA, SphereCenter2, SphereRadius)
	print(`Cylinder vs sphere (apart): {SphereHit}`)

	Debug.DrawSphere(SphereCenter2, SphereRadius, if SphereHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
end

--============================================================================
-- Mixed Shape Collision Example
--============================================================================

local function MixedShapeCollisionExample() : ()
	print("\n=== Mixed Shape Collision Example ===\n")

	local BoxA : Collision.Box = Collision.Box.New(
		CFrame.new(0, 30, 0),
		Vector3.new(4, 4, 4)
	)

	local CapsuleA : Collision.Capsule = Collision.Capsule.New(
		CFrame.new(3, 30, 0),
		4,
		1
	)

	local CylinderA : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(6, 30, 0),
		4,
		1
	)

	local CapsuleBoxHit : boolean = Collision.TestCapsuleAgainstBox(CapsuleA, BoxA)
	print(`Capsule vs Box: {CapsuleBoxHit}`)

	local CylinderBoxHit : boolean = Collision.TestCylinderAgainstBox(CylinderA, BoxA)
	print(`Cylinder vs Box: {CylinderBoxHit}`)

	local CylinderCapsuleHit : boolean = Collision.TestCylinderAgainstCapsule(CylinderA, CapsuleA)
	print(`Cylinder vs Capsule: {CylinderCapsuleHit}`)

	Debug.DrawBox(BoxA, Color3.fromRGB(0, 162, 255))
	Debug.DrawCapsule(CapsuleA, if CapsuleBoxHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawCylinder(CylinderA, if CylinderBoxHit or CylinderCapsuleHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	CapsuleA:UpdateCoordinateFrame(CFrame.new(5, 30, 0))
	CylinderCapsuleHit = Collision.TestCylinderAgainstCapsule(CylinderA, CapsuleA)
	print(`Cylinder vs Capsule (overlapping): {CylinderCapsuleHit}`)

	Debug.DrawCapsule(CapsuleA, if CylinderCapsuleHit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
end

--============================================================================
-- Capsule/Cylinder Penetration Depth Example
--============================================================================

local function CapsuleCylinderPenetrationExample() : ()
	print("\n=== Capsule/Cylinder Penetration Depth Example ===\n")

	local CapsuleA : Collision.Capsule = Collision.Capsule.New(
		CFrame.new(0, 40, 0),
		4,
		1
	)

	local CapsuleB : Collision.Capsule = Collision.Capsule.New(
		CFrame.new(1.5, 40, 0),
		4,
		1
	)

	local IsColliding : boolean, Depth : number, Axis : Vector3?, PointA : Vector3, PointB : Vector3 =
		Collision.TestCapsuleAgainstCapsuleWithPenetration(CapsuleA, CapsuleB)

	Debug.DrawCapsule(CapsuleA, Color3.fromRGB(0, 162, 255))
	Debug.DrawCapsule(CapsuleB, Color3.fromRGB(255, 170, 0))

	if IsColliding and Axis then
		print("Capsule collision detected!")
		print(`  Penetration depth: {Depth}`)
		print(`  Separation axis: {Axis}`)
		print(`  Closest point on A: {PointA}`)
		print(`  Closest point on B: {PointB}`)
		print(`  Move CapsuleB by: {Axis * Depth} to separate`)

		Debug.DrawCollisionResult(PointA, PointB, Axis)
	end

	local CylinderA : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(0, 40, 5),
		4,
		1
	)

	local CylinderB : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(1.5, 40, 5),
		4,
		1
	)

	local CylColliding : boolean, CylDepth : number, CylAxis : Vector3?, CylPointA : Vector3, CylPointB : Vector3 =
		Collision.TestCylinderAgainstCylinderWithPenetration(CylinderA, CylinderB)

	Debug.DrawCylinder(CylinderA, Color3.fromRGB(0, 162, 255))
	Debug.DrawCylinder(CylinderB, Color3.fromRGB(255, 170, 0))

	if CylColliding and CylAxis then
		print("\nCylinder collision detected!")
		print(`  Penetration depth: {CylDepth}`)
		print(`  Separation axis: {CylAxis}`)
		print(`  Move CylinderB by: {CylAxis * CylDepth} to separate`)

		Debug.DrawCollisionResult(CylPointA, CylPointB, CylAxis)
	end
end

--============================================================================
-- Capsule/Cylinder Raycast Example
--============================================================================

local function CapsuleCylinderRaycastExample() : ()
	print("\n=== Capsule/Cylinder Raycast Example ===\n")

	local TargetCapsule : Collision.Capsule = Collision.Capsule.New(
		CFrame.new(5, 50, 0),
		4,
		1
	)

	Debug.DrawCapsule(TargetCapsule, Color3.fromRGB(255, 170, 0))

	local RayOrigin1 : Vector3 = Vector3.new(0, 50, 0)
	local RayDir1 : Vector3 = Vector3.new(1, 0, 0)
	local CapsuleHit : number? = Collision.RaycastAgainstCapsule(RayOrigin1, RayDir1, TargetCapsule)

	if CapsuleHit then
		print(`Capsule ray hit at distance: {CapsuleHit}`)
		local HitPoint : Vector3 = RayOrigin1 + RayDir1 * CapsuleHit
		Debug.DrawLine(RayOrigin1, HitPoint, COLLIDING_COLOR)
		Debug.DrawPoint(HitPoint, COLLIDING_COLOR)
	else
		print("Capsule ray missed")
		Debug.DrawRay(RayOrigin1, RayDir1, 10, NOT_COLLIDING_COLOR)
	end

	local RayOrigin2 : Vector3 = Vector3.new(5, 55, 0)
	local RayDir2 : Vector3 = Vector3.new(0, -1, 0)
	local CapHit : number? = Collision.RaycastAgainstCapsule(RayOrigin2, RayDir2, TargetCapsule)

	if CapHit then
		print(`Capsule cap ray hit at distance: {CapHit}`)
		local HitPoint : Vector3 = RayOrigin2 + RayDir2 * CapHit
		Debug.DrawLine(RayOrigin2, HitPoint, COLLIDING_COLOR)
		Debug.DrawPoint(HitPoint, COLLIDING_COLOR)
	else
		print("Capsule cap ray missed")
		Debug.DrawRay(RayOrigin2, RayDir2, 10, NOT_COLLIDING_COLOR)
	end

	local TargetCylinder : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(5, 50, 10),
		4,
		1
	)

	Debug.DrawCylinder(TargetCylinder, Color3.fromRGB(255, 170, 0))

	local RayOrigin3 : Vector3 = Vector3.new(0, 50, 10)
	local RayDir3 : Vector3 = Vector3.new(1, 0, 0)
	local CylinderHit : number? = Collision.RaycastAgainstCylinder(RayOrigin3, RayDir3, TargetCylinder)

	if CylinderHit then
		print(`Cylinder side ray hit at distance: {CylinderHit}`)
		local HitPoint : Vector3 = RayOrigin3 + RayDir3 * CylinderHit
		Debug.DrawLine(RayOrigin3, HitPoint, COLLIDING_COLOR)
		Debug.DrawPoint(HitPoint, COLLIDING_COLOR)
	else
		print("Cylinder side ray missed")
		Debug.DrawRay(RayOrigin3, RayDir3, 10, NOT_COLLIDING_COLOR)
	end

	local RayOrigin4 : Vector3 = Vector3.new(5, 55, 10)
	local RayDir4 : Vector3 = Vector3.new(0, -1, 0)
	local CylinderCapHit : number? = Collision.RaycastAgainstCylinder(RayOrigin4, RayDir4, TargetCylinder)

	if CylinderCapHit then
		print(`Cylinder cap ray hit at distance: {CylinderCapHit}`)
		local HitPoint : Vector3 = RayOrigin4 + RayDir4 * CylinderCapHit
		Debug.DrawLine(RayOrigin4, HitPoint, COLLIDING_COLOR)
		Debug.DrawPoint(HitPoint, COLLIDING_COLOR)
	else
		print("Cylinder cap ray missed")
		Debug.DrawRay(RayOrigin4, RayDir4, 10, NOT_COLLIDING_COLOR)
	end

	local RayOrigin5 : Vector3 = Vector3.new(0, 50, 10)
	local RayDir5 : Vector3 = Vector3.new(-1, 0, 0)
	local CylinderMiss : number? = Collision.RaycastAgainstCylinder(RayOrigin5, RayDir5, TargetCylinder)
	print(`Cylinder ray pointing away: {if CylinderMiss then "hit" else "missed"}`)

	Debug.DrawRay(RayOrigin5, RayDir5, 5, NOT_COLLIDING_COLOR)
end

--============================================================================
-- Part Collision Example
--============================================================================

local function PartCollisionExample() : ()
	print("Part collision example (requires actual Roblox parts)")
end

--============================================================================
-- Raw Separating Axis Theorem Example
--============================================================================

local function RawSeparatingAxisTheoremExample() : ()
	local CoordinateFrameA : CFrame = CFrame.new(0, 60, 0)
	local SizeA : Vector3 = Vector3.new(4, 4, 4)
	local VerticesA : { Vector3 }, AxesA : { Collision.Axis } = Collision.Box.GetBoxData(CoordinateFrameA, SizeA)

	local CoordinateFrameB : CFrame = CFrame.new(3, 60, 0)
	local SizeB : Vector3 = Vector3.new(4, 4, 4)
	local VerticesB : { Vector3 }, AxesB : { Collision.Axis } = Collision.Box.GetBoxData(CoordinateFrameB, SizeB)

	local IsColliding : boolean = Collision.SeparatingAxisTheorem.Test(
		CoordinateFrameA, VerticesA, AxesA,
		CoordinateFrameB, VerticesB, AxesB
	)

	print(`Raw Separating Axis Theorem test: {IsColliding}`)

	Debug.DrawBoxFromCFrame(CoordinateFrameA, SizeA, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawBoxFromCFrame(CoordinateFrameB, SizeB, if IsColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
end

--============================================================================
-- Spatial Hash Grid Example
--============================================================================

local function SpatialHashGridExample() : ()
	local Grid : Collision.SpatialHashGrid<string> = Collision.SpatialHashGrid.New(5.5)

	local BoxA : Collision.Box = Collision.Box.New(CFrame.new(0, 70, 0), Vector3.new(2, 5, 1))
	local BoxB : Collision.Box = Collision.Box.New(CFrame.new(3, 70, 0), Vector3.new(2, 2, 2))
	local BoxC : Collision.Box = Collision.Box.New(CFrame.new(10, 70, 0), Vector3.new(2, 2, 2))

	Grid:Insert(BoxA, "ObjectA")
	Grid:Insert(BoxB, "ObjectB")
	Grid:Insert(BoxC, "ObjectC")

	print(`Grid cell count: {Grid:GetCellCount()}`)

	local CellCandidates : { string } = Grid:QueryBroad(BoxA)
	print(`Cell candidates (QueryBroad): {table.concat(CellCandidates, ", ")}`)

	local NearbyObjects : { string } = Grid:Query(BoxA)
	print(`AABB-filtered candidates (Query): {table.concat(NearbyObjects, ", ")}`)

	local CollidingObjects : { string } = Grid:QueryExact(BoxA, "ObjectA")
	print(`Colliding objects (QueryExact, excluding self): {table.concat(CollidingObjects, ", ")}`)

	local HasNearby : boolean = #CellCandidates > 1
	Debug.DrawBox(BoxA, Color3.fromRGB(0, 162, 255))
	Debug.DrawBox(BoxB, if HasNearby then Color3.fromRGB(255, 255, 0) else NOT_COLLIDING_COLOR)
	Debug.DrawBox(BoxC, NOT_COLLIDING_COLOR)

	Debug.DrawSpatialHashGrid(Grid)
	print("  Grid cells visualized (green=few items, red=many items)")
end

--============================================================================
-- Query Examples
--============================================================================

local function QueryExamples() : ()
	local TargetBox : Collision.Box = Collision.Box.New(
		CFrame.new(0, 80, 0),
		Vector3.new(4, 4, 4)
	)

	Debug.DrawBox(TargetBox, Color3.fromRGB(0, 162, 255))

	local PointInsidePos : Vector3 = Vector3.new(1, 81, 1)
	local PointOutsidePos : Vector3 = Vector3.new(10, 80, 0)
	local PointInside : boolean = Collision.TestPointInsideBox(PointInsidePos, TargetBox)
	local PointOutside : boolean = Collision.TestPointInsideBox(PointOutsidePos, TargetBox)
	print(`Point inside: {PointInside}, Point outside: {PointOutside}`)

	Debug.DrawPoint(PointInsidePos, if PointInside then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawPoint(PointOutsidePos, if PointOutside then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	local SphereCollidingPos : Vector3 = Vector3.new(3, 80, 0)
	local SphereNotCollidingPos : Vector3 = Vector3.new(10, 80, 5)
	local SphereRadius : number = 2
	local SphereColliding : boolean = Collision.TestSphereAgainstBox(SphereCollidingPos, SphereRadius, TargetBox)
	local SphereNotColliding : boolean = Collision.TestSphereAgainstBox(SphereNotCollidingPos, SphereRadius, TargetBox)
	print(`Sphere colliding: {SphereColliding}, Sphere not colliding: {SphereNotColliding}`)

	Debug.DrawSphere(SphereCollidingPos, SphereRadius, if SphereColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawSphere(SphereNotCollidingPos, SphereRadius, if SphereNotColliding then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
end

--============================================================================
-- Raycast Example
--============================================================================

local function RaycastExample() : ()
	local TargetBox : Collision.Box = Collision.Box.New(
		CFrame.new(5, 90, 0),
		Vector3.new(2, 2, 2)
	)

	Debug.DrawBox(TargetBox, Color3.fromRGB(255, 170, 0))

	local RayOrigin1 : Vector3 = Vector3.new(0, 90, 0)
	local RayDir1 : Vector3 = Vector3.new(1, 0, 0)
	local HitDistance : number? = Collision.RaycastAgainstBox(RayOrigin1, RayDir1, TargetBox)

	if HitDistance then
		print(`Ray hit at distance: {HitDistance}`)
		local HitPoint : Vector3 = RayOrigin1 + RayDir1 * HitDistance
		Debug.DrawLine(RayOrigin1, HitPoint, COLLIDING_COLOR)
		Debug.DrawPoint(HitPoint, COLLIDING_COLOR)
	else
		print("Ray missed")
		Debug.DrawRay(RayOrigin1, RayDir1, 10, NOT_COLLIDING_COLOR)
	end

	local RayOrigin2 : Vector3 = Vector3.new(0, 90, 0)
	local RayDir2 : Vector3 = Vector3.new(-1, 0, 0)
	local MissDistance : number? = Collision.RaycastAgainstBox(RayOrigin2, RayDir2, TargetBox)

	print(`Ray pointing away: {if MissDistance then "hit" else "missed"}`)
	Debug.DrawRay(RayOrigin2, RayDir2, 5, NOT_COLLIDING_COLOR)
end

--============================================================================
-- Penetration Depth Example
--============================================================================

local function PenetrationDepthExample() : ()
	local BoxA : Collision.Box = Collision.Box.New(
		CFrame.new(0, 100, 0),
		Vector3.new(4, 4, 4)
	)

	local BoxB : Collision.Box = Collision.Box.New(
		CFrame.new(3, 100, 0),
		Vector3.new(4, 4, 4)
	)

	local IsColliding : boolean, Depth : number?, Axis : Vector3? = Collision.SeparatingAxisTheorem.TestWithPenetration(
		BoxA.CoordinateFrame, BoxA.Vertices, BoxA.Axes,
		BoxB.CoordinateFrame, BoxB.Vertices, BoxB.Axes
	)

	Debug.DrawBox(BoxA, Color3.fromRGB(0, 162, 255))
	Debug.DrawBox(BoxB, Color3.fromRGB(255, 170, 0))

	if IsColliding and Depth and Axis then
		print("Collision detected!")
		print(`Penetration depth: {Depth}`)
		print(`Separation axis: {Axis}`)

		local Separation : Vector3 = Axis * Depth
		print(`Move BoxB by: {Separation} to separate`)

		local CenterA : Vector3 = BoxA.Position
		local CenterB : Vector3 = BoxB.Position
		Debug.DrawLine(CenterA, CenterB, COLLIDING_COLOR)
		Debug.DrawRay(CenterB, Axis, Depth, Color3.fromRGB(0, 255, 0))
	end
end

--============================================================================
-- Bounding Volume Hierarchy Example
--============================================================================

local function BoundingVolumeHierarchyExample() : ()
	local Boxes : { Collision.Box } = {}
	local BoxCount : number = 100

	for Index = 1, BoxCount do
		local NewBox : Collision.Box = Collision.Box.New(
			CFrame.new(
				math.random(-50, 50),
				110 + math.random(-50, 50),
				math.random(-50, 50)
			) * CFrame.Angles(
				math.random() * math.pi,
				math.random() * math.pi,
				math.random() * math.pi
			),
			Vector3.new(
				math.random(1, 3),
				math.random(1, 3),
				math.random(1, 3)
			)
		)
		Boxes[Index] = NewBox
		Debug.DrawBox(NewBox, Color3.fromRGB(100, 100, 100))
	end

	local StartTime : number = os.clock()
	local Hierarchy : Collision.BoundingVolumeHierarchy<Collision.Box> = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local BuildTime : number = os.clock() - StartTime

	print(string.format("Built Bounding Volume Hierarchy with %d boxes in %.2fms", BoxCount, BuildTime * 1000))

	local Statistics : Collision.BoundingVolumeHierarchyStatistics = Collision.BoundingVolumeHierarchy.GetStatistics(Hierarchy)
	print(`  Nodes: {Statistics.NodeCount}`)
	print(`  Leaves: {Statistics.LeafCount}`)
	print(`  Maximum depth: {Statistics.MaximumDepth}`)
	print(string.format("  Average leaf size: %.2f", Statistics.AverageLeafSize))

	Debug.DrawBVH(Hierarchy, 3)
	print("  BVH visualized (first 3 levels, color = depth)")

	local QueryBox : Collision.Box = Collision.Box.New(
		CFrame.new(0, 110, 0),
		Vector3.new(20, 20, 20)
	)

	Debug.DrawWireframeBox(QueryBox.CoordinateFrame, QueryBox.Size, Color3.fromRGB(255, 255, 0))

	StartTime = os.clock()
	local Candidates : { Collision.Box } = Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
	local QueryTime : number = os.clock() - StartTime

	print(string.format("Query found %d candidates in %.2fus", #Candidates, QueryTime * 1000000))

	for _, CandidateBox in Candidates do
		Debug.DrawBox(CandidateBox, Color3.fromRGB(255, 170, 0))
	end

	StartTime = os.clock()
	local ExactResults : { Collision.Box } = Collision.QueryBoundingVolumeHierarchyExact(Hierarchy, QueryBox, function(Box : Collision.Box) : Collision.Box
		return Box
	end)
	local ExactTime : number = os.clock() - StartTime

	print(string.format("Exact query found %d collisions in %.2fus", #ExactResults, ExactTime * 1000000))

	for _, CollisionBox in ExactResults do
		Debug.DrawBox(CollisionBox, COLLIDING_COLOR)
	end

	local SphereCenter : Vector3 = Vector3.new(0, 110, 0)
	local SphereRadius : number = 15
	StartTime = os.clock()
	local SphereHits : { Collision.Box } = Collision.QueryBoundingVolumeHierarchyWithSphere(Hierarchy, SphereCenter, SphereRadius)
	local SphereTime : number = os.clock() - StartTime

	print(string.format("Sphere query found %d hits in %.2fus", #SphereHits, SphereTime * 1000000))

	Debug.DrawSphere(SphereCenter, SphereRadius, Color3.fromRGB(255, 85, 255))

	local RayOrigin : Vector3 = Vector3.new(-100, 110, 0)
	local RayDirection : Vector3 = Vector3.new(1, 0, 0)
	StartTime = os.clock()
	local RayHit : Collision.RaycastHit<Collision.Box>? = Collision.RaycastAgainstBoundingVolumeHierarchy(
		Hierarchy,
		RayOrigin,
		RayDirection,
		200
	)
	local RayTime : number = os.clock() - StartTime

	if RayHit then
		print(string.format("Raycast hit at distance %.2f in %.2fus", RayHit.Distance, RayTime * 1000000))
		local HitPoint : Vector3 = RayOrigin + RayDirection * RayHit.Distance
		Debug.DrawLine(RayOrigin, HitPoint, COLLIDING_COLOR)
		Debug.DrawPoint(HitPoint, COLLIDING_COLOR)
	else
		print(string.format("Raycast missed in %.2fus", RayTime * 1000000))
		Debug.DrawRay(RayOrigin, RayDirection, 200, NOT_COLLIDING_COLOR)
	end
end

--============================================================================
-- Bounding Volume Hierarchy vs Spatial Hash Grid Comparison
--============================================================================

local function BoundingVolumeHierarchyVersusSpatialHashGridComparison() : ()
	print("\n=== Bounding Volume Hierarchy vs Spatial Hash Grid Comparison ===\n")

	local BoxCount : number = 5000
	local Boxes : { Collision.Box } = {}

	for Index = 1, BoxCount do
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

	local StartTime : number = os.clock()
	local Hierarchy : Collision.BoundingVolumeHierarchy<Collision.Box> = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local HierarchyBuildTime : number = os.clock() - StartTime

	StartTime = os.clock()
	local Grid : Collision.SpatialHashGrid<number> = Collision.SpatialHashGrid.New(5.5)
	for Index, Box in Boxes do
		Grid:Insert(Box, Index)
	end
	local GridBuildTime : number = os.clock() - StartTime

	print(`Build times for {BoxCount} boxes:`)
	print(string.format("  Bounding Volume Hierarchy: %.2fms", HierarchyBuildTime * 1000))
	print(string.format("  Spatial Hash Grid: %.2fms", GridBuildTime * 1000))

	local QueryBox : Collision.Box = Collision.Box.New(
		CFrame.new(100, 100, 100),
		Vector3.new(30, 30, 30)
	)

	local Iterations : number = 1000

	StartTime = os.clock()
	local HierarchyResults : number = 0
	for _ = 1, Iterations do
		HierarchyResults = #Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
	end
	local HierarchyQueryTime : number = (os.clock() - StartTime) / Iterations

	StartTime = os.clock()
	local GridResults : number = 0
	for _ = 1, Iterations do
		GridResults = #Grid:Query(QueryBox)
	end
	local GridQueryTime : number = (os.clock() - StartTime) / Iterations

	print(`\nQuery times (average of {Iterations} iterations):`)
	print(string.format("  Bounding Volume Hierarchy: %.2fus (%d candidates)", HierarchyQueryTime * 1000000, HierarchyResults))
	print(string.format("  Spatial Hash Grid: %.2fus (%d candidates)", GridQueryTime * 1000000, GridResults))
	print(string.format("  Bounding Volume Hierarchy is %.1fx faster", GridQueryTime / HierarchyQueryTime))

	local Origin : Vector3 = Vector3.new(-100, 100, 100)
	local Direction : Vector3 = Vector3.new(1, 0, 0)

	StartTime = os.clock()
	for _ = 1, Iterations do
		Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, Origin, Direction, 300)
	end
	local HierarchyRayTime : number = (os.clock() - StartTime) / Iterations

	print(`\nRaycast times (average of {Iterations} iterations):`)
	print(string.format("  Bounding Volume Hierarchy: %.2fus", HierarchyRayTime * 1000000))
	print(`  (Spatial Hash Grid doesn't support raycasting)`)
end

--============================================================================
-- Sweep and Prune Example
--============================================================================

local function SweepAndPruneExample() : ()
	print("\n=== Sweep and Prune Example ===\n")

	local BroadPhase : Collision.SweepAndPrune<string> = Collision.SweepAndPrune.New()
	local BoxA : Collision.Box = Collision.Box.New(CFrame.new(-3, 120, 0), Vector3.new(4, 4, 4))
	local BoxB : Collision.Box = Collision.Box.New(CFrame.new(0.5, 120, 0), Vector3.new(4, 4, 4))
	local BoxC : Collision.Box = Collision.Box.New(CFrame.new(8, 120, 0), Vector3.new(4, 4, 4))

	BroadPhase:Insert(BoxA, "A")
	BroadPhase:Insert(BoxB, "B")
	BroadPhase:Insert(BoxC, "C")

	local Pairs : { { string } } = BroadPhase:GetPairs()
	print(`Initial pair count: {BroadPhase:GetPairCount()}`)
	for _, Pair in Pairs do
		print(`  Pair: {Pair[1]} x {Pair[2]}`)
	end

	Debug.DrawBox(BoxA, Color3.fromRGB(0, 162, 255))
	Debug.DrawBox(BoxB, Color3.fromRGB(255, 170, 0))
	Debug.DrawBox(BoxC, NOT_COLLIDING_COLOR)

	BoxC:UpdateCoordinateFrame(CFrame.new(2.5, 120, 0))
	BroadPhase:Update("C", BoxC)

	local UpdatedPairs : { { string } } = BroadPhase:GetPairs()
	print(`After moving C inward: {BroadPhase:GetPairCount()} pairs`)
	for _, Pair in UpdatedPairs do
		print(`  Pair: {Pair[1]} x {Pair[2]}`)
	end

	Debug.DrawBox(BoxC, COLLIDING_COLOR)
end

--============================================================================
-- Generic Shape Result Example
--============================================================================

local function GenericShapeResultExample() : ()
	print("\n=== Generic Shape Result Example ===\n")

	local ShapeBox = Collision.Shape.Box(
		CFrame.new(0, 130, 0),
		Vector3.new(4, 4, 4)
	)

	local ShapeCylinder = Collision.Shape.Cylinder(
		CFrame.new(2.2, 130, 0) * CFrame.Angles(0, 0, math.rad(25)),
		5,
		1.25
	)

	local Hit : boolean = Collision.TestShapeAgainstShape(ShapeBox, ShapeCylinder)
	local Result = Collision.TestShapeAgainstShapeResult(ShapeBox, ShapeCylinder)

	print(`Generic shape boolean test: {Hit}`)
	print(`Generic shape result hit: {Result.Hit}`)
	if Result.Hit then
		print(`  Depth: {Result.Depth}`)
		print(`  Normal: {Result.Normal}`)
	end

	Debug.DrawBox(ShapeBox, if Result.Hit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)
	Debug.DrawCylinder(ShapeCylinder, if Result.Hit then COLLIDING_COLOR else NOT_COLLIDING_COLOR)

	if Result.Hit and Result.ContactA and Result.ContactB then
		Debug.DrawCollisionResult(Result.ContactA, Result.ContactB, Result.Normal)
	end
end

--============================================================================
-- Run All Examples with Debug Visualization
--============================================================================

local function RunAllWithDebug() : ()
	Debug.Enable()
	Debug.SetTransparency(0.5)

	print("=== Running All Examples with Debug Visualization ===\n")

	BasicCollisionExample()
	CapsuleCollisionExample()
	CylinderCollisionExample()
	MixedShapeCollisionExample()
	CapsuleCylinderPenetrationExample()
	CapsuleCylinderRaycastExample()
	RawSeparatingAxisTheoremExample()
	SpatialHashGridExample()
	QueryExamples()
	RaycastExample()
	PenetrationDepthExample()
	BoundingVolumeHierarchyExample()
	SweepAndPruneExample()
	GenericShapeResultExample()

	print("\n=== Debug Visualization Complete ===")
	print("Call Debug.Clear() to remove visualizations")
end

--============================================================================
-- Export Examples
--============================================================================

return {
	BasicCollision = BasicCollisionExample,
	CapsuleCollision = CapsuleCollisionExample,
	CylinderCollision = CylinderCollisionExample,
	MixedShapeCollision = MixedShapeCollisionExample,
	CapsuleCylinderPenetration = CapsuleCylinderPenetrationExample,
	CapsuleCylinderRaycast = CapsuleCylinderRaycastExample,
	PartCollision = PartCollisionExample,
	RawSeparatingAxisTheorem = RawSeparatingAxisTheoremExample,
	SpatialHashGrid = SpatialHashGridExample,
	Queries = QueryExamples,
	Raycast = RaycastExample,
	PenetrationDepth = PenetrationDepthExample,
	BoundingVolumeHierarchy = BoundingVolumeHierarchyExample,
	BoundingVolumeHierarchyVersusSpatialHashGrid = BoundingVolumeHierarchyVersusSpatialHashGridComparison,
	SweepAndPrune = SweepAndPruneExample,
	GenericShapeResult = GenericShapeResultExample,
	RunAllWithDebug = RunAllWithDebug,
}
