"""Discover Blender locally and install the pinned official Windows build on request."""
import hashlib
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.request import urlopen
from zipfile import ZipFile


PACKAGE = "blender-5.0.1-windows-x64"
URL = f"https://download.blender.org/release/Blender5.0/{PACKAGE}.zip"
SHA256 = "921d77f6c505a35b2c2f6e67d4ad1c10b72418338ba0e0d3ea7f582a5e5fe46e"
BLOCK = 1024 * 1024


class InstallCancelled(Exception):
    pass


def user_directory():
    return Path(os.environ["LOCALAPPDATA"]) / "Programs" / "Blender Foundation"


def probe(*args):
    root = Path(sys._MEIPASS) if getattr(sys, "frozen", False) else Path(__file__).resolve().parents[1] / "build/windows"
    result = subprocess.run([root / "blender-probe.exe", *args], capture_output=True,
                            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0), check=False)
    if result.returncode == 1:
        return None
    result.check_returncode()
    return Path(result.stdout.decode("utf-8"))


def find_blender(configured=None):
    return probe(configured) if configured else probe()


def ensure_blender(configured=None, *, progress=lambda phase, percent: None, cancelled=lambda: False):
    def check_cancel():
        if cancelled():
            raise InstallCancelled()

    check_cancel()
    existing = find_blender(configured)
    if existing:
        return existing
    directory = user_directory()
    directory.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".pandakit-", dir=directory) as temp:
        stage = Path(temp)
        archive = stage / "blender.zip"
        digest = hashlib.sha256()
        progress("download", -1)
        with urlopen(URL, timeout=30) as response, archive.open("wb") as out:
            total = int(response.headers.get("Content-Length", 0))
            received = 0
            while chunk := response.read(BLOCK):
                check_cancel()
                digest.update(chunk)
                out.write(chunk)
                received += len(chunk)
                progress("download", min(100, received * 100 // total) if total else -1)
        check_cancel()
        if digest.hexdigest() != SHA256:
            raise ValueError("SHA-256 校验失败 / SHA-256 verification failed")
        progress("extract", 0)
        with ZipFile(archive) as package:
            files = package.infolist()
            total_bytes = sum(f.file_size for f in files)
            written = 0
            last_percent = 0
            # The entire ZIP has been verified against Blender's published checksum.
            for item in files:
                check_cancel()
                package.extract(item, stage)
                written += item.file_size
                percent = written * 100 // max(total_bytes, 1)
                if percent != last_percent:
                    progress("extract", percent)
                    last_percent = percent
        extracted = stage / PACKAGE
        if not probe("--candidate", extracted / "blender.exe"):
            raise ValueError("Blender 程序验证失败 / Blender executable verification failed")
        check_cancel()
        # Publish a complete directory atomically. Preserve existing or concurrent installations.
        destination = directory / "Blender 5.0.1"
        index = 1
        while True:
            try:
                extracted.rename(destination)
                return destination / "blender.exe"
            except OSError:
                if not destination.exists():
                    raise
                if probe("--candidate", destination / "blender.exe"):
                    return destination / "blender.exe"
                index += 1
                destination = directory / f"Blender 5.0.1 ({index})"
