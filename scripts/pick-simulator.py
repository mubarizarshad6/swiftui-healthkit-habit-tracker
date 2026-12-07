#!/usr/bin/env python3
"""Prints the UDID of the newest available iPhone Pro simulator (falls back to any iPhone)."""
import json
import re
import subprocess
import sys

devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
candidates = []
for runtime, items in devices.items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    for device in items:
        name = device["name"]
        if not name.startswith("iPhone"):
            continue
        number = int((re.search(r"iPhone (\d+)", name) or re.search(r"(\d+)", "0")).group(1))
        score = (version, "Pro" in name and "Max" not in name, number)
        candidates.append((score, device["udid"], name, runtime))

if not candidates:
    sys.exit("No iPhone simulator found")
candidates.sort()
score, udid, name, runtime = candidates[-1]
print(f"{name} ({runtime})", file=sys.stderr)
print(udid)
