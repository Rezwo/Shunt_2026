--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)
local SeparatingAxisTheorem = require(script.Parent.SeparatingAxisTheorem)

local table_create = table.create
local table_clear : <T>(t: { T }) -> () = table.clear

type CellEntry<DataType> = {
	Box : Box.Box,
	Data : DataType,
}

type GridRecord<DataType> = {
	Entry : CellEntry<DataType>,
	MinX : number,
	MinY : number,
	MinZ : number,
	MaxX : number,
	MaxY : number,
	MaxZ : number,
}

local vector_dot : (vector, vector) -> number = vector.dot
local TestBoxBoxFast = SeparatingAxisTheorem.TestBoxBoxFast

type Cell<DataType> = { CellEntry<DataType> }
type CellLayer<DataType> = { [number] : Cell<DataType> }
type CellColumn<DataType> = { [number] : CellLayer<DataType> }
type CellMap<DataType> = { [number] : CellColumn<DataType> }

export type SpatialHashGridData<DataType> = {
	CellSize : number,
	Cells : CellMap<DataType>,
	CellCount : number,
	Records : { [any] : GridRecord<DataType> },
	SeenScratch : { [any] : boolean },
	VisitedScratch : { any },
}

export type SpatialHashGrid<DataType> = SpatialHashGridData<DataType> & {
	Insert : (self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> (),
	Remove : (self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> boolean,
	RemoveByData : (self : SpatialHashGrid<DataType>, Data : DataType) -> boolean,
	Update : (self : SpatialHashGrid<DataType>, Data : DataType, NewBox : Box.Box) -> (),
	QueryBroad : (self : SpatialHashGrid<DataType>, QueryBox : Box.Box, IgnoreData : DataType?) -> { DataType },
	Query : (self : SpatialHashGrid<DataType>, QueryBox : Box.Box, IgnoreData : DataType?) -> { DataType },
	QueryExact : (self : SpatialHashGrid<DataType>, QueryBox : Box.Box, IgnoreData : DataType?) -> { DataType },
	Clear : (self : SpatialHashGrid<DataType>) -> (),
	GetCellCount : (self : SpatialHashGrid<DataType>) -> number,
}

type SpatialHashGridImplementation = {
	__index : SpatialHashGridImplementation,
	New : <DataType>(CellSize : number) -> SpatialHashGrid<DataType>,
	Insert : <DataType>(self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> (),
	Remove : <DataType>(self : SpatialHashGrid<DataType>, SourceBox : Box.Box, Data : DataType) -> boolean,
	RemoveByData : <DataType>(self : SpatialHashGrid<DataType>, Data : DataType) -> boolean,
	Update : <DataType>(self : SpatialHashGrid<DataType>, Data : DataType, NewBox : Box.Box) -> (),
	QueryBroad : <DataType>(self : SpatialHashGrid<DataType>, QueryBox : Box.Box, IgnoreData : DataType?) -> { DataType },
	Query : <DataType>(self : SpatialHashGrid<DataType>, QueryBox : Box.Box, IgnoreData : DataType?) -> { DataType },
	QueryExact : <DataType>(self : SpatialHashGrid<DataType>, QueryBox : Box.Box, IgnoreData : DataType?) -> { DataType },
	Clear : <DataType>(self : SpatialHashGrid<DataType>) -> (),
	GetCellCount : <DataType>(self : SpatialHashGrid<DataType>) -> number,
}

local SpatialHashGrid : SpatialHashGridImplementation = {} :: SpatialHashGridImplementation
SpatialHashGrid.__index = SpatialHashGrid

local function ClearScratch<DataType>(self : SpatialHashGrid<DataType>, VisitedCount : number)
	local Seen = self.SeenScratch
	local Visited = self.VisitedScratch

	for Index : number = 1, VisitedCount do
		local Data = Visited[Index]
		Seen[Data] = nil
		Visited[Index] = nil
	end
end

local function GetCellRange(CellSize : number, Minimum : Vector3, Maximum : Vector3) : (number, number, number, number, number, number)
	local MinX : number = Minimum.X // CellSize
	local MinY : number = Minimum.Y // CellSize
	local MinZ : number = Minimum.Z // CellSize
	local MaxX : number = Maximum.X // CellSize
	local MaxY : number = Maximum.Y // CellSize
	local MaxZ : number = Maximum.Z // CellSize
	return MinX, MinY, MinZ, MaxX, MaxY, MaxZ
end

local function InsertRecordIntoCells<DataType>(self : SpatialHashGrid<DataType>, Record : GridRecord<DataType>)
	local Cells : CellMap<DataType> = self.Cells
	local Entry : CellEntry<DataType> = Record.Entry

	for CellX : number = Record.MinX, Record.MaxX do
		local Column : CellColumn<DataType>? = Cells[CellX]
		if Column == nil then
			Column = {}
			Cells[CellX] = Column
		end

		for CellY : number = Record.MinY, Record.MaxY do
			local Layer : CellLayer<DataType>? = Column[CellY]
			if Layer == nil then
				Layer = {}
				Column[CellY] = Layer
			end

			for CellZ : number = Record.MinZ, Record.MaxZ do
				local Cell : Cell<DataType>? = Layer[CellZ]
				if Cell == nil then
					Layer[CellZ] = { Entry }
					self.CellCount += 1
				else
					Cell[#Cell + 1] = Entry
				end
			end
		end
	end
end

local function RemoveRecordFromCells<DataType>(self : SpatialHashGrid<DataType>, Record : GridRecord<DataType>)
	local Cells : CellMap<DataType> = self.Cells
	local Entry : CellEntry<DataType> = Record.Entry

	for CellX : number = Record.MinX, Record.MaxX do
		local Column : CellColumn<DataType>? = Cells[CellX]
		if Column == nil then
			continue
		end

		for CellY : number = Record.MinY, Record.MaxY do
			local Layer : CellLayer<DataType>? = Column[CellY]
			if Layer == nil then
				continue
			end

			for CellZ : number = Record.MinZ, Record.MaxZ do
				local Cell : Cell<DataType>? = Layer[CellZ]

				if Cell ~= nil then
					local CellCount : number = #Cell
					local Index : number = CellCount
					while Index >= 1 do
						if Cell[Index] == Entry then
							Cell[Index] = Cell[CellCount]
							Cell[CellCount] = nil :: any
							CellCount -= 1
							if Index > CellCount then
								Index = CellCount
							end
						else
							Index -= 1
						end
					end

					if #Cell == 0 then
						Layer[CellZ] = nil
						self.CellCount -= 1
					end
				end
			end

			if next(Layer) == nil then
				Column[CellY] = nil
			end
		end

		if next(Column) == nil then
			Cells[CellX] = nil
		end
	end
end

function SpatialHashGrid.New<DataType>(CellSize : number) : SpatialHashGrid<DataType>
	local self = setmetatable({}, SpatialHashGrid) :: any
	self.CellSize = CellSize
	self.Cells = {}
	self.CellCount = 0
	self.Records = {}
	self.SeenScratch = {}
	self.VisitedScratch = table_create(64) :: { any }
	return self
end

function SpatialHashGrid:Insert<DataType>(SourceBox : Box.Box, Data : DataType)
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = SourceBox.AABBMin
	local Maximum : Vector3 = SourceBox.AABBMax
	local Existing : GridRecord<DataType>? = self.Records[Data]
	if Existing ~= nil then
		self:Update(Data, SourceBox)
		return
	end

	local MinX : number, MinY : number, MinZ : number, MaxX : number, MaxY : number, MaxZ : number =
		GetCellRange(CellSize, Minimum, Maximum)

	local Record : GridRecord<DataType> = {
		Entry = { Box = SourceBox, Data = Data },
		MinX = MinX,
		MinY = MinY,
		MinZ = MinZ,
		MaxX = MaxX,
		MaxY = MaxY,
		MaxZ = MaxZ,
	}

	self.Records[Data] = Record
	InsertRecordIntoCells(self, Record)
end

function SpatialHashGrid:Remove<DataType>(SourceBox : Box.Box, Data : DataType) : boolean
	if self.Records[Data] ~= nil then
		return self:RemoveByData(Data)
	end

	-- Legacy fallback: remove based on the provided box bounds. This is unsafe if the box
	-- was mutated since insertion, but we keep it for compatibility with caller-managed grids.
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = SourceBox.AABBMin
	local Maximum : Vector3 = SourceBox.AABBMax
	local Cells : CellMap<DataType> = self.Cells

	local MinX : number, MinY : number, MinZ : number, MaxX : number, MaxY : number, MaxZ : number =
		GetCellRange(CellSize, Minimum, Maximum)

	local Removed : boolean = false

	for CellX : number = MinX, MaxX do
		local Column : CellColumn<DataType>? = Cells[CellX]
		if Column == nil then
			continue
		end

		for CellY : number = MinY, MaxY do
			local Layer : CellLayer<DataType>? = Column[CellY]
			if Layer == nil then
				continue
			end

			for CellZ : number = MinZ, MaxZ do
				local Cell : Cell<DataType>? = Layer[CellZ]

				if Cell ~= nil then
					local CellCount : number = #Cell
					local Index : number = CellCount
					while Index >= 1 do
						if Cell[Index].Data == Data then
							Cell[Index] = Cell[CellCount]
							Cell[CellCount] = nil :: any
							CellCount -= 1
							Removed = true
							if Index > CellCount then
								Index = CellCount
							end
						else
							Index -= 1
						end
					end

					if #Cell == 0 then
						Layer[CellZ] = nil
						self.CellCount -= 1
					end
				end
			end

			if next(Layer) == nil then
				Column[CellY] = nil
			end
		end

		if next(Column) == nil then
			Cells[CellX] = nil
		end
	end

	return Removed
end

function SpatialHashGrid:RemoveByData<DataType>(Data : DataType) : boolean
	local Record : GridRecord<DataType>? = self.Records[Data]
	if Record == nil then
		return false
	end

	RemoveRecordFromCells(self, Record)
	self.Records[Data] = nil
	return true
end

function SpatialHashGrid:Update<DataType>(Data : DataType, NewBox : Box.Box)
	local Record : GridRecord<DataType>? = self.Records[Data]
	if Record == nil then
		self:Insert(NewBox, Data)
		return
	end

	Record.Entry.Box = NewBox

	local CellSize : number = self.CellSize
	local Minimum : Vector3 = NewBox.AABBMin
	local Maximum : Vector3 = NewBox.AABBMax
	local NewMinX : number, NewMinY : number, NewMinZ : number, NewMaxX : number, NewMaxY : number, NewMaxZ : number =
		GetCellRange(CellSize, Minimum, Maximum)

	if NewMinX == Record.MinX and NewMinY == Record.MinY and NewMinZ == Record.MinZ
		and NewMaxX == Record.MaxX and NewMaxY == Record.MaxY and NewMaxZ == Record.MaxZ
	then
		return
	end

	RemoveRecordFromCells(self, Record)
	Record.MinX = NewMinX
	Record.MinY = NewMinY
	Record.MinZ = NewMinZ
	Record.MaxX = NewMaxX
	Record.MaxY = NewMaxY
	Record.MaxZ = NewMaxZ
	InsertRecordIntoCells(self, Record)
end

@native
function SpatialHashGrid:QueryBroad<DataType>(QueryBox : Box.Box, IgnoreData : DataType?) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = QueryBox.AABBMin
	local Maximum : Vector3 = QueryBox.AABBMax
	local Cells : CellMap<DataType> = self.Cells

	local MinCX : number = Minimum.X // CellSize
	local MinCY : number = Minimum.Y // CellSize
	local MinCZ : number = Minimum.Z // CellSize
	local MaxCX : number = Maximum.X // CellSize
	local MaxCY : number = Maximum.Y // CellSize
	local MaxCZ : number = Maximum.Z // CellSize

	local Results : { DataType } = table_create(32) :: { DataType }
	local ResultCount : number = 0
	local Seen = self.SeenScratch
	local Visited = self.VisitedScratch
	local VisitedCount : number = 0

	for CellX : number = MinCX, MaxCX do
		local Column : CellColumn<DataType>? = Cells[CellX]
		if Column == nil then
			continue
		end

		for CellY : number = MinCY, MaxCY do
			local Layer : CellLayer<DataType>? = Column[CellY]
			if Layer == nil then
				continue
			end

			for CellZ : number = MinCZ, MaxCZ do
				local Cell : Cell<DataType>? = Layer[CellZ]

				if Cell ~= nil then
					for Index : number = 1, #Cell do
						local Entry : CellEntry<DataType> = Cell[Index]
						if Entry.Data ~= IgnoreData and not Seen[Entry.Data] then
							Seen[Entry.Data] = true
							VisitedCount += 1
							Visited[VisitedCount] = Entry.Data
							ResultCount += 1
							Results[ResultCount] = Entry.Data
						end
					end
				end
			end
		end
	end

	ClearScratch(self, VisitedCount)
	return Results
end

@native
function SpatialHashGrid:Query<DataType>(QueryBox : Box.Box, IgnoreData : DataType?) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = QueryBox.AABBMin
	local Maximum : Vector3 = QueryBox.AABBMax
	local Cells : CellMap<DataType> = self.Cells

	local MinCX : number = Minimum.X // CellSize
	local MinCY : number = Minimum.Y // CellSize
	local MinCZ : number = Minimum.Z // CellSize
	local MaxCX : number = Maximum.X // CellSize
	local MaxCY : number = Maximum.Y // CellSize
	local MaxCZ : number = Maximum.Z // CellSize

	local Results : { DataType } = table_create(32) :: { DataType }
	local ResultCount : number = 0
	local Seen = self.SeenScratch
	local Visited = self.VisitedScratch
	local VisitedCount : number = 0

	local QueryMinX : number = Minimum.X
	local QueryMinY : number = Minimum.Y
	local QueryMinZ : number = Minimum.Z
	local QueryMaxX : number = Maximum.X
	local QueryMaxY : number = Maximum.Y
	local QueryMaxZ : number = Maximum.Z

	for CellX : number = MinCX, MaxCX do
		local Column : CellColumn<DataType>? = Cells[CellX]
		if Column == nil then
			continue
		end

		for CellY : number = MinCY, MaxCY do
			local Layer : CellLayer<DataType>? = Column[CellY]
			if Layer == nil then
				continue
			end

			for CellZ : number = MinCZ, MaxCZ do
				local Cell : Cell<DataType>? = Layer[CellZ]
				if Cell ~= nil then
					for Index : number = 1, #Cell do
						local Entry : CellEntry<DataType> = Cell[Index]
						if Entry.Data ~= IgnoreData and not Seen[Entry.Data] then
							Seen[Entry.Data] = true
							VisitedCount += 1
							Visited[VisitedCount] = Entry.Data

							local OtherBox : Box.Box = Entry.Box
							local OtherMin : Vector3 = OtherBox.AABBMin
							local OtherMax : Vector3 = OtherBox.AABBMax
							if QueryMaxX >= OtherMin.X and QueryMinX <= OtherMax.X
								and QueryMaxY >= OtherMin.Y and QueryMinY <= OtherMax.Y
								and QueryMaxZ >= OtherMin.Z and QueryMinZ <= OtherMax.Z
							then
								ResultCount += 1
								Results[ResultCount] = Entry.Data
							end
						end
					end
				end
			end
		end
	end

	ClearScratch(self, VisitedCount)
	return Results
end

@native
function SpatialHashGrid:QueryExact<DataType>(QueryBox : Box.Box, IgnoreData : DataType?) : { DataType }
	local CellSize : number = self.CellSize
	local Minimum : Vector3 = QueryBox.AABBMin
	local Maximum : Vector3 = QueryBox.AABBMax
	local Cells : CellMap<DataType> = self.Cells

	local MinCX : number = Minimum.X // CellSize
	local MinCY : number = Minimum.Y // CellSize
	local MinCZ : number = Minimum.Z // CellSize
	local MaxCX : number = Maximum.X // CellSize
	local MaxCY : number = Maximum.Y // CellSize
	local MaxCZ : number = Maximum.Z // CellSize

	local Results : { DataType } = table_create(32) :: { DataType }
	local ResultCount : number = 0
	local Seen = self.SeenScratch
	local Visited = self.VisitedScratch
	local VisitedCount : number = 0

	local QueryMinX : number = QueryBox.AABBMin.X
	local QueryMinY : number = QueryBox.AABBMin.Y
	local QueryMinZ : number = QueryBox.AABBMin.Z
	local QueryMaxX : number = QueryBox.AABBMax.X
	local QueryMaxY : number = QueryBox.AABBMax.Y
	local QueryMaxZ : number = QueryBox.AABBMax.Z
	local QueryBoundingRadius : number = QueryBox.BoundingRadius
	local QueryPosition : vector = QueryBox.PositionVec
	local QueryHalf : Vector3 = QueryBox.HalfSize
	local QueryXAxis : vector = QueryBox.XAxis
	local QueryYAxis : vector = QueryBox.YAxis
	local QueryZAxis : vector = QueryBox.ZAxis

	for CellX : number = MinCX, MaxCX do
		local Column : CellColumn<DataType>? = Cells[CellX]
		if Column == nil then
			continue
		end

		for CellY : number = MinCY, MaxCY do
			local Layer : CellLayer<DataType>? = Column[CellY]
			if Layer == nil then
				continue
			end

			for CellZ : number = MinCZ, MaxCZ do
				local Cell : Cell<DataType>? = Layer[CellZ]

				if Cell ~= nil then
					for Index : number = 1, #Cell do
						local Entry : CellEntry<DataType> = Cell[Index]
						if Entry.Data ~= IgnoreData and not Seen[Entry.Data] then
							Seen[Entry.Data] = true
							VisitedCount += 1
							Visited[VisitedCount] = Entry.Data

							local OtherBox : Box.Box = Entry.Box
							local Offset : vector = QueryPosition - OtherBox.PositionVec
							local CombinedRadius : number = QueryBoundingRadius + OtherBox.BoundingRadius

							if vector_dot(Offset, Offset) <= CombinedRadius * CombinedRadius then
								local OtherMin : Vector3 = OtherBox.AABBMin
								local OtherMax : Vector3 = OtherBox.AABBMax

								if QueryMaxX >= OtherMin.X and QueryMinX <= OtherMax.X
									and QueryMaxY >= OtherMin.Y and QueryMinY <= OtherMax.Y
									and QueryMaxZ >= OtherMin.Z and QueryMinZ <= OtherMax.Z
								then
									local OtherHalf : Vector3 = OtherBox.HalfSize
									if TestBoxBoxFast(
										OtherBox.XAxis, OtherBox.YAxis, OtherBox.ZAxis,
										OtherHalf.X, OtherHalf.Y, OtherHalf.Z,
										QueryXAxis, QueryYAxis, QueryZAxis,
										QueryHalf.X, QueryHalf.Y, QueryHalf.Z,
										Offset.x, Offset.y, Offset.z
									) then
										ResultCount += 1
										Results[ResultCount] = Entry.Data
									end
								end
							end
						end
					end
				end
			end
		end
	end

	ClearScratch(self, VisitedCount)
	return Results
end

function SpatialHashGrid:Clear<DataType>()
	table_clear(self.Cells)
	table_clear(self.Records)
	table_clear(self.SeenScratch)
	table_clear(self.VisitedScratch)
	self.CellCount = 0
end

function SpatialHashGrid:GetCellCount<DataType>() : number
	return self.CellCount
end

return SpatialHashGrid
