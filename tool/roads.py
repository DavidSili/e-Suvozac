"""Build an offline speed lookup from Geofabrik Serbia, © OpenStreetMap contributors, ODbL.

Run python tool/roads.py serbia-latest.osm.pbf assets/serbia.roads
Requires osmium 4.4.0 and shapely 2.2.0. Coordinates are in 1e-5 degrees.
"""
import collections
import struct
import sys
from pathlib import Path

import osmium
import shapely


CELL = 2000
PAD = 45
ROAD_TYPES = set("motorway trunk primary secondary tertiary unclassified residential "
                 "living_street service road motorway_link trunk_link primary_link "
                 "secondary_link tertiary_link".split())
DEFAULTS = {"rs:urban": 131, "rs:rural": 132, "rs:motorroad": 133, "rs:motorway": 134}


SCHEDULES = {
    ("50", "30@07:00-21:00"): 137,
    ("40", "30@07:00-21:00"): 138,
    ("80", "50@07:00-21:00"): 139,
    ("60", "50@07:00-21:00"): 140,
    ("50", "30@07:00-15:00"): 141,
    ("50", "30@Mo-Fr07:00-21:00"): 142,
    ("50", "30@Mo-Fr06:00-21:00"): 143,
    ("50", "30@00:00-24:00"): 30,
    ("30", "30@07:00-21:00"): 30,
}


def school_speed(tags, direction):
    # Store the base and estimated setting, never the mapped school calendar.
    raw = tags.get(f"maxspeed:{direction}", tags.get("maxspeed", "")).lower()
    condition = tags.get(f"maxspeed:{direction}:conditional",
                         tags.get("maxspeed:conditional", ""))
    reduced = condition.partition("@")[0].strip()
    if reduced and reduced not in ("30", "50"):
        return 0  # Do not hide a separate, stricter conditional limit.
    if raw.isdigit() and 0 < int(raw) <= 30:
        return int(raw)
    if raw == "rs:rural" or (raw in ("60", "80") and reduced == "50"):
        return 147 if raw == "60" else 146
    return {"50": 144, "rs:urban": 144, "40": 145, "60": 148}.get(raw, 149)


def speed(tags, direction, inferred):
    # 0 means unknown, 255 prohibits travel in this direction.
    if tags.get("zone:maxspeed", "").lower() == "rs:school":
        return school_speed(tags, direction)
    if "maxspeed:conditional" in tags:
        if any(k.startswith("maxspeed") and k not in
               {"maxspeed", "maxspeed:conditional", "maxspeed:type"} for k in tags):
            return 0
        base = tags.get("maxspeed", "")
        base = {"RS:urban": "50", "RS:rural": "80"}.get(base, base)
        value, _, hours = tags["maxspeed:conditional"].replace(" ", "").partition("@")
        if hours.startswith("(") and hours.endswith(")"):
            hours = hours[1:-1]
        return SCHEDULES.get((base, value + "@" + hours.removeprefix("Mo-Su")), 0)
    if any(k.startswith("maxspeed") and ("conditional" in k or "lanes" in k or
           "variable" in k) for k in tags):
        return 0
    for key in (f"maxspeed:motorcar:{direction}", "maxspeed:motorcar",
                f"maxspeed:{direction}", "maxspeed"):
        if key in tags:
            raw = tags[key].lower().removesuffix(" km/h").strip()
            if raw.isdigit() and 0 < int(raw) <= 130:
                return int(raw)
            return DEFAULTS.get(raw, 0)
    for key in ("maxspeed:type", "source:maxspeed", "zone:maxspeed"):
        raw = tags.get(key, "").lower()
        if raw in DEFAULTS:
            return DEFAULTS[raw]
        if raw.startswith("rs:") and raw[3:].isdigit() and 0 < int(raw[3:]) <= 130:
            return int(raw[3:])
    return inferred


class Settlement(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.areas = []
        self.buildings = collections.Counter()

    def way(self, way):
        if not way.nodes:
            return
        if "building" in way.tags and way.nodes[0].location.valid():
            p = way.nodes[0]
            self.buildings[(int(p.lon * 500), int(p.lat * 500))] += 1
        if way.tags.get("landuse") != "residential" or not way.is_closed() or len(way.nodes) < 4:
            return
        if all(n.location.valid() for n in way.nodes):
            self.areas.append(shapely.Polygon([(n.lon, n.lat) for n in way.nodes]))


class Roads(osmium.SimpleHandler):
    def __init__(self, settlement):
        super().__init__()
        self.cells = collections.defaultdict(bytearray)
        self.areas = shapely.STRtree(settlement.areas)
        self.buildings = settlement.buildings
        self.counts = collections.Counter()

    def infer(self, tags, x, y):
        road = tags["highway"]
        if road == "motorway":
            return 134
        if tags.get("motorroad") == "yes":
            return 133
        if road == "residential":
            return 135
        if road not in {"trunk", "primary", "secondary", "tertiary", "unclassified"}:
            return 0
        if len(self.areas.query(shapely.Point(x, y), predicate="within")):
            return 135
        # Do not assume a rural road where the built-up boundary is unclear.
        i, j = int(x * 500), int(y * 500)
        nearby = sum(self.buildings[i+dx, j+dy] for dx in (-1, 0, 1) for dy in (-1, 0, 1))
        if nearby >= 60:
            return 135
        return 136 if not nearby else 0

    def way(self, way):
        road = way.tags.get("highway")
        if road not in ROAD_TYPES or len(way.nodes) < 2:
            return
        tags = dict(way.tags)
        if tags.get("area") == "yes":
            return
        f = speed(tags, "forward", None)
        b = speed(tags, "backward", None)
        oneway = tags.get("oneway", "yes" if road == "motorway" or
                          tags.get("junction") == "roundabout" else "no")
        if oneway == "-1":
            f = 255
        elif oneway in ("yes", "true", "1"):
            b = 255
        prev = None
        for node in way.nodes:
            if not node.location.valid():
                prev = None
                continue
            point = round(node.lon * 100000), round(node.lat * 100000)
            if prev is None or prev == point:
                prev = point
                continue
            (x, y), (u, v) = prev, point
            prev = point
            guess = self.infer(tags, (x+u)/200000, (y+v)/200000) if f is None or b is None else 0
            forward = guess if f is None else f
            backward = guess if b is None else b
            self.counts[forward] += 1
            for i in range((min(x,u)-PAD)//CELL, (max(x,u)+PAD)//CELL+1):
                for j in range((min(y,v)-PAD)//CELL, (max(y,v)+PAD)//CELL+1):
                    self.cells[(i << 16) | j] += struct.pack(
                        "<hhhhBB", x-i*CELL, y-j*CELL, u-i*CELL, v-j*CELL, forward, backward)

    def write(self, path):
        path.parent.mkdir(exist_ok=True, parents=True)
        ordered = sorted(self.cells.items())
        offset = 8 + 8 * len(ordered)
        with path.open("wb") as out:
            out.write(struct.pack("<4sI", b"RS01", len(ordered)))
            for key, data in ordered:
                out.write(struct.pack("<II", key, offset))
                offset += len(data)
            for _, data in ordered:
                out.write(data)


if __name__ == "__main__":
    source, target = sys.argv[1:]
    settlement = Settlement()
    settlement.apply_file(source, locations=True, idx="flex_mem")
    print(len(settlement.areas), "residential polygons", flush=True)
    roads = Roads(settlement)
    roads.apply_file(source, locations=True, idx="flex_mem")
    roads.write(Path(target))
    print(roads.counts)
