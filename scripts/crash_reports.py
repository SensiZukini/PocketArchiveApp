"""Says why the app stopped in a simulator. macOS writes a report for every crash; this keeps the new ones and prints what matters.
usage: crash_reports.py <folder to keep them in> <minutes to look back>"""
import json
import pathlib
import shutil
import sys
import time


def main(folder: pathlib.Path, minutes: float) -> None:
    since = time.time() - 60 * minutes
    places = [pathlib.Path.home() / "Library/Logs/DiagnosticReports", pathlib.Path("/Library/Logs/DiagnosticReports")]
    reports = [f for p in places if p.is_dir() for f in p.rglob("*.ips") if f.stat().st_mtime > since]
    ours = sorted((f for f in reports if f.name.startswith("PocketArchive")), key=lambda f: f.stat().st_mtime)
    if not ours:
        print(f"No crash report of the app in the last {minutes:g} minutes ({len(reports)} of other programs).")
        return
    folder.mkdir(parents=True, exist_ok=True)
    seen = set()
    for f in ours:
        shutil.copy(f, folder)
        lines = describe(json.loads(f.read_text(errors="replace").split("\n", 1)[1]))
        if tuple(lines) in seen:   # the same crash in every test is told once
            continue
        seen.add(tuple(lines))
        print(f"::error::The app crashed: {lines[0]} ({f.name})")
        print("\n".join(lines[1:]))


def describe(report: dict) -> list[str]:
    """What stopped it, in one line, then the thread that crashed with the names of its functions."""
    what, end = report.get("exception", {}), report.get("termination", {})
    said = [line for lines in report.get("asi", {}).values() for line in lines]
    head = " ".join(str(x) for x in [what.get("type"), what.get("signal"), what.get("subtype"), end.get("indicator"), *said] if x)
    images, threads = report.get("usedImages", []), report.get("threads", [])
    crashed = next((t for t in threads if t.get("triggered")), threads[0] if threads else {})
    out = [head or "no reason given", f"  {crashed.get('queue') or crashed.get('name') or 'a background thread'}"]
    for frame in crashed.get("frames", [])[:40]:
        image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", len(images)) < len(images) else "?"
        place = f" {frame['sourceFile']}:{frame.get('sourceLine', 0)}" if frame.get("sourceFile") else ""
        out.append(f"  {image:<28} {frame.get('symbol', hex(frame.get('imageOffset', 0)))}{place}")
    return out


if __name__ == "__main__":
    main(pathlib.Path(sys.argv[1]), float(sys.argv[2]))
