--!strict

local Collision = require(script.Parent)
local os_clock = os.clock

type TestResult = {
	Name : string,
	Passed : boolean,
	Error : string?,
	DurationMs : number,
}

type TestReport = {
	Passed : number,
	Failed : number,
	DurationMs : number,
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

local function FormatDurationMs(DurationMs : number) : string
	return string.format("%.3f ms", DurationMs)
end

local function AssertOrthonormalFrame(CoordinateFrame : CFrame, Label : string)
	local X : Vector3 = CoordinateFrame.XVector
	local Y : Vector3 = CoordinateFrame.YVector
	local Z : Vector3 = CoordinateFrame.ZVector

	Assert(CoordinateFrame == CoordinateFrame, `{Label}: coordinate frame must not contain NaNs`)
	Assert(math.abs(X:Dot(Y)) < 1e-4, `{Label}: X/Y axes must stay orthogonal`)
	Assert(math.abs(X:Dot(Z)) < 1e-4, `{Label}: X/Z axes must stay orthogonal`)
	Assert(math.abs(Y:Dot(Z)) < 1e-4, `{Label}: Y/Z axes must stay orthogonal`)
	Assert(math.abs(X.Magnitude - 1) < 1e-4, `{Label}: X axis must stay unit length`)
	Assert(math.abs(Y.Magnitude - 1) < 1e-4, `{Label}: Y axis must stay unit length`)
	Assert(math.abs(Z.Magnitude - 1) < 1e-4, `{Label}: Z axis must stay unit length`)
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

local function CountPairSet(Pairs : { [string] : boolean }) : number
	local Count : number = 0
	for _ : string in Pairs do
		Count += 1
	end
	return Count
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

local function SweepAndPruneBatchRegression()
	local BroadPhase = Collision.SweepAndPrune.New()

	local BoxA = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local BoxB = Collision.Box.New(CFrame.new(4, 0, 0), Vector3.new(4, 4, 4))

	BroadPhase:BeginBatch()
	BroadPhase:Insert(BoxA, "A")
	BroadPhase:Insert(BoxB, "B")
	local BatchCountOk : boolean = pcall(function()
		BroadPhase:GetPairCount()
	end)
	Assert(not BatchCountOk, "GetPairCount should fail while pair state is dirty inside a batch")
	local BatchPairsOk : boolean = pcall(function()
		BroadPhase:GetPairs()
	end)
	Assert(not BatchPairsOk, "GetPairs should fail while pair state is dirty inside a batch")
	BroadPhase:EndBatch()

	Assert(BroadPhase:GetPairCount() == 1, "touching bounds should register after batch end")
	local Pairs = CollectSweepPairs(BroadPhase:GetPairs())
	Assert(Pairs[PairKey("A", "B")] == true, "expected A/B pair after batch end")

	-- Nested batches should only rebuild at the final EndBatch.
	BroadPhase:BeginBatch()
	BroadPhase:BeginBatch()
	BoxB:UpdateCoordinateFrame(CFrame.new(12, 0, 0))
	BroadPhase:Update("B", BoxB)
	local NestedCountOk : boolean = pcall(function()
		BroadPhase:GetPairCount()
	end)
	Assert(not NestedCountOk, "GetPairCount should fail for dirty nested batches too")
	BroadPhase:EndBatch()
	local MidBatchCountOk : boolean = pcall(function()
		BroadPhase:GetPairCount()
	end)
	Assert(not MidBatchCountOk, "rebuild should still be deferred until final EndBatch")
	BroadPhase:EndBatch()
	Assert(BroadPhase:GetPairCount() == 0, "after moving apart, final batch end should rebuild to zero pairs")
end

local function SweepAndPruneDeterministicOrderingRegression()
	local BroadPhase = Collision.SweepAndPrune.New()

	local BoxA = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(6, 6, 6))
	local BoxB = Collision.Box.New(CFrame.new(1, 0, 0), Vector3.new(6, 6, 6))
	local BoxC = Collision.Box.New(CFrame.new(2, 0, 0), Vector3.new(6, 6, 6))

	BroadPhase:Insert(BoxA, "A")
	BroadPhase:Insert(BoxB, "B")
	BroadPhase:Insert(BoxC, "C")

	local FirstPairs = BroadPhase:GetPairs()
	local SecondPairs = BroadPhase:GetPairs()

	Assert(#FirstPairs == 3 and #SecondPairs == 3, "deterministic ordering regression expects three overlaps")

	local ExpectedSet : { [string] : boolean } = {
		[PairKey("A", "B")] = true,
		[PairKey("A", "C")] = true,
		[PairKey("B", "C")] = true,
	}
	local FirstSequence : { string } = {}
	local SecondSequence : { string } = {}
	for Index : number = 1, #FirstPairs do
		FirstSequence[Index] = PairKey(FirstPairs[Index][1], FirstPairs[Index][2])
		SecondSequence[Index] = PairKey(SecondPairs[Index][1], SecondPairs[Index][2])
		Assert(ExpectedSet[FirstSequence[Index]] == true, `unexpected pair in deterministic ordering regression: {FirstSequence[Index]}`)
	end
	for Index : number = 1, #FirstSequence do
		Assert(
			SecondSequence[Index] == FirstSequence[Index],
			`deterministic sweep ordering must be stable across repeated reads ({Index})`
		)
	end
end

local function SweepAndPruneIncrementalParityRegression()
	math.randomseed(2026)
	math.random()

	for Iteration : number = 1, 10 do
		local BroadPhase = Collision.SweepAndPrune.New()
		local Names : { string } = {}
		local Boxes : { any } = {}

		for Index : number = 1, 10 do
			local BoxName : string = `S{Iteration}_{Index}`
			local NewBox = Collision.Box.New(
				CFrame.new(
					math.random(-25, 25),
					math.random(-25, 25),
					math.random(-25, 25)
				) * CFrame.Angles(
					math.random() * math.pi * 0.25,
					math.random() * math.pi * 0.25,
					math.random() * math.pi * 0.25
				),
				Vector3.new(
					math.random(0, 5),
					math.random(1, 5),
					math.random(1, 5)
				)
			)

			Names[#Names + 1] = BoxName
			Boxes[#Boxes + 1] = NewBox
			BroadPhase:Insert(NewBox, BoxName)

			local ExpectedInsert = CollectBruteForcePairs(Names, Boxes)
			local ActualInsert = CollectSweepPairs(BroadPhase:GetPairs())
			AssertSamePairSet(ExpectedInsert, ActualInsert, `incremental insert parity iteration {Iteration}, step {Index}`)
			Assert(BroadPhase:GetPairCount() == CountPairSet(ExpectedInsert), `pair count mismatch after insert iteration {Iteration}, step {Index}`)
		end

		for RemoveIndex : number = #Names, 1, -1 do
			BroadPhase:Remove(Names[RemoveIndex])
			table.remove(Names, RemoveIndex)
			table.remove(Boxes, RemoveIndex)

			local ExpectedRemove = CollectBruteForcePairs(Names, Boxes)
			local ActualRemove = CollectSweepPairs(BroadPhase:GetPairs())
			AssertSamePairSet(ExpectedRemove, ActualRemove, `incremental remove parity iteration {Iteration}, step {RemoveIndex}`)
			Assert(BroadPhase:GetPairCount() == CountPairSet(ExpectedRemove), `pair count mismatch after remove iteration {Iteration}, step {RemoveIndex}`)
		end
	end
end

local function SweepAndPrunePairKeySafetyRegression()
	local UnsafeNextId : number = 67108864
	local BoxA = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))

	local OverflowBroadPhase = Collision.SweepAndPrune.New()
	local OverflowData : any = OverflowBroadPhase
	OverflowData.NextId = UnsafeNextId

	local OverflowOk : boolean, OverflowError = pcall(function()
		OverflowBroadPhase:Insert(BoxA, "Overflow")
	end)
	Assert(not OverflowOk, "SweepAndPrune should fail loudly once ids exceed the safe Cantor-pair range")
	Assert(
		string.find(tostring(OverflowError), "safe Cantor-pair id range", 1, true) ~= nil,
		"precision guard should explain why the insert failed"
	)

	local RecycledBroadPhase = Collision.SweepAndPrune.New()
	local RecycledData : any = RecycledBroadPhase
	RecycledData.NextId = UnsafeNextId
	RecycledData.FreeIds[1] = 12

	local RecycledOk : boolean, RecycledError = pcall(function()
		RecycledBroadPhase:Insert(BoxA, "Recycled")
	end)
	Assert(RecycledOk, `recycled ids should be consumed before NextId overflow ({tostring(RecycledError)})`)
	Assert((RecycledData.Records["Recycled"] :: any).Id == 12, "recycled insert should reuse the available free id")
	Assert(RecycledData.NextId == UnsafeNextId, "recycled insert should not advance NextId")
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

	local ExactWithoutSelf = Grid:QueryExact(BoxA, "A")
	Assert(#ExactWithoutSelf == 1 and ExactWithoutSelf[1] == "B", "exact query should support excluding self data")

	local BroadWithoutSelf = Grid:QueryBroad(BoxA, "A")
	Assert(#BroadWithoutSelf == 1 and BroadWithoutSelf[1] == "B", "broad query should support excluding self data")

	local FilteredWithoutSelf = Grid:Query(BoxA, "A")
	Assert(#FilteredWithoutSelf == 1 and FilteredWithoutSelf[1] == "B", "filtered query should support excluding self data")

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

local function BoundingVolumeHierarchyNoSharedTraversalStateRegression()
	local Boxes = {
		Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(6, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(12, 0, 0), Vector3.new(4, 4, 4)),
	}

	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local RawHierarchy : any = Hierarchy

	Assert(RawHierarchy.TraversalStack == nil, "BVH should not keep a shared AABB traversal stack on the hierarchy")
	Assert(RawHierarchy.SphereTraversalStack == nil, "BVH should not keep a shared sphere traversal stack on the hierarchy")
	Assert(RawHierarchy.PointTraversalStack == nil, "BVH should not keep a shared point traversal stack on the hierarchy")
	Assert(RawHierarchy.RaycastTraversalStack == nil, "BVH should not keep a shared raycast traversal stack on the hierarchy")
	Assert(RawHierarchy.RaycastAllTraversalStack == nil, "BVH should not keep a shared raycast-all traversal stack on the hierarchy")
	Assert(RawHierarchy.ExactQueryStack == nil, "BVH should not keep a shared exact-query traversal stack on the hierarchy")

	local QueryBox = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(8, 8, 8))
	local BroadResults = Collision.QueryBoundingVolumeHierarchyBroadPhase(Hierarchy, QueryBox)
	Assert(#BroadResults >= 2, "BVH broad-phase query should still work after removing shared traversal scratch")

	local SphereResults = Collision.QueryBoundingVolumeHierarchyWithSphere(Hierarchy, Vector3.new(0, 0, 0), 6)
	Assert(#SphereResults >= 1, "BVH sphere query should still work after removing shared traversal scratch")

	local PointResults = Collision.QueryBoundingVolumeHierarchyWithPoint(Hierarchy, Vector3.new(0, 0, 0))
	Assert(#PointResults >= 1, "BVH point query should still work after removing shared traversal scratch")

	local Hit = Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, Vector3.new(-20, 0, 0), Vector3.xAxis, 40)
	Assert(Hit ~= nil and (Hit :: any).Data == Boxes[1], "BVH raycast should still work after removing shared traversal scratch")

	local AllHits = Collision.RaycastAllAgainstBoundingVolumeHierarchy(Hierarchy, Vector3.new(-20, 0, 0), Vector3.xAxis, 40)
	Assert(#AllHits == 3, "BVH raycast-all should still return every forward hit after removing shared traversal scratch")
end

local function BoundingVolumeHierarchyRaycastAgreement()
	local Boxes = {
		Collision.Box.New(CFrame.new(-4, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(3, 1, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(10, -2, 0), Vector3.new(4, 4, 4)),
	}

	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local Rays = {
		{ Origin = Vector3.new(-20, 0, 0), Direction = Vector3.new(1, 0, 0), Expected = Boxes[1] },
		{ Origin = Vector3.new(-20, 1, 0), Direction = Vector3.new(1, 0, 0), Expected = Boxes[1] },
		{ Origin = Vector3.new(-20, 3.01, 0), Direction = Vector3.new(1, -1e-9, 0), Expected = nil },
		{ Origin = Vector3.new(-20, 2.5, 0), Direction = Vector3.new(1, 1e-9, 0), Expected = Boxes[2] },
		{ Origin = Vector3.new(3, 10, 0), Direction = Vector3.new(0, -1, 0), Expected = Boxes[2] },
	}

	for Index : number = 1, #Rays do
		local Ray = Rays[Index]
		local ExpectedBox : any = nil
		local ExpectedDistance : number? = nil

		for BoxIndex : number = 1, #Boxes do
			local Distance : number? = Collision.RaycastAgainstBox(Ray.Origin, Ray.Direction, Boxes[BoxIndex])
			if Distance ~= nil and (ExpectedDistance == nil or Distance < ExpectedDistance) then
				ExpectedDistance = Distance
				ExpectedBox = Boxes[BoxIndex]
			end
		end

		Assert(ExpectedBox == Ray.Expected, `raycast regression {Index}: expected fixture setup mismatch`)

		local Actual = Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, Ray.Origin, Ray.Direction, 100)
		if ExpectedBox == nil then
			Assert(Actual == nil, `raycast regression {Index}: expected no hit`)
		else
			Assert(Actual ~= nil, `raycast regression {Index}: expected a hit`)
			Assert(Actual.Data == ExpectedBox, `raycast regression {Index}: wrong hit target`)
			Assert(ExpectedDistance ~= nil and math.abs(Actual.Distance - ExpectedDistance) < 1e-4, `raycast regression {Index}: wrong hit distance`)
		end
	end
end

local function BoundingVolumeHierarchyRaycastMaximumDistanceRegression()
	local TargetBox = Collision.Box.New(CFrame.new(10, 0, 0), Vector3.new(4, 4, 4))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ TargetBox })
	local Origin : Vector3 = Vector3.new(0, 0, 0)
	local Direction : Vector3 = Vector3.new(1, 0, 0)

	Assert(
		Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, Origin, Direction, 7) == nil,
		"BVH raycast should respect maximum distance when the first hit is beyond the limit"
	)

	local Hit = Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, Origin, Direction, 8)
	Assert(Hit ~= nil, "BVH raycast should hit when the distance limit reaches the box entry point")
	Assert(math.abs((Hit :: any).Distance - 8) < 1e-4, "BVH raycast distance should match the box entry distance")
end

local function BoundingVolumeHierarchyLargeQueryRegression()
	local Boxes : { any } = table.create(96)
	for Index : number = 1, 96 do
		Boxes[Index] = Collision.Box.New(
			CFrame.new((Index - 48) * 3, 0, 0),
			Vector3.new(2, 2, 2)
		)
	end

	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local QueryBox = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(600, 20, 20))

	local BroadResults = Collision.QueryBoundingVolumeHierarchyBroadPhase(Hierarchy, QueryBox)
	local ExactResults = Collision.QueryBoundingVolumeHierarchyExactBoxBox(Hierarchy, QueryBox)

	Assert(#BroadResults == #Boxes, "large BVH broad query should traverse the full tree")
	Assert(#ExactResults == #Boxes, "large BVH exact query should traverse the full tree")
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

	Assert(Collision.Convex == Collision.ConvexSolver, "Convex export should alias ConvexSolver")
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

local function ConvexSolverDegenerateManifoldRegression()
	-- This constructs a fully degenerate "shape" where all support points are identical, which forces
	-- EPA's simplex expansion to fail. We should still return a sane manifold (not silent zeros).
	local P : vector = vector.create(1, 2, 3)

	local function SupportA(_ : vector) : vector
		return P
	end

	local function SupportB(_ : vector) : vector
		return P
	end

	local Hit : boolean, Manifold : any = Collision.ConvexSolver.TestWithManifold(SupportA, SupportB)
	Assert(Hit and Manifold ~= nil, "degenerate manifold regression should report a hit")
	Assert(Manifold.Depth >= 0, "degenerate manifold depth must be non-negative")

	local CA : vector = Manifold.ContactA
	local CB : vector = Manifold.ContactB
	Assert(CA.x == P.x and CA.y == P.y and CA.z == P.z, "degenerate manifold ContactA should come from witness points")
	Assert(CB.x == P.x and CB.y == P.y and CB.z == P.z, "degenerate manifold ContactB should come from witness points")
end

local function ConvexSolverDistanceRegression()
	local SphereA = Collision.Shape.Sphere(CFrame.new(0, 0, 0), 1)
	local SphereB = Collision.Shape.Sphere(CFrame.new(5, 0, 0), 1)

	local Hit : boolean, Distance : number, Normal : any, ClosestA : any, ClosestB : any =
		Collision.ConvexSolver.DistancePrimitives("Sphere", SphereA, "Sphere", SphereB)

	Assert(not Hit, "distance query should report non-intersection")
	Assert(math.abs(Distance - 3) < 1e-3, `expected sphere-sphere distance ~3, got {Distance}`)
	Assert(Normal ~= nil and math.abs(Normal.x * Normal.x + Normal.y * Normal.y + Normal.z * Normal.z - 1) < 1e-3, "distance normal must be unit length")
	Assert(ClosestA ~= nil and ClosestB ~= nil, "distance query must return closest points")

	-- Intersecting case should return Hit=true and distance=0.
	local SphereC = Collision.Shape.Sphere(CFrame.new(0.5, 0, 0), 1)
	local Hit2 : boolean, Distance2 : number = Collision.ConvexSolver.DistancePrimitives("Sphere", SphereA, "Sphere", SphereC)
	Assert(Hit2 and Distance2 == 0, "intersecting distance query should return (true, 0)")
	local _, _, _, HitClosestA, HitClosestB = Collision.ConvexSolver.DistancePrimitives("Sphere", SphereA, "Sphere", SphereC)
	Assert(HitClosestA ~= nil and HitClosestB ~= nil, "intersecting distance query should still return approximate witness points")
end

local function ConvexSolverWarmStartRegression()
	local CylinderA = Collision.Cylinder.New(CFrame.new(0, 0, 0), 5, 1.25)
	local CylinderB = Collision.Cylinder.New(
		CFrame.new(2.25, 0, 0) * CFrame.Angles(0, 0, math.rad(20)),
		5,
		1.25
	)

	local First = Collision.TestCylinderAgainstCylinderResult(CylinderA, CylinderB)
	local Second = Collision.TestCylinderAgainstCylinderResult(CylinderA, CylinderB)

	Assert(First.Hit and Second.Hit, "warm-start regression expects repeated cylinder results to stay colliding")
	Assert(
		math.abs((First.Depth :: number) - (Second.Depth :: number)) < 1e-4,
		"warm-started cylinder result should preserve penetration depth"
	)
	Assert(
		First.Normal ~= nil and Second.Normal ~= nil and ((First.Normal :: Vector3) - (Second.Normal :: Vector3)).Magnitude < 1e-4,
		"warm-started cylinder result should preserve the contact normal"
	)

	local Reverse = Collision.TestCylinderAgainstCylinderResult(CylinderB, CylinderA)
	Assert(Reverse.Hit, "reverse-order warm-start regression expects a collision")
	Assert(
		Reverse.Normal ~= nil and First.Normal ~= nil and (Reverse.Normal :: Vector3):Dot(First.Normal :: Vector3) < -0.99,
		"reverse-order warm-start regression should flip the cached contact normal"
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

local function RaycastCapsuleNearParallelRegression()
	local TargetCapsule = Collision.Capsule.New(CFrame.new(0, 0, 0), 10, 1)
	local StartCapSphere = Collision.Sphere.New(CFrame.new(TargetCapsule.PointA), TargetCapsule.Radius)

	local NearParallelHitOrigin : Vector3 = Vector3.new(0.25, -10, 0)
	local NearParallelHitDirection : Vector3 = Vector3.new(1e-7, 1, 0)

	local CapsuleHit : number? = Collision.RaycastAgainstCapsule(
		NearParallelHitOrigin,
		NearParallelHitDirection,
		TargetCapsule
	)
	local SphereHit : number? = Collision.RaycastAgainstSphere(
		NearParallelHitOrigin,
		NearParallelHitDirection,
		StartCapSphere
	)

	Assert(CapsuleHit ~= nil, "near-parallel capsule raycast should still hit the start cap")
	Assert(SphereHit ~= nil, "near-parallel control sphere raycast should hit the start cap")
	Assert(
		math.abs((CapsuleHit :: number) - (SphereHit :: number)) < 1e-4,
		"near-parallel capsule raycast should agree with the start-cap sphere hit distance"
	)

	local NearParallelMissOrigin : Vector3 = Vector3.new(1.5, -10, 0)
	local NearParallelMissDirection : Vector3 = Vector3.new(1e-7, 1, 0)
	Assert(
		Collision.RaycastAgainstCapsule(NearParallelMissOrigin, NearParallelMissDirection, TargetCapsule) == nil,
		"near-parallel capsule raycast should not report a false hit when the ray stays outside the radius"
	)
end

local function ShapeCastAgainstBoundingVolumeHierarchyRegression()
	local Wall = Collision.Shape.Box(CFrame.new(5, 0, 0), Vector3.new(2, 8, 8))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ Wall })
	local MovingCapsule = Collision.Shape.Capsule(CFrame.new(0, 0, 0), 4, 1)

	local Hit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Vector3.new(10, 0, 0)
	)
	Assert(Hit ~= nil, "capsule cast should hit the wall box")
	Assert((Hit :: any).Data == Wall, "capsule cast should return the hit box")
	Assert(not (Hit :: any).StartedOverlapping, "capsule cast should not report a clean sweep as started-overlapping")
	Assert(math.abs((Hit :: any).Time - 0.3) < 2e-2, "capsule cast should hit at the expected normalized time")
	Assert(math.abs((Hit :: any).Distance - 3) < 2e-1, "capsule cast distance should match the traveled distance to impact")
	Assert((Hit :: any).Normal ~= nil and ((Hit :: any).Normal :: Vector3).X > 0.9, "capsule cast normal should point from the capsule toward the box")

	local Miss = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Vector3.new(-10, 0, 0)
	)
	Assert(Miss == nil, "capsule cast moving away from the wall should miss")

	local OverlapWall = Collision.Shape.Box(CFrame.new(0.5, 0, 0), Vector3.new(2, 8, 8))
	local OverlapHierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ OverlapWall })
	local OverlapHit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		OverlapHierarchy,
		MovingCapsule,
		Vector3.zero
	)
	Assert(OverlapHit ~= nil, "capsule cast should report a hit when starting overlapped")
	Assert((OverlapHit :: any).StartedOverlapping, "start-overlap capsule cast should set StartedOverlapping")
	Assert((OverlapHit :: any).Time == 0 and (OverlapHit :: any).Distance == 0, "start-overlap capsule cast should return immediate impact")
end

local function ShapeCastZeroDeltaRegression()
	local Wall = Collision.Shape.Box(CFrame.new(5, 0, 0), Vector3.new(2, 8, 8))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ Wall })
	local MovingCapsule = Collision.Shape.Capsule(CFrame.new(0, 0, 0), 4, 1)

	local Miss = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Vector3.zero
	)
	Assert(Miss == nil, "zero-delta cast without overlap should return nil")

	local OverlapWall = Collision.Shape.Box(CFrame.new(0.5, 0, 0), Vector3.new(2, 8, 8))
	local OverlapHierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ OverlapWall })
	local OverlapHit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		OverlapHierarchy,
		MovingCapsule,
		Vector3.zero
	)
	Assert(OverlapHit ~= nil, "zero-delta cast with overlap should return an immediate hit")
	Assert((OverlapHit :: any).StartedOverlapping, "zero-delta overlap cast should set StartedOverlapping")
	Assert((OverlapHit :: any).Time == 0 and (OverlapHit :: any).Distance == 0, "zero-delta overlap cast should be immediate")
end

local function ShapeCastBroadPhaseFalsePositiveRegression()
	local CornerCandidate = Collision.Shape.Box(CFrame.new(5, 2.2, 2.2), Vector3.new(1.5, 1.5, 1.5))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ CornerCandidate })
	local MovingCapsule = Collision.Shape.Capsule(CFrame.new(0, 0, 0), 4, 1)

	local Hit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Vector3.new(10, 0, 0)
	)
	Assert(Hit == nil, "cast should reject BVH candidates that only overlap the swept AABB, not the actual swept shape")
end

local function SphereCastFastPathRegression()
	local NearWall = Collision.Box.New(CFrame.new(4, 0, 0), Vector3.new(2, 8, 8))
	local FarWall = Collision.Box.New(CFrame.new(8, 0, 0), Vector3.new(2, 8, 8))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ FarWall, NearWall })
	local MovingSphere = Collision.Shape.Sphere(CFrame.new(0, 0, 0), 1)
	local Delta : Vector3 = Vector3.new(12, 0, 0)

	local FastHit = Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingSphere,
		Delta
	)
	local GenericHit = Collision.ShapeCastAgainstBoundingVolumeHierarchy(
		Hierarchy,
		MovingSphere,
		Delta,
		function(TargetBox : Collision.Box)
			return Collision.Shape.Box(TargetBox.CoordinateFrame, TargetBox.Size)
		end
	)

	Assert(FastHit ~= nil, "sphere cast fast path should report a hit")
	Assert(GenericHit ~= nil, "sphere cast generic path should report a hit")
	Assert((FastHit :: any).Data == NearWall, "sphere cast fast path should choose the near wall")
	Assert((GenericHit :: any).Data == NearWall, "sphere cast generic path should choose the near wall")
	Assert(
		math.abs((FastHit :: any).Time - (1 / 6)) < 1e-3,
		"sphere cast fast path should return the exact analytic impact time"
	)
	Assert(
		math.abs((GenericHit :: any).Time - (1 / 6)) < 4e-2,
		"sphere cast generic path should stay close to the analytic impact time"
	)
	Assert(
		math.abs((FastHit :: any).Distance - 2) < 1e-2,
		"sphere cast fast path distance should match the analytic travel distance"
	)
	Assert(
		(FastHit :: any).Normal ~= nil and (GenericHit :: any).Normal ~= nil
			and (((FastHit :: any).Normal :: Vector3) - ((GenericHit :: any).Normal :: Vector3)).Magnitude < 2e-2,
		"sphere cast fast path normal should match the generic shape cast"
	)

	local CornerMissHierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({
		Collision.Box.New(CFrame.new(5, 2.2, 2.2), Vector3.new(1.5, 1.5, 1.5))
	})
	local CornerMissFast = Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(
		CornerMissHierarchy,
		MovingSphere,
		Vector3.new(10, 0, 0)
	)
	local CornerMissGeneric = Collision.ShapeCastAgainstBoundingVolumeHierarchy(
		CornerMissHierarchy,
		MovingSphere,
		Vector3.new(10, 0, 0),
		function(TargetBox : Collision.Box)
			return Collision.Shape.Box(TargetBox.CoordinateFrame, TargetBox.Size)
		end
	)

	Assert(CornerMissFast == nil, "sphere cast fast path should reject corner false positives")
	Assert(CornerMissGeneric == nil, "sphere cast generic path should reject corner false positives")
end

local function CapsuleCastFastPathRegression()
	local NearWall = Collision.Box.New(CFrame.new(4, 0, 0), Vector3.new(2, 8, 8))
	local FarWall = Collision.Box.New(CFrame.new(8, 0, 0), Vector3.new(2, 8, 8))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ FarWall, NearWall })
	local MovingCapsule = Collision.Shape.Capsule(CFrame.new(0, 0, 0), 4, 1)
	local Delta : Vector3 = Vector3.new(12, 0, 0)

	local FastHit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Delta
	)
	local GenericHit = Collision.ShapeCastAgainstBoundingVolumeHierarchy(
		Hierarchy,
		MovingCapsule,
		Delta,
		function(TargetBox : Collision.Box)
			return Collision.Shape.Box(TargetBox.CoordinateFrame, TargetBox.Size)
		end
	)

	Assert(FastHit ~= nil, "capsule cast fast path should report a hit")
	Assert(GenericHit ~= nil, "capsule cast generic path should report a hit")
	Assert((FastHit :: any).Data == NearWall, "capsule cast fast path should choose the near wall")
	Assert((GenericHit :: any).Data == NearWall, "capsule cast generic path should choose the near wall")
	Assert(
		math.abs((FastHit :: any).Time - (GenericHit :: any).Time) < 2e-2,
		"capsule cast fast path time should match the generic shape cast"
	)
	Assert(
		math.abs((FastHit :: any).Distance - (GenericHit :: any).Distance) < 2e-1,
		"capsule cast fast path distance should match the generic shape cast"
	)
	Assert(
		(FastHit :: any).Normal ~= nil and (GenericHit :: any).Normal ~= nil
			and (((FastHit :: any).Normal :: Vector3) - ((GenericHit :: any).Normal :: Vector3)).Magnitude < 2e-2,
		"capsule cast fast path normal should match the generic shape cast"
	)

	local CornerMissHierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({
		Collision.Box.New(CFrame.new(5, 2.2, 2.2), Vector3.new(1.5, 1.5, 1.5))
	})
	local CornerMissFast = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		CornerMissHierarchy,
		MovingCapsule,
		Vector3.new(10, 0, 0)
	)
	local CornerMissGeneric = Collision.ShapeCastAgainstBoundingVolumeHierarchy(
		CornerMissHierarchy,
		MovingCapsule,
		Vector3.new(10, 0, 0),
		function(TargetBox : Collision.Box)
			return Collision.Shape.Box(TargetBox.CoordinateFrame, TargetBox.Size)
		end
	)

	Assert(CornerMissFast == nil, "capsule cast fast path should reject corner false positives")
	Assert(CornerMissGeneric == nil, "capsule cast generic path should reject corner false positives")
end

local function ShapeCastClosestHitRegression()
	local NearWall = Collision.Shape.Box(CFrame.new(4, 0, 0), Vector3.new(2, 8, 8))
	local FarWall = Collision.Shape.Box(CFrame.new(8, 0, 0), Vector3.new(2, 8, 8))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ FarWall, NearWall })
	local MovingCapsule = Collision.Shape.Capsule(CFrame.new(0, 0, 0), 4, 1)

	local Hit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Vector3.new(12, 0, 0)
	)
	Assert(Hit ~= nil, "closest-hit regression expects a hit")
	Assert((Hit :: any).Data == NearWall, "shape cast should choose the earliest candidate hit, not an arbitrary one")
	Assert(math.abs((Hit :: any).Time - (1 / 6)) < 2e-2, "closest-hit regression should return the near wall impact time")
end

local function ShapeCastDeterministicTieBreakRegression()
	local UpperWall = Collision.Shape.Box(CFrame.new(5, 3, 0), Vector3.new(2, 4, 8))
	local LowerWall = Collision.Shape.Box(CFrame.new(5, -3, 0), Vector3.new(2, 4, 8))
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes({ UpperWall, LowerWall })
	local MovingCapsule = Collision.Shape.Capsule(CFrame.new(0, 0, 0), 4, 1)

	local Hit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
		Hierarchy,
		MovingCapsule,
		Vector3.new(10, 0, 0)
	)
	Assert(Hit ~= nil, "deterministic tie-break regression expects a hit")
	Assert(
		(Hit :: any).Data == LowerWall,
		"shape cast should break simultaneous-hit ties deterministically instead of depending on traversal order"
	)
end

local function CompareShapeCastScalar(A : number, B : number, Epsilon : number) : number
	if A < B - Epsilon then
		return -1
	end
	if A > B + Epsilon then
		return 1
	end
	return 0
end

local function CompareShapeCastVector(A : Vector3?, B : Vector3?, Epsilon : number) : number
	if A == nil or B == nil then
		if A == B then
			return 0
		end
		return if A ~= nil then -1 else 1
	end

	local XOrder : number = CompareShapeCastScalar(A.X, B.X, Epsilon)
	if XOrder ~= 0 then
		return XOrder
	end

	local YOrder : number = CompareShapeCastScalar(A.Y, B.Y, Epsilon)
	if YOrder ~= 0 then
		return YOrder
	end

	return CompareShapeCastScalar(A.Z, B.Z, Epsilon)
end

local function ChooseEarlierShapeCastHit(A : any?, B : any?) : any?
	if A == nil then
		return B
	end
	if B == nil then
		return A
	end

	if A.Time < B.Time - 1e-6 then
		return A
	end
	if B.Time < A.Time - 1e-6 then
		return B
	end

	if A.StartedOverlapping ~= B.StartedOverlapping then
		return if A.StartedOverlapping then A else B
	end

	local DistanceOrder : number = CompareShapeCastScalar(A.Distance, B.Distance, 1e-4)
	if DistanceOrder ~= 0 then
		return if DistanceOrder < 0 then A else B
	end

	local ContactBOrder : number = CompareShapeCastVector(A.ContactB, B.ContactB, 1e-4)
	if ContactBOrder ~= 0 then
		return if ContactBOrder < 0 then A else B
	end

	local ContactAOrder : number = CompareShapeCastVector(A.ContactA, B.ContactA, 1e-4)
	if ContactAOrder ~= 0 then
		return if ContactAOrder < 0 then A else B
	end

	local NormalOrder : number = CompareShapeCastVector(A.Normal, B.Normal, 1e-4)
	if NormalOrder ~= 0 then
		return if NormalOrder < 0 then A else B
	end

	return A
end

local function RandomizedShapeCastParityRegression()
	math.randomseed(2468)
	math.random()

	for Iteration : number = 1, 12 do
		local Boxes : { any } = table.create(8)
		local SingleHierarchies : { any } = table.create(8)

		for Index : number = 1, 8 do
			local NewBox = Collision.Shape.Box(
				CFrame.new(
					math.random(-12, 12),
					math.random(-8, 8),
					math.random(-8, 8)
				) * CFrame.Angles(
					math.random() * math.pi * 0.35,
					math.random() * math.pi * 0.35,
					math.random() * math.pi * 0.35
				),
				Vector3.new(
					math.random(2, 6),
					math.random(2, 6),
					math.random(2, 6)
				)
			)

			Boxes[Index] = NewBox
			SingleHierarchies[Index] = Collision.BuildBoundingVolumeHierarchyFromBoxes({ NewBox })
		end

		local CombinedHierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
		local MovingCapsule = Collision.Shape.Capsule(
			CFrame.new(
				math.random(-10, 10),
				math.random(-6, 6),
				math.random(-6, 6)
			) * CFrame.Angles(
				math.random() * math.pi * 0.35,
				math.random() * math.pi * 0.35,
				math.random() * math.pi * 0.35
			),
			math.random(3, 7),
			math.random(1, 2)
		)
		local Delta : Vector3 = Vector3.new(
			math.random(-10, 10),
			math.random(-6, 6),
			math.random(-6, 6)
		)

		local CombinedHit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
			CombinedHierarchy,
			MovingCapsule,
			Delta
		)

		local BruteForceHit : any? = nil
		for Index : number = 1, #Boxes do
			local CandidateHit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
				SingleHierarchies[Index],
				MovingCapsule,
				Delta
			)
			BruteForceHit = ChooseEarlierShapeCastHit(BruteForceHit, CandidateHit)
		end

		if BruteForceHit == nil then
			Assert(CombinedHit == nil, `randomized shape cast parity iteration {Iteration}: expected no hit`)
		else
			Assert(CombinedHit ~= nil, `randomized shape cast parity iteration {Iteration}: expected a hit`)
			Assert(
				(CombinedHit :: any).Data == BruteForceHit.Data,
				`randomized shape cast parity iteration {Iteration}: wrong hit target`
			)
			Assert(
				math.abs((CombinedHit :: any).Time - BruteForceHit.Time) < 2e-2,
				`randomized shape cast parity iteration {Iteration}: hit time should match brute-force per-candidate cast`
			)
			Assert(
				math.abs((CombinedHit :: any).Distance - BruteForceHit.Distance) < 2e-1,
				`randomized shape cast parity iteration {Iteration}: hit distance should match brute-force per-candidate cast`
			)
			Assert(
				(CombinedHit :: any).StartedOverlapping == BruteForceHit.StartedOverlapping,
				`randomized shape cast parity iteration {Iteration}: StartedOverlapping should match brute-force result`
			)
		end
	end
end

local function SegmentConstructorRegression()
	local Capsule = Collision.Capsule.FromPoints(Vector3.new(-5, 0, 0), Vector3.new(5, 0, 0), 1)
	local Cylinder = Collision.Cylinder.FromPoints(Vector3.new(-5, 0, 0), Vector3.new(5, 0, 0), 1)

	Assert(math.abs(Capsule.Height - 10) < 1e-4, "capsule segment constructor should preserve height")
	Assert(math.abs(Cylinder.Height - 10) < 1e-4, "cylinder segment constructor should preserve height")
	AssertOrthonormalFrame(Capsule.CoordinateFrame, "capsule from points")
	AssertOrthonormalFrame(Cylinder.CoordinateFrame, "cylinder from points")
end

local TestCases : { { Name : string, Run : () -> () } } = {
	{ Name = "SweepAndPruneRegression", Run = SweepAndPruneRegression },
	{ Name = "SweepAndPruneBatchRegression", Run = SweepAndPruneBatchRegression },
	{ Name = "SweepAndPruneDeterministicOrderingRegression", Run = SweepAndPruneDeterministicOrderingRegression },
	{ Name = "SweepAndPruneIncrementalParityRegression", Run = SweepAndPruneIncrementalParityRegression },
	{ Name = "SweepAndPrunePairKeySafetyRegression", Run = SweepAndPrunePairKeySafetyRegression },
	{ Name = "SpatialHashGridRegression", Run = SpatialHashGridRegression },
	{ Name = "BoundingVolumeHierarchyAgreement", Run = BoundingVolumeHierarchyAgreement },
	{ Name = "BoundingVolumeHierarchyNoSharedTraversalStateRegression", Run = BoundingVolumeHierarchyNoSharedTraversalStateRegression },
	{ Name = "BoundingVolumeHierarchyRaycastAgreement", Run = BoundingVolumeHierarchyRaycastAgreement },
	{ Name = "BoundingVolumeHierarchyRaycastMaximumDistanceRegression", Run = BoundingVolumeHierarchyRaycastMaximumDistanceRegression },
	{ Name = "BoundingVolumeHierarchyLargeQueryRegression", Run = BoundingVolumeHierarchyLargeQueryRegression },
	{ Name = "GenericShapeResultRegression", Run = GenericShapeResultRegression },
	{ Name = "ConvexSolverCompatibilityRegression", Run = ConvexSolverCompatibilityRegression },
	{ Name = "ConvexSolverDegenerateManifoldRegression", Run = ConvexSolverDegenerateManifoldRegression },
	{ Name = "ConvexSolverDistanceRegression", Run = ConvexSolverDistanceRegression },
	{ Name = "ConvexSolverWarmStartRegression", Run = ConvexSolverWarmStartRegression },
	{ Name = "RaycastDegenerateDirectionRegression", Run = RaycastDegenerateDirectionRegression },
	{ Name = "RaycastCapsuleNearParallelRegression", Run = RaycastCapsuleNearParallelRegression },
	{ Name = "ShapeCastAgainstBoundingVolumeHierarchyRegression", Run = ShapeCastAgainstBoundingVolumeHierarchyRegression },
	{ Name = "ShapeCastZeroDeltaRegression", Run = ShapeCastZeroDeltaRegression },
	{ Name = "ShapeCastBroadPhaseFalsePositiveRegression", Run = ShapeCastBroadPhaseFalsePositiveRegression },
	{ Name = "SphereCastFastPathRegression", Run = SphereCastFastPathRegression },
	{ Name = "CapsuleCastFastPathRegression", Run = CapsuleCastFastPathRegression },
	{ Name = "ShapeCastClosestHitRegression", Run = ShapeCastClosestHitRegression },
	{ Name = "ShapeCastDeterministicTieBreakRegression", Run = ShapeCastDeterministicTieBreakRegression },
	{ Name = "RandomizedShapeCastParityRegression", Run = RandomizedShapeCastParityRegression },
	{ Name = "SegmentConstructorRegression", Run = SegmentConstructorRegression },
	{ Name = "RandomizedSweepBroadPhaseRegression", Run = RandomizedSweepBroadPhaseRegression },
	{ Name = "RandomizedConvexParityRegression", Run = RandomizedConvexParityRegression },
}

function Tests.RunAll() : TestReport
	local Results : { TestResult } = {}
	local Passed : number = 0
	local Failed : number = 0
	local TotalStart : number = os_clock()

	for Index : number = 1, #TestCases do
		local TestCase = TestCases[Index]
		local StartTime : number = os_clock()
		local Success : boolean, ErrorValue = pcall(TestCase.Run)
		local DurationMs : number = (os_clock() - StartTime) * 1000
		if Success then
			Passed += 1
		else
			Failed += 1
		end

		Results[Index] = {
			Name = TestCase.Name,
			Passed = Success,
			Error = if Success then nil else tostring(ErrorValue),
			DurationMs = DurationMs,
		}
	end

	return {
		Passed = Passed,
		Failed = Failed,
		DurationMs = (os_clock() - TotalStart) * 1000,
		Results = Results,
	}
end

function Tests.PrintReport(Report : TestReport) : TestReport
	print("========================================")
	print("  SHUNT TESTS")
	print("========================================")

	for Index : number = 1, #Report.Results do
		local Result : TestResult = Report.Results[Index]
		local Label : string = if Result.Passed then "PASS" else "FAIL"
		print(string.format("  %s  %s  (%s)", Label, Result.Name, FormatDurationMs(Result.DurationMs)))
		if not Result.Passed and Result.Error ~= nil then
			print(string.format("        %s", Result.Error))
		end
	end

	print("========================================")
	print(string.format(
		"  SUMMARY  Passed %d  Failed %d  Total %s",
		Report.Passed,
		Report.Failed,
		FormatDurationMs(Report.DurationMs)
	))
	print("========================================")
	return Report
end

function Tests.RunAndPrint() : TestReport
	return Tests.PrintReport(Tests.RunAll())
end

function Tests.RunOrError() : TestReport
	local Report : TestReport = Tests.RunAll()
	Assert(Report.Failed == 0, `test run failed with {Report.Failed} failures`)
	return Report
end

return Tests
