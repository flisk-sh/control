#!/usr/bin/env python3
"""Makes a building model (IFC) from a plain description of a one-storey house, so an AI writes numbers and not geometry.

  house.py house.json model.ifc      checks the description, writes the model, prints what does not fit the task

All sizes are metres, 0 is the finished floor. x goes right on the plan, y goes up. See house.example.json.

  name       text
  height     ceiling height, 2.8 when left out
  walls      id, kind (external, bearing, partition), box [x0, y0, x1, y1]; optional base, top, gable (goes up to the roof), colour
  openings   id, wall, kind (window, door), at (where it starts, measured on the plan along the wall), width, height, sill (0)
  rooms      number, name, outline [[x, y], ...] or box; area (what the task says, to compare)
  roof       pitch in degrees, ridge (height of the top), box; optional thickness, colour. The ridge runs along the longer side
  slabs      name, box or outline, top, thickness; optional colour
  columns, boxes   name, box, base, top; optional colour, and class for a box (IfcFurniture when left out)
  axes       {"x": {"1": 0.3, ...}, "y": {"A": 0.3, ...}}
  layers     {"external": [["Aerated concrete", 240], ["Insulation", 200]]}: what each kind of wall is made of, in millimetres

Exit code 0: written. 1: the description is wrong, nothing is written. The report is one line of JSON.
"""
import json
import math
import sys

KINDS = {'external': '#d9d9d4', 'bearing': '#efefea', 'partition': '#efefea'}
LIMIT = {'walls': 400, 'openings': 400, 'rooms': 200, 'slabs': 100, 'columns': 200, 'boxes': 600}
CLASSES = {'IfcFurniture', 'IfcSanitaryTerminal', 'IfcCovering', 'IfcChimney', 'IfcBeam', 'IfcSlab', 'IfcBoiler', 'IfcElectricAppliance'}


class Wrong(Exception):
    pass


def number(v, where, low=-1000, high=1000):
    if isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v) or not low <= v <= high:
        raise Wrong(f'{where}: a number from {low} to {high} is needed, not {v!r}')
    return float(v)


def box(v, where):
    if not isinstance(v, list) or len(v) != 4:
        raise Wrong(f'{where}: box is [x0, y0, x1, y1]')
    x0, y0, x1, y1 = (number(n, where) for n in v)
    if x1 <= x0 or y1 <= y0:
        raise Wrong(f'{where}: the box has no size; x1 must be more than x0 and y1 more than y0')
    return x0, y0, x1, y1


def outline(item, where):
    if 'box' in item:
        x0, y0, x1, y1 = box(item['box'], where)
        return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    points = item.get('outline')
    if not isinstance(points, list) or len(points) < 3 or any(not isinstance(p, list) or len(p) != 2 for p in points):
        raise Wrong(f'{where}: outline is a list of at least 3 points [x, y]')
    points = [(number(x, where), number(y, where)) for x, y in points]
    if points[0] == points[-1]:
        points.pop()
    if signed(points) < 0:
        points.reverse()
    return points


def signed(points):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:] + points[:1])) / 2


def text(v, where, long=120):
    if not isinstance(v, (str, int)) or not str(v).strip() or len(str(v)) > long:
        raise Wrong(f'{where}: a short text is needed')
    return str(v).strip()


def along_x(b):
    return b[2] - b[0] >= b[3] - b[1]


class Roof:
    def __init__(self, r):
        self.box = box(r.get('box'), 'roof')
        self.pitch = number(r.get('pitch'), 'roof pitch', 1, 75)
        self.ridge = number(r.get('ridge'), 'roof ridge', 1, 50)
        self.thickness = number(r.get('thickness', 0.3), 'roof thickness', 0.01, 2)
        self.x = along_x(self.box)  # the ridge runs along x
        self.middle = (self.box[1] + self.box[3]) / 2 if self.x else (self.box[0] + self.box[2]) / 2
        self.tan = math.tan(math.radians(self.pitch))
        self.drop = self.thickness / math.cos(math.radians(self.pitch))

    def top(self, v):
        return self.ridge - self.tan * abs(v - self.middle)

    def under(self, v):
        return self.top(v) - self.drop


def check(d):
    """Reads the description into plain numbers. Everything wrong is an error; what only differs from the task is a note."""
    if not isinstance(d, dict):
        raise Wrong('the description is one JSON object')
    for key, most in LIMIT.items():
        if not isinstance(d.get(key, []), list) or len(d.get(key, [])) > most:
            raise Wrong(f'{key}: a list of at most {most}')
    notes = []
    height = number(d.get('height', 2.8), 'height', 1.8, 20)
    roof = Roof(d['roof']) if d.get('roof') else None
    walls = {}
    for w in d.get('walls', []):
        name = text(w.get('id'), 'a wall')
        if name in walls:
            raise Wrong(f'wall {name} is there twice')
        if w.get('kind') not in KINDS:
            raise Wrong(f'wall {name}: kind is one of {", ".join(KINDS)}')
        b = box(w.get('box'), f'wall {name}')
        if min(b[2] - b[0], b[3] - b[1]) > 1.5:
            raise Wrong(f'wall {name} is more than 1.5 m thick: check its box')
        walls[name] = {**w, 'box': b, 'base': number(w.get('base', 0), f'wall {name}'), 'top': number(w.get('top', height), f'wall {name}'), 'gable': bool(w.get('gable'))}
        if walls[name]['gable'] and not roof:
            raise Wrong(f'wall {name} is a gable and there is no roof')
    if not walls:
        raise Wrong('walls: at least one is needed')
    openings, seen = [], set()
    for o in d.get('openings', []):
        name = text(o.get('id'), 'an opening')
        if name in seen:
            raise Wrong(f'opening {name} is there twice')
        seen.add(name)
        if o.get('kind') not in ('window', 'door'):
            raise Wrong(f'opening {name}: kind is window or door')
        w = walls.get(str(o.get('wall')))
        if not w:
            raise Wrong(f'opening {name}: there is no wall {o.get("wall")!r}')
        at, width, high, sill = number(o.get('at'), name), number(o.get('width'), name, 0.1, 30), number(o.get('height'), name, 0.1, 10), number(o.get('sill', 0), name, -1, 10)
        a, b = (w['box'][0], w['box'][2]) if along_x(w['box']) else (w['box'][1], w['box'][3])
        if at < a - 1e-6 or at + width > b + 1e-6:
            raise Wrong(f'opening {name} ({at:.2f} to {at + width:.2f}) goes out of wall {o["wall"]} ({a:.2f} to {b:.2f})')
        for other in openings:
            if other['wall'] == str(o['wall']) and at < other['at'] + other['width'] - 1e-6 and other['at'] < at + width - 1e-6 and sill < other['sill'] + other['height'] and other['sill'] < sill + high:
                raise Wrong(f'openings {other["id"]} and {name} overlap')
        openings.append({'id': name, 'kind': o['kind'], 'wall': str(o['wall']), 'at': at, 'width': width, 'height': high, 'sill': sill, 'panes': int(number(o.get('panes', 1), name, 1, 12))})
    rooms = []
    for r in d.get('rooms', []):
        label = f'room {r.get("number", r.get("name"))}'
        points = outline(r, label)
        made = signed(points)
        asked = number(r['area'], label, 0.1, 10000) if r.get('area') is not None else None
        if asked and abs(made - asked) / asked > 0.02:
            notes.append(f'{label}: {made:.2f} m2 in the model, {asked:.2f} m2 in the task')
        rooms.append({'number': text(r.get('number', len(rooms) + 1), label), 'name': text(r.get('name'), label), 'points': points, 'area': made, 'asked': asked})
    return {'height': height, 'roof': roof, 'walls': walls, 'openings': openings, 'rooms': rooms, 'notes': notes}


def build(d, c, path):
    import ifcopenshell
    import ifcopenshell.api
    import numpy as np
    run = ifcopenshell.api.run
    f = run('project.create_file', version='IFC4')
    project = run('root.create_entity', f, ifc_class='IfcProject', name=text(d.get('name', 'House'), 'name'))
    run('unit.assign_unit', f, length={'is_metric': True, 'raw': 'METERS'})
    model = run('context.add_context', f, context_type='Model')
    body = run('context.add_context', f, context_type='Model', context_identifier='Body', target_view='MODEL_VIEW', parent=model)
    site, house, floor = (run('root.create_entity', f, ifc_class=k, name=n) for k, n in (('IfcSite', 'Site'), ('IfcBuilding', 'Building'), ('IfcBuildingStorey', 'Ground floor')))
    for child, parent in ((site, project), (house, site), (floor, house)):
        run('aggregate.assign_object', f, products=[child], relating_object=parent)
    styles, count = {}, {}

    def style(colour, clear=0.0):
        if (colour, clear) not in styles:
            if not (isinstance(colour, str) and len(colour) == 7 and colour[0] == '#'):
                raise Wrong(f'colour {colour!r}: write it as #rrggbb')
            try:
                r, g, b = (int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5))
            except ValueError:
                raise Wrong(f'colour {colour!r}: write it as #rrggbb') from None
            s = run('style.add_style', f, name=colour)
            run('style.add_surface_style', f, style=s, ifc_class='IfcSurfaceStyleShading', attributes={'SurfaceColour': {'Name': None, 'Red': r, 'Green': g, 'Blue': b}, 'Transparency': clear})
            styles[colour, clear] = s
        return styles[colour, clear]

    def solid(points, depth, origin, x, z):
        """A prism: a flat outline in the plane at origin with the directions x and z (its normal), pushed along z."""
        ring = [f.createIfcCartesianPoint((float(a), float(b))) for a, b in [*points, points[0]]]
        place = f.createIfcAxis2Placement3D(f.createIfcCartesianPoint(tuple(map(float, origin))), f.createIfcDirection(tuple(map(float, z))), f.createIfcDirection(tuple(map(float, x))))
        return f.createIfcExtrudedAreaSolid(f.createIfcArbitraryClosedProfileDef('AREA', None, f.createIfcPolyline(ring)), place, f.createIfcDirection((0.0, 0.0, 1.0)), float(depth))

    def up(points, z0, z1):
        return solid(points, z1 - z0, (0, 0, z0), (1, 0, 0), (0, 0, 1))

    def side(points, a0, a1, x):
        """An outline drawn in (y, z) and pushed along x, or drawn in (x, z) and pushed along y."""
        if x:
            return solid(points, a1 - a0, (a0, 0, 0), (0, 1, 0), (1, 0, 0))
        return solid([(-p, q) for p, q in points][::-1], a1 - a0, (0, a0, 0), (-1, 0, 0), (0, 1, 0))

    def add(kind, name, parts, place=True):
        e = run('root.create_entity', f, ifc_class=kind, name=str(name))
        for item, look in parts:
            if look:
                f.createIfcStyledItem(item, [look], None)
        run('geometry.assign_representation', f, product=e, representation=f.createIfcShapeRepresentation(body, 'Body', 'SweptSolid', [i for i, _ in parts]))
        run('geometry.edit_object_placement', f, product=e, matrix=np.eye(4))
        if kind == 'IfcSpace':
            run('aggregate.assign_object', f, products=[e], relating_object=floor)
        elif place:
            run('spatial.assign_container', f, products=[e], relating_structure=floor)
        count[kind] = count.get(kind, 0) + 1
        return e

    types = {}
    for kind, layers in (d.get('layers') or {}).items():
        if kind not in KINDS or not isinstance(layers, list):
            raise Wrong(f'layers: {kind!r} is not a kind of wall')
        types[kind] = run('root.create_entity', f, ifc_class='IfcWallType', name=f'{kind}: ' + ' + '.join(f'{m} {t}' for m, t in layers))
        made = run('material.add_material_set', f, name=kind, set_type='IfcMaterialLayerSet')
        for material, mm in layers:
            layer = run('material.add_layer', f, layer_set=made, material=run('material.add_material', f, name=text(material, 'layers')))
            run('material.edit_layer', f, layer=layer, attributes={'LayerThickness': number(mm, 'layers', 0.5, 2000) / 1000})
        run('material.assign_material', f, products=[types[kind]], type='IfcMaterialLayerSet', material=made)

    roof, entity = c['roof'], {}
    for name, w in c['walls'].items():
        x0, y0, x1, y1 = w['box']
        look = style(w.get('colour') or KINDS[w['kind']])
        a, b = (y0, y1) if roof and roof.x else (x0, x1)
        if w['gable'] and along_x(w['box']) != roof.x:  # it stands across the ridge: it gets the slope of the roof
            ridge = [(roof.middle, roof.under(roof.middle))] if a < roof.middle < b else []
            shape = side([(a, w['base']), (b, w['base']), (b, roof.under(b)), *ridge, (a, roof.under(a))], *((x0, x1) if roof.x else (y0, y1)), roof.x)
        else:
            top = min(roof.under(a), roof.under(b)) if w['gable'] else w['top']
            shape = up([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], w['base'], top)
        entity[name] = add('IfcWall', name, [(shape, look)])
        if w['kind'] in types:
            run('type.assign_type', f, related_objects=[entity[name]], relating_type=types[w['kind']])
    frame, glass, leaf = style('#2f3336'), style('#9fc4d6', 0.7), style('#8a6f52')
    for o in c['openings']:
        w = c['walls'][o['wall']]
        x0, y0, x1, y1 = w['box']
        x = along_x(w['box'])
        a, b, low, high = o['at'], o['at'] + o['width'], o['sill'], o['sill'] + o['height']

        def bar(p, q, r, s, depth, look):  # from p to q along the wall, from r to s up, in the middle of the wall
            m = ((y0 + y1) if x else (x0 + x1)) / 2
            points = [(p, m - depth / 2), (q, m - depth / 2), (q, m + depth / 2), (p, m + depth / 2)]
            return up(points if x else [(v, u) for u, v in points][::-1], r, s), look
        hole = [(a, y0 - 0.05), (b, y0 - 0.05), (b, y1 + 0.05), (a, y1 + 0.05)] if x else [(x0 - 0.05, a), (x1 + 0.05, a), (x1 + 0.05, b), (x0 - 0.05, b)]
        opening = add('IfcOpeningElement', f'Opening {o["id"]}', [(up(hole, low, high), None)], place=False)
        run('feature.add_feature', f, feature=opening, element=entity[o['wall']])
        t = min(0.07, o['width'] / 6, o['height'] / 6)
        window = o['kind'] == 'window'
        parts = [bar(a, a + t, low, high, 0.07, frame), bar(b - t, b, low, high, 0.07, frame), bar(a + t, b - t, high - t, high, 0.07, frame)]
        if window:
            parts.append(bar(a + t, b - t, low, low + t, 0.07, frame))
        parts += [bar(a + o['width'] * i / o['panes'] - t / 2, a + o['width'] * i / o['panes'] + t / 2, low + t, high - t, 0.07, frame) for i in range(1, o['panes'])]
        parts.append(bar(a + t, b - t, low + (t if window else 0), high - t, 0.03, glass if window else leaf))
        e = add('IfcWindow' if window else 'IfcDoor', o['id'], parts)
        e.OverallWidth, e.OverallHeight = o['width'], o['height']
        run('feature.add_filling', f, opening=opening, element=e)
    for s in d.get('slabs', []):
        name = text(s.get('name'), 'a slab')
        top = number(s.get('top'), name)
        add('IfcSlab', name, [(up(outline(s, name), top - number(s.get('thickness'), name, 0.01, 3), top), style(s.get('colour', '#b9b4aa')))])
    for key, kind in (('columns', 'IfcColumn'), ('boxes', None)):
        for s in d.get(key, []):
            name = text(s.get('name'), key)
            cls = kind or s.get('class', 'IfcFurniture')
            if cls not in CLASSES | {'IfcColumn'}:
                raise Wrong(f'{name}: class is one of {", ".join(sorted(CLASSES))}')
            base, top = number(s.get('base', 0), name), number(s.get('top'), name)
            if top <= base:
                raise Wrong(f'{name}: top must be more than base')
            add(cls, name, [(up(outline(s, name), base, top), style(s.get('colour', '#c8a882' if cls == 'IfcFurniture' else '#d9d9d4')))])
    if roof:
        x0, y0, x1, y1 = roof.box
        a, b, m = (y0, y1, roof.middle) if roof.x else (x0, x1, roof.middle)
        look = style(d['roof'].get('colour', '#3d4246'))
        for name, points in (('Roof 1', [(a, roof.under(a)), (m, roof.under(m)), (m, roof.top(m)), (a, roof.top(a))]), ('Roof 2', [(m, roof.under(m)), (b, roof.under(b)), (b, roof.top(b)), (m, roof.top(m))])):
            add('IfcRoof', name, [(side(points, *((x0, x1) if roof.x else (y0, y1)), roof.x), look)])
    for r in c['rooms']:
        e = add('IfcSpace', r['number'], [(up(r['points'], 0, c['height']), None)])
        e.LongName = r['name']
        q = run('pset.add_qto', f, product=e, name='Qto_SpaceBaseQuantities')
        run('pset.edit_qto', f, qto=q, properties={'NetFloorArea': round(r['area'], 2)})
    axes = d.get('axes') or {}
    if axes.get('x') and axes.get('y'):
        boxes = [w['box'] for w in c['walls'].values()]
        x0, y0, x1, y1 = min(b[0] for b in boxes) - 2.5, min(b[1] for b in boxes) - 2.5, max(b[2] for b in boxes) + 2.5, max(b[3] for b in boxes) + 2.5
        grid = run('root.create_entity', f, ifc_class='IfcGrid', name='Axes')

        def line(tag, a, b):
            return f.createIfcGridAxis(text(tag, 'axes', 8), f.createIfcPolyline([f.createIfcCartesianPoint(tuple(map(float, p))) for p in (a, b)]), True)
        grid.UAxes = [line(t, (number(v, 'axes'), y0), (v, y1)) for t, v in axes['x'].items()]
        grid.VAxes = [line(t, (x0, number(v, 'axes')), (x1, v)) for t, v in axes['y'].items()]
        run('geometry.edit_object_placement', f, product=grid, matrix=np.eye(4))
        run('spatial.assign_container', f, products=[grid], relating_structure=floor)
    f.write(path)
    return count


def main(argv):
    if len(argv) != 3:
        print(__doc__)
        return 1
    try:
        with open(argv[1], encoding='utf-8') as file:
            d = json.load(file)
        c = check(d)
        count = build(d, c, argv[2])
    except (Wrong, json.JSONDecodeError, KeyError, TypeError, AttributeError, ValueError) as error:
        print(json.dumps({'ok': False, 'error': str(error) or type(error).__name__}, ensure_ascii=False))
        return 1
    print(json.dumps({'ok': True, 'made': count, 'area': round(sum(r['area'] for r in c['rooms']), 2),
                      'asked': round(sum(r['asked'] or 0 for r in c['rooms']), 2), 'differs': c['notes']}, ensure_ascii=False))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
