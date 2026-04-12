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

local table_create : <T>(count: number, value: T?) -> {T} = table.create
local table_insert : <T>(t: {T}, v: T) -> () = table.insert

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

local BuildStack = table_create(128) :: { BuildStackEntry }
local BinCounts = table_create(BIN_COUNT) :: { number }
local BinBoundingBoxMinimum = table_create(BIN_COUNT) :: { vector }
local BinBoundingBoxMaximum = table_create(BIN_COUNT) :: { vector }
local TraversalStack = table_create(64) :: { number }
local RaycastAllTraversalStack = table_create(64) :: { number }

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

local function GetLargestAxis(Minimum : vector, Maximum : vector) : number
	local Extent : vector = Maximum - Minimum
	if Extent.x > Extent.y then
		return if Extent.x > Extent.z then 0 else 2
	else
		return if Extent.y > Extent.z then 1 else 2
	end
end

local function ReadVectorComponent(Vector : vector, AxisIndex : number) : number
	if AxisIndex == 0 then
		return Vector.x
	elseif AxisIndex == 1 then
		return Vector.y
	else
		return Vector.z
	end
end

local BoundingVolumeHierarchy = {}

function BoundingVolumeHierarchy.Build<DataType>(
	Primitives : { Primitive<DataType> }
) : BoundingVolumeHierarchy<DataType>
	local PrimitiveCount : number = #Primitives

	if PrimitiveCount == 0 then
		return {
			Nodes = {},
			Primitives = Primitives,
			NodeCount = 0,
			LeafCount = 0,
		}
	end

	local Nodes = table_create(PrimitiveCount * 2) :: { Node }
	local NodeCount : number = 0
	local LeafCount : number = 0

	local StackPointer : number = 1
	BuildStack[1] = { ParentIndex = -1, StartIndex = 1, EndIndex = PrimitiveCount + 1 }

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

		for Index = StartIndex + 1, EndIndex - 1 do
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
			CurrentNode.PrimitiveCount = PrimitivesInNode
			LeafCount += 1
			continue
		end

		local SplitAxis : number = GetLargestAxis(CentroidMinimum, CentroidMaximum)
		local SplitPosition : number = 0
		local BestCost : number = huge
		local FoundSplit : boolean = false

		for AxisIndex = 0, 2 do
			local AxisMinimum : number = ReadVectorComponent(CentroidMinimum, AxisIndex)
			local AxisMaximum : number = ReadVectorComponent(CentroidMaximum, AxisIndex)

			if AxisMaximum - AxisMinimum < EPSILON then
				continue
			end

			local Scale : number = BIN_COUNT / (AxisMaximum - AxisMinimum)

			for BinIndex = 1, BIN_COUNT do
				BinCounts[BinIndex] = 0
				BinBoundingBoxMinimum[BinIndex] = INFINITY_POSITIVE
				BinBoundingBoxMaximum[BinIndex] = INFINITY_NEGATIVE
			end

			for Index = StartIndex, EndIndex - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local CentroidValue : number = ReadVectorComponent(CurrentPrimitive.Centroid, AxisIndex)
				local BinIndex : number = min(
					BIN_COUNT,
					max(1, floor((CentroidValue - AxisMinimum) * Scale) + 1)
				)

				BinCounts[BinIndex] += 1
				BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex] = UnionBoundingBoxes(
					BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex],
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum
				)
			end

			local RightCounts = table_create(BIN_COUNT) :: { number }
			local RightAreas = table_create(BIN_COUNT) :: { number }

			local RightCount : number = 0
			local RightMinimum : vector = INFINITY_POSITIVE
			local RightMaximum : vector = INFINITY_NEGATIVE

			for BinIndex = BIN_COUNT, 1, -1 do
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

			for BinIndex = 1, BIN_COUNT - 1 do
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
		for Index = StartIndex, EndIndex - 1 do
			if ReadVectorComponent(Primitives[Index].Centroid, SplitAxis) < SplitPosition then
				Primitives[Index], Primitives[MiddleIndex] = Primitives[MiddleIndex], Primitives[Index]
				MiddleIndex += 1
			end
		end

		if MiddleIndex == StartIndex or MiddleIndex == EndIndex - 1 then
			MiddleIndex = StartIndex + floor(PrimitivesInNode / 2)
		end

		CurrentNode.PrimitiveCount = 0

		StackPointer += 1
		BuildStack[StackPointer] = { ParentIndex = CurrentNodeIndex, StartIndex = MiddleIndex, EndIndex = EndIndex }
		StackPointer += 1
		BuildStack[StackPointer] = { ParentIndex = CurrentNodeIndex, StartIndex = StartIndex, EndIndex = MiddleIndex }
	end

	return {
		Nodes = Nodes,
		Primitives = Primitives,
		NodeCount = NodeCount,
		LeafCount = LeafCount,
	}
end

function BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryMinimum : vector,
	QueryMaximum : vector
) : { DataType }
	local Results : { DataType } = {}

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives

	local StackPointer : number = 1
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
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				if TestAxisAlignedBoundingBoxIntersection(
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum,
					QueryMinimum, QueryMaximum
				) then
					table_insert(Results, CurrentPrimitive.Data)
				end
			end
		else
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	return Results
end

function BoundingVolumeHierarchy.QuerySphere<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Center : vector,
	Radius : number
) : { DataType }
	local Results : { DataType } = {}

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	local RadiusSquared : number = Radius * Radius

	local StackPointer : number = 1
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
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local PrimitiveClosestPoint : vector = vector_max(
					CurrentPrimitive.BoundingBox.Minimum,
					vector_min(Center, CurrentPrimitive.BoundingBox.Maximum)
				)
				local PrimitiveDifference : vector = Center - PrimitiveClosestPoint
				local PrimitiveDistanceSquared : number = vector_dot(PrimitiveDifference, PrimitiveDifference)

				if PrimitiveDistanceSquared <= RadiusSquared then
					table_insert(Results, CurrentPrimitive.Data)
				end
			end
		else
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	return Results
end

function BoundingVolumeHierarchy.QueryPoint<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Point : vector
) : { DataType }
	local Results : { DataType } = {}

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives

	local StackPointer : number = 1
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
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				if Point.x >= CurrentPrimitive.BoundingBox.Minimum.x and Point.x <= CurrentPrimitive.BoundingBox.Maximum.x
					and Point.y >= CurrentPrimitive.BoundingBox.Minimum.y and Point.y <= CurrentPrimitive.BoundingBox.Maximum.y
					and Point.z >= CurrentPrimitive.BoundingBox.Minimum.z and Point.z <= CurrentPrimitive.BoundingBox.Maximum.z
				then
					table_insert(Results, CurrentPrimitive.Data)
				end
			end
		else
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	return Results
end

function BoundingVolumeHierarchy.Raycast<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : vector,
	Direction : vector,
	MaximumDistance : number?
) : RaycastHit<DataType>?
	if Hierarchy.NodeCount == 0 then
		return nil
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	local CurrentMaximumDistance : number = MaximumDistance or huge

	local InverseDirection : vector = vector_create(
		1.0 / (if abs(Direction.x) < EPSILON then EPSILON else Direction.x),
		1.0 / (if abs(Direction.y) < EPSILON then EPSILON else Direction.y),
		1.0 / (if abs(Direction.z) < EPSILON then EPSILON else Direction.z)
	)

	local Result : RaycastHit<DataType>? = nil

	local StackPointer : number = 1
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]

		local T1 : vector = (CurrentNode.BoundingBoxMinimum - Origin) * InverseDirection
		local T2 : vector = (CurrentNode.BoundingBoxMaximum - Origin) * InverseDirection

		local TNear : vector = vector_min(T1, T2)
		local TFar : vector = vector_max(T1, T2)

		local TEnter : number = max(TNear.x, TNear.y, TNear.z, 0)
		local TExit : number = min(TFar.x, TFar.y, TFar.z, CurrentMaximumDistance)

		if TEnter > TExit then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]

				local PrimitiveT1 : vector = (CurrentPrimitive.BoundingBox.Minimum - Origin) * InverseDirection
				local PrimitiveT2 : vector = (CurrentPrimitive.BoundingBox.Maximum - Origin) * InverseDirection

				local PrimitiveTNear : vector = vector_min(PrimitiveT1, PrimitiveT2)
				local PrimitiveTFar : vector = vector_max(PrimitiveT1, PrimitiveT2)

				local PrimitiveTEnter : number = max(PrimitiveTNear.x, PrimitiveTNear.y, PrimitiveTNear.z, 0)
				local PrimitiveTExit : number = min(PrimitiveTFar.x, PrimitiveTFar.y, PrimitiveTFar.z, CurrentMaximumDistance)

				if PrimitiveTEnter <= PrimitiveTExit and PrimitiveTEnter < CurrentMaximumDistance then
					CurrentMaximumDistance = PrimitiveTEnter
					Result = { Data = CurrentPrimitive.Data, Distance = PrimitiveTEnter }
				end
			end
		else
			local LeftChildIndex : number = NodeIndex + 1
			local RightChildIndex : number = NodeIndex + CurrentNode.RightChildOffset

			local LeftNode : Node = Nodes[LeftChildIndex]
			local RightNode : Node = Nodes[RightChildIndex]

			local LeftCenter : vector = (LeftNode.BoundingBoxMinimum + LeftNode.BoundingBoxMaximum) * 0.5
			local RightCenter : vector = (RightNode.BoundingBoxMinimum + RightNode.BoundingBoxMaximum) * 0.5

			local LeftDistance : number = vector_dot(LeftCenter - Origin, Direction)
			local RightDistance : number = vector_dot(RightCenter - Origin, Direction)

			if LeftDistance < RightDistance then
				StackPointer += 1
				TraversalStack[StackPointer] = RightChildIndex
				StackPointer += 1
				TraversalStack[StackPointer] = LeftChildIndex
			else
				StackPointer += 1
				TraversalStack[StackPointer] = LeftChildIndex
				StackPointer += 1
				TraversalStack[StackPointer] = RightChildIndex
			end
		end
	end

	return Result
end

function BoundingVolumeHierarchy.RaycastAll<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : vector,
	Direction : vector,
	MaximumDistance : number?
) : { RaycastHit<DataType> }
	local Results : { RaycastHit<DataType> } = {}

	if Hierarchy.NodeCount == 0 then
		return Results
	end

	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	local Limit : number = MaximumDistance or huge

	local InverseDirection : vector = vector_create(
		1.0 / (if abs(Direction.x) < EPSILON then EPSILON else Direction.x),
		1.0 / (if abs(Direction.y) < EPSILON then EPSILON else Direction.y),
		1.0 / (if abs(Direction.z) < EPSILON then EPSILON else Direction.z)
	)

	local StackPointer : number = 1
	RaycastAllTraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = RaycastAllTraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode : Node = Nodes[NodeIndex]

		local T1 : vector = (CurrentNode.BoundingBoxMinimum - Origin) * InverseDirection
		local T2 : vector = (CurrentNode.BoundingBoxMaximum - Origin) * InverseDirection

		local TNear : vector = vector_min(T1, T2)
		local TFar : vector = vector_max(T1, T2)

		local TEnter : number = max(TNear.x, TNear.y, TNear.z, 0)
		local TExit : number = min(TFar.x, TFar.y, TFar.z, Limit)

		if TEnter > TExit then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]

				local PrimitiveT1 : vector = (CurrentPrimitive.BoundingBox.Minimum - Origin) * InverseDirection
				local PrimitiveT2 : vector = (CurrentPrimitive.BoundingBox.Maximum - Origin) * InverseDirection

				local PrimitiveTNear : vector = vector_min(PrimitiveT1, PrimitiveT2)
				local PrimitiveTFar : vector = vector_max(PrimitiveT1, PrimitiveT2)

				local PrimitiveTEnter : number = max(PrimitiveTNear.x, PrimitiveTNear.y, PrimitiveTNear.z, 0)
				local PrimitiveTExit : number = min(PrimitiveTFar.x, PrimitiveTFar.y, PrimitiveTFar.z, Limit)

				if PrimitiveTEnter <= PrimitiveTExit then
					table_insert(Results, { Data = CurrentPrimitive.Data, Distance = PrimitiveTEnter })
				end
			end
		else
			StackPointer += 1
			RaycastAllTraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			RaycastAllTraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end

	table.sort(Results, function(A : RaycastHit<DataType>, B : RaycastHit<DataType>) : boolean
		return A.Distance < B.Distance
	end)

	return Results
end

function BoundingVolumeHierarchy.CreatePrimitiveFromBox<DataType>(
	SourceBox : Box.Box,
	Data : DataType
) : Primitive<DataType>
	local Vertices : { Vector3 } = SourceBox.Vertices
	local FirstVertex : Vector3 = Vertices[1]
	local Minimum : vector = vector_create(FirstVertex.X, FirstVertex.Y, FirstVertex.Z)
	local Maximum : vector = Minimum

	for Index = 2, #Vertices do
		local CurrentVertex : Vector3 = Vertices[Index]
		local CurrentVertexNative : vector = vector_create(CurrentVertex.X, CurrentVertex.Y, CurrentVertex.Z)
		Minimum = vector_min(Minimum, CurrentVertexNative)
		Maximum = vector_max(Maximum, CurrentVertexNative)
	end

	return {
		BoundingBox = { Minimum = Minimum, Maximum = Maximum },
		Centroid = (Minimum + Maximum) * 0.5,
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

	for Index = Hierarchy.NodeCount, 1, -1 do
		local CurrentNode : Node = Nodes[Index]

		if CurrentNode.PrimitiveCount > 0 then
			local FirstPrimitive : Primitive<DataType> = Primitives[CurrentNode.StartIndex]
			local NodeMinimum : vector = FirstPrimitive.BoundingBox.Minimum
			local NodeMaximum : vector = FirstPrimitive.BoundingBox.Maximum

			for PrimitiveIndex = CurrentNode.StartIndex + 1, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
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

function BoundingVolumeHierarchy.GetStatistics<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>
) : BoundingVolumeHierarchyStatistics
	local Nodes : { Node } = Hierarchy.Nodes
	local MaximumDepth : number = 0
	local TotalLeafPrimitives : number = 0

	type DepthStackEntry = { Index : number, Depth : number }
	local DepthStack : { DepthStackEntry } = {{ Index = 1, Depth = 1 }}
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
			DepthStack[StackPointer] = { Index = Entry.Index + 1, Depth = Entry.Depth + 1 }
			StackPointer += 1
			DepthStack[StackPointer] = { Index = Entry.Index + CurrentNode.RightChildOffset, Depth = Entry.Depth + 1 }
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
