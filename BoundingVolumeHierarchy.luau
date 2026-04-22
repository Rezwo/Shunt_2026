--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)

local sqrt : (number) -> number = math.sqrt
local abs : (number) -> number = math.abs
local floor : (number) -> number = math.floor
local min : (...number) -> number = math.min
local max : (...number) -> number = math.max
local huge : number = math.huge

local table_create = table.create
local table_sort : <T>(t: {T}, comp: (T, T) -> boolean) -> () = table.sort :: any

local vector_dot : (vector, vector) -> number = vector.dot
local vector_min : (vector, vector) -> vector = vector.min
local vector_max : (vector, vector) -> vector = vector.max
local vector_create : (number, number, number) -> vector = vector.create

export type AxisAlignedBoundingBox = {
	Minimum : vector,
	Maximum : vector,
}

export type Node = {
	BoundingBoxMinimum : vector,
	BoundingBoxMaximum : vector,
	StartIndex : number,
	PrimitiveCount : number,
	RightChildOffset : number,
}

export type Primitive<DataType> = {
	BoundingBox : AxisAlignedBoundingBox,
	Centroid : vector,
	Data : DataType,
}

export type BoundingVolumeHierarchy<DataType> = {
	Nodes : { Node },
	Primitives : { Primitive<DataType> },
	NodeCount : number,
	LeafCount : number,
	SubtreeCount : { number },
}

type RuntimeBoundingVolumeHierarchy<DataType> = BoundingVolumeHierarchy<DataType> & {
	IndexStackPool : { { number } },
	IndexStackPoolCount : number,
}

export type RaycastHit<DataType> = {
	Data : DataType,
	Distance : number,
}

export type BoundingVolumeHierarchyStatistics = {
	NodeCount : number,
	LeafCount : number,
	PrimitiveCount : number,
	MaximumDepth : number,
	AverageLeafSize : number,
}

local LEAF_SIZE : number = 4
local BIN_COUNT : number = 12
local TRAVERSAL_COST : number = 1.0
local INTERSECTION_COST : number = 1.0
local EPSILON : number = 1e-6

local UNTOUCHED : number = 0xFFFFFFFF
local TOUCHED_TWICE : number = 0xFFFFFFFD

local INFINITY_POSITIVE : vector = vector_create(huge, huge, huge)
local INFINITY_NEGATIVE : vector = vector_create(-huge, -huge, -huge)

type BuildStackEntry = {
	ParentIndex : number,
	StartIndex : number,
	EndIndex : number,
}

local SeparatingAxisTheorem = require(script.Parent.SeparatingAxisTheorem)

local function RaycastHitLessThan<DataType>(A : RaycastHit<DataType>, B : RaycastHit<DataType>) : boolean
	return A.Distance < B.Distance
end

local function CreateBuildStack(Capacity : number) : { BuildStackEntry }
	local Stack : { BuildStackEntry } = table_create(Capacity) :: { BuildStackEntry }
	for Index : number = 1, Capacity do
		Stack[Index] = {
			ParentIndex = 0,
			StartIndex = 0,
			EndIndex = 0,
		}
	end
	return Stack
end

type DepthStackEntry = {
	Index : number,
	Depth : number,
}

local function CreateDepthStack(Capacity : number) : { DepthStackEntry }
	local Stack : { DepthStackEntry } = table_create(Capacity) :: { DepthStackEntry }
	for Index : number = 1, Capacity do
		Stack[Index] = {
			Index = 0,
			Depth = 0,
		}
	end
	return Stack
end

local function CreateIndexStack(Capacity : number) : { number }
	return table_create(Capacity) :: { number }
end

local function CreateQueryStack(NodeCount : number) : { number }
	return CreateIndexStack(max(1, NodeCount))
end

local function AcquireQueryStack<DataType>(Hierarchy : BoundingVolumeHierarchy<DataType>) : { number }
	local RuntimeHierarchy : RuntimeBoundingVolumeHierarchy<DataType> = Hierarchy :: any
	local PoolCount : number = RuntimeHierarchy.IndexStackPoolCount

	if PoolCount > 0 then
		local Pool : { { number } } = RuntimeHierarchy.IndexStackPool
		local Stack : { number } = Pool[PoolCount]
		Pool[PoolCount] = nil :: any
		RuntimeHierarchy.IndexStackPoolCount = PoolCount - 1
		return Stack
	end

	return CreateQueryStack(Hierarchy.NodeCount)
end

local function ReleaseQueryStack<DataType>(Hierarchy : BoundingVolumeHierarchy<DataType>, Stack : { number })
	local RuntimeHierarchy : RuntimeBoundingVolumeHierarchy<DataType> = Hierarchy :: any
	local NewPoolCount : number = RuntimeHierarchy.IndexStackPoolCount + 1
	RuntimeHierarchy.IndexStackPoolCount = NewPoolCount
	RuntimeHierarchy.IndexStackPool[NewPoolCount] = Stack
end

local function CalculateSurfaceArea(Minimum : vector, Maximum : vector) : number
	local Extent : vector = Maximum - Minimum
	return 2.0 * (Extent.x * Extent.y + Extent.y * Extent.z + Extent.z * Extent.x)
end

local function ExpandBoundingBox(
	BoundingBoxMinimum : vector,
	BoundingBoxMaximum : vector,
	Point : vector
) : (vector, vector)
	return vector_min(BoundingBoxMinimum, Point), vector_max(BoundingBoxMaximum, Point)
end

local function UnionBoundingBoxes(
	MinimumA : vector,
	MaximumA : vector,
	MinimumB : vector,
	MaximumB : vector
) : (vector, vector)
	return vector_min(MinimumA, MinimumB), vector_max(MaximumA, MaximumB)
end

local function TestAxisAlignedBoundingBoxIntersection(
	MinimumA : vector,
	MaximumA : vector,
	MinimumB : vector,
	MaximumB : vector
) : boolean
	return MinimumA.x <= MaximumB.x and MaximumA.x >= MinimumB.x
		and MinimumA.y <= MaximumB.y and MaximumA.y >= MinimumB.y
		and MinimumA.z <= MaximumB.z and MaximumA.z >= MinimumB.z
end

local function RaycastAxisAlignedBoundingBox(
	Minimum : vector,
	Maximum : vector,
	Origin : vector,
	Direction : vector,
	InverseDirection : vector,
	MaximumDistance : number
) : (boolean, number, number)
	local TEnter : number = 0
	local TExit : number = MaximumDistance

	if abs(Direction.x) < EPSILON then
		if Origin.x < Minimum.x or Origin.x > Maximum.x then
			return false, 0, 0
		end
	else
		local TX1 : number = (Minimum.x - Origin.x) * InverseDirection.x
		local TX2 : number = (Maximum.x - Origin.x) * InverseDirection.x
		if TX1 > TX2 then
			TX1, TX2 = TX2, TX1
		end
		TEnter = max(TEnter, TX1)
		TExit = min(TExit, TX2)
		if TEnter > TExit then
			return false, 0, 0
		end
	end

	if abs(Direction.y) < EPSILON then
		if Origin.y < Minimum.y or Origin.y > Maximum.y then
			return false, 0, 0
		end
	else
		local TY1 : number = (Minimum.y - Origin.y) * InverseDirection.y
		local TY2 : number = (Maximum.y - Origin.y) * InverseDirection.y
		if TY1 > TY2 then
			TY1, TY2 = TY2, TY1
		end
		TEnter = max(TEnter, TY1)
		TExit = min(TExit, TY2)
		if TEnter > TExit then
			return false, 0, 0
		end
	end

	if abs(Direction.z) < EPSILON then
		if Origin.z < Minimum.z or Origin.z > Maximum.z then
			return false, 0, 0
		end
	else
		local TZ1 : number = (Minimum.z - Origin.z) * InverseDirection.z
		local TZ2 : number = (Maximum.z - Origin.z) * InverseDirection.z
		if TZ1 > TZ2 then
			TZ1, TZ2 = TZ2, TZ1
		end
		TEnter = max(TEnter, TZ1)
		TExit = min(TExit, TZ2)
		if TEnter > TExit then
			return false, 0, 0
		end
	end

	return true, TEnter, TExit
end

local function GetLargestAxis(Minimum : vector, Maximum : vector) : number
	local Extent : vector = Maximum - Minimum
	if Extent.x > Extent.y then
		return if Extent.x > Extent.z then 0 else 2
	else
		return if Extent.y > Extent.z then 1 else 2
	end
end

local BoundingVolumeHierarchy = {}

@native
function BoundingVolumeHierarchy.QueryExactBoxBox(
	Hierarchy : BoundingVolumeHierarchy<Box.Box>,
	QueryMin : vector,
	QueryMax : vector,
	QXAxis : vector,
	QYAxis : vector,
	QZAxis : vector,
	QHalf : Vector3,
	QPos : Vector3,
	QBR : number
) : { Box.Box }
	local Results : { Box.Box } = table_create(32) :: { Box.Box }
	local ResultCount : number = 0

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<Box.Box> } = Hierarchy.Primitives

	-- Query-local traversal scratch keeps nested or re-entrant queries on the
	-- same hierarchy from clobbering each other through shared stack state.
	local ExactQueryStack : { number } = AcquireQueryStack(Hierarchy)
	local StackPointer : number = 1
	ExactQueryStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = ExactQueryStack[StackPointer]
		StackPointer -= 1

		local Node : Node = Nodes[NodeIndex]

		if QueryMin.x > Node.BoundingBoxMaximum.x or QueryMax.x < Node.BoundingBoxMinimum.x
			or QueryMin.y > Node.BoundingBoxMaximum.y or QueryMax.y < Node.BoundingBoxMinimum.y
			or QueryMin.z > Node.BoundingBoxMaximum.z or QueryMax.z < Node.BoundingBoxMinimum.z
		then
			continue
		end

		if Node.PrimitiveCount > 0 then
			for Index : number = Node.StartIndex, Node.StartIndex + Node.PrimitiveCount - 1 do
				local Prim : Primitive<Box.Box> = Primitives[Index]
				local PMin : vector = Prim.BoundingBox.Minimum
				local PMax : vector = Prim.BoundingBox.Maximum

				if QueryMin.x > PMax.x or QueryMax.x < PMin.x
					or QueryMin.y > PMax.y or QueryMax.y < PMin.y
					or QueryMin.z > PMax.z or QueryMax.z < PMin.z
				then
					continue
				end

				local Data : Box.Box = Prim.Data
				local OffsetX : number = QPos.X - Data.Position.X
				local OffsetY : number = QPos.Y - Data.Position.Y
				local OffsetZ : number = QPos.Z - Data.Position.Z
				local DistSq : number = OffsetX * OffsetX + OffsetY * OffsetY + OffsetZ * OffsetZ
				local CR : number = QBR + Data.BoundingRadius

				if DistSq > CR * CR then
					continue
				end

				local DataHalf : Vector3 = Data.HalfSize
				if SeparatingAxisTheorem.TestBoxBoxFast(
					QXAxis, QYAxis, QZAxis,
					QHalf.X, QHalf.Y, QHalf.Z,
					Data.XAxis, Data.YAxis, Data.ZAxis,
					DataHalf.X, DataHalf.Y, DataHalf.Z,
					OffsetX, OffsetY, OffsetZ
					) then
					ResultCount += 1
					Results[ResultCount] = Data
				end
			end
		else
			StackPointer += 1
			ExactQueryStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			ExactQueryStack[StackPointer] = NodeIndex + Node.RightChildOffset
		end
	end

	ReleaseQueryStack(Hierarchy, ExactQueryStack)
	return Results
end

function BoundingVolumeHierarchy.Build<DataType>(
	Primitives : { Primitive<DataType> }
) : BoundingVolumeHierarchy<DataType>
	local PrimitiveCount : number = #Primitives

	if PrimitiveCount == 0 then
		return ({
			Nodes = {},
			Primitives = Primitives,
			NodeCount = 0,
			LeafCount = 0,
			SubtreeCount = table_create(0) :: { number },
			IndexStackPool = table_create(0) :: { { number } },
			IndexStackPoolCount = 0,
		} :: any) :: RuntimeBoundingVolumeHierarchy<DataType>
	end

	local BuildStackCapacity : number = max(2, PrimitiveCount * 2)
	local BuildStack : { BuildStackEntry } = CreateBuildStack(BuildStackCapacity)
	local BinCounts : { number } = table_create(BIN_COUNT) :: { number }
	local BinBoundingBoxMinimum : { vector } = table_create(BIN_COUNT) :: { vector }
	local BinBoundingBoxMaximum : { vector } = table_create(BIN_COUNT) :: { vector }
	local RightCounts : { number } = table_create(BIN_COUNT) :: { number }
	local RightAreas : { number } = table_create(BIN_COUNT) :: { number }

	local Nodes : { Node } = table_create(PrimitiveCount * 2) :: { Node }
	local NodeCount : number = 0
	local LeafCount : number = 0

	local StackPointer : number = 1
	local RootEntry : BuildStackEntry = BuildStack[1]
	RootEntry.ParentIndex = -1
	RootEntry.StartIndex = 1
	RootEntry.EndIndex = PrimitiveCount + 1

	while StackPointer > 0 do
		local Entry : BuildStackEntry = BuildStack[StackPointer]
		StackPointer -= 1

		local ParentIndex : number = Entry.ParentIndex
		local StartIndex : number = Entry.StartIndex
		local EndIndex : number = Entry.EndIndex
		local PrimitivesInNode : number = EndIndex - StartIndex

		NodeCount += 1
		local CurrentNodeIndex : number = NodeCount

		local FirstPrimitive : Primitive<DataType> = Primitives[StartIndex]
		local NodeMinimum : vector = FirstPrimitive.BoundingBox.Minimum
		local NodeMaximum : vector = FirstPrimitive.BoundingBox.Maximum
		local CentroidMinimum : vector = FirstPrimitive.Centroid
		local CentroidMaximum : vector = FirstPrimitive.Centroid

		for Index : number = StartIndex + 1, EndIndex - 1 do
			local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
			NodeMinimum, NodeMaximum = UnionBoundingBoxes(
				NodeMinimum, NodeMaximum,
				CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum
			)
			CentroidMinimum, CentroidMaximum = ExpandBoundingBox(
				CentroidMinimum, CentroidMaximum, CurrentPrimitive.Centroid
			)
		end

		local CurrentNode : Node = {
			BoundingBoxMinimum = NodeMinimum,
			BoundingBoxMaximum = NodeMaximum,
			StartIndex = StartIndex,
			PrimitiveCount = PrimitivesInNode,
			RightChildOffset = UNTOUCHED,
		}

		Nodes[CurrentNodeIndex] = CurrentNode

		if ParentIndex > 0 then
			local ParentNode : Node = Nodes[ParentIndex]
			ParentNode.RightChildOffset -= 1

			if ParentNode.RightChildOffset == TOUCHED_TWICE then
				ParentNode.RightChildOffset = CurrentNodeIndex - ParentIndex
			end
		end

		if PrimitivesInNode <= LEAF_SIZE then
			CurrentNode.RightChildOffset = 0
			LeafCount += 1
			continue
		end

		local SplitAxis : number = GetLargestAxis(CentroidMinimum, CentroidMaximum)
		local SplitPosition : number = 0
		local BestCost : number = huge
		local FoundSplit : boolean = false

		for AxisIndex : number = 0, 2 do
			local AxisMinimum : number = if AxisIndex == 0 then CentroidMinimum.x 
				elseif AxisIndex == 1 then CentroidMinimum.y 
				else CentroidMinimum.z
			local AxisMaximum : number = if AxisIndex == 0 then CentroidMaximum.x 
				elseif AxisIndex == 1 then CentroidMaximum.y 
				else CentroidMaximum.z

			if AxisMaximum - AxisMinimum < EPSILON then
				continue
			end

			local Scale : number = BIN_COUNT / (AxisMaximum - AxisMinimum)

			for BinIndex : number = 1, BIN_COUNT do
				BinCounts[BinIndex] = 0
				BinBoundingBoxMinimum[BinIndex] = INFINITY_POSITIVE
				BinBoundingBoxMaximum[BinIndex] = INFINITY_NEGATIVE
			end

			for Index : number = StartIndex, EndIndex - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local CentroidValue : number = if AxisIndex == 0 then CurrentPrimitive.Centroid.x
					elseif AxisIndex == 1 then CurrentPrimitive.Centroid.y
					else CurrentPrimitive.Centroid.z

				local BinIndex : number = min(BIN_COUNT, max(1, floor((CentroidValue - AxisMinimum) * Scale) + 1))

				BinCounts[BinIndex] += 1
				BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex] = UnionBoundingBoxes(
					BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex],
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum
				)
			end

			local RightCount : number = 0
			local RightMinimum : vector = INFINITY_POSITIVE
			local RightMaximum : vector = INFINITY_NEGATIVE

			for BinIndex : number = BIN_COUNT, 1, -1 do
				RightCount += BinCounts[BinIndex]
				if BinCounts[BinIndex] > 0 then
					RightMinimum, RightMaximum = UnionBoundingBoxes(
						RightMinimum, RightMaximum,
						BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex]
					)
				end
				RightCounts[BinIndex] = RightCount
				RightAreas[BinIndex] = if RightCount > 0 then CalculateSurfaceArea(RightMinimum, RightMaximum) else 0
			end

			local LeftCount : number = 0
			local LeftMinimum : vector = INFINITY_POSITIVE
			local LeftMaximum : vector = INFINITY_NEGATIVE

			for BinIndex : number = 1, BIN_COUNT - 1 do
				LeftCount += BinCounts[BinIndex]
				if BinCounts[BinIndex] > 0 then
					LeftMinimum, LeftMaximum = UnionBoundingBoxes(
						LeftMinimum, LeftMaximum,
						BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex]
					)
				end

				local CurrentRightCount : number = RightCounts[BinIndex + 1]
				if LeftCount == 0 or CurrentRightCount == 0 then
					continue
				end

				local LeftArea : number = CalculateSurfaceArea(LeftMinimum, LeftMaximum)
				local RightArea : number = RightAreas[BinIndex + 1]

				local Cost : number = TRAVERSAL_COST + INTERSECTION_COST * (LeftCount * LeftArea + CurrentRightCount * RightArea)

				if Cost < BestCost then
					BestCost = Cost
					SplitAxis = AxisIndex
					SplitPosition = AxisMinimum + (BinIndex / BIN_COUNT) * (AxisMaximum - AxisMinimum)
					FoundSplit = true
				end
			end
		end

		if not FoundSplit then
			CurrentNode.RightChildOffset = 0
			CurrentNode.PrimitiveCount = PrimitivesInNode
			LeafCount += 1
			continue
		end

		local MiddleIndex : number = StartIndex
		for Index : number = StartIndex, EndIndex - 1 do
			local CentroidVal : number = if SplitAxis == 0 then Primitives[Index].Centroid.x
				elseif SplitAxis == 1 then Primitives[Index].Centroid.y
				else Primitives[Index].Centroid.z

			if CentroidVal < SplitPosition then
				Primitives[Index], Primitives[MiddleIndex] = Primitives[MiddleIndex], Primitives[Index]
				MiddleIndex += 1
			end
		end

		if MiddleIndex <= StartIndex or MiddleIndex >= EndIndex then
			MiddleIndex = StartIndex + floor(PrimitivesInNode / 2)
		end

		CurrentNode.PrimitiveCount = 0

		StackPointer += 1
		local RightEntry : BuildStackEntry = BuildStack[StackPointer]
		RightEntry.ParentIndex = CurrentNodeIndex
		RightEntry.StartIndex = MiddleIndex
		RightEntry.EndIndex = EndIndex
		StackPointer += 1
		local LeftEntry : BuildStackEntry = BuildStack[StackPointer]
		LeftEntry.ParentIndex = CurrentNodeIndex
		LeftEntry.StartIndex = StartIndex
		LeftEntry.EndIndex = MiddleIndex
	end

	return ({
		Nodes = Nodes,
		Primitives = Primitives,
		NodeCount = NodeCount,
		LeafCount = LeafCount,
		SubtreeCount = table_create(NodeCount) :: { number },
		IndexStackPool = { CreateQueryStack(NodeCount) },
		IndexStackPoolCount = 1,
	} :: any) :: RuntimeBoundingVolumeHierarchy<DataType>
end

function BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryMinimum : vector,
	QueryMaximum : vector
) : { DataType }
	local Results : { DataType } = table_create(32) :: { DataType }
	local ResultCount : number = 0

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives

	local StackPointer : number = 1
	local TraversalStack : { number } = AcquireQueryStack(Hierarchy)
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]

		if not TestAxisAlignedBoundingBoxIntersection(
			CurrentNode.BoundingBoxMinimum, CurrentNode.BoundingBoxMaximum,
			QueryMinimum, QueryMaximum
			) then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				if TestAxisAlignedBoundingBoxIntersection(
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum,
					QueryMinimum, QueryMaximum
					) then
					ResultCount += 1
					Results[ResultCount] = CurrentPrimitive.Data
				end
			end
		else
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	ReleaseQueryStack(Hierarchy, TraversalStack)
	return Results
end

function BoundingVolumeHierarchy.QuerySphere<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Center : vector,
	Radius : number
) : { DataType }
	local Results : { DataType } = table_create(32) :: { DataType }
	local ResultCount : number = 0

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	local RadiusSquared : number = Radius * Radius

	local StackPointer : number = 1
	local TraversalStack : { number } = AcquireQueryStack(Hierarchy)
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]

		local ClosestPoint : vector = vector_max(
			CurrentNode.BoundingBoxMinimum,
			vector_min(Center, CurrentNode.BoundingBoxMaximum)
		)
		local Difference : vector = Center - ClosestPoint
		local DistanceSquared : number = vector_dot(Difference, Difference)

		if DistanceSquared > RadiusSquared then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local PrimitiveClosestPoint : vector = vector_max(
					CurrentPrimitive.BoundingBox.Minimum,
					vector_min(Center, CurrentPrimitive.BoundingBox.Maximum)
				)
				local PrimitiveDifference : vector = Center - PrimitiveClosestPoint
				local PrimitiveDistanceSquared : number = vector_dot(PrimitiveDifference, PrimitiveDifference)

				if PrimitiveDistanceSquared <= RadiusSquared then
					ResultCount += 1
					Results[ResultCount] = CurrentPrimitive.Data
				end
			end
		else
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	ReleaseQueryStack(Hierarchy, TraversalStack)
	return Results
end

function BoundingVolumeHierarchy.QueryPoint<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Point : vector
) : { DataType }
	local Results : { DataType } = table_create(8) :: { DataType }
	local ResultCount : number = 0

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives

	local StackPointer : number = 1
	local TraversalStack : { number } = AcquireQueryStack(Hierarchy)
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]

		if Point.x < CurrentNode.BoundingBoxMinimum.x or Point.x > CurrentNode.BoundingBoxMaximum.x
			or Point.y < CurrentNode.BoundingBoxMinimum.y or Point.y > CurrentNode.BoundingBoxMaximum.y
			or Point.z < CurrentNode.BoundingBoxMinimum.z or Point.z > CurrentNode.BoundingBoxMaximum.z
		then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				if Point.x >= CurrentPrimitive.BoundingBox.Minimum.x and Point.x <= CurrentPrimitive.BoundingBox.Maximum.x
					and Point.y >= CurrentPrimitive.BoundingBox.Minimum.y and Point.y <= CurrentPrimitive.BoundingBox.Maximum.y
					and Point.z >= CurrentPrimitive.BoundingBox.Minimum.z and Point.z <= CurrentPrimitive.BoundingBox.Maximum.z
				then
					ResultCount += 1
					Results[ResultCount] = CurrentPrimitive.Data
				end
			end
		else
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	ReleaseQueryStack(Hierarchy, TraversalStack)
	return Results
end

@native
function BoundingVolumeHierarchy.Raycast<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : vector,
	Direction : vector,
	MaximumDistance : number?
) : RaycastHit<DataType>?
	if Hierarchy.NodeCount == 0 then
		return nil
	end
	if vector_dot(Direction, Direction) <= 1e-12 then
		return nil
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	local CurrentMaximumDistance : number = MaximumDistance or huge
	local InverseDirection : vector = vector_create(
		if abs(Direction.x) < EPSILON then 0 else 1.0 / Direction.x,
		if abs(Direction.y) < EPSILON then 0 else 1.0 / Direction.y,
		if abs(Direction.z) < EPSILON then 0 else 1.0 / Direction.z
	)

	local HitData : DataType? = nil
	local HitDistance : number = 0

	local StackPointer : number = 1
	local TraversalStack : { number } = AcquireQueryStack(Hierarchy)
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]
		local NodeHit : boolean = RaycastAxisAlignedBoundingBox(
			CurrentNode.BoundingBoxMinimum,
			CurrentNode.BoundingBoxMaximum,
			Origin,
			Direction,
			InverseDirection,
			CurrentMaximumDistance
		)

		if not NodeHit then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local PrimitiveHit : boolean, PrimitiveTEnter : number =
					RaycastAxisAlignedBoundingBox(
						CurrentPrimitive.BoundingBox.Minimum,
						CurrentPrimitive.BoundingBox.Maximum,
						Origin,
						Direction,
						InverseDirection,
						CurrentMaximumDistance
					)

				if PrimitiveHit and PrimitiveTEnter <= CurrentMaximumDistance then
					CurrentMaximumDistance = PrimitiveTEnter
					HitData = CurrentPrimitive.Data
					HitDistance = PrimitiveTEnter
				end
			end
		else
			local LeftChildIndex : number = NodeIndex + 1
			local RightChildIndex : number = NodeIndex + CurrentNode.RightChildOffset

			local LeftNode : Node = Nodes[LeftChildIndex]
			local RightNode : Node = Nodes[RightChildIndex]

			local LeftHit : boolean, LeftTEnter : number = RaycastAxisAlignedBoundingBox(
				LeftNode.BoundingBoxMinimum,
				LeftNode.BoundingBoxMaximum,
				Origin,
				Direction,
				InverseDirection,
				CurrentMaximumDistance
			)
			local RightHit : boolean, RightTEnter : number = RaycastAxisAlignedBoundingBox(
				RightNode.BoundingBoxMinimum,
				RightNode.BoundingBoxMaximum,
				Origin,
				Direction,
				InverseDirection,
				CurrentMaximumDistance
			)

			if LeftHit and RightHit and LeftTEnter < RightTEnter then
				StackPointer += 1
				TraversalStack[StackPointer] = RightChildIndex
				StackPointer += 1
				TraversalStack[StackPointer] = LeftChildIndex
			elseif LeftHit and RightHit then
				StackPointer += 1
				TraversalStack[StackPointer] = LeftChildIndex
				StackPointer += 1
				TraversalStack[StackPointer] = RightChildIndex
			elseif LeftHit then
				StackPointer += 1
				TraversalStack[StackPointer] = LeftChildIndex
			elseif RightHit then
				StackPointer += 1
				TraversalStack[StackPointer] = RightChildIndex
			end
		end
	end

	ReleaseQueryStack(Hierarchy, TraversalStack)
	if HitData == nil then
		return nil
	end

	return { Data = HitData, Distance = HitDistance }
end

function BoundingVolumeHierarchy.RaycastAll<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : vector,
	Direction : vector,
	MaximumDistance : number?
) : { RaycastHit<DataType> }
	local Results : { RaycastHit<DataType> } = table_create(32) :: { RaycastHit<DataType> }
	local ResultCount : number = 0

	if Hierarchy.NodeCount == 0 then
		return Results
	end
	if vector_dot(Direction, Direction) <= 1e-12 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	local Limit : number = MaximumDistance or huge
	local InverseDirection : vector = vector_create(
		if abs(Direction.x) < EPSILON then 0 else 1.0 / Direction.x,
		if abs(Direction.y) < EPSILON then 0 else 1.0 / Direction.y,
		if abs(Direction.z) < EPSILON then 0 else 1.0 / Direction.z
	)

	local StackPointer : number = 1
	local RaycastAllTraversalStack : { number } = AcquireQueryStack(Hierarchy)
	RaycastAllTraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = RaycastAllTraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]
		local NodeHit : boolean = RaycastAxisAlignedBoundingBox(
			CurrentNode.BoundingBoxMinimum,
			CurrentNode.BoundingBoxMaximum,
			Origin,
			Direction,
			InverseDirection,
			Limit
		)

		if not NodeHit then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local PrimitiveHit : boolean, PrimitiveTEnter : number =
					RaycastAxisAlignedBoundingBox(
						CurrentPrimitive.BoundingBox.Minimum,
						CurrentPrimitive.BoundingBox.Maximum,
						Origin,
						Direction,
						InverseDirection,
						Limit
					)

				if PrimitiveHit then
					ResultCount += 1
					Results[ResultCount] = { Data = CurrentPrimitive.Data, Distance = PrimitiveTEnter }
				end
			end
		else
			StackPointer += 1
			RaycastAllTraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			RaycastAllTraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	if #Results > 1 then
		table_sort(Results, RaycastHitLessThan)
	end

	ReleaseQueryStack(Hierarchy, RaycastAllTraversalStack)
	return Results
end

function BoundingVolumeHierarchy.CreatePrimitiveFromBox<DataType>(
	SourceBox : Box.Box,
	Data : DataType
) : Primitive<DataType>
	local AMin : Vector3 = SourceBox.AABBMin
	local AMax : Vector3 = SourceBox.AABBMax

	local Minimum : vector = vector_create(AMin.X, AMin.Y, AMin.Z)
	local Maximum : vector = vector_create(AMax.X, AMax.Y, AMax.Z)

	return {
		BoundingBox = { Minimum = Minimum, Maximum = Maximum },
		Centroid = SourceBox.PositionVec,
		Data = Data,
	}
end

function BoundingVolumeHierarchy.CreatePrimitiveFromPositionAndSize<DataType>(
	Position : Vector3,
	Size : Vector3,
	Data : DataType
) : Primitive<DataType>
	local HalfSize : Vector3 = Size * 0.5
	local Minimum : vector = vector_create(
		Position.X - HalfSize.X,
		Position.Y - HalfSize.Y,
		Position.Z - HalfSize.Z
	)
	local Maximum : vector = vector_create(
		Position.X + HalfSize.X,
		Position.Y + HalfSize.Y,
		Position.Z + HalfSize.Z
	)

	return {
		BoundingBox = { Minimum = Minimum, Maximum = Maximum },
		Centroid = vector_create(Position.X, Position.Y, Position.Z),
		Data = Data,
	}
end

function BoundingVolumeHierarchy.CreatePrimitiveFromPoint<DataType>(
	Point : Vector3,
	Data : DataType
) : Primitive<DataType>
	local PointVector : vector = vector_create(Point.X, Point.Y, Point.Z)
	return {
		BoundingBox = { Minimum = PointVector, Maximum = PointVector },
		Centroid = PointVector,
		Data = Data,
	}
end

function BoundingVolumeHierarchy.Refit<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>
) : ()
	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives

	for Index : number = Hierarchy.NodeCount, 1, -1 do
		local CurrentNode : Node = Nodes[Index]

		if CurrentNode.PrimitiveCount > 0 then
			local FirstPrimitive : Primitive<DataType> = Primitives[CurrentNode.StartIndex]
			local NodeMinimum : vector = FirstPrimitive.BoundingBox.Minimum
			local NodeMaximum : vector = FirstPrimitive.BoundingBox.Maximum

			for PrimitiveIndex : number = CurrentNode.StartIndex + 1, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[PrimitiveIndex]
				NodeMinimum, NodeMaximum = UnionBoundingBoxes(
					NodeMinimum, NodeMaximum,
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum
				)
			end

			CurrentNode.BoundingBoxMinimum = NodeMinimum
			CurrentNode.BoundingBoxMaximum = NodeMaximum
		else
			local LeftChildIndex : number = Index + 1
			local RightChildIndex : number = Index + CurrentNode.RightChildOffset

			local LeftNode : Node = Nodes[LeftChildIndex]
			local RightNode : Node = Nodes[RightChildIndex]

			CurrentNode.BoundingBoxMinimum, CurrentNode.BoundingBoxMaximum = UnionBoundingBoxes(
				LeftNode.BoundingBoxMinimum, LeftNode.BoundingBoxMaximum,
				RightNode.BoundingBoxMinimum, RightNode.BoundingBoxMaximum
			)
		end
	end
end

local function SwapLeafData(NodesArray : { Node }, IndexA : number, IndexB : number)
	local NA : Node = NodesArray[IndexA]
	local NB : Node = NodesArray[IndexB]
	assert(NA.RightChildOffset == 0 and NB.RightChildOffset == 0, "SwapLeafData only supports leaf nodes")
	NA.BoundingBoxMinimum, NB.BoundingBoxMinimum = NB.BoundingBoxMinimum, NA.BoundingBoxMinimum
	NA.BoundingBoxMaximum, NB.BoundingBoxMaximum = NB.BoundingBoxMaximum, NA.BoundingBoxMaximum
	NA.StartIndex, NB.StartIndex = NB.StartIndex, NA.StartIndex
	NA.PrimitiveCount, NB.PrimitiveCount = NB.PrimitiveCount, NA.PrimitiveCount
end

function BoundingVolumeHierarchy.RefitWithRotations<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	MaxRotationsPerFrame : number?
) : ()
	BoundingVolumeHierarchy.Refit(Hierarchy)

	local Budget : number = MaxRotationsPerFrame or 64
	local Nodes : { Node } = Hierarchy.Nodes
	local NodeCount : number = Hierarchy.NodeCount

	if NodeCount < 3 then
		return
	end

	local SubtreeCount : { number } = Hierarchy.SubtreeCount

	for Index : number = NodeCount, 1, -1 do
		local N : Node = Nodes[Index]
		if N.PrimitiveCount > 0 then
			SubtreeCount[Index] = N.PrimitiveCount
		else
			SubtreeCount[Index] = SubtreeCount[Index + 1] + SubtreeCount[Index + N.RightChildOffset]
		end
	end

	local RotationsApplied : number = 0

	for NI : number = NodeCount, 1, -1 do
		if RotationsApplied >= Budget then
			break
		end

		local N : Node = Nodes[NI]
		if N.PrimitiveCount > 0 then
			continue
		end

		local LI : number = NI + 1
		local RI : number = NI + N.RightChildOffset
		local L : Node = Nodes[LI]
		local R : Node = Nodes[RI]

		local PSA : number = CalculateSurfaceArea(N.BoundingBoxMinimum, N.BoundingBoxMaximum)
		if PSA < EPSILON then
			continue
		end

		local LSA : number = CalculateSurfaceArea(L.BoundingBoxMinimum, L.BoundingBoxMaximum)
		local RSA : number = CalculateSurfaceArea(R.BoundingBoxMinimum, R.BoundingBoxMaximum)
		local LC : number = SubtreeCount[LI]
		local RC : number = SubtreeCount[RI]

		-- Use absolute SAH cost so rotations that change the parent's surface area are compared consistently.
		local BestCost : number = TRAVERSAL_COST * PSA + LSA * LC + RSA * RC
		local BestRotation : number = 0

		local LIsInternal : boolean = L.PrimitiveCount == 0
		local RIsInternal : boolean = R.PrimitiveCount == 0

		local LLI : number = 0
		local LRI : number = 0
		local RLI : number = 0
		local RRI : number = 0

		if LIsInternal then
			LLI = LI + 1
			LRI = LI + L.RightChildOffset
		end
		if RIsInternal then
			RLI = RI + 1
			RRI = RI + R.RightChildOffset
		end

		-- Candidate 1: Swap L <-> RL (both must be leaves, R must be internal)
		if RIsInternal and L.PrimitiveCount > 0 and Nodes[RLI].PrimitiveCount > 0 then
			local RL : Node = Nodes[RLI]
			local RR : Node = Nodes[RRI]
			local RNewMin : vector, RNewMax : vector = UnionBoundingBoxes(
				L.BoundingBoxMinimum, L.BoundingBoxMaximum,
				RR.BoundingBoxMinimum, RR.BoundingBoxMaximum
			)
			local NNewMin : vector, NNewMax : vector = UnionBoundingBoxes(
				RL.BoundingBoxMinimum, RL.BoundingBoxMaximum,
				RNewMin, RNewMax
			)
			local NNewSA : number = CalculateSurfaceArea(NNewMin, NNewMax)
			if NNewSA > EPSILON then
				local RLSA : number = CalculateSurfaceArea(RL.BoundingBoxMinimum, RL.BoundingBoxMaximum)
				local RNewSA : number = CalculateSurfaceArea(RNewMin, RNewMax)
				local NewRC : number = LC + SubtreeCount[RRI]
				local Cost : number = TRAVERSAL_COST * NNewSA + RLSA * SubtreeCount[RLI] + RNewSA * NewRC
				if Cost < BestCost then
					BestCost = Cost
					BestRotation = 1
				end
			end
		end

		-- Candidate 2: Swap L <-> RR (both must be leaves, R must be internal)
		if RIsInternal and L.PrimitiveCount > 0 and Nodes[RRI].PrimitiveCount > 0 then
			local RL : Node = Nodes[RLI]
			local RR : Node = Nodes[RRI]
			local RNewMin : vector, RNewMax : vector = UnionBoundingBoxes(
				RL.BoundingBoxMinimum, RL.BoundingBoxMaximum,
				L.BoundingBoxMinimum, L.BoundingBoxMaximum
			)
			local NNewMin : vector, NNewMax : vector = UnionBoundingBoxes(
				RR.BoundingBoxMinimum, RR.BoundingBoxMaximum,
				RNewMin, RNewMax
			)
			local NNewSA : number = CalculateSurfaceArea(NNewMin, NNewMax)
			if NNewSA > EPSILON then
				local RRSA : number = CalculateSurfaceArea(RR.BoundingBoxMinimum, RR.BoundingBoxMaximum)
				local RNewSA : number = CalculateSurfaceArea(RNewMin, RNewMax)
				local NewRC : number = SubtreeCount[RLI] + LC
				local Cost : number = TRAVERSAL_COST * NNewSA + RRSA * SubtreeCount[RRI] + RNewSA * NewRC
				if Cost < BestCost then
					BestCost = Cost
					BestRotation = 2
				end
			end
		end

		-- Candidate 3: Swap R <-> LL (both must be leaves, L must be internal)
		if LIsInternal and R.PrimitiveCount > 0 and Nodes[LLI].PrimitiveCount > 0 then
			local LL : Node = Nodes[LLI]
			local LR : Node = Nodes[LRI]
			local LNewMin : vector, LNewMax : vector = UnionBoundingBoxes(
				R.BoundingBoxMinimum, R.BoundingBoxMaximum,
				LR.BoundingBoxMinimum, LR.BoundingBoxMaximum
			)
			local NNewMin : vector, NNewMax : vector = UnionBoundingBoxes(
				LNewMin, LNewMax,
				LL.BoundingBoxMinimum, LL.BoundingBoxMaximum
			)
			local NNewSA : number = CalculateSurfaceArea(NNewMin, NNewMax)
			if NNewSA > EPSILON then
				local LLSA : number = CalculateSurfaceArea(LL.BoundingBoxMinimum, LL.BoundingBoxMaximum)
				local LNewSA : number = CalculateSurfaceArea(LNewMin, LNewMax)
				local NewLC : number = RC + SubtreeCount[LRI]
				local Cost : number = TRAVERSAL_COST * NNewSA + LNewSA * NewLC + LLSA * SubtreeCount[LLI]
				if Cost < BestCost then
					BestCost = Cost
					BestRotation = 3
				end
			end
		end

		-- Candidate 4: Swap R <-> LR (both must be leaves, L must be internal)
		if LIsInternal and R.PrimitiveCount > 0 and Nodes[LRI].PrimitiveCount > 0 then
			local LL : Node = Nodes[LLI]
			local LR : Node = Nodes[LRI]
			local LNewMin : vector, LNewMax : vector = UnionBoundingBoxes(
				LL.BoundingBoxMinimum, LL.BoundingBoxMaximum,
				R.BoundingBoxMinimum, R.BoundingBoxMaximum
			)
			local NNewMin : vector, NNewMax : vector = UnionBoundingBoxes(
				LNewMin, LNewMax,
				LR.BoundingBoxMinimum, LR.BoundingBoxMaximum
			)
			local NNewSA : number = CalculateSurfaceArea(NNewMin, NNewMax)
			if NNewSA > EPSILON then
				local LRSA : number = CalculateSurfaceArea(LR.BoundingBoxMinimum, LR.BoundingBoxMaximum)
				local LNewSA : number = CalculateSurfaceArea(LNewMin, LNewMax)
				local NewLC : number = SubtreeCount[LLI] + RC
				local Cost : number = TRAVERSAL_COST * NNewSA + LNewSA * NewLC + LRSA * SubtreeCount[LRI]
				if Cost < BestCost then
					BestCost = Cost
					BestRotation = 4
				end
			end
		end

		-- Candidate 5 intentionally omitted: swapping sibling leaves does not change SAH cost.

		-- Candidate 6: Swap LL <-> RL (both must be leaves, both L and R must be internal)
		if LIsInternal and RIsInternal and Nodes[LLI].PrimitiveCount > 0 and Nodes[RLI].PrimitiveCount > 0 then
			local LL : Node = Nodes[LLI]
			local LR : Node = Nodes[LRI]
			local RL : Node = Nodes[RLI]
			local RR : Node = Nodes[RRI]
			local LNewMin : vector, LNewMax : vector = UnionBoundingBoxes(
				RL.BoundingBoxMinimum, RL.BoundingBoxMaximum,
				LR.BoundingBoxMinimum, LR.BoundingBoxMaximum
			)
			local RNewMin : vector, RNewMax : vector = UnionBoundingBoxes(
				LL.BoundingBoxMinimum, LL.BoundingBoxMaximum,
				RR.BoundingBoxMinimum, RR.BoundingBoxMaximum
			)
			local NNewMin : vector, NNewMax : vector = UnionBoundingBoxes(LNewMin, LNewMax, RNewMin, RNewMax)
			local NNewSA : number = CalculateSurfaceArea(NNewMin, NNewMax)
			if NNewSA > EPSILON then
				local LNewSA : number = CalculateSurfaceArea(LNewMin, LNewMax)
				local RNewSA : number = CalculateSurfaceArea(RNewMin, RNewMax)
				local NewLC : number = SubtreeCount[RLI] + SubtreeCount[LRI]
				local NewRC : number = SubtreeCount[LLI] + SubtreeCount[RRI]
				local Cost : number = TRAVERSAL_COST * NNewSA + LNewSA * NewLC + RNewSA * NewRC
				if Cost < BestCost then
					BestCost = Cost
					BestRotation = 6
				end
			end
		end

		-- Candidate 7: Swap LR <-> RR (both must be leaves, both L and R must be internal)
		if LIsInternal and RIsInternal and Nodes[LRI].PrimitiveCount > 0 and Nodes[RRI].PrimitiveCount > 0 then
			local LL : Node = Nodes[LLI]
			local LR : Node = Nodes[LRI]
			local RL : Node = Nodes[RLI]
			local RR : Node = Nodes[RRI]
			local LNewMin : vector, LNewMax : vector = UnionBoundingBoxes(
				LL.BoundingBoxMinimum, LL.BoundingBoxMaximum,
				RR.BoundingBoxMinimum, RR.BoundingBoxMaximum
			)
			local RNewMin : vector, RNewMax : vector = UnionBoundingBoxes(
				RL.BoundingBoxMinimum, RL.BoundingBoxMaximum,
				LR.BoundingBoxMinimum, LR.BoundingBoxMaximum
			)
			local NNewMin : vector, NNewMax : vector = UnionBoundingBoxes(LNewMin, LNewMax, RNewMin, RNewMax)
			local NNewSA : number = CalculateSurfaceArea(NNewMin, NNewMax)
			if NNewSA > EPSILON then
				local LNewSA : number = CalculateSurfaceArea(LNewMin, LNewMax)
				local RNewSA : number = CalculateSurfaceArea(RNewMin, RNewMax)
				local NewLC : number = SubtreeCount[LLI] + SubtreeCount[RRI]
				local NewRC : number = SubtreeCount[RLI] + SubtreeCount[LRI]
				local Cost : number = TRAVERSAL_COST * NNewSA + LNewSA * NewLC + RNewSA * NewRC
				if Cost < BestCost then
					BestCost = Cost
					BestRotation = 7
				end
			end
		end

		-- Apply the best rotation
		if BestRotation == 1 then
			SwapLeafData(Nodes, LI, RLI)
			R.BoundingBoxMinimum, R.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[RLI].BoundingBoxMinimum, Nodes[RLI].BoundingBoxMaximum,
				Nodes[RRI].BoundingBoxMinimum, Nodes[RRI].BoundingBoxMaximum
			)
			N.BoundingBoxMinimum, N.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[LI].BoundingBoxMinimum, Nodes[LI].BoundingBoxMaximum,
				R.BoundingBoxMinimum, R.BoundingBoxMaximum
			)
			SubtreeCount[LI] = Nodes[LI].PrimitiveCount
			SubtreeCount[RLI] = Nodes[RLI].PrimitiveCount
			SubtreeCount[RI] = SubtreeCount[RLI] + SubtreeCount[RRI]
			RotationsApplied += 1

		elseif BestRotation == 2 then
			SwapLeafData(Nodes, LI, RRI)
			R.BoundingBoxMinimum, R.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[RLI].BoundingBoxMinimum, Nodes[RLI].BoundingBoxMaximum,
				Nodes[RRI].BoundingBoxMinimum, Nodes[RRI].BoundingBoxMaximum
			)
			N.BoundingBoxMinimum, N.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[LI].BoundingBoxMinimum, Nodes[LI].BoundingBoxMaximum,
				R.BoundingBoxMinimum, R.BoundingBoxMaximum
			)
			SubtreeCount[LI] = Nodes[LI].PrimitiveCount
			SubtreeCount[RRI] = Nodes[RRI].PrimitiveCount
			SubtreeCount[RI] = SubtreeCount[RLI] + SubtreeCount[RRI]
			RotationsApplied += 1

		elseif BestRotation == 3 then
			SwapLeafData(Nodes, RI, LLI)
			L.BoundingBoxMinimum, L.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[LLI].BoundingBoxMinimum, Nodes[LLI].BoundingBoxMaximum,
				Nodes[LRI].BoundingBoxMinimum, Nodes[LRI].BoundingBoxMaximum
			)
			N.BoundingBoxMinimum, N.BoundingBoxMaximum = UnionBoundingBoxes(
				L.BoundingBoxMinimum, L.BoundingBoxMaximum,
				Nodes[RI].BoundingBoxMinimum, Nodes[RI].BoundingBoxMaximum
			)
			SubtreeCount[RI] = Nodes[RI].PrimitiveCount
			SubtreeCount[LLI] = Nodes[LLI].PrimitiveCount
			SubtreeCount[LI] = SubtreeCount[LLI] + SubtreeCount[LRI]
			RotationsApplied += 1

		elseif BestRotation == 4 then
			SwapLeafData(Nodes, RI, LRI)
			L.BoundingBoxMinimum, L.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[LLI].BoundingBoxMinimum, Nodes[LLI].BoundingBoxMaximum,
				Nodes[LRI].BoundingBoxMinimum, Nodes[LRI].BoundingBoxMaximum
			)
			N.BoundingBoxMinimum, N.BoundingBoxMaximum = UnionBoundingBoxes(
				L.BoundingBoxMinimum, L.BoundingBoxMaximum,
				Nodes[RI].BoundingBoxMinimum, Nodes[RI].BoundingBoxMaximum
			)
			SubtreeCount[RI] = Nodes[RI].PrimitiveCount
			SubtreeCount[LRI] = Nodes[LRI].PrimitiveCount
			SubtreeCount[LI] = SubtreeCount[LLI] + SubtreeCount[LRI]
			RotationsApplied += 1

		elseif BestRotation == 6 then
			SwapLeafData(Nodes, LLI, RLI)
			L.BoundingBoxMinimum, L.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[LLI].BoundingBoxMinimum, Nodes[LLI].BoundingBoxMaximum,
				Nodes[LRI].BoundingBoxMinimum, Nodes[LRI].BoundingBoxMaximum
			)
			R.BoundingBoxMinimum, R.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[RLI].BoundingBoxMinimum, Nodes[RLI].BoundingBoxMaximum,
				Nodes[RRI].BoundingBoxMinimum, Nodes[RRI].BoundingBoxMaximum
			)
			N.BoundingBoxMinimum, N.BoundingBoxMaximum = UnionBoundingBoxes(
				L.BoundingBoxMinimum, L.BoundingBoxMaximum,
				R.BoundingBoxMinimum, R.BoundingBoxMaximum
			)
			SubtreeCount[LLI] = Nodes[LLI].PrimitiveCount
			SubtreeCount[RLI] = Nodes[RLI].PrimitiveCount
			SubtreeCount[LI] = SubtreeCount[LLI] + SubtreeCount[LRI]
			SubtreeCount[RI] = SubtreeCount[RLI] + SubtreeCount[RRI]
			RotationsApplied += 1

		elseif BestRotation == 7 then
			SwapLeafData(Nodes, LRI, RRI)
			L.BoundingBoxMinimum, L.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[LLI].BoundingBoxMinimum, Nodes[LLI].BoundingBoxMaximum,
				Nodes[LRI].BoundingBoxMinimum, Nodes[LRI].BoundingBoxMaximum
			)
			R.BoundingBoxMinimum, R.BoundingBoxMaximum = UnionBoundingBoxes(
				Nodes[RLI].BoundingBoxMinimum, Nodes[RLI].BoundingBoxMaximum,
				Nodes[RRI].BoundingBoxMinimum, Nodes[RRI].BoundingBoxMaximum
			)
			N.BoundingBoxMinimum, N.BoundingBoxMaximum = UnionBoundingBoxes(
				L.BoundingBoxMinimum, L.BoundingBoxMaximum,
				R.BoundingBoxMinimum, R.BoundingBoxMaximum
			)
			SubtreeCount[LRI] = Nodes[LRI].PrimitiveCount
			SubtreeCount[RRI] = Nodes[RRI].PrimitiveCount
			SubtreeCount[LI] = SubtreeCount[LLI] + SubtreeCount[LRI]
			SubtreeCount[RI] = SubtreeCount[RLI] + SubtreeCount[RRI]
			RotationsApplied += 1
		end
	end
end

function BoundingVolumeHierarchy.GetStatistics<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>
) : BoundingVolumeHierarchyStatistics
	if Hierarchy.NodeCount == 0 then
		return {
			NodeCount = 0,
			LeafCount = 0,
			PrimitiveCount = #Hierarchy.Primitives,
			MaximumDepth = 0,
			AverageLeafSize = 0,
		}
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local MaximumDepth : number = 0
	local TotalLeafPrimitives : number = 0

	local DepthStack : { DepthStackEntry } = CreateDepthStack(Hierarchy.NodeCount)
	local RootEntry : DepthStackEntry = DepthStack[1]
	RootEntry.Index = 1
	RootEntry.Depth = 1
	local StackPointer : number = 1

	while StackPointer > 0 do
		local Entry : DepthStackEntry = DepthStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[Entry.Index]
		if Entry.Depth > MaximumDepth then
			MaximumDepth = Entry.Depth
		end

		if CurrentNode.PrimitiveCount > 0 then
			TotalLeafPrimitives += CurrentNode.PrimitiveCount
		else
			StackPointer += 1
			local LeftEntry : DepthStackEntry = DepthStack[StackPointer]
			LeftEntry.Index = Entry.Index + 1
			LeftEntry.Depth = Entry.Depth + 1
			StackPointer += 1
			local RightEntry : DepthStackEntry = DepthStack[StackPointer]
			RightEntry.Index = Entry.Index + CurrentNode.RightChildOffset
			RightEntry.Depth = Entry.Depth + 1
		end
	end

	return {
		NodeCount = Hierarchy.NodeCount,
		LeafCount = Hierarchy.LeafCount,
		PrimitiveCount = #Hierarchy.Primitives,
		MaximumDepth = MaximumDepth,
		AverageLeafSize = if Hierarchy.LeafCount > 0 then TotalLeafPrimitives / Hierarchy.LeafCount else 0,
	}
end

return BoundingVolumeHierarchy
