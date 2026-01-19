--!strict
--!optimize 2
--!native
--[[
	Cylinder Module

	Represents a Cylinder for collision detection.
	A cylinder is defined by two endpoints forming a line segment (the axis),
	a radius, and flat circular caps at both ends.

	Optimizations:
	- Cached PointToWorldSpace function reference
	- Uses vector.magnitude instead of .Magnitude property access
	- Pre-computed bounding radius for early-out tests
	- Squared distance comparisons to avoid sqrt where possible
]]

-- Cached function reference (avoids method lookup overhead)
local PointToWorldSpace : (CFrame, Vector3) -> Vector3 = CFrame.identity.PointToWorldSpace

--============================================================================
-- Type Definitions
--============================================================================

export type CylinderData = {
	-- Core properties
	CoordinateFrame : CFrame,
	Height : number,        -- Total height (distance between cap centers)
	Radius : number,

	-- Derived properties (pre-computed for performance)
	Position : Vector3,     -- Center position
	PointA : Vector3,       -- Bottom cap center
	PointB : Vector3,       -- Top cap center
	AxisDirection : Vector3,-- Unit vector along axis (from A to B)
	BoundingRadius : number,-- For early-out tests
}

export type Cylinder = CylinderData & {
	Update : (self : Cylinder, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Cylinder, CoordinateFrame : CFrame) -> (),
	Clone : (self : Cylinder) -> Cylinder,
}

--============================================================================
-- Module Implementation
--============================================================================

type CylinderImplementation = {
	__index : CylinderImplementation,
	New : (CoordinateFrame : CFrame, Height : number, Radius : number) -> Cylinder,
	FromPoints : (PointA : Vector3, PointB : Vector3, Radius : number) -> Cylinder,
	FromPart : (Part : BasePart) -> Cylinder,
	GetCylinderData : (CoordinateFrame : CFrame, Height : number) -> (Vector3, Vector3, Vector3),
	Update : (self : Cylinder, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Cylinder, CoordinateFrame : CFrame) -> (),
	Clone : (self : Cylinder) -> Cylinder,
}

local Cylinder : CylinderImplementation = {} :: CylinderImplementation
Cylinder.__index = Cylinder

--[[
	Compute endpoints and axis direction for a cylinder.
	The cylinder axis extends along the Y-axis of the CFrame.

	Returns:
	- PointA: Bottom cap center
	- PointB: Top cap center
	- AxisDirection: Unit vector along axis
]]
function Cylinder.GetCylinderData(CoordinateFrame : CFrame, Height : number) : (Vector3, Vector3, Vector3)
	local HalfHeight : number = Height * 0.5
	local AxisOffset : Vector3 = Vector3.new(0, HalfHeight, 0)

	local PointA : Vector3 = PointToWorldSpace(CoordinateFrame, -AxisOffset)
	local PointB : Vector3 = PointToWorldSpace(CoordinateFrame, AxisOffset)
	local AxisDirection : Vector3 = CoordinateFrame.YVector

	return PointA, PointB, AxisDirection
end

--[[
	Create a new Cylinder from a CFrame, Height, and Radius.
	The cylinder axis extends along the Y-axis of the CFrame.
]]
function Cylinder.New(CoordinateFrame : CFrame, Height : number, Radius : number) : Cylinder
	local PointA : Vector3, PointB : Vector3, AxisDirection : Vector3 = Cylinder.GetCylinderData(CoordinateFrame, Height)

	local self = setmetatable({}, Cylinder) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.AxisDirection = AxisDirection
	-- Bounding radius: diagonal from center to corner of bounding cylinder
	self.BoundingRadius = math.sqrt((Height * 0.5) ^ 2 + Radius ^ 2)

	return self
end

--[[
	Create a Cylinder from two endpoints and a radius.
]]
function Cylinder.FromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : Cylinder
	local Center : Vector3 = (PointA + PointB) * 0.5
	local Axis : Vector3 = PointB - PointA
	local Height : number = Axis.Magnitude

	-- Build CFrame from center and axis direction
	local CoordinateFrame : CFrame
	local AxisDirection : Vector3
	if Height > 1e-6 then
		AxisDirection = Axis.Unit
		-- Create CFrame with Y-axis along the cylinder axis
		local Right : Vector3 = AxisDirection:Cross(Vector3.xAxis)
		if Right.Magnitude < 1e-6 then
			Right = AxisDirection:Cross(Vector3.zAxis)
		end
		Right = Right.Unit
		local Forward : Vector3 = Right:Cross(AxisDirection).Unit
		CoordinateFrame = CFrame.fromMatrix(Center, Right, AxisDirection, -Forward)
	else
		CoordinateFrame = CFrame.new(Center)
		AxisDirection = Vector3.yAxis
	end

	local self = setmetatable({}, Cylinder) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = Center
	self.PointA = PointA
	self.PointB = PointB
	self.AxisDirection = AxisDirection
	self.BoundingRadius = math.sqrt((Height * 0.5) ^ 2 + Radius ^ 2)

	return self
end

--[[
	Create a Cylinder from a BasePart (assumes CylinderMesh or similar).
	Uses Y-axis as the cylinder axis.
]]
function Cylinder.FromPart(Part : BasePart) : Cylinder
	local Size : Vector3 = Part.Size
	local Radius : number = math.min(Size.X, Size.Z) * 0.5
	local Height : number = Size.Y

	return Cylinder.New(Part.CFrame, Height, Radius)
end

--[[
	Update the cylinder with a new CFrame and optionally new dimensions.
]]
function Cylinder:Update(CoordinateFrame : CFrame, Height : number?, Radius : number?)
	local NewHeight : number = Height or self.Height
	local NewRadius : number = Radius or self.Radius
	local PointA : Vector3, PointB : Vector3, AxisDirection : Vector3 = Cylinder.GetCylinderData(CoordinateFrame, NewHeight)

	self.CoordinateFrame = CoordinateFrame
	self.Height = NewHeight
	self.Radius = NewRadius
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.AxisDirection = AxisDirection
	self.BoundingRadius = math.sqrt((NewHeight * 0.5) ^ 2 + NewRadius ^ 2)
end

--[[
	Update only the CFrame (faster if dimensions haven't changed).
]]
function Cylinder:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local PointA : Vector3, PointB : Vector3, AxisDirection : Vector3 = Cylinder.GetCylinderData(CoordinateFrame, self.Height)

	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.AxisDirection = AxisDirection
end

--[[
	Clone the cylinder.
]]
function Cylinder:Clone() : Cylinder
	return Cylinder.New(self.CoordinateFrame, self.Height, self.Radius)
end

return Cylinder
