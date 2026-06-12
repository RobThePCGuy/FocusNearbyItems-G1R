-- ============================================================================
--  FocusNearbyPickups (Lua) - UE4SS mod for Gothic 1 Remake (UE 5.4.3)  v3.10.2
-- ----------------------------------------------------------------------------
--  Feeds far pickups, lootable bodies, and chests into UOutlineSubsystem past the
--  game's own ~10m sensor (real subsystem-managed in-sight outlines, faded by the
--  engine - not faked stencils). Requires the in-game "Highlight Items" option ON.
--
--  Version history lives in CHANGELOG.md (current: v3.10.2).
--
-- ============================================================================

local G1R  = require("G1R")
local core = G1R.core

-- ------------------------------- CONFIG -------------------------------------
-- Every tunable value lives in FNPConfig.lua (next to this file in the mod's
-- Scripts folder). They're pulled into same-named locals below, so the rest of
-- main.lua is unchanged. Edit FNPConfig.lua to tune the mod.
local ok, Cfg = pcall(require, "FNPConfig")
if not ok or type(Cfg) ~= "table" then
    error("[FocusNearbyPickups] couldn't load FNPConfig.lua (it goes next to main.lua in the mod's Scripts folder). require said: " .. tostring(Cfg))
end

local STENCIL_USAGE                    = Cfg.STENCIL_USAGE
local USE_THICK_OUTLINE                = Cfg.USE_THICK_OUTLINE
local NEAR_HANDOFF_ON                  = Cfg.NEAR_HANDOFF_ON
local NEAR_HANDOFF_OFF                 = Cfg.NEAR_HANDOFF_OFF
local MAX_RADIUS_ON                    = Cfg.MAX_RADIUS_ON
local MAX_RADIUS_OFF                   = Cfg.MAX_RADIUS_OFF
local REQUIRE_IN_VIEW                  = Cfg.REQUIRE_IN_VIEW
local VIEW_HALF_ANGLE_DEG              = Cfg.VIEW_HALF_ANGLE_DEG
local REQUIRE_PLAYER_USABLE            = Cfg.REQUIRE_PLAYER_USABLE
local REQUIRE_LINE_OF_SIGHT            = Cfg.REQUIRE_LINE_OF_SIGHT
local LOS_DEBOUNCE_PASSES              = Cfg.LOS_DEBOUNCE_PASSES
local LOS_END_GAP                      = Cfg.LOS_END_GAP
local LOS_TRACE_CHANNEL                = Cfg.LOS_TRACE_CHANNEL
local LOS_CHARACTER_ZLIFT              = Cfg.LOS_CHARACTER_ZLIFT
local LOS_CHEST_ZLIFTS                 = Cfg.LOS_CHEST_ZLIFTS
local TRACE_BUDGET                     = Cfg.TRACE_BUDGET
local OUTLINE_ALPHA                    = Cfg.OUTLINE_ALPHA
local OUTLINE_FAR_DISTANCE             = Cfg.OUTLINE_FAR_DISTANCE
local THICKNESS_MULTIPLIER             = Cfg.THICKNESS_MULTIPLIER
local OUTLINE_COLOR_ENABLED            = Cfg.OUTLINE_COLOR_ENABLED
local OUTLINE_COLOR                    = Cfg.OUTLINE_COLOR
local PASS_MS                          = Cfg.PASS_MS
local RECLAIM_MS                       = Cfg.RECLAIM_MS
local USE_QUEUE_REMOVE                 = Cfg.USE_QUEUE_REMOVE
local ITEM_CLASS                       = Cfg.ITEM_CLASS
local ITEM_CLASS_PATH                  = Cfg.ITEM_CLASS_PATH
local HIGHLIGHT_CARCASSES              = Cfg.HIGHLIGHT_CARCASSES
local CARCASS_EXCLUDE_WORLDPOINT       = Cfg.CARCASS_EXCLUDE_WORLDPOINT
local CARCASS_CLASS                    = Cfg.CARCASS_CLASS
local CARCASS_AIM_DARK_ENABLED         = Cfg.CARCASS_AIM_DARK_ENABLED
local CARCASS_MARK_WHILE_BEING_USED    = Cfg.CARCASS_MARK_WHILE_BEING_USED
local AIM_DARK_RANGE                   = Cfg.AIM_DARK_RANGE
local AIM_DARK_RANGE_MAX               = Cfg.AIM_DARK_RANGE_MAX
local AIM_DARK_COS                     = Cfg.AIM_DARK_COS
local AIM_DARK_PASSES                  = Cfg.AIM_DARK_PASSES
local LOOTED_FILE                      = Cfg.LOOTED_FILE
local HIGHLIGHT_CHESTS                 = Cfg.HIGHLIGHT_CHESTS
local CHEST_CLASS                      = Cfg.CHEST_CLASS
local CHEST_NAME_TERMS                 = Cfg.CHEST_NAME_TERMS
local CHEST_NAME_EXCLUDE               = Cfg.CHEST_NAME_EXCLUDE
local CHEST_REQUIRE_LINE_OF_SIGHT      = Cfg.CHEST_REQUIRE_LINE_OF_SIGHT
local CHEST_DIM_OPENED                 = Cfg.CHEST_DIM_OPENED
local AUTO_LOOT_ENABLED                = Cfg.AUTO_LOOT_ENABLED
local AUTO_LOOT_RADIUS                 = Cfg.AUTO_LOOT_RADIUS
local AUTO_LOOT_REQUIRE_IN_VIEW        = Cfg.AUTO_LOOT_REQUIRE_IN_VIEW
local AUTO_LOOT_VIEW_HALF_ANGLE_DEG    = Cfg.AUTO_LOOT_VIEW_HALF_ANGLE_DEG
local AUTO_LOOT_COOLDOWN_MS            = Cfg.AUTO_LOOT_COOLDOWN_MS
local AUTO_LOOT_MAX_PER_PASS           = Cfg.AUTO_LOOT_MAX_PER_PASS
local AUTO_LOOT_RETRY_LIMIT            = Cfg.AUTO_LOOT_RETRY_LIMIT
local AUTO_LOOT_RESPECT_OWNERSHIP      = Cfg.AUTO_LOOT_RESPECT_OWNERSHIP
local AUTO_LOOT_SKIP_UNKNOWN_OWNERSHIP = Cfg.AUTO_LOOT_SKIP_UNKNOWN_OWNERSHIP
local AUTO_LOOT_EXCLUDE_ENABLED        = Cfg.AUTO_LOOT_EXCLUDE_ENABLED
local AUTO_LOOT_EXCLUDE_TERMS          = Cfg.AUTO_LOOT_EXCLUDE_TERMS
local CARCASS_DEBUG                    = Cfg.CARCASS_DEBUG
local CARCASS_DEBUG_RADIUS             = Cfg.CARCASS_DEBUG_RADIUS
local CARCASS_DEBUG_MAX                = Cfg.CARCASS_DEBUG_MAX
local CARCASS_LOG_FILE                 = Cfg.CARCASS_LOG_FILE
local DEBUG_LOG                        = Cfg.DEBUG_LOG
local OWNERSHIP_PROBE                  = Cfg.OWNERSHIP_PROBE
local KEYBIND_MODE                     = Cfg.KEYBIND_MODE
local HIGHLIGHT_KEY                    = Cfg.HIGHLIGHT_KEY
local PEEK_SECONDS                     = Cfg.PEEK_SECONDS
-- ----------------------------------------------------------------------------

-- DBG gates the (slightly) costlier diagnostic bookkeeping - per-target reason strings,
-- AddOutline-return capture, file logging - so normal play (debug off) pays nothing for it.
local DBG = CARCASS_DEBUG or DEBUG_LOG

local _kbMode = string.lower(tostring(KEYBIND_MODE or "toggle"))
local KEYBIND_PEEK  = (_kbMode == "peek")                -- otherwise: toggle

-- Outlines start OFF in every mode; F6 reveals them. (The old build started toggle mode ON,
-- outlining the whole area on launch - not wanted for a reveal key.)
local Enabled         = false
local peekUntil       = -1e9                             -- peek mode: os.clock() deadline to auto-off
local subsysCache   = nil
local subsysAddr    = nil      -- identity of the cached subsystem; a change = level reload -> reset our flags
local dmlibCache    = nil
local ownershipCache = nil
local pcCache       = nil
local csCache       = nil
local playerContainerCache = nil
local targets       = {}       -- fullname -> entry
local discovered    = false
local cfgApplied    = false
local oCA, oFA, oFD, oCT, oFT  -- captured original Config values (for restore)
local oStencilColors = nil     -- captured original StencilOutlineData colors (for restore)

-- gameSight: the game's OWN sensor outline set, rebuilt each pass from
-- UOutlineSubsystem.RegisteredOutlines (KeepTrackFromSensor==true). lootedKeys is the
-- session ratchet: corpses the aim check concluded the game refuses point-blank = looted.
local sensorSet     = {}       -- compAddr -> true (the game outlines it = still lootable)
local sensorOk      = false    -- did THIS pass's RegisteredOutlines read succeed?
local lootedKeys    = {}       -- entry fullname -> true (session; cleared on level reload)

local statN = { scans = 0 }
local thr   = { rget = 0, rcall = 0, k2 = 0, add = 0, rem = 0, sight = 0 }
local lastRates = -1e9
local lastDiscoverClock = -1e9   -- os.clock() of the last full discover() (anti-stutter throttle)

-- precomputed squared thresholds (filled by recomputeBands)
local NEAR_ON2, NEAR_OFF2, MAX_ON2, MAX_OFF2, AUTO_LOOT_RADIUS2
local function recomputeBands()
    NEAR_ON2  = NEAR_HANDOFF_ON  * NEAR_HANDOFF_ON
    NEAR_OFF2 = NEAR_HANDOFF_OFF * NEAR_HANDOFF_OFF
    MAX_ON2   = MAX_RADIUS_ON    * MAX_RADIUS_ON
    MAX_OFF2  = MAX_RADIUS_OFF   * MAX_RADIUS_OFF
    AUTO_LOOT_RADIUS2 = AUTO_LOOT_RADIUS * AUTO_LOOT_RADIUS
end
recomputeBands()

-- ---- reflection helpers: sourced from the shared G1R library ----------------
-- rget/rcall keep THIN LOCAL WRAPPERS so FNP's thr.* throw counters (the flight
-- recorder's RATES line) still tick on every caught throw; the access itself goes
-- through G1R.core. rset/safeObj/vec3/num match G1R.core exactly so they alias it.
-- (readVec and arrNum stay local further down: readVec must funnel through the
-- counter-bumping rget; arrNum must use GetArrayNum for struct-array slot counts,
-- see its note - G1R.arrays.count is ForEach-only and under-counts those to 0.)
local function rget(o, n)
    local ok, v = core.tryGet(o, n)          -- throw-exposing property read
    if ok then return v end
    thr.rget = thr.rget + 1
end
local rset = core.rset
local function rcall(o, n)
    local ok, v = core.rcall(o, n)
    if ok then return v end
    thr.rcall = thr.rcall + 1
end
local safeObj = core.safeObj
local vec3    = core.vec3
local num     = core.num

-- Append a line to the diagnostic log file (used by the carcass log AND event markers).
local function flog(line)
    local f = io.open(CARCASS_LOG_FILE, "a")
    if f then f:write(line); f:write("\n"); f:close() end
end

-- ---- looted-state persistence (survives a hot-reload; see LOOTED_FILE note) --
-- Load the on-disk looted set into lootedKeys at script start. Returns the count loaded.
local function loadLootedKeys()
    local n = 0
    local f = io.open(LOOTED_FILE, "r")
    if not f then return 0 end
    for line in f:lines() do
        if line ~= nil and line ~= "" then lootedKeys[line] = true; n = n + 1 end
    end
    f:close()
    return n
end
-- Append one newly-looted name (idempotent at the table level; the file may hold dupes,
-- which load harmlessly into the same key). Cheap: one short append per NEW mark.
local function persistLooted(name)
    local f = io.open(LOOTED_FILE, "a")
    if f then f:write(name); f:write("\n"); f:close() end
end
-- Drop the persisted set on a genuine level/area change (the corpses are gone; a re-stock
-- there must not read as looted). lootedKeys itself is cleared by the caller.
local function clearLootedFile()
    local f = io.open(LOOTED_FILE, "w"); if f then f:close() end
end
-- Rewrite the whole file from the current lootedKeys table (used on UN-mark/self-correct,
-- where an append can't drop a name). lootedKeys is small, so this is cheap.
local function rewriteLootedFile()
    local f = io.open(LOOTED_FILE, "w")
    if not f then return end
    for name in pairs(lootedKeys) do f:write(name); f:write("\n") end
    f:close()
end


local function safeAddOutline(s, c)
    if not (safeObj(s) and safeObj(c)) then return false end
    local ok, ret = pcall(function() return s:AddOutline(c, STENCIL_USAGE, USE_THICK_OUTLINE) end)
    if not ok then thr.add = thr.add + 1; return false end
    return true, ret
end
local function safeRemoveOutline(s, c)
    if not USE_QUEUE_REMOVE then return true end
    if not (safeObj(s) and safeObj(c)) then return false end
    local ok = pcall(function() s:QueueRemoveOutline(c) end)
    if not ok then thr.rem = thr.rem + 1 end
    return ok
end

local function clearTargetTable()
    targets = {}
    discovered = false
end

-- ---- subsystem + config (cached, with reload detection) --------------------
-- subsys() re-resolves on a cache miss. The stale-ref drop after a save-load is driven by
-- checkWorldReload() (a cheap pawn-address change check that nils subsysCache), not a per-pass
-- FindAllOf (which would microstutter). On the re-resolved instance the address below differs from
-- subsysAddr, so clearTargetTable() drops every stale corpse/item ref. (UOutlineSubsystem is
-- GameState-scoped, so it really is a new instance after a load.)
local function subsys()
    if safeObj(subsysCache) then return subsysCache end
    local list = FindAllOf("OutlineSubsystem"); local s = nil
    if list then for _, x in pairs(list) do if safeObj(x) then s = x end end end
    subsysCache = s
    if s then
        local ok, a = pcall(function() return s:GetAddress() end)
        local a2 = ok and a or nil
        if a2 ~= subsysAddr then
            -- new subsystem instance: its RegisteredOutlines is empty, so every "outlined"
            -- flag AND cached target UObject ref we hold is stale. Drop the table outright so
            -- the next pass re-discovers live actors instead of reusing save/load survivors.
            -- Distinguish a GENUINE level/area change (subsysAddr was already set -> different
            -- instance) from the FIRST-EVER resolve after a script (re)load (subsysAddr == nil):
            -- only the genuine change drops lootedKeys, so a hot-reload keeps the disk-loaded set.
            local genuine = (subsysAddr ~= nil)
            subsysAddr = a2
            clearTargetTable()
            pcCache, csCache, playerContainerCache = nil, nil, nil
            ownershipCache = nil
            cfgApplied = false
            if genuine then
                for k in pairs(lootedKeys) do lootedKeys[k] = nil end   -- those corpses are gone
                clearLootedFile()
                flog("[reload] genuine subsystem change -> targets, caches, lootedKeys + file cleared")
            end
        end
    end
    return s
end
local function cfgOf()
    local s = subsys(); if not s then return nil end
    local c = rget(s, "Config"); if safeObj(c) then return c end
end

-- ---- outline color (Config.StencilOutlineData[*].Color -> UpdateColorTable) -
-- The renderer reads each stencil usage's color from a color table the config rebuilds from
-- StencilOutlineData; we set every usage's FLinearColor then push the table. Reads (capture)
-- are reliable; the writes go into a TMap-of-structs, so everything is pcall'd and the result
-- is logged - if a write doesn't take, the color is simply left unchanged (never a crash).
local function colorWorld()
    if subsysCache then
        local ok, w = pcall(function() return subsysCache:GetWorld() end)
        if ok and safeObj(w) then return w end
    end
    if safeObj(pcCache) then
        local ok, w = pcall(function() return pcCache:GetWorld() end)
        if ok and safeObj(w) then return w end
    end
    return nil
end
-- Visit each stencil usage's Color struct via the StencilOutlineData TMap. Returns true if
-- at least one Color was visited.
local function eachStencilColor(cfg, fn)
    local map = rget(cfg, "StencilOutlineData")
    if map == nil then return false end
    local any = false
    pcall(function()
        map:ForEach(function(_, vP)
            local v = vP
            local okv, vv = pcall(function() return vP:get() end)
            if okv and vv ~= nil then v = vv end
            local col = rget(v, "Color")
            if col ~= nil then any = true; fn(col) end
        end)
    end)
    return any
end
local function pushColorTable(cfg)
    local w = colorWorld()
    if not w then return false end
    return (pcall(function() cfg:UpdateColorTable(w) end))
end
local function applyOutlineColor(cfg)
    if not OUTLINE_COLOR_ENABLED then return end
    if oStencilColors == nil then                       -- capture originals once
        oStencilColors = {}
        eachStencilColor(cfg, function(col)
            oStencilColors[#oStencilColors + 1] =
                { num(col, "R") or 1, num(col, "G") or 1, num(col, "B") or 1, num(col, "A") or 1 }
        end)
    end
    local n = 0
    eachStencilColor(cfg, function(col)
        rset(col, "R", OUTLINE_COLOR.R); rset(col, "G", OUTLINE_COLOR.G)
        rset(col, "B", OUTLINE_COLOR.B); rset(col, "A", OUTLINE_COLOR.A)
        n = n + 1
    end)
    local pushed = pushColorTable(cfg)
    if DBG then flog(string.format("[color] set %d stencil color(s) to (%.2f,%.2f,%.2f,%.2f); UpdateColorTable=%s",
        n, OUTLINE_COLOR.R, OUTLINE_COLOR.G, OUTLINE_COLOR.B, OUTLINE_COLOR.A, tostring(pushed))) end
end
local function restoreOutlineColor(cfg)
    if oStencilColors == nil then return end
    local i = 0
    eachStencilColor(cfg, function(col)
        i = i + 1
        local o = oStencilColors[i]
        if o then rset(col, "R", o[1]); rset(col, "G", o[2]); rset(col, "B", o[3]); rset(col, "A", o[4]) end
    end)
    pushColorTable(cfg)
end


local function applyConfig()
    if cfgApplied then return end
    local cfg = cfgOf(); if not cfg then return end
    if oCA == nil then
        oCA = rget(cfg, "OutlineClosestAlpha");     oFA = rget(cfg, "OutlineFarthestAlpha")
        oFD = rget(cfg, "OutlineFarthestDistance")
        oCT = rget(cfg, "OutlineClosestThickness"); oFT = rget(cfg, "OutlineFarthestThickness")
    end
    rset(cfg, "OutlineClosestAlpha",  OUTLINE_ALPHA)
    rset(cfg, "OutlineFarthestAlpha", OUTLINE_ALPHA)
    if type(oFD) == "number" then rset(cfg, "OutlineFarthestDistance",  OUTLINE_FAR_DISTANCE) end
    if type(oCT) == "number" then rset(cfg, "OutlineClosestThickness",  oCT * THICKNESS_MULTIPLIER) end
    if type(oFT) == "number" then rset(cfg, "OutlineFarthestThickness", oFT * THICKNESS_MULTIPLIER) end
    applyOutlineColor(cfg)
    cfgApplied = true
end
local function restoreConfig()
    if oCA == nil then return end
    local cfg = cfgOf(); if not cfg then return end
    rset(cfg, "OutlineClosestAlpha",  oCA);  rset(cfg, "OutlineFarthestAlpha", oFA)
    if oFD ~= nil then rset(cfg, "OutlineFarthestDistance",  oFD) end
    if oCT ~= nil then rset(cfg, "OutlineClosestThickness",  oCT) end
    if oFT ~= nil then rset(cfg, "OutlineFarthestThickness", oFT) end
    restoreOutlineColor(cfg)
    cfgApplied = false
end

-- ksl (the KismetSystemLibrary CDO handle) is now G1R.trace.ksl - see hasLineOfSight.

local function dmlib()
    if safeObj(dmlibCache) then return dmlibCache end
    local ok, o = pcall(StaticFindObject, "/Script/G1R.Default__DataModuleLibrary")
    if ok and safeObj(o) then dmlibCache = o end
    return dmlibCache
end

-- PlayerController via G1R.player.bits(): sweeps for the controller that actually POSSESSES a
-- pawn instead of trusting a stale FindFirstOf. Cached in pcCache, but re-resolved whenever the
-- cached controller's pawn stops resolving, never on IsValid() alone (which lies on a freed+reused
-- controller after a save-load). nil during menus/loading.
local function playerController()
    if pcCache and safeObj(pcCache) and safeObj(rget(pcCache, "Pawn")) then
        return pcCache
    end
    pcCache = G1R.player.bits()
    return pcCache
end

local function playerPawn()
    local pc = playerController()
    if not pc then return nil end
    local pawn = rget(pc, "Pawn")
    if safeObj(pawn) then return pawn end
end

-- Cheap save-load / level-change detector. The player pawn is a world actor recreated on every
-- load, so a CHANGED pawn address = the world reloaded and every cached target/subsystem ref is
-- now stale. We just nil the subsystem cache; subsys() then re-resolves and its address-change
-- branch clears targets/caches/lootedKeys. Event-driven and FindAllOf-free (so it can't stutter).
local lastPawnAddr = nil
local function checkWorldReload()
    local pc = playerController()
    if not safeObj(pc) then return end
    local pawn = rget(pc, "Pawn")
    if not safeObj(pawn) then return end
    local ok, a = pcall(function() return pawn:GetAddress() end)
    if not ok or a == nil or a == 0 then return end
    if lastPawnAddr ~= nil and a ~= lastPawnAddr then subsysCache = nil end
    lastPawnAddr = a
end

local function playerState()
    local pc = playerController()
    if not pc then return nil end
    if not safeObj(csCache) then
        csCache = rcall(pc, "BP_GetCharacterState") or rget(pc, "PlayerState")
    end
    if safeObj(csCache) then return csCache end
end

local function ownershipSubsystem()
    if ownershipCache and safeObj(ownershipCache) then return ownershipCache end
    local list = FindAllOf("OwnershipSubsystem")
    if list then
        for _, x in pairs(list) do
            if safeObj(x) then
                ownershipCache = x
                return x
            end
        end
    end
end

local function relationNumber(rel)
    if type(rel) == "number" then return rel end
    local n = tonumber(rel)
    if n ~= nil then return n end
end

local function hasFlag(n, flag)
    return n ~= nil and math.floor(n / flag) % 2 >= 1
end

local function ownershipRelationAllowsAutoLoot(rel)
    local n = relationNumber(rel)
    if n ~= nil then
        if n == 0 then return true, "none" end
        if hasFlag(n, 16) or hasFlag(n, 32) then return false, "owned-other" end
        return true, "owned-self"
    end

    local text = core.s2(rel) or tostring(rel or "")
    if text == "" then return nil, "unknown" end
    local l = string.lower(text)
    if string.find(l, "other", 1, true) ~= nil then return false, text end
    if string.find(l, "none", 1, true) ~= nil or string.find(l, "myself", 1, true) ~= nil then
        return true, text
    end
    return true, text
end

local function autoLootOwnershipAllowed(e)
    if not AUTO_LOOT_RESPECT_OWNERSHIP then return true end
    if e.autoLootOwnershipAllowed ~= nil then return e.autoLootOwnershipAllowed end

    local cs = playerState()
    local osub = ownershipSubsystem()
    if not (safeObj(cs) and safeObj(osub) and safeObj(e.actor)) then
        e.autoLootOwnershipReason = "ownership-unreadable"
        return not AUTO_LOOT_SKIP_UNKNOWN_OWNERSHIP
    end

    local ok, rel = pcall(function()
        return osub:GetOwnershipRelationOfItemInWorld(cs, e.actor)
    end)
    if not ok then
        e.autoLootOwnershipReason = "ownership-threw"
        return not AUTO_LOOT_SKIP_UNKNOWN_OWNERSHIP
    end

    local allowed, why = ownershipRelationAllowsAutoLoot(rel)
    e.autoLootOwnershipReason = tostring(why or rel or "unknown")
    if allowed == nil then
        return not AUTO_LOOT_SKIP_UNKNOWN_OWNERSHIP
    end

    e.autoLootOwnershipAllowed = allowed
    return allowed
end

local function containerFromDataModuleComponent(dmc)
    if not safeObj(dmc) then return nil end
    local arr = rget(dmc, "m_DataModules")
    if arr == nil then return nil end

    local found = nil
    pcall(function()
        arr:ForEach(function(_, elP)
            if found ~= nil then return end
            local el = elP
            local okv, v = pcall(function() return elP:get() end)
            if okv and v ~= nil then el = v end
            if safeObj(el) and rget(el, "m_Inventory") ~= nil then
                found = el
            end
        end)
    end)
    return found
end

local function playerContainerDM()
    if safeObj(playerContainerCache) then return playerContainerCache end

    local pawn = playerPawn()
    local lib = dmlib()
    if lib and safeObj(pawn) then
        local ok, dm = pcall(function() return lib:GetContainerDataModule(pawn) end)
        if ok and safeObj(dm) then
            playerContainerCache = dm
            return dm
        end
    end

    local cs = playerState()
    local dm = containerFromDataModuleComponent(rget(cs, "DataModuleComponent"))
        or containerFromDataModuleComponent(rget(pawn, "m_DataModuleComponent"))
    if safeObj(dm) then
        playerContainerCache = dm
        return dm
    end
end

-- ---- discovery (cached; slow game-thread rescan) ---------------------------
local function dropTarget(e)
    if not e then return end
    if e.name then targets[e.name] = nil end
end

-- Plain-substring match of any term against an already-lowercased name.
local function nameMatchesAny(lowerName, terms)
    for _, t in ipairs(terms) do
        if string.find(lowerName, t, 1, true) ~= nil then return true end
    end
    return false
end


local function addTarget(actor, kind)
    if not safeObj(actor) then return end
    local name = actor:GetFullName()
    if targets[name] then return end
    if kind == "chest" then
        local ln = string.lower(name)
        if not nameMatchesAny(ln, CHEST_NAME_TERMS) then return end
        if nameMatchesAny(ln, CHEST_NAME_EXCLUDE) then return end
    elseif kind == "char" then
        -- skip the town WorldPointActor spawner-twins (they stream out -> stale ref -> -1 AV crash)
        if CARCASS_EXCLUDE_WORLDPOINT and string.find(string.lower(name), "worldpointactor", 1, true) then return end
    end
    local addr; local ok, a = pcall(function() return actor:GetAddress() end); if ok then addr = a end
    local e = { actor = actor, name = name, addr = addr,
                isChar = (kind == "char"), isChest = (kind == "chest"),
                outlined = false, occl = 0 }
    targets[name] = e
end

local function discover()
    statN.scans = statN.scans + 1
    lastDiscoverClock = os.clock()
    local items = FindAllOf(ITEM_CLASS)
    if items then for _, it in pairs(items) do addTarget(it, "item") end end
    if HIGHLIGHT_CARCASSES then
        local chars = FindAllOf(CARCASS_CLASS)
        if chars then for _, c in pairs(chars) do addTarget(c, "char") end end
    end
    if HIGHLIGHT_CHESTS then
        -- returns every door/lever/item too (one-time scan); addTarget's name gate keeps chests
        local objs = FindAllOf(CHEST_CLASS)
        if objs then for _, o in pairs(objs) do addTarget(o, "chest") end end
    end
end


local function compOf(e)
    local c = rget(e.actor, "m_InteractiveComponent")
    if not safeObj(c) then return nil end
    return c
end

local function ragdollActive(e)
    local rc = rget(e.actor, "m_RagdollComponent")
    if not safeObj(rc) then return nil end
    local v = rget(rc, "m_IsRagdollActive")
    if type(v) == "boolean" then return v end
    return nil
end

-- Slot count, defensively: GetArrayNum -> # -> ForEach, nil if all fail.
-- NOT G1R.arrays.count here: that's ForEach-only, and ForEach iterates ZERO times over a
-- struct-typed TArray whose element type UE4SS can't reflect. m_Slots is TArray<FItemVirtualData>,
-- so G1R.arrays.count reads every chest as empty and hides it. GetArrayNum() just reads the Num
-- field (a length query, no element deref = no AV risk), so it stays both correct AND safe here.
local function arrNum(a)
    if a == nil then return nil end
    local ok, n = pcall(function() return a:GetArrayNum() end)
    if ok and type(n) == "number" then return n end
    ok, n = pcall(function() return #a end)
    if ok and type(n) == "number" then return n end
    local cnt = 0
    ok = pcall(function() a:ForEach(function() cnt = cnt + 1 end) end)
    if ok then return cnt end
    return nil
end

local function dmSlots(dm, mapProp)
    local items = rget(rget(rget(dm, mapProp or "m_Inventory"), "m_Values"), "Items")
    if items == nil then return nil end
    local total, brk, allOk = 0, nil, true
    local ok = pcall(function()
        items:ForEach(function(_, elP)
            local el = elP
            local okv, v = pcall(function() return elP:get() end)
            if okv and v ~= nil then el = v end
            local ns = arrNum(rget(el, "m_Slots"))
            if ns == nil then allOk = false; return end
            total = total + ns
            if DBG then
                local ty = rget(el, "m_InventoryType")
                brk = (brk and (brk .. ",") or "") .. tostring(ty) .. ":" .. tostring(ns)
            end
        end)
    end)
    if not ok or not allOk then return nil, brk end   -- partial read -> unknown, fail open
    return total, brk
end


local function containerDM(e)
    if e.isChest then
        if e.dmGiveUp then return nil end
        local dmc = rget(e.actor, "m_DataModuleComponent")
        if not safeObj(dmc) then return nil end
        local arr = rget(dmc, "m_DataModules")
        if arr == nil then return nil end
        local found = nil
        local cachedIdx = e.dmIdx
        pcall(function()
            arr:ForEach(function(i, elP)
                if found ~= nil then return end
                if cachedIdx ~= nil and i ~= cachedIdx then return end
                local el = elP
                local okv, v = pcall(function() return elP:get() end)
                if okv and v ~= nil then el = v end
                if el ~= nil and rget(el, "m_Inventory") ~= nil then
                    found = el
                    e.dmIdx = i
                end
            end)
        end)
        if found == nil then
            if cachedIdx ~= nil then
                e.dmIdx = nil                      -- cached slot stale; full re-walk next pass
            else
                e.dmMiss = (e.dmMiss or 0) + 1     -- a full walk found no container
                if e.dmMiss >= 8 then e.dmGiveUp = true end
            end
        else
            e.dmMiss = 0
        end
        return found
    end
    -- Corpses deliberately do NOT walk a container here: looting never shrinks m_Slots, so a slot
    -- count can't detect a looted corpse. Corpse loot state comes from the gameSight aim-ratchet
    -- instead (see aimDarkCheck / lootedKeys).
    return nil
end

local function lootCount(e, mapProp)
    local dm = containerDM(e)
    if dm == nil then return nil end
    return dmSlots(dm, mapProp)
end

-- Count the inventory-TYPE bags (FContainerVirtualData entries) in a container map.
-- Items is TArray<FContainerVirtualData> - REFLECTABLE, so ForEach iterates it fine
-- (unlike the inner m_Slots TArray<FItemVirtualData>). nil on any read miss.
local function dmTypeCount(dm, mapProp)
    local items = rget(rget(rget(dm, mapProp or "m_Inventory"), "m_Values"), "Items")
    if items == nil then return nil end
    local n, ok = 0, nil
    ok = pcall(function() items:ForEach(function() n = n + 1 end) end)
    if ok then return n end
    return nil
end

-- "Opened" signal for a chest: opening initialises ALL the empty category bags, so its live
-- m_Inventory ends up with MORE type-entries than its m_DefaultInventory template (e.g. 10 vs 1);
-- a never-opened chest reads live == template. Slot count and m_NumUses don't move on loot, so this
-- type-count delta is the only live discriminator. Returns true=opened, false=untouched,
-- nil=unreadable (fail open = glow).
local function chestOpened(e)
    local dm = containerDM(e)
    if dm == nil then return nil end
    local liveN = dmTypeCount(dm, "m_Inventory")
    local tmplN = dmTypeCount(dm, "m_DefaultInventory")
    if liveN == nil or tmplN == nil then return nil end
    return liveN > tmplN
end

-- ---- gates ------------------------------------------------------------------
-- Is this item meant for the PLAYER (vs an NPC-only carry prop)? Static per-type flag,
-- cached on the entry. FAILS OPEN until a real boolean is read.
local function playerUsable(e)
    if e.usable ~= nil then return e.usable end
    local def = rget(e.actor, "m_InteractiveObjectDefinition")
    if not safeObj(def) then
        local c = compOf(e); if c then def = rget(c, "m_InteractItem") end
    end
    if not safeObj(def) then return true end
    local u = rget(def, "m_UsableByPlayer")
    if type(u) ~= "boolean" then return true end
    e.usable = u
    return u
end

local function autoLootSearchText(e)
    if e.autoLootSearchText ~= nil then return e.autoLootSearchText end
    local parts = { tostring(e.name or "") }
    local ok, cls = pcall(function() return e.actor:GetClass():GetFullName() end)
    if ok and cls then parts[#parts + 1] = tostring(cls) end

    local def = rget(e.actor, "m_InteractiveObjectDefinition")
    if not safeObj(def) then
        local c = compOf(e)
        if c then def = rget(c, "m_InteractItem") end
    end
    if safeObj(def) then parts[#parts + 1] = core.fullName(def) end

    local worldDef = rget(e.actor, "m_WorldItemDefinition")
    if worldDef ~= nil then parts[#parts + 1] = tostring(worldDef) end

    e.autoLootSearchText = string.lower(table.concat(parts, " "))
    return e.autoLootSearchText
end

local function autoLootExcluded(e)
    if not AUTO_LOOT_EXCLUDE_ENABLED then return false end
    local text = autoLootSearchText(e)
    for _, term in ipairs(AUTO_LOOT_EXCLUDE_TERMS) do
        local t = string.lower(tostring(term or ""))
        if t ~= "" and string.find(text, t, 1, true) ~= nil then
            e.autoLootExcludeReason = t
            return true
        end
    end
    return false
end

local function isCorpseTarget(e, playerAddr)
    if playerAddr ~= nil and e.addr == playerAddr then return false, "player" end
    if ragdollActive(e) ~= true then return false, "not-corpse" end
    return true
end

-- ---- positions: PROPERTY reads only (vec3/num aliased from G1R.core above) --
-- readVec stays local so it funnels through the counter-bumping rget.
local function readVec(o, prop) if o == nil then return nil end return vec3(rget(o, prop)) end
local function rootLoc(a)
    if a == nil then return nil end
    return readVec(rget(a, "RootComponent"), "RelativeLocation")
end

local function itemLoc(e)
    local x, y, z = rootLoc(e.actor)
    if x then return x, y, z end
    local ok, il = pcall(function() return e.actor:K2_GetActorLocation() end)
    if ok then return vec3(il) end

    thr.k2 = thr.k2 + 1
end

local function playerLoc()
    local pc = playerController()
    if not pc then return nil end
    local x, y, z = rootLoc(rget(pc, "Pawn"))
    if x then return x, y, z end
    if not safeObj(csCache) then
        csCache = rcall(pc, "BP_GetCharacterState") or rget(pc, "PlayerState")
    end
    if safeObj(csCache) then
        local vx, vy, vz = vec3(rcall(csCache, "GetCharacterLocation"))
        if vx then return vx, vy, vz end
    end
end
local function camView()
    local pc = playerController()
    if not pc then return nil end
    local cm = rget(pc, "PlayerCameraManager"); if cm == nil then return nil end
    local pov = rget(rget(cm, "CameraCachePrivate"), "POV"); if pov == nil then return nil end
    local x, y, z = vec3(rget(pov, "Location")); if x == nil then return nil end
    local rot = rget(pov, "Rotation")
    local pitch, yaw = num(rot, "Pitch"), num(rot, "Yaw")
    if pitch == nil or yaw == nil then return nil end
    pitch, yaw = pitch * math.pi / 180.0, yaw * math.pi / 180.0
    local cp = math.cos(pitch)
    return x, y, z, cp * math.cos(yaw), cp * math.sin(yaw), math.sin(pitch)
end

-- Reused LOS scratch tables. OutHit MUST be a fresh table per call (LineTraceSingle writes
-- weak-object members into it; reusing a populated one spams "[push_weakobjectproperty]").
local losStart  = { X = 0, Y = 0, Z = 0 }
local losEnd    = { X = 0, Y = 0, Z = 0 }
local losIgnore = {}
local losCol    = { R = 0, G = 0, B = 0, A = 0 }
local losIgnoreSelf = {}
local losSelfTraceWarned = false
local function hasLineOfSight(cvx, cvy, cvz, ax, ay, az, zLift, ignoreActor)
    local K = G1R.trace.ksl(); if not K then return true end
    local pawn = safeObj(pcCache) and rget(pcCache, "Pawn") or nil
    if not (safeObj(pawn)) then return true end
    local tx, ty, tz = ax, ay, az + (zLift or 0.0)
    local len2 = tx*tx + ty*ty + tz*tz
    local dist = math.sqrt(len2)
    local ignore, f = losIgnore, 1.0
    if ignoreActor then
        -- Self-ignoring trace: the target sits ON the ignored actor's body, so run the FULL
        -- ray into it; its own mesh can't block, therefore any hit is a real occluder. The
        -- END_GAP shortening must NOT apply here: it carves the last 60uu out of the ray,
        -- which is exactly where the wall is when a chest stands flush against it -- that
        -- hole is how chest outlines leaked through walls.
        if dist <= 1.0 then return true end
        losIgnoreSelf[1] = ignoreActor
        ignore = losIgnoreSelf
    else
        if dist <= (LOS_END_GAP + 1.0) then return true end
        f = (dist - LOS_END_GAP) / dist
    end
    losStart.X, losStart.Y, losStart.Z = cvx, cvy, cvz
    losEnd.X, losEnd.Y, losEnd.Z = cvx + tx * f, cvy + ty * f, cvz + tz * f
    local hit = {}
    local ok, wasHit = pcall(function()
        return K:LineTraceSingle(pawn, losStart, losEnd, LOS_TRACE_CHANNEL, false, ignore, 0,
                                 hit, true, losCol, losCol, 0.0)
    end)
    losIgnoreSelf[1] = nil                   -- don't pin a possibly-dead actor between passes
    if not ok then
        if ignoreActor and not losSelfTraceWarned then
            losSelfTraceWarned = true        -- if ActorsToIgnore marshaling ever throws, the flight recorder must say so
            flog("LOS self-ignore trace threw: " .. tostring(wasHit))
        end
        return true                          -- trace threw -> fail open
    end
    return not wasHit                        -- blocking hit -> occluded
end

local function hasLineOfSightForEntry(e, ctx, ax, ay, az)
    if e.isChest then
        local tried = false
        for _, zlift in ipairs(LOS_CHEST_ZLIFTS) do
            if ctx.budget <= 0 then
                return nil
            end
            tried = true
            ctx.budget = ctx.budget - 1
            if hasLineOfSight(ctx.cvx, ctx.cvy, ctx.cvz, ax, ay, az, zlift, e.actor) then
                return true
            end
        end
        return not tried
    end

    if ctx.budget <= 0 then
        return nil
    end
    ctx.budget = ctx.budget - 1
    local zlift = e.isChar and LOS_CHARACTER_ZLIFT or 0.0
    return hasLineOfSight(ctx.cvx, ctx.cvy, ctx.cvz, ax, ay, az, zlift)
end

-- ---- per-item decision ------------------------------------------------------
-- Returns: true = should be outlined by us, false = should NOT, nil = leave unchanged
-- (undecided this pass, e.g. no position yet or out of trace budget). ctx carries the
-- shared per-pass camera/player data and the remaining trace budget.
local function decide(e, ctx)
    if not safeObj(e.actor) then
        return false
    end
    -- R tags WHY we returned (only when DBG) so the diagnostic log can show the exact gate.
    local function R(v, why) if DBG then e._reason = why end; return v end
    if DBG then e._loot, e._lootBrk = nil, nil end   -- fresh each pass (filled at GATE 3)

    -- GATE 1: position (reuse last-known on a transient read miss).
    local ix, iy, iz = itemLoc(e)
    if ix then e.lx, e.ly, e.lz = ix, iy, iz
    elseif e.lx then ix, iy, iz = e.lx, e.ly, e.lz
    else return R(nil, "no-pos") end          -- no position at all -> can't decide

    -- GATE 2: distance band, with hysteresis keyed on current state. Runs BEFORE per-kind
    -- eligibility so the pricier work (an item's definition read, a chest's container
    -- walk) only happens for targets actually in band.
    if ctx.haveLoc then
        local dx, dy, dz = ix - ctx.px, iy - ctx.py, iz - ctx.pz
        local d2 = dx*dx + dy*dy + dz*dz
        e.d2 = d2
        if e.outlined then
            if d2 < NEAR_OFF2 then return R(false, "near-handoff") end
            if d2 > MAX_OFF2 then return R(false, "too-far") end
        else
            if d2 < NEAR_ON2 then return R(false, "too-near") end
            if d2 > MAX_ON2 then return R(false, "too-far") end
        end
    else
        e.d2 = nil                            -- no player pos -> skip distance gate (fail open)
    end

    -- GATE 3: kind-specific eligibility. Corpses darken via the gameSight aim-ratchet
    -- (lootedKeys, set in aimDarkCheck) - NOT a slot count, which can't detect loot.
    -- Chests still gate on a slot count, but only to hide SPAWN-empty ones (looting a
    -- chest doesn't shrink m_Slots either - that's a known gap, same mechanism as corpses
    -- could later fix it).
    if e.isChar then
        if lootedKeys[e.name] then return R(false, "looted") end      -- session: aim-ratchet saw the game refuse it
        local lootable, why = isCorpseTarget(e, ctx.playerAddr)
        if not lootable then return R(false, why or "not-corpse") end
    elseif e.isChest then
        -- Opened -> dark: an opened chest's live m_Inventory holds more type-bags than its
        -- template (chestOpened). The only live looted/visited signal; slot count and
        -- m_NumUses don't move on loot. nil fails open (glow).
        local opened = (CHEST_DIM_OPENED and chestOpened(e)) or false
        if DBG then e._opened = opened end
        if opened == true then return R(false, "opened") end
        -- Read spawn-empty -> dark. No playerUsable gate for chests: its semantics on
        -- container objects are unverified and a false read would hide every chest; the
        -- discovery name filter already keeps non-chests out.
        local lc, brk = lootCount(e)
        if DBG then e._loot, e._lootBrk = lc, brk end
        if lc == 0 then return R(false, "empty") end                 -- nil fails open
    elseif REQUIRE_PLAYER_USABLE and not playerUsable(e) then
        return R(false, "not-usable")
    end

    -- camera->item vector, shared by view-cone and LOS.
    local ax, ay, az, len2
    if ctx.camOK then
        ax, ay, az = ix - ctx.cvx, iy - ctx.cvy, iz - ctx.cvz
        len2 = ax*ax + ay*ay + az*az
    end

    -- GATE 4: view cone - ADD-ONLY pre-filter. Blocks adding off-screen items (and skips
    -- their trace); never removes one already outlined, so turning the camera can't blink it.
    if (not e.outlined) and REQUIRE_IN_VIEW and ctx.camOK and ax ~= nil then
        local dot = ax*ctx.cfx + ay*ctx.cfy + az*ctx.cfz
        if not (dot > 0 and dot*dot >= ctx.cosT2 * len2) then return R(nil, "out-of-view") end
    end

    -- GATE 5: line of sight - DEBOUNCED. Add the instant visible; drop only after
    -- LOS_DEBOUNCE_PASSES of continuous occlusion. Trace is budget-capped per pass.
    local needsLOS = REQUIRE_LINE_OF_SIGHT or (e.isChest and CHEST_REQUIRE_LINE_OF_SIGHT)
    if needsLOS and ctx.camOK and ax ~= nil then
        local vis = hasLineOfSightForEntry(e, ctx, ax, ay, az)
        if vis == nil then
            return R(e.outlined and true or nil, "no-budget")   -- don't guess on no trace left
        end
        if vis then
            e.occl = 0
            return R(true, "visible")
        else
            if e.outlined then
                e.occl = (e.occl or 0) + 1
                if e.occl >= LOS_DEBOUNCE_PASSES then return R(false, "los-occluded") end
                return R(true, "los-hold")   -- hold through the debounce window
            end
            return R(nil, "los-noadd")       -- occluded & not outlined -> just don't add
        end
    end

    return R(true, "in-band")
end

local function autoLootCloseAndInView(e, ctx)
    if not (AUTO_LOOT_ENABLED and ctx.haveLoc and safeObj(e.actor)) then return false end
    if e.isChar or e.isChest then return false end
    if e.autoLootDone then return false end
    if (e.autoLootAttempts or 0) >= AUTO_LOOT_RETRY_LIMIT then return false end

    local ix, iy, iz = e.lx, e.ly, e.lz
    if ix == nil then
        ix, iy, iz = itemLoc(e)
        if ix then e.lx, e.ly, e.lz = ix, iy, iz end
    end
    if ix == nil then return false end

    local d2 = e.d2
    if d2 == nil then
        local dx, dy, dz = ix - ctx.px, iy - ctx.py, iz - ctx.pz
        d2 = dx*dx + dy*dy + dz*dz
        e.d2 = d2
    end
    if d2 > AUTO_LOOT_RADIUS2 then return false end

    if AUTO_LOOT_REQUIRE_IN_VIEW then
        if not ctx.camOK then return false end
        local ax, ay, az = ix - ctx.cvx, iy - ctx.cvy, iz - ctx.cvz
        local len2 = ax*ax + ay*ay + az*az
        local dot = ax*ctx.cfx + ay*ctx.cfy + az*ctx.cfz
        local c = math.cos(AUTO_LOOT_VIEW_HALF_ANGLE_DEG * math.pi / 180.0)
        if not (dot > 0 and dot*dot >= (c * c) * len2) then return false end
    end

    if autoLootExcluded(e) then
        if DBG then e._dbg = "auto-exclude:" .. tostring(e.autoLootExcludeReason or "?") end
        return false
    end
    if not autoLootOwnershipAllowed(e) then
        if DBG then e._dbg = "auto-owned:" .. tostring(e.autoLootOwnershipReason or "?") end
        return false
    end
    if not playerUsable(e) then return false end

    local comp = compOf(e)
    if comp then
        if rget(comp, "m_ForceDisableInteraction") == true then return false end
        if rget(comp, "m_CanBeUsed") == false then return false end
    end

    return true
end

local function tryAutoLoot(e, ctx, now)
    if not autoLootCloseAndInView(e, ctx) then return false end
    if (now - (e.autoLootLast or -1e9)) < (AUTO_LOOT_COOLDOWN_MS / 1000.0) then return false end

    local dm = playerContainerDM()
    if not safeObj(dm) then return false end

    e.autoLootLast = now
    e.autoLootAttempts = (e.autoLootAttempts or 0) + 1

    local ok = pcall(function()
        dm:Server_PickWorldItem(e.actor, true, nil, false, 0.0, true)
    end)
    if ok then
        e.autoLootDone = true
        if DBG then e._dbg = tostring(e._dbg or "") .. " auto-loot" end
        return true
    end

    return false
end

-- ---- apply a decision (edge-triggered; the ONLY writers to the subsystem) ---
local function applyDecision(s, e, want, now)
    if DBG then e._dbg = nil end                 -- fresh each pass so the log isn't stale
    if want == true then
        if not e.outlined then
            local c = compOf(e)
            if not c then if DBG then e._dbg = "NO-COMP" end; return end
            local called, ret = safeAddOutline(s, c)
            if DBG then e._dbg = "add ok=" .. tostring(called) .. " ret=" .. tostring(ret) end
            if called and ret ~= false then
                e.outlined = true
                e.occl = 0
                e.lastAssert = now
            end
        elseif e.d2 == nil or e.d2 >= NEAR_ON2 then
            -- already ours: re-assert only occasionally (self-heal a sensor hand-off), and
            -- never in the near hysteresis shell where the game might own the entry. AddOutline
            -- is idempotent for the subsystem's own per-tick re-feed, so this never re-fades.
            if (now - (e.lastAssert or -1e9)) >= (RECLAIM_MS / 1000.0) then
                local c = compOf(e)
                if c and safeAddOutline(s, c) then
                    e.lastAssert = now
                end
            end
        end
    elseif want == false then
        if e.outlined then
            if USE_QUEUE_REMOVE then
                local c = compOf(e)              -- live comp (actor valid in this pass)
                if c then
                    safeRemoveOutline(s, c)
                else
                    if DBG then e._dbg = "remove-miss" end
                    return
                end
            end
            e.outlined = false; e.occl = 0
            if DBG then e._dbg = USE_QUEUE_REMOVE and "removed" or "released" end
        end
    end
    -- want == nil: leave as-is
end

-- ---- carcass diagnostic (CARCASS_DEBUG only; writes a log file I can read) -
-- Every ~0.5s appends a block: header (player pos + char/dead/item/chest counts), the nearest
-- ITEM as a known-working control, EVERY dead/defeated BODY at ANY distance (full name =
-- class, position, gate inputs, decide() reason, AddOutline return), and the nearest few
-- living characters for context.
local lastCarcassLog = -1e9
local carcassLogInit = false
local function shortName(n)
    n = tostring(n or "?"):gsub("^.*[%.:]", "")   -- drop everything up to the last . or :
    if #n > 40 then n = n:sub(1, 40) end
    return n
end
local function logCarcasses(ctx, now)
    if (now - lastCarcassLog) < 0.5 then return end
    lastCarcassLog = now
    if not carcassLogInit then
        -- APPEND, don't truncate: a UE4SS hot-reload restarts this script mid-session and a
        -- truncate would destroy the evidence just gathered (it ate the 22:38 session's loot
        -- data). Only trim when the file grows past the cap.
        local sz; local f0 = io.open(CARCASS_LOG_FILE, "r")
        if f0 then sz = f0:seek("end"); f0:close() end
        if sz and sz > 2 * 1024 * 1024 then
            local f = io.open(CARCASS_LOG_FILE, "w"); if f then f:close() end
        end
        carcassLogInit = true
        flog("")
        flog(string.format("=== FNP v3.10.2 carcass debug (script start) | near=%.0f/%.0f max=%.0f/%.0f | view=%s los=%s chestLOS=%s aimDark=%s/%.0fuu/%dp ===",
            NEAR_HANDOFF_ON, NEAR_HANDOFF_OFF, MAX_RADIUS_ON, MAX_RADIUS_OFF,
            tostring(REQUIRE_IN_VIEW), tostring(REQUIRE_LINE_OF_SIGHT),
            tostring(CHEST_REQUIRE_LINE_OF_SIGHT),
            tostring(CARCASS_AIM_DARK_ENABLED), AIM_DARK_RANGE, AIM_DARK_PASSES))
    end

    local nChar, nDead, nItem, nItemOut, nChest, nChestOut = 0, 0, 0, 0, 0, 0
    local chars, chests, nearItem = {}, {}, nil
    for _, e in pairs(targets) do
        if safeObj(e.actor) then
            local ix, iy, iz = itemLoc(e); local dist
            if ix and ctx.haveLoc then
                local dx, dy, dz = ix - ctx.px, iy - ctx.py, iz - ctx.pz
                dist = math.sqrt(dx*dx + dy*dy + dz*dz)
            end
            if e.isChar then
                nChar = nChar + 1
                local rag = ragdollActive(e)                     -- PROPERTY only: true / false / nil
                if rag == true then nDead = nDead + 1 end
                chars[#chars + 1] = { d = dist or 1e9, e = e, rag = rag }
            elseif e.isChest then
                nChest = nChest + 1
                if e.outlined then nChestOut = nChestOut + 1 end
                chests[#chests + 1] = { d = dist or 1e9, e = e }
            else
                nItem = nItem + 1
                if e.outlined then nItemOut = nItemOut + 1 end
                if dist and (not nearItem or dist < nearItem.d) then nearItem = { d = dist, e = e } end
            end
        end
    end
    table.sort(chars, function(a, b) return a.d < b.d end)
    table.sort(chests, function(a, b) return a.d < b.d end)

    local nSensor = 0; for _ in pairs(sensorSet) do nSensor = nSensor + 1 end
    local nLooted = 0; for _ in pairs(lootedKeys) do nLooted = nLooted + 1 end
    flog(string.format("[t=%6.1f] player=%s cam=%s  chars=%d (rag=%d)  items=%d (out=%d)  chests=%d (out=%d)  gameSight=%d/%s  lootedKeys=%d",
        now, ctx.haveLoc and string.format("(%.0f,%.0f,%.0f)", ctx.px, ctx.py, ctx.pz) or "NONE",
        ctx.camOK and "ok" or "NONE", nChar, nDead, nItem, nItemOut, nChest, nChestOut,
        nSensor, sensorOk and "ok" or "FAIL", nLooted))
    if nearItem then
        local e = nearItem.e
        flog(string.format("   ITEM* %-40s d=%6.1fm reason=%-12s out=%-5s dbg=%s",
            shortName(e.name), nearItem.d / 100.0, tostring(e._reason), tostring(e.outlined), tostring(e._dbg)))
    end
    -- nearest characters in ANY state, with gate signals + the full name (= class).
    if #chars == 0 then flog("   (no characters tracked)") end
    for i = 1, math.min(#chars, CARCASS_DEBUG_MAX) do
        local c = chars[i]; local e = c.e; local comp = compOf(e)
        -- gameSight signals for the looted-corpse ratchet: sensor= is the game still
        -- outlining this corpse's comp (=lootable); aim= the consecutive refused-passes
        -- streak; looted= the session verdict. These are what to watch when tuning.
        local inSensor, biu = "?", "?"
        if comp then
            local okA, ca = pcall(function() return comp:GetAddress() end)
            if okA and ca then inSensor = tostring(sensorSet[ca] == true) end
            biu = CARCASS_MARK_WHILE_BEING_USED and tostring(rget(comp, "m_IsBeingUsed")) or "off"
        end
        flog(string.format("   char %s  d=%.1fm rag=%s looted=%s aim=%s rng=%.1fm sensor=%s b=%s reason=%s out=%s",
            e.name, c.d / 100.0,
            tostring(c.rag), tostring(lootedKeys[e.name] == true), tostring(e.aimMiss or 0),
            (e.aimRange or AIM_DARK_RANGE) / 100.0,
            inSensor, biu, tostring(e._reason), tostring(e.outlined)))
    end

    -- nearest chests with gate signals: pins WHICH gate drops a loot-bearing chest
    -- that won't highlight. loot=<live m_Inventory slots> ([] breakdown when DBG);
    -- reason= the decide() gate (out-of-view / los-occluded / too-far / too-near /
    -- empty / visible / los-hold / no-budget / in-band ...). For a chest you are
    -- looking at, that reason IS the culprit.
    if #chests == 0 then flog("   (no chests tracked)") end
    for i = 1, math.min(#chests, CARCASS_DEBUG_MAX) do
        local c = chests[i]; local e = c.e
        flog(string.format("   chest %s  d=%.1fm opened=%s loot=%s[%s] reason=%s out=%s",
            shortName(e.name), c.d / 100.0,
            tostring(e._opened), tostring(e._loot), tostring(e._lootBrk),
            tostring(e._reason), tostring(e.outlined)))
    end
end

-- ---- gameSight: the game's own sensor outline set (HOOK-FREE) ---------------
-- Rebuild sensorSet each pass from UOutlineSubsystem.RegisteredOutlines - a
-- TMap<UInteractiveComponent*, FOutlineInteractor> - keeping only entries the game's
-- sensor owns (KeepTrackFromSensor==true). That set already bakes in the game's full
-- dead/looted/lootable logic. Mod-added far outlines carry KeepTrackFromSensor==false,
-- so they're excluded. Property-only, forEachMap (ForEach), fully pcall'd; never throws to
-- the caller. No native hook: this just reads the map the game's sensor maintains.
local function readSensorSet(s)
    local set, n, ok = {}, 0, false
    local map = rget(s, "RegisteredOutlines")
    if map ~= nil then
        local cnt = G1R.arrays.forEachMap(map, function(comp, interactor)
            if rget(interactor, "KeepTrackFromSensor") == true and safeObj(comp) then
                local okA, a = pcall(function() return comp:GetAddress() end)
                if okA and a then set[a] = true; n = n + 1 end
            end
        end)
        ok = (cnt ~= nil)
    end
    sensorSet, sensorOk = set, ok
    if not ok then thr.sight = thr.sight + 1 end
    return n
end

-- Per-corpse ratchet range (squared), cached: this body's OWN loot-interact distance so a
-- human (looted from farther) gets a bigger range than a bloodfly automatically, clamped to
-- [AIM_DARK_RANGE, AIM_DARK_RANGE_MAX]. m_PlayerInteractDistance(Far) live on the interactive
-- object definition. Cached only on a real read so a transient miss doesn't pin the floor.
local function aimDarkRange2(e)
    if e.aimRange2 then return e.aimRange2 end
    local r = AIM_DARK_RANGE
    local def = rget(e.actor, "m_InteractiveObjectDefinition")
    if not safeObj(def) then local c = compOf(e); if c then def = rget(c, "m_InteractItem") end end
    if safeObj(def) then
        local d = math.max(num(def, "m_PlayerInteractDistance") or 0, num(def, "m_PlayerInteractDistanceFar") or 0)
        if d > 0 then
            if d > r then r = d end
            if r > AIM_DARK_RANGE_MAX then r = AIM_DARK_RANGE_MAX end
            e.aimRange, e.aimRange2 = r, r * r            -- cache the real read
            return e.aimRange2
        end
    end
    if r > AIM_DARK_RANGE_MAX then r = AIM_DARK_RANGE_MAX end
    e.aimRange = r
    return r * r                                          -- not cached: retry the def read next pass
end

-- AIM-DARK ratchet: the player is point-blank, aiming at a ragdoll corpse, and the game's
-- own sensor KEEPS REFUSING to outline it (gameSight) -> it has no loot left. Mark it for
-- the session (lootedKeys); decide()'s "looted" gate un-glows it next pass at any range.
-- Every disqualifier RESETS the streak (must be deliberate + sustained); a failed sensor
-- read this pass just HOLDS the streak (no evidence either way). Reads e.d2/e.lx/e.ly/e.lz
-- which decide() set earlier this pass. compOf gives the exact comp the sensor keys on.
local function aimDarkCheck(e, ctx, now)
    if not (CARCASS_AIM_DARK_ENABLED and e.isChar) then return end
    if lootedKeys[e.name] then
        -- SELF-CORRECT: a marked corpse the game is NOW outlining (sensor=true) is actually
        -- lootable - a false mark from the extended range, or a restock. Un-mark it. A truly
        -- looted corpse never re-enters the sensor set, so it stays dark. This is what makes
        -- the >2m AIM_DARK_RANGE safe: any fresh corpse it wrongly marks re-lights up close.
        if sensorOk then
            local c = compOf(e)
            if c then
                local okA, ca = pcall(function() return c:GetAddress() end)
                if okA and ca and sensorSet[ca] then
                    lootedKeys[e.name] = nil; e.aimMiss = 0
                    rewriteLootedFile()
                    if DBG then flog(string.format("[t=%6.1f] AIM-UNDARK name=%s (game outlines it again)", now, e.name)) end
                end
            end
        end
        return
    end
    -- BEING-USED: optional instant mark while the loot UI is open. Kept off by default:
    -- the read runs during corpse interaction teardown and is not needed for correctness
    -- because the aim-ratchet below still marks refused, emptied corpses safely.
    if CARCASS_MARK_WHILE_BEING_USED and ragdollActive(e) == true then
        local uc = compOf(e)
        if uc and rget(uc, "m_IsBeingUsed") == true then
            lootedKeys[e.name] = true; persistLooted(e.name); e.aimMiss = 0
            if DBG then flog(string.format("[t=%6.1f] BEING-USED looted name=%s @ %.1fm",
                now, e.name, e.d2 and math.sqrt(e.d2) / 100.0 or -1)) end
            return
        end
    end
    if not (ctx.camOK and e.d2 and e.d2 <= aimDarkRange2(e)) then e.aimMiss = 0; return end
    if ragdollActive(e) ~= true then e.aimMiss = 0; return end       -- rag corpses only (no false marks)
    local ax, ay, az = (e.lx or 0) - ctx.cvx, (e.ly or 0) - ctx.cvy, (e.lz or 0) - ctx.cvz
    local len2 = ax*ax + ay*ay + az*az
    local dot  = ax*ctx.cfx + ay*ctx.cfy + az*ctx.cfz
    if not (dot > 0 and dot*dot >= AIM_DARK_COS * AIM_DARK_COS * len2) then e.aimMiss = 0; return end
    if not sensorOk then return end                                  -- read failed this pass: hold
    local c = compOf(e); if not c then return end
    local okA, ca = pcall(function() return c:GetAddress() end)
    if not okA or ca == nil then return end
    if sensorSet[ca] then e.aimMiss = 0; return end                  -- game outlines it: still lootable
    e.aimMiss = (e.aimMiss or 0) + 1
    if e.aimMiss >= AIM_DARK_PASSES then
        lootedKeys[e.name] = true
        persistLooted(e.name)                 -- survive a hot-reload
        if DBG then flog(string.format("[t=%6.1f] AIM-DARK looted name=%s (game refused %d passes @ %.1fm, range %.1fm)",
            now, e.name, e.aimMiss, math.sqrt(e.d2) / 100.0, (e.aimRange or AIM_DARK_RANGE) / 100.0)) end
    end
end

-- ---- ownership probe (diagnostic; OWNERSHIP_PROBE only) --------------------
-- Logs the raw value GetOwnershipRelationOfItemInWorld returns for nearby world items, once per
-- item, so we can see whether the game hands back a number (and whether that's an enum index or a
-- bitfield) or an object. This is the read auto-loot's ownership gate uses. Off in normal play.
local OWNERSHIP_PROBE_RADIUS2 = 1000.0 * 1000.0   -- 10m
local function ownershipProbe(e)
    if e.isChar or e.isChest or e._ownProbed then return end
    if e.d2 == nil or e.d2 > OWNERSHIP_PROBE_RADIUS2 then return end
    local cs = playerState()
    local osub = ownershipSubsystem()
    if not (safeObj(cs) and safeObj(osub) and safeObj(e.actor)) then return end
    e._ownProbed = true
    local ok, rel = pcall(function() return osub:GetOwnershipRelationOfItemInWorld(cs, e.actor) end)
    if not ok then
        flog(string.format("[own-probe] item=%s CALL THREW: %s", tostring(e.name), tostring(rel)))
        return
    end
    flog(string.format("[own-probe] type=%s tostring=%s tonumber=%s s2=%s item=%s",
        type(rel), tostring(rel), tostring(tonumber(rel)), tostring(core.s2(rel)), tostring(e.name)))
end

-- ---- the pass (throttled; on the game thread) ------------------------------
local function pass()
    if not Enabled then return end
    checkWorldReload()                 -- drop stale refs right after a save-load (FindAllOf-free)
    local s = subsys(); if not s then return end
    applyConfig()
    pcall(function() s:SetIsSystemEnabled(true) end)   -- the mod needs the system on

    local now = os.clock()
    if not discovered then
        discover()
        discovered = true
    end

    local ctx = { budget = TRACE_BUDGET }

    -- Flight recorder (ALWAYS-ON, not CARCASS_DEBUG-gated; written from the game-thread
    -- pass, never from an async callback). The RATES line attributes any future abort: a hammering
    -- counter is the 0xffffffffffffffff smoking gun, all-quiet counters exonerate FNP.
    if (now - lastRates) >= 30.0 then
        local tot = statN.scans + thr.rget + thr.rcall + thr.k2 + thr.add + thr.rem + thr.sight
        if tot > 0 then
            flog(string.format(
                "[t=%6.1f] RATES discovery[scans=%d] throws[rget=%d rcall=%d k2=%d add=%d rem=%d sight=%d]",
                now, statN.scans,
                thr.rget, thr.rcall, thr.k2, thr.add, thr.rem, thr.sight))
            statN.scans = 0
            thr.rget, thr.rcall, thr.k2, thr.add, thr.rem, thr.sight = 0, 0, 0, 0, 0, 0
        end
        lastRates = now
    end

    -- player position (distance gate)
    local px, py, pz = playerLoc()
    if px then ctx.px, ctx.py, ctx.pz, ctx.haveLoc = px, py, pz, true end

    -- camera POV (view-cone + LOS); read once. Fail open if unreadable.
    if REQUIRE_IN_VIEW
        or REQUIRE_LINE_OF_SIGHT
        or (HIGHLIGHT_CHESTS and CHEST_REQUIRE_LINE_OF_SIGHT)
        or (HIGHLIGHT_CARCASSES and CARCASS_AIM_DARK_ENABLED)   -- aim-ratchet needs the camera forward
        or (AUTO_LOOT_ENABLED and AUTO_LOOT_REQUIRE_IN_VIEW)
    then
        local cvx, cvy, cvz, cfx, cfy, cfz = camView()
        if cvx then
            ctx.cvx, ctx.cvy, ctx.cvz = cvx, cvy, cvz
            ctx.cfx, ctx.cfy, ctx.cfz = cfx, cfy, cfz
            local c = math.cos(VIEW_HALF_ANGLE_DEG * math.pi / 180.0); ctx.cosT2 = c * c
            ctx.camOK = true
        end
    end

    -- carcass gate needs the player's pawn address (never outline the hero)
    if HIGHLIGHT_CARCASSES then
        local pawn = safeObj(pcCache) and rget(pcCache, "Pawn") or nil
        if safeObj(pawn) then
            local ok, a = pcall(function() return pawn:GetAddress() end); if ok then ctx.playerAddr = a end
        end
    end

    -- gameSight: the game's own sensor outline set, for the looted-corpse aim-ratchet.
    if HIGHLIGHT_CARCASSES and CARCASS_AIM_DARK_ENABLED then readSensorSet(s) end

    local nOut = 0
    local nAuto = 0
    local deadTargets = {}

    for _, e in pairs(targets) do
        if safeObj(e.actor) then
            local want = decide(e, ctx)

            applyDecision(s, e, want, now)

            aimDarkCheck(e, ctx, now)   -- self-gates on enabled/isChar; reads e.d2/e.lx set by decide()

            if OWNERSHIP_PROBE then pcall(ownershipProbe, e) end

            if AUTO_LOOT_ENABLED and nAuto < AUTO_LOOT_MAX_PER_PASS and tryAutoLoot(e, ctx, now) then
                nAuto = nAuto + 1
            end

            if e.outlined then
                nOut = nOut + 1
            end
        else
            deadTargets[#deadTargets + 1] = e
        end
    end

    for _, e in ipairs(deadTargets) do
        dropTarget(e)
    end

    if CARCASS_DEBUG then logCarcasses(ctx, now) end

    if DEBUG_LOG then
        print(string.format("[FNP] pass: tracked=%d outlined=%d autoloot=%d traces=%d\n",
            (function() local n=0; for _ in pairs(targets) do n=n+1 end; return n end)(),
            nOut, nAuto, TRACE_BUDGET - ctx.budget))
    end
end

-- ---- per-item teardown of OUR outlines (F6 off / not a global ClearOutline) -
local function removeAllOurs()
    local s = subsys()
    if safeObj(s) and not USE_QUEUE_REMOVE then
        pcall(function() s:ClearOutline() end)         -- stable path used by the older build
    end
    for _, e in pairs(targets) do
        if e.outlined then
            if USE_QUEUE_REMOVE and safeObj(s) and safeObj(e.actor) then
                safeRemoveOutline(s, compOf(e))
            end
            e.outlined = false; e.occl = 0
        end
    end
end

-- Min seconds between FORCED rediscovers. discover() walks the whole UObject array (up to 3
-- FindAllOf): cheap once, but re-running it on every key press (rapid toggling especially) is
-- the frame hitch you feel as a stutter. World items still stream in live via NotifyOnNewObject;
-- corpses/chests are caught by the press rediscover, just rate-limited so mashing can't stack it.
local REDISCOVER_MIN_S = 2.0

local function setHighlightEnabled(nextEnabled, forceDiscover, quiet)
    if Enabled == nextEnabled then return end
    Enabled = nextEnabled
    if Enabled then
        -- anti-stutter: only pay for a rediscover if enough time has passed since the last one
        if forceDiscover and (os.clock() - lastDiscoverClock) >= REDISCOVER_MIN_S then
            discovered = false
        end
        pcall(pass)
    else
        pcall(removeAllOurs)
        pcall(restoreConfig)
    end
    if not quiet then
        print(string.format("[FocusNearbyPickups] %s\n", Enabled and "ENABLED" or "DISABLED"))
    end
end

-- peek mode: auto-disable once the per-press reveal window has elapsed. Runs each loop tick.
local function updatePeek()
    if Enabled and os.clock() >= peekUntil then
        setHighlightEnabled(false, false, true)
    end
end

-- ---------------------------------------------------------------- bootstrap
print(string.format("[FocusNearbyPickups] loaded (v3.10.2, keybind=%s). Press F6 to reveal. Enable the in-game 'Highlight Items' option.\n",
    KEYBIND_PEEK and "peek" or "toggle"))

-- Flight-recorder session boundary: one always-on line per launch so marker t= values
-- (os.clock, resets each process) read unambiguously across sessions; trim the file at
-- the 2MB cap here so the always-on markers can never grow it unbounded.
do
    local sz; local f0 = io.open(CARCASS_LOG_FILE, "r")
    if f0 then sz = f0:seek("end"); f0:close() end
    if sz and sz > 2 * 1024 * 1024 then
        local f = io.open(CARCASS_LOG_FILE, "w"); if f then f:close() end
    end
    flog("=== FNP v3.10.2 session start " .. tostring(os.date()) .. " keybind=" ..
        (KEYBIND_PEEK and "peek" or "toggle") .. " ===")
    -- Restore the looted set from disk so a hot-reload doesn't re-glow looted corpses.
    local nL = loadLootedKeys()
    flog(string.format("[reload] loaded %d looted name(s) from fnp_looted.txt", nL))
end


ExecuteInGameThread(function()
    for _, e in pairs(targets) do
        e.outlined = false
        e.occl = 0
    end
end)

-- Keep the old stable pickup stream callback, but do not register broad character/chest
-- callbacks. Those can fire heavily on FAsyncLoadingThread; corpses/chests are discovered
-- by the one-shot game-thread scan and refreshed on level reload or F6 re-enable.
pcall(function()
    NotifyOnNewObject(ITEM_CLASS_PATH, function(obj)
        ExecuteInGameThread(function() pcall(addTarget, obj, "item") end)
    end)
end)

LoopAsync(PASS_MS, function()
    ExecuteInGameThread(function()
        if KEYBIND_PEEK then pcall(updatePeek) end
        if Enabled then pcall(pass) end
    end)
    return false
end)

-- The F6 bind drives both modes. peek: (re)arm the timed window. toggle: flip on/off.
RegisterKeyBind(HIGHLIGHT_KEY, function()
    ExecuteInGameThread(function()
        if KEYBIND_PEEK then
            peekUntil = os.clock() + PEEK_SECONDS
            setHighlightEnabled(true, true, true)          -- on, quietly; rediscover is throttled
        else
            setHighlightEnabled(not Enabled, true, false)  -- toggle on/off; announce the new state
        end
    end)
end)
