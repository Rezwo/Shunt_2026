--!strict
--!optimize 2
--!native

local table_freeze = table.freeze

export type CollisionResult = {
	Hit : boolean,
	Depth : number?,
	-- Normal points from the first tested shape toward the second tested shape.
	Normal : Vector3?,
	ContactA : Vector3?,
	ContactB : Vector3?,
}

export type ShapeRaycastResult = {
	Hit : boolean,
	Distance : number?,
}

type CollisionResultImplementation = {
	Miss : () -> CollisionResult,
	FromHit : (Depth : number, Normal : Vector3?, ContactA : Vector3?, ContactB : Vector3?) -> CollisionResult,
}

local CollisionResult : CollisionResultImplementation = {} :: CollisionResultImplementation

local MISS : CollisionResult = table_freeze({
	Hit = false,
}) :: any

function CollisionResult.Miss() : CollisionResult
	return MISS
end

function CollisionResult.FromHit(
	Depth : number,
	Normal : Vector3?,
	ContactA : Vector3?,
	ContactB : Vector3?
) : CollisionResult
	return {
		Hit = true,
		Depth = Depth,
		Normal = Normal,
		ContactA = ContactA,
		ContactB = ContactB,
	}
end

return CollisionResult
