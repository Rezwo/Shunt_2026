--!strict
--!optimize 2
--!native

local sqrt : (number) -> number = math.sqrt
local abs : (number) -> number = math.abs
local huge : number = math.huge
local max : (...number) -> number = math.max

local table_create = table.create

local vector_dot : (vector, vector) -> number = vector.dot
local vector_cross : (vector, vector) -> vector = vector.cross
local vector_create : (number, number, number) -> vector = vector.create

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new

type Vertices = { Vector3 }

type Axis = {
	HalfExtent : number,
	Normal : Vector3,
}

type Axes = { Axis }

local EPSILON : number = 1e-10
local EDGE_AXIS_EPSILON : number = 1e-6

local SeparatingAxisTheorem = {}

local function ToNativeVector(Value : Vector3) : vector
	return vector_create(Value.X, Value.Y, Value.Z)
end

local function ToVector3(Value : vector) : Vector3
	return Vector3_new(Value.x, Value.y, Value.z)
end

local function ToNativeVertices(VerticesList : Vertices) : { vector }
	local NativeVertices : { vector } = table_create(#VerticesList) :: { vector }

	for Index, Vertex in VerticesList do
		NativeVertices[Index] = ToNativeVector(Vertex)
	end

	return NativeVertices
end

local function ToNativeAxisNormals(AxesList : Axes) : { vector }
	local NativeAxes : { vector } = table_create(#AxesList) :: { vector }

	for Index, AxisData in AxesList do
		NativeAxes[Index] = ToNativeVector(AxisData.Normal)
	end

	return NativeAxes
end

local function ProjectVertices(AxisNormal : vector, VerticesList : { vector }) : (number, number)
	local Minimum : number = huge
	local Maximum : number = -huge

	for _, Vertex in VerticesList do
		local Projection : number = vector_dot(AxisNormal, Vertex)
		if Projection < Minimum then Minimum = Projection end
		if Projection > Maximum then Maximum = Projection end
	end

	return Minimum, Maximum
end

@native
function SeparatingAxisTheorem.TestBoxBoxFast(
	AX : vector, AY : vector, AZ : vector,
	AHx : number, AHy : number, AHz : number,
	BX : vector, BY : vector, BZ : vector,
	BHx : number, BHy : number, BHz : number,
	Ox : number, Oy : number, Oz : number
) : boolean
	local OVec : vector = vector_create(Ox, Oy, Oz)

	local Tx : number = vector_dot(AX, OVec)
	local Ty : number = vector_dot(AY, OVec)
	local Tz : number = vector_dot(AZ, OVec)

	local R00 : number = vector_dot(AX, BX) local R01 : number = vector_dot(AX, BY) local R02 : number = vector_dot(AX, BZ)
	local R10 : number = vector_dot(AY, BX) local R11 : number = vector_dot(AY, BY) local R12 : number = vector_dot(AY, BZ)
	local R20 : number = vector_dot(AZ, BX) local R21 : number = vector_dot(AZ, BY) local R22 : number = vector_dot(AZ, BZ)

	local Scale : number = max(AHx, AHy, AHz, BHx, BHy, BHz, 1)
	local E : number = max(1e-8, EDGE_AXIS_EPSILON * Scale)
	local A00 : number = abs(R00)+E local A01 : number = abs(R01)+E local A02 : number = abs(R02)+E
	local A10 : number = abs(R10)+E local A11 : number = abs(R11)+E local A12 : number = abs(R12)+E
	local A20 : number = abs(R20)+E local A21 : number = abs(R21)+E local A22 : number = abs(R22)+E

	if abs(Tx) > AHx + BHx*A00 + BHy*A01 + BHz*A02 then return false end
	if abs(Ty) > AHy + BHx*A10 + BHy*A11 + BHz*A12 then return false end
	if abs(Tz) > AHz + BHx*A20 + BHy*A21 + BHz*A22 then return false end

	local Sx : number = R00*Tx + R10*Ty + R20*Tz
	local Sy : number = R01*Tx + R11*Ty + R21*Tz
	local Sz : number = R02*Tx + R12*Ty + R22*Tz

	if abs(Sx) > BHx + AHx*A00 + AHy*A10 + AHz*A20 then return false end
	if abs(Sy) > BHy + AHx*A01 + AHy*A11 + AHz*A21 then return false end
	if abs(Sz) > BHz + AHx*A02 + AHy*A12 + AHz*A22 then return false end

	if abs(R10*Tz-R20*Ty) > AHy*A20+AHz*A10+BHy*A02+BHz*A01 then return false end
	if abs(R11*Tz-R21*Ty) > AHy*A21+AHz*A11+BHx*A02+BHz*A00 then return false end
	if abs(R12*Tz-R22*Ty) > AHy*A22+AHz*A12+BHx*A01+BHy*A00 then return false end
	if abs(R20*Tx-R00*Tz) > AHx*A20+AHz*A00+BHy*A12+BHz*A11 then return false end
	if abs(R21*Tx-R01*Tz) > AHx*A21+AHz*A01+BHx*A12+BHz*A10 then return false end
	if abs(R22*Tx-R02*Tz) > AHx*A22+AHz*A02+BHx*A11+BHy*A10 then return false end
	if abs(R00*Ty-R10*Tx) > AHx*A10+AHy*A00+BHy*A22+BHz*A21 then return false end
	if abs(R01*Ty-R11*Tx) > AHx*A11+AHy*A01+BHx*A22+BHz*A20 then return false end
	if abs(R02*Ty-R12*Tx) > AHx*A12+AHy*A02+BHx*A21+BHy*A20 then return false end

	return true
end

function SeparatingAxisTheorem.Test(
	CoordinateFrameA : CFrame,
	VerticesA : Vertices,
	AxesA : Axes,
	CoordinateFrameB : CFrame,
	VerticesB : Vertices,
	AxesB : Axes
) : boolean
	local PosA : vector = ToNativeVector(CoordinateFrameA.Position)
	local PosB : vector = ToNativeVector(CoordinateFrameB.Position)
	local NativeVerticesA : { vector } = ToNativeVertices(VerticesA)
	local NativeVerticesB : { vector } = ToNativeVertices(VerticesB)
	local NativeAxesA : { vector } = ToNativeAxisNormals(AxesA)
	local NativeAxesB : { vector } = ToNativeAxisNormals(AxesB)

	for IndexA, AxisA : Axis in AxesA do
		local NormalA : vector = NativeAxesA[IndexA]
		local HalfExtentA : number = AxisA.HalfExtent

		local MinimumB : number, MaximumB : number = ProjectVertices(NormalA, NativeVerticesB)
		local CenterProjectionA : number = vector_dot(NormalA, PosA)
		local MinimumA : number = CenterProjectionA - HalfExtentA
		local MaximumA : number = CenterProjectionA + HalfExtentA

		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false
		end
	end

	for IndexB, AxisB : Axis in AxesB do
		local NormalB : vector = NativeAxesB[IndexB]
		local HalfExtentB : number = AxisB.HalfExtent

		local MinimumA : number, MaximumA : number = ProjectVertices(NormalB, NativeVerticesA)
		local CenterProjectionB : number = vector_dot(NormalB, PosB)
		local MinimumB : number = CenterProjectionB - HalfExtentB
		local MaximumB : number = CenterProjectionB + HalfExtentB

		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false
		end
	end

	for IndexA, _ : Axis in AxesA do
		local NormalA : vector = NativeAxesA[IndexA]

		for IndexB, _ : Axis in AxesB do
			local CrossAxis : vector = vector_cross(NormalA, NativeAxesB[IndexB])
			local AxisMagnitudeSquared : number = vector_dot(CrossAxis, CrossAxis)
			if AxisMagnitudeSquared < EPSILON then
				continue
			end

			local MinimumA : number, MaximumA : number = ProjectVertices(CrossAxis, NativeVerticesA)
			local MinimumB : number, MaximumB : number = ProjectVertices(CrossAxis, NativeVerticesB)

			if MaximumA < MinimumB or MaximumB < MinimumA then
				return false
			end
		end
	end

	return true
end

function SeparatingAxisTheorem.TestWithPenetration(
	CoordinateFrameA : CFrame,
	VerticesA : Vertices,
	AxesA : Axes,
	CoordinateFrameB : CFrame,
	VerticesB : Vertices,
	AxesB : Axes
) : (boolean, number?, Vector3?)
	local MinimumPenetration : number = huge
	local MinimumAxis : vector? = nil
	local DirectionAToB : vector = ToNativeVector(CoordinateFrameB.Position - CoordinateFrameA.Position)
	local PosA : vector = ToNativeVector(CoordinateFrameA.Position)
	local PosB : vector = ToNativeVector(CoordinateFrameB.Position)
	local NativeVerticesA : { vector } = ToNativeVertices(VerticesA)
	local NativeVerticesB : { vector } = ToNativeVertices(VerticesB)
	local NativeAxesA : { vector } = ToNativeAxisNormals(AxesA)
	local NativeAxesB : { vector } = ToNativeAxisNormals(AxesB)

	for IndexA, AxisA : Axis in AxesA do
		local NormalA : vector = NativeAxesA[IndexA]
		local HalfExtentA : number = AxisA.HalfExtent

		local MinimumB : number, MaximumB : number = ProjectVertices(NormalA, NativeVerticesB)
		local CenterProjectionA : number = vector_dot(NormalA, PosA)
		local MinimumA : number = CenterProjectionA - HalfExtentA
		local MaximumA : number = CenterProjectionA + HalfExtentA

		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false, nil, nil
		end

		local PenetrationRight : number = MaximumA - MinimumB
		local PenetrationLeft : number = MaximumB - MinimumA
		local Penetration : number = if PenetrationRight < PenetrationLeft then PenetrationRight else PenetrationLeft
		if Penetration < MinimumPenetration then
			MinimumPenetration = Penetration
			MinimumAxis = if vector_dot(NormalA, DirectionAToB) >= 0 then NormalA else -NormalA
		end
	end

	for IndexB, AxisB : Axis in AxesB do
		local NormalB : vector = NativeAxesB[IndexB]
		local HalfExtentB : number = AxisB.HalfExtent

		local MinimumA : number, MaximumA : number = ProjectVertices(NormalB, NativeVerticesA)
		local CenterProjectionB : number = vector_dot(NormalB, PosB)
		local MinimumB : number = CenterProjectionB - HalfExtentB
		local MaximumB : number = CenterProjectionB + HalfExtentB

		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false, nil, nil
		end

		local PenetrationRight : number = MaximumA - MinimumB
		local PenetrationLeft : number = MaximumB - MinimumA
		local Penetration : number = if PenetrationRight < PenetrationLeft then PenetrationRight else PenetrationLeft
		if Penetration < MinimumPenetration then
			MinimumPenetration = Penetration
			MinimumAxis = if vector_dot(NormalB, DirectionAToB) >= 0 then NormalB else -NormalB
		end
	end

	for IndexA, _ : Axis in AxesA do
		local NormalA : vector = NativeAxesA[IndexA]

		for IndexB, _ : Axis in AxesB do
			local CrossAxis : vector = vector_cross(NormalA, NativeAxesB[IndexB])
			local AxisMagnitudeSquared : number = vector_dot(CrossAxis, CrossAxis)

			if AxisMagnitudeSquared < EPSILON then
				continue
			end

			local AxisMagnitude : number = sqrt(AxisMagnitudeSquared)
			local NormalizedAxis : vector = CrossAxis / AxisMagnitude

			local MinimumA : number, MaximumA : number = ProjectVertices(NormalizedAxis, NativeVerticesA)
			local MinimumB : number, MaximumB : number = ProjectVertices(NormalizedAxis, NativeVerticesB)

			if MaximumA < MinimumB or MaximumB < MinimumA then
				return false, nil, nil
			end

			local PenetrationRight : number = MaximumA - MinimumB
			local PenetrationLeft : number = MaximumB - MinimumA
			local Penetration : number = if PenetrationRight < PenetrationLeft then PenetrationRight else PenetrationLeft
			if Penetration < MinimumPenetration then
				MinimumPenetration = Penetration
				MinimumAxis = if vector_dot(NormalizedAxis, DirectionAToB) >= 0 then NormalizedAxis else -NormalizedAxis
			end
		end
	end

	return true, MinimumPenetration, if MinimumAxis == nil then nil else ToVector3(MinimumAxis)
end

return SeparatingAxisTheorem
