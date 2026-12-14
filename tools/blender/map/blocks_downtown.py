"""Layout of the rest of downtown Greenville for assemble.py. Main/Cedar, the reviewed block, stays in block_main_cedar.py.

Each lot is a size in 12-stud modules. assemble.py matches it to a real downtown Greensboro building (OpenStreetMap, ODbL) with
the same street frontage and at least that depth, one real building per lot. Names, floors and front walls come from
tools/map/downtown.js: fronts stay on the old lines because registers, drop points and driveways sit against them.
The long single boxes in the old map are split into rows of narrower buildings. New tenants are "FOR LEASE" until the game needs them.

GPD HQ and the town square are not here: both are custom builds in downtown_places.js.
Positions are Roblox studs (x east, z south). at = north-west corner, nx = modules east-west, nz = modules north-south.
street: first side is the front, the rest are side streets. door counts modules left to right, seen from the street.
ground: shop, home, civic, fire or deck.
"""
from block_main_cedar import BRICK, STONE, IRON, look

WHITE, GREY, SLATE = (236, 230, 216), (178, 180, 182), (92, 100, 112)
GREEN, NAVY, WINE, OCHRE, BLACK, TEAL = (36, 82, 66), (40, 62, 104), (122, 36, 40), (176, 116, 40), (44, 46, 50), (40, 96, 104)
CONCRETE, LIME, SAND = (158, 158, 154), (200, 192, 174), (206, 188, 156)


def lot(name, at, nx, nz, floors, street, window, palette, door, sign="FOR LEASE", ground="shop", **o):
    return dict(name=name, at=at, nx=nx, ny=nz, floors=floors, street=street, window=window, palette=palette, door=door, sign=sign, ground=ground, **o)


def shop(name, at, nx, nz, floors, street, wall, front, door, window="window_bay", sign="FOR LEASE", **o):
    """Street shop: the awning matches the painted front."""
    trim = o.pop("trim", STONE)
    return lot(name, at, nx, nz, floors, street, window, look(wall, trim=trim, front=front, awning=o.pop("cloth", front)), door, sign, awning=True, **o)


def plain(wall, trim=STONE, mat="Brick", **o):
    """No shopfront paint: the ground floor matches the trim."""
    return look(wall, trim=trim, front=trim, wall_mat=mat, door=o.pop("door", IRON), **o)


BLOCKS = [
    dict(name="Union/Foundry", file="union_foundry", replaces=["Bus Terminal"], lots=[
        lot("Bus Terminal", (-415, -407), 10, 6, 1, "S", "window_bay", look(LIME, trim=WHITE, front=NAVY, awning=NAVY, wall_mat="Limestone"), [4, 5], "BUS TERMINAL", awning=True),
    ]),
    dict(name="Garage", file="garage", replaces=["Garage"], lots=[
        lot("Garage", (-410, -161), 10, 11, 5, "ENSW", "deck_bay", plain(CONCRETE, (120, 122, 124), "Concrete"), [3, 7], "CITY PARKING", "deck"),
    ]),
    dict(name="Main/Union", file="main_union", replaces=["SBI Office", "Corner Store", "Theater"], lots=[
        lot("SBI Office", (51, -432), 5, 6, 5, "WN", "window_wide", plain(SLATE, (60, 66, 76), "Concrete", frame=IRON), [3], "STATE BUREAU OF INVESTIGATION", "home"),
        shop("Corner Store", (51, -302), 5, 4, 2, "WS", BRICK["red"], GREEN, [2], sign="QUIK MART"),
        lot("Theater", (123, -418), 4, 6, 3, "EN", "window_pair", look(SAND, trim=WHITE, front=WINE, awning=WINE), [2, 3], "THE GRAND THEATER", awning=True),
        shop("Court St 1", (123, -346), 4, 3, 2, "E", BRICK["brown"], OCHRE, [1], "window_pair"),
        shop("Court St 2", (123, -310), 4, 3, 3, "ES", BRICK["cream"], TEAL, [1]),
    ]),
    dict(name="City Hall", file="city_hall", replaces=["City Hall"], lots=[
        lot("City Hall", (264, -400), 11, 10, 4, "SEWN", "civic_window", plain(LIME, (224, 218, 202), "Limestone"), [5], "GREENVILLE CITY HALL", "civic"),
    ]),
    dict(name="Court/Harbor", file="court_harbor", replaces=["Job Center", "Realty"], lots=[
        lot("Job Center", (238, -179), 6, 6, 2, "WN", "window_wide", plain(BRICK["tan"], WHITE, frame=IRON), [2], "JOB CENTER", "home"),
        shop("Realty", (238, -61), 6, 5, 3, "SW", BRICK["cream"], NAVY, [4], sign="OCEAN COUNTY REALTY"),
        lot("Pelican Apartments", (360, -170), 5, 8, 6, "EN", "window_bay", plain(BRICK["red"], WHITE), [4], "PELICAN APARTMENTS", "home"),
        shop("Harbor St 1", (360, -74), 5, 3, 4, "E", BRICK["tan"], BLACK, [1], "window_pair"),
        shop("Harbor St 2", (360, -38), 5, 3, 3, "ES", BRICK["brown"], GREEN, [1]),
    ]),
    dict(name="Fire Station 1", file="fire_station", replaces=["Fire Station 1"], lots=[
        lot("Fire Station 1", (-411, 101), 12, 7, 2, "SEWN", "window_bay", plain(BRICK["red"], WHITE, door=(176, 40, 36)), [5], "OCEAN COUNTY FIRE STATION 1", "fire", bays=[1, 3, 8, 10]),   # bays line up with the four driveways on Water St
    ]),
    dict(name="Main/Water", file="main_water", replaces=["Shops"], lots=[
        shop("Main St 5", (-110, 98), 5, 3, 3, "EN", BRICK["cream"], GREEN, [1]),
        shop("Shops", (-110, 134), 5, 4, 2, "E", BRICK["brown"], NAVY, [2], "window_pair", sign="CAROLINA JEWELERS"),
        shop("Main St 6", (-110, 182), 5, 3, 4, "E", BRICK["red"], BLACK, [1]),
        shop("Main St 7", (-110, 218), 5, 3, 2, "ES", BRICK["tan"], WINE, [1], "window_pair"),
        lot("Cedar Court", (-193, 102), 5, 8, 4, "WN", "window_bay", plain(BRICK["brown"], STONE), [4], "CEDAR COURT", "home"),
        shop("Cedar St 1", (-193, 198), 5, 5, 2, "WS", BRICK["tan"], TEAL, [2], "window_pair"),
    ]),
    dict(name="Courthouse", file="courthouse", replaces=["Courthouse"], lots=[
        lot("Courthouse", (58, 112), 9, 11, 3, "WNSE", "civic_window", plain(LIME, (224, 218, 202), "Limestone"), [5], "OCEAN COUNTY COURTHOUSE", "civic"),
    ]),
    dict(name="Hotel", file="hotel", replaces=["Hotel", "Restaurants"], lots=[
        lot("Hotel", (249, 107), 7, 9, 7, "NW", "window_bay", plain(SAND, WHITE), [3], "HOTEL GREENVILLE", "home"),
        shop("Water St 1", (249, 215), 7, 3, 2, "SW", BRICK["red"], OCHRE, [3]),
        shop("Harbor St 3", (379, 113), 5, 3, 3, "EN", BRICK["tan"], NAVY, [1]),
        shop("Restaurants", (379, 149), 5, 5, 2, "E", BRICK["red"], BLACK, [2], "window_pair", sign="HARBOR GRILL", cloth=WINE),
        shop("Harbor St 4", (379, 209), 5, 4, 3, "ES", BRICK["cream"], TEAL, [1]),
    ]),
    dict(name="Cedar/Riverside", file="cedar_riverside", replaces=["Pawn + Arms", "Lofts"], lots=[
        shop("Pawn + Arms", (-392, 365), 6, 6, 2, "N", BRICK["tan"], BLACK, [3], "window_pair", sign="CAROLINA ARMS", cloth=GREEN),
        shop("Riverside 1", (-392, 437), 6, 5, 3, "S", BRICK["brown"], NAVY, [2]),
        lot("Lofts", (-305, 352), 4, 8, 4, "EN", "window_wide", plain(BRICK["red"], STONE, frame=IRON), [3], "CEDAR LOFTS", "home"),
        shop("Cedar St 2", (-305, 448), 4, 5, 3, "ES", BRICK["cream"], WINE, [2]),
    ]),
    dict(name="Main/Riverside", file="main_riverside", replaces=["Brewery", "Apartments"], lots=[
        shop("Main St 8", (-110, 358), 5, 3, 3, "EN", BRICK["tan"], GREEN, [1]),
        shop("Main St 9", (-110, 394), 5, 3, 2, "E", BRICK["cream"], WINE, [1], "window_pair"),
        lot("Brewery", (-170, 430), 10, 6, 2, "ES", "window_wide", look(BRICK["red"], trim=GREY, front=BLACK, awning=OCHRE, frame=IRON), [2, 3], "FOUNDRY BREWING CO"),
        shop("Cedar St 3", (-183, 358), 4, 5, 2, "WN", BRICK["brown"], OCHRE, [2], "window_pair"),
        lot("Riverfront Apartments", (50, 358), 6, 12, 5, "WNS", "window_bay", plain(BRICK["cream"], WHITE), [3, 8], "RIVERFRONT APARTMENTS", "home"),
        lot("Court St 3", (136, 358), 4, 4, 3, "EN", "window_bay", plain(BRICK["red"], STONE), [1], None, "home"),
        lot("Court St 4", (136, 406), 4, 4, 3, "E", "window_pair", plain(BRICK["tan"], WHITE), [2], None, "home"),
        lot("Court St 5", (136, 454), 4, 4, 3, "ES", "window_bay", plain(BRICK["brown"], STONE), [1], None, "home"),
    ]),
]
