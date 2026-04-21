--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)
local table_freeze = table.freeze

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis
local Vector3_zAxis : Vector3 = Vector3.zAxis

local max : (...number) -> number = math.max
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

local function BuildCoordinateFrameFromSegment(Center : Vector3, AxisVec : vector, Height : number) : CFrame
	if Height <= EPSILON then
		return CFrame.new(Center)
	end

	local UpVector : vector = AxisVec / Height
	local RightVector : vector = vector_cross(UpVector, ToNativeVector(Vector3_xAxis))
	local RightMagnitude : number = vector_magnitude(RightVector)

	if RightMagnitude <= EPSILON then
		RightVector = vector_cross(UpVector, ToNativeVector(Vector3_zAxis))
		RightMagnitude = vector_magnitude(RightVector)
	end

	if RightMagnitude <= EPSILON then
		return CFrame.new(Center)
	end

	RightVector /= RightMagnitude

	local ForwardVector : vector = vector_cross(RightVector, UpVector)
	local ForwardMagnitude : number = vector_magnitude(ForwardVector)
	if ForwardMagnitude <= EPSILON then
		return CFrame.new(Center)
	end

	ForwardVector /= ForwardMagnitude

	if abs(vector_dot(RightVector, UpVector)) > 1e-4
		or abs(vector_dot(RightVector, ForwardVector)) > 1e-4
		or abs(vector_dot(UpVector, ForwardVector)) > 1e-4
	then
		return CFrame.new(Center)
	end

	local CoordinateFrame : CFrame = CFrame.fromMatrix(
		Center,
		ToVector3(RightVector),
		ToVector3(UpVector),
		-ToVector3(ForwardVector)
	)
	if CoordinateFrame ~= CoordinateFrame then
		return CFrame.new(Center)
	end

	return CoordinateFrame
end

-- Readonly view of a Capsule: exposes data fields without mutation methods.
-- Obtain via Capsule:Freeze().
export type ReadonlyCapsule = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PositionVec : vector,
	PointA : Vector3,
	PointAVec : vector,
	PointB : Vector3,
	PointBVec : vector,
	BoundingRadius : number,
}

export type CapsuleData = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PositionVec : vector,
	PointA : Vector3,
	PointAVec : vector,
	PointB : Vector3,
	PointBVec : vector,
	BoundingRadius : number,
}

export type Capsule = CapsuleData & {
	Update : (self : Capsule, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Capsule, CoordinateFrame : CFrame) -> (),
	Clone : (self : Capsule) -> Capsule,
	Snapshot : (self : Capsule) -> ReadonlyCapsule,
	Freeze : (self : Capsule) -> ReadonlyCapsule,
}

type CapsuleImplementation = {
	__index : CapsuleImplementation,
	New : (CoordinateFrame : CFrame, Height : number, Radius : number) -> Capsule,
	FromPoints : (PointA : Vector3, PointB : Vector3, Radius : number) -> Capsule,
	FromPart : (Part : BasePart) -> Capsule,
	GetCapsuleData : (CoordinateFrame : CFrame, Height : number) -> (Vector3, Vector3),
	Update : (self : Capsule, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Capsule, CoordinateFrame : CFrame) -> (),
	Clone : (self : Capsule) -> Capsule,
	Snapshot : (self : Capsule) -> ReadonlyCapsule,
	Freeze : (self : Capsule) -> ReadonlyCapsule,
}

local Capsule : CapsuleImplementation = {} :: CapsuleImplementation
Capsule.__index = Capsule

function Capsule.GetCapsuleData(CoordinateFrame : CFrame, Height : number) : (Vector3, Vector3)
	local HalfHeight : number = Height * 0.5
	local BottomOffset : Vector3 = Vector3_new(0, -HalfHeight, 0)
	local TopOffset : Vector3 = Vector3_new(0, HalfHeight, 0)

	local PointA : Vector3, PointB : Vector3 = PointToWorldSpace(CoordinateFrame, BottomOffset, TopOffset)

	return PointA, PointB
end

function Capsule.New(CoordinateFrame : CFrame, Height : number, Radius : number) : Capsule
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, Height)

	local self = setmetatable({}, Capsule) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.PositionVec = ToNativeVector(self.Position)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.BoundingRadius = Height * 0.5 + Radius

	return self
end

function Capsule.FromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : Capsule
	local Center : Vector3 = (PointA + PointB) * 0.5
	local Axis : Vector3 = PointB - PointA
	local AxisVec : vector = vector_create(Axis.X, Axis.Y, Axis.Z)
	local Height : number = vector_magnitude(AxisVec)

	local CoordinateFrame : CFrame = BuildCoordinateFrameFromSegment(Center, AxisVec, Height)

	local self = setmetatable({}, Capsule) :: any
	self.CoordinateFrame = CoordinateFrame
	self.Height = Height
	self.Radius = Radius
	self.Position = Center
	self.PointA = PointA
	self.PointB = PointB
	self.PositionVec = ToNativeVector(Center)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.BoundingRadius = Height * 0.5 + Radius

	return self
end

function Capsule.FromPart(Part : BasePart) : Capsule
	local Size : Vector3 = Part.Size
	local Radius : number = min(Size.X, Size.Z) * 0.5
	local Height : number = max(0, Size.Y - Radius * 2)

	return Capsule.New(Part.CFrame, Height, Radius)
end

function Capsule:Update(CoordinateFrame : CFrame, Height : number?, Radius : number?)
	local NewHeight : number = Height or self.Height
	local NewRadius : number = Radius or self.Radius
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, NewHeight)

	self.CoordinateFrame = CoordinateFrame
	self.Height = NewHeight
	self.Radius = NewRadius
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.PositionVec = ToNativeVector(self.Position)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
	self.BoundingRadius = NewHeight * 0.5 + NewRadius
end

function Capsule:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, self.Height)

	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
	self.PositionVec = ToNativeVector(self.Position)
	self.PointAVec = ToNativeVector(PointA)
	self.PointBVec = ToNativeVector(PointB)
end

function Capsule:Clone() : Capsule
	return Capsule.New(self.CoordinateFrame, self.Height, self.Radius)
end

function Capsule:Snapshot() : ReadonlyCapsule
	local Snapshot : ReadonlyCapsule = table_freeze({
		CoordinateFrame = self.CoordinateFrame,
		Height = self.Height,
		Radius = self.Radius,
		Position = self.Position,
		PositionVec = self.PositionVec,
		PointA = self.PointA,
		PointAVec = self.PointAVec,
		PointB = self.PointB,
		PointBVec = self.PointBVec,
		BoundingRadius = self.BoundingRadius,
	}) :: any
	return Snapshot
end

function Capsule:Freeze() : ReadonlyCapsule
	return self:Snapshot()
end

return Capsule
