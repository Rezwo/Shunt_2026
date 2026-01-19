--!strict
--!optimize 2
--!native
--[[
	Separating Axis Theorem Module
	
	Implements the Separating Axis Theorem for detecting collisions between
	two Oriented Bounding Boxes.
	
	Optimizations:
	- vector.dot / vector.cross (faster than method calls)
	- Half-extent stored with normal for direct projection math
	- Early exit on first separating axis found
	- Skips degenerate cross products (parallel edges)
]]

--============================================================================
-- Type Definitions
--============================================================================

type Vertices = { Vector3 }

type Axis = {
	HalfExtent : number,
	Normal : Vector3,
}

type Axes = { Axis }

--============================================================================
-- Constants
--============================================================================

local EPSILON : number = 1e-10

--============================================================================
-- Module Implementation
--============================================================================

local SeparatingAxisTheorem = {}

--[[
	Test collision between two Oriented Bounding Boxes using Separating Axis Theorem.
	
	Parameters:
	- CoordinateFrameA, VerticesA, AxesA: First box data
	- CoordinateFrameB, VerticesB, AxesB: Second box data
	
	Returns true if boxes are colliding.
]]
function SeparatingAxisTheorem.Test(
	CoordinateFrameA : CFrame,
	VerticesA : Vertices,
	AxesA : Axes,
	CoordinateFrameB : CFrame,
	VerticesB : Vertices,
	AxesB : Axes
) : boolean
	-- Test face normals from box A (3 axes)
	for _, AxisA : Axis in AxesA do
		local NormalA : Vector3 = AxisA.Normal
		local HalfExtentA : number = AxisA.HalfExtent
		
		-- Project all of B's vertices onto this axis
		local MinimumB : number = math.huge
		local MaximumB : number = -math.huge
		
		for _, VertexB : Vector3 in VerticesB do
			local Projection : number = vector.dot(NormalA, VertexB)
			if Projection < MinimumB then MinimumB = Projection end
			if Projection > MaximumB then MaximumB = Projection end
		end
		
		-- For A, use center + halfExtent (faster than projecting all vertices)
		local CenterProjectionA : number = vector.dot(CoordinateFrameA.Position, NormalA)
		local MinimumA : number = CenterProjectionA - HalfExtentA
		local MaximumA : number = CenterProjectionA + HalfExtentA
		
		-- Check for separation
		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false
		end
	end
	
	-- Test face normals from box B (3 axes)
	for _, AxisB : Axis in AxesB do
		local NormalB : Vector3 = AxisB.Normal
		local HalfExtentB : number = AxisB.HalfExtent
		
		-- Project all of A's vertices onto this axis
		local MinimumA : number = math.huge
		local MaximumA : number = -math.huge
		
		for _, VertexA : Vector3 in VerticesA do
			local Projection : number = vector.dot(NormalB, VertexA)
			if Projection < MinimumA then MinimumA = Projection end
			if Projection > MaximumA then MaximumA = Projection end
		end
		
		-- For B, use center + halfExtent
		local CenterProjectionB : number = vector.dot(CoordinateFrameB.Position, NormalB)
		local MinimumB : number = CenterProjectionB - HalfExtentB
		local MaximumB : number = CenterProjectionB + HalfExtentB
		
		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false
		end
	end
	
	-- Test edge cross products (9 combinations)
	for _, AxisA : Axis in AxesA do
		for _, AxisB : Axis in AxesB do
			local CrossAxis : vector = vector.cross(AxisA.Normal, AxisB.Normal)
			
			-- Skip degenerate axes (parallel edges)
			local AxisMagnitudeSquared : number = vector.dot(CrossAxis, CrossAxis)
			if AxisMagnitudeSquared < EPSILON then
				continue
			end
			
			-- Project all vertices (can't use center trick for edge axes)
			local MinimumA : number = math.huge
			local MaximumA : number = -math.huge
			
			for _, VertexA : Vector3 in VerticesA do
				local Projection : number = vector.dot(CrossAxis, VertexA)
				if Projection < MinimumA then MinimumA = Projection end
				if Projection > MaximumA then MaximumA = Projection end
			end
			
			local MinimumB : number = math.huge
			local MaximumB : number = -math.huge
			
			for _, VertexB : Vector3 in VerticesB do
				local Projection : number = vector.dot(CrossAxis, VertexB)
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

--[[
	Test collision with penetration depth calculation.
	
	Returns:
	- IsColliding: boolean
	- PenetrationDepth: number (or nil if not colliding)
	- PenetrationAxis: Vector3 pointing from A to B (or nil if not colliding)
]]
function SeparatingAxisTheorem.TestWithPenetration(
	CoordinateFrameA : CFrame,
	VerticesA : Vertices,
	AxesA : Axes,
	CoordinateFrameB : CFrame,
	VerticesB : Vertices,
	AxesB : Axes
) : (boolean, number?, Vector3?)
	local MinimumPenetration : number = math.huge
	local MinimumAxis : Vector3? = nil
	local DirectionAToB : Vector3 = CoordinateFrameB.Position - CoordinateFrameA.Position
	
	-- Test face normals from box A
	for _, AxisA : Axis in AxesA do
		local NormalA : Vector3 = AxisA.Normal
		local HalfExtentA : number = AxisA.HalfExtent
		
		local MinimumB : number = math.huge
		local MaximumB : number = -math.huge
		
		for _, VertexB : Vector3 in VerticesB do
			local Projection : number = vector.dot(NormalA, VertexB)
			if Projection < MinimumB then MinimumB = Projection end
			if Projection > MaximumB then MaximumB = Projection end
		end
		
		local CenterProjectionA : number = vector.dot(CoordinateFrameA.Position, NormalA)
		local MinimumA : number = CenterProjectionA - HalfExtentA
		local MaximumA : number = CenterProjectionA + HalfExtentA
		
		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false, nil, nil
		end
		
		local Penetration : number = math.min(MaximumA - MinimumB, MaximumB - MinimumA)
		if Penetration < MinimumPenetration then
			MinimumPenetration = Penetration
			MinimumAxis = if vector.dot(NormalA, DirectionAToB) >= 0 then NormalA else -NormalA
		end
	end
	
	-- Test face normals from box B
	for _, AxisB : Axis in AxesB do
		local NormalB : Vector3 = AxisB.Normal
		local HalfExtentB : number = AxisB.HalfExtent
		
		local MinimumA : number = math.huge
		local MaximumA : number = -math.huge
		
		for _, VertexA : Vector3 in VerticesA do
			local Projection : number = vector.dot(NormalB, VertexA)
			if Projection < MinimumA then MinimumA = Projection end
			if Projection > MaximumA then MaximumA = Projection end
		end
		
		local CenterProjectionB : number = vector.dot(CoordinateFrameB.Position, NormalB)
		local MinimumB : number = CenterProjectionB - HalfExtentB
		local MaximumB : number = CenterProjectionB + HalfExtentB
		
		if MaximumA < MinimumB or MaximumB < MinimumA then
			return false, nil, nil
		end
		
		local Penetration : number = math.min(MaximumA - MinimumB, MaximumB - MinimumA)
		if Penetration < MinimumPenetration then
			MinimumPenetration = Penetration
			MinimumAxis = if vector.dot(NormalB, DirectionAToB) >= 0 then NormalB else -NormalB
		end
	end
	
	-- Test edge cross products
	for _, AxisA : Axis in AxesA do
		for _, AxisB : Axis in AxesB do
			local CrossAxis : vector = vector.cross(AxisA.Normal, AxisB.Normal)
			local AxisMagnitudeSquared : number = vector.dot(CrossAxis, CrossAxis)
			
			if AxisMagnitudeSquared < EPSILON then
				continue
			end
			
			-- Normalize for accurate penetration depth
			local AxisMagnitude : number = math.sqrt(AxisMagnitudeSquared)
			local NormalizedAxis : vector = CrossAxis / AxisMagnitude
			
			local MinimumA : number = math.huge
			local MaximumA : number = -math.huge
			
			for _, VertexA : Vector3 in VerticesA do
				local Projection : number = vector.dot(NormalizedAxis, VertexA)
				if Projection < MinimumA then MinimumA = Projection end
				if Projection > MaximumA then MaximumA = Projection end
			end
			
			local MinimumB : number = math.huge
			local MaximumB : number = -math.huge
			
			for _, VertexB : Vector3 in VerticesB do
				local Projection : number = vector.dot(NormalizedAxis, VertexB)
				if Projection < MinimumB then MinimumB = Projection end
				if Projection > MaximumB then MaximumB = Projection end
			end
			
			if MaximumA < MinimumB or MaximumB < MinimumA then
				return false, nil, nil
			end
			
			local Penetration : number = math.min(MaximumA - MinimumB, MaximumB - MinimumA)
			if Penetration < MinimumPenetration then
				MinimumPenetration = Penetration
				local NormalizedAxisVector3 : Vector3 = Vector3.new(NormalizedAxis.x, NormalizedAxis.y, NormalizedAxis.z)
				MinimumAxis = if vector.dot(NormalizedAxis, DirectionAToB) >= 0 then NormalizedAxisVector3 else -NormalizedAxisVector3
			end
		end
	end
	
	return true, MinimumPenetration, MinimumAxis
end

return SeparatingAxisTheorem
