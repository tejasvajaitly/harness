import bpy

print("COLLECTIONS")
for collection in bpy.data.collections:
    print(f"- {collection.name}: {len(collection.objects)} objects")

print("OBJECTS")
for obj in bpy.data.objects:
    data_name = obj.data.name if getattr(obj, "data", None) else ""
    poly_count = len(obj.data.polygons) if getattr(obj, "type", "") == "MESH" and obj.data else 0
    vertex_count = len(obj.data.vertices) if getattr(obj, "type", "") == "MESH" and obj.data else 0
    asset = " asset" if obj.asset_data else ""
    print(f"- {obj.name} | type={obj.type} | data={data_name} | verts={vertex_count} | faces={poly_count}{asset}")

print("MESHES")
for mesh in bpy.data.meshes:
    asset = " asset" if mesh.asset_data else ""
    print(f"- {mesh.name} | verts={len(mesh.vertices)} | faces={len(mesh.polygons)}{asset}")
