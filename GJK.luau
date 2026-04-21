--!strict
--!optimize 2
--!native

local abs : (number) -> number = math.abs
local huge : number = math.huge

local table_remove : <T>(t: { T }, pos: number) -> T = table.remove :: any

local vector_dot : (vector, vector) -> number = vector.dot
local vector_cross : (vector, vector) -> vector = vector.cross
local vector_create : (number, number, number) -> vector = vector.create
local vector_magnitude : (vector) -> number = vector.magnitude

local EPSILON : number = 1e-8
local GJK_MAX_ITERATIONS : number = 64
local EPA_MAX_ITERATIONS : number = 64
local EPA_TOLERANCE : number = 1e-6

export type SupportFunction = (Direction : vector) -> vector

export type SupportPoint = {
	Point : vector,
	PointA : vector,
	PointB : vector,
}

export type GJKResult = {
	Intersecting : boolean,
	Simplex : { SupportPoint },
}

export type EPAResult = {
	Depth : number,
	Normal : vector,
	ContactA : vector,
	ContactB : vector,
}

type Face = {
	I1 : number,
	I2 : number,
	I3 : number,
	Normal : vector,
	Distance : number,
}

type Edge = {
	Start : number,
	Finish : number,
}

local GJK = {}

local function NegateVec(Value : vector) : vector
	return vector_create(-Value.x, -Value.y, -Value.z)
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

local function Support(SupportA : SupportFunction, SupportB : SupportFunction, Direction : vector) : SupportPoint
	local PointA : vector = SupportA(Direction)
	local PointB : vector = SupportB(NegateVec(Direction))
	return {
		Point = PointA - PointB,
		PointA = PointA,
		PointB = PointB,
	}
end

local function SetSimplexPoint(Simplex : { SupportPoint }, A : SupportPoint)
	Simplex[1] = A
	Simplex[2] = nil :: any
	Simplex[3] = nil :: any
	Simplex[4] = nil :: any
end

local function SetSimplexLine(Simplex : { SupportPoint }, B : SupportPoint, A : SupportPoint)
	Simplex[1] = B
	Simplex[2] = A
	Simplex[3] = nil :: any
	Simplex[4] = nil :: any
end

local function SetSimplexTriangle(Simplex : { SupportPoint }, C : SupportPoint, B : SupportPoint, A : SupportPoint)
	Simplex[1] = C
	Simplex[2] = B
	Simplex[3] = A
	Simplex[4] = nil :: any
end

local function HandleLine(Simplex : { SupportPoint }, Direction : { vector }) : boolean
	local B : SupportPoint = Simplex[1]
	local A : SupportPoint = Simplex[2]
	local AB : vector = B.Point - A.Point
	local AO : vector = NegateVec(A.Point)

	if SameDirection(AB, AO) then
		local Perpendicular : vector = TripleProduct(AB, AO, AB)
		if IsNearZero(Perpendicular) then
			return true
		end

		Direction[1] = Perpendicular
		return false
	end

	SetSimplexPoint(Simplex, A)
	Direction[1] = AO
	return IsNearZero(AO)
end

local function HandleTriangle(Simplex : { SupportPoint }, Direction : { vector }) : boolean
	local C : SupportPoint = Simplex[1]
	local B : SupportPoint = Simplex[2]
	local A : SupportPoint = Simplex[3]

	local AB : vector = B.Point - A.Point
	local AC : vector = C.Point - A.Point
	local AO : vector = NegateVec(A.Point)
	local ABC : vector = vector_cross(AB, AC)

	local ABCxAC : vector = vector_cross(ABC, AC)
	if SameDirection(ABCxAC, AO) then
		if SameDirection(AC, AO) then
			SetSimplexLine(Simplex, C, A)
			local Perpendicular : vector = TripleProduct(AC, AO, AC)
			if IsNearZero(Perpendicular) then
				return true
			end

			Direction[1] = Perpendicular
			return false
		end

		SetSimplexLine(Simplex, B, A)
		return HandleLine(Simplex, Direction)
	end

	local ABxABC : vector = vector_cross(AB, ABC)
	if SameDirection(ABxABC, AO) then
		SetSimplexLine(Simplex, B, A)
		return HandleLine(Simplex, Direction)
	end

	if SameDirection(ABC, AO) then
		Direction[1] = ABC
	else
		SetSimplexTriangle(Simplex, B, C, A)
		Direction[1] = NegateVec(ABC)
	end

	return IsNearZero(Direction[1])
end

local function DoSimplex(Simplex : { SupportPoint }, Direction : { vector }) : boolean
	local Count : number = #Simplex

	if Count == 2 then
		return HandleLine(Simplex, Direction)
	elseif Count == 3 then
		return HandleTriangle(Simplex, Direction)
	end

	local D : SupportPoint = Simplex[1]
	local C : SupportPoint = Simplex[2]
	local B : SupportPoint = Simplex[3]
	local A : SupportPoint = Simplex[4]

	local AB : vector = B.Point - A.Point
	local AC : vector = C.Point - A.Point
	local AD : vector = D.Point - A.Point
	local AO : vector = NegateVec(A.Point)

	local ABC : vector = vector_cross(AB, AC)
	local ACD : vector = vector_cross(AC, AD)
	local ADB : vector = vector_cross(AD, AB)

	if SameDirection(ABC, AO) then
		SetSimplexTriangle(Simplex, C, B, A)
		Direction[1] = ABC
		return HandleTriangle(Simplex, Direction)
	end

	if SameDirection(ACD, AO) then
		SetSimplexTriangle(Simplex, D, C, A)
		Direction[1] = ACD
		return HandleTriangle(Simplex, Direction)
	end

	if SameDirection(ADB, AO) then
		SetSimplexTriangle(Simplex, B, D, A)
		Direction[1] = ADB
		return HandleTriangle(Simplex, Direction)
	end

	return true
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
	SupportA : SupportFunction,
	SupportB : SupportFunction,
	Simplex : { SupportPoint }
) : boolean
	while #Simplex < 4 do
		local Direction : vector

		if #Simplex == 1 then
			Direction = AnyPerpendicular(Simplex[1].Point)
		elseif #Simplex == 2 then
			Direction = AnyPerpendicular(Simplex[2].Point - Simplex[1].Point)
		else
			local A : vector = Simplex[3].Point
			local B : vector = Simplex[2].Point
			local C : vector = Simplex[1].Point
			Direction = vector_cross(B - A, C - A)
			if IsNearZero(Direction) then
				Direction = AnyPerpendicular(B - A)
			end
		end

		if IsNearZero(Direction) then
			Direction = vector_create(1, 0, 0)
		end

		local Candidate : SupportPoint = Support(SupportA, SupportB, Direction)
		if ContainsSupportPoint(Simplex, Candidate) then
			Candidate = Support(SupportA, SupportB, NegateVec(Direction))
			if ContainsSupportPoint(Simplex, Candidate) then
				return false
			end
		end

		Simplex[#Simplex + 1] = Candidate
	end

	return true
end

local function MakeFace(Polytope : { SupportPoint }, I1 : number, I2 : number, I3 : number) : Face?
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
		Normal = NegateVec(Normal)
		Distance = -Distance
		I2, I3 = I3, I2
	end

	return {
		I1 = I1,
		I2 = I2,
		I3 = I3,
		Normal = Normal,
		Distance = Distance,
	}
end

local function AddUniqueEdge(Edges : { Edge }, Start : number, Finish : number)
	for EdgeIndex : number = #Edges, 1, -1 do
		local Existing : Edge = Edges[EdgeIndex]
		if Existing.Start == Finish and Existing.Finish == Start then
			table_remove(Edges, EdgeIndex)
			return
		end
	end

	Edges[#Edges + 1] = { Start = Start, Finish = Finish }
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

local function FindClosestFace(Faces : { Face }) : Face?
	local BestFace : Face? = nil
	local BestDistance : number = huge

	for Index : number = 1, #Faces do
		local Face : Face = Faces[Index]
		if Face.Distance < BestDistance then
			BestDistance = Face.Distance
			BestFace = Face
		end
	end

	return BestFace
end

function GJK.Intersects(SupportA : SupportFunction, SupportB : SupportFunction) : (boolean, { SupportPoint })
	local InitialDirection : vector = vector_create(1, 0, 0)
	local FirstSupport : SupportPoint = Support(SupportA, SupportB, InitialDirection)
	local Simplex : { SupportPoint } = { FirstSupport }

	local Direction : { vector } = { NegateVec(FirstSupport.Point) }
	if IsNearZero(Direction[1]) then
		Direction[1] = vector_create(0, 1, 0)
	end

	for _ = 1, GJK_MAX_ITERATIONS do
		local SearchDirection : vector = Direction[1]
		if IsNearZero(SearchDirection) then
			return true, Simplex
		end

		local NewPoint : SupportPoint = Support(SupportA, SupportB, SearchDirection)
		if vector_dot(NewPoint.Point, SearchDirection) < -EPSILON then
			return false, Simplex
		end

		Simplex[#Simplex + 1] = NewPoint

		if DoSimplex(Simplex, Direction) then
			return true, Simplex
		end

		if IsNearZero(Direction[1]) then
			return true, Simplex
		end
	end

	return false, Simplex
end

function GJK.EPA(
	SupportA : SupportFunction,
	SupportB : SupportFunction,
	Simplex : { SupportPoint }
) : EPAResult
	if #Simplex < 4 and not ExpandSimplexToTetrahedron(SupportA, SupportB, Simplex) then
		return {
			Depth = 0,
			Normal = vector_create(0, 1, 0),
			ContactA = vector_create(0, 0, 0),
			ContactB = vector_create(0, 0, 0),
		}
	end

	local Polytope : { SupportPoint } = { Simplex[1], Simplex[2], Simplex[3], Simplex[4] }
	local Faces : { Face } = {}

	local FaceA : Face? = MakeFace(Polytope, 1, 2, 3)
	local FaceB : Face? = MakeFace(Polytope, 1, 4, 2)
	local FaceC : Face? = MakeFace(Polytope, 1, 3, 4)
	local FaceD : Face? = MakeFace(Polytope, 2, 4, 3)

	if FaceA then Faces[#Faces + 1] = FaceA end
	if FaceB then Faces[#Faces + 1] = FaceB end
	if FaceC then Faces[#Faces + 1] = FaceC end
	if FaceD then Faces[#Faces + 1] = FaceD end

	local BestFace : Face? = FindClosestFace(Faces)
	if BestFace == nil then
		return {
			Depth = 0,
			Normal = vector_create(0, 1, 0),
			ContactA = vector_create(0, 0, 0),
			ContactB = vector_create(0, 0, 0),
		}
	end

	for _ = 1, EPA_MAX_ITERATIONS do
		BestFace = FindClosestFace(Faces)
		if BestFace == nil then
			break
		end

		local NewPoint : SupportPoint = Support(SupportA, SupportB, BestFace.Normal)
		local NewDistance : number = vector_dot(NewPoint.Point, BestFace.Normal)

		if NewDistance - BestFace.Distance <= EPA_TOLERANCE then
			local ContactA : vector, ContactB : vector = ComputeFaceContacts(Polytope, BestFace)
			return {
				Depth = BestFace.Distance,
				Normal = BestFace.Normal,
				ContactA = ContactA,
				ContactB = ContactB,
			}
		end

		local NewIndex : number = #Polytope + 1
		Polytope[NewIndex] = NewPoint

		local HorizonEdges : { Edge } = {}
		for FaceIndex : number = #Faces, 1, -1 do
			local Face : Face = Faces[FaceIndex]
			local FacePoint : vector = Polytope[Face.I1].Point
			if vector_dot(Face.Normal, NewPoint.Point - FacePoint) > EPSILON then
				AddUniqueEdge(HorizonEdges, Face.I1, Face.I2)
				AddUniqueEdge(HorizonEdges, Face.I2, Face.I3)
				AddUniqueEdge(HorizonEdges, Face.I3, Face.I1)
				table_remove(Faces, FaceIndex)
			end
		end

		for EdgeIndex : number = 1, #HorizonEdges do
			local Edge : Edge = HorizonEdges[EdgeIndex]
			local Face : Face? = MakeFace(Polytope, Edge.Start, Edge.Finish, NewIndex)
			if Face ~= nil then
				Faces[#Faces + 1] = Face
			end
		end
	end

	BestFace = FindClosestFace(Faces)
	if BestFace == nil then
		return {
			Depth = 0,
			Normal = vector_create(0, 1, 0),
			ContactA = vector_create(0, 0, 0),
			ContactB = vector_create(0, 0, 0),
		}
	end

	local ContactA : vector, ContactB : vector = ComputeFaceContacts(Polytope, BestFace)
	return {
		Depth = BestFace.Distance,
		Normal = BestFace.Normal,
		ContactA = ContactA,
		ContactB = ContactB,
	}
end

function GJK.SupportSphere(Center : vector, Radius : number) : SupportFunction
	return function(Direction : vector) : vector
		local Length : number = vector_magnitude(Direction)
		if Length < EPSILON then
			return Center
		end

		return Center + (Direction / Length) * Radius
	end
end

function GJK.SupportBox(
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

function GJK.SupportCapsule(PointA : vector, PointB : vector, Radius : number) : SupportFunction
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

function GJK.SupportCylinder(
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

function GJK.Test(SupportA : SupportFunction, SupportB : SupportFunction) : boolean
	local Hit : boolean = GJK.Intersects(SupportA, SupportB)
	return Hit
end

function GJK.TestWithManifold(
	SupportA : SupportFunction,
	SupportB : SupportFunction
) : (boolean, EPAResult?)
	local Hit : boolean, Simplex : { SupportPoint } = GJK.Intersects(SupportA, SupportB)
	if not Hit then
		return false, nil
	end

	return true, GJK.EPA(SupportA, SupportB, Simplex)
end

return GJK
