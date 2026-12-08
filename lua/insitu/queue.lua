-- A FIFO queue of linked nodes. The links go both ways so that a node can be
-- unlinked from either end without walking the queue.

---@class insitu.queue.Node<T>
---@field value T
---@field prev insitu.queue.Node<T>? node closer to the front, nil at the front
---@field next insitu.queue.Node<T>? node closer to the back, nil at the back
---@field removed boolean? true once the node left the queue

---@class insitu.Queue<T>
---@field first insitu.queue.Node<T>? next node to pop
---@field last insitu.queue.Node<T>? node the next enqueue links to
---@field len integer number of values in the queue
local Queue = {}
-- instances look methods up on Queue, so the functions are shared
Queue.__index = Queue

---Creates an empty queue
---@generic T
---@return insitu.Queue<T> queue
function Queue.new()
	return setmetatable({ len = 0 }, Queue)
end

---Adds a value to the back of the queue
---@generic T
---@param value T
---@return insitu.queue.Node<T> node pass to remove to take the value out again
function Queue:enqueue(value)
	---@type insitu.queue.Node<T>
	local node = { value = value, prev = self.last }
	if self.last then
		self.last.next = node
	else
		-- the queue was empty, this node is both ends
		self.first = node
	end
	self.last = node
	self.len = self.len + 1
	return node
end

---Removes the value at the front of the queue and returns it
---@generic T
---@return T? value nil when the queue is empty
function Queue:pop()
	local node = self.first
	if not node then
		return nil
	end
	self.first = node.next
	if self.first then
		self.first.prev = nil
	else
		-- the only node was popped, the queue is empty again
		self.last = nil
	end
	self.len = self.len - 1
	-- unlink so a held node cannot reach the rest of the queue, and so that
	-- removing it later is a no-op instead of corrupting the ends
	node.next = nil
	node.removed = true
	return node.value
end

---Returns the value at the front of the queue without removing it
---@generic T
---@return T? value nil when the queue is empty
function Queue:peek()
	local node = self.first
	if not node then
		return nil
	end
	return node.value
end

---Takes a node out of the queue, wherever it sits
---Safe to call twice, and after the node was popped
---@generic T
---@param node insitu.queue.Node<T>
---@return T? value nil when the node had already left the queue
function Queue:remove(node)
	if node.removed then
		return nil
	end
	node.removed = true
	if node.prev then
		node.prev.next = node.next
	else
		-- node was the front
		self.first = node.next
	end
	if node.next then
		node.next.prev = node.prev
	else
		-- node was the back
		self.last = node.prev
	end
	node.prev, node.next = nil, nil
	self.len = self.len - 1
	return node.value
end

---Iterates the nodes from the front to the back
---The node after the current one is held before it is handed out, so removing
---the current node inside the loop is safe
---@generic T
---@return fun(): integer?, insitu.queue.Node<T>? iterator for a generic for loop
function Queue:nodes()
	local node = self.first
	local index = 0
	return function()
		if not node then
			return nil
		end
		local current = node
		node = node.next
		index = index + 1
		return index, current
	end
end

---Iterates the values from the front to the back
---@generic T
---@return fun(): integer?, T? iterator for a generic for loop
function Queue:iter()
	local nodes = self:nodes()
	return function()
		local index, node = nodes()
		if not node then
			return nil
		end
		return index, node.value
	end
end

---How far the node sits from the front of the queue
---Walks towards the front, so it costs the position it returns
---@generic T
---@param node insitu.queue.Node<T>
---@return integer? position 1 when the node is next to pop, nil when the node
---is not in this queue
function Queue:position(node)
	if node.removed then
		return nil
	end
	local steps = 1
	local walk = node
	while walk.prev do
		walk = walk.prev
		steps = steps + 1
	end
	-- the walk ends at the front of whatever queue the node belongs to
	if walk ~= self.first then
		return nil
	end
	return steps
end

return Queue
