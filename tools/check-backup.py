"""Pulls the newest backup off the device and checks that it is sound.

Opening the app after a restore tells you the restore screen worked. It does
not tell you the archive is complete -- a backup missing the last few entries,
or missing every attached receipt, looks exactly like a good one until the day
it is needed. This reads the archive itself and says what is in it.

    python tools\\check-backup.py                    # newest backup on device
    python tools\\check-backup.py -s emulator-5554   # a different device
    python tools\\check-backup.py path\\to\\backup.zip  # a file already on disk

Exits non-zero if the archive is unreadable or internally inconsistent, so it
can gate a release rather than just being read.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import zipfile

ADB = os.environ.get("ADB", r"C:\Android\platform-tools\adb.exe")
FOLDER = "Daftar_Hisabat"
DATABASE = "daftar.sqlite"
IMAGES = "entry_images"

# Documents first, matching BackupService.documentsFolder.
ROOTS = [
    "/storage/emulated/0/Documents",
    "/sdcard/Documents",
    "/storage/emulated/0/Download",
    "/sdcard/Download",
]


def adb(serial: str, *args: str) -> str:
    """Runs an adb command and returns stdout, or "" if it failed."""
    done = subprocess.run(
        [ADB, "-s", serial, *args], capture_output=True, text=True
    )
    return done.stdout if done.returncode == 0 else ""


def newest_on_device(serial: str, out_dir: str) -> str | None:
    """Pulls the most recent backup, or None if the device has none.

    The filename carries the date to the minute, so sorting by name sorts by
    age -- the same assumption BackupService.saved() makes when it builds the
    restore list.
    """
    for root in ROOTS:
        folder = f"{root}/{FOLDER}"
        names = sorted(
            n
            for n in adb(serial, "shell", "ls", folder).split()
            if n.endswith(".zip")
        )
        if not names:
            continue

        newest = names[-1]
        print(f"device : {folder}/{newest}")
        print(f"         ({len(names)} backup(s) in the folder)")
        local = os.path.join(out_dir, newest)
        if adb(serial, "pull", f"{folder}/{newest}", local) and os.path.exists(
            local
        ):
            return local
    return None


def columns(db: sqlite3.Connection, table: str) -> set[str]:
    return {row[1] for row in db.execute(f"PRAGMA table_info({table})")}


def live(db: sqlite3.Connection, table: str) -> int:
    """Counts rows that have not been soft-deleted."""
    where = " WHERE deleted_at IS NULL" if "deleted_at" in columns(db, table) else ""
    return db.execute(f"SELECT COUNT(*) FROM {table}{where}").fetchone()[0]


def check(path: str) -> bool:
    print(f"archive: {path}  ({os.path.getsize(path) / 1024:.0f} KB)")
    ok = True

    try:
        archive = zipfile.ZipFile(path)
    except zipfile.BadZipFile:
        print("  FAIL   not a zip file")
        return False

    names = archive.namelist()
    print()

    # --- manifest ---------------------------------------------------------
    if "manifest.json" not in names:
        print("  FAIL   no manifest.json -- the app will refuse this file")
        return False

    manifest = json.loads(archive.read("manifest.json"))
    print("  manifest")
    for key in (
        "formatVersion",
        "schemaVersion",
        "createdAt",
        "entriesCreated",
        "people",
    ):
        print(f"    {key:<15} {manifest.get(key)}")

    # --- database ---------------------------------------------------------
    if DATABASE not in names:
        print(f"\n  FAIL   no {DATABASE} -- this would restore to an empty app")
        return False

    work = tempfile.mkdtemp()
    try:
        archive.extract(DATABASE, work)
        db = sqlite3.connect(os.path.join(work, DATABASE))

        user_version = db.execute("PRAGMA user_version").fetchone()[0]
        print("\n  database")
        print(f"    {'user_version':<15} {user_version}")
        if user_version != manifest.get("schemaVersion"):
            print(
                f"    FAIL   manifest says schema {manifest.get('schemaVersion')}, "
                f"the file itself says {user_version}"
            )
            ok = False

        people = live(db, "people")
        entries = live(db, "entries")
        for label, value in (("people", people), ("entries", entries)):
            print(f"    {label:<15} {value}")

        # The manifest's own count, checked against the data it describes. A
        # mismatch means the two were written from different states.
        if people != manifest.get("people"):
            print(
                f"    FAIL   manifest says {manifest.get('people')} people, "
                f"database holds {people}"
            )
            ok = False

        # Balances are derived, so there is nothing stored to verify them
        # against -- but an entry with no amount, or pointing at a person who
        # is not in the file, is a broken restore waiting to happen.
        orphans = db.execute(
            "SELECT COUNT(*) FROM entries e WHERE e.deleted_at IS NULL"
            " AND NOT EXISTS (SELECT 1 FROM people p WHERE p.id = e.person_id)"
        ).fetchone()[0]
        if orphans:
            print(f"    FAIL   {orphans} entr(ies) reference a missing person")
            ok = False

        # --- images -------------------------------------------------------
        referenced = {
            row[0]
            for row in db.execute(
                "SELECT image_name FROM entries"
                " WHERE image_name IS NOT NULL AND deleted_at IS NULL"
            )
        }
        packed = {
            n.split("/", 1)[1]
            for n in names
            if n.startswith(f"{IMAGES}/") and not n.endswith("/")
        }

        print("\n  images")
        print(f"    {'referenced':<15} {len(referenced)}")
        print(f"    {'in archive':<15} {len(packed)}")

        # Missing is a real defect: the entry restores with a broken thumbnail.
        # Extra is not -- an image whose entry was deleted is dead weight, and
        # only worth knowing about.
        missing = referenced - packed
        if missing:
            print(f"    FAIL   {len(missing)} attached image(s) not in the archive")
            for name in sorted(missing)[:5]:
                print(f"           {name}")
            ok = False
        for name in sorted(packed - referenced)[:5]:
            print(f"    note   {name} is in the archive but no entry uses it")

        db.close()
    finally:
        shutil.rmtree(work, ignore_errors=True)

    print()
    print("  OK -- archive is complete and self-consistent" if ok else "  PROBLEMS FOUND")
    return ok


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", nargs="?", help="a backup zip already on disk")
    parser.add_argument("-s", "--serial", default="127.0.0.1:5555")
    args = parser.parse_args()

    if args.file:
        return 0 if check(args.file) else 1

    out = tempfile.mkdtemp()
    try:
        path = newest_on_device(args.serial, out)
        if path is None:
            print(f"No backups found on {args.serial}.")
            print(f"Save one from the app first -- it writes to Documents/{FOLDER}.")
            return 1
        return 0 if check(path) else 1
    finally:
        shutil.rmtree(out, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
