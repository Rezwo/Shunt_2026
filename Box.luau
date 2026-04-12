--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)

local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new

local CORNER_MULTIPLIERS : { Vector3 } = {
	Vector3_new(1, 1, 1),
	Vector3_new(1, 1, -1),
	Vector3_new(1, -1, 1),
	Vector3_new(1, -1, -1),
	Vector3_new(-1, 1, 1),
	Vector3_new(-1, 1, -1),
	Vector3_new(-1, -1, 1),
	Vector3_new(-1, -1, -1),
}

export type Axis = {
	HalfExtent : number,
	Normal : Vector3,
}

-- Readonly view of a Box: exposes data fields without mutation methods.
-- Obtain via Box:Freeze(). Fields are structurally identical to BoxData.
export type ReadonlyBox = {
	CoordinateFrame : CFrame,
	Size : Vector3,
	Position : Vector3,
	BoundingRadius : number,
	Vertices : {Vector3},
	Axes : {Axis},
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
	Freeze : (self : Box) -> ReadonlyBox,
}

type BoxImplementation = {
	__index : BoxImplementation,
	New : (CoordinateFrame : CFrame, Size : Vector3) -> Box,
	FromPart : (Part : BasePart) -> Box,
	GetBoxData : (CoordinateFrame : CFrame, Size : Vector3) -> ({ Vector3 }, { Axis }),
	Update : (self : Box, CoordinateFrame : CFrame, Size : Vector3?) -> (),
	UpdateCoordinateFrame : (self : Box, CoordinateFrame : CFrame) -> (),
	Clone : (self : Box) -> Box,
	Freeze : (self : Box) -> ReadonlyBox,
}

local Box : BoxImplementation = {} :: BoxImplementation
Box.__index = Box

function Box.GetBoxData(CoordinateFrame : CFrame, Size : Vector3) : ({ Vector3 }, { Axis })
	local HalfSize : Vector3 = Size * 0.5

	local C1 : Vector3 = HalfSize
	local C2 : Vector3 = HalfSize * CORNER_MULTIPLIERS[2]
	local C3 : Vector3 = HalfSize * CORNER_MULTIPLIERS[3]
	local C4 : Vector3 = HalfSize * CORNER_MULTIPLIERS[4]
	local C5 : Vector3 = HalfSize * CORNER_MULTIPLIERS[5]
	local C6 : Vector3 = HalfSize * CORNER_MULTIPLIERS[6]
	local C7 : Vector3 = HalfSize * CORNER_MULTIPLIERS[7]
	local C8 : Vector3 = -HalfSize

	local V1 : Vector3, V2 : Vector3, V3 : Vector3, V4 : Vector3, V5 : Vector3, V6 : Vector3, V7 : Vector3, V8 : Vector3 =
		PointToWorldSpace(CoordinateFrame, C1, C2, C3, C4, C5, C6, C7, C8)

	local Vertices : { Vector3 } = { V1, V2, V3, V4, V5, V6, V7, V8 }

	local Axes : { Axis } = {
		{ HalfExtent = HalfSize.X, Normal = CoordinateFrame.XVector },
		{ HalfExtent = HalfSize.Y, Normal = CoordinateFrame.YVector },
		{ HalfExtent = HalfSize.Z, Normal = CoordinateFrame.ZVector },
	}

	return Vertices, Axes
end

function Box.New(CoordinateFrame : CFrame, Size : Vector3) : Box
	local Vertices : { Vector3 }, Axes : { Axis } = Box.GetBoxData(CoordinateFrame, Size)

	local self = setmetatable({}, Box) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Size = Size
	self.Position = CoordinateFrame.Position
	self.BoundingRadius = vector_magnitude(vector_create(Size.X, Size.Y, Size.Z)) * 0.5
	self.Vertices = Vertices
	self.Axes = Axes

	return self
end

function Box.FromPart(Part : BasePart) : Box
	return Box.New(Part.CFrame, Part.Size)
end

function Box:Update(CoordinateFrame : CFrame, Size : Vector3?)
	local NewSize : Vector3 = Size or self.Size
	local Vertices : { Vector3 }, Axes : { Axis } = Box.GetBoxData(CoordinateFrame, NewSize)

	self.CoordinateFrame = CoordinateFrame
	self.Size = NewSize
	self.Position = CoordinateFrame.Position
	self.BoundingRadius = vector_magnitude(vector_create(NewSize.X, NewSize.Y, NewSize.Z)) * 0.5
	self.Vertices = Vertices
	self.Axes = Axes
end

function Box:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local Vertices : { Vector3 }, Axes : { Axis } = Box.GetBoxData(CoordinateFrame, self.Size)

	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.Vertices = Vertices
	self.Axes = Axes
end

function Box:Clone() : Box
	return Box.New(self.CoordinateFrame, self.Size)
end

function Box:Freeze() : ReadonlyBox
	local Snapshot : ReadonlyBox = self :: any
	return Snapshot
end

return Box
