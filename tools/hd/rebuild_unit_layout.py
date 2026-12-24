"""Repair HD sampling metadata without resampling or replacing any artwork.

Use the source pose's height and foot anchor, rather than fitting a wide HD pose
into a narrow source rectangle. Transparent padding and adjacent single-figure
poses are excluded before calculating the scale. Multi-person units keep their
complete formation. Death poses retain their original collapsed proportions.
"""
import argparse
import json
import statistics
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "godot/chibi_remake"


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def bounds(alpha, single, trim_rows=False):
    solid = alpha > 96
    if trim_rows:
        # A few naval and siege cells include a sliver of a neighbouring
        # mast, wheel or ladder. Require both a gap and a dominant body.
        visible_rows = np.flatnonzero(solid.sum(axis=1) >= 3)
        if len(visible_rows):
            bands = np.split(visible_rows, np.flatnonzero(np.diff(visible_rows) > 5) + 1)
            if len(bands) > 1:
                principal = max(bands, key=lambda b: int(solid[b].sum()))
                if int(solid[principal].sum()) >= solid.sum()*0.91:
                    solid[:principal[0]] = False
                    solid[principal[-1]+1:] = False
    columns = np.flatnonzero(solid.sum(axis=0) >= 3)
    rows = np.flatnonzero(solid.sum(axis=1) >= 3)
    if not len(columns) or not len(rows):
        return None
    x0, x1 = int(columns[0]), int(columns[-1]) + 1
    if single:
        # Significant empty columns separate adjacent characters, not padding
        # belonging to the current character. Keep the largest whole figure.
        splits = np.flatnonzero(np.diff(columns) > max(8, alpha.shape[0] // 20)) + 1
        groups = np.split(columns, splits)
        chosen = max(groups, key=lambda xs: int(solid[:, xs[0]:xs[-1]+1].sum()))
        x0, x1 = int(chosen[0]), int(chosen[-1]) + 1
    within = solid[:, x0:x1]
    rows = np.flatnonzero(within.sum(axis=1) >= 3)
    if not len(rows):
        return None
    return max(0, x0-1), max(0, int(rows[0])-1), min(alpha.shape[1], x1+1), min(alpha.shape[0], int(rows[-1])+2)


def _silhouettes(mask, cell):
    """Eight-connected ink runs and their area on either side of the given cell."""
    x0, y0, x1, y1 = cell
    # Keep scan lines, not an image-sized label buffer for every sprite.
    runs = [np.flatnonzero(np.diff(row)).reshape(-1, 2).tolist()
            for row in np.pad(mask, ((0, 0), (1, 1)))]
    seed = 0
    while seed < len(runs):
        if not runs[seed]:
            seed += 1
            continue
        stack = [(seed, *runs[seed].pop())]
        left, top, right, bottom = mask.shape[1], len(runs), 0, 0
        inside = pixels = 0
        while stack:
            y, a, b = stack.pop()
            left, top = min(left, a), min(top, y)
            right, bottom = max(right, b), max(bottom, y+1)
            pixels += b-a
            if y0 <= y < y1:
                inside += max(0, min(b, x1) - max(a, x0))
            for row in (y-1, y+1):
                if 0 <= row < len(runs):
                    line = runs[row]
                    for i in range(len(line)-1, -1, -1):
                        c, d = line[i]
                        if c <= b and d >= a:
                            stack.append((row, c, d))
                            line.pop(i)
        if inside:
            yield inside, pixels, (left, top, right, bottom)


def whole_pose(alpha, region):
    """Use the existing frame as a seed. Keep whole subjects, never a slice of the next pose."""
    x, y, w, h = region
    r, b = x+w, y+h
    # Only examine a pose that actually continues on the other side of a sampling edge.
    def contact(left, right):
        return np.count_nonzero((left > 96) & (right > 96)) >= 4
    if not ((x and contact(alpha[y:b, x], alpha[y:b, x-1])) or
            (r < alpha.shape[1] and contact(alpha[y:b, r-1], alpha[y:b, r])) or
            (y and contact(alpha[y, x:r], alpha[y-1, x:r])) or
            (b < alpha.shape[0] and contact(alpha[b-1, x:r], alpha[b, x:r]))):
        return region
    u, v = max(0, x-w//2), max(0, y-h//2)
    mask = alpha[v:b+h//2, u:r+w//2] > 96
    clip = x-u, y-v, r-u, b-v
    total = mask[y-v:b-v, x-u:r-u].sum()
    ink = []
    area = retained = 0
    for count, size, box in _silhouettes(mask, clip):
        # A clipped part of the next row owns only a small fraction of its
        # connected shape inside this cell. Keep subjects rooted in this cell.
        if count < 5 or count < size*0.61:
            continue
        retained += count
        area += size
        ink.append(box)
    # On crowded sheets keep the approved sampling if the candidate would
    # remove a body, reach a neighbouring pose, or distort the silhouette.
    if not ink or retained < total*0.90:
        return region
    lefts, tops, rights, bottoms = zip(*ink)
    a, c = max(0, u+min(lefts)-1), max(0, v+min(tops)-1)
    p, q = min(alpha.shape[1], u+max(rights)+1), min(alpha.shape[0], v+max(bottoms)+1)
    if not (0.65*w <= p-a <= 1.55*w and 0.65*h <= q-c <= 1.55*h):
        return region
    if mask[c-v:q-v, a-u:p-u].sum() > area*1.006:
        return region
    return [a, c, p-a, q-c]

def living_regions(uid, atlas, living, frames, textures):
    """Preserve the pose centre, its drawn height and ground contact."""
    for index in living:
        entry = frames.get(str(index))
        if entry is None or entry.get("skip"):
            continue
        path = entry.get("texture") or atlas["frames"][index].get("texture", atlas["texture"])
        if path not in textures:
            textures[path] = np.array(Image.open(PROJECT / path.removeprefix("res://")).getchannel("A"))
        old = entry["region"]
        region = whole_pose(textures[path], old)
        # Two hand-checked seams have no clear gutter. Match the old bounds
        # as well as the frame number so a new sheet won't inherit the cuts.
        # The archer's helmet meets the boot in the row above on sheet 042/07.
        if uid == 42 and index == 119 and old == [1145, 263, 302, 238]:
            region = [1144, 298, 304, 204]
        # Keep the next spear out of the first row of sheet 043/05.
        if uid == 43 and index == 81 and old == [519, 21, 239, 227]:
            region = [518, 20, 241, 224]
        if uid == 43 and index == 85 and old == [481, 248, 238, 231]:
            region = [480, 244, 240, 236]
        if region == old:
            continue
        x, y, width, height = entry["draw"]
        new_width = height * region[2] / region[3]
        entry["region"] = region
        entry["draw"] = [round(x + (width-new_width)*0.5, 5), y, round(new_width, 5), height]


def worker_regions(catalog, textures):
    """Worker pages have four columns but uneven painted row spacing.

    Recover whole poses from each column's transparent separators. Cropping the
    old uniform cells first cannot work: it both loses cargo and includes the
    next row. Require the accepted page's row count, so changed art fails loudly
    instead of silently shifting native animation indices.
    """
    result = {}
    for page in catalog["pages"]:
        if int(page["sourceId"]) != 30:
            continue
        path = "res://" + page["target"].removeprefix("godot/chibi_remake/")
        alpha = np.array(Image.open(PROJECT / path.removeprefix("res://")).getchannel("A"))
        textures[path] = alpha
        columns = int(page["columns"])
        for col in range(columns):
            x0 = round(col * alpha.shape[1] / columns)
            x1 = round((col+1) * alpha.shape[1] / columns)
            rows = np.flatnonzero((alpha[:, x0:x1] > 96).sum(axis=1) >= 3)
            bands = np.split(rows, np.flatnonzero(np.diff(rows) > 6) + 1)
            if len(bands) != int(page["rows"]) or any(not len(band) for band in bands):
                raise ValueError(f"{page['assetId']} column {col}: expected {page['rows']} separate poses")
            for row, band in enumerate(bands):
                y0, y1 = max(0, int(band[0])-1), min(alpha.shape[0], int(band[-1])+2)
                left, top, right, bottom = bounds(alpha[y0:y1, x0:x1], True)
                index = int(page["startFrame"]) + row * columns + col
                result[index] = [x0+left, y0+top, right-left, bottom-top]
    return result


def civilian_layout(entry, source):
    """Locate the four painted strides in each heading without editing PNGs."""
    texture = entry["texture"]
    alpha = np.asarray(Image.open(PROJECT / texture.removeprefix("res://")).getchannel("A"))
    columns, rows = entry["grid"]
    if (columns, rows) != (4, 6) or alpha.shape[0] % rows:
        raise ValueError(f"Unexpected civilian sheet: {texture}")
    cells = []
    row_height = alpha.shape[0] // rows
    for row in range(rows):
        y0 = row * row_height
        band = alpha[y0:y0 + row_height, :] > 96
        xs = np.flatnonzero(band.sum(axis=0) >= 3)
        groups = np.split(xs, np.flatnonzero(np.diff(xs) > 5) + 1)
        if len(groups) != columns or any(len(g) < 50 for g in groups):
            raise ValueError(f"Expected four separate figures: {texture} row {row}")
        for g in groups:
            left, right = int(g[0]) - 2, int(g[-1]) + 3
            ys = np.flatnonzero(band[:, left:right].sum(axis=1) >= 2)
            if not len(ys) or ys[0] == 0 or ys[-1] == row_height - 1:
                raise ValueError(f"Figure crosses row edge: {texture} row {row}")
            top = max(0, int(ys[0]) - 2)
            bottom = min(row_height, int(ys[-1]) + 3)
            cells.append([left, top + y0, right - left, bottom - top])
    result = {}
    for index in range(37):
        direction, stride = divmod(index, 4)
        # All four gait phases for each of five headings. Mirroring diagonals
        # preserves the north/south component and leaves the foot anchor fixed.
        slot = min(direction, 8-direction)*4+stride if index < 32 else [20,21,22,23,23][index-32]
        region = cells[slot]
        pose = source["frameBounds"][index]
        height = float(pose[3])
        if index == 35:
            height = min(height, 11.0)
        width = height * region[2] / region[3]
        bottom = float(pose[1]+pose[3])
        center = float(pose[0]) + pose[2]*0.5
        result[str(index)] = {
            "texture": texture, "region": region,
            "flipX": 20 <= index < 32,
            "draw": [round(center - width*0.5, 5), bottom-height, round(width,5), height],
        }
    return result


def infantry_sheet(entry):
    """Measure ink extents. The outstretched spears can cross a nominal cell
    boundary, so use the clear gaps in the artwork as the actual dividers."""
    texture = entry["texture"]
    alpha = np.asarray(Image.open(PROJECT / texture.removeprefix("res://")).getchannel("A"))
    solid = alpha > 130
    ys = np.flatnonzero(solid.sum(axis=1) >= 4)
    bands = np.split(ys, np.flatnonzero(np.diff(ys) > 5) + 1)
    if len(bands) != entry["grid"][1]:
        raise ValueError(f"Unexpected row count in {texture}")
    result = []
    for band in bands:
        xs = np.flatnonzero(solid[band[0]:band[-1]+1].sum(axis=0) >= 3)
        groups = np.split(xs, np.flatnonzero(np.diff(xs) > 8) + 1)
        if len(groups) != entry["grid"][0]:
            raise ValueError(f"Joined silhouettes in {texture}, row {band[0]}")
        for g in groups:
            x0, x1 = int(g[0])-4, int(g[-1])+5
            strip = solid[band[0]:band[-1]+1, x0:x1]
            rows = np.flatnonzero(strip.sum(axis=1) >= 2)
            y0, y1 = int(band[0]+rows[0])-4, int(band[0]+rows[-1])+5
            if x0 < 0 or y0 < 0 or x1 > alpha.shape[1] or y1 > alpha.shape[0]:
                raise ValueError(f"Clipped spear in {texture}")
            # Pin the body, excluding the horizontal spear and tassels.
            mass = strip.sum(axis=0)
            torso = np.flatnonzero(mass > mass.max()*0.46)
            center = float(torso.mean()) + 0.5
            result.append(([x0,y0,x1-x0,y1-y0],center))
    return result


def infantry_layout(entries, result):
    march, thrust = entries["infantry-march"], entries["infantry-thrust"]
    idle, strikes = infantry_sheet(march), infantry_sheet(thrust)
    for direction in range(8):
        source = min(direction, 8-direction)
        flip = direction > 4
        for phase in range(7):
            index = direction*7+phase
            if phase < 3:
                cell, cx = idle[source*4 + (0,3,1)[phase]]
                scale = 28.0 / 245.0
                texture = march["texture"]
            else:
                cell, cx = strikes[source*4 + phase-3]
                scale = 24.0 / 228.0
                texture = thrust["texture"]
            width, height = cell[2]*scale, cell[3]*scale
            center = (cell[2]-cx if flip else cx)*scale
            result[str(index)] = {"region": cell, "texture":texture, "flipX":flip,
                "draw":[round(32-center,5),round(35-height,5),round(width,5),round(height,5)]}
    for index, slot in zip((62,69,76,83,90),(20,21,22,23,23)):
        cell, _ = idle[slot]
        width, height = cell[2]*0.104, cell[3]*0.104
        result[str(index)] = {"region":cell, "texture":march["texture"],
            "draw":[round(32-width/2,5),round(35-height,5),round(width,5),round(height,5)]}


def formation_heading(uid, entries, atlas, clips, result):
    """Keep the original formation footprint as the anchor of every pose.
    The turn strip is the stride cycle. The walk strip is weapon action.
    Neither the source coordinates nor the animation clocks change here.
    """
    if uid == 38:
        # The old south strip contains a second rear view. Use the existing
        # painted front-facing file, without modifying either master sheet.
        for phase, frame in enumerate(clips["turn"][4]):
            source = clips["turn"][3][phase]
            use = dict(result[str(source)])
            use["texture"] = atlas["frames"][source].get("texture", atlas["texture"])
            result[str(frame)] = use
        return
    entry = entries[f"formation-{uid}-north"]
    alpha = np.asarray(Image.open(PROJECT / entry["texture"].removeprefix("res://")).getchannel("A"))
    rows, cols = 3, 4
    if entry["grid"] != [cols,rows] or alpha.shape[0] % rows or alpha.shape[1] % cols:
        raise ValueError(f"Expected 12 aligned formation cells for {uid}")
    dy, dx = alpha.shape[0]//rows, alpha.shape[1]//cols
    cells = []
    for row in range(rows):
        for col in range(cols):
            # Several separate silhouettes make up one tile. Measure the
            # complete group in its own padded cell, including the spears.
            x0, y0 = col*dx, row*dy
            ys, xs = np.nonzero(alpha[y0:y0+dy,x0:x0+dx] > 130)
            if not len(xs) or min(xs.min(),ys.min(),dx-1-xs.max(),dy-1-ys.max()) < 5:
                raise ValueError(f"Incomplete formation {uid} at {col}/{row}")
            cells.append([int(x0+xs.min()-4),int(y0+ys.min()-4),int(xs.max()-xs.min()+9),int(ys.max()-ys.min()+9)])
    width, height, center, foot = (50, 47, 52, 54) if uid == 41 else (53, 51, 56, 60)

    def pose(index, row, phase, flip=False):
        rect = cells[row*4+phase]
        # Fixed world bounds suppress subpixel sway in generated margins.
        # Keep the bottom of each formation planted as spears tip forward.
        h = height if row < 2 else round(height * min(1., rect[3]/cells[8][3]), 4)
        result[str(index)] = {"texture":entry["texture"],"region":rect,"flipX":flip,
                              "skip":False,"draw":[center-width/2,round(foot-h,4),width,h]}
    for direction in (0,1,7):
        for phase, index in enumerate(clips["turn"][direction]):
            pose(index, 0 if direction == 0 else 1, phase, direction == 7)
    action = clips["walk"][0]
    for i, index in enumerate(action):
        pose(index, 2, (0,1,2,3,3,2,1,0)[i * 8 // len(action)])


def main(check=False):
    manifest = read(PROJECT / "art/full/manifest.json")
    catalog = read(PROJECT / "art/production/catalog.json")
    definitions = read(PROJECT / "data/db/production_units.json")["units"]
    for path in sorted((PROJECT / "data").glob("chibi*.json")):
        for uid, definition in read(path)["units"].items():
            definitions.setdefault(uid, definition)
    # Map tables omit the flagship body created for deployed naval officers
    # and some special sprites that cannot be recruited directly.
    for uid, definition in read(PROJECT / "data/db/unit_definitions.json")["units"].items():
        definitions.setdefault(uid, definition)
    layouts, textures = {}, {}
    worker = worker_regions(catalog, textures)
    for source in catalog["assets"]:
        if source.get("category") != "units":
            continue
        uid = int(source["sourceId"])
        if uid in (27, 28):
            layouts[str(uid)] = civilian_layout(manifest["runtimeAssets"][f"civilian-{uid}"], source)
            continue
        atlas = manifest["atlases"].get(str(uid), {})
        clips = definitions.get(str(uid), {}).get("clips", {})
        turn_all = {f for row in clips.get("turn", []) for f in row}
        turn = {f for f in turn_all if source["frameBounds"][f]}
        moving = turn_all | {f for row in clips.get("walk", []) for f in row}
        living = {f for name, rows in clips.items() if name != "die" for row in rows for f in row}
        stature = statistics.median(source["frameBounds"][f][3] for f in turn) if turn else None
        ground = statistics.median(source["frameBounds"][f][1]+source["frameBounds"][f][3] for f in turn) if turn else None
        result = {}
        for index, entry in enumerate(atlas.get("frames", [])):
            pose = source["frameBounds"][index]
            if pose is None or entry.get("skip") or entry.get("original"):
                continue
            path = entry.get("texture", atlas["texture"])
            if path not in textures:
                textures[path] = np.array(Image.open(PROJECT / path.removeprefix("res://")).getchannel("A"))
            x, y, w, h = worker[index] if uid == 30 else map(int, entry["region"])
            crop = bounds(textures[path][y:y+h, x:x+w], uid in {29, 30, 31, 32, 33, 35, 36, 45},
                          uid in {34,46,47,48,49,50,51,52} and index in living)
            if crop is None:
                continue
            left, top, right, bottom = crop
            width, height = right-left, bottom-top
            # Height and bottom come from the actual source pose, so carrying
            # a bundle grows the cargo, not the worker; fallen poses stay low.
            display_h = float(pose[3])
            foot = float(pose[1]+pose[3])
            if stature is not None and index in moving:
                # Some source action rows include a raised weapon. Generated
                # figures do not always repeat that silhouette exactly: keep
                # normal living stature within 10%, not a weapon-sized body.
                display_h = max(stature*0.9, min(stature*1.1, display_h))
                foot = max(ground-1, min(ground+1, foot))
            display_w = display_h * width / height
            cx = float(pose[0]) + float(pose[2]) * 0.5
            result[str(index)] = {"region": [x+left, y+top, width, height],
                                  "draw": [round(cx-display_w*0.5, 5), round(foot-display_h, 5), round(display_w, 5), display_h]}
        # A few historical clip rows reference blank/source-label cells. Hold
        # the nearest real pose in the same source-facing row; never make an
        # otherwise living unit disappear. Simulation action phases stay intact.
        group_columns = int(source.get("sourceGroupColumns", 1))
        available = [int(f) for f in result]
        for index in sorted(living):
            if str(index) in result or not available:
                continue
            same_row = [f for f in available if f // group_columns == index // group_columns]
            nearest = min(same_row or available, key=lambda f: abs(f-index))
            replacement = dict(result[str(nearest)])
            replacement["texture"] = atlas["frames"][nearest].get("texture", atlas["texture"])
            replacement["skip"] = False
            result[str(index)] = replacement
        if uid == 32:
            infantry_layout(manifest["runtimeAssets"], result)
        if uid in (38, 41, 43):
            formation_heading(uid, manifest["runtimeAssets"], atlas, clips, result)
        living_regions(uid, atlas, living, result, textures)
        layouts[str(uid)] = result
    output = {"source": "HD pixels + art/production/catalog.json source frameBounds; tools/hd/rebuild_unit_layout.py",
              "units": layouts}
    target = PROJECT / "data/db/unit_display_layout.json"
    body = json.dumps(output, ensure_ascii=False, separators=(",", ":"))+"\n"
    if check:
        if target.read_text(encoding="utf-8") != body:
            raise SystemExit("Unit display data differs from the HD sheets. Run tools/hd/rebuild_unit_layout.py.")
    else:
        target.write_text(body, encoding="utf-8")
    print(f"Unit display layouts: {len(layouts)} types, {sum(map(len, layouts.values()))} poses; no image bytes changed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare the computed layout without writing it")
    main(parser.parse_args().check)
