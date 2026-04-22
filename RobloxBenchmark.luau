--!strict

--[[
	RobloxBenchmark.luau

	ModuleScript usage from a Script in ServerScriptService:

		local Run = require(game.ReplicatedStorage.Shunt.RobloxBenchmark)
		Run.RunAndPrint()

	Compares equivalent Roblox and Shunt query paths where they exist:
	- Raycast / spherecast first-hit
	- Box overlap broad-phase
	- Sphere overlap broad-phase
	- Exact OBB overlap (Shunt exact vs Roblox bounds baseline)
]]

local Collision = require(script.Parent)
local Workspace = game:GetService("Workspace")

local os_clock : () -> number = os.clock
local clamp : (number, number, number) -> number = math.clamp
local huge : number = math.huge
local pi : number = math.pi

local table_create = table.create

local vector_create : (number, number, number) -> vector = vector.create
local vector_magnitude : (vector) -> number = vector.magnitude

local Vector3_new : (number, number, number) -> Vector3 = Vector3.new
local Vector3_xAxis : Vector3 = Vector3.xAxis

local EPSILON : number = 1e-6

export type BenchmarkConfig = {
	Seed : number?,
	NumParts : number?,
	WorldHalf : number?,
	QueryHalfSize : number?,
	SphereRadius : number?,
	CastRadius : number?,
	RayLength : number?,
	NumQueries : number?,
	ComparisonIterations : number?,
	WarmupIterations : number?,
	SweepIterations : number?,
	ConvexIterations : number?,
	KeepFolders : boolean?,
}

type ResolvedBenchmarkConfig = {
	Seed : number,
	NumParts : number,
	WorldHalf : number,
	QueryHalfSize : number,
	SphereRadius : number,
	CastRadius : number,
	RayLength : number,
	NumQueries : number,
	ComparisonIterations : number,
	WarmupIterations : number,
	SweepIterations : number,
	ConvexIterations : number,
	KeepFolders : boolean,
}

type SceneBuildStats = {
	Name : string,
	PartHierarchyMilliseconds : number,
	BoxHierarchyMilliseconds : number,
	GridMilliseconds : number,
	PartHierarchyNodes : number,
	BoxHierarchyNodes : number,
	GridCellCount : number,
}

type SceneData = {
	Name : string,
	Folder : Folder,
	Parts : { BasePart },
	Boxes : { Collision.Box },
	PartToBox : { [BasePart] : Collision.Box },
	BoxToPart : { [Collision.Box] : BasePart },
	Grid : Collision.SpatialHashGrid<BasePart>,
	PartHierarchy : Collision.BoundingVolumeHierarchy<BasePart>,
	BoxHierarchy : Collision.BoundingVolumeHierarchy<Collision.Box>,
}

type RayQuery = {
	Origin : Vector3,
	DirectionUnit : Vector3,
	Displacement : Vector3,
}

type BoxQuery = {
	Box : Collision.Box,
	CFrame : CFrame,
	Size : Vector3,
}

type SphereQuery = {
	Center : Vector3,
	Radius : number,
}

type SphereCastQuery = {
	Origin : Vector3,
	Radius : number,
	Displacement : Vector3,
	Shape : Collision.Sphere,
}

type TimingStats = {
	Iterations : number,
	AverageSeconds : number,
	AverageHits : number,
}

export type ComparisonRound = {
	Name : string,
	Equivalent : boolean,
	Note : string?,
	Roblox : TimingStats,
	Shunt : TimingStats,
	Speedup : number,
}

export type SupplementalRound = {
	Name : string,
	Iterations : number,
	AverageSeconds : number,
	AverageMetric : number,
	Note : string?,
}

export type CorrectnessCheck = {
	Name : string,
	Passed : boolean,
	Checked : number,
	Failures : number,
	Samples : { string },
}

export type RobloxBenchmarkReport = {
	Config : ResolvedBenchmarkConfig,
	AxisBuild : SceneBuildStats,
	RotatedBuild : SceneBuildStats,
	ComparisonRounds : { ComparisonRound },
	SupplementalRounds : { SupplementalRound },
	CorrectnessChecks : { CorrectnessCheck },
}

local DEFAULT_CONFIG : ResolvedBenchmarkConfig = {
	Seed = 2026,
	NumParts = 500,
	WorldHalf = 40,
	QueryHalfSize = 15,
	SphereRadius = 14,
	CastRadius = 1.25,
	RayLength = 80,
	NumQueries = 200,
	ComparisonIterations = 10,
	WarmupIterations = 2,
	SweepIterations = 4000,
	ConvexIterations = 3000,
	KeepFolders = false,
}

local RobloxBenchmark = {}

local function ResolveConfig(Override : BenchmarkConfig?) : ResolvedBenchmarkConfig
	local Source : BenchmarkConfig = Override or {}
	return {
		Seed = Source.Seed or DEFAULT_CONFIG.Seed,
		NumParts = Source.NumParts or DEFAULT_CONFIG.NumParts,
		WorldHalf = Source.WorldHalf or DEFAULT_CONFIG.WorldHalf,
		QueryHalfSize = Source.QueryHalfSize or DEFAULT_CONFIG.QueryHalfSize,
		SphereRadius = Source.SphereRadius or DEFAULT_CONFIG.SphereRadius,
		CastRadius = Source.CastRadius or DEFAULT_CONFIG.CastRadius,
		RayLength = Source.RayLength or DEFAULT_CONFIG.RayLength,
		NumQueries = Source.NumQueries or DEFAULT_CONFIG.NumQueries,
		ComparisonIterations = Source.ComparisonIterations or DEFAULT_CONFIG.ComparisonIterations,
		WarmupIterations = Source.WarmupIterations or DEFAULT_CONFIG.WarmupIterations,
		SweepIterations = Source.SweepIterations or DEFAULT_CONFIG.SweepIterations,
		ConvexIterations = Source.ConvexIterations or DEFAULT_CONFIG.ConvexIterations,
		KeepFolders = if Source.KeepFolders == nil then DEFAULT_CONFIG.KeepFolders else Source.KeepFolders,
	}
end

local function ToNativeVector(Value : Vector3) : vector
	return vector_create(Value.X, Value.Y, Value.Z)
end

local function NormalizeDirectionOrFallback(Value : Vector3, Fallback : Vector3) : Vector3
	local NativeValue : vector = ToNativeVector(Value)
	local Magnitude : number = vector_magnitude(NativeValue)

	if Magnitude <= EPSILON then
		return Fallback
	end

	return Vector3_new(NativeValue.x / Magnitude, NativeValue.y / Magnitude, NativeValue.z / Magnitude)
end

local function NextSigned(Rng : Random, Magnitude : number) : number
	return Rng:NextNumber(-Magnitude, Magnitude)
end

local function RandomPosition(Rng : Random, WorldHalf : number) : Vector3
	return Vector3_new(
		NextSigned(Rng, WorldHalf),
		NextSigned(Rng, WorldHalf),
		NextSigned(Rng, WorldHalf)
	)
end

local function CreateFolder(Name : string) : Folder
	local Existing : Instance? = Workspace:FindFirstChild(Name)
	if Existing ~= nil then
		Existing:Destroy()
	end

	local Folder : Folder = Instance.new("Folder")
	Folder.Name = Name
	Folder.Parent = Workspace
	return Folder
end

local function CreateSceneParts(
	Config : ResolvedBenchmarkConfig,
	Rng : Random,
	Name : string,
	Rotated : boolean
) : ({ BasePart }, Folder)
	local Parts : { BasePart } = table_create(Config.NumParts) :: { BasePart }
	local Folder : Folder = CreateFolder(Name)

	print(string.format("Creating %d %s parts...", Config.NumParts, if Rotated then "rotated" else "axis-aligned"))

	for Index : number = 1, Config.NumParts do
		local Part : Part = Instance.new("Part")
		local Position : Vector3 = RandomPosition(Rng, Config.WorldHalf)
		local Size : Vector3 = Vector3_new(
			Rng:NextInteger(1, 6),
			Rng:NextInteger(1, 6),
			Rng:NextInteger(1, 6)
		)

		Part.Name = string.format("%s_%04d", Name, Index)
		Part.Shape = Enum.PartType.Block
		Part.Size = Size
		Part.CFrame = if Rotated
			then CFrame.new(Position) * CFrame.Angles(
				Rng:NextNumber(0, pi),
				Rng:NextNumber(0, pi),
				Rng:NextNumber(0, pi)
			)
			else CFrame.new(Position)
		Part.Anchored = true
		Part.CanCollide = false
		Part.Parent = Folder
		Parts[Index] = Part

		if Index % 100 == 0 then
			task.wait()
		end
	end

	print(string.format("Done - %d parts in Folder %q", #Parts, Folder:GetFullName()))
	return Parts, Folder
end

local function BuildSceneStructures(
	Name : string,
	Parts : { BasePart }
) : (SceneData, SceneBuildStats)
	local Boxes : { Collision.Box } = table_create(#Parts) :: { Collision.Box }
	local PartToBox : { [BasePart] : Collision.Box } = {}
	local BoxToPart : { [Collision.Box] : BasePart } = {}
	local Items : { { Box : Collision.Box, Data : BasePart } } =
		table_create(#Parts) :: { { Box : Collision.Box, Data : BasePart } }

	for Index : number = 1, #Parts do
		local Part : BasePart = Parts[Index]
		local Box : Collision.Box = Collision.Box.FromPart(Part)
		Boxes[Index] = Box
		PartToBox[Part] = Box
		BoxToPart[Box] = Part
		Items[Index] = {
			Box = Box,
			Data = Part,
		}
	end

	local StartTime : number = os_clock()
	local PartHierarchy : Collision.BoundingVolumeHierarchy<BasePart> = Collision.BuildBoundingVolumeHierarchy(Items)
	local PartHierarchyMilliseconds : number = (os_clock() - StartTime) * 1000

	StartTime = os_clock()
	local BoxHierarchy : Collision.BoundingVolumeHierarchy<Collision.Box> =
		Collision.BuildBoundingVolumeHierarchyFromBoxes(Boxes)
	local BoxHierarchyMilliseconds : number = (os_clock() - StartTime) * 1000

	StartTime = os_clock()
	local Grid : Collision.SpatialHashGrid<BasePart> = Collision.SpatialHashGrid.New(8)
	for Index : number = 1, #Boxes do
		Grid:Insert(Boxes[Index], Parts[Index])
	end
	local GridMilliseconds : number = (os_clock() - StartTime) * 1000

	local Scene : SceneData = {
		Name = Name,
		Folder = Parts[1].Parent :: Folder,
		Parts = Parts,
		Boxes = Boxes,
		PartToBox = PartToBox,
		BoxToPart = BoxToPart,
		Grid = Grid,
		PartHierarchy = PartHierarchy,
		BoxHierarchy = BoxHierarchy,
	}

	local Stats : SceneBuildStats = {
		Name = Name,
		PartHierarchyMilliseconds = PartHierarchyMilliseconds,
		BoxHierarchyMilliseconds = BoxHierarchyMilliseconds,
		GridMilliseconds = GridMilliseconds,
		PartHierarchyNodes = PartHierarchy.NodeCount,
		BoxHierarchyNodes = BoxHierarchy.NodeCount,
		GridCellCount = Grid:GetCellCount(),
	}

	return Scene, Stats
end

local function IsPointInsideScenePart(Scene : SceneData, Point : Vector3) : boolean
	return #Collision.QueryBoundingVolumeHierarchyWithPoint(Scene.PartHierarchy, Point) > 0
end

local function GenerateRayQueries(
	Config : ResolvedBenchmarkConfig,
	Rng : Random,
	Scene : SceneData
) : { RayQuery }
	local Queries : { RayQuery } = table_create(Config.NumQueries) :: { RayQuery }

	for Index : number = 1, Config.NumQueries do
		local Origin : Vector3 = RandomPosition(Rng, Config.WorldHalf)
		local Attempts : number = 0
		while IsPointInsideScenePart(Scene, Origin) and Attempts < 32 do
			Origin = RandomPosition(Rng, Config.WorldHalf)
			Attempts += 1
		end

		if IsPointInsideScenePart(Scene, Origin) then
			Origin = Vector3_new(0, Config.WorldHalf * 1.5, 0)
		end

		local Direction : Vector3 = NormalizeDirectionOrFallback(
			Vector3_new(
				Rng:NextNumber(-0.5, 0.5),
				Rng:NextNumber(-0.5, 0.5),
				Rng:NextNumber(-0.5, 0.5)
			),
			Vector3_xAxis
		) * Config.RayLength

		Queries[Index] = {
			Origin = Origin,
			DirectionUnit = Direction / Config.RayLength,
			Displacement = Direction,
		}
	end

	return Queries
end

local function GenerateAxisAlignedBoxQueries(Config : ResolvedBenchmarkConfig, Rng : Random) : { BoxQuery }
	local Queries : { BoxQuery } = table_create(Config.NumQueries) :: { BoxQuery }
	local QuerySize : Vector3 = Vector3_new(
		Config.QueryHalfSize * 2,
		Config.QueryHalfSize * 2,
		Config.QueryHalfSize * 2
	)

	for Index : number = 1, Config.NumQueries do
		local Position : Vector3 = RandomPosition(Rng, Config.WorldHalf)
		local QueryCFrame : CFrame = CFrame.new(Position)

		Queries[Index] = {
			Box = Collision.Box.New(QueryCFrame, QuerySize),
			CFrame = QueryCFrame,
			Size = QuerySize,
		}
	end

	return Queries
end

local function GenerateRotatedBoxQueries(Config : ResolvedBenchmarkConfig, Rng : Random) : { BoxQuery }
	local Queries : { BoxQuery } = table_create(Config.NumQueries) :: { BoxQuery }
	local QuerySize : Vector3 = Vector3_new(
		Config.QueryHalfSize * 2,
		Config.QueryHalfSize * 2,
		Config.QueryHalfSize * 2
	)

	for Index : number = 1, Config.NumQueries do
		local Position : Vector3 = RandomPosition(Rng, Config.WorldHalf)
		local QueryCFrame : CFrame = CFrame.new(Position) * CFrame.Angles(
			Rng:NextNumber(0, pi * 0.5),
			Rng:NextNumber(0, pi * 0.5),
			Rng:NextNumber(0, pi * 0.5)
		)

		Queries[Index] = {
			Box = Collision.Box.New(QueryCFrame, QuerySize),
			CFrame = QueryCFrame,
			Size = QuerySize,
		}
	end

	return Queries
end

local function GenerateSphereQueries(Config : ResolvedBenchmarkConfig, Rng : Random) : { SphereQuery }
	local Queries : { SphereQuery } = table_create(Config.NumQueries) :: { SphereQuery }

	for Index : number = 1, Config.NumQueries do
		Queries[Index] = {
			Center = RandomPosition(Rng, Config.WorldHalf),
			Radius = Config.SphereRadius,
		}
	end

	return Queries
end

local function IsSphereOverlappingScene(Scene : SceneData, Center : Vector3, Radius : number) : boolean
	for Index : number = 1, #Scene.Parts do
		if Collision.TestSphereAgainstBox(Center, Radius, Scene.PartToBox[Scene.Parts[Index]]) then
			return true
		end
	end

	return false
end

local function GenerateSphereCastQueries(
	Config : ResolvedBenchmarkConfig,
	Rng : Random,
	Scene : SceneData
) : { SphereCastQuery }
	local Queries : { SphereCastQuery } = table_create(Config.NumQueries) :: { SphereCastQuery }

	for Index : number = 1, Config.NumQueries do
		local Origin : Vector3 = RandomPosition(Rng, Config.WorldHalf)
		local Attempts : number = 0
		while IsSphereOverlappingScene(Scene, Origin, Config.CastRadius) and Attempts < 32 do
			Origin = RandomPosition(Rng, Config.WorldHalf)
			Attempts += 1
		end

		if IsSphereOverlappingScene(Scene, Origin, Config.CastRadius) then
			Origin = Vector3_new(0, Config.WorldHalf * 2 + Config.CastRadius * 4, 0)
		end

		local Displacement : Vector3 = NormalizeDirectionOrFallback(
			Vector3_new(
				Rng:NextNumber(-0.5, 0.5),
				Rng:NextNumber(-0.5, 0.5),
				Rng:NextNumber(-0.5, 0.5)
			),
			Vector3_xAxis
		) * Config.RayLength

		Queries[Index] = {
			Origin = Origin,
			Radius = Config.CastRadius,
			Displacement = Displacement,
			Shape = Collision.Shape.Sphere(CFrame.new(Origin), Config.CastRadius),
		}
	end

	return Queries
end

local function MeasureAverage(
	Iterations : number,
	WarmupIterations : number,
	Callback : () -> number
) : TimingStats
	for _ = 1, WarmupIterations do
		Callback()
	end

	local TotalSeconds : number = 0
	local TotalHits : number = 0

	for _ = 1, Iterations do
		local StartTime : number = os_clock()
		TotalHits += Callback()
		TotalSeconds += os_clock() - StartTime
	end

	return {
		Iterations = Iterations,
		AverageSeconds = TotalSeconds / Iterations,
		AverageHits = TotalHits / Iterations,
	}
end

local function MeasureLoop(
	Iterations : number,
	WarmupIterations : number,
	Callback : () -> number
) : SupplementalRound
	for _ = 1, WarmupIterations do
		Callback()
	end

	local TotalSeconds : number = 0
	local TotalMetric : number = 0

	for _ = 1, Iterations do
		local StartTime : number = os_clock()
		TotalMetric += Callback()
		TotalSeconds += os_clock() - StartTime
	end

	return {
		Name = "",
		Iterations = Iterations,
		AverageSeconds = TotalSeconds / Iterations,
		AverageMetric = TotalMetric / Iterations,
	}
end

local function BuildComparisonRound(
	Name : string,
	Equivalent : boolean,
	Note : string?,
	RobloxTiming : TimingStats,
	ShuntTiming : TimingStats
) : ComparisonRound
	local Speedup : number = if ShuntTiming.AverageSeconds > 0
		then RobloxTiming.AverageSeconds / ShuntTiming.AverageSeconds
		else huge

	return {
		Name = Name,
		Equivalent = Equivalent,
		Note = Note,
		Roblox = RobloxTiming,
		Shunt = ShuntTiming,
		Speedup = Speedup,
	}
end

local function AABBOverlap(BoxA : Collision.Box, BoxB : Collision.Box) : boolean
	local AMin : Vector3 = BoxA.AABBMin
	local AMax : Vector3 = BoxA.AABBMax
	local BMin : Vector3 = BoxB.AABBMin
	local BMax : Vector3 = BoxB.AABBMax

	return AMin.X <= BMax.X and AMax.X >= BMin.X
		and AMin.Y <= BMax.Y and AMax.Y >= BMin.Y
		and AMin.Z <= BMax.Z and AMax.Z >= BMin.Z
end

local function SphereIntersectsAABB(Center : Vector3, Radius : number, Box : Collision.Box) : boolean
	local Minimum : Vector3 = Box.AABBMin
	local Maximum : Vector3 = Box.AABBMax

	local ClosestX : number = clamp(Center.X, Minimum.X, Maximum.X)
	local ClosestY : number = clamp(Center.Y, Minimum.Y, Maximum.Y)
	local ClosestZ : number = clamp(Center.Z, Minimum.Z, Maximum.Z)

	local DX : number = Center.X - ClosestX
	local DY : number = Center.Y - ClosestY
	local DZ : number = Center.Z - ClosestZ

	return DX * DX + DY * DY + DZ * DZ <= Radius * Radius
end

local function CollectSet(Items : { any }) : { [any] : boolean }
	local Result : { [any] : boolean } = {}
	for Index : number = 1, #Items do
		Result[Items[Index]] = true
	end
	return Result
end

local function CountSet(Set : { [any] : boolean }) : number
	local Count : number = 0
	for _ : any in Set do
		Count += 1
	end
	return Count
end

local function SetsEqual(Expected : { [any] : boolean }, Actual : { [any] : boolean }) : boolean
	for Item : any in Expected do
		if Actual[Item] ~= true then
			return false
		end
	end

	for Item : any in Actual do
		if Expected[Item] ~= true then
			return false
		end
	end

	return true
end

local function BruteForceBroadPartSet(Scene : SceneData, QueryBox : Collision.Box) : { [BasePart] : boolean }
	local Result : { [BasePart] : boolean } = {}
	for Index : number = 1, #Scene.Parts do
		local Part : BasePart = Scene.Parts[Index]
		if AABBOverlap(QueryBox, Scene.PartToBox[Part]) then
			Result[Part] = true
		end
	end
	return Result
end

local function BruteForceSpherePartSet(Scene : SceneData, Query : SphereQuery) : { [BasePart] : boolean }
	local Result : { [BasePart] : boolean } = {}
	for Index : number = 1, #Scene.Parts do
		local Part : BasePart = Scene.Parts[Index]
		if SphereIntersectsAABB(Query.Center, Query.Radius, Scene.PartToBox[Part]) then
			Result[Part] = true
		end
	end
	return Result
end

local function BruteForceExactPartSet(Scene : SceneData, QueryBox : Collision.Box) : { [BasePart] : boolean }
	local Result : { [BasePart] : boolean } = {}
	for Index : number = 1, #Scene.Parts do
		local Part : BasePart = Scene.Parts[Index]
		if Collision.TestBoxAgainstBox(QueryBox, Scene.PartToBox[Part]) then
			Result[Part] = true
		end
	end
	return Result
end

local function BruteForceExactBoxSet(Scene : SceneData, QueryBox : Collision.Box) : { [Collision.Box] : boolean }
	local Result : { [Collision.Box] : boolean } = {}
	for Index : number = 1, #Scene.Boxes do
		local Box : Collision.Box = Scene.Boxes[Index]
		if Collision.TestBoxAgainstBox(QueryBox, Box) then
			Result[Box] = true
		end
	end
	return Result
end

local function BruteForceRaycast(
	Scene : SceneData,
	Origin : Vector3,
	DirectionUnit : Vector3,
	MaximumDistance : number
) : BasePart?
	local BestPart : BasePart? = nil
	local BestDistance : number = MaximumDistance

	for Index : number = 1, #Scene.Parts do
		local Part : BasePart = Scene.Parts[Index]
		local Distance : number? = Collision.RaycastAgainstBox(Origin, DirectionUnit, Scene.PartToBox[Part])
		if Distance ~= nil and Distance <= BestDistance then
			BestDistance = Distance
			BestPart = Part
		end
	end

	return BestPart
end

local function BenchmarkRaycast(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { RayQuery }
) : ComparisonRound
	local RobloxParams : RaycastParams = RaycastParams.new()
	RobloxParams.FilterType = Enum.RaycastFilterType.Include
	RobloxParams.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : RayQuery = Queries[Index]
				if Workspace:Raycast(Query.Origin, Query.Displacement, RobloxParams) ~= nil then
					Hits += 1
				end
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : RayQuery = Queries[Index]
				if Collision.RaycastAgainstBoundingVolumeHierarchy(
					Scene.PartHierarchy,
					Query.Origin,
					Query.DirectionUnit,
					Config.RayLength
				) ~= nil then
					Hits += 1
				end
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Raycast first-hit (axis scene)",
		true,
		"Roblox uses displacement rays; Shunt uses unit direction plus max distance. Origins stay outside parts.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkBoxBroadGrid(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { BoxQuery }
) : ComparisonRound
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : BoxQuery = Queries[Index]
				Hits += #Workspace:GetPartBoundsInBox(Query.CFrame, Query.Size, OverlapParamsValue)
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				Hits += #Scene.Grid:Query(Queries[Index].Box)
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Box overlap broad-phase via grid (axis scene)",
		true,
		"Both paths are broad-phase style bounding-box overlap queries on axis-aligned parts.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkBoxBroadBvh(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { BoxQuery }
) : ComparisonRound
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : BoxQuery = Queries[Index]
				Hits += #Workspace:GetPartBoundsInBox(Query.CFrame, Query.Size, OverlapParamsValue)
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				Hits += #Collision.QueryBoundingVolumeHierarchyBroadPhase(Scene.PartHierarchy, Queries[Index].Box)
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Box overlap broad-phase via BVH (axis scene)",
		true,
		"Both paths are broad-phase style bounding-box overlap queries on axis-aligned parts.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkSphereBroadBvh(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { SphereQuery }
) : ComparisonRound
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : SphereQuery = Queries[Index]
				Hits += #Workspace:GetPartBoundsInRadius(Query.Center, Query.Radius, OverlapParamsValue)
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : SphereQuery = Queries[Index]
				Hits += #Collision.QueryBoundingVolumeHierarchyWithSphere(Scene.PartHierarchy, Query.Center, Query.Radius)
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Sphere overlap broad-phase via BVH (axis scene)",
		true,
		"Both paths test sphere queries against stored part bounds.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkSphereCastBvh(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { SphereCastQuery }
) : ComparisonRound
	local RobloxParams : RaycastParams = RaycastParams.new()
	RobloxParams.FilterType = Enum.RaycastFilterType.Include
	RobloxParams.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : SphereCastQuery = Queries[Index]
				if Workspace:Spherecast(Query.Origin, Query.Radius, Query.Displacement, RobloxParams) ~= nil then
					Hits += 1
				end
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : SphereCastQuery = Queries[Index]
				if Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(
					Scene.BoxHierarchy,
					Query.Shape,
					Query.Displacement
				) ~= nil then
					Hits += 1
				end
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Sphere cast first-hit via BVH (axis scene)",
		true,
		"Both paths sweep the same sphere against axis-aligned box geometry and return the first hit.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkExactGrid(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { BoxQuery }
) : ComparisonRound
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : BoxQuery = Queries[Index]
				Hits += #Workspace:GetPartBoundsInBox(Query.CFrame, Query.Size, OverlapParamsValue)
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				Hits += #Scene.Grid:QueryExact(Queries[Index].Box)
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Exact OBB overlap via grid (rotated scene)",
		false,
		"Shunt runs exact OBB-vs-OBB SAT. Roblox GetPartBoundsInBox remains a bounding-box query baseline.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkExactBvh(
	Config : ResolvedBenchmarkConfig,
	Scene : SceneData,
	Queries : { BoxQuery }
) : ComparisonRound
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local RobloxTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				local Query : BoxQuery = Queries[Index]
				Hits += #Workspace:GetPartBoundsInBox(Query.CFrame, Query.Size, OverlapParamsValue)
			end
			return Hits
		end
	)

	local ShuntTiming : TimingStats = MeasureAverage(
		Config.ComparisonIterations,
		Config.WarmupIterations,
		function() : number
			local Hits : number = 0
			for Index : number = 1, #Queries do
				Hits += #Collision.QueryBoundingVolumeHierarchyExactBoxBox(Scene.BoxHierarchy, Queries[Index].Box)
			end
			return Hits
		end
	)

	return BuildComparisonRound(
		"Exact OBB overlap via BVH (rotated scene)",
		false,
		"Shunt uses BVH broad-phase plus exact OBB-vs-OBB testing. Roblox is a bounding-box query baseline.",
		RobloxTiming,
		ShuntTiming
	)
end

local function BenchmarkSweepAndPrune(Config : ResolvedBenchmarkConfig) : SupplementalRound
	local BroadPhase : Collision.SweepAndPrune<number> = Collision.SweepAndPrune.New()
	local Boxes : { Collision.Box } = table_create(64) :: { Collision.Box }

	for Index : number = 1, 64 do
		local Box : Collision.Box = Collision.Box.New(
			CFrame.new(Index * 3, 0, 0),
			Vector3_new(4, 4, 4)
		)
		Boxes[Index] = Box
		BroadPhase:Insert(Box, Index)
	end

	local MovingBox : Collision.Box = Boxes[32]
	local Toggle : boolean = false

	local Round : SupplementalRound = MeasureLoop(
		Config.SweepIterations,
		Config.WarmupIterations,
		function() : number
			Toggle = not Toggle
			MovingBox:UpdateCoordinateFrame(if Toggle then CFrame.new(95, 0, 0) else CFrame.new(70, 0, 0))
			BroadPhase:Update(32, MovingBox)
			return BroadPhase:GetPairCount()
		end
	)

	Round.Name = "SweepAndPrune update + pairs"
	Round.Note = "No direct Roblox equivalent."
	return Round
end

local function BenchmarkShapeResultFallback(Config : ResolvedBenchmarkConfig) : SupplementalRound
	local ShapeBox = Collision.Shape.Box(CFrame.new(0, 0, 0), Vector3_new(4, 4, 4))
	local ShapeCylinder = Collision.Shape.Cylinder(
		CFrame.new(2.2, 0, 0) * CFrame.Angles(0, 0, math.rad(25)),
		5,
		1.25
	)

	local Round : SupplementalRound = MeasureLoop(
		Config.ConvexIterations,
		Config.WarmupIterations,
		function() : number
			local Result = Collision.TestShapeAgainstShapeResult(ShapeBox, ShapeCylinder)
			return if Result.Hit then 1 else 0
		end
	)

	Round.Name = "Shape result convex fallback"
	Round.Note = "No direct Roblox equivalent."
	return Round
end

local function BenchmarkConvexDistance(Config : ResolvedBenchmarkConfig) : SupplementalRound
	local ShapeBox = Collision.Shape.Box(CFrame.new(0, 0, 0), Vector3_new(4, 4, 4))
	local ShapeCylinder = Collision.Shape.Cylinder(
		CFrame.new(8, 0, 0) * CFrame.Angles(0, 0, math.rad(20)),
		5,
		1.25
	)

	local Round : SupplementalRound = MeasureLoop(
		Config.ConvexIterations,
		Config.WarmupIterations,
		function() : number
			local Hit : boolean, Distance : number = Collision.ConvexSolver.DistancePrimitives(
				"Box",
				ShapeBox,
				"Cylinder",
				ShapeCylinder
			)
			return if Hit then 0 else Distance
		end
	)

	Round.Name = "Convex distance query"
	Round.Note = "No direct Roblox equivalent."
	return Round
end

local function BenchmarkCylinderCylinderResult(Config : ResolvedBenchmarkConfig) : SupplementalRound
	local CylinderA : Collision.Cylinder = Collision.Cylinder.New(CFrame.new(0, 0, 0), 5, 1.25)
	local CylinderB : Collision.Cylinder = Collision.Cylinder.New(
		CFrame.new(2.25, 0, 0) * CFrame.Angles(0, 0, math.rad(20)),
		5,
		1.25
	)

	local Round : SupplementalRound = MeasureLoop(
		Config.ConvexIterations,
		Config.WarmupIterations,
		function() : number
			local Result = Collision.TestCylinderAgainstCylinderResult(CylinderA, CylinderB)
			return if Result.Hit then 1 else 0
		end
	)

	Round.Name = "Cylinder-cylinder result"
	Round.Note = "No direct Roblox equivalent."
	return Round
end

local function BenchmarkCapsuleCast(Config : ResolvedBenchmarkConfig, Scene : SceneData) : SupplementalRound
	local QueryCount : number = math.min(64, #Scene.Boxes)
	local Queries : { { Shape : Collision.Capsule, Delta : Vector3 } } =
		table_create(QueryCount) :: { { Shape : Collision.Capsule, Delta : Vector3 } }

	for Index : number = 1, QueryCount do
		local Box : Collision.Box = Scene.Boxes[Index]
		local Origin : Vector3 = Box.Position + Vector3_new(-Config.RayLength * 0.5, 0, 0)
		Queries[Index] = {
			Shape = Collision.Shape.Capsule(CFrame.new(Origin), 4, 1),
			Delta = Vector3_new(Config.RayLength, 0, 0),
		}
	end

	local NextQuery : number = 0
	local Round : SupplementalRound = MeasureLoop(
		Config.ConvexIterations,
		Config.WarmupIterations,
		function() : number
			NextQuery = (NextQuery % QueryCount) + 1
			local Query = Queries[NextQuery]
			local Hit = Collision.CapsuleCastAgainstBoundingVolumeHierarchyBoxes(
				Scene.BoxHierarchy,
				Query.Shape,
				Query.Delta
			)
			return if Hit == nil then 0 else 1
		end
	)

	Round.Name = "Capsule cast via BVH"
	Round.Note = "No direct Roblox equivalent."
	return Round
end

local function CompareShapeCastScalar(A : number, B : number, Epsilon : number) : number
	if A < B - Epsilon then
		return -1
	end
	if A > B + Epsilon then
		return 1
	end
	return 0
end

local function CompareShapeCastVector(A : Vector3?, B : Vector3?, Epsilon : number) : number
	if A == nil or B == nil then
		if A == B then
			return 0
		end
		return if A ~= nil then -1 else 1
	end

	local XOrder : number = CompareShapeCastScalar(A.X, B.X, Epsilon)
	if XOrder ~= 0 then
		return XOrder
	end

	local YOrder : number = CompareShapeCastScalar(A.Y, B.Y, Epsilon)
	if YOrder ~= 0 then
		return YOrder
	end

	return CompareShapeCastScalar(A.Z, B.Z, Epsilon)
end

local function IsBetterShapeCastHit(Candidate : any, Best : any?) : boolean
	if Best == nil then
		return true
	end

	local TimeOrder : number = CompareShapeCastScalar(Candidate.Time, Best.Time, 1e-6)
	if TimeOrder ~= 0 then
		return TimeOrder < 0
	end

	if Candidate.StartedOverlapping ~= Best.StartedOverlapping then
		return Candidate.StartedOverlapping
	end

	local DistanceOrder : number = CompareShapeCastScalar(Candidate.Distance, Best.Distance, 1e-4)
	if DistanceOrder ~= 0 then
		return DistanceOrder < 0
	end

	local ContactBOrder : number = CompareShapeCastVector(Candidate.ContactB, Best.ContactB, 1e-4)
	if ContactBOrder ~= 0 then
		return ContactBOrder < 0
	end

	local ContactAOrder : number = CompareShapeCastVector(Candidate.ContactA, Best.ContactA, 1e-4)
	if ContactAOrder ~= 0 then
		return ContactAOrder < 0
	end

	local NormalOrder : number = CompareShapeCastVector(Candidate.Normal, Best.Normal, 1e-4)
	if NormalOrder ~= 0 then
		return NormalOrder < 0
	end

	return false
end

local function CheckAxisBroadPhase(
	Scene : SceneData,
	Queries : { BoxQuery }
) : CorrectnessCheck
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local Checked : number = math.min(20, #Queries)
	local Failures : number = 0
	local Samples : { string } = {}

	for Index : number = 1, Checked do
		local Query : BoxQuery = Queries[Index]
		local Expected : { [BasePart] : boolean } = BruteForceBroadPartSet(Scene, Query.Box)
		local RobloxResults : { BasePart } = Workspace:GetPartBoundsInBox(Query.CFrame, Query.Size, OverlapParamsValue)
		local GridResults : { BasePart } = Scene.Grid:Query(Query.Box)
		local BvhResults : { BasePart } = Collision.QueryBoundingVolumeHierarchyBroadPhase(Scene.PartHierarchy, Query.Box)

		local RobloxSet : { [any] : boolean } = CollectSet(RobloxResults)
		local GridSet : { [any] : boolean } = CollectSet(GridResults)
		local BvhSet : { [any] : boolean } = CollectSet(BvhResults)

		if not (SetsEqual(Expected, RobloxSet) and SetsEqual(Expected, GridSet) and SetsEqual(Expected, BvhSet)) then
			Failures += 1
			if #Samples < 3 then
				Samples[#Samples + 1] = string.format(
					"query %d: brute=%d roblox=%d grid=%d bvh=%d",
					Index,
					CountSet(Expected),
					#RobloxResults,
					#GridResults,
					#BvhResults
				)
			end
		end
	end

	return {
		Name = "Axis broad-phase query agreement",
		Passed = Failures == 0,
		Checked = Checked,
		Failures = Failures,
		Samples = Samples,
	}
end

local function CheckSphereBroadPhase(
	Scene : SceneData,
	Queries : { SphereQuery }
) : CorrectnessCheck
	local OverlapParamsValue : OverlapParams = OverlapParams.new()
	OverlapParamsValue.FilterType = Enum.RaycastFilterType.Include
	OverlapParamsValue.FilterDescendantsInstances = { Scene.Folder }

	local Checked : number = math.min(20, #Queries)
	local Failures : number = 0
	local Samples : { string } = {}

	for Index : number = 1, Checked do
		local Query : SphereQuery = Queries[Index]
		local Expected : { [BasePart] : boolean } = BruteForceSpherePartSet(Scene, Query)
		local RobloxResults : { BasePart } = Workspace:GetPartBoundsInRadius(Query.Center, Query.Radius, OverlapParamsValue)
		local BvhResults : { BasePart } = Collision.QueryBoundingVolumeHierarchyWithSphere(Scene.PartHierarchy, Query.Center, Query.Radius)

		local RobloxSet : { [any] : boolean } = CollectSet(RobloxResults)
		local BvhSet : { [any] : boolean } = CollectSet(BvhResults)

		if not (SetsEqual(Expected, RobloxSet) and SetsEqual(Expected, BvhSet)) then
			Failures += 1
			if #Samples < 3 then
				Samples[#Samples + 1] = string.format(
					"query %d: brute=%d roblox=%d bvh=%d radius=%.2f",
					Index,
					CountSet(Expected),
					#RobloxResults,
					#BvhResults,
					Query.Radius
				)
			end
		end
	end

	return {
		Name = "Sphere broad-phase query agreement",
		Passed = Failures == 0,
		Checked = Checked,
		Failures = Failures,
		Samples = Samples,
	}
end

local function BruteForceSphereCast(
	Scene : SceneData,
	SingleBoxHierarchies : { Collision.BoundingVolumeHierarchy<Collision.Box> },
	Query : SphereCastQuery
) : BasePart?
	local BestHit : any? = nil
	local BestPart : BasePart? = nil

	for Index : number = 1, #Scene.Boxes do
		local CandidateHit = Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(
			SingleBoxHierarchies[Index],
			Query.Shape,
			Query.Displacement
		)
		if CandidateHit ~= nil and IsBetterShapeCastHit(CandidateHit, BestHit) then
			BestHit = CandidateHit
			BestPart = Scene.BoxToPart[Scene.Boxes[Index]]
		end
	end

	return BestPart
end

local function CheckSphereCastAgreement(
	Scene : SceneData,
	Queries : { SphereCastQuery }
) : CorrectnessCheck
	local RobloxParams : RaycastParams = RaycastParams.new()
	RobloxParams.FilterType = Enum.RaycastFilterType.Include
	RobloxParams.FilterDescendantsInstances = { Scene.Folder }
	local SingleBoxHierarchies : { Collision.BoundingVolumeHierarchy<Collision.Box> } =
		table_create(#Scene.Boxes) :: { Collision.BoundingVolumeHierarchy<Collision.Box> }

	for Index : number = 1, #Scene.Boxes do
		SingleBoxHierarchies[Index] = Collision.BuildBoundingVolumeHierarchyFromBoxes({ Scene.Boxes[Index] })
	end

	local Checked : number = math.min(20, #Queries)
	local Failures : number = 0
	local Samples : { string } = {}

	for Index : number = 1, Checked do
		local Query : SphereCastQuery = Queries[Index]
		local Expected : BasePart? = BruteForceSphereCast(Scene, SingleBoxHierarchies, Query)
		local RobloxResult : RaycastResult? = Workspace:Spherecast(
			Query.Origin,
			Query.Radius,
			Query.Displacement,
			RobloxParams
		)
		local ShuntResult = Collision.SphereCastAgainstBoundingVolumeHierarchyBoxes(
			Scene.BoxHierarchy,
			Query.Shape,
			Query.Displacement
		)

		local RobloxPart : BasePart? = if RobloxResult == nil then nil else RobloxResult.Instance :: BasePart
		local ShuntPart : BasePart? = if ShuntResult == nil then nil else Scene.BoxToPart[ShuntResult.Data]

		if RobloxPart ~= Expected or ShuntPart ~= Expected then
			Failures += 1
			if #Samples < 3 then
				Samples[#Samples + 1] = string.format(
					"query %d: expected=%s roblox=%s shunt=%s radius=%.2f",
					Index,
					if Expected == nil then "nil" else Expected.Name,
					if RobloxPart == nil then "nil" else RobloxPart.Name,
					if ShuntPart == nil then "nil" else ShuntPart.Name,
					Query.Radius
				)
			end
		end
	end

	return {
		Name = "Sphere cast first-hit agreement",
		Passed = Failures == 0,
		Checked = Checked,
		Failures = Failures,
		Samples = Samples,
	}
end

local function CheckExactObb(
	Scene : SceneData,
	Queries : { BoxQuery }
) : CorrectnessCheck
	local Checked : number = math.min(20, #Queries)
	local Failures : number = 0
	local Samples : { string } = {}

	for Index : number = 1, Checked do
		local Query : BoxQuery = Queries[Index]
		local ExpectedParts : { [BasePart] : boolean } = BruteForceExactPartSet(Scene, Query.Box)
		local ExpectedBoxes : { [Collision.Box] : boolean } = BruteForceExactBoxSet(Scene, Query.Box)
		local GridResults : { BasePart } = Scene.Grid:QueryExact(Query.Box)
		local BvhResults : { Collision.Box } = Collision.QueryBoundingVolumeHierarchyExactBoxBox(Scene.BoxHierarchy, Query.Box)

		local GridSet : { [any] : boolean } = CollectSet(GridResults)
		local BvhSet : { [any] : boolean } = CollectSet(BvhResults)

		if not (SetsEqual(ExpectedParts, GridSet) and SetsEqual(ExpectedBoxes, BvhSet)) then
			Failures += 1
			if #Samples < 3 then
				Samples[#Samples + 1] = string.format(
					"query %d: bruteParts=%d bruteBoxes=%d grid=%d bvh=%d",
					Index,
					CountSet(ExpectedParts),
					CountSet(ExpectedBoxes),
					#GridResults,
					#BvhResults
				)
			end
		end
	end

	return {
		Name = "Exact OBB query agreement",
		Passed = Failures == 0,
		Checked = Checked,
		Failures = Failures,
		Samples = Samples,
	}
end

local function PrintBuildStats(Stats : SceneBuildStats)
	print(string.format("  %s:", Stats.Name))
	print(string.format(
		"    BVH build (part data): %.3f ms  (%d nodes)",
		Stats.PartHierarchyMilliseconds,
		Stats.PartHierarchyNodes
	))
	print(string.format(
		"    BVH build (box exact): %.3f ms  (%d nodes)",
		Stats.BoxHierarchyMilliseconds,
		Stats.BoxHierarchyNodes
	))
	print(string.format(
		"    Grid build:            %.3f ms  (%d cells)",
		Stats.GridMilliseconds,
		Stats.GridCellCount
	))
end

local function PrintComparisonRound(Index : number, Round : ComparisonRound, QueryCount : number)
	local RobloxPerQuery : number = Round.Roblox.AverageHits / QueryCount
	local ShuntPerQuery : number = Round.Shunt.AverageHits / QueryCount

	print("")
	print(string.format("Round %d: %s", Index, Round.Name))
	if Round.Note ~= nil then
		print(string.format("  Note: %s", Round.Note))
	end
	print(string.format(
		"  Roblox: %.4f ms  (%.1f hits/batch, %.3f/query)",
		Round.Roblox.AverageSeconds * 1000,
		Round.Roblox.AverageHits,
		RobloxPerQuery
	))
	print(string.format(
		"  Shunt:  %.4f ms  (%.1f hits/batch, %.3f/query)",
		Round.Shunt.AverageSeconds * 1000,
		Round.Shunt.AverageHits,
		ShuntPerQuery
	))
	print(string.format("  Speedup: %.2fx", Round.Speedup))
end

local function PrintSupplementalRound(Round : SupplementalRound)
	print(string.format(
		"  %s: %.3f us/op",
		Round.Name,
		Round.AverageSeconds * 1000000
	))
	if Round.Note ~= nil then
		print(string.format("    %s", Round.Note))
	end
end

local function PrintCorrectnessCheck(Check : CorrectnessCheck)
	if Check.Passed then
		print(string.format("  PASS - %s (%d/%d)", Check.Name, Check.Checked, Check.Checked))
	else
		print(string.format("  FAIL - %s (%d/%d)", Check.Name, Check.Checked - Check.Failures, Check.Checked))
		for Index : number = 1, #Check.Samples do
			print(string.format("    %s", Check.Samples[Index]))
		end
	end
end

local function CheckRaycastAgreement(
	Scene : SceneData,
	Queries : { RayQuery },
	MaximumDistance : number
) : CorrectnessCheck
	local RobloxParams : RaycastParams = RaycastParams.new()
	RobloxParams.FilterType = Enum.RaycastFilterType.Include
	RobloxParams.FilterDescendantsInstances = { Scene.Folder }

	local Checked : number = #Queries
	local Failures : number = 0
	local Samples : { string } = {}

	for Index : number = 1, Checked do
		local Query : RayQuery = Queries[Index]
		local Expected : BasePart? = BruteForceRaycast(Scene, Query.Origin, Query.DirectionUnit, MaximumDistance)
		local RobloxResult : RaycastResult? = Workspace:Raycast(Query.Origin, Query.Displacement, RobloxParams)
		local ShuntResult = Collision.RaycastAgainstBoundingVolumeHierarchy(
			Scene.PartHierarchy,
			Query.Origin,
			Query.DirectionUnit,
			MaximumDistance
		)

		local RobloxPart : BasePart? = if RobloxResult == nil then nil else RobloxResult.Instance :: BasePart
		local ShuntPart : BasePart? = if ShuntResult == nil then nil else ShuntResult.Data

		if RobloxPart ~= Expected or ShuntPart ~= Expected then
			Failures += 1
			if #Samples < 3 then
				Samples[#Samples + 1] = string.format(
					"query %d: expected=%s roblox=%s shunt=%s",
					Index,
					if Expected == nil then "nil" else Expected.Name,
					if RobloxPart == nil then "nil" else RobloxPart.Name,
					if ShuntPart == nil then "nil" else ShuntPart.Name
				)
			end
		end
	end

	return {
		Name = "Axis raycast first-hit agreement",
		Passed = Failures == 0,
		Checked = Checked,
		Failures = Failures,
		Samples = Samples,
	}
end

local function RunInternal(ConfigOverride : BenchmarkConfig?) : RobloxBenchmarkReport
	local Config : ResolvedBenchmarkConfig = ResolveConfig(ConfigOverride)

	print("========================================")
	print("  SHUNT_2026 vs ROBLOX - BENCHMARK")
	print("========================================")
	print(string.format(
		"  seed=%d | %d parts/scene | %d queries | %d iterations",
		Config.Seed,
		Config.NumParts,
		Config.NumQueries,
		Config.ComparisonIterations
	))

	local AxisParts, AxisFolder = CreateSceneParts(Config, Random.new(Config.Seed), "ShuntBenchAxis", false)
	local RotatedParts, RotatedFolder = CreateSceneParts(Config, Random.new(Config.Seed + 1), "ShuntBenchRotated", true)

	print("\nBuilding Shunt structures:")
	local AxisScene : SceneData
	local AxisBuild : SceneBuildStats
	AxisScene, AxisBuild = BuildSceneStructures("Axis scene", AxisParts)

	local RotatedScene : SceneData
	local RotatedBuild : SceneBuildStats
	RotatedScene, RotatedBuild = BuildSceneStructures("Rotated scene", RotatedParts)
	PrintBuildStats(AxisBuild)
	PrintBuildStats(RotatedBuild)

	local RayQueries : { RayQuery } = GenerateRayQueries(Config, Random.new(Config.Seed + 2), AxisScene)
	local AxisBoxQueries : { BoxQuery } = GenerateAxisAlignedBoxQueries(Config, Random.new(Config.Seed + 3))
	local ExactBoxQueries : { BoxQuery } = GenerateRotatedBoxQueries(Config, Random.new(Config.Seed + 4))
	local SphereQueries : { SphereQuery } = GenerateSphereQueries(Config, Random.new(Config.Seed + 5))
	local SphereCastQueries : { SphereCastQuery } = GenerateSphereCastQueries(Config, Random.new(Config.Seed + 6), AxisScene)

	local ComparisonRounds : { ComparisonRound } = {
		BenchmarkRaycast(Config, AxisScene, RayQueries),
		BenchmarkBoxBroadGrid(Config, AxisScene, AxisBoxQueries),
		BenchmarkBoxBroadBvh(Config, AxisScene, AxisBoxQueries),
		BenchmarkSphereBroadBvh(Config, AxisScene, SphereQueries),
		BenchmarkSphereCastBvh(Config, AxisScene, SphereCastQueries),
		BenchmarkExactGrid(Config, RotatedScene, ExactBoxQueries),
		BenchmarkExactBvh(Config, RotatedScene, ExactBoxQueries),
	}

	local SupplementalRounds : { SupplementalRound } = {
		BenchmarkSweepAndPrune(Config),
		BenchmarkCapsuleCast(Config, AxisScene),
		BenchmarkShapeResultFallback(Config),
		BenchmarkConvexDistance(Config),
		BenchmarkCylinderCylinderResult(Config),
	}

	local CorrectnessChecks : { CorrectnessCheck } = {
		CheckRaycastAgreement(AxisScene, RayQueries, Config.RayLength),
		CheckAxisBroadPhase(AxisScene, AxisBoxQueries),
		CheckSphereBroadPhase(AxisScene, SphereQueries),
		CheckSphereCastAgreement(AxisScene, SphereCastQueries),
		CheckExactObb(RotatedScene, ExactBoxQueries),
	}

	for Index : number = 1, #ComparisonRounds do
		PrintComparisonRound(Index, ComparisonRounds[Index], Config.NumQueries)
	end

	print("\nShunt-only appendix:")
	for Index : number = 1, #SupplementalRounds do
		PrintSupplementalRound(SupplementalRounds[Index])
	end

	print("\nCorrectness cross-checks:")
	for Index : number = 1, #CorrectnessChecks do
		PrintCorrectnessCheck(CorrectnessChecks[Index])
	end

	print("\n========================================")
	print("  SUMMARY")
	print("========================================")
	for Index : number = 1, #ComparisonRounds do
		local Round : ComparisonRound = ComparisonRounds[Index]
		local Tag : string = if Round.Equivalent then "equivalent" else "not-equivalent"
		print(string.format(
			"  %s | Roblox %.4f ms | Shunt %.4f ms | %.2fx | %s",
			Round.Name,
			Round.Roblox.AverageSeconds * 1000,
			Round.Shunt.AverageSeconds * 1000,
			Round.Speedup,
			Tag
		))
	end
	print("========================================")

	if not Config.KeepFolders then
		AxisFolder:Destroy()
		RotatedFolder:Destroy()
	else
		print(string.format("Keeping benchmark folders: %s, %s", AxisFolder:GetFullName(), RotatedFolder:GetFullName()))
	end

	return {
		Config = Config,
		AxisBuild = AxisBuild,
		RotatedBuild = RotatedBuild,
		ComparisonRounds = ComparisonRounds,
		SupplementalRounds = SupplementalRounds,
		CorrectnessChecks = CorrectnessChecks,
	}
end

function RobloxBenchmark.Run(Config : BenchmarkConfig?) : RobloxBenchmarkReport
	local Success : boolean, Result = pcall(function()
		return RunInternal(Config)
	end)

	if not Success then
		local AxisFolder : Instance? = Workspace:FindFirstChild("ShuntBenchAxis")
		if AxisFolder ~= nil then
			AxisFolder:Destroy()
		end

		local RotatedFolder : Instance? = Workspace:FindFirstChild("ShuntBenchRotated")
		if RotatedFolder ~= nil then
			RotatedFolder:Destroy()
		end

		error(Result, 0)
	end

	return Result :: RobloxBenchmarkReport
end

function RobloxBenchmark.RunAndPrint(Config : BenchmarkConfig?) : RobloxBenchmarkReport
	return RobloxBenchmark.Run(Config)
end

return RobloxBenchmark
