--!strict
--!optimize 2
--!native

local abs : (number) -> number = math.abs
local table_create = table.create

local vector_dot : (vector, vector) -> number = vector.dot
local vector_cross : (vector, vector) -> vector = vector.cross
local vector_create : (number, number, number) -> vector = vector.create
local vector_magnitude : (vector) -> number = vector.magnitude

local EPSILON : number = 1e-8
local CONVEX_MAX_ITERATIONS : number = 64
local POLYTOPE_MAX_ITERATIONS : number = 64
local POLYTOPE_TOLERANCE : number = 1e-6
local ZERO_VECTOR : vector = vector_create(0, 0, 0)

local SUPPORT_MODE_FUNCTIONS : number = 1
local SUPPORT_MODE_PRIMITIVES : number = 2

export type SupportFunction = (Direction : vector) -> vector

export type PrimitiveKind = "Box" | "Capsule" | "Cylinder" | "Sphere"

export type SupportPoint = {
	Point : vector,
	PointA : vector,
	PointB : vector,
}

export type IntersectionResult = {
	Intersecting : boolean,
	Simplex : { SupportPoint },
}

export type ManifoldResult = {
	Depth : number,
	Normal : vector,
	ContactA : vector,
	ContactB : vector,
}

export type GJKResult = IntersectionResult
export type EPAResult = ManifoldResult

type BoxPrimitive = {
	PositionVec : vector,
	XAxis : vector,
	YAxis : vector,
	ZAxis : vector,
	HalfSize : Vector3,
}

type CapsulePrimitive = {
	PointA : Vector3,
	PointB : Vector3,
	PointAVec : vector?,
	PointBVec : vector?,
	Radius : number,
}

type CylinderPrimitive = {
	PointA : Vector3,
	PointB : Vector3,
	PointAVec : vector?,
	PointBVec : vector?,
	AxisDirection : Vector3,
	AxisDirectionVec : vector?,
	Radius : number,
}

type SpherePrimitive = {
	Position : Vector3,
	PositionVec : vector?,
	Radius : number,
}

type Primitive = BoxPrimitive | CapsulePrimitive | CylinderPrimitive | SpherePrimitive

type Face = {
	I1 : number,
	I2 : number,
	I3 : number,
	Normal : vector,
	Distance : number,
	HeapIndex : number,
	Order : number,
}

type Edge = {
	Start : number,
	Finish : number,
}

type EpaScratch = {
	SupportPool : { SupportPoint },
	ExpansionSupportPool : { SupportPoint },
	Polytope : { SupportPoint },
	Faces : { Face },
	FaceHeap : { Face },
	FaceHeapCount : number,
	NextFaceOrder : number,
	FacePool : { Face },
	EdgePool : { Edge },
	HorizonEdges : { Edge },
}

type GjkScratch = {
	SupportPool : { SupportPoint },
	Simplex : { SupportPoint },
}

local ConvexSolver = {}

local EpaScratchPool : { EpaScratch } = table_create(4) :: { EpaScratch }
local GjkScratchPool : { GjkScratch } = table_create(8) :: { GjkScratch }

local function ToNativeVector(Value : Vector3) : vector
	return vector_create(Value.X, Value.Y, Value.Z)
end

local function TripleProduct(A : vector, B : vector, C : vector) : vector
	return vector_cross(vector_cross(A, B), C)
end

local function IsNearZero(Value : vector) : boolean
	return vector_dot(Value, Value) <= EPSILON * EPSILON
end

local function SameDirection(A : vector, B : vector) : boolean
	return vector_dot(A, B) > 0
end

local function AnyPerpendicular(Direction : vector) : vector
	local Basis : vector = if abs(Direction.x) < 0.57735 then vector_create(1, 0, 0) else vector_create(0, 1, 0)
	local Perpendicular : vector = vector_cross(Direction, Basis)
	if IsNearZero(Perpendicular) then
		Perpendicular = vector_cross(Direction, vector_create(0, 0, 1))
	end
	return Perpendicular
end

local function GetPrimitiveCenter(Kind : PrimitiveKind, P : Primitive) : vector
	if Kind == "Box" then
		return (P :: BoxPrimitive).PositionVec
	elseif Kind == "Sphere" then
		local S : SpherePrimitive = P :: SpherePrimitive
		return S.PositionVec or ToNativeVector(S.Position)
	elseif Kind == "Capsule" then
		local C : CapsulePrimitive = P :: CapsulePrimitive
		local A : vector = C.PointAVec or ToNativeVector(C.PointA)
		local B : vector = C.PointBVec or ToNativeVector(C.PointB)
		return (A + B) * 0.5
	else
		local C : CylinderPrimitive = P :: CylinderPrimitive
		local A : vector = C.PointAVec or ToNativeVector(C.PointA)
		local B : vector = C.PointBVec or ToNativeVector(C.PointB)
		return (A + B) * 0.5
	end
end

local function GetPointAVector(PrimitiveData : CapsulePrimitive | CylinderPrimitive) : vector
	return PrimitiveData.PointAVec or ToNativeVector(PrimitiveData.PointA)
end

local function GetPointBVector(PrimitiveData : CapsulePrimitive | CylinderPrimitive) : vector
	return PrimitiveData.PointBVec or ToNativeVector(PrimitiveData.PointB)
end

local function GetAxisDirectionVector(PrimitiveData : CylinderPrimitive) : vector
	return PrimitiveData.AxisDirectionVec or ToNativeVector(PrimitiveData.AxisDirection)
end

local function GetPositionVector(PrimitiveData : SpherePrimitive) : vector
	return PrimitiveData.PositionVec or ToNativeVector(PrimitiveData.Position)
end

local function SupportPrimitive(Kind : PrimitiveKind, PrimitiveData : Primitive, Direction : vector) : vector
	if Kind == "Box" then
		local TargetBox : BoxPrimitive = PrimitiveData :: BoxPrimitive
		local HalfSize : Vector3 = TargetBox.HalfSize
		local SupportX : number = if vector_dot(TargetBox.XAxis, Direction) >= 0 then HalfSize.X else -HalfSize.X
		local SupportY : number = if vector_dot(TargetBox.YAxis, Direction) >= 0 then HalfSize.Y else -HalfSize.Y
		local SupportZ : number = if vector_dot(TargetBox.ZAxis, Direction) >= 0 then HalfSize.Z else -HalfSize.Z
		return TargetBox.PositionVec
			+ TargetBox.XAxis * SupportX
			+ TargetBox.YAxis * SupportY
			+ TargetBox.ZAxis * SupportZ
	elseif Kind == "Capsule" then
		local TargetCapsule : CapsulePrimitive = PrimitiveData :: CapsulePrimitive
		local PointA : vector = GetPointAVector(TargetCapsule)
		local PointB : vector = GetPointBVector(TargetCapsule)
		local DotA : number = vector_dot(PointA, Direction)
		local DotB : number = vector_dot(PointB, Direction)
		local BasePoint : vector = if DotA > DotB then PointA else PointB
		local Length : number = vector_magnitude(Direction)

		if Length < EPSILON then
			return BasePoint
		end

		return BasePoint + (Direction / Length) * TargetCapsule.Radius
	elseif Kind == "Cylinder" then
		local TargetCylinder : CylinderPrimitive = PrimitiveData :: CylinderPrimitive
		local AxisDirection : vector = GetAxisDirectionVector(TargetCylinder)
		local AxisProjection : number = vector_dot(Direction, AxisDirection)
		local CapCenter : vector = if AxisProjection >= 0 then GetPointBVector(TargetCylinder) else GetPointAVector(TargetCylinder)
		local Radial : vector = Direction - AxisDirection * AxisProjection
		local RadialLength : number = vector_magnitude(Radial)

		if RadialLength < EPSILON then
			return CapCenter
		end

		return CapCenter + (Radial / RadialLength) * TargetCylinder.Radius
	end

	local TargetSphere : SpherePrimitive = PrimitiveData :: SpherePrimitive
	local Center : vector = GetPositionVector(TargetSphere)
	local Length : number = vector_magnitude(Direction)
	if Length < EPSILON then
		return Center
	end

	return Center + (Direction / Length) * TargetSphere.Radius
end

local function AcquireSupportPoint(SupportPool : { SupportPoint }) : SupportPoint
	local PoolCount : number = #SupportPool
	local Existing : SupportPoint? = SupportPool[PoolCount]
	if Existing then
		SupportPool[PoolCount] = nil :: any
		return Existing
	end

	return {
		Point = ZERO_VECTOR,
		PointA = ZERO_VECTOR,
		PointB = ZERO_VECTOR,
	}
end

local function ReleaseSupportPoint(SupportPool : { SupportPoint }, PointData : SupportPoint)
	SupportPool[#SupportPool + 1] = PointData
end

local function WriteSupportPoint(Out : SupportPoint, PointA : vector, PointB : vector) : SupportPoint
	Out.PointA = PointA
	Out.PointB = PointB
	Out.Point = PointA - PointB
	return Out
end

local function SupportFromFunctions(
	SupportA : SupportFunction,
	SupportB : SupportFunction,
	Direction : vector,
	Out : SupportPoint?
) : SupportPoint
	local PointA : vector = SupportA(Direction)
	local PointB : vector = SupportB(-Direction)
	return WriteSupportPoint(Out or {
		Point = ZERO_VECTOR,
		PointA = ZERO_VECTOR,
		PointB = ZERO_VECTOR,
	}, PointA, PointB)
end

local function SupportFromPrimitives(
	KindA : PrimitiveKind,
	PrimitiveA : Primitive,
	KindB : PrimitiveKind,
	PrimitiveB : Primitive,
	Direction : vector,
	Out : SupportPoint?
) : SupportPoint
	local PointA : vector = SupportPrimitive(KindA, PrimitiveA, Direction)
	local PointB : vector = SupportPrimitive(KindB, PrimitiveB, -Direction)
	return WriteSupportPoint(Out or {
		Point = ZERO_VECTOR,
		PointA = ZERO_VECTOR,
		PointB = ZERO_VECTOR,
	}, PointA, PointB)
end

local function SupportDispatch(
	Mode : number,
	A : SupportFunction | Primitive,
	B : SupportFunction | Primitive,
	Direction : vector,
	KindA : PrimitiveKind?,
	KindB : PrimitiveKind?,
	Out : SupportPoint?
) : SupportPoint
	if Mode == SUPPORT_MODE_FUNCTIONS then
		return SupportFromFunctions(A :: SupportFunction, B :: SupportFunction, Direction, Out)
	end

	return SupportFromPrimitives(KindA :: PrimitiveKind, A :: Primitive, KindB :: PrimitiveKind, B :: Primitive, Direction, Out)
end

local function RecycleSimplexPoints(
	Simplex : { SupportPoint },
	SupportPool : { SupportPoint },
	KeepA : SupportPoint?,
	KeepB : SupportPoint?,
	KeepC : SupportPoint?
)
	for Index : number = 1, #Simplex do
		local PointData : SupportPoint = Simplex[Index]
		if PointData ~= KeepA and PointData ~= KeepB and PointData ~= KeepC then
			ReleaseSupportPoint(SupportPool, PointData)
		end
		Simplex[Index] = nil :: any
	end
end

local function SetSimplexPoint(Simplex : { SupportPoint }, A : SupportPoint, SupportPool : { SupportPoint })
	RecycleSimplexPoints(Simplex, SupportPool, A, nil, nil)
	Simplex[1] = A
end

local function SetSimplexLine(Simplex : { SupportPoint }, B : SupportPoint, A : SupportPoint, SupportPool : { SupportPoint })
	RecycleSimplexPoints(Simplex, SupportPool, B, A, nil)
	Simplex[1] = B
	Simplex[2] = A
end

local function SetSimplexTriangle(Simplex : { SupportPoint }, C : SupportPoint, B : SupportPoint, A : SupportPoint, SupportPool : { SupportPoint })
	RecycleSimplexPoints(Simplex, SupportPool, C, B, A)
	Simplex[1] = C
	Simplex[2] = B
	Simplex[3] = A
end

local function HandleLine(Simplex : { SupportPoint }, SupportPool : { SupportPoint }) : (boolean, vector)
	local B : SupportPoint = Simplex[1]
	local A : SupportPoint = Simplex[2]
	local AB : vector = B.Point - A.Point
	local AO : vector = -A.Point

	if SameDirection(AB, AO) then
		local Perpendicular : vector = TripleProduct(AB, AO, AB)
		if IsNearZero(Perpendicular) then
			return true, Perpendicular
		end

		return false, Perpendicular
	end

	SetSimplexPoint(Simplex, A, SupportPool)
	return IsNearZero(AO), AO
end

local function HandleTriangle(Simplex : { SupportPoint }, Direction : vector, SupportPool : { SupportPoint }) : (boolean, vector)
	local C : SupportPoint = Simplex[1]
	local B : SupportPoint = Simplex[2]
	local A : SupportPoint = Simplex[3]

	local AB : vector = B.Point - A.Point
	local AC : vector = C.Point - A.Point
	local AO : vector = -A.Point
	local ABC : vector = vector_cross(AB, AC)

	local ABCxAC : vector = vector_cross(ABC, AC)
	if SameDirection(ABCxAC, AO) then
		if SameDirection(AC, AO) then
			SetSimplexLine(Simplex, C, A, SupportPool)
			local Perpendicular : vector = TripleProduct(AC, AO, AC)
			if IsNearZero(Perpendicular) then
				return true, Perpendicular
			end

			return false, Perpendicular
		end

		SetSimplexLine(Simplex, B, A, SupportPool)
		return HandleLine(Simplex, SupportPool)
	end

	local ABxABC : vector = vector_cross(AB, ABC)
	if SameDirection(ABxABC, AO) then
		SetSimplexLine(Simplex, B, A, SupportPool)
		return HandleLine(Simplex, SupportPool)
	end

	if SameDirection(ABC, AO) then
		Direction = ABC
	else
		SetSimplexTriangle(Simplex, B, C, A, SupportPool)
		Direction = -ABC
	end

	return IsNearZero(Direction), Direction
end

local function DoSimplex(Simplex : { SupportPoint }, Direction : vector, SupportPool : { SupportPoint }) : (boolean, vector)
	local Count : number = #Simplex

	if Count == 2 then
		return HandleLine(Simplex, SupportPool)
	elseif Count == 3 then
		return HandleTriangle(Simplex, Direction, SupportPool)
	end

	local D : SupportPoint = Simplex[1]
	local C : SupportPoint = Simplex[2]
	local B : SupportPoint = Simplex[3]
	local A : SupportPoint = Simplex[4]

	local AB : vector = B.Point - A.Point
	local AC : vector = C.Point - A.Point
	local AD : vector = D.Point - A.Point
	local AO : vector = -A.Point

	local ABC : vector = vector_cross(AB, AC)
	local ACD : vector = vector_cross(AC, AD)
	local ADB : vector = vector_cross(AD, AB)

	if SameDirection(ABC, AO) then
		SetSimplexTriangle(Simplex, C, B, A, SupportPool)
		return HandleTriangle(Simplex, ABC, SupportPool)
	end

	if SameDirection(ACD, AO) then
		SetSimplexTriangle(Simplex, D, C, A, SupportPool)
		return HandleTriangle(Simplex, ACD, SupportPool)
	end

	if SameDirection(ADB, AO) then
		SetSimplexTriangle(Simplex, B, D, A, SupportPool)
		return HandleTriangle(Simplex, ADB, SupportPool)
	end

	return true, Direction
end

local function ContainsSupportPoint(Simplex : { SupportPoint }, Candidate : SupportPoint) : boolean
	for Index : number = 1, #Simplex do
		local Delta : vector = Simplex[Index].Point - Candidate.Point
		if vector_dot(Delta, Delta) <= EPSILON * EPSILON then
			return true
		end
	end

	return false
end

local function ExpandSimplexToTetrahedron(
	Mode : number,
	A : SupportFunction | Primitive,
	B : SupportFunction | Primitive,
	KindA : PrimitiveKind?,
	KindB : PrimitiveKind?,
	Simplex : { SupportPoint },
	SupportPool : { SupportPoint }
) : boolean
	while #Simplex < 4 do
		local Direction : vector

		if #Simplex == 1 then
			Direction = AnyPerpendicular(Simplex[1].Point)
		elseif #Simplex == 2 then
			Direction = AnyPerpendicular(Simplex[2].Point - Simplex[1].Point)
		else
			local PointA : vector = Simplex[3].Point
			local PointB : vector = Simplex[2].Point
			local PointC : vector = Simplex[1].Point
			Direction = vector_cross(PointB - PointA, PointC - PointA)
			if IsNearZero(Direction) then
				Direction = AnyPerpendicular(PointB - PointA)
			end
		end

		if IsNearZero(Direction) then
			Direction = vector_create(1, 0, 0)
		end

		local Candidate : SupportPoint = SupportDispatch(
			Mode,
			A,
			B,
			Direction,
			KindA,
			KindB,
			AcquireSupportPoint(SupportPool)
		)
		if ContainsSupportPoint(Simplex, Candidate) then
			Candidate = SupportDispatch(Mode, A, B, -Direction, KindA, KindB, Candidate)
			if ContainsSupportPoint(Simplex, Candidate) then
				ReleaseSupportPoint(SupportPool, Candidate)
				return false
			end
		end

		Simplex[#Simplex + 1] = Candidate
	end

	return true
end

local function MakeFaceInto(Polytope : { SupportPoint }, I1 : number, I2 : number, I3 : number, Out : Face) : Face?
	local A : SupportPoint = Polytope[I1]
	local B : SupportPoint = Polytope[I2]
	local C : SupportPoint = Polytope[I3]

	local AB : vector = B.Point - A.Point
	local AC : vector = C.Point - A.Point
	local Normal : vector = vector_cross(AB, AC)
	local Length : number = vector_magnitude(Normal)

	if Length < EPSILON then
		return nil
	end

	Normal = Normal / Length
	local Distance : number = vector_dot(Normal, A.Point)

	if Distance < 0 then
		Normal = -Normal
		Distance = -Distance
		I2, I3 = I3, I2
	end

	Out.I1 = I1
	Out.I2 = I2
	Out.I3 = I3
	Out.Normal = Normal
	Out.Distance = Distance
	Out.HeapIndex = 0
	Out.Order = 0
	return Out
end

local function MakeFace(Polytope : { SupportPoint }, I1 : number, I2 : number, I3 : number) : Face?
	local Out : Face = {
		I1 = 0,
		I2 = 0,
		I3 = 0,
		Normal = ZERO_VECTOR,
		Distance = 0,
		HeapIndex = 0,
		Order = 0,
	}
	return MakeFaceInto(Polytope, I1, I2, I3, Out)
end

local function AcquireEdge(EdgePool : { Edge }) : Edge
	local PoolCount : number = #EdgePool
	local Existing : Edge? = EdgePool[PoolCount]
	if Existing then
		EdgePool[PoolCount] = nil :: any
		return Existing
	end

	return { Start = 0, Finish = 0 }
end

local function ReleaseEdge(EdgePool : { Edge }, EdgeData : Edge)
	EdgePool[#EdgePool + 1] = EdgeData
end

local function AcquireFace(FacePool : { Face }) : Face
	local PoolCount : number = #FacePool
	local Existing : Face? = FacePool[PoolCount]
	if Existing then
		FacePool[PoolCount] = nil :: any
		Existing.HeapIndex = 0
		Existing.Order = 0
		return Existing
	end

	return {
		I1 = 0,
		I2 = 0,
		I3 = 0,
		Normal = ZERO_VECTOR,
		Distance = 0,
		HeapIndex = 0,
		Order = 0,
	}
end

local function ReleaseFace(FacePool : { Face }, FaceData : Face)
	FaceData.HeapIndex = 0
	FaceData.Order = 0
	FacePool[#FacePool + 1] = FaceData
end

local function ClearEdges(Edges : { Edge }, EdgePool : { Edge })
	for Index : number = #Edges, 1, -1 do
		EdgePool[#EdgePool + 1] = Edges[Index]
		Edges[Index] = nil :: any
	end
end

local function AddUniqueEdge(Edges : { Edge }, Start : number, Finish : number, EdgePool : { Edge })
	for EdgeIndex : number = #Edges, 1, -1 do
		local Existing : Edge = Edges[EdgeIndex]
		if Existing.Start == Finish and Existing.Finish == Start then
			local Last : number = #Edges
			ReleaseEdge(EdgePool, Existing)
			Edges[EdgeIndex] = Edges[Last]
			Edges[Last] = nil :: any
			return
		end
	end

	local NewEdge : Edge = AcquireEdge(EdgePool)
	NewEdge.Start = Start
	NewEdge.Finish = Finish
	Edges[#Edges + 1] = NewEdge
end

local function CreateEpaScratch() : EpaScratch
	return {
		SupportPool = table_create(8) :: { SupportPoint },
		ExpansionSupportPool = table_create(4) :: { SupportPoint },
		Polytope = table_create(POLYTOPE_MAX_ITERATIONS + 4) :: { SupportPoint },
		Faces = table_create(32) :: { Face },
		FaceHeap = table_create(32) :: { Face },
		FaceHeapCount = 0,
		NextFaceOrder = 0,
		FacePool = table_create(32) :: { Face },
		EdgePool = table_create(32) :: { Edge },
		HorizonEdges = table_create(16) :: { Edge },
	}
end

local function CreateGjkScratch() : GjkScratch
	return {
		SupportPool = table_create(8) :: { SupportPoint },
		Simplex = table_create(4) :: { SupportPoint },
	}
end

local function AcquireEpaScratch() : EpaScratch
	local PoolCount : number = #EpaScratchPool
	local Scratch : EpaScratch? = EpaScratchPool[PoolCount]
	if Scratch then
		EpaScratchPool[PoolCount] = nil :: any
		return Scratch
	end

	return CreateEpaScratch()
end

local function AcquireGjkScratch() : GjkScratch
	local PoolCount : number = #GjkScratchPool
	local Scratch : GjkScratch? = GjkScratchPool[PoolCount]
	if Scratch then
		GjkScratchPool[PoolCount] = nil :: any
		return Scratch
	end

	return CreateGjkScratch()
end

local ClearFaceHeap : (Scratch : EpaScratch) -> ()

local function ReleaseEpaScratch(Scratch : EpaScratch, InitialPolytopeCount : number)
	ClearFaceHeap(Scratch)

	local Faces : { Face } = Scratch.Faces
	local FacePool : { Face } = Scratch.FacePool
	for Index : number = #Faces, 1, -1 do
		ReleaseFace(FacePool, Faces[Index])
		Faces[Index] = nil :: any
	end

	ClearEdges(Scratch.HorizonEdges, Scratch.EdgePool)

	local Polytope : { SupportPoint } = Scratch.Polytope
	local SupportPool : { SupportPoint } = Scratch.SupportPool
	for Index : number = #Polytope, InitialPolytopeCount + 1, -1 do
		local PointData : SupportPoint = Polytope[Index]
		ReleaseSupportPoint(SupportPool, PointData)
		Polytope[Index] = nil :: any
	end

	for Index : number = InitialPolytopeCount, 1, -1 do
		Polytope[Index] = nil :: any
	end

	EpaScratchPool[#EpaScratchPool + 1] = Scratch
end

local function ReleaseGjkScratch(Scratch : GjkScratch)
	local Simplex : { SupportPoint } = Scratch.Simplex
	local SupportPool : { SupportPoint } = Scratch.SupportPool
	for Index : number = #Simplex, 1, -1 do
		ReleaseSupportPoint(SupportPool, Simplex[Index])
		Simplex[Index] = nil :: any
	end

	GjkScratchPool[#GjkScratchPool + 1] = Scratch
end

local function ComputeBarycentricCoordinates(
	Polytope : { SupportPoint },
	Face : Face
) : (number, number, number)
	local A : vector = Polytope[Face.I1].Point
	local B : vector = Polytope[Face.I2].Point
	local C : vector = Polytope[Face.I3].Point
	local PointOnFace : vector = Face.Normal * Face.Distance

	local V0 : vector = B - A
	local V1 : vector = C - A
	local V2 : vector = PointOnFace - A

	local D00 : number = vector_dot(V0, V0)
	local D01 : number = vector_dot(V0, V1)
	local D11 : number = vector_dot(V1, V1)
	local D20 : number = vector_dot(V2, V0)
	local D21 : number = vector_dot(V2, V1)
	local Denominator : number = D00 * D11 - D01 * D01

	if abs(Denominator) <= EPSILON then
		return 1 / 3, 1 / 3, 1 / 3
	end

	local V : number = (D11 * D20 - D01 * D21) / Denominator
	local W : number = (D00 * D21 - D01 * D20) / Denominator
	local U : number = 1 - V - W

	if U < 0 then U = 0 end
	if V < 0 then V = 0 end
	if W < 0 then W = 0 end

	local WeightSum : number = U + V + W
	if WeightSum <= EPSILON then
		return 1 / 3, 1 / 3, 1 / 3
	end

	return U / WeightSum, V / WeightSum, W / WeightSum
end

local function ComputeFaceContacts(Polytope : { SupportPoint }, Face : Face) : (vector, vector)
	local U : number, V : number, W : number = ComputeBarycentricCoordinates(Polytope, Face)

	local A : SupportPoint = Polytope[Face.I1]
	local B : SupportPoint = Polytope[Face.I2]
	local C : SupportPoint = Polytope[Face.I3]

	local ContactA : vector = A.PointA * U + B.PointA * V + C.PointA * W
	local ContactB : vector = A.PointB * U + B.PointB * V + C.PointB * W

	return ContactA, ContactB
end

local function FaceComesBefore(A : Face, B : Face) : boolean
	if A.Distance ~= B.Distance then
		return A.Distance < B.Distance
	end

	return A.Order < B.Order
end

local function SwapFaceHeapEntries(Heap : { Face }, AIndex : number, BIndex : number)
	local FaceA : Face = Heap[AIndex]
	local FaceB : Face = Heap[BIndex]
	Heap[AIndex] = FaceB
	Heap[BIndex] = FaceA
	FaceA.HeapIndex = BIndex
	FaceB.HeapIndex = AIndex
end

local function SiftFaceHeapUp(Heap : { Face }, Index : number)
	while Index > 1 do
		local ParentIndex : number = Index // 2
		if not FaceComesBefore(Heap[Index], Heap[ParentIndex]) then
			break
		end

		SwapFaceHeapEntries(Heap, Index, ParentIndex)
		Index = ParentIndex
	end
end

local function SiftFaceHeapDown(Heap : { Face }, Count : number, Index : number)
	while true do
		local LeftIndex : number = Index * 2
		local RightIndex : number = LeftIndex + 1
		local BestIndex : number = Index

		if LeftIndex <= Count and FaceComesBefore(Heap[LeftIndex], Heap[BestIndex]) then
			BestIndex = LeftIndex
		end
		if RightIndex <= Count and FaceComesBefore(Heap[RightIndex], Heap[BestIndex]) then
			BestIndex = RightIndex
		end

		if BestIndex == Index then
			break
		end

		SwapFaceHeapEntries(Heap, Index, BestIndex)
		Index = BestIndex
	end
end

local function InsertFaceHeap(Scratch : EpaScratch, FaceData : Face)
	local Count : number = Scratch.FaceHeapCount + 1
	local Heap : { Face } = Scratch.FaceHeap
	Scratch.FaceHeapCount = Count
	Heap[Count] = FaceData
	FaceData.HeapIndex = Count
	SiftFaceHeapUp(Heap, Count)
end

local function RemoveFaceHeap(Scratch : EpaScratch, FaceData : Face)
	local Index : number = FaceData.HeapIndex
	if Index <= 0 then
		return
	end

	local Heap : { Face } = Scratch.FaceHeap
	local Count : number = Scratch.FaceHeapCount
	local LastFace : Face = Heap[Count]
	Heap[Count] = nil :: any
	Scratch.FaceHeapCount = Count - 1
	FaceData.HeapIndex = 0

	if Index >= Count then
		return
	end

	Heap[Index] = LastFace
	LastFace.HeapIndex = Index

	local ParentIndex : number = Index // 2
	if Index > 1 and FaceComesBefore(Heap[Index], Heap[ParentIndex]) then
		SiftFaceHeapUp(Heap, Index)
	else
		SiftFaceHeapDown(Heap, Count - 1, Index)
	end
end

local function PeekFaceHeap(Scratch : EpaScratch) : Face?
	if Scratch.FaceHeapCount == 0 then
		return nil
	end

	return Scratch.FaceHeap[1]
end

ClearFaceHeap = function(Scratch : EpaScratch)
	local Heap : { Face } = Scratch.FaceHeap
	for Index : number = Scratch.FaceHeapCount, 1, -1 do
		local FaceData : Face = Heap[Index]
		FaceData.HeapIndex = 0
		Heap[Index] = nil :: any
	end

	Scratch.FaceHeapCount = 0
	Scratch.NextFaceOrder = 0
end

local function AppendEpaFace(Scratch : EpaScratch, Faces : { Face }, FaceData : Face)
	Scratch.NextFaceOrder += 1
	FaceData.Order = Scratch.NextFaceOrder
	Faces[#Faces + 1] = FaceData
	InsertFaceHeap(Scratch, FaceData)
end

local function IntersectsInternal(
	Mode : number,
	A : SupportFunction | Primitive,
	B : SupportFunction | Primitive,
	KindA : PrimitiveKind?,
	KindB : PrimitiveKind?,
	Scratch : GjkScratch?
) : (boolean, { SupportPoint })
	local InitialDirection : vector = vector_create(1, 0, 0)
	if Mode == SUPPORT_MODE_PRIMITIVES and KindA ~= nil and KindB ~= nil then
		InitialDirection = GetPrimitiveCenter(KindB, B :: Primitive) - GetPrimitiveCenter(KindA, A :: Primitive)
		if IsNearZero(InitialDirection) then
			InitialDirection = vector_create(1, 0, 0)
		end
	end

	local SupportPool : { SupportPoint }
	local Simplex : { SupportPoint }
	if Scratch then
		SupportPool = Scratch.SupportPool
		Simplex = Scratch.Simplex
	else
		SupportPool = table_create(8) :: { SupportPoint }
		Simplex = table_create(4) :: { SupportPoint }
	end

	local FirstSupport : SupportPoint = SupportDispatch(
		Mode,
		A,
		B,
		InitialDirection,
		KindA,
		KindB,
		AcquireSupportPoint(SupportPool)
	)
	Simplex[1] = FirstSupport

	local Direction : vector = -FirstSupport.Point
	if IsNearZero(Direction) then
		Direction = vector_create(0, 1, 0)
	end

	for _ = 1, CONVEX_MAX_ITERATIONS do
		local SearchDirection : vector = Direction
		if IsNearZero(SearchDirection) then
			return true, Simplex
		end

		local NewPoint : SupportPoint = SupportDispatch(
			Mode,
			A,
			B,
			SearchDirection,
			KindA,
			KindB,
			AcquireSupportPoint(SupportPool)
		)
		if vector_dot(NewPoint.Point, SearchDirection) < -EPSILON then
			ReleaseSupportPoint(SupportPool, NewPoint)
			return false, Simplex
		end

		Simplex[#Simplex + 1] = NewPoint

		local ContainsOrigin : boolean
		ContainsOrigin, Direction = DoSimplex(Simplex, Direction, SupportPool)
		if ContainsOrigin then
			return true, Simplex
		end

		if IsNearZero(Direction) then
			return true, Simplex
		end
	end

	return false, Simplex
end

local function FallbackManifoldFromSimplex(Simplex : { SupportPoint }) : ManifoldResult
	local Count : number = #Simplex
	if Count == 0 then
		return {
			Depth = 0,
			Normal = vector_create(0, 1, 0),
			ContactA = vector_create(0, 0, 0),
			ContactB = vector_create(0, 0, 0),
		}
	end

	if Count == 1 then
		local P : SupportPoint = Simplex[1]
		local Depth : number = vector_magnitude(P.Point)
		local Normal : vector = if Depth > EPSILON then (P.Point / Depth) else vector_create(0, 1, 0)
		return {
			Depth = Depth,
			Normal = Normal,
			ContactA = P.PointA,
			ContactB = P.PointB,
		}
	end

	if Count == 2 then
		local A : SupportPoint = Simplex[1]
		local B : SupportPoint = Simplex[2]
		local AB : vector = B.Point - A.Point
		local Den : number = vector_dot(AB, AB)

		local T : number = 0
		if Den > EPSILON then
			T = -vector_dot(A.Point, AB) / Den
			if T < 0 then
				T = 0
			elseif T > 1 then
				T = 1
			end
		end

		local Closest : vector = A.Point + AB * T
		local Depth : number = vector_magnitude(Closest)
		local Normal : vector
		if Depth > EPSILON then
			Normal = Closest / Depth
		else
			Depth = 0
			Normal = AnyPerpendicular(AB)
			local NLen : number = vector_magnitude(Normal)
			if NLen > EPSILON then
				Normal = Normal / NLen
			else
				Normal = vector_create(0, 1, 0)
			end
		end

		local U : number = 1 - T
		local ContactA : vector = A.PointA * U + B.PointA * T
		local ContactB : vector = A.PointB * U + B.PointB * T

		return {
			Depth = Depth,
			Normal = Normal,
			ContactA = ContactA,
			ContactB = ContactB,
		}
	end

	local BestFace : Face? = nil
	if Count == 3 then
		BestFace = MakeFace(Simplex, 1, 2, 3)
	else
		local FaceA : Face? = MakeFace(Simplex, 1, 2, 3)
		local FaceB : Face? = MakeFace(Simplex, 1, 4, 2)
		local FaceC : Face? = MakeFace(Simplex, 1, 3, 4)
		local FaceD : Face? = MakeFace(Simplex, 2, 4, 3)
		if FaceA then BestFace = FaceA end
		if FaceB and (BestFace == nil or FaceB.Distance < BestFace.Distance) then BestFace = FaceB end
		if FaceC and (BestFace == nil or FaceC.Distance < BestFace.Distance) then BestFace = FaceC end
		if FaceD and (BestFace == nil or FaceD.Distance < BestFace.Distance) then BestFace = FaceD end
	end

	if BestFace == nil then
		-- Simplex is degenerate (coplanar/collinear). Fall back to the segment case.
		return FallbackManifoldFromSimplex({ Simplex[1], Simplex[2] })
	end

	local ContactA : vector, ContactB : vector = ComputeFaceContacts(Simplex, BestFace)
	return {
		Depth = BestFace.Distance,
		Normal = BestFace.Normal,
		ContactA = ContactA,
		ContactB = ContactB,
	}
end

local function ClosestWitnessPointsOnSegmentToOrigin(A : SupportPoint, B : SupportPoint) : (vector, vector, number)
	local AB : vector = B.Point - A.Point
	local Den : number = vector_dot(AB, AB)

	local T : number = 0
	if Den > EPSILON then
		T = -vector_dot(A.Point, AB) / Den
		if T < 0 then
			T = 0
		elseif T > 1 then
			T = 1
		end
	end

	local U : number = 1 - T
	local ClosestA : vector = A.PointA * U + B.PointA * T
	local ClosestB : vector = A.PointB * U + B.PointB * T
	local Delta : vector = ClosestA - ClosestB
	return ClosestA, ClosestB, vector_magnitude(Delta)
end

local function ClosestBarycentricOnTriangleToOrigin(A : vector, B : vector, C : vector) : (number, number, number)
	-- Real-Time Collision Detection (Christer Ericson) closest-point-on-triangle (for P=origin).
	local AB : vector = B - A
	local AC : vector = C - A
	local AO : vector = -A
	local D1 : number = vector_dot(AB, AO)
	local D2 : number = vector_dot(AC, AO)
	if D1 <= 0 and D2 <= 0 then
		return 1, 0, 0
	end

	local BO : vector = -B
	local D3 : number = vector_dot(AB, BO)
	local D4 : number = vector_dot(AC, BO)
	if D3 >= 0 and D4 <= D3 then
		return 0, 1, 0
	end

	local VC : number = D1 * D4 - D3 * D2
	if VC <= 0 and D1 >= 0 and D3 <= 0 then
		local V : number = if (D1 - D3) == 0 then 0 else D1 / (D1 - D3)
		return 1 - V, V, 0
	end

	local CO : vector = -C
	local D5 : number = vector_dot(AB, CO)
	local D6 : number = vector_dot(AC, CO)
	if D6 >= 0 and D5 <= D6 then
		return 0, 0, 1
	end

	local VB : number = D5 * D2 - D1 * D6
	if VB <= 0 and D2 >= 0 and D6 <= 0 then
		local W : number = if (D2 - D6) == 0 then 0 else D2 / (D2 - D6)
		return 1 - W, 0, W
	end

	local VA : number = D3 * D6 - D5 * D4
	local D43 : number = D4 - D3
	local D56 : number = D5 - D6
	if VA <= 0 and D43 >= 0 and D56 >= 0 then
		local W : number = if (D43 + D56) == 0 then 0 else D43 / (D43 + D56)
		return 0, 1 - W, W
	end

	local Den : number = VA + VB + VC
	if abs(Den) <= EPSILON then
		return 1 / 3, 1 / 3, 1 / 3
	end

	local V : number = VB / Den
	local W : number = VC / Den
	local U : number = 1 - V - W
	return U, V, W
end

local function ClosestWitnessPointsOnTriangleToOrigin(A : SupportPoint, B : SupportPoint, C : SupportPoint) : (vector, vector, number)
	local U : number, V : number, W : number = ClosestBarycentricOnTriangleToOrigin(A.Point, B.Point, C.Point)
	local ClosestA : vector = A.PointA * U + B.PointA * V + C.PointA * W
	local ClosestB : vector = A.PointB * U + B.PointB * V + C.PointB * W
	local Delta : vector = ClosestA - ClosestB
	return ClosestA, ClosestB, vector_magnitude(Delta)
end

local function ClosestWitnessPointsFromSimplexToOrigin(Simplex : { SupportPoint }) : (vector, vector, number)
	local Count : number = #Simplex
	if Count == 0 then
		return vector_create(0, 0, 0), vector_create(0, 0, 0), 0
	end
	if Count == 1 then
		local P : SupportPoint = Simplex[1]
		local Delta : vector = P.PointA - P.PointB
		return P.PointA, P.PointB, vector_magnitude(Delta)
	end
	if Count == 2 then
		return ClosestWitnessPointsOnSegmentToOrigin(Simplex[1], Simplex[2])
	end
	if Count == 3 then
		return ClosestWitnessPointsOnTriangleToOrigin(Simplex[1], Simplex[2], Simplex[3])
	end

	-- Tetrahedron: take the closest of its 4 faces (best-effort).
	local A : SupportPoint = Simplex[1]
	local B : SupportPoint = Simplex[2]
	local C : SupportPoint = Simplex[3]
	local D : SupportPoint = Simplex[4]

	local BestA : vector, BestB : vector, BestDist : number = ClosestWitnessPointsOnTriangleToOrigin(A, B, C)

	do
		local CA : vector, CB : vector, Dist : number = ClosestWitnessPointsOnTriangleToOrigin(A, D, B)
		if Dist < BestDist then
			BestA, BestB, BestDist = CA, CB, Dist
		end
	end

	do
		local CA : vector, CB : vector, Dist : number = ClosestWitnessPointsOnTriangleToOrigin(A, C, D)
		if Dist < BestDist then
			BestA, BestB, BestDist = CA, CB, Dist
		end
	end

	do
		local CA : vector, CB : vector, Dist : number = ClosestWitnessPointsOnTriangleToOrigin(B, D, C)
		if Dist < BestDist then
			BestA, BestB, BestDist = CA, CB, Dist
		end
	end

	return BestA, BestB, BestDist
end

local function DistanceResultFromSimplex(Hit : boolean, Simplex : { SupportPoint }) : (boolean, number, vector?, vector?, vector?)
	local ClosestA : vector, ClosestB : vector, WitnessDistance : number = ClosestWitnessPointsFromSimplexToOrigin(Simplex)
	local Normal : vector? = nil
	if WitnessDistance > EPSILON then
		Normal = (ClosestA - ClosestB) / WitnessDistance
	end

	if Hit then
		return true, 0, Normal, ClosestA, ClosestB
	end

	return false, WitnessDistance, Normal, ClosestA, ClosestB
end

local function ExpandPolytopeInternal(
	Mode : number,
	A : SupportFunction | Primitive,
	B : SupportFunction | Primitive,
	KindA : PrimitiveKind?,
	KindB : PrimitiveKind?,
	Simplex : { SupportPoint },
	Scratch : EpaScratch
) : (ManifoldResult, number)
	local ExpansionSupportPool : { SupportPoint } = Scratch.ExpansionSupportPool

	if #Simplex < 4 and not ExpandSimplexToTetrahedron(Mode, A, B, KindA, KindB, Simplex, ExpansionSupportPool) then
		return FallbackManifoldFromSimplex(Simplex), 0
	end

	local SupportPool : { SupportPoint } = Scratch.SupportPool
	local Polytope : { SupportPoint } = Scratch.Polytope
	local Faces : { Face } = Scratch.Faces
	local FacePool : { Face } = Scratch.FacePool
	local EdgePool : { Edge } = Scratch.EdgePool
	local HorizonEdges : { Edge } = Scratch.HorizonEdges
	local InitialPolytopeCount : number = #Simplex

	for Index : number = 1, InitialPolytopeCount do
		Polytope[Index] = Simplex[Index]
	end

	do
		local FaceAOut : Face = AcquireFace(FacePool)
		local FaceA : Face? = MakeFaceInto(Polytope, 1, 2, 3, FaceAOut)
		if FaceA then
			AppendEpaFace(Scratch, Faces, FaceA)
		else
			ReleaseFace(FacePool, FaceAOut)
		end
	end

	do
		local FaceBOut : Face = AcquireFace(FacePool)
		local FaceB : Face? = MakeFaceInto(Polytope, 1, 4, 2, FaceBOut)
		if FaceB then
			AppendEpaFace(Scratch, Faces, FaceB)
		else
			ReleaseFace(FacePool, FaceBOut)
		end
	end

	do
		local FaceCOut : Face = AcquireFace(FacePool)
		local FaceC : Face? = MakeFaceInto(Polytope, 1, 3, 4, FaceCOut)
		if FaceC then
			AppendEpaFace(Scratch, Faces, FaceC)
		else
			ReleaseFace(FacePool, FaceCOut)
		end
	end

	do
		local FaceDOut : Face = AcquireFace(FacePool)
		local FaceD : Face? = MakeFaceInto(Polytope, 2, 4, 3, FaceDOut)
		if FaceD then
			AppendEpaFace(Scratch, Faces, FaceD)
		else
			ReleaseFace(FacePool, FaceDOut)
		end
	end

	local BestFace : Face? = PeekFaceHeap(Scratch)
	if BestFace == nil then
		return FallbackManifoldFromSimplex(Polytope), InitialPolytopeCount
	end

	for _ = 1, POLYTOPE_MAX_ITERATIONS do
		BestFace = PeekFaceHeap(Scratch)
		if BestFace == nil then
			break
		end

		local NewPoint : SupportPoint = SupportDispatch(
			Mode,
			A,
			B,
			BestFace.Normal,
			KindA,
			KindB,
			AcquireSupportPoint(SupportPool)
		)
		local NewDistance : number = vector_dot(NewPoint.Point, BestFace.Normal)

		if NewDistance - BestFace.Distance <= POLYTOPE_TOLERANCE then
			ReleaseSupportPoint(SupportPool, NewPoint)
			local ContactA : vector, ContactB : vector = ComputeFaceContacts(Polytope, BestFace)
			return {
				Depth = BestFace.Distance,
				Normal = BestFace.Normal,
				ContactA = ContactA,
				ContactB = ContactB,
			}, InitialPolytopeCount
		end

		if ContainsSupportPoint(Polytope, NewPoint) then
			ReleaseSupportPoint(SupportPool, NewPoint)
			local ContactA : vector, ContactB : vector = ComputeFaceContacts(Polytope, BestFace)
			return {
				Depth = BestFace.Distance,
				Normal = BestFace.Normal,
				ContactA = ContactA,
				ContactB = ContactB,
			}, InitialPolytopeCount
		end

		local NewIndex : number = #Polytope + 1
		Polytope[NewIndex] = NewPoint

		ClearEdges(HorizonEdges, EdgePool)
		local FaceIndex : number = #Faces
		while FaceIndex >= 1 do
			local Face : Face = Faces[FaceIndex]
			local FacePoint : vector = Polytope[Face.I1].Point
			if vector_dot(Face.Normal, NewPoint.Point - FacePoint) > EPSILON then
				AddUniqueEdge(HorizonEdges, Face.I1, Face.I2, EdgePool)
				AddUniqueEdge(HorizonEdges, Face.I2, Face.I3, EdgePool)
				AddUniqueEdge(HorizonEdges, Face.I3, Face.I1, EdgePool)

				RemoveFaceHeap(Scratch, Face)
				local LastIndex : number = #Faces
				Faces[FaceIndex] = Faces[LastIndex]
				Faces[LastIndex] = nil :: any
				ReleaseFace(FacePool, Face)

				-- Re-check the swapped-in face at this index. If we removed the last face,
				-- clamp to the new end of the array.
				if FaceIndex > #Faces then
					FaceIndex = #Faces
				end
			else
				FaceIndex -= 1
			end
		end

		for EdgeIndex : number = 1, #HorizonEdges do
			local Edge : Edge = HorizonEdges[EdgeIndex]
			local FaceOut : Face = AcquireFace(FacePool)
			local NewFace : Face? = MakeFaceInto(Polytope, Edge.Start, Edge.Finish, NewIndex, FaceOut)
			if NewFace ~= nil then
				AppendEpaFace(Scratch, Faces, NewFace)
			else
				ReleaseFace(FacePool, FaceOut)
			end
		end
	end

	BestFace = PeekFaceHeap(Scratch)
	if BestFace == nil then
		return FallbackManifoldFromSimplex(Polytope), InitialPolytopeCount
	end

	local ContactA : vector, ContactB : vector = ComputeFaceContacts(Polytope, BestFace)
	return {
		Depth = BestFace.Distance,
		Normal = BestFace.Normal,
		ContactA = ContactA,
		ContactB = ContactB,
	}, InitialPolytopeCount
end

function ConvexSolver.Intersects(SupportA : SupportFunction, SupportB : SupportFunction) : (boolean, { SupportPoint })
	return IntersectsInternal(SUPPORT_MODE_FUNCTIONS, SupportA, SupportB, nil, nil, nil)
end

function ConvexSolver.IntersectsPrimitives(
	KindA : PrimitiveKind,
	PrimitiveA : Primitive,
	KindB : PrimitiveKind,
	PrimitiveB : Primitive
) : (boolean, { SupportPoint })
	return IntersectsInternal(SUPPORT_MODE_PRIMITIVES, PrimitiveA, PrimitiveB, KindA, KindB, nil)
end

function ConvexSolver.ExpandPolytope(
	SupportA : SupportFunction,
	SupportB : SupportFunction,
	Simplex : { SupportPoint }
) : ManifoldResult
	local Scratch : EpaScratch = AcquireEpaScratch()
	local Result : ManifoldResult, InitialPolytopeCount : number =
		ExpandPolytopeInternal(SUPPORT_MODE_FUNCTIONS, SupportA, SupportB, nil, nil, Simplex, Scratch)
	ReleaseEpaScratch(Scratch, InitialPolytopeCount)
	return Result
end

function ConvexSolver.ExpandPrimitivePolytope(
	KindA : PrimitiveKind,
	PrimitiveA : Primitive,
	KindB : PrimitiveKind,
	PrimitiveB : Primitive,
	Simplex : { SupportPoint }
) : ManifoldResult
	local Scratch : EpaScratch = AcquireEpaScratch()
	local Result : ManifoldResult, InitialPolytopeCount : number =
		ExpandPolytopeInternal(SUPPORT_MODE_PRIMITIVES, PrimitiveA, PrimitiveB, KindA, KindB, Simplex, Scratch)
	ReleaseEpaScratch(Scratch, InitialPolytopeCount)
	return Result
end

function ConvexSolver.Distance(SupportA : SupportFunction, SupportB : SupportFunction) : (boolean, number, vector?, vector?, vector?)
	local Scratch : GjkScratch = AcquireGjkScratch()
	local Hit : boolean, Simplex : { SupportPoint } =
		IntersectsInternal(SUPPORT_MODE_FUNCTIONS, SupportA, SupportB, nil, nil, Scratch)
	local Result : boolean, Distance : number, Normal : vector?, ClosestA : vector?, ClosestB : vector? =
		DistanceResultFromSimplex(Hit, Simplex)
	ReleaseGjkScratch(Scratch)
	return Result, Distance, Normal, ClosestA, ClosestB
end

function ConvexSolver.DistancePrimitives(
	KindA : PrimitiveKind,
	PrimitiveA : Primitive,
	KindB : PrimitiveKind,
	PrimitiveB : Primitive
) : (boolean, number, vector?, vector?, vector?)
	local Scratch : GjkScratch = AcquireGjkScratch()
	local Hit : boolean, Simplex : { SupportPoint } =
		IntersectsInternal(SUPPORT_MODE_PRIMITIVES, PrimitiveA, PrimitiveB, KindA, KindB, Scratch)
	local Result : boolean, Distance : number, Normal : vector?, ClosestA : vector?, ClosestB : vector? =
		DistanceResultFromSimplex(Hit, Simplex)
	ReleaseGjkScratch(Scratch)
	return Result, Distance, Normal, ClosestA, ClosestB
end

function ConvexSolver.SupportSphere(Center : vector, Radius : number) : SupportFunction
	return function(Direction : vector) : vector
		local Length : number = vector_magnitude(Direction)
		if Length < EPSILON then
			return Center
		end

		return Center + (Direction / Length) * Radius
	end
end

function ConvexSolver.SupportBox(
	Center : vector,
	XAxis : vector, YAxis : vector, ZAxis : vector,
	HalfX : number, HalfY : number, HalfZ : number
) : SupportFunction
	return function(Direction : vector) : vector
		local SupportX : number = if vector_dot(XAxis, Direction) >= 0 then HalfX else -HalfX
		local SupportY : number = if vector_dot(YAxis, Direction) >= 0 then HalfY else -HalfY
		local SupportZ : number = if vector_dot(ZAxis, Direction) >= 0 then HalfZ else -HalfZ
		return Center + XAxis * SupportX + YAxis * SupportY + ZAxis * SupportZ
	end
end

function ConvexSolver.SupportCapsule(PointA : vector, PointB : vector, Radius : number) : SupportFunction
	return function(Direction : vector) : vector
		local DotA : number = vector_dot(PointA, Direction)
		local DotB : number = vector_dot(PointB, Direction)
		local BasePoint : vector = if DotA > DotB then PointA else PointB
		local Length : number = vector_magnitude(Direction)

		if Length < EPSILON then
			return BasePoint
		end

		return BasePoint + (Direction / Length) * Radius
	end
end

function ConvexSolver.SupportCylinder(
	PointA : vector, PointB : vector,
	AxisDirection : vector, Height : number, Radius : number
) : SupportFunction
	local _ = Height

	return function(Direction : vector) : vector
		local AxisProjection : number = vector_dot(Direction, AxisDirection)
		local CapCenter : vector = if AxisProjection >= 0 then PointB else PointA
		local Radial : vector = Direction - AxisDirection * AxisProjection
		local RadialLength : number = vector_magnitude(Radial)

		if RadialLength < EPSILON then
			return CapCenter
		end

		return CapCenter + (Radial / RadialLength) * Radius
	end
end

function ConvexSolver.Test(SupportA : SupportFunction, SupportB : SupportFunction) : boolean
	local Scratch : GjkScratch = AcquireGjkScratch()
	local Hit : boolean = IntersectsInternal(SUPPORT_MODE_FUNCTIONS, SupportA, SupportB, nil, nil, Scratch)
	ReleaseGjkScratch(Scratch)
	return Hit
end

function ConvexSolver.TestPrimitives(
	KindA : PrimitiveKind,
	PrimitiveA : Primitive,
	KindB : PrimitiveKind,
	PrimitiveB : Primitive
) : boolean
	local Scratch : GjkScratch = AcquireGjkScratch()
	local Hit : boolean = IntersectsInternal(SUPPORT_MODE_PRIMITIVES, PrimitiveA, PrimitiveB, KindA, KindB, Scratch)
	ReleaseGjkScratch(Scratch)
	return Hit
end

function ConvexSolver.TestWithManifold(
	SupportA : SupportFunction,
	SupportB : SupportFunction
) : (boolean, ManifoldResult?)
	local GjkScratch : GjkScratch = AcquireGjkScratch()
	local Hit : boolean, Simplex : { SupportPoint } =
		IntersectsInternal(SUPPORT_MODE_FUNCTIONS, SupportA, SupportB, nil, nil, GjkScratch)
	if not Hit then
		ReleaseGjkScratch(GjkScratch)
		return false, nil
	end

	local EpaScratch : EpaScratch = AcquireEpaScratch()
	local Result : ManifoldResult, InitialPolytopeCount : number =
		ExpandPolytopeInternal(SUPPORT_MODE_FUNCTIONS, SupportA, SupportB, nil, nil, Simplex, EpaScratch)
	ReleaseEpaScratch(EpaScratch, InitialPolytopeCount)
	ReleaseGjkScratch(GjkScratch)
	return true, Result
end

function ConvexSolver.TestPrimitivesWithManifold(
	KindA : PrimitiveKind,
	PrimitiveA : Primitive,
	KindB : PrimitiveKind,
	PrimitiveB : Primitive
) : (boolean, ManifoldResult?)
	local GjkScratch : GjkScratch = AcquireGjkScratch()
	local Hit : boolean, Simplex : { SupportPoint } =
		IntersectsInternal(SUPPORT_MODE_PRIMITIVES, PrimitiveA, PrimitiveB, KindA, KindB, GjkScratch)
	if not Hit then
		ReleaseGjkScratch(GjkScratch)
		return false, nil
	end

	local EpaScratch : EpaScratch = AcquireEpaScratch()
	local Result : ManifoldResult, InitialPolytopeCount : number =
		ExpandPolytopeInternal(SUPPORT_MODE_PRIMITIVES, PrimitiveA, PrimitiveB, KindA, KindB, Simplex, EpaScratch)
	ReleaseEpaScratch(EpaScratch, InitialPolytopeCount)
	ReleaseGjkScratch(GjkScratch)
	return true, Result
end

-- Compatibility aliases for callers that still reference the old algorithm names directly.
ConvexSolver.EPA = ConvexSolver.ExpandPolytope

return ConvexSolver
