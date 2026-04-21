--!strict
--!optimize 2
--!native

local Box = require(script.Parent.Box)

local floor : (number) -> number = math.floor
local sqrt : (number) -> number = math.sqrt

local table_create = table.create
local table_sort : <T>(t: { T }, comp: (T, T) -> boolean) -> () = table.sort :: any
local table_insert : <T>(t: { T }, v: T) -> () = table.insert
local table_remove : <T>(t: { T }, pos: number) -> T = table.remove :: any
local table_clear : <T>(t: { T }) -> () = table.clear

local bit32_band : (number, number) -> number = bit32.band
local bit32_bor : (number, number) -> number = bit32.bor
local bit32_bnot : (number) -> number = bit32.bnot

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
	PairMasks : { [number] : number },
	IdToPairs : { [number] : { [number] : boolean } },
	NextId : number,
	FreeIds : { number },
	IdToRecord : { [number] : Record<DataType> },
	PairCount : number,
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

local AXIS_MASK_X : number = 1
local AXIS_MASK_Y : number = 2
local AXIS_MASK_Z : number = 4
local FULL_OVERLAP_MASK : number = AXIS_MASK_X + AXIS_MASK_Y + AXIS_MASK_Z
-- Cantor pairing must stay within exact IEEE-754 integer precision. With both
-- ids capped at 2^26 - 1, the largest generated pair key remains below 2^53.
local MAX_SAFE_SWEEP_ID : number = 67108863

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

local function GetAxisMask(Axis : number) : number
	if Axis == 1 then
		return AXIS_MASK_X
	elseif Axis == 2 then
		return AXIS_MASK_Y
	end

	return AXIS_MASK_Z
end

local function CheckAxisOverlap<RecordType>(RecordA : Record<RecordType>, RecordB : Record<RecordType>, Axis : number) : boolean
	return RecordA.MinEndpoints[Axis].Value <= RecordB.MaxEndpoints[Axis].Value
		and RecordB.MinEndpoints[Axis].Value <= RecordA.MaxEndpoints[Axis].Value
end

local function ComputePairMask<RecordType>(RecordA : Record<RecordType>, RecordB : Record<RecordType>) : number
	local Mask : number = 0
	if CheckAxisOverlap(RecordA, RecordB, 1) then
		Mask += AXIS_MASK_X
	end
	if CheckAxisOverlap(RecordA, RecordB, 2) then
		Mask += AXIS_MASK_Y
	end
	if CheckAxisOverlap(RecordA, RecordB, 3) then
		Mask += AXIS_MASK_Z
	end
	return Mask
end

local function GetOrCreatePairSet<DataType>(self : SweepAndPrune<DataType>, Id : number) : { [number] : boolean }
	local Existing : { [number] : boolean }? = self.IdToPairs[Id]
	if Existing ~= nil then
		return Existing
	end

	local NewSet : { [number] : boolean } = {}
	self.IdToPairs[Id] = NewSet
	return NewSet
end

local function LinkPairKey<DataType>(self : SweepAndPrune<DataType>, PairKey : number, IdA : number, IdB : number)
	GetOrCreatePairSet(self, IdA)[PairKey] = true
	GetOrCreatePairSet(self, IdB)[PairKey] = true
end

local function UnlinkPairKey<DataType>(self : SweepAndPrune<DataType>, PairKey : number, IdA : number, IdB : number)
	local PairsA : { [number] : boolean }? = self.IdToPairs[IdA]
	if PairsA ~= nil then
		PairsA[PairKey] = nil
		if next(PairsA) == nil then
			self.IdToPairs[IdA] = nil
		end
	end

	local PairsB : { [number] : boolean }? = self.IdToPairs[IdB]
	if PairsB ~= nil then
		PairsB[PairKey] = nil
		if next(PairsB) == nil then
			self.IdToPairs[IdB] = nil
		end
	end
end

local function SetPairAxisOverlap<DataType>(
	self : SweepAndPrune<DataType>,
	IdA : number,
	IdB : number,
	Axis : number,
	IsOverlapping : boolean
)
	if IdA == IdB then
		return
	end

	local PairKey : number = GeneratePairKey(IdA, IdB)
	local AxisMask : number = GetAxisMask(Axis)
	local OldMask : number = self.PairMasks[PairKey] or 0
	local NewMask : number

	if IsOverlapping then
		NewMask = bit32_bor(OldMask, AxisMask)
	else
		NewMask = bit32_band(OldMask, bit32_bnot(AxisMask))
	end

	if NewMask == OldMask then
		return
	end

	local WasActive : boolean = OldMask == FULL_OVERLAP_MASK
	local IsActive : boolean = NewMask == FULL_OVERLAP_MASK

	if NewMask == 0 then
		self.PairMasks[PairKey] = nil
		if OldMask ~= 0 then
			UnlinkPairKey(self, PairKey, IdA, IdB)
		end
	else
		self.PairMasks[PairKey] = NewMask
		if OldMask == 0 then
			LinkPairKey(self, PairKey, IdA, IdB)
		end
	end

	if WasActive and not IsActive then
		self.ActivePairs[PairKey] = nil
		self.PairCount -= 1
	elseif IsActive and not WasActive then
		self.ActivePairs[PairKey] = true
		self.PairCount += 1
	end
end

local function HandleAxisCrossing<DataType>(
	self : SweepAndPrune<DataType>,
	Axis : number,
	Current : Endpoint,
	Other : Endpoint,
	MovingLeft : boolean
)
	if Current.ObjectId == Other.ObjectId then
		return
	end

	if MovingLeft then
		if Current.IsMin and not Other.IsMin then
			SetPairAxisOverlap(self, Current.ObjectId, Other.ObjectId, Axis, true)
		elseif not Current.IsMin and Other.IsMin then
			SetPairAxisOverlap(self, Current.ObjectId, Other.ObjectId, Axis, false)
		end
	else
		if Current.IsMin and not Other.IsMin then
			SetPairAxisOverlap(self, Current.ObjectId, Other.ObjectId, Axis, false)
		elseif not Current.IsMin and Other.IsMin then
			SetPairAxisOverlap(self, Current.ObjectId, Other.ObjectId, Axis, true)
		end
	end
end

local function AdjustEndpointPosition<DataType>(
	self : SweepAndPrune<DataType>,
	Axis : number,
	Endpoints : { Endpoint },
	Current : Endpoint,
	TrackPairs : boolean
)
	local Position : number = Current.AxisPosition

	-- Move left while Current should be earlier.
	while Position > 1 and EndpointLessThan(Current, Endpoints[Position - 1]) do
		local Other : Endpoint = Endpoints[Position - 1]
		if TrackPairs then
			HandleAxisCrossing(self, Axis, Current, Other, true)
		end
		Endpoints[Position] = Other
		Endpoints[Position - 1] = Current
		Other.AxisPosition = Position
		Position -= 1
		Current.AxisPosition = Position
	end

	-- Move right while Current should be later.
	while Position < #Endpoints and EndpointLessThan(Endpoints[Position + 1], Current) do
		local Other : Endpoint = Endpoints[Position + 1]
		if TrackPairs then
			HandleAxisCrossing(self, Axis, Current, Other, false)
		end
		Endpoints[Position] = Other
		Endpoints[Position + 1] = Current
		Other.AxisPosition = Position
		Position += 1
		Current.AxisPosition = Position
	end
end

local function RebuildPairState<DataType>(self : SweepAndPrune<DataType>)
	table_clear(self.ActivePairs)
	table_clear(self.PairMasks)
	table_clear(self.IdToPairs)
	self.PairCount = 0

	local RecordsArray : { Record<DataType> } = table_create(#self.Axes[1] // 2) :: { Record<DataType> }
	local RecordCount : number = 0
	for _, RecordData : Record<DataType> in self.Records do
		RecordCount += 1
		RecordsArray[RecordCount] = RecordData
	end

	for Left : number = 1, RecordCount do
		local RecordA : Record<DataType> = RecordsArray[Left]
		for Right : number = Left + 1, RecordCount do
			local RecordB : Record<DataType> = RecordsArray[Right]
			local Mask : number = ComputePairMask(RecordA, RecordB)
			if Mask ~= 0 then
				local PairKey : number = GeneratePairKey(RecordA.Id, RecordB.Id)
				self.PairMasks[PairKey] = Mask
				LinkPairKey(self, PairKey, RecordA.Id, RecordB.Id)
				if Mask == FULL_OVERLAP_MASK then
					self.ActivePairs[PairKey] = true
					self.PairCount += 1
				end
			end
		end
	end
end

local function MarkDirty<DataType>(self : SweepAndPrune<DataType>)
	self.Dirty = true
end

function SweepAndPrune.New<DataType>() : SweepAndPrune<DataType>
	local self = setmetatable({}, SweepAndPrune) :: any
	self.Axes = { {}, {}, {} }
	self.Records = {}
	self.ActivePairs = {}
	self.PairMasks = {}
	self.IdToPairs = {}
	self.NextId = 1
	self.FreeIds = table_create(64) :: { number }
	self.IdToRecord = {}
	self.PairCount = 0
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
		RebuildPairState(self)
	end
end

function SweepAndPrune:Rebuild<DataType>()
	self.Dirty = false
	RebuildPairState(self)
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
		assert(
			self.NextId <= MAX_SAFE_SWEEP_ID,
			"SweepAndPrune exhausted the safe Cantor-pair id range; clear or recreate the broad phase to reset ids"
		)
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

	self.Records[Data] = NewRecord
	self.IdToRecord[Id] = NewRecord
	self.IdToPairs[Id] = {}

	local TrackPairs : boolean = self.BatchDepth == 0 and not self.Dirty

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
		AdjustEndpointPosition(self, Axis, Endpoints, MinEndpoint, TrackPairs)

		table_insert(Endpoints, MaxEndpoint)
		MaxEndpoint.AxisPosition = #Endpoints
		AdjustEndpointPosition(self, Axis, Endpoints, MaxEndpoint, TrackPairs)
	end

	if self.BatchDepth > 0 then
		MarkDirty(self)
	end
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

	if self.BatchDepth == 0 and not self.Dirty then
		local PairSet : { [number] : boolean }? = self.IdToPairs[TargetRecord.Id]
		local PairKeysToRemove : { number } = table_create(if PairSet == nil then 0 else 8) :: { number }
		local RemoveCount : number = 0
		if PairSet ~= nil then
			for PairKey : number in PairSet do
				RemoveCount += 1
				PairKeysToRemove[RemoveCount] = PairKey
			end
		end

		for Index : number = 1, RemoveCount do
			local PairKey : number = PairKeysToRemove[Index]
			local Mask : number? = self.PairMasks[PairKey]
			if Mask ~= nil then
				local IdA : number, IdB : number = DecodePairKey(PairKey)
				self.PairMasks[PairKey] = nil
				UnlinkPairKey(self, PairKey, IdA, IdB)
				if Mask == FULL_OVERLAP_MASK then
					self.ActivePairs[PairKey] = nil
					self.PairCount -= 1
				else
					self.ActivePairs[PairKey] = nil
				end
			end
		end
	else
		MarkDirty(self)
	end

	self.Records[Data] = nil
	self.IdToRecord[TargetRecord.Id] = nil
	self.IdToPairs[TargetRecord.Id] = nil
	self.FreeIds[#self.FreeIds + 1] = TargetRecord.Id
end

function SweepAndPrune:Update<DataType>(Data : DataType, NewBox : Box.Box)
	local TargetRecord : Record<DataType>? = self.Records[Data]
	if TargetRecord == nil then
		return
	end

	TargetRecord.Box = NewBox
	local TrackPairs : boolean = self.BatchDepth == 0 and not self.Dirty

	for Axis : number = 1, 3 do
		local MinValue : number, MaxValue : number = GetAxisMinMax(NewBox, Axis)
		TargetRecord.MinEndpoints[Axis].Value = MinValue
		TargetRecord.MaxEndpoints[Axis].Value = MaxValue

		local Endpoints : { Endpoint } = self.Axes[Axis]
		AdjustEndpointPosition(self, Axis, Endpoints, TargetRecord.MinEndpoints[Axis], TrackPairs)
		AdjustEndpointPosition(self, Axis, Endpoints, TargetRecord.MaxEndpoints[Axis], TrackPairs)
	end

	if self.BatchDepth > 0 then
		MarkDirty(self)
	end
end

function SweepAndPrune:GetPairs<DataType>() : { { DataType } }
	if self.Dirty then
		assert(self.BatchDepth == 0, "GetPairs called during a dirty batch; call EndBatch() or Rebuild() first")
		self.Dirty = false
		RebuildPairState(self)
	end

	-- Outside batch mode, results are returned in stable pair-key order.
	local Results : { { DataType } } = table_create(self.PairCount) :: { { DataType } }
	local PairKeys : { number } = table_create(self.PairCount) :: { number }
	local PairKeyCount : number = 0
	for PairKey : number in self.ActivePairs do
		PairKeyCount += 1
		PairKeys[PairKeyCount] = PairKey
	end
	if PairKeyCount > 1 then
		table_sort(PairKeys, function(A : number, B : number) : boolean
			return A < B
		end)
	end

	local ResultCount : number = 0

	for Index : number = 1, PairKeyCount do
		local PairKey : number = PairKeys[Index]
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
	table_clear(self.PairMasks)
	table_clear(self.IdToPairs)
	table_clear(self.IdToRecord)
	table_clear(self.FreeIds)
	self.NextId = 1
	self.PairCount = 0
	self.BatchDepth = 0
	self.Dirty = false
end

function SweepAndPrune:GetPairCount<DataType>() : number
	if self.Dirty then
		assert(self.BatchDepth == 0, "GetPairCount called during a dirty batch; call EndBatch() or Rebuild() first")
		self.Dirty = false
		RebuildPairState(self)
	end

	return self.PairCount
end

return SweepAndPrune
