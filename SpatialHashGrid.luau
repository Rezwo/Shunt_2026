--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)
local SeparatingAxisTheorem = require(script.Parent.SeparatingAxisTheorem)

local table_create = table.create
local table_insert : <T>(t: {T}, v: T) -> () = table.insert
local table_remove = table.remove
local table_clear : <T>(t: {T}) -> () = table.clear
local vector_dot : (vector, vector) -> number = vector.dot

local SeenBuffer : { [any] : boolean } = {}
local VisitedBuffer : { any } = {}

local HASH_PRIME_X : number = 73856093
local HASH_PRIME_Y : number = 19349663
local HASH_PRIME_Z : number = 83492791
local HASH_MOD : number = 1000003

type CellKey = number

type CellEntry<DataType> = {
	Box : Box.Box,
	Data : DataType,
}

export type SpatialHashGridData<DataType> = {
	CellSize : number,
	Cells : { [CellKey] : { CellEntry<DataType> } },
}

export type SpatialHashGrid<DataType> = SpatialHashGridData<DataType> & {
	Insert : (self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> (),
	Remove : (self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> boolean,
	Query : (self : SpatialHashGrid<DataType>, QueryBox : Box.Box) -> { DataType },
	QueryExact : (self : SpatialHashGrid<DataType>, QueryBox : Box.Box) -> { DataType },
	Clear : (self : SpatialHashGrid<DataType>) -> (),
	GetCellCount : (self : SpatialHashGrid<DataType>) -> number,
}

type SpatialHashGridImplementation = {
	__index : SpatialHashGridImplementation,
	New : <DataType>(CellSize : number) -> SpatialHashGrid<DataType>,
	Insert : <DataType>(self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> (),
	Remove : <DataType>(self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> boolean,
	Query : <DataType>(self : SpatialHashGrid<DataType>, QueryBox : Box.Box) -> { DataType },
	QueryExact : <DataType>(self : SpatialHashGrid<DataType>, QueryBox : Box.Box) -> { DataType },
	Clear : <DataType>(self : SpatialHashGrid<DataType>) -> (),
	GetCellCount : <DataType>(self : SpatialHashGrid<DataType>) -> number,
}

local SpatialHashGrid : SpatialHashGridImplementation = {} :: SpatialHashGridImplementation
SpatialHashGrid.__index = SpatialHashGrid

local function GenerateCellKey(CellX : number, CellY : number, CellZ : number) : CellKey
	local HashX : number = CellX * HASH_PRIME_X
	local HashY : number = CellY * HASH_PRIME_Y
	local HashZ : number = CellZ * HASH_PRIME_Z
	local Combined : number = bit32.bxor(bit32.bxor(HashX, HashY), HashZ)
	return Combined % HASH_MOD
end

function SpatialHashGrid.New<DataType>(CellSize : number) : SpatialHashGrid<DataType>
	local self = setmetatable({}, SpatialHashGrid) :: any
	self.CellSize = CellSize
	self.Cells = {}
	self.CellCount = 0
	return self
end

function SpatialHashGrid:Insert<DataType>(SourceBox : Box.Box, Data : DataType)
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = SourceBox.AABBMin
	local Maximum : Vector3 = SourceBox.AABBMax

	local MinX : number = Minimum.X // CellSize
	local MinY : number = Minimum.Y // CellSize
	local MinZ : number = Minimum.Z // CellSize
	local MaxX : number = Maximum.X // CellSize
	local MaxY : number = Maximum.Y // CellSize
	local MaxZ : number = Maximum.Z // CellSize

	local Entry : CellEntry<DataType> = { Box = SourceBox, Data = Data }

	for CellX : number = MinX, MaxX do
		for CellY : number = MinY, MaxY do
			for CellZ : number = MinZ, MaxZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell == nil then
					self.Cells[Key] = { Entry }
					self.CellCount += 1
				else
					table_insert(Cell, Entry)
				end
			end
		end
	end
end

function SpatialHashGrid:Remove<DataType>(SourceBox : Box.Box, Data : DataType) : boolean
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = SourceBox.AABBMin
	local Maximum : Vector3 = SourceBox.AABBMax

	local MinX : number = Minimum.X // CellSize
	local MinY : number = Minimum.Y // CellSize
	local MinZ : number = Minimum.Z // CellSize
	local MaxX : number = Maximum.X // CellSize
	local MaxY : number = Maximum.Y // CellSize
	local MaxZ : number = Maximum.Z // CellSize

	local Removed : boolean = false

	for CellX : number = MinX, MaxX do
		for CellY : number = MinY, MaxY do
			for CellZ : number = MinZ, MaxZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell ~= nil then
					for Index : number = #Cell, 1, -1 do
						if Cell[Index].Data == Data then
							table_remove(Cell, Index)
							Removed = true
						end
					end

					if #Cell == 0 then
						self.Cells[Key] = nil
						self.CellCount -= 1
					end
				end
			end
		end
	end

	return Removed
end

function SpatialHashGrid:Query<DataType>(QueryBox : Box.Box) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = QueryBox.AABBMin
	local Maximum : Vector3 = QueryBox.AABBMax

	local MinCX : number = Minimum.X // CellSize
	local MinCY : number = Minimum.Y // CellSize
	local MinCZ : number = Minimum.Z // CellSize
	local MaxCX : number = Maximum.X // CellSize
	local MaxCY : number = Maximum.Y // CellSize
	local MaxCZ : number = Maximum.Z // CellSize

	local Results : { DataType } = table_create(32) :: { DataType }
	local Seen = SeenBuffer

	for CellX : number = MinCX, MaxCX do
		for CellY : number = MinCY, MaxCY do
			for CellZ : number = MinCZ, MaxCZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell ~= nil then
					for _, Entry in Cell do
						if not Seen[Entry.Data] then
							Seen[Entry.Data] = true
							table_insert(Results, Entry.Data)
						end
					end
				end
			end
		end
	end

	for _, Data in Results do
		Seen[Data] = nil
	end

	return Results
end

@native
function SpatialHashGrid:QueryExact<DataType>(QueryBox : Box.Box) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = QueryBox.AABBMin
	local Maximum : Vector3 = QueryBox.AABBMax

	local MinCX : number = Minimum.X // CellSize
	local MinCY : number = Minimum.Y // CellSize
	local MinCZ : number = Minimum.Z // CellSize
	local MaxCX : number = Maximum.X // CellSize
	local MaxCY : number = Maximum.Y // CellSize
	local MaxCZ : number = Maximum.Z // CellSize

	local Results : { DataType } = table_create(32) :: { DataType }
	local Visited = VisitedBuffer
	local VisitedCount : number = 0
	local Seen = SeenBuffer

	local QMinX : number = QueryBox.AABBMin.X
	local QMinY : number = QueryBox.AABBMin.Y
	local QMinZ : number = QueryBox.AABBMin.Z
	local QMaxX : number = QueryBox.AABBMax.X
	local QMaxY : number = QueryBox.AABBMax.Y
	local QMaxZ : number = QueryBox.AABBMax.Z
	local QBR : number = QueryBox.BoundingRadius
	local QPosVec : vector = QueryBox.PositionVec
	local QHalf : Vector3 = QueryBox.HalfSize
	local QXAxis : vector = QueryBox.XAxis
	local QYAxis : vector = QueryBox.YAxis
	local QZAxis : vector = QueryBox.ZAxis
	local QHx : number = QHalf.X
	local QHy : number = QHalf.Y
	local QHz : number = QHalf.Z

	for CellX : number = MinCX, MaxCX do
		for CellY : number = MinCY, MaxCY do
			for CellZ : number = MinCZ, MaxCZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell ~= nil then
					for _, Entry in Cell do
						local OtherBox = Entry.Box
						if not Seen[Entry.Data] then
							Seen[Entry.Data] = true
							VisitedCount += 1
							Visited[VisitedCount] = Entry.Data

							local OPosVec : vector = OtherBox.PositionVec
							local DiffX : number = QPosVec.x - OPosVec.x
							local DiffY : number = QPosVec.y - OPosVec.y
							local DiffZ : number = QPosVec.z - OPosVec.z
							local DistSq : number = DiffX*DiffX + DiffY*DiffY + DiffZ*DiffZ
							local CR : number = QBR + OtherBox.BoundingRadius

							if DistSq <= CR * CR then
								local OMin : Vector3 = OtherBox.AABBMin
								local OMax : Vector3 = OtherBox.AABBMax

								if QMaxX >= OMin.X and QMinX <= OMax.X
									and QMaxY >= OMin.Y and QMinY <= OMax.Y
									and QMaxZ >= OMin.Z and QMinZ <= OMax.Z
								then
									local OHalf : Vector3 = OtherBox.HalfSize
									if SeparatingAxisTheorem.TestBoxBoxFast(
										OtherBox.XAxis, OtherBox.YAxis, OtherBox.ZAxis,
										OHalf.X, OHalf.Y, OHalf.Z,
										QXAxis, QYAxis, QZAxis,
										QHx, QHy, QHz,
										DiffX, DiffY, DiffZ
										) then
										table_insert(Results, Entry.Data)
									end
								end
							end
						end
					end
				end
			end
		end
	end

	for I : number = 1, VisitedCount do
		Seen[Visited[I]] = nil
		Visited[I] = nil
	end

	return Results
end

function SpatialHashGrid:Clear<DataType>()
	table_clear(self.Cells)
	self.CellCount = 0
end

function SpatialHashGrid:GetCellCount<DataType>() : number
	return self.CellCount
end

return SpatialHashGrid
