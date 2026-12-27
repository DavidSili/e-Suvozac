"""Directional settlement signs, © OpenStreetMap contributors, ODbL."""
import collections
import math
import sys
from pathlib import Path

import osmium
from junctions import street

codes = {"RS:III-24": 1, "RS:III-24.1": 0}


def build(source, target):
    signs = collections.defaultdict(set)
    keys = {f"traffic_sign{suffix}:{direction}": step
            for suffix in ("", ":2")
            for direction, step in (("forward", 1), ("backward", -1))}
    for n in osmium.FileProcessor(source, osmium.osm.NODE).with_filter(
            osmium.filter.KeyFilter(*keys)):
        for key, value in n.tags:
            if key in keys:
                for code in value.split(";"):
                    if code.strip() in codes:
                        signs[n.id].add((keys[key], codes[code.strip()]))

    angles = collections.defaultdict(set)
    ways = osmium.FileProcessor(source).with_locations().with_filter(
        osmium.filter.EntityFilter(osmium.osm.WAY)).with_filter(osmium.filter.KeyFilter("highway"))
    for w in ways:
        if not street(w):
            continue
        for i, n in enumerate(w.nodes):
            if n.ref not in signs or not n.location.valid():
                continue
            for step, inside in signs[n.ref]:
                if w.tags.get("oneway") in (("yes", "true", "1") if step < 0 else ("-1",)):
                    continue
                # Prefer the approaching arm. At a way boundary use the outgoing arm.
                found = False
                for sense in (1, -1):
                    j = i - step * sense
                    while 0 <= j < len(w.nodes):
                        p = w.nodes[j]
                        if not p.location.valid():
                            break
                        dx = sense * (n.lon-p.lon) * math.cos(math.radians(n.lat))
                        dy = sense * (n.lat-p.lat)
                        if math.hypot(dx, dy) >= .00005:
                            angle = round(math.degrees(math.atan2(dx, dy))) % 360
                            angles[n.lat, n.lon, inside].add(angle)
                            found = True
                            break
                        j -= step * sense
                    if found:
                        break
    rows = []
    for (lat, lon, inside), bearings in sorted(angles.items()):
        angle = min(bearings)
        if all(abs((a-angle+180) % 360-180) <= 20 for a in bearings):
            rows.append(f"{lat},{lon},{angle},{inside}\n")
    Path(target).write_text("".join(rows), encoding="ascii", newline="\n")
    print(len(rows), "directional signs")


if __name__ == "__main__":
    build(*sys.argv[1:])
