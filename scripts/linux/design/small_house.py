"""Writes a small house as IFC, so the test needs no file of anybody: four walls, a door opening, a floor, a flat roof, one room."""
import sys

import ifcopenshell
import ifcopenshell.api
import numpy as np

run = ifcopenshell.api.run
f = run('project.create_file', version='IFC4')
project = run('root.create_entity', f, ifc_class='IfcProject', name='Small house')
run('unit.assign_unit', f, length={'is_metric': True, 'raw': 'METERS'})
model = run('context.add_context', f, context_type='Model')
body = run('context.add_context', f, context_type='Model', context_identifier='Body', target_view='MODEL_VIEW', parent=model)
site, house, floor = (run('root.create_entity', f, ifc_class=c, name=n) for c, n in (('IfcSite', 'Site'), ('IfcBuilding', 'House'), ('IfcBuildingStorey', 'Ground floor')))
for child, parent in ((site, project), (house, site), (floor, house)):
    run('aggregate.assign_object', f, products=[child], relating_object=parent)


def box(kind, name, x0, y0, x1, y1, z0, z1):
    e = run('root.create_entity', f, ifc_class=kind, name=name)
    ring = [f.createIfcCartesianPoint((float(x), float(y))) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0))]
    profile = f.createIfcArbitraryClosedProfileDef('AREA', None, f.createIfcPolyline(ring))
    place = f.createIfcAxis2Placement3D(f.createIfcCartesianPoint((0.0, 0.0, float(z0))), None, None)
    solid = f.createIfcExtrudedAreaSolid(profile, place, f.createIfcDirection((0.0, 0.0, 1.0)), float(z1 - z0))
    run('geometry.assign_representation', f, product=e, representation=f.createIfcShapeRepresentation(body, 'Body', 'SweptSolid', [solid]))
    run('geometry.edit_object_placement', f, product=e, matrix=np.eye(4))
    if kind == 'IfcSpace':
        run('aggregate.assign_object', f, products=[e], relating_object=floor)
    elif kind != 'IfcOpeningElement':
        run('spatial.assign_container', f, products=[e], relating_structure=floor)
    return e


south = box('IfcWall', 'South', 0, 0, 6, 0.3, 0, 3)
box('IfcWall', 'North', 0, 3.7, 6, 4, 0, 3)
box('IfcWall', 'West', 0, 0.3, 0.3, 3.7, 0, 3)
box('IfcWall', 'East', 5.7, 0.3, 6, 3.7, 0, 3)
run('feature.add_feature', f, feature=box('IfcOpeningElement', 'Opening', 2, 0, 3, 0.3, 0, 2.1), element=south)
box('IfcSlab', 'Floor', 0, 0, 6, 4, -0.2, 0)
box('IfcSlab', 'Roof', -0.3, -0.3, 6.3, 4.3, 3, 3.2)
room = box('IfcSpace', '1', 0.3, 0.3, 5.7, 3.7, 0, 3)
room.LongName = 'Room'
q = run('pset.add_qto', f, product=room, name='Qto_SpaceBaseQuantities')
run('pset.edit_qto', f, qto=q, properties={'NetFloorArea': 18.36})
f.write(sys.argv[1])
