"""Layout of the Main/Cedar block (Cedar St, Main St, College Ave, Market St) for assemble.py.

Footprints start as real downtown Greensboro buildings (OpenStreetMap, ODbL), picked by their centre in the Blosm import.
Widths are the real ones snapped to 12-stud modules. Depths are trimmed, because Greenville blocks are about half as deep. Fronts sit behind 18-stud sidewalks on Main and Market and 16 on Cedar and College.
Names, floors and street sides come from tools/map/downtown.js. Positions are Roblox studs (x east, z south).
"""
NAME = "Main/Cedar"
FILE = "main_cedar"
REPLACES = ["Bank", "Offices", "Diner"]      # folders in the old downtown.model.json this block stands in for
BASE_Y = .44                                 # top of the block paving in build_downtown.js

BRICK = {"red": (142, 72, 56), "brown": (112, 74, 58), "tan": (184, 156, 122), "cream": (206, 196, 174)}
STONE, IRON, GLASS, ROOF, METAL = (214, 206, 188), (38, 42, 48), (66, 88, 106), (74, 74, 76), (146, 150, 154)


def look(wall, trim=STONE, front=IRON, awning=(150, 44, 40), wall_mat="Brick", frame=(232, 228, 216), door=None):
    return {"Wall": (wall, wall_mat, 0), "Trim": (trim, "Concrete", 0), "Glass": (GLASS, "Glass", .12), "Frame": (frame, "SmoothPlastic", 0),
            "Front": (front, "SmoothPlastic", 0), "Door": (door or front, "SmoothPlastic", 0), "AwningA": (awning, "Fabric", 0),
            "AwningB": ((236, 230, 214), "Fabric", 0), "Roof": (ROOF, "Concrete", 0), "Metal": (METAL, "Metal", 0)}


# osm: centre of the real footprint (metres in the Blosm scene), width = side along the street.
# at: north-west corner in studs. street: first side is the front, the rest are side streets.
def lot(name, osm, at, street_len, depth, floors, street, window, palette, **o):
    return dict(name=name, osm=osm, at=at, street_len=street_len, depth=depth, floors=floors, street=street, window=window, palette=palette, **o)


LOTS = [
    # Main St row, north to south. The first four are neighbours on the same real block face (South Elm St, west side). Main St 4 is matched by assemble.py: the wider sidewalks cost the row one module.
    lot("Main St 1", (104.0, -183.7), (-122, -181), 4, 6, 3, "EN", "window_bay", look(BRICK["red"], front=(34, 58, 50), awning=(36, 82, 66)), awning=True, door=[1], sign="FOR LEASE"),
    lot("Main St 2", (110.6, -168.7), (-110, -133), 2, 5, 2, "E", "window_pair", look(BRICK["cream"], trim=(236, 230, 216), front=(96, 34, 34), awning=(150, 44, 40)), awning=True, door=[1], sign="FOR LEASE"),
    lot("Bank", (111.3, -131.3), (-122, -109), 5, 6, 6, "E", "window_bay", look((200, 192, 174), trim=(224, 218, 202), front=(176, 166, 146), wall_mat="Limestone", frame=(50, 56, 62), door=(50, 56, 62)), door=[2], sign="GREENVILLE SAVINGS BANK"),
    lot("Main St 3", (110.3, -175.0), (-110, -49), 2, 5, 2, "E", "window_pair", look(BRICK["brown"], front=(40, 62, 104), awning=(40, 62, 104)), awning=True, door=[0], sign="FOR LEASE"),
    lot("Main St 4", None, (-122, -25), 2, 6, 3, "ES", "window_bay", look(BRICK["tan"], trim=(232, 224, 206), front=(52, 46, 42), awning=(176, 116, 40)), awning=True, door=[1], sign="FOR LEASE"),
    # Cedar St side
    lot("Offices", (61, -144), (-202, -181), 7, 5, 8, "WN", "window_wide", look((104, 112, 122), trim=(178, 180, 182), front=(58, 64, 72), wall_mat="Concrete", frame=(40, 44, 50)), door=[3], sign="CAPE RIVER TOWER"),
    lot("Diner", (23, 55), (-202, -64), 5, 5, 1, "SW", "window_bay", look((150, 62, 50), trim=(220, 212, 196), front=(196, 190, 178), awning=(150, 62, 50)), awning=True, door=[2], sign="MAIN ST DINER"),
]
