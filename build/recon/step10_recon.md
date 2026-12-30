# Step 10 recon (FalloutNV.esm, vanilla). All IDs 8 hex. Source tools: esm_scan / esm_refs refs|src|full + a small QUST/INFO dumper.

## 1. NPC base / placed refs
| Who | Base EDID (FormID) | Placed ref EDID (FormID) | Source |
|---|---|---|---|
| Doc Mitchell | NPC_ DocMitchell 00104C0C | DocMitchellREF 00104C0F (cell GSDocMitchellHouse) | esm_scan, refs |
| Sunny Smiles | NPC_ GSSunnySmiles 00104E84 | SunnyRef 00104E85 (GSProspectorSaloonInterior) | refs |
| Cheyenne | CREA GSCheyenne 0010588D | CheyenneREF 0010588E | refs |
| Aurelius of Phoenix | NPC_ NVCCAurelius 0012B512 | NVCCAureliusREF 0012D6E2 (exterior, Cottonwood Cove) | refs |
| Cursor Lucullus | NPC_ NVCCLucullus 0012B515 | VCCLucullusREF 0012FCB4 (exterior) | refs |
| Lucius (Fort) | NPC_ FortLucius 0011FC9D | FortLuciusRef 0011FC9E (cell 0013C715, The Fort) | refs |
| Caesar | NPC_ FortCaesar 00121FEF | FortCaesarRef 00121FF0 (cell 0013C715) | refs |
| Cato Hostilius | NPC_ VHDCatoHostilius 0013F371 | VHDCatoHostiliusREF 0013F372 (exterior, Hoover Dam area) | refs |
| Capt. Curtis | NPC_ CaptainCurtis 000E8994 | CaptainCurtisREF 000F6283 (cell CampMCTermInt02) | refs |
| Benny (Tops) | NPC_ Benny 00101C9B | BennyREF 00101CA0 (cell TOPSCasino) | refs |
| Benny (Fort, live/captive) | NPC_ VFortBenny 001344BE | VFortBennyRef 001344BF (cell 0013C715) | refs |
| Benny (Fort, crucified variant) | NPC_ VFortBennyCrucified 001630CD | (not traced) | scan |
| Primm Slim | CREA PrimmSlim 000E2886 (a robot CREA) | PrimmSlimREF 000E288C (cell VikkiAndVance) | refs |
| Johnson Nash | NPC_ PrimmJohnsonNash 000DA729 | PrimmJohnsonNashRef 000E2882 (cell VikkiAndVance) | refs |
| Ruby Nash | NPC_ PrimmRubyNash 000E2881 | PrimmRubyNashRef 000E2883 (cell VikkiAndVance) | refs |
| Deputy Beagle | NPC_ PrimmDeputy 000D7F57 | PrimmDeputyRef 000D7F59 (starts captive in cell BisonSteve01) | refs |
| President Kimball | NPC_ VHDKimball 0013002D | VHDKimballREF 0012FCD2 (exterior grid 16,4) | refs |

Notes: ref signatures (REFR vs ACHR) are not printed by esm_refs; all above are the placed actor refs. Also Fort guard bases: FortBennyGuard 001630C6 (Praetorian Guard, ref FortBennyGuardRef), FortCaesarTentGuard 00157370 (Praetorian Guard).

### Praetorian guard factions (GetInFaction candidates)
No dedicated "Praetorian" FACT exists (FortCaesarTentGuard / FortBennyGuard SNAM lists). Usable factions on them:
- vCaesarsLegionTheFortFaction 00154418 ("Caesar's Legion - The Fort"), best "at the Fort" faction. Both guard bases carry it (SNAM 18441500).
- VCaesarsLegionFaction 000EE68A (generic Legion; also on Caesar and Lucius).
- vCaesarsLegionMilitaryOfficerDialogueFaction 001425A8 and vCaesarsLegionMilitaryDialogueFaction 00137BB7 (dialogue factions).
- UNCERTAIN: I did not verify Fort Praetorians placed refs carry other per-ref factions.

### Merchants
- Vikki and Vance Casino (cell VikkiAndVance 000D7845) NPC bases: PrimmCashier 001629D3 ("Vikki And Vance Cashier"), PrimmDealer00Template 001629D6, PrimmDealer02..05 001629D8..001629DB, VikkiAndVanceFloorManager 001629D7 (ref VikkiAndVanceFloorManagerREF 00162C1C). Cashier/dealers are named by role; UNCERTAIN which actually have a barter/vendor setup (not checked). Cashier ref 001629D4 (unnamed), dealers refs 00162C1B..00162C20. Also in cell: Slim, Nashes, VickyVanceExNCR1-4 (Thugs).
- Mojave Express in Primm: NOT an NPC vendor. It is a container, CONT vMojaveExpressBox, ref vMEPrimmREF1 00175A83 in cell PrimmNashResidence 000D70E2 (Johnson/Ruby Nash home); control quest vMojaveExpressControl 0015F232, control box vMEControlBox 0015F50C. The human at the Primm Mojave Express is Johnson Nash (base 000DA729) / Ruby Nash (000E2881). UNCERTAIN as to who exactly the mod should treat as merchant; PrimmJohnsonNash also has a PNAM/vendor-looking template.
- Other Primm bases: Primm Resident Male1-4/Female1-3, PrimmTyrone 000E7C1B, PrimmSergeantLee 000E5299.

## 2. My Kind of Town (Primm sheriff)
- Quest: QUST nVPrimmDeputyConv 000DA115 ("My Kind Of Town"). Quest script SCPT PrimmDeputyQuestScript 000DA107.
- Quest vars (script comments): BeagleCaptured (0 captured, 1 freed leaving, 2 free in Primm, 3 player agreed to find sheriff, 4 sheriff found, 5 sheriff died, 6 died and replaced), NCRSheriffState, MeyerSheriffState, PrimmSlimSheriffState (0 none, 1 Slim sheriff, 2 Slim sheriff dead), iTownState.
- Stages (INDX): 20 spoke to Johnson, 25 Rescued Beagle, 26 agreed to find new sheriff, 30 found candidate, 35 petition signed / Eddie dealt with, 45 sheriff arrived, 100 all candidates dead, 110 NCR McGee sheriff, 120 Meyers sheriff, **130 "You reprogrammed Primm Slim to act as Sheriff of Primm"**.
- Slim became sheriff, exactly: stage 130 result script: `set nvPrimmDeputyConv.BeagleCaptured to 4`, `set nvPrimmDeputyConv.PrimmSlimSheriffState to 1`, `primmslimref.resetai`, `set nvprimmdeputyconv.iTownState to 1`, `set nVPrimmDeputyConv.PrimmState to 4`, `completeallobjectives`, `set VStoryEventPrimm to 1`, `set VStoryEventPrimmSheriff to 3` (3 = Slim; 1 = NCR, 2 = Meyers per VMQEndStatesQuestScript 00156760 comments). Detect with `GetStage nVPrimmDeputyConv >= 130` / `GetStageDone nVPrimmDeputyConv 130` or `nVPrimmDeputyConv.PrimmSlimSheriffState == 1`.
- Where set: dialogue INFO 000EC078 (Science option) and INFO 00173886 (items option) both run `set ...BeagleCaptured to 4; set ...PrimmSlimSheriffState to 1; PrimmDeadSheriffWifeRef.disable; PrimmDeadSheriffRef.disable; setStage nvPrimmDeputyConv, 130; rewardxp 30`.
- Reprogramming mechanism: NO holotape. It is a dialogue choice with Slim (INFO conditions): requires BeagleCaptured == 3 and speaker PrimmSlim (GetIsID 000E2886), then either:
  - INFO 000EC078: "[SUCCEEDED]" Science >= 30 (CTDA func 14 GetActorValue, AV 0x28 = Science). Prompt text: `<Reprogram Primm Slim to serve as Primm's Sheriff.>`
  - INFO 00173886: needs 3 FissionBattery (func 47 GetItemCount 00033BC6) + 4 Conductor (00022102), removes them. Prompt: `<... using 3 fission batteries and 4 conductors.>`
- Related: NOTE VanceGunNote1 000E2C95 "Primm Slim Corrupted Memory Block" (Vance's Gun quest nVPrimmVanceGun 000E2891, var bMetPrimmSlim) is flavor, not the reprogram.
- Slim dying: PrimmSlimSCRIPT 00163BF1.

## 3. I Put a Spell on You (McCarran)
- Quest: QUST VMS08 000E790F. IMPORTANT: it has only INDX 255; the quest is driven by OBJECTIVES (QOBJ) and quest vars set in scripts/dialogue, not stages. Use GetObjectiveDisplayed/Completed and VMS08.* vars.
- (a) Learning Curtis is the Legion spy: 
  - Objective 35 "Eavesdrop on the radio transmission": displayed by INFO 000F6269; completed by INFO 000F626A (`if VMS08.bPlayerInTower: SetObjectiveCompleted VMS08 35 1; SetObjectiveDisplayed VMS08 40 1`). Radio lines driven by VMcCarranLupaTalkerSCRIPT 000F6273 (VMS08.nCurrentRadioLine).
  - Curtis admits it in dialogue: INFO 000F525A `set VMS08.bCurtisAdmittedCL to 1; SetObjectiveCompleted VMS08 53 1` (obj 53 "assist Curtis in operation").
  - INFO 0013A692 `set VMS08.bHeardAboutCurtis to 1`. Legion-branch flag: INFO 000F5257 `set VMS08.bCLBranch to 1` (takes the bomb from the trash can, obj 55/60).
  - Best "knows" test: `GetObjectiveCompleted VMS08 35` or `VMS08.bCurtisAdmittedCL == 1`.
- (b) Curtis at the tower confrontation: objective 30 "Investigate ... control tower" (completed by VMS08CurtisAmbushTriggerSCRIPT 000FD11A when `VMS08.bCurtisInTower && VMS08.bCurtisAmbush`, which sets `VMS08.bAmbushTriggered to 1` and `SetObjectiveCompleted VMS08 30 1`; bCurtisAmbush set by INFO 000F5252 and INFO 000FF284). Curtis ref CaptainCurtisREF 000F6283; trigger vars bCurtisInTower (VMcCarranControlTowerTriggerSCRIPT 000F6271), bPlayerDetected. Control tower terminal script VMS08TowerLogsTerminalSCRIPT 00164BE8 (`bCheckedTerminal`). Objective 20 (ask around) completed + objective 30 displayed by INFO 00156758 (gives VMS08ControlTowerKey, `bLearnedAboutTower`).
- (c) Monorail sabotage outcome (Legion side): 
  - Plant VMS08Charge in vent (VMS08BombVentSCRIPT 000F8290: obj 70 complete, 80 displayed), get off the train: VMS08TrainExitTriggerSCRIPT 000F8291 sets `VMS08.bMonorailDestroyed to 1`, completes obj 80, `StartQuest VMS08Timer`.
  - Global: `VStoryEventMonorailDestroyed` GLOB 00124B1F = 1 (set in 000F8291). VMS08TimerSCRIPT 00161899 advances it to 2 after 3 days. 0 = not destroyed (ending-slide INFOs 0013A14E/0013A132/0013A150 for 0/1/2).
  - NCR path: defuse bomb `VMS08.bMonorailDefused = 1` (obj 40 complete, obj 50 report to Hsu). `VMS08.bPlayerTooLate` if left too late. Quest outcomes: bFailedToConvinceHsu, bPlayerKilledCurtis (VMcCarranCurtisSCRIPT 000F6274), bPlayerKilledHsu (VMcCarranHsuSCRIPT 000F6275), bReportedCurtisOutcome, bPlantedEvidence (obj 90), obj 100/110 frame Crenshaw / return to Curtis.
  - Quest done: CompleteQuest VMS08 via INFO 000F5255/000F525C/000EFB6C/000FC95C.

## 4. Benny / The Tops
- Quest VMQTops 0011345D ("Ring-a-Ding-Ding!"). Also vDialogueBenny 001194B8, VDialogueTops 00128588, Benny script BennySCRIPT 0011A0C0 (base 00101C9B), TopsInteriorDoorScript 001287E4, VTopsIntroTrigger VTopsBennyIntroTriggerSCRIPT 001190A3.
- Stages: 5 look for shooter; 10 confront Benny at Tops (set by VTopsBennyIntroTrigger 001190A3, INFO 00153A2D); 15 search suite while Swank distracts; 18 assassinate Benny; **20 "Benny wants to talk. Go up to the Presidential Suite"** (set by INFO 0011984B/0011985F/00119841/00147834 = Benny invites to suite); **30 ambush in suite** (VTopsAmbushTriggerSCRIPT 0006919D, INFO 00147808); **40 "Find out where Benny went"** (Benny fled: TopsInteriorDoorScript / VTopsAmbushThug); 41/42 kill Benny, **42 "Kill Benny"** (VTopsBennysSuiteTriggerSCRIPT 001197B8, TopsInteriorDoorScript); **43 recover chip from body** (BennySCRIPT 0011A0C0 OnDeath); 45 Benny disappeared, see House (VTopsBennysPassageTriggerSCRIPT 0013F5B3); 46 get to Benny at Caesar's camp (UNCERTAIN: no setter found by regex); 50 chip regained; 60 search room; 70 inform House; 80 complete (VPlatinumChipSCRIPT 0011750A, VMQTopsScript 00115F03, INFO 001164E6/0015FF30).
- Globals (all GLOB): VStoryEventBennySeen 00118AC1 (1 intro trigger, 2 invited/seen), VStoryEventBennyFled 00118AC3 (=1 set in TopsInteriorDoorScript when Benny flees, and VTopsAmbushTriggerSCRIPT; `VMQTops.BennyFleeing`), VStoryEventBennyKilledCasino 00118ABD (=1 in BennySCRIPT when killed at Tops), VStoryEventBennyKilledFort 00118AC8, VStoryEventBennyFinalFate 001639C5 (1 killed at Fort by VFortBennyScript; 3 = FortCaesarTentExitTriggerScript), VStoryChipOwner 00118AC4, VStoryEventSurvivedTrap, VStoryState 00118ABC.
- Benny to the Fort (Legion path): when BennyFled==1 the door script does `BennyREF.Disable; VFortBennyREF.Enable`. FortArrivalTriggerScript 00131F99: on first arrival with `VStoryEventBennyFled == 1`, enables VFortBennyRef 001344BF + FortBennyGuardRef, gives Caesar the VPlatinumChip, `VStoryChipOwner to 3`. Fort Benny death: `VStoryEventBennyKilledFort to 1`, `VStoryEventBennyFinalFate to 1`, completes VMQ02 obj 8 ("Deal with Benny") / shows obj 9 (if not allowed: SetStage VMQ02 110 fail). VFreeformTheFort.BennyCrucified restrains him (VFortBennyScript 001344C0); VMS34.FightingBenny frees him. Detect "Benny brought to Fort alive": `VStoryEventBennyFled == 1` and `VFortBennyRef` not dead / not disabled. Detect "Benny dead in suite/Tops": `VStoryEventBennyKilledCasino == 1`.

## 5. Caesar / Render Unto Caesar
- Quest VMQ02 00129D14 ("Render Unto Caesar"), script VMQ02QuestScript 00129D15. Dialogue quest VDialogueCaesar 001227A1 (var vaultquest).
- Stage 1 travel to Fort (dialogue INFO 00131F76, 00154396); stage 2 "Meet with Caesar" (set on arrival: FortArrivalTriggerScript 00131F99); **stage 3 = Caesar first meets player** (INFO 00152A12/00152A14/00152A16 do `SetStage VMQ02 3; set VStoryEventCaesarMeetsPlayer to 1`; stage 3 result also sets the global).
- GLOB VStoryEventCaesarMeetsPlayer 00124A5E; VStoryEventChipTurnedIn 00120F2E (=1 INFO 00120EFF/00120F0E/00120F26).
- Bunker/Securitron vault handoff: Caesar dialogue INFO 0014460F, 0014460E (and INFO 00152A06) take chip from FortCaesarRef then give it to player: `SetStage VMQ02 5; setobjectivedisplayed VMQ02 5 1; set vdialoguecaesar.vaultquest to 2; player.additem vplatinumchip 1` (00152A06 also `set VStoryChipOwner to 1`). **Stage 5** = "Destroy Securitron Vault power regulators" (objective 5, Demolish Mr. House's bunker). Stage 7 = "Return to Caesar" (SecuritronVaultExplodeQuestScript 00165E64, SVMainConsoleScript 0012AF29). Stage 10 kill House, 15 tell Caesar. Stage 100 complete, **110 failed** (fights Legion, FortLegionary/Praetorian scripts; removes chip from Caesar, enemy VCaesarsLegionFaction).
- GLOB VStoryEventSecuritronsFort 00132F3C: 1 vault used (SVMainConsoleScript), 2 vault exploded/House forced (SecuritronVaultExplodeQuestScript).
- Platinum Chip item: MISC VPlatinumChip 001164FB ("The Platinum Chip"); a MISC VPlatinumChipDUPLICATE000 0011678E ("Platinum Chip", unused-ish).
- Caesar also referenced: VStoryEventCaesarKilled 00124B1D (1/2, set by FortCaesarScript 00137622).

## 6. Kimball dead
- Ref: VHDKimballREF 0012FCD2 (base VHDKimball 0013002D). Script VHDKimballScript 0013259F: OnDeath sets `VMQ03a.bKimballDead to 1` (first death) and, `if GetQR VMQ03b`, VStoryEventKimballAssassination to 4 only when the PLAYER dies (OnDeath Player block).
- Best checks: `VHDKimballREF.GetDead`, or `GetStageDone VMQ03b 100` (quest done: "President killed"), or global VStoryEventKimballAssassination GLOB 00124B1E: 0 none, 1 NCR/other, 2 failed (detected), 3 success undetected, 4 success detected, 5 failed undetected (stage 100 sets 3 or 4 by VMQ03b.bPlayerDetected; fail stages 110/115/120 set 2 or 5; ElDoradoReactorSCRIPT 00129109 sets 3 elsewhere). Other: `VMQ03a.bKimballDead`. Legion obj 100/101/110/111 in VMQ02 (return to Caesar/Lucius after assassination).

## 7. Arizona Killer (VMQ03b)
- QUST VMQ03b 00131F09 "Arizona Killer" (Legion quest, assassinate Kimball at Hoover Dam; related VHDKimballSpeech 00130C78, VMQNCRFail). 
- Starts: dialogue with Caesar/Lucius sets `SetStage VMQ03b 10` (INFO 00144607 Caesar: "Go to Cato Hostilius", INFO 00162B54/55/56 Lucius variant, INFO 00144607 conditions VMQ02 stage 3/5/6; also VHDAssassinationConsoleScript 001356A3 `StartQuest VMQ03b; SetStage VMQ03b 10` and enables Cato). Stage 10: `StartQuest VHDKimballSpeech`, objective 10 (rendezvous with Cato), VMQNCRFail.iObjTrack to 3 (NCR questline fails). Stage 20 = player ready: locks doors, objective 20. Stage 100 done, 110 President escaped, 115 Cato dead, 120 no-show/timeout (VHDCatoHostiliusSCRIPT 001401EA sets 115/120), 200 failed. So "mines removed once Arizona Killer starts" is consistent with `GetStageDone VMQ03b 10` / `GetQuestRunning VMQ03b`.
- UNCERTAIN: the quest start flag itself; I did not see a plain `StartQuest VMQ03b` from dialogue (only SetStage 10, which starts it), so use `GetStageDone VMQ03b 10`.

## 8. Dialogue topics (DIAL, base-game low FormIDs)
- GREETING 000000C8 (EDID GREETING; FULL "GREETING") confirmed.
- HELLO 000000D2 (EDID HELLO; FULL "Hello") confirmed.
- GOODBYE 000000D4 (EDID GOODBYE; FULL "Goodbye.").
- IdleChatter 000000D5 (EDID IdleChatter; FULL "Idle") confirmed.
- ATTACK: EDID "Attack" 000000DC (FULL "Attack").
- HIT: EDID "Hit" 000000DD (FULL "Hit").
- Others seen: Flee 000000DE, Assault 000000E4, AssaultNoCrime 000000E7, Death 000000EF, AlertToCombat 000000F3, AlertToNormal 000000F5, LostToNormal 000000F8, LostToCombat 000000F9, AlertIdle 00000104, LostIdle 00000107, ObserveCombat 0000011A, HelloResponse 0004D54B, DeathResponse 0001FB51, FleeResponse 00028D33.
- Source: esm_scan DIAL.

## Misc
- GetInFaction targets: Praetorian guards via vCaesarsLegionTheFortFaction 00154418; NCR via NCRFactionNV 000A46E7.
- FNV skill AV codes used above: Science = 40 (0x28), so INFO 000EC078's `GetActorValue 0x28 >= 30` is Science 30.
