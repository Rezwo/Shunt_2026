--!strict
--!optimize 2
--!native

local PointToWorldSpace : (CFrame, ...Vector3) -> ...Vector3 = (CFrame.identity.PointToWorldSpace :: any)

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis
local Vector3_yAxis : Vector3 = Vector3.yAxis
local Vector3_zAxis : Vector3 = Vector3.zAxis

local sqrt : (number) -> number = math.sqrt
local min : (...number) -> number = math.min

local vector_magnitude : (vector) -> number = vector.magnitude
local vector_create : (number, number, number) -> vector = vector.create

-- Readonly view of a Cylinder: exposes data fields without mutation methods.
-- Obtain via Cylinder:Freeze().
export type ReadonlyCylinder = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PointA : Vector3,
	PointB : Vector3,
	AxisDirection : Vector3,
	BoundingRadius : number,
}

export type CylinderData = {
	CoordinateFrame : CFrame,
	Height : number,
	Radius : number,
	Position : Vector3,
	PointA : Vector3,
	PointB : Vector3,
	AxisDirection : Vector3,
	BoundingRadius : number,
}

export type Cylinder = CylinderData & {
	Update : (self : Cylinder, CoordinateFrame : CFrame, Height : number?, Radius : number?) -> (),
	UpdateCoordinateFrame : (self : Cylinder, CoordinateFrame : CFrame) -> (),
	Clone : (self : Cylinder) -> Cylinder,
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
	if Height > 1e-6 then
		AxisDirection = Axis * (1 / Height)
		local Right : Vector3 = AxisDirection:Cross(Vector3_xAxis)
		local RightVec : vector = vector_create(Right.X, Right.Y, Right.Z)
		local RightMag : number = vector_magnitude(RightVec)
		if RightMag < 1e-6 then
			Right = AxisDirection:Cross(Vector3_zAxis)
			RightVec = vector_create(Right.X, Right.Y, Right.Z)
			RightMag = vector_magnitude(RightVec)
		end
		Right = Right * (1 / RightMag)
		local Forward : Vector3 = Right:Cross(AxisDirection)
		local ForwardVec : vector = vector_create(Forward.X, Forward.Y, Forward.Z)
		Forward = Forward * (1 / vector_magnitude(ForwardVec))
		CoordinateFrame = CFrame.fromMatrix(Center, Right, AxisDirection, -Forward)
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
end

function Cylinder:Clone() : Cylinder
	return Cylinder.New(self.CoordinateFrame, self.Height, self.Radius)
end

function Cylinder:Freeze() : ReadonlyCylinder
	local Snapshot : ReadonlyCylinder = self :: any
	return Snapshot
end

return Cylinder
