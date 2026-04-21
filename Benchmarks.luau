--!strict

local Collision = require(script.Parent)

export type BenchmarkResult = {
	Name : string,
	Iterations : number,
	Seconds : number,
	SecondsPerIteration : number,
}

export type BenchmarkReport = {
	Results : { BenchmarkResult },
}

local Benchmarks = {}

local function Measure(Name : string, Iterations : number, Callback : () -> ()) : BenchmarkResult
	local StartTime : number = os.clock()
	for _ = 1, Iterations do
		Callback()
	end
	local Elapsed : number = os.clock() - StartTime

	return {
		Name = Name,
		Iterations = Iterations,
		Seconds = Elapsed,
		SecondsPerIteration = Elapsed / Iterations,
	}
end

function Benchmarks.RunAll() : BenchmarkReport
	local Results : { BenchmarkResult } = {}

	local BoxA = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local BoxB = Collision.Box.New(CFrame.new(2, 0, 0), Vector3.new(4, 4, 4))
	local CapsuleA = Collision.Capsule.New(CFrame.new(0, 0, 0), 5, 1)
	local CapsuleB = Collision.Capsule.New(CFrame.new(1.5, 0, 0), 5, 1)
	local CylinderA = Collision.Cylinder.New(CFrame.new(0, 0, 0), 5, 1.25)
	local CylinderB = Collision.Cylinder.New(
		CFrame.new(2.25, 0, 0) * CFrame.Angles(0, 0, math.rad(20)),
		5,
		1.25
	)

	local Sweep = Collision.SweepAndPrune.New()
	Sweep:Insert(BoxA, "A")
	Sweep:Insert(BoxB, "B")

	local QueryBox = Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(8, 8, 8))
	local Grid = Collision.SpatialHashGrid.New(5)
	Grid:Insert(BoxA, "A")
	Grid:Insert(BoxB, "B")

	local BvhBoxes = {
		Collision.Box.New(CFrame.new(-4, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(4, 0, 0), Vector3.new(4, 4, 4)),
		Collision.Box.New(CFrame.new(8, 0, 0), Vector3.new(4, 4, 4)),
	}
	local Hierarchy = Collision.BuildBoundingVolumeHierarchyFromBoxes(BvhBoxes)
	local RayOrigin : Vector3 = Vector3.new(-20, 0, 0)
	local RayDirection : Vector3 = Vector3.new(1, 0, 0)

	local ShapeBox = Collision.Shape.Box(CFrame.new(0, 0, 0), Vector3.new(4, 4, 4))
	local ShapeCylinder = Collision.Shape.Cylinder(
		CFrame.new(2.2, 0, 0) * CFrame.Angles(0, 0, math.rad(25)),
		5,
		1.25
	)

	Results[#Results + 1] = Measure("BoxUpdateCoordinateFrame", 5000, function()
		BoxA:UpdateCoordinateFrame(CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(15), 0))
	end)

	Results[#Results + 1] = Measure("TestBoxAgainstBox", 10000, function()
		Collision.TestBoxAgainstBox(BoxA, BoxB)
	end)

	Results[#Results + 1] = Measure("TestCapsuleAgainstCapsule", 10000, function()
		Collision.TestCapsuleAgainstCapsule(CapsuleA, CapsuleB)
	end)

	Results[#Results + 1] = Measure("TestCylinderAgainstBox", 8000, function()
		Collision.TestCylinderAgainstBox(CylinderA, BoxB)
	end)

	Results[#Results + 1] = Measure("SweepAndPruneUpdateAndPairs", 4000, function()
		BoxB:UpdateCoordinateFrame(CFrame.new(2, 0, 0))
		Sweep:Update("B", BoxB)
		Sweep:GetPairs()
	end)

	Results[#Results + 1] = Measure("SpatialHashGridQueryExact", 4000, function()
		Grid:QueryExact(QueryBox)
	end)

	Results[#Results + 1] = Measure("BoundingVolumeHierarchyBroadPhase", 4000, function()
		Collision.QueryBoundingVolumeHierarchyBroadPhase(Hierarchy, QueryBox)
	end)

	Results[#Results + 1] = Measure("BoundingVolumeHierarchyRaycast", 4000, function()
		Collision.RaycastAgainstBoundingVolumeHierarchy(Hierarchy, RayOrigin, RayDirection, 100)
	end)

	Results[#Results + 1] = Measure("ShapeResultConvexFallback", 3000, function()
		Collision.TestShapeAgainstShapeResult(ShapeBox, ShapeCylinder)
	end)

	Results[#Results + 1] = Measure("CylinderCylinderBoolean", 3000, function()
		Collision.TestCylinderAgainstCylinder(CylinderA, CylinderB)
	end)

	Results[#Results + 1] = Measure("CylinderCylinderResult", 3000, function()
		Collision.TestCylinderAgainstCylinderResult(CylinderA, CylinderB)
	end)

	return {
		Results = Results,
	}
end

function Benchmarks.RunAndPrint() : BenchmarkReport
	local Report : BenchmarkReport = Benchmarks.RunAll()
	for Index : number = 1, #Report.Results do
		local Result : BenchmarkResult = Report.Results[Index]
		print(string.format(
			"%s: %.3f ms total, %.3f us/op (%d iterations)",
			Result.Name,
			Result.Seconds * 1000,
			Result.SecondsPerIteration * 1000000,
			Result.Iterations
		))
	end
	return Report
end

return Benchmarks
