# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Generate silent, duration-matched voice files so new dialogue subtitles stay readable.

Input: voice/manifest.tsv written by build/gen_voice.py, one row per
(INFO, response, voice type):
    quest_edid  topic_edid  info_formid(8 hex, no load-order byte)  response_no  voicetype_edid  text

Output: voice/_out/Sound/Voice/SpeculatoresAugusti.esp/<voicetype>/<quest>_<topic>_<formid>_<n>.ogg
FNV naming: when quest + topic EditorIDs exceed 25 characters together, the quest is cut to 10 and
the topic to 15. build/gen_voice.py writes the already-truncated names into the manifest and this
script uses them as-is.

Duration: max(2.0 s, 0.4 s per word) + 0.5 s tail.
Run: uv run voice/gen_silence.py
"""
import csv
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
FFMPEG = Path(
    r"C:\Users\jhaisley\AppData\Local\Microsoft\WinGet\Packages\Gyan.FFmpeg_Microsoft.Winget.Source_8wekyb3d8bbwe\ffmpeg-8.1-full_build\bin\ffmpeg.exe"
)
OUT = ROOT / "_out" / "Sound" / "Voice" / "SpeculatoresAugusti.esp"


def seconds(text: str) -> float:
    words = len(text.split())
    return round(max(2.0, 0.4 * words) + 0.5, 2)


def make_silence(dest: Path, dur: float):
    dest.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [str(FFMPEG), "-nostdin", "-loglevel", "error", "-y", "-f", "lavfi",
         "-i", "anullsrc=r=44100:cl=mono", "-t", f"{dur}", "-c:a", "libvorbis", "-q:a", "0", str(dest)],
        check=True,
    )


def main():
    manifest = ROOT / "manifest.tsv"
    if not manifest.exists():
        sys.exit("voice/manifest.tsv not found: run the xEdit build first")
    n = 0
    with manifest.open(encoding="utf-8") as f:
        for row in csv.reader(f, delimiter="\t"):
            if not row or row[0].startswith("#"):
                continue
            quest, topic, fid, resp, vtype, text = row[:6]
            name = f"{quest}_{topic}_{fid.upper()}_{resp}.ogg"
            make_silence(OUT / vtype / name, seconds(text))
            n += 1
    print(f"wrote {n} silent voice files under {OUT}")


if __name__ == "__main__":
    main()
