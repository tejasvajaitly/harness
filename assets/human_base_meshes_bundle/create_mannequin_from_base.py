import math
import os
import subprocess
from pathlib import Path

import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "assets" / "mannequin_from_base"
OUT_DIR.mkdir(parents=True, exist_ok=True)

BODY_SOURCE = os.environ.get("BODY_SOURCE", "GEO-body_male_realistic")


def clamp(value, lower=0.0, upper=1.0):
    return min(max(value, lower), upper)


def smoothstep(edge0, edge1, value):
    t = clamp((value - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def clear_scene_except(names):
    keep = set(names)
    for obj in list(bpy.context.scene.objects):
        if obj.name not in keep:
            bpy.data.objects.remove(obj, do_unlink=True)


def make_material(name, color, roughness=0.78):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = roughness
        bsdf.inputs["Metallic"].default_value = 0.0
    mat.diffuse_color = color
    return mat


def object_bounds(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    min_v = Vector((min(v.x for v in corners), min(v.y for v in corners), min(v.z for v in corners)))
    max_v = Vector((max(v.x for v in corners), max(v.y for v in corners), max(v.z for v in corners)))
    return min_v, max_v


def apply_object_transform(obj):
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def recenter_mesh_pivot(obj):
    min_v, max_v = object_bounds(obj)
    center = (min_v + max_v) * 0.5

    # Put the mannequin's visual center at the entity origin so rotation feels like
    # a dashboard model turntable, not a body orbiting around its feet.
    for vertex in obj.data.vertices:
        vertex.co.x -= center.x
        vertex.co.y -= center.y
        vertex.co.z -= center.z

    obj.location = (0, 0, 0)


def relax_arm_pose(obj, strength=1.0):
    # The source body is in a wide A-pose. Pull only the arm/hand envelope inward
    # while leaving the torso, shoulders, and legs mostly untouched.
    min_v, max_v = object_bounds(obj)
    height = max_v.z - min_v.z
    width = max_v.x - min_v.x
    torso_half_width = width * 0.22

    for vertex in obj.data.vertices:
        co = vertex.co
        t = (co.z - min_v.z) / height
        abs_x = abs(co.x)
        side = 1 if co.x >= 0 else -1

        in_arm_height = min_v.z + height * 0.18 <= co.z <= min_v.z + height * 0.72
        outside_torso = abs_x > torso_half_width
        if not (in_arm_height and outside_torso):
            continue

        height_blend = clamp((max_v.z - height * 0.28 - co.z) / (height * 0.56))
        side_blend = clamp((abs_x - torso_half_width) / (width * 0.24))
        influence = 0.92 * strength * height_blend * side_blend

        target_abs_x = torso_half_width + (abs_x - torso_half_width) * 0.16
        co.x = side * ((1.0 - influence) * abs_x + influence * target_abs_x)

        lower_arm_or_hand = smoothstep(0.14, 0.22, t) * (1.0 - smoothstep(0.46, 0.58, t))
        if lower_arm_or_hand > 0:
            hand_target = width * 0.255 + max(0.0, abs_x - width * 0.255) * 0.08
            hand_influence = 0.82 * strength * lower_arm_or_hand * side_blend
            co.x = side * ((1.0 - hand_influence) * abs(co.x) + hand_influence * hand_target)


def relax_realistic_hands(obj):
    # The source has the hands/fingers slightly splayed. Compress just the hand
    # envelope so they read more like relaxed dashboard mannequin hands.
    min_v, max_v = object_bounds(obj)
    height = max_v.z - min_v.z
    width = max_v.x - min_v.x
    depth = max_v.y - min_v.y

    for vertex in obj.data.vertices:
        co = vertex.co
        t = (co.z - min_v.z) / height
        abs_x = abs(co.x)
        side = 1 if co.x >= 0 else -1

        hand_band = smoothstep(0.14, 0.20, t) * (1.0 - smoothstep(0.28, 0.36, t))
        outside = smoothstep(width * 0.28, width * 0.42, abs_x)
        influence = hand_band * outside
        if influence <= 0:
            continue

        target_x = side * (width * 0.25 + max(0.0, abs_x - width * 0.25) * 0.26)
        co.x = (1.0 - 0.62 * influence) * co.x + 0.62 * influence * target_x
        co.y *= 1.0 - 0.28 * influence

        front_limit = -depth * 0.08
        back_limit = depth * 0.10
        co.y = min(max(co.y, front_limit), back_limit)


def athleticize_body(obj):
    min_v, max_v = object_bounds(obj)
    center = Vector((0, 0, (min_v.z + max_v.z) * 0.5))
    height = max_v.z - min_v.z
    width = max_v.x - min_v.x
    depth = max_v.y - min_v.y

    for vertex in obj.data.vertices:
        co = vertex.co
        t = (co.z - min_v.z) / height
        abs_x = abs(co.x - center.x)

        # Leaner, more athletic overall read: narrower body, less front-back bulk.
        if t < 0.79:
            co.x *= 0.91
            co.y *= 0.88

        # Reduce boxy chest/shoulder mass without destroying the torso silhouette.
        chest = smoothstep(0.54, 0.68, t) * (1.0 - smoothstep(0.78, 0.84, t))
        if chest > 0:
            co.x *= (1.0 - 0.055 * chest)
            co.y *= (1.0 - 0.08 * chest)

        # Slim arms/forearms and keep them visually closer to the body.
        arm_band = smoothstep(0.22, 0.34, t) * (1.0 - smoothstep(0.62, 0.72, t))
        outside_torso = smoothstep(width * 0.30, width * 0.40, abs_x)
        arm_influence = arm_band * outside_torso
        if arm_influence > 0:
            side = 1 if co.x >= 0 else -1
            target_x = side * (width * 0.29 + max(0.0, abs_x - width * 0.29) * 0.72)
            co.x = (1.0 - 0.24 * arm_influence) * co.x + 0.24 * arm_influence * target_x
            co.y *= (1.0 - 0.16 * arm_influence)

        # Neutralize the reproductive-area bulge into a smooth mannequin pelvis.
        pelvis = smoothstep(0.34, 0.39, t) * (1.0 - smoothstep(0.48, 0.53, t))
        central = 1.0 - smoothstep(width * 0.08, width * 0.20, abs_x)
        if pelvis > 0 and central > 0:
            front_limit = -depth * 0.012
            if co.y < front_limit:
                blend = 0.98 * pelvis * central
                co.y = (1.0 - blend) * co.y + blend * front_limit

        # Soften visible abdomen/chest cuts toward a smoother athletic mannequin.
        torso = smoothstep(0.42, 0.50, t) * (1.0 - smoothstep(0.72, 0.82, t))
        central_torso = 1.0 - smoothstep(width * 0.16, width * 0.34, abs_x)
        if torso > 0 and central_torso > 0:
            co.y = (1.0 - 0.34 * torso * central_torso) * co.y


def neutralize_pelvis(obj, strength=0.98):
    min_v, max_v = object_bounds(obj)
    height = max_v.z - min_v.z
    width = max_v.x - min_v.x
    depth = max_v.y - min_v.y

    for vertex in obj.data.vertices:
        co = vertex.co
        t = (co.z - min_v.z) / height
        abs_x = abs(co.x)
        pelvis = smoothstep(0.33, 0.39, t) * (1.0 - smoothstep(0.50, 0.56, t))
        central = 1.0 - smoothstep(width * 0.09, width * 0.22, abs_x)
        blend = pelvis * central
        if blend <= 0:
            continue

        target_front = -depth * 0.001
        if co.y < target_front:
            co.y = (1.0 - strength * blend) * co.y + strength * blend * target_front

        co.y *= 1.0 - 0.55 * strength * blend

        # Reduce the lower-front crease so the pelvis reads as neutral mannequin geometry.
        co.x *= 1.0 - 0.08 * strength * blend


def prepare_realistic_body(body):
    apply_object_transform(body)
    recenter_mesh_pivot(body)
    relax_arm_pose(body, strength=1.12)
    relax_realistic_hands(body)
    neutralize_pelvis(body, strength=0.96)
    smooth_body_surface(body, factor=0.012, iterations=1)
    recenter_mesh_pivot(body)


def smooth_body_surface(obj, factor=0.34, iterations=9):
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    modifier = obj.modifiers.new("SoftMannequinSurface", "SMOOTH")
    modifier.factor = factor
    modifier.iterations = iterations
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def smooth_lower_body_surface(obj, factor=0.30, iterations=12):
    min_body, max_body = object_bounds(obj)
    height = max_body.z - min_body.z
    upper_limit = min_body.z + height * 0.78

    group = obj.vertex_groups.new(name="BodySmoothing")
    for vertex in obj.data.vertices:
        t = (vertex.co.z - min_body.z) / height
        weight = smoothstep(0.18, 0.30, t) * (1.0 - smoothstep(0.70, 0.80, t))
        if vertex.co.z < upper_limit and weight > 0:
            group.add([vertex.index], weight, "ADD")

    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    modifier = obj.modifiers.new("SoftAthleticBody", "SMOOTH")
    modifier.factor = factor
    modifier.iterations = iterations
    modifier.vertex_group = group.name
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def smooth_head_surface(obj, factor=0.42, iterations=12):
    min_body, max_body = object_bounds(obj)
    height = max_body.z - min_body.z
    head_floor = max_body.z - height * 0.29

    group = obj.vertex_groups.new(name="HeadSmoothing")
    for vertex in obj.data.vertices:
        weight = smoothstep(head_floor, head_floor + height * 0.16, vertex.co.z)
        if weight > 0:
            group.add([vertex.index], weight, "ADD")

    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    modifier = obj.modifiers.new("SoftMannequinHead", "SMOOTH")
    modifier.factor = factor
    modifier.iterations = iterations
    modifier.vertex_group = group.name
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def soften_head(obj):
    # Blend the head into a smaller, smoother mannequin form. This intentionally
    # removes the carved ear/face feeling while preserving a connected neck.
    min_body, max_body = object_bounds(obj)
    height = max_body.z - min_body.z
    width = max_body.x - min_body.x
    head_floor = max_body.z - height * 0.255
    head_core_width = width * 0.20

    head_vertices = [
        vertex.co
        for vertex in obj.data.vertices
        if vertex.co.z > head_floor and abs(vertex.co.x) < head_core_width
    ]
    if not head_vertices:
        return

    min_v = Vector((
        min(v.x for v in head_vertices),
        min(v.y for v in head_vertices),
        min(v.z for v in head_vertices),
    ))
    max_v = Vector((
        max(v.x for v in head_vertices),
        max(v.y for v in head_vertices),
        max(v.z for v in head_vertices),
    ))
    center = (min_v + max_v) * 0.5
    depth = max_body.y - min_body.y
    radius_x = max(width * 0.104, 0.001)
    radius_y = max(depth * 0.29, 0.001)
    radius_z = max(height * 0.116, 0.001)
    center.z = max_body.z - radius_z * 0.94

    for vertex in obj.data.vertices:
        co = vertex.co
        if co.z <= head_floor - height * 0.03:
            continue

        head_blend = smoothstep(head_floor - height * 0.025, head_floor + height * 0.12, co.z)
        if head_blend <= 0:
            continue

        direction = Vector((co.x - center.x, co.y - center.y, co.z - center.z))
        if direction.length < 0.0001:
            continue

        x = direction.x / radius_x
        y = direction.y / radius_y
        z = direction.z / radius_z
        length = math.sqrt(x * x + y * y + z * z)
        target = center + Vector((
            direction.x / length,
            direction.y / length,
            direction.z / length,
        ))
        target.x = center.x + (target.x - center.x) * radius_x
        target.y = center.y + (target.y - center.y) * radius_y
        target.z = center.z + (target.z - center.z) * radius_z

        ear_or_face_blend = clamp((abs(co.x) - width * 0.075) / (width * 0.075))
        front_face_blend = clamp((center.y + radius_y * 0.35 - co.y) / (radius_y * 1.1))
        detail_blend = max(ear_or_face_blend, front_face_blend)
        influence = head_blend * (0.84 + 0.15 * detail_blend)

        co.x = (1.0 - influence) * co.x + influence * target.x
        co.y = (1.0 - influence) * co.y + influence * target.y
        co.z = (1.0 - influence) * co.z + influence * target.z

        side = 1 if co.x >= 0 else -1
        ear_blend = head_blend * smoothstep(radius_x * 0.72, radius_x * 1.34, abs(co.x))
        if ear_blend > 0:
            co.x = (1.0 - ear_blend) * co.x + ear_blend * side * radius_x * 0.78
            co.y = (1.0 - ear_blend) * co.y + ear_blend * (center.y + (co.y - center.y) * 0.35)


def prepare_body():
    body = bpy.data.objects.get(BODY_SOURCE)
    if body is None:
        raise RuntimeError(f"Could not find {BODY_SOURCE}")

    clear_scene_except([BODY_SOURCE])
    body = bpy.data.objects[BODY_SOURCE]
    body.name = "HumanMannequin"
    body.data.name = "HumanMannequinMesh"

    if BODY_SOURCE == "GEO-body_male_realistic":
        prepare_realistic_body(body)
    else:
        apply_object_transform(body)
        recenter_mesh_pivot(body)
        relax_arm_pose(body)
        athleticize_body(body)
        neutralize_pelvis(body)
        soften_head(body)
        smooth_head_surface(body)
        smooth_lower_body_surface(body)
        neutralize_pelvis(body)
        smooth_body_surface(body, factor=0.035, iterations=1)
        recenter_mesh_pivot(body)

    mat = make_material("MatteWarmMannequin", (0.92, 0.93, 0.91, 1.0))
    body.data.materials.clear()
    body.data.materials.append(mat)
    for polygon in body.data.polygons:
        polygon.material_index = 0

    bpy.ops.object.shade_smooth()
    return body


def setup_camera_and_lights():
    bpy.context.scene.world.color = (0.97, 0.97, 0.955)

    bpy.ops.object.light_add(type="AREA", location=(0.0, -3.0, 2.0))
    key = bpy.context.object
    key.name = "KeyLight"
    key.data.energy = 520
    key.data.size = 4.0

    bpy.ops.object.camera_add(location=(0.0, -4.2, 0.02), rotation=(math.radians(90), 0.0, 0.0))
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 2.08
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
    subprocess.run(
        ["usdzip", "-r", usdz_path.name, usd_path.name, "textures"],
        cwd=OUT_DIR,
        check=True,
    )

    bpy.context.scene.render.filepath = str(preview_path)
    bpy.ops.render.render(write_still=True)
    print(f"EXPORT_DIR={OUT_DIR}")


def main():
    body = prepare_body()
    setup_camera_and_lights()
    export_files(body)


if __name__ == "__main__":
    main()
