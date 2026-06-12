-- ============================================================================
--  FocusNearbyPickups - configuration
-- ----------------------------------------------------------------------------
--  Every tunable value lives here. Edit this file to tune the mod; you shouldn't
--  need to touch main.lua. main.lua reads these via require("FNPConfig").
--  Deeper rationale for non-obvious defaults lives next to the code that uses
--  them in main.lua; the notes here are just what each knob does.
-- ============================================================================

local M = {}

-- ---- stencil / outline subsystem -------------------------------------------
M.STENCIL_USAGE        = 1         -- EStencilsUsage: None=0, InSight=1, Action=2
M.USE_THICK_OUTLINE    = true     -- pass the subsystem's "thick outline" flag

-- ---- distance bands (uu; 100 uu = 1 m, with on/off hysteresis) -------------
M.NEAR_HANDOFF_ON      = 300.0     -- 3m: reclaim from the game above this
M.NEAR_HANDOFF_OFF     = 200.0     -- 2m: hand back to the game below this (it owns near)
M.MAX_RADIUS_ON        = 2500.0    -- 25m: outline out to here
M.MAX_RADIUS_OFF       = 2700.0    -- 27m: drop only past here (hysteresis margin)

-- ---- view cone -------------------------------------------------------------
M.REQUIRE_IN_VIEW      = false
M.VIEW_HALF_ANGLE_DEG  = 15.0      -- lower = tighter to screen center

M.REQUIRE_PLAYER_USABLE = true     -- only outline items meant for the player

-- ---- line of sight ---------------------------------------------------------
M.REQUIRE_LINE_OF_SIGHT = false
M.LOS_DEBOUNCE_PASSES   = 4        -- occluded this many passes in a row before we drop it
M.LOS_END_GAP           = 60.0     -- stop the ray this many uu short of the item
M.LOS_TRACE_CHANNEL     = 0        -- ETraceTypeQuery: TraceTypeQuery1 (Visibility)
M.LOS_CHARACTER_ZLIFT   = 50.0     -- raise a corpse's ray this many uu (bodies lie flat)
M.LOS_CHEST_ZLIFTS      = { 45.0, 85.0 }  -- ray targets on the chest body (mid, lid)
M.TRACE_BUDGET          = 12       -- max LOS traces per pass (item-dense-room safety cap)

-- ---- visual boost (applied to the subsystem's GLOBAL config) ---------------
M.OUTLINE_ALPHA        = 1.0       -- opacity (1 = solid, not faded)
M.OUTLINE_FAR_DISTANCE = 1.0e6     -- push the distance-fade cap far out
M.THICKNESS_MULTIPLIER = 2.0       -- outline width vs the game default

-- Outline color. FLinearColor floats 0..1 (NOT 0..255): white={1,1,1,1},
-- red={1,0,0,1}, cyan={0,1,1,1}, green={0,1,0,1}. Recolors the mod's outlines
-- AND the game's near in-sight outlines. ENABLED=false leaves the game's alone.
M.OUTLINE_COLOR_ENABLED = true
M.OUTLINE_COLOR         = { R = 1.0, G = 0, B = 0, A = 1.0 }   -- red

-- ---- timing ----------------------------------------------------------------
M.PASS_MS              = 250       -- main loop tick (ms)
M.RECLAIM_MS           = 1500      -- how often to re-assert an already-outlined item
M.USE_QUEUE_REMOVE     = true      -- leave true; false leaves released outlines stuck on (see main.lua)

-- ---- item discovery --------------------------------------------------------
M.ITEM_CLASS           = "ItemVisualWorld"               -- FindAllOf short name
M.ITEM_CLASS_PATH      = "/Script/G1R.ItemVisualWorld"   -- pickup-only stream callback

-- ---- corpses ---------------------------------------------------------------
M.HIGHLIGHT_CARCASSES           = true
M.CARCASS_EXCLUDE_WORLDPOINT    = true   -- skip streaming "WorldPointActor" NPC twins (stale-ref crash; see main.lua)
M.CARCASS_CLASS                 = "GothicCharacter"
M.CARCASS_AIM_DARK_ENABLED      = true   -- darken looted corpses via the aim-ratchet (see main.lua)
M.CARCASS_MARK_WHILE_BEING_USED = false  -- opt-in: mark looted while the loot UI is open; safer off
M.AIM_DARK_RANGE                = 280.0  -- uu (2.8m) floor for the ratchet range (effective range is per-corpse)
M.AIM_DARK_RANGE_MAX            = 400.0  -- uu (4m) cap on the ratchet range
M.AIM_DARK_COS                  = math.cos(10.0 * math.pi / 180.0)  -- aim cone half-angle; edit the 10.0 (degrees)
M.AIM_DARK_PASSES               = 3      -- refused passes (~0.75s) before marking a corpse looted
M.LOOTED_FILE                   = "D:/Games/Gothic 1 Remake/G1R/Binaries/Win64/ue4ss/Mods/FocusNearbyPickups/fnp_looted.txt"

-- ---- chests ----------------------------------------------------------------
M.HIGHLIGHT_CHESTS            = true
M.CHEST_CLASS                 = "InteractiveObjectActor"
M.CHEST_NAME_TERMS            = { "chest" }   -- lowercase substring match on the actor name
M.CHEST_NAME_EXCLUDE          = { "bp_it" }   -- item blueprints subclass the same actor
M.CHEST_REQUIRE_LINE_OF_SIGHT = false          -- stops chest outlines bleeding through walls
M.CHEST_DIM_OPENED            = true          -- darken opened chests (see main.lua)

-- ---- auto-loot (loose world items only; never corpses/chests) --------------
M.AUTO_LOOT_ENABLED                = true
M.AUTO_LOOT_RADIUS                 = 180.0  -- 1.8m; close enough to feel like walking over the item
M.AUTO_LOOT_REQUIRE_IN_VIEW        = false   -- don't vacuum items behind the player
M.AUTO_LOOT_VIEW_HALF_ANGLE_DEG    = 35.0   -- wider than the highlight cone, still roughly in front
M.AUTO_LOOT_COOLDOWN_MS            = 400    -- per-item retry guard if the server delays pickup
M.AUTO_LOOT_MAX_PER_PASS           = 2      -- cap server calls per pass
M.AUTO_LOOT_RETRY_LIMIT            = 3      -- stop retrying one stubborn item after this many calls
M.AUTO_LOOT_RESPECT_OWNERSHIP      = true   -- skip items the game treats as owned by someone else
M.AUTO_LOOT_SKIP_UNKNOWN_OWNERSHIP = true   -- fail closed when the ownership check can't be read
M.AUTO_LOOT_EXCLUDE_ENABLED        = true
M.AUTO_LOOT_EXCLUDE_TERMS          = { "torch", "bp_torch", "itls_torch" }  -- lowercase substrings

-- ---- debug -----------------------------------------------------------------
M.CARCASS_DEBUG        = false     -- write the per-corpse diagnostic log
M.CARCASS_DEBUG_RADIUS = 3000.0    -- only log characters within this (uu)
M.CARCASS_DEBUG_MAX    = 12        -- max rows per log tick
M.CARCASS_LOG_FILE     = "D:/Games/Gothic 1 Remake/G1R/Binaries/Win64/ue4ss/Mods/FocusNearbyPickups/fnp_carcass_debug.log"
M.DEBUG_LOG            = false     -- print one summary line per pass to the UE4SS console
M.OWNERSHIP_PROBE      = true      -- TEMP: log the raw ownership value for nearby items (set false when done)

-- ---- keybind ---------------------------------------------------------------
-- "toggle" = press = ON and stay on; press again = OFF.
-- "peek"   = press = ON for PEEK_SECONDS, then auto-OFF; re-press extends.
M.KEYBIND_MODE  = "toggle"
M.HIGHLIGHT_KEY = Key.F6
M.PEEK_SECONDS  = 8.0

return M
