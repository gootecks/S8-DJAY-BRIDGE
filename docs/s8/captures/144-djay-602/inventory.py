#!/usr/bin/env python3
"""Print the bundled MIDI action inventory and exact-key S8 comparison as JSON."""

import argparse
import json
import plistlib
from pathlib import Path

ROLES = ("input", "embeddedFeedback", "standaloneOutput")


def read_plist(path):
    with path.open("rb") as handle:
        return plistlib.load(handle)


def keys(mapping):
    controls = mapping.get("controls", [])
    outputs = mapping.get("outputs", [])
    bound = [row for row in controls if "keyPath" in row]
    return {
        "input": {row["keyPath"] for row in bound},
        "embeddedFeedback": {
            row["output"].get("keyPath", row["keyPath"])
            for row in bound
            if "output" in row
        },
        "standaloneOutput": {row["keyPath"] for row in outputs if "keyPath" in row},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=Path("/Applications/djay.app"))
    parser.add_argument("mappings", nargs="+", type=Path)
    args = parser.parse_args()
    contents = args.app / "Contents"
    info = read_plist(contents / "Info.plist")
    directory = contents / "Resources" / "MIDI Mappings"
    presets = sorted(directory.rglob("*.djayMidiMapping"))
    if not presets:
        parser.error(f"No presets in {directory}")
    inventory = {role: set() for role in ROLES}
    for preset in presets:
        for role, values in keys(read_plist(preset)).items():
            inventory[role].update(values)

    comparison = {}
    for mapping in args.mappings:
        comparison[mapping.name] = {
            role: {
                "total": len(values),
                "confirmed": len(values & inventory[role]),
                "s8Only": sorted(values - inventory[role]),
            }
            for role, values in keys(read_plist(mapping)).items()
        }

    print(json.dumps({
        "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"],
        "presetCount": len(presets),
        "s8Comparison": comparison,
        "keys": {role: sorted(values) for role, values in inventory.items()},
    }, indent=2))


if __name__ == "__main__":
    main()
