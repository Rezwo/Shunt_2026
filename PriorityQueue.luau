--!strict
--!optimize 2
--!native

local table_create = table.create

export type PriorityQueue<T> = {
	Heap : {T?},
	Comparator : (T, T) -> boolean,
	Count : number,
	Insert : (self : PriorityQueue<T>, Value : T) -> (),
	Pop : (self : PriorityQueue<T>) -> T?,
	Peek : (self : PriorityQueue<T>) -> T?,
	Size : (self : PriorityQueue<T>) -> number,
	IsEmpty : (self : PriorityQueue<T>) -> boolean,
	Clear : (self : PriorityQueue<T>) -> (),
}

type PriorityQueueImplementation = {
	__index : PriorityQueueImplementation,
	New : <T>(Comparator : (T, T) -> boolean) -> PriorityQueue<T>,
	Insert : <T>(self : PriorityQueue<T>, Value : T) -> (),
	Pop : <T>(self : PriorityQueue<T>) -> T?,
	Peek : <T>(self : PriorityQueue<T>) -> T?,
	Size : <T>(self : PriorityQueue<T>) -> number,
	IsEmpty : <T>(self : PriorityQueue<T>) -> boolean,
	Clear : <T>(self : PriorityQueue<T>) -> (),
}

local PriorityQueue : PriorityQueueImplementation = {} :: PriorityQueueImplementation
PriorityQueue.__index = PriorityQueue

local function SiftUp<T>(Heap : {T?}, Count : number, Comparator : (T, T) -> boolean)
	local Index : number = Count
	while Index > 1 do
		local Parent : number = Index // 2
		if Comparator(Heap[Index] :: T, Heap[Parent] :: T) then
			Heap[Index], Heap[Parent] = Heap[Parent], Heap[Index]
			Index = Parent
		else
			break
		end
	end
end

local function SiftDown<T>(Heap : {T?}, Count : number, Comparator : (T, T) -> boolean)
	local Index : number = 1
	while true do
		local Left : number = Index * 2
		local Right : number = Left + 1
		local Smallest : number = Index

		if Left <= Count and Comparator(Heap[Left] :: T, Heap[Smallest] :: T) then
			Smallest = Left
		end
		if Right <= Count and Comparator(Heap[Right] :: T, Heap[Smallest] :: T) then
			Smallest = Right
		end

		if Smallest == Index then
			break
		end

		Heap[Index], Heap[Smallest] = Heap[Smallest], Heap[Index]
		Index = Smallest
	end
end

function PriorityQueue.New<T>(Comparator : (T, T) -> boolean) : PriorityQueue<T>
	local Self = setmetatable({}, PriorityQueue) :: any
	Self.Heap = table_create(64) :: {any}
	Self.Comparator = Comparator
	Self.Count = 0
	return Self
end

function PriorityQueue:Insert(Value)
	local NewCount : number = self.Count + 1
	self.Count = NewCount
	self.Heap[NewCount] = Value
	SiftUp(self.Heap, NewCount, self.Comparator)
end

function PriorityQueue:Pop()
	local Count : number = self.Count
	if Count == 0 then
		return nil
	end
	local Top = self.Heap[1]
	self.Heap[1] = self.Heap[Count]
	self.Heap[Count] = nil
	self.Count = Count - 1
	if Count > 1 then
		SiftDown(self.Heap, Count - 1, self.Comparator)
	end
	return Top :: any
end

function PriorityQueue:Peek()
	return self.Heap[1]
end

function PriorityQueue:Size() : number
	return self.Count
end

function PriorityQueue:IsEmpty() : boolean
	return self.Count == 0
end

function PriorityQueue:Clear()
	table.clear(self.Heap)
	self.Count = 0
end

return PriorityQueue
