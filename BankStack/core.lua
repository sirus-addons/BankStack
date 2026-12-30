BankStack = LibStub("AceAddon-3.0"):NewAddon("BankStack", "AceEvent-3.0")
local core = BankStack
local L = LibStub("AceLocale-3.0"):GetLocale("BankStack")
core.L = L

local debugf = tekDebug and tekDebug:GetFrame("BankStack")
local function Debug(...) if debugf then debugf:AddMessage(string.join(", ", tostringall(...))) end end
core.Debug = Debug

--Bindings locales:
BINDING_HEADER_BANKSTACK_HEAD = L['BINDING_HEADER_BANKSTACK_HEAD']
BINDING_NAME_BANKSTACK = L['BINDING_NAME_BANKSTACK']
BINDING_NAME_COMPRESS = L['BINDING_NAME_COMPRESS']
BINDING_NAME_BAGSORT = L['BINDING_NAME_BAGSORT']

function core:EnsureReagentSortBinding()
	local binds = self.db and self.db.fubar_keybinds
	if not binds then return end
	for _, action in pairs(binds) do
		if action == "sortreagent" then
			return
		end
	end
	if binds["CTRL-SHIFT-BUTTON1"] == nil then
		binds["CTRL-SHIFT-BUTTON1"] = "sortreagent"
	end
end

function core:OnInitialize()
	local oldDB
	if BankStackDB and not BankStackDB.profileKeys then
		-- upgrade the database!
		oldDB = BankStackDB
		BankStackDB = nil
	end
	
	self.db_object = LibStub("AceDB-3.0"):New("BankStackDB", {
		profile = {
			verbosity = 1,
			junk = true,
			soul = true,
			conjured = false,
			soulbound = true,
			ignore = {},
			groups = {},
			fubar_keybinds={
				['BUTTON1'] = 'sortbags',
				['ALT-BUTTON1'] = 'sortbank',
				['CTRL-BUTTON1'] = 'compressbags',
				['ALT-CTRL-BUTTON1'] = 'compressbank',
				['SHIFT-BUTTON1'] = 'stackbank',
				['ALT-SHIFT-BUTTON1'] = 'stackbags',
				['CTRL-SHIFT-BUTTON1'] = 'sortreagent',
				['ALT-CTRL-SHIFT-BUTTON1'] = false,
			},
			conservative_guild = true,
		},
	}, "Default")
	self.db = self.db_object.profile
	local function refresh()
		self.db = self.db_object.profile
		if self.running then self.StopStacking(L.aborted) end
		self:EnsureReagentSortBinding()
	end
	for _, event in ipairs({"OnProfileChanged", "OnProfileCopied", "OnProfileReset"}) do
		self.db_object.RegisterCallback(self, event, refresh)
	end

	if oldDB then
		local function copy(from, to)
			for k,v in pairs(from) do
				if type(v) == 'table' then
					to[k] = copy(v, type(to[k]) == 'table' and to[k] or {})
				else
					to[k] = v
				end
			end
			return to
		end
		copy(oldDB, self.db)
	end

	self:EnsureReagentSortBinding()

	if self.setup_config then
		self.setup_config()
	end

	self:RegisterEvent("BANKFRAME_OPENED")
	self:RegisterEvent("BANKFRAME_CLOSED")
	self:RegisterEvent("GUILDBANKFRAME_OPENED")
	self:RegisterEvent("GUILDBANKFRAME_CLOSED")
	self:RegisterEvent("GUILDBANKBAGSLOTS_CHANGED")
end

local frame = CreateFrame("Frame")
local t, WAIT_TIME = 0, 0.05
frame:SetScript("OnUpdate", function(frame, time_since_last)
	if InCombatLockdown() then return core.StopStacking(L.aborted) end
	if (core.bankrequired and not core.bank_open) or (core.guildbankrequired and not core.guild_bank_open) then
		return core.StopStacking(L.at_bank)
	end
	t = t + (time_since_last or 0.01)
	if t > WAIT_TIME then
		t = 0
		core.DoMoves()
	end
end)
frame:Hide() -- stops OnUpdate from running

core.frame = frame

--Inner workings:
function core.announce(level, message, r, g, b)
	if level > core.db.verbosity then return end
	DEFAULT_CHAT_FRAME:AddMessage(message, r, g, b)
end

-- http://wowwiki.com/API_TYPE_bagID
local bank_bags = {BANK_CONTAINER}
for i = NUM_BAG_SLOTS+1, NUM_BAG_SLOTS+NUM_BANKBAGSLOTS do
	table.insert(bank_bags, i)
end
core.bank_bags = bank_bags
local reagent_bags = {REAGENTBANK_CONTAINER}
core.reagent_bags = reagent_bags
local player_bags = {}
for i = 0, NUM_BAG_SLOTS do
	table.insert(player_bags, i)
end
core.player_bags = player_bags
local all_bags = {BANK_CONTAINER}
for i = 0, NUM_BAG_SLOTS + NUM_BANKBAGSLOTS do
	table.insert(all_bags, i)
end
core.all_bags = all_bags
local guild = {}
for i = 1, MAX_GUILDBANK_TABS do guild[i] = 50 + i end
core.guild = guild
local all_bags_with_guild = {}
for _,bag in ipairs(all_bags) do table.insert(all_bags_with_guild, bag) end
for _,bag in ipairs(guild) do table.insert(all_bags_with_guild, bag) end
for _,bag in ipairs(reagent_bags) do table.insert(all_bags_with_guild, bag) end
core.all_bags_with_guild = all_bags_with_guild

local function is_valid_bag(bagid)
	return type(bagid) == "number" and bagid % 1 == 0 and
		(bagid == BANK_CONTAINER or bagid == REAGENTBANK_CONTAINER or (bagid >= 0 and bagid <= NUM_BAG_SLOTS+NUM_BANKBAGSLOTS))
end
core.is_valid_bag = is_valid_bag
local function is_bank_bag(bagid)
	return is_valid_bag(bagid) and (bagid == BANK_CONTAINER or bagid == REAGENTBANK_CONTAINER or bagid > NUM_BAG_SLOTS)
end
core.is_bank_bag = is_bank_bag
local function is_guild_bank_bag(bagid)
	-- Note that this is an artificial slot id, which we're using internally to trigger usage of guild bank functions.
	return type(bagid) == "number" and bagid % 1 == 0 and bagid > 50 and bagid <= 50 + MAX_GUILDBANK_TABS
end
core.is_guild_bank_bag = is_guild_bank_bag

local core_groups = {
	bank = bank_bags,
	bags = player_bags,
	all = all_bags,
	guild = guild,
	reagent = reagent_bags,
}
for i, bag in ipairs(guild) do core_groups["guild"..i] = {bag} end
core.groups = core_groups
function core.get_group(id)
	if id == "bank" and core.guild_bank_open then
		local tab = GetCurrentGuildBankTab()
		if tab and tab > 0 then
			return core_groups["guild" .. tab]
		end
	end
	return core_groups[id] or core.db.groups[id]
end
function core.contains_bank_bag(group)
	for _,bag in ipairs(group) do
		if is_bank_bag(bag) then return true end
	end
end
function core.contains_guild_bank_bag(group)
	for _,bag in ipairs(group) do
		if is_guild_bank_bag(bag) then return true end
	end
end

local function excluded(bag)
	if bag == 0 then return C_Container.GetBackpackAutosortDisabled() end
	return bag ~= REAGENTBANK_CONTAINER and not is_guild_bank_bag(bag)
		and C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.DisableAutoSort)
end

function core.SortingBags(bags)
	core.sorting = true
	local active = {}
	for _, bag in ipairs(bags) do
		if not excluded(bag) and (not is_guild_bank_bag(bag) or core.GetNumSlots(bag, "both") > 0) then
			active[#active+1] = bag
		end
	end
	return active
end

local function reagentLocked(slot)
	return IsInventoryItemLocked(ReagentBankButtonIDToInvSlotID(slot))
end

local function cursorBusy()
	if GetCursorInfo() or CursorHasItem() or (GetCursorMoney() or 0) > 0 then return true end
	if core.bank_open and IsReagentBankUnlocked() then
		for slot = 1, GetContainerNumSlots(REAGENTBANK_CONTAINER) do
			if reagentLocked(slot) then return true end
		end
	end
	return false
end

local withdrawals = {}

function core.CanStart()
	if core.running then
		core.announce(0, L.already_running, 1, 0, 0)
		return false
	end
	wipe(withdrawals)
	core.bankrequired, core.guildbankrequired, core.sorting = false, false, false
	if InCombatLockdown() or SpellIsTargeting() or cursorBusy() then
		core.announce(0, L.aborted, 1, 0, 0)
		return false
	end
	return true
end

function core.check_for_banks(bags, role)
	local seen = {}
	for _, bag in ipairs(bags) do
		if seen[bag] or not (is_valid_bag(bag) or is_guild_bank_bag(bag)) then
			core.announce(0, string.format(L.invalid_bag, tostring(bag)), 1, 0, 0)
			return true
		end
		seen[bag] = true
		if bag == REAGENTBANK_CONTAINER and (not core.bank_open or not IsReagentBankUnlocked() or (GetContainerNumSlots(bag) or 0) <= 0) then
			core.announce(0, L.at_bank, 1, 0, 0)
			return true
		end
	end
	--Check {bags} to see if any of them are in the bank / guild bank.  Print a warning if they are.
	if core.contains_bank_bag(bags) then
		if not core.bank_open then
			core.announce(0, L.at_bank, 1, 0, 0)
			return true
		end
		core.bankrequired = true
	end
	if core.contains_guild_bank_bag(bags) then
		if not core.guild_bank_open then
			core.announce(0, L.at_bank, 1, 0, 0)
			return true
		end
		if #bags == 1 and core.GetNumSlots(bags[1], role or "both") == 0 then
			core.announce(0, string.format(L.guild_denied, bags[1] - 50), 1, 0, 0)
			return true
		end
		core.guildbankrequired = true
	end
end

do
	local tooltip
	function core.CheckTooltipFor(bag, slot, text)
		if not tooltip then
			tooltip = CreateFrame("GameTooltip", "BankStackTooltip", nil, "GameTooltipTemplate")
			tooltip:SetOwner(UIParent, "ANCHOR_NONE")
			--core.tooltip = tooltip
		end
		tooltip:ClearLines()
		if slot and not bag then
			-- just showing tooltip for an itemid
			-- uses rather innocent checking so that slot can be a link or an itemid
			local link = tostring(slot) -- so that ":match" is guaranteed to be okay
			if not link:match("item:") then
				link = "item:"..link
			end
			tooltip:SetHyperlink(link)
		elseif is_guild_bank_bag(bag) then
			tooltip:SetGuildBankItem(bag-50, slot)
		else
			tooltip:SetBagItem(bag, slot)
		end
		local title = BankStackTooltipTextLeft1 and BankStackTooltipTextLeft1:GetText()
		if not title or title == "" or title == RETRIEVING_ITEM_INFO or not text then return nil end
		for i=2, tooltip:NumLines() do
			local left = _G["BankStackTooltipTextLeft"..i]
			--local right = _G["BankStackTooltipTextRight"..i]
			if left and left:IsShown() and string.find(left:GetText() or "", text, 1, true) then return true end
			--if right and right:IsShown() and string.match(right:GetText(), text) then return true end
		end
		return false
	end
end

local function encode_bagslot(bag, slot) return (bag*100) + slot end
local function decode_bagslot(int) return math.floor(int/100), int % 100 end
local function encode_move(source, target) return (source*10000)+target end
local function decode_move(move)
	local s = math.floor(move/10000)
	local t = move%10000
	s = (t>9000) and (s+1) or s
	t = (t>9000) and (t-10000) or t
	return s, t
end
local function link_to_id(link) return link and tonumber(string.match(link, "item:(%d+)")) end -- "item" because we only care about items, duh
core.encode_bagslot = encode_bagslot
core.decode_bagslot = decode_bagslot
core.encode_move = encode_move
core.decode_move = decode_move
core.link_to_id = link_to_id

function core.IterateBags(baglist, reverse, role)
	local step = reverse and -1 or 1
	local index = reverse and #baglist + 1 or 0
	local bag, slot, slots
	local n = 0
	return function()
		while not bag or slot < 1 or slot > slots do
			index = index + step
			bag = baglist[index]
			if not bag then return end
			slots = core.GetNumSlots(bag, role)
			slot = reverse and slots or 1
		end
		n = n + 1
		local current = slot
		slot = slot + step
		return n, bag, current
	end
end

-- Wrapper functions to allow for pretending that the guild bank and bags are the same.
function core.GetNumSlots(bag, role)
	if is_guild_bank_bag(bag) then
		local tab = bag - 50
		if not core.guild_bank_open or tab > (GetNumGuildBankTabs() or 0) then return 0 end
		local name, icon, view, deposit, limit, remaining = GetGuildBankTabInfo(tab)
		if not name or (view ~= true and view ~= 1) then return 0 end
		deposit = deposit == true or deposit == 1
		local withdraw = type(limit) == "number" and limit ~= 0 and type(remaining) == "number" and remaining ~= 0
		if withdraw and remaining > 0 then
			withdrawals[bag] = math.min(withdrawals[bag] or remaining, remaining)
		end
		withdraw = withdraw and withdrawals[bag] ~= 0
		if role == "withdraw" and not withdraw then return 0 end
		if role == "both" and not (withdraw and deposit) then return 0 end
		if (role == "deposit" or not role) and not deposit then return 0 end
		return MAX_GUILDBANK_SLOTS_PER_TAB or 98
	end
	if not is_valid_bag(bag) or (is_bank_bag(bag) and not core.bank_open) then return 0 end
	if bag == REAGENTBANK_CONTAINER and not IsReagentBankUnlocked() then return 0 end
	return GetContainerNumSlots(bag) or 0
end

function core.GetItemInfo(bag, slot)
	if is_guild_bank_bag(bag) then
		local tab = bag - 50
		return GetGuildBankItemInfo(tab, slot)
	else
		return GetContainerItemInfo(bag, slot)
	end
end

function core.GetItemLink(bag, slot)
	if is_guild_bank_bag(bag) then
		local tab = bag - 50
		return GetGuildBankItemLink(tab, slot)
	else
		return GetContainerItemLink(bag, slot)
	end
end

function core.PickupItem(bag, slot)
	if is_guild_bank_bag(bag) then
		local tab = bag - 50
		return PickupGuildBankItem(tab, slot)
	else
		return PickupContainerItem(bag, slot)
	end
end

function core.SplitItem(bag, slot, amount)
	if is_guild_bank_bag(bag) then
		local tab = bag - 50
		return SplitGuildBankItem(tab, slot, amount)
	else
		return SplitContainerItem(bag, slot, amount)
	end
end

function core.CanItemGoInBag(item, bag, from_bag, from_slot)
	if bag == REAGENTBANK_CONTAINER then
		local itemID = item
		if type(itemID) == "string" then
			itemID = tonumber(string.match(itemID, "item:(%d+)"))
		end
		return itemID and IsReagentBankUnlocked() and IsReagentItem(itemID) or false
	end
	if is_guild_bank_bag(bag) then
		-- almost anything can go in a guild bank... apart from:
		local tip_bag, tip_slot = from_bag or false, from_slot or item
		if
			core.CheckTooltipFor(tip_bag, tip_slot, ITEM_SOULBOUND) ~= false
			or
			core.CheckTooltipFor(tip_bag, tip_slot, ITEM_CONJURED) ~= false
			or
			core.CheckTooltipFor(tip_bag, tip_slot, ITEM_BIND_QUEST) ~= false
		then
			return false
		end
		return true
	end
	-- since we now know this isn't a guild bank we can just use the bag id provided
	local item_family = GetItemFamily(item) or 0
	if item_family > 0 then
		-- if the item is a profession bag, this will actually be the bag_family, and it should be zero
		local equip_slot = select(9, GetItemInfo(item))
		if equip_slot == "INVTYPE_BAG" then
			item_family = 1
		end
	end
	local bag_family = select(2, GetContainerNumFreeSlots(bag))
	return bag_family == 0 or (bag_family and bit.band(item_family, bag_family) > 0) or false
end

--Respond to events:
function core:BANKFRAME_OPENED()
	core.bank_open = true
end
function core:BANKFRAME_CLOSED()
	core.bank_open = false
	if core.running and core.bankrequired then core.StopStacking(L.at_bank) end
end
local guildReady = {}
function core:GUILDBANKBAGSLOTS_CHANGED(event, tab)
	if not core.guild_bank_open then return end
	if type(tab) ~= "number" then tab = GetCurrentGuildBankTab() end
	if tab and tab > 0 then guildReady[tab] = true end
end
function core:GUILDBANKFRAME_OPENED()
	wipe(guildReady)
	core.guild_bank_open = true
	Debug("GUILDBANKFRAME_OPENED")
end
function core:GUILDBANKFRAME_CLOSED()
	core.guild_bank_open = false
	wipe(guildReady)
	if core.running and core.guildbankrequired then core.StopStacking(L.at_bank) end
	Debug("GUILDBANKFRAME_CLOSED")
end

local moves = {--[[encode_move(encode_bagslot(),encode_bagslot(target)),. ..--]]}
core.moves = moves

local bag_ids = {}
local bag_stacks = {}
local bag_maxstacks = {}
local items = {}

local function variant(link, stackable)
	if type(link) ~= "string" then return end
	local key = link:match("|H(item:[^|]+)|h") or link:match("^(item:[^|]+)$")
	if not key then return end
	if stackable then
		local id, enchant, a, b, c, d, suffix, unique, level, reforge, upgrade, extra = strsplit(":", key:sub(6))
		if not extra and not (table.concat({enchant or "", a or "", b or "", c or "", d or "",
			suffix or "", reforge or "", upgrade or ""}):find("[^0]")) then
			return "item:" .. id
		end
	end
	return key
end

function core.SameVariant(source, target)
	return items[source] and items[target] and items[source].key == items[target].key
end

function core.Variant(key)
	return items[key] and items[key].key
end

function core.OriginalSlot(key)
	return items[key].origin
end

local function readSlot(bag, slot)
	local texture, amount, locked = core.GetItemInfo(bag, slot)
	if locked or (bag == REAGENTBANK_CONTAINER and reagentLocked(slot)) then return false end
	local guild = is_guild_bank_bag(bag)
	local link = core.GetItemLink(bag, slot)
	local id = link_to_id(link)
	local currentID = not guild and GetContainerItemID(bag, slot)
	if not id then
		if texture or link or currentID or (amount and amount > 0) then return false end
		return nil
	end
	if not guild and currentID ~= id then return false end
	if not texture or not amount or amount < 1 then return false end
	local name, _, quality, level, _, _, _, limit = GetItemInfo(id)
	if not name or not quality or quality < 0 or not level or not limit or limit < 1 then return false end
	local key = variant(link, limit > 1)
	if not key then return false end
	local instance
	if not guild and bag ~= REAGENTBANK_CONTAINER then
		instance = GetContainerItemGUID(bag, slot)
		if (bag >= 0 and bag <= NUM_BAG_SLOTS and not instance) or (instance and IsItemLockedByGUID(instance)) then return false end
	end
	return {id = id, key = key, instance = instance, limit = limit, origin = encode_bagslot(bag, slot)}, amount
end
core.bag_ids, core.bag_stacks, core.bag_maxstacks = bag_ids, bag_stacks, bag_maxstacks
local function update_location(from, to)
	-- When I move something from (3,12) to (0,1), the contents of (0,1) are now in (3,12).
	-- Therefore if I find later that I need to move something from (0,1), I actually need to move whatever wound up in (3,12).
	-- This function updates the various cache tables to reflect current locations.
	if core.SameVariant(from, to) and bag_stacks[to] < bag_maxstacks[to] then
		-- If they're the same type we might have to deal with stacking.
		local stack_size = bag_maxstacks[to]
		if (bag_stacks[to] + bag_stacks[from]) > stack_size then
			-- only some of the items have been moved, since the total is greater than the stack size
			bag_stacks[from] = bag_stacks[from] - (stack_size - bag_stacks[to])
			bag_stacks[to] = stack_size
		else
			-- from is empty, since everything in it has been moved
			bag_stacks[to] = bag_stacks[to] + bag_stacks[from]
			bag_stacks[from] = nil
			bag_ids[from] = nil
			items[from] = nil
			bag_maxstacks[from] = nil
		end
	else
		items[from], items[to] = items[to], items[from]
		bag_ids[from], bag_ids[to] = bag_ids[to], bag_ids[from]
		bag_stacks[from], bag_stacks[to] = bag_stacks[to], bag_stacks[from]
		bag_maxstacks[from], bag_maxstacks[to] = bag_maxstacks[to], bag_maxstacks[from]
	end
end
local planned = {}
local pending, lastProgress

function core.ScanBags(...)
	wipe(items)
	wipe(bag_ids)
	wipe(bag_stacks)
	wipe(bag_maxstacks)
	local scanned = {}
	for index = 1, select("#", ...) do
		local bags = select(index, ...)
		for _, bag in ipairs(bags) do
			if not scanned[bag] then
				scanned[bag] = true
				local slots = core.GetNumSlots(bag, "scan")
				if slots >= 100 then core.StopStacking(L.confused) return false end
				if slots > 0 and is_guild_bank_bag(bag) and not guildReady[bag - 50] then
					QueryGuildBankTab(bag - 50)
					core.StopStacking(string.format(L.guild_pending, bag - 50))
					return false
				end
				for slot = 1, slots do
					local item, count = readSlot(bag, slot)
					if item == false then
						core.StopStacking(L.confused)
						return false
					end
					if item then
						local key = encode_bagslot(bag, slot)
						items[key] = item
						bag_ids[key], bag_stacks[key], bag_maxstacks[key] = item.id, count, item.limit
					end
				end
			end
		end
	end
	return true
end

function core.AddMove(source, destination)
	local move = {
		source = source, target = destination,
		sourceItem = items[source], sourceCount = bag_stacks[source],
		targetItem = items[destination], targetCount = bag_stacks[destination],
	}
	update_location(source, destination)
	move.fromItem, move.fromCount = items[source], bag_stacks[source]
	move.toItem, move.toCount = items[destination], bag_stacks[destination]
	table.insert(planned, 1, move)
	table.insert(moves, 1, encode_move(source, destination))
end

local function matches(key, expected, amount)
	local bag, slot = decode_bagslot(key)
	local current, count = readSlot(bag, slot)
	if current == false then return nil end
	if not expected then return current == nil end
	if not current or count ~= amount or current.key ~= expected.key or current.limit ~= expected.limit then return false end
	if not is_guild_bank_bag(bag) and bag ~= REAGENTBANK_CONTAINER then
		if expected.instance and current.instance ~= expected.instance then return false end
		if not expected.instance then expected.instance = current.instance end
	end
	return true
end

local function holding(key, item)
	local kind, id, link = GetCursorInfo()
	local bag, slot = decode_bagslot(key)
	if kind == "item" then
		if id ~= item.id or (link and variant(link, item.limit > 1) ~= item.key) then return false end
		if item.instance then
			local location = C_Cursor.GetCursorItem()
			if location and C_Item.GetItemGUID(location) ~= item.instance then return false end
		end
		return true
	end
	if bag == REAGENTBANK_CONTAINER then
		return (not kind or kind == "reagentbank") and reagentLocked(slot)
	end
	if is_guild_bank_bag(bag) and (not kind or kind == "guildbank" or kind == "guildbankitem") then
		return select(3, core.GetItemInfo(bag, slot)) and variant(core.GetItemLink(bag, slot), item.limit > 1) == item.key
	end
	return false
end

function core.DoMoves()
	if not core.running then return end
	if InCombatLockdown() or SpellIsTargeting() then return core.StopStacking(L.aborted) end
	if GetTime() - lastProgress > 5 then return core.StopStacking(L.confused) end
	if pending then
		if GetCursorInfo() or CursorHasItem() then
			if holding(pending.source, pending.sourceItem) then return end
			return core.StopStacking(L.aborted)
		end
		if not matches(pending.source, pending.fromItem, pending.fromCount)
			or not matches(pending.target, pending.toItem, pending.toCount) then return end
		pending = nil
		lastProgress = GetTime()
	end
	if #moves == 0 then
		core.announce(1, L.complete, 1, 1, 1)
		return core.StopStacking()
	end
	local move = planned[#moves]
	local source = matches(move.source, move.sourceItem, move.sourceCount)
	local target = matches(move.target, move.targetItem, move.targetCount)
	if source == false or target == false then return core.StopStacking(L.confused) end
	if not source or not target then return end
	local sent = core.DoMove(moves[#moves], move)
	if not core.running or planned[#moves] ~= move then return end
	if not sent then return core.StopStacking(L.confused) end
	pending = table.remove(planned)
	table.remove(moves)
	lastProgress = GetTime()
	if core.dataobject then core.dataobject.text = string.format(L.to_move, #moves) end
end

function core.DoMove(move, plan)
	if not plan or InCombatLockdown() or SpellIsTargeting() or cursorBusy() then return false end
	local source, target = decode_move(move)
	if source ~= plan.source or target ~= plan.target then return false end
	local source_bag, source_slot = decode_bagslot(source)
	local target_bag, target_slot = decode_bagslot(target)
	local item, other = plan.sourceItem, plan.targetItem
	if not item or (other and other.id == item.id and item.limit > 1 and other.key ~= item.key) then return false end
	local merge = other and item.key == other.key and plan.targetCount < item.limit
	local function allowed()
		if not core.running or planned[#moves] ~= plan or InCombatLockdown() or SpellIsTargeting() then return false end
		if core.db.ignore[source] or core.db.ignore[target] then return false end
		if core.sorting and (excluded(source_bag) or excluded(target_bag)) then return false end
		if source_slot > core.GetNumSlots(source_bag, "withdraw") or target_slot > core.GetNumSlots(target_bag, "deposit") then return false end
		if other and not merge and (target_slot > core.GetNumSlots(target_bag, "withdraw")
			or source_slot > core.GetNumSlots(source_bag, "deposit")) then return false end
		return true
	end
	if not allowed() or not core.CanItemGoInBag(item.id, target_bag, source_bag, source_slot) then return false end
	if other and not merge and not core.CanItemGoInBag(other.id, source_bag, target_bag, target_slot) then return false end
	core.announce(2, string.format(L.moving, core.GetItemLink(source_bag, source_slot)), 1, 1, 1)
	if merge and plan.targetCount + plan.sourceCount > item.limit then
		core.SplitItem(source_bag, source_slot, item.limit - plan.targetCount)
	else
		core.PickupItem(source_bag, source_slot)
	end
	if not allowed() or not holding(source, item) or not matches(target, other, plan.targetCount) then return false end
	core.PickupItem(target_bag, target_slot)
	if (GetCursorInfo() or CursorHasItem()) and not holding(source, item) then
		if merge or not other or not allowed() or not holding(target, other) or not matches(source, nil) then return false end
		core.PickupItem(source_bag, source_slot)
	end
	if not core.running or planned[#moves] ~= plan then return false end
	if source_bag ~= target_bag then
		if withdrawals[source_bag] then withdrawals[source_bag] = withdrawals[source_bag] - 1 end
		if other and not merge and withdrawals[target_bag] then withdrawals[target_bag] = withdrawals[target_bag] - 1 end
	end
	if is_guild_bank_bag(source_bag) then QueryGuildBankTab(source_bag - 50) end
	if is_guild_bank_bag(target_bag) then QueryGuildBankTab(target_bag - 50) end
	return true
end

function core.StartStacking()
	wipe(items)
	wipe(bag_maxstacks)
	wipe(bag_stacks)
	wipe(bag_ids)
	pending, lastProgress = nil, GetTime()
	
	if #moves > 0 then
		core.running = true
		core.announce(1, string.format(L.to_move, #moves), 1, 1, 1)
		frame:Show()
	else
		core.announce(1, L.perfect, 1, 1, 1)
		core.StopStacking()
	end
end

function core.StopStacking(message)
	core.running = false
	core.sorting = false
	core.bankrequired = false
	core.guildbankrequired = false
	wipe(moves)
	wipe(planned)
	pending = nil
	frame:Hide()
	if core.dataobject then
		core.dataobject.text = core.dataobject.label
	end
	if message then
		core.announce(1, message, 1, 0, 0)
	end
end

do
	local safe = {
		[BANK_CONTAINER]=true,
		[0]=true,
	}
	function core.IsSpecialtyBag(bagid)
		if safe[bagid] or is_guild_bank_bag(bagid) or bagid == REAGENTBANK_CONTAINER then return false end
		local _, family = GetContainerNumFreeSlots(bagid)
		if not family or family == 0 then return false end
		return family
	end
end

