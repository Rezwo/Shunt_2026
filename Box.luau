--!strict
--!optimize 2
--!native
--[[
	Box Module
	
	Represents an Oriented Bounding Box for collision detection.
	Pre-computes vertices and face normals for efficient Separating Axis Theorem testing.
	
	Optimizations:
	- Cached PointToWorldSpace function reference (avoids method lookup overhead)
	- Uses vector.magnitude instead of .Magnitude property access
	- Half-extent stored with normal for direct projection math
]]

-- Cached function reference (avoids method lookup overhead)
local PointToWorldSpace : (CFrame, Vector3) -> Vector3 = CFrame.identity.PointToWorldSpace

--============================================================================
-- Type Definitions
--============================================================================

export type Axis = {
	HalfExtent : number,
	Normal : Vector3,
}

export type BoxData = {
	CoordinateFrame : CFrame,
	Size : Vector3,
	Position : Vector3,
	BoundingRadius : number,
	Vertices : { Vector3 },
	Axes : { Axis },
}

export type Box = BoxData & {
	Update : (self : Box, CoordinateFrame : CFrame, Size : Vector3?) -> (),
	UpdateCoordinateFrame : (self : Box, CoordinateFrame : CFrame) -> (),
	Clone : (self : Box) -> Box,
}

--============================================================================
-- Module Implementation
--============================================================================

type BoxImplementation = {
	__index : BoxImplementation,
	New : (CoordinateFrame : CFrame, Size : Vector3) -> Box,
	FromPart : (Part : BasePart) -> Box,
	GetBoxData : (CoordinateFrame : CFrame, Size : Vector3) -> ({ Vector3 }, { Axis }),
	Update : (self : Box, CoordinateFrame : CFrame, Size : Vector3?) -> (),
	UpdateCoordinateFrame : (self : Box, CoordinateFrame : CFrame) -> (),
	Clone : (self : Box) -> Box,
}

local Box : BoxImplementation = {} :: BoxImplementation
Box.__index = Box

--[[
	Compute vertices and axes for a box.
	
	Returns:
	- Vertices: 8 corner points in world space
	- Axes: 3 face normals with their half-extents (for Separating Axis Theorem projection)
	
	Using array of {HalfExtent, Normal} instead of table keyed by HalfExtent
	to support boxes with equal dimensions (cubes, square bases, etc.)
]]
function Box.GetBoxData(CoordinateFrame : CFrame, Size : Vector3) : ({ Vector3 }, { Axis })
	local HalfSize : Vector3 = Size * 0.5
	
	-- All 8 vertices computed with cached PointToWorldSpace
	local Vertices : { Vector3 } = {
		PointToWorldSpace(CoordinateFrame, HalfSize),
		PointToWorldSpace(CoordinateFrame, HalfSize * Vector3.new(1, 1, -1)),
		PointToWorldSpace(CoordinateFrame, HalfSize * Vector3.new(1, -1, 1)),
		PointToWorldSpace(CoordinateFrame, HalfSize * Vector3.new(1, -1, -1)),
		PointToWorldSpace(CoordinateFrame, HalfSize * Vector3.new(-1, 1, 1)),
		PointToWorldSpace(CoordinateFrame, HalfSize * Vector3.new(-1, 1, -1)),
		PointToWorldSpace(CoordinateFrame, HalfSize * Vector3.new(-1, -1, 1)),
		PointToWorldSpace(CoordinateFrame, -HalfSize),
	}
	
	-- Axes as array to support equal dimensions (cubes work correctly)
	local Axes : { Axis } = {
		{ HalfExtent = HalfSize.X, Normal = CoordinateFrame.XVector },
		{ HalfExtent = HalfSize.Y, Normal = CoordinateFrame.YVector },
		{ HalfExtent = HalfSize.Z, Normal = CoordinateFrame.ZVector },
	}
	
	return Vertices, Axes
end

--[[
	Create a new Box from a CFrame and Size.
]]
function Box.New(CoordinateFrame : CFrame, Size : Vector3) : Box
	local Vertices : { Vector3 }, Axes : { Axis } = Box.GetBoxData(CoordinateFrame, Size)
	
	local self = setmetatable({}, Box) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Size = Size
	self.Position = CoordinateFrame.Position
	self.BoundingRadius = vector.magnitude(vector.create(Size.X, Size.Y, Size.Z)) * 0.5
	self.Vertices = Vertices
	self.Axes = Axes
	
	return self
end

--[[
	Create a Box from a BasePart.
]]
function Box.FromPart(Part : BasePart) : Box
	return Box.New(Part.CFrame, Part.Size)
end

--[[
	Update the box with a new CFrame and optionally a new size.
]]
function Box:Update(CoordinateFrame : CFrame, Size : Vector3?)
	local NewSize : Vector3 = Size or self.Size
	local Vertices : { Vector3 }, Axes : { Axis } = Box.GetBoxData(CoordinateFrame, NewSize)
	
	self.CoordinateFrame = CoordinateFrame
	self.Size = NewSize
	self.Position = CoordinateFrame.Position
	self.BoundingRadius = vector.magnitude(vector.create(NewSize.X, NewSize.Y, NewSize.Z)) * 0.5
	self.Vertices = Vertices
	self.Axes = Axes
end

--[[
	Update only the CFrame (faster if size hasn't changed).
]]
function Box:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local Vertices : { Vector3 }, Axes : { Axis } = Box.GetBoxData(CoordinateFrame, self.Size)
	
	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.Vertices = Vertices
	self.Axes = Axes
end

--[[
	Clone the box.
]]
function Box:Clone() : Box
	return Box.New(self.CoordinateFrame, self.Size)
end

return Box
