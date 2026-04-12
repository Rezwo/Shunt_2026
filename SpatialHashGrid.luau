--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)
local SeparatingAxisTheorem = require(script.Parent.SeparatingAxisTheorem)

local table_insert : <T>(t: {T}, v: T) -> () = table.insert
local table_remove = table.remove
local table_clear : <T>(t: {T}) -> () = table.clear


-- Integer cell key packing. Each axis gets 14 bits of signed range after bias,
-- supporting cell coordinates from -(CellOffset) to +(CellOffset - 1).
-- With CellRange = 8192 and default CellSize = 4 this covers ±32768 studs per axis.
-- Increase CellOffset / CellRange for larger worlds (must satisfy CellRange^3 < 2^53).
local CellOffset : number = 4096
local CellRange : number = 8192
local CellRange2 : number = CellRange * CellRange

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

local function ComputeAxisAlignedBoundingBox(SourceBox : Box.Box) : (Vector3, Vector3)
	local Vertices : { Vector3 } = SourceBox.Vertices
	local FirstVertex : Vector3 = Vertices[1]

	local MinimumX : number = FirstVertex.X
	local MinimumY : number = FirstVertex.Y
	local MinimumZ : number = FirstVertex.Z
	local MaximumX : number = FirstVertex.X
	local MaximumY : number = FirstVertex.Y
	local MaximumZ : number = FirstVertex.Z

	local V2 : Vector3 = Vertices[2]
	local V3 : Vector3 = Vertices[3]
	local V4 : Vector3 = Vertices[4]
	local V5 : Vector3 = Vertices[5]
	local V6 : Vector3 = Vertices[6]
	local V7 : Vector3 = Vertices[7]
	local V8 : Vector3 = Vertices[8]

	if V2.X < MinimumX then MinimumX = V2.X end
	if V2.Y < MinimumY then MinimumY = V2.Y end
	if V2.Z < MinimumZ then MinimumZ = V2.Z end
	if V2.X > MaximumX then MaximumX = V2.X end
	if V2.Y > MaximumY then MaximumY = V2.Y end
	if V2.Z > MaximumZ then MaximumZ = V2.Z end

	if V3.X < MinimumX then MinimumX = V3.X end
	if V3.Y < MinimumY then MinimumY = V3.Y end
	if V3.Z < MinimumZ then MinimumZ = V3.Z end
	if V3.X > MaximumX then MaximumX = V3.X end
	if V3.Y > MaximumY then MaximumY = V3.Y end
	if V3.Z > MaximumZ then MaximumZ = V3.Z end

	if V4.X < MinimumX then MinimumX = V4.X end
	if V4.Y < MinimumY then MinimumY = V4.Y end
	if V4.Z < MinimumZ then MinimumZ = V4.Z end
	if V4.X > MaximumX then MaximumX = V4.X end
	if V4.Y > MaximumY then MaximumY = V4.Y end
	if V4.Z > MaximumZ then MaximumZ = V4.Z end

	if V5.X < MinimumX then MinimumX = V5.X end
	if V5.Y < MinimumY then MinimumY = V5.Y end
	if V5.Z < MinimumZ then MinimumZ = V5.Z end
	if V5.X > MaximumX then MaximumX = V5.X end
	if V5.Y > MaximumY then MaximumY = V5.Y end
	if V5.Z > MaximumZ then MaximumZ = V5.Z end

	if V6.X < MinimumX then MinimumX = V6.X end
	if V6.Y < MinimumY then MinimumY = V6.Y end
	if V6.Z < MinimumZ then MinimumZ = V6.Z end
	if V6.X > MaximumX then MaximumX = V6.X end
	if V6.Y > MaximumY then MaximumY = V6.Y end
	if V6.Z > MaximumZ then MaximumZ = V6.Z end

	if V7.X < MinimumX then MinimumX = V7.X end
	if V7.Y < MinimumY then MinimumY = V7.Y end
	if V7.Z < MinimumZ then MinimumZ = V7.Z end
	if V7.X > MaximumX then MaximumX = V7.X end
	if V7.Y > MaximumY then MaximumY = V7.Y end
	if V7.Z > MaximumZ then MaximumZ = V7.Z end

	if V8.X < MinimumX then MinimumX = V8.X end
	if V8.Y < MinimumY then MinimumY = V8.Y end
	if V8.Z < MinimumZ then MinimumZ = V8.Z end
	if V8.X > MaximumX then MaximumX = V8.X end
	if V8.Y > MaximumY then MaximumY = V8.Y end
	if V8.Z > MaximumZ then MaximumZ = V8.Z end

	return Vector3.new(MinimumX, MinimumY, MinimumZ), Vector3.new(MaximumX, MaximumY, MaximumZ)
end

local function GenerateCellKey(CellX : number, CellY : number, CellZ : number) : CellKey
	return (CellX + CellOffset) + (CellY + CellOffset) * CellRange + (CellZ + CellOffset) * CellRange2
end

function SpatialHashGrid.New<DataType>(CellSize : number) : SpatialHashGrid<DataType>
	local self = setmetatable({}, SpatialHashGrid) :: any
	self.CellSize = CellSize
	self.Cells = {}
	return self
end

function SpatialHashGrid:Insert<DataType>(SourceBox : Box.Box, Data : DataType)
	local CellSize : number = self.CellSize
	local Minimum : Vector3, Maximum : Vector3 = ComputeAxisAlignedBoundingBox(SourceBox)

	local MinimumCellX : number = Minimum.X // CellSize
	local MinimumCellY : number = Minimum.Y // CellSize
	local MinimumCellZ : number = Minimum.Z // CellSize
	local MaximumCellX : number = Maximum.X // CellSize
	local MaximumCellY : number = Maximum.Y // CellSize
	local MaximumCellZ : number = Maximum.Z // CellSize

	local Entry : CellEntry<DataType> = { Box = SourceBox, Data = Data }

	for CellX = MinimumCellX, MaximumCellX do
		for CellY = MinimumCellY, MaximumCellY do
			for CellZ = MinimumCellZ, MaximumCellZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell == nil then
					self.Cells[Key] = { Entry }
				else
					table_insert(Cell, Entry)
				end
			end
		end
	end
end

function SpatialHashGrid:Remove<DataType>(SourceBox : Box.Box, Data : DataType) : boolean
	local CellSize : number = self.CellSize
	local Minimum : Vector3, Maximum : Vector3 = ComputeAxisAlignedBoundingBox(SourceBox)

	local MinimumCellX : number = Minimum.X // CellSize
	local MinimumCellY : number = Minimum.Y // CellSize
	local MinimumCellZ : number = Minimum.Z // CellSize
	local MaximumCellX : number = Maximum.X // CellSize
	local MaximumCellY : number = Maximum.Y // CellSize
	local MaximumCellZ : number = Maximum.Z // CellSize

	local Removed : boolean = false

	for CellX = MinimumCellX, MaximumCellX do
		for CellY = MinimumCellY, MaximumCellY do
			for CellZ = MinimumCellZ, MaximumCellZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell ~= nil then
					for Index = #Cell, 1, -1 do
						if Cell[Index].Data == Data then
							table_remove(Cell, Index)
							Removed = true
						end
					end

					if #Cell == 0 then
						self.Cells[Key] = nil
					end
				end
			end
		end
	end

	return Removed
end

function SpatialHashGrid:Query<DataType>(QueryBox : Box.Box) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3, Maximum : Vector3 = ComputeAxisAlignedBoundingBox(QueryBox)

	local MinimumCellX : number = Minimum.X // CellSize
	local MinimumCellY : number = Minimum.Y // CellSize
	local MinimumCellZ : number = Minimum.Z // CellSize
	local MaximumCellX : number = Maximum.X // CellSize
	local MaximumCellY : number = Maximum.Y // CellSize
	local MaximumCellZ : number = Maximum.Z // CellSize

	local Results : { DataType } = {}
	local Seen : { [DataType] : boolean } = {}

	for CellX = MinimumCellX, MaximumCellX do
		for CellY = MinimumCellY, MaximumCellY do
			for CellZ = MinimumCellZ, MaximumCellZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell ~= nil then
					for _, Entry : CellEntry<DataType> in Cell do
						if not Seen[Entry.Data] then
							Seen[Entry.Data] = true
							table_insert(Results, Entry.Data)
						end
					end
				end
			end
		end
	end

	return Results
end

function SpatialHashGrid:QueryExact<DataType>(QueryBox : Box.Box) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3, Maximum : Vector3 = ComputeAxisAlignedBoundingBox(QueryBox)

	local MinimumCellX : number = Minimum.X // CellSize
	local MinimumCellY : number = Minimum.Y // CellSize
	local MinimumCellZ : number = Minimum.Z // CellSize
	local MaximumCellX : number = Maximum.X // CellSize
	local MaximumCellY : number = Maximum.Y // CellSize
	local MaximumCellZ : number = Maximum.Z // CellSize

	local Results : { DataType } = {}
	local Seen : { [DataType] : boolean } = {}

	for CellX = MinimumCellX, MaximumCellX do
		for CellY = MinimumCellY, MaximumCellY do
			for CellZ = MinimumCellZ, MaximumCellZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]

				if Cell ~= nil then
					for _, Entry : CellEntry<DataType> in Cell do
						local OtherBox : Box.Box = Entry.Box

						if not Seen[Entry.Data] then
							Seen[Entry.Data] = true

							local Offset : Vector3 = QueryBox.Position - OtherBox.Position
							local DistanceSquared : number = Offset.X * Offset.X + Offset.Y * Offset.Y + Offset.Z * Offset.Z
							local CombinedRadius : number = QueryBox.BoundingRadius + OtherBox.BoundingRadius
							if DistanceSquared <= CombinedRadius * CombinedRadius then
								if SeparatingAxisTheorem.Test(
									QueryBox.CoordinateFrame, QueryBox.Vertices, QueryBox.Axes,
									OtherBox.CoordinateFrame, OtherBox.Vertices, OtherBox.Axes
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

	return Results
end

function SpatialHashGrid:Clear<DataType>()
	table_clear(self.Cells)
end

function SpatialHashGrid:GetCellCount<DataType>() : number
	local Count : number = 0
	for _ in self.Cells do
		Count += 1
	end
	return Count
end

return SpatialHashGrid
