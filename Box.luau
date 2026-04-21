--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)
local table_create = table.create
local table_freeze = table.freeze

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
		AxisX = { HalfExtent = HalfSize.X, Normal = CoordinateFrame.XVector }
		Axes[1] = AxisX
	else
		AxisX.HalfExtent = HalfSize.X
		AxisX.Normal = CoordinateFrame.XVector
	end

	local AxisY : Axis? = Axes[2]
	if AxisY == nil then
		AxisY = { HalfExtent = HalfSize.Y, Normal = CoordinateFrame.YVector }
		Axes[2] = AxisY
	else
		AxisY.HalfExtent = HalfSize.Y
		AxisY.Normal = CoordinateFrame.YVector
	end

	local AxisZ : Axis? = Axes[3]
	if AxisZ == nil then
		AxisZ = { HalfExtent = HalfSize.Z, Normal = CoordinateFrame.ZVector }
		Axes[3] = AxisZ
	else
		AxisZ.HalfExtent = HalfSize.Z
		AxisZ.Normal = CoordinateFrame.ZVector
	end

	local MinX = V1.X local MinY = V1.Y local MinZ = V1.Z
	local MaxX = V1.X local MaxY = V1.Y local MaxZ = V1.Z

	if V2.X < MinX then MinX = V2.X end
	if V2.Y < MinY then MinY = V2.Y end
	if V2.Z < MinZ then MinZ = V2.Z end
	if V2.X > MaxX then MaxX = V2.X end
	if V2.Y > MaxY then MaxY = V2.Y end
	if V2.Z > MaxZ then MaxZ = V2.Z end

	if V3.X < MinX then MinX = V3.X end
	if V3.Y < MinY then MinY = V3.Y end
	if V3.Z < MinZ then MinZ = V3.Z end
	if V3.X > MaxX then MaxX = V3.X end
	if V3.Y > MaxY then MaxY = V3.Y end
	if V3.Z > MaxZ then MaxZ = V3.Z end

	if V4.X < MinX then MinX = V4.X end
	if V4.Y < MinY then MinY = V4.Y end
	if V4.Z < MinZ then MinZ = V4.Z end
	if V4.X > MaxX then MaxX = V4.X end
	if V4.Y > MaxY then MaxY = V4.Y end
	if V4.Z > MaxZ then MaxZ = V4.Z end

	if V5.X < MinX then MinX = V5.X end
	if V5.Y < MinY then MinY = V5.Y end
	if V5.Z < MinZ then MinZ = V5.Z end
	if V5.X > MaxX then MaxX = V5.X end
	if V5.Y > MaxY then MaxY = V5.Y end
	if V5.Z > MaxZ then MaxZ = V5.Z end

	if V6.X < MinX then MinX = V6.X end
	if V6.Y < MinY then MinY = V6.Y end
	if V6.Z < MinZ then MinZ = V6.Z end
	if V6.X > MaxX then MaxX = V6.X end
	if V6.Y > MaxY then MaxY = V6.Y end
	if V6.Z > MaxZ then MaxZ = V6.Z end

	if V7.X < MinX then MinX = V7.X end
	if V7.Y < MinY then MinY = V7.Y end
	if V7.Z < MinZ then MinZ = V7.Z end
	if V7.X > MaxX then MaxX = V7.X end
	if V7.Y > MaxY then MaxY = V7.Y end
	if V7.Z > MaxZ then MaxZ = V7.Z end

	if V8.X < MinX then MinX = V8.X end
	if V8.Y < MinY then MinY = V8.Y end
	if V8.Z < MinZ then MinZ = V8.Z end
	if V8.X > MaxX then MaxX = V8.X end
	if V8.Y > MaxY then MaxY = V8.Y end
	if V8.Z > MaxZ then MaxZ = V8.Z end

	return Vector3_new(MinX, MinY, MinZ), Vector3_new(MaxX, MaxY, MaxZ)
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
