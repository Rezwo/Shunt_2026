--!strict
--!optimize 2
--!native
--[[
	Bounding Volume Hierarchy Module
	
	A high-performance Bounding Volume Hierarchy implementation for collision detection.
	
	Key optimizations:
	- Surface Area Heuristic with binning for fast, quality splits
	- Flat array layout for cache-friendly traversal
	- Stack-based traversal (no recursion)
	- vector.min/vector.max for fast Axis-Aligned Bounding Box operations
	- Early-out with bounding sphere checks
	- Configurable leaf size
	
	Based on research from:
	- Fast-BVH by Brandon Pelfrey
	- three-mesh-bvh
	- "On fast Construction of SAH-based BVHs" by Ingo Wald
]]

local Box = require(script.Parent.Box)

--============================================================================
-- Type Definitions
--============================================================================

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

--============================================================================
-- Constants
--============================================================================

local LEAF_SIZE : number = 4
local BIN_COUNT : number = 12
local TRAVERSAL_COST : number = 1.0
local INTERSECTION_COST : number = 1.0
local EPSILON : number = 1e-6

-- Sentinel values for tracking parent touches
local UNTOUCHED : number = 0xFFFFFFFF
local TOUCHED_TWICE : number = 0xFFFFFFFD

--============================================================================
-- Pre-allocated Arrays (avoids allocations during construction)
--============================================================================

type BuildStackEntry = {
	ParentIndex : number,
	StartIndex : number,
	EndIndex : number,
}

local BuildStack = table.create(128) :: { BuildStackEntry }
local BinCounts = table.create(BIN_COUNT) :: { number }
local BinBoundingBoxMinimum = table.create(BIN_COUNT) :: { vector }
local BinBoundingBoxMaximum = table.create(BIN_COUNT) :: { vector }
local TraversalStack = table.create(64) :: { number }

--============================================================================
-- Helper Functions
--============================================================================

local function CalculateSurfaceArea(Minimum : vector, Maximum : vector) : number
	local Extent : vector = Maximum - Minimum
	return 2.0 * (Extent.x * Extent.y + Extent.y * Extent.z + Extent.z * Extent.x)
end

local function ExpandBoundingBox(
	BoundingBoxMinimum : vector,
	BoundingBoxMaximum : vector,
	Point : vector
) : (vector, vector)
	return vector.min(BoundingBoxMinimum, Point), vector.max(BoundingBoxMaximum, Point)
end

local function UnionBoundingBoxes(
	MinimumA : vector,
	MaximumA : vector,
	MinimumB : vector,
	MaximumB : vector
) : (vector, vector)
	return vector.min(MinimumA, MinimumB), vector.max(MaximumA, MaximumB)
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

--============================================================================
-- Module Implementation
--============================================================================

local BoundingVolumeHierarchy = {}

--[[
	Build a Bounding Volume Hierarchy from primitives using Surface Area Heuristic with binning.
]]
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
	
	-- Pre-allocate nodes (worst case: 2n-1 nodes for n primitives)
	local Nodes = table.create(PrimitiveCount * 2) :: { Node }
	local NodeCount : number = 0
	local LeafCount : number = 0
	
	-- Initialize build stack
	local StackPointer : number = 1
	BuildStack[1] = { ParentIndex = -1, StartIndex = 1, EndIndex = PrimitiveCount + 1 }
	
	while StackPointer > 0 do
		local Entry : BuildStackEntry = BuildStack[StackPointer]
		StackPointer -= 1
		
		local ParentIndex : number = Entry.ParentIndex
		local StartIndex : number = Entry.StartIndex
		local EndIndex : number = Entry.EndIndex
		local PrimitivesInNode : number = EndIndex - StartIndex
		
		-- Create new node
		NodeCount += 1
		local CurrentNodeIndex : number = NodeCount
		
		-- Compute bounds for this node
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
		
		-- Update parent's right offset
		if ParentIndex > 0 then
			local ParentNode : Node = Nodes[ParentIndex]
			ParentNode.RightChildOffset -= 1
			
			if ParentNode.RightChildOffset == TOUCHED_TWICE then
				ParentNode.RightChildOffset = CurrentNodeIndex - ParentIndex
			end
		end
		
		-- Check if this should be a leaf
		if PrimitivesInNode <= LEAF_SIZE then
			CurrentNode.RightChildOffset = 0
			CurrentNode.PrimitiveCount = PrimitivesInNode
			LeafCount += 1
			continue
		end
		
		-- Find best split using Surface Area Heuristic with binning
		local SplitAxis : number = GetLargestAxis(CentroidMinimum, CentroidMaximum)
		local SplitPosition : number = 0
		local BestCost : number = math.huge
		local FoundSplit : boolean = false
		
		-- Try each axis
		for AxisIndex = 0, 2 do
			local AxisMinimum : number = ReadVectorComponent(CentroidMinimum, AxisIndex)
			local AxisMaximum : number = ReadVectorComponent(CentroidMaximum, AxisIndex)
			
			if AxisMaximum - AxisMinimum < EPSILON then
				continue
			end
			
			local Scale : number = BIN_COUNT / (AxisMaximum - AxisMinimum)
			
			-- Reset bins
			for BinIndex = 1, BIN_COUNT do
				BinCounts[BinIndex] = 0
				BinBoundingBoxMinimum[BinIndex] = vector.create(math.huge, math.huge, math.huge)
				BinBoundingBoxMaximum[BinIndex] = vector.create(-math.huge, -math.huge, -math.huge)
			end
			
			-- Bin primitives
			for Index = StartIndex, EndIndex - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local CentroidValue : number = ReadVectorComponent(CurrentPrimitive.Centroid, AxisIndex)
				local BinIndex : number = math.min(
					BIN_COUNT,
					math.max(1, math.floor((CentroidValue - AxisMinimum) * Scale) + 1)
				)
				
				BinCounts[BinIndex] += 1
				BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex] = UnionBoundingBoxes(
					BinBoundingBoxMinimum[BinIndex], BinBoundingBoxMaximum[BinIndex],
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum
				)
			end
			
			-- Pre-compute right side costs
			local RightCounts = table.create(BIN_COUNT) :: { number }
			local RightAreas = table.create(BIN_COUNT) :: { number }
			
			local RightCount : number = 0
			local RightMinimum : vector = vector.create(math.huge, math.huge, math.huge)
			local RightMaximum : vector = vector.create(-math.huge, -math.huge, -math.huge)
			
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
			
			-- Evaluate splits
			local LeftCount : number = 0
			local LeftMinimum : vector = vector.create(math.huge, math.huge, math.huge)
			local LeftMaximum : vector = vector.create(-math.huge, -math.huge, -math.huge)
			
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
				
				-- Surface Area Heuristic cost
				local Cost : number = TRAVERSAL_COST + INTERSECTION_COST * (LeftCount * LeftArea + CurrentRightCount * RightArea)
				
				if Cost < BestCost then
					BestCost = Cost
					SplitAxis = AxisIndex
					SplitPosition = AxisMinimum + (BinIndex / BIN_COUNT) * (AxisMaximum - AxisMinimum)
					FoundSplit = true
				end
			end
		end
		
		-- If no good split found, make this a leaf regardless of size
		if not FoundSplit then
			CurrentNode.RightChildOffset = 0
			CurrentNode.PrimitiveCount = PrimitivesInNode
			LeafCount += 1
			continue
		end
		
		-- Partition primitives
		local MiddleIndex : number = StartIndex
		for Index = StartIndex, EndIndex - 1 do
			if ReadVectorComponent(Primitives[Index].Centroid, SplitAxis) < SplitPosition then
				Primitives[Index], Primitives[MiddleIndex] = Primitives[MiddleIndex], Primitives[Index]
				MiddleIndex += 1
			end
		end
		
		-- Handle edge case where all primitives end up on one side
		if MiddleIndex == StartIndex or MiddleIndex == EndIndex - 1 then
			MiddleIndex = StartIndex + math.floor(PrimitivesInNode / 2)
		end
		
		-- This is an internal node
		CurrentNode.PrimitiveCount = 0
		
		-- Push children (right first so left is processed first)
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

--[[
	Query Bounding Volume Hierarchy for all primitives intersecting an Axis-Aligned Bounding Box.
]]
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
	
	-- Stack-based traversal
	local StackPointer : number = 1
	TraversalStack[1] = 1
	
	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1
		
		local CurrentNode : Node = Nodes[NodeIndex]
		
		-- Check Axis-Aligned Bounding Box intersection
		if not TestAxisAlignedBoundingBoxIntersection(
			CurrentNode.BoundingBoxMinimum, CurrentNode.BoundingBoxMaximum,
			QueryMinimum, QueryMaximum
		) then
			continue
		end
		
		if CurrentNode.PrimitiveCount > 0 then
			-- Leaf node: check all primitives
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				if TestAxisAlignedBoundingBoxIntersection(
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum,
					QueryMinimum, QueryMaximum
				) then
					table.insert(Results, CurrentPrimitive.Data)
				end
			end
		else
			-- Internal node: push children
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + 1
			StackPointer += 1
			TraversalStack[StackPointer] = NodeIndex + CurrentNode.RightChildOffset
		end
	end
	
	return Results
end

--[[
	Query Bounding Volume Hierarchy for all primitives intersecting a sphere.
]]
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
		
		-- Sphere-Axis-Aligned Bounding Box intersection
		local ClosestPoint : vector = vector.max(
			CurrentNode.BoundingBoxMinimum,
			vector.min(Center, CurrentNode.BoundingBoxMaximum)
		)
		local Difference : vector = Center - ClosestPoint
		local DistanceSquared : number = vector.dot(Difference, Difference)
		
		if DistanceSquared > RadiusSquared then
			continue
		end
		
		if CurrentNode.PrimitiveCount > 0 then
			-- Leaf node
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				local PrimitiveClosestPoint : vector = vector.max(
					CurrentPrimitive.BoundingBox.Minimum,
					vector.min(Center, CurrentPrimitive.BoundingBox.Maximum)
				)
				local PrimitiveDifference : vector = Center - PrimitiveClosestPoint
				local PrimitiveDistanceSquared : number = vector.dot(PrimitiveDifference, PrimitiveDifference)
				
				if PrimitiveDistanceSquared <= RadiusSquared then
					table.insert(Results, CurrentPrimitive.Data)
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

--[[
	Query Bounding Volume Hierarchy for all primitives containing a point.
]]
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
		
		-- Point-Axis-Aligned Bounding Box test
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
					table.insert(Results, CurrentPrimitive.Data)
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

--[[
	Raycast against Bounding Volume Hierarchy, returns first hit.
]]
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
	local CurrentMaximumDistance : number = MaximumDistance or math.huge
	
	-- Precompute inverse direction for slab test
	local InverseDirection : vector = vector.create(
		1.0 / (if math.abs(Direction.x) < EPSILON then EPSILON else Direction.x),
		1.0 / (if math.abs(Direction.y) < EPSILON then EPSILON else Direction.y),
		1.0 / (if math.abs(Direction.z) < EPSILON then EPSILON else Direction.z)
	)
	
	local Result : RaycastHit<DataType>? = nil
	
	local StackPointer : number = 1
	TraversalStack[1] = 1
	
	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1
		
		local CurrentNode : Node = Nodes[NodeIndex]
		
		-- Ray-Axis-Aligned Bounding Box slab test
		local T1 : vector = (CurrentNode.BoundingBoxMinimum - Origin) * InverseDirection
		local T2 : vector = (CurrentNode.BoundingBoxMaximum - Origin) * InverseDirection
		
		local TNear : vector = vector.min(T1, T2)
		local TFar : vector = vector.max(T1, T2)
		
		local TEnter : number = math.max(TNear.x, TNear.y, TNear.z, 0)
		local TExit : number = math.min(TFar.x, TFar.y, TFar.z, CurrentMaximumDistance)
		
		if TEnter > TExit then
			continue
		end
		
		if CurrentNode.PrimitiveCount > 0 then
			-- Leaf: test primitives
			for Index = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[Index]
				
				local PrimitiveT1 : vector = (CurrentPrimitive.BoundingBox.Minimum - Origin) * InverseDirection
				local PrimitiveT2 : vector = (CurrentPrimitive.BoundingBox.Maximum - Origin) * InverseDirection
				
				local PrimitiveTNear : vector = vector.min(PrimitiveT1, PrimitiveT2)
				local PrimitiveTFar : vector = vector.max(PrimitiveT1, PrimitiveT2)
				
				local PrimitiveTEnter : number = math.max(PrimitiveTNear.x, PrimitiveTNear.y, PrimitiveTNear.z, 0)
				local PrimitiveTExit : number = math.min(PrimitiveTFar.x, PrimitiveTFar.y, PrimitiveTFar.z, CurrentMaximumDistance)
				
				if PrimitiveTEnter <= PrimitiveTExit and PrimitiveTEnter < CurrentMaximumDistance then
					CurrentMaximumDistance = PrimitiveTEnter
					Result = { Data = CurrentPrimitive.Data, Distance = PrimitiveTEnter }
				end
			end
		else
			-- Push children, prefer closer one
			local LeftChildIndex : number = NodeIndex + 1
			local RightChildIndex : number = NodeIndex + CurrentNode.RightChildOffset
			
			local LeftNode : Node = Nodes[LeftChildIndex]
			local RightNode : Node = Nodes[RightChildIndex]
			
			local LeftCenter : vector = (LeftNode.BoundingBoxMinimum + LeftNode.BoundingBoxMaximum) * 0.5
			local RightCenter : vector = (RightNode.BoundingBoxMinimum + RightNode.BoundingBoxMaximum) * 0.5
			
			local LeftDistance : number = vector.dot(LeftCenter - Origin, Direction)
			local RightDistance : number = vector.dot(RightCenter - Origin, Direction)
			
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

--[[
	Create a primitive from a Box.
]]
function BoundingVolumeHierarchy.CreatePrimitiveFromBox<DataType>(
	SourceBox : Box.Box,
	Data : DataType
) : Primitive<DataType>
	-- Compute Axis-Aligned Bounding Box from box vertices (converting Vector3 to native vector)
	local Vertices : { Vector3 } = SourceBox.Vertices
	local FirstVertex : Vector3 = Vertices[1]
	local Minimum : vector = vector.create(FirstVertex.X, FirstVertex.Y, FirstVertex.Z)
	local Maximum : vector = Minimum
	
	for Index = 2, #Vertices do
		local CurrentVertex : Vector3 = Vertices[Index]
		local CurrentVertexNative : vector = vector.create(CurrentVertex.X, CurrentVertex.Y, CurrentVertex.Z)
		Minimum = vector.min(Minimum, CurrentVertexNative)
		Maximum = vector.max(Maximum, CurrentVertexNative)
	end
	
	return {
		BoundingBox = { Minimum = Minimum, Maximum = Maximum },
		Centroid = (Minimum + Maximum) * 0.5,
		Data = Data,
	}
end

--[[
	Create a primitive from a position and size.
]]
function BoundingVolumeHierarchy.CreatePrimitiveFromPositionAndSize<DataType>(
	Position : Vector3,
	Size : Vector3,
	Data : DataType
) : Primitive<DataType>
	local HalfSize : Vector3 = Size * 0.5
	local Minimum : vector = vector.create(
		Position.X - HalfSize.X,
		Position.Y - HalfSize.Y,
		Position.Z - HalfSize.Z
	)
	local Maximum : vector = vector.create(
		Position.X + HalfSize.X,
		Position.Y + HalfSize.Y,
		Position.Z + HalfSize.Z
	)
	
	return {
		BoundingBox = { Minimum = Minimum, Maximum = Maximum },
		Centroid = vector.create(Position.X, Position.Y, Position.Z),
		Data = Data,
	}
end

--[[
	Create a primitive from a point.
]]
function BoundingVolumeHierarchy.CreatePrimitiveFromPoint<DataType>(
	Point : Vector3,
	Data : DataType
) : Primitive<DataType>
	local PointVector : vector = vector.create(Point.X, Point.Y, Point.Z)
	return {
		BoundingBox = { Minimum = PointVector, Maximum = PointVector },
		Centroid = PointVector,
		Data = Data,
	}
end

--[[
	Refit Bounding Volume Hierarchy after primitives have moved (faster than rebuild if few changes).
]]
function BoundingVolumeHierarchy.Refit<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>
) : ()
	local Nodes : { Node } = Hierarchy.Nodes
	local Primitives : { Primitive<DataType> } = Hierarchy.Primitives
	
	-- Process nodes in reverse order (bottom-up)
	for Index = Hierarchy.NodeCount, 1, -1 do
		local CurrentNode : Node = Nodes[Index]
		
		if CurrentNode.PrimitiveCount > 0 then
			-- Leaf: recompute from primitives
			local FirstPrimitive : Primitive<DataType> = Primitives[CurrentNode.StartIndex]
			local Minimum : vector = FirstPrimitive.BoundingBox.Minimum
			local Maximum : vector = FirstPrimitive.BoundingBox.Maximum
			
			for PrimitiveIndex = CurrentNode.StartIndex + 1, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive : Primitive<DataType> = Primitives[PrimitiveIndex]
				Minimum, Maximum = UnionBoundingBoxes(
					Minimum, Maximum,
					CurrentPrimitive.BoundingBox.Minimum, CurrentPrimitive.BoundingBox.Maximum
				)
			end
			
			CurrentNode.BoundingBoxMinimum = Minimum
			CurrentNode.BoundingBoxMaximum = Maximum
		else
			-- Internal: recompute from children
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

--[[
	Get Bounding Volume Hierarchy statistics.
]]
function BoundingVolumeHierarchy.GetStatistics<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>
) : BoundingVolumeHierarchyStatistics
	local Nodes : { Node } = Hierarchy.Nodes
	local MaximumDepth : number = 0
	local TotalLeafPrimitives : number = 0
	
	-- Calculate depth via traversal
	type DepthStackEntry = { Index : number, Depth : number }
	local DepthStack : { DepthStackEntry } = {{ Index = 1, Depth = 1 }}
	local StackPointer : number = 1
	
	while StackPointer > 0 do
		local Entry : DepthStackEntry = DepthStack[StackPointer]
		StackPointer -= 1
		
		local CurrentNode : Node = Nodes[Entry.Index]
		MaximumDepth = math.max(MaximumDepth, Entry.Depth)
		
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
