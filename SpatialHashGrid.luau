--!strict
--!optimize 2
--!native
--[[
	Spatial Hash Grid Module
	
	A spatial hash grid for broad-phase collision detection.
	Divides space into uniform cells and tracks which objects occupy each cell.
	
	Optimizations:
	- Floor division (// CellSize) for fast cell coordinate computation
	- Direct Axis-Aligned Bounding Box computation from vertices (manual min/max loop)
	- Bounding sphere early-out before Separating Axis Theorem
]]

local Box = require(script.Parent.Box)
local SeparatingAxisTheorem = require(script.Parent.SeparatingAxisTheorem)

--============================================================================
-- Type Definitions
--============================================================================

type CellKey = string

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

--============================================================================
-- Module Implementation
--============================================================================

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

--[[
	Compute the Axis-Aligned Bounding Box from box vertices.
]]
local function ComputeAxisAlignedBoundingBox(SourceBox : Box.Box) : (Vector3, Vector3)
	local Vertices : { Vector3 } = SourceBox.Vertices
	local FirstVertex : Vector3 = Vertices[1]
	
	local MinimumX : number = FirstVertex.X
	local MinimumY : number = FirstVertex.Y
	local MinimumZ : number = FirstVertex.Z
	local MaximumX : number = FirstVertex.X
	local MaximumY : number = FirstVertex.Y
	local MaximumZ : number = FirstVertex.Z
	
	for Index = 2, 8 do
		local Vertex : Vector3 = Vertices[Index]
		if Vertex.X < MinimumX then MinimumX = Vertex.X end
		if Vertex.Y < MinimumY then MinimumY = Vertex.Y end
		if Vertex.Z < MinimumZ then MinimumZ = Vertex.Z end
		if Vertex.X > MaximumX then MaximumX = Vertex.X end
		if Vertex.Y > MaximumY then MaximumY = Vertex.Y end
		if Vertex.Z > MaximumZ then MaximumZ = Vertex.Z end
	end
	
	return Vector3.new(MinimumX, MinimumY, MinimumZ), Vector3.new(MaximumX, MaximumY, MaximumZ)
end

--[[
	Generate a cell key from cell coordinates.
]]
local function GenerateCellKey(CellX : number, CellY : number, CellZ : number) : CellKey
	return `{CellX},{CellY},{CellZ}`
end

--[[
	Create a new Spatial Hash Grid.
]]
function SpatialHashGrid.New<DataType>(CellSize : number) : SpatialHashGrid<DataType>
	local self = setmetatable({}, SpatialHashGrid) :: any
	self.CellSize = CellSize
	self.Cells = {}
	return self
end

--[[
	Insert a box into the grid.
]]
function SpatialHashGrid:Insert<DataType>(SourceBox : Box.Box, Data : DataType)
	local CellSize : number = self.CellSize
	local Minimum : Vector3, Maximum : Vector3 = ComputeAxisAlignedBoundingBox(SourceBox)
	
	-- Compute cell range using floor division
	local MinimumCellX : number = Minimum.X // CellSize
	local MinimumCellY : number = Minimum.Y // CellSize
	local MinimumCellZ : number = Minimum.Z // CellSize
	local MaximumCellX : number = Maximum.X // CellSize
	local MaximumCellY : number = Maximum.Y // CellSize
	local MaximumCellZ : number = Maximum.Z // CellSize
	
	local Entry : CellEntry<DataType> = { Box = SourceBox, Data = Data }
	
	-- Insert into all overlapping cells
	for CellX = MinimumCellX, MaximumCellX do
		for CellY = MinimumCellY, MaximumCellY do
			for CellZ = MinimumCellZ, MaximumCellZ do
				local Key : CellKey = GenerateCellKey(CellX, CellY, CellZ)
				local Cell : { CellEntry<DataType> }? = self.Cells[Key]
				
				if Cell == nil then
					self.Cells[Key] = { Entry }
				else
					table.insert(Cell, Entry)
				end
			end
		end
	end
end

--[[
	Remove a box from the grid.
]]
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
							table.remove(Cell, Index)
							Removed = true
						end
					end
					
					-- Clean up empty cells
					if #Cell == 0 then
						self.Cells[Key] = nil
					end
				end
			end
		end
	end
	
	return Removed
end

--[[
	Query for all objects that might collide with the given box (broad-phase only).
]]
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
							table.insert(Results, Entry.Data)
						end
					end
				end
			end
		end
	end
	
	return Results
end

--[[
	Query for all objects that actually collide with the given box (includes Separating Axis Theorem test).
]]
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
							
							-- Bounding sphere early-out
							local Distance : number = vector.magnitude(QueryBox.Position - OtherBox.Position)
							if Distance <= QueryBox.BoundingRadius + OtherBox.BoundingRadius then
								-- Full Separating Axis Theorem test
								if SeparatingAxisTheorem.Test(
									QueryBox.CoordinateFrame, QueryBox.Vertices, QueryBox.Axes,
									OtherBox.CoordinateFrame, OtherBox.Vertices, OtherBox.Axes
								) then
									table.insert(Results, Entry.Data)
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

--[[
	Clear all entries from the grid.
]]
function SpatialHashGrid:Clear<DataType>()
	table.clear(self.Cells)
end

--[[
	Get the number of occupied cells.
]]
function SpatialHashGrid:GetCellCount<DataType>() : number
	local Count : number = 0
	for _ in self.Cells do
		Count += 1
	end
	return Count
end

return SpatialHashGrid
