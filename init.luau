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
local ConvexSolver = require(script.ConvexSolver)
local Debug = require(script.Debug)

local sqrt : (number) -> number = math.sqrt
local abs : (number) -> number = math.abs
local clamp : (number, number, number) -> number = math.clamp
local min : (...number) -> number = math.min
local max : (...number) -> number = math.max
local huge : number = math.huge

local table_create = table.create
local table_sort = table.sort

local vector_dot : (vector, vector) -> number = vector.dot
local vector_cross : (vector, vector) -> vector = vector.cross
local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create
local vector_min : (vector, vector) -> vector = vector.min
local vector_max : (vector, vector) -> vector = vector.max

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)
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

local function ToVector3(V : vector) : Vector3
	return Vector3_new(V.x, V.y, V.z)
end

local function PointToWorldSpaceSingle(CoordinateFrame : CFrame, Point : Vector3) : Vector3
	return (PointToWorldSpace(CoordinateFrame, Point))
end

local function PointToObjectSpaceSingle(CoordinateFrame : CFrame, Point : Vector3) : Vector3
	return (PointToObjectSpace(CoordinateFrame, Point))
end

local function VectorToObjectSpaceSingle(CoordinateFrame : CFrame, Direction : Vector3) : Vector3
	return (VectorToObjectSpace(CoordinateFrame, Direction))
end

local function DistanceSquaredBetweenPoints(PointA : Vector3, PointB : Vector3) : number
	local DX : number = PointA.X - PointB.X
	local DY : number = PointA.Y - PointB.Y
	local DZ : number = PointA.Z - PointB.Z
	return DX * DX + DY * DY + DZ * DZ
end

local function GetBoxSupportFunction(TargetBox : Box.Box) : ConvexSolver.SupportFunction
	local HalfSize : Vector3 = TargetBox.HalfSize
	return ConvexSolver.SupportBox(
		TargetBox.PositionVec,
		TargetBox.XAxis, TargetBox.YAxis, TargetBox.ZAxis,
		HalfSize.X, HalfSize.Y, HalfSize.Z
	)
end

local function GetCapsuleSupportFunction(TargetCapsule : Capsule.Capsule) : ConvexSolver.SupportFunction
	return ConvexSolver.SupportCapsule(
		TargetCapsule.PointAVec,
		TargetCapsule.PointBVec,
		TargetCapsule.Radius
	)
end

local function GetCylinderSupportFunction(TargetCylinder : Cylinder.Cylinder) : ConvexSolver.SupportFunction
	return ConvexSolver.SupportCylinder(
		TargetCylinder.PointAVec,
		TargetCylinder.PointBVec,
		TargetCylinder.AxisDirectionVec,
		TargetCylinder.Height,
		TargetCylinder.Radius
	)
end

local function GetSphereSupportFunction(TargetSphere : Sphere.Sphere) : ConvexSolver.SupportFunction
	return ConvexSolver.SupportSphere(TargetSphere.PositionVec, TargetSphere.Radius)
end

local function GetConvexSupportFunctionForShape(TargetShape : ShapeModule.Shape) : ConvexSolver.SupportFunction
	if TargetShape.Kind == "Box" then
		return GetBoxSupportFunction(TargetShape)
	elseif TargetShape.Kind == "Capsule" then
		return GetCapsuleSupportFunction(TargetShape)
	elseif TargetShape.Kind == "Cylinder" then
		return GetCylinderSupportFunction(TargetShape)
	end

	return GetSphereSupportFunction(TargetShape)
end

local function OrientNormalFromAToB(Normal : vector, CenterA : Vector3, CenterB : Vector3) : vector
	local DX : number = CenterB.X - CenterA.X
	local DY : number = CenterB.Y - CenterA.Y
	local DZ : number = CenterB.Z - CenterA.Z

	local DistSq : number = DX * DX + DY * DY + DZ * DZ
	local Dot : number = Normal.x * DX + Normal.y * DY + Normal.z * DZ

	if DistSq > 0 and Dot < 0 then
		return -Normal
	end

	return Normal
end

local function ResultFromConvexPrimitivePair(
	KindA : ConvexSolver.PrimitiveKind,
	PrimitiveA : any,
	KindB : ConvexSolver.PrimitiveKind,
	PrimitiveB : any,
	CenterA : Vector3,
	CenterB : Vector3
) : CollisionResult.CollisionResult
	local CombinedBoundingRadius : number = PrimitiveA.BoundingRadius + PrimitiveB.BoundingRadius
	if DistanceSquaredBetweenPoints(CenterA, CenterB) > CombinedBoundingRadius * CombinedBoundingRadius then
		return CollisionResult.Miss()
	end

	local Hit : boolean, Manifold : ConvexSolver.ManifoldResult? =
		ConvexSolver.TestPrimitivesWithManifold(KindA, PrimitiveA, KindB, PrimitiveB)
	if not Hit or Manifold == nil then
		return CollisionResult.Miss()
	end

	local Normal : vector = OrientNormalFromAToB(Manifold.Normal, CenterA, CenterB)
	return CollisionResult.FromHit(
		max(Manifold.Depth, 0),
		ToVector3(Normal),
		ToVector3(Manifold.ContactA),
		ToVector3(Manifold.ContactB)
	)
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
export type ShapeCastHit<DataType> = {
	Data : DataType,
	Time : number,
	Distance : number,
	Normal : Vector3?,
	ContactA : Vector3?,
	ContactB : Vector3?,
	StartedOverlapping : boolean,
}
export type PriorityQueue<T> = PriorityQueue.PriorityQueue<T>
export type SweepAndPrune<DataType> = SweepAndPrune.SweepAndPrune<DataType>
export type ConvexSupportFunction = ConvexSolver.SupportFunction
export type ConvexSupportPoint = ConvexSolver.SupportPoint
export type ConvexIntersectionResult = ConvexSolver.IntersectionResult
export type ConvexManifoldResult = ConvexSolver.ManifoldResult

local SHAPE_CAST_MAX_ITERATIONS : number = 64
local SHAPE_CAST_DISTANCE_EPSILON : number = 1e-4
local SHAPE_CAST_ADVANCE_EPSILON : number = 1e-6
local SHAPE_CAST_PROJECTION_EPSILON : number = 1e-8
local SHAPE_CAST_TIME_EPSILON : number = 1e-6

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
Collision.ConvexSolver = ConvexSolver
Collision.Debug = Debug
Collision.GetConvexSupportFunctionForShape = GetConvexSupportFunctionForShape

local function GetShapeAABB(TargetShape : ShapeModule.Shape) : (vector, vector)
	if TargetShape.Kind == "Box" then
		local TargetBox : Box = TargetShape :: Box
		local AMin : Vector3 = TargetBox.AABBMin
		local AMax : Vector3 = TargetBox.AABBMax
		return vector_create(AMin.X, AMin.Y, AMin.Z), vector_create(AMax.X, AMax.Y, AMax.Z)
	elseif TargetShape.Kind == "Capsule" then
		local TargetCapsule : Capsule = TargetShape :: Capsule
		local PointA : Vector3 = TargetCapsule.PointA
		local PointB : Vector3 = TargetCapsule.PointB
		local Radius : number = TargetCapsule.Radius
		return vector_create(
			min(PointA.X, PointB.X) - Radius,
			min(PointA.Y, PointB.Y) - Radius,
			min(PointA.Z, PointB.Z) - Radius
		), vector_create(
			max(PointA.X, PointB.X) + Radius,
			max(PointA.Y, PointB.Y) + Radius,
			max(PointA.Z, PointB.Z) + Radius
		)
	elseif TargetShape.Kind == "Cylinder" then
		local TargetCylinder : Cylinder = TargetShape :: Cylinder
		local Center : Vector3 = TargetCylinder.Position
		local Axis : Vector3 = TargetCylinder.AxisDirection
		local HalfHeight : number = TargetCylinder.Height * 0.5
		local Radius : number = TargetCylinder.Radius

		local UX : number = Axis.X
		local UY : number = Axis.Y
		local UZ : number = Axis.Z

		local ExtX : number = abs(UX) * HalfHeight + Radius * sqrt(max(0, 1 - UX * UX))
		local ExtY : number = abs(UY) * HalfHeight + Radius * sqrt(max(0, 1 - UY * UY))
		local ExtZ : number = abs(UZ) * HalfHeight + Radius * sqrt(max(0, 1 - UZ * UZ))

		return vector_create(Center.X - ExtX, Center.Y - ExtY, Center.Z - ExtZ),
			vector_create(Center.X + ExtX, Center.Y + ExtY, Center.Z + ExtZ)
	end

	local TargetSphere : Sphere = TargetShape :: Sphere
	local Radius : number = TargetSphere.Radius
	local Center : Vector3 = TargetSphere.Position
	return vector_create(Center.X - Radius, Center.Y - Radius, Center.Z - Radius),
		vector_create(Center.X + Radius, Center.Y + Radius, Center.Z + Radius)
end

local function GetSweptShapeAABB(TargetShape : ShapeModule.Shape, Delta : Vector3) : (vector, vector)
	local Minimum : vector, Maximum : vector = GetShapeAABB(TargetShape)
	local DeltaVector : vector = ToNativeVector(Delta)
	local ShiftedMinimum : vector = Minimum + DeltaVector
	local ShiftedMaximum : vector = Maximum + DeltaVector
	return vector_min(Minimum, ShiftedMinimum), vector_max(Maximum, ShiftedMaximum)
end

local function TestAxisAlignedBoundingBoxOverlap(
	MinimumA : vector,
	MaximumA : vector,
	MinimumB : vector,
	MaximumB : vector
) : boolean
	return MinimumA.x <= MaximumB.x and MaximumA.x >= MinimumB.x
		and MinimumA.y <= MaximumB.y and MaximumA.y >= MinimumB.y
		and MinimumA.z <= MaximumB.z and MaximumA.z >= MinimumB.z
end

local function CloneShape(TargetShape : ShapeModule.Shape) : ShapeModule.Shape
	if TargetShape.Kind == "Box" then
		local TargetBox : Box = TargetShape :: Box
		return ShapeModule.Box(TargetBox.CoordinateFrame, TargetBox.Size)
	elseif TargetShape.Kind == "Capsule" then
		local TargetCapsule : Capsule = TargetShape :: Capsule
		return ShapeModule.Capsule(TargetCapsule.CoordinateFrame, TargetCapsule.Height, TargetCapsule.Radius)
	elseif TargetShape.Kind == "Cylinder" then
		local TargetCylinder : Cylinder = TargetShape :: Cylinder
		return ShapeModule.Cylinder(TargetCylinder.CoordinateFrame, TargetCylinder.Height, TargetCylinder.Radius)
	end

	local TargetSphere : Sphere = TargetShape :: Sphere
	return ShapeModule.Sphere(TargetSphere.CoordinateFrame, TargetSphere.Radius)
end

local function AsBoxShape(TargetBox : Box) : ShapeModule.BoxShape
	local TaggedBox : any = TargetBox
	if TaggedBox.Kind == nil then
		TaggedBox.Kind = "Box"
	end
	return TaggedBox :: ShapeModule.BoxShape
end

local function BuildShapeCastHit<DataType>(
	Data : DataType,
	Time : number,
	DeltaMagnitude : number,
	Normal : Vector3?,
	ContactA : Vector3?,
	ContactB : Vector3?,
	StartedOverlapping : boolean
) : ShapeCastHit<DataType>
	local ClampedTime : number = clamp(Time, 0, 1)
	return {
		Data = Data,
		Time = ClampedTime,
		Distance = DeltaMagnitude * ClampedTime,
		Normal = Normal,
		ContactA = ContactA,
		ContactB = ContactB,
		StartedOverlapping = StartedOverlapping,
	}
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

local function IsBetterShapeCastHit<DataType>(
	Candidate : ShapeCastHit<DataType>,
	Best : ShapeCastHit<DataType>?
) : boolean
	if Best == nil then
		return true
	end

	if Candidate.Time < Best.Time - SHAPE_CAST_TIME_EPSILON then
		return true
	end
	if Candidate.Time > Best.Time + SHAPE_CAST_TIME_EPSILON then
		return false
	end

	if Candidate.StartedOverlapping ~= Best.StartedOverlapping then
		return Candidate.StartedOverlapping
	end

	local DistanceOrder : number = CompareShapeCastScalar(
		Candidate.Distance,
		Best.Distance,
		SHAPE_CAST_DISTANCE_EPSILON
	)
	if DistanceOrder ~= 0 then
		return DistanceOrder < 0
	end

	local ContactBOrder : number = CompareShapeCastVector(
		Candidate.ContactB,
		Best.ContactB,
		SHAPE_CAST_DISTANCE_EPSILON
	)
	if ContactBOrder ~= 0 then
		return ContactBOrder < 0
	end

	local ContactAOrder : number = CompareShapeCastVector(
		Candidate.ContactA,
		Best.ContactA,
		SHAPE_CAST_DISTANCE_EPSILON
	)
	if ContactAOrder ~= 0 then
		return ContactAOrder < 0
	end

	local NormalOrder : number = CompareShapeCastVector(
		Candidate.Normal,
		Best.Normal,
		SHAPE_CAST_DISTANCE_EPSILON
	)
	if NormalOrder ~= 0 then
		return NormalOrder < 0
	end

	return false
end

local function GetShapeCastDistanceNormal(
	Normal : vector?,
	ShapeA : ShapeModule.Shape,
	ShapeB : ShapeModule.Shape
) : Vector3?
	if Normal == nil then
		return nil
	end

	return ToVector3(OrientNormalFromAToB(-Normal, ShapeA.Position, ShapeB.Position))
end

local function ClosestPointOnBox(Point : Vector3, TargetBox : Box) : Vector3
	local LocalPoint : Vector3 = PointToObjectSpaceSingle(TargetBox.CoordinateFrame, Point)
	local HalfSize : Vector3 = TargetBox.HalfSize

	local ClampedPoint : Vector3 = Vector3_new(
		clamp(LocalPoint.X, -HalfSize.X, HalfSize.X),
		clamp(LocalPoint.Y, -HalfSize.Y, HalfSize.Y),
		clamp(LocalPoint.Z, -HalfSize.Z, HalfSize.Z)
	)

	return PointToWorldSpaceSingle(TargetBox.CoordinateFrame, ClampedPoint)
end

local function GetShapeCastBoxFaceNormal(TargetBox : Box, AxisIndex : number, Sign : number) : Vector3
	if AxisIndex == 1 then
		return ToVector3(TargetBox.XAxis) * Sign
	elseif AxisIndex == 2 then
		return ToVector3(TargetBox.YAxis) * Sign
	end

	return ToVector3(TargetBox.ZAxis) * Sign
end

local function SphereCastBoxDistanceSquaredAtTime(
	LocalOrigin : Vector3,
	LocalDelta : Vector3,
	HalfSize : Vector3,
	Time : number
) : number
	local LocalPoint : Vector3 = LocalOrigin + LocalDelta * Time

	local DX : number = 0
	if LocalPoint.X < -HalfSize.X then
		DX = LocalPoint.X + HalfSize.X
	elseif LocalPoint.X > HalfSize.X then
		DX = LocalPoint.X - HalfSize.X
	end

	local DY : number = 0
	if LocalPoint.Y < -HalfSize.Y then
		DY = LocalPoint.Y + HalfSize.Y
	elseif LocalPoint.Y > HalfSize.Y then
		DY = LocalPoint.Y - HalfSize.Y
	end

	local DZ : number = 0
	if LocalPoint.Z < -HalfSize.Z then
		DZ = LocalPoint.Z + HalfSize.Z
	elseif LocalPoint.Z > HalfSize.Z then
		DZ = LocalPoint.Z - HalfSize.Z
	end

	return DX * DX + DY * DY + DZ * DZ
end

local function SweepSphereAgainstBox(
	MovingSphere : Sphere,
	Delta : Vector3,
	TargetBox : Box
) : (boolean, number?, Vector3?, Vector3?, Vector3?, boolean)
	if Collision.TestSphereAgainstBoxTyped(MovingSphere, TargetBox) then
		local OverlapResult : CollisionResult.CollisionResult = Collision.TestSphereAgainstBoxResult(MovingSphere, TargetBox)
		if OverlapResult.Hit then
			return true,
				0,
				OverlapResult.Normal,
				OverlapResult.ContactA,
				OverlapResult.ContactB,
				true
		end
	end

	local DeltaMagnitude : number = Delta.Magnitude
	if DeltaMagnitude <= 1e-12 then
		return false, nil, nil, nil, nil, false
	end

	local LocalOrigin : Vector3 = PointToObjectSpaceSingle(TargetBox.CoordinateFrame, MovingSphere.Position)
	local LocalDelta : Vector3 = VectorToObjectSpaceSingle(TargetBox.CoordinateFrame, Delta)
	local HalfSize : Vector3 = TargetBox.HalfSize
	local RadiusSquared : number = MovingSphere.Radius * MovingSphere.Radius
	local Breakpoints : { number } = table_create(8) :: { number }
	local BreakpointCount : number = 2
	Breakpoints[1] = 0
	Breakpoints[2] = 1

	local function AddBreakpoint(Value : number)
		if Value <= 0 or Value >= 1 then
			return
		end

		for Index : number = 1, BreakpointCount do
			if abs(Breakpoints[Index] - Value) <= 1e-8 then
				return
			end
		end

		BreakpointCount += 1
		Breakpoints[BreakpointCount] = Value
	end

	if abs(LocalDelta.X) > 1e-8 then
		AddBreakpoint((-HalfSize.X - LocalOrigin.X) / LocalDelta.X)
		AddBreakpoint((HalfSize.X - LocalOrigin.X) / LocalDelta.X)
	end
	if abs(LocalDelta.Y) > 1e-8 then
		AddBreakpoint((-HalfSize.Y - LocalOrigin.Y) / LocalDelta.Y)
		AddBreakpoint((HalfSize.Y - LocalOrigin.Y) / LocalDelta.Y)
	end
	if abs(LocalDelta.Z) > 1e-8 then
		AddBreakpoint((-HalfSize.Z - LocalOrigin.Z) / LocalDelta.Z)
		AddBreakpoint((HalfSize.Z - LocalOrigin.Z) / LocalDelta.Z)
	end

	table_sort(Breakpoints, function(A : number, B : number) : boolean
		return A < B
	end)

	local Time : number? = nil
	for Index : number = 1, BreakpointCount - 1 do
		local IntervalStart : number = Breakpoints[Index]
		local IntervalEnd : number = Breakpoints[Index + 1]
		if IntervalEnd - IntervalStart <= 1e-8 then
			continue
		end

		local StartDistanceSquared : number =
			SphereCastBoxDistanceSquaredAtTime(LocalOrigin, LocalDelta, HalfSize, IntervalStart)
		if StartDistanceSquared <= RadiusSquared + 1e-8 then
			Time = IntervalStart
			break
		end

		local MidTime : number = (IntervalStart + IntervalEnd) * 0.5
		local MidPoint : Vector3 = LocalOrigin + LocalDelta * MidTime

		local AX : number = 0
		local BX : number = 0
		if MidPoint.X < -HalfSize.X then
			AX = LocalDelta.X
			BX = LocalOrigin.X + HalfSize.X
		elseif MidPoint.X > HalfSize.X then
			AX = LocalDelta.X
			BX = LocalOrigin.X - HalfSize.X
		end

		local AY : number = 0
		local BY : number = 0
		if MidPoint.Y < -HalfSize.Y then
			AY = LocalDelta.Y
			BY = LocalOrigin.Y + HalfSize.Y
		elseif MidPoint.Y > HalfSize.Y then
			AY = LocalDelta.Y
			BY = LocalOrigin.Y - HalfSize.Y
		end

		local AZ : number = 0
		local BZ : number = 0
		if MidPoint.Z < -HalfSize.Z then
			AZ = LocalDelta.Z
			BZ = LocalOrigin.Z + HalfSize.Z
		elseif MidPoint.Z > HalfSize.Z then
			AZ = LocalDelta.Z
			BZ = LocalOrigin.Z - HalfSize.Z
		end

		local QA : number = AX * AX + AY * AY + AZ * AZ
		local QB : number = 2 * (AX * BX + AY * BY + AZ * BZ)
		local QC : number = BX * BX + BY * BY + BZ * BZ - RadiusSquared

		if abs(QA) <= 1e-10 then
			if abs(QB) <= 1e-10 then
				if QC <= 0 then
					Time = IntervalStart
					break
				end
			else
				local Root : number = -QC / QB
				if Root >= IntervalStart - 1e-8 and Root <= IntervalEnd + 1e-8 then
					Time = clamp(Root, IntervalStart, IntervalEnd)
					break
				end
			end
		else
			local Discriminant : number = QB * QB - 4 * QA * QC
			if Discriminant >= 0 then
				local RootDiscriminant : number = sqrt(max(Discriminant, 0))
				local InvDenominator : number = 0.5 / QA
				local RootA : number = (-QB - RootDiscriminant) * InvDenominator
				local RootB : number = (-QB + RootDiscriminant) * InvDenominator
				if RootA > RootB then
					RootA, RootB = RootB, RootA
				end

				if RootA >= IntervalStart - 1e-8 and RootA <= IntervalEnd + 1e-8 then
					Time = clamp(RootA, IntervalStart, IntervalEnd)
					break
				end
			end
		end
	end

	if Time == nil then
		local EndDistanceSquared : number = SphereCastBoxDistanceSquaredAtTime(LocalOrigin, LocalDelta, HalfSize, 1)
		if EndDistanceSquared <= RadiusSquared + 1e-8 then
			Time = 1
		else
			return false, nil, nil, nil, nil, false
		end
	end

	local HitTime : number = Time
	local CenterAtHit : Vector3 = MovingSphere.Position + Delta * HitTime
	local ContactB : Vector3 = ClosestPointOnBox(CenterAtHit, TargetBox)
	local NormalVector : Vector3 = ContactB - CenterAtHit
	local NormalLength : number = NormalVector.Magnitude
	local Normal : Vector3? = nil
	local ContactA : Vector3? = nil

	if NormalLength > 1e-8 then
		Normal = NormalVector / NormalLength
		ContactA = CenterAtHit + Normal * MovingSphere.Radius
	else
		local LocalHitPoint : Vector3 = LocalOrigin + LocalDelta * HitTime
		local DXMin : number = abs(LocalHitPoint.X + HalfSize.X)
		local DXMax : number = abs(LocalHitPoint.X - HalfSize.X)
		local DYMin : number = abs(LocalHitPoint.Y + HalfSize.Y)
		local DYMax : number = abs(LocalHitPoint.Y - HalfSize.Y)
		local DZMin : number = abs(LocalHitPoint.Z + HalfSize.Z)
		local DZMax : number = abs(LocalHitPoint.Z - HalfSize.Z)

		local BestDistance : number = DXMin
		local BestAxis : number = 1
		local BestSign : number = 1

		if DXMax < BestDistance then
			BestDistance = DXMax
			BestAxis = 1
			BestSign = -1
		end
		if DYMin < BestDistance then
			BestDistance = DYMin
			BestAxis = 2
			BestSign = 1
		end
		if DYMax < BestDistance then
			BestDistance = DYMax
			BestAxis = 2
			BestSign = -1
		end
		if DZMin < BestDistance then
			BestDistance = DZMin
			BestAxis = 3
			BestSign = 1
		end
		if DZMax < BestDistance then
			BestAxis = 3
			BestSign = -1
		end

		Normal = GetShapeCastBoxFaceNormal(TargetBox, BestAxis, BestSign)
		ContactA = CenterAtHit + Normal * MovingSphere.Radius
	end

	return true, HitTime, Normal, ContactA, ContactB, false
end

local function RaycastInflatedAxisAlignedBoundingBox(
	Minimum : vector,
	Maximum : vector,
	Radius : number,
	Origin : vector,
	Delta : vector,
	MaximumTime : number
) : (boolean, number)
	local TEnter : number = 0
	local TExit : number = MaximumTime

	local MinX : number = Minimum.x - Radius
	local MinY : number = Minimum.y - Radius
	local MinZ : number = Minimum.z - Radius
	local MaxX : number = Maximum.x + Radius
	local MaxY : number = Maximum.y + Radius
	local MaxZ : number = Maximum.z + Radius

	if abs(Delta.x) < 1e-8 then
		if Origin.x < MinX or Origin.x > MaxX then
			return false, 0
		end
	else
		local TX1 : number = (MinX - Origin.x) / Delta.x
		local TX2 : number = (MaxX - Origin.x) / Delta.x
		if TX1 > TX2 then
			TX1, TX2 = TX2, TX1
		end
		TEnter = max(TEnter, TX1)
		TExit = min(TExit, TX2)
		if TEnter > TExit then
			return false, 0
		end
	end

	if abs(Delta.y) < 1e-8 then
		if Origin.y < MinY or Origin.y > MaxY then
			return false, 0
		end
	else
		local TY1 : number = (MinY - Origin.y) / Delta.y
		local TY2 : number = (MaxY - Origin.y) / Delta.y
		if TY1 > TY2 then
			TY1, TY2 = TY2, TY1
		end
		TEnter = max(TEnter, TY1)
		TExit = min(TExit, TY2)
		if TEnter > TExit then
			return false, 0
		end
	end

	if abs(Delta.z) < 1e-8 then
		if Origin.z < MinZ or Origin.z > MaxZ then
			return false, 0
		end
	else
		local TZ1 : number = (MinZ - Origin.z) / Delta.z
		local TZ2 : number = (MaxZ - Origin.z) / Delta.z
		if TZ1 > TZ2 then
			TZ1, TZ2 = TZ2, TZ1
		end
		TEnter = max(TEnter, TZ1)
		TExit = min(TExit, TZ2)
		if TEnter > TExit then
			return false, 0
		end
	end

	return TExit >= 0 and TEnter <= MaximumTime, TEnter
end

local function SphereCastAgainstBoundingVolumeHierarchyBoxesInternal(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	MovingSphere : Sphere,
	Delta : Vector3,
	IgnoreBox : Box?
) : ShapeCastHit<Box>?
	local DeltaMagnitude : number = Delta.Magnitude
	if Hierarchy.NodeCount == 0 then
		return nil
	end

	if DeltaMagnitude <= 1e-12 then
		local Candidates : { Box } = Collision.QueryBoundingVolumeHierarchyWithSphere(
			Hierarchy,
			MovingSphere.Position,
			MovingSphere.Radius
		)
		local BestOverlapHit : ShapeCastHit<Box>? = nil

		for Index : number = 1, #Candidates do
			local CandidateBox : Box = Candidates[Index]
			if IgnoreBox ~= nil and CandidateBox == IgnoreBox then
				continue
			end

			local Hit : boolean, Time : number?, Normal : Vector3?, ContactA : Vector3?, ContactB : Vector3?, StartedOverlapping : boolean =
				SweepSphereAgainstBox(MovingSphere, Delta, CandidateBox)

			if Hit and Time ~= nil then
				local CandidateHit : ShapeCastHit<Box> = BuildShapeCastHit(
					CandidateBox,
					Time,
					DeltaMagnitude,
					Normal,
					ContactA,
					ContactB,
					StartedOverlapping
				)

				if IsBetterShapeCastHit(CandidateHit, BestOverlapHit) then
					BestOverlapHit = CandidateHit
				end
			end
		end

		return BestOverlapHit
	end

	local Nodes = (Hierarchy :: any).Nodes
	local Primitives = (Hierarchy :: any).Primitives
	local OriginVector : vector = MovingSphere.PositionVec
	local DeltaVector : vector = ToNativeVector(Delta)
	local Radius : number = MovingSphere.Radius
	local BestHit : ShapeCastHit<Box>? = nil
	local BestTime : number = 1

	local TraversalStack : { number } = table_create(Hierarchy.NodeCount) :: { number }
	local StackPointer : number = 1
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode = Nodes[NodeIndex]
		local NodeHit : boolean, _ = RaycastInflatedAxisAlignedBoundingBox(
			CurrentNode.BoundingBoxMinimum,
			CurrentNode.BoundingBoxMaximum,
			Radius,
			OriginVector,
			DeltaVector,
			BestTime
		)

		if not NodeHit then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive = Primitives[Index]
				local CandidateBox : Box = CurrentPrimitive.Data
				if IgnoreBox ~= nil and CandidateBox == IgnoreBox then
					continue
				end

				local PrimitiveHit : boolean, PrimitiveTEnter : number = RaycastInflatedAxisAlignedBoundingBox(
					CurrentPrimitive.BoundingBox.Minimum,
					CurrentPrimitive.BoundingBox.Maximum,
					Radius,
					OriginVector,
					DeltaVector,
					BestTime
				)

				if PrimitiveHit and PrimitiveTEnter <= BestTime + SHAPE_CAST_TIME_EPSILON then
					local Hit : boolean, Time : number?, Normal : Vector3?, ContactA : Vector3?, ContactB : Vector3?, StartedOverlapping : boolean =
						SweepSphereAgainstBox(MovingSphere, Delta, CandidateBox)

					if Hit and Time ~= nil then
						local CandidateHit : ShapeCastHit<Box> = BuildShapeCastHit(
							CandidateBox,
							Time,
							DeltaMagnitude,
							Normal,
							ContactA,
							ContactB,
							StartedOverlapping
						)

						if IsBetterShapeCastHit(CandidateHit, BestHit) then
							BestHit = CandidateHit
							BestTime = CandidateHit.Time
						end
					end
				end
			end
		else
			local LeftChildIndex : number = NodeIndex + 1
			local RightChildIndex : number = NodeIndex + CurrentNode.RightChildOffset
			local LeftNode = Nodes[LeftChildIndex]
			local RightNode = Nodes[RightChildIndex]

			local LeftHit : boolean, LeftTEnter : number = RaycastInflatedAxisAlignedBoundingBox(
				LeftNode.BoundingBoxMinimum,
				LeftNode.BoundingBoxMaximum,
				Radius,
				OriginVector,
				DeltaVector,
				BestTime
			)
			local RightHit : boolean, RightTEnter : number = RaycastInflatedAxisAlignedBoundingBox(
				RightNode.BoundingBoxMinimum,
				RightNode.BoundingBoxMaximum,
				Radius,
				OriginVector,
				DeltaVector,
				BestTime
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

	return BestHit
end

local function ConservativeAdvanceCapsuleAgainstBox(
	MutableCapsule : Capsule,
	StartCoordinateFrame : CFrame,
	Delta : Vector3,
	DeltaVector : vector,
	DeltaMagnitude : number,
	TargetBox : Box
) : ShapeCastHit<Box>?
	MutableCapsule:UpdateCoordinateFrame(StartCoordinateFrame)

	local InitialResult : CollisionResult = Collision.TestCapsuleAgainstBoxResult(MutableCapsule, TargetBox)
	if InitialResult.Hit then
		return BuildShapeCastHit(
			TargetBox,
			0,
			DeltaMagnitude,
			InitialResult.Normal,
			InitialResult.ContactA,
			InitialResult.ContactB,
			true
		)
	end

	if DeltaMagnitude <= 1e-12 then
		return nil
	end

	local Time : number = 0

	for _ = 1, SHAPE_CAST_MAX_ITERATIONS do
		local Hit : boolean, Separation : number, NormalVector : vector?, ClosestA : vector?, ClosestB : vector? =
			ConvexSolver.DistancePrimitives("Capsule", MutableCapsule, "Box", TargetBox)

		if Hit then
			local ResultData : CollisionResult = Collision.TestCapsuleAgainstBoxResult(MutableCapsule, TargetBox)
			if ResultData.Hit then
				return BuildShapeCastHit(
					TargetBox,
					Time,
					DeltaMagnitude,
					ResultData.Normal,
					ResultData.ContactA,
					ResultData.ContactB,
					false
				)
			end

			return BuildShapeCastHit(
				TargetBox,
				Time,
				DeltaMagnitude,
				if NormalVector == nil then nil else ToVector3(OrientNormalFromAToB(-NormalVector, MutableCapsule.Position, TargetBox.Position)),
				if ClosestA == nil then nil else ToVector3(ClosestA),
				if ClosestB == nil then nil else ToVector3(ClosestB),
				false
			)
		end

		if Separation <= SHAPE_CAST_DISTANCE_EPSILON then
			return BuildShapeCastHit(
				TargetBox,
				Time,
				DeltaMagnitude,
				if NormalVector == nil then nil else ToVector3(OrientNormalFromAToB(-NormalVector, MutableCapsule.Position, TargetBox.Position)),
				if ClosestA == nil then nil else ToVector3(ClosestA),
				if ClosestB == nil then nil else ToVector3(ClosestB),
				false
			)
		end

		if NormalVector == nil then
			return nil
		end

		local MotionProjection : number = -vector_dot(NormalVector, DeltaVector)
		if MotionProjection <= SHAPE_CAST_PROJECTION_EPSILON then
			return nil
		end

		local AdvanceTime : number = Separation / MotionProjection
		if AdvanceTime <= SHAPE_CAST_ADVANCE_EPSILON then
			return BuildShapeCastHit(
				TargetBox,
				Time,
				DeltaMagnitude,
				ToVector3(OrientNormalFromAToB(-NormalVector, MutableCapsule.Position, TargetBox.Position)),
				if ClosestA == nil then nil else ToVector3(ClosestA),
				if ClosestB == nil then nil else ToVector3(ClosestB),
				false
			)
		end

		local NextTime : number = Time + AdvanceTime
		if NextTime > 1 + SHAPE_CAST_TIME_EPSILON then
			return nil
		end

		Time = clamp(NextTime, 0, 1)
		MutableCapsule:UpdateCoordinateFrame(StartCoordinateFrame + Delta * Time)
	end

	return nil
end

local function CapsuleCastAgainstBoundingVolumeHierarchyBoxesInternal(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	MovingCapsule : Capsule,
	Delta : Vector3,
	IgnoreBox : Box?
) : ShapeCastHit<Box>?
	local DeltaMagnitude : number = Delta.Magnitude
	if Hierarchy.NodeCount == 0 then
		return nil
	end

	local SweepMinimum : vector, SweepMaximum : vector =
		GetSweptShapeAABB((MovingCapsule :: any) :: ShapeModule.Shape, Delta)
	local StartCoordinateFrame : CFrame = MovingCapsule.CoordinateFrame
	local MutableCapsule : Capsule = Capsule.New(StartCoordinateFrame, MovingCapsule.Height, MovingCapsule.Radius)

	if DeltaMagnitude <= 1e-12 then
		local Candidates : { Box } = BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(
			Hierarchy,
			SweepMinimum,
			SweepMaximum
		)
		local BestOverlapHit : ShapeCastHit<Box>? = nil
		local DeltaVector : vector = ToNativeVector(Delta)

		for Index : number = 1, #Candidates do
			local CandidateBox : Box = Candidates[Index]
			if IgnoreBox ~= nil and CandidateBox == IgnoreBox then
				continue
			end

			local CandidateHit : ShapeCastHit<Box>? = ConservativeAdvanceCapsuleAgainstBox(
				MutableCapsule,
				StartCoordinateFrame,
				Delta,
				DeltaVector,
				DeltaMagnitude,
				CandidateBox
			)

			if CandidateHit ~= nil and IsBetterShapeCastHit(CandidateHit, BestOverlapHit) then
				BestOverlapHit = CandidateHit
			end
		end

		return BestOverlapHit
	end

	local Nodes = (Hierarchy :: any).Nodes
	local Primitives = (Hierarchy :: any).Primitives
	local OriginVector : vector = MovingCapsule.PositionVec
	local DeltaVector : vector = ToNativeVector(Delta)
	local BroadPhaseRadius : number = MovingCapsule.BoundingRadius
	local BestHit : ShapeCastHit<Box>? = nil
	local BestTime : number = 1

	local TraversalStack : { number } = table_create(Hierarchy.NodeCount) :: { number }
	local StackPointer : number = 1
	TraversalStack[1] = 1

	while StackPointer > 0 do
		local NodeIndex : number = TraversalStack[StackPointer]
		StackPointer -= 1

		local CurrentNode = Nodes[NodeIndex]
		if not TestAxisAlignedBoundingBoxOverlap(
			SweepMinimum,
			SweepMaximum,
			CurrentNode.BoundingBoxMinimum,
			CurrentNode.BoundingBoxMaximum
		) then
			continue
		end

		local NodeHit : boolean, _ = RaycastInflatedAxisAlignedBoundingBox(
			CurrentNode.BoundingBoxMinimum,
			CurrentNode.BoundingBoxMaximum,
			BroadPhaseRadius,
			OriginVector,
			DeltaVector,
			BestTime
		)
		if not NodeHit then
			continue
		end

		if CurrentNode.PrimitiveCount > 0 then
			for Index : number = CurrentNode.StartIndex, CurrentNode.StartIndex + CurrentNode.PrimitiveCount - 1 do
				local CurrentPrimitive = Primitives[Index]
				local CandidateBox : Box = CurrentPrimitive.Data
				if IgnoreBox ~= nil and CandidateBox == IgnoreBox then
					continue
				end

				if not TestAxisAlignedBoundingBoxOverlap(
					SweepMinimum,
					SweepMaximum,
					CurrentPrimitive.BoundingBox.Minimum,
					CurrentPrimitive.BoundingBox.Maximum
				) then
					continue
				end

				local PrimitiveHit : boolean, PrimitiveTEnter : number = RaycastInflatedAxisAlignedBoundingBox(
					CurrentPrimitive.BoundingBox.Minimum,
					CurrentPrimitive.BoundingBox.Maximum,
					BroadPhaseRadius,
					OriginVector,
					DeltaVector,
					BestTime
				)

				if PrimitiveHit and PrimitiveTEnter <= BestTime + SHAPE_CAST_TIME_EPSILON then
					local CandidateHit : ShapeCastHit<Box>? = ConservativeAdvanceCapsuleAgainstBox(
						MutableCapsule,
						StartCoordinateFrame,
						Delta,
						DeltaVector,
						DeltaMagnitude,
						CandidateBox
					)

					if CandidateHit ~= nil and IsBetterShapeCastHit(CandidateHit, BestHit) then
						BestHit = CandidateHit
						BestTime = CandidateHit.Time
					end
				end
			end
		else
			local LeftChildIndex : number = NodeIndex + 1
			local RightChildIndex : number = NodeIndex + CurrentNode.RightChildOffset
			local LeftNode = Nodes[LeftChildIndex]
			local RightNode = Nodes[RightChildIndex]

			local LeftHit : boolean = false
			local LeftTEnter : number = 0
			if TestAxisAlignedBoundingBoxOverlap(
				SweepMinimum,
				SweepMaximum,
				LeftNode.BoundingBoxMinimum,
				LeftNode.BoundingBoxMaximum
			) then
				LeftHit, LeftTEnter = RaycastInflatedAxisAlignedBoundingBox(
					LeftNode.BoundingBoxMinimum,
					LeftNode.BoundingBoxMaximum,
					BroadPhaseRadius,
					OriginVector,
					DeltaVector,
					BestTime
				)
			end

			local RightHit : boolean = false
			local RightTEnter : number = 0
			if TestAxisAlignedBoundingBoxOverlap(
				SweepMinimum,
				SweepMaximum,
				RightNode.BoundingBoxMinimum,
				RightNode.BoundingBoxMaximum
			) then
				RightHit, RightTEnter = RaycastInflatedAxisAlignedBoundingBox(
					RightNode.BoundingBoxMinimum,
					RightNode.BoundingBoxMaximum,
					BroadPhaseRadius,
					OriginVector,
					DeltaVector,
					BestTime
				)
			end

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

	return BestHit
end

local function ConservativeAdvanceShapeCast(
	MovingShape : ShapeModule.Shape,
	Delta : Vector3,
	TargetShape : ShapeModule.Shape
) : (boolean, number?, Vector3?, Vector3?, Vector3?, boolean)
	local InitialResult : CollisionResult = Collision.TestShapeAgainstShapeResult(MovingShape, TargetShape)
	if InitialResult.Hit then
		return true, 0, InitialResult.Normal, InitialResult.ContactA, InitialResult.ContactB, true
	end

	local DeltaVector : vector = ToNativeVector(Delta)
	local DeltaMagnitude : number = vector_magnitude(DeltaVector)
	if DeltaMagnitude <= 1e-12 then
		return false, nil, nil, nil, nil, false
	end

	local StartCoordinateFrame : CFrame = MovingShape.CoordinateFrame
	local MutableShape : ShapeModule.Shape = CloneShape(MovingShape)
	local MutableDynamic : any = MutableShape
	local Time : number = 0

	for _ = 1, SHAPE_CAST_MAX_ITERATIONS do
		local Hit : boolean, Separation : number, NormalVector : vector?, ClosestA : vector?, ClosestB : vector? =
			ConvexSolver.DistancePrimitives(MutableShape.Kind, MutableShape, TargetShape.Kind, TargetShape)

		if Hit then
			local ResultData : CollisionResult = Collision.TestShapeAgainstShapeResult(MutableShape, TargetShape)
			if ResultData.Hit then
				return true, Time, ResultData.Normal, ResultData.ContactA, ResultData.ContactB, false
			end

			local DistanceNormal : Vector3? = GetShapeCastDistanceNormal(NormalVector, MutableShape, TargetShape)
			return true,
				Time,
				DistanceNormal,
				if ClosestA == nil then nil else ToVector3(ClosestA),
				if ClosestB == nil then nil else ToVector3(ClosestB),
				false
		end

		if Separation <= SHAPE_CAST_DISTANCE_EPSILON then
			local DistanceNormal : Vector3? = GetShapeCastDistanceNormal(NormalVector, MutableShape, TargetShape)
			return true,
				Time,
				DistanceNormal,
				if ClosestA == nil then nil else ToVector3(ClosestA),
				if ClosestB == nil then nil else ToVector3(ClosestB),
				false
		end

		if NormalVector == nil then
			return false, nil, nil, nil, nil, false
		end

		local MotionProjection : number = -vector_dot(NormalVector, DeltaVector)
		if MotionProjection <= SHAPE_CAST_PROJECTION_EPSILON then
			return false, nil, nil, nil, nil, false
		end

		local AdvanceTime : number = Separation / MotionProjection
		if AdvanceTime <= SHAPE_CAST_ADVANCE_EPSILON then
			local DistanceNormal : Vector3? = GetShapeCastDistanceNormal(NormalVector, MutableShape, TargetShape)
			return true,
				Time,
				DistanceNormal,
				if ClosestA == nil then nil else ToVector3(ClosestA),
				if ClosestB == nil then nil else ToVector3(ClosestB),
				false
		end

		local NextTime : number = Time + AdvanceTime
		if NextTime > 1 + SHAPE_CAST_TIME_EPSILON then
			return false, nil, nil, nil, nil, false
		end

		Time = clamp(NextTime, 0, 1)
		MutableDynamic:UpdateCoordinateFrame(StartCoordinateFrame + Delta * Time)
	end

	return false, nil, nil, nil, nil, false
end

function Collision.TestConvexShapes(ShapeA : ShapeModule.Shape, ShapeB : ShapeModule.Shape) : boolean
	local CombinedBoundingRadius : number = ShapeA.BoundingRadius + ShapeB.BoundingRadius
	if DistanceSquaredBetweenPoints(ShapeA.Position, ShapeB.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	return ConvexSolver.TestPrimitives(ShapeA.Kind, ShapeA, ShapeB.Kind, ShapeB)
end

function Collision.TestConvexShapesResult(ShapeA : ShapeModule.Shape, ShapeB : ShapeModule.Shape) : CollisionResult
	return ResultFromConvexPrimitivePair(
		ShapeA.Kind,
		ShapeA,
		ShapeB.Kind,
		ShapeB,
		ShapeA.Position,
		ShapeB.Position
	)
end

function Collision.TestShapeAgainstShape(ShapeA : ShapeModule.Shape, ShapeB : ShapeModule.Shape) : boolean
	return ShapeModule.TestShapeAgainstShape(ShapeA, ShapeB)
end

function Collision.TestShapeAgainstShapeResult(ShapeA : ShapeModule.Shape, ShapeB : ShapeModule.Shape) : CollisionResult
	local ResultData = ShapeModule.TestShapeAgainstShapeResult(ShapeA, ShapeB)
	if ResultData == nil then
		return CollisionResult.Miss()
	end

	return ResultData :: CollisionResult
end

function Collision.TestBoxAgainstBox(BoxA : Box, BoxB : Box) : boolean
	local Offset : vector = BoxA.PositionVec - BoxB.PositionVec
	local CombinedRadius : number = BoxA.BoundingRadius + BoxB.BoundingRadius
	if vector_dot(Offset, Offset) > CombinedRadius * CombinedRadius then
		return false
	end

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
	local LocalPoint : Vector3 = PointToObjectSpaceSingle(TargetBox.CoordinateFrame, Point)
	local HalfSize : Vector3 = TargetBox.HalfSize

	return abs(LocalPoint.X) <= HalfSize.X
		and abs(LocalPoint.Y) <= HalfSize.Y
		and abs(LocalPoint.Z) <= HalfSize.Z
end

function Collision.TestSphereAgainstBox(Center : Vector3, Radius : number, TargetBox : Box) : boolean
	local LocalPoint : Vector3 = PointToObjectSpaceSingle(TargetBox.CoordinateFrame, Center)
	local HalfSize : Vector3 = TargetBox.HalfSize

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
	local LocalOrigin : Vector3 = PointToObjectSpaceSingle(TargetBox.CoordinateFrame, Origin)
	local LocalDirection : Vector3 = VectorToObjectSpaceSingle(TargetBox.CoordinateFrame, Direction)
	local HalfSize : Vector3 = TargetBox.HalfSize

	local TMinimum : number = -huge
	local TMaximum : number = huge

	local Epsilon : number = 1e-8
	local DirectionMagSq : number = LocalDirection.X * LocalDirection.X
		+ LocalDirection.Y * LocalDirection.Y
		+ LocalDirection.Z * LocalDirection.Z
	if DirectionMagSq <= Epsilon * Epsilon then
		return nil
	end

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
	local CombinedBoundingRadius : number = CapsuleA.BoundingRadius + CapsuleB.BoundingRadius
	if DistanceSquaredBetweenPoints(CapsuleA.Position, CapsuleB.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false, 0, nil, CapsuleA.Position, CapsuleB.Position
	end

	local ClosestPointA : Vector3, ClosestPointB : Vector3 = GeometryUtilities.ClosestPointsOnTwoSegments(
		CapsuleA.PointA,
		CapsuleA.PointB,
		CapsuleB.PointA,
		CapsuleB.PointB
	)

	local Difference : vector = ToNativeVector(ClosestPointB - ClosestPointA)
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
		local DirectionAToB : Vector3 = CapsuleB.Position - CapsuleA.Position
		if DirectionAToB.Magnitude > 1e-8 then
			SeparationAxis = DirectionAToB.Unit
		else
			SeparationAxis = Vector3_yAxis
		end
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

	return ConvexSolver.TestPrimitives("Capsule", TargetCapsule, "Box", TargetBox)
end

function Collision.TestCylinderAgainstCylinder(CylinderA : Cylinder, CylinderB : Cylinder) : boolean
	local CombinedBoundingRadius : number = CylinderA.BoundingRadius + CylinderB.BoundingRadius
	if DistanceSquaredBetweenPoints(CylinderA.Position, CylinderB.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	return ConvexSolver.TestPrimitives("Cylinder", CylinderA, "Cylinder", CylinderB)
end

function Collision.TestCylinderAgainstCapsule(TargetCylinder : Cylinder, TargetCapsule : Capsule) : boolean
	local CombinedBoundingRadius : number = TargetCylinder.BoundingRadius + TargetCapsule.BoundingRadius
	if DistanceSquaredBetweenPoints(TargetCylinder.Position, TargetCapsule.Position) > CombinedBoundingRadius * CombinedBoundingRadius then
		return false
	end

	return ConvexSolver.TestPrimitives("Cylinder", TargetCylinder, "Capsule", TargetCapsule)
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

	return ConvexSolver.TestPrimitives("Cylinder", TargetCylinder, "Box", TargetBox)
end

function Collision.TestCylinderAgainstCylinderWithPenetration(
	CylinderA : Cylinder,
	CylinderB : Cylinder
) : (boolean, number, Vector3?, Vector3, Vector3)
	local ResultData : CollisionResult = ResultFromConvexPrimitivePair(
		"Cylinder",
		CylinderA,
		"Cylinder",
		CylinderB,
		CylinderA.Position,
		CylinderB.Position
	)

	if not ResultData.Hit then
		return false, 0, nil, Vector3_zero, Vector3_zero
	end

	return true,
		ResultData.Depth :: number,
		ResultData.Normal,
		ResultData.ContactA or Vector3_zero,
		ResultData.ContactB or Vector3_zero
end

function Collision.RaycastAgainstCapsule(
	Origin : Vector3,
	Direction : Vector3,
	TargetCapsule : Capsule
) : number?
	local SegmentA : Vector3 = TargetCapsule.PointA
	local SegmentB : Vector3 = TargetCapsule.PointB
	local Radius : number = TargetCapsule.Radius

	local DirVec : vector = ToNativeVector(Direction)
	local DirMagSq : number = vector_dot(DirVec, DirVec)
	if DirMagSq <= 1e-12 then
		return nil
	end

	local SegmentDir : vector = ToNativeVector(SegmentB - SegmentA)
	local SegmentLengthSq : number = vector_dot(SegmentDir, SegmentDir)

	if SegmentLengthSq < 1e-8 then
		local ToSphere : vector = ToNativeVector(Origin - SegmentA)
		local A : number = DirMagSq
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

		if T1 >= 0 then
			local HitPoint : Vector3 = Origin + Direction * T1
			local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
			local Proj : number = vector_dot(HitVec, SegmentUnit)

			if Proj >= 0 and Proj <= SegmentLength then
				BestT = T1
			end
		end

		if T2 >= 0 then
			local HitPoint : Vector3 = Origin + Direction * T2
			local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
			local Proj : number = vector_dot(HitVec, SegmentUnit)

			if Proj >= 0 and Proj <= SegmentLength and (BestT == nil or T2 < BestT) then
				BestT = T2
			end
		end
	end

	do
		local A2 : number = DirMagSq

		do
			local CapCenter : Vector3 = SegmentA
			local ToCap : vector = ToNativeVector(Origin - CapCenter)
			local B2 : number = 2 * vector_dot(ToCap, DirVec)
			local C2 : number = vector_dot(ToCap, ToCap) - Radius * Radius

			local Disc2 : number = B2 * B2 - 4 * A2 * C2
			if Disc2 >= 0 then
				local SqrtDisc2 : number = sqrt(Disc2)
				local CandidateT1 : number = (-B2 - SqrtDisc2) / (2 * A2)
				local CandidateT2 : number = (-B2 + SqrtDisc2) / (2 * A2)

				if CandidateT1 >= 0 then
					local HitPoint : Vector3 = Origin + Direction * CandidateT1
					local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
					local Proj : number = vector_dot(HitVec, SegmentUnit)

					if Proj <= 0 and (BestT == nil or CandidateT1 < BestT) then
						BestT = CandidateT1
					end
				end

				if CandidateT2 >= 0 then
					local HitPoint : Vector3 = Origin + Direction * CandidateT2
					local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
					local Proj : number = vector_dot(HitVec, SegmentUnit)

					if Proj <= 0 and (BestT == nil or CandidateT2 < BestT) then
						BestT = CandidateT2
					end
				end
			end
		end

		do
			local CapCenter : Vector3 = SegmentB
			local ToCap : vector = ToNativeVector(Origin - CapCenter)
			local B2 : number = 2 * vector_dot(ToCap, DirVec)
			local C2 : number = vector_dot(ToCap, ToCap) - Radius * Radius

			local Disc2 : number = B2 * B2 - 4 * A2 * C2
			if Disc2 >= 0 then
				local SqrtDisc2 : number = sqrt(Disc2)
				local CandidateT1 : number = (-B2 - SqrtDisc2) / (2 * A2)
				local CandidateT2 : number = (-B2 + SqrtDisc2) / (2 * A2)

				if CandidateT1 >= 0 then
					local HitPoint : Vector3 = Origin + Direction * CandidateT1
					local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
					local Proj : number = vector_dot(HitVec, SegmentUnit)

					if Proj >= SegmentLength and (BestT == nil or CandidateT1 < BestT) then
						BestT = CandidateT1
					end
				end

				if CandidateT2 >= 0 then
					local HitPoint : Vector3 = Origin + Direction * CandidateT2
					local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
					local Proj : number = vector_dot(HitVec, SegmentUnit)

					if Proj >= SegmentLength and (BestT == nil or CandidateT2 < BestT) then
						BestT = CandidateT2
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
	local AxisDir : vector = TargetCylinder.AxisDirectionVec
	local Height : number = TargetCylinder.Height

	local BestT : number? = nil

	local AO : vector = ToNativeVector(Origin - SegmentA)
	local DirVec : vector = ToNativeVector(Direction)
	local DirMagSq : number = vector_dot(DirVec, DirVec)
	if DirMagSq <= 1e-12 then
		return nil
	end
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

		if T1 >= 0 then
			local HitPoint : Vector3 = Origin + Direction * T1
			local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
			local Proj : number = vector_dot(HitVec, AxisDir)

			if Proj >= 0 and Proj <= Height then
				BestT = T1
			end
		end

		if T2 >= 0 then
			local HitPoint : Vector3 = Origin + Direction * T2
			local HitVec : vector = ToNativeVector(HitPoint - SegmentA)
			local Proj : number = vector_dot(HitVec, AxisDir)

			if Proj >= 0 and Proj <= Height and (BestT == nil or T2 < BestT) then
				BestT = T2
			end
		end
	end

	do
		do
			local CapCenter : Vector3 = SegmentA
			local CapNormal : vector = -AxisDir
			local Denom : number = vector_dot(DirVec, CapNormal)

			if abs(Denom) > 1e-8 then
				local ToPlane : vector = ToNativeVector(CapCenter - Origin)
				local T : number = vector_dot(ToPlane, CapNormal) / Denom

				if T >= 0 then
					local HitPoint : Vector3 = Origin + Direction * T
					local ToHit : vector = ToNativeVector(HitPoint - CapCenter)
					local DistFromCenterSq : number = vector_dot(ToHit, ToHit)

					if DistFromCenterSq <= Radius * Radius and (BestT == nil or T < BestT) then
						BestT = T
					end
				end
			end
		end

		do
			local CapCenter : Vector3 = SegmentB
			local CapNormal : vector = AxisDir
			local Denom : number = vector_dot(DirVec, CapNormal)

			if abs(Denom) > 1e-8 then
				local ToPlane : vector = ToNativeVector(CapCenter - Origin)
				local T : number = vector_dot(ToPlane, CapNormal) / Denom

				if T >= 0 then
					local HitPoint : Vector3 = Origin + Direction * T
					local ToHit : vector = ToNativeVector(HitPoint - CapCenter)
					local DistFromCenterSq : number = vector_dot(ToHit, ToHit)

					if DistFromCenterSq <= Radius * Radius and (BestT == nil or T < BestT) then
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
	local AMin : Vector3 = QueryBox.AABBMin
	local AMax : Vector3 = QueryBox.AABBMax

	local Minimum : vector = vector_create(AMin.X, AMin.Y, AMin.Z)
	local Maximum : vector = vector_create(AMax.X, AMax.Y, AMax.Z)

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

function Collision.QueryBoundingVolumeHierarchyBroadPhase<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryBox : Box
) : { DataType }
	return Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
end

function Collision.QueryBoundingVolumeHierarchyExact<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryBox : Box,
	GetBoxFromData : (DataType) -> Box
) : { DataType }
	local Candidates : { DataType } = Collision.QueryBoundingVolumeHierarchy(Hierarchy, QueryBox)
	local Results : { DataType } = table_create(#Candidates) :: { DataType }
	local ResultCount : number = 0

	for _, Candidate in Candidates do
		local CandidateBox : Box = GetBoxFromData(Candidate)
		if Collision.TestBoxAgainstBox(QueryBox, CandidateBox) then
			ResultCount += 1
			Results[ResultCount] = Candidate
		end
	end

	return Results
end

function Collision.QueryBoundingVolumeHierarchyExactBoxBox(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	QueryBox : Box
) : { Box }
	local AMin : Vector3 = QueryBox.AABBMin
	local AMax : Vector3 = QueryBox.AABBMax

	local QMin : vector = vector_create(AMin.X, AMin.Y, AMin.Z)
	local QMax : vector = vector_create(AMax.X, AMax.Y, AMax.Z)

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

function Collision.QueryBoundingVolumeHierarchyWithSphereBroadPhase<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Center : Vector3,
	Radius : number
) : { DataType }
	return Collision.QueryBoundingVolumeHierarchyWithSphere(Hierarchy, Center, Radius)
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
	if vector_dot(DirectionVector, DirectionVector) <= 1e-12 then
		return nil
	end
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

function Collision.QueryBoundingVolumeHierarchyWithCapsuleBroadPhase<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCapsule : Capsule
) : { DataType }
	return Collision.QueryBoundingVolumeHierarchyWithCapsule(Hierarchy, QueryCapsule)
end

function Collision.QueryBoundingVolumeHierarchyWithCylinder<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCylinder : Cylinder
) : { DataType }
	local Center : Vector3 = QueryCylinder.Position
	local Axis : Vector3 = QueryCylinder.AxisDirection
	local HalfHeight : number = QueryCylinder.Height * 0.5
	local Radius : number = QueryCylinder.Radius

	local UX : number = Axis.X
	local UY : number = Axis.Y
	local UZ : number = Axis.Z

	local ExtX : number = abs(UX) * HalfHeight + Radius * sqrt(max(0, 1 - UX * UX))
	local ExtY : number = abs(UY) * HalfHeight + Radius * sqrt(max(0, 1 - UY * UY))
	local ExtZ : number = abs(UZ) * HalfHeight + Radius * sqrt(max(0, 1 - UZ * UZ))

	local MinX : number = Center.X - ExtX
	local MinY : number = Center.Y - ExtY
	local MinZ : number = Center.Z - ExtZ
	local MaxX : number = Center.X + ExtX
	local MaxY : number = Center.Y + ExtY
	local MaxZ : number = Center.Z + ExtZ

	local Minimum : vector = vector_create(MinX, MinY, MinZ)
	local Maximum : vector = vector_create(MaxX, MaxY, MaxZ)

	return BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(Hierarchy, Minimum, Maximum)
end

function Collision.QueryBoundingVolumeHierarchyWithCylinderBroadPhase<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QueryCylinder : Cylinder
) : { DataType }
	return Collision.QueryBoundingVolumeHierarchyWithCylinder(Hierarchy, QueryCylinder)
end

function Collision.TestSphereAgainstSphere(SphereA : Sphere, SphereB : Sphere) : boolean
	local DistanceSquared : number = DistanceSquaredBetweenPoints(SphereA.Position, SphereB.Position)
	local CombinedRadius : number = SphereA.Radius + SphereB.Radius
	return DistanceSquared <= CombinedRadius * CombinedRadius
end

function Collision.TestSphereAgainstBoxTyped(TargetSphere : Sphere, TargetBox : Box) : boolean
	return Collision.TestSphereAgainstBox(TargetSphere.Position, TargetSphere.Radius, TargetBox)
end

function Collision.TestBoxAgainstSphere(TargetBox : Box, TargetSphere : Sphere) : boolean
	return Collision.TestSphereAgainstBoxTyped(TargetSphere, TargetBox)
end

function Collision.TestSphereAgainstCapsule(TargetSphere : Sphere, TargetCapsule : Capsule) : boolean
	return Collision.TestCapsuleAgainstSphere(TargetCapsule, TargetSphere.Position, TargetSphere.Radius)
end

function Collision.TestBoxAgainstCapsule(TargetBox : Box, TargetCapsule : Capsule) : boolean
	return Collision.TestCapsuleAgainstBox(TargetCapsule, TargetBox)
end

function Collision.TestSphereAgainstCylinder(TargetSphere : Sphere, TargetCylinder : Cylinder) : boolean
	return Collision.TestCylinderAgainstSphere(TargetCylinder, TargetSphere.Position, TargetSphere.Radius)
end

function Collision.TestCapsuleAgainstCylinder(TargetCapsule : Capsule, TargetCylinder : Cylinder) : boolean
	return Collision.TestCylinderAgainstCapsule(TargetCylinder, TargetCapsule)
end

function Collision.TestBoxAgainstCylinder(TargetBox : Box, TargetCylinder : Cylinder) : boolean
	return Collision.TestCylinderAgainstBox(TargetCylinder, TargetBox)
end

function Collision.RaycastAgainstSphere(Origin : Vector3, Direction : Vector3, TargetSphere : Sphere) : number?
	local ToSphere : vector = ToNativeVector(Origin - TargetSphere.Position)
	local DirVec : vector = ToNativeVector(Direction)
	local A : number = vector_dot(DirVec, DirVec)
	if A <= 1e-12 then
		return nil
	end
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

function Collision.TestSphereAgainstSphereResult(SphereA : Sphere, SphereB : Sphere) : CollisionResult
	local DX : number = SphereB.Position.X - SphereA.Position.X
	local DY : number = SphereB.Position.Y - SphereA.Position.Y
	local DZ : number = SphereB.Position.Z - SphereA.Position.Z
	local DistanceSquared : number = DX * DX + DY * DY + DZ * DZ
	local CombinedRadius : number = SphereA.Radius + SphereB.Radius

	if DistanceSquared > CombinedRadius * CombinedRadius then
		return CollisionResult.Miss()
	end

	local Distance : number = sqrt(DistanceSquared)
	local Normal : Vector3
	if Distance > 1e-8 then
		Normal = Vector3_new(DX / Distance, DY / Distance, DZ / Distance)
	else
		Normal = Vector3_xAxis
	end

	return CollisionResult.FromHit(
		CombinedRadius - Distance,
		Normal,
		SphereA.Position + Normal * SphereA.Radius,
		SphereB.Position - Normal * SphereB.Radius
	)
end

function Collision.TestBoxAgainstBoxResult(BoxA : Box, BoxB : Box) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Box",
		BoxA,
		"Box",
		BoxB,
		BoxA.Position,
		BoxB.Position
	)
end

function Collision.TestCapsuleAgainstCapsuleResult(CapsuleA : Capsule, CapsuleB : Capsule) : CollisionResult
	local Hit : boolean, Depth : number, Normal : Vector3?, ContactA : Vector3, ContactB : Vector3 =
		Collision.TestCapsuleAgainstCapsuleWithPenetration(CapsuleA, CapsuleB)
	if not Hit then
		return CollisionResult.Miss()
	end
	return CollisionResult.FromHit(Depth, Normal, ContactA, ContactB)
end

function Collision.TestSphereAgainstBoxResult(TargetSphere : Sphere, TargetBox : Box) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Sphere",
		TargetSphere,
		"Box",
		TargetBox,
		TargetSphere.Position,
		TargetBox.Position
	)
end

function Collision.TestBoxAgainstSphereResult(TargetBox : Box, TargetSphere : Sphere) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Box",
		TargetBox,
		"Sphere",
		TargetSphere,
		TargetBox.Position,
		TargetSphere.Position
	)
end

function Collision.TestSphereAgainstCapsuleResult(TargetSphere : Sphere, TargetCapsule : Capsule) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Sphere",
		TargetSphere,
		"Capsule",
		TargetCapsule,
		TargetSphere.Position,
		TargetCapsule.Position
	)
end

function Collision.TestCapsuleAgainstSphereResult(TargetCapsule : Capsule, TargetSphere : Sphere) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Capsule",
		TargetCapsule,
		"Sphere",
		TargetSphere,
		TargetCapsule.Position,
		TargetSphere.Position
	)
end

function Collision.TestCapsuleAgainstBoxResult(TargetCapsule : Capsule, TargetBox : Box) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Capsule",
		TargetCapsule,
		"Box",
		TargetBox,
		TargetCapsule.Position,
		TargetBox.Position
	)
end

function Collision.TestBoxAgainstCapsuleResult(TargetBox : Box, TargetCapsule : Capsule) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Box",
		TargetBox,
		"Capsule",
		TargetCapsule,
		TargetBox.Position,
		TargetCapsule.Position
	)
end

function Collision.TestCylinderAgainstCapsuleResult(TargetCylinder : Cylinder, TargetCapsule : Capsule) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Cylinder",
		TargetCylinder,
		"Capsule",
		TargetCapsule,
		TargetCylinder.Position,
		TargetCapsule.Position
	)
end

function Collision.TestCapsuleAgainstCylinderResult(TargetCapsule : Capsule, TargetCylinder : Cylinder) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Capsule",
		TargetCapsule,
		"Cylinder",
		TargetCylinder,
		TargetCapsule.Position,
		TargetCylinder.Position
	)
end

function Collision.TestSphereAgainstCylinderResult(TargetSphere : Sphere, TargetCylinder : Cylinder) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Sphere",
		TargetSphere,
		"Cylinder",
		TargetCylinder,
		TargetSphere.Position,
		TargetCylinder.Position
	)
end

function Collision.TestCylinderAgainstSphereResult(TargetCylinder : Cylinder, TargetSphere : Sphere) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Cylinder",
		TargetCylinder,
		"Sphere",
		TargetSphere,
		TargetCylinder.Position,
		TargetSphere.Position
	)
end

function Collision.TestCylinderAgainstBoxResult(TargetCylinder : Cylinder, TargetBox : Box) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Cylinder",
		TargetCylinder,
		"Box",
		TargetBox,
		TargetCylinder.Position,
		TargetBox.Position
	)
end

function Collision.TestBoxAgainstCylinderResult(TargetBox : Box, TargetCylinder : Cylinder) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Box",
		TargetBox,
		"Cylinder",
		TargetCylinder,
		TargetBox.Position,
		TargetCylinder.Position
	)
end

function Collision.TestCylinderAgainstCylinderResult(CylinderA : Cylinder, CylinderB : Cylinder) : CollisionResult
	return ResultFromConvexPrimitivePair(
		"Cylinder",
		CylinderA,
		"Cylinder",
		CylinderB,
		CylinderA.Position,
		CylinderB.Position
	)
end

function Collision.QueryBoundingVolumeHierarchyWithSphereTyped<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	QuerySphere : Sphere
) : { DataType }
	return Collision.QueryBoundingVolumeHierarchyWithSphere(Hierarchy, QuerySphere.Position, QuerySphere.Radius)
end

function Collision.RaycastAllAgainstBoundingVolumeHierarchy<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	Origin : Vector3,
	Direction : Vector3,
	MaximumDistance : number?
) : { RaycastHit<DataType> }
	local OriginVector : vector = ToNativeVector(Origin)
	local DirectionVector : vector = ToNativeVector(Direction)
	if vector_dot(DirectionVector, DirectionVector) <= 1e-12 then
		return table_create(0) :: { RaycastHit<DataType> }
	end
	return BoundingVolumeHierarchy.RaycastAll(Hierarchy, OriginVector, DirectionVector, MaximumDistance)
end

local function ShapeCastAgainstBoundingVolumeHierarchyInternal<DataType>(
	Hierarchy : BoundingVolumeHierarchy<DataType>,
	MovingShape : ShapeModule.Shape,
	Delta : Vector3,
	GetShapeFromData : (DataType) -> ShapeModule.Shape,
	IgnoreData : DataType?
) : ShapeCastHit<DataType>?
	local DeltaMagnitude : number = Delta.Magnitude
	local SweepMinimum : vector, SweepMaximum : vector = GetSweptShapeAABB(MovingShape, Delta)
	local Candidates : { DataType } = BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(
		Hierarchy,
		SweepMinimum,
		SweepMaximum
	)

	local BestHit : ShapeCastHit<DataType>? = nil

	for Index : number = 1, #Candidates do
		local Candidate : DataType = Candidates[Index]
		if IgnoreData ~= nil and Candidate == IgnoreData then
			continue
		end

		local CandidateShape : ShapeModule.Shape = GetShapeFromData(Candidate)
		local Hit : boolean, Time : number?, Normal : Vector3?, ContactA : Vector3?, ContactB : Vector3?, StartedOverlapping : boolean =
			ConservativeAdvanceShapeCast(MovingShape, Delta, CandidateShape)

		if Hit and Time ~= nil then
			local CandidateHit : ShapeCastHit<DataType> = BuildShapeCastHit(
				Candidate,
				Time,
				DeltaMagnitude,
				Normal,
				ContactA,
				ContactB,
				StartedOverlapping
			)

			if IsBetterShapeCastHit(CandidateHit, BestHit) then
				BestHit = CandidateHit
			end
		end
	end

	return BestHit
end

function Collision.ShapeCastAgainstBoundingVolumeHierarchy(
	Hierarchy : BoundingVolumeHierarchy<any>,
	MovingShape : ShapeModule.Shape,
	Delta : Vector3,
	GetShapeFromData : (any) -> ShapeModule.Shape,
	IgnoreData : any?
) : ShapeCastHit<any>?
	return ShapeCastAgainstBoundingVolumeHierarchyInternal(
		Hierarchy,
		MovingShape,
		Delta,
		GetShapeFromData,
		IgnoreData
	)
end

local function ShapeCastAgainstBoundingVolumeHierarchyBoxData(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	MovingShape : ShapeModule.Shape,
	Delta : Vector3,
	IgnoreBox : Box?
) : ShapeCastHit<Box>?
	local DeltaMagnitude : number = Delta.Magnitude
	local SweepMinimum : vector, SweepMaximum : vector = GetSweptShapeAABB(MovingShape, Delta)
	local Candidates : { Box } = BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(
		Hierarchy,
		SweepMinimum,
		SweepMaximum
	)

	local BestHit : ShapeCastHit<Box>? = nil

	for Index : number = 1, #Candidates do
		local Candidate : Box = Candidates[Index]
		if IgnoreBox ~= nil and Candidate == IgnoreBox then
			continue
		end

		local CandidateShape : ShapeModule.BoxShape = AsBoxShape(Candidate)
		local Hit : boolean, Time : number?, Normal : Vector3?, ContactA : Vector3?, ContactB : Vector3?, StartedOverlapping : boolean =
			ConservativeAdvanceShapeCast(MovingShape, Delta, CandidateShape)

		if Hit and Time ~= nil then
			local CandidateHit : ShapeCastHit<Box> = BuildShapeCastHit(
				Candidate,
				Time,
				DeltaMagnitude,
				Normal,
				ContactA,
				ContactB,
				StartedOverlapping
			)

			if IsBetterShapeCastHit(CandidateHit, BestHit) then
				BestHit = CandidateHit
			end
		end
	end

	return BestHit
end

function Collision.ShapeCastAgainstBoundingVolumeHierarchyBoxes(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	MovingShape : ShapeModule.Shape,
	Delta : Vector3,
	IgnoreBox : Box?
) : ShapeCastHit<Box>?
	if MovingShape.Kind == "Sphere" then
		return SphereCastAgainstBoundingVolumeHierarchyBoxesInternal(
			Hierarchy,
			MovingShape :: Sphere,
			Delta,
			IgnoreBox
		)
	elseif MovingShape.Kind == "Capsule" then
		return CapsuleCastAgainstBoundingVolumeHierarchyBoxesInternal(
			Hierarchy,
			MovingShape :: Capsule,
			Delta,
			IgnoreBox
		)
	end

	return ShapeCastAgainstBoundingVolumeHierarchyBoxData(Hierarchy, MovingShape, Delta, IgnoreBox)
end

function Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	MovingSphere : Sphere,
	Delta : Vector3,
	IgnoreBox : Box?
) : ShapeCastHit<Box>?
	return SphereCastAgainstBoundingVolumeHierarchyBoxesInternal(
		Hierarchy,
		MovingSphere,
		Delta,
		IgnoreBox
	)
end

function Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
	Hierarchy : BoundingVolumeHierarchy<Box>,
	MovingCapsule : Capsule,
	Delta : Vector3,
	IgnoreBox : Box?
) : ShapeCastHit<Box>?
	return CapsuleCastAgainstBoundingVolumeHierarchyBoxesInternal(
		Hierarchy,
		MovingCapsule,
		Delta,
		IgnoreBox
	)
end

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

ShapeModule.SetResultDispatch({
	Box = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestBoxAgainstBoxResult(A :: Box, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestBoxAgainstCapsuleResult(A :: Box, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestBoxAgainstCylinderResult(A :: Box, B :: Cylinder)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestBoxAgainstSphereResult(A :: Box, B :: Sphere)
		end,
	},
	Capsule = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCapsuleAgainstBoxResult(A :: Capsule, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCapsuleAgainstCapsuleResult(A :: Capsule, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCapsuleAgainstCylinderResult(A :: Capsule, B :: Cylinder)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCapsuleAgainstSphereResult(A :: Capsule, B :: Sphere)
		end,
	},
	Cylinder = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCylinderAgainstBoxResult(A :: Cylinder, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCylinderAgainstCapsuleResult(A :: Cylinder, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCylinderAgainstCylinderResult(A :: Cylinder, B :: Cylinder)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestCylinderAgainstSphereResult(A :: Cylinder, B :: Sphere)
		end,
	},
	Sphere = {
		Box      = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestSphereAgainstBoxResult(A :: Sphere, B :: Box)
		end,
		Capsule  = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestSphereAgainstCapsuleResult(A :: Sphere, B :: Capsule)
		end,
		Cylinder = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestSphereAgainstCylinderResult(A :: Sphere, B :: Cylinder)
		end,
		Sphere   = function(A : ShapeModule.Shape, B : ShapeModule.Shape)
			return Collision.TestSphereAgainstSphereResult(A :: Sphere, B :: Sphere)
		end,
	},
})

return Collision
