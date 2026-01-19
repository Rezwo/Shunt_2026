--!strict
--!optimize 2
--!native
--[[
	Collision Library
	
	A high-performance collision detection library using the Separating Axis Theorem
	for accurate Oriented Bounding Box collision detection, with Spatial Hash Grid
	and Bounding Volume Hierarchy for broad-phase optimization.
	
	Optimizations:
	- Cached PointToWorldSpace function reference
	- vector.dot / vector.cross / vector.magnitude (faster than methods)
	- Axes stored as array to support all box dimensions
	- Floor division (// CellSize) for spatial hashing
	- Bounding sphere early-out before Separating Axis Theorem
	- Surface Area Heuristic-based Bounding Volume Hierarchy with binning for O(log n) queries
	
	Usage:
		local Collision = require(Path.To.Collision)
		
		-- Create collision shapes
		local BoxA = Collision.Box.New(CoordinateFrame, Size)
		local BoxB = Collision.Box.New(CoordinateFrame, Size)
		
		-- Check collision
		local IsColliding = Collision.TestBoxAgainstBox(BoxA, BoxB)
		
		-- Use spatial hash for many objects (good for uniform distribution)
		local Grid = Collision.SpatialHashGrid.New(5.5)
		Grid:Insert(BoxA, "ObjectA")
		
		-- Use Bounding Volume Hierarchy for many objects (good for any distribution, O(log n) queries)
		local Hierarchy = Collision.BuildBoundingVolumeHierarchy(Boxes)
		local Hits = Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
]]

local SeparatingAxisTheorem = require(script.SeparatingAxisTheorem)
local Box = require(script.Box)
local SpatialHashGrid = require(script.SpatialHashGrid)
local BoundingVolumeHierarchy = require(script.BoundingVolumeHierarchy)

--============================================================================
-- Type Exports
--============================================================================

export type Box = Box.Box
export type Axis = Box.Axis
export type SpatialHashGrid<DataType> = SpatialHashGrid.SpatialHashGrid<DataType>
export type BoundingVolumeHierarchy<DataType> = BoundingVolumeHierarchy.BoundingVolumeHierarchy<DataType>
export type Primitive<DataType> = BoundingVolumeHierarchy.Primitive<DataType>
export type AxisAlignedBoundingBox = BoundingVolumeHierarchy.AxisAlignedBoundingBox
export type RaycastHit<DataType> = BoundingVolumeHierarchy.RaycastHit<DataType>
export type BoundingVolumeHierarchyStatistics = BoundingVolumeHierarchy.BoundingVolumeHierarchyStatistics

--============================================================================
-- Module Exports
--============================================================================

local Collision = {}

Collision.Box = Box
Collision.SpatialHashGrid = SpatialHashGrid
Collision.SeparatingAxisTheorem = SeparatingAxisTheorem
Collision.BoundingVolumeHierarchy = BoundingVolumeHierarchy

--============================================================================
-- Direct Collision Tests
--============================================================================

--[[
	Test collision between two boxes using Separating Axis Theorem.
]]
function Collision.TestBoxAgainstBox(BoxA : Box, BoxB : Box) : boolean
	-- Early out with bounding sphere check (using vector.magnitude)
	local Distance : number = vector.magnitude(BoxA.Position - BoxB.Position)
	if Distance > BoxA.BoundingRadius + BoxB.BoundingRadius then
		return false
	end
	
	return SeparatingAxisTheorem.Test(
		BoxA.CoordinateFrame,
		BoxA.Vertices,
		BoxA.Axes,
		BoxB.CoordinateFrame,
		BoxB.Vertices,
		BoxB.Axes
	)
end

--[[
	Test if a point is inside a box.
]]
function Collision.TestPointInsideBox(Point : Vector3, TargetBox : Box) : boolean
	local LocalPoint : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(Point)
	local HalfSize : Vector3 = TargetBox.Size * 0.5
	
	return math.abs(LocalPoint.X) <= HalfSize.X
		and math.abs(LocalPoint.Y) <= HalfSize.Y
		and math.abs(LocalPoint.Z) <= HalfSize.Z
end

--[[
	Test collision between a sphere and a box.
]]
function Collision.TestSphereAgainstBox(Center : Vector3, Radius : number, TargetBox : Box) : boolean
	local LocalPoint : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(Center)
	local HalfSize : Vector3 = TargetBox.Size * 0.5
	
	-- Find closest point on box to sphere center
	local ClosestX : number = math.clamp(LocalPoint.X, -HalfSize.X, HalfSize.X)
	local ClosestY : number = math.clamp(LocalPoint.Y, -HalfSize.Y, HalfSize.Y)
	local ClosestZ : number = math.clamp(LocalPoint.Z, -HalfSize.Z, HalfSize.Z)
	
	-- Distance squared (avoid sqrt)
	local DistanceSquared : number = (LocalPoint.X - ClosestX) ^ 2
		+ (LocalPoint.Y - ClosestY) ^ 2
		+ (LocalPoint.Z - ClosestZ) ^ 2
	
	return DistanceSquared <= Radius * Radius
end

--[[
	Perform a raycast against a box, returns hit distance or nil.
]]
function Collision.RaycastAgainstBox(Origin : Vector3, Direction : Vector3, TargetBox : Box) : number?
	local LocalOrigin : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(Origin)
	local LocalDirection : Vector3 = TargetBox.CoordinateFrame:VectorToObjectSpace(Direction)
	local HalfSize : Vector3 = TargetBox.Size * 0.5
	
	local TMinimum : number = -math.huge
	local TMaximum : number = math.huge
	
	local Epsilon : number = 1e-8
	
	-- X axis
	if math.abs(LocalDirection.X) < Epsilon then
		if LocalOrigin.X < -HalfSize.X or LocalOrigin.X > HalfSize.X then
			return nil
		end
	else
		local T1 : number = (-HalfSize.X - LocalOrigin.X) / LocalDirection.X
		local T2 : number = (HalfSize.X - LocalOrigin.X) / LocalDirection.X
		if T1 > T2 then T1, T2 = T2, T1 end
		TMinimum = math.max(TMinimum, T1)
		TMaximum = math.min(TMaximum, T2)
		if TMinimum > TMaximum then return nil end
	end
	
	-- Y axis
	if math.abs(LocalDirection.Y) < Epsilon then
		if LocalOrigin.Y < -HalfSize.Y or LocalOrigin.Y > HalfSize.Y then
			return nil
		end
	else
		local T1 : number = (-HalfSize.Y - LocalOrigin.Y) / LocalDirection.Y
		local T2 : number = (HalfSize.Y - LocalOrigin.Y) / LocalDirection.Y
		if T1 > T2 then T1, T2 = T2, T1 end
		TMinimum = math.max(TMinimum, T1)
		TMaximum = math.min(TMaximum, T2)
		if TMinimum > TMaximum then return nil end
	end
	
	-- Z axis
	if math.abs(LocalDirection.Z) < Epsilon then
		if LocalOrigin.Z < -HalfSize.Z or LocalOrigin.Z > HalfSize.Z then
			return nil
		end
	else
		local T1 : number = (-HalfSize.Z - LocalOrigin.Z) / LocalDirection.Z
		local T2 : number = (HalfSize.Z - LocalOrigin.Z) / LocalDirection.Z
		if T1 > T2 then T1, T2 = T2, T1 end
		TMinimum = math.max(TMinimum, T1)
		TMaximum = math.min(TMaximum, T2)
		if TMinimum > TMaximum then return nil end
	end
	
	if TMinimum < 0 then
		return if TMaximum < 0 then nil else TMaximum
	end
	
	return TMinimum
end

--============================================================================
-- Bounding Volume Hierarchy Convenience Functions
--============================================================================

--[[
	Build a Bounding Volume Hierarchy from an array of boxes with associated data.
]]
function Collision.BuildBoundingVolumeHierarchy<DataType>(
	Items : { { Box : Box, Data : DataType } }
) : BoundingVolumeHierarchy<DataType>
	local Primitives : { Primitive<DataType> } = table.create(#Items)
	
	for Index, Item in Items do
		Primitives[Index] = BoundingVolumeHierarchy.CreatePrimitiveFromBox(Item.Box, Item.Data)
	end
	
	return BoundingVolumeHierarchy.Build(Primitives)
end

--[[
	Build a Bounding Volume Hierarchy from boxes (boxes are used as both primitive and data).
]]
function Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes : { Box }) : BoundingVolumeHierarchy<Box>
	local Primitives : { Primitive<Box> } = table.create(#Boxes)
	
	for Index, SourceBox in Boxes do
		Primitives[Index] = BoundingVolumeHierarchy.CreatePrimitiveFromBox(SourceBox, SourceBox)
	end
	
	return BoundingVolumeHierarchy.Build(Primitives)
end

--[[
	Query Bounding Volume Hierarchy with a box, returns all potentially colliding items.
]]
function Collision.QueryBoundingVolumeHierarchy<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryBox : Box
) : { DataType }
	-- Get Axis-Aligned Bounding Box from box vertices (converting Vector3 to native vector)
	local Vertices : { Vector3 } = QueryBox.Vertices
	local FirstVertex : Vector3 = Vertices[1]
	local Minimum : vector = vector.create(FirstVertex.X, FirstVertex.Y, FirstVertex.Z)
	local Maximum : vector = Minimum
	
	for Index = 2, #Vertices do
		local CurrentVertex : Vector3 = Vertices[Index]
		local CurrentVertexNative : vector = vector.create(CurrentVertex.X, CurrentVertex.Y, CurrentVertex.Z)
		Minimum = vector.min(Minimum, CurrentVertexNative)
		Maximum = vector.max(Maximum, CurrentVertexNative)
	end
	
	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

--[[
	Query Bounding Volume Hierarchy with a box, returns all actually colliding items (with Separating Axis Theorem test).
]]
function Collision.QueryBoundingVolumeHierarchyExact<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryBox : Box,
	GetBoxFromData : (DataType) -> Box
) : { DataType }
	local Candidates : { DataType } = Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
	local Results : { DataType } = {}
	
	for _, Candidate in Candidates do
		local CandidateBox : Box = GetBoxFromData(Candidate)
		if Collision.TestBoxAgainstBox(QueryBox, CandidateBox) then
			table.insert(Results, Candidate)
		end
	end
	
	return Results
end

--[[
	Query Bounding Volume Hierarchy with a sphere.
]]
function Collision.QueryBoundingVolumeHierarchyWithSphere<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Center : Vector3,
	Radius : number
) : { DataType }
	local CenterVector : vector = vector.create(Center.X, Center.Y, Center.Z)
	return BoundingVolumeHierarchy.QuerySphere(Hierarchy, CenterVector, Radius)
end

--[[
	Query Bounding Volume Hierarchy with a point.
]]
function Collision.QueryBoundingVolumeHierarchyWithPoint<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Point : Vector3
) : { DataType }
	local PointVector : vector = vector.create(Point.X, Point.Y, Point.Z)
	return BoundingVolumeHierarchy.QueryPoint(Hierarchy, PointVector)
end

--[[
	Raycast against Bounding Volume Hierarchy.
]]
function Collision.RaycastAgainstBoundingVolumeHierarchy<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : Vector3,
	Direction : Vector3,
	MaximumDistance : number?
) : RaycastHit<DataType>?
	local OriginVector : vector = vector.create(Origin.X, Origin.Y, Origin.Z)
	local DirectionVector : vector = vector.create(Direction.X, Direction.Y, Direction.Z)
	return BoundingVolumeHierarchy.Raycast(Hierarchy, OriginVector, DirectionVector, MaximumDistance)
end

return Collision
