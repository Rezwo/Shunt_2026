--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis

local sqrt : (number) -> number = math.sqrt
local max : (...number) -> number = math.max
local min : (...number) -> number = math.min

local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create

-- Readonly view of a Capsule: exposes data fields without mutation methods.
-- Obtain via Capsule:Freeze().
export type ReadonlyCapsule = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PointA : Vector3,
	PointB : Vector3,
	BoundingRadius : number,
}

export type CapsuleData = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PointA : Vector3,
	PointB : Vector3,
	BoundingRadius : number,
}

export type Capsule = CapsuleData & {
	Update : (self : Capsule, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Capsule, CoordinateFrame : CFrame) -> (),
	Clone : (self : Capsule) -> Capsule,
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
	self.BoundingRadius = Height * 0.5 + Radius

	return self
end

function Capsule.FromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : Capsule
	local Center : Vector3 = (PointA + PointB) * 0.5
	local Axis : Vector3 = PointB - PointA
	local AxisVec : vector = vector_create(Axis.X, Axis.Y, Axis.Z)
	local Height : number = vector_magnitude(AxisVec)

	local CoordinateFrame : CFrame
	if Height > 1e-6 then
		local UpVector : Vector3 = Axis * (1 / Height)
		local CrossResult : Vector3 = UpVector:Cross(Vector3_xAxis)
		local CrossVec : vector = vector_create(CrossResult.X, CrossResult.Y, CrossResult.Z)
		local CrossMag : number = vector_magnitude(CrossVec)
		if CrossMag > 1e-6 then
			CoordinateFrame = CFrame.lookAlong(Center, CrossResult * (1 / CrossMag), UpVector)
		else
			CoordinateFrame = CFrame.new(Center)
		end
		if CoordinateFrame ~= CoordinateFrame then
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
	self.BoundingRadius = NewHeight * 0.5 + NewRadius
end

function Capsule:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	local PointA : Vector3, PointB : Vector3 = Capsule.GetCapsuleData(CoordinateFrame, self.Height)

	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.PointA = PointA
	self.PointB = PointB
end

function Capsule:Clone() : Capsule
	return Capsule.New(self.CoordinateFrame, self.Height, self.Radius)
end

function Capsule:Freeze() : ReadonlyCapsule
	local Snapshot : ReadonlyCapsule = self :: any
	return Snapshot
end

return Capsule
