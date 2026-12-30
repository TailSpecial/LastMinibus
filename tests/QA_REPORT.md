# LastMinibus QA · 2026-12-27

Godot 4.8.stable.official.6b1d9928d on Windows. The combined launcher exited **1**. The two ENet processes each exited **0**. No script errors, broken literal resource paths, engine errors or warnings appeared in the final run. All changes are confined to `tests/` and `run_tests.bat`.

| Suite | Passed | Failed |
| --- | ---: | ---: |
| Static loading and literal references | 81 | 0 |
| Core systems | 70 | 0 |
| Vehicle | 33 | 1 |
| World and events | 87 | 11 |
| Single-process total | 271 | 12 |
| ENet host | 11 | 0 |
| ENet client | 10 | 0 |
| **Combined** | **292** | **12** |

## Repeat the run

Run `run_tests.bat` from the project root. It bootstraps the Godot class cache if missing, runs the single-process checks, and runs ENet even when the first checks fail. Either failure makes the batch exit nonzero. The console executable must be on PATH. The individual commands are:

```powershell
Godot_v4.8-stable_win64_console.exe --headless --path "D:\games godot\LastMinibus" --script res://tests/test_runner.gd
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/run_coop_test.ps1 -Port 17779
```

The static scan loads all 68 GDScript files after project autoload registration, checks instantiability, loads all 11 packed scenes and scans literal file references including project.godot. A standalone `--check-only --script res://world/world_generator.gd` probe failed at line 38 because that mode did not register GameManager. Loading in the initialized project resolves the identifier. The save tests compile the two persistence scripts in memory with unique paths under tests and delete their temporary files. Player saves and settings stay in place.

## Reproduced failures and recommended fixes

All paths below are relative to the project root. Each numbered entry corresponds to one failed assertion. The single-process command above reproduces them.

1. **Stock tank mass.** In `tests/test_vehicle.gd` → `_garage`, compare the installed FuelTank to a freshly created std_fuel_tank. `vehicle/components/part_slot_manager.gd:18` uses 23 kg and `items/item_database.gd:63` uses 16 kg. Build the starter tank from the same catalogue data as its replacement.
2. **Range contract.** In `tests/test_world_and_events.gd` → `_garage`, pass a point 6 m away to NetProtocol.is_within_interact_range. It accepts it. `network/protocol/net_protocol.gd:5,33` adds 1.5 m to the 5 m limit in `core/contracts.gd:16`. Pickup uses this predicate at `network/replication/item_replicator.gd:128`. Enforce 5 m for pickup as documented in `docs/NETWORK.md:18`, or align the contract and client with the intended grace range.
3. **Coupon does not lift speed restriction.** In `_tower`, apply SPEED_THROTTLING and use rkn_coupon. The advertised action in `enemies/rkn_tower/rkn_tower.gd:44` and `content/memes/events_ru.json:17` returns false. `player/carry_controller.gd:186-193` only handles internet and navigation for this item. Include the speed restriction in the supported effects.
4. **Certificate does not lift the white list.** Repeat with WHITE_LIST and wheel_certificate. `enemies/rkn_tower/rkn_tower.gd:52` promises clearance. `player/carry_controller.gd:186-193` only handles government requests and document checks for this item. Add WHITE_LIST or correct the hint. The government request and internet cases pass.
5. **Mining never drains charge.** In `_passengers`, board crypto_bro and advance one tick with a standard battery. The reward arrives and charge stays at 96. `passengers/behaviors/passenger_behaviors.gd:157-159` probes a nonexistent property on the bus. Update `fuel_system.battery_charge` through an authoritative bus method, see `vehicle/components/fuel_system.gd:6` and `vehicle/minibus.gd:181`. Keep low charge from increasing during a drain.
6. **Tower shifts twice.** In `_streaming`, load chunk 7 and apply a +10,000 m origin shift. The tower moves +20,000 m. `world/chunk_manager.gd:89-96` moves the chunk and then the tower attached at line 189. Move each hierarchy once, skipping descendants of already shifted nodes.
7. **Patrol destination stays behind.** In the same shift the tower's patrol origin moves 0 m. `enemies/rkn_tower/rkn_tower.gd:93,448,452` keeps global positions. Shift both the cached origin and target, or use chunk-local coordinates.
8. **Garage stays behind.** GarageStart moves 0 m during the same shift. `world/world_generator.gd:70-72` attaches it outside the chunk hierarchy and `world/chunk_manager.gd:86-96` omits it. Shift the garage with the route or parent it to a suitably managed chunk.
9. **Checkpoint off center.** At seed 20340404 compare the arch X with road X at −5,000 m. Its lateral offset is −9.486 m. `world/chunk_manager.gd:175-176,202-203` samples X at −5,125 m while using Z and yaw at −5,000 m. Sample X at true_z_start too.
10. **Missing session completion.** In `_finish`, advance the bus to the road center at 5,001 m. The distance signal and victory screen appear, but session_ended never fires. `core/game_manager.gd:66-68` only emits checkpoint_reached, `ui/notifications/notification_overlay.gd:110-113,131` sets the state, and `world/world_generator.gd:229-236` emits session_ended only from the physical POI path. Route distance completion through one authoritative victory handler, independent of the UI or arch alignment.
11. **Duplicate checkpoint.** After step 10, enter the physical arch at `world/locations/poi_checkpoint.gd:103-113`. Two checkpoint distances are recorded, both 5,001 m. The guard in `world/world_generator.gd:230-234` is separate from `core/game_manager.gd:66-68`. Use one shared completion guard and emit both signals exactly once.
12. **Save loses 10 km.** In `_resume_long_run`, advance to 12,050 m, allow the automatic shift, collect the save, round-trip through JSON and load a fresh world. The distance remains 12,050 m, but the bus is at 2,050 m in chunk 8 instead of chunk 48. `vehicle/minibus.gd:433` stores shifted coordinates, `core/game_manager.gd:131-148` omits the origin and `world/chunk_manager.gd:25-27` resets it. Persist and restore the origin before generating chunks and placing players, loose items and the vehicle, or serialize all locations in route coordinates.

## Measurements and scope

The initial live world had 6,022 nodes before and after 60 physics steps, 364 PhysicsBody3D nodes and 10 RigidBody3D nodes. Headless wall time averaged 16.698 ms per physics step and 6.816 ms per process frame across 147 frames. This includes engine pacing. A separate `--fixed-fps 60` run measured 0.492 ms per step. The floor test covered 61.19 m forward, reached 69.91 km/h, peaked at 14.82 km/h after throttling and used 0.282 L before restriction.

The 5 km route is tested by advancing the actual vehicle between streamed milestones. Full-throttle motion and ENet motion use live physics. Event and NPC timers are advanced directly for reproducibility. The repository has no separate numbered Sections 20 and 21, so the dispatch checklist and project contracts define this coverage. These are headless tests and do not assess rendered appearance or audio quality.

An early host shutdown while engine audio was active produced an ObjectDB warning. Verbose output identified AudioStreamWAV and AudioStreamPlaybackWAV associated with the loop at `assets/audio/sfx_factory.gd:73,87-90`. The harness now frees Main and allows audio commands to drain before quit. The final host and client runs were clean.

## Exact two-process output from run_tests.bat

```text
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

PASS host / ENet listen 17779
HOST_READY
PASS host / world seed, both players and local ownership
PASS host / duplicate pickup grants exactly one wrench
PASS host / driver, battery, engine and damaged body
PASS host / client boarded seat 1 while moving
PASS host / moving passenger repair 60 -> 88, no extra item
HOST delta_z=-12.079 m
PASS host / authoritative movement along -Z
PASS host / client confirmed replicated movement before disconnect
PASS host / disconnected avatar removed
PASS host / passenger seat released, driver retained
PASS host / no engine errors or warnings
SUMMARY host PASS=11 FAIL=0
host exit=0
Godot Engine v4.8.stable.official.6b1d9928d - https://godotengine.org

PASS client / ENet connect 17779
PASS client / world seed, both players and local ownership
PASS client / replica frozen and wrench present
PASS client / duplicate pickup grants exactly one wrench
PASS client / replicated engine, battery and damage
PASS client / replicated passenger seat while moving
PASS client / replicated repair 60 -> 88, no extra item
CLIENT delta_z=-12.079 m expected=-12.079 m
PASS client / displacement within 0.35 m
PASS client / client disconnected
PASS client / no engine errors or warnings
SUMMARY client PASS=10 FAIL=0
client exit=0
```
