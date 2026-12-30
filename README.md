# Speculatores Augusti

[![Built with geckcmp](https://img.shields.io/badge/built_with-geckcmp-darkorange?style=for-the-badge)](https://github.com/jhaisley/geckcmp)
[![License: MIT](https://img.shields.io/github/license/jhaisley/SpeculatoresAugusti?style=for-the-badge)](LICENSE)

An alternate-start mod for **Fallout: New Vegas**. You play a Speculator Augusti, one of Caesar's
elite spies, who quietly took the real Courier's place on the road to Goodsprings. You keep your
cover in an NCR-held Mojave while you work through a chain of assassination contracts that ends
against a counter-agent named Vesper.

The main quest still runs as normal. The mod adds a new start, a spy's kit and a campaign that sits
alongside it.

> **Status:** work in progress. Many features are built but still need testing in game; see
> [docs/open-items.md](docs/open-items.md). No packaged release yet: build it from source (below).

## What it adds

- **A new start.** You skip Doc Mitchell's intro and wake in a hidden Legion tent behind the
  Goodsprings gas station, next to the real Courier's grave. Character creation runs there, and
  "They Went That-a-Way" starts as usual. You begin Accepted by the Legion and neutral with the NCR.
- **The Speculator's kit.**
  - Speculator's Duster: concealed carry, so holdouts pass casino checks. It also has *Gray Man*
    masking: while you wear it, your faction reputations drift toward neutral.
  - Scout's Stormchaser Hat, and Scout's Tinted Goggles with Hunter's Sight.
  - A Praetorian cuirass and the Signet Ring of Augustus.
  - Weapons: the Pugio Augusti (a holdout knife), the Silentium (a silent .308 lever-action rifle
    with subsonic handloads), Venenum throwing blades and a weighted cestus.
  - A Field Satchel that opens its own crafting menu for poisons and field repairs.
- **A trait and perks.** The Speculator Augusti trait, then Shadow of Rome, Inquisitor's Gaze,
  Venomous Blade and the end-game Primus Speculator.
- **Dead drops and coded notes** in Goodsprings, Novac, the Mojave Outpost and McCarran guide you
  across the map. Safehouse caches open with the signet ring.
- **Contracts.** Fourteen targets in tiers, delivered through dead drops and couriers.
  - A kill is clean only if you weren't detected, didn't fight and drew no NCR infamy around it. A
    small HUD dot shows whether a kill right now would count as clean.
  - Clean kills pay in full. Loud ones pay half and earn a reproach from your handler.
- **Heat.** Botched and clean contracts raise NCR "heat", and NCR road patrols grow with it.
- **Vesper**, an NCR counter-agent who moves between the Ranger stations. Once she turns on you,
  some of the patrols are hers.
- **Vox in Ferro**, a Brotherhood of Steel side operation at Hidden Valley.
- **NPC reactions.** About ten vanilla characters (Doc Mitchell, Sunny Smiles, Cheyenne, Sheriff
  Slim and others) react to who you really are. New dialogue is silent, with subtitles.
- **Recolored gear.** The custom items use recolored textures of their vanilla bases.

## Requirements

- Fallout: New Vegas with **all DLC**. The plugin's masters are `FalloutNV.esm`, `DeadMoney.esm`,
  `HonestHearts.esm`, `OldWorldBlues.esm`, `LonesomeRoad.esm` and `GunRunnersArsenal.esm`.
- [xNVSE](https://github.com/xNVSE/NVSE) 6.4.5 or later
- [JIP LN NVSE](https://www.nexusmods.com/newvegas/mods/58277)
- [JohnnyGuitar NVSE](https://www.nexusmods.com/newvegas/mods/66927)
- [ShowOff xNVSE](https://www.nexusmods.com/newvegas/mods/72541)
- [UIO - User Interface Organizer](https://www.nexusmods.com/newvegas/mods/57174), for the
  clean-kill HUD dot

It's developed and tested on the [Viva New Vegas](https://vivanewvegas.moddinglinks.com/) mod list.

**Incompatible:** other alternate starts, including any that change Doc Mitchell's intro
(`ChristineSniperStart.esp` in VNV, for example). Mods that also override the `GREETING` dialogue
need a merged patch, as usual for New Vegas dialogue.

## Installing

There's no packaged release yet, so build the mod first (next section). The build writes a
ready-to-use Mod Organizer 2 mod folder with this layout:

```
Speculatores Augusti/
  SpeculatoresAugusti.esp
  meshes/spx/...
  textures/spx/...  textures/interface/spx/...
  menus/prefabs/spx/...  uio/public/SpeculatoresAugusti.txt
  Sound/Voice/SpeculatoresAugusti.esp/...
  meta.ini
```

1. Enable the mod in MO2, or copy the folder's contents into `Fallout New Vegas\Data` if you don't
   use a mod manager.
2. Enable `SpeculatoresAugusti.esp` after the DLC. Turn off any other alternate start.
3. Start a **new game**. The mod takes over the start, so it won't do anything on an existing save.

## Building from source

The plugin isn't stored in this repo. It's generated:

- [xEdit](https://github.com/TES5Edit/TES5Edit) runs `build/SPXBuild.pas`, which creates every
  record from the data in `data/`, `text/` and `scripts/`.
- [geckcmp](https://github.com/jhaisley/geckcmp) then compiles the scripts in `scripts/*.gek`
  headless, with no GECK and no clicks.

### Tools

- Windows with **Git Bash** (the build is a bash script) and PowerShell.
- [uv](https://docs.astral.sh/uv/): the Python helpers (text, dialogue, voice, textures) run with
  `uv run`.
- **xEdit 4.1.5t** (4.1.5r or later honors `-autoload` / `-autoexit` in script mode).
- **geckcmp**, from its [releases](https://github.com/jhaisley/geckcmp/releases). Before the first
  build, extract its command tables with the GECK and the plugins above installed:
  ```
  geckcmp extract
  geckcmp extract --live
  ```
  See [geckcmp's README](https://github.com/jhaisley/geckcmp#readme) for details.
- The required NVSE plugins (above), installed in the game, so the tables include their commands.

### Configure paths

The paths are set at the top of [build/build.sh](build/build.sh): `ROOT` (this repo), `XEDIT`,
`GAMEDATA` (the game's `Data` folder) and `MODDIR` (where the finished mod is installed). The
geckcmp binary and tables are set in the `finish` step (`GECKCMP` and `--tables`). Edit them to match
your machine.

The tent mesh is made from a vanilla mesh that isn't committed. Extract it once from the game's
BSAs (the script reads the `Data` path set at its top, `DATA`):

```
uv run -I textures/bsa_extract.py textures/_src cl_soldierstent01.nif
```

### Build

```
bash build/build.sh launch    # generate text and dialogue, run xEdit (minimized; exits by itself)
bash build/build.sh finish    # post-save fixups, compile scripts with geckcmp, install
```

- **`launch`**: generates `text/` and dialogue data, builds the meshes, and runs xEdit with
  `SPXBuild.pas` on its own copy of your load order. Your real `plugins.txt` is never changed. Check
  `build/out/build.log` for `errors=0`.
- **`finish`**: waits for xEdit to save, then:
  - runs `build/postsave.py`;
  - runs `geckcmp compile --embedded`, which compiles changed object, quest and effect scripts plus
    the terminal result scripts;
  - installs the plugin, textures, HUD files and generated silent voice files into `MODDIR`.

  If geckcmp reports any script error, nothing is installed.

Close the game before `finish`: it replaces the installed plugin.

A previously installed plugin is loaded beside the new build as `SpeculatoresAugustiPrev.esp`, so
FormIDs stay stable between builds (`build/formids.tsv`). Scripts whose source hasn't changed keep
their compiled bytecode.

### Checks

```
uv run build/check_scripts.py                # expect: BROKEN SCRO refs: 0
geckcmp verify "<path to>/SpeculatoresAugusti.esp" --tables <tables>/all.json
geckcmp verify "<path to>/SpeculatoresAugusti.esp" --tables <tables>/all.json --embedded
```

### Testing in game

There's a developer test kit that nothing in play hands out:

```
player.additem SPXTestKit 1
```

Use it from the Pip-Boy to open a terminal for:

- jumping to scenarios and offering contracts;
- moving Vesper and setting the time;
- NCR heat and forcing a patrol;
- god mode, AI and detection toggles, and movement speed;
- live readouts, including a clean-kill report.

## Repository layout

| Folder | Contents |
|---|---|
| `scripts/` | Every script as GECK-syntax `.gek` text: quest, object, effect and UDF scripts |
| `data/` | Items, caches, contracts, conditions and dialogue (YAML), NCR patrol spots (TSV) |
| `text/` | In-game notes and messages |
| `build/` | `build.sh`, the xEdit build script `SPXBuild.pas`, and the Python generators and checks |
| `textures/` | Texture recolor pipeline (`recolor.py`, `recolor.json`) and its output |
| `meshes/` | Hand-built meshes |
| `ui/` | The clean-kill HUD dot (UIO prefab and textures) |
| `voice/` | Silent voice-file generator |
| `docs/` | Design plan, recon notes and open items |

## License

The mod's own work (scripts, build tools, data and text) is under the [MIT License](LICENSE).

Fallout: New Vegas is © Bethesda Softworks. The recolored textures and edited meshes are derived
from the game's assets: the MIT License doesn't cover Bethesda's content, and you need the game to
use them.
