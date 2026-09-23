#!/usr/bin/env python3
import math
from pathlib import Path

from PIL import Image, ImageDraw


OUT_DIR = Path(__file__).resolve().parent


def normalize(v):
    length = math.sqrt(sum(c * c for c in v))
    if length == 0:
        return (0.0, 1.0, 0.0)
    return tuple(c / length for c in v)


def cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def scale(v, s):
    return (v[0] * s, v[1] * s, v[2] * s)


def basis_from_axis(axis):
    w = normalize(axis)
    helper = (0.0, 1.0, 0.0)
    if abs(sum(w[i] * helper[i] for i in range(3))) > 0.92:
        helper = (1.0, 0.0, 0.0)
    u = normalize(cross(helper, w))
    v = normalize(cross(w, u))
    return u, v, w


def ellipsoid(name, center, radii, axis=(0.0, 1.0, 0.0), lat=18, lon=36, color=(0.86, 0.88, 0.88)):
    rx, rz, ry = radii
    u, v, w = basis_from_axis(axis)
    points = []
    faces = []

    points.append(add(center, scale(w, ry)))
    for i in range(1, lat):
        theta = math.pi * i / lat
        ring_y = math.cos(theta) * ry
        ring_r = math.sin(theta)
        for j in range(lon):
            phi = 2.0 * math.pi * j / lon
            x = math.cos(phi) * rx * ring_r
            z = math.sin(phi) * rz * ring_r
            p = add(center, add(scale(u, x), add(scale(v, z), scale(w, ring_y))))
            points.append(p)
    bottom_index = len(points)
    points.append(add(center, scale(w, -ry)))

    first_ring = 1
    for j in range(lon):
        faces.append([0, first_ring + j, first_ring + ((j + 1) % lon)])

    for i in range(lat - 2):
        row = 1 + i * lon
        next_row = row + lon
        for j in range(lon):
            faces.append([
                row + j,
                next_row + j,
                next_row + ((j + 1) % lon),
                row + ((j + 1) % lon),
            ])

    last_ring = 1 + (lat - 2) * lon
    for j in range(lon):
        faces.append([last_ring + ((j + 1) % lon), last_ring + j, bottom_index])

    return {
        "name": name,
        "points": points,
        "faces": faces,
        "color": color,
    }


def smoothed_levels(levels, steps_per_span=5):
    smooth = []
    for index in range(len(levels) - 1):
        a = levels[index]
        b = levels[index + 1]
        if index == 0:
            smooth.append(a)
        for step in range(1, steps_per_span + 1):
            t = step / steps_per_span
            s = t * t * (3.0 - 2.0 * t)
            smooth.append(tuple(a[i] + (b[i] - a[i]) * s for i in range(4)))
    return smooth


def tapered_section(name, y_levels, lon=56, color=(0.86, 0.88, 0.88)):
    y_levels = smoothed_levels(y_levels)
    points = []
    faces = []
    for y, rx, rz, x_offset in y_levels:
        for j in range(lon):
            phi = 2.0 * math.pi * j / lon
            points.append((x_offset + math.cos(phi) * rx, y, math.sin(phi) * rz))

    for i in range(len(y_levels) - 1):
        row = i * lon
        next_row = row + lon
        for j in range(lon):
            faces.append([
                row + j,
                next_row + j,
                next_row + ((j + 1) % lon),
                row + ((j + 1) % lon),
            ])

    top_center = len(points)
    top_y = y_levels[-1][0]
    points.append((y_levels[-1][3], top_y, 0.0))
    top_row = (len(y_levels) - 1) * lon
    for j in range(lon):
        faces.append([top_row + j, top_center, top_row + ((j + 1) % lon)])

    bottom_center = len(points)
    bottom_y = y_levels[0][0]
    points.append((y_levels[0][3], bottom_y, 0.0))
    for j in range(lon):
        faces.append([((j + 1) % lon), bottom_center, j])

    return {
        "name": name,
        "points": points,
        "faces": faces,
        "color": color,
    }


def limb(name, start, end, radius_x, radius_z=None, color=(0.84, 0.86, 0.86)):
    if radius_z is None:
        radius_z = radius_x
    center = tuple((start[i] + end[i]) * 0.5 for i in range(3))
    axis = tuple(end[i] - start[i] for i in range(3))
    half_length = math.sqrt(sum(a * a for a in axis)) * 0.5
    return ellipsoid(name, center, (radius_x, radius_z, half_length), axis=axis, color=color)


def build_parts():
    warm = (0.87, 0.88, 0.86)
    joint = (0.78, 0.80, 0.80)
    accent = (0.72, 0.76, 0.78)

    parts = [
        tapered_section("Torso", [
            (0.86, 0.180, 0.105, 0.0),
            (0.98, 0.162, 0.108, 0.0),
            (1.12, 0.188, 0.120, 0.0),
            (1.28, 0.245, 0.142, 0.0),
            (1.40, 0.292, 0.132, 0.0),
            (1.49, 0.145, 0.088, 0.0),
        ], color=warm),
        ellipsoid("Pelvis", (0.0, 0.775, 0.0), (0.235, 0.118, 0.118), color=warm),
        ellipsoid("Head", (0.0, 1.70, 0.0), (0.125, 0.105, 0.175), color=warm),
        ellipsoid("Neck", (0.0, 1.505, 0.0), (0.070, 0.060, 0.065), color=joint),
        ellipsoid("LeftShoulder", (-0.315, 1.405, 0.0), (0.072, 0.070, 0.070), color=joint),
        ellipsoid("RightShoulder", (0.315, 1.405, 0.0), (0.072, 0.070, 0.070), color=joint),
        limb("LeftUpperArm", (-0.345, 1.345, 0.0), (-0.455, 1.075, 0.015), 0.060, 0.052),
        limb("RightUpperArm", (0.345, 1.345, 0.0), (0.455, 1.075, 0.015), 0.060, 0.052),
        ellipsoid("LeftElbow", (-0.465, 1.045, 0.015), (0.055, 0.052, 0.052), color=joint),
        ellipsoid("RightElbow", (0.465, 1.045, 0.015), (0.055, 0.052, 0.052), color=joint),
        limb("LeftForearm", (-0.475, 1.000, 0.015), (-0.505, 0.735, 0.035), 0.050, 0.044),
        limb("RightForearm", (0.475, 1.000, 0.015), (0.505, 0.735, 0.035), 0.050, 0.044),
        ellipsoid("LeftHand", (-0.515, 0.665, 0.04), (0.042, 0.030, 0.075), axis=(0.0, 1.0, 0.1), color=warm),
        ellipsoid("RightHand", (0.515, 0.665, 0.04), (0.042, 0.030, 0.075), axis=(0.0, 1.0, 0.1), color=warm),
        ellipsoid("LeftHip", (-0.165, 0.700, 0.0), (0.080, 0.070, 0.065), color=joint),
        ellipsoid("RightHip", (0.165, 0.700, 0.0), (0.080, 0.070, 0.065), color=joint),
        limb("LeftThigh", (-0.145, 0.650, 0.0), (-0.135, 0.365, 0.02), 0.075, 0.060),
        limb("RightThigh", (0.145, 0.650, 0.0), (0.135, 0.365, 0.02), 0.075, 0.060),
        ellipsoid("LeftKnee", (-0.135, 0.330, 0.02), (0.066, 0.055, 0.052), color=joint),
        ellipsoid("RightKnee", (0.135, 0.330, 0.02), (0.066, 0.055, 0.052), color=joint),
        limb("LeftShin", (-0.130, 0.295, 0.02), (-0.120, 0.085, 0.025), 0.055, 0.047),
        limb("RightShin", (0.130, 0.295, 0.02), (0.120, 0.085, 0.025), 0.055, 0.047),
        ellipsoid("LeftFoot", (-0.120, 0.035, 0.075), (0.055, 0.125, 0.035), axis=(0.0, 0.0, 1.0), color=accent),
        ellipsoid("RightFoot", (0.120, 0.035, 0.075), (0.055, 0.125, 0.035), axis=(0.0, 0.0, 1.0), color=accent),
    ]
    return parts


def fmt3(v):
    return f"({v[0]:.6f}, {v[1]:.6f}, {v[2]:.6f})"


def write_usda(parts, path):
    lines = [
        "#usda 1.0",
        "(",
        '    defaultPrim = "HumanMannequin"',
        '    metersPerUnit = 1',
        '    upAxis = "Y"',
        ")",
        "",
        'def Xform "HumanMannequin"',
        "{",
    ]
    for part in parts:
        counts = ", ".join(str(len(face)) for face in part["faces"])
        indices = ", ".join(str(index) for face in part["faces"] for index in face)
        points = ", ".join(fmt3(point) for point in part["points"])
        color = fmt3(part["color"])
        lines.extend([
            f'    def Mesh "{part["name"]}"',
            "    {",
            '        uniform token subdivisionScheme = "none"',
            f"        int[] faceVertexCounts = [{counts}]",
            f"        int[] faceVertexIndices = [{indices}]",
            f"        point3f[] points = [{points}]",
            f"        color3f[] primvars:displayColor = [{color}] (",
            '            interpolation = "constant"',
            "        )",
            "    }",
            "",
        ])
    lines.append("}")
    path.write_text("\n".join(lines) + "\n")


def write_obj(parts, obj_path, mtl_path):
    obj_lines = ["mtllib HumanMannequin.mtl", "# Generated smooth faceless mannequin"]
    mtl_lines = []
    vertex_offset = 1

    for part in parts:
        mat_name = f"{part['name']}Mat"
        color = part["color"]
        mtl_lines.extend([
            f"newmtl {mat_name}",
            f"Kd {color[0]:.6f} {color[1]:.6f} {color[2]:.6f}",
            "Ka 0.100000 0.100000 0.100000",
            "Ks 0.250000 0.250000 0.250000",
            "Ns 80.000000",
            "",
        ])
        obj_lines.extend([f"o {part['name']}", f"usemtl {mat_name}"])
        for point in part["points"]:
            obj_lines.append(f"v {point[0]:.6f} {point[1]:.6f} {point[2]:.6f}")
        for face in part["faces"]:
            obj_lines.append("f " + " ".join(str(vertex_offset + index) for index in face))
        vertex_offset += len(part["points"])
        obj_lines.append("")

    obj_path.write_text("\n".join(obj_lines) + "\n")
    mtl_path.write_text("\n".join(mtl_lines))


def write_manifest(parts, path):
    rows = [
        "# Human Mannequin Asset",
        "",
        "Generated segmented mannequin for RealityKit prototyping.",
        "",
        "Named selectable parts:",
        "",
    ]
    for part in parts:
        rows.append(f"- `{part['name']}`")
    rows.extend([
        "",
        "Suggested RealityKit use:",
        "",
        "```swift",
        'let body = try await Entity(named: "HumanMannequin")',
        'let torso = body.findEntity(named: "Torso")',
        "```",
    ])
    path.write_text("\n".join(rows) + "\n")


def face_normal(points, face):
    if len(face) < 3:
        return (0.0, 0.0, 1.0)
    a = points[face[0]]
    b = points[face[1]]
    c = points[face[2]]
    ab = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
    ac = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
    return normalize(cross(ab, ac))


def render_preview(parts, path):
    width, height = 1200, 1600
    image = Image.new("RGB", (width, height), (247, 248, 248))
    draw = ImageDraw.Draw(image)

    yaw = math.radians(-24)
    cos_yaw = math.cos(yaw)
    sin_yaw = math.sin(yaw)

    projected = []
    all_xy = []
    for part in parts:
        part_points = []
        for x, y, z in part["points"]:
            vx = x * cos_yaw - z * sin_yaw
            vz = x * sin_yaw + z * cos_yaw
            part_points.append((vx, y, vz))
            all_xy.append((vx, y))
        projected.append((part, part_points))

    min_x = min(p[0] for p in all_xy)
    max_x = max(p[0] for p in all_xy)
    min_y = min(p[1] for p in all_xy)
    max_y = max(p[1] for p in all_xy)
    model_w = max_x - min_x
    model_h = max_y - min_y
    scale_to_fit = min(width * 0.72 / model_w, height * 0.82 / model_h)
    offset_x = width * 0.52 - ((min_x + max_x) * 0.5) * scale_to_fit
    offset_y = height * 0.52 + ((min_y + max_y) * 0.5) * scale_to_fit

    light = normalize((-0.35, 0.65, 0.62))
    polygons = []
    for part, points in projected:
        for face in part["faces"]:
            depth = sum(points[index][2] for index in face) / len(face)
            normal = face_normal(points, face)
            facing = normal[2]
            if facing < -0.12:
                continue
            shade = max(0.60, min(1.12, 0.86 + 0.32 * sum(normal[i] * light[i] for i in range(3))))
            base = part["color"]
            color = tuple(max(0, min(255, int(c * 255 * shade))) for c in base)
            screen = [
                (
                    points[index][0] * scale_to_fit + offset_x,
                    -points[index][1] * scale_to_fit + offset_y,
                )
                for index in face
            ]
            polygons.append((depth, screen, color))

    for _, screen, color in sorted(polygons, key=lambda item: item[0]):
        draw.polygon(screen, fill=color, outline=(210, 214, 214))

    image.save(path)


def main():
    parts = build_parts()
    write_usda(parts, OUT_DIR / "HumanMannequin.usda")
    write_obj(parts, OUT_DIR / "HumanMannequin.obj", OUT_DIR / "HumanMannequin.mtl")
    write_manifest(parts, OUT_DIR / "README.md")
    render_preview(parts, OUT_DIR / "HumanMannequin_preview.png")
    print(f"Wrote {len(parts)} segmented mannequin parts to {OUT_DIR}")


if __name__ == "__main__":
    main()
