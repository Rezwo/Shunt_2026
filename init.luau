--!strict
--!optimize 2
--!native

local SeparatingAxisTheorem = require(script.SeparatingAxisTheorem)
local Box = require(script.Box)
local Capsule = require(script.Capsule)
local Cylinder = require(script.Cylinder)
local Sphere = require(script.Sphere)
local GeometryUtilities = require(script.GeometryUtilities)
local SpatialHashGrid = require(script.SpatialHashGrid)
local BoundingVolumeHierarchy = require(script.BoundingVolumeHierarchy)
local ShapeModule = require(script.Shape)
local TypeGuards = require(script.TypeGuards)
local CollisionResult = require(script.CollisionResult)
local PriorityQueue = require(script.PriorityQueue)
local SweepAndPrune = require(script.SweepAndPrune)
local GJK = require(script.GJK)
local Debug = require(script.Debug)

local sqrt : (number) -> number = math.sqrt
local abs : (number) -> number = math.abs
local clamp : (number, number, number) -> number = math.clamp
local min : (...number) -> number = math.min
local max : (...number) -> number = math.max
local huge : number = math.huge
local cos : (number) -> number = math.cos
local sin : (number) -> number = math.sin
local pi : number = math.pi

local table_create = table.create
local table_insert : <T>(t: {T}, v: T) -> () = table.insert

local vector_dot : (vector, vector) -> number = vector.dot
local vector_cross : (vector, vector) -> vector = vector.cross
local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create
local vector_min : (vector, vector) -> vector = vector.min
local vector_max : (vector, vector) -> vector = vector.max

local PointToObjectSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToObjectSpace :: any)
local VectorToObjectSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.VectorToObjectSpace :: any)

local Vector3_zero : Vector3 = Vector3.zero
local Vector3_xAxis : Vector3 = Vector3.xAxis
local Vector3_yAxis : Vector3 = Vector3.yAxis
local Vector3_zAxis : Vector3 = Vector3.zAxis
local Vector3_new : (number, number, number) -> Vector3 = Vector3.new

local function ToNativeVector(V : Vector3) : vector
	return vector_create(V.X, V.Y, V.Z)
end

local function DistanceSquaredBetweenPoints(PointA : Vector3, PointB : Vector3) : number
	local Difference : vector = ToNativeVector(PointA - PointB)
	return vector_dot(Difference, Difference)
end

export type Box = Box.Box
export type Axis = Box.Axis
export type ReadonlyBox = Box.ReadonlyBox
export type Capsule = Capsule.Capsule
export type ReadonlyCapsule = Capsule.ReadonlyCapsule
export type Cylinder = Cylinder.Cylinder
export type ReadonlyCylinder = Cylinder.ReadonlyCylinder
export type Sphere = Sphere.Sphere
export type SphereData = Sphere.SphereData
export type ReadonlySphere = Sphere.ReadonlySphere
export type SpatialHashGrid<DataType> = SpatialHashGrid.SpatialHashGrid<DataType>
export type BoundingVolumeHierarchy<DataType> = BoundingVolumeHierarchy.BoundingVolumeHierarchy<DataType>
export type Primitive<DataType> = BoundingVolumeHierarchy.Primitive<DataType>
export type AxisAlignedBoundingBox = BoundingVolumeHierarchy.AxisAlignedBoundingBox
export type RaycastHit<DataType> = BoundingVolumeHierarchy.RaycastHit<DataType>
export type BoundingVolumeHierarchyStatistics = BoundingVolumeHierarchy.BoundingVolumeHierarchyStatistics
export type Shape = ShapeModule.Shape
export type ShapeKind = ShapeModule.ShapeKind
export type BoxShape = ShapeModule.BoxShape
export type CapsuleShape = ShapeModule.CapsuleShape
export type CylinderShape = ShapeModule.CylinderShape
export type SphereShape = ShapeModule.SphereShape
export type CollisionResult = CollisionResult.CollisionResult
export type ShapeRaycastResult = CollisionResult.ShapeRaycastResult
export type PriorityQueue<T> = PriorityQueue.PriorityQueue<T>
export type SweepAndPrune<DataType> = SweepAndPrune.SweepAndPrune<DataType>
export type GJKSupportFunction = GJK.SupportFunction
export type GJKResult = GJK.GJKResult
export type GJKEPAResult = GJK.EPAResult

local Collision = {}

Collision.Box = Box
Collision.Capsule = Capsule
Collision.Cylinder = Cylinder
Collision.Sphere = Sphere
Collision.GeometryUtilities = GeometryUtilities
Collision.SpatialHashGrid = SpatialHashGrid
Collision.SeparatingAxisTheorem = SeparatingAxisTheorem
Collision.BoundingVolumeHierarchy = BoundingVolumeHierarchy
Collision.Shape = ShapeModule
Collision.TypeGuards = TypeGuards
Collision.CollisionResult = CollisionResult
Collision.PriorityQueue = PriorityQueue
Collision.SweepAndPrune = SweepAndPrune
Collision.GJK = GJK
Collision.Debug = Debug

function Collision.TestBoxAgainstBox(BoxA : Box, BoxB : Box) : boolean
	-- Reject obvious misses before running the exact OBB test.
	local Offset : vector = BoxA.PositionVec - BoxB.PositionVec
	local CombinedRadius : number = BoxA.BoundingRadius + BoxB.BoundingRadius
	if vector_dot(Offset, Offset) > CombinedRadius * CombinedRadius then
		return false
	end

	-- The AABB pass keeps most non-overlaps out of the exact SAT path.
	local AMin : Vector3 = BoxA.AABBMin
	local AMax : Vector3 = BoxA.AABBMax
	local BMin : Vector3 = BoxB.AABBMin
	local BMax : Vector3 = BoxB.AABBMax

	if AMax.X < BMin.X or AMin.X > BMax.X
		or AMax.Y < BMin.Y or AMin.Y > BMax.Y
		or AMax.Z < BMin.Z or AMin.Z > BMax.Z
	then
		return false
	end

	-- Run the exact OBB overlap test only when both broad-phase checks pass.
	local HalfSizeA : Vector3 = BoxA.HalfSize
	local HalfSizeB : Vector3 = BoxB.HalfSize

	return SeparatingAxisTheorem.TestBoxBoxFast(
		BoxA.XAxis, BoxA.YAxis, BoxA.ZAxis,
		HalfSizeA.X, HalfSizeA.Y, HalfSizeA.Z,
		BoxB.XAxis, BoxB.YAxis, BoxB.ZAxis,
		HalfSizeB.X, HalfSizeB.Y, HalfSizeB.Z,
		Offset.x, Offset.y, Offset.z
	)
end

function Collision.TestPointInsideBox(Point : Vector3, TargetBox : Box) : boolean
	local LocalPoint : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, Point)
	local HalfSize : Vector3 = TargetBox.Size * 0.5

	return abs(LocalPoint.X) <= HalfSize.X
		and abs(LocalPoint.Y) <= HalfSize.Y
		and abs(LocalPoint.Z) <= HalfSize.Z
end

function Collision.TestSphereAgainstBox(Center : Vector3, Radius : number, TargetBox : Box) : boolean
	local LocalPoint : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, Center)
	local HalfSize : Vector3 = TargetBox.Size * 0.5

	local ClosestX : number = clamp(LocalPoint.X, -HalfSize.X, HalfSize.X)
	local ClosestY : number = clamp(LocalPoint.Y, -HalfSize.Y, HalfSize.Y)
	local ClosestZ : number = clamp(LocalPoint.Z, -HalfSize.Z, HalfSize.Z)

	local DX : number = LocalPoint.X - ClosestX
	local DY : number = LocalPoint.Y - ClosestY
	local DZ : number = LocalPoint.Z - ClosestZ
	local DistanceSquared : number = DX * DX + DY * DY + DZ * DZ

	return DistanceSquared <= Radius * Radius
end

function Collision.RaycastAgainstBox(Origin : Vector3, Direction : Vector3, TargetBox : Box) : number?
	local LocalOrigin : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, Origin)
	local LocalDirection : Vector3 = VectorToObjectSpace(TargetBox.CoordinateFrame, Direction)
	local HalfSize : Vector3 = TargetBox.Size * 0.5

	local TMinimum : number = -huge
	local TMaximum : number = huge

	local Epsilon : number = 1e-8

	if abs(LocalDirection.X) < Epsilon then
		if LocalOrigin.X < -HalfSize.X or LocalOrigin.X > HalfSize.X then
			return nil
		end
	else
		local T1 : number = (-HalfSize.X - LocalOrigin.X) / LocalDirection.X
		local T2 : number = (HalfSize.X - LocalOrigin.X) / LocalDirection.X
		if T1 > T2 then T1, T2 = T2, T1 end
		TMinimum = max(TMinimum, T1)
		TMaximum = min(TMaximum, T2)
		if TMinimum > TMaximum then return nil end
	end

	if abs(LocalDirection.Y) < Epsilon then
		if LocalOrigin.Y < -HalfSize.Y or LocalOrigin.Y > HalfSize.Y then
			return nil
		end
	else
		local T1 : number = (-HalfSize.Y - LocalOrigin.Y) / LocalDirection.Y
		local T2 : number = (HalfSize.Y - LocalOrigin.Y) / LocalDirection.Y
		if T1 > T2 then T1, T2 = T2, T1 end
		TMinimum = max(TMinimum, T1)
		TMaximum = min(TMaximum, T2)
		if TMinimum > TMaximum then return nil end
	end

	if abs(LocalDirection.Z) < Epsilon then
		if LocalOrigin.Z < -HalfSize.Z or LocalOrigin.Z > HalfSize.Z then
			return nil
		end
	else
		local T1 : number = (-HalfSize.Z - LocalOrigin.Z) / LocalDirection.Z
		local T2 : number = (HalfSize.Z - LocalOrigin.Z) / LocalDirection.Z
		if T1 > T2 then T1, T2 = T2, T1 end
		TMinimum = max(TMinimum, T1)
		TMaximum = min(TMaximum, T2)
		if TMinimum > TMaximum then return nil end
	end

	if TMinimum < 0 then
		return if TMaximum < 0 then nil else TMaximum
	end

	return TMinimum
end

function Collision.TestCapsuleAgainstCapsule(CapsuleA : Capsule, CapsuleB : Capsule) : boolean
	local CombinedBoundingRadius : number = CapsuleA.BoundingRadius + CapsuleB.BoundingRadius
	if DistanceSquaredBetweenPoints(CapsuleA.Position, CapsuleB.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	local DistanceSquared : number = GeometryUtilities.SegmentToSegmentDistanceSquared(
		CapsuleA.PointA,
		CapsuleA.PointB,
		CapsuleB.PointA,
		CapsuleB.PointB
	)

	local CombinedRadius : number = CapsuleA.Radius + CapsuleB.Radius
	return DistanceSquared <= CombinedRadius * CombinedRadius
end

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

	local Difference : vector = ToNativeVector(ClosestPointA - ClosestPointB)
	local DistanceSquared : number = vector_dot(Difference, Difference)
	local CombinedRadius : number = CapsuleA.Radius + CapsuleB.Radius

	if DistanceSquared > CombinedRadius * CombinedRadius then
		return false, 0, nil, ClosestPointA, ClosestPointB
	end

	local Distance : number = sqrt(DistanceSquared)
	local PenetrationDepth : number = CombinedRadius - Distance

	local SeparationAxis : Vector3
	if Distance > 1e-8 then
		SeparationAxis = Vector3_new(Difference.x / Distance, Difference.y / Distance, Difference.z / Distance)
	else
		SeparationAxis = Vector3_yAxis
	end

	return true, PenetrationDepth, SeparationAxis, ClosestPointA, ClosestPointB
end

function Collision.TestCapsuleAgainstSphere(TargetCapsule : Capsule, SphereCenter : Vector3, SphereRadius : number) : boolean
	local DistanceSquared : number = GeometryUtilities.PointToSegmentDistanceSquared(
		TargetCapsule.PointA,
		TargetCapsule.PointB,
		SphereCenter
	)

	local CombinedRadius : number = TargetCapsule.Radius + SphereRadius
	return DistanceSquared <= CombinedRadius * CombinedRadius
end

function Collision.TestCapsuleAgainstBox(TargetCapsule : Capsule, TargetBox : Box) : boolean
	local CombinedBoundingRadius : number = TargetCapsule.BoundingRadius + TargetBox.BoundingRadius
	if DistanceSquaredBetweenPoints(TargetCapsule.Position, TargetBox.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	local LocalPointA : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, TargetCapsule.PointA)
	local LocalPointB : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, TargetCapsule.PointB)
	local HalfSize : Vector3 = TargetBox.Size * 0.5

	local SegDirX : number = LocalPointB.X - LocalPointA.X
	local SegDirY : number = LocalPointB.Y - LocalPointA.Y
	local SegDirZ : number = LocalPointB.Z - LocalPointA.Z
	local SegLenSq : number = SegDirX * SegDirX + SegDirY * SegDirY + SegDirZ * SegDirZ

	local SegPX : number = LocalPointA.X
	local SegPY : number = LocalPointA.Y
	local SegPZ : number = LocalPointA.Z

	if SegLenSq >= 1e-10 then
		local T : number = -(LocalPointA.X * SegDirX + LocalPointA.Y * SegDirY + LocalPointA.Z * SegDirZ) / SegLenSq
		if T < 0 then T = 0 elseif T > 1 then T = 1 end
		SegPX = LocalPointA.X + SegDirX * T
		SegPY = LocalPointA.Y + SegDirY * T
		SegPZ = LocalPointA.Z + SegDirZ * T
	end

	local BoxPX : number = clamp(SegPX, -HalfSize.X, HalfSize.X)
	local BoxPY : number = clamp(SegPY, -HalfSize.Y, HalfSize.Y)
	local BoxPZ : number = clamp(SegPZ, -HalfSize.Z, HalfSize.Z)

	if SegLenSq >= 1e-10 then
		local DX : number = BoxPX - LocalPointA.X
		local DY : number = BoxPY - LocalPointA.Y
		local DZ : number = BoxPZ - LocalPointA.Z
		local T : number = (DX * SegDirX + DY * SegDirY + DZ * SegDirZ) / SegLenSq
		if T < 0 then T = 0 elseif T > 1 then T = 1 end
		SegPX = LocalPointA.X + SegDirX * T
		SegPY = LocalPointA.Y + SegDirY * T
		SegPZ = LocalPointA.Z + SegDirZ * T
	end

	BoxPX = clamp(SegPX, -HalfSize.X, HalfSize.X)
	BoxPY = clamp(SegPY, -HalfSize.Y, HalfSize.Y)
	BoxPZ = clamp(SegPZ, -HalfSize.Z, HalfSize.Z)

	local FinalDX : number = SegPX - BoxPX
	local FinalDY : number = SegPY - BoxPY
	local FinalDZ : number = SegPZ - BoxPZ

	return (FinalDX * FinalDX + FinalDY * FinalDY + FinalDZ * FinalDZ) <= TargetCapsule.Radius * TargetCapsule.Radius
end

function Collision.TestCylinderAgainstCylinder(CylinderA : Cylinder, CylinderB : Cylinder) : boolean
	local CombinedBoundingRadius : number = CylinderA.BoundingRadius + CylinderB.BoundingRadius
	if DistanceSquaredBetweenPoints(CylinderA.Position, CylinderB.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	local ClosestOnA : Vector3, ClosestOnB : Vector3, S : number, T : number =
		GeometryUtilities.ClosestPointsOnTwoSegments(
			CylinderA.PointA,
			CylinderA.PointB,
			CylinderB.PointA,
			CylinderB.PointB
		)

	local Difference : vector = ToNativeVector(ClosestOnA - ClosestOnB)
	local AxisDistanceSquared : number = vector_dot(Difference, Difference)
	local CombinedRadius : number = CylinderA.Radius + CylinderB.Radius

	local OnSideA : boolean = S > 0 and S < 1
	local OnSideB : boolean = T > 0 and T < 1

	if OnSideA and OnSideB then
		return AxisDistanceSquared <= CombinedRadius * CombinedRadius
	end

	local CapsA : { Vector3 } = { CylinderA.PointA, CylinderA.PointB }
	local CapsB : { Vector3 } = { CylinderB.PointA, CylinderB.PointB }
	local AxisDirA : vector = ToNativeVector(CylinderA.AxisDirection)
	local AxisDirB : vector = ToNativeVector(CylinderB.AxisDirection)

	for _, CapCenterA in CapsA do
		local ToCapA : vector = ToNativeVector(CapCenterA - CylinderB.PointA)
		local ProjT : number = vector_dot(ToCapA, AxisDirB)

		if ProjT >= 0 and ProjT <= CylinderB.Height then
			local PointOnAxisB : Vector3 = CylinderB.PointA + CylinderB.AxisDirection * ProjT
			local RadialDist : vector = ToNativeVector(CapCenterA - PointOnAxisB)
			local RadialDistSq : number = vector_dot(RadialDist, RadialDist)
			if RadialDistSq <= CombinedRadius * CombinedRadius then
				return true
			end
		end
	end

	for _, CapCenterB in CapsB do
		local ToCapB : vector = ToNativeVector(CapCenterB - CylinderA.PointA)
		local ProjS : number = vector_dot(ToCapB, AxisDirA)

		if ProjS >= 0 and ProjS <= CylinderA.Height then
			local PointOnAxisA : Vector3 = CylinderA.PointA + CylinderA.AxisDirection * ProjS
			local RadialDist : vector = ToNativeVector(CapCenterB - PointOnAxisA)
			local RadialDistSq : number = vector_dot(RadialDist, RadialDist)
			if RadialDistSq <= CombinedRadius * CombinedRadius then
				return true
			end
		end
	end

	for IndexA, CapCenterA in CapsA do
		local CapNormalA : Vector3 = if IndexA == 1 then -CylinderA.AxisDirection else CylinderA.AxisDirection
		local CapNormalAVec : vector = ToNativeVector(CapNormalA)

		for IndexB, CapCenterB in CapsB do
			local CapNormalB : Vector3 = if IndexB == 1 then -CylinderB.AxisDirection else CylinderB.AxisDirection

			local CapToCapDir : vector = ToNativeVector(CapCenterB - CapCenterA)
			local CapDistance : number = vector_magnitude(CapToCapDir)

			if CapDistance > 1e-8 then
				local CapToCapUnit : vector = CapToCapDir / CapDistance
				local FacingA : number = vector_dot(CapNormalAVec, CapToCapUnit)
				local FacingB : number = vector_dot(ToNativeVector(CapNormalB), -CapToCapUnit)

				if FacingA > -0.1 and FacingB > -0.1 then
					local DistAlongNormalA : number = vector_dot(CapToCapDir, CapNormalAVec)
					if abs(DistAlongNormalA) < CylinderA.Radius + CylinderB.Radius then
						local ProjectedCenter : Vector3 = CapCenterB - CapNormalA * DistAlongNormalA
						local RadialOffset : vector = ToNativeVector(ProjectedCenter - CapCenterA)
						local RadialDist : number = vector_magnitude(RadialOffset)
						if RadialDist <= CylinderA.Radius + CylinderB.Radius then
							return true
						end
					end
				end
			else
				return true
			end
		end
	end

	return false
end

function Collision.TestCylinderAgainstCapsule(TargetCylinder : Cylinder, TargetCapsule : Capsule) : boolean
	local CombinedBoundingRadius : number = TargetCylinder.BoundingRadius + TargetCapsule.BoundingRadius
	if DistanceSquaredBetweenPoints(TargetCylinder.Position, TargetCapsule.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	local ClosestOnCapsule : Vector3, ClosestOnCylinder : Vector3, DistanceSquared : number =
		GeometryUtilities.ClosestPointsSegmentToCylinder(
			TargetCapsule.PointA,
			TargetCapsule.PointB,
			TargetCylinder.PointA,
			TargetCylinder.PointB,
			TargetCylinder.Radius
		)

	return DistanceSquared <= TargetCapsule.Radius * TargetCapsule.Radius
end

function Collision.TestCylinderAgainstSphere(TargetCylinder : Cylinder, SphereCenter : Vector3, SphereRadius : number) : boolean
	local ClosestOnCylinder : Vector3, _, _ = GeometryUtilities.ClosestPointOnCylinderToPoint(
		TargetCylinder.PointA,
		TargetCylinder.PointB,
		TargetCylinder.Radius,
		SphereCenter
	)

	local Difference : vector = ToNativeVector(SphereCenter - ClosestOnCylinder)
	local DistanceSquared : number = vector_dot(Difference, Difference)

	return DistanceSquared <= SphereRadius * SphereRadius
end

function Collision.TestCylinderAgainstBox(TargetCylinder : Cylinder, TargetBox : Box) : boolean
	local CombinedBoundingRadius : number = TargetCylinder.BoundingRadius + TargetBox.BoundingRadius
	if DistanceSquaredBetweenPoints(TargetCylinder.Position, TargetBox.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	local LocalPointA : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, TargetCylinder.PointA)
	local LocalPointB : Vector3 = PointToObjectSpace(TargetBox.CoordinateFrame, TargetCylinder.PointB)
	local HalfSize : Vector3 = TargetBox.Size * 0.5
	local Radius : number = TargetCylinder.Radius
	local RadiusSq : number = Radius * Radius

	-- Analytical 2-iteration segment-to-AABB closest point (same as capsule test)
	local SegDirX : number = LocalPointB.X - LocalPointA.X
	local SegDirY : number = LocalPointB.Y - LocalPointA.Y
	local SegDirZ : number = LocalPointB.Z - LocalPointA.Z
	local SegLenSq : number = SegDirX * SegDirX + SegDirY * SegDirY + SegDirZ * SegDirZ

	local SegPX : number = LocalPointA.X
	local SegPY : number = LocalPointA.Y
	local SegPZ : number = LocalPointA.Z

	if SegLenSq >= 1e-10 then
		local T : number = -(LocalPointA.X * SegDirX + LocalPointA.Y * SegDirY + LocalPointA.Z * SegDirZ) / SegLenSq
		if T < 0 then T = 0 elseif T > 1 then T = 1 end
		SegPX = LocalPointA.X + SegDirX * T
		SegPY = LocalPointA.Y + SegDirY * T
		SegPZ = LocalPointA.Z + SegDirZ * T
	end

	local BoxPX : number = clamp(SegPX, -HalfSize.X, HalfSize.X)
	local BoxPY : number = clamp(SegPY, -HalfSize.Y, HalfSize.Y)
	local BoxPZ : number = clamp(SegPZ, -HalfSize.Z, HalfSize.Z)

	if SegLenSq >= 1e-10 then
		local DX : number = BoxPX - LocalPointA.X
		local DY : number = BoxPY - LocalPointA.Y
		local DZ : number = BoxPZ - LocalPointA.Z
		local T : number = (DX * SegDirX + DY * SegDirY + DZ * SegDirZ) / SegLenSq
		if T < 0 then T = 0 elseif T > 1 then T = 1 end
		SegPX = LocalPointA.X + SegDirX * T
		SegPY = LocalPointA.Y + SegDirY * T
		SegPZ = LocalPointA.Z + SegDirZ * T
	end

	BoxPX = clamp(SegPX, -HalfSize.X, HalfSize.X)
	BoxPY = clamp(SegPY, -HalfSize.Y, HalfSize.Y)
	BoxPZ = clamp(SegPZ, -HalfSize.Z, HalfSize.Z)

	local FDX : number = SegPX - BoxPX
	local FDY : number = SegPY - BoxPY
	local FDZ : number = SegPZ - BoxPZ
	if (FDX * FDX + FDY * FDY + FDZ * FDZ) <= RadiusSq then
		return true
	end

	-- Box vertex to cylinder surface check (analytical, no iteration)
	local CylPA : Vector3 = TargetCylinder.PointA
	local CylPB : Vector3 = TargetCylinder.PointB
	for _, Vertex in TargetBox.Vertices do
		local ClosestOnCylinder : Vector3 = GeometryUtilities.ClosestPointOnCylinderToPoint(
			CylPA, CylPB, Radius, Vertex
		)
		local Diff : vector = ToNativeVector(Vertex - ClosestOnCylinder)
		if vector_dot(Diff, Diff) <= RadiusSq then
			return true
		end
	end

	return false
end

function Collision.TestCylinderAgainstCylinderWithPenetration(
	CylinderA : Cylinder,
	CylinderB : Cylinder
) : (boolean, number, Vector3?, Vector3, Vector3)
	local ClosestOnA : Vector3, ClosestOnB : Vector3, S : number, T : number =
		GeometryUtilities.ClosestPointsOnTwoSegments(
			CylinderA.PointA,
			CylinderA.PointB,
			CylinderB.PointA,
			CylinderB.PointB
		)

	local Difference : vector = ToNativeVector(ClosestOnA - ClosestOnB)
	local AxisDistanceSquared : number = vector_dot(Difference, Difference)
	local CombinedRadius : number = CylinderA.Radius + CylinderB.Radius

	local AxisDistance : number = sqrt(AxisDistanceSquared)

	if AxisDistance > CombinedRadius then
		return false, 0, nil, ClosestOnA, ClosestOnB
	end

	local PenetrationDepth : number = CombinedRadius - AxisDistance

	local SeparationAxis : Vector3
	if AxisDistance > 1e-8 then
		SeparationAxis = Vector3_new(Difference.x / AxisDistance, Difference.y / AxisDistance, Difference.z / AxisDistance)
	else
		local AxisA : vector = ToNativeVector(CylinderA.AxisDirection)
		local SepAxisVec : vector = vector_cross(AxisA, ToNativeVector(Vector3_xAxis))
		if vector_magnitude(SepAxisVec) < 0.1 then
			SepAxisVec = vector_cross(AxisA, ToNativeVector(Vector3_zAxis))
		end
		local SepAxisMag : number = vector_magnitude(SepAxisVec)
		SeparationAxis = Vector3_new(SepAxisVec.x / SepAxisMag, SepAxisVec.y / SepAxisMag, SepAxisVec.z / SepAxisMag)
	end

	return true, PenetrationDepth, SeparationAxis, ClosestOnA, ClosestOnB
end

function Collision.RaycastAgainstCapsule(
	Origin : Vector3,
	Direction : Vector3,
	TargetCapsule : Capsule
) : number?
	local SegmentA : Vector3 = TargetCapsule.PointA
	local SegmentB : Vector3 = TargetCapsule.PointB
	local Radius : number = TargetCapsule.Radius

	local SegmentDir : vector = ToNativeVector(SegmentB - SegmentA)
	local SegmentLengthSq : number = vector_dot(SegmentDir, SegmentDir)

	if SegmentLengthSq < 1e-8 then
		local ToSphere : vector = ToNativeVector(Origin - SegmentA)
		local DirVec : vector = ToNativeVector(Direction)
		local A : number = vector_dot(DirVec, DirVec)
		local B : number = 2 * vector_dot(ToSphere, DirVec)
		local C : number = vector_dot(ToSphere, ToSphere) - Radius * Radius

		local Discriminant : number = B * B - 4 * A * C
		if Discriminant < 0 then
			return nil
		end

		local SqrtDisc : number = sqrt(Discriminant)
		local T1 : number = (-B - SqrtDisc) / (2 * A)
		local T2 : number = (-B + SqrtDisc) / (2 * A)

		if T1 >= 0 then
			return T1
		elseif T2 >= 0 then
			return T2
		end
		return nil
	end

	local SegmentLength : number = sqrt(SegmentLengthSq)
	local SegmentUnit : vector = SegmentDir / SegmentLength

	local AO : vector = ToNativeVector(Origin - SegmentA)
	local DirVec : vector = ToNativeVector(Direction)
	local AOxD : vector = vector_cross(AO, SegmentUnit)
	local VxD : vector = vector_cross(DirVec, SegmentUnit)

	local A : number = vector_dot(VxD, VxD)
	local B : number = 2 * vector_dot(VxD, AOxD)
	local C : number = vector_dot(AOxD, AOxD) - Radius * Radius

	local Discriminant : number = B * B - 4 * A * C

	local BestT : number? = nil

	if Discriminant >= 0 and A > 1e-10 then
		local SqrtDisc : number = sqrt(Discriminant)
		local T1 : number = (-B - SqrtDisc) / (2 * A)
		local T2 : number = (-B + SqrtDisc) / (2 * A)

		for _, T in { T1, T2 } do
			if T >= 0 then
				local HitPoint : Vector3 = Origin + Direction * T
				local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
				local Proj : number = vector_dot(HitVec, SegmentUnit)

				if Proj >= 0 and Proj <= SegmentLength then
					if BestT == nil or T < BestT then
						BestT = T
					end
				end
			end
		end
	end

	for _, CapCenter in { SegmentA, SegmentB } do
		local ToCap : vector = ToNativeVector(Origin - CapCenter)
		local A2 : number = vector_dot(DirVec, DirVec)
		local B2 : number = 2 * vector_dot(ToCap, DirVec)
		local C2 : number = vector_dot(ToCap, ToCap) - Radius * Radius

		local Disc2 : number = B2 * B2 - 4 * A2 * C2
		if Disc2 >= 0 then
			local SqrtDisc2 : number = sqrt(Disc2)
			local T1 : number = (-B2 - SqrtDisc2) / (2 * A2)
			local T2 : number = (-B2 + SqrtDisc2) / (2 * A2)

			for _, T in { T1, T2 } do
				if T >= 0 then
					local HitPoint : Vector3 = Origin + Direction * T
					local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
					local Proj : number = vector_dot(HitVec, SegmentUnit)

					if (CapCenter == SegmentA and Proj <= 0) or (CapCenter == SegmentB and Proj >= SegmentLength) then
						local HitToCapVec : vector = ToNativeVector(HitPoint - CapCenter)
						local CapOutward : vector = if CapCenter == SegmentA then -SegmentUnit else SegmentUnit
						if vector_dot(HitToCapVec, CapOutward) >= 0 then
							if BestT == nil or T < BestT then
								BestT = T
							end
						end
					end
				end
				end
			end
		end
	end

	return BestT
end

function Collision.RaycastAgainstCylinder(
	Origin : Vector3,
	Direction : Vector3,
	TargetCylinder : Cylinder
) : number?
	local SegmentA : Vector3 = TargetCylinder.PointA
	local SegmentB : Vector3 = TargetCylinder.PointB
	local Radius : number = TargetCylinder.Radius
	local AxisDir : vector = ToNativeVector(TargetCylinder.AxisDirection)
	local Height : number = TargetCylinder.Height

	local BestT : number? = nil

	local AO : vector = ToNativeVector(Origin - SegmentA)
	local DirVec : vector = ToNativeVector(Direction)
	local AOxD : vector = vector_cross(AO, AxisDir)
	local VxD : vector = vector_cross(DirVec, AxisDir)

	local A : number = vector_dot(VxD, VxD)
	local B : number = 2 * vector_dot(VxD, AOxD)
	local C : number = vector_dot(AOxD, AOxD) - Radius * Radius

	local Discriminant : number = B * B - 4 * A * C

	if Discriminant >= 0 and A > 1e-10 then
		local SqrtDisc : number = sqrt(Discriminant)
		local T1 : number = (-B - SqrtDisc) / (2 * A)
		local T2 : number = (-B + SqrtDisc) / (2 * A)

		for _, T in { T1, T2 } do
			if T >= 0 then
				local HitPoint : Vector3 = Origin + Direction * T
				local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
				local Proj : number = vector_dot(HitVec, AxisDir)

				if Proj >= 0 and Proj <= Height then
					if BestT == nil or T < BestT then
						BestT = T
					end
				end
			end
		end
	end

	local Caps : { { Center : Vector3, Normal : vector } } = {
		{ Center = SegmentA, Normal = -AxisDir },
		{ Center = SegmentB, Normal = AxisDir },
	}

	for _, Cap in Caps do
		local Denom : number = vector_dot(DirVec, Cap.Normal)

		if abs(Denom) > 1e-8 then
			local ToPlane : vector = ToNativeVector(Cap.Center - Origin)
			local T : number = vector_dot(ToPlane, Cap.Normal) / Denom

			if T >= 0 then
				local HitPoint : Vector3 = Origin + Direction * T
				local ToHit : vector = ToNativeVector(HitPoint - Cap.Center)
				local DistFromCenterSq : number = vector_dot(ToHit, ToHit)

				if DistFromCenterSq <= Radius * Radius then
					if BestT == nil or T < BestT then
						BestT = T
					end
				end
			end
		end
	end

	return BestT
end

function Collision.BuildBoundingVolumeHierarchy<DataType>(
	Items : { { Box : Box, Data : DataType } }
) : BoundingVolumeHierarchy<DataType>
	local Primitives : { Primitive<DataType> } = table_create(#Items) :: any

	for Index, Item in Items do
		Primitives[Index] = BoundingVolumeHierarchy.CreatePrimitiveFromBox(Item.Box, Item.Data)
	end

	return BoundingVolumeHierarchy.Build(Primitives)
end

function Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes : { Box }) : BoundingVolumeHierarchy<Box>
	local Primitives : { Primitive<Box> } = table_create(#Boxes) :: any

	for Index, SourceBox in Boxes do
		Primitives[Index] = BoundingVolumeHierarchy.CreatePrimitiveFromBox(SourceBox, SourceBox)
	end

	return BoundingVolumeHierarchy.Build(Primitives)
end

function Collision.QueryBoundingVolumeHierarchy<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryBox : Box
) : { DataType }
	local Vertices : { Vector3 } = QueryBox.Vertices
	local FirstVertex : Vector3 = Vertices[1]
	local Minimum : vector = vector_create(FirstVertex.X, FirstVertex.Y, FirstVertex.Z)
	local Maximum : vector = Minimum

	for Index = 2, #Vertices do
		local CurrentVertex : Vector3 = Vertices[Index]
		local CurrentVertexNative : vector = vector_create(CurrentVertex.X, CurrentVertex.Y, CurrentVertex.Z)
		Minimum = vector_min(Minimum, CurrentVertexNative)
		Maximum = vector_max(Maximum, CurrentVertexNative)
	end

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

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
			table_insert(Results, Candidate)
		end
	end

	return Results
end

function Collision.QueryBoundingVolumeHierarchyExactBoxBox(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	QueryBox : Box
) : { Box }
	local Vertices = QueryBox.Vertices
	local FirstVertex = Vertices[1]
	local QMin = vector_create(FirstVertex.X, FirstVertex.Y, FirstVertex.Z)
	local QMax = QMin

	for I = 2, 8 do
		local V = Vertices[I]
		local VN = vector_create(V.X, V.Y, V.Z)
		QMin = vector_min(QMin, VN)
		QMax = vector_max(QMax, VN)
	end

	return BoundingVolumeHierarchy.QueryExactBoxBox(
		Hierarchy,
		QMin, QMax,
		QueryBox.XAxis, QueryBox.YAxis, QueryBox.ZAxis,
		QueryBox.HalfSize,
		QueryBox.Position,
		QueryBox.BoundingRadius
	)
end

function Collision.QueryBoundingVolumeHierarchyWithSphere<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Center : Vector3,
	Radius : number
) : { DataType }
	local CenterVector : vector = vector_create(Center.X, Center.Y, Center.Z)
	return BoundingVolumeHierarchy.QuerySphere(Hierarchy, CenterVector, Radius)
end

function Collision.QueryBoundingVolumeHierarchyWithPoint<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Point : Vector3
) : { DataType }
	local PointVector : vector = vector_create(Point.X, Point.Y, Point.Z)
	return BoundingVolumeHierarchy.QueryPoint(Hierarchy, PointVector)
end

function Collision.RaycastAgainstBoundingVolumeHierarchy<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : Vector3,
	Direction : Vector3,
	MaximumDistance : number?
) : RaycastHit<DataType>?
	local OriginVector : vector = ToNativeVector(Origin)
	local DirectionVector : vector = ToNativeVector(Direction)
	return BoundingVolumeHierarchy.Raycast(Hierarchy, OriginVector, DirectionVector, MaximumDistance)
end

function Collision.QueryBoundingVolumeHierarchyWithCapsule<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCapsule : Capsule
) : { DataType }
	local PointA : Vector3 = QueryCapsule.PointA
	local PointB : Vector3 = QueryCapsule.PointB
	local Radius : number = QueryCapsule.Radius

	local MinX : number = min(PointA.X, PointB.X) - Radius
	local MinY : number = min(PointA.Y, PointB.Y) - Radius
	local MinZ : number = min(PointA.Z, PointB.Z) - Radius
	local MaxX : number = max(PointA.X, PointB.X) + Radius
	local MaxY : number = max(PointA.Y, PointB.Y) + Radius
	local MaxZ : number = max(PointA.Z, PointB.Z) + Radius

	local Minimum : vector = vector_create(MinX, MinY, MinZ)
	local Maximum : vector = vector_create(MaxX, MaxY, MaxZ)

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

function Collision.QueryBoundingVolumeHierarchyWithCylinder<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCylinder : Cylinder
) : { DataType }
	local PointA : Vector3 = QueryCylinder.PointA
	local PointB : Vector3 = QueryCylinder.PointB
	local Radius : number = QueryCylinder.Radius

	local MinX : number = min(PointA.X, PointB.X) - Radius
	local MinY : number = min(PointA.Y, PointB.Y) - Radius
	local MinZ : number = min(PointA.Z, PointB.Z) - Radius
	local MaxX : number = max(PointA.X, PointB.X) + Radius
	local MaxY : number = max(PointA.Y, PointB.Y) + Radius
	local MaxZ : number = max(PointA.Z, PointB.Z) + Radius

	local Minimum : vector = vector_create(MinX, MinY, MinZ)
	local Maximum : vector = vector_create(MaxX, MaxY, MaxZ)

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

-- ─── Sphere collision tests ──────────────────────────────────────────────────

function Collision.TestSphereAgainstSphere(SphereA : Sphere, SphereB : Sphere) : boolean
	local Difference : vector = ToNativeVector(SphereA.Position - SphereB.Position)
	local DistanceSquared : number = vector_dot(Difference, Difference)
	local CombinedRadius : number = SphereA.Radius + SphereB.Radius
	return DistanceSquared <= CombinedRadius * CombinedRadius
end

function Collision.TestSphereAgainstBoxTyped(TargetSphere : Sphere, TargetBox : Box) : boolean
	return Collision.TestSphereAgainstBox(TargetSphere.Position, TargetSphere.Radius, TargetBox)
end

function Collision.TestSphereAgainstCapsule(TargetSphere : Sphere, TargetCapsule : Capsule) : boolean
	return Collision.TestCapsuleAgainstSphere(TargetCapsule, TargetSphere.Position, TargetSphere.Radius)
end

function Collision.TestSphereAgainstCylinder(TargetSphere : Sphere, TargetCylinder : Cylinder) : boolean
	return Collision.TestCylinderAgainstSphere(TargetCylinder, TargetSphere.Position, TargetSphere.Radius)
end

function Collision.RaycastAgainstSphere(Origin : Vector3, Direction : Vector3, TargetSphere : Sphere) : number?
	local ToSphere : vector = ToNativeVector(Origin - TargetSphere.Position)
	local DirVec : vector = ToNativeVector(Direction)
	local A : number = vector_dot(DirVec, DirVec)
	local B : number = 2 * vector_dot(ToSphere, DirVec)
	local C : number = vector_dot(ToSphere, ToSphere) - TargetSphere.Radius * TargetSphere.Radius
	local Discriminant : number = B * B - 4 * A * C
	if Discriminant < 0 then
		return nil
	end
	local SqrtDisc : number = sqrt(Discriminant)
	local T1 : number = (-B - SqrtDisc) / (2 * A)
	local T2 : number = (-B + SqrtDisc) / (2 * A)
	if T1 >= 0 then
		return T1
	elseif T2 >= 0 then
		return T2
	end
	return nil
end

-- ─── CollisionResult wrappers ─────────────────────────────────────────────────

function Collision.TestBoxAgainstBoxResult(BoxA : Box, BoxB : Box) : CollisionResult
	local Hit : boolean, Depth : number?, Normal : Vector3? =
		SeparatingAxisTheorem.TestWithPenetration(
			BoxA.CoordinateFrame, BoxA.Vertices, BoxA.Axes,
			BoxB.CoordinateFrame, BoxB.Vertices, BoxB.Axes
		)
	if not Hit then
		return CollisionResult.Miss()
	end
	return CollisionResult.FromHit(Depth :: number, Normal)
end

function Collision.TestCapsuleAgainstCapsuleResult(CapsuleA : Capsule, CapsuleB : Capsule) : CollisionResult
	local Hit : boolean, Depth : number, Normal : Vector3?, ContactA : Vector3, ContactB : Vector3 =
		Collision.TestCapsuleAgainstCapsuleWithPenetration(CapsuleA, CapsuleB)
	if not Hit then
		return CollisionResult.Miss()
	end
	return CollisionResult.FromHit(Depth, Normal, ContactA, ContactB)
end

function Collision.TestCylinderAgainstCylinderResult(CylinderA : Cylinder, CylinderB : Cylinder) : CollisionResult
	local Hit : boolean, Depth : number, Normal : Vector3?, ContactA : Vector3, ContactB : Vector3 =
		Collision.TestCylinderAgainstCylinderWithPenetration(CylinderA, CylinderB)
	if not Hit then
		return CollisionResult.Miss()
	end
	return CollisionResult.FromHit(Depth, Normal, ContactA, ContactB)
end

-- ─── BVH typed-sphere query ───────────────────────────────────────────────────

function Collision.QueryBoundingVolumeHierarchyWithSphereTyped<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QuerySphere : Sphere
) : { DataType }
	return Collision.QueryBoundingVolumeHierarchyWithSphere(Hierarchy, QuerySphere.Position, QuerySphere.Radius)
end

-- ─── BVH RaycastAll ───────────────────────────────────────────────────────────

function Collision.RaycastAllAgainstBoundingVolumeHierarchy<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : Vector3,
	Direction : Vector3,
	MaximumDistance : number?
) : { RaycastHit<DataType> }
	local OriginVector : vector = ToNativeVector(Origin)
	local DirectionVector : vector = ToNativeVector(Direction)
	return BoundingVolumeHierarchy.RaycastAll(Hierarchy, OriginVector, DirectionVector, MaximumDistance)
end

-- ─── Shape dispatch setup ─────────────────────────────────────────────────────
-- Wired here (after all collision functions exist) to avoid a circular require.

ShapeModule.SetDispatch({
	Box = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestBoxAgainstBox(A :: Box, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCapsuleAgainstBox(B :: Capsule, A :: Box)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCylinderAgainstBox(B :: Cylinder, A :: Box)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstBoxTyped(B :: Sphere, A :: Box)
		end,
	},
	Capsule = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCapsuleAgainstBox(A :: Capsule, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCapsuleAgainstCapsule(A :: Capsule, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCylinderAgainstCapsule(B :: Cylinder, A :: Capsule)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstCapsule(B :: Sphere, A :: Capsule)
		end,
	},
	Cylinder = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCylinderAgainstBox(A :: Cylinder, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCylinderAgainstCapsule(A :: Cylinder, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestCylinderAgainstCylinder(A :: Cylinder, B :: Cylinder)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstCylinder(B :: Sphere, A :: Cylinder)
		end,
	},
	Sphere = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstBoxTyped(A :: Sphere, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstCapsule(A :: Sphere, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstCylinder(A :: Sphere, B :: Cylinder)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape) : boolean
			return Collision.TestSphereAgainstSphere(A :: Sphere, B :: Sphere)
		end,
	},
})

return Collision
