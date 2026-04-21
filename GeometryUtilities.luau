--!strict
--!optimize 2
--!native

local sqrt : (number) -> number = math.sqrt
local abs : (number) -> number = math.abs
local clamp : (number, number, number) -> number = math.clamp
local max : (...number) -> number = math.max
local floor : (number) -> number = math.floor

local dot : (vector, vector) -> number = vector.dot
local cross : (vector, vector) -> vector = vector.cross
local magnitude : (vector) -> number = vector.magnitude
local create : (number, number, number) -> vector = vector.create

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis
local Vector3_yAxis : Vector3 = Vector3.yAxis
local Vector3_zAxis : Vector3 = Vector3.zAxis

local EPSILON : number = 1e-8

local GeometryUtilities = {}

local function ToNativeVector(V : Vector3) : vector
	return create(V.X, V.Y, V.Z)
end

local function ToVector3(V : vector) : Vector3
	return Vector3_new(V.x, V.y, V.z)
end

function GeometryUtilities.ClosestPointOnSegmentToPoint(
	SegmentA : Vector3,
	SegmentB : Vector3,
	Point : Vector3
) : (Vector3, number)
	local SegmentDirection : vector = ToNativeVector(SegmentB - SegmentA)
	local SegmentLengthSquared : number = dot(SegmentDirection, SegmentDirection)

	if SegmentLengthSquared < EPSILON then
		return SegmentA, 0
	end

	local ToPoint : vector = ToNativeVector(Point - SegmentA)
	local T : number = clamp(dot(ToPoint, SegmentDirection) / SegmentLengthSquared, 0, 1)

	local ClosestPoint : Vector3 = SegmentA + T * ToVector3(SegmentDirection)
	return ClosestPoint, T
end

function GeometryUtilities.PointToSegmentDistanceSquared(
	SegmentA : Vector3,
	SegmentB : Vector3,
	Point : Vector3
) : number
	local ClosestPoint : Vector3 = GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, Point)
	local Difference : vector = ToNativeVector(Point - ClosestPoint)
	return dot(Difference, Difference)
end

function GeometryUtilities.ClosestPointsOnTwoSegments(
	P1 : Vector3,
	Q1 : Vector3,
	P2 : Vector3,
	Q2 : Vector3
) : (Vector3, Vector3, number, number)
	local D1 : vector = ToNativeVector(Q1 - P1)
	local D2 : vector = ToNativeVector(Q2 - P2)
	local R : vector = ToNativeVector(P1 - P2)

	local A : number = dot(D1, D1)
	local E : number = dot(D2, D2)
	local F : number = dot(D2, R)

	local S : number
	local T : number

	if A <= EPSILON and E <= EPSILON then
		return P1, P2, 0, 0
	end

	if A <= EPSILON then
		S = 0
		T = clamp(F / E, 0, 1)
	elseif E <= EPSILON then
		T = 0
		S = clamp(-dot(D1, R) / A, 0, 1)
	else
		local B : number = dot(D1, D2)
		local C : number = dot(D1, R)
		local Denominator : number = A * E - B * B

		if abs(Denominator) > EPSILON then
			S = clamp((B * F - C * E) / Denominator, 0, 1)
		else
			S = 0
		end

		T = (B * S + F) / E

		if T < 0 then
			T = 0
			S = clamp(-C / A, 0, 1)
		elseif T > 1 then
			T = 1
			S = clamp((B - C) / A, 0, 1)
		end
	end

	local ClosestPoint1 : Vector3 = P1 + ToVector3(D1) * S
	local ClosestPoint2 : Vector3 = P2 + ToVector3(D2) * T

	return ClosestPoint1, ClosestPoint2, S, T
end

function GeometryUtilities.SegmentToSegmentDistanceSquared(
	P1 : Vector3,
	Q1 : Vector3,
	P2 : Vector3,
	Q2 : Vector3
) : number
	local ClosestPoint1 : Vector3, ClosestPoint2 : Vector3 = GeometryUtilities.ClosestPointsOnTwoSegments(P1, Q1, P2, Q2)
	local Difference : vector = ToNativeVector(ClosestPoint1 - ClosestPoint2)
	return dot(Difference, Difference)
end

function GeometryUtilities.ClosestPointOnDiskToPoint(
	DiskCenter : Vector3,
	DiskNormal : Vector3,
	DiskRadius : number,
	Point : Vector3
) : Vector3
	local ToPoint : vector = ToNativeVector(Point - DiskCenter)
	local NormalNative : vector = ToNativeVector(DiskNormal)
	local DistanceAlongNormal : number = dot(ToPoint, NormalNative)
	local ProjectedPoint : Vector3 = Point - DiskNormal * DistanceAlongNormal

	local InPlane : vector = ToNativeVector(ProjectedPoint - DiskCenter)
	local InPlaneDistanceSquared : number = dot(InPlane, InPlane)

	if InPlaneDistanceSquared <= DiskRadius * DiskRadius then
		return ProjectedPoint
	else
		local InPlaneDistance : number = sqrt(InPlaneDistanceSquared)
		return DiskCenter + ToVector3(InPlane) * (DiskRadius / InPlaneDistance)
	end
end

function GeometryUtilities.ClosestPointOnCylinderToPoint(
	CylinderA : Vector3,
	CylinderB : Vector3,
	Radius : number,
	Point : Vector3
) : (Vector3, boolean, number)
	local Axis : vector = ToNativeVector(CylinderB - CylinderA)
	local AxisLengthSquared : number = dot(Axis, Axis)

	if AxisLengthSquared < EPSILON then
		local AxisNormal : Vector3 = Vector3_yAxis
		local ClosestOnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CylinderA, AxisNormal, Radius, Point)
		return ClosestOnDisk, true, 1
	end

	local AxisLength : number = sqrt(AxisLengthSquared)
	local AxisDirection : vector = Axis / AxisLength
	local AxisDirectionV3 : Vector3 = ToVector3(AxisDirection)

	local ToPoint : vector = ToNativeVector(Point - CylinderA)
	local T : number = dot(ToPoint, AxisDirection)

	if T <= 0 then
		local ClosestOnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CylinderA, -AxisDirectionV3, Radius, Point)
		return ClosestOnDisk, true, 1
	elseif T >= AxisLength then
		local ClosestOnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CylinderB, AxisDirectionV3, Radius, Point)
		return ClosestOnDisk, true, 2
	else
		local PointOnAxis : Vector3 = CylinderA + AxisDirectionV3 * T
		local Radial : vector = ToNativeVector(Point - PointOnAxis)
		local RadialDistanceSquared : number = dot(Radial, Radial)

		if RadialDistanceSquared < EPSILON then
			local Perpendicular : vector = cross(AxisDirection, ToNativeVector(Vector3_xAxis))
			if dot(Perpendicular, Perpendicular) < EPSILON then
				Perpendicular = cross(AxisDirection, ToNativeVector(Vector3_zAxis))
			end
			local PerpMag : number = magnitude(Perpendicular)
			Perpendicular = Perpendicular / PerpMag
			return PointOnAxis + ToVector3(Perpendicular) * Radius, false, 0
		else
			local RadialDistance : number = sqrt(RadialDistanceSquared)
			return PointOnAxis + ToVector3(Radial) * (Radius / RadialDistance), false, 0
		end
	end
end

function GeometryUtilities.ClosestPointsSegmentToCylinder(
	SegmentA : Vector3,
	SegmentB : Vector3,
	CylinderA : Vector3,
	CylinderB : Vector3,
	CylinderRadius : number
) : (Vector3, Vector3, number)
	local ClosestOnSeg : Vector3, ClosestOnAxis : Vector3, S : number, T : number =
		GeometryUtilities.ClosestPointsOnTwoSegments(SegmentA, SegmentB, CylinderA, CylinderB)

	local Axis : vector = ToNativeVector(CylinderB - CylinderA)
	local AxisLengthSquared : number = dot(Axis, Axis)
	local AxisLength : number = sqrt(max(AxisLengthSquared, EPSILON))
	local AxisDirection : vector = Axis / AxisLength
	local AxisDirectionV3 : Vector3 = ToVector3(AxisDirection)

	local Radial : vector = ToNativeVector(ClosestOnSeg - ClosestOnAxis)
	local RadialDistanceSquared : number = dot(Radial, Radial)
	local RadialDistance : number = sqrt(RadialDistanceSquared)

	local OnSide : boolean = T > 0 and T < 1

	if OnSide then
		if RadialDistance < EPSILON then
			local Perpendicular : vector = cross(AxisDirection, ToNativeVector(Vector3_xAxis))
			if dot(Perpendicular, Perpendicular) < EPSILON then
				Perpendicular = cross(AxisDirection, ToNativeVector(Vector3_zAxis))
			end
			local PerpMag : number = magnitude(Perpendicular)
			Perpendicular = Perpendicular / PerpMag
			local ClosestOnCylinder : Vector3 = ClosestOnAxis + ToVector3(Perpendicular) * CylinderRadius
			local Diff : vector = ToNativeVector(ClosestOnSeg - ClosestOnCylinder)
			return ClosestOnSeg, ClosestOnCylinder, dot(Diff, Diff)
		else
			local ClosestOnCylinder : Vector3 = ClosestOnAxis + ToVector3(Radial) * (CylinderRadius / RadialDistance)
			local Diff : vector = ToNativeVector(ClosestOnSeg - ClosestOnCylinder)
			return ClosestOnSeg, ClosestOnCylinder, dot(Diff, Diff)
		end
	else
		local CapCenter : Vector3 = if T <= 0 then CylinderA else CylinderB
		local CapNormal : Vector3 = if T <= 0 then -AxisDirectionV3 else AxisDirectionV3

		local BestDistSq : number = math.huge
		local BestOnSeg : Vector3 = ClosestOnSeg
		local BestOnCyl : Vector3 = CapCenter

		do
			local SegPoint : Vector3 = SegmentA
			local OnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CapCenter, CapNormal, CylinderRadius, SegPoint)
			local Diff : vector = ToNativeVector(SegPoint - OnDisk)
			local DistSq : number = dot(Diff, Diff)
			if DistSq < BestDistSq then
				BestDistSq = DistSq
				BestOnSeg = SegPoint
				BestOnCyl = OnDisk
			end
		end

		do
			local SegPoint : Vector3 = SegmentB
			local OnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CapCenter, CapNormal, CylinderRadius, SegPoint)
			local Diff : vector = ToNativeVector(SegPoint - OnDisk)
			local DistSq : number = dot(Diff, Diff)
			if DistSq < BestDistSq then
				BestDistSq = DistSq
				BestOnSeg = SegPoint
				BestOnCyl = OnDisk
			end
		end

		do
			local SegPoint : Vector3 = ClosestOnSeg
			local OnDisk : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CapCenter, CapNormal, CylinderRadius, SegPoint)
			local Diff : vector = ToNativeVector(SegPoint - OnDisk)
			local DistSq : number = dot(Diff, Diff)
			if DistSq < BestDistSq then
				BestDistSq = DistSq
				BestOnSeg = SegPoint
				BestOnCyl = OnDisk
			end
		end

		local OnSegFromCap : Vector3 = GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, CapCenter)
		local OnDiskFromSeg : Vector3 = GeometryUtilities.ClosestPointOnDiskToPoint(CapCenter, CapNormal, CylinderRadius, OnSegFromCap)
		local DiffFromCap : vector = ToNativeVector(OnSegFromCap - OnDiskFromSeg)
		local DistSqFromCap : number = dot(DiffFromCap, DiffFromCap)
		if DistSqFromCap < BestDistSq then
			BestDistSq = DistSqFromCap
			BestOnSeg = OnSegFromCap
			BestOnCyl = OnDiskFromSeg
		end

		if RadialDistance > EPSILON then
			local SidePoint : Vector3 = CapCenter + ToVector3(Radial) * (CylinderRadius / RadialDistance)
			local OnSegFromSide : Vector3 = GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, SidePoint)
			local DiffFromSide : vector = ToNativeVector(OnSegFromSide - SidePoint)
			local DistSqFromSide : number = dot(DiffFromSide, DiffFromSide)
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
