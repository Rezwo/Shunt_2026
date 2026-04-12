--!strict
--!optimize 2
--!native

local ShapeModule = require(script.Parent.Shape)

export type Shape = ShapeModule.Shape
export type BoxShape = ShapeModule.BoxShape
export type CapsuleShape = ShapeModule.CapsuleShape
export type CylinderShape = ShapeModule.CylinderShape
export type SphereShape = ShapeModule.SphereShape

local TypeGuards = {}

-- Returns true if Value is a tagged Shape table with a recognised Kind.
-- Note: for checker-visible narrowing use `if shape.Kind == "Box" then` directly,
-- as Luau flow analysis does not propagate narrowing through foreign function calls.
function TypeGuards.IsShape(Value : unknown) : boolean
	if type(Value) ~= "table" then
		return false
	end
	local Kind = (Value :: any).Kind
	return Kind == "Box" or Kind == "Capsule" or Kind == "Cylinder" or Kind == "Sphere"
end

function TypeGuards.IsBox(S : ShapeModule.Shape) : boolean
	return S.Kind == "Box"
end

function TypeGuards.IsCapsule(S : ShapeModule.Shape) : boolean
	return S.Kind == "Capsule"
end

function TypeGuards.IsCylinder(S : ShapeModule.Shape) : boolean
	return S.Kind == "Cylinder"
end

function TypeGuards.IsSphere(S : ShapeModule.Shape) : boolean
	return S.Kind == "Sphere"
end

-- Assert-cast helpers: verify Kind at runtime then return a narrowed type.
-- Use these when you already expect a specific shape and want a guarded cast.
function TypeGuards.AsBox(S : ShapeModule.Shape) : ShapeModule.BoxShape
	assert(S.Kind == "Box", `Expected BoxShape, got {S.Kind}`)
	return S :: ShapeModule.BoxShape
end

function TypeGuards.AsCapsule(S : ShapeModule.Shape) : ShapeModule.CapsuleShape
	assert(S.Kind == "Capsule", `Expected CapsuleShape, got {S.Kind}`)
	return S :: ShapeModule.CapsuleShape
end

function TypeGuards.AsCylinder(S : ShapeModule.Shape) : ShapeModule.CylinderShape
	assert(S.Kind == "Cylinder", `Expected CylinderShape, got {S.Kind}`)
	return S :: ShapeModule.CylinderShape
end

function TypeGuards.AsSphere(S : ShapeModule.Shape) : ShapeModule.SphereShape
	assert(S.Kind == "Sphere", `Expected SphereShape, got {S.Kind}`)
	return S :: ShapeModule.SphereShape
end

return TypeGuards
