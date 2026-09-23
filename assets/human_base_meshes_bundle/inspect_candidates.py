import bpy
from mathutils import Vector

names = [
    "GEO-body_male_stylized",
    "GEO-body_female_stylized",
    "GEO-body_male_realistic",
    "GEO-body_female_realistic",
]

for name in names:
    obj = bpy.data.objects.get(name)
    if not obj:
        print(f"{name}: missing")
        continue
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    min_v = Vector((min(v.x for v in corners), min(v.y for v in corners), min(v.z for v in corners)))
    max_v = Vector((max(v.x for v in corners), max(v.y for v in corners), max(v.z for v in corners)))
    print(f"{name}: verts={len(obj.data.vertices)} faces={len(obj.data.polygons)} min={tuple(round(x, 4) for x in min_v)} max={tuple(round(x, 4) for x in max_v)}")
