--!strict

local Collision : any = require(script.Parent)
local Debug : any = Collision.Debug

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Color3_fromRGB : (number, number, number) -> Color3 = Color3.fromRGB
local vector_create : (number, number, number) -> vector = vector.create
local Vector3_zero : Vector3 = Vector3.zero

local string_format : (string, ...any) -> string = string.format
local table_insert : <T>(t: { T }, v: T) -> () = table.insert
local table_concat : (any, string?) -> string = table.concat :: any

local DEFAULT_ROOT_NAME : string = "ShuntShowcase"

type ShowcaseOptions = {
	EnableDebug : boolean?,
	DebugTransparency : number?,
	DebugLifetime : number?,
	DebugAutoClearAfter : number?,
	RootName : string?,
}

type ShowcaseContext = {
	Root : Folder,
	Assets : Folder,
	EnableDebug : boolean,
	DebugLifetime : number,
	DebugAutoClearAfter : number,
}

local function FormatNumber(Value : number?) : string
	if Value == nil then
		return "nil"
	end

	return string_format("%.4f", Value)
end

local function FormatVector3(Value : Vector3?) : string
	if Value == nil then
		return "nil"
	end

	return string_format("(%.2f, %.2f, %.2f)", Value.X, Value.Y, Value.Z)
end

local function FormatNativeVector(Value : vector?) : string
	if Value == nil then
		return "nil"
	end

	return string_format("(%.4f, %.4f, %.4f)", Value.x, Value.y, Value.z)
end

local function DescribeData(Value : any) : string
	local ValueType : string = typeof(Value)
	if ValueType == "string" or ValueType == "number" or ValueType == "boolean" then
		return tostring(Value)
	end

	if ValueType == "Instance" then
		return Value:GetFullName()
	end

	if ValueType == "table" then
		if Value.Name ~= nil then
			return tostring(Value.Name)
		end

		if Value.Label ~= nil then
			return tostring(Value.Label)
		end

		if Value.Kind ~= nil then
			return tostring(Value.Kind)
		end
	end

	return ValueType
end

local function DescribeList(Values : { any }) : string
	if #Values == 0 then
		return "none"
	end

	local Parts : { string } = table.create(#Values) :: { string }
	for Index : number = 1, #Values do
		Parts[Index] = DescribeData(Values[Index])
	end

	return table_concat(Parts, ", ")
end

local function DescribePairs(Pairs : { { any } }) : string
	if #Pairs == 0 then
		return "none"
	end

	local Parts : { string } = table.create(#Pairs) :: { string }
	for Index : number = 1, #Pairs do
		local Pair : { any } = Pairs[Index]
		Parts[Index] = `${DescribeData(Pair[1])} x ${DescribeData(Pair[2])}`
	end

	return table_concat(Parts, ", ")
end

local function DescribeHitList(Hits : { any }) : string
	if #Hits == 0 then
		return "none"
	end

	local Parts : { string } = table.create(#Hits) :: { string }
	for Index : number = 1, #Hits do
		local Hit : any = Hits[Index]
		Parts[Index] = `${DescribeData(Hit.Data)}:{FormatNumber(Hit.Distance)}`
	end

	return table_concat(Parts, ", ")
end

local function PrintSection(Name : string)
	print("")
	print("========================================")
	print(`  {Name}`)
	print("========================================")
end

local function PrintCollisionResult(Label : string, ResultData : any)
	if ResultData == nil or not ResultData.Hit then
		print(`{Label}: miss`)
		return
	end

	print(
		`{Label}: hit depth={FormatNumber(ResultData.Depth)} normal={FormatVector3(ResultData.Normal)} `
			.. `contactA={FormatVector3(ResultData.ContactA)} contactB={FormatVector3(ResultData.ContactB)}`
	)
end

local function PrintShapeCastHit(Label : string, HitData : any)
	if HitData == nil then
		print(`{Label}: no hit`)
		return
	end

	print(
		`{Label}: data={DescribeData(HitData.Data)} time={FormatNumber(HitData.Time)} `
			.. `distance={FormatNumber(HitData.Distance)} startedOverlapping={tostring(HitData.StartedOverlapping)} `
			.. `normal={FormatVector3(HitData.Normal)}`
	)
end

local function CreateAssetPart(
	Parent : Instance,
	Name : string,
	CoordinateFrame : CFrame,
	Size : Vector3,
	Color : Color3?,
	Shape : Enum.PartType?
) : Part
	local Part : Part = Instance.new("Part")
	Part.Name = Name
	Part.Anchored = true
	Part.CanCollide = false
	Part.CanQuery = false
	Part.CanTouch = false
	Part.CastShadow = false
	Part.Material = Enum.Material.SmoothPlastic
	Part.Transparency = 0.2
	Part.Color = Color or Color3_fromRGB(200, 200, 200)
	if Shape ~= nil then
		Part.Shape = Shape
	end
	Part.Size = Size
	Part.CFrame = CoordinateFrame
	Part.Parent = Parent
	return Part
end

local function Cleanup(Options : ShowcaseOptions?)
	Debug.Clear()

	local RootName : string = if Options and Options.RootName ~= nil then Options.RootName else DEFAULT_ROOT_NAME
	local Existing : Instance? = workspace:FindFirstChild(RootName)
	if Existing ~= nil then
		Existing:Destroy()
	end
end

local function CreateContext(Options : ShowcaseOptions?) : ShowcaseContext
	Cleanup(Options)

	local RootName : string = if Options and Options.RootName ~= nil then Options.RootName else DEFAULT_ROOT_NAME
	local Root : Folder = Instance.new("Folder")
	Root.Name = RootName
	Root.Parent = workspace

	local Assets : Folder = Instance.new("Folder")
	Assets.Name = "Assets"
	Assets.Parent = Root

	local Context : ShowcaseContext = {
		Root = Root,
		Assets = Assets,
		EnableDebug = if Options and Options.EnableDebug ~= nil then Options.EnableDebug else false,
		DebugLifetime = if Options and Options.DebugLifetime ~= nil then Options.DebugLifetime else 0,
		DebugAutoClearAfter = if Options and Options.DebugAutoClearAfter ~= nil then Options.DebugAutoClearAfter else 0,
	}

	Debug.SetParent(Root)
	Debug.SetTransparency(if Options and Options.DebugTransparency ~= nil then Options.DebugTransparency else 0.45)
	Debug.SetDefaultLifetime(Context.DebugLifetime)
	Debug.SetColors({
		Point = Color3_fromRGB(255, 235, 64),
		Line = Color3_fromRGB(230, 245, 255),
		AABB = Color3_fromRGB(255, 80, 80),
		CollisionPoint = Color3_fromRGB(255, 80, 180),
		Normal = Color3_fromRGB(120, 255, 120),
	})

	if Context.EnableDebug then
		Debug.Enable()
	else
		Debug.Disable()
	end

	return Context
end

local function ShowDebugTools(Context : ShowcaseContext)
	PrintSection("Debug Tools")

	if not Context.EnableDebug then
		print("Debug visualization is disabled for this run.")
		return
	end

	local BaseY : number = 8
	local DebugBox : any = Collision.Box.New(CFrame.new(-14, BaseY, 0), Vector3_new(4, 4, 4))
	local DebugCapsule : any = Collision.Capsule.New(CFrame.new(-6, BaseY, 0), 5, 1)
	local DebugCylinder : any = Collision.Cylinder.New(CFrame.new(2, BaseY, 0), 5, 1.2)
	local DebugSphere : any = Collision.Sphere.New(CFrame.new(10, BaseY, 0), 1.6)

	Debug.DrawBox(DebugBox, Color3_fromRGB(0, 170, 255))
	Debug.DrawBoxFromCFrame(CFrame.new(-14, BaseY + 5, 0) * CFrame.Angles(0, math.rad(20), 0), Vector3_new(3, 6, 2), Color3_fromRGB(0, 255, 160))
	Debug.DrawCapsule(DebugCapsule, Color3_fromRGB(255, 170, 0))
	Debug.DrawCapsuleFromPoints(Vector3_new(-8, BaseY - 4, 4), Vector3_new(-4, BaseY + 2, 4), 0.9, Color3_fromRGB(255, 90, 120))
	Debug.DrawCylinder(DebugCylinder, Color3_fromRGB(255, 120, 40))
	Debug.DrawCylinderFromCFrame(CFrame.new(2, BaseY + 5, 0) * CFrame.Angles(0, 0, math.rad(15)), 4, 0.9, Color3_fromRGB(150, 220, 255))
	Debug.DrawSphere(DebugSphere.Position, DebugSphere.Radius, Color3_fromRGB(255, 85, 255))
	Debug.DrawPoint(Vector3_new(10, BaseY + 4, 0))
	Debug.DrawLine(Vector3_new(12, BaseY - 2, -2), Vector3_new(16, BaseY + 2, 2), Color3_fromRGB(255, 255, 255))
	Debug.DrawRay(Vector3_new(12, BaseY - 4, 0), Vector3_new(1, 0.35, 0.2), 6, Color3_fromRGB(255, 255, 0))
	Debug.DrawAABB(Vector3_new(14, BaseY - 2, -2), Vector3_new(18, BaseY + 2, 2))
	Debug.DrawCollisionResult(Vector3_new(20, BaseY, -1), Vector3_new(22, BaseY, 1), Vector3_new(1, 0, 0))
	Debug.DrawWireframeBox(CFrame.new(26, BaseY, 0) * CFrame.Angles(0, math.rad(30), 0), Vector3_new(5, 3, 4), Color3_fromRGB(255, 255, 0))

	CreateAssetPart(Context.Assets, "DebugBoxSource", DebugBox.CoordinateFrame, DebugBox.Size, Color3_fromRGB(45, 120, 185))
	CreateAssetPart(Context.Assets, "DebugSphereSource", DebugSphere.CoordinateFrame, Vector3_new(DebugSphere.Radius * 2, DebugSphere.Radius * 2, DebugSphere.Radius * 2), Color3_fromRGB(180, 90, 180), Enum.PartType.Ball)

	print("Drew box, capsule, cylinder, sphere, point, line, ray, AABB, collision-result, and wireframe debug helpers.")
end

local function ShowConstructorsAndTypes(Context : ShowcaseContext)
	PrintSection("Constructors And Types")

	local BaseY : number = 28
	local SourceBoxPart : Part = CreateAssetPart(Context.Assets, "SourceBoxPart", CFrame.new(-18, BaseY, 0), Vector3_new(6, 4, 4), Color3_fromRGB(0, 162, 255))
	local SourceCapsulePart : Part = CreateAssetPart(Context.Assets, "SourceCapsulePart", CFrame.new(-8, BaseY, 0), Vector3_new(2.5, 8, 2.5), Color3_fromRGB(0, 200, 120))
	local SourceCylinderPart : Part = CreateAssetPart(Context.Assets, "SourceCylinderPart", CFrame.new(2, BaseY, 0), Vector3_new(3, 6, 3), Color3_fromRGB(255, 170, 0), Enum.PartType.Cylinder)
	local SourceSpherePart : Part = CreateAssetPart(Context.Assets, "SourceSpherePart", CFrame.new(12, BaseY, 0), Vector3_new(4, 4, 4), Color3_fromRGB(255, 85, 255), Enum.PartType.Ball)

	local BoxNew : any = Collision.Box.New(CFrame.new(-24, BaseY + 6, 0) * CFrame.Angles(0, math.rad(20), 0), Vector3_new(5, 3, 4))
	local BoxFromPart : any = Collision.Box.FromPart(SourceBoxPart)
	local CapsuleNew : any = Collision.Capsule.New(CFrame.new(-12, BaseY + 6, 0), 5, 1)
	local CapsuleFromPoints : any = Collision.Capsule.FromPoints(Vector3_new(-8, BaseY + 3, 4), Vector3_new(-8, BaseY + 9, 4), 0.8)
	local CapsuleFromPart : any = Collision.Capsule.FromPart(SourceCapsulePart)
	local CylinderNew : any = Collision.Cylinder.New(CFrame.new(0, BaseY + 6, 0) * CFrame.Angles(0, 0, math.rad(12)), 5, 1.1)
	local CylinderFromPoints : any = Collision.Cylinder.FromPoints(Vector3_new(4, BaseY + 3, 4), Vector3_new(4, BaseY + 9, 4), 0.9)
	local CylinderFromPart : any = Collision.Cylinder.FromPart(SourceCylinderPart)
	local SphereNew : any = Collision.Sphere.New(CFrame.new(10, BaseY + 6, 0), 1.6)
	local SphereFromPoint : any = Collision.Sphere.FromPoint(Vector3_new(14, BaseY + 6, 0), 1.2)
	local SphereFromPart : any = Collision.Sphere.FromPart(SourceSpherePart)

	local BoxClone : any = BoxNew:Clone()
	BoxClone:UpdateCoordinateFrame(CFrame.new(-24, BaseY + 11, 4))
	local CapsuleClone : any = CapsuleNew:Clone()
	CapsuleClone:Update(CFrame.new(-12, BaseY + 11, 4), 6, 1.25)
	local CylinderClone : any = CylinderNew:Clone()
	CylinderClone:UpdateCoordinateFrame(CFrame.new(0, BaseY + 11, 4) * CFrame.Angles(math.rad(20), 0, 0))
	local SphereClone : any = SphereNew:Clone()
	SphereClone:Update(CFrame.new(10, BaseY + 11, 4), 1.9)

	local ShapeBox : any = Collision.Shape.Box(BoxFromPart.CoordinateFrame, BoxFromPart.Size)
	local ShapeBoxFromPart : any = Collision.Shape.BoxFromPart(SourceBoxPart)
	local ShapeCapsule : any = Collision.Shape.Capsule(CapsuleNew.CoordinateFrame, CapsuleNew.Height, CapsuleNew.Radius)
	local ShapeCapsuleFromPoints : any = Collision.Shape.CapsuleFromPoints(CapsuleFromPoints.PointA, CapsuleFromPoints.PointB, CapsuleFromPoints.Radius)
	local ShapeCapsuleFromPart : any = Collision.Shape.CapsuleFromPart(SourceCapsulePart)
	local ShapeCylinder : any = Collision.Shape.Cylinder(CylinderNew.CoordinateFrame, CylinderNew.Height, CylinderNew.Radius)
	local ShapeCylinderFromPoints : any = Collision.Shape.CylinderFromPoints(CylinderFromPoints.PointA, CylinderFromPoints.PointB, CylinderFromPoints.Radius)
	local ShapeCylinderFromPart : any = Collision.Shape.CylinderFromPart(SourceCylinderPart)
	local ShapeSphere : any = Collision.Shape.Sphere(SphereNew.CoordinateFrame, SphereNew.Radius)
	local ShapeSphereFromPoint : any = Collision.Shape.SphereFromPoint(SphereFromPoint.Position, SphereFromPoint.Radius)
	local ShapeSphereFromPart : any = Collision.Shape.SphereFromPart(SourceSpherePart)

	local BoxVertices : { Vector3 }, BoxAxes : { any }, BoxAABBMin : Vector3, BoxAABBMax : Vector3 = Collision.Box.GetBoxData(BoxNew.CoordinateFrame, BoxNew.Size)
	local CapsulePointA : Vector3, CapsulePointB : Vector3 = Collision.Capsule.GetCapsuleData(CapsuleNew.CoordinateFrame, CapsuleNew.Height)
	local CylinderPointA : Vector3, CylinderPointB : Vector3, CylinderAxisDirection : Vector3 = Collision.Cylinder.GetCylinderData(CylinderNew.CoordinateFrame, CylinderNew.Height)

	print(`Box.New position={FormatVector3(BoxNew.Position)} size={FormatVector3(BoxNew.Size)}`)
	print(`Box.FromPart center={FormatVector3(BoxFromPart.Position)} aabbMin={FormatVector3(BoxFromPart.AABBMin)} aabbMax={FormatVector3(BoxFromPart.AABBMax)}`)
	print(`Box.GetBoxData vertices={tostring(#BoxVertices)} axes={tostring(#BoxAxes)} aabbMin={FormatVector3(BoxAABBMin)} aabbMax={FormatVector3(BoxAABBMax)}`)
	print(`Capsule.FromPoints height={FormatNumber(CapsuleFromPoints.Height)} fromPart height={FormatNumber(CapsuleFromPart.Height)} dataA={FormatVector3(CapsulePointA)} dataB={FormatVector3(CapsulePointB)}`)
	print(`Cylinder.FromPoints height={FormatNumber(CylinderFromPoints.Height)} fromPart height={FormatNumber(CylinderFromPart.Height)} dataAxis={FormatVector3(CylinderAxisDirection)}`)
	print(`Sphere.FromPoint radius={FormatNumber(SphereFromPoint.Radius)} fromPart radius={FormatNumber(SphereFromPart.Radius)} cloneRadius={FormatNumber(SphereClone.Radius)}`)
	print(`TypeGuards.IsShape(Box)={tostring(Collision.TypeGuards.IsShape(ShapeBox))} IsBox={tostring(Collision.TypeGuards.IsBox(ShapeBox))}`)
	print(`TypeGuards.IsCapsule={tostring(Collision.TypeGuards.IsCapsule(ShapeCapsule))} IsCylinder={tostring(Collision.TypeGuards.IsCylinder(ShapeCylinder))} IsSphere={tostring(Collision.TypeGuards.IsSphere(ShapeSphere))}`)
	print(`TypeGuards.AsBox size={FormatVector3(Collision.TypeGuards.AsBox(ShapeBoxFromPart).Size)} AsCapsule radius={FormatNumber(Collision.TypeGuards.AsCapsule(ShapeCapsuleFromPart).Radius)}`)
	print(`TypeGuards.AsCylinder height={FormatNumber(Collision.TypeGuards.AsCylinder(ShapeCylinderFromPart).Height)} AsSphere radius={FormatNumber(Collision.TypeGuards.AsSphere(ShapeSphereFromPart).Radius)}`)
	print(`Shape constructor kinds: {ShapeBoxFromPart.Kind}, {ShapeCapsuleFromPoints.Kind}, {ShapeCylinderFromPoints.Kind}, {ShapeSphereFromPoint.Kind}`)

	if Context.EnableDebug then
		Debug.DrawBox(BoxClone, Color3_fromRGB(0, 162, 255))
		Debug.DrawCapsule(CapsuleClone, Color3_fromRGB(0, 200, 120))
		Debug.DrawCylinder(CylinderClone, Color3_fromRGB(255, 170, 0))
		Debug.DrawSphere(SphereClone.Position, SphereClone.Radius, Color3_fromRGB(255, 85, 255))
	end

end

local function ShowGeometryUtilities(Context : ShowcaseContext)
	PrintSection("Geometry Utilities")

	local BaseY : number = 52
	local SegmentA : Vector3 = Vector3_new(-12, BaseY, 0)
	local SegmentB : Vector3 = Vector3_new(-4, BaseY + 2, 0)
	local QueryPoint : Vector3 = Vector3_new(-7, BaseY + 5, 2)
	local Segment2A : Vector3 = Vector3_new(0, BaseY - 1, -3)
	local Segment2B : Vector3 = Vector3_new(6, BaseY + 3, 3)
	local DiskCenter : Vector3 = Vector3_new(12, BaseY, 0)
	local CylinderA : Vector3 = Vector3_new(20, BaseY - 3, 0)
	local CylinderB : Vector3 = Vector3_new(20, BaseY + 3, 0)

	local ClosestPointOnSegment : Vector3, SegmentT : number = Collision.GeometryUtilities.ClosestPointOnSegmentToPoint(SegmentA, SegmentB, QueryPoint)
	local DistanceSquared : number = Collision.GeometryUtilities.PointToSegmentDistanceSquared(SegmentA, SegmentB, QueryPoint)
	local ClosestA : Vector3, ClosestB : Vector3, SegmentS : number, SegmentU : number =
		Collision.GeometryUtilities.ClosestPointsOnTwoSegments(SegmentA, SegmentB, Segment2A, Segment2B)
	local SegmentDistanceSquared : number = Collision.GeometryUtilities.SegmentToSegmentDistanceSquared(SegmentA, SegmentB, Segment2A, Segment2B)
	local ClosestOnDisk : Vector3 = Collision.GeometryUtilities.ClosestPointOnDiskToPoint(DiskCenter, Vector3_new(0, 1, 0), 2.5, QueryPoint)
	local ClosestOnCylinder : Vector3, HitCap : boolean, CapIndex : number =
		Collision.GeometryUtilities.ClosestPointOnCylinderToPoint(CylinderA, CylinderB, 1.5, Vector3_new(23, BaseY + 1, 2))
	local SegmentCylinderPointA : Vector3, SegmentCylinderPointB : Vector3, SegmentCylinderDistanceSquared : number =
		Collision.GeometryUtilities.ClosestPointsSegmentToCylinder(Vector3_new(16, BaseY - 4, -3), Vector3_new(24, BaseY + 4, 3), CylinderA, CylinderB, 1.5)

	print(`ClosestPointOnSegmentToPoint point={FormatVector3(ClosestPointOnSegment)} t={FormatNumber(SegmentT)}`)
	print(`PointToSegmentDistanceSquared={FormatNumber(DistanceSquared)}`)
	print(`ClosestPointsOnTwoSegments pointA={FormatVector3(ClosestA)} pointB={FormatVector3(ClosestB)} s={FormatNumber(SegmentS)} t={FormatNumber(SegmentU)}`)
	print(`SegmentToSegmentDistanceSquared={FormatNumber(SegmentDistanceSquared)}`)
	print(`ClosestPointOnDiskToPoint point={FormatVector3(ClosestOnDisk)}`)
	print(`ClosestPointOnCylinderToPoint point={FormatVector3(ClosestOnCylinder)} hitCap={tostring(HitCap)} capIndex={tostring(CapIndex)}`)
	print(`ClosestPointsSegmentToCylinder pointA={FormatVector3(SegmentCylinderPointA)} pointB={FormatVector3(SegmentCylinderPointB)} distanceSquared={FormatNumber(SegmentCylinderDistanceSquared)}`)

	CreateAssetPart(Context.Assets, "GeometryMarkerPoint", CFrame.new(QueryPoint), Vector3_new(0.35, 0.35, 0.35), Color3_fromRGB(255, 170, 0))

	if Context.EnableDebug then
		Debug.DrawLine(SegmentA, SegmentB, Color3_fromRGB(0, 162, 255))
		Debug.DrawLine(Segment2A, Segment2B, Color3_fromRGB(255, 170, 0))
		Debug.DrawPoint(QueryPoint, Color3_fromRGB(255, 85, 255))
		Debug.DrawPoint(ClosestPointOnSegment, Color3_fromRGB(0, 255, 120))
		Debug.DrawLine(ClosestA, ClosestB, Color3_fromRGB(255, 0, 120))
		Debug.DrawLine(SegmentCylinderPointA, SegmentCylinderPointB, Color3_fromRGB(255, 255, 255))
	end
end

local function ShowPriorityQueueAndResults(_Context : ShowcaseContext)
	PrintSection("Priority Queue And Results")

	local Queue : any = Collision.PriorityQueue.New(function(A : any, B : any) : boolean
		return A.Priority < B.Priority
	end)

	Queue:Insert({ Name = "Medium", Priority = 2 })
	Queue:Insert({ Name = "Critical", Priority = 0 })
	Queue:Insert({ Name = "Low", Priority = 5 })
	Queue:Insert({ Name = "High", Priority = 1 })

	local Peeked : any = Queue:Peek()
	local PopOrder : { string } = {}
	while not Queue:IsEmpty() do
		local Popped : any = Queue:Pop()
		table_insert(PopOrder, `${Popped.Name}:{tostring(Popped.Priority)}`)
	end

	print(`PriorityQueue.Peek={DescribeData(Peeked.Name)} order={table_concat(PopOrder, ", ")}`)
	Queue:Insert({ Name = "AfterClear", Priority = 3 })
	Queue:Clear()
	print(`PriorityQueue.Clear size={tostring(Queue:Size())} empty={tostring(Queue:IsEmpty())}`)

	PrintCollisionResult("CollisionResult.Miss", Collision.CollisionResult.Miss())
	PrintCollisionResult("CollisionResult.FromHit", Collision.CollisionResult.FromHit(1.25, Vector3_new(1, 0, 0), Vector3_new(0, 0, 0), Vector3_new(1.25, 0, 0)))
end

local function ShowCollisionAndSAT(Context : ShowcaseContext)
	PrintSection("Separating Axis, Narrow Phase, And Raycasts")

	local BaseY : number = 92
	local BoxA : any = Collision.Box.New(CFrame.new(-16, BaseY, 0), Vector3_new(4, 4, 4))
	local BoxB : any = Collision.Box.New(CFrame.new(-13.5, BaseY, 0) * CFrame.Angles(0, math.rad(25), 0), Vector3_new(4, 4, 4))
	local SphereA : any = Collision.Sphere.New(CFrame.new(-6, BaseY, 0), 1.6)
	local SphereB : any = Collision.Sphere.New(CFrame.new(-3.4, BaseY, 0), 1.4)
	local CapsuleA : any = Collision.Capsule.New(CFrame.new(4, BaseY, 0), 5, 1.1)
	local CapsuleB : any = Collision.Capsule.New(CFrame.new(6.1, BaseY, 0), 5, 1.0)
	local CylinderA : any = Collision.Cylinder.New(CFrame.new(15, BaseY, 0), 5, 1.2)
	local CylinderB : any = Collision.Cylinder.New(CFrame.new(17.1, BaseY, 0) * CFrame.Angles(0, 0, math.rad(12)), 5, 1.0)
	local ShapeBox : any = Collision.Shape.Box(BoxA.CoordinateFrame, BoxA.Size)
	local ShapeCylinder : any = Collision.Shape.Cylinder(CylinderA.CoordinateFrame, CylinderA.Height, CylinderA.Radius)

	local Offset : vector = BoxA.PositionVec - BoxB.PositionVec
	local HalfSizeA : Vector3 = BoxA.HalfSize
	local HalfSizeB : Vector3 = BoxB.HalfSize
	local FastHit : boolean = Collision.SeparatingAxisTheorem.TestBoxBoxFast(
		BoxA.XAxis, BoxA.YAxis, BoxA.ZAxis,
		HalfSizeA.X, HalfSizeA.Y, HalfSizeA.Z,
		BoxB.XAxis, BoxB.YAxis, BoxB.ZAxis,
		HalfSizeB.X, HalfSizeB.Y, HalfSizeB.Z,
		Offset.x, Offset.y, Offset.z
	)
	local SatHit : boolean = Collision.SeparatingAxisTheorem.Test(BoxA.CoordinateFrame, BoxA.Vertices, BoxA.Axes, BoxB.CoordinateFrame, BoxB.Vertices, BoxB.Axes)
	local Penetrating : boolean, Depth : number?, Axis : Vector3? =
		Collision.SeparatingAxisTheorem.TestWithPenetration(BoxA.CoordinateFrame, BoxA.Vertices, BoxA.Axes, BoxB.CoordinateFrame, BoxB.Vertices, BoxB.Axes)

	print(`SAT fast={tostring(FastHit)} generic={tostring(SatHit)} depth={FormatNumber(Depth)} axis={FormatVector3(Axis)}`)

	local BooleanCases : { { Name : string, Value : boolean } } = {
		{ Name = "TestBoxAgainstBox", Value = Collision.TestBoxAgainstBox(BoxA, BoxB) },
		{ Name = "TestPointInsideBox", Value = Collision.TestPointInsideBox(Vector3_new(-16.5, BaseY, 0), BoxA) },
		{ Name = "TestSphereAgainstSphere", Value = Collision.TestSphereAgainstSphere(SphereA, SphereB) },
		{ Name = "TestSphereAgainstBox", Value = Collision.TestSphereAgainstBox(SphereA.Position, SphereA.Radius, BoxA) },
		{ Name = "TestSphereAgainstBoxTyped", Value = Collision.TestSphereAgainstBoxTyped(SphereA, BoxA) },
		{ Name = "TestBoxAgainstSphere", Value = Collision.TestBoxAgainstSphere(BoxA, SphereA) },
		{ Name = "TestCapsuleAgainstCapsule", Value = Collision.TestCapsuleAgainstCapsule(CapsuleA, CapsuleB) },
		{ Name = "TestCapsuleAgainstSphere", Value = Collision.TestCapsuleAgainstSphere(CapsuleA, SphereA.Position, SphereA.Radius) },
		{ Name = "TestSphereAgainstCapsule", Value = Collision.TestSphereAgainstCapsule(SphereA, CapsuleA) },
		{ Name = "TestCapsuleAgainstBox", Value = Collision.TestCapsuleAgainstBox(CapsuleA, BoxB) },
		{ Name = "TestBoxAgainstCapsule", Value = Collision.TestBoxAgainstCapsule(BoxB, CapsuleA) },
		{ Name = "TestCylinderAgainstCylinder", Value = Collision.TestCylinderAgainstCylinder(CylinderA, CylinderB) },
		{ Name = "TestCylinderAgainstCapsule", Value = Collision.TestCylinderAgainstCapsule(CylinderA, CapsuleA) },
		{ Name = "TestCapsuleAgainstCylinder", Value = Collision.TestCapsuleAgainstCylinder(CapsuleA, CylinderA) },
		{ Name = "TestCylinderAgainstSphere", Value = Collision.TestCylinderAgainstSphere(CylinderA, SphereB.Position, SphereB.Radius) },
		{ Name = "TestSphereAgainstCylinder", Value = Collision.TestSphereAgainstCylinder(SphereB, CylinderA) },
		{ Name = "TestCylinderAgainstBox", Value = Collision.TestCylinderAgainstBox(CylinderA, BoxB) },
		{ Name = "TestBoxAgainstCylinder", Value = Collision.TestBoxAgainstCylinder(BoxB, CylinderA) },
		{ Name = "TestConvexShapes", Value = Collision.TestConvexShapes(ShapeBox, ShapeCylinder) },
		{ Name = "TestShapeAgainstShape", Value = Collision.TestShapeAgainstShape(ShapeBox, ShapeCylinder) },
	}

	for Index : number = 1, #BooleanCases do
		local Entry = BooleanCases[Index]
		print(`${Entry.Name}={tostring(Entry.Value)}`)
	end

	local CapsulePenetrating : boolean, CapsuleDepth : number, CapsuleAxis : Vector3?, CapsulePointA : Vector3, CapsulePointB : Vector3 =
		Collision.TestCapsuleAgainstCapsuleWithPenetration(CapsuleA, CapsuleB)
	local CylinderPenetrating : boolean, CylinderDepth : number, CylinderAxis : Vector3?, CylinderPointA : Vector3, CylinderPointB : Vector3 =
		Collision.TestCylinderAgainstCylinderWithPenetration(CylinderA, CylinderB)
	print(`Capsule penetration hit={tostring(CapsulePenetrating)} depth={FormatNumber(CapsuleDepth)} axis={FormatVector3(CapsuleAxis)}`)
	print(`Cylinder penetration hit={tostring(CylinderPenetrating)} depth={FormatNumber(CylinderDepth)} axis={FormatVector3(CylinderAxis)}`)

	local ResultCases : { { Name : string, Value : any } } = {
		{ Name = "TestSphereAgainstSphereResult", Value = Collision.TestSphereAgainstSphereResult(SphereA, SphereB) },
		{ Name = "TestBoxAgainstBoxResult", Value = Collision.TestBoxAgainstBoxResult(BoxA, BoxB) },
		{ Name = "TestCapsuleAgainstCapsuleResult", Value = Collision.TestCapsuleAgainstCapsuleResult(CapsuleA, CapsuleB) },
		{ Name = "TestSphereAgainstBoxResult", Value = Collision.TestSphereAgainstBoxResult(SphereA, BoxA) },
		{ Name = "TestBoxAgainstSphereResult", Value = Collision.TestBoxAgainstSphereResult(BoxA, SphereA) },
		{ Name = "TestSphereAgainstCapsuleResult", Value = Collision.TestSphereAgainstCapsuleResult(SphereA, CapsuleA) },
		{ Name = "TestCapsuleAgainstSphereResult", Value = Collision.TestCapsuleAgainstSphereResult(CapsuleA, SphereA) },
		{ Name = "TestCapsuleAgainstBoxResult", Value = Collision.TestCapsuleAgainstBoxResult(CapsuleA, BoxB) },
		{ Name = "TestBoxAgainstCapsuleResult", Value = Collision.TestBoxAgainstCapsuleResult(BoxB, CapsuleA) },
		{ Name = "TestCylinderAgainstCapsuleResult", Value = Collision.TestCylinderAgainstCapsuleResult(CylinderA, CapsuleA) },
		{ Name = "TestCapsuleAgainstCylinderResult", Value = Collision.TestCapsuleAgainstCylinderResult(CapsuleA, CylinderA) },
		{ Name = "TestSphereAgainstCylinderResult", Value = Collision.TestSphereAgainstCylinderResult(SphereB, CylinderA) },
		{ Name = "TestCylinderAgainstSphereResult", Value = Collision.TestCylinderAgainstSphereResult(CylinderA, SphereB) },
		{ Name = "TestCylinderAgainstBoxResult", Value = Collision.TestCylinderAgainstBoxResult(CylinderA, BoxB) },
		{ Name = "TestBoxAgainstCylinderResult", Value = Collision.TestBoxAgainstCylinderResult(BoxB, CylinderA) },
		{ Name = "TestCylinderAgainstCylinderResult", Value = Collision.TestCylinderAgainstCylinderResult(CylinderA, CylinderB) },
		{ Name = "TestConvexShapesResult", Value = Collision.TestConvexShapesResult(ShapeBox, ShapeCylinder) },
		{ Name = "TestShapeAgainstShapeResult", Value = Collision.TestShapeAgainstShapeResult(ShapeBox, ShapeCylinder) },
	}

	for Index : number = 1, #ResultCases do
		local Entry = ResultCases[Index]
		PrintCollisionResult(Entry.Name, Entry.Value)
	end

	print(`RaycastAgainstBox distance={FormatNumber(Collision.RaycastAgainstBox(Vector3_new(-24, BaseY, 0), Vector3_new(1, 0, 0), BoxA))}`)
	print(`RaycastAgainstSphere distance={FormatNumber(Collision.RaycastAgainstSphere(Vector3_new(-10, BaseY, 0), Vector3_new(1, 0, 0), SphereA))}`)
	print(`RaycastAgainstCapsule distance={FormatNumber(Collision.RaycastAgainstCapsule(Vector3_new(-2, BaseY, 0), Vector3_new(1, 0, 0), CapsuleA))}`)
	print(`RaycastAgainstCylinder distance={FormatNumber(Collision.RaycastAgainstCylinder(Vector3_new(8, BaseY, 0), Vector3_new(1, 0, 0), CylinderA))}`)

	if Context.EnableDebug then
		Debug.DrawBox(BoxA, Color3_fromRGB(0, 162, 255))
		Debug.DrawBox(BoxB, Color3_fromRGB(110, 210, 255))
		Debug.DrawSphere(SphereA.Position, SphereA.Radius, Color3_fromRGB(255, 85, 255))
		Debug.DrawCapsule(CapsuleA, Color3_fromRGB(0, 200, 120))
		Debug.DrawCylinder(CylinderA, Color3_fromRGB(255, 170, 0))
		if CapsulePenetrating and CapsuleAxis ~= nil then
			Debug.DrawCollisionResult(CapsulePointA, CapsulePointB, CapsuleAxis)
		end
		if CylinderPenetrating and CylinderAxis ~= nil then
			Debug.DrawCollisionResult(CylinderPointA, CylinderPointB, CylinderAxis, Color3_fromRGB(255, 120, 120))
		end
	end
end

local function ShowConvexSolver(Context : ShowcaseContext)
	PrintSection("Convex Solver")

	local BaseY : number = 132
	local OverlapBoxA : any = Collision.Shape.Box(CFrame.new(-8, BaseY, 0), Vector3_new(4, 4, 4))
	local OverlapBoxB : any = Collision.Shape.Box(CFrame.new(-6, BaseY, 0) * CFrame.Angles(0, math.rad(18), 0), Vector3_new(4, 4, 4))
	local DistanceSphere : any = Collision.Shape.Sphere(CFrame.new(4, BaseY, 0), 1.5)
	local DistanceCylinder : any = Collision.Shape.Cylinder(CFrame.new(10, BaseY, 0), 5, 1)

	local SupportFromShape : any = Collision.GetConvexSupportFunctionForShape(OverlapBoxA)
	print(`GetConvexSupportFunctionForShape sample={FormatNativeVector(SupportFromShape(vector_create(1, 0.25, 0.1)))}`)

	local SupportSphere : any = Collision.ConvexSolver.SupportSphere(DistanceSphere.PositionVec, DistanceSphere.Radius)
	local SupportBox : any = Collision.ConvexSolver.SupportBox(OverlapBoxA.PositionVec, OverlapBoxA.XAxis, OverlapBoxA.YAxis, OverlapBoxA.ZAxis, OverlapBoxA.HalfSize.X, OverlapBoxA.HalfSize.Y, OverlapBoxA.HalfSize.Z)
	local SupportCapsule : any = Collision.ConvexSolver.SupportCapsule(OverlapBoxA.PositionVec, OverlapBoxB.PositionVec, 0.75)
	local SupportCylinder : any = Collision.ConvexSolver.SupportCylinder(DistanceCylinder.PointAVec, DistanceCylinder.PointBVec, DistanceCylinder.AxisDirectionVec, DistanceCylinder.Height, DistanceCylinder.Radius)

	print(`SupportSphere sample={FormatNativeVector(SupportSphere(vector_create(-1, 0, 0)))}`)
	print(`SupportBox sample={FormatNativeVector(SupportBox(vector_create(1, 1, 1)))}`)
	print(`SupportCapsule sample={FormatNativeVector(SupportCapsule(vector_create(0.5, 1, 0)))}`)
	print(`SupportCylinder sample={FormatNativeVector(SupportCylinder(vector_create(1, 0.25, 0)))}`)

	local HitFunctions : boolean, FunctionSimplex : { any } = Collision.ConvexSolver.Intersects(Collision.GetConvexSupportFunctionForShape(OverlapBoxA), Collision.GetConvexSupportFunctionForShape(OverlapBoxB))
	print(`ConvexSolver.Intersects hit={tostring(HitFunctions)} simplexSize={tostring(#FunctionSimplex)}`)
	if HitFunctions then
		local Expanded : any = Collision.ConvexSolver.ExpandPolytope(Collision.GetConvexSupportFunctionForShape(OverlapBoxA), Collision.GetConvexSupportFunctionForShape(OverlapBoxB), FunctionSimplex)
		print(`ConvexSolver.ExpandPolytope depth={FormatNumber(Expanded.Depth)} normal={FormatNativeVector(Expanded.Normal)}`)
	end

	local DistanceValid : boolean, DistanceValue : number, DistanceNormal : vector?, ClosestA : vector?, ClosestB : vector? =
		Collision.ConvexSolver.Distance(Collision.GetConvexSupportFunctionForShape(DistanceSphere), Collision.GetConvexSupportFunctionForShape(DistanceCylinder))
	print(`ConvexSolver.Distance valid={tostring(DistanceValid)} distance={FormatNumber(DistanceValue)} normal={FormatNativeVector(DistanceNormal)} closestA={FormatNativeVector(ClosestA)} closestB={FormatNativeVector(ClosestB)}`)

	local PrimitiveHit : boolean, PrimitiveSimplex : { any } = Collision.ConvexSolver.IntersectsPrimitives("Box", OverlapBoxA, "Box", OverlapBoxB)
	print(`ConvexSolver.IntersectsPrimitives hit={tostring(PrimitiveHit)} simplexSize={tostring(#PrimitiveSimplex)}`)
	if PrimitiveHit then
		local PrimitiveExpanded : any = Collision.ConvexSolver.ExpandPrimitivePolytope("Box", OverlapBoxA, "Box", OverlapBoxB, PrimitiveSimplex)
		print(`ConvexSolver.ExpandPrimitivePolytope depth={FormatNumber(PrimitiveExpanded.Depth)} normal={FormatNativeVector(PrimitiveExpanded.Normal)}`)
	end

	local PrimitiveDistanceValid : boolean, PrimitiveDistanceValue : number, PrimitiveDistanceNormal : vector?, PrimitiveClosestA : vector?, PrimitiveClosestB : vector? =
		Collision.ConvexSolver.DistancePrimitives("Sphere", DistanceSphere, "Cylinder", DistanceCylinder)
	print(`ConvexSolver.DistancePrimitives valid={tostring(PrimitiveDistanceValid)} distance={FormatNumber(PrimitiveDistanceValue)} normal={FormatNativeVector(PrimitiveDistanceNormal)} closestA={FormatNativeVector(PrimitiveClosestA)} closestB={FormatNativeVector(PrimitiveClosestB)}`)
	print(`ConvexSolver.Test={tostring(Collision.ConvexSolver.Test(Collision.GetConvexSupportFunctionForShape(OverlapBoxA), Collision.GetConvexSupportFunctionForShape(OverlapBoxB)))}`)
	print(`ConvexSolver.TestPrimitives={tostring(Collision.ConvexSolver.TestPrimitives("Box", OverlapBoxA, "Box", OverlapBoxB))}`)

	local FunctionManifoldHit : boolean, FunctionManifold : any = Collision.ConvexSolver.TestWithManifold(Collision.GetConvexSupportFunctionForShape(OverlapBoxA), Collision.GetConvexSupportFunctionForShape(OverlapBoxB))
	local PrimitiveManifoldHit : boolean, PrimitiveManifold : any = Collision.ConvexSolver.TestPrimitivesWithManifold("Box", OverlapBoxA, "Box", OverlapBoxB)
	print(`ConvexSolver.TestWithManifold hit={tostring(FunctionManifoldHit)} depth={FormatNumber(if FunctionManifold then FunctionManifold.Depth else nil)}`)
	print(`ConvexSolver.TestPrimitivesWithManifold hit={tostring(PrimitiveManifoldHit)} depth={FormatNumber(if PrimitiveManifold then PrimitiveManifold.Depth else nil)}`)

	if Context.EnableDebug then
		Debug.DrawBox(OverlapBoxA, Color3_fromRGB(0, 162, 255))
		Debug.DrawBox(OverlapBoxB, Color3_fromRGB(255, 170, 0))
		Debug.DrawSphere(DistanceSphere.Position, DistanceSphere.Radius, Color3_fromRGB(255, 85, 255))
		Debug.DrawCylinder(DistanceCylinder, Color3_fromRGB(0, 200, 120))
	end
end

local function ShowBroadPhase(Context : ShowcaseContext)
	PrintSection("Spatial Hash Grid And Sweep And Prune")

	local BaseY : number = 168
	local Grid : any = Collision.SpatialHashGrid.New(8)
	local GridBoxA : any = Collision.Box.New(CFrame.new(-10, BaseY, 0), Vector3_new(4, 4, 4))
	GridBoxA.Label = "GridA"
	local GridBoxB : any = Collision.Box.New(CFrame.new(-6.5, BaseY, 0), Vector3_new(4, 4, 4))
	GridBoxB.Label = "GridB"
	local GridBoxC : any = Collision.Box.New(CFrame.new(4, BaseY, 0), Vector3_new(4, 4, 4))
	GridBoxC.Label = "GridC"
	local GridQueryBox : any = Collision.Box.New(CFrame.new(-7.5, BaseY, 0), Vector3_new(6, 6, 6))
	local UpdatedGridBoxC : any = Collision.Box.New(CFrame.new(-5, BaseY, 4), Vector3_new(4, 4, 4))
	UpdatedGridBoxC.Label = "GridC"

	Grid:Insert(GridBoxA, "GridA")
	Grid:Insert(GridBoxB, "GridB")
	Grid:Insert(GridBoxC, "GridC")
	print(`SpatialHashGrid.GetCellCount={tostring(Grid:GetCellCount())}`)
	print(`SpatialHashGrid.QueryBroad={DescribeList(Grid:QueryBroad(GridQueryBox))}`)
	print(`SpatialHashGrid.Query={DescribeList(Grid:Query(GridQueryBox))}`)
	print(`SpatialHashGrid.QueryExact={DescribeList(Grid:QueryExact(GridQueryBox, "GridA"))}`)
	Grid:Update("GridC", UpdatedGridBoxC)
	print(`SpatialHashGrid.Update QueryExact={DescribeList(Grid:QueryExact(GridQueryBox))}`)
	print(`SpatialHashGrid.Remove={tostring(Grid:Remove(UpdatedGridBoxC, "GridC"))} RemoveByData={tostring(Grid:RemoveByData("GridB"))}`)

	local Sweep : any = Collision.SweepAndPrune.New()
	local SweepBoxA : any = Collision.Box.New(CFrame.new(8, BaseY, 0), Vector3_new(4, 4, 4))
	local SweepBoxB : any = Collision.Box.New(CFrame.new(11, BaseY, 0), Vector3_new(4, 4, 4))
	local SweepBoxC : any = Collision.Box.New(CFrame.new(18, BaseY, 0), Vector3_new(4, 4, 4))
	local SweepBoxCUpdated : any = Collision.Box.New(CFrame.new(12.5, BaseY, 0), Vector3_new(4, 4, 4))

	Sweep:BeginBatch()
	Sweep:Insert(SweepBoxA, "A")
	Sweep:Insert(SweepBoxB, "B")
	Sweep:Insert(SweepBoxC, "C")
	Sweep:EndBatch()
	print(`SweepAndPrune.GetPairCount={tostring(Sweep:GetPairCount())}`)
	print(`SweepAndPrune.GetPairs={DescribePairs(Sweep:GetPairs())}`)
	Sweep:Update("C", SweepBoxCUpdated)
	print(`SweepAndPrune.Update GetPairs={DescribePairs(Sweep:GetPairs())}`)
	Sweep:Remove("B")
	Sweep:Rebuild()
	print(`SweepAndPrune.Remove/Rebuild GetPairs={DescribePairs(Sweep:GetPairs())}`)
	Sweep:Clear()
	print(`SweepAndPrune.Clear pairCount={tostring(Sweep:GetPairCount())}`)

	if Context.EnableDebug then
		Debug.DrawBox(GridBoxA, Color3_fromRGB(0, 162, 255))
		Debug.DrawBox(GridBoxB, Color3_fromRGB(110, 210, 255))
		Debug.DrawBox(UpdatedGridBoxC, Color3_fromRGB(255, 170, 0))
		Debug.DrawWireframeBox(GridQueryBox.CoordinateFrame, GridQueryBox.Size, Color3_fromRGB(255, 255, 0))
		Debug.DrawSpatialHashGrid(Grid)
		Debug.DrawBox(SweepBoxA, Color3_fromRGB(0, 162, 255))
		Debug.DrawBox(SweepBoxB, Color3_fromRGB(110, 210, 255))
		Debug.DrawBox(SweepBoxCUpdated, Color3_fromRGB(255, 170, 0))
	end

	Grid:Clear()
	print(`SpatialHashGrid.Clear cellCount={tostring(Grid:GetCellCount())}`)
end

local function ShowBoundingVolumeHierarchy(Context : ShowcaseContext)
	PrintSection("Bounding Volume Hierarchy")

	local BaseY : number = 208
	local BoxA : any = Collision.Box.New(CFrame.new(-14, BaseY, -4), Vector3_new(4, 4, 4))
	BoxA.Label = "BVH_BoxA"
	local BoxB : any = Collision.Box.New(CFrame.new(-8, BaseY, 0), Vector3_new(5, 5, 5))
	BoxB.Label = "BVH_BoxB"
	local BoxC : any = Collision.Box.New(CFrame.new(-2, BaseY, 4), Vector3_new(4, 6, 4))
	BoxC.Label = "BVH_BoxC"
	local BoxD : any = Collision.Box.New(CFrame.new(6, BaseY, -2), Vector3_new(6, 4, 4))
	BoxD.Label = "BVH_BoxD"

	local Boxes : { any } = { BoxA, BoxB, BoxC, BoxD }
	local Records : { any } = {
		{ Name = "RecordA", Box = BoxA, Shape = Collision.Shape.Box(BoxA.CoordinateFrame, BoxA.Size) },
		{ Name = "RecordB", Box = BoxB, Shape = Collision.Shape.Box(BoxB.CoordinateFrame, BoxB.Size) },
		{ Name = "RecordC", Box = BoxC, Shape = Collision.Shape.Box(BoxC.CoordinateFrame, BoxC.Size) },
		{ Name = "RecordD", Box = BoxD, Shape = Collision.Shape.Box(BoxD.CoordinateFrame, BoxD.Size) },
	}

	local BoxHierarchy : any = Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local GenericHierarchy : any = Collision.BuildBoundingVolumeHierarchy({
		{ Box = BoxA, Data = Records[1] },
		{ Box = BoxB, Data = Records[2] },
		{ Box = BoxC, Data = Records[3] },
		{ Box = BoxD, Data = Records[4] },
	})

	local QueryBox : any = Collision.Box.New(CFrame.new(-6, BaseY, 0), Vector3_new(10, 10, 10))
	local QuerySphere : any = Collision.Sphere.New(CFrame.new(-6, BaseY, 0), 5)
	local QueryCapsule : any = Collision.Capsule.New(CFrame.new(-6, BaseY, 0), 7, 1)
	local QueryCylinder : any = Collision.Cylinder.New(CFrame.new(-6, BaseY, 0), 7, 1.2)

	print(`QueryBoundingVolumeHierarchy={DescribeList(Collision.QueryBoundingVolumeHierarchy(GenericHierarchy, QueryBox))}`)
	print(`QueryBoundingVolumeHierarchyBroadPhase={DescribeList(Collision.QueryBoundingVolumeHierarchyBroadPhase(BoxHierarchy, QueryBox))}`)
	print(`QueryBoundingVolumeHierarchyExact={DescribeList(Collision.QueryBoundingVolumeHierarchyExact(GenericHierarchy, QueryBox, function(Record : any) return Record.Box end))}`)
	print(`QueryBoundingVolumeHierarchyExactBoxBox={DescribeList(Collision.QueryBoundingVolumeHierarchyExactBoxBox(BoxHierarchy, QueryBox))}`)
	print(`QueryBoundingVolumeHierarchyWithSphere={DescribeList(Collision.QueryBoundingVolumeHierarchyWithSphere(BoxHierarchy, QuerySphere.Position, QuerySphere.Radius))}`)
	print(`QueryBoundingVolumeHierarchyWithSphereBroadPhase={DescribeList(Collision.QueryBoundingVolumeHierarchyWithSphereBroadPhase(BoxHierarchy, QuerySphere.Position, QuerySphere.Radius))}`)
	print(`QueryBoundingVolumeHierarchyWithSphereTyped={DescribeList(Collision.QueryBoundingVolumeHierarchyWithSphereTyped(BoxHierarchy, QuerySphere))}`)
	print(`QueryBoundingVolumeHierarchyWithPoint={DescribeList(Collision.QueryBoundingVolumeHierarchyWithPoint(BoxHierarchy, Vector3_new(-8, BaseY, 0)))}`)
	print(`QueryBoundingVolumeHierarchyWithCapsule={DescribeList(Collision.QueryBoundingVolumeHierarchyWithCapsule(BoxHierarchy, QueryCapsule))}`)
	print(`QueryBoundingVolumeHierarchyWithCapsuleBroadPhase={DescribeList(Collision.QueryBoundingVolumeHierarchyWithCapsuleBroadPhase(BoxHierarchy, QueryCapsule))}`)
	print(`QueryBoundingVolumeHierarchyWithCylinder={DescribeList(Collision.QueryBoundingVolumeHierarchyWithCylinder(BoxHierarchy, QueryCylinder))}`)
	print(`QueryBoundingVolumeHierarchyWithCylinderBroadPhase={DescribeList(Collision.QueryBoundingVolumeHierarchyWithCylinderBroadPhase(BoxHierarchy, QueryCylinder))}`)

	local RaycastHit : any = Collision.RaycastAgainstBoundingVolumeHierarchy(BoxHierarchy, Vector3_new(-24, BaseY, 0), Vector3_new(1, 0, 0), 40)
	local RaycastAllHits : { any } = Collision.RaycastAllAgainstBoundingVolumeHierarchy(BoxHierarchy, Vector3_new(-24, BaseY, 0), Vector3_new(1, 0, 0), 40)
	print(`RaycastAgainstBoundingVolumeHierarchy={if RaycastHit then DescribeData(RaycastHit.Data) .. " @ " .. FormatNumber(RaycastHit.Distance) else "nil"}`)
	print(`RaycastAllAgainstBoundingVolumeHierarchy={DescribeHitList(RaycastAllHits)}`)

	local LowLevelHierarchy : any = Collision.BoundingVolumeHierarchy.Build({
		Collision.BoundingVolumeHierarchy.CreatePrimitiveFromBox(BoxA, "LowBox"),
		Collision.BoundingVolumeHierarchy.CreatePrimitiveFromPositionAndSize(Vector3_new(14, BaseY, 0), Vector3_new(4, 4, 4), "LowSized"),
		Collision.BoundingVolumeHierarchy.CreatePrimitiveFromPoint(Vector3_new(18, BaseY, 2), "LowPoint"),
	})
	local StatsBefore : any = Collision.BoundingVolumeHierarchy.GetStatistics(LowLevelHierarchy)
	print(`BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox={DescribeList(Collision.BoundingVolumeHierarchy.QueryAxisAlignedBoundingBox(LowLevelHierarchy, vector_create(11, BaseY - 3, -3), vector_create(19, BaseY + 3, 3)))}`)
	print(`BoundingVolumeHierarchy.QuerySphere={DescribeList(Collision.BoundingVolumeHierarchy.QuerySphere(LowLevelHierarchy, vector_create(14, BaseY, 0), 5))}`)
	print(`BoundingVolumeHierarchy.QueryPoint={DescribeList(Collision.BoundingVolumeHierarchy.QueryPoint(LowLevelHierarchy, vector_create(18, BaseY, 2)))}`)

	local LowRayHit : any = Collision.BoundingVolumeHierarchy.Raycast(LowLevelHierarchy, vector_create(8, BaseY, 0), vector_create(1, 0, 0), 20)
	print(`BoundingVolumeHierarchy.Raycast={if LowRayHit then DescribeData(LowRayHit.Data) .. " @ " .. FormatNumber(LowRayHit.Distance) else "nil"}`)
	print(`BoundingVolumeHierarchy.RaycastAll={DescribeHitList(Collision.BoundingVolumeHierarchy.RaycastAll(LowLevelHierarchy, vector_create(8, BaseY, 0), vector_create(1, 0, 0), 20))}`)
	print(`BoundingVolumeHierarchy.GetStatistics nodes={tostring(StatsBefore.NodeCount)} leaves={tostring(StatsBefore.LeafCount)} maxDepth={tostring(StatsBefore.MaximumDepth)}`)

	LowLevelHierarchy.Primitives[2] = Collision.BoundingVolumeHierarchy.CreatePrimitiveFromPositionAndSize(Vector3_new(22, BaseY, 0), Vector3_new(3, 3, 3), "LowSizedMoved")
	Collision.BoundingVolumeHierarchy.Refit(LowLevelHierarchy)
	Collision.BoundingVolumeHierarchy.RefitWithRotations(LowLevelHierarchy, 2)
	print(`BoundingVolumeHierarchy.Refit/RefitWithRotations nodes={tostring(Collision.BoundingVolumeHierarchy.GetStatistics(LowLevelHierarchy).NodeCount)}`)
	print(`BoundingVolumeHierarchy.QueryExactBoxBox={DescribeList(Collision.BoundingVolumeHierarchy.QueryExactBoxBox(BoxHierarchy, vector_create(QueryBox.AABBMin.X, QueryBox.AABBMin.Y, QueryBox.AABBMin.Z), vector_create(QueryBox.AABBMax.X, QueryBox.AABBMax.Y, QueryBox.AABBMax.Z), QueryBox.XAxis, QueryBox.YAxis, QueryBox.ZAxis, QueryBox.HalfSize, QueryBox.Position, QueryBox.BoundingRadius))}`)

	if Context.EnableDebug then
		for Index : number = 1, #Boxes do
			Debug.DrawBox(Boxes[Index], Color3_fromRGB(0, 162, 255))
		end
		Debug.DrawWireframeBox(QueryBox.CoordinateFrame, QueryBox.Size, Color3_fromRGB(255, 255, 0))
		Debug.DrawSphere(QuerySphere.Position, QuerySphere.Radius, Color3_fromRGB(255, 85, 255))
		Debug.DrawBVH(BoxHierarchy, 3, false)
	end
end

local function ShowShapeCasting(Context : ShowcaseContext)
	PrintSection("Shape Casting")

	local BaseY : number = 236
	local NearWall : any = Collision.Box.New(CFrame.new(-2, BaseY, 0), Vector3_new(2, 8, 8))
	NearWall.Label = "NearWall"
	local FarWall : any = Collision.Box.New(CFrame.new(8, BaseY, 0), Vector3_new(2, 8, 8))
	FarWall.Label = "FarWall"
	local OverlapWall : any = Collision.Box.New(CFrame.new(18, BaseY, 0), Vector3_new(4, 8, 8))
	OverlapWall.Label = "OverlapWall"
	local BoxHierarchy : any = Collision.BuildBoundingVolumeHierarchyFromBoxes({ NearWall, FarWall, OverlapWall })

	local MovingSphere : any = Collision.Sphere.New(CFrame.new(-12, BaseY, 0), 1.25)
	local MovingCapsule : any = Collision.Capsule.New(CFrame.new(-12, BaseY, 4), 5, 1)
	local MovingCylinderShape : any = Collision.Shape.Cylinder(CFrame.new(-12, BaseY, -4), 5, 1)
	local StartedOverlappingSphere : any = Collision.Shape.Sphere(CFrame.new(18, BaseY, 0), 1.25)

	PrintShapeCastHit("SphereCastAgainstBoundingVolumeHierarchyBoxes", Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(BoxHierarchy, MovingSphere, Vector3_new(30, 0, 0)))
	PrintShapeCastHit("SphereCastAgainstBoundingVolumeHierarchyBoxes ignore NearWall", Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(BoxHierarchy, MovingSphere, Vector3_new(30, 0, 0), NearWall))
	PrintShapeCastHit("CapsuleCastAgainstBoundingVolumeHierarchyBoxes", Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(BoxHierarchy, MovingCapsule, Vector3_new(30, 0, 0)))
	PrintShapeCastHit("ShapeCastAgainstBoundingVolumeHierarchyBoxes", Collision.ShapeCastAgainstBoundingVolumeHierarchyBoxes(BoxHierarchy, MovingCylinderShape, Vector3_new(30, 0, 0)))
	PrintShapeCastHit("ShapeCast started overlapping", Collision.ShapeCastAgainstBoundingVolumeHierarchyBoxes(BoxHierarchy, StartedOverlappingSphere, Vector3_zero))

	local GenericHierarchy : any = Collision.BuildBoundingVolumeHierarchy({
		{ Box = NearWall, Data = { Name = "GenericNearWall", Shape = Collision.Shape.Box(NearWall.CoordinateFrame, NearWall.Size) } },
		{ Box = FarWall, Data = { Name = "GenericFarWall", Shape = Collision.Shape.Box(FarWall.CoordinateFrame, FarWall.Size) } },
		{ Box = OverlapWall, Data = { Name = "GenericOverlapWall", Shape = Collision.Shape.Box(OverlapWall.CoordinateFrame, OverlapWall.Size) } },
	})
	PrintShapeCastHit(
		"ShapeCastAgainstBoundingVolumeHierarchy",
		Collision.ShapeCastAgainstBoundingVolumeHierarchy(
			GenericHierarchy,
			Collision.Shape.Capsule(CFrame.new(-12, BaseY, 8), 5, 1),
			Vector3_new(30, 0, 0),
			function(Record : any)
				return Record.Shape
			end,
			nil
		)
	)

	if Context.EnableDebug then
		Debug.DrawBox(NearWall, Color3_fromRGB(0, 162, 255))
		Debug.DrawBox(FarWall, Color3_fromRGB(110, 210, 255))
		Debug.DrawBox(OverlapWall, Color3_fromRGB(255, 170, 0))
		Debug.DrawSphere(MovingSphere.Position, MovingSphere.Radius, Color3_fromRGB(255, 85, 255))
		Debug.DrawCapsule(MovingCapsule, Color3_fromRGB(0, 200, 120))
		Debug.DrawCylinder(MovingCylinderShape, Color3_fromRGB(255, 120, 40))
		Debug.DrawRay(MovingSphere.Position, Vector3_new(1, 0, 0), 30, Color3_fromRGB(255, 255, 255))
	end
end

local Showcase = {}

function Showcase.RunAll(Options : ShowcaseOptions?) : Folder
	local Context : ShowcaseContext = CreateContext(Options)

	ShowDebugTools(Context)
	ShowConstructorsAndTypes(Context)
	ShowGeometryUtilities(Context)
	ShowPriorityQueueAndResults(Context)
	ShowCollisionAndSAT(Context)
	ShowConvexSolver(Context)
	ShowBroadPhase(Context)
	ShowBoundingVolumeHierarchy(Context)
	ShowShapeCasting(Context)

	print("")
	print("========================================")
	print("  SHUNT SHOWCASE COMPLETE")
	print("========================================")
	print(`Root folder: {Context.Root:GetFullName()}`)

	if Context.EnableDebug and Context.DebugAutoClearAfter > 0 then
		Debug.ClearAfter(Context.DebugAutoClearAfter)
		print(`Debug visuals scheduled to clear after {FormatNumber(Context.DebugAutoClearAfter)} seconds.`)
	end

	return Context.Root
end

function Showcase.RunAllWithDebug(Options : ShowcaseOptions?) : Folder
	local EffectiveOptions : ShowcaseOptions = {}
	if Options ~= nil then
		for Key, Value in Options do
			(EffectiveOptions :: any)[Key] = Value
		end
	end
	EffectiveOptions.EnableDebug = true
	return Showcase.RunAll(EffectiveOptions)
end

function Showcase.Cleanup(Options : ShowcaseOptions?)
	Cleanup(Options)
end

return Showcase
