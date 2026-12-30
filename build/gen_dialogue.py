# /// script
# requires-python = ">=3.11"
# dependencies = ["pyyaml>=6"]
# ///
"""Turn data/dialogue/<file>.yaml into build/out/dialogue.tsv for SPXBuild.pas.

One line per INFO:
  id, quest, topic, top_level (0/1), prompt, kind (Topic|Bark), flags, text, choices, conditions
`conditions` is ";"-separated "Function|ParamSig:ParamEdid|Op|Value|RunOn" items. The speaker
becomes a GetIsID (or GetInFaction) condition; symbolic conditions come from SYMBOLS below.
A `check` adds its skill/perk condition, `check_failed` the opposite one, so exactly one INFO of a
skill-check topic can pass. Usage: uv run build/gen_dialogue.py [vox_in_ferro vesper ...]
"""
import pathlib
import sys

import yaml

from gen_text import game_text

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "out" / "dialogue.tsv"
QUEST = {"vox_in_ferro": "SPXBoSTurn", "vesper": "SPXVesperQuest",
         "goodsprings": "SPXReact", "legion": "SPXReact", "strip_mccarran": "SPXReact", "primm": "SPXReact"}

# speaker -> condition (NPC base EditorIDs; our NPCs are SPX copies)
SPEAKERS = {
    "EdgarHardin": "GetIsID|NPC_:EdgarHardin|==|1|Subject",
    "SPXHardinImpostor": "GetIsID|NPC_:SPXHardinImpostor|==|1|Subject",
    "SPXHonorGuard": "GetIsID|NPC_:SPXHonorGuard|==|1|Subject",
    "SPXBoSBuilder": "GetIsID|NPC_:SPXBoSBuilder|==|1|Subject",
    "Ramos": "GetIsID|NPC_:Ramos|==|1|Subject",
    "LindaSchuler": "GetIsID|NPC_:LindaSchuler|==|1|Subject",
    "HVKnightEDE": "GetIsID|NPC_:HVKnightEDE|==|1|Subject",
    "HVScribeIbsen": "GetIsID|NPC_:HVScribeIbsen|==|1|Subject",
    "HVPaladin": "GetInFaction|FACT:BrotherhoodSteelFaction|==|1|Subject",
    "Lucius": "GetIsID|NPC_:FortLucius|==|1|Subject",
    "Caesar": "GetIsID|NPC_:FortCaesar|==|1|Subject",
    "SPXVesper": "GetIsID|NPC_:SPXVesper|==|1|Subject",
    # step 10 (EditorIDs from build/recon/step10_recon.md)
    "DocMitchell": "GetIsID|NPC_:DocMitchell|==|1|Subject",
    "SunnySmiles": "GetIsID|NPC_:GSSunnySmiles|==|1|Subject",
    "AureliusOfPhoenix": "GetIsID|NPC_:NVCCAurelius|==|1|Subject",
    "CursorLucullus": "GetIsID|NPC_:NVCCLucullus|==|1|Subject",
    "PraetorianGuardFort": "GetInFaction|FACT:vCaesarsLegionTheFortFaction|==|1|Subject",
    "CatoHostilius": "GetIsID|NPC_:VHDCatoHostilius|==|1|Subject",
    "CaptainCurtis": "GetIsID|NPC_:CaptainCurtis|==|1|Subject",
    "Benny": "GetIsID|NPC_:Benny|==|1|Subject",
    "PrimmSlim": "GetIsID|CREA:PrimmSlim|==|1|Subject",
    "JohnsonNash": "GetIsID|NPC_:PrimmJohnsonNash|==|1|Subject",
    "RubyNash": "GetIsID|NPC_:PrimmRubyNash|==|1|Subject",
    "DeputyBeagle": "GetIsID|NPC_:PrimmDeputy|==|1|Subject",
    "SPXPrimmTrader": "GetIsID|NPC_:SPXPrimmTrader|==|1|Subject",
    "PrimmMerchant": "GetIsID|NPC_:PrimmCashier|==|1|Subject",
    "Vulpes": "GetIsID|NPC_:VLegionaryVulpesInculta|==|1|Subject",   # Nipton
}

Q = "QUST:SPXBoSTurn"


def g(name, op, value):
    """a GetGlobalValue condition on one of our globals"""
    return f"GetGlobalValue|GLOB:{name}|{op}|{value}|Subject"


SYMBOLS = {
    "BoSStage30": [f"GetStage|{Q}|==|30|Subject"],
    "BoSPhase1": [f"GetStage|{Q}|>=|35|Subject", f"GetStage|{Q}|<|50|Subject"],
    "BoSPhase2": [f"GetStage|{Q}|>=|50|Subject"],
    "NearCommandHatch": [],
    "BoSStageBelow100": [f"GetStage|{Q}|<|100|Subject"],
    "BoSStage50": [f"GetStage|{Q}|>=|60|Subject"],   # the impostor is in place from stage 60
    "BoSStage60": [f"GetStage|{Q}|>=|60|Subject"],
    "BoSStage100": [f"GetStage|{Q}|>=|100|Subject"],
    "InHiddenValley": [],                               # speaker faction already limits it
    "RamosUntouched": ["GetGlobalValue|GLOB:SPXBoSRamosState|==|0|Subject"],
    "SchulerUntouched": ["GetGlobalValue|GLOB:SPXBoSSchulerState|==|0|Subject"],
    "LorenzoUntouched": ["GetGlobalValue|GLOB:SPXBoSLorenzoState|==|0|Subject"],
    "IbsenUntouched": ["GetGlobalValue|GLOB:SPXBoSIbsenState|==|0|Subject"],
    "RamosEvidencePlanted": ["GetGlobalValue|GLOB:SPXBoSRamosPlanted|==|1|Subject"],
    "LorenzoEvidencePlanted": ["GetGlobalValue|GLOB:SPXBoSLorenzoPlanted|==|1|Subject"],
    "IbsenEvidencePlanted": ["GetGlobalValue|GLOB:SPXBoSIbsenPlanted|==|1|Subject"],
    "HasPrewarParts": ["GetItemCount|MISC:SPXPrewarParts|>=|1|Target"],
    "BoSPraiseLuciusNotSaid": [],                       # INFO is Say Once instead
    "BoSPraiseCaesarNotSaid": [],
    # Vesper: her GREETING is the standoff (she starts it herself; Say Once)
    "VesperAlertOrPlayerApproached": [],
    "RingCarried": ["GetItemCount|ARMO:SPXSignetRing|>=|1|Target"],
    # ---- step 10: vanilla NPC reactivity. Flags are globals kept current by SPXReactScript and
    # SPXFnReactDialogue, so every condition here is a single-parameter function.
    "NotRingCarried": ["GetItemCount|ARMO:SPXSignetRing|==|0|Target"],
    "RingWorn": ["GetEquipped|ARMO:SPXSignetRing|==|1|Target"],
    "NotRingWorn": ["GetEquipped|ARMO:SPXSignetRing|==|0|Target"],
    "TerrifyingPresence": ["HasPerk|PERK:NVTerrifyingPresence|==|1|Target"],
    "CuirassWorn": ["GetEquipped|ARMO:SPXArmorCuirass|==|1|Target"],
    "NotCuirassWorn": ["GetEquipped|ARMO:SPXArmorCuirass|==|0|Target"],
    "SpeculatorStart": [g("SPXSpeculator", "==", 1)],
    "NonLegionGear": [g("SPXNonFactionGear", "==", 1)],
    "NotDocResolved": [g("SPXDocState", "==", 0)],
    "DocGuarded": [g("SPXDocState", "==", 4)],
    "NotSunnyResolved": [g("SPXSunnyState", "==", 0)],
    "NotMetAurelius": [g("SPXMetAurelius", "==", 0)], "MetAurelius": [g("SPXMetAurelius", "==", 1)],
    "NotMetLucius": [g("SPXMetLucius", "==", 0)], "MetLucius": [g("SPXMetLucius", "==", 1)],
    "NotMetCaesarSPX": [g("SPXMetCaesar", "==", 0), g("SPXCaesarIntroDone", "==", 1)],
    "NotMetCatoSPX": [g("SPXMetCato", "==", 0)],
    "NotMetNashIronTin": [g("SPXMetNash", "==", 0)],
    "NotMetRubyIronTin": [g("SPXMetRuby", "==", 0)], "MetRubyIronTin": [g("SPXMetRuby", "==", 1)],
    "NotMetBeagleIronTin": [g("SPXMetBeagle", "==", 0)],
    "BennyInterrogated": [g("SPXBennyIntel", "==", 1)],
    "NotCurtisRevealed": [g("SPXCurtisRevealed", "==", 0)],
    "IronTin": [g("SPXIronTin", "==", 1)],
    "IronTinJustSet": [g("SPXIronTin", "==", 1)],   # the boot line is said by script, once
    "CleanCount3": [g("SPXCleanCount", ">=", 3)],
    "SloppyCount3": [g("SPXSloppyCount", ">=", 3)],
    "HayesClean": [g("SPXHayesClean", "==", 1)],
    "GorobetsContractActive": [g("SPXGorobetsActive", "==", 1)],
    "VesperDead": [g("SPXVesperDead", "==", 1)],
    "KimballDead": [g("SPXKimballDead", "==", 1)],
    "MonorailLegion": [g("SPXMonorailLegion", "==", 1)],
    "BennyAtFort": [g("SPXBennyAtFort", "==", 1)],
    "Day": [g("SPXIsNight", "==", 0)],
    "Night": [g("SPXIsNight", "==", 1)],
    "PlayerCarriesChems": [g("SPXCarriesChems", "==", 1)],
    "HasPlatinumChip": ["GetItemCount|MISC:VPlatinumChip|>=|1|Target"],
    "CaesarVaultPending": [g("SPXCaesarVaultPending", "==", 1)],
    "BennyFirstMeet": [g("SPXBennyStage", "==", 0)],     # VMQTops before stage 20
    "InBennySuite": [g("SPXBennyStage", "==", 1)],       # stage 20 up to the ambush (30)
    "CurtisAtRadio": [g("SPXCurtisInTower", "==", 1)],
    "CurtisUndetected": [g("SPXCurtisCovered", "==", 1)],
    "TroopersNearby": [g("SPXCurtisCrowd", "==", 1)],    # approximation: his office by day
    "NotTroopersNearby": [g("SPXCurtisCrowd", "==", 0)],
}
SAY_ONCE = {"SPXBoSLuciusPraise", "SPXBoSCaesarPraise", "SPXVesperStandoff"}
VANILLA_TOPICS = {"GREETING", "HELLO", "IdleChatter", "GOODBYE", "Attack", "Hit"}
TOPIC_ALIAS = {"IDLE": "IdleChatter", "ATTACK": "Attack", "HIT": "Hit"}   # the yaml says IDLE; the vanilla topic is IdleChatter


# Long lines become several responses, spoken one after another, as vanilla does. A single response
# over 255 characters crashes the game when spoken as a bark: JohnnyGuitar NVSE copies the subtitle of
# a Say/SayTo line into a 256-byte buffer (C0000417, seen with Primm Slim's reboot line).
MAX_RESPONSE = 150
RESPONSE_SEP = ""   # between responses in the text field of dialogue.tsv


def split_responses(text):
    """Split at sentence ends into pieces of at most MAX_RESPONSE characters; an overlong sentence
    is split at its last comma, semicolon or space before the limit."""
    if len(text) <= MAX_RESPONSE:
        return [text]
    import re
    sentences = [x for x in re.split(r"(?<=[.!?])\s+", text) if x]
    pieces, cur = [], ""
    for sen in sentences:
        while len(sen) > MAX_RESPONSE:
            cut = max(sen.rfind(c, 0, MAX_RESPONSE) for c in (", ", "; ", " "))
            cut = cut if cut > 40 else MAX_RESPONSE
            head, sen = sen[:cut + 1].rstrip(), sen[cut + 1:].lstrip()
            if cur:
                pieces.append(cur)
                cur = ""
            pieces.append(head)
        if cur and len(cur) + 1 + len(sen) > MAX_RESPONSE:
            pieces.append(cur)
            cur = sen
        else:
            cur = f"{cur} {sen}" if cur else sen
    if cur:
        pieces.append(cur)
    assert all(len(x) <= 255 for x in pieces)
    return pieces


def check_conds(check, failed):
    if "skill" in check:
        op = "<" if failed else ">="
        return [f"GetActorValue|AV:{check['skill']}|{op}|{check['value']}|Target"]
    if "perk" in check:
        return [f"HasPerk|PERK:{check['perk']}|{'==' if not failed else '!='}|1|Target"]
    raise ValueError(check)


def main():
    files = sys.argv[1:] or ["vox_in_ferro", "vesper", "goodsprings", "legion", "strip_mccarran", "primm"]
    rows = []
    for f in files:
        entries = yaml.safe_load((ROOT / "data" / "dialogue" / f"{f}.yaml").read_text(encoding="utf-8"))
        quest = QUEST[f]
        referenced = {c for e in entries for c in (e.get("choices") or [])}
        for e in entries:
            sp = e["speaker"][0] if isinstance(e["speaker"], list) else e["speaker"]
            conds = [SPEAKERS[sp]]
            for sym in e.get("conditions") or []:
                conds += SYMBOLS[sym]
            if e.get("check"):
                conds += check_conds(e["check"], False)
            if e.get("check_failed"):
                conds += check_conds(e["check_failed"], True)
            topic = TOPIC_ALIAS.get(e["topic"], e["topic"])
            kind = "Bark" if e.get("type") == "bark" else "Topic"
            # barks and lines said only by script (SayTo/Say) are never player topics
            scripted = e.get("type") == "bark" or e.get("conditions") == ["IronTinJustSet"]
            top = "0" if (topic in VANILLA_TOPICS or topic in referenced or scripted) else "1"
            flags = "SayOnce" if e["id"] in SAY_ONCE else ""
            # a line can't share its EditorID with its topic (the FormID registry is by EditorID)
            info_id = e["id"] + "Line" if e["id"] == topic else e["id"]
            fields = [info_id, quest, topic, top, game_text(e.get("prompt") or ""), kind, flags, RESPONSE_SEP.join(split_responses(game_text(e["text"]))),
                      ",".join(e.get("choices") or []), ";".join(conds)]
            for x in fields:
                assert "\t" not in x and "\n" not in x, e["id"]
            rows.append("\t".join(fields))
    data = "\r\n".join(rows) + "\r\n"
    data.encode("cp1252")   # the game's charset
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(data.encode("utf-8-sig"))
    print(f"{len(rows)} dialogue lines -> {OUT}")


if __name__ == "__main__":
    main()
