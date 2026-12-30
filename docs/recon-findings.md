# Recon findings (from xEdit dumps in build/recon/)

## Tooling
- xEdit headless: `xEdit64.exe -FNV -autoload -script:"<file>.pas" -autoexit` from the xEdit folder runs as "FNVScript".
  - The script must be in `Edit Scripts\` (root).
  - The **Module Selection dialog still appears** despite `-autoload`. Clicking OK (one click, all vanilla ESMs pre-checked) runs the script. During builds I click it with computer use.
  - `-autoexit` doesn't close the window; kill `xEdit64.exe` after the output file appears.
- Without MO2, only vanilla + DLC masters in the real Data folder load (that's fine for recon and for building a vanilla-mastered plugin).

## Confirmed FormIDs
| What | EditorID | FormID |
|---|---|---|
| Intro quest | VCG01 "Ain't That a Kick in the Head" | 00104C1C (script VCG01SCRIPT 00104C00) |
| Main quest start | VMQ01 "They Went That-a-Way" | 000842DD |
| (not the intro) | VMS38 "Bleed Me Dry" | 001348DB |
| Legion rep | RepNVCaesarsLegion | 000F43DD (DATA value 100) |
| NCR rep | RepNVNCR | 000F43DE |
| Animal Friend | AnimalFriend | 00031DB5 |
| Hand Loader | HandLoader | 0016581B |
| Living Anatomy | LivingAnatomy | 00146099 |
| Pip-Boy / glove | PipBoy / PipBoyGlove | 00015038 / 00025B83 |
| Recipe categories | ReloadingBenchRecipes 00153621, CampfireRecipes 0013B2C0, WorkbenchRecipes 0013B2C1, AmmoSubRecipes 0013E44E, BreakdownSubRecipes 00140AB5, AidSubRecipes 0013E119, ChemsSubRecipes 001613CF |

## Base records chosen
| Our item | Base | FormID | Model |
|---|---|---|---|
| Speculator's Duster | NVDLC04ArmorDusterCourier (Lonesome Road "Courier Duster") | 08009253 | (LR) |
| Cuirass | ArmorNVCLPraetorian | 000EE480 | armor\legion\legionPretorian.NIF (script CaesarsLegionFactionOutfitWarningScript gives the faction disguise) |
| Cowl | NVSlaveHat01 scarf (+ goggles TBD) or OutfitWastelandHat03 Biker Goggles | 001370FD / 0009B188 | TBD |
| Pugio | WeapKnifeCombat | 00004326 | Weapons\1HandMelee\CombatKnife.NIF |
| Silentium | WeapNVCowboyRepeater | 0008F21A | weapons\2handrifle\CowboyRepeater.NIF |
| Venenum | WeapNVThrowingKnife | 00161246 | weapons\1handgrenadethrow\Throwingknife.NIF |
| Cestus | WeapSpikedKnuckles | 00004354 | |
| Subsonic ammo | Ammo308 | 0006B53C | |
| Tent | CLSoldiersTent01Low | 00136F85 | architecture\Legion\CL_SoldiersTent01Low.nif |
| Bedroll | NVBedrollR (FURN) | 001347CA | |
| Grave | Grave01a..03e (STAT) / NVOpenGrave0000 | 00105855.. / 0010549F | |

## VCG01 intro sequence (what the start quest must replicate or undo)
Full stage scripts: `build/recon/vcg01_stages.txt`.
- Stage 0: `VictorREF.disable`, controls disabled except looking, `GSDocMitchellHouseIntDoorREF.setDestroyed 1`, removes Pip-Boy + glove.
- Stage 10: `GetPlayerName` (name menu). Stage 17: sex choice (in VCG01SCRIPT). Stage 36: `ShowRaceMenu`.
- SPECIAL: Vigor Tester activator `VCG01VigorTesterREF` (its script opens the SPECIAL menu; need to read it).
- Stage 90: `SetTagSkills 3 1` (tag-skill menu). Stage 102: `ShowTraitMenu`.
- Stage 200: `Set GameHour to 8`, `StopQuest VCG01`, `StartQuest VMQ01`, `StartQuest VCG04` (Character Revision), `SetStage VMQ01 10`, `AddAchievement 31`.
- Still to find: where Doc hands back the Pip-Boy, where Victor is re-enabled, the vigor-tester SPECIAL menu call.
