--!strict
--!optimize 2
--!native
--[[
	Geometry Utilities Module

	Core geometric algorithms for collision detection between capsules and cylinders.
	Based on algorithms from "Real-Time Collision Detection" by Christer Ericson.

	Optimizations:
	- Squared distance comparisons to avoid sqrt
	- Early-out checks for degenerate cases
	- Clamped parametric solutions for robustness
]]

local GeometryUtilities = {}

local EPSILON : number = 1e-8

--============================================================================
-- Core Geometry Functions
--============================================================================

--[[
	Find the closest point on a line segment to a given point.

	Parameters:
	- SegmentA: Start of the line segment
	- SegmentB: End of the line segment
	- Point: The point to find closest point to

	Returns:
	- ClosestPoint: The closest point on the segment
	- T: Parametric value [0, 1] along the segment
]]
function GeometryUtilities.ClosestPointOnSegmentToPoint(
	SegmentA : Vector3,
	SegmentB : Vector3,
	Point : Vector3
) : (Vector3, number)
	local SegmentDirection : Vector3 = SegmentB - SegmentA
	local SegmentLengthSquared : number = SegmentDirection:Dot(SegmentDirection)

	-- Degenerate segment (point)
	if SegmentLengthSquared < EPSILON then
		return SegmentA, 0
	end

	-- Project point onto line, clamping to segment
	local T : number = (Point - SegmentA):Dot(SegmentDirection) / SegmentLengthSquared
	T = math.clamp(T, 0, 1)

	local ClosestPoint : Vector3 = SegmentA + T * SegmentDirection
	return ClosestPoint, T
end

--[[
	Find the squared distance from a point to a line segment.

	Parameters:
	- SegmentA: Start of the line segment
	- SegmentB: End of the line segment
	- Point: The point to measure distance from

	Returns:
	- DistanceSquared: Squared distance from point to segment
]]
function GeometryUtilities.PointToSegmentDistanceSquared(
	SegmentA : Vector3,
	SegmentB : Vector3,
	Point : Vector3
) : number
	local ClosestPoint : Vector3 = GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, Point)
	local Difference : Vector3 = Point - ClosestPoint
	return Difference:Dot(Difference)
end

--[[
	Find the closest points between two line segments.

	Based on the algorithm from "Real-Time Collision Detection" by Christer Ericson (Section 5.1.9).
	Handles all edge cases including parallel and degenerate segments.

	Parameters:
	- P1: Start of segment 1
	- Q1: End of segment 1
	- P2: Start of segment 2
	- Q2: End of segment 2

	Returns:
	- ClosestPoint1: Closest point on segment 1
	- ClosestPoint2: Closest point on segment 2
	- S: Parametric value [0, 1] along segment 1
	- T: Parametric value [0, 1] along segment 2
]]
function GeometryUtilities.ClosestPointsOnTwoSegments(
	P1 : Vector3,
	Q1 : Vector3,
	P2 : Vector3,
	Q2 : Vector3
) : (Vector3, Vector3, number, number)
	local D1 : Vector3 = Q1 - P1  -- Direction of segment 1
	local D2 : Vector3 = Q2 - P2  -- Direction of segment 2
	local R : Vector3 = P1 - P2

	local A : number = D1:Dot(D1)  -- Squared length of segment 1
	local E : number = D2:Dot(D2)  -- Squared length of segment 2
	local F : number = D2:Dot(R)

	local S : number
	local T : number

	-- Check if either or both segments degenerate into points
	if A <= EPSILON and E <= EPSILON then
		-- Both segments degenerate into points
		return P1, P2, 0, 0
	end

	if A <= EPSILON then
		-- First segment degenerates into a point
		S = 0
		T = math.clamp(F / E, 0, 1)
	elseif E <= EPSILON then
		-- Second segment degenerates into a point
		T = 0
		S = math.clamp(-D1:Dot(R) / A, 0, 1)
	else
		-- General nondegenerate case
		local B : number = D1:Dot(D2)
		local C : number = D1:Dot(R)
		local Denominator : number = A * E - B * B

		-- If segments are not parallel, compute closest point on L1 to L2 and clamp
		if math.abs(Denominator) > EPSILON then
			S = math.clamp((B * F - C * E) / Denominator, 0, 1)
		else
			-- Segments are parallel, pick arbitrary S (0)
			S = 0
		end

		-- Compute point on L2 closest to S1(S) using T = (P1 + D1*S - P2) · D2 / (D2 · D2) = (B*S + F) / E
		T = (B * S + F) / E

		-- If T is outside [0, 1], clamp and recompute S
		if T < 0 then
			T = 0
			S = math.clamp(-C / A, 0, 1)
		elseif T > 1 then
			T = 1
			S = math.clamp((B - C) / A, 0, 1)
		end
	end

	local ClosestPoint1 : Vector3 = P1 + D1 * S
	local ClosestPoint2 : Vector3 = P2 + D2 * T

	return ClosestPoint1, ClosestPoint2, S, T
end

--[[
	Compute the squared distance between two line segments.

	Parameters:
	- P1: Start of segment 1
	- Q1: End of segment 1
	- P2: Start of segment 2
	- Q2: End of segment 2

	Returns:
	- DistanceSquared: Squared distance between the segments
]]
function GeometryUtilities.SegmentToSegmentDistanceSquared(
	P1 : Vector3,
	Q1 : Vector3,
	P2 : Vector3,
	Q2 : Vector3
) : number
	local ClosestPoint1 : Vector3, ClosestPoint2 : Vector3 = GeometryUtilities.ClosestPointsOnTwoSegments(P1, Q1, P2, Q2)
	local Difference : Vector3 = ClosestPoint1 - ClosestPoint2
	return Difference:Dot(Difference)
end

--[[
	Find the closest point on a disk (circular cap) to a point.

	Parameters:
	- DiskCenter: Center of the disk
	- DiskNormal: Normal vector of the disk (unit vector)
	- DiskRadius: Radius of the disk
	- Point: The point to find closest point to

	Returns:
	- ClosestPoint: The closest point on the disk
]]
function GeometryUtilities.ClosestPointOnDiskToPoint(
	DiskCenter : Vector3,
	DiskNormal : Vector3,
	DiskRadius : number,
	Point : Vector3
) : Vector3
	-- Project point onto disk plane
	local ToPoint : Vector3 = Point - DiskCenter
	local DistanceAlongNormal : number = ToPoint:Dot(DiskNormal)
	local ProjectedPoint : Vector3 = Point - DiskNormal * DistanceAlongNormal

	-- Get vector from disk center to projected point (in disk plane)
	local InPlane : Vector3 = ProjectedPoint - DiskCenter
	local InPlaneDistanceSquared : number = InPlane:Dot(InPlane)

	-- If projected point is within disk, closest point is on the disk surface (projected point)
	-- Otherwise, closest point is on the disk edge
	if InPlaneDistanceSquared <= DiskRadius * DiskRadius then
		return ProjectedPoint
	else
		-- Clamp to disk edge
		local InPlaneDistance : number = math.sqrt(InPlaneDistanceSquared)
		return DiskCenter + InPlane * (DiskRadius / InPlaneDistance)
	end
end

--[[
	Find the closest point on a cylinder surface (excluding caps) to a point.

	Parameters:
	- CylinderA: Bottom cap center
	- CylinderB: Top cap center
	- Radius: Cylinder radius
	- Point: The point to find closest point to

	Returns:
	- ClosestPoint: The closest point on the cylinder surface
	- IsOnCap: Whether the closest point is on a cap (true) or side (false)
	- CapIndex: 0 = side, 1 = bottom cap, 2 = top cap
]]
function GeometryUtilities.ClosestPointOnCylinderToPoint(
	CylinderA : Vector3,
	CylinderB : Vector3,
	Radius : number,
	Point : Vector3
) : (Vector3, boolean, number)
	local Axis : Vector3 = CylinderB - CylinderA
	local AxisLengthSquared : number = Axis:Dot(Axis)

	-- Degenerate cylinder (disk)
	if AxisLengthSquared < EPSILON then
		local AxisNormal : Vector3 = Vector3.yAxis
		local ClosestOnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CylinderA, AxisNormal, Radius, Point)
		return ClosestOnDisk, true, 1
	end

	local AxisLength : number = math.sqrt(AxisLengthSquared)
	local AxisDirection : Vector3 = Axis / AxisLength

	-- Project point onto axis line
	local ToPoint : Vector3 = Point - CylinderA
	local T : number = ToPoint:Dot(AxisDirection)

	-- Check if point projects onto caps or side
	if T <= 0 then
		-- Closest to bottom cap
		local ClosestOnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CylinderA, -AxisDirection, Radius, Point)
		return ClosestOnDisk, true, 1
	elseif T >= AxisLength then
		-- Closest to top cap
		local ClosestOnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CylinderB, AxisDirection, Radius, Point)
		return ClosestOnDisk, true, 2
	else
		-- Closest to side surface
		local PointOnAxis : Vector3 = CylinderA + AxisDirection * T
		local Radial : Vector3 = Point - PointOnAxis
		local RadialDistanceSquared : number = Radial:Dot(Radial)

		if RadialDistanceSquared < EPSILON then
			-- Point is on axis, pick arbitrary direction
			local Perpendicular : Vector3 = AxisDirection:Cross(Vector3.xAxis)
			if Perpendicular:Dot(Perpendicular) < EPSILON then
				Perpendicular = AxisDirection:Cross(Vector3.zAxis)
			end
			Perpendicular = Perpendicular.Unit
			return PointOnAxis + Perpendicular * Radius, false, 0
		else
			local RadialDistance : number = math.sqrt(RadialDistanceSquared)
			return PointOnAxis + Radial * (Radius / RadialDistance), false, 0
		end
	end
end

--[[
	Find the closest points between a line segment and a cylinder.

	Parameters:
	- SegmentA: Start of the line segment
	- SegmentB: End of the line segment
	- CylinderA: Bottom cap center
	- CylinderB: Top cap center
	- CylinderRadius: Cylinder radius

	Returns:
	- ClosestOnSegment: Closest point on the segment
	- ClosestOnCylinder: Closest point on the cylinder
	- DistanceSquared: Squared distance between the closest points
]]
function GeometryUtilities.ClosestPointsSegmentToCylinder(
	SegmentA : Vector3,
	SegmentB : Vector3,
	CylinderA : Vector3,
	CylinderB : Vector3,
	CylinderRadius : number
) : (Vector3, Vector3, number)
	-- First find closest points between the two line segments (segment and cylinder axis)
	local ClosestOnSeg : Vector3, ClosestOnAxis : Vector3, S : number, T : number =
		GeometryUtilities.ClosestPointsOnTwoSegments(SegmentA, SegmentB, CylinderA, CylinderB)

	local Axis : Vector3 = CylinderB - CylinderA
	local AxisLengthSquared : number = Axis:Dot(Axis)
	local AxisLength : number = math.sqrt(math.max(AxisLengthSquared, EPSILON))
	local AxisDirection : Vector3 = Axis / AxisLength

	-- Radial vector from axis to closest point on segment
	local Radial : Vector3 = ClosestOnSeg - ClosestOnAxis
	local RadialDistanceSquared : number = Radial:Dot(Radial)
	local RadialDistance : number = math.sqrt(RadialDistanceSquared)

	-- Check if we're within the cylinder's height range
	local OnSide : boolean = T > 0 and T < 1

	if OnSide then
		-- Closest point is on the side of the cylinder
		if RadialDistance < EPSILON then
			-- Segment passes through axis, pick arbitrary perpendicular
			local Perpendicular : Vector3 = AxisDirection:Cross(Vector3.xAxis)
			if Perpendicular:Dot(Perpendicular) < EPSILON then
				Perpendicular = AxisDirection:Cross(Vector3.zAxis)
			end
			Perpendicular = Perpendicular.Unit
			local ClosestOnCylinder : Vector3 = ClosestOnAxis + Perpendicular * CylinderRadius
			local Diff : Vector3 = ClosestOnSeg - ClosestOnCylinder
			return ClosestOnSeg, ClosestOnCylinder, Diff:Dot(Diff)
		else
			local ClosestOnCylinder : Vector3 = ClosestOnAxis + Radial * (CylinderRadius / RadialDistance)
			local Diff : Vector3 = ClosestOnSeg - ClosestOnCylinder
			return ClosestOnSeg, ClosestOnCylinder, Diff:Dot(Diff)
		end
	else
		-- Need to check caps
		local CapCenter : Vector3 = if T <= 0 then CylinderA else CylinderB
		local CapNormal : Vector3 = if T <= 0 then -AxisDirection else AxisDirection

		-- Find closest point on segment to the cap disk
		-- This requires iterative refinement for accuracy
		local BestDistSq : number = math.huge
		local BestOnSeg : Vector3 = ClosestOnSeg
		local BestOnCyl : Vector3 = CapCenter

		-- Check segment endpoints against cap
		for _, SegPoint in { SegmentA, SegmentB, ClosestOnSeg } do
			local OnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CapCenter, CapNormal, CylinderRadius, SegPoint)
			local Diff : Vector3 = SegPoint - OnDisk
			local DistSq : number = Diff:Dot(Diff)
			if DistSq < BestDistSq then
				BestDistSq = DistSq
				BestOnSeg = SegPoint
				BestOnCyl = OnDisk
			end
		end

		-- Check cap center against segment
		local OnSegFromCap : Vector3 = GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, CapCenter)
		local OnDiskFromSeg : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CapCenter, CapNormal, CylinderRadius, OnSegFromCap)
		local DiffFromCap : Vector3 = OnSegFromCap - OnDiskFromSeg
		local DistSqFromCap : number = DiffFromCap:Dot(DiffFromCap)
		if DistSqFromCap < BestDistSq then
			BestDistSq = DistSqFromCap
			BestOnSeg = OnSegFromCap
			BestOnCyl = OnDiskFromSeg
		end

		-- Also check against cylinder side near the cap
		if RadialDistance > EPSILON then
			local SidePoint : Vector3 = CapCenter + Radial * (CylinderRadius / RadialDistance)
			local OnSegFromSide : Vector3 = GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, SidePoint)
			local DiffFromSide : Vector3 = OnSegFromSide - SidePoint
			local DistSqFromSide : number = DiffFromSide:Dot(DiffFromSide)
			if DistSqFromSide < BestDistSq then
				BestDistSq = DistSqFromSide
				BestOnSeg = OnSegFromSide
				BestOnCyl = SidePoint
			end
		end

		return BestOnSeg, BestOnCyl, BestDistSq
	end
end

return GeometryUtilities
