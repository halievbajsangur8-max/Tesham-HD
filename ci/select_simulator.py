"""Choose an available iPhone on the newest installed stable iOS runtime."""
import json
import re
import sys

def choose(devices):
    candidates = []
    for runtime, entries in devices.items():
        match = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
        if not match:
            continue
        version = tuple(map(int, match[1].split("-")))
        for device in entries:
            if (version[0] >= 17 and device.get("isAvailable")
                    and device["name"].startswith("iPhone")):
                candidates.append((version, device.get("state") == "Booted", device["udid"]))
    if not candidates:
        raise ValueError("No compatible iPhone simulator (iOS 17+) installed")
    return max(candidates)[2]

if __name__ == "__main__":
    print(choose(json.load(sys.stdin)["devices"]))
