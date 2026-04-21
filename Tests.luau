--!strict

local Collision = require(script.Parent)

type TestResult = {
	Name : string,
	Passed : boolean,
	Error : string?,
}

type TestReport = {
	Passed : number,
	Failed : number,
	Results : { TestResult },
}

local Tests = {}

local function PairKey(A : string, B : string) : string
	if A < B then
		return `{A}|{B}`
	end
	return `{B}|{A}`
end

local function Assert(Condition : boolean, Message : string)
	if not Condition then
		error(Message, 2)
	end
end

local function AABBOverlap(BoxA : any, BoxB : any) : boolean
	local AMin = BoxA.AABBMin
	local AMax = BoxA.AABBMax
	local BMin = BoxB.AABBMin
	local BMax = BoxB.AABBMax

	return AMin.X <= BMax.X and BMin.X <= AMax.X
		and AMin.Y <= BMax.Y and BMin.Y <= AMax.Y
		and AMin.Z <= BMax.Z and BMin.Z <= AMax.Z
end

local function CollectSweepPairs(Pairs : { { string } }) : { [string] : boolean }
	local Result : { [string] : boolean } = {}
	for Index : number = 1, #Pairs do
		local Pair : { string } = Pairs[Index]
		Result[PairKey(Pair[1], Pair[2])] = true
	end
	return Result
end

local function CollectBruteForcePairs(Names : { string }, Boxes : { any }) : { [string] : boolean }
	local Result : { [string] : boolean } = {}
	for Left : number = 1, #Boxes do
		for Right : number = Left + 1, #Boxes do
			if AABBOverlap(Boxes[Left], Boxes[Right]) then
				Result[PairKey(Names[Left], Names[Right])] = true
			end
		end
	end
	return Result
end

local function AssertSamePairSet(Expected : { [string] : boolean }, Actual : { [string] : boolean }, Label : string)
	for Key : string in Expected do
		Assert(Actual[Key] == true, `{Label}: missing pair {Key}`)
	end
	for Key : string in Actual do
		Assert(Expected[Key] == true, `{Label}: unexpected pair {Key}`)
	end
end

local function SweepAndPruneRegression()
	local BroadPhase = Collision.SweepAndPrune.New()

	local BoxA = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local BoxB = Collision.Box.New(CFrame.new(4, 0, 0), Vector3.new(4, 4, 4))
	local BoxC = Collision.Box.New(CFrame.new(12, 0, 0), Vector3.new(0, 4, 4))

	BroadPhase:Insert(BoxA, "A")
	BroadPhase:Insert(BoxB, "B")
	BroadPhase:Insert(BoxC, "C")

	local InitialPairs = CollectSweepPairs(BroadPhase:GetPairs())
	Assert(BroadPhase:GetPairCount() == 1, "touching bounds should register as one pair")
	Assert(InitialPairs[PairKey("A", "B")] == true, "expected touching A/B pair")

	-- Duplicate inserts should behave like updates (no leaked endpoints / duplicate pairs).
	BroadPhase:Insert(BoxA, "A")
	Assert(BroadPhase:GetPairCount() == 1, "duplicate insert should not create extra pairs")

	BoxC:UpdateCoordinateFrame(CFrame.new(2, 0, 0))
	BroadPhase:Update("C", BoxC)

	local UpdatedPairs = CollectSweepPairs(BroadPhase:GetPairs())
	Assert(UpdatedPairs[PairKey("A", "C")] == true, "degenerate span should overlap A after update")
	Assert(UpdatedPairs[PairKey("B", "C")] == true, "degenerate span should overlap B after update")
end

local function SpatialHashGridRegression()
	local Grid = Collision.SpatialHashGrid.New(5)

	local BoxA = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local BoxB = Collision.Box.New(CFrame.new(3, 0, 0), Vector3.new(4, 4, 4))
	local BoxC = Collision.Box.New(CFrame.new(20, 0, 0), Vector3.new(4, 4, 4))

	Grid:Insert(BoxA, "A")
	Grid:Insert(BoxB, "B")
	Grid:Insert(BoxC, "C")

	Assert(Grid:GetCellCount() > 0, "grid should create cells after insertion")

	local BroadResults = Grid:Query(BoxA)
	local BroadSet : { [string] : boolean } = {}
	for Index : number = 1, #BroadResults do
		BroadSet[BroadResults[Index]] = true
	end

	Assert(BroadSet["A"] == true and BroadSet["B"] == true, "broad query should include overlapping entries")
	Assert(BroadSet["C"] == nil, "broad query should exclude distant entries")

	local ExactResults = Grid:QueryExact(BoxA)
	local ExactSet : { [string] : boolean } = {}
	for Index : number = 1, #ExactResults do
		ExactSet[ExactResults[Index]] = true
	end

	Assert(ExactSet["A"] == true and ExactSet["B"] == true, "exact query should preserve colliding entries")
	Assert(ExactSet["C"] == nil, "exact query should exclude non-colliding entries")

	Assert(Grid:Remove(BoxB, "B"), "remove should report success for present data")
	local AfterRemove = Grid:QueryExact(BoxA)
	Assert(#AfterRemove == 1 and AfterRemove[1] == "A", "exact query should shrink after removal")

	-- Removal should work even if the caller mutated the Box before removing it.
	-- (The grid tracks the last inserted cell-range per item.)
	local Moving = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	Grid:Insert(Moving, "Moving")
	Moving:UpdateCoordinateFrame(CFrame.new(100, 0, 0))
	Assert(Grid:Remove(Moving, "Moving"), "remove should succeed even if the box moved before removal")
	local BroadAfterMoveRemove = Grid:QueryBroad(BoxA)
	local BroadAfterSet : { [string] : boolean } = {}
	for Index : number = 1, #BroadAfterMoveRemove do
		BroadAfterSet[BroadAfterMoveRemove[Index]] = true
	end
	Assert(BroadAfterSet["Moving"] == nil, "removed moved item should not remain in old cells")

	-- Update should move an item between cells without requiring caller-managed remove+insert order.
	local UpdateGrid = Collision.SpatialHashGrid.New(5)
	local Moving2 = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	UpdateGrid:Insert(Moving2, "Moving2")
	Moving2:UpdateCoordinateFrame(CFrame.new(20, 0, 0))
	UpdateGrid:Update("Moving2", Moving2)

	local OldQueryBox = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local OldBroad = UpdateGrid:QueryBroad(OldQueryBox)
	for Index : number = 1, #OldBroad do
		Assert(OldBroad[Index] ~= "Moving2", "updated item should not remain in its old cell range")
	end

	local NewQueryBox = Collision.Box.New(CFrame.new(20, 0, 0), Vector3.new(4, 4, 4))
	local NewBroad = UpdateGrid:QueryBroad(NewQueryBox)
	local FoundMoving2 : boolean = false
	for Index : number = 1, #NewBroad do
		if NewBroad[Index] == "Moving2" then
			FoundMoving2 = true
			break
		end
	end
	Assert(FoundMoving2, "updated item should appear in its new cell range")

	-- QueryBroad returns cell-candidates; Query applies a cheap AABB filter on top.
	local CoarseGrid = Collision.SpatialHashGrid.New(10)
	local CoarseA = Collision.Box.New(CFrame.new(1, 0, 0), Vector3.new(2, 2, 2))
	local CoarseB = Collision.Box.New(CFrame.new(9, 0, 0), Vector3.new(2, 2, 2))
	CoarseGrid:Insert(CoarseA, "A")
	CoarseGrid:Insert(CoarseB, "B")

	local CoarseBroad = CoarseGrid:QueryBroad(CoarseA)
	local CoarseBroadSet : { [string] : boolean } = {}
	for Index : number = 1, #CoarseBroad do
		CoarseBroadSet[CoarseBroad[Index]] = true
	end
	Assert(CoarseBroadSet["A"] == true and CoarseBroadSet["B"] == true, "QueryBroad should include cell-sharing entries")

	local CoarseFiltered = CoarseGrid:Query(CoarseA)
	Assert(#CoarseFiltered == 1 and CoarseFiltered[1] == "A", "Query should filter by AABB overlap")
end

local function BoundingVolumeHierarchyAgreement()
	local Boxes = {
		Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(3, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(20, 0, 0), Vector3.new(4, 4, 4)),
	}

	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local QueryBox = Boxes[1]

	local BroadResults = Collision.QueryBoundingVolumeHierarchyBroadPhase(Hierarchy, QueryBox)
	local ExactResults = Collision.QueryBoundingVolumeHierarchyExactBoxBox(Hierarchy, QueryBox)

	local BroadCount : number = 0
	local ExactCount : number = 0
	for Index : number = 1, #Boxes do
		if AABBOverlap(QueryBox, Boxes[Index]) then
			BroadCount += 1
		end
		if Collision.TestBoxAgainstBox(QueryBox, Boxes[Index]) then
			ExactCount += 1
		end
	end

	Assert(#BroadResults == BroadCount, "BVH broad-phase query should match brute-force AABB results")
	Assert(#ExactResults == ExactCount, "BVH exact query should match brute-force exact results")

	local Stats = Collision.BoundingVolumeHierarchy.GetStatistics(Hierarchy)
	Assert(Stats.NodeCount > 0 and Stats.LeafCount > 0, "BVH statistics should be populated for non-empty trees")

	local EmptyBoxes : { any } = {}
	local Empty = Collision.BuildBoundingVolumeHierarchyFromBoxes(EmptyBoxes)
	local EmptyStats = Collision.BoundingVolumeHierarchy.GetStatistics(Empty)
	Assert(EmptyStats.NodeCount == 0 and EmptyStats.LeafCount == 0, "empty BVH statistics should be valid")
end

local function GenericShapeResultRegression()
	local BoxShape = Collision.Shape.Box(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local CylinderShape = Collision.Shape.Cylinder(
		CFrame.new(2.25, 0, 0) * CFrame.Angles(0, 0, math.rad(20)),
		5,
		1.25
	)

	local BooleanHit = Collision.TestShapeAgainstShape(BoxShape, CylinderShape)
	local Result = Collision.TestShapeAgainstShapeResult(BoxShape, CylinderShape)

	Assert(BooleanHit == Result.Hit, "generic boolean and generic result APIs should agree")
	Assert(Result.Hit, "generic result regression should produce a collision")
	Assert((Result.Depth or 0) >= 0, "manifold depth must be non-negative")
	Assert(Result.Normal ~= nil and Result.Normal.Magnitude > 0.9, "manifold normal must be normalized")
	Assert(Result.ContactA ~= nil and Result.ContactB ~= nil, "manifold contacts must be populated")
end

local function RandomizedSweepBroadPhaseRegression()
	math.randomseed(1337)
	math.random()

	for Iteration : number = 1, 20 do
		local BroadPhase = Collision.SweepAndPrune.New()
		local Names : { string } = {}
		local Boxes : { any } = {}

		for Index : number = 1, 12 do
			local BoxName : string = `B{Index}`
			local NewBox = Collision.Box.New(
				CFrame.new(
					math.random(-20, 20),
					math.random(-20, 20),
					math.random(-20, 20)
				) * CFrame.Angles(
					math.random() * math.pi * 0.25,
					math.random() * math.pi * 0.25,
					math.random() * math.pi * 0.25
				),
				Vector3.new(
					math.random(1, 5),
					math.random(1, 5),
					math.random(1, 5)
				)
			)

			Names[Index] = BoxName
			Boxes[Index] = NewBox
			BroadPhase:Insert(NewBox, BoxName)
		end

		local Expected = CollectBruteForcePairs(Names, Boxes)
		local Actual = CollectSweepPairs(BroadPhase:GetPairs())
		AssertSamePairSet(Expected, Actual, `random sweep iteration {Iteration}`)
	end
end

local function ConvexSolverCompatibilityRegression()
	local SphereA = Collision.Shape.Sphere(CFrame.new(0, 0, 0), 2)
	local SphereB = Collision.Shape.Sphere(CFrame.new(1, 0, 0), 2)

	Assert(Collision.ConvexSolver == Collision.GJK, "legacy GJK export should alias ConvexSolver")
	Assert(
		Collision.TestConvexShapes(SphereA, SphereB) == Collision.TestConvexShapesWithGJK(SphereA, SphereB),
		"legacy convex boolean alias should match the primary API"
	)
	Assert(
		Collision.TestConvexShapesResult(SphereA, SphereB).Hit == Collision.TestConvexShapesWithGJKResult(SphereA, SphereB).Hit,
		"legacy convex manifold alias should match the primary API"
	)
end

local function RandomizedConvexParityRegression()
	math.randomseed(7331)
	math.random()

	for _ = 1, 20 do
		local SphereA = Collision.Shape.Sphere(CFrame.new(math.random(-5, 5), 0, 0), math.random(1, 3))
		local SphereB = Collision.Shape.Sphere(CFrame.new(math.random(-5, 5), 0, 0), math.random(1, 3))
		Assert(
			Collision.TestSphereAgainstSphere(SphereA, SphereB) == Collision.TestConvexShapes(SphereA, SphereB),
			"sphere-sphere specialized test should match the convex fallback"
		)

		local BoxA = Collision.Shape.Box(CFrame.new(math.random(-5, 5), 0, 0), Vector3.new(4, 4, 4))
		local BoxB = Collision.Shape.Box(
			CFrame.new(math.random(-5, 5), 0, 0) * CFrame.Angles(0, math.random() * math.pi * 0.25, 0),
			Vector3.new(4, 4, 4)
		)
		Assert(
			Collision.TestBoxAgainstBox(BoxA, BoxB) == Collision.TestConvexShapes(BoxA, BoxB),
			"box-box specialized test should match the convex fallback"
		)

		local SphereShape = Collision.Shape.Sphere(CFrame.new(math.random(-5, 5), 0, 0), 2)
		local BoxShape = Collision.Shape.Box(CFrame.new(math.random(-5, 5), 0, 0), Vector3.new(4, 4, 4))
		Assert(
			Collision.TestSphereAgainstBoxTyped(SphereShape, BoxShape) == Collision.TestConvexShapes(SphereShape, BoxShape),
			"sphere-box specialized test should match the convex fallback"
		)
	end
end

local function RaycastDegenerateDirectionRegression()
	local Origin : Vector3 = Vector3.new(0, 0, 0)
	local Zero : Vector3 = Vector3.zero

	local Box = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	Assert(Collision.RaycastAgainstBox(Origin, Zero, Box) == nil, "zero-direction box raycast should return nil")

	local Sphere = Collision.Sphere.New(CFrame.new(0, 0, 0), 2)
	Assert(Collision.RaycastAgainstSphere(Origin, Zero, Sphere) == nil, "zero-direction sphere raycast should return nil")

	local Capsule = Collision.Capsule.New(CFrame.new(0, 0, 0), 5, 1)
	Assert(Collision.RaycastAgainstCapsule(Origin, Zero, Capsule) == nil, "zero-direction capsule raycast should return nil")

	local Cylinder = Collision.Cylinder.New(CFrame.new(0, 0, 0), 5, 1)
	Assert(Collision.RaycastAgainstCylinder(Origin, Zero, Cylinder) == nil, "zero-direction cylinder raycast should return nil")

	local BVH = Collision.BuildBoundingVolumeHierarchyFromBoxes({ Box })
	Assert(Collision.RaycastAgainstBoundingVolumeHierarchy(BVH, Origin, Zero, 10) == nil, "zero-direction BVH raycast should return nil")
	local All = Collision.RaycastAllAgainstBoundingVolumeHierarchy(BVH, Origin, Zero, 10)
	Assert(#All == 0, "zero-direction BVH raycast-all should return empty")
end

local TestCases : { { Name : string, Run : () -> () } } = {
	{ Name = "SweepAndPruneRegression", Run = SweepAndPruneRegression },
	{ Name = "SpatialHashGridRegression", Run = SpatialHashGridRegression },
	{ Name = "BoundingVolumeHierarchyAgreement", Run = BoundingVolumeHierarchyAgreement },
	{ Name = "GenericShapeResultRegression", Run = GenericShapeResultRegression },
	{ Name = "ConvexSolverCompatibilityRegression", Run = ConvexSolverCompatibilityRegression },
	{ Name = "RaycastDegenerateDirectionRegression", Run = RaycastDegenerateDirectionRegression },
	{ Name = "RandomizedSweepBroadPhaseRegression", Run = RandomizedSweepBroadPhaseRegression },
	{ Name = "RandomizedConvexParityRegression", Run = RandomizedConvexParityRegression },
}

function Tests.RunAll() : TestReport
	local Results : { TestResult } = {}
	local Passed : number = 0
	local Failed : number = 0

	for Index : number = 1, #TestCases do
		local TestCase = TestCases[Index]
		local Success : boolean, ErrorValue = pcall(TestCase.Run)
		if Success then
			Passed += 1
		else
			Failed += 1
		end

		Results[Index] = {
			Name = TestCase.Name,
			Passed = Success,
			Error = if Success then nil else tostring(ErrorValue),
		}
	end

	return {
		Passed = Passed,
		Failed = Failed,
		Results = Results,
	}
end

function Tests.RunOrError() : TestReport
	local Report : TestReport = Tests.RunAll()
	Assert(Report.Failed == 0, `test run failed with {Report.Failed} failures`)
	return Report
end

return Tests
