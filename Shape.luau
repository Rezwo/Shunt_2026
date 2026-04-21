--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)
local Capsule = require(script.Parent.Capsule)
local Cylinder = require(script.Parent.Cylinder)
local Sphere = require(script.Parent.Sphere)

export type ShapeKind = "Box" | "Capsule" | "Cylinder" | "Sphere"

export type BoxShape = Box.Box & {Kind : "Box"}
export type CapsuleShape = Capsule.Capsule & {Kind : "Capsule"}
export type CylinderShape = Cylinder.Cylinder & {Kind : "Cylinder"}
export type SphereShape = Sphere.Sphere & {Kind : "Sphere"}

export type Shape = BoxShape | CapsuleShape | CylinderShape | SphereShape

type TestFn = (Shape, Shape) -> boolean
type ResultFn = (Shape, Shape) -> any

local DispatchTable : {[string] : {[string] : TestFn}} = {}
local ResultDispatchTable : {[string] : {[string] : ResultFn}} = {}

local ShapeModule = {}

function ShapeModule.Box(CoordinateFrame : CFrame, Size : Vector3) : BoxShape
	local B = Box.New(CoordinateFrame, Size) :: any
	B.Kind = "Box"
	return B :: BoxShape
end

function ShapeModule.BoxFromPart(Part : BasePart) : BoxShape
	local B = Box.FromPart(Part) :: any
	B.Kind = "Box"
	return B :: BoxShape
end

function ShapeModule.Capsule(CoordinateFrame : CFrame, Height : number, Radius : number) : CapsuleShape
	local C = Capsule.New(CoordinateFrame, Height, Radius) :: any
	C.Kind = "Capsule"
	return C :: CapsuleShape
end

function ShapeModule.CapsuleFromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : CapsuleShape
	local C = Capsule.FromPoints(PointA, PointB, Radius) :: any
	C.Kind = "Capsule"
	return C :: CapsuleShape
end

function ShapeModule.CapsuleFromPart(Part : BasePart) : CapsuleShape
	local C = Capsule.FromPart(Part) :: any
	C.Kind = "Capsule"
	return C :: CapsuleShape
end

function ShapeModule.Cylinder(CoordinateFrame : CFrame, Height : number, Radius : number) : CylinderShape
	local C = Cylinder.New(CoordinateFrame, Height, Radius) :: any
	C.Kind = "Cylinder"
	return C :: CylinderShape
end

function ShapeModule.CylinderFromPoints(PointA : Vector3, PointB : Vector3, Radius : number) : CylinderShape
	local C = Cylinder.FromPoints(PointA, PointB, Radius) :: any
	C.Kind = "Cylinder"
	return C :: CylinderShape
end

function ShapeModule.CylinderFromPart(Part : BasePart) : CylinderShape
	local C = Cylinder.FromPart(Part) :: any
	C.Kind = "Cylinder"
	return C :: CylinderShape
end

function ShapeModule.Sphere(CoordinateFrame : CFrame, Radius : number) : SphereShape
	local S = Sphere.New(CoordinateFrame, Radius) :: any
	S.Kind = "Sphere"
	return S :: SphereShape
end

function ShapeModule.SphereFromPoint(Center : Vector3, Radius : number) : SphereShape
	local S = Sphere.FromPoint(Center, Radius) :: any
	S.Kind = "Sphere"
	return S :: SphereShape
end

function ShapeModule.SphereFromPart(Part : BasePart) : SphereShape
	local S = Sphere.FromPart(Part) :: any
	S.Kind = "Sphere"
	return S :: SphereShape
end

-- Called by init.luau after all collision functions are defined to avoid circular dependency
function ShapeModule.SetDispatch(Table : {[string] : {[string] : TestFn}})
	DispatchTable = Table
end

function ShapeModule.SetResultDispatch(Table : {[string] : {[string] : ResultFn}})
	ResultDispatchTable = Table
end

-- Dispatches to the correct collision test based on the Kind discriminant of each shape.
-- Luau narrows union members via `if shape.Kind == "Box"` checks in calling code.
function ShapeModule.TestShapeAgainstShape(A : Shape, B : Shape) : boolean
	local Row = DispatchTable[A.Kind]
	if Row == nil then
		return false
	end
	local Fn = Row[B.Kind]
	if Fn == nil then
		return false
	end
	return Fn(A, B)
end

function ShapeModule.TestShapeAgainstShapeResult(A : Shape, B : Shape)
	local Row = ResultDispatchTable[A.Kind]
	if Row == nil then
		return nil
	end

	local Fn = Row[B.Kind]
	if Fn == nil then
		return nil
	end

	return Fn(A, B)
end

return ShapeModule
