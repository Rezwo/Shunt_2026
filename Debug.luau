--!strict
--!optimize 2

local Box = require(script.Parent.Box)
local Capsule = require(script.Parent.Capsule)
local Cylinder = require(script.Parent.Cylinder)
local BoundingVolumeHierarchy = require(script.Parent.BoundingVolumeHierarchy)
local SpatialHashGrid = require(script.Parent.SpatialHashGrid)

local table_insert : <T>(t: { T }, v: T) -> () = table.insert
local table_remove : <T>(t: { T }, pos: number?) -> T = table.remove :: any
local table_clear : <T>(t: { T }) -> () = table.clear
local table_create : (number, any?) -> { any } = table.create :: any

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis
local Vector3_yAxis : Vector3 = Vector3.yAxis
local Vector3_zAxis : Vector3 = Vector3.zAxis

local math_abs : (number) -> number = math.abs
local math_cos : (number) -> number = math.cos
local math_floor : (number) -> number = math.floor
local math_max : (...number) -> number = math.max
local math_min : (...number) -> number = math.min
local math_pi : number = math.pi
local math_sin : (number) -> number = math.sin

type CirclePlane = "X" | "Y" | "Z"
type ProfilePlane = "X" | "Z"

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

	DrawBox : (TargetBox : Box.Box, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawBoxFromCFrame : (CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawCapsule : (TargetCapsule : Capsule.Capsule, Color : Color3?, Lifetime : number?) -> Folder?,
	DrawCapsuleFromPoints : (PointA : Vector3, PointB : Vector3, Radius : number, Color : Color3?, Lifetime : number?) -> Folder?,
	DrawCylinder : (TargetCylinder : Cylinder.Cylinder, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawCylinderFromCFrame : (CF : CFrame, Height : number, Radius : number, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawSphere : (Center : Vector3, Radius : number, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawPoint : (Position : Vector3, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawLine : (Start : Vector3, End : Vector3, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawRay : (Origin : Vector3, Direction : Vector3, Length : number?, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawAABB : (Min : Vector3, Max : Vector3, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawCollisionResult : (PointA : Vector3, PointB : Vector3, Normal : Vector3?, Color : Color3?, Lifetime : number?) -> Folder?,
	DrawWireframeBox : (CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) -> Instance?,
	DrawBVH : <DataType>(Hierarchy : BoundingVolumeHierarchy.BoundingVolumeHierarchy<DataType>, MaxDepth : number?, ShowLeafsOnly : boolean?, Lifetime : number?) -> Folder?,
	DrawSpatialHashGrid : <DataType>(Grid : SpatialHashGrid.SpatialHashGrid<DataType>, Lifetime : number?) -> Folder?,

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

local DEFAULT_SHAPE_THICKNESS : number = 4
local DEFAULT_STRUCTURE_THICKNESS : number = 2
local DEFAULT_OVERLAY_THICKNESS : number = 4
local DEFAULT_POINT_RADIUS : number = 0.15
local DEFAULT_CONTACT_RADIUS : number = 0.2
local DEFAULT_NORMAL_LENGTH : number = 2
local DEFAULT_NORMAL_HEAD_LENGTH : number = 0.45
local DEFAULT_NORMAL_HEAD_WIDTH : number = 0.2
local DEFAULT_CIRCLE_SEGMENTS : number = 20
local EPSILON : number = 1e-6
local TWO_PI : number = math_pi * 2

local Debug : DebugImplementation = {} :: DebugImplementation

Debug.Config = {
	Enabled = false,
	Transparency = 0.1,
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

local function RemoveAdornee(Adornee : Instance)
	for Index : number = #Debug.Adornees, 1, -1 do
		if Debug.Adornees[Index] == Adornee then
			table_remove(Debug.Adornees, Index)
		end
	end
end

local function ScheduleDestroy(Adornee : Instance, Lifetime : number)
	if Lifetime <= 0 then
		return
	end

	task.delay(Lifetime, function()
		if Adornee.Parent then
			Adornee:Destroy()
		end

		RemoveAdornee(Adornee)
	end)
end

local function RegisterAdornee(Adornee : Instance, Lifetime : number?)
	table_insert(Debug.Adornees, Adornee)

	local Life : number = Lifetime or Debug.Config.DefaultLifetime
	if Life > 0 then
		ScheduleDestroy(Adornee, Life)
	end
end

local function CreateAdornmentFolder(Name : string, Parent : Instance?) : Folder
	local Container : Folder = Instance.new("Folder")
	Container.Name = Name
	Container.Parent = Parent or GetContainer()
	return Container
end

local function CreateAdornmentPart(Parent : Instance?, CoordinateFrame : CFrame?) : Part
	local Part : Part = Instance.new("Part")
	Part.Anchored = true
	Part.CanCollide = false
	Part.CanQuery = false
	Part.CanTouch = false
	Part.CastShadow = false
	Part.Transparency = 1
	Part.Size = Vector3_new(1, 1, 1)
	Part.CFrame = CoordinateFrame or CFrame.identity
	Part.Parent = Parent or GetContainer()
	return Part
end

local function CreateSphereAdornment(
	Parent : Instance,
	Position : Vector3,
	Radius : number,
	Color : Color3,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number
) : SphereHandleAdornment
	local Part : Part = CreateAdornmentPart(Parent)
	Part.Position = Position

	local Adornment : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	Adornment.Radius = Radius
	Adornment.Color3 = Color
	Adornment.Transparency = Transparency
	Adornment.AlwaysOnTop = AlwaysOnTop
	Adornment.ZIndex = ZIndex
	Adornment.Adornee = Part
	Adornment.Parent = Part
	return Adornment
end

local function TransformPoints(CoordinateFrame : CFrame, Points : { Vector3 }) : { Vector3 }
	local Transformed : { Vector3 } = table_create(#Points) :: { Vector3 }
	for Index : number = 1, #Points do
		Transformed[Index] = CoordinateFrame:PointToWorldSpace(Points[Index])
	end
	return Transformed
end

local function CreateLineAdornment(
	Parent : Instance,
	Start : Vector3,
	Finish : Vector3,
	Color : Color3,
	Thickness : number,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number
) : LineHandleAdornment?
	local Direction : Vector3 = Finish - Start
	local Length : number = Direction.Magnitude
	if Length <= EPSILON then
		return nil
	end

	local Part : Part = CreateAdornmentPart(Parent, CFrame.lookAt(Start, Finish))
	local Adornment : LineHandleAdornment = Instance.new("LineHandleAdornment")
	Adornment.Length = Length
	Adornment.Thickness = Thickness
	Adornment.Color3 = Color
	Adornment.Transparency = Transparency
	Adornment.AlwaysOnTop = AlwaysOnTop
	Adornment.ZIndex = ZIndex
	Adornment.Adornee = Part
	Adornment.CFrame = CFrame.new(0, 0, -Length * 0.5)
	Adornment.Parent = Part
	return Adornment
end

local function BuildCirclePath(Plane : CirclePlane, Radius : number, Offset : number, SegmentCount : number) : { Vector3 }
	local Points : { Vector3 } = table_create(SegmentCount) :: { Vector3 }

	for Index : number = 0, SegmentCount - 1 do
		local Angle : number = (Index / SegmentCount) * TWO_PI
		local Cosine : number = math_cos(Angle) * Radius
		local Sine : number = math_sin(Angle) * Radius

		if Plane == "X" then
			Points[Index + 1] = Vector3_new(Offset, Cosine, Sine)
		elseif Plane == "Y" then
			Points[Index + 1] = Vector3_new(Cosine, Offset, Sine)
		else
			Points[Index + 1] = Vector3_new(Cosine, Sine, Offset)
		end
	end

	return Points
end

local function BuildCylinderProfilePath(Plane : ProfilePlane, HalfHeight : number, Radius : number) : { Vector3 }
	if Plane == "X" then
		return {
			Vector3_new(Radius, HalfHeight, 0),
			Vector3_new(-Radius, HalfHeight, 0),
			Vector3_new(-Radius, -HalfHeight, 0),
			Vector3_new(Radius, -HalfHeight, 0),
		}
	end

	return {
		Vector3_new(0, HalfHeight, Radius),
		Vector3_new(0, HalfHeight, -Radius),
		Vector3_new(0, -HalfHeight, -Radius),
		Vector3_new(0, -HalfHeight, Radius),
	}
end

local function BuildCapsuleProfilePath(Plane : ProfilePlane, HalfHeight : number, Radius : number, SegmentCount : number) : { Vector3 }
	local ArcSegments : number = math_max(6, SegmentCount)
	local Points : { Vector3 } = {}

	for Index : number = 0, ArcSegments do
		local Angle : number = (Index / ArcSegments) * math_pi
		local Side : number = math_cos(Angle) * Radius
		local Height : number = HalfHeight + math_sin(Angle) * Radius

		if Plane == "X" then
			table_insert(Points, Vector3_new(Side, Height, 0))
		else
			table_insert(Points, Vector3_new(0, Height, Side))
		end
	end

	for Index : number = 0, ArcSegments do
		local Angle : number = math_pi + (Index / ArcSegments) * math_pi
		local Side : number = math_cos(Angle) * Radius
		local Height : number = -HalfHeight + math_sin(Angle) * Radius

		if Plane == "X" then
			table_insert(Points, Vector3_new(Side, Height, 0))
		else
			table_insert(Points, Vector3_new(0, Height, Side))
		end
	end

	return Points
end

local function DrawPathInParent(
	Parent : Instance,
	Points : { Vector3 },
	Color : Color3,
	Thickness : number,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number,
	Loop : boolean
)
	if #Points < 2 then
		return
	end

	for Index : number = 1, #Points - 1 do
		CreateLineAdornment(Parent, Points[Index], Points[Index + 1], Color, Thickness, Transparency, AlwaysOnTop, ZIndex)
	end

	if Loop then
		CreateLineAdornment(Parent, Points[#Points], Points[1], Color, Thickness, Transparency, AlwaysOnTop, ZIndex)
	end
end

local function DrawLinePairsInParent(
	Parent : Instance,
	Points : { Vector3 },
	Color : Color3,
	Thickness : number,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number
)
	for Index : number = 1, #Points, 2 do
		local Start : Vector3? = Points[Index]
		local Finish : Vector3? = Points[Index + 1]
		if Start ~= nil and Finish ~= nil then
			CreateLineAdornment(Parent, Start, Finish, Color, Thickness, Transparency, AlwaysOnTop, ZIndex)
		end
	end
end

local function BuildBoxEdgeLines(Size : Vector3) : { Vector3 }
	local HalfSize : Vector3 = Size * 0.5
	local Corners : { Vector3 } = {
		Vector3_new(HalfSize.X, HalfSize.Y, HalfSize.Z),
		Vector3_new(HalfSize.X, HalfSize.Y, -HalfSize.Z),
		Vector3_new(HalfSize.X, -HalfSize.Y, HalfSize.Z),
		Vector3_new(HalfSize.X, -HalfSize.Y, -HalfSize.Z),
		Vector3_new(-HalfSize.X, HalfSize.Y, HalfSize.Z),
		Vector3_new(-HalfSize.X, HalfSize.Y, -HalfSize.Z),
		Vector3_new(-HalfSize.X, -HalfSize.Y, HalfSize.Z),
		Vector3_new(-HalfSize.X, -HalfSize.Y, -HalfSize.Z),
	}

	return {
		Corners[1], Corners[2], Corners[1], Corners[3], Corners[1], Corners[5],
		Corners[2], Corners[4], Corners[2], Corners[6],
		Corners[3], Corners[4], Corners[3], Corners[7],
		Corners[4], Corners[8],
		Corners[5], Corners[6], Corners[5], Corners[7],
		Corners[6], Corners[8],
		Corners[7], Corners[8],
	}
end

local function DrawBoxGizmoInParent(
	Parent : Instance,
	CF : CFrame,
	Size : Vector3,
	Color : Color3,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number,
	Thickness : number
) : Folder
	-- Build thicker gizmos from explicit line segments so they stay readable
	-- without depending on engine wireframe rendering quirks.
	local Container : Folder = CreateAdornmentFolder("WireBoxDebug", Parent)
	DrawLinePairsInParent(
		Container,
		TransformPoints(CF, BuildBoxEdgeLines(Size)),
		Color,
		Thickness,
		Transparency,
		AlwaysOnTop,
		ZIndex
	)
	return Container
end

local function DrawSphereGizmoInParent(
	Parent : Instance,
	Center : Vector3,
	Radius : number,
	Color : Color3,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number,
	Thickness : number
) : Folder
	local Container : Folder = CreateAdornmentFolder("WireSphereDebug", Parent)
	local CoordinateFrame : CFrame = CFrame.new(Center)

	DrawPathInParent(Container, TransformPoints(CoordinateFrame, BuildCirclePath("X", Radius, 0, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CoordinateFrame, BuildCirclePath("Y", Radius, 0, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CoordinateFrame, BuildCirclePath("Z", Radius, 0, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)

	return Container
end

local function DrawCylinderGizmoInParent(
	Parent : Instance,
	CF : CFrame,
	Height : number,
	Radius : number,
	Color : Color3,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number,
	Thickness : number
) : Folder
	local Container : Folder = CreateAdornmentFolder("WireCylinderDebug", Parent)
	local HalfHeight : number = Height * 0.5

	DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("Y", Radius, HalfHeight, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("Y", Radius, -HalfHeight, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CF, BuildCylinderProfilePath("X", HalfHeight, Radius)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CF, BuildCylinderProfilePath("Z", HalfHeight, Radius)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	CreateLineAdornment(
		Container,
		CF:PointToWorldSpace(Vector3_new(0, HalfHeight, 0)),
		CF:PointToWorldSpace(Vector3_new(0, -HalfHeight, 0)),
		Color,
		Thickness,
		Transparency,
		AlwaysOnTop,
		ZIndex
	)

	return Container
end

local function DrawCapsuleGizmoInParent(
	Parent : Instance,
	CF : CFrame,
	Height : number,
	Radius : number,
	Color : Color3,
	Transparency : number,
	AlwaysOnTop : boolean,
	ZIndex : number,
	Thickness : number
) : Folder
	local Container : Folder = CreateAdornmentFolder("WireCapsuleDebug", Parent)
	local HalfHeight : number = Height * 0.5

	if Height <= EPSILON then
		DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("X", Radius, 0, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
		DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("Y", Radius, 0, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
		DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("Z", Radius, 0, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
		return Container
	end

	DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("Y", Radius, HalfHeight, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CF, BuildCirclePath("Y", Radius, -HalfHeight, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CF, BuildCapsuleProfilePath("X", HalfHeight, Radius, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	DrawPathInParent(Container, TransformPoints(CF, BuildCapsuleProfilePath("Z", HalfHeight, Radius, DEFAULT_CIRCLE_SEGMENTS)), Color, Thickness, Transparency, AlwaysOnTop, ZIndex, true)
	CreateLineAdornment(
		Container,
		CF:PointToWorldSpace(Vector3_new(0, HalfHeight, 0)),
		CF:PointToWorldSpace(Vector3_new(0, -HalfHeight, 0)),
		Color,
		Thickness,
		Transparency,
		AlwaysOnTop,
		ZIndex
	)

	return Container
end

local function CreateArrowAdornment(
	Parent : Instance,
	Start : Vector3,
	Finish : Vector3,
	Color : Color3,
	Thickness : number,
	ZIndex : number
)
	local Direction : Vector3 = Finish - Start
	local Length : number = Direction.Magnitude
	if Length <= EPSILON then
		return
	end

	CreateLineAdornment(Parent, Start, Finish, Color, Thickness, 0, true, ZIndex)

	local UnitDirection : Vector3 = Direction.Unit
	local ReferenceAxis : Vector3 = if math_abs(UnitDirection:Dot(Vector3_yAxis)) > 0.95 then Vector3_xAxis else Vector3_yAxis
	local SideAxis : Vector3 = UnitDirection:Cross(ReferenceAxis)
	if SideAxis.Magnitude <= EPSILON then
		SideAxis = UnitDirection:Cross(Vector3_zAxis)
	end
	if SideAxis.Magnitude <= EPSILON then
		return
	end

	SideAxis = SideAxis.Unit

	local HeadLength : number = math_min(DEFAULT_NORMAL_HEAD_LENGTH, Length * 0.45)
	local HeadWidth : number = math_max(DEFAULT_NORMAL_HEAD_WIDTH, HeadLength * 0.5)
	local HeadBase : Vector3 = Finish - UnitDirection * HeadLength

	CreateLineAdornment(Parent, Finish, HeadBase + SideAxis * HeadWidth, Color, Thickness, 0, true, ZIndex)
	CreateLineAdornment(Parent, Finish, HeadBase - SideAxis * HeadWidth, Color, Thickness, 0, true, ZIndex)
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

function Debug.DrawBox(TargetBox : Box.Box, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawBoxFromCFrame(TargetBox.CoordinateFrame, TargetBox.Size, Color, Lifetime)
end

function Debug.DrawBoxFromCFrame(CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	local Container : Folder = DrawBoxGizmoInParent(
		GetContainer(),
		CF,
		Size,
		Color or Debug.Config.Colors.Box or DEFAULT_COLORS.Box :: Color3,
		Debug.Config.Transparency,
		true,
		1,
		DEFAULT_SHAPE_THICKNESS
	)
	RegisterAdornee(Container, Lifetime)
	return Container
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

	local TargetCapsule : Capsule.Capsule = Capsule.FromPoints(PointA, PointB, Radius)
	local Container : Folder = DrawCapsuleGizmoInParent(
		GetContainer(),
		TargetCapsule.CoordinateFrame,
		TargetCapsule.Height,
		Radius,
		Color or Debug.Config.Colors.Capsule or DEFAULT_COLORS.Capsule :: Color3,
		Debug.Config.Transparency,
		true,
		1,
		DEFAULT_SHAPE_THICKNESS
	)

	RegisterAdornee(Container, Lifetime)
	return Container
end

function Debug.DrawCylinder(TargetCylinder : Cylinder.Cylinder, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawCylinderFromCFrame(TargetCylinder.CoordinateFrame, TargetCylinder.Height, TargetCylinder.Radius, Color, Lifetime)
end

function Debug.DrawCylinderFromCFrame(CF : CFrame, Height : number, Radius : number, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	local Container : Folder = DrawCylinderGizmoInParent(
		GetContainer(),
		CF,
		Height,
		Radius,
		Color or Debug.Config.Colors.Cylinder or DEFAULT_COLORS.Cylinder :: Color3,
		Debug.Config.Transparency,
		true,
		1,
		DEFAULT_SHAPE_THICKNESS
	)
	RegisterAdornee(Container, Lifetime)
	return Container
end

function Debug.DrawSphere(Center : Vector3, Radius : number, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	local Container : Folder = DrawSphereGizmoInParent(
		GetContainer(),
		Center,
		Radius,
		Color or Debug.Config.Colors.Sphere or DEFAULT_COLORS.Sphere :: Color3,
		Debug.Config.Transparency,
		true,
		1,
		DEFAULT_SHAPE_THICKNESS
	)
	RegisterAdornee(Container, Lifetime)
	return Container
end

function Debug.DrawPoint(Position : Vector3, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	local Part : Part = CreateAdornmentPart(nil)
	Part.Position = Position

	local Adornment : SphereHandleAdornment = Instance.new("SphereHandleAdornment")
	Adornment.Radius = DEFAULT_POINT_RADIUS
	Adornment.Color3 = Color or Debug.Config.Colors.Point or DEFAULT_COLORS.Point :: Color3
	Adornment.Transparency = 0
	Adornment.AlwaysOnTop = true
	Adornment.ZIndex = 3
	Adornment.Adornee = Part
	Adornment.Parent = Part

	RegisterAdornee(Part, Lifetime)
	return Adornment
end

function Debug.DrawLine(Start : Vector3, End : Vector3, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	local Adornment : LineHandleAdornment? = CreateLineAdornment(
		GetContainer(),
		Start,
		End,
		Color or Debug.Config.Colors.Line or DEFAULT_COLORS.Line :: Color3,
		DEFAULT_OVERLAY_THICKNESS,
		0,
		true,
		2
	)

	if Adornment == nil then
		return nil
	end

	RegisterAdornee(Adornment.Adornee :: Instance, Lifetime)
	return Adornment
end

function Debug.DrawRay(Origin : Vector3, Direction : Vector3, Length : number?, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	if Direction.Magnitude <= EPSILON then
		return nil
	end

	local RayLength : number = Length or 100
	local Finish : Vector3 = Origin + Direction.Unit * RayLength

	return Debug.DrawLine(Origin, Finish, Color, Lifetime)
end

function Debug.DrawAABB(Min : Vector3, Max : Vector3, Color : Color3?, Lifetime : number?) : Instance?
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

	local Container : Folder = CreateAdornmentFolder("CollisionResultDebug")
	local CollisionColor : Color3 = Color or Debug.Config.Colors.CollisionPoint or DEFAULT_COLORS.CollisionPoint :: Color3
	local NormalColor : Color3 = Debug.Config.Colors.Normal or DEFAULT_COLORS.Normal :: Color3

	CreateSphereAdornment(Container, PointA, DEFAULT_CONTACT_RADIUS, CollisionColor, 0, true, 3)
	CreateSphereAdornment(Container, PointB, DEFAULT_CONTACT_RADIUS, CollisionColor, 0, true, 3)
	CreateLineAdornment(Container, PointA, PointB, CollisionColor, DEFAULT_OVERLAY_THICKNESS, 0, true, 2)

	if Normal and Normal.Magnitude > EPSILON then
		local MidPoint : Vector3 = (PointA + PointB) * 0.5
		CreateArrowAdornment(Container, MidPoint, MidPoint + Normal.Unit * DEFAULT_NORMAL_LENGTH, NormalColor, DEFAULT_OVERLAY_THICKNESS, 4)
	end

	RegisterAdornee(Container, Lifetime)
	return Container
end

function Debug.DrawWireframeBox(CF : CFrame, Size : Vector3, Color : Color3?, Lifetime : number?) : Instance?
	if not Debug.Config.Enabled then
		return nil
	end

	return Debug.DrawBoxFromCFrame(CF, Size, Color, Lifetime)
end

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

	local Container : Folder = CreateAdornmentFolder("BVHDebug")
	local DepthLimit : number = MaxDepth or 999
	local LeafsOnly : boolean = ShowLeafsOnly or false
	local Stack : { { Index : number, Depth : number } } = { { Index = 1, Depth = 0 } }

	while #Stack > 0 do
		local Entry = table_remove(Stack) :: { Index : number, Depth : number }
		local NodeIndex : number = Entry.Index
		local Depth : number = Entry.Depth

		if NodeIndex > #Nodes then
			continue
		end

		local Node = Nodes[NodeIndex]
		local IsLeaf : boolean = Node.PrimitiveCount > 0
		if Depth > DepthLimit then
			continue
		end

		if not LeafsOnly or IsLeaf then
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

			local NodeColor : Color3 = DEPTH_COLORS[(Depth % #DEPTH_COLORS) + 1]
			local Transparency : number = if IsLeaf then 0.4 else 0.7

			DrawBoxGizmoInParent(
				Container,
				CFrame.new(Center),
				Size,
				NodeColor,
				Transparency,
				false,
				Depth + 1,
				DEFAULT_STRUCTURE_THICKNESS
			)
		end

		if not IsLeaf then
			table_insert(Stack, { Index = NodeIndex + Node.RightChildOffset, Depth = Depth + 1 })
			table_insert(Stack, { Index = NodeIndex + 1, Depth = Depth + 1 })
		end
	end

	RegisterAdornee(Container, Lifetime)
	return Container
end

function Debug.DrawSpatialHashGrid<DataType>(
	Grid : SpatialHashGrid.SpatialHashGrid<DataType>,
	Lifetime : number?
) : Folder?
	if not Debug.Config.Enabled then
		return nil
	end

	local Container : Folder = CreateAdornmentFolder("SpatialHashGridDebug")
	local CellSize : number = Grid.CellSize

	for CellX, Column in Grid.Cells do
		for CellY, Layer in Column do
			for CellZ, CellEntries in Layer do
				local Center : Vector3 = Vector3_new(
					CellX * CellSize + CellSize * 0.5,
					CellY * CellSize + CellSize * 0.5,
					CellZ * CellSize + CellSize * 0.5
				)

				local Intensity : number = math_min(#CellEntries / 10, 1)
				local CellColor : Color3 = Color3.fromRGB(
					math_floor(50 + 205 * Intensity),
					math_floor(255 * (1 - Intensity)),
					50
				)

				DrawBoxGizmoInParent(
					Container,
					CFrame.new(Center),
					Vector3_new(CellSize, CellSize, CellSize),
					CellColor,
					0.75,
					false,
					1,
					DEFAULT_STRUCTURE_THICKNESS
				)
			end
		end
	end

	RegisterAdornee(Container, Lifetime)
	return Container
end

function Debug.Clear()
	for _, Adornee in Debug.Adornees do
		if Adornee.Parent then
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
