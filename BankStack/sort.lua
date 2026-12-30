local core = BankStack
local L = core.L
local Debug = core.Debug

local link_to_id = core.link_to_id
local encode_bagslot = core.encode_bagslot
local decode_bagslot = core.decode_bagslot
local encode_move = core.encode_move
local moves = core.moves

local bagcache = {}
local bag_groups = {}
function core.SortBags(arg)
	if not core.CanStart() then return end
	for bags in (arg or ""):gmatch("[^%s]+") do
		bags = core.get_group(bags)
		if not bags then wipe(bag_groups) return core.announce(0, L.confused) end
		if bags then
			if core.check_for_banks(bags) then return wipe(bag_groups) end
			table.insert(bag_groups, core.SortingBags(bags))
		end
	end
	if #bag_groups == 0 then
		table.insert(bag_groups, core.SortingBags(core.player_bags))
	end
	if not core.ScanBags(unpack(bag_groups)) then return wipe(bag_groups) end
	for _, bags in ipairs(bag_groups) do
		for _, bag in ipairs(bags) do
			local bagtype = core.IsSpecialtyBag(bag)
			if not bagtype then bagtype = 'Normal' end
			if not bagcache[bagtype] then bagcache[bagtype] = {} end
			table.insert(bagcache[bagtype], bag)
		end
		for _, sorted_bags in pairs(bagcache) do
			core.Stack(sorted_bags, sorted_bags, core.is_partial)
		end
		for bagtype, sorted_bags in pairs(bagcache) do
			if bagtype ~= 'Normal' and bagcache['Normal'] then
				core.Stack(bagcache['Normal'], sorted_bags)
				core.Stack(bagcache['Normal'], bagcache['Normal'], core.is_partial)
				core.Fill(bagcache['Normal'], sorted_bags)
				core.Stack(bagcache['Normal'], sorted_bags)
			end
		end
		for _, sorted_bags in pairs(bagcache) do
			core.Sort(sorted_bags)
			wipe(sorted_bags)
		end
		wipe(bagcache)
	end
	wipe(bag_groups)
	core.StartStacking()
end

-- Sorting:
local inventory_slots = {
	INVTYPE_AMMO = 0,
	INVTYPE_HEAD = 1,
	INVTYPE_NECK = 2,
	INVTYPE_SHOULDER = 3,
	INVTYPE_BODY = 4,
	INVTYPE_CHEST = 5,
	INVTYPE_ROBE = 5,
	INVTYPE_WAIST = 6,
	INVTYPE_LEGS = 7,
	INVTYPE_FEET = 8,
	INVTYPE_WRIST = 9,
	INVTYPE_HAND = 10,
	INVTYPE_FINGER = 11,
	INVTYPE_TRINKET = 12,
	INVTYPE_CLOAK = 13,
	INVTYPE_WEAPON = 14,
	INVTYPE_SHIELD = 15,
	INVTYPE_2HWEAPON = 16,
	INVTYPE_WEAPONMAINHAND = 18,
	INVTYPE_WEAPONOFFHAND = 19,
	INVTYPE_HOLDABLE = 20,
	INVTYPE_RANGED = 21,
	INVTYPE_THROWN = 22,
	INVTYPE_RANGEDRIGHT = 23,
	INVTYPE_RELIC = 24,
	INVTYPE_TABARD = 25,
}
-- Sorting
local item_types
local item_subtypes
local function build_sort_order()
	item_types = {}
	item_subtypes = {}
	for i, itype in ipairs({GetAuctionItemClasses()}) do
		item_types[itype] = i
		item_subtypes[itype] = {}
		for ii, istype in ipairs({GetAuctionItemSubClasses(i)}) do
			item_subtypes[itype][istype] = ii
		end
	end
end

local bag_ids = core.bag_ids
local bag_stacks = core.bag_stacks
local bag_maxstacks = core.bag_maxstacks
local bag_soulbound = setmetatable({}, {__index = function(self, bagslot)
	local bag, slot = decode_bagslot(bagslot)
	local is_soulbound = core.CheckTooltipFor(bag, slot, ITEM_SOULBOUND) or false
	self[bagslot] = is_soulbound
	return is_soulbound
end,})
local bag_conjured = setmetatable({}, {__index = function(self, bagslot)
	local bag, slot = decode_bagslot(bagslot)
	local is_conjured = core.CheckTooltipFor(bag, slot, ITEM_CONJURED) or false
	self[bagslot] = is_conjured
	return is_conjured
end,})
local function soulbound(key)
	return bag_soulbound[core.OriginalSlot(key)]
end
local function conjured(key)
	return bag_conjured[core.OriginalSlot(key)]
end
local function sameGroup(a, b)
	return not (core.db.soulbound and soulbound(a) ~= soulbound(b))
		and not (core.db.conjured and conjured(a) ~= conjured(b))
end
local function prime_sort(a, b)
	local a_name, _, a_rarity, a_level, a_minLevel, a_type, a_subType, a_stackCount, a_equipLoc, a_texture = GetItemInfo(bag_ids[a])
	local b_name, _, b_rarity, b_level, b_minLevel, b_type, b_subType, b_stackCount, b_equipLoc, b_texture = GetItemInfo(bag_ids[b])
	if a_level == b_level then
		if a_name == b_name then return bag_ids[a] < bag_ids[b] end
		return a_name < b_name
	else
		return a_level > b_level
	end
end
local function default_sorter(a, b)
	-- a and b are from encode_bagslot
	-- note that "return a < b" would maintain the bag's state
	-- I'm certain this could be made to be more efficient
	local a_id = bag_ids[a]
	local b_id = bag_ids[b]
	
	-- is either slot empty?  If so, move it to the back.
	if (not a_id) or (not b_id) then return a_id end
	
	-- are they the same item?
	if a_id == b_id and sameGroup(a, b) then
		local a_count = bag_stacks[a]
		local b_count = bag_stacks[b]
		if a_count == b_count then
			-- maintain the original order
			return a < b
		else
			-- emptier stacks to the front
			return a_count < b_count
		end
	end
	
	-- Conjured items to the back?
	if core.db.conjured and conjured(a) ~= conjured(b) then
		if conjured(a) then return false end
		if conjured(b) then return true end
	end
	
	local a_name, _, a_rarity, a_level, a_minLevel, a_type, a_subType, a_stackCount, a_equipLoc, a_texture = GetItemInfo(a_id)
	local b_name, _, b_rarity, b_level, b_minLevel, b_type, b_subType, b_stackCount, b_equipLoc, b_texture = GetItemInfo(b_id)
	
	-- junk to the back?
	if core.db.junk and not (a_rarity == b_rarity) then
		if a_rarity == 0 then return false end
		if b_rarity == 0 then return true end
	end
	-- Soul shards to the back? (doesn't need equivalence testing, as that's covered above)
	if core.db.soul and a_id ~= b_id then
		if a_id == 6265 then return false end
		if b_id == 6265 then return true end
	end
	-- Soulbound items to the front?
	if core.db.soulbound and soulbound(a) ~= soulbound(b) then
		if soulbound(a) then return true end
		if soulbound(b) then return false end
	end
	
	-- are they the same type?
	if a_type == b_type then
		if a_rarity == b_rarity then
			if a_type == L.ARMOR or a_type == L.WEAPON then
				-- "or -1" because some things are classified as armor/weapon without being equipable; note Everlasting Underspore Frond
				local a_equipLoc = inventory_slots[a_equipLoc] or -1
				local b_equipLoc = inventory_slots[b_equipLoc] or -1
				if a_equipLoc == b_equipLoc then
					-- sort by level, then name
					return prime_sort(a, b)
				else
					return a_equipLoc < b_equipLoc
				end
			else
				if a_subType == b_subType then
					return prime_sort(a, b)
				else
					local subtypes = item_subtypes[a_type] or {}
					local i, j = subtypes[a_subType] or 99, subtypes[b_subType] or 99
					if i == j then return tostring(a_subType) < tostring(b_subType) end
					return i < j
				end
			end
		else
			return a_rarity > b_rarity
		end
	else
		local i, j = item_types[a_type] or 99, item_types[b_type] or 99
		if i == j then return tostring(a_type) < tostring(b_type) end
		return i < j
	end
end
local bag_sorted = {}

local function should_actually_move(source, destination)
	-- work out whether a move from source to destination actually makes sense to do
	
	-- skip it if...
	-- source and destination are the same
	if destination == source then return end
	-- nothing's in the source slot
	if not bag_ids[source] then return end
	-- slot contents are the same and stack sizes are the same
	if bag_ids[source] == bag_ids[destination] then
		if bag_maxstacks[source] > 1 or sameGroup(source, destination) then return end
	end
	
	-- go for it!
	return true
end

function core.Sort(bags, sorter)
	-- bags: table, e.g. {1,2,3,4}
	-- sorter: function or nil.  Passed to table.sort.
	if core.running then
		core.announce(0, L.already_running, 1, 0, 0)
		return
	end
	local reverse = not sorter and core.db.reverse
	sorter = sorter or default_sorter
	if not item_types then build_sort_order() end
	
	for _, bag, slot in core.IterateBags(bags, nil, "both") do
		--(you need withdraw *and* deposit permissions in the guild bank to move items within it)
		local bagslot = encode_bagslot(bag, slot)
		if (not core.db.ignore[bagslot]) then
			table.insert(bag_sorted, bagslot)
		end
	end
	
	table.sort(bag_sorted, sorter)
	local positions = {}
	for i, key in ipairs(bag_sorted) do positions[key] = i end
	local index = 1
	for _, bag, slot in core.IterateBags(bags, reverse, "both") do
		local destination = encode_bagslot(bag, slot)
		if not core.db.ignore[destination] then
			local source = bag_sorted[index]
			if source ~= destination then
				if should_actually_move(source, destination) then
					core.AddMove(source, destination)
				end
				local displaced = positions[destination]
				bag_sorted[index], bag_sorted[displaced] = destination, source
				positions[destination], positions[source] = index, displaced
			end
			index = index + 1
		end
	end
	if sorter == default_sorter then
		local first = {}
		for _, bag, slot in core.IterateBags(bags, reverse, "both") do
			local key = encode_bagslot(bag, slot)
			local variant = core.Variant(key)
			if variant and not core.db.ignore[key] then
				local target = first[variant]
				if not target then
					first[variant] = key
				elseif bag_stacks[key] < bag_stacks[target] and bag_stacks[target] == bag_maxstacks[target] then
					core.AddMove(key, target)
				end
			end
		end
	end
	wipe(bag_soulbound)
	wipe(bag_conjured)
	wipe(bag_sorted)
end

SlashCmdList["SORT"] = core.SortBags
SLASH_SORT1 = "/sort"
SLASH_SORT2 = "/sortbags"
