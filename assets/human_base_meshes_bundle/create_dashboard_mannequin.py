import math
import subprocess
from pathlib import Path

import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "mannequin_from_base"
OUT_DIR.mkdir(parents=True, exist_ok=True)


def clear_scene():
    for obj in list(bpy.context.scene.objects):
        bpy.data.objects.remove(obj, do_unlink=True)


def make_material(name, color, roughness=0.84):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = 0.0
    mat.diffuse_color = color
    return mat


def add_blob(mb, location, radius, stiffness=2.0):
    elem = mb.elements.new(type="BALL")
    elem.co = location
    elem.radius = radius
    elem.stiffness = stiffness
    return elem


def add_blob_chain(mb, points, radii, stiffness=2.0):
    for point, radius in zip(points, radii):
        add_blob(mb, point, radius, stiffness=stiffness)


def object_bounds(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    min_v = Vector((min(v.x for v in corners), min(v.y for v in corners), min(v.z for v in corners)))
    max_v = Vector((max(v.x for v in corners), min(v.y for v in corners), max(v.z for v in corners)))
    return min_v, max_v


def center_mesh(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    min_v = Vector((min(v.x for v in corners), min(v.y for v in corners), min(v.z for v in corners)))
    max_v = Vector((max(v.x for v in corners), max(v.y for v in corners), max(v.z for v in corners)))
    center = (min_v + max_v) * 0.5
    for vertex in obj.data.vertices:
        vertex.co.x -= center.x
        vertex.co.y -= center.y
        vertex.co.z -= center.z
    obj.location = (0, 0, 0)


def build_mannequin():
    clear_scene()
    mat = make_material("WarmMattePolymer", (0.84, 0.86, 0.84, 1.0))

    mb = bpy.data.metaballs.new("HumanMannequinMeta")
    mb.resolution = 0.026
    mb.render_resolution = 0.020
    mb.threshold = 0.58
    meta_obj = bpy.data.objects.new("HumanMannequinMeta", mb)
    bpy.context.collection.objects.link(meta_obj)

    # Smooth, athletic, gender-neutral body. No facial features, no pelvis bulge.
    add_blob_chain(
        mb,
        [
            (0.0, 0.0, -0.245),
            (0.0, 0.0, -0.105),
            (0.0, 0.0, 0.060),
            (0.0, 0.0, 0.225),
            (0.0, 0.0, 0.365),
        ],
        [0.150, 0.140, 0.145, 0.165, 0.160],
    )
    add_blob(mb, (-0.145, 0.0, 0.395), 0.080)
    add_blob(mb, (0.145, 0.0, 0.395), 0.080)
    add_blob_chain(mb, [(0.0, 0.0, 0.545), (0.0, -0.002, 0.665), (0.0, -0.004, 0.790)], [0.055, 0.082, 0.104])

    for side in (-1.0, 1.0):
        # Arms: close to the body, slightly bent, smooth taper.
        add_blob_chain(
            mb,
            [
                (side * 0.178, 0.0, 0.395),
                (side * 0.218, -0.006, 0.230),
                (side * 0.242, -0.010, 0.060),
                (side * 0.235, -0.010, -0.105),
                (side * 0.218, -0.012, -0.265),
            ],
            [0.052, 0.049, 0.044, 0.039, 0.034],
        )
        add_blob(mb, (side * 0.212, -0.018, -0.355), 0.040)

        # Legs: longer and leaner than the anatomical base.
        add_blob_chain(
            mb,
            [
                (side * 0.082, 0.002, -0.310),
                (side * 0.088, 0.000, -0.500),
                (side * 0.084, -0.002, -0.690),
                (side * 0.078, -0.002, -0.865),
                (side * 0.074, -0.002, -1.035),
            ],
            [0.058, 0.056, 0.047, 0.041, 0.034],
        )
        add_blob(mb, (side * 0.075, -0.075, -1.095), 0.045)
        add_blob(mb, (side * 0.075, -0.125, -1.100), 0.032)

    bpy.context.view_layer.objects.active = meta_obj
    meta_obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    mesh_obj = bpy.context.object
    mesh_obj.name = "HumanMannequin"
    mesh_obj.data.name = "HumanMannequinMesh"
    mesh_obj.data.materials.append(mat)

    bpy.ops.object.shade_smooth()
    center_mesh(mesh_obj)
    return mesh_obj


def setup_camera_and_lights():
    bpy.context.scene.world.color = (0.97, 0.97, 0.955)

    bpy.ops.object.light_add(type="AREA", location=(0.0, -3.2, 1.5))
    key = bpy.context.object
    key.name = "KeyLight"
    key.data.energy = 560
    key.data.size = 4.4

    bpy.ops.object.camera_add(location=(0.0, -4.0, -0.12), rotation=(math.radians(90), 0.0, 0.0))
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 2.34
    bpy.context.scene.camera = camera

    try:
        bpy.context.scene.render.engine = "BLENDER_EEVEE_NEXT"
    except TypeError:
        bpy.context.scene.render.engine = "BLENDER_EEVEE"
    if hasattr(bpy.context.scene, "eevee"):
        bpy.context.scene.eevee.taa_render_samples = 64
    bpy.context.scene.render.resolution_x = 1200
    bpy.context.scene.render.resolution_y = 1600
    bpy.context.scene.view_settings.view_transform = "Filmic"
    bpy.context.scene.view_settings.look = "Medium High Contrast"


def export_files(body):
    blend_path = OUT_DIR / "HumanMannequin_FromBase.blend"
    usd_path = OUT_DIR / "HumanMannequin_FromBase.usda"
    usdz_path = OUT_DIR / "HumanMannequin_FromBase.usdz"
    obj_path = OUT_DIR / "HumanMannequin_FromBase.obj"
    preview_path = OUT_DIR / "HumanMannequin_FromBase_preview.png"

    bpy.ops.wm.save_as_mainfile(filepath=str(blend_path))

    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.wm.obj_export(filepath=str(obj_path), export_selected_objects=True)

    bpy.ops.wm.usd_export(
        filepath=str(usd_path),
        selected_objects_only=True,
        export_materials=True,
        export_animation=False,
        evaluation_mode="RENDER",
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
        root_prim_path="/HumanMannequin",
    )

    if usdz_path.exists():
        usdz_path.unlink()
    subprocess.run(["usdzip", "-r", usdz_path.name, usd_path.name, "textures"], cwd=OUT_DIR, check=True)

    bpy.context.scene.render.filepath = str(preview_path)
    bpy.ops.render.render(write_still=True)
    print(f"EXPORT_DIR={OUT_DIR}")


def main():
    body = build_mannequin()
    setup_camera_and_lights()
    export_files(body)


if __name__ == "__main__":
    main()
