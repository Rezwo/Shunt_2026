--!strict
--!optimize 2
--!native

local min : (...number) -> number = math.min
local table_freeze = table.freeze
local vector_create : (number, number, number) -> vector = vector.create

local function ToNativeVector(Value : Vector3) : vector
	return vector_create(Value.X, Value.Y, Value.Z)
end

-- Readonly view of a Sphere: exposes data fields without mutation methods.
-- Obtain via Sphere:Freeze().
export type ReadonlySphere = {
	CoordinateFrame : CFrame,
	Radius : number,
	Position : Vector3,
	PositionVec : vector,
	BoundingRadius : number,
}

export type SphereData = {
	CoordinateFrame : CFrame,
	Radius : number,
	Position : Vector3,
	PositionVec : vector,
	BoundingRadius : number,
}

export type Sphere = SphereData & {
	Update : (self : Sphere, CoordinateFrame : CFrame, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Sphere, CoordinateFrame : CFrame) -> (),
	Clone : (self : Sphere) -> Sphere,
	Snapshot : (self : Sphere) -> ReadonlySphere,
	Freeze : (self : Sphere) -> ReadonlySphere,
}

type SphereImplementation = {
	__index : SphereImplementation,
	New : (CoordinateFrame : CFrame, Radius : number) -> Sphere,
	FromPoint : (Center : Vector3, Radius : number) -> Sphere,
	FromPart : (Part : BasePart) -> Sphere,
	Update : (self : Sphere, CoordinateFrame : CFrame, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Sphere, CoordinateFrame : CFrame) -> (),
	Clone : (self : Sphere) -> Sphere,
	Snapshot : (self : Sphere) -> ReadonlySphere,
	Freeze : (self : Sphere) -> ReadonlySphere,
}

local Sphere : SphereImplementation = {} :: SphereImplementation
Sphere.__index = Sphere

function Sphere.New(CoordinateFrame : CFrame, Radius : number) : Sphere
	local Self = setmetatable({}, Sphere) :: any
	Self.CoordinateFrame = CoordinateFrame
	Self.Radius = Radius
	Self.Position = CoordinateFrame.Position
	Self.PositionVec = ToNativeVector(Self.Position)
	Self.BoundingRadius = Radius
	return Self
end

function Sphere.FromPoint(Center : Vector3, Radius : number) : Sphere
	return Sphere.New(CFrame.new(Center), Radius)
end

function Sphere.FromPart(Part : BasePart) : Sphere
	local Size : Vector3 = Part.Size
	local Radius : number = min(Size.X, Size.Y, Size.Z) * 0.5
	return Sphere.New(Part.CFrame, Radius)
end

function Sphere:Update(CoordinateFrame : CFrame, Radius : number?)
	local NewRadius : number = Radius or self.Radius
	self.CoordinateFrame = CoordinateFrame
	self.Radius = NewRadius
	self.Position = CoordinateFrame.Position
	self.PositionVec = ToNativeVector(self.Position)
	self.BoundingRadius = NewRadius
end

function Sphere:UpdateCoordinateFrame(CoordinateFrame : CFrame)
	self.CoordinateFrame = CoordinateFrame
	self.Position = CoordinateFrame.Position
	self.PositionVec = ToNativeVector(self.Position)
end

function Sphere:Clone() : Sphere
	return Sphere.New(self.CoordinateFrame, self.Radius)
end

function Sphere:Snapshot() : ReadonlySphere
	local Snapshot : ReadonlySphere = table_freeze({
		CoordinateFrame = self.CoordinateFrame,
		Radius = self.Radius,
		Position = self.Position,
		PositionVec = self.PositionVec,
		BoundingRadius = self.BoundingRadius,
	}) :: any
	return Snapshot
end

function Sphere:Freeze() : ReadonlySphere
	return self:Snapshot()
end

return Sphere
