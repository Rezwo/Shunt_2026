--!strict
--!optimize 2
--!native

local sqrt : (number) -> number = math.sqrt
local abs : (number) -> number = math.abs
local huge : number = math.huge

local dot : (vector, vector) -> number = vector.dot
local cross : (vector, vector) -> vector = vector.cross
local create : (number, number, number) -> vector = vector.create

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new

type Vertices = { Vector3 }

type Axis = {
	HalfExtent : number,
	Normal : Vector3,
}

type Axes = { Axis }

local EPSILON : number = 1e-10

local SeparatingAxisTheorem = {}

function SeparatingAxisTheorem.Test(
	CoordinateFrameA : CFrame,
	VerticesA : Vertices,
	AxesA : Axes,
	CoordinateFrameB : CFrame,
	VerticesB : Vertices,
	AxesB : Axes
) : boolean
	for _, AxisA : Axis in AxesA do
		local NormalA : Vector3 = AxisA.Normal
		local HalfExtentA : number = AxisA.HalfExtent

		local MinimumB : number = huge
		local MaximumB : number = -huge

		for _, VertexB : Vector3 in VerticesB do
			local Projection : number = dot(NormalA, VertexB)
			if Projection < MinimumB then MinimumB = Projection end
			if Projection > MaximumB then MaximumB = Projection end
		end

		local CenterProjectionA : number = dot(CoordinateFrameA.Position, NormalA)
		local MinimumA : number = CenterProjectionA - HalfExtentA
		local MaximumA : number = CenterProjectionA + HalfExtentA

		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false
		end
	end

	for _, AxisB : Axis in AxesB do
		local NormalB : Vector3 = AxisB.Normal
		local HalfExtentB : number = AxisB.HalfExtent

		local MinimumA : number = huge
		local MaximumA : number = -huge

		for _, VertexA : Vector3 in VerticesA do
			local Projection : number = dot(NormalB, VertexA)
			if Projection < MinimumA then MinimumA = Projection end
			if Projection > MaximumA then MaximumA = Projection end
		end

		local CenterProjectionB : number = dot(CoordinateFrameB.Position, NormalB)
		local MinimumB : number = CenterProjectionB - HalfExtentB
		local MaximumB : number = CenterProjectionB + HalfExtentB

		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false
		end
	end

	for _, AxisA : Axis in AxesA do
		for _, AxisB : Axis in AxesB do
			local CrossAxis : vector = cross(AxisA.Normal, AxisB.Normal)

			local AxisMagnitudeSquared : number = dot(CrossAxis, CrossAxis)
			if AxisMagnitudeSquared < EPSILON then
				continue
			end

			local MinimumA : number = huge
			local MaximumA : number = -huge

			for _, VertexA : Vector3 in VerticesA do
				local Projection : number = dot(CrossAxis, VertexA)
				if Projection < MinimumA then MinimumA = Projection end
				if Projection > MaximumA then MaximumA = Projection end
			end

			local MinimumB : number = huge
			local MaximumB : number = -huge

			for _, VertexB : Vector3 in VerticesB do
				local Projection : number = dot(CrossAxis, VertexB)
				if Projection < MinimumB then MinimumB = Projection end
				if Projection > MaximumB then MaximumB = Projection end
			end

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
	local MinimumAxis : Vector3? = nil
	local DirectionAToB : Vector3 = CoordinateFrameB.Position - CoordinateFrameA.Position

	for _, AxisA : Axis in AxesA do
		local NormalA : Vector3 = AxisA.Normal
		local HalfExtentA : number = AxisA.HalfExtent

		local MinimumB : number = huge
		local MaximumB : number = -huge

		for _, VertexB : Vector3 in VerticesB do
			local Projection : number = dot(NormalA, VertexB)
			if Projection < MinimumB then MinimumB = Projection end
			if Projection > MaximumB then MaximumB = Projection end
		end

		local CenterProjectionA : number = dot(CoordinateFrameA.Position, NormalA)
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
			MinimumAxis = if dot(NormalA, DirectionAToB) >= 0 then NormalA else -NormalA
		end
	end

	for _, AxisB : Axis in AxesB do
		local NormalB : Vector3 = AxisB.Normal
		local HalfExtentB : number = AxisB.HalfExtent

		local MinimumA : number = huge
		local MaximumA : number = -huge

		for _, VertexA : Vector3 in VerticesA do
			local Projection : number = dot(NormalB, VertexA)
			if Projection < MinimumA then MinimumA = Projection end
			if Projection > MaximumA then MaximumA = Projection end
		end

		local CenterProjectionB : number = dot(CoordinateFrameB.Position, NormalB)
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
			MinimumAxis = if dot(NormalB, DirectionAToB) >= 0 then NormalB else -NormalB
		end
	end

	for _, AxisA : Axis in AxesA do
		for _, AxisB : Axis in AxesB do
			local CrossAxis : vector = cross(AxisA.Normal, AxisB.Normal)
			local AxisMagnitudeSquared : number = dot(CrossAxis, CrossAxis)

			if AxisMagnitudeSquared < EPSILON then
				continue
			end

			local AxisMagnitude : number = sqrt(AxisMagnitudeSquared)
			local NormalizedAxis : vector = CrossAxis / AxisMagnitude

			local MinimumA : number = huge
			local MaximumA : number = -huge

			for _, VertexA : Vector3 in VerticesA do
				local Projection : number = dot(NormalizedAxis, VertexA)
				if Projection < MinimumA then MinimumA = Projection end
				if Projection > MaximumA then MaximumA = Projection end
			end

			local MinimumB : number = huge
			local MaximumB : number = -huge

			for _, VertexB : Vector3 in VerticesB do
				local Projection : number = dot(NormalizedAxis, VertexB)
				if Projection < MinimumB then MinimumB = Projection end
				if Projection > MaximumB then MaximumB = Projection end
			end

			if MaximumA < MinimumB or MaximumB < MinimumA then
				return false, nil, nil
			end

			local PenetrationRight : number = MaximumA - MinimumB
			local PenetrationLeft : number = MaximumB - MinimumA
			local Penetration : number = if PenetrationRight < PenetrationLeft then PenetrationRight else PenetrationLeft
			if Penetration < MinimumPenetration then
				MinimumPenetration = Penetration
				local NormalizedAxisVector3 : Vector3 = Vector3_new(NormalizedAxis.x, NormalizedAxis.y, NormalizedAxis.z)
				MinimumAxis = if dot(NormalizedAxis, DirectionAToB) >= 0 then NormalizedAxisVector3 else -NormalizedAxisVector3
			end
		end
	end

	return true, MinimumPenetration, MinimumAxis
end

return SeparatingAxisTheorem
