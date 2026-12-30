# Speculatores Augusti: full-campaign alternate start mod

## Context
You want to play FNV as an elite Legion spy (Speculator Augusti), using the design doc you pasted. You start in a hidden Legion tent in Goodsprings after secretly replacing the real Courier. You carry custom gear, a trait and perks, and subsonic ammo. Dead-drops and coded notes guide you across the map. Seven assassination contracts build to Arizona Killer, ending against a counter-agent named Vesper. About ten vanilla NPCs react to your cover. You chose: build everything in one plan, new dialogue silent with subtitles only, recolored textures, and a new MO2 profile.

Environment (already verified):
- Steam FNV, xNVSE 6.4.5, VNV MO2 at `C:\Modlists\VNV`.
- GECK + GECK Extender 0.53 + Hot Reload 2.15.
- JIP LN, JohnnyGuitar and ShowOff are installed (event handlers, NX vars).
- `C:\Users\jhaisley\Downloads\xEdit 4.1.5o` has xEdit64, BSArch, and Texconv.

## Build approach
1. **Source of truth: a project folder `D:\dev\fnv\SpeculatoresAugusti\`.**
   - `scripts\*.gek`: every GECK script as text (quest, object, effect, and result scripts).
   - `text\*.md`: all notes, messages, and dialogue from your doc, verbatim, keyed by EditorID.
   - `build\*.fnvpas`: xEdit Pascal build scripts that create records from data tables.
   - `textures\`: recolor pipeline (Python under `uv`) plus output DDS files.
   - `docs\design.md`: your doc, plus the engine approximations below.
   - Git-initialized so each step is reviewable.
2. **Generate the plugin with xEdit.**
   - Command: `xEdit64.exe -FNV -autoload -script:"build_all.fnvpas" -autoexit`, launched through MO2 so the virtual Data folder is visible.
   - `-script:` resolves inside xEdit's own `Edit Scripts\` folder. So the build step first copies `build_all.fnvpas` and its units from the project's `build\` folder into `Edit Scripts\SPX\`; the project folder stays the source of truth.
   - The build script creates `SpeculatoresAugusti.esp` (ESM-flagged via the Extender).
   - It creates every ARMO, WEAP, AMMO, AMMO-effect, RCPE (recipe), PERK, MGEF/ENCH/SPEL, NOTE, BOOK, MESG, CONT, STAT, REFR, NPC_, PACK, QUST, DIAL/INFO, FLST, and TXST record. It also writes in the script source text.
   - If `-script` turns out not to work headless, fall back to running the same script once from xEdit's GUI (Apply Script).
3. **Compile the scripts in the GECK.** xEdit can't compile FNV bytecode. Load the ESP as active in the GECK and use Extender's Recompile All, scoped with `sRecompileAllModName=SpeculatoresAugusti.esp`. After that, tune live with Hot Reload by editing `Fallout New Vegas\Scripts\SpeculatoresAugusti.esp\*.gek` while the game runs.
4. **Placement.**
   - xEdit reads reference positions near each anchor (Goodsprings gas station, Novac dino billboard, Mojave Outpost culverts, McCarran perimeter pipes, Ranger Stations Bravo, Delta and Echo).
   - It places our references at offsets from those anchors.
   - Final nudging happens in the GECK render window, and I check positions in game with `coc` and `player.moveto` plus screenshots.

## Content modules

### 1. Start and tent (Goodsprings)
- **Skipping the vanilla intro.** A start quest (`SPXStartQuest`, start-game-enabled) hooks the moment the player gains control in Doc Mitchell's house.
  - It completes `VCG01` ("Ain't That a Kick in the Head") the way vanilla does when you walk out the door.
  - It restores the controls and Pip-Boy access that `VCG01` normally hands back.
  - It equips the Pip-Boy, moves the player to the tent bedroll, and fades in.
  - Stage numbers get confirmed in xEdit before writing.
- **Character creation.**
  - The creation menus run in order: race, name, SPECIAL, skills/tag, traits. The command names get verified against the GECK wiki.
  - The script waits a few frames between menus and doesn't open the next until the previous one closes (`MenuMode` check), so menus don't collide or eat input.
  - The Pip-Boy is equipped before the last menu closes. Only after control returns does the "Shadow on the Road" message fire, exactly once.
- **Main quest.** "They Went That-a-Way" starts normally.
- **Intro message.** The "Shadow on the Road" message box appears after the menus.
- **Tent site.** Exterior Legion pup tent behind the Goodsprings gas station, using a vanilla tent static with a recolored sun-bleached canvas via TXST. It has a bedroll, a cold fire ring, and a disguised NCR ordnance locker that holds dead-drop 1 (every drop uses the same locker: see textures/gen_ncrlocker.py).
- **Courier's grave.** Nearby: a dirt mound, sagebrush, a bloody bandage, and a container holding the Crumpled Delivery Order (6 of 6).
- **Starting kit:** Speculator's Duster, Scout's Stormchaser Hat and Tinted Goggles, Pugio Augusti, Silentium, Signet Ring, Sealed Imperial Orders, and the Field Satchel.
- **Reputation.** Legion fame is set to the "Accepted" threshold, NCR stays neutral, and the player joins no faction.
  - It uses `AddReputation` in exact increments on the Legion REPU record.
  - The REPU FormIDs (you cited `000F43DD` Legion, `000F43DE` NCR) and the tier thresholds get confirmed in xEdit first, so the Pip-Boy doesn't skip a title tier.
- **Tent placement constraints.** Keep it off the paths Victor and Easy Pete walk and off the Powder Ganger approach in "Ghost Town Gunfight". Both quests get tested in the smoke pass.
- **Separate profile.** A new MO2 profile, "Speculatore", copied from Vanilla Plus with `ChristineSniperStart.esp` turned off.

### 2. Apparel (stats as in your doc)
| Item | Base model | Notes |
|---|---|---|
| Speculator's Duster | vanilla duster | Light, 13 DT, +5 Sneak, +10 AP. Concealed Carry: holdouts pass casino checks while it's worn. **Active "Gray Man" masking** (below) |
| Scout's Stormchaser Hat | vanilla Stormchaser Hat | 2 DT, +5 Sneak (was the headwrap cowl; changed 2026-12-28) |
| Scout's Tinted Goggles | vanilla Biker Goggles | +1 PER. Hunter's Sight: an imagespace modifier while crouched at night or indoors |
| Praetorian Speculator Cuirass | Legion centurion/praetorian | Medium, 21 DT, +1 AGI, +5 Melee/Unarmed. Legion faction armor. Gates the officer dialogue |
| Signet Ring of Augustus | ring/misc apparel (no body slot conflict) | +5 Speech/Barter. The key for safehouse caches and ring-check dialogue |

**Gray Man masking (Speculator's Duster).** While you wear the duster, you count as an unknown neutral drifter. It hides Legion fame and NCR infamy alike.
- **On equip:** the duster's script saves your NCR and Legion reputation state and suppresses the hostility it would cause. On unequip, it restores both exactly.
  - The method gets prototyped first. The leading option is a quest-level check that clears the "hostile on sight" response from your reputation while the duster is worn. The fallback is to temporarily adjust reputation and track the changes in NX variables, then restore them.
- **Edge-case rule:** if you attack a faction member while masked, the masking drops right away for that combat encounter and cell. It comes back when you leave the cell or combat ends with no witnesses. So you can't fire freely in the middle of McCarran.
- **Safety:** a save made while masked still restores correctly. The stored values live in NX variables on the player, and an idempotent restore runs on load.
- **Synergy:** Shadow of Rome adds a grace period on top of this.

### 3. Weapons and ammo
- **Pugio Augusti.** Combat knife base, holdout flag, fast attack, 3.5 crit multiplier, +35% sneak-attack crit through a weapon-conditioned perk entry.
- **Silentium.**
  - Model: Cowboy repeater base (.308 lever-action conversion), plus a scope.
  - Combat: 80 damage, silent, no muzzle flash, high crit, light weight, 2x durability, half VATS AP, half Guns/STR requirements.
  - Ammo: .308 only.
  - Weapon mods: carbon parts (-5 weight), +20 zoom scope, extended magazine (20 rounds).
- **.308, Subsonic ammo.** Ammo effect: 0.9 damage, 0.85 wear, lower projectile speed, crit bonus.
  - Reloading-bench recipe: Repair 40, from 1 case, 22 lead, 3 powder, and 1 primer.
  - Breakdown recipe returns 1 case, 19 lead, 2 powder, and 1 primer.
  - Hand Loader unlocks a batch ×10 variant.
- **Venenum Throwing Blades.** Throwing knife base. On-hit effect: 5 seconds of paralysis plus 10 damage per second of poison, only on unaware targets.
- **Praetorian Weighted Cestus.** Spiked knuckles base, fast, with high limb and fatigue damage.

### 4. Trait, perks, and effects
- **Trait: Speculator Augusti.**
  - +15% movement speed while crouched.
  - +20% crit damage against humans marked by binoculars or 2 seconds in VATS: a JIP crosshair timer adds a short-lived "Marked" effect.
  - -25% healing from Stimpaks and RadAway: a JIP aid-item event handler refunds part of the heal as damage.
  - Its other clause, "detection fills 25% slower in non-faction gear", gets the closest approximation the engine allows (see below).
- **Shadow of Rome.**
  - Disguise grace period: a script delays the faction from seeing through your disguise.
  - Ambush crit: if you hit an "ally" while disguised, a JIP OnHit handler forces a crit before the faction turns hostile.
  - **Synergy with Animal Friend** (vanilla perk; I'll confirm its FormID, `00031DB5` per your note, in xEdit). With both perks:
    - Guard dogs in disguise-detecting factions ignore your disguise and your real infamy: no sniffing, barking, or alerting.
    - It works through a controller check on cell change (and every few seconds near dogs). That check temporarily clears each dog's aggression toward the player and skips dogs in the disguise-blow logic. No vanilla creature records get edited.
    - At Animal Friend rank 2, while you're undetected, dogs stay neutral instead of joining your side, so they don't turn on their own handlers.
    - The first time this happens, a HUD note shows: "The guard dog sniffs your sleeve, lowers its ears, and steps aside."
- **Inquisitor's Gaze.**
  - Adds interrogation dialogue options.
  - VATS insight: on target lock, a HUD message shows the target's DT and equipped weapon.
- **Venomous Blade.** Poison lasts twice as many strikes. Adds the "Neurotoxin Haze" effect: -20% speed and -2 PER on humans.
- **Primus Speculator** (end-game reward): +25% crit damage from sneak, +15% sneak speed, Legion recognition from the ring alone, and a resupply every 72 hours.

### 5. Items, notes, and dead-drops
- **Notes.**
  - Sealed Imperial Orders, the Delivery Order, Drop Notes I–IV, and Dossiers I–V.
  - Vesper's Field Journal, built from modular entries flagged by your earlier deeds.
  - Recall Dispatch, slipped into your inventory once all four caches are empty.
- **Field Satchel.** Opens a crafting menu through `ShowRecipeMenu` with a custom recipe category (RCCT) for poisons, healing powder, and repairs. Before shipping, I verify that the category's flags make the menu show only those recipes, not an empty list or the full campfire list.
- **Dead-drop caches** (contents from your table):
  1. Tent footlocker, Goodsprings: replaces the doc's "cave north of Cottonwood", so it matches Note I and the Orders.
  2. Novac billboard.
  3. Mojave Outpost culvert.
  4. McCarran drainage pipe.
- **Safehouse caches** are locked boxes keyed to the Signet Ring.

### 6. Contracts (quest `SPXContracts`, objectives 1–7 plus finale)
- **Targets:** Ghost, Hayes, Haggerty, Andy, Gorobets, Polatli, Vesper. Each target's dossier comes from Lucius or the Ferryman (Aurelius) and unlocks in tiers.
- **Clean-kill detection, in two phases.**
  1. **During the approach:** a controller tracks a rolling 10-second record of combat and detection for each target's faction.
  2. **At death:** the JIP OnDeath handler only snapshots the moment. It records NCR infamy and the 10-second history before the kill, then starts a 10-second delayed check through a quest timer.
  3. **After 10 seconds:** the delayed check compares NCR infamy to the snapshot, checks for faction combat or detection of the player after the kill, and only then commits Clean or Sloppy.
- A kill counts as clean when:
  - NCR infamy didn't rise.
  - No member of the target's faction was in combat with the player in the 10 seconds before or after the kill.
  - The player was undetected.
- **Payout.**
  - Clean: full payout in Denarii and Aurei, the bonus cache gets filled, and a small Legion fame bump.
  - Sloppy: half payout and a reproach note from Vox.
- **Trophies:** a misc item added to each target's corpse.
- **Sloppy-kill escalation.** The next dead-drop gets a reproach note from Vox:
  - 1 botched contract: Note I, "Loose Brass". The bonus brass is withdrawn.
  - 2 botched: Note II, "The Blinded Road". No more Venenum or reserve lead.
  - 3 or more: Note III, "Revoked Silence". Quiet caches are suspended and Primus Speculator is forfeit.
- **Finale.** Arizona Killer integration with Cato Hostilius, northwest of Ranger Station Delta.
  - His greeting changes with your record: deferential (ring plus 3 or more clean contracts) or a sloppy-run rebuke (3 or more botched).
  - Response options: Show Ring/Clean Record (schedule, plus an optional trooper disguise), Vesper is dead (relief), Sabotage options.
  - Barks: clean-run departure, post-kill aside.
  - A clean run of 6 or more contracts grants Primus Speculator; otherwise a cash payout.

### 7. Vesper (new NPC)
- Ranger armor recolored charcoal, an Anti-Materiel Rifle with match ammo, a Ranger Sequoia, and PER 9.
- **AI packages:** a 72-hour rotation Bravo → Delta → Echo, arriving at dusk. At Delta she places two mines; at Echo she sleeps from 2:00 to 5:00.
  - The Delta mines sit only on the back trail behind her shack. Their positions get checked against Cato Hostilius's spot to the northwest and the vanilla trooper patrol paths, so neither can walk onto them.
  - The mines are removed when she leaves Delta and once Arizona Killer starts.
- **Combat:** combat style tuned to break line of sight, use a stimpak, and reposition.
- **Standoff dialogue:** four branches from your doc. The Speech 65 branch gives a 2-second window where she turns away.
- **Loot:** dog tag, journal, ammo, and her coat.

### 8. Vanilla NPC reactivity (silent, subtitles only)
- New INFOs go into the vanilla topics, conditioned on our quest flags and on the ring or cuirass being equipped. Vanilla lines stay untouched, so the vanilla quests still work.
- **Silent audio, so subtitles stay readable.**
  - An INFO with no voice file flashes its subtitle and auto-advances.
  - The build generates silent voice files for every new line with ffmpeg (local install), timed to the word count of the line's text: about 0.4 s per word, at least 2 s.
  - The files are written to `Sound\Voice\SpeculatoresAugusti.esp\<voicetype>\<topic>_<infoID>_1.ogg` for each speaker's voice type, along with the matching `.lip`-less entries.
- **NPCs:** Doc Mitchell, Sunny Smiles + Cheyenne, Aurelius, Cursor Lucullus, Lucius, Praetorian guards, Captain Curtis, Benny (floor and suite), Caesar (opening plus flag lines), Primm Slim.
- **NPCs added from your follow-up:** Cato Hostilius, Johnson Nash, Ruby Nash, Deputy Beagle.
- **Primm Slim:** reuses the vanilla "Slim becomes sheriff" outcome, with your "Law of the Iron Tin" boot-up line and barks.
- **Primm townsfolk under "Law of the Iron Tin"** (flag set when Slim is reprogrammed):
  - Johnson Nash: greeting, 4 topics (one needs Hayes killed cleanly), and day, night and exit barks.
  - Ruby Nash: 4 lines.
  - Deputy Beagle: 4 lines.
  - Barks switch between day and night on GameHour.
  - **Passing caravan trader** (light scripting): a vanilla trader NPC type spawned near the Mojave Express. It's enable-parented to the Iron Tin flag and wanders between Nash's porch and Vikki and Vance. It has your 4 lines (Road Safety, Chem & Booze Ban, Curfew / Moving On, Legion Parallel) as conditioned greeting and idle barks.
  - **Merchant bark:** one new line for the Vikki and Vance or Mojave Express merchant saying caravan traffic feels safer, but nobody stays past dark to spend caps.
  - **Tidier town (no scripting):** two sets of clutter references along Slim's patrol route, both enable-parented to one marker that the Iron Tin stage turns on.
    - The marker disables vanilla clutter: our plugin overrides the empty whiskey bottles, Jet inhalers and trash piles near the boardwalk to set the marker as their opposite-enable parent. This is a light vanilla-ref override, done only for the refs on his route.
    - The marker also enables a few new props: a swept-ash pile and a neat "CURFEW AT SUNDOWN" sign (a vanilla sign mesh with a recolored text texture).
- **Sheriff Slim's "summary justice" encounters.** Active only after "Law of the Iron Tin".
  - **Spawns.**
    - A Primm controller quest rolls a chance (default 25%) each in-game hour while you're in Primm's cells.
    - On a hit, it spawns 2–3 low-level thugs or Powder Gangers at a town-edge marker (highway or overpass side). There's a cooldown of 24 in-game hours.
    - Each spawn uses a leveled list of vanilla Powder Ganger and thug NPCs.
  - **Factions.**
    - The spawns are in a custom faction that's hostile only to Slim's faction, and neutral to you, Primm's residents, and the NCR unless one of them damages the thugs. So you can watch, or join in if you want.
    - The spawn marker sits slightly off the main town path, away from the NCR overpass camp, so residents and troopers don't get pulled into the crossfire or steal Slim's kills.
  - **Slim.** He gets a laser weapon and the combat barks from your doc ("Lawless element detected! Yee-haw—commencin' public execution!", plus the damage and kill barks).
  - **Ash piles.** Every kill Slim makes turns to ash. A JIP OnDeath handler checks that the killer is Slim and applies the vanilla laser-disintegration critical effect, then plays "Violation resolved. Please sweep the ashes off the boardwalk..."
    - The handler checks for a null killer and for a killer other than Slim, and does nothing in either case.
  - **Comedy.** Some townsfolk grumble about it afterward (Ruby: sweeping ash off the welcome mat).
  - **Safety.**
    - Spawns are tuned weak and Slim gets a health boost, so he always wins.
    - Spawns are skipped during dialogue, combat, or quest scenes in Primm, and before "My Kind of Town" resolves.
    - The spawn chance and cooldown live in globals, so you can tune them live (e.g., `set SPXPrimmSpawnChance to 100` to test).
    - Leftover corpses and ash piles clean up when the cell resets.
- **Quest steering** (Goodsprings, Novac, Boulder City, Omerta, White Glove, McCarran): done only through new dialogue choices that set existing vanilla stages or outcomes. No vanilla quest scripts get rewritten.

### 9. Recolored textures
1. BSArch extracts the base DDS files: duster, Legion armor, knife, repeater, throwing knife, knuckles, tent, ranger armor.
2. Texconv converts them to PNG.
3. A Python script (Pillow, run with `uv run`) tints them by mask: matte black, dark crimson, sun-bleached canvas, charcoal.
4. Texconv converts back to each source file's own format (DXT1 stays DXT1, DXT5 stays DXT5) with mipmaps. The original alpha channel is kept byte-for-byte, so gloss and environment masks stored in the `_d.dds` alpha aren't changed.
5. The files ship in `textures\spx\...` and are applied through TXST alternate textures on each item's model. No mesh edits.

## Engine approximations (stated up front)
FNV can't do a few things in your doc exactly; these are the closest versions:
- **Detection meters filling 25% slower.** No such setting exists. Instead: a Sneak bonus plus a reduced detection sound level while you wear non-faction gear.
- **"Observed for 2s" marking.** Uses a crosshair or VATS lock timer through JIP, not true binocular tracking.
- **VATS DT/inventory reveal.** Shown as a HUD readout, not inside the VATS UI.
- **Vesper's "helmet filter" voice.** Text only, since all new dialogue is silent.

## Build order (each step builds, loads, and is smoke-tested before the next)
1. Project scaffold, text files, and the MO2 "Speculatore" profile.
2. Texture pipeline, plus the silent-voice generator, so every dialogue line added later is readable at the first in-game test.
3. Items: armor, weapons, ammo, recipes.
4. Trait and perks.
5. Notes and the Field Satchel.
6. Tent, grave, and the start quest.
7. Dead-drops and the Recall Dispatch.
8. Contracts quest.
9. Vesper.
10. Vanilla NPC dialogue.
11. Finale and Primus Speculator.
12. Full playthrough smoke test.

## Verification
- **Static checks.**
  - xEdit "Check for Errors" returns zero errors on the ESP.
  - GECK Recompile All finishes with no compile errors (Extender popups are on).
  - `nvse.log` shows no script errors at load.
- **Start test.** New game in the Speculatore profile:
  - The intro is skipped.
  - The creation menus run.
  - You wake in the tent with the kit, see the message, and have Legion "Accepted" and NCR Neutral (checked on the Pip-Boy reputation page).
  - The main quest objective points to Primm.
- **Item tests.**
  - Every item and recipe spawns with `player.additem` and matches the stats tables.
  - Subsonic ammo crafts and breaks down at a reloading bench.
  - Textures show in game, with no purple or missing textures.
- **Caches and contracts.**
  - Each cache is reachable with `coc` or `moveto` and has the right contents.
  - Each contract completes cleanly and sloppily in a test save (targets killed with `kill` and console stealth tests). Payouts and notes match the tables.
- **Dialogue.**
  - Each reactive line fires with the ring or cuirass on and doesn't fire without them.
  - Every new subtitle stays on screen long enough to read.
  - Vanilla quests (Ain't That a Kick, Ring-a-Ding-Ding, Render Unto Caesar, Arizona Killer) still complete.
- **Cover mechanics.**
  - Duster masking: with Vilified NCR, walk into a camp wearing the duster and nobody attacks. Take it off and they attack. Shoot a trooper while wearing it and the masking drops.
  - Save and load while masked, then confirm reputation restores exactly.
  - Guard dogs at McCarran with and without Animal Friend.
- **Goodsprings quests.** Ghost Town Gunfight and Victor's and Easy Pete's routines still play out around the tent.
- **Hot Reload.** Edit one quest script's `.gek` file while the game runs and confirm the change applies without a restart.
- **Safety.** Your existing Vanilla Plus profile and saves stay untouched. Every write to the MO2 config is backed up first.
