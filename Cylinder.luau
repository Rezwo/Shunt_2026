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

local vector_cross : (vector, vector) -> vector = vector.cross
local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create

local EPSILON : number = 1e-6

local function ToNativeVector(Value : Vector3) : vector
	return vector_create(Value.X, Value.Y, Value.Z)
end

local function ToVector3(Value : vector) : Vector3
	return Vector3_new(Value.x, Value.y, Value.z)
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

	local CoordinateFrame : CFrame
	local AxisDirection : Vector3
	if Height > EPSILON then
		local AxisDirectionVec : vector = AxisVec / Height
		AxisDirection = ToVector3(AxisDirectionVec)
		local RightVec : vector = vector_cross(AxisDirectionVec, ToNativeVector(Vector3_xAxis))
		local RightMag : number = vector_magnitude(RightVec)
		if RightMag < EPSILON then
			RightVec = vector_cross(AxisDirectionVec, ToNativeVector(Vector3_zAxis))
			RightMag = vector_magnitude(RightVec)
		end

		local Right : vector = RightVec / RightMag
		local Forward : vector = vector_cross(Right, AxisDirectionVec)
		local ForwardMagnitude : number = vector_magnitude(Forward)
		Forward = Forward / ForwardMagnitude
		CoordinateFrame = CFrame.fromMatrix(Center, ToVector3(Right), AxisDirection, -ToVector3(Forward))
	else
		CoordinateFrame = CFrame.new(Center)
		AxisDirection = Vector3_yAxis
	end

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
