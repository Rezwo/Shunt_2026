--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)

local floor : (number) -> number = math.floor
local sqrt : (number) -> number = math.sqrt

local table_insert : <T>(t: {T}, v: T) -> () = table.insert
local table_remove : <T>(t: {T}, pos: number) -> T = table.remove :: any
local table_clear : <T>(t: {T}) -> () = table.clear

type Endpoint = {
	Value : number,
	ObjectId : number,
	IsMin : boolean,
	AxisPosition : number,
}

type Record = {
	Data : any,
	Id : number,
	MinEndpoints : { Endpoint },
	MaxEndpoints : { Endpoint },
	OverlapCount : { number },
}

export type SweepAndPruneData<DataType> = {
	Axes : { { Endpoint } },
	Records : { [any] : Record },
	ActivePairs : { [number] : boolean },
	NextId : number,
	IdToRecord : { [number] : Record },
}

export type SweepAndPrune<DataType> = SweepAndPruneData<DataType> & {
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

local function CheckAxisOverlap(RecordA : Record, RecordB : Record, Axis : number) : boolean
	return RecordA.MinEndpoints[Axis].Value <= RecordB.MaxEndpoints[Axis].Value
		and RecordB.MinEndpoints[Axis].Value <= RecordA.MaxEndpoints[Axis].Value
end

local function CheckFullOverlap(RecordA : Record, RecordB : Record) : boolean
	return RecordA.MinEndpoints[1].Value <= RecordB.MaxEndpoints[1].Value
		and RecordB.MinEndpoints[1].Value <= RecordA.MaxEndpoints[1].Value
		and RecordA.MinEndpoints[2].Value <= RecordB.MaxEndpoints[2].Value
		and RecordB.MinEndpoints[2].Value <= RecordA.MaxEndpoints[2].Value
		and RecordA.MinEndpoints[3].Value <= RecordB.MaxEndpoints[3].Value
		and RecordB.MinEndpoints[3].Value <= RecordA.MaxEndpoints[3].Value
end

local function BinarySearchInsertPosition(Endpoints : { Endpoint }, TargetValue : number) : number
	local Low : number = 1
	local High : number = #Endpoints + 1
	while Low < High do
		local Mid : number = floor((Low + High) / 2)
		if Endpoints[Mid].Value < TargetValue then
			Low = Mid + 1
		else
			High = Mid
		end
	end
	return Low
end

local function InsertEndpointAt(Endpoints : { Endpoint }, Position : number, Ep : Endpoint)
	table_insert(Endpoints, Position, Ep :: any)
	Ep.AxisPosition = Position
	for Index : number = Position + 1, #Endpoints do
		Endpoints[Index].AxisPosition = Index
	end
end

local function RemoveEndpointAt(Endpoints : { Endpoint }, Position : number)
	table_remove(Endpoints, Position)
	for Index : number = Position, #Endpoints do
		Endpoints[Index].AxisPosition = Index
	end
end

local function BubbleEndpoint(
	PairsSet : { [number] : boolean },
	RecordMap : { [number] : Record },
	Endpoints : { Endpoint },
	Ep : Endpoint,
	Axis : number
)
	local Position : number = Ep.AxisPosition
	local CurrentValue : number = Ep.Value

	while Position > 1 do
		local Previous : Endpoint = Endpoints[Position - 1]
		if Previous.Value <= CurrentValue then
			break
		end

		Endpoints[Position] = Previous
		Endpoints[Position - 1] = Ep
		Previous.AxisPosition = Position
		Position -= 1
		Ep.AxisPosition = Position

		if Ep.ObjectId ~= Previous.ObjectId then
			if Ep.IsMin and not Previous.IsMin then
				local RecA : Record = RecordMap[Ep.ObjectId]
				local RecB : Record = RecordMap[Previous.ObjectId]
				RecA.OverlapCount[Axis] += 1
				RecB.OverlapCount[Axis] += 1
				if CheckFullOverlap(RecA, RecB) then
					PairsSet[GeneratePairKey(Ep.ObjectId, Previous.ObjectId)] = true
				end
			elseif not Ep.IsMin and Previous.IsMin then
				local RecA : Record = RecordMap[Ep.ObjectId]
				local RecB : Record = RecordMap[Previous.ObjectId]
				RecA.OverlapCount[Axis] -= 1
				RecB.OverlapCount[Axis] -= 1
				PairsSet[GeneratePairKey(Ep.ObjectId, Previous.ObjectId)] = nil
			end
		end
	end

	local Count : number = #Endpoints
	while Position < Count do
		local Next : Endpoint = Endpoints[Position + 1]
		if CurrentValue <= Next.Value then
			break
		end

		Endpoints[Position] = Next
		Endpoints[Position + 1] = Ep
		Next.AxisPosition = Position
		Position += 1
		Ep.AxisPosition = Position

		if Ep.ObjectId ~= Next.ObjectId then
			if Ep.IsMin and not Next.IsMin then
				local RecA : Record = RecordMap[Ep.ObjectId]
				local RecB : Record = RecordMap[Next.ObjectId]
				RecA.OverlapCount[Axis] -= 1
				RecB.OverlapCount[Axis] -= 1
				PairsSet[GeneratePairKey(Ep.ObjectId, Next.ObjectId)] = nil
			elseif not Ep.IsMin and Next.IsMin then
				local RecA : Record = RecordMap[Ep.ObjectId]
				local RecB : Record = RecordMap[Next.ObjectId]
				RecA.OverlapCount[Axis] += 1
				RecB.OverlapCount[Axis] += 1
				if CheckFullOverlap(RecA, RecB) then
					PairsSet[GeneratePairKey(Ep.ObjectId, Next.ObjectId)] = true
				end
			end
		end
	end
end

function SweepAndPrune.New<DataType>() : SweepAndPrune<DataType>
	local self = setmetatable({}, SweepAndPrune) :: any
	self.Axes = { {}, {}, {} }
	self.Records = {}
	self.ActivePairs = {}
	self.NextId = 1
	self.IdToRecord = {}
	return self
end

function SweepAndPrune:Insert<DataType>(SourceBox : Box.Box, Data : DataType)
	local Id : number = self.NextId
	self.NextId = Id + 1

	local MinEndpoints : { Endpoint } = {} :: { Endpoint }
	local MaxEndpoints : { Endpoint } = {} :: { Endpoint }

	local NewRecord : Record = {
		Data = Data,
		Id = Id,
		MinEndpoints = MinEndpoints,
		MaxEndpoints = MaxEndpoints,
		OverlapCount = { 0, 0, 0 },
	}

	for Axis : number = 1, 3 do
		local MinValue : number, MaxValue : number = GetAxisMinMax(SourceBox, Axis)

		local MinEp : Endpoint = {
			Value = MinValue,
			ObjectId = Id,
			IsMin = true,
			AxisPosition = 0,
		}

		local MaxEp : Endpoint = {
			Value = MaxValue,
			ObjectId = Id,
			IsMin = false,
			AxisPosition = 0,
		}

		MinEndpoints[Axis] = MinEp
		MaxEndpoints[Axis] = MaxEp

		local Endpoints : { Endpoint } = self.Axes[Axis]

		local MinPosition : number = BinarySearchInsertPosition(Endpoints, MinValue)
		InsertEndpointAt(Endpoints, MinPosition, MinEp)

		local MaxPosition : number = BinarySearchInsertPosition(Endpoints, MaxValue)
		InsertEndpointAt(Endpoints, MaxPosition, MaxEp)
	end

	self.Records[Data] = NewRecord
	self.IdToRecord[Id] = NewRecord

	for _, OtherRecord in self.Records do
		if OtherRecord.Id == Id then
			continue
		end

		local AllOverlap : boolean = true
		for Axis : number = 1, 3 do
			if CheckAxisOverlap(NewRecord, OtherRecord, Axis) then
				NewRecord.OverlapCount[Axis] += 1
				OtherRecord.OverlapCount[Axis] += 1
			else
				AllOverlap = false
			end
		end

		if AllOverlap then
			self.ActivePairs[GeneratePairKey(Id, OtherRecord.Id)] = true
		end
	end
end

function SweepAndPrune:Remove<DataType>(Data : DataType)
	local TargetRecord : Record = self.Records[Data]
	if not TargetRecord then
		return
	end

	local RemovedId : number = TargetRecord.Id

	for _, OtherRecord in self.Records do
		if OtherRecord.Id == RemovedId then
			continue
		end

		for Axis : number = 1, 3 do
			if CheckAxisOverlap(TargetRecord, OtherRecord, Axis) then
				OtherRecord.OverlapCount[Axis] -= 1
			end
		end

		self.ActivePairs[GeneratePairKey(RemovedId, OtherRecord.Id)] = nil
	end

	for Axis : number = 1, 3 do
		local Endpoints : { Endpoint } = self.Axes[Axis]
		local MinPosition : number = TargetRecord.MinEndpoints[Axis].AxisPosition
		local MaxPosition : number = TargetRecord.MaxEndpoints[Axis].AxisPosition

		if MaxPosition > MinPosition then
			RemoveEndpointAt(Endpoints, MaxPosition)
			RemoveEndpointAt(Endpoints, MinPosition)
		else
			RemoveEndpointAt(Endpoints, MinPosition)
			RemoveEndpointAt(Endpoints, MaxPosition)
		end
	end

	self.Records[Data] = nil
	self.IdToRecord[RemovedId] = nil
end

function SweepAndPrune:Update<DataType>(Data : DataType, NewBox : Box.Box)
	local TargetRecord : Record = self.Records[Data]
	if not TargetRecord then
		return
	end

	for Axis : number = 1, 3 do
		local MinValue : number, MaxValue : number = GetAxisMinMax(NewBox, Axis)
		TargetRecord.MinEndpoints[Axis].Value = MinValue
		TargetRecord.MaxEndpoints[Axis].Value = MaxValue
	end

	local PairsSet : { [number] : boolean } = self.ActivePairs
	local RecordMap : { [number] : Record } = self.IdToRecord

	for Axis : number = 1, 3 do
		local Endpoints : { Endpoint } = self.Axes[Axis]
		BubbleEndpoint(PairsSet, RecordMap, Endpoints, TargetRecord.MinEndpoints[Axis], Axis)
		BubbleEndpoint(PairsSet, RecordMap, Endpoints, TargetRecord.MaxEndpoints[Axis], Axis)
	end
end

function SweepAndPrune:GetPairs<DataType>() : { { DataType } }
	local Results : { { DataType } } = {}
	local RecordMap : { [number] : Record } = self.IdToRecord

	for Key : number in self.ActivePairs do
		local IdA : number, IdB : number = DecodePairKey(Key)
		local RecordA : Record? = RecordMap[IdA]
		local RecordB : Record? = RecordMap[IdB]
		if RecordA ~= nil and RecordB ~= nil then
			table_insert(Results, { RecordA.Data, RecordB.Data })
		end
	end

	return Results
end

function SweepAndPrune:Clear<DataType>()
	self.Axes = { {}, {}, {} }
	table_clear(self.Records)
	table_clear(self.ActivePairs)
	table_clear(self.IdToRecord)
	self.NextId = 1
end

function SweepAndPrune:GetPairCount<DataType>() : number
	local Count : number = 0
	for _ in self.ActivePairs do
		Count += 1
	end
	return Count
end

return SweepAndPrune
