--
-- Module for tracking a collection of specific targets players have clubbed.
--
-- Part of the Worgen Cub Clubbing Club Official AddOn
-- Author: Aerthok - Defias Brotherhood EU
--
CLUBBINGCOLLECTION_GOLD_BORDER_COLOR = CreateColor(1, 0.675, 0.125)

local _, ns = ...
local WCCCAD = ns.WCCCAD
local ClubbingComp = WCCCAD:GetModule("WCCC_ClubbingCompetition")


local COMM_KEY_GUILDY_COLLECTED_ENTRY = "guildyCollectedNPC"

local collectionData =
{
    profile =
    {
        ---@class CollectedEntryData
        ---@field collectedTimestamp number @Timestamp when the entry was collected.
        ---
        ---@type table<number, CollectedEntryData>
        collection =
        {
            -- [unitID] = { collectedTimestamp = <timestamp> }
        }
    }
}

local ClubbingCollection = WCCCAD:CreateModule("WCCC_ClubbingCollection", collectionData)
LibStub("AceEvent-3.0"):Embed(ClubbingCollection)
ClubbingCollection.COLLECTION_UPDATED_EVENT = ClubbingCollection.moduleName .. "COLLECTION_UPDATED_EVENT"

ClubbingCollection.consts = {}
ClubbingCollection.consts.ZONE_ID_TYPE = {
    UIMAP = 0,
    INSTANCE = 1
}

function ClubbingCollection:InitializeModule()
    self:RegisterModuleSlashCommand("cc", self.CCCommand)
    self:RegisterModuleComm(COMM_KEY_GUILDY_COLLECTED_ENTRY, ClubbingCollection.OnGuildyCollectedEntryCommReceived)
    self:PrintDebugMessage("Clubbing Collection module loaded.")
end

function ClubbingCollection:OnEnable()
    self:RegisterMessage(ClubbingComp.UNIT_CLUBBED_EVENT, self.OnUnitClubbed, self)
end

function ClubbingCollection:OnDisable()
    self:UnregisterMessage(ClubbingComp.UNIT_CLUBBED_EVENT)
end

---
--- Generic chat command, opens the config panel when the wccc command is entered.
---
function ClubbingCollection:CCCommand(args)
    if args ~= nil and args[1] ~= nil then
        if args[1] == "info" or args[1] == "settings" then
            self.UI:Show()
        end
        return
    end
    self.CollectionUI:Show()
end

---region Data Accessors
---
--- @returns static collections DB
---
function ClubbingCollection:GetCollectionEntries()
    return self.CollectionEntries
end

---
--- @returns number Total collection entries in the DB.
---
ClubbingCollection.totalEntries = nil
function ClubbingCollection:GetTotalCollectionEntries()
    if self.totalEntries == nil then
        self.totalEntries = 0
        for _,_ in pairs(self:GetCollectionEntries()) do
            self.totalEntries = self.totalEntries + 1
        end
    end
    return self.totalEntries
end

---
--- @returns number Total entries collected by the local player.
---
function ClubbingCollection:GetTotalEntriesCollected()
    local collectedEntries = 0
    for _, collectionEntry in pairs(self:GetCollectionEntries()) do
        if self:IsCollected(collectionEntry.unitID) then
            collectedEntries = collectedEntries + 1
        end
    end
    return collectedEntries
end
---
--- @returns CollectionEntry|nil collection entry for the unit if one exists.
---
function ClubbingCollection:GetCollectionEntryForUnit(unit)
    local entry = self:GetCollectionEntries()[unit]
    if entry then return entry end
    return self:GetCollectionEntries()[ns.utils.GetUnitID(unit)]
end

---
--- @returns table<CollectionEntry> collection entries for the zone if any exist.
---
function ClubbingCollection:GetZoneCollectionEntries(zoneEntry)
    local entries = {}
    for _, collectionEntry in pairs(self:GetCollectionEntries()) do
        if zoneEntry == nil then
            tinsert(entries, collectionEntry)
        elseif self:EntryHasZone(collectionEntry, zoneEntry) then
            tinsert(entries, collectionEntry)
        end
    end
    return entries
end

---
--- @return CollectedEntryData|nil collected data for the entry or nil if it hasn't been collected.
---
function ClubbingCollection:GetCollectedEntryData(unitID)
    return self.moduleDB.collection[unitID]
end

---
--- @return boolean True if the specified unit has been collected by the player.
---
function ClubbingCollection:IsCollected(unitID)
    return self:GetCollectedEntryData(unitID) ~= nil
end

---
--- @return boolean true if the specified zone entries are equal in content. i.e. refer to the same zone.
---
function ClubbingCollection:ZoneEntryEquals(zoneEntryA, zoneEntryB)
    if zoneEntryA == nil and zoneEntryB == nil then
        return true
    end
    if zoneEntryA == nil or zoneEntryB == nil then
        return false
    end
    return zoneEntryA.type == zoneEntryB.type and zoneEntryA.id == zoneEntryB.id
end

---
--- @return boolean true if the collection entry has a zone that matches the zone entry.
---
function ClubbingCollection:EntryHasZone(collectionEntry, zoneEntry)
    for _, collectionEntryZone in pairs(collectionEntry.zones) do
        if self:ZoneEntryEquals(collectionEntryZone, zoneEntry) then
            return true
        end
    end
    return false
end

---
--- @return string Player facing name for a zone entry.
---
function ClubbingCollection:GetZoneEntryName(zoneEntry)
    if not zoneEntry then
        return "Unknown"
    end
    if zoneEntry.type == ClubbingCollection.consts.ZONE_ID_TYPE.UIMAP then
        return C_Map.GetMapInfo(zoneEntry.id).name
    elseif zoneEntry.type == ClubbingCollection.consts.ZONE_ID_TYPE.INSTANCE then
        return GetRealZoneText(zoneEntry.id)
    end
    return "Unknown"
end
---endregion


function ClubbingCollection:OnUnitClubbed(event, unit)
    local collectionEntry = self:GetCollectionEntryForUnit(unit)
    if not collectionEntry then return end

    if self:IsCollected(collectionEntry.unitID) then
        return
    end

    if not self:CanCollectUnit(collectionEntry, unit) then
        -- TODO: If this becomes a regular occurrence, come up with a nice succinct way of showing the requirements here as well.
        WCCCAD.UI:PrintAddOnMessage("That target is certainly worthy, but you don't meet the requirements.")
        return
    end

    -- We can collect it!
    self:SetEntryCollected(collectionEntry)
end

---
--- Sets a CollectionEntry as collected at the current time and dispatches relevant messages.
---
function ClubbingCollection:SetEntryCollected(collectionEntry)
    if not collectionEntry then return end
    if self:IsCollected(collectionEntry.unitID) then return end
    self.moduleDB.collection[collectionEntry.unitID] =
    {
        collectedTimestamp = GetServerTime()
    }

    WCCCAD.UI:PrintAddOnMessage(format("Congratulations! You've added %s to your collection!", collectionEntry.targetName))
    local data =
    {
        unitID = collectionEntry.unitID,
        targetName = collectionEntry.targetName,
        playerName = ns.utils.GetPlayerFacingName("player"),
        totalCollected = self:GetTotalEntriesCollected(),
    }
    self:SendMessage(self.COLLECTION_UPDATED_EVENT)
    self:SendModuleComm(COMM_KEY_GUILDY_COLLECTED_ENTRY, data, ns.consts.CHAT_CHANNEL.GUILD)
    PlaySound(12891)
    ClubbingCollectionAlertSystem:AddAlert(collectionEntry.unitID)
    self.CollectionUI:Refresh()
end

function ClubbingCollection:OnGuildyCollectedEntryCommReceived(data)
    local totalEntries = self:GetTotalCollectionEntries()
    local message = ""
    -- Only show the name if this player has also collected it to avoid spoilers.
    if self:IsCollected(data.unitID) == true then
        message = format("%s has added %s to their Clubbing Collection! (%i/%i)", data.playerName, data.targetName, data.totalCollected, totalEntries)
    else
        message = format("%s has added an entry to their Clubbing Collection! (%i/%i)", data.playerName, data.totalCollected, totalEntries)
    end
    WCCCAD.UI:PrintAddOnMessage(message, ns.consts.MSG_TYPE.GUILD)
    if data.totalCollected >= totalEntries then
        WCCCAD.UI:PrintAddOnMessage(format("%s has completed their Clubbing Collection!", data.playerName), ns.consts.MSG_TYPE.GUILD)
    end
end

---
--- Returns true if the player meets the requirements for the specified collection.
--- @param unit string Unit in focus. Usually "target".
--- @param collectionEntry CollectionEntry Collection entry the unit belongs to obtained via GetCollectionEntryForUnit
---
function ClubbingCollection:CanCollectUnit(collectionEntry, unit)
    if not collectionEntry then return false end

    if UnitPlayerControlled(unit) == true then
        return false
    end

    local unitLevel = UnitLevel(unit)

    local restrictions = collectionEntry.restrictions
    if not restrictions then
        return true
    end

    -- Min level
    if restrictions.minLevel ~= nil and unitLevel > 0 and unitLevel < restrictions.minLevel then
        return false
    end
    -- Max level
    if restrictions.maxLevel ~= nil and unitLevel > 0 and unitLevel > restrictions.maxLevel then
        return false
    end
    -- Zone
    if #collectionEntry.zones > 0 then
        local uiMapZone = {
            id = C_Map.GetBestMapForUnit("player"),
            type = ClubbingCollection.consts.ZONE_ID_TYPE.UIMAP
        }
        local _,_,_,_,_,_,_,instanceID = GetInstanceInfo()
        local instanceZone = {
            id = instanceID,
            type = ClubbingCollection.consts.ZONE_ID_TYPE.INSTANCE
        }
        if not self:EntryHasZone(collectionEntry, uiMapZone) and not self:EntryHasZone(collectionEntry, instanceZone) then
            return false
        end
    end
    -- Dynamic restrictions
    if restrictions.bespokeCondition ~= nil and not restrictions.bespokeCondition() then
        return false
    end

    return true
end