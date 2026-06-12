# FocusNearbyPickups - changelog

Version history relocated out of main.lua. Current: v3.10.2.

```
CHANGELOG
v3.10.2 - TRUE hold via key-state polling. v3.10.1's fire-log PROVED UE4SS does NOT auto-repeat
          a held F6 (smallest fire gap 0.55s = manual taps), so the lease could never see "still
          held". The fix: poll the engine's live key-state each pass - APlayerController:
          IsInputKeyDown(FKey) with the FKey passed as a plain Lua table {KeyName=FName"F6"}
          (the v3.9.9 "FKey won't build" was the struct CONSTRUCTOR, never needed - a table
          marshals fine). isF6Down() polls IsInputKeyDown then GetInputKeyTimeDown across a couple
          of FKey forms; updateHold() now does setHighlightEnabled(down) so outlines follow F6
          down/up within one PASS_MS tick (true press=show / release=hide). If the reflected call
          throws this session it logs "[hold] ... poll unavailable" and falls back to the v3.10.1
          press-lease; if it works it logs "[hold] ... poll WORKS". (Banner shows keybind=hold(poll).)
v3.10.1 - Hold mode RESTORED + crash/stutter fixes (v3.10.0 user feedback):
        * HOLD re-added and made the default. Calling hold "impossible" in v3.10.0 was an
          overreach - the "no auto-repeat" evidence was contaminated by manual taps. It's now
          leased: each F6 bind fire keeps outlines on for HOLD_LEASE_MS, so if UE4SS re-fires a
          held key the lease renews = "while held". Every fire logs "[hold] F6 fire dt=" so we
          can CONFIRM auto-repeat from the log instead of guessing; if outlines still drop while
          held, that log proves UE4SS doesn't repeat and we use toggle/peek. toggle + peek kept.
        * MICROSTUTTER (~once/sec) fixed: v3.10.0's subsys() forced a full FindAllOf object-array
          walk every second. Removed. The save-load stale-ref drop is now event-driven via
          checkWorldReload() - a FindAllOf-free player-pawn-address change check that nils
          subsysCache so subsys()'s existing address-change branch clears stale targets.
        * TOWN CRASH fixed (dump 18182EA8: AV reading -1 while just RUNNING through a town of
          Character_NC_*-WorldPointActor_* NPCs - NOT during loot). Those spawner-twins stream
          in/out constantly; a cached ref to one that streamed out is read through freed+reused
          memory (safeObj's IsValid lies) -> AV. addTarget now skips "WorldPointActor"-named
          characters (CARCASS_EXCLUDE_WORLDPOINT, default on). Bloodflies/monsters aren't named
          this, so looted-corpse darkening for the real targets is unaffected.
        * KNOWN-OPEN: outline color shows a white inner + red outer (wanted: red only) - under
          investigation; the white core looks like a separate render layer / bloom, not a stencil
          color the mod sets. Loot-time stale-corpse AV may still be possible if it's a component
          mutation race rather than a stale actor; revalidation is the next step if it recurs.
v3.10.0 - Keybind reworked: "hold" REMOVED (proven impossible on this build), replaced by
          "toggle" (default: press F6 = outlines ON and stay on, press again = OFF) and
          "peek" (press = ON for PEEK_SECONDS then auto-OFF; re-press extends). Proof the
          literal hold could NEVER work here, from the in-game probe (fnp_hold_probe.log /
          fnp_holdfires.txt): UE4SS embeds PUC Lua 5.4.7 so require('ffi')=false (no
          GetAsyncKeyState); the engine won't build an FKey for F6 (FKey(F6) ok=false) so
          IsInputKeyDown can't be polled; and UE4SS binds are press-edge only with no
          auto-repeat and no key-up event - so the runtime can never observe F6 being
          RELEASED, and the old hold path always fell back to a ~900ms lease that expired
          mid-hold ("it goes away"). Also fixes the press STUTTER: a forced rediscover (up
          to 3 full FindAllOf walks of the UObject array) no longer runs on every press -
          it's throttled to once per REDISCOVER_MIN_S. Dead FFI / VK-map / engine-poll
          code removed (also a v3.9.8 safeguard ask: less surface, no per-press throw bursts).
        * LOOT-CRASH hardening (issue #1). The crash dump is an EXCEPTION_ACCESS_VIOLATION
          reading 0xffffffffffffffff with an all-UE4SS faulting thread, fired while looting a
          bloodfly killed before a save-load (player in State.Interact.Body.Loot). Root cause:
          FNP read a STALE corpse ref that survived the load. subsys() is what drops stale
          targets on a new OutlineSubsystem instance, but it short-circuited on
          safeObj(subsysCache) alone - and IsValid() can lie true on the freed GameState-scoped
          subsystem, pinning the dead cache so the drop never fired. subsys() now force-re-
          resolves via FindAllOf at least every SUBSYS_REVALIDATE_S, so a post-load instance is
          caught (and stale corpse refs dropped) within ~1s regardless of what IsValid claims.
v3.9.9 - Fix keyboard hold mode for F6. PlayerController input polling often does not
         report function keys even though UE4SS keybinds see them. Hold mode now polls
         Win32 GetAsyncKeyState for keyboard keys when available, and also registers a
         UE4SS keybind lease fallback so pressing F6 forces the hold state on briefly.
v3.9.8 - Safety + auto-loot polish pass.
         * Save/load safety: a new OutlineSubsystem/world now drops cached target object refs
           instead of keeping stale UObject handles and rediscovering into the old table. This
           is the likely cause of loaded-save corpses/items refusing to outline, and the crash
           signature (UE4SS AV at 0xffffffffffffffff) fits stale reflected object access.
         * The v3.9.7 m_IsBeingUsed corpse read is now opt-in. It was useful for instant
           looted-body marking but runs exactly while corpse loot state is mutating; the
           aim-ratchet remains as the safer default.
         * Auto-loot now respects UOwnershipSubsystem and skips "Other*" ownership relations
           so it won't pick up items that the game would treat as stealing.
         * Auto-loot exclude list added (enabled by default) with torch terms pre-filled.
         * Hold mode reuses the robust player-controller lookup and polls FKey structs with
           IsInputKeyDown/GetInputKeyTimeDown/GetInputAnalogKeyState fallbacks.
v3.9.7 - Mark on LOOT, no linger. Corpses kept staying lit because the aim-ratchet needs a
         deliberate ~1s aim you don't always do. Now aimDarkCheck marks a ragdoll corpse the
         instant its loot UI is open (m_IsBeingUsed==true) - self-correct un-marks it while it
         still has loot (sensor=true), so the mark STICKS only once you've actually emptied it.
         No crosshair/linger needed. Aim streak also dropped 4->3. (Needs FNP's pass to run
         while the loot UI is open - corpse log gains b= to confirm m_IsBeingUsed fires.) NOTE:
         a corpse looted LONG ago and never marked (no live loot event to catch) still needs
         you to walk within its range and glance ~0.75s - that's the legacy WP-4/WP-5 case.
v3.9.6 - Per-corpse ratchet range. A killed+looted HUMAN (Drax) stayed lit: humans loot from
         ~2.9m, past the fixed 2.8m, so a single range whack-a-moles by body size. Now the
         effective range is each corpse's OWN loot-interact distance (m_PlayerInteractDistance
         /Far on its UInteractiveObjectDefinition), clamped to [AIM_DARK_RANGE 2.8m,
         AIM_DARK_RANGE_MAX 4m] and cached per entry. Self-correct (v3.9.5) still backs it up.
         Corpse log gains rng=; AIM-DARK marker prints the range used.
v3.9.5 - Aim-ratchet reaches the loot range + self-corrects. v3.9.4's interaction-flag idea
         was DISPROVEN in-game (an in-session-looted bloodfly reads use[c=true f=false],
         same as fresh) so CARCASS_DIM_UNUSABLE is now OFF. Root cause of "looted corpse
         stays lit": you loot a bloodfly from ~2.5m, past the old AIM_DARK_RANGE=2m, so the
         ratchet never evaluated it (aim stayed 0). Bumped AIM_DARK_RANGE to 280 (2.8m).
         Since the game only OUTLINES a fresh corpse to ~2.5m, 2.8m can wrongly mark a fresh
         corpse in the 2.5-2.8m sliver - so aimDarkCheck now SELF-CORRECTS: a marked corpse
         that re-enters the game's sensor set (sensor=true = lootable) is un-marked (and the
         persist file rewritten). A truly looted corpse never re-enters it, so it stays dark.
v3.9.4 - Dim corpses with a DISABLED loot interaction (corpseUnusable). Fixes the on-load
         bug where corpses looted in a PRIOR save glow: the aim-ratchet only reaches ~2m
         and the game stops OUTLINING a corpse past ~2.5m (measured), so a looted body at
         2.9m/7.8m reads sensor=false exactly like a fresh one - the sensor can't help.
         Instead we read the interactive comp: m_ForceDisableInteraction==true OR
         m_CanBeUsed==false -> dark. Property-only (no per-pass IsUsable() call), live each
         pass (self-correcting, no persistence). SAFE: fresh + in-session-looted corpses
         read c=true/f=false, so a fresh corpse is never hidden; if a save-loaded looted
         corpse ALSO reads c=true/f=false then those flags don't carry the bit and this is a
         no-op (set CARCASS_DIM_UNUSABLE=false). Corpse log line gains use[c= f=].
         MEASURED: game outlines a fresh looked-at corpse only within ~2.5m (sensor=true at
         <=2.1m, false by 2.9m), far short of its ~10m DETECTION volume.
v3.9.3 - Configurable OUTLINE_COLOR. Sets Config.StencilOutlineData[*].Color (FLinearColor)
         for every stencil usage and calls UpdateColorTable(World) to push it to the render
         color table; captured originals are restored on disable. Global, like the alpha/
         thickness boosts (recolors the game's near outlines too). All writes pcall'd (it's
         a TMap-of-structs) and logged with [color]. Toggle OUTLINE_COLOR_ENABLED.
v3.9.2 - Opened chests darken. gameSight is corpse-only (a looted chest STAYS in the
         sensor set - still interactable when empty), and neither the slot count nor
         m_NumUses moves on loot. The one live signal that DOES move (proven in-game):
         opening a chest initialises all its empty category bags, so the live
         m_Inventory ends with MORE inventory-TYPE entries than the m_DefaultInventory
         template (e.g. 10 vs 1); a never-opened chest reads live == template.
         chestOpened() gates on that delta -> reason "opened". It's "opened" (a proxy
         for looted: depositing or browsing without taking also trips it). nil reads
         fail open. Toggle CHEST_DIM_OPENED. Chest log line gains opened=.
v3.9.1 - Persist the looted set across hot-reloads. v3.9.0 worked (the ratchet marks
         looted corpses correctly), but lootedKeys lived only in RAM, so any UE4SS
         script restart (a file edit, a mod reload) wiped it and every looted corpse
         re-glowed - the "outline comes back after F6/reload" report. Now lootedKeys is
         mirrored to fnp_looted.txt: loaded at startup, appended on each new mark, and
         truncated ONLY on a genuine level/area change (a new subsystem instance) - the
         first-resolve-after-reload no longer counts as a change, so the disk set
         survives. Header gains lootedKeys=N; load/clear events are flogged.
v3.9.0 - Looted corpses darken, via the game's OWN sensor outline set ("gameSight").
         The v3.8.0 slot-count idea was DISPROVEN in-game: looting never shrinks
         m_Slots (it counts stack-ENTRIES, not quantity; the real count lives in
         FItemVirtualData, the struct UE4SS can't reflect), so NO actor property
         tells looted from unlooted - confirmed for corpses AND chests.
         * gameSight is read HOOK-FREE each pass from UOutlineSubsystem.RegisteredOutlines
           (a TMap<UInteractiveComponent*, FOutlineInteractor>), keeping entries with
           KeepTrackFromSensor==true. That's the set the game's ~10m sensor maintains,
           and it already encodes the game's dead/looted/lootable logic. (The v3.4.2
           version HOOKED OnActorsInSensorUpdate for this; reading the resulting map as
           a property is strictly safer - zero native hooks. Validated 2026-06-11 by an
           F11 probe: fresh point-blank corpse => sensor=true, looted => entry vanishes.)
         * AIM-DARK RATCHET (aimDarkCheck): when the player aims point-blank (<=2m, the
           game-owned near-handoff zone) at a ragdoll corpse the sensor KEEPS refusing
           for AIM_DARK_PASSES, mark it looted for the session (lootedKeys); decide()'s
           "looted" gate un-glows it at any range thereafter. Every disqualifier resets
           the streak, so a merely-nearby fresh corpse is never false-marked.
         * Reverted the dead v3.8.0 corpse slot-gate + its m_CarryComponent container
           walk. Chest slot-gate kept (still only hides SPAWN-empty chests - looted
           chests remain a known gap the same ratchet could later close).
         * LIMIT: session-only. No property persists "looted" across a save-load, so a
           corpse looted before a save re-glows after load (documented, unavoidable).
v3.8.0 - Content-aware corpses + chest gate diagnostics.
         * CORPSES now read their LIVE m_Inventory the same way chests do: a
           looted body's container drains to 0 slots -> it goes dark. The walk is
           a direct property hop m_CarryComponent -> m_DataModule_Container
           (proven by the F11 live-vs-template probe), gated to real ragdolling
           corpses so the throwing WorldPointActor spawners are never inventory-
           walked. nil (unreadable container) fails OPEN = body keeps glowing.
           KNOWN LIMIT: reliable within a session; a corpse looted BEFORE a save
           may re-glow after load (the game restocks the container from template).
           Toggle CARCASS_REQUIRE_LOOT (default true) to revert to ragdoll-only.
         * DIAGNOSTIC (no chest behaviour change): the carcass log now dumps every
           in-range CHEST with its live loot count, decide() gate reason, and
           outline state, so we can pin WHICH gate (view-cone / chest-LOS /
           distance) drops a loot-bearing chest that refuses to highlight.
v3.7.1 - Fix: chests stopped highlighting. The v3.7.0 arrNum -> G1R.arrays.count
         swap was wrong for slot counts - arrays.count is ForEach-only, and
         ForEach iterates ZERO times over the struct-typed TArray<FItemVirtualData>
         m_Slots, so every chest read empty and was hidden. arrNum is local again
         (GetArrayNum-first; a length query, no element deref = still AV-safe).
v3.7.0 - Migrated onto the shared G1R library (Mods/shared/G1R); behaviour
         preserved except the one deliberate upgrade noted below.
         * Reflection primitives now come from G1R.core: rset/safeObj/vec3/num
           alias it directly; rget/rcall keep THIN LOCAL WRAPPERS so the flight
           recorder's thr.rget/thr.rcall throw counters still tick (G1R.core
           gained tryGet - a throw-exposing property read - for the rget wrapper).
         * arrNum -> G1R.arrays.count; the KSL handle -> G1R.trace.ksl.
         * UPGRADE (behaviour change, intentional): the PlayerController/pawn
           lookup now goes through G1R.player.bits(), which sweeps for the
           controller that actually POSSESSES a pawn instead of trusting a stale
           FindFirstOf - fixes the post-save-load "dead until restart" controller.
         * Unchanged: hasLineOfSight (self-ignore vs END_GAP, zLifts, fail-open,
           fresh OutHit) - only its KSL lookup now uses G1R.trace.ksl; subsys()
           reload detection; config apply/restore; ALL key handling; every tuning
           constant; the flog() flight-recorder format.
```
