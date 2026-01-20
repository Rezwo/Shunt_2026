--!strict
--!optimize 2

local Box = require(script.Parent.Box)
local Capsule = require(script.Parent.Capsule)
local Cylinder = require(script.Parent.Cylinder)
local BoundingVolumeHierarchy = require(script.Parent.BoundingVolumeHierarchy)
local SpatialHashGrid = require(script.Parent.SpatialHashGrid)

local table_insert : <T>(t: {T}, v: T) -> () = table.insert
local table_clear : <T>(t: {T}) -> () = table.clear

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new

export type DebugColors = {
	Box : Color3?,
	Capsule : Color3?,
	Cylinder : Color3?,
	Sphere : Color3?,
	Point : Color3?,
	Line : Color3?,
	AABB : Color3?,
	CollisionPoint : Color3?,
	Normal : Color3?,
}

export type DebugConfig = {
	Enabled : boolean,
	Transparency : number,
	Colors : DebugColors,
	DefaultLifetime : number,
	Parent : Instance?,
}

type DebugImplementation = {
	Config : DebugConfig,
	Adornees : { Instance },
	Container : Folder?,

	Enable : () -> (),
	Disable : () -> (),
	SetTransparency : (Transparency : number) -> (),
	SetColors : (Colors : DebugColors) -> (),
	SetDefaultLifetime : (Lifetime : number) -> (),
	SetParent : (Parent : Instance) -> (),

	DrawBox : (TargetBox : Box.Box, Color : Color3?, Lifetime : number?) -> BoxHandleAdornment?,
	DrawBoxFromCFrame : (CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) -> BoxHandleAdornment?,
	DrawCapsule : (TargetCapsule : Capsule.Capsule, Color : Color3?, Lifetime : number?) -> Folder?,
	DrawCapsuleFromPoints : (PointA : Vector3, PointB : Vector3, Radius : number, Color : Color3?, Lifetime : number?) -> Folder?,
	DrawCylinder : (TargetCylinder : Cylinder.Cylinder, Color : Color3?, Lifetime : number?) -> CylinderHandleAdornment?,
	DrawCylinderFromCFrame : (CF : CFrame, Height : number, Radius : number, Color : Color3?, Lifetime : number?) -> CylinderHandleAdornment?,
	DrawSphere : (Center : Vector3, Radius : number, Color : Color3?, Lifetime : number?) -> SphereHandleAdornment?,
	DrawPoint : (Position : Vector3, Color : Color3?, Lifetime : number?) -> SphereHandleAdornment?,
	DrawLine : (Start : Vector3, End : Vector3, Color : Color3?, Lifetime : number?) -> LineHandleAdornment?,
	DrawRay : (Origin : Vector3, Direction : Vector3, Length : number?, Color : Color3?, Lifetime : number?) -> LineHandleAdornment?,
	DrawAABB : (Min : Vector3, Max : Vector3, Color : Color3?, Lifetime : number?) -> BoxHandleAdornment?,
	DrawCollisionResult : (PointA : Vector3, PointB : Vector3, Normal : Vector3?, Color : Color3?, Lifetime : number?) -> Folder?,
	DrawWireframeBox : (CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) -> Folder?,

	Clear : () -> (),
	ClearAfter : (Lifetime : number) -> (),
}

local DEFAULT_COLORS : DebugColors = {
	Box = Color3.fromRGB(0, 162, 255),
	Capsule = Color3.fromRGB(0, 255, 127),
	Cylinder = Color3.fromRGB(255, 170, 0),
	Sphere = Color3.fromRGB(255, 85, 255),
	Point = Color3.fromRGB(255, 255, 0),
	Line = Color3.fromRGB(255, 255, 255),
	AABB = Color3.fromRGB(255, 0, 0),
	CollisionPoint = Color3.fromRGB(255, 0, 127),
	Normal = Color3.fromRGB(0, 255, 0),
}

local Debug : DebugImplementation = {} :: DebugImplementation

Debug.Config = {
	Enabled = false,
	Transparency = 0.5,
	Colors = DEFAULT_COLORS,
	DefaultLifetime = 0,
	Parent = nil,
}

Debug.Adornees = {}
Debug.Container = nil

local function GetContainer() : Folder
	if Debug.Container and Debug.Container.Parent then
		return Debug.Container
	end

	local Container : Folder = Instance.new("Folder")
	Container.Name = "ShuntDebug"
	Container.Parent = Debug.Config.Parent or workspace

	Debug.Container = Container
	return Container
end

local function ScheduleDestroy(Adornee : Instance, Lifetime : number)
	if Lifetime <= 0 then
		return
	end

	task.delay(Lifetime, function()
		if Adornee and Adornee.Parent then
			Adornee:Destroy()
		end
	end)
end

local function CreateAdornmentPart() : Part
	local Part : Part = Instance.new("Part")
	Part.Anchored = true
	Part.CanCollide = false
	Part.CanQuery = false
	Part.CanTouch = false
	Part.Transparency = 1
	Part.Size = Vector3_new(1, 1, 1)
	Part.CFrame = CFrame.identity
	Part.Parent = GetContainer()
	return Part
end

function Debug.Enable()
	Debug.Config.Enabled = true
end

function Debug.Disable()
	Debug.Config.Enabled = false
end

function Debug.SetTransparency(Transparency : number)
	Debug.Config.Transparency = Transparency
end

function Debug.SetColors(Colors : DebugColors)
	for Key, Value in Colors do
		(Debug.Config.Colors :: any)[Key] = Value
	end
end

function Debug.SetDefaultLifetime(Lifetime : number)
	Debug.Config.DefaultLifetime = Lifetime
end

function Debug.SetParent(Parent : Instance)
	Debug.Config.Parent = Parent
	if Debug.Container then
		Debug.Container.Parent = Parent
	end
end

function Debug.DrawBox(TargetBox : Box.Box, Color : Color3?, Lifetime : number?) : BoxHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawBoxFromCFrame(TargetBox.CoordinateFrame, TargetBox.Size, Color, Lifetime)
end

function Debug.DrawBoxFromCFrame(CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) : BoxHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	local Part : Part = CreateAdornmentPart()
	Part.CFrame = CF

	local Adornment : BoxHandleAdornment = Instance.new("BoxHandleAdornment")
	Adornment.Size = Size
	Adornment.Color3 = Color or Debug.Config.Colors.Box or DEFAULT_COLORS.Box :: Color3
	Adornment.Transparency = Debug.Config.Transparency
	Adornment.AlwaysOnTop = true
	Adornment.ZIndex = 1
	Adornment.Adornee = Part
	Adornment.Parent = Part

	table_insert(Debug.Adornees, Part)

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	if Life > 0 then
		ScheduleDestroy(Part, Life)
	end

	return Adornment
end

function Debug.DrawCapsule(TargetCapsule : Capsule.Capsule, Color : Color3?, Lifetime : number?) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawCapsuleFromPoints(TargetCapsule.PointA, TargetCapsule.PointB, TargetCapsule.Radius, Color, Lifetime)
end

function Debug.DrawCapsuleFromPoints(PointA : Vector3, PointB : Vector3, Radius : number, Color : Color3?, Lifetime : number?) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	local CapsuleColor : Color3 = Color or Debug.Config.Colors.Capsule or DEFAULT_COLORS.Capsule :: Color3
	local Life : number = Lifetime or Debug.Config.DefaultLifetime

	local Container : Folder = Instance.new("Folder")
	Container.Name = "CapsuleDebug"
	Container.Parent = GetContainer()

	local PartA : Part = Instance.new("Part")
	PartA.Anchored = true
	PartA.CanCollide = false
	PartA.CanQuery = false
	PartA.CanTouch = false
	PartA.Transparency = 1
	PartA.Size = Vector3_new(1, 1, 1)
	PartA.Position = PointA
	PartA.Parent = Container

	local SphereA : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	SphereA.Radius = Radius
	SphereA.Color3 = CapsuleColor
	SphereA.Transparency = Debug.Config.Transparency
	SphereA.AlwaysOnTop = true
	SphereA.ZIndex = 1
	SphereA.Adornee = PartA
	SphereA.Parent = PartA

	local PartB : Part = Instance.new("Part")
	PartB.Anchored = true
	PartB.CanCollide = false
	PartB.CanQuery = false
	PartB.CanTouch = false
	PartB.Transparency = 1
	PartB.Size = Vector3_new(1, 1, 1)
	PartB.Position = PointB
	PartB.Parent = Container

	local SphereB : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	SphereB.Radius = Radius
	SphereB.Color3 = CapsuleColor
	SphereB.Transparency = Debug.Config.Transparency
	SphereB.AlwaysOnTop = true
	SphereB.ZIndex = 1
	SphereB.Adornee = PartB
	SphereB.Parent = PartB

	local Axis : Vector3 = PointB - PointA
	local Height : number = Axis.Magnitude
	if Height > 1e-6 then
		local Center : Vector3 = (PointA + PointB) * 0.5
		local UpVector : Vector3 = Axis.Unit

		local RightVector : Vector3
		if math.abs(UpVector:Dot(Vector3.xAxis)) < 0.9 then
			RightVector = UpVector:Cross(Vector3.xAxis).Unit
		else
			RightVector = UpVector:Cross(Vector3.zAxis).Unit
		end
		local LookVector : Vector3 = RightVector:Cross(UpVector)

		local PartC : Part = Instance.new("Part")
		PartC.Anchored = true
		PartC.CanCollide = false
		PartC.CanQuery = false
		PartC.CanTouch = false
		PartC.Transparency = 1
		PartC.Size = Vector3_new(1, 1, 1)
		PartC.CFrame = CFrame.fromMatrix(Center, RightVector, UpVector, -LookVector)
		PartC.Parent = Container

		local CylinderAdornment : CylinderHandleAdornment = Instance.new("CylinderHandleAdornment")
		CylinderAdornment.Radius = Radius
		CylinderAdornment.Height = Height
		CylinderAdornment.Color3 = CapsuleColor
		CylinderAdornment.Transparency = Debug.Config.Transparency
		CylinderAdornment.AlwaysOnTop = true
		CylinderAdornment.ZIndex = 1
		CylinderAdornment.Adornee = PartC
		CylinderAdornment.Parent = PartC
	end

	table_insert(Debug.Adornees, Container)

	if Life > 0 then
		ScheduleDestroy(Container, Life)
	end

	return Container
end

function Debug.DrawCylinder(TargetCylinder : Cylinder.Cylinder, Color : Color3?, Lifetime : number?) : CylinderHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawCylinderFromCFrame(TargetCylinder.CoordinateFrame, TargetCylinder.Height, TargetCylinder.Radius, Color, Lifetime)
end

function Debug.DrawCylinderFromCFrame(CF : CFrame, Height : number, Radius : number, Color : Color3?, Lifetime : number?) : CylinderHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	local Part : Part = CreateAdornmentPart()
	Part.CFrame = CF

	local Adornment : CylinderHandleAdornment = Instance.new("CylinderHandleAdornment")
	Adornment.Radius = Radius
	Adornment.Height = Height
	Adornment.Color3 = Color or Debug.Config.Colors.Cylinder or DEFAULT_COLORS.Cylinder :: Color3
	Adornment.Transparency = Debug.Config.Transparency
	Adornment.AlwaysOnTop = true
	Adornment.ZIndex = 1
	Adornment.Adornee = Part
	Adornment.Parent = Part

	table_insert(Debug.Adornees, Part)

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	if Life > 0 then
		ScheduleDestroy(Part, Life)
	end

	return Adornment
end

function Debug.DrawSphere(Center : Vector3, Radius : number, Color : Color3?, Lifetime : number?) : SphereHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	local Part : Part = CreateAdornmentPart()
	Part.Position = Center

	local Adornment : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	Adornment.Radius = Radius
	Adornment.Color3 = Color or Debug.Config.Colors.Sphere or DEFAULT_COLORS.Sphere :: Color3
	Adornment.Transparency = Debug.Config.Transparency
	Adornment.AlwaysOnTop = true
	Adornment.ZIndex = 1
	Adornment.Adornee = Part
	Adornment.Parent = Part

	table_insert(Debug.Adornees, Part)

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	if Life > 0 then
		ScheduleDestroy(Part, Life)
	end

	return Adornment
end

function Debug.DrawPoint(Position : Vector3, Color : Color3?, Lifetime : number?) : SphereHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawSphere(Position, 0.15, Color or Debug.Config.Colors.Point or DEFAULT_COLORS.Point :: Color3, Lifetime)
end

function Debug.DrawLine(Start : Vector3, End : Vector3, Color : Color3?, Lifetime : number?) : LineHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	local Part : Part = CreateAdornmentPart()
	Part.Position = Start

	local Direction : Vector3 = End - Start
	local Length : number = Direction.Magnitude

	local Adornment : LineHandleAdornment = Instance.new("LineHandleAdornment")
	Adornment.Length = Length
	Adornment.Thickness = 3
	Adornment.Color3 = Color or Debug.Config.Colors.Line or DEFAULT_COLORS.Line :: Color3
	Adornment.AlwaysOnTop = true
	Adornment.ZIndex = 1
	Adornment.Adornee = Part

	if Length > 1e-6 then
		Part.CFrame = CFrame.lookAt(Start, End)
		Adornment.CFrame = CFrame.new(0, 0, -Length * 0.5)
	end

	Adornment.Parent = Part

	table_insert(Debug.Adornees, Part)

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	if Life > 0 then
		ScheduleDestroy(Part, Life)
	end

	return Adornment
end

function Debug.DrawRay(Origin : Vector3, Direction : Vector3, Length : number?, Color : Color3?, Lifetime : number?) : LineHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	local RayLength : number = Length or 100
	local End : Vector3 = Origin + Direction.Unit * RayLength

	return Debug.DrawLine(Origin, End, Color, Lifetime)
end

function Debug.DrawAABB(Min : Vector3, Max : Vector3, Color : Color3?, Lifetime : number?) : BoxHandleAdornment?
	if not Debug.Config.Enabled then
		return nil
	end

	local Center : Vector3 = (Min + Max) * 0.5
	local Size : Vector3 = Max - Min

	return Debug.DrawBoxFromCFrame(CFrame.new(Center), Size, Color or Debug.Config.Colors.AABB or DEFAULT_COLORS.AABB :: Color3, Lifetime)
end

function Debug.DrawCollisionResult(PointA : Vector3, PointB : Vector3, Normal : Vector3?, Color : Color3?, Lifetime : number?) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	local CollisionColor : Color3 = Color or Debug.Config.Colors.CollisionPoint or DEFAULT_COLORS.CollisionPoint :: Color3
	local NormalColor : Color3 = Debug.Config.Colors.Normal or DEFAULT_COLORS.Normal :: Color3
	local Life : number = Lifetime or Debug.Config.DefaultLifetime

	local Container : Folder = Instance.new("Folder")
	Container.Name = "CollisionResultDebug"
	Container.Parent = GetContainer()

	local PartA : Part = Instance.new("Part")
	PartA.Anchored = true
	PartA.CanCollide = false
	PartA.CanQuery = false
	PartA.CanTouch = false
	PartA.Transparency = 1
	PartA.Size = Vector3_new(1, 1, 1)
	PartA.Position = PointA
	PartA.Parent = Container

	local SphereA : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	SphereA.Radius = 0.2
	SphereA.Color3 = CollisionColor
	SphereA.Transparency = 0
	SphereA.AlwaysOnTop = true
	SphereA.ZIndex = 2
	SphereA.Adornee = PartA
	SphereA.Parent = PartA

	local PartB : Part = Instance.new("Part")
	PartB.Anchored = true
	PartB.CanCollide = false
	PartB.CanQuery = false
	PartB.CanTouch = false
	PartB.Transparency = 1
	PartB.Size = Vector3_new(1, 1, 1)
	PartB.Position = PointB
	PartB.Parent = Container

	local SphereB : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	SphereB.Radius = 0.2
	SphereB.Color3 = CollisionColor
	SphereB.Transparency = 0
	SphereB.AlwaysOnTop = true
	SphereB.ZIndex = 2
	SphereB.Adornee = PartB
	SphereB.Parent = PartB

	local LinePart : Part = Instance.new("Part")
	LinePart.Anchored = true
	LinePart.CanCollide = false
	LinePart.CanQuery = false
	LinePart.CanTouch = false
	LinePart.Transparency = 1
	LinePart.Size = Vector3_new(1, 1, 1)
	LinePart.Position = PointA
	LinePart.Parent = Container

	local Direction : Vector3 = PointB - PointA
	local Length : number = Direction.Magnitude

	local LineAdornment : LineHandleAdornment = Instance.new("LineHandleAdornment")
	LineAdornment.Length = Length
	LineAdornment.Thickness = 2
	LineAdornment.Color3 = CollisionColor
	LineAdornment.AlwaysOnTop = true
	LineAdornment.ZIndex = 2
	LineAdornment.Adornee = LinePart

	if Length > 1e-6 then
		LinePart.CFrame = CFrame.lookAt(PointA, PointB)
		LineAdornment.CFrame = CFrame.new(0, 0, -Length * 0.5)
	end

	LineAdornment.Parent = LinePart

	if Normal and Normal.Magnitude > 1e-6 then
		local MidPoint : Vector3 = (PointA + PointB) * 0.5

		local NormalPart : Part = Instance.new("Part")
		NormalPart.Anchored = true
		NormalPart.CanCollide = false
		NormalPart.CanQuery = false
		NormalPart.CanTouch = false
		NormalPart.Transparency = 1
		NormalPart.Size = Vector3_new(1, 1, 1)
		NormalPart.Position = MidPoint
		NormalPart.Parent = Container

		local NormalEnd : Vector3 = MidPoint + Normal.Unit * 2

		local NormalLine : LineHandleAdornment = Instance.new("LineHandleAdornment")
		NormalLine.Length = 2
		NormalLine.Thickness = 4
		NormalLine.Color3 = NormalColor
		NormalLine.AlwaysOnTop = true
		NormalLine.ZIndex = 3
		NormalLine.Adornee = NormalPart
		NormalPart.CFrame = CFrame.lookAt(MidPoint, NormalEnd)
		NormalLine.CFrame = CFrame.new(0, 0, -1)
		NormalLine.Parent = NormalPart
	end

	table_insert(Debug.Adornees, Container)

	if Life > 0 then
		ScheduleDestroy(Container, Life)
	end

	return Container
end

function Debug.DrawWireframeBox(CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	local WireColor : Color3 = Color or Debug.Config.Colors.Box or DEFAULT_COLORS.Box :: Color3
	local Life : number = Lifetime or Debug.Config.DefaultLifetime

	local Container : Folder = Instance.new("Folder")
	Container.Name = "WireframeBoxDebug"
	Container.Parent = GetContainer()

	local HalfSize : Vector3 = Size * 0.5

	local Corners : { Vector3 } = {
		CF:PointToWorldSpace(Vector3_new(HalfSize.X, HalfSize.Y, HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(HalfSize.X, HalfSize.Y, -HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(HalfSize.X, -HalfSize.Y, HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(HalfSize.X, -HalfSize.Y, -HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(-HalfSize.X, HalfSize.Y, HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(-HalfSize.X, HalfSize.Y, -HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(-HalfSize.X, -HalfSize.Y, HalfSize.Z)),
		CF:PointToWorldSpace(Vector3_new(-HalfSize.X, -HalfSize.Y, -HalfSize.Z)),
	}

	local Edges : { { number } } = {
		{1, 2}, {1, 3}, {1, 5},
		{2, 4}, {2, 6},
		{3, 4}, {3, 7},
		{4, 8},
		{5, 6}, {5, 7},
		{6, 8},
		{7, 8},
	}

	for _, Edge in Edges do
		local Start : Vector3 = Corners[Edge[1]]
		local End : Vector3 = Corners[Edge[2]]

		local Part : Part = Instance.new("Part")
		Part.Anchored = true
		Part.CanCollide = false
		Part.CanQuery = false
		Part.CanTouch = false
		Part.Transparency = 1
		Part.Size = Vector3_new(1, 1, 1)
		Part.Position = Start
		Part.Parent = Container

		local Direction : Vector3 = End - Start
		local Length : number = Direction.Magnitude

		local LineAdornment : LineHandleAdornment = Instance.new("LineHandleAdornment")
		LineAdornment.Length = Length
		LineAdornment.Thickness = 2
		LineAdornment.Color3 = WireColor
		LineAdornment.AlwaysOnTop = true
		LineAdornment.ZIndex = 1
		LineAdornment.Adornee = Part

		if Length > 1e-6 then
			Part.CFrame = CFrame.lookAt(Start, End)
			LineAdornment.CFrame = CFrame.new(0, 0, -Length * 0.5)
		end

		LineAdornment.Parent = Part
	end

	table_insert(Debug.Adornees, Container)

	if Life > 0 then
		ScheduleDestroy(Container, Life)
	end

	return Container
end

local DEPTH_COLORS : { Color3 } = {
	Color3.fromRGB(255, 0, 0),
	Color3.fromRGB(255, 127, 0),
	Color3.fromRGB(255, 255, 0),
	Color3.fromRGB(0, 255, 0),
	Color3.fromRGB(0, 255, 255),
	Color3.fromRGB(0, 127, 255),
	Color3.fromRGB(127, 0, 255),
	Color3.fromRGB(255, 0, 255),
}

function Debug.DrawBVH<DataType>(
	Hierarchy : BoundingVolumeHierarchy.BoundingVolumeHierarchy<DataType>,
	MaxDepth : number?,
	ShowLeafsOnly : boolean?,
	Lifetime : number?
) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	local Nodes = Hierarchy.Nodes
	if #Nodes == 0 then
		return nil
	end

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	local DepthLimit : number = MaxDepth or 999
	local LeafsOnly : boolean = ShowLeafsOnly or false

	local Container : Folder = Instance.new("Folder")
	Container.Name = "BVHDebug"
	Container.Parent = GetContainer()

	local Stack : { { Index : number, Depth : number } } = { { Index = 1, Depth = 0 } }

	while #Stack > 0 do
		local Entry = table.remove(Stack)
		if not Entry then break end

		local NodeIndex : number = Entry.Index
		local Depth : number = Entry.Depth

		if NodeIndex > #Nodes then continue end

		local Node = Nodes[NodeIndex]
		local IsLeaf : boolean = Node.PrimitiveCount > 0

		if Depth <= DepthLimit then
			local ShouldDraw : boolean = not LeafsOnly or IsLeaf

			if ShouldDraw then
				local Min : vector = Node.BoundingBoxMinimum
				local Max : vector = Node.BoundingBoxMaximum
				local Center : Vector3 = Vector3_new(
					(Min.x + Max.x) * 0.5,
					(Min.y + Max.y) * 0.5,
					(Min.z + Max.z) * 0.5
				)
				local Size : Vector3 = Vector3_new(
					Max.x - Min.x,
					Max.y - Min.y,
					Max.z - Min.z
				)

				local ColorIndex : number = (Depth % #DEPTH_COLORS) + 1
				local NodeColor : Color3 = DEPTH_COLORS[ColorIndex]

				local Part : Part = Instance.new("Part")
				Part.Anchored = true
				Part.CanCollide = false
				Part.CanQuery = false
				Part.CanTouch = false
				Part.Transparency = 1
				Part.Size = Vector3_new(1, 1, 1)
				Part.Position = Center
				Part.Parent = Container

				local Adornment : BoxHandleAdornment = Instance.new("BoxHandleAdornment")
				Adornment.Size = Size
				Adornment.Color3 = NodeColor
				Adornment.Transparency = if IsLeaf then 0.7 else 0.9
				Adornment.AlwaysOnTop = false
				Adornment.ZIndex = Depth
				Adornment.Adornee = Part
				Adornment.Parent = Part
			end

			if not IsLeaf then
				local LeftChildIndex : number = NodeIndex + 1
				local RightChildIndex : number = NodeIndex + Node.RightChildOffset

				table.insert(Stack, { Index = RightChildIndex, Depth = Depth + 1 })
				table.insert(Stack, { Index = LeftChildIndex, Depth = Depth + 1 })
			end
		end
	end

	table_insert(Debug.Adornees, Container)

	if Life > 0 then
		ScheduleDestroy(Container, Life)
	end

	return Container
end

function Debug.DrawSpatialHashGrid<DataType>(
	Grid : SpatialHashGrid.SpatialHashGrid<DataType>,
	Lifetime : number?
) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	local CellSize : number = Grid.CellSize
	local Cells = Grid.Cells

	local Container : Folder = Instance.new("Folder")
	Container.Name = "SpatialHashGridDebug"
	Container.Parent = GetContainer()

	local CellCount : number = 0
	for CellKey, CellEntries in Cells do
		local Parts : { string } = string.split(CellKey, ",")
		if #Parts ~= 3 then continue end

		local CellX : number = tonumber(Parts[1]) or 0
		local CellY : number = tonumber(Parts[2]) or 0
		local CellZ : number = tonumber(Parts[3]) or 0

		local MinX : number = CellX * CellSize
		local MinY : number = CellY * CellSize
		local MinZ : number = CellZ * CellSize

		local Center : Vector3 = Vector3_new(
			MinX + CellSize * 0.5,
			MinY + CellSize * 0.5,
			MinZ + CellSize * 0.5
		)

		local EntryCount : number = #CellEntries
		local Intensity : number = math.min(EntryCount / 10, 1)
		local CellColor : Color3 = Color3.fromRGB(
			math.floor(50 + 205 * Intensity),
			math.floor(255 * (1 - Intensity)),
			50
		)

		local Part : Part = Instance.new("Part")
		Part.Anchored = true
		Part.CanCollide = false
		Part.CanQuery = false
		Part.CanTouch = false
		Part.Transparency = 1
		Part.Size = Vector3_new(1, 1, 1)
		Part.Position = Center
		Part.Parent = Container

		local Adornment : BoxHandleAdornment = Instance.new("BoxHandleAdornment")
		Adornment.Size = Vector3_new(CellSize, CellSize, CellSize)
		Adornment.Color3 = CellColor
		Adornment.Transparency = 0.85
		Adornment.AlwaysOnTop = false
		Adornment.ZIndex = 1
		Adornment.Adornee = Part
		Adornment.Parent = Part

		CellCount += 1
	end

	table_insert(Debug.Adornees, Container)

	if Life > 0 then
		ScheduleDestroy(Container, Life)
	end

	return Container
end

function Debug.Clear()
	for _, Adornee in Debug.Adornees do
		if Adornee and Adornee.Parent then
			Adornee:Destroy()
		end
	end
	table_clear(Debug.Adornees)

	if Debug.Container and Debug.Container.Parent then
		Debug.Container:ClearAllChildren()
	end
end

function Debug.ClearAfter(Lifetime : number)
	task.delay(Lifetime, function()
		Debug.Clear()
	end)
end

return Debug
