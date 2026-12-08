local combatLogFrame = CreateFrame("Frame")
combatLogFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
combatLogFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")

-- Единая функция срабатывания детектора шкатулки
local function TriggerSylvanasDetector(jokerName)
    local cur = GetTime()
    -- Защита от двойного срабатывания (если сработали оба события одновременно)
    if RAY_Engine.lastBoxTime and (cur - RAY_Engine.lastBoxTime) < 2.0 then return end

    RAY_Engine.lastBoxTime = cur
    local joker = jokerName or "Кто-то в рейде"
    RAY_Engine.sylvanasAlertActive = cur + 15.0
    RAY_Engine.sylvanasAlertPlayer = joker

    DEFAULT_CHAT_FRAME:AddMessage("|cff4ECCA3[RAY Детектор]:|r Обнаружена шкатулка Сильваны! Шутник: |cffFF7676" .. joker .. "|r")
    local msgText = "[RAY Детектор]: Игрок " .. joker .. " запустил Шкатулку Сильваны!"
    SendChatMessage(msgText, "RAID")
    if IsInGuild() then SendChatMessage(msgText, "OFFICER") end

    RAY_Engine.Engine_lastDbgHash = ""
    RAY_Engine.CheckAllAuras()
end

combatLogFrame:SetScript("OnEvent", function(self, event, ...)
    -- Способ 1: через событие применения заклинания юнитом
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, spellName = ...
        if RAY_Config and RAY_Config.boxHunterEnabled and spellName == "Плач высокорожденных" then
            local numRaid = GetNumRaidMembers and GetNumRaidMembers() or 0
            if numRaid == 0 then return end

            local inRaid = UnitInRaid and UnitInRaid(unit) or false
            if inRaid or unit == "player" then
                TriggerSylvanasDetector(UnitName(unit))
            end
        end
        return
    end

    local timestamp, subEvent, sourceGUID, sourceName, sourceFlags, destGUID, destName, destFlags, spellID, spellName = ...
    local playerGUID = UnitGUID("player")
    local curTime = GetTime()

    if RAY_Config and RAY_Config.radarEnabled then
        if sourceGUID == playerGUID or destGUID == playerGUID then
            if subEvent:find("AURA") or subEvent:find("CAST") or subEvent:find("SUMMON") then
                if spellID and spellName then
                    local spellLink = GetSpellLink(spellID) or string.format("|cff71d5ff|Hspell:%d|h[%s]|h|r", spellID, spellName)
                    local idLink = string.format("|cffFFD369|Hspell:%d|h[%d]|h|r", spellID, spellID)
                    print(string.format("|cff4ECCA3[RAY-Radar]:|r %s %s (Type: %s)", spellLink, idLink, subEvent))
                end
            end
        end
    end

    -- РЛ-Радар (отслеживание выбранных способностей по журналу боя)
    if RAY_Config and RAY_Config.enabled and RAY_Engine.radarLookup and spellName then
        if subEvent == "SPELL_CAST_SUCCESS" or subEvent == "SPELL_SUMMON" or subEvent == "SPELL_AURA_APPLIED" or subEvent == "SPELL_INTERRUPT" then
            local cleanLogSpell = RAY_Engine.CleanSpellName(spellName)
            local radarData = RAY_Engine.radarLookup[cleanLogSpell] or RAY_Engine.radarLookup[tostring(spellID)]
            if radarData then
                local numRaid = GetNumRaidMembers and GetNumRaidMembers() or 0
                if numRaid == 0 then return end
                local isRaidMember = sourceFlags and bit.band(sourceFlags, bit.bor(COMBATLOG_OBJECT_AFFILIATION_MINE, COMBATLOG_OBJECT_AFFILIATION_PARTY, COMBATLOG_OBJECT_AFFILIATION_RAID)) > 0
                if not isRaidMember then return end
                local inCombat = UnitAffectingCombat("player")
                if not radarData.onlyInCombat or inCombat then
                    local dur = tonumber(radarData.duration) or 5
                    if dur <= 0 then dur = 5 end

                    local casterDisplay = sourceName or "Неизвестно"
                    if sourceName and UnitExists(sourceName) then
                        local _, class = UnitClass(sourceName)
                        if class and RAID_CLASS_COLORS[class] then
                            local c = RAID_CLASS_COLORS[class]
                            casterDisplay = string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), sourceName)
                        end
                    end

                    local cleanDisplay = tostring(spellName):gsub("%s+[IVXLCDM]+%s*$", ""):gsub("%s*$", "")
                    local alertKey = cleanLogSpell .. "_" .. tostring(sourceGUID or "unknown")
                    RAY_Engine.activeRadarAlerts[alertKey] = {
                        endTime = curTime + dur,
                        casterText = casterDisplay,
                        spellName = cleanDisplay,
                        color = radarData.color or { r = 0.5, g = 0.95, b = 0.8 },
                        customSize = radarData.customSize or 24,
                        isOwnWindow = radarData.isOwnWindow == true,
                        configKey = radarData.name
                    }
                    RAY_Engine.Engine_lastDbgHash = ""
                    RAY_Engine.CheckAllAuras()
                end
            end
        end
    end

    -- Способ 2 (резервный): через журнал боя по ID 72007 (только рейд + галочка Box Detector)
    if subEvent == "SPELL_CAST_SUCCESS" and spellID == 72007 then
        if RAY_Config and RAY_Config.boxHunterEnabled then
            local numRaid = GetNumRaidMembers and GetNumRaidMembers() or 0
            if numRaid > 0 and sourceFlags then
                local raidMask = bit.bor(
                    COMBATLOG_OBJECT_AFFILIATION_MINE,
                    COMBATLOG_OBJECT_AFFILIATION_PARTY,
                    COMBATLOG_OBJECT_AFFILIATION_RAID
                )
                if bit.band(sourceFlags, raidMask) > 0 then
                    TriggerSylvanasDetector(sourceName)
                end
            end
        end
        return
    end

    if sourceGUID == playerGUID and (subEvent == "SPELL_CAST_SUCCESS" or subEvent == "SPELL_SUMMON") then
        local summonNameLower = spellName and spellName:lower() or ""
        if summonNameLower:find("тотем") or summonNameLower:find("totem") then
            return
        end
        local spellData = RAY_Engine.spellsLookup[summonNameLower]
        if spellData and spellData.isSummonObject then
            local duration = tonumber(spellData.alertTime) or 30
            if duration == 0 then duration = 30 end
            RAY_Engine.activeSummonAlerts["non_totem_summon" .. summonNameLower] = {
                endTime = curTime + duration,
                spellName = spellName,
                color = spellData.color or RAY_Engine.GetDefaultColor(),
                customSize = spellData.customSize or 24,
                isOwnWindow = spellData.isOwnWindow or false,
                configKey = spellData.name,
                isRealTotem = false
            }
            RAY_Engine.Engine_lastDbgHash = ""
            RAY_Engine.CheckAllAuras()
        end
    end

    if destGUID == playerGUID and subEvent == "SPELL_AURA_APPLIED" then
        local currentSpec = GetActiveTalentGroup() or 1
        if RAY_Config and RAY_Config.specSettings and RAY_Config.specSettings[currentSpec] and RAY_Config.specSettings[currentSpec].icds then
            local combatSpellLower = spellName:lower()
            local configData = RAY_Config.specSettings[currentSpec].icds
            for i = 1, #configData do
                local data = configData[i]
                if data and data.name and data.name:lower() == combatSpellLower then
                    local parsedSeconds = tostring(data.seconds or "45"):match("([^/]+)")
                    RAY_Engine.activeICDTimers[combatSpellLower] = curTime + (tonumber(parsedSeconds) or 45)
                    RAY_Engine.Engine_lastDbgHash = ""
                    RAY_Engine.CheckAllAuras()
                    break
                end
            end
        end
    end
end)