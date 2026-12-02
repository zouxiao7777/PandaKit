"""Platform-specific locations shared by the color engine and its desktop hosts."""
import os
from pathlib import Path


def default_studio():
    if os.name == "nt":
        return Path(os.environ.get("PANDAKIT_STUDIO_DIR") or Path(os.environ["ProgramFiles"]) / "Bambu Studio")
    return Path("/Applications/BambuStudio.app")


def support_dir():
    if os.name == "nt":
        return Path(os.environ["APPDATA"]) / "BambuStudio"
    return Path.home() / "Library/Application Support/BambuStudio"


def resources(studio):
    return studio / ("resources" if os.name == "nt" else "Contents/Resources")


def studio_binary(studio):
    return studio / ("bambu-studio.exe" if os.name == "nt" else "Contents/MacOS/BambuStudio")


def helper(name):
    return Path(__file__).with_name(name + (".exe" if os.name == "nt" else ""))
