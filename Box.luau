--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)
local table_create = table.create
local table_freeze = table.freeze
local abs : (number) -> number = math.abs

local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create
local vector_dot : (vector, vector) -> number = vector.dot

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

export type ReadonlyBox = {
	CoordinateFrame : CFrame,
	Size : Vector3,
	HalfSize : Vector3,
	Position : Vector3,
	PositionVec : vector,
	BoundingRadius : number,
	AABBMin : Vector3,
	AABBMax : Vector3,
	XAxis : vector,
	YAxis : vector,
	ZAxis : vector,
	Vertices : { Vector3 },
	Axes : { Axis },
}

export type BoxData = {
	CoordinateFrame : CFrame,
	Size : Vector3,
	HalfSize : Vector3,
	Position : Vector3,
	PositionVec : vector,
	BoundingRadius : number,
	AABBMin : Vector3,
	AABBMax : Vector3,
	XAxis : vector,
	YAxis : vector,
	ZAxis : vector,
	Vertices : { Vector3 },
	Axes : { Axis },
}

export type Box = BoxData & {
	Update : (self : Box, CoordinateFrame : CFrame, Size : Vector3?) -> (),
	UpdateCoordinateFrame : (self : Box, CoordinateFrame : CFrame) -> (),
	Clone : (self : Box) -> Box,
	Snapshot : (self : Box) -> ReadonlyBox,
	Freeze : (self : Box) -> ReadonlyBox,
}

type BoxImplementation = {
	__index : BoxImplementation,
	New : (CoordinateFrame : CFrame, Size : Vector3) -> Box,
	FromPart : (Part : BasePart) -> Box,
	GetBoxData : (CoordinateFrame : CFrame, Size : Vector3) -> ({ Vector3 }, { Axis }, Vector3, Vector3),
	Update : (self : Box, CoordinateFrame : CFrame, Size : Vector3?) -> (),
	UpdateCoordinateFrame : (self : Box, CoordinateFrame : CFrame) -> (),
	Clone : (self : Box) -> Box,
	Snapshot : (self : Box) -> ReadonlyBox,
	Freeze : (self : Box) -> ReadonlyBox,
}

local Box : BoxImplementation = {} :: BoxImplementation
Box.__index = Box

local function SnapshotVertices(Vertices : { Vector3 }) : { Vector3 }
	local Copy : { Vector3 } = table_create(#Vertices) :: { Vector3 }
	for Index : number = 1, #Vertices do
		Copy[Index] = Vertices[Index]
	end
	return table_freeze(Copy)
end

local function SnapshotAxes(Axes : { Axis }) : { Axis }
	local Copy : { Axis } = table_create(#Axes) :: { Axis }
	for Index : number = 1, #Axes do
		local AxisData : Axis = Axes[Index]
		Copy[Index] = table_freeze({
			HalfExtent = AxisData.HalfExtent,
			Normal = AxisData.Normal,
		}) :: Axis
	end
	return table_freeze(Copy)
end

local function FillBoxData(
	CoordinateFrame : CFrame,
	Size : Vector3,
	Vertices : { Vector3 },
	Axes : { Axis }
) : (Vector3, Vector3)
	local HalfSize : Vector3 = Size * 0.5
	local Position : Vector3 = CoordinateFrame.Position
	local XVector : Vector3 = CoordinateFrame.XVector
	local YVector : Vector3 = CoordinateFrame.YVector
	local ZVector : Vector3 = CoordinateFrame.ZVector

	local C1 = HalfSize
	local C2 = HalfSize * CORNER_MULTIPLIERS[2]
	local C3 = HalfSize * CORNER_MULTIPLIERS[3]
	local C4 = HalfSize * CORNER_MULTIPLIERS[4]
	local C5 = HalfSize * CORNER_MULTIPLIERS[5]
	local C6 = HalfSize * CORNER_MULTIPLIERS[6]
	local C7 = HalfSize * CORNER_MULTIPLIERS[7]
	local C8 = -HalfSize

	local V1, V2, V3, V4, V5, V6, V7, V8 =
		PointToWorldSpace(CoordinateFrame, C1, C2, C3, C4, C5, C6, C7, C8)

	Vertices[1] = V1
	Vertices[2] = V2
	Vertices[3] = V3
	Vertices[4] = V4
	Vertices[5] = V5
	Vertices[6] = V6
	Vertices[7] = V7
	Vertices[8] = V8

	local AxisX : Axis? = Axes[1]
	if AxisX == nil then
		AxisX = { HalfExtent = HalfSize.X, Normal = XVector }
		Axes[1] = AxisX
	else
		AxisX.HalfExtent = HalfSize.X
		AxisX.Normal = XVector
	end

	local AxisY : Axis? = Axes[2]
	if AxisY == nil then
		AxisY = { HalfExtent = HalfSize.Y, Normal = YVector }
		Axes[2] = AxisY
	else
		AxisY.HalfExtent = HalfSize.Y
		AxisY.Normal = YVector
	end

	local AxisZ : Axis? = Axes[3]
	if AxisZ == nil then
		AxisZ = { HalfExtent = HalfSize.Z, Normal = ZVector }
		Axes[3] = AxisZ
	else
		AxisZ.HalfExtent = HalfSize.Z
		AxisZ.Normal = ZVector
	end

	local ExtentX : number = abs(XVector.X) * HalfSize.X + abs(YVector.X) * HalfSize.Y + abs(ZVector.X) * HalfSize.Z
	local ExtentY : number = abs(XVector.Y) * HalfSize.X + abs(YVector.Y) * HalfSize.Y + abs(ZVector.Y) * HalfSize.Z
	local ExtentZ : number = abs(XVector.Z) * HalfSize.X + abs(YVector.Z) * HalfSize.Y + abs(ZVector.Z) * HalfSize.Z

	return Vector3_new(Position.X - ExtentX, Position.Y - ExtentY, Position.Z - ExtentZ),
		Vector3_new(Position.X + ExtentX, Position.Y + ExtentY, Position.Z + ExtentZ)
end

function Box.GetBoxData(CoordinateFrame : CFrame, Size : Vector3) : ({ Vector3 }, { Axis }, Vector3, Vector3)
	local Vertices : { Vector3 } = table_create(8) :: { Vector3 }
	local Axes : { Axis } = table_create(3) :: { Axis }
	local AABBMin : Vector3, AABBMax : Vector3 = FillBoxData(CoordinateFrame, Size, Vertices, Axes)
	return Vertices, Axes, AABBMin, AABBMax
end

function Box.New(CoordinateFrame : CFrame, Size : Vector3) : Box
	local Vertices, Axes, AABBMin, AABBMax = Box.GetBoxData(CoordinateFrame, Size)
	local HalfSize = Size * 0.5
	local Pos = CoordinateFrame.Position
	local XV = CoordinateFrame.XVector
	local YV = CoordinateFrame.YVector
	local ZV = CoordinateFrame.ZVector

	local self = setmetatable({}, Box) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Size = Size
	self.HalfSize = HalfSize
	self.Position = Pos
	self.PositionVec = vector_create(Pos.X, Pos.Y, Pos.Z)
	self.BoundingRadius = vector_magnitude(vector_create(Size.X, Size.Y, Size.Z)) * 0.5
	self.AABBMin = AABBMin
	self.AABBMax = AABBMax
	self.XAxis = vector_create(XV.X, XV.Y, XV.Z)
	self.YAxis = vector_create(YV.X, YV.Y, YV.Z)
	self.ZAxis = vector_create(ZV.X, ZV.Y, ZV.Z)
	self.Vertices = Vertices
	self.Axes = Axes

	return self
end

function Box.FromPart(Part : BasePart) : Box
	return Box.New(Part.CFrame, Part.Size)
end

function Box:Update(CoordinateFrame : CFrame, Size : Vector3?)
	local NewSize : Vector3 = Size or self.Size
	local Vertices : { Vector3 } = self.Vertices
	local Axes : { Axis } = self.Axes
	local AABBMin : Vector3, AABBMax : Vector3 = FillBoxData(CoordinateFrame, NewSize, Vertices, Axes)
	local HalfSize = NewSize * 0.5
	local Pos = CoordinateFrame.Position
	local XV = CoordinateFrame.XVector
	local YV = CoordinateFrame.YVector
	local ZV = CoordinateFrame.ZVector

	self.CoordinateFrame = CoordinateFrame
	self.Size = NewSize
	self.HalfSize = HalfSize
	self.Position = Pos
	self.PositionVec = vector_create(Pos.X, Pos.Y, Pos.Z)
	self.BoundingRadius = vector_magnitude(vector_create(NewSize.X, NewSize.Y, NewSize.Z)) * 0.5
	self.AABBMin = AABBMin
	self.AABBMax = AABBMax
	self.XAxis = vector_create(XV.X, XV.Y, XV.Z)
	self.YAxis = vector_create(YV.X, YV.Y, YV.Z)
	self.ZAxis = vector_create(ZV.X, ZV.Y, ZV.Z)
end

function Box:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local Vertices : { Vector3 } = self.Vertices
	local Axes : { Axis } = self.Axes
	local AABBMin : Vector3, AABBMax : Vector3 = FillBoxData(CoordinateFrame, self.Size, Vertices, Axes)
	local Pos = CoordinateFrame.Position
	local XV = CoordinateFrame.XVector
	local YV = CoordinateFrame.YVector
	local ZV = CoordinateFrame.ZVector

	self.CoordinateFrame = CoordinateFrame
	self.Position = Pos
	self.PositionVec = vector_create(Pos.X, Pos.Y, Pos.Z)
	self.AABBMin = AABBMin
	self.AABBMax = AABBMax
	self.XAxis = vector_create(XV.X, XV.Y, XV.Z)
	self.YAxis = vector_create(YV.X, YV.Y, YV.Z)
	self.ZAxis = vector_create(ZV.X, ZV.Y, ZV.Z)
end

function Box:Clone() : Box
	return Box.New(self.CoordinateFrame, self.Size)
end

function Box:Snapshot() : ReadonlyBox
	local Snapshot : ReadonlyBox = table_freeze({
		CoordinateFrame = self.CoordinateFrame,
		Size = self.Size,
		HalfSize = self.HalfSize,
		Position = self.Position,
		PositionVec = self.PositionVec,
		BoundingRadius = self.BoundingRadius,
		AABBMin = self.AABBMin,
		AABBMax = self.AABBMax,
		XAxis = self.XAxis,
		YAxis = self.YAxis,
		ZAxis = self.ZAxis,
		Vertices = SnapshotVertices(self.Vertices),
		Axes = SnapshotAxes(self.Axes),
	}) :: any
	return Snapshot
end

function Box:Freeze() : ReadonlyBox
	return self:Snapshot()
end

return Box
