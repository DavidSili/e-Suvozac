"""python tool/junctions.py .tools/serbia.osm.pbf assets/serbia.junctions

Derived database © OpenStreetMap contributors, ODbL. Only shared OSM node
IDs connect streets. Crossing lines at different levels do not form a junction.
"""
import collections
import math
import struct
import sys
from pathlib import Path

import osmium

STREETS = set("primary secondary tertiary unclassified residential living_street road trunk".split())


def street(way):
    return (way.tags.get("highway") in STREETS and len(way.nodes) >= 2
            and way.tags.get("area") != "yes"
            and way.tags.get("access") not in ("private", "no")
            and way.tags.get("motor_vehicle") not in ("private", "no"))


class Degrees(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.degree = collections.Counter()

    def way(self, way):
        if street(way):
            for i, node in enumerate(way.nodes):
                self.degree[node.ref] += 1 if i in (0, len(way.nodes)-1) else 2


class Junctions(osmium.SimpleHandler):
    def __init__(self, ids):
        super().__init__()
        self.ids = ids
        self.arms = collections.defaultdict(set)

    def way(self, way):
        if not street(way):
            return
        for i, n in enumerate(way.nodes):
            if n.ref not in self.ids or not n.location.valid():
                continue
            point = round(n.lon*100000), round(n.lat*100000), n.ref
            for step in (-1, 1):
                for j in range(i+step, len(way.nodes) if step > 0 else -1, step):
                    p = way.nodes[j]
                    if not p.location.valid():
                        break
                    x = (p.lon-n.lon)*math.cos(math.radians(n.lat))
                    y = p.lat-n.lat
                    if math.hypot(x,y) >= 0.0001 or p.ref in self.ids or j in (0,len(way.nodes)-1):
                        if x or y:
                            self.arms[point].add(round(math.degrees(math.atan2(x,y))/2) % 180)
                        break

    def write(self, path):
        # Latitude/longitude sorted by cell. Each bearing byte represents 2°.
        cells = collections.defaultdict(bytearray)
        count = 0
        for (x, y, _), arms in self.arms.items():
            if len(arms) < 3:
                continue
            cells[((x//1000)<<16) | (y//1000)] += struct.pack(
                "<HHB", x%1000, y%1000, len(arms)) + bytes(sorted(arms))
            count += 1
        with Path(path).open("wb") as out:
            out.write(struct.pack("<4sI", b"JCT1", len(cells)))
            for key, data in sorted(cells.items()):
                out.write(struct.pack("<II", key, len(data)))
                out.write(data)
        print(count, "junctions")


if __name__ == "__main__":
    src, dest = sys.argv[1:]
    counts = Degrees()
    counts.apply_file(src)
    junctions = Junctions({k for k, degree in counts.degree.items() if degree >= 3})
    del counts
    junctions.apply_file(src, locations=True, idx="flex_mem")
    junctions.write(dest)
