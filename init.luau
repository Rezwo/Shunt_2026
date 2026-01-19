--!strict
--!optimize 2
--!native
--[[
	Collision Library

	A high-performance collision detection library supporting multiple primitive types:
	- Oriented Bounding Box (OBB) collision using Separating Axis Theorem
	- Capsule (pill/swept sphere) collision using closest-points-on-segments algorithm
	- Cylinder collision with flat cap handling
	- Sphere collision tests

	Broad-phase acceleration structures:
	- Spatial Hash Grid (good for uniform distribution)
	- Bounding Volume Hierarchy with SAH (O(log n) queries for any distribution)

	Optimizations:
	- Cached PointToWorldSpace function reference
	- vector.dot / vector.cross / vector.magnitude (faster than methods)
	- Squared distance comparisons to avoid sqrt where possible
	- Bounding sphere early-out before detailed tests
	- Surface Area Heuristic-based BVH with binning

	Usage:
		local Collision = require(Path.To.Collision)

		-- Create collision shapes
		local BoxA = Collision.Box.New(CoordinateFrame, Size)
		local BoxB = Collision.Box.New(CoordinateFrame, Size)
		local CapsuleA = Collision.Capsule.New(CoordinateFrame, Height, Radius)
		local CylinderA = Collision.Cylinder.New(CoordinateFrame, Height, Radius)

		-- Check collisions
		local IsColliding = Collision.TestBoxAgainstBox(BoxA, BoxB)
		local CapsuleHit = Collision.TestCapsuleAgainstCapsule(CapsuleA, CapsuleB)
		local CylinderHit = Collision.TestCylinderAgainstCylinder(CylinderA, CylinderB)
		local MixedHit = Collision.TestCylinderAgainstCapsule(CylinderA, CapsuleA)

		-- Use spatial hash for many objects (good for uniform distribution)
		local Grid = Collision.SpatialHashGrid.New(5.5)
		Grid:Insert(BoxA, "ObjectA")

		-- Use Bounding Volume Hierarchy for many objects (good for any distribution, O(log n) queries)
		local Hierarchy = Collision.BuildBoundingVolumeHierarchy(Boxes)
		local Hits = Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
		local CapsuleHits = Collision.QueryBoundingVolumeHierarchyWithCapsule(Hierarchy, QueryCapsule)
]]

local SeparatingAxisTheorem = require(script.SeparatingAxisTheorem)
local Box = require(script.Box)
local Capsule = require(script.Capsule)
local Cylinder = require(script.Cylinder)
local GeometryUtilities = require(script.GeometryUtilities)
local SpatialHashGrid = require(script.SpatialHashGrid)
local BoundingVolumeHierarchy = require(script.BoundingVolumeHierarchy)

--============================================================================
-- Type Exports
--============================================================================

export type Box = Box.Box
export type Axis = Box.Axis
export type Capsule = Capsule.Capsule
export type Cylinder = Cylinder.Cylinder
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
Collision.Capsule = Capsule
Collision.Cylinder = Cylinder
Collision.GeometryUtilities = GeometryUtilities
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
-- Capsule Collision Tests
--============================================================================

--[[
	Test collision between two capsules.

	A capsule is the set of all points within radius R of a line segment.
	Two capsules collide if the distance between their axes is less than
	the sum of their radii.
]]
function Collision.TestCapsuleAgainstCapsule(CapsuleA : Capsule, CapsuleB : Capsule) : boolean
	-- Early out with bounding sphere check
	local Distance : number = vector.magnitude(CapsuleA.Position - CapsuleB.Position)
	if Distance > CapsuleA.BoundingRadius + CapsuleB.BoundingRadius then
		return false
	end

	-- Find closest points between the two capsule axes
	local DistanceSquared : number = GeometryUtilities.SegmentToSegmentDistanceSquared(
		CapsuleA.PointA,
		CapsuleA.PointB,
		CapsuleB.PointA,
		CapsuleB.PointB
	)

	local CombinedRadius : number = CapsuleA.Radius + CapsuleB.Radius
	return DistanceSquared <= CombinedRadius * CombinedRadius
end

--[[
	Test collision between two capsules with penetration info.

	Returns:
	- IsColliding: Whether the capsules are colliding
	- PenetrationDepth: How deep the penetration is (0 if not colliding)
	- SeparationAxis: Direction to move CapsuleA to separate (unit vector, nil if not colliding)
	- ClosestPointA: Closest point on CapsuleA's axis
	- ClosestPointB: Closest point on CapsuleB's axis
]]
function Collision.TestCapsuleAgainstCapsuleWithPenetration(
	CapsuleA : Capsule,
	CapsuleB : Capsule
) : (boolean, number, Vector3?, Vector3, Vector3)
	local ClosestPointA : Vector3, ClosestPointB : Vector3 = GeometryUtilities.ClosestPointsOnTwoSegments(
		CapsuleA.PointA,
		CapsuleA.PointB,
		CapsuleB.PointA,
		CapsuleB.PointB
	)

	local Difference : Vector3 = ClosestPointA - ClosestPointB
	local DistanceSquared : number = Difference:Dot(Difference)
	local CombinedRadius : number = CapsuleA.Radius + CapsuleB.Radius

	if DistanceSquared > CombinedRadius * CombinedRadius then
		return false, 0, nil, ClosestPointA, ClosestPointB
	end

	local Distance : number = math.sqrt(DistanceSquared)
	local PenetrationDepth : number = CombinedRadius - Distance

	local SeparationAxis : Vector3
	if Distance > 1e-8 then
		SeparationAxis = Difference / Distance
	else
		-- Capsules are coincident, pick arbitrary axis
		SeparationAxis = Vector3.yAxis
	end

	return true, PenetrationDepth, SeparationAxis, ClosestPointA, ClosestPointB
end

--[[
	Test collision between a capsule and a sphere.
]]
function Collision.TestCapsuleAgainstSphere(TargetCapsule : Capsule, SphereCenter : Vector3, SphereRadius : number) : boolean
	local DistanceSquared : number = GeometryUtilities.PointToSegmentDistanceSquared(
		TargetCapsule.PointA,
		TargetCapsule.PointB,
		SphereCenter
	)

	local CombinedRadius : number = TargetCapsule.Radius + SphereRadius
	return DistanceSquared <= CombinedRadius * CombinedRadius
end

--[[
	Test collision between a capsule and a box.

	Uses closest point on box to capsule axis, then checks distance.
]]
function Collision.TestCapsuleAgainstBox(TargetCapsule : Capsule, TargetBox : Box) : boolean
	-- Early out with bounding sphere check
	local Distance : number = vector.magnitude(TargetCapsule.Position - TargetBox.Position)
	if Distance > TargetCapsule.BoundingRadius + TargetBox.BoundingRadius then
		return false
	end

	-- Transform capsule endpoints to box local space
	local LocalPointA : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(TargetCapsule.PointA)
	local LocalPointB : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(TargetCapsule.PointB)
	local HalfSize : Vector3 = TargetBox.Size * 0.5

	-- Find closest point on capsule axis to the box
	-- Sample multiple points along the capsule and find minimum distance
	local MinDistanceSquared : number = math.huge
	local NumSamples : number = 8

	for Index = 0, NumSamples do
		local T : number = Index / NumSamples
		local PointOnAxis : Vector3 = LocalPointA:Lerp(LocalPointB, T)

		-- Find closest point on box to this point
		local ClosestX : number = math.clamp(PointOnAxis.X, -HalfSize.X, HalfSize.X)
		local ClosestY : number = math.clamp(PointOnAxis.Y, -HalfSize.Y, HalfSize.Y)
		local ClosestZ : number = math.clamp(PointOnAxis.Z, -HalfSize.Z, HalfSize.Z)

		local DistanceSquared : number = (PointOnAxis.X - ClosestX) ^ 2
			+ (PointOnAxis.Y - ClosestY) ^ 2
			+ (PointOnAxis.Z - ClosestZ) ^ 2

		MinDistanceSquared = math.min(MinDistanceSquared, DistanceSquared)
	end

	-- Also check closest point on segment to box center (origin in local space)
	local ClosestToCenter : Vector3, _ = GeometryUtilities.ClosestPointOnSegmentToPoint(LocalPointA, LocalPointB, Vector3.zero)
	local ClosestX : number = math.clamp(ClosestToCenter.X, -HalfSize.X, HalfSize.X)
	local ClosestY : number = math.clamp(ClosestToCenter.Y, -HalfSize.Y, HalfSize.Y)
	local ClosestZ : number = math.clamp(ClosestToCenter.Z, -HalfSize.Z, HalfSize.Z)
	local DistanceSquared : number = (ClosestToCenter.X - ClosestX) ^ 2
		+ (ClosestToCenter.Y - ClosestY) ^ 2
		+ (ClosestToCenter.Z - ClosestZ) ^ 2
	MinDistanceSquared = math.min(MinDistanceSquared, DistanceSquared)

	return MinDistanceSquared <= TargetCapsule.Radius * TargetCapsule.Radius
end

--============================================================================
-- Cylinder Collision Tests
--============================================================================

--[[
	Test collision between two cylinders.

	Cylinder collision is more complex than capsule collision because of the
	flat caps. We need to check:
	1. Side-to-side (axis distance check)
	2. Cap-to-cap
	3. Cap-to-side
]]
function Collision.TestCylinderAgainstCylinder(CylinderA : Cylinder, CylinderB : Cylinder) : boolean
	-- Early out with bounding sphere check
	local Distance : number = vector.magnitude(CylinderA.Position - CylinderB.Position)
	if Distance > CylinderA.BoundingRadius + CylinderB.BoundingRadius then
		return false
	end

	-- Find closest points between cylinder axes
	local ClosestOnA : Vector3, ClosestOnB : Vector3, S : number, T : number =
		GeometryUtilities.ClosestPointsOnTwoSegments(
			CylinderA.PointA,
			CylinderA.PointB,
			CylinderB.PointA,
			CylinderB.PointB
		)

	local Difference : Vector3 = ClosestOnA - ClosestOnB
	local AxisDistanceSquared : number = Difference:Dot(Difference)
	local CombinedRadius : number = CylinderA.Radius + CylinderB.Radius

	-- Check if axes are close enough (side-to-side collision possible)
	local OnSideA : boolean = S > 0 and S < 1
	local OnSideB : boolean = T > 0 and T < 1

	if OnSideA and OnSideB then
		-- Both closest points are on the sides, simple radius check
		return AxisDistanceSquared <= CombinedRadius * CombinedRadius
	end

	-- At least one closest point is at a cap - need more detailed check
	-- Check all cap-to-cap, cap-to-side combinations

	local CapsA : { Vector3 } = { CylinderA.PointA, CylinderA.PointB }
	local CapsB : { Vector3 } = { CylinderB.PointA, CylinderB.PointB }
	local AxisDirA : Vector3 = CylinderA.AxisDirection
	local AxisDirB : Vector3 = CylinderB.AxisDirection

	-- Check cap centers against opposite cylinder
	for _, CapCenterA in CapsA do
		-- Project cap center onto cylinder B axis
		local ToCapA : Vector3 = CapCenterA - CylinderB.PointA
		local ProjT : number = ToCapA:Dot(AxisDirB)

		if ProjT >= 0 and ProjT <= CylinderB.Height then
			-- Cap center projects onto cylinder B side
			local PointOnAxisB : Vector3 = CylinderB.PointA + AxisDirB * ProjT
			local RadialDist : Vector3 = CapCenterA - PointOnAxisB
			local RadialDistSq : number = RadialDist:Dot(RadialDist)
			if RadialDistSq <= CombinedRadius * CombinedRadius then
				return true
			end
		end
	end

	for _, CapCenterB in CapsB do
		-- Project cap center onto cylinder A axis
		local ToCapB : Vector3 = CapCenterB - CylinderA.PointA
		local ProjS : number = ToCapB:Dot(AxisDirA)

		if ProjS >= 0 and ProjS <= CylinderA.Height then
			-- Cap center projects onto cylinder A side
			local PointOnAxisA : Vector3 = CylinderA.PointA + AxisDirA * ProjS
			local RadialDist : Vector3 = CapCenterB - PointOnAxisA
			local RadialDistSq : number = RadialDist:Dot(RadialDist)
			if RadialDistSq <= CombinedRadius * CombinedRadius then
				return true
			end
		end
	end

	-- Check cap-to-cap (disk-to-disk intersection)
	for IndexA, CapCenterA in CapsA do
		local CapNormalA : Vector3 = if IndexA == 1 then -AxisDirA else AxisDirA

		for IndexB, CapCenterB in CapsB do
			local CapNormalB : Vector3 = if IndexB == 1 then -AxisDirB else AxisDirB

			-- Check if disks are facing each other (normals pointing towards each other)
			local CapToCapDir : Vector3 = CapCenterB - CapCenterA
			local CapDistance : number = CapToCapDir.Magnitude

			if CapDistance > 1e-8 then
				local CapToCapUnit : Vector3 = CapToCapDir / CapDistance
				local FacingA : number = CapNormalA:Dot(CapToCapUnit)
				local FacingB : number = CapNormalB:Dot(-CapToCapUnit)

				-- If caps are roughly facing each other
				if FacingA > -0.1 and FacingB > -0.1 then
					-- Project one disk onto the other's plane and check overlap
					local DistAlongNormalA : number = CapToCapDir:Dot(CapNormalA)
					if math.abs(DistAlongNormalA) < CylinderA.Radius + CylinderB.Radius then
						-- Check radial overlap
						local ProjectedCenter : Vector3 = CapCenterB - CapNormalA * DistAlongNormalA
						local RadialOffset : Vector3 = ProjectedCenter - CapCenterA
						local RadialDist : number = RadialOffset.Magnitude
						if RadialDist <= CylinderA.Radius + CylinderB.Radius then
							return true
						end
					end
				end
			else
				-- Caps are coincident
				return true
			end
		end
	end

	-- Fallback: use the axis distance check with some tolerance for edge cases
	return AxisDistanceSquared <= CombinedRadius * CombinedRadius
end

--[[
	Test collision between a cylinder and a capsule.

	A capsule can be thought of as a cylinder with spherical caps.
	We check the capsule axis against the cylinder surface.
]]
function Collision.TestCylinderAgainstCapsule(TargetCylinder : Cylinder, TargetCapsule : Capsule) : boolean
	-- Early out with bounding sphere check
	local Distance : number = vector.magnitude(TargetCylinder.Position - TargetCapsule.Position)
	if Distance > TargetCylinder.BoundingRadius + TargetCapsule.BoundingRadius then
		return false
	end

	-- Find closest points between capsule axis and cylinder
	local ClosestOnCapsule : Vector3, ClosestOnCylinder : Vector3, DistanceSquared : number =
		GeometryUtilities.ClosestPointsSegmentToCylinder(
			TargetCapsule.PointA,
			TargetCapsule.PointB,
			TargetCylinder.PointA,
			TargetCylinder.PointB,
			TargetCylinder.Radius
		)

	-- The capsule collides if any point on its axis is within CapsuleRadius of the cylinder
	return DistanceSquared <= TargetCapsule.Radius * TargetCapsule.Radius
end

--[[
	Test collision between a cylinder and a sphere.
]]
function Collision.TestCylinderAgainstSphere(TargetCylinder : Cylinder, SphereCenter : Vector3, SphereRadius : number) : boolean
	local ClosestOnCylinder : Vector3, _, _ = GeometryUtilities.ClosestPointOnCylinderToPoint(
		TargetCylinder.PointA,
		TargetCylinder.PointB,
		TargetCylinder.Radius,
		SphereCenter
	)

	local Difference : Vector3 = SphereCenter - ClosestOnCylinder
	local DistanceSquared : number = Difference:Dot(Difference)

	return DistanceSquared <= SphereRadius * SphereRadius
end

--[[
	Test collision between a cylinder and a box.

	Uses sampling along the cylinder axis and cap edges.
]]
function Collision.TestCylinderAgainstBox(TargetCylinder : Cylinder, TargetBox : Box) : boolean
	-- Early out with bounding sphere check
	local Distance : number = vector.magnitude(TargetCylinder.Position - TargetBox.Position)
	if Distance > TargetCylinder.BoundingRadius + TargetBox.BoundingRadius then
		return false
	end

	-- Transform cylinder to box local space
	local LocalPointA : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(TargetCylinder.PointA)
	local LocalPointB : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(TargetCylinder.PointB)
	local LocalAxisDir : Vector3 = TargetBox.CoordinateFrame:VectorToObjectSpace(TargetCylinder.AxisDirection)
	local HalfSize : Vector3 = TargetBox.Size * 0.5
	local Radius : number = TargetCylinder.Radius

	-- Helper function to check if a point is inside the expanded box (box + radius margin)
	local function IsPointNearBox(Point : Vector3) : boolean
		local ClosestX : number = math.clamp(Point.X, -HalfSize.X, HalfSize.X)
		local ClosestY : number = math.clamp(Point.Y, -HalfSize.Y, HalfSize.Y)
		local ClosestZ : number = math.clamp(Point.Z, -HalfSize.Z, HalfSize.Z)

		local DistanceSquared : number = (Point.X - ClosestX) ^ 2
			+ (Point.Y - ClosestY) ^ 2
			+ (Point.Z - ClosestZ) ^ 2

		return DistanceSquared <= Radius * Radius
	end

	-- Sample points along the cylinder axis
	local NumAxisSamples : number = 8
	for Index = 0, NumAxisSamples do
		local T : number = Index / NumAxisSamples
		local PointOnAxis : Vector3 = LocalPointA:Lerp(LocalPointB, T)
		if IsPointNearBox(PointOnAxis) then
			return true
		end
	end

	-- Sample points on the cylinder surface (around the circumference at each cap)
	local NumCircleSamples : number = 8
	-- Get perpendicular vectors to axis
	local Perp1 : Vector3 = LocalAxisDir:Cross(Vector3.xAxis)
	if Perp1.Magnitude < 0.1 then
		Perp1 = LocalAxisDir:Cross(Vector3.zAxis)
	end
	Perp1 = Perp1.Unit
	local Perp2 : Vector3 = LocalAxisDir:Cross(Perp1).Unit

	for CircleIndex = 0, NumCircleSamples - 1 do
		local Angle : number = (CircleIndex / NumCircleSamples) * math.pi * 2
		local Offset : Vector3 = (Perp1 * math.cos(Angle) + Perp2 * math.sin(Angle)) * Radius

		-- Check points on both caps
		if IsPointNearBox(LocalPointA + Offset) then
			return true
		end
		if IsPointNearBox(LocalPointB + Offset) then
			return true
		end
	end

	-- Check box vertices against cylinder
	for _, Vertex in TargetBox.Vertices do
		local LocalVertex : Vector3 = TargetBox.CoordinateFrame:PointToObjectSpace(Vertex)
		-- Actually we need to check in world space
		local ClosestOnCylinder : Vector3, _, _ = GeometryUtilities.ClosestPointOnCylinderToPoint(
			TargetCylinder.PointA,
			TargetCylinder.PointB,
			TargetCylinder.Radius,
			Vertex
		)
		local Diff : Vector3 = Vertex - ClosestOnCylinder
		if Diff:Dot(Diff) < 1e-6 then
			-- Vertex is on or inside cylinder
			return true
		end
	end

	return false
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

--[[
	Query Bounding Volume Hierarchy with a capsule.

	Uses the capsule's bounding AABB for broad-phase query.
]]
function Collision.QueryBoundingVolumeHierarchyWithCapsule<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCapsule : Capsule
) : { DataType }
	-- Compute AABB from capsule endpoints and radius
	local PointA : Vector3 = QueryCapsule.PointA
	local PointB : Vector3 = QueryCapsule.PointB
	local Radius : number = QueryCapsule.Radius

	local MinX : number = math.min(PointA.X, PointB.X) - Radius
	local MinY : number = math.min(PointA.Y, PointB.Y) - Radius
	local MinZ : number = math.min(PointA.Z, PointB.Z) - Radius
	local MaxX : number = math.max(PointA.X, PointB.X) + Radius
	local MaxY : number = math.max(PointA.Y, PointB.Y) + Radius
	local MaxZ : number = math.max(PointA.Z, PointB.Z) + Radius

	local Minimum : vector = vector.create(MinX, MinY, MinZ)
	local Maximum : vector = vector.create(MaxX, MaxY, MaxZ)

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

--[[
	Query Bounding Volume Hierarchy with a cylinder.

	Uses the cylinder's bounding AABB for broad-phase query.
]]
function Collision.QueryBoundingVolumeHierarchyWithCylinder<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCylinder : Cylinder
) : { DataType }
	-- Compute AABB from cylinder endpoints and radius
	local PointA : Vector3 = QueryCylinder.PointA
	local PointB : Vector3 = QueryCylinder.PointB
	local Radius : number = QueryCylinder.Radius

	local MinX : number = math.min(PointA.X, PointB.X) - Radius
	local MinY : number = math.min(PointA.Y, PointB.Y) - Radius
	local MinZ : number = math.min(PointA.Z, PointB.Z) - Radius
	local MaxX : number = math.max(PointA.X, PointB.X) + Radius
	local MaxY : number = math.max(PointA.Y, PointB.Y) + Radius
	local MaxZ : number = math.max(PointA.Z, PointB.Z) + Radius

	local Minimum : vector = vector.create(MinX, MinY, MinZ)
	local Maximum : vector = vector.create(MaxX, MaxY, MaxZ)

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

return Collision
