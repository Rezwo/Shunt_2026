--!strict
--!optimize 2
--!native

local vector_dot : (vector, vector) -> number = vector.dot
local vector_cross : (vector, vector) -> vector = vector.cross
local vector_create : (number, number, number) -> vector = vector.create
local vector_normalize : (vector) -> vector = vector.normalize
local vector_magnitude : (vector) -> number = vector.magnitude

local abs : (number) -> number = math.abs
local sqrt : (number) -> number = math.sqrt
local huge : number = math.huge

local EPSILON : number = 1e-8
local GJK_MAX_ITERATIONS : number = 64
local EPA_MAX_ITERATIONS : number = 64
local EPA_TOLERANCE : number = 1e-5

export type SupportFunction = (Direction : vector) -> vector

export type GJKResult = {
	Intersecting : boolean,
	Simplex : { vector },
}

export type EPAResult = {
	Depth : number,
	Normal : vector,
	ContactA : vector,
	ContactB : vector,
}

local GJK = {}

local function Support(SupportA : SupportFunction, SupportB : SupportFunction, Direction : vector) : vector
	return SupportA(Direction) - SupportB(-Direction)
end

local function NegateVec(V : vector) : vector
	return vector_create(-V.x, -V.y, -V.z)
end

local function SameDirection(A : vector, B : vector) : boolean
	return vector_dot(A, B) > 0
end

-- Returns the closest point on the simplex to the origin and updates the simplex.
-- Returns true if the origin is contained in the simplex.
local function DoSimplex(Simplex : { vector }, Direction : { vector }) : boolean
	local Count : number = #Simplex

	if Count == 2 then
		-- Line case
		local B : vector = Simplex[1]
		local A : vector = Simplex[2]
		local AB : vector = B - A
		local AO : vector = NegateVec(A)

		if SameDirection(AB, AO) then
			Direction[1] = vector_cross(vector_cross(AB, AO), AB)
		else
			Simplex[1] = A
			Direction[1] = AO
		end
		return false

	elseif Count == 3 then
		-- Triangle case
		local C : vector = Simplex[1]
		local B : vector = Simplex[2]
		local A : vector = Simplex[3]
		local AB : vector = B - A
		local AC : vector = C - A
		local AO : vector = NegateVec(A)
		local ABC : vector = vector_cross(AB, AC)

		if SameDirection(vector_cross(ABC, AC), AO) then
			if SameDirection(AC, AO) then
				Simplex[1] = C
				Simplex[2] = A
				Direction[1] = vector_cross(vector_cross(AC, AO), AC)
			else
				if SameDirection(AB, AO) then
					Simplex[1] = B
					Simplex[2] = A
					Direction[1] = vector_cross(vector_cross(AB, AO), AB)
				else
					Simplex[1] = A
					Direction[1] = AO
				end
			end
		else
			if SameDirection(vector_cross(AB, ABC), AO) then
				if SameDirection(AB, AO) then
					Simplex[1] = B
					Simplex[2] = A
					Direction[1] = vector_cross(vector_cross(AB, AO), AB)
				else
					Simplex[1] = A
					Direction[1] = AO
				end
			else
				if SameDirection(ABC, AO) then
					Direction[1] = ABC
				else
					local TempB : vector = Simplex[2]
					local TempC : vector = Simplex[1]
					Simplex[1] = TempB
					Simplex[2] = TempC
					Direction[1] = NegateVec(ABC)
				end
			end
		end
		return false

	else
		-- Tetrahedron case
		local D : vector = Simplex[1]
		local C : vector = Simplex[2]
		local B : vector = Simplex[3]
		local A : vector = Simplex[4]
		local AB : vector = B - A
		local AC : vector = C - A
		local AD : vector = D - A
		local AO : vector = NegateVec(A)

		local ABC : vector = vector_cross(AB, AC)
		local ACD : vector = vector_cross(AC, AD)
		local ADB : vector = vector_cross(AD, AB)

		if SameDirection(ABC, AO) then
			Simplex[1] = C
			Simplex[2] = B
			Simplex[3] = A
			Direction[1] = ABC
			return DoSimplex(Simplex, Direction)
		end
		if SameDirection(ACD, AO) then
			Simplex[1] = D
			Simplex[2] = C
			Simplex[3] = A
			Direction[1] = ACD
			return DoSimplex(Simplex, Direction)
		end
		if SameDirection(ADB, AO) then
			Simplex[1] = B
			Simplex[2] = D
			Simplex[3] = A
			Direction[1] = ADB
			return DoSimplex(Simplex, Direction)
		end

		return true
	end
end

-- Core GJK intersection test.
function GJK.Intersects(SupportA : SupportFunction, SupportB : SupportFunction) : (boolean, { vector })
	local InitDirection : vector = vector_create(1, 0, 0)
	local Support0 : vector = Support(SupportA, SupportB, InitDirection)

	local Simplex : { vector } = { Support0 }
	local Direction : { vector } = { NegateVec(Support0) }

	for _ = 1, GJK_MAX_ITERATIONS do
		local D : vector = Direction[1]
		if vector_dot(D, D) < EPSILON * EPSILON then
			break
		end

		local NewPoint : vector = Support(SupportA, SupportB, D)

		if vector_dot(NewPoint, D) < 0 then
			return false, Simplex
		end

		Simplex[#Simplex + 1] = NewPoint

		if DoSimplex(Simplex, Direction) then
			return true, Simplex
		end
	end

	return false, Simplex
end

-- EPA: Expanding Polytope Algorithm.
-- Expects a tetrahedron simplex from GJK (4 points confirming intersection).
-- Returns penetration depth, world-space separation normal, and contact points.
export type EPAFace = {
	Normal : vector,
	Distance : number,
	A : vector,
	B : vector,
	C : vector,
}

local function GetFaceNormalAndDist(A : vector, B : vector, C : vector) : (vector, number)
	local AB : vector = B - A
	local AC : vector = C - A
	local N : vector = vector_cross(AB, AC)
	local Len : number = vector_magnitude(N)
	if Len < EPSILON then
		return vector_create(0, 1, 0), 0
	end
	N = N / Len
	local Dist : number = vector_dot(N, A)
	if Dist < 0 then
		N = NegateVec(N)
		Dist = -Dist
	end
	return N, Dist
end

function GJK.EPA(
	SupportA : SupportFunction,
	SupportB : SupportFunction,
	Simplex : { vector }
) : EPAResult
	-- Ensure we have a tetrahedron (4 points). If simplex is degenerate, return zero.
	if #Simplex < 4 then
		return { Depth = 0, Normal = vector_create(0, 1, 0), ContactA = vector_create(0, 0, 0), ContactB = vector_create(0, 0, 0) }
	end

	local Polytope : { vector } = { Simplex[1], Simplex[2], Simplex[3], Simplex[4] }

	-- Faces as {index triples into Polytope}
	type FaceTri = { number }
	local Faces : { FaceTri } = {
		{ 1, 2, 3 }, { 1, 3, 4 }, { 1, 4, 2 }, { 2, 4, 3 },
	}

	local BestNormal : vector = vector_create(0, 1, 0)
	local BestDist : number = huge

	for _ = 1, EPA_MAX_ITERATIONS do
		BestDist = huge
		local BestFace : FaceTri = Faces[1]

		for _, Face in Faces do
			local N : vector, D : number = GetFaceNormalAndDist(
				Polytope[Face[1]],
				Polytope[Face[2]],
				Polytope[Face[3]]
			)
			if D < BestDist then
				BestDist = D
				BestNormal = N
				BestFace = Face
			end
		end

		local NewPoint : vector = Support(SupportA, SupportB, BestNormal)
		local NewDist : number = vector_dot(BestNormal, NewPoint)

		if abs(NewDist - BestDist) < EPA_TOLERANCE then
			break
		end

		-- Expand: find horizon edges, remove visible faces, add new faces
		local NewIndex : number = #Polytope + 1
		Polytope[NewIndex] = NewPoint

		local UniqueEdges : { { number } } = {}
		local VisibleMap : { boolean } = {}

		for FaceIdx : number = 1, #Faces do
			local Face : FaceTri = Faces[FaceIdx]
			local FaceN : vector, _ = GetFaceNormalAndDist(
				Polytope[Face[1]], Polytope[Face[2]], Polytope[Face[3]]
			)
			if vector_dot(FaceN, NewPoint - Polytope[Face[1]]) > 0 then
				VisibleMap[FaceIdx] = true
				local Edges : { { number } } = {
					{ Face[1], Face[2] }, { Face[2], Face[3] }, { Face[3], Face[1] },
				}
				for _, Edge in Edges do
					local Unique : boolean = true
					for EdgeIdx : number = #UniqueEdges, 1, -1 do
						local E : { number } = UniqueEdges[EdgeIdx]
						if E[1] == Edge[2] and E[2] == Edge[1] then
							table.remove(UniqueEdges, EdgeIdx)
							Unique = false
							break
						end
					end
					if Unique then
						table.insert(UniqueEdges, Edge)
					end
				end
			end
		end

		-- Remove visible faces (in reverse to preserve indices)
		for FaceIdx : number = #Faces, 1, -1 do
			if VisibleMap[FaceIdx] then
				table.remove(Faces, FaceIdx)
			end
		end

		-- Add new faces from horizon edges to new point
		for _, Edge in UniqueEdges do
			table.insert(Faces, { Edge[1], Edge[2], NewIndex })
		end

		if #Faces == 0 then
			break
		end
	end

	-- Compute approximate contact points via barycentric on best face
	local ContactA : vector = vector_create(0, 0, 0)
	local ContactB : vector = vector_create(0, 0, 0)
	if #Faces > 0 then
		local BestFaceIdx : number = 1
		local BestD2 : number = huge
		for FaceIdx : number = 1, #Faces do
			local Face : FaceTri = Faces[FaceIdx]
			local _, D : number = GetFaceNormalAndDist(
				Polytope[Face[1]], Polytope[Face[2]], Polytope[Face[3]]
			)
			if D < BestD2 then
				BestD2 = D
				BestFaceIdx = FaceIdx
			end
		end
		local F = Faces[BestFaceIdx]
		local FaceCenter : vector = (Polytope[F[1]] + Polytope[F[2]] + Polytope[F[3]]) / 3
		local HalfDepth : vector = BestNormal * (BestDist * 0.5)
		ContactA = FaceCenter + HalfDepth
		ContactB = FaceCenter - HalfDepth
	end

	return {
		Depth = BestDist,
		Normal = BestNormal,
		ContactA = ContactA,
		ContactB = ContactB,
	}
end

-- ─── Built-in Support Functions ───────────────────────────────────────────────

-- Sphere: center + radius * direction
function GJK.SupportSphere(Center : vector, Radius : number) : SupportFunction
	return function(Direction : vector) : vector
		local Len : number = vector_magnitude(Direction)
		if Len < EPSILON then
			return Center
		end
		return Center + (Direction / Len) * Radius
	end
end

-- Box: support via dot product with each axis
function GJK.SupportBox(
	Center : vector,
	XAxis : vector, YAxis : vector, ZAxis : vector,
	HalfX : number, HalfY : number, HalfZ : number
) : SupportFunction
	return function(Direction : vector) : vector
		local SX : number = if vector_dot(XAxis, Direction) >= 0 then HalfX else -HalfX
		local SY : number = if vector_dot(YAxis, Direction) >= 0 then HalfY else -HalfY
		local SZ : number = if vector_dot(ZAxis, Direction) >= 0 then HalfZ else -HalfZ
		return Center + XAxis * SX + YAxis * SY + ZAxis * SZ
	end
end

-- Capsule: choose endpoint, then push outward by radius
function GJK.SupportCapsule(PointA : vector, PointB : vector, Radius : number) : SupportFunction
	return function(Direction : vector) : vector
		local DotA : number = vector_dot(PointA, Direction)
		local DotB : number = vector_dot(PointB, Direction)
		local Base : vector = if DotA > DotB then PointA else PointB
		local Len : number = vector_magnitude(Direction)
		if Len < EPSILON then
			return Base
		end
		return Base + (Direction / Len) * Radius
	end
end

-- Cylinder: project onto disc or side depending on direction
function GJK.SupportCylinder(
	PointA : vector, PointB : vector,
	AxisDirection : vector, Height : number, Radius : number
) : SupportFunction
	return function(Direction : vector) : vector
		local AxisProj : number = vector_dot(Direction, AxisDirection)
		local Radial : vector = Direction - AxisDirection * AxisProj
		local RadialLen : number = vector_magnitude(Radial)

		local CapCenter : vector = if AxisProj >= 0 then PointB else PointA

		if RadialLen < EPSILON then
			return CapCenter
		end

		local RadialDir : vector = Radial / RadialLen
		return CapCenter + RadialDir * Radius
	end
end

-- ─── Convenience collision test ───────────────────────────────────────────────

function GJK.Test(SupportA : SupportFunction, SupportB : SupportFunction) : boolean
	local Hit : boolean = GJK.Intersects(SupportA, SupportB)
	return Hit
end

function GJK.TestWithManifold(
	SupportA : SupportFunction,
	SupportB : SupportFunction
) : (boolean, EPAResult?)
	local Hit : boolean, Simplex : { vector } = GJK.Intersects(SupportA, SupportB)
	if not Hit then
		return false, nil
	end
	local Manifold : EPAResult = GJK.EPA(SupportA, SupportB, Simplex)
	return true, Manifold
end

return GJK
