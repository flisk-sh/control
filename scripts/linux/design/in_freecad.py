"""Runs inside FreeCAD, started by flisk-design. Opens an IFC building model and saves what a design task hands in.

Input: the environment variables FLISK_IFC and FLISK_OUT. Output: files in FLISK_OUT and report.json, which flisk-design checks.
It uses FreeCAD's own script interface, so no button is pressed here (connectors ADR 0148: a program's script first).
"""
import json
import os
import time
import traceback

import FreeCAD
import FreeCADGui
import ifcopenshell
import ifcopenshell.geom
import ifcopenshell.util.element
import ifcopenshell.util.placement as placement
import ifcopenshell.util.shape as us
import Part
from FreeCAD import Vector
from PySide import QtCore, QtWidgets

IFC, OUT = os.environ['FLISK_IFC'], os.environ['FLISK_OUT']
CUT = float(os.environ.get('FLISK_PLAN_CUT', '1.2'))  # metres above the floor, where a plan is cut
SIZE = (2400, 1500)
# The outer plaster in millimetres: drawings give a building's size without it, a model has it.
FINISH = float(os.environ.get('FLISK_OUTER_FINISH', '0'))
report = {'ok': False, 'files': {}, 'counts': {}, 'notes': []}


def path(name):
    return os.path.join(OUT, name)


def wait(seconds=0.5):
    end = time.time() + seconds
    while time.time() < end:
        QtWidgets.QApplication.processEvents()
        time.sleep(0.02)


def load(model):
    """Every element with a body becomes one named object with its colour."""
    settings = ifcopenshell.geom.settings()
    settings.set('use-world-coords', True)
    settings.set('iterator-output', ifcopenshell.ifcopenshell_wrapper.SERIALIZED)
    doc = FreeCAD.newDocument('Building')
    items = []
    for e in model.by_type('IfcProduct'):
        if not e.Representation or e.is_a('IfcOpeningElement') or e.is_a('IfcSpace') or e.is_a('IfcGrid'):
            continue
        try:
            made = ifcopenshell.geom.create_shape(settings, e)
            shape = Part.Shape()
            shape.importBrepFromString(made.geometry.brep_data)
        except Exception as error:
            report['notes'].append(f'{e.is_a()} "{e.Name}" has no usable shape: {error}')
            continue
        shape.scale(1000)  # FreeCAD draws in millimetres
        o = doc.addObject('Part::Feature', e.is_a())
        o.Label = f'{e.Name or e.is_a()}'
        o.Shape = shape
        styles = made.geometry.surface_styles
        if len(styles) >= 4:
            colours = [tuple(styles[i:i + 4]) for i in range(0, len(styles), 4)]
            r, g, b, a = max(colours, key=lambda c: c[3])
            o.ViewObject.ShapeColor = (r, g, b)
            if e.is_a('IfcWindow') and min(c[3] for c in colours) < 1:
                o.ViewObject.Transparency = 45
        o.ViewObject.LineWidth = 1
        items.append((e, o))
    doc.recompute()
    return doc, items


def trim(file):
    """Cuts the empty white around a picture, down to a small margin."""
    import matplotlib.image as image
    import numpy
    picture = image.imread(file)
    used = numpy.argwhere((picture[:, :, :3] < 0.99).any(axis=2))
    if not len(used):
        raise RuntimeError(f'{os.path.basename(file)} is empty: nothing was drawn')
    (y0, x0), (y1, x1) = used.min(axis=0), used.max(axis=0)
    image.imsave(file, picture[max(0, y0 - 40):y1 + 40, max(0, x0 - 40):x1 + 40].copy(order='C'))


def look(name, eye, target, perspective=True):
    """Saves a picture seen from `eye` towards `target` (metres)."""
    view = FreeCADGui.ActiveDocument.ActiveView
    view.setCameraType('Perspective' if perspective else 'Orthographic')
    direction = Vector(*target) - Vector(*eye)
    z = direction.negative().normalize()
    x = Vector(0, 0, 1).cross(z).normalize()
    y = z.cross(x)
    view.setCameraOrientation(FreeCAD.Rotation(x, y, z, 'ZXY').Q)
    view.fitAll()
    wait(0.8)
    view.saveImage(path(name), *SIZE, 'White')
    trim(path(name))
    report['files'][name] = os.path.getsize(path(name))


def plan(model, items, name):
    """The floor plan: the model cut at CUT, with rooms, areas, axes and overall dimensions, as PDF and PNG."""
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(16.5, 11.7))  # A3, landscape
    ax.set_aspect('equal')
    ax.axis('off')
    low, high = [1e9, 1e9], [-1e9, -1e9]
    for e, o in items:
        wall = e.is_a('IfcWall') or e.is_a('IfcColumn') or e.is_a('IfcChimney')
        opening = e.is_a('IfcWindow') or e.is_a('IfcDoor')
        height = CUT * 1000
        if not (wall or opening):
            box = o.Shape.BoundBox  # furniture is seen from above, not cut
            if not (e.is_a('IfcFurnishingElement') or e.is_a('IfcFlowTerminal') or e.is_a('IfcEnergyConversionDevice') or e.is_a('IfcFurniture')):
                continue
            if box.ZMin > 1500:
                continue
            height = (box.ZMin + box.ZMax) / 2
        for wire in o.Shape.slice(Vector(0, 0, 1), height):
            points = [(p.x / 1000, p.y / 1000) for p in (v.Point for v in wire.OrderedVertexes)]
            if len(points) < 3:
                continue
            xs, ys = zip(*points)
            if wall:
                ax.fill(xs, ys, facecolor='#4a4a4a', edgecolor='black', linewidth=1.2, zorder=3)
                if e.is_a('IfcWall'):
                    low = [min(low[0], *xs), min(low[1], *ys)]
                    high = [max(high[0], *xs), max(high[1], *ys)]
            else:
                ax.fill(xs, ys, facecolor='#cfe6f2' if opening else 'none', edgecolor='#2b6f8f' if opening else '#9a9a9a', linewidth=0.7, zorder=4 if opening else 1)
    rooms = []
    for s in sorted(model.by_type('IfcSpace'), key=lambda r: r.Name or ''):
        area = (ifcopenshell.util.element.get_psets(s).get('Qto_SpaceBaseQuantities') or {}).get('NetFloorArea')
        made = ifcopenshell.geom.create_shape(ifcopenshell.geom.settings(), s)
        verts = us.get_vertices(made.geometry)
        m = placement.get_local_placement(s.ObjectPlacement)
        x = (verts[:, 0].min() + verts[:, 0].max()) / 2 + m[0][3]
        y = (verts[:, 1].min() + verts[:, 1].max()) / 2 + m[1][3]
        rooms.append((s.Name, s.LongName, area))
        ax.text(x, y, f'{s.Name}\n{s.LongName or ""}\n{area:.2f} м²'.replace('.', ',') if area else f'{s.Name}\n{s.LongName or ""}',
                ha='center', va='center', fontsize=7.5, zorder=6, bbox={'facecolor': 'white', 'edgecolor': 'none', 'alpha': 0.75, 'pad': 1})
    for grid in model.by_type('IfcGrid'):
        for axis in [*(grid.UAxes or []), *(grid.VAxes or [])]:
            (x0, y0), (x1, y1) = [p.Coordinates[:2] for p in axis.AxisCurve.Points[:2]]
            ax.plot([x0, x1], [y0, y1], color='#b03030', linewidth=0.6, linestyle=(0, (12, 4, 2, 4)), zorder=2)
            ax.text(x0, y0, axis.AxisTag, ha='center', va='center', fontsize=10, zorder=6, bbox={'boxstyle': 'circle', 'facecolor': 'white', 'edgecolor': '#b03030'})
    low, high = [v + FINISH / 1000 for v in low], [v - FINISH / 1000 for v in high]
    width, depth = high[0] - low[0], high[1] - low[1]
    top, right = high[1] + 1.2, high[0] + 1.2
    arrow = {'arrowstyle': '<->', 'linewidth': 0.9, 'color': 'black'}
    ax.annotate('', (low[0], top), (high[0], top), arrowprops=arrow)
    ax.text((low[0] + high[0]) / 2, top + 0.12, f'{width * 1000:.0f}', ha='center', va='bottom', fontsize=10)
    ax.annotate('', (right, low[1]), (right, high[1]), arrowprops=arrow)
    ax.text(right + 0.12, (low[1] + high[1]) / 2, f'{depth * 1000:.0f}', ha='left', va='center', fontsize=10, rotation=90)
    ax.set_title(model.by_type('IfcProject')[0].Name or '', fontsize=13)
    for kind in ('pdf', 'png'):
        fig.savefig(path(f'{name}.{kind}'), dpi=160, bbox_inches='tight')
        report['files'][f'{name}.{kind}'] = os.path.getsize(path(f'{name}.{kind}'))
    report['plan'] = {'rooms': len(rooms), 'area': round(sum(a or 0 for *_, a in rooms), 2), 'width_mm': round(width * 1000), 'depth_mm': round(depth * 1000)}


def main():
    model = ifcopenshell.open(IFC)
    doc, items = load(model)
    for e, _ in items:
        report['counts'][e.is_a()] = report['counts'].get(e.is_a(), 0) + 1
    box = FreeCAD.BoundBox()
    for _, o in items:
        box.add(o.Shape.BoundBox)
    c = [v / 1000 for v in box.Center]
    far = box.DiagonalLength / 1000
    FreeCADGui.ActiveDocument.ActiveView.setAxisCross(False)
    # Four corners of the building, a little above eye level.
    for name, dx, dy in (('view-1.png', 0.55, -1), ('view-2.png', -0.55, -1), ('view-3.png', 0.7, 1), ('view-4.png', -0.55, 1)):
        look(name, (c[0] + dx * far, c[1] + dy * far, c[2] + 0.28 * far), c)
    plan(model, items, 'plan')
    # The project is saved before anything is moved for the exploded view.
    doc.saveAs(path('project.FCStd'))
    report['files']['project.FCStd'] = os.path.getsize(path('project.FCStd'))
    for e, o in items:
        b = o.Shape.BoundBox
        kind = e.is_a()
        parent = ifcopenshell.util.element.get_aggregate(e)
        lift = 9 if (parent and parent.is_a('IfcRoof')) or kind in ('IfcRoof', 'IfcChimney') else 4.5 if kind in ('IfcSlab', 'IfcBeam') and b.ZMin > 2000 else -3 if kind == 'IfcSlab' else 0
        o.Placement.Base = Vector(0, 0, lift * 1000)
    doc.recompute()
    look('exploded.png', (c[0] + far, c[1] - far, c[2] + far * 0.8), c, perspective=False)
    # Opened again from disk: a project that does not open is not a result.
    FreeCAD.closeDocument(doc.Name)
    again = FreeCAD.openDocument(path('project.FCStd'))
    report['reopened'] = len(again.Objects)
    report['ok'] = report['reopened'] == len(items)


def start():
    try:
        main()
    except Exception:
        report['error'] = traceback.format_exc()
    with open(path('report.json'), 'w') as f:
        json.dump(report, f, ensure_ascii=False, indent=1)
    for name in list(FreeCAD.listDocuments()):
        FreeCAD.closeDocument(name)
    QtWidgets.QApplication.instance().quit()


QtCore.QTimer.singleShot(1500, start)
