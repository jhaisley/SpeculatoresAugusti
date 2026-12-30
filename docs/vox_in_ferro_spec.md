# Implementation Spec: `Vox in Ferro` ("The Voice in Iron")
(Saved verbatim as received on 2026-12-27. Build decisions and deviations are in the plan summary at the end.)

**Parent Mod:** `SpeculatoresAugusti.esp` (*Fallout: New Vegas*, xNVSE 6.4.5, JIP LN, JohnnyGuitar, ShowOff, GECK Extender 0.53)
**Project Root:** `D:\dev\fnv\SpeculatoresAugusti\`
**Dialogue Standard:** Silent with subtitles only. Generate duration-matched silent `.ogg`/`.mp3` stubs from `text\vox_in_ferro.md` via `ffmpeg` so subtitles do not auto-skip.

---

## 1. Overview & Prerequisites
Rather than destroying Hidden Valley during *Render Unto Caesar*, the player exploits **Elder Hardin's** paranoia to isolate him inside an exterior command bunker, eliminates him quietly, installs a permanently helmeted Legion *frumentarius* (**Decanus Verus**) posing as Hardin via a **Proclamation Terminal**, swaps the surface guards into subtly Legion-styled "Mourning Steel" power armor, and consolidates the bunker's senior officers via Kill, Frame, or Compromise paths.

**Entry Conditions (`SPXBoSTurn`):**
1. Vanilla *Still in the Dark* completed with **Head Paladin Hardin** replacing McNamara.
2. Player possesses the **Signet Ring of Augustus** (`SPXSignetRing`).
3. Trigger: Coded *Vox* dispatch slipped to the player via dead-drop or Courier delivery once Hardin ascends.

**Compatibility Rules:**
- Do **not** rewrite vanilla *Still in the Dark*, *Render Unto Caesar*, or Hidden Valley quest scripts.
- Read existing vanilla quest/stage flags and layer new `INFO`s, `REFR`s, and `SPXBoSTurn` controller logic on top.
- Reuse the existing JIP `OnDeath` + 10-second delayed validation helper (checking NCR/BoS infamy delta, prior/post combat state, and detection) for all clean-kill objectives.

---

## 2. Worldspace & Exterior Bunker Setup
Select one unoccupied **Hidden Valley exterior surface bunker** (e.g., the north bunker). Clear any stray bark scorpions or random NCR encounter triggers in xEdit. Leave the main L1/L2 bunker untouched except for new props and reactive `INFO`s.

- **Enable Parent 1 — `SPXBoSBuildPhase1` (Construction, Days 1–4):**
  - Sandbags, portable floodlights, hazard barricades, ambient welding/generator sound loop.
  - Standard Hidden Valley paladins in standard **T-45d/T-51b** armor blocking the grate.
  - Warning barks: *"Security retrofit by Elder's decree. Back to the main bunker."*
- **Enable Parent 2 — `SPXBoSBuildPhase2` (Active Command Bunker, Day 4+):**
  - Construction clutter disables; replaced by a reinforced blast door, **`SPXBoSProcTerm`** (Proclamation Terminal) bolted beside the hatch, and **2–3 Elder's Honor Guard** NPCs (`SPXHonorGuard01`–`03`) plus an optional perimeter patrol.
  - Interior cell houses the locked command room, footlocker for Legion-routed drops, sealed back alcove, and the Elder's desk (initially occupied by the real Hardin for the swap, then **`SPXHardinImpostor`**).
- **Construction Timer:**
  - Global float `fSPXBuildCompleteDay` set to `GameDaysPassed + 4` when Hardin agrees to relocate.
  - Poll in `SPXBoSTurn` quest script: when `GameDaysPassed >= fSPXBuildCompleteDay`, disable `SPXBoSBuildPhase1` and enable `SPXBoSBuildPhase2`.

---

## 3. Custom Assets & `TXST` Recolor Pipeline
Use the existing Python (`uv` + Pillow) + `Texconv` + `TXST` pipeline (`textures\spx\bos\`). **No mesh edits.** Preserve each source diffuse DDS file's original compression format (`DXT1` vs. `DXT5`) to avoid VRAM bloat or broken alpha masks.

| EditorID | Base Model | Texture / Visual Changes | Assignment |
| :--- | :--- | :--- | :--- |
| `SPXHonorGuardArmor` + `SPXHonorGuardHelmet` | Vanilla T-45d or T-51b Power Armor | Matte soot-darkened iron base; narrow weathered dark-crimson stripe on left pauldron and chest collar; tarnished bronze rivets/vents; smoked amber-red visor. | Swapped onto `SPXHonorGuard01`–`03` **after** Stage 60 (off-screen). |
| `SPXElderHardinArmor` + `SPXElderHardinHelmet` | Same base as Honor Guard | Same darkened iron, elevated with broader dark-crimson collar band and tarnished bronze crest/trim along helmet ridge. Heavy amber-red visor obscures eyes completely. | Permanently equipped on `SPXHardinImpostor` inside command bunker. |

---

## 4. Quest Items & Notes
| EditorID | Name | Location / Source | Exact Text / Purpose |
| :--- | :--- | :--- | :--- |
| `SPXNoteVoxBoSBrief` | *Coded Dispatch: Iron Voice* | Dead-drop / courier after Hardin ascends | Starts `SPXBoSTurn` Stage 10. Orders the Taggart pretext to isolate Hardin. |
| `SPXNoteSchulerFrame` | *Torn Note — "L.S. / Audit"* | Planted by player in **Senior Scribe Linda Schuler's** footlocker (L2) | Forged note blaming Schuler for poisoning Taggart's 21:00 tea to seize L2 succession (full text in Section 7). |
| `SPXPropPoisonVial` | *Unlabeled Amber Vial (Empty)* | Planted alongside `SPXNoteSchulerFrame` | Visual/prop reinforcement (*"Residue smells faintly bitter—consistent with a concentrated cardiac toxin from the medical stores."*). |

---

## 5. Quest Stages & Flow (`SPXBoSTurn`)

### Act I — The Pretext (Stages 10–35)
- **Stage 10 (Briefing):** Read `SPXNoteVoxBoSBrief`. Objective: *Eliminate Head Scribe Lars Taggart cleanly inside Hidden Valley L2.*
- **Stage 20 (Murder):** Verify Taggart killed cleanly via JIP `OnDeath` + 10-second delayed check (no witnesses, no alarms, no BoS infamy spike). Objective: *Plant the forged note and empty vial in Senior Scribe Linda Schuler's footlocker.*
- **Stage 30 (Frame Job):** Detect `SPXNoteSchulerFrame` + `SPXPropPoisonVial` placed inside Schuler's L2 footlocker. Objective: *Speak to Elder Hardin about the threat inside L2.*
- **Stage 35 (Convince Hardin to Relocate):** Player talks the real **Elder Hardin** into isolating himself inside the north surface bunker for his own safety. Three dialogue paths:
  1. **Evidence Only (no skill check):** Hand over the forged trail pointing to Schuler.
  2. **`[Speech 65]`:** Argue that Taggart died behind a full watch and Hardin needs a single-entrance surface bunker ruled by terminal.
  3. **`[Inquisitor's Gaze]`:** Leverage Ramos's lingering McNamara loyalty to convince Hardin L2 is unsafe.
  - **Result:** Sets `fSPXBuildCompleteDay = GameDaysPassed + 4`, enables `SPXBoSBuildPhase1`, advances to Stage 40.

### Act II — Relocation, Usurpation & Armor Swap (Stages 40–65)
- **Stage 40 (Construction Delay):** Objective: *Return to Hidden Valley once the Elder's command bunker is complete (4 days).*
- **Stage 50 (Infiltrate & Replace):** Once `GameDaysPassed >= fSPXBuildCompleteDay`, disable `SPXBoSBuildPhase1` and enable `SPXBoSBuildPhase2`. Guards are **still in standard T-45d/T-51b armor** at this point. Player enters using `SPXSignetRing` or *Vox*'s clearance phrase. Inside, cleanly kill the real Elder Hardin (`Disable` after clean kill check) and enable/seat **`SPXHardinImpostor`** (**Decanus Verus**) wearing `SPXElderHardinArmor` + `SPXElderHardinHelmet`.
- **Stage 60 (First Decree):** Enable Decree 01 on `SPXBoSProcTerm` explaining the lockdown and why the Elder now wears combat plate inside his quarters.
- **Stage 65 (Honor Guard Armor Swap — Off-Screen):** Trigger once when `player.GetInCell SPXHiddenValleyCommandBunker == 0` (or after a 24h exterior delay) post-Stage 60 so NPCs do not glitch/strip in the active cell:
  ```geck
  ; Repeat for SPXHonorGuard01, SPXHonorGuard02, SPXHonorGuard03
  SPXHonorGuard01.RemoveItem PowerArmorT45d 1 1
  SPXHonorGuard01.RemoveItem PowerArmorHelmetT45d 1 1
  SPXHonorGuard01.AddItem SPXHonorGuardArmor 1 1
  SPXHonorGuard01.AddItem SPXHonorGuardHelmet 1 1
  SPXHonorGuard01.EquipItem SPXHonorGuardArmor 1 1
  SPXHonorGuard01.EquipItem SPXHonorGuardHelmet 1 1
  ```
  - Unlock Decree 02 (MOURNING STEEL) on `SPXBoSProcTerm` justifying the darkened iron + crimson livery in-universe.

### Act III — Turning the Bunker Leadership (Stages 70–85)
Track via global short `SPXBoSLeadersTurned` (0–4) and per-officer NX vars or globals (1 = Killed, 2 = Framed, 3 = Compromised). Require at least 3 of 4 turned to reach Stage 100.

| Officer (Vanilla Role) | Kill (Clean Takedown) | Frame (Bunker Purge) | Compromise (Keep Useful) |
|---|---|---|---|
| Senior Paladin Ramos (L1 Security & Door) | Silent ambush on watch; swap keycard for Legion sleeper code. | Plant McNamara-era letters framing him for a second coup. | [Speech 65] / [Inquisitor's Gaze]: Convince him obeying sealed orders prevents civil war. |
| Senior Scribe Linda Schuler (Medical / Acting Head) | Silent kill in med-bay before she investigates Taggart. | Leave her framed for Taggart's murder (detained/stripped of rank). | Leverage Check: Clear her name and give her Taggart's title in exchange for silence. |
| Senior Knight Lorenzo (L2 Engineering / Armory) | Quiet kill in workshop if he resists weapon rationing. | Plant altered requisition logs accusing him of skimming laser cells for NCR. | [Repair 60] / Parts Drop: Deliver pristine pre-war parts from a Legion drop. |
| Scribe Ibsen (L2 Terminals / Comms) | Silence if he flags routing anomalies in `SPXBoSProcTerm`. | Blame him for a "data leak" exposing Hidden Valley patrols. | [Science 65]: Lock his terminal to read-only under a "counter-intelligence directive." |

### Act IV — Resolution & Hoover Dam Payoff (Stage 100)
- **Trigger:** `SPXBoSLeadersTurned >= 3`.
- Unlock Decree 03 (AUSTERITY & CIPHER) and Decree 04 (THE WESTERN ROAD) on `SPXBoSProcTerm`.
- **Main Bunker Reactivity:** Generic paladins give terse, disciplined barks ("The Elder is reviewing strategic ciphers. Take your orders from the terminal."). Honor Guard stay permanently posted outside the hatch.
- **Hoover Dam / Arizona Killer:** Hidden Valley never reinforces the NCR. Optional Long 15 diversionary raid flavor triggered by Decree 04.
- **Reward:** Unique praise lines from Lucius and Caesar acknowledging the puppet bunker (no C-4 required), Denarii/Aurei payout, and optional loot access to `SPXElderHardinHelmet` only if the player destroys the bunker later.

## 6. Key Records Summary
- **Quests:** `SPXBoSTurn`
- **Globals:** `fSPXBuildCompleteDay` (float), `SPXBoSLeadersTurned` (short), `SPXBoSGuardSwapped` (short)
- **Per-Officer Tracking (Globals or NX Vars):** `SPXBoSRamosState`, `SPXBoSSchulerState`, `SPXBoSLorenzoState`, `SPXBoSIbsenState` (0 = Untouched, 1 = Killed, 2 = Framed, 3 = Compromised)
- **Markers:** `SPXBoSBuildPhase1`, `SPXBoSBuildPhase2`
- **NPCs:** `SPXHardinImpostor` (Decanus Verus, permanently helmeted), `SPXHonorGuard01`–`03`
- **Terminal:** `SPXBoSProcTerm` (4 stage-conditioned entries)
- **Apparel & TXST:** `SPXHonorGuardArmor`, `SPXHonorGuardHelmet`, `SPXElderHardinArmor`, `SPXElderHardinHelmet` + matching `TXST` records
- **Notes / Props:** `SPXNoteVoxBoSBrief`, `SPXNoteSchulerFrame`, `SPXPropPoisonVial`

## 7. Ready-to-Paste In-Universe Text
The forged note, Hardin's Stage 35 line, Decrees 01-04 and the Honor Guard barks are kept verbatim in
`text/vox_in_ferro.md` and `data/dialogue/vox_in_ferro.yaml` (the lines there not marked NEW).

## 8. Build & Verification Checklist
- xEdit Pascal Pass (`build_all.fnvpas`): Generate all records listed in Section 6 (copy/symlink script into xEdit's `Edit Scripts\` directory before running headless).
- Textures: Run `uv` Python recolor script + `Texconv` to generate `SPXHonorGuardArmor/Helmet` and `SPXElderHardinArmor/Helmet` DDS files under `textures\spx\bos\`, preserving original DDS compression.
- Audio Stubs: Generate duration-matched silent audio files for `text\vox_in_ferro.md`.
- Compile Scripts: Run GECK Extender scoped Recompile All (`sRecompileAllModName=SpeculatoresAugusti.esp`). Zero compile errors in GECK and `nvse.log`.
- In-Game Smoke Test:
  - Complete *Still in the Dark* for Hardin (or advance via console).
  - Kill Taggart cleanly + plant `SPXNoteSchulerFrame` and `SPXPropPoisonVial` in Schuler's footlocker → verify Stage 30.
  - Convince Hardin to relocate → verify `SPXBoSBuildPhase1` enables with standard-armored paladins.
  - Advance `GameDaysPassed` +4 days → verify `SPXBoSBuildPhase2` enables (guards still in standard armor).
  - Enter bunker with `SPXSignetRing`, kill real Hardin cleanly, confirm `SPXHardinImpostor` wears permanently helmeted `SPXElderHardinArmor/Helmet`, and Decree 01 activates.
  - Exit exterior cell (or wait 24h) → verify `SPXHonorGuard01`–`03` swap cleanly to `SPXHonorGuardArmor/Helmet` with no purple/missing textures and Decree 02 activates.
  - Test one Kill, one Frame, and one Compromise path → verify `SPXBoSLeadersTurned >= 3` triggers Stage 100 and unlocks Decrees 03 & 04.

## Build decisions (agreed 2026-12-27)
- Command bunker: vanilla Hidden Valley Bunker 4 (`HiddenValleyBunker4`, the northernmost surface bunker; exterior door at about -16000, 3245) instead of a new interior. It has its own navmesh and no quest content.
- Schuler works in L1's med-bay; the note and vial are planted in her med-bay desk.
- Clean kills reuse the polling judge from the contracts quest (generalized), watching NCR and Brotherhood infamy.
- Scripts compile one by one in the GECK (Recompile All pulls every vanilla script into the plugin).
- Dialogue side effects run through JIP `SetOnDialogTopicEventHandler`, not embedded result scripts.
- Frames: plant the evidence, then order "the Elder" (Decanus Verus) to confine the officer; framed officers are disabled with a message.
- Missing text is drafted and marked NEW for review.
- Hoover Dam scripts are not touched; Decree 04 carries the story.
