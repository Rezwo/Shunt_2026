--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)

local floor : (number) -> number = math.floor
local sqrt : (number) -> number = math.sqrt

local table_create = table.create
local table_insert : <T>(t: { T }, v: T) -> () = table.insert
local table_remove : <T>(t: { T }, pos: number) -> T = table.remove :: any
local table_clear : <T>(t: { T }) -> () = table.clear

type Endpoint = {
	Value : number,
	ObjectId : number,
	IsMin : boolean,
	AxisPosition : number,
}

type Record<DataType> = {
	Data : DataType,
	Id : number,
	Box : Box.Box,
	MinEndpoints : { Endpoint },
	MaxEndpoints : { Endpoint },
}

export type SweepAndPruneData<DataType> = {
	Axes : { { Endpoint } },
	Records : { [any] : Record<DataType> },
	ActivePairs : { [number] : boolean },
	NextId : number,
	FreeIds : { number },
	IdToRecord : { [number] : Record<DataType> },
	PairCount : number,
	ActiveIds : { [number] : boolean },
	BatchDepth : number,
	Dirty : boolean,
}

export type SweepAndPrune<DataType> = SweepAndPruneData<DataType> & {
	BeginBatch : (self : SweepAndPrune<DataType>) -> (),
	EndBatch : (self : SweepAndPrune<DataType>) -> (),
	Rebuild : (self : SweepAndPrune<DataType>) -> (),
	Insert : (self : SweepAndPrune<DataType>, SourceBox : Box.Box, Data : DataType) -> (),
	Remove : (self : SweepAndPrune<DataType>, Data : DataType) -> (),
	Update : (self : SweepAndPrune<DataType>, Data : DataType, NewBox : Box.Box) -> (),
	GetPairs : (self : SweepAndPrune<DataType>) -> { { DataType } },
	Clear : (self : SweepAndPrune<DataType>) -> (),
	GetPairCount : (self : SweepAndPrune<DataType>) -> number,
}

type SweepAndPruneImplementation = {
	__index : SweepAndPruneImplementation,
	New : <DataType>() -> SweepAndPrune<DataType>,
	BeginBatch : <DataType>(self : SweepAndPrune<DataType>) -> (),
	EndBatch : <DataType>(self : SweepAndPrune<DataType>) -> (),
	Rebuild : <DataType>(self : SweepAndPrune<DataType>) -> (),
	Insert : <DataType>(self : SweepAndPrune<DataType>, SourceBox : Box.Box, Data : DataType) -> (),
	Remove : <DataType>(self : SweepAndPrune<DataType>, Data : DataType) -> (),
	Update : <DataType>(self : SweepAndPrune<DataType>, Data : DataType, NewBox : Box.Box) -> (),
	GetPairs : <DataType>(self : SweepAndPrune<DataType>) -> { { DataType } },
	Clear : <DataType>(self : SweepAndPrune<DataType>) -> (),
	GetPairCount : <DataType>(self : SweepAndPrune<DataType>) -> number,
}

local SweepAndPrune : SweepAndPruneImplementation = {} :: SweepAndPruneImplementation
SweepAndPrune.__index = SweepAndPrune

local function CantorPair(A : number, B : number) : number
	return (A + B) * (A + B + 1) / 2 + B
end

local function GeneratePairKey(IdA : number, IdB : number) : number
	if IdA < IdB then
		return CantorPair(IdA, IdB)
	end

	return CantorPair(IdB, IdA)
end

local function DecodePairKey(Key : number) : (number, number)
	local W : number = floor((sqrt(8 * Key + 1) - 1) / 2)
	local T : number = (W * W + W) / 2
	local B : number = Key - T
	local A : number = W - B
	return A, B
end

local function GetAxisMinMax(SourceBox : Box.Box, Axis : number) : (number, number)
	if Axis == 1 then
		return SourceBox.AABBMin.X, SourceBox.AABBMax.X
	elseif Axis == 2 then
		return SourceBox.AABBMin.Y, SourceBox.AABBMax.Y
	end

	return SourceBox.AABBMin.Z, SourceBox.AABBMax.Z
end

local function EndpointLessThan(A : Endpoint, B : Endpoint) : boolean
	if A.Value ~= B.Value then
		return A.Value < B.Value
	end

	if A.IsMin ~= B.IsMin then
		return A.IsMin and not B.IsMin
	end

	return A.ObjectId < B.ObjectId
end

local function RefreshAxisPositions(Endpoints : { Endpoint })
	for Index : number = 1, #Endpoints do
		Endpoints[Index].AxisPosition = Index
	end
end

local function AdjustEndpointPosition(Endpoints : { Endpoint }, Current : Endpoint)
	local Position : number = Current.AxisPosition

	-- Move left while Current should be earlier.
	while Position > 1 and EndpointLessThan(Current, Endpoints[Position - 1]) do
		local Other : Endpoint = Endpoints[Position - 1]
		Endpoints[Position] = Other
		Endpoints[Position - 1] = Current
		Other.AxisPosition = Position
		Position -= 1
		Current.AxisPosition = Position
	end

	-- Move right while Current should be later.
	while Position < #Endpoints and EndpointLessThan(Endpoints[Position + 1], Current) do
		local Other : Endpoint = Endpoints[Position + 1]
		Endpoints[Position] = Other
		Endpoints[Position + 1] = Current
		Other.AxisPosition = Position
		Position += 1
		Current.AxisPosition = Position
	end
end

local function CheckAxisOverlap<RecordType>(RecordA : Record<RecordType>, RecordB : Record<RecordType>, Axis : number) : boolean
	return RecordA.MinEndpoints[Axis].Value <= RecordB.MaxEndpoints[Axis].Value
		and RecordB.MinEndpoints[Axis].Value <= RecordA.MaxEndpoints[Axis].Value
end

local function RebuildPairs<DataType>(self : SweepAndPrune<DataType>)
	table_clear(self.ActivePairs)
	table_clear(self.ActiveIds)

	local PairCount : number = 0
	local SortedAxis : { Endpoint } = self.Axes[1]

	for Index : number = 1, #SortedAxis do
		local Endpoint : Endpoint = SortedAxis[Index]
		if Endpoint.IsMin then
			local RecordA : Record<DataType> = self.IdToRecord[Endpoint.ObjectId]

			for OtherId : number in self.ActiveIds do
				local RecordB : Record<DataType>? = self.IdToRecord[OtherId]
				if RecordB ~= nil
					and CheckAxisOverlap(RecordA, RecordB, 2)
					and CheckAxisOverlap(RecordA, RecordB, 3)
				then
					local PairKey : number = GeneratePairKey(RecordA.Id, RecordB.Id)
					if self.ActivePairs[PairKey] == nil then
						self.ActivePairs[PairKey] = true
						PairCount += 1
					end
				end
			end

			self.ActiveIds[Endpoint.ObjectId] = true
		else
			self.ActiveIds[Endpoint.ObjectId] = nil
		end
	end

	self.PairCount = PairCount
end

local function MarkDirtyAndMaybeRebuild<DataType>(self : SweepAndPrune<DataType>)
	self.Dirty = true
end

function SweepAndPrune.New<DataType>() : SweepAndPrune<DataType>
	local self = setmetatable({}, SweepAndPrune) :: any
	self.Axes = { {}, {}, {} }
	self.Records = {}
	self.ActivePairs = {}
	self.NextId = 1
	self.FreeIds = table_create(64) :: { number }
	self.IdToRecord = {}
	self.PairCount = 0
	self.ActiveIds = {}
	self.BatchDepth = 0
	self.Dirty = false
	return self
end

function SweepAndPrune:BeginBatch<DataType>()
	self.BatchDepth += 1
end

function SweepAndPrune:EndBatch<DataType>()
	assert(self.BatchDepth > 0, "EndBatch called without a matching BeginBatch")
	local NewDepth : number = self.BatchDepth - 1
	self.BatchDepth = NewDepth

	if NewDepth == 0 and self.Dirty then
		self.Dirty = false
		RebuildPairs(self)
	end
end

function SweepAndPrune:Rebuild<DataType>()
	self.Dirty = false
	RebuildPairs(self)
end

function SweepAndPrune:Insert<DataType>(SourceBox : Box.Box, Data : DataType)
	if self.Records[Data] ~= nil then
		-- Treat duplicate inserts as an update to avoid leaking endpoints/pairs.
		self:Update(Data, SourceBox)
		return
	end

	local FreeIds : { number } = self.FreeIds
	local FreeCount : number = #FreeIds

	local Id : number
	if FreeCount > 0 then
		Id = FreeIds[FreeCount]
		FreeIds[FreeCount] = nil
	else
		Id = self.NextId
		self.NextId = Id + 1
	end

	local MinEndpoints : { Endpoint } = table_create(3) :: { Endpoint }
	local MaxEndpoints : { Endpoint } = table_create(3) :: { Endpoint }

	local NewRecord : Record<DataType> = {
		Data = Data,
		Id = Id,
		Box = SourceBox,
		MinEndpoints = MinEndpoints,
		MaxEndpoints = MaxEndpoints,
	}

	for Axis : number = 1, 3 do
		local MinValue : number, MaxValue : number = GetAxisMinMax(SourceBox, Axis)

		local MinEndpoint : Endpoint = {
			Value = MinValue,
			ObjectId = Id,
			IsMin = true,
			AxisPosition = 0,
		}

		local MaxEndpoint : Endpoint = {
			Value = MaxValue,
			ObjectId = Id,
			IsMin = false,
			AxisPosition = 0,
		}

		MinEndpoints[Axis] = MinEndpoint
		MaxEndpoints[Axis] = MaxEndpoint

		local Endpoints : { Endpoint } = self.Axes[Axis]
		table_insert(Endpoints, MinEndpoint)
		MinEndpoint.AxisPosition = #Endpoints
		AdjustEndpointPosition(Endpoints, MinEndpoint)

		table_insert(Endpoints, MaxEndpoint)
		MaxEndpoint.AxisPosition = #Endpoints
		AdjustEndpointPosition(Endpoints, MaxEndpoint)
	end

	self.Records[Data] = NewRecord
	self.IdToRecord[Id] = NewRecord

	MarkDirtyAndMaybeRebuild(self)
end

function SweepAndPrune:Remove<DataType>(Data : DataType)
	local TargetRecord : Record<DataType>? = self.Records[Data]
	if TargetRecord == nil then
		return
	end

	for Axis : number = 1, 3 do
		local Endpoints : { Endpoint } = self.Axes[Axis]
		local MaxPosition : number = TargetRecord.MaxEndpoints[Axis].AxisPosition
		local MinPosition : number = TargetRecord.MinEndpoints[Axis].AxisPosition

		if MaxPosition > MinPosition then
			table_remove(Endpoints, MaxPosition)
			table_remove(Endpoints, MinPosition)
		else
			table_remove(Endpoints, MinPosition)
			table_remove(Endpoints, MaxPosition)
		end

		RefreshAxisPositions(Endpoints)
	end

	self.Records[Data] = nil
	self.IdToRecord[TargetRecord.Id] = nil
	self.FreeIds[#self.FreeIds + 1] = TargetRecord.Id

	MarkDirtyAndMaybeRebuild(self)
end

function SweepAndPrune:Update<DataType>(Data : DataType, NewBox : Box.Box)
	local TargetRecord : Record<DataType>? = self.Records[Data]
	if TargetRecord == nil then
		return
	end

	TargetRecord.Box = NewBox

	for Axis : number = 1, 3 do
		local MinValue : number, MaxValue : number = GetAxisMinMax(NewBox, Axis)
		TargetRecord.MinEndpoints[Axis].Value = MinValue
		TargetRecord.MaxEndpoints[Axis].Value = MaxValue

		local Endpoints : { Endpoint } = self.Axes[Axis]
		AdjustEndpointPosition(Endpoints, TargetRecord.MinEndpoints[Axis])
		AdjustEndpointPosition(Endpoints, TargetRecord.MaxEndpoints[Axis])
	end

	MarkDirtyAndMaybeRebuild(self)
end

function SweepAndPrune:GetPairs<DataType>() : { { DataType } }
	if self.Dirty and self.BatchDepth == 0 then
		self.Dirty = false
		RebuildPairs(self)
	end

	local Results : { { DataType } } = table_create(self.PairCount) :: { { DataType } }
	local ResultCount : number = 0

	-- Note: output order is not deterministic (hash-map iteration order). Sort externally if needed.
	for PairKey : number in self.ActivePairs do
		local IdA : number, IdB : number = DecodePairKey(PairKey)
		local RecordA : Record<DataType>? = self.IdToRecord[IdA]
		local RecordB : Record<DataType>? = self.IdToRecord[IdB]

		if RecordA ~= nil and RecordB ~= nil then
			ResultCount += 1
			Results[ResultCount] = { RecordA.Data, RecordB.Data }
		end
	end

	return Results
end

function SweepAndPrune:Clear<DataType>()
	self.Axes = { {}, {}, {} }
	table_clear(self.Records)
	table_clear(self.ActivePairs)
	table_clear(self.IdToRecord)
	table_clear(self.ActiveIds)
	table_clear(self.FreeIds)
	self.NextId = 1
	self.PairCount = 0
	self.BatchDepth = 0
	self.Dirty = false
end

function SweepAndPrune:GetPairCount<DataType>() : number
	if self.Dirty and self.BatchDepth == 0 then
		self.Dirty = false
		RebuildPairs(self)
	end

	return self.PairCount
end

return SweepAndPrune
