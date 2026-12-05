--
-- Part of the Worgen Cub Clubbing Club Official AddOn
-- Author: Aerthok - Defias Brotherhood EU
--
local _, ns = ...
local WCCCAD = ns.WCCCAD
local ClubbingComp = WCCCAD:GetModule("WCCC_ClubbingCompetition")
local ClubberPoints = WCCCAD:GetModule("WCCC_ClubberPoints")
local HBD = LibStub("HereBeDragons-2.0")

ClubbingComp.campfiresEnabled = WOW_PROJECT_ID == WOW_PROJECT_CAMELOT
local HIT_COOLDOWN = 15 * 60 -- 15 mins between hitting the same fire.

---
--- @returns string Corresponding campfire PvP type for the specified type from C_PvP.GetZonePVPInfo().
---   If no type is specific, will use the player's current zone info.
---   Use this for campfireHitDB keys.
---
function ClubbingComp:GetCampfirePVPType(zonePVPType)
    if not zonePVPType then
        zonePVPType = C_PvP.GetZonePVPInfo()
    end
    if self.CAMPFIRE_PVP_TYPES[zonePVPType] then
        return zonePVPType
    end
    return "default"
end

---
--- Checks the campfire hit table exists in the DB and creates it if not.
---
function ClubbingComp:CheckCampfireHitDB()
    if not self.moduleDB.campfireHitTable then
        self.moduleDB.campfireHitTable = {}
    end
end

---
--- Prunes past season entries from campfire hit DB and updates points.
---
function ClubbingComp:PruneCampfireHitDB(seasonStartTimestamp)
    self:CheckCampfireHitDB()
    local newDB = {}
    for pvpType, campfireData in pairs(self.moduleDB.campfireHitData) do
        newDB[pvpType] = {}
        for _, hitData in pairs(campfireData) do
            if hitData.hits ~= nil then
                local newSeasonPlayerHits = {}
                for _, hitTime in pairs(hitData.hits) do
                    if hitTime >= seasonStartTimestamp then
                        table.insert(newSeasonPlayerHits, hitTime)
                    end
                end
                hitData.hits = newSeasonPlayerHits
                if #hitData.hits > 0 then
                    table.insert(newDB[pvpType], hitData)
                    local playerScore = #hitData.hits * self:GetCampfireScore(pvpType)
                    ClubberPoints:AddPoints(playerScore)
                end
            end
        end
    end
    self.moduleDB.campfireHitData = newDB
    self:PrintDebugMessage("Pruned campfire hit table, new score: "..ClubberPoints:GetOwnScore())
end

---
--- @param pvpType string|nil Optional campfire PVP type to return the verb for. If omitted, the player's current zone will be used.
--- @returns number Score to give for clubbing a target at a campfire.
---
function ClubbingComp:GetCampfireScore(pvpType)
    if not ClubbingComp.campfiresEnabled then
        return 0
    end
    if not pvpType then
        pvpType = self:GetCampfirePVPType()
    end
    local data = self.CAMPFIRE_PVP_TYPES[pvpType]
    if not data then
        data = self.CAMPFIRE_PVP_TYPES["default"]
    end
    if data then
        return data.score
    end
    return 0
end

---
--- @param pvpType string|nil Optional campfire PVP type to return the verb for. If omitted, the player's current zone will be used.
--- @returns string Verb to use to describe how the player would be interacting with a campfire in a specific PvP zone.
---
function ClubbingComp:GetCampfireHitVerb(pvpType)
    if not pvpType then
        self:GetCampfirePVPType()
    end
    local data = self.CAMPFIRE_PVP_TYPES[pvpType]
    if not data then
        data = self.CAMPFIRE_PVP_TYPES["default"]
    end
    if data then
        return data.verb
    end
    return "claimed"
end

---
--- @returns A world position and instance ID to use for a campfire hit reference at the player's current position.
---
function ClubbingComp:GetCampfireHitPosition()
    local playerX, playerY, playerInstanceID = HBD:GetPlayerWorldPosition()
    playerX = floor(playerX)
    playerY = floor(playerY)
    return playerX, playerY, playerInstanceID
end

---
--- @returns Hit data for a campfire that was logged from a position within range, or nil if one wasn't found, and the index it was at, or nil if not applicable.
---
function ClubbingComp:GetCampfireHitDataInRange(pvpType, posX, posY, instanceID, range)
    self:CheckCampfireHitDB()
    if self.moduleDB.campfireHitTable[pvpType] == nil then
        return nil, nil
    end
    for i, hitData in ipairs(self.moduleDB.campfireHitTable[pvpType]) do
        if hitData.instanceID == instanceID then
            if HBD:GetWorldDistance(instanceID, posX, posY, hitData.worldX, hitData.worldY) <= range then
                return hitData, i
            end
        end
    end
    return nil, nil
end

function ClubbingComp:HasRecentlyHitNearbyCampfire()
    self:CheckCampfireHitDB()
    local pvpType = self:GetCampfirePVPType()
    -- If there's no entry, then it's a valid target!
    if self.moduleDB.campfireHitTable[pvpType] == nil then
        return false
    end

    -- Campfire nearby buff lasts for ~100 yards, so that'll be the radius.
    local posX, posY, instanceID = self:GetCampfireHitPosition()
    local campfireHitData = self:GetCampfireHitDataInRange(pvpType, posX, posY, instanceID, 200)
    if campfireHitData == nil or campfireHitData.hits == nil or #campfireHitData.hits == 0 then
        return false
    end

    -- Check current time and time the target was last hit.
    local lastHitTime = campfireHitData.hits[#campfireHitData.hits]
    if GetServerTime() > lastHitTime + HIT_COOLDOWN then
        return false
    end

    return true
end

function ClubbingComp:RegisterNearbyCampfireHit()
    self:CheckCampfireHitDB()
    local pvpType = self:GetCampfirePVPType()
    local posX, posY, instanceID = self:GetCampfireHitPosition()

    if self.moduleDB.campfireHitTable[pvpType] == nil then
        self.moduleDB.campfireHitTable[pvpType] = {}
    end

    -- Try to append to a nearby entry if possible.
    local campfireHitData, index = self:GetCampfireHitDataInRange(pvpType, posX, posY, instanceID, 5)
    if campfireHitData then
        table.insert(campfireHitData.hits, GetServerTime())
    else
        campfireHitData =
        {
            worldX = posX,
            worldY = posY,
            instanceID = instanceID,
            hits = {
                GetServerTime()
            }
        }
        table.insert(self.moduleDB.campfireHitTable[pvpType], campfireHitData)
    end
end

---
--- Get number of campfire hits for a PvP zone type. This is total scored hits, not unique hits.
---
function ClubbingComp:GetCampfireHitCount(pvpType)
    self:CheckCampfireHitDB()
    local campfireHitTable = self.moduleDB.campfireHitTable[pvpType]
    if campfireHitTable == nil then
        return 0
    end

    local hitCount = 0
    for _, v in pairs(campfireHitTable) do
        hitCount = hitCount + #v.hits
    end

    return hitCount
end

function ClubbingComp:SendGuildyClubbedCampfireComm()
    local playerName = ns.utils.GetPlayerFacingName("player")
    local playerLoc = C_Map.GetMapInfo(C_Map.GetBestMapForUnit("player")).name
    local pvpType = self:GetCampfirePVPType()
    local data =
    {
        pvpType = pvpType,
        playerName = playerName,
        playerLoc = playerLoc
    }

    self:SendModuleComm(ClubbingComp.COMM_KEY_GUILDY_CLUBBED_CAMPFIRE, data, ns.consts.CHAT_CHANNEL.GUILD)
end

function ClubbingComp:OnGuildyClubbedCampfireCommReceived(data)
    -- We may want to add a setting to disable them, same as for normal clubbing messages. See how it goes.
    local message = format("%s has %s a campsite in %s!", data.playerName, self:GetCampfireHitVerb(data.pvpType), data.playerLoc)
    WCCCAD.UI:PrintAddOnMessage(message, ns.consts.MSG_TYPE.GUILD)
end