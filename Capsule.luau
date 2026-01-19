--!strict
--!optimize 2
--!native
--[[
	Capsule Module

	Represents a Capsule (pill/swept sphere) for collision detection.
	A capsule is defined by two endpoints forming a line segment and a radius.

	Optimizations:
	- Cached PointToWorldSpace function reference
	- Uses vector.magnitude instead of .Magnitude property access
	- Pre-computed bounding radius for early-out tests
	- Squared distance comparisons to avoid sqrt where possible
]]

-- Cached function reference (avoids method lookup overhead)
local PointToWorldSpace : (CFrame, Vector3) -> Vector3 = CFrame.identity.PointToWorldSpace
local VectorToWorldSpace : (CFrame, Vector3) -> Vector3 = CFrame.identity.VectorToWorldSpace

--============================================================================
-- Type Definitions
--============================================================================

export type CapsuleData = {
	-- Core properties
	CoordinateFrame : CFrame,
	Height : number,        -- Total height (end-to-end, not including radius caps)
	Radius : number,

	-- Derived properties (pre-computed for performance)
	Position : Vector3,     -- Center position
	PointA : Vector3,       -- Bottom endpoint of axis
	PointB : Vector3,       -- Top endpoint of axis
	BoundingRadius : number,-- For early-out tests
}

export type Capsule = CapsuleData & {
	Update : (self : Capsule, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Capsule, CoordinateFrame : CFrame) -> (),
	Clone : (self : Capsule) -> Capsule,
}

--============================================================================
-- Module Implementation
--============================================================================

type CapsuleImplementation = {
	__index : CapsuleImplementation,
	New : (CoordinateFrame : CFrame, Height : number, Radius : number) -> Capsule,
	FromPoints : (PointA : Vector3, PointB : Vector3, Radius : number) -> Capsule,
	FromPart : (Part : BasePart) -> Capsule,
	GetCapsuleData : (CoordinateFrame : CFrame, Height : number, Radius : number) -> (Vector3, Vector3),
	Update : (self : Capsule, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Capsule, CoordinateFrame : CFrame) -> (),
	Clone : (self : Capsule) -> Capsule,
}

local Capsule : CapsuleImplementation = {} :: CapsuleImplementation
Capsule.__index = Capsule

--[[
	Compute endpoints for a capsule.
	The capsule axis extends along the Y-axis of the CFrame.

	Returns:
	- PointA: Bottom endpoint
	- PointB: Top endpoint
]]
function Capsule.GetCapsuleData(CoordinateFrame : CFrame, Height : number, Radius : number) : (Vector3, Vector3)
	local HalfHeight : number = Height * 0.5
	local AxisOffset : Vector3 = Vector3.new(0, HalfHeight, 0)

	local PointA : Vector3 = PointToWorldSpace(CoordinateFrame, -AxisOffset)
	local PointB : Vector3 = PointToWorldSpace(CoordinateFrame, AxisOffset)

	return PointA, PointB
end

--[[
	Create a new Capsule from a CFrame, Height, and Radius.
	The capsule axis extends along the Y-axis of the CFrame.
]]
function Capsule.New(CoordinateFrame : CFrame, Height : number, Radius : number) : Capsule
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, Height, Radius)

	local self = setmetatable({}, Capsule) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	-- Bounding radius: half-height + radius (for the spherical caps)
	self.BoundingRadius = Height * 0.5 + Radius

	return self
end

--[[
	Create a Capsule from two endpoints and a radius.
]]
function Capsule.FromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : Capsule
	local Center : Vector3 = (PointA + PointB) * 0.5
	local Axis : Vector3 = PointB - PointA
	local Height : number = Axis.Magnitude

	-- Build CFrame from center and axis direction
	local CoordinateFrame : CFrame
	if Height > 1e-6 then
		local UpVector : Vector3 = Axis.Unit
		-- Create CFrame with Y-axis along the capsule axis
		CoordinateFrame = CFrame.lookAlong(Center, UpVector:Cross(Vector3.xAxis).Unit, UpVector)
		if CoordinateFrame ~= CoordinateFrame then -- NaN check
			CoordinateFrame = CFrame.new(Center)
		end
	else
		CoordinateFrame = CFrame.new(Center)
	end

	local self = setmetatable({}, Capsule) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = Center
	self.PointA = PointA
	self.PointB = PointB
	self.BoundingRadius = Height * 0.5 + Radius

	return self
end

--[[
	Create a Capsule from a BasePart.
	Uses Y-axis as the capsule axis, with radius = min(X, Z) / 2.
]]
function Capsule.FromPart(Part : BasePart) : Capsule
	local Size : Vector3 = Part.Size
	local Radius : number = math.min(Size.X, Size.Z) * 0.5
	local Height : number = math.max(0, Size.Y - Radius * 2)

	return Capsule.New(Part.CFrame, Height, Radius)
end

--[[
	Update the capsule with a new CFrame and optionally new dimensions.
]]
function Capsule:Update(CoordinateFrame : CFrame, Height : number?, Radius : number?)
	local NewHeight : number = Height or self.Height
	local NewRadius : number = Radius or self.Radius
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, NewHeight, NewRadius)

	self.CoordinateFrame = CoordinateFrame
	self.Height = NewHeight
	self.Radius = NewRadius
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.BoundingRadius = NewHeight * 0.5 + NewRadius
end

--[[
	Update only the CFrame (faster if dimensions haven't changed).
]]
function Capsule:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, self.Height, self.Radius)

	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
end

--[[
	Clone the capsule.
]]
function Capsule:Clone() : Capsule
	return Capsule.New(self.CoordinateFrame, self.Height, self.Radius)
end

return Capsule
