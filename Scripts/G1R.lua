-- ============================================================================
--  G1R.lua  -  self-contained shared-library shim for FocusNearbyPickups
-- ----------------------------------------------------------------------------
--  Why this file exists:
--  FNP 3.7.0+ migrated its reflection primitives onto an external shared library
--  loaded via require("G1R"), expected at ue4ss/Mods/shared/G1R. When that shared
--  module isn't installed, main.lua dies at line 12 with "module 'G1R' not found".
--
--  This drop-in lives in the mod's own Scripts/ folder (the FIRST entry on UE4SS's
--  require search path), so require("G1R") resolves here and the mod becomes fully
--  self-contained - no external dependency, nothing to install separately.
--
--  The implementations are the SAME known-good primitives FNP 3.5 used inline
--  (the 3.10.x headers state rset/safeObj/vec3/num "match G1R.core exactly").
--  Everything is pcall-guarded so a bad reflected access never throws to the mod.
--
--  API surface consumed by main.lua (verified against 3.10.1 / 3.10.2):
--    G1R.core.tryGet(o,n)        -> ok, value      (throw-exposing property read)
--    G1R.core.rcall(o,n)         -> ok, value      (method call o:n())
--    G1R.core.rset(o,n,v)                          (property write)
--    G1R.core.safeObj(o)         -> bool           (IsValid + non-null address)
--    G1R.core.vec3(v)            -> x,y,z          (X/Y/Z property reads)
--    G1R.core.num(v,field)       -> number|nil
--    G1R.core.s2(v)              -> string|nil     (safe stringify)
--    G1R.core.fullName(o)        -> string|nil
--    G1R.player.bits()           -> PlayerController possessing a pawn
--    G1R.trace.ksl()             -> KismetSystemLibrary CDO handle
--    G1R.arrays.forEachMap(m,fn) -> count|nil      (TMap iterate; fn(key,value))
--    G1R.arrays.count(a)         -> count|nil      (ForEach-only array length)
-- ============================================================================

local G1R = {}

-- ---- core: reflection primitives -------------------------------------------
local core = {}

-- Throw-exposing property read. Returns (true, value) on success so the caller's
-- thin wrapper can bump its own throw counter on the false path.
function core.tryGet(o, n)
    return pcall(function() return o[n] end)
end

-- Method call: o:n(). Returns (ok, value).
function core.rcall(o, n)
    return pcall(function() return o[n](o) end)
end

-- Property write, fully guarded.
function core.rset(o, n, v)
    pcall(function() o[n] = v end)
end

-- Strongest liveness probe available: IsValid AND a non-null address, all pcall'd.
local function safeObj(obj)
    if obj == nil then return false end
    local ok, addr = pcall(function()
        if not obj:IsValid() then return nil end
        return obj:GetAddress()
    end)
    return ok and addr ~= nil and addr ~= 0
end
core.safeObj = safeObj

-- Vector reader: returns x, y, z from X/Y/Z properties (multi-value, matches 3.5).
function core.vec3(v)
    if v == nil then return nil end
    local okx, x = pcall(function() return v.X end)
    if okx and type(x) == "number" then
        local _, y = pcall(function() return v.Y end)
        local _, z = pcall(function() return v.Z end)
        return x, tonumber(y) or 0, tonumber(z) or 0
    end
end

-- Numeric property read.
function core.num(v, field)
    if v == nil then return nil end
    local ok, n = pcall(function() return v[field] end)
    if ok and type(n) == "number" then return n end
end

-- Safe stringify for FName / FText / FString / enum / object values. Returns nil
-- on total failure so callers can fall back to tostring().
function core.s2(v)
    if v == nil then return nil end
    local t = type(v)
    if t == "string" then return v end
    if t == "number" or t == "boolean" then return tostring(v) end
    local ok, s = pcall(function() return v:ToString() end)   -- FName/FText/FString
    if ok and type(s) == "string" then return s end
    local ok2, s2 = pcall(tostring, v)
    if ok2 and type(s2) == "string" then return s2 end
    return nil
end

-- Object full name, e.g. "Class /Game/Path.Object". nil on failure.
function core.fullName(o)
    if o == nil then return nil end
    local ok, s = pcall(function() return o:GetFullName() end)
    if ok and type(s) == "string" then return s end
end

G1R.core = core

-- ---- player ----------------------------------------------------------------
local player = {}

-- Sweep every PlayerController and return the one that actually POSSESSES a pawn,
-- rather than trusting a possibly-stale FindFirstOf. Falls back to FindFirstOf.
-- nil during menus / loading.
function player.bits()
    local best = nil
    local ok, list = pcall(FindAllOf, "PlayerController")
    if ok and list then
        for _, pc in pairs(list) do
            if safeObj(pc) then
                local okp, pawn = pcall(function() return pc.Pawn end)
                if okp and safeObj(pawn) then best = pc end
            end
        end
    end
    if safeObj(best) then return best end
    local okf, pc = pcall(FindFirstOf, "PlayerController")
    if okf and safeObj(pc) then return pc end
    return nil
end

G1R.player = player

-- ---- trace -----------------------------------------------------------------
local trace = {}
local kslCache = nil

-- KismetSystemLibrary class-default-object handle, cached.
function trace.ksl()
    if safeObj(kslCache) then return kslCache end
    local ok, o = pcall(StaticFindObject, "/Script/Engine.Default__KismetSystemLibrary")
    if ok and safeObj(o) then kslCache = o end
    return kslCache
end

G1R.trace = trace

-- ---- arrays ----------------------------------------------------------------
local arrays = {}

-- Iterate a TMap. Calls fn(key, value) with both params unwrapped (a UE4SS
-- ForEach hands back RemoteUnrealParam wrappers that need :get()). Returns the
-- iteration count on success, or nil if the ForEach itself threw - callers use
-- the nil/non-nil result as their success flag.
function arrays.forEachMap(map, fn)
    if map == nil then return nil end
    local cnt = 0
    local ok = pcall(function()
        map:ForEach(function(kP, vP)
            local k = kP
            local okk, kk = pcall(function() return kP:get() end)
            if okk and kk ~= nil then k = kk end
            local v = vP
            local okv, vv = pcall(function() return vP:get() end)
            if okv and vv ~= nil then v = vv end
            fn(k, v)
            cnt = cnt + 1
        end)
    end)
    if ok then return cnt end
    return nil
end

-- ForEach-only element count for a TArray. Returns nil on failure.
-- (Note: this under-counts struct-arrays whose ForEach iterates zero times -
--  main.lua deliberately uses GetArrayNum for chest slot counts instead.)
function arrays.count(a)
    if a == nil then return nil end
    local cnt = 0
    local ok = pcall(function() a:ForEach(function() cnt = cnt + 1 end) end)
    if ok then return cnt end
    return nil
end

G1R.arrays = arrays

return G1R
