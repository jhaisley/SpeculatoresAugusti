# /// script
# requires-python = ">=3.11"
# ///
"""Turn text/*.md into build/out/text.tsv for SPXBuild.pas.

Each `## EditorID | Display Name` block becomes one line: EditorID, display name, body, button.
EditorIDs starting SPXNote become notes, SPXMsg message boxes, SPXTerm terminal entries (built by
the terminal code, not as notes). A first body line of just "NEW" is a review marker and is dropped.
Newlines in the body are written as the two characters \n. A trailing `Button: X` line (message
boxes) becomes the button column. `[IF ...]` condition markers (Vesper's journal) are dropped here;
the conditional journal variants are built separately.
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "out" / "text.tsv"
# characters the game font (Windows-1252) lacks
SUBST = {"→": "->"}


def game_text(s):
    """One line as the game font can show it: no em dashes (a dash starting the line, as in a
    signature, becomes "- "; one before !?., is dropped; any other becomes ", "), SUBST applied."""
    s = re.sub(r"^—\s*", "- ", s)
    s = re.sub(r"\s*—\s*(?=[!?.,])", "", s)
    s = re.sub(r"\s*—\s*", ", ", s)
    for ch, rep in SUBST.items():
        s = s.replace(ch, rep)
    return s


def main():
    rows = []
    for md in sorted((ROOT / "text").glob("*.md")):
        blocks = re.split(r"^## ", md.read_text(encoding="utf-8"), flags=re.M)[1:]
        for b in blocks:
            head, _, body = b.partition("\n")
            edid, _, name = (x.strip() for x in head.partition("|"))
            lines = [ln.rstrip() for ln in body.splitlines() if not re.match(r"^\[IF .*\]$", ln.strip())]
            # a leading "NEW" line marks text written for the mod (review marker, not shipped)
            while lines and not lines[0]:
                lines.pop(0)
            if lines and lines[0] == "NEW":
                lines.pop(0)
            button = ""
            while lines and not lines[-1]:
                lines.pop()
            if lines and lines[-1].startswith("Button: "):
                button = lines.pop()[len("Button: "):]
                while lines and not lines[-1]:
                    lines.pop()
            while lines and not lines[0]:
                lines.pop(0)
            text = "\\n".join(game_text(ln) for ln in lines)
            name, button = game_text(name), game_text(button)
            for field in (edid, name, text, button):
                assert "\t" not in field, edid
            rows.append("\t".join((edid, name, text, button)))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    data = "\r\n".join(rows) + "\r\n"
    # the game stores strings as Windows-1252: fail loudly on anything it cannot show
    data.encode("cp1252")
    OUT.write_bytes(data.encode("utf-8-sig"))  # BOM so xEdit reads it as UTF-8
    print(f"{len(rows)} text records -> {OUT}")


if __name__ == "__main__":
    main()
