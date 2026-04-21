--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)
local table_freeze = table.freeze

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis
local Vector3_yAxis : Vector3 = Vector3.yAxis
local Vector3_zAxis : Vector3 = Vector3.zAxis

local sqrt : (number) -> number = math.sqrt
local min : (...number) -> number = math.min
local abs : (number) -> number = math.abs

local vector_cross : (vector, vector) -> vector = vector.cross
local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create
local vector_dot : (vector, vector) -> number = vector.dot

local EPSILON : number = 1e-6

local function ToNativeVector(Value : Vector3) : vector
	return vector_create(Value.X, Value.Y, Value.Z)
end

local function ToVector3(Value : vector) : Vector3
	return Vector3_new(Value.x, Value.y, Value.z)
end

local function BuildCoordinateFrameFromSegment(Center : Vector3, AxisVec : vector, Height : number) : (CFrame, Vector3)
	if Height <= EPSILON then
		return CFrame.new(Center), Vector3_yAxis
	end

	local UpVector : vector = AxisVec / Height
	local RightVector : vector = vector_cross(UpVector, ToNativeVector(Vector3_xAxis))
	local RightMagnitude : number = vector_magnitude(RightVector)

	if RightMagnitude <= EPSILON then
		RightVector = vector_cross(UpVector, ToNativeVector(Vector3_zAxis))
		RightMagnitude = vector_magnitude(RightVector)
	end

	if RightMagnitude <= EPSILON then
		return CFrame.new(Center), ToVector3(UpVector)
	end

	RightVector /= RightMagnitude

	local ForwardVector : vector = vector_cross(RightVector, UpVector)
	local ForwardMagnitude : number = vector_magnitude(ForwardVector)
	if ForwardMagnitude <= EPSILON then
		return CFrame.new(Center), ToVector3(UpVector)
	end

	ForwardVector /= ForwardMagnitude

	if abs(vector_dot(RightVector, UpVector)) > 1e-4
		or abs(vector_dot(RightVector, ForwardVector)) > 1e-4
		or abs(vector_dot(UpVector, ForwardVector)) > 1e-4
	then
		return CFrame.new(Center), ToVector3(UpVector)
	end

	local CoordinateFrame : CFrame = CFrame.fromMatrix(
		Center,
		ToVector3(RightVector),
		ToVector3(UpVector),
		-ToVector3(ForwardVector)
	)
	if CoordinateFrame ~= CoordinateFrame then
		return CFrame.new(Center), ToVector3(UpVector)
	end

	return CoordinateFrame, ToVector3(UpVector)
end

-- Readonly view of a Cylinder: exposes data fields without mutation methods.
-- Obtain via Cylinder:Freeze().
export type ReadonlyCylinder = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PositionVec : vector,
	PointA : Vector3,
	PointAVec : vector,
	PointB : Vector3,
	PointBVec : vector,
	AxisDirection : Vector3,
	AxisDirectionVec : vector,
	BoundingRadius : number,
}

export type CylinderData = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PositionVec : vector,
	PointA : Vector3,
	PointAVec : vector,
	PointB : Vector3,
	PointBVec : vector,
	AxisDirection : Vector3,
	AxisDirectionVec : vector,
	BoundingRadius : number,
}

export type Cylinder = CylinderData & {
	Update : (self : Cylinder, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Cylinder, CoordinateFrame : CFrame) -> (),
	Clone : (self : Cylinder) -> Cylinder,
	Snapshot : (self : Cylinder) -> ReadonlyCylinder,
	Freeze : (self : Cylinder) -> ReadonlyCylinder,
}

type CylinderImplementation = {
	__index : CylinderImplementation,
	New : (CoordinateFrame : CFrame, Height : number, Radius : number) -> Cylinder,
	FromPoints : (PointA : Vector3, PointB : Vector3, Radius : number) -> Cylinder,
	FromPart : (Part : BasePart) -> Cylinder,
	GetCylinderData : (CoordinateFrame : CFrame, Height : number) -> (Vector3, Vector3, Vector3),
	Update : (self : Cylinder, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Cylinder, CoordinateFrame : CFrame) -> (),
	Clone : (self : Cylinder) -> Cylinder,
	Snapshot : (self : Cylinder) -> ReadonlyCylinder,
	Freeze : (self : Cylinder) -> ReadonlyCylinder,
}

local Cylinder : CylinderImplementation = {} :: CylinderImplementation
Cylinder.__index = Cylinder

function Cylinder.GetCylinderData(CoordinateFrame : CFrame, Height : number) : (Vector3, Vector3, Vector3)
	local HalfHeight : number = Height * 0.5
	local BottomOffset : Vector3 = Vector3_new(0, -HalfHeight, 0)
	local TopOffset : Vector3 = Vector3_new(0, HalfHeight, 0)

	local PointA : Vector3, PointB : Vector3 = PointToWorldSpace(CoordinateFrame, BottomOffset, TopOffset)
	local AxisDirection : Vector3 = CoordinateFrame.YVector

	return PointA, PointB, AxisDirection
end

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
	self.PositionVec = ToNativeVector(self.Position)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.AxisDirectionVec = ToNativeVector(AxisDirection)
	local HalfHeight : number = Height * 0.5
	self.BoundingRadius = sqrt(HalfHeight * HalfHeight + Radius * Radius)

	return self
end

function Cylinder.FromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : Cylinder
	local Center : Vector3 = (PointA + PointB) * 0.5
	local Axis : Vector3 = PointB - PointA
	local AxisVec : vector = vector_create(Axis.X, Axis.Y, Axis.Z)
	local Height : number = vector_magnitude(AxisVec)

	local CoordinateFrame : CFrame, AxisDirection : Vector3 = BuildCoordinateFrameFromSegment(Center, AxisVec, Height)

	local self = setmetatable({}, Cylinder) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = Center
	self.PointA = PointA
	self.PointB = PointB
	self.AxisDirection = AxisDirection
	self.PositionVec = ToNativeVector(Center)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.AxisDirectionVec = ToNativeVector(AxisDirection)
	local HalfHeight : number = Height * 0.5
	self.BoundingRadius = sqrt(HalfHeight * HalfHeight + Radius * Radius)

	return self
end

function Cylinder.FromPart(Part : BasePart) : Cylinder
	local Size : Vector3 = Part.Size
	local Radius : number = min(Size.X, Size.Z) * 0.5
	local Height : number = Size.Y

	return Cylinder.New(Part.CFrame, Height, Radius)
end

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
	self.PositionVec = ToNativeVector(self.Position)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.AxisDirectionVec = ToNativeVector(AxisDirection)
	local HalfHeight : number = NewHeight * 0.5
	self.BoundingRadius = sqrt(HalfHeight * HalfHeight + NewRadius * NewRadius)
end

function Cylinder:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local PointA : Vector3, PointB : Vector3, AxisDirection : Vector3 = Cylinder.GetCylinderData(CoordinateFrame, self.Height)

	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.AxisDirection = AxisDirection
	self.PositionVec = ToNativeVector(self.Position)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.AxisDirectionVec = ToNativeVector(AxisDirection)
end

function Cylinder:Clone() : Cylinder
	return Cylinder.New(self.CoordinateFrame, self.Height, self.Radius)
end

function Cylinder:Snapshot() : ReadonlyCylinder
	local Snapshot : ReadonlyCylinder = table_freeze({
		CoordinateFrame = self.CoordinateFrame,
		Height = self.Height,
		Radius = self.Radius,
		Position = self.Position,
		PositionVec = self.PositionVec,
		PointA = self.PointA,
		PointAVec = self.PointAVec,
		PointB = self.PointB,
		PointBVec = self.PointBVec,
		AxisDirection = self.AxisDirection,
		AxisDirectionVec = self.AxisDirectionVec,
		BoundingRadius = self.BoundingRadius,
	}) :: any
	return Snapshot
end

function Cylinder:Freeze() : ReadonlyCylinder
	return self:Snapshot()
end

return Cylinder
