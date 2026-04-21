--!strict
--!optimize 2
--!native

local ConvexSolver = require(script.Parent.ConvexSolver)

export type SupportFunction = ConvexSolver.SupportFunction
export type PrimitiveKind = ConvexSolver.PrimitiveKind
export type SupportPoint = ConvexSolver.SupportPoint
export type IntersectionResult = ConvexSolver.IntersectionResult
export type ManifoldResult = ConvexSolver.ManifoldResult
export type GJKResult = ConvexSolver.GJKResult
export type EPAResult = ConvexSolver.EPAResult

-- Compatibility wrapper. `ConvexSolver` is the primary public module now.
return ConvexSolver
