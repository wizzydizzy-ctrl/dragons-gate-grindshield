-- grindshield start   Keep your shield readied. Check OR and punch when brawling is inactive.
-- grindshield stop    Stop and restore the triggers that were active before starting.
-- grindshield status  Show the current action or reason for waiting.
-- grindshield         Toggle the session. Use grindshield help for commands.
-- Keep DragonGateCombatProfiles.lua and the DragonGate catalogs beside this file.
-- If worn body armor or a shield breaks, pause training and find an intact spare.
-- Heart Clerics sit before the opening punch and use Lay Hands when injured.
-- The Heart Cleric Vigor cycle starts below 30% fatigue and ends above 70%.
-- Other characters sit and Treat to practice First Aid.
-- Below 50% fatigue, use a prepared self Vigor spell when available, aiming for 80%.
-- Dragons cast Dragon Vigor once below 33%, then reassess after the pulses end.
-- At 33% HP or less, all profiles leave rooms with four or more mobs before sitting to recover.
-- In the Mercenary's Guild Practice Yard, count novice mercenaries instead of orks.
-- On startup, look for a room with at least one mob and no other players.
-- Only the novices are targets there. If "mercenary" is ambiguous, skip the attack.
-- In the yard, Monitanian Fighters keep copper armor on.
-- During a low-health retreat, settle in a new room with fewer than four mobs and no other players.
-- A low-health retreat keeps trying exits until a suitable room is confirmed.
-- Reaching full HP after being injured starts a search only if the yard has no novices left.
-- At the Practice Yard, Dragons wear leather mail with 4+ novices at 50% HP or less.
-- Keep the dragon's weapon hand free for Dragon Vigor in the yard.
-- Outside the yard, Dragons wear mail at 4+ orks.
-- Outside the yard dragons ready the hatchet below 40% HP and remove it above 90%.
-- Before readying it, cast Dragon Vigor if fatigue is below 50% and no pulse is active.
-- With a living target present, Monitanian Fighters bite once at five or more or below 33% HP.
-- Monitanian Fighters equip copper armor at five or more or below 50% HP.
-- Once equipped, intact armor stays on until the player removes it.
-- An OR of 6 or below indicates brawling. Defensive Bite and hatchet use take priority until safe.
-- Fighters below 10% fatigue ask their own deity for Strengthen. An unanswered prayer is retried.
-- After success, fatigue must reach 10% before another drop can start a cycle.
-- Below 33% HP, healing takes priority over routine Vigor.
-- Shield Use comes from incoming attacks. Position yourself within punch range.

local packaged = ...
local source = debug.getinfo(1, "S").source
local directory = source:match("^@(.*/)")
local function loadData(name)
    if type(packaged) == "table" then return assert(packaged.data[name]) end
    return assert(loadfile(assert(directory, "Load GrindShield from its Lua file.") .. name .. ".lua"))()
end
local catalog = loadData("DragonGateSpellCatalog")
local monsterKeywords = loadData("DragonGateMonsterCatalog")
local objectKeywords = loadData("DragonGateObjectCatalog")
local combatProfiles = loadData("DragonGateCombatProfiles")
local vigorSpells = {}
local areaShapes = { ["32 – ring"] = true, ["37 – sphere"] = true, ["39 – spray"] = true }
local competingTriggers = { "Hunting", "Grinding", "First Aid", "Looking", "Lay hands" }
local defensiveHatchet = "short iron hatchet"
local fighterBiteCount = 5
local fighterBiteHealth = 0.33
local fighterArmorCount = 4
local fighterLeaveAt = 7
local retreatHealth = 0.33
local recoveryMaxMobs = 3
local brawlingMaxOR = 6
local ratingRefresh = 90
local vigorMinimumWeaves = 10
local runeRefreshInterval = 90
local punchRankMoves = {
    ["You must advance to that target."] = "advance",
    ["You must retreat to that target."] = "retreat",
}
local strengthenAction = "Praying for Strengthen"
local crowdBiteAction = "Using Bite for defense"
local orks = { name = "ork", plural = "orks", keyword = "ork" }
local novices = { name = "novice mercenary", plural = "novice mercenaries", keyword = "mercenary" }
local directions = { "north", "east", "south", "west", "northeast", "southeast", "southwest", "northwest", "up", "down" }
local opposites = { north = "south", east = "west", south = "north", west = "east",
    northeast = "southwest", southeast = "northwest", southwest = "northeast", northwest = "southeast",
    up = "down", down = "up" }
local shortDirections = { n = true, e = true, s = true, w = true, ne = true, se = true, sw = true, nw = true,
    u = true, d = true, ["in"] = true, out = true }
local function key(value)
    return type(value) == "string" and value:match("^%s*(.-)%s*$"):lower():gsub("%s+", " ") or ""
end
local function runeKey(value)
    return key(value:gsub("%-", " "))
end

for _, spell in ipairs(catalog.records) do
    if spell.event == 21 and not spell.harmful and not spell.secondaryEvent
        and spell.class and spell.castChance > 0 and #spell.runes > 0
        and not areaShapes[spell.shape] then
        local runes = {}
        for _, label in ipairs(spell.runes) do
            runes[#runes + 1] = runeKey(label:match("^%d+%s+–%s+(.+)$"))
        end
        vigorSpells[key(spell.name)] = { spell = spell, runes = runes }
    end
end
vigorSpells["vigor of magic"] = vigorSpells["vigor of magic"] or vigorSpells["vigor of magick"]
vigorSpells["vigor of magick"] = vigorSpells["vigor of magick"] or vigorSpells["vigor of magic"]

local grind = {}
local session

local function message(value)
    echo("\n[GrindShield] " .. value .. "\n")
end

local function character()
    local char = gmcp and gmcp.Char or {}
    return char.Status or {}, char.Vitals or {}
end

local function rearmStrengthen(fatigue, maximum)
    if session.prayForStrengthen and not session.prayer and fatigue and maximum and maximum > 0 and fatigue / maximum >= 0.10 then
        session.strengthenSucceeded = false
    end
end

local function hudFor(name)
    local state = DGHUD and DGHUD.controller and DGHUD.controller.last_state
    if state and state.character and key(state.character.name) == key(name) then return state end
end

local function characterProfile(status, hud)
    local class, race, subclass = combatProfiles.identity(status, hud and hud.character)
    local profile, path = combatProfiles.forIdentity(class, race, subclass)
    return profile, class, race, path
end

local function issue(command, action, seconds)
    session.action, session.command, session.readyAt = action, command, getEpoch() + seconds
    session.timedReply = nil
    if command:match("^bite ") or command:match("^punch ") then session.ratingCheckedAt = nil end
    send(command)
end

local function releaseCommand(now)
    session.readyAt = math.min(session.readyAt, now + 0.25)
end

local function finishStrengthen()
    session.prayer, session.strengthenSucceeded = nil, true
    session.prayerNote = nil
end

local function observeStrengthen(line, now)
    local deity = line:match("^You are an? .- follower of (.-)%.$")
        or (line == "You have not yet dedicated to a deity." and "none")
    if deity then session.religion = { deity = key(deity), checkedAt = now } end
    local favors = tonumber(line:match("^You have earned (%d+) favors?%.$"))
    if favors and session.religion and now - session.religion.checkedAt < 5 then
        session.religion.favors = favors
    end

    local prayer = session.prayer
    if not prayer then return end
    local speaker, title, god, reply = line:match("^You see (%S+) call out to the (%a+) (.-)%.%s*(.*)$")
    if speaker then
        if (title ~= "god" and title ~= "goddess" and title ~= "deity")
            or key(speaker) ~= key(session.name) or key(god) ~= prayer.deity then return end
        prayer.answeredAt = now
    elseif prayer.answeredAt and now - prayer.answeredAt < 2 then
        reply = line
    end
    if reply == "Unfortunately, nothing happens!" then
        session.prayer, session.nextStrengthen = nil, now + 0.25
        session.readyAt = session.nextStrengthen
        session.prayerNote = "Strengthen unanswered. Retrying."
    elseif reply and key(reply:match("^You see a fog cover the head of (.-)%.$")) == key(session.name) then
        finishStrengthen()
    else
        local response = key(reply or line)
        if response:find("favor", 1, true) and (response:find("not enough", 1, true)
            or response:find("insufficient", 1, true) or response:find("lack", 1, true)
            or (response:find("enough favor", 1, true)
                and (response:find("don't", 1, true) or response:find("do not", 1, true)))) then
            session.prayer = nil
            session.nextReligionCheck = now + 30
            session.nextStrengthen = session.nextReligionCheck
            session.prayerNote = "Strengthen needs more favor."
        end
    end
end

local function checkStrengthenResult(fatigue, now)
    local prayer = session.prayer
    if not prayer then return end
    if prayer.answeredAt and now >= prayer.answeredAt + 0.5 and fatigue and fatigue > prayer.fatigue then
        finishStrengthen()
    elseif now >= session.nextStrengthen then
        session.prayer = nil
    end
end

local function strengthenNext(status, fatigue, energy, now)
    if not session.prayForStrengthen or not energy or energy >= 0.10 or session.strengthenSucceeded then
        session.prayerNote = nil
        return false
    end
    if session.prayer then return true end
    if now < session.nextStrengthen then return false end

    local report = session.religion
    local hud = hudFor(status.name)
    local faith = hud and hud.character or {}
    local deity = key(status.deity)
    if deity == "" then deity = key(faith.deity) end
    if deity == "" and report then deity = report.deity end
    local favors = report and report.deity == deity and report.favors
        or tonumber(status.favors) or (key(faith.deity) == deity and tonumber(faith.favors))
    if deity ~= "" and (deity == "none" or not deity:match("^[a-z][a-z '%-]*$")) then
        session.prayerNote = "Strengthen requires a deity."
        return false
    end
    if deity == "" or favors == 0 then
        local unavailable = deity == "" and "Waiting for your deity." or "Strengthen needs favor. Check info religion."
        if session.prayerNote ~= unavailable then message(unavailable) end
        session.prayerNote = unavailable
        if now < session.nextReligionCheck then return false end
        session.nextReligionCheck = now + 30
        issue("info religion", "Checking deity and favors for Strengthen", 1.5)
        return true
    end
    session.prayer = { deity = deity, fatigue = fatigue }
    session.prayerNote = nil
    session.nextStrengthen = now + 7.25
    issue("pray " .. deity .. " strengthen me", strengthenAction, 7.25)
    return true
end

local function itemName(value)
    return key(value):gsub("^an? ", ""):gsub("^some ", ""):gsub("^the ", "")
end

local function inventoryItem(line)
    local item, slot = line:match("^(.-)%s+%[[%d%.]+%s+lbs?%]%s*(.*)$")
    if item then return itemName(item), slot end
end

local function armorType(item)
    return item:gsub("^broken ", ""):gsub("^ruined ", ""):gsub("^damaged ", ""):gsub("^worn ", "")
end

local function intactArmor(item, wanted)
    return not item:match("^broken ") and not item:match("^ruined ") and armorType(item) == wanted
end

local function numbered(keyword, index)
    return index == 1 and keyword or index .. " " .. keyword
end

local function matchesKeyword(item, keyword)
    return item:find("%f[%a]" .. keyword:gsub("%-", "%%-")) ~= nil
end

local function armorChoices(items, wanted, keyword)
    local choices, index = {}, 0
    for _, item in ipairs(items) do
        if matchesKeyword(item, keyword) then
            index = index + 1
            if intactArmor(item, wanted) then choices[#choices + 1] = numbered(keyword, index) end
        end
    end
    return choices
end

local spareBodyArmor = { "leather mail", "light soft leather breastplate" }

local function gearKeyword(item)
    return objectKeywords[item] or item:match("([a-z][a-z%-]*)$")
end

local function acceptsReplacement(work, item)
    if intactArmor(item, work.wanted) then return true end
    if work.slot == "(body armor)" then
        for _, spare in ipairs(spareBodyArmor) do
            if intactArmor(item, spare) then return true end
        end
    end
    return false
end

local function replacementChoices(items, work)
    local choices = armorChoices(items, work.wanted, work.keyword)
    if work.slot == "(body armor)" then
        for _, spare in ipairs(spareBodyArmor) do
            if spare ~= work.wanted then
                for _, selector in ipairs(armorChoices(items, spare, gearKeyword(spare))) do
                    choices[#choices + 1] = selector
                end
            end
        end
    end
    return choices
end

local function isShield(item)
    return item:match("%f[%a]shield%f[%A]") or item:match("%f[%a]buckler%f[%A]")
        or item:match("%f[%a]targe%f[%A]")
end

local function queueGearReplacement(item, shield)
    local wanted = armorType(itemName(item))
    local keyword = gearKeyword(wanted)
    if not wanted:match("^[a-z][a-z0-9 '%-]*$") or not keyword or not keyword:match("^[a-z][a-z%-]*$") then return end
    local slot = shield and "(shield arm)" or "(body armor)"
    if session.gearReplacement and session.gearReplacement.slot == slot then return end
    session.pendingGear = session.pendingGear or {}
    if session.pendingGear[slot] then return end
    session.pendingGear[slot] = {
        wanted = wanted, keyword = keyword, slot = slot, tried = {}, opened = {}, packIndex = 1,
    }
    message("Replacing ruined " .. wanted .. ".")
end

local function finishGearReplacement(note)
    session.gearReplacement = nil
    session.action = nil
    session.nextCopperChange = math.max(session.nextCopperChange or 0, getEpoch() + 3)
    session.nextMailChange = math.max(session.nextMailChange or 0, getEpoch() + 3)
    message(note)
end

local function observeGearReplacement(line, now)
    local usedShield = line:match(" by your (.-), and is ruined!$") or line:match(" by your (.-)[!.]$")
    if usedShield and isShield(itemName(usedShield)) then session.lastShield = itemName(usedShield) end
    local strapped = line:match("^You strap the (.+) to your [%a ]+ arm%.$")
    if strapped then session.lastShield = itemName(strapped) end
    local removed = line:match("^You remove your (.+)%.$")
    if removed and isShield(itemName(removed)) and not session.gearReplacement then
        session.lastShield = nil
    end
    if session.replacementArmor and removed and armorType(itemName(removed)) == session.replacementArmor then
        session.replacementArmor = nil
    end

    if line == "Items equipped:" then session.readingEquipped = true end
    if line == "Items carried:" or line:match("^Your inventory totals ") then session.readingEquipped = false end
    if session.readingEquipped and line:match("%(shield arm%)$") then
        local item = inventoryItem(line)
        if item then session.lastShield = item end
    end

    local broken = line:match("^Your (.+) absorbs .- and is ruined!$")
    local failedGear = line:match(" by your (.-), and is ruined!$")
        or line:match("^Your (.-) just broke!$") or line:match("^Your (.-) breaks!$")
        or line:match("^Your (.-) shatters[!.]$") or line:match("^Your (.-) is ruined!$")
        or line:match("^Your (.-) falls apart!$")
    if broken then
        local item = itemName(broken)
        if armorType(item) == session.replacementArmor then session.replacementArmor = nil end
        queueGearReplacement(item, isShield(item))
    elseif failedGear then
        local item = armorType(itemName(failedGear))
        if isShield(item) then
            session.shieldChecked = true
            queueGearReplacement(item, true)
        elseif item == spareBodyArmor[1] or item == spareBodyArmor[2] then
            if item == session.replacementArmor then session.replacementArmor = nil end
            queueGearReplacement(item, false)
        end
    end

    local work = session.gearReplacement
    if not work then return end
    if line == "Items equipped:" then
        work.report = { equipped = true, carried = {}, packs = {}, backIndex = 0, worn = {} }
    elseif line == "Items carried:" and not work.report then
        work.report = { equipped = false, carried = {}, packs = {}, backIndex = 0, worn = {} }
    elseif work.report then
        local report = work.report
        local item, slot = inventoryItem(line)
        if item then
            if report.equipped and slot == work.slot then report.equippedItem = item end
            local items = report.equipped and report.worn or report.carried
            items[#items + 1] = item
            if matchesKeyword(item, "back") then
                report.backIndex = report.backIndex + 1
                if item:match("%f[%a]backpack%f[%A]") then
                    report.packs[#report.packs + 1] = {
                        command = numbered("back", report.backIndex),
                        closed = item:match("^closed ") ~= nil and not work.opened[numbered("back", report.backIndex)],
                    }
                end
            end
        elseif line == "Items carried:" then
            report.equipped = false
        elseif line:match("^Your inventory totals ") then
            work.inventory, work.report = report, nil
            work.waiting, work.deadline = nil, nil
            if session.action == "Checking replacement gear inventory" then session.readyAt = now + 0.25 end
            return
        end
    end

    if work.waiting == "open" then
        if line:match("^You open the .+%.$") or line == "But it's already opened!" then
            work.waiting = nil
            session.readyAt = now + 0.25
        end
    elseif work.waiting == "look" then
        local contents = line:match("^Inside the .-backpack you see (.+)$")
        if contents then
            work.contents = contents
        elseif line == ">" or line:match("^%[%d+%].->%s*$") or line == "I don't see what you are referring to." then
            work.contents, work.waiting = nil, nil
            work.packIndex = work.packIndex + 1
            session.readyAt = now + 0.25
        elseif work.contents and not line:match("^%*%*") and not line:match("^[A-Z]")
            and #work.contents < 8192 then
            work.contents = work.contents .. " " .. line
        end
        if work.contents and work.contents:match("%.$") then
            local items = {}
            local list = work.contents:gsub("%.$", ""):gsub("%s+and%s+", ",")
            for entry in list:gmatch("[^,]+") do items[#items + 1] = itemName(entry) end
            work.inside = replacementChoices(items, work)
            work.contents, work.waiting = nil, nil
            session.readyAt = now + 0.25
        end
    elseif work.waiting == "get" then
        local item = line:match("^You remove the (.+) from your .-backpack%.$")
        if item or line == "I don't see what you are referring to." or line:match("^You see no ") then
            work.waiting, work.inventory = nil, nil
            if not work.inside or #work.inside == 0 then work.packIndex, work.inside = work.packIndex + 1, nil
            elseif item then work.inside = nil end -- Removing an item can change the remaining ordinals.
            session.readyAt = now + 0.25
            if item and acceptsReplacement(work, itemName(item)) then
                work.tried = {}
            end
        end
    elseif work.waiting == "wear" then
        local item = strapped or line:match("^You put on the (.+)%.$")
        if item or line == "I don't see what you are referring to." or line:match("^You can't wear ")
            or line:match("^You cannot wear ") or line:match("^You are already wearing ")
            or line:match("^You don't have .* in your inventory!$") or line:match("^You are already using a shield")
            or line:match("^.+ too damaged to wear[!.]$") then
            work.justWorn = item and itemName(item)
            work.waiting, work.inventory = nil, nil
            session.readyAt = now + 0.25
        end
    elseif work.waiting == "remove" then
        local item = line:match("^You remove your (.+)%.$")
        if item and itemName(item) == work.justWorn then
            work.waiting, work.inventory, work.justWorn = nil, nil, nil
            session.readyAt = now + 0.25
        end
    end
end

local function replaceGear(now)
    local work = session.gearReplacement
    local pending = session.pendingGear
    if not work and pending then
        local slot = pending["(shield arm)"] and "(shield arm)" or "(body armor)"
        work = pending[slot]
        pending[slot], session.gearReplacement = nil, work
    end
    if not work then return false end
    if work.waiting then
        if now < work.deadline then return true end
        if work.waiting == "inventory" then
            finishGearReplacement("Could not verify inventory while replacing " .. work.wanted .. ".")
            return pending and next(pending) ~= nil
        elseif work.waiting == "wear" or work.waiting == "get" or work.waiting == "remove" then
            work.inventory = nil
            if work.waiting == "remove" then work.justWorn = nil end
            if work.waiting == "get" and not (work.inside and #work.inside > 0) then
                work.packIndex = work.packIndex + 1
            end
        elseif work.waiting == "look" then
            work.packIndex = work.packIndex + 1
        end
        if work.waiting ~= "get" or not (work.inside and #work.inside > 0) then work.inside = nil end
        work.waiting, work.contents = nil, nil
    end

    local function request(command, waiting, action)
        work.waiting, work.deadline = waiting, now + 5
        issue(command, action, 1.25)
        return true
    end
    local inventory = work.inventory
    if not inventory then return request("inventory", "inventory", "Checking replacement gear inventory") end
    local equippedItem = inventory.equippedItem
    local slotName = work.slot:sub(2, -2)
    if equippedItem then
        if acceptsReplacement(work, equippedItem) then
            if work.slot == "(shield arm)" then session.shieldChecked = true end
            if work.slot == "(body armor)" then
                session.replacementArmor = not intactArmor(equippedItem, work.wanted) and armorType(equippedItem) or nil
            end
            finishGearReplacement("Verified " .. equippedItem .. " in the " .. slotName .. " slot.")
        else
            local worn = equippedItem == work.justWorn and armorType(equippedItem)
                or (armorType(equippedItem) == work.wanted and not intactArmor(equippedItem, work.wanted) and work.wanted)
            local keyword = worn and gearKeyword(worn)
            if keyword and keyword:match("^[a-z][a-z%-]*$") then
                local index, selector = 0, nil
                for _, item in ipairs(inventory.worn) do
                    if matchesKeyword(item, keyword) then
                        index = index + 1
                        if item == equippedItem then selector = numbered(keyword, index); break end
                    end
                end
                if selector then
                    work.justWorn = equippedItem
                    return request("remove " .. selector, "remove", "Removing " .. equippedItem)
                end
            end
            finishGearReplacement("The " .. slotName .. " slot contains " .. equippedItem .. ". Check equipment manually.")
        end
        return pending and next(pending) ~= nil
    end

    local choices = replacementChoices(inventory.carried, work)
    for _, selector in ipairs(choices) do
        if not work.tried[selector] then
            work.tried[selector] = true
            local command = work.slot == "(shield arm)" and "ready " or "wear "
            return request(command .. selector, "wear", "Trying " .. selector .. " for " .. work.wanted)
        end
    end

    local pack = inventory.packs[work.packIndex]
    if not pack then
        if work.slot == "(shield arm)" then session.shieldChecked = true end
        finishGearReplacement("Could not equip a spare " .. work.wanted .. " from inventory or backpacks.")
        return pending and next(pending) ~= nil
    end
    if work.inside then
        local selector = table.remove(work.inside, 1)
        if selector then
            return request("get " .. selector .. " from " .. pack.command, "get", "Retrieving spare " .. work.wanted)
        end
        work.inside = nil
        work.packIndex = work.packIndex + 1
        return true
    end
    if pack.closed then
        pack.closed = false
        work.opened[pack.command] = true
        return request("open " .. pack.command, "open", "Opening backpack to check for a spare " .. work.wanted)
    end
    return request("look in " .. pack.command, "look", "Looking in backpack for " .. work.wanted)
end

local function allows(value, actual)
    return not value or value == "Any" or actual == ""
        or ("  " .. value:lower() .. "  "):find("  " .. actual .. "  ", 1, true) ~= nil
end

local function preparedCorridors(status, now)
    local hud = hudFor(status.name)
    local prepared = session.corridors
    if not prepared and hud and hud.spells and hud.spells.known then prepared = hud.spells.items end
    if not prepared and now >= session.nextCorridors then
        session.nextCorridors = now + 30
        issue("info runespells", "Checking prepared spells", 1.5)
        return nil, true
    end
    return prepared
end

local function checkRunes(now)
    if now < session.nextRunes then return false end
    session.nextRunes = now + 20
    session.runeCheckUntil = now + 3
    issue("info magick", "Checking rune charges", 1.5)
    return true
end

local function readHudRunes(hud, now)
    local stamp = hud and hud.runes_read_at
    if type(stamp) ~= "number" or stamp == session.runeHudStamp or stamp > now or now - stamp >= runeRefreshInterval
        or stamp <= (session.runeInvalidatedAt or 0) or stamp <= math.floor(session.runeAt or 0)
        or not hud.runes or type(hud.runes.items) ~= "table" then return end
    local counts = {}
    for _, item in ipairs(hud.runes.items) do
        if type(item.name) == "string" and type(item.remaining) == "number" and item.remaining >= 0 then
            counts[runeKey(item.name)] = item.remaining
        end
    end
    session.runes, session.runeAt, session.runeHudStamp = counts, stamp, stamp
    session.runeCheckedAt, session.runeRefreshNeeded, session.runeCheckUntil = stamp, nil, nil
    session.runeFromHud = true
end

local function invalidateRunes(now)
    session.runeAt, session.nextRunes, session.runeCheckUntil = nil, 0, nil
    session.runeInvalidatedAt = now
end

local function chooseVigor(status, data, now)
    local hud = hudFor(status.name)
    local identity = hud and hud.character or {}
    local class, race, path = combatProfiles.identity(status, identity, session.dragonPath)
    local _, effectivePath = combatProfiles.forIdentity(class, race, path)
    if class == "fighter" and race ~= "dragon" then return nil, "Low fatigue. Recover manually." end
    if data.weapon_readied ~= false then
        return nil, "A free weapon hand is needed for Vigor."
    end

    local prepared, waiting = preparedCorridors(status, now)
    if waiting then return nil, nil, true end
    if not prepared then return nil, "Waiting for prepared spell data." end

    local level = session.spellcasting
    if not level then
        for _, skill in ipairs(hud and hud.skills and hud.skills.items or {}) do
            if key(skill.name) == "spellcasting" then level = tonumber(skill.level); break end
        end
    end
    local deity = key(status.deity or identity.deity)
    local best, bestSlot
    local fatigue = tonumber(data.fatigue)
    local hasVigor = false
    if session.cast and now > session.cast.replyUntil then
        session.cast = nil
        invalidateRunes(now)
    end
    readHudRunes(hud, now)
    local freshRunes = session.runeAt and now - session.runeAt < runeRefreshInterval
    for _, item in ipairs(prepared) do
        local slot, entry = tonumber(item.number), vigorSpells[key(item.name)]
        local spell = entry and entry.spell
        if slot and slot > 0 and slot % 1 == 0 and spell
            and (not session.dragon or spell.name == "dragon vigor")
            and allows(spell.race, race) and allows(spell.subclass, effectivePath)
            and allows(spell.class, class) and allows(spell.gods, deity)
            and (not level or level >= spell.level) then
            hasVigor = true
            local usable = freshRunes and fatigue >= spell.cost and (session.blocked[slot] or 0) <= now
            for _, rune in ipairs(entry.runes) do
                local remaining = session.runes and session.runes[rune] or 0
                if freshRunes and session.runeFromHud and remaining <= vigorMinimumWeaves + 1 then
                    session.runeRefreshNeeded = true
                end
                if remaining < vigorMinimumWeaves then usable = false end
            end
            if usable and (not best or spell.cost < best.spell.cost
                or (spell.cost == best.spell.cost and spell.cap > best.spell.cap)
                or (spell.cost == best.spell.cost and spell.cap == best.spell.cap and slot < bestSlot)) then
                best, bestSlot = entry, slot
            end
        end
    end
    if not hasVigor then return nil, "No eligible Vigor corridor is prepared." end
    local nearingMinimum = session.runeRefreshNeeded and now >= (session.runeCheckedAt or 0) + 20
    if (not freshRunes or nearingMinimum) and checkRunes(now) then return nil, nil, true end
    if now < (session.runeCheckUntil or 0) then return nil, nil, true end
    if best then return best, bestSlot end
    return nil, "Vigor is waiting for rune charges or fatigue."
end

local function castVigor(entry, slot, now)
    session.note = nil
    session.nextVigor = now + math.max(12, entry.spell.delay + 2)
    session.cast = { slot = slot, runes = entry.runes, replyUntil = now + 6 }
    local corridor = session.dragon and "vigor" or slot
    session.sendingTrackedCast = true
    issue("invoke " .. corridor .. " at " .. session.name, entry.spell.name, entry.spell.delay + 0.25)
    session.sendingTrackedCast = nil
end

local function roomInfo()
    return gmcp and gmcp.Room and gmcp.Room.Info or {}
end

local function roomCrowd(title)
    if key(title):gsub("%.$", "") == "mercenary's guild practice yard" then return novices end
    return orks
end

local function mobDescription(entry)
    return key(entry):match("^%d+%a+ (.+)$") or key(entry):match("^the %d+%a+ (.+)$")
end

local function openingTarget(entries, wanted, exactDescription)
    local targets, blocked, counts = {}, {}, {}
    for entry in entries:gmatch("[^,]+") do
        local description = mobDescription(entry)
        if description then
            local pet = description:find("%f[%a]collar%f[%A]") ~= nil
            description = description:gsub("%s*%b()", ""):gsub("%s+$", "")
            local corpse = not monsterKeywords[description] and description:match("^(.-) corpse$")
            local keyword = monsterKeywords[corpse or description]
            if pet or (exactDescription and (corpse or description) ~= exactDescription) then
                if keyword then blocked[keyword] = true end
                for word in description:gmatch("[a-z0-9'-]+") do blocked[word] = true end
            elseif keyword and (not wanted or wanted == keyword) and keyword:match("^[a-z][a-z0-9'-]*$") then
                counts[keyword] = (counts[keyword] or 0) + 1
                if not corpse then targets[#targets + 1] = { keyword = keyword, index = counts[keyword] } end
            end
        end
    end
    for _, target in ipairs(targets) do
        local couldSelectPet = false
        for word in pairs(blocked) do
            if word:sub(1, #target.keyword) == target.keyword then couldSelectPet = true; break end
        end
        if not couldSelectPet then
            local index = target.index
            if index == 1 then return target.keyword end
            local suffix = ({ [1] = "st", [2] = "nd", [3] = "rd" })[index % 10] or "th"
            if index % 100 >= 11 and index % 100 <= 13 then suffix = "th" end
            return index .. suffix .. " " .. target.keyword
        end
    end
end

local function observeRoom(line, exits, now)
    local id = tonumber(roomInfo().num)
    local title = line:match("^%[([%a][^%]]*)%]$")
    local look = session.lookRequests[1]
    if look and (line:match("^There is nothing in that direction") or line:match("^It's too dark to see anything")) then
        table.remove(session.lookRequests, 1)
        session.roomView = nil
        return
    end
    if look == "adjacent" then
        if exits then table.remove(session.lookRequests, 1) end
        return
    end
    if look and exits then table.remove(session.lookRequests, 1) end
    if title then
        session.roomView = { room = id, crowd = roomCrowd(title), count = 0, mobCount = 0 }
    elseif line:match("^It's too dark to see anything") then
        session.roomView = nil
    elseif session.roomView and session.roomView.room == id then
        local view = session.roomView
        if line:match("^In the area is %S") or line:match("^In the area are %S")
            or line:match("^In the room is %S") or line:match("^In the room are %S") then
            view.hasPlayers = true
        end
        local list = line:match("^You see the (.+)$")
        if list then
            view.list = list
        elseif view.list and not exits then
            view.list = view.list .. " " .. line
        end
        if view.list and view.list:match("%.$") then
            local entries = view.list:gsub("%.$", ""):gsub("%s+and%s+", ",")
            for entry in entries:gsub("%b()", ""):gmatch("[^,]+") do
                local description = mobDescription(entry)
                if description then
                    if description == view.crowd.name then view.count = view.count + 1 end
                    if monsterKeywords[description] or not description:match("%f[%a]corpse$") then
                        view.mobCount = view.mobCount + 1
                    end
                end
            end
            if view.crowd == novices then
                if view.count > 0 then view.crowdTarget = openingTarget(entries, novices.keyword, novices.name) end
                view.target = view.crowdTarget
            else
                view.target = openingTarget(entries)
                if session.fighterRules and view.count > 0 then view.crowdTarget = openingTarget(entries, orks.keyword) end
            end
            view.list = nil
        end
        if exits then
            if session.crowd ~= view.crowd then
                session.crowdBiteDone, session.crowdBiteAttempts, session.nextCrowdBite = false, 0, 0
            end
            session.crowd, session.crowdCount, session.roomView = view.crowd, view.count, nil
            session.observedRoom, session.roomMobCount = id, not view.list and view.mobCount or nil
            if session.roomMobCount ~= nil then session.roomHasMobs = session.roomMobCount > 0
            else session.roomHasMobs = nil end
            session.roomHasPlayers = view.hasPlayers
            session.crowdTarget, session.roomTarget = view.crowdTarget, view.target
            if session.fighterRules then session.checkCrowd = false end
            session.roomObservedAt = now
        end
    end
end

local function crowdChanged(line, mob)
    return line:match("^An? " .. mob .. " just .- in ")
        or line:match("^An? " .. mob .. " enters") or line:match("^An? " .. mob .. " runs in from ")
        or line:match("^The .-" .. mob .. " turns and runs ") or line:match("^But the .-" .. mob .. " is dead!")
        or line:match("^The .-" .. mob .. " just died%.$") or line:match("^The .-" .. mob .. " leaves ")
        or line:match("^The .-" .. mob .. " follows ") or line:match("^The .-" .. mob .. " wanders ")
end

local function invalidateNoviceCount(now)
    if session.crowdCount ~= nil then session.nextRoomCheck = now end
    session.crowdCount = nil
end

local function crowdOrdinal(line, mob)
    return tonumber(line:match("^The (%d+)%a+ " .. mob .. " .+ at you!$")
        or line:match("^The (%d+)%a+ " .. mob .. " advances towards " .. session.name .. "%.$"))
end

local function observeFighterCrowd(line)
    local mob = session.crowd.name
    local ordinal = crowdOrdinal(line, mob)
    local count = session.crowdCount or 0
    if crowdChanged(line, mob) or (session.crowd == novices and line:match("^%d+ novice mercenaries just .- in "))
        or (ordinal and (count == 0
        or (ordinal > count and (session.crowd == novices or (ordinal >= fighterArmorCount and count < fighterArmorCount)))
        or (ordinal >= fighterBiteCount and count < fighterBiteCount)
        or (ordinal > fighterBiteCount and count <= fighterBiteCount))) then
        session.crowdCount, session.crowdTarget = nil, nil
        if not session.checkCrowd then session.nextRoomCheck = 0 end
        session.checkCrowd = true
    elseif session.crowdTarget and session.action == crowdBiteAction
        and (line == "You try to bite the " .. mob .. "!" or line:match("^You try to bite the %d+%a+ " .. mob .. "!$")) then
        session.crowdBiteDone = true
    end
end

local function isCopperArmor(item)
    return item == "copper armor" or item == "damaged copper armor" or item == "worn copper armor"
end

local function observeFighterArmor(line, now)
    if line == "Items equipped:" then
        session.armorReport = { equipped = true, worn = false, carried = {} }
        return
    end
    local report = session.armorReport
    if report then
        local item, slot = inventoryItem(line)
        if item then
            if not report.equipped then report.carried[#report.carried + 1] = item end
            if report.equipped and slot == "(body armor)" and isCopperArmor(item) then report.worn = true end
        elseif line == "Items carried:" then
            report.equipped = false
        elseif line:match("^Your inventory totals ") then
            session.copperWorn, session.armorReport = report.worn, nil
            session.copperSelector = armorChoices(report.carried, "copper armor", "armor")[1]
            session.copperAvailable = report.worn or session.copperSelector ~= nil
            session.copperAttempt = nil
            if session.action == "Checking equipment" then session.readyAt = now + 0.25 end
        end
    end

    local donned = line:match("^You put on the (.+)%.$")
    local removed = line:match("^You remove your (.+)%.$")
    local absorbed = line:match("^Your (.+) absorbs ")
    if isCopperArmor(donned) or isCopperArmor(removed) then
        session.copperWorn = donned ~= nil
        session.copperAvailable, session.copperAttempt = nil, nil
        session.nextCopperChange = now + 0.25
    elseif isCopperArmor(absorbed) then
        session.copperWorn = not line:match("and is ruined!$")
        session.copperAttempt = nil
        if not session.copperWorn then session.copperAvailable = nil end
    elseif line:match("^You .-copper armor") then
        session.copperAvailable = nil
    end
end

local function observeDragonGear(line, now)
    local id = tonumber(roomInfo().num)
    local mob = session.crowd.name
    local ordinal = crowdOrdinal(line, mob)
    if session.crowd == novices then
        if crowdChanged(line, mob) or line:match("^%d+ novice mercenaries just .- in ")
            or line:match("^An? mercenary instructor just .- in ") or line:match("^The mercenary instructor wanders ")
            or line:match("^The .-novice mercenary .-collapses") or line:match("^The .-novice mercenary .-dies[!.]")
            or (ordinal and ordinal > (session.crowdCount or 0)) then
            invalidateNoviceCount(now)
        end
    elseif ordinal and ordinal >= 4 then
        session.crowdCount = math.max(session.crowdCount or 0, ordinal)
    elseif crowdChanged(line, mob) then
        session.crowdCount = nil
    end
    if line == "Items equipped:" then
        session.gearReport = { equipped = true, mail = false, carried = {},
            hatchets = 0, shortHatchet = false, hatchetReadied = false }
    elseif session.gearReport then
        local report = session.gearReport
        local item, slot = inventoryItem(line)
        if item then
            if not report.equipped then report.carried[#report.carried + 1] = item end
            if report.equipped and slot == "(body armor)" and intactArmor(item, "leather mail") then
                report.mail = true
            end
            if item:match("%f[%a]hatchet$") then
                report.hatchets = report.hatchets + 1
                if item == defensiveHatchet then
                    report.shortHatchet = true
                    report.hatchetReadied = report.hatchetReadied or (report.equipped and slot:match("hand%)$") ~= nil)
                end
            end
        elseif line == "Items carried:" then
            report.equipped = false
        elseif line:match("^Your inventory totals ") then
            session.mailWorn, session.gearReport = report.mail, nil
            session.mailSelector = armorChoices(report.carried, "leather mail", "mail")[1]
            session.canWearMail = report.mail or session.mailSelector ~= nil
            session.hatchetReadied = report.hatchetReadied
            session.canReadyHatchet = report.shortHatchet and report.hatchets == 1
            if session.action == "Checking equipment" then
                session.readyAt = now + 0.25
            end
        end
    end
    local donned = itemName(line:match("^You put on the (.+)%.$"))
    local removed = itemName(line:match("^You remove your (.+)%.$"))
    local absorbed = itemName(line:match("^Your (.+) absorbs "))
    if intactArmor(donned, "leather mail") or intactArmor(removed, "leather mail") then
        session.mailWorn = donned ~= ""
        session.mailAttempt = nil
        session.nextMailChange = now + 0.25
    elseif intactArmor(absorbed, "leather mail") then
        session.mailWorn = not line:match("and is ruined!$")
        if not session.mailWorn then
            session.canWearMail, session.mailAttempt, session.nextGearCheck = nil, nil, now
        end
    end

    local readied = line:match("^The (.+) is now your ready weapon%.$")
    if readied or line == "You return your " .. defensiveHatchet .. "." then
        session.hatchetReadied = readied == defensiveHatchet
        if session.hatchetReadied then session.canReadyHatchet = true end
        session.hatchetAttempt, session.nextHatchetChange = nil, now + 0.25
    end
end

local function observeOpeningInventory(line)
    local opening = session.opening
    if not opening or not opening.inventoryUntil or opening.inventoryRead then return end
    if line == "Items equipped:" then
        opening.readingEquipment = true
    elseif opening.readingEquipment then
        if line == "Items carried:" or line:match("^Your inventory totals ") then
            opening.inventoryRead = true
        else
            local name, hand = line:match("^(.-)%s+%b[]%s+%(([^)]+)%)$")
            if hand == "right hand" or hand == "both hands" then
                name = key(name):gsub("^an? ", ""):gsub("^some ", "")
                local keyword = objectKeywords[name] or name:match("%f[%a]([a-z][a-z0-9'-]*)$")
                if keyword and keyword:match("^[a-z][a-z0-9'-]*$") then opening.weapon = keyword end
            end
        end
    end
end

local function openWithPunch(data, now, health)
    local opening = session.opening
    if not opening then return false end
    local room = tonumber(roomInfo().num)
    if (opening.room and room and opening.room ~= room) or session.recoveringEscape then
        session.opening = nil
        return false
    end
    if data.weapon_readied == true then
        if not opening.inventoryUntil then
            opening.inventoryUntil = now + 5
            issue("inventory", "Identifying readied weapon", 1.5)
            return true
        end
        if opening.inventoryRead and opening.weapon then
            if session.dragon and ((session.crowd == novices and opening.weapon == "hatchet")
                or (session.hatchetReadied and (session.crowd == novices or health <= 0.90 or not session.canReadyHatchet))) then
                session.opening = nil
                return false
            end
            if not opening.removeUntil then
                opening.removeUntil = now + 6
                issue("remove " .. opening.weapon, "Unreadying weapon", 1.5)
                return true
            end
            if now < opening.removeUntil then return true end
        elseif not opening.inventoryRead and now < opening.inventoryUntil then
            return true
        end
        message("Could not confirm the weapon was removed. Skipping the opening punch.")
    elseif data.weapon_readied == false then
        session.opening = nil
        session.nextRatingCheck, session.nextBrawlPunch = now + 4.25, now + 15
        issue("punch " .. opening.target, "Punching to switch to brawling", 4.25)
        return true
    end
    session.opening = nil
    session.nextBrawlPunch = now + 15
    return false
end

local function fighterBiteNext(now, health, fatigue)
    local count = session.crowdCount
    if count == nil then
        if session.checkCrowd and now >= session.nextRoomCheck then
            session.nextRoomCheck = now + 10
            issue("look", "Counting " .. session.crowd.plural .. "", 1.5)
            return true
        end
        return false
    end
    if count == 0 or (count < fighterBiteCount and health >= fighterBiteHealth) then
        session.crowdBiteDone, session.crowdBiteAttempts, session.nextCrowdBite = false, 0, 0
        return false
    end
    if health > 0.90 and count <= fighterBiteCount then return false end

    if not session.crowdTarget or session.crowdBiteDone or session.crowdBiteAttempts >= 2
        or now < session.nextCrowdBite or (fatigue and fatigue <= 0) then return false end
    session.crowdBiteAttempts = session.crowdBiteAttempts + 1
    session.nextCrowdBite = now + 12
    issue("bite " .. session.crowdTarget, crowdBiteAction, 8.25)
    return true
end

local function checkEquipment(now)
    if now < session.nextGearCheck then return false end
    session.nextGearCheck = now + 30
    issue("inventory", "Checking equipment", 1.5)
    return true
end

local function adjustFighterArmor(now, health)
    if session.replacementArmor then return false end
    local count = session.crowdCount
    local shouldWear = session.crowd == novices or (count and (health < 0.50 or count > fighterArmorCount))
    if not shouldWear then
        return false
    end
    if session.copperAttempt and now >= session.copperAttempt then
        session.copperAttempt, session.copperWorn, session.copperAvailable = nil, nil, nil
        session.nextGearCheck = now
    end
    if session.copperAttempt or now < session.nextCopperChange then return false end
    if session.copperWorn then return false end
    if session.copperWorn == nil or session.copperAvailable == nil then
        return checkEquipment(now)
    end
    if not session.copperAvailable then return false end

    local delay = 10.25
    session.copperAttempt, session.nextCopperChange = now + delay + 2, now + 20
    issue("wear " .. (session.copperSelector or "armor"), "Putting on copper armor", delay)
    return true
end

local function adjustDragonHatchet(status, data, health, energy, now)
    if session.hatchetAttempt and now >= session.hatchetAttempt then
        session.hatchetAttempt, session.hatchetReadied, session.canReadyHatchet = nil, nil, nil
        session.nextGearCheck = now
    end
    if session.hatchetAttempt then return false end

    local wear = session.crowd ~= novices and health < 0.40
    local remove = session.crowd == novices or health > 0.90
    if wear and data.weapon_readied == false and not session.hatchetReadied and not session.recoveringEscape then
        if session.canReadyHatchet == nil then return checkEquipment(now) end
        if not session.canReadyHatchet or now < session.nextHatchetChange then return false end
        if energy and energy < 0.50 and not session.dragonVigorActive and now >= session.nextVigor then
            local vigor, slot, waiting = chooseVigor(status, data, now)
            if waiting then return true end
            if vigor then castVigor(vigor, slot, now); return true end
        end
        session.hatchetAttempt, session.nextHatchetChange = now + 6, now + 15
        issue("wear hatchet", "Readying hatchet for defense", 4.25)
        return true
    end
    if remove and data.weapon_readied == true then
        if session.hatchetReadied == nil or (session.hatchetReadied and session.canReadyHatchet == nil) then
            return checkEquipment(now)
        end
        if not session.hatchetReadied or not session.canReadyHatchet or now < session.nextHatchetChange then return false end
        session.hatchetAttempt, session.nextHatchetChange = now + 6, now + 15
        issue("remove hatchet", "Unreadying hatchet", 1.5)
        return true
    end
    return false
end

local function adjustDragonMail(now, health)
    if session.replacementArmor then return false end
    if session.mailAttempt and session.mailAttempt <= now then
        session.mailAttempt, session.mailWorn, session.canWearMail = nil, nil, nil
    end
    local count = session.crowdCount
    if count == nil then
        if now >= session.nextRoomCheck then
            session.nextRoomCheck = now + 10
            issue("look", "Counting " .. session.crowd.plural, 1.5)
            return true
        end
        return false
    end
    local wantMail = count >= 4 and (session.crowd ~= novices or health <= 0.50)
    if not wantMail or session.mailWorn or now < session.nextMailChange then return false end

    local checkGear = session.mailWorn == nil or session.canWearMail ~= true
    if checkGear then
        if session.canWearMail == false then
            session.note = "No intact leather mail at the top level of your inventory."
            return false
        end
        return checkEquipment(now)
    end
    session.nextMailChange = now + 30
    session.mailAttempt = now + 3
    issue("wear " .. (session.mailSelector or "mail"), "Putting on leather mail", 15.25)
    return true
end

local function finishEscape(result, reachedClearRoom)
    if session.escape.lowHealth then
        session.escape, session.action = nil, nil
        session.recoveringEscape = true
        message(result .. " Sitting to recover.")
        return
    end
    local startup = session.escape.startup
    session.escape, session.action = nil, nil
    session.nextCrowdExit = reachedClearRoom and 0 or getEpoch() + 20
    session.sitAfterCrowdExit = reachedClearRoom
    session.crowdExitNeeded = not reachedClearRoom and not startup
    session.startupRoom = nil
    session.startupArrival = reachedClearRoom and startup or nil
    if reachedClearRoom then session.fullRecoveryRoom = nil end
    message(result)
end

local function retryEscape(escape, now, reason)
    escape.tried, escape.visited = {}, {}
    escape.pending, escape.blocked, escape.retried = nil, nil, nil
    escape.stands, escape.checked, escape.retryAt = 0, false, now + 1.5
    escape.nextRouteReview = escape.moves + 8
    session.action = reason
    if now >= (escape.nextRetryNotice or 0) then
        escape.nextRetryNotice = now + 15
        message(reason .. ". Still trying to leave.")
    end
    return true
end

local function roomHasOtherPlayers()
    if session.roomHasPlayers then return true end
    local players = gmcp and gmcp.Room and gmcp.Room.Players
    if type(players) == "table" then
        for _, player in pairs(players) do
            local name = type(player) == "table" and player.name or player
            if key(name) ~= key(session.name) then return true end
        end
    end
    return false
end

local function maintainBrawling(data, now, health, fatigue)
    local count = session.roomMobCount
    local defensiveBite = session.fighterRules and session.crowd ~= novices and session.crowdCount
        and (session.crowdCount > fighterBiteCount or (health <= 0.90 and session.crowdCount >= fighterBiteCount))
    local defensiveHatchetInUse = session.dragon and session.crowd ~= novices and session.hatchetReadied and health <= 0.90
    if health <= retreatHealth or (session.dragon and health < 0.40) or session.recoveringEscape
        or defensiveBite or defensiveHatchetInUse
        or (session.crowd == novices and session.fighterRules and (session.crowdCount or 0) >= fighterLeaveAt)
        or roomHasOtherPlayers() or (fatigue and fatigue <= 0) then
        session.opening, session.punchRankMove = nil, nil
        return false
    end
    if session.observedRoom ~= session.room or count == nil then
        if now < session.nextRoomCheck then return false end
        session.nextRoomCheck = now + 5
        issue("look", "Checking for a training target", 1.5)
        return true
    end
    if count == 0 or not session.roomTarget then
        session.opening, session.punchRankMove = nil, nil
        return false
    end
    if data.weapon_readied == nil then return false end
    if session.punchRankMove and count == 1 then
        local move = session.punchRankMove
        session.punchRankMove = nil
        issue(move .. " " .. session.roomTarget, "Moving into punching range", 0.75)
        return true
    end
    session.punchRankMove = nil
    if not session.ratingCheckedAt or now >= session.ratingCheckedAt + ratingRefresh then
        if now < session.nextRatingCheck then return false end
        session.nextRatingCheck = now + 15
        issue("stat", "Checking OR and DR", 1.25)
        return true
    end
    if session.offensiveRating <= brawlingMaxOR or now < session.nextBrawlPunch then
        session.opening = nil
        return false
    end
    if session.layHands and not session.seated then
        issue("sit", "Sitting before punching", 1.25)
        return true
    end
    session.opening = session.opening or { room = session.room }
    session.opening.target = session.roomTarget
    return openWithPunch(data, now, health)
end

local function canSettleAfterCrowdExit()
    if session.crowd == novices then
        return session.crowdCount ~= nil and session.crowdCount < fighterLeaveAt and not roomHasOtherPlayers()
    end
    return session.roomHasMobs == false and not roomHasOtherPlayers()
end

local function canStartTrainingHere()
    return session.roomMobCount and session.roomMobCount >= 1 and not roomHasOtherPlayers()
end

local function canRecoverHere()
    return session.roomMobCount and session.roomMobCount <= recoveryMaxMobs and not roomHasOtherPlayers()
end

local function escapeNext(crowdEscape, lowHealth)
    local now = getEpoch()
    local room = roomInfo()
    local id = tonumber(room.num)
    local escape = session.escape
    local seekingTraining = crowdEscape and session.startupRoom ~= nil
    if crowdEscape and not seekingTraining and id and id == session.fullRecoveryRoom
        and (not escape or (escape.moves == 0 and not escape.pending)) then
        if session.observedRoom ~= id or session.crowdCount == nil then
            if now >= session.nextRoomCheck then
                session.nextRoomCheck = now + 10
                issue("look", "Checking for novices before moving at full HP", 1.5)
            end
            return true
        end
        if session.crowdCount > 0 then
            session.fullRecoveryRoom = nil
            if escape then session.escape, session.action = nil, nil end
            return false
        end
    end
    local fullRecovery = crowdEscape and not seekingTraining and session.fullRecoveryRoom ~= nil
    local canSettle
    if id and session.observedRoom == id then
        if lowHealth then
            canSettle = escape and id ~= escape.origin and canRecoverHere()
        elseif seekingTraining then
            canSettle = canStartTrainingHere()
        else
            canSettle = id ~= session.fullRecoveryRoom and canSettleAfterCrowdExit()
        end
    end
    if not session.escape and canSettle and session.crowdExitNeeded and not fullRecovery and not seekingTraining and not lowHealth then
        session.crowdExitNeeded, session.sitAfterCrowdExit = nil, true
    end
    local findSoloRoom = crowdEscape and (seekingTraining or fullRecovery)
        and now >= (session.nextCrowdExit or 0)
    if not session.escape and (lowHealth or findSoloRoom) then
        session.escapeBack = nil
        session.escape = { room = id, tried = {}, stands = 0, moves = 0, visited = {}, crowd = crowdEscape,
            startup = seekingTraining, lowHealth = lowHealth }
        if id then session.escape.visited[id] = session.escape.tried end
        session.note = nil
        if lowHealth then
            session.escape.origin = id
            message("HP at 33% or lower with four or more mobs. Looking for a different room with fewer than four mobs and no other players.")
        elseif seekingTraining then
            message("Looking for a training room with mobs and no other players.")
        elseif crowdEscape then
            message("Back at full HP. Looking for a room with six or fewer novices and no other players.")
        end
    end
    escape = session.escape
    if not escape then return false end
    escape.room = escape.room or id
    if escape.lowHealth and not escape.origin then escape.origin = escape.room end
    if id and id == escape.room and not escape.visited[id] then escape.visited[id] = escape.tried end
    if escape.room and id and escape.room ~= id then
        session.escapeBack = opposites[escape.pending]
        escape.room, escape.pending = id, nil
        escape.tried = escape.visited[id] or {}
        escape.moves, escape.arrived, escape.checked = escape.moves + 1, escape.sentAt or getEpoch(), false
        escape.visited[id] = escape.tried
        if escape.crowd then
            escape.stands, escape.blocked, escape.retried, escape.retryAt = 0, nil, nil, nil
        end
    end
    if escape.startup and not escape.pending and canSettle and not escape.arrived then
        if now < session.roomObservedAt + 0.75 then return true end
        finishEscape("Found a training room with mobs and no other players.", true)
        return false
    end
    if escape.arrived then
        if session.observedRoom ~= id or (session.roomObservedAt or 0) < escape.arrived
            or ((escape.lowHealth or escape.startup) and session.roomMobCount == nil) then
            if now < escape.arrived + 1 then return true end
            if not escape.checked then
                escape.checked = true
                issue("look", "Checking the room for mobs", 1.5)
                return true
            end
        else
            if canSettle then
                if now < session.roomObservedAt + 0.75 then return true end
                finishEscape(escape.lowHealth and "Reached a different room with fewer than four mobs and no other players."
                    or escape.startup and "Found a training room with mobs and no other players."
                    or "Found a room with six or fewer novices and no other players.", true)
                return false
            end
        end
        escape.arrived, escape.checked = nil, false
        if escape.moves >= (escape.nextRouteReview or 8) then
            if escape.lowHealth then return retryEscape(escape, now, "Still looking for a safer room") end
            if escape.startup then return retryEscape(escape, now, "Still looking for a training room") end
            finishEscape("Could not find a less crowded room after eight moves.")
            return false
        end
    end
    if escape.crowd or escape.lowHealth then
        if escape.pending then
            if now < escape.sentAt + 2.5 then return true end
            if not escape.wrongDir then
                escape.blocked = escape.blocked or {}
                escape.blocked[escape.pending] = true
            end
            escape.pending = nil
        end
        if escape.moves == 0 and canSettle and not fullRecovery and not escape.lowHealth and not escape.startup then
            session.escape, session.action = nil, nil
            return false
        end
    end
    if now < (escape.retryAt or 0) then return true end
    if not session.upright then
        if escape.stands >= 2 then
            if escape.lowHealth or escape.startup then return retryEscape(escape, now, "Could not confirm standing") end
            finishEscape("Could not confirm standing.")
            return false
        end
        escape.stands = escape.stands + 1
        issue("stand", "Standing to get away", 1.5)
        return true
    end
    local exits = {}
    for _, dir in pairs(room.exits or {}) do
        if type(dir) == "string" and opposites[dir] then exits[dir] = true end
    end
    if next(exits) == nil and session.textExitRoom == id then exits = session.textExits or exits end
    local direction, back
    for _, dir in ipairs(directions) do
        if exits[dir] and not escape.tried[dir] then
            if dir ~= session.escapeBack then direction = dir; break end
            back = dir
        end
    end
    direction = direction or back
    if direction then
        escape.tried[direction], escape.pending, escape.sentAt = true, direction, getEpoch()
        escape.wrongDir = nil
        issue(direction, "Trying to leave " .. direction, escape.crowd and 2.5 or 2)
        return true
    end
    if not escape.checked and next(escape.tried) == nil then
        escape.checked = true
        issue("look", "Checking for an exit", 1.5)
        return true
    end
    if escape.crowd and escape.blocked and not escape.retried then
        for dir in pairs(escape.blocked) do escape.tried[dir] = nil end
        escape.blocked, escape.retried, escape.retryAt = nil, true, now + 0.75
        session.action = "Retrying blocked exits"
        return true
    end
    if escape.lowHealth or escape.startup then return retryEscape(escape, now, "No exit cleared yet") end
    finishEscape("No exit cleared.")
    return false
end

local function retreatNext(health)
    local escape = session.escape
    local id = tonumber(roomInfo().num)
    local count = id and session.observedRoom == id and session.roomMobCount
    if escape and escape.lowHealth then
        local stillInOrigin = escape.moves == 0 and not escape.pending and id == (escape.origin or escape.room)
        if not stillInOrigin or (count and count > recoveryMaxMobs) then
            return escapeNext(escape.crowd, true)
        end
        if count then session.escape, session.action = nil, nil end
    end
    if health > retreatHealth and not (session.escape and session.escape.lowHealth) then
        session.recoveringEscape = nil
        return false
    end

    if not count then
        local now = getEpoch()
        if now >= session.nextRoomCheck then
            session.nextRoomCheck = now + 5
            issue("look", "Checking the room before retreating", 1.5)
        end
        return true
    end
    session.escape, session.startupRoom, session.startupArrival = nil, nil, nil
    session.fullRecoveryRoom, session.sitAfterCrowdExit, session.crowdExitNeeded = nil, nil, nil
    session.opening = nil
    if count <= recoveryMaxMobs then
        session.recoveringEscape = true
        return false
    end
    return escapeNext(false, true)
end

function grind.stop(reason)
    if not session then return end
    local active = session
    session = nil
    killTimer(active.timer)
    killTrigger(active.trigger)
    for _, id in ipairs(active.events) do killAnonymousEventHandler(id) end
    for _, name in ipairs(active.paused) do enableTrigger(name) end
    message(reason or "Stopped.")
end

local function observe(raw)
    local line = raw:match("^[%s%c]*(.-)[%s%c]*$")
    local now = getEpoch()
    local delay = tonumber(line:match("^%[(%d+%.?%d*) sec%. delay%]$"))
    if delay then
        session.textReadyAt = now + delay + 0.25
        if session.timedReply then releaseCommand(now); session.timedReply = nil end
        return
    end

    local offensive, defensive = line:match("^OR:%s*([+-]?%d+)%s+DR:%s*([+-]?%d+)")
    if offensive then
        session.offensiveRating, session.defensiveRating = tonumber(offensive), tonumber(defensive)
        session.ratingCheckedAt = now
        if session.command == "stat" then releaseCommand(now) end
    end
    local command = session.command or ""
    if (command:match("^punch ") and line:match("^You punch at the .+!$"))
        or (command:match("^treat ") and line == "You tend your wounds.")
        or (command:match("^lay hands on ") and line == "You place your hands upon your chest and pray for a moment.") then
        session.timedReply = true
    elseif command:match("^punch ") and (punchRankMoves[line]
        or line == "You must move closer to your opponent's rank to engage in combat."
        or line == "I don't see what you are referring to." or line == "You must stand up first!") then
        session.ratingCheckedAt = session.offensiveRating and now or nil
        if punchRankMoves[line] and session.roomMobCount == 1 and now >= (session.nextPunchRankMove or 0) then
            session.punchRankMove, session.nextPunchRankMove = punchRankMoves[line], now + 15
            session.nextBrawlPunch = now
        end
        releaseCommand(now)
    end

    if line == "You sit down." or line == "You sit up." or line == "You are already seated!"
        or line == "You are already sitting!" or line == "You are seated." then
        session.seated, session.upright = true, false
        if command == "sit" then releaseCommand(now) end
    elseif line == "You stand up." or line == "You are already standing!" then
        session.seated, session.upright = false, true
        if command == "stand" then releaseCommand(now) end
    elseif line == "You lie down." or line == "You settle in to rest." then
        session.seated, session.upright = false, false
    elseif line:match("^Your .- takes %d+ points? of .- damage[!.]$") then
        session.noInjuryHP = nil
    elseif line == "Target is not injured." then
        local _, data = character()
        session.noInjuryHP = tonumber(data.hp)
    elseif line == "Target must be sitting or lying upon the ground to be healed." then
        session.seated = false
    end

    local exits = line:match("^Obvious paths: (.+)$") or line:match("^Obvious exits: (.+)$")
    if line == "** Command Queue Cleared." or line:find("Type%-ahead queue full") then
        session.lookRequests, session.roomView = {}, nil
    end
    local adjacentView = session.lookRequests[1] == "adjacent"
    observeGearReplacement(line, now)
    observeRoom(line, exits, now)
    if session.observedRoom == tonumber(roomInfo().num) then
        local attackerOrdinal = tonumber(line:match("^The (%d+)%a+ .+ at you!$"))
        if line:match("^An? .- enters[,%.]") or line:match("^%S+ .- just wandered in ")
            or line:match("^The .- wanders %a+[.!]$") or line:match("^The .- turns and runs %a+!$")
            or line:match("^The .- leaves %a+[.!]$") or line:match("^But the .- is dead!$")
            or (attackerOrdinal and session.roomMobCount and attackerOrdinal > session.roomMobCount)
            or (session.roomMobCount == 0 and (line:match("^The .+ at you!$")
                or line:match("^Your .- takes %d+ points? of .- damage[!.]$"))) then
            session.roomHasMobs, session.roomMobCount = nil, nil
            session.nextRoomCheck = now
        end
    end
    if session.fighterRules then
        observeFighterCrowd(line)
        observeFighterArmor(line, now)
    end
    if session.prayForStrengthen then observeStrengthen(line, now) end
    if session.opening then observeOpeningInventory(line) end
    if session.dragon then
        local subject = line:match("^You are (%S+) .-stage Dragon%.")
        if key(subject) == key(session.name) then session.dragonPath = combatProfiles.dragonPath(line) end
        observeDragonGear(line, now)
    end
    if exits and not adjacentView then
        session.textExitRoom, session.textExits = tonumber(roomInfo().num), {}
        for direction in exits:gmatch("%a+") do
            if opposites[direction] then session.textExits[direction] = true end
        end
    end
    local escape = session.escape
    if escape and escape.pending then
        if line:match("blocks you from leaving!$") then
            if escape.crowd then
                escape.blocked = escape.blocked or {}
                escape.blocked[escape.pending] = true
            end
            escape.pending, session.readyAt = nil, now + 0.25
        elseif line == "You cannot move in that direction." then
            escape.pending, session.readyAt = nil, now + 0.25
        elseif line == "You must stand up first!" then
            if escape.stands < 2 then escape.tried[escape.pending] = nil end
            escape.pending = nil
            session.upright = false
        end
    end

    if line:match("^You have prepared the following corridors%.+$") then
        session.corridorReport = {}
    elseif line == "You have the following elemental runes available to you..." then
        if session.corridorReport then session.corridors = session.corridorReport end
        session.corridorReport, session.runeReport = nil, {}
    elseif session.corridorReport then
        local number, name = line:match("^(%d+)%s+(.+)%s+%(%s*[%w_%-]+%s*%)%s*%[[A-Z]%]%s*%d+$")
        if number then table.insert(session.corridorReport, { number = tonumber(number), name = name }) end
        if line == ">" or line:match("^%[%d+%].-hp.*>$") then
            session.corridors, session.corridorReport = session.corridorReport, nil
            if session.action == "Checking prepared spells" then session.readyAt = now + 0.25 end
        end
    elseif session.runeReport then
        if line == "None." then session.runeReport.empty = true end
        for rune, count in line:gmatch("([%a][%a %-]-)%s+%-%s+(%d+)%s+weaves?%s+remain") do
            session.runeReport[runeKey(rune)] = tonumber(count)
        end
        if line == ">" or line:match("^%[%d+%].-hp.*>$") or line:match("^You may use ") then
            if next(session.runeReport) then
                session.runeReport.empty = nil
                session.runes, session.runeAt, session.runeCheckedAt = session.runeReport, now, now
                session.runeRefreshNeeded, session.runeFromHud = nil, nil
            end
            session.runeReport, session.runeCheckUntil = nil, nil
            if session.action == "Checking rune charges" then session.readyAt = now + 0.25 end
        end
    end

    session.spellcasting = tonumber(line:match("^%*?Spellcasting%s+%d+%s+(%d+)$")) or session.spellcasting
    local cast = session.cast
    if cast and now <= cast.replyUntil and line:match("^Weaving those runes cost you %d+ FPs?%.$") then
        for _, rune in ipairs(cast.runes) do
            local remaining = math.max(0, (session.runes[rune] or 0) - 1)
            session.runes[rune] = remaining
            if remaining <= vigorMinimumWeaves + 1 then session.runeRefreshNeeded = true end
        end
        session.cast = nil
    elseif cast and now <= cast.replyUntil and line == "You don't have the required runes or charges left to invoke this combination!" then
        session.blocked[cast.slot] = now + 60
        session.cast = nil
        invalidateRunes(now)
        session.nextVigor, session.readyAt = now + 0.5, now + 0.25
    elseif line == "Dozens of sparkling silver lights suddenly swirl around your body!"
        or line:match("^You expend %d+ fatigue keeping up the dragon vigor on yourself%.$") then
        session.dragonVigorActive = true
    elseif line == "The sparkling silver lights about you quickly fade away." then
        session.dragonVigorActive = false
    end
end

local function tick()
    local status, data = character()
    if key(status.name) ~= key(session.name) then grind.stop("Character changed."); return end
    local hp, hpMax = tonumber(data.hp), tonumber(data.hp_max)
    local fatigue, fatigueMax = tonumber(data.fatigue), tonumber(data.fatigue_max)
    if not hp or not hpMax or hpMax <= 0 then return end
    if hp <= 0 then grind.stop("HP reached zero."); return end

    local now = getEpoch()
    checkStrengthenResult(fatigue, now)
    rearmStrengthen(fatigue, fatigueMax)
    local fighterYard = session.fighterRules and session.crowd == novices
    if fighterYard then
        if hp < hpMax then
            session.yardRecovering = true
        elseif session.yardRecovering and session.room then
            session.yardRecovering = nil
            if not session.fullRecoveryRoom and not (session.escape and session.escape.lowHealth) then
                session.fullRecoveryRoom, session.nextCrowdExit = session.room, 0
            end
        end
    else
        session.yardRecovering = nil
    end
    if now < math.max(session.readyAt, session.textReadyAt, session.gmcpReadyAt) then return end
    local health, energy = hp / hpMax, fatigue and fatigueMax and fatigueMax > 0 and fatigue / fatigueMax
    if retreatNext(health) then return end
    if session.checkStartupRoom and health > retreatHealth then
        if not session.room then return end
        if session.observedRoom ~= session.room or session.roomMobCount == nil then
            if now >= session.nextRoomCheck then
                session.nextRoomCheck = now + 5
                issue("look", "Checking the starting room for mobs", 1.5)
            end
            return
        end
        session.checkStartupRoom = nil
        if not canStartTrainingHere() then
            session.startupRoom = session.room
            session.opening, session.punchRankMove = nil, nil
        end
    end
    if session.startupRoom or session.startupArrival or (session.fighterRules
        and (fighterYard or session.escape or session.crowdExitNeeded or session.sitAfterCrowdExit or session.fullRecoveryRoom)) then
        if session.sitAfterCrowdExit then
            if session.startupArrival and not canStartTrainingHere() then
                session.startupRoom, session.startupArrival, session.sitAfterCrowdExit = session.room, nil, nil
            elseif not session.startupArrival and not canSettleAfterCrowdExit() then
                session.sitAfterCrowdExit, session.crowdExitNeeded = nil, true
            end
        end
        if (session.startupRoom or session.fighterRules) and escapeNext(true) then
            session.opening = nil
            return
        end
        if session.sitAfterCrowdExit then
            if not session.seated and now >= (session.nextCrowdSit or 0) then
                session.nextCrowdSit = now + 4
                issue("sit", session.startupArrival and "Sitting in the training room" or "Sitting in the less crowded room", 1.25)
                return
            end
            if session.seated then
                session.sitAfterCrowdExit, session.nextCrowdSit, session.startupArrival = nil, nil, nil
            end
        end
    end
    if not session.gearReplacement and session.lastShield and data.shield_readied == false
        and not session.shieldChecked then
        -- Confirm a missing shield against inventory in case the combat message was missed.
        session.shieldChecked = true
        queueGearReplacement(session.lastShield, true)
    elseif data.shield_readied == true and not session.gearReplacement
        and not (session.pendingGear and session.pendingGear["(shield arm)"]) then
        session.shieldChecked = false
    end
    if replaceGear(now) then return end
    if data.shield_readied ~= true then session.note = "Paused until your shield is readied."; return end
    local dragonYard = session.dragon and session.crowd == novices
    if session.dragon then
        if dragonYard and not session.recoveringEscape and adjustDragonMail(now, health) then return end
        if adjustDragonHatchet(status, data, health, energy, now) then return end
        if not dragonYard and not session.recoveringEscape and adjustDragonMail(now, health) then return end
    end
    if fighterYard and not session.recoveringEscape then
        if adjustFighterArmor(now, health) then return end
        if session.crowdCount == nil and now >= session.nextRoomCheck then
            session.nextRoomCheck = now + 10
            issue("look", "Counting novice mercenaries", 1.5)
            return
        end
    end
    if strengthenNext(status, fatigue, energy, now) then return end
    if session.fighterRules and not fighterYard and not session.recoveringEscape then
        if adjustFighterArmor(now, health) then return end
        if fighterBiteNext(now, health, fatigue) then return end
    end
    if energy then
        if session.dragon then
            session.refilling = energy < 0.33 or (session.crowd == novices and energy <= 0.33)
        elseif session.layHands then
            if energy < 0.30 then
                session.refilling = true
            elseif energy > 0.70 then
                session.refilling = false
            end
        elseif energy < 0.50 then
            session.refilling = true
        elseif energy >= 0.80 then
            session.refilling = false
        end
    end
    local heal = hp < hpMax and (not session.noInjuryHP or hp < session.noInjuryHP)
    local safeYardRecovery = dragonYard and session.roomHasMobs == false
    local note
    if session.refilling and energy and not session.prayForStrengthen and not session.dragonVigorActive and now >= session.nextVigor
        and (not heal or health > 0.33 or safeYardRecovery or (fatigue < 8 and not session.recoveringEscape)) then
        local entry, slot, waiting = chooseVigor(status, data, now)
        if waiting then return end
        if entry then
            castVigor(entry, slot, now)
            return
        end
        note = slot
    end

    if maintainBrawling(data, now, health, fatigue) then return end

    if heal and (not fatigue or fatigue > 0) then
        if not session.seated then
            issue("sit", "Sitting to heal", 1.25)
        elseif session.layHands then
            issue("lay hands on " .. session.name, "Lay Hands", 5.5)
        else
            issue("treat " .. session.name, "Treating wounds", 7.25)
        end
    else
        session.action = nil
    end
    if note and note ~= session.note then message(note) end
    session.note = note
end

local function start(resuming)
    if session then message("Already running."); return end
    local status, data = character()
    if type(status.name) ~= "string" or not status.name:match("^[A-Za-z][A-Za-z'%-]*$") then
        message("Wait for your character to finish logging in."); return
    end
    if data.shield_readied ~= true then message("Ready your shield first, then run grindshield start."); return end
    if type(packaged) == "table" and not packaged.claim() then return end
    if OldCemeteryHunt and OldCemeteryHunt.running then OldCemeteryHunt.stop("Stopped for GrindShield.") end

    local now = getEpoch()
    local roundtime = math.max(0, tonumber(data.roundtime) or 0)
    local profile, class, race, path = characterProfile(status, hudFor(status.name))
    local position = tonumber(data.position)
    local room = roomInfo()
    local crowd = roomCrowd(room.name)
    session = { name = status.name, dragon = profile.dragonRecovery, fighterRules = profile.fighterShield,
        layHands = profile.shieldLayHands, prayForStrengthen = class == "fighter" and race ~= "dragon", nextReligionCheck = 0,
        profileLabel = combatProfiles.describe(class, race, path),
        seated = position == 2 or (position == nil and sitting == true),
        upright = position == 0 or (position == nil and standing == true), lastPosition = position,
        paused = {}, events = {}, blocked = {}, readyAt = now + (resuming and 7.25 or 0.25), textReadyAt = 0,
        lookRequests = {},
        gmcpReadyAt = now + roundtime, lastRoundtime = roundtime, nextVigor = 0,
        nextCorridors = 0, nextRunes = 0, nextStrengthen = 0, room = tonumber(room.num), crowd = crowd,
        checkStartupRoom = not resuming,
        nextRoomCheck = 0, nextGearCheck = 0, nextMailChange = 0, nextHatchetChange = 0, nextCopperChange = 0,
        nextRatingCheck = 0, nextBrawlPunch = 0, ratingWeaponReadied = data.weapon_readied,
        crowdBiteAttempts = 0, nextCrowdBite = 0, checkCrowd = resuming or crowd == novices,
        lastWeaponReadied = data.weapon_readied }
    if data.weapon_readied == false then session.hatchetReadied = false end
    for _, name in ipairs(competingTriggers) do
        if isActive(name, "trigger", true) > 0 then
            disableTrigger(name)
            table.insert(session.paused, name)
        end
    end
    session.trigger = tempRegexTrigger([[^(.+)$]], function() observe(matches[2]) end)
    session.events[1] = registerAnonymousEventHandler("gmcp.Char.Vitals", function()
        local _, vitals = character()
        rearmStrengthen(tonumber(vitals.fatigue), tonumber(vitals.fatigue_max))
        local hp, hpMax = tonumber(vitals.hp), tonumber(vitals.hp_max)
        if hp and hpMax and hpMax > 0 and hp / hpMax > retreatHealth then
            session.recoveringEscape = nil
        end
        if session.ratingWeaponReadied ~= vitals.weapon_readied then
            session.ratingWeaponReadied, session.ratingCheckedAt = vitals.weapon_readied, nil
            session.nextRatingCheck = getEpoch()
            if (session.command or ""):match("^remove ") and vitals.weapon_readied == false then
                releaseCommand(getEpoch())
            end
        end
        if session.dragon and session.lastWeaponReadied ~= vitals.weapon_readied then
            session.lastWeaponReadied = vitals.weapon_readied
            if vitals.weapon_readied == false then
                session.hatchetReadied = false
            end
        end
        local remaining = tonumber(vitals.roundtime)
        if remaining and remaining >= 0 and remaining ~= session.lastRoundtime then
            session.lastRoundtime, session.gmcpReadyAt = remaining, getEpoch() + remaining
        end
        local currentPosition = tonumber(vitals.position)
        if currentPosition and currentPosition ~= session.lastPosition then
            session.lastPosition = currentPosition
            session.upright, session.seated = currentPosition == 0, currentPosition == 2
            if (session.command == "stand" and session.upright) or (session.command == "sit" and session.seated) then
                releaseCommand(getEpoch())
            end
        end
    end)
    session.events[2] = registerAnonymousEventHandler("sysDisconnectionEvent", function() grind.stop("Disconnected.") end)
    session.events[3] = registerAnonymousEventHandler("gmcp.Room.Info", function()
        local escape = session.escape
        local info = roomInfo()
        local id, crowd = tonumber(info.num), roomCrowd(info.name)
        if id ~= session.room then
            session.opening, session.punchRankMove, session.nextPunchRankMove = nil, nil, nil
            session.room, session.crowd, session.crowdCount, session.roomView = id, crowd, nil, nil
            session.observedRoom, session.roomHasMobs, session.roomHasPlayers = nil, nil, nil
            session.roomMobCount, session.roomTarget = nil, nil
            session.crowdTarget, session.crowdBiteDone, session.crowdBiteAttempts, session.nextCrowdBite = nil, false, 0, 0
            session.checkCrowd = true
            session.nextRoomCheck = getEpoch() + 1
        end
        if escape and escape.room and id and id ~= escape.room then
            session.readyAt = math.min(session.readyAt, getEpoch() + 0.25)
        end
    end)
    session.events[4] = registerAnonymousEventHandler("gmcp.Room.WrongDir", function()
        local escape = session.escape
        if escape and escape.pending then
            if escape.crowd then
                escape.wrongDir = true
            else
                escape.pending, session.readyAt = nil, getEpoch() + 0.25
            end
        end
    end)
    session.events[#session.events + 1] = registerAnonymousEventHandler("sysDataSendRequest", function(_, command)
        command = key(command)
        if (command:match("^invoke%s") or command:match("^cast%s")) and not session.sendingTrackedCast then
            invalidateRunes(getEpoch())
            session.cast = nil
        end
        local verb, argument = command:match("^(%a+)%s+(%a+)$")
        if command:match("^bite%s") or command:match("^kill%s") or command:match("^claw%s")
            or command:match("^fire%s") or command:match("^martial%s") or command:match("^punch%s") then
            session.ratingCheckedAt = nil
            if command ~= session.command then session.nextRatingCheck = getEpoch() end
        end
        if (verb == "l" or verb == "look") and (opposites[argument] or shortDirections[argument]) then
            table.insert(session.lookRequests, "adjacent")
        elseif command == "l" or command == "look" then
            table.insert(session.lookRequests, "local")
        end
    end)
    session.timer = tempTimer(0.25, tick, true)
    message("Started for " .. session.name .. " using " .. (session.layHands and "Lay Hands" or "Treat") .. ".")
end

function grind.resume(previous)
    start(true)
    if not session or not previous then return end
    if previous.readyAt then session.readyAt = math.max(session.readyAt, previous.readyAt) end
    session.replacementArmor = previous.replacementArmor
    session.checkStartupRoom = previous.checkStartupRoom
    if session.room == previous.room then
        session.escape = previous.escape
        if session.escape and session.escape.lowHealth then session.escape.crowd = false end
        session.recoveringEscape = previous.recoveringEscape
        session.startupArrival = previous.startupArrival
        session.sitAfterCrowdExit = previous.sitAfterCrowdExit
    end
    session.startupRoom = previous.startupRoom
    session.crowdExitNeeded = previous.crowdExitNeeded
    if session.dragon and previous.dragonVigorActive then
        session.dragonVigorActive = true
    end
    if session.prayForStrengthen then
        session.prayer, session.religion = previous.prayer, previous.religion
        session.strengthenSucceeded = previous.strengthenSucceeded
        session.nextStrengthen = previous.nextStrengthen or 0
        session.nextReligionCheck = previous.nextReligionCheck or 0
    end
    if session.fighterRules then
        session.fullRecoveryRoom = previous.fullRecoveryRoom
        session.yardRecovering = previous.yardRecovering
        if session.room == previous.room and session.crowd.name == (previous.crowdName or orks.name) then
            session.crowdBiteDone = previous.crowdBiteDone
            session.crowdBiteAttempts = previous.crowdBiteAttempts
            session.nextCrowdBite = previous.nextCrowdBite
        end
    end
end

function grind.recoveryState()
    if not session then return end
    return { room = session.room, crowdName = session.crowd.name,
        readyAt = math.max(session.readyAt, session.textReadyAt, session.gmcpReadyAt),
        escape = session.escape, startupRoom = session.startupRoom, checkStartupRoom = session.checkStartupRoom,
        startupArrival = session.startupArrival, sitAfterCrowdExit = session.sitAfterCrowdExit,
        recoveringEscape = session.recoveringEscape,
        crowdExitNeeded = session.crowdExitNeeded, dragonVigorActive = session.dragonVigorActive,
        replacementArmor = session.replacementArmor,
        yardRecovering = session.yardRecovering,
        fullRecoveryRoom = session.fullRecoveryRoom,
        crowdBiteDone = session.crowdBiteDone, crowdBiteAttempts = session.crowdBiteAttempts,
        nextCrowdBite = session.nextCrowdBite,
        prayer = session.prayer, religion = session.religion, strengthenSucceeded = session.strengthenSucceeded,
        nextStrengthen = session.nextStrengthen, nextReligionCheck = session.nextReligionCheck }
end

function grind.isRunning()
    return session ~= nil
end

function grind.command(action)
    action = key(action)
    if action == "start" or (action == "" and not session) then
        start()
    elseif action == "stop" or action == "" then
        if session then grind.stop() else message("Stopped.") end
    elseif action == "status" then
        if not session then message("Stopped."); return end
        local detail = session.note or session.prayerNote or session.action or "Waiting for an injury or low fatigue."
        if session.crowdCount ~= nil and (session.dragon or session.fighterRules) then
            local label = session.crowd.plural:gsub("^%l", string.upper)
            detail = detail .. (" %s %d."):format(label, session.crowdCount)
        end
        if session.dragon then
            local mail = session.mailWorn == nil and "unknown" or (session.mailWorn and "on" or "off")
            detail = detail .. (" Leather mail %s."):format(mail)
        end
        if session.dragon and session.hatchetReadied ~= nil then
            detail = detail .. (session.hatchetReadied and " Hatchet readied." or " Hatchet unready.")
        end
        if session.fighterRules and session.crowdCount ~= nil then
            if session.copperWorn ~= nil then
                detail = detail .. (session.copperWorn and " Copper armor on." or " Copper armor off.")
            end
            if session.crowdBiteDone then detail = detail .. " Bite used." end
        end
        if session.ratingCheckedAt then
            detail = detail .. (" OR %d, DR %d. %s"):format(session.offensiveRating, session.defensiveRating,
                session.offensiveRating <= brawlingMaxOR and "Brawling active." or "Brawling inactive.")
        end
        message(session.name .. " is grinding with " .. (session.layHands and "Lay Hands" or "Treat") .. ". " .. detail
            .. "\nProfile: " .. session.profileLabel .. ".")
    else
        message("Use grindshield start, stop, status, or help. Ready a shield before starting.")
    end
end

if type(packaged) == "table" then return grind end
GrindShield = grind
