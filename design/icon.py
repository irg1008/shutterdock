"""Render the ShutterDock icon as glass. Run with:

blender -b --factory-startup -P design/icon.py -- blades.json out.png [dark|light|orange] [size] [samples]
"""

import json
import math
import sys

import bmesh
import bpy

blades_file, out, style, size, samples = (sys.argv[sys.argv.index("--") + 1 :] + ["dark", "1024", "192"])[:5]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def linear(hex_colour):
    parts = [int(hex_colour[i : i + 2], 16) / 255 for i in (0, 2, 4)]
    return (*[p / 12.92 if p <= 0.04045 else ((p + 0.055) / 1.055) ** 2.4 for p in parts], 1)


STYLES = {
    # background centre and edge, blade colours top to bottom, how much the blades glow
    "dark": ("4a2410", "0d0d10", ("ffd06b", "ff9500", "ff4d12"), 0.35),
    "light": ("ffffff", "ffe9d2", ("ffc24a", "ff9500", "ff5312"), 0.25),
    "orange": ("ffb340", "ff5a14", ("ffffff", "fff1dc", "ffd9a8"), 0.12),
}
centre, edge, colours, glow = STYLES[style]
dark = style == "dark"


def gradient(tree, factor, stops):
    ramp = tree.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = "EASE"
    while len(ramp.color_ramp.elements) < len(stops):
        ramp.color_ramp.elements.new(0.5)
    for element, (position, colour) in zip(ramp.color_ramp.elements, stops):
        element.position, element.color = position, linear(colour)
    tree.links.new(factor, ramp.inputs[0])
    return ramp.outputs[0]


def material(name):
    made = bpy.data.materials.new(name)
    made.use_nodes = True
    return made, made.node_tree, made.node_tree.nodes["Principled BSDF"]


# Blades
glass, tree, shader = material("glass")
position = tree.nodes.new("ShaderNodeNewGeometry").outputs["Position"]
split = tree.nodes.new("ShaderNodeSeparateXYZ")
tree.links.new(position, split.inputs[0])
across = tree.nodes.new("ShaderNodeMath")
across.operation = "MULTIPLY_ADD"
across.inputs[1].default_value, across.inputs[2].default_value = -0.5, 0.5
tree.links.new(split.outputs["Y"], across.inputs[0])
colour = gradient(tree, across.outputs[0], list(zip((0.05, 0.5, 0.95), colours)))
tree.links.new(colour, shader.inputs["Base Color"])
tree.links.new(colour, shader.inputs["Emission Color"])
for name, value in {
    "Roughness": 0.06, "IOR": 1.46, "Transmission Weight": 0.92, "Emission Strength": glow,
    "Coat Weight": 1.0, "Coat Roughness": 0.02,
}.items():
    shader.inputs[name].default_value = value

THICKNESS = 0.2
for index, outline in enumerate(json.load(open(blades_file))):
    shape = bmesh.new()
    face = shape.faces.new([shape.verts.new((x, y, 0)) for x, y in outline])
    raised = bmesh.ops.extrude_face_region(shape, geom=[face])["geom"]
    bmesh.ops.translate(shape, verts=[v for v in raised if isinstance(v, bmesh.types.BMVert)], vec=(0, 0, THICKNESS))
    bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    mesh = bpy.data.meshes.new("blade")
    shape.to_mesh(mesh)
    blade = bpy.data.objects.new("blade", mesh)
    scene.collection.objects.link(blade)
    mesh.materials.append(glass)
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    bevel = blade.modifiers.new("bevel", "BEVEL")
    bevel.width, bevel.segments, bevel.limit_method, bevel.angle_limit = 0.075, 12, "ANGLE", math.radians(50)
    bevel.harden_normals = True
    # A slight tilt, like the overlapping blades of a real shutter.
    middle = math.radians(60 * index + 90)
    pivot = bpy.data.objects.new("pivot", None)
    scene.collection.objects.link(pivot)
    pivot.location.z = 0.12
    pivot.rotation_mode = "AXIS_ANGLE"
    pivot.rotation_axis_angle = (math.radians(7), math.cos(middle), math.sin(middle), 0)
    blade.parent = pivot

# Background
bpy.ops.mesh.primitive_plane_add(size=12)
floor, tree, shader = material("background")
bpy.context.object.data.materials.append(floor)
position = tree.nodes.new("ShaderNodeNewGeometry").outputs["Position"]
length = tree.nodes.new("ShaderNodeVectorMath")
length.operation = "LENGTH"
tree.links.new(position, length.inputs[0])
colour = gradient(tree, length.outputs["Value"], [(0.0, centre), (1.0, edge)])
tree.links.new(colour, shader.inputs["Base Color"])
tree.links.new(colour, shader.inputs["Emission Color"])
shader.inputs["Emission Strength"].default_value = 0.6 if dark else 0.55
shader.inputs["Roughness"].default_value = 0.6


def light(kind_size, place, power, tint="ffffff"):
    data = bpy.data.lights.new("light", "AREA")
    data.shape, (data.size, data.size_y), data.energy = "RECTANGLE", kind_size, power
    data.color = linear(tint)[:3]
    lamp = bpy.data.objects.new("light", data)
    lamp.location = place
    scene.collection.objects.link(lamp)
    aim = lamp.constraints.new("TRACK_TO")
    aim.target, aim.track_axis, aim.up_axis = target, "TRACK_NEGATIVE_Z", "UP_Y"


target = bpy.data.objects.new("target", None)
scene.collection.objects.link(target)
strength = 1.0 if dark else 0.7
light((3.2, 0.7), (-0.6, 3.0, 2.6), 90 * strength)
light((0.5, 2.6), (-3.0, 0.6, 2.2), 45 * strength)
light((2.6, 0.4), (1.2, -3.0, 1.6), 40 * strength, "ffb066")
light((1.4, 1.4), (1.6, 1.4, 4.5), 35 * strength)

world = bpy.data.worlds.new("world")
scene.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = linear("8a8fa0" if dark else "ffffff")
world.node_tree.nodes["Background"].inputs[1].default_value = 0.12 if dark else 0.35

camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
camera.data.lens, camera.data.sensor_width = 85, 36
camera.location = (0, 0, 6.65)
scene.collection.objects.link(camera)
scene.camera = camera

scene.render.engine = "CYCLES"
devices = bpy.context.preferences.addons["cycles"].preferences
for backend in ("OPTIX", "CUDA"):
    try:
        devices.compute_device_type = backend
        devices.get_devices()
        for device in devices.devices:
            device.use = device.type == backend
        scene.cycles.device = "GPU"
        break
    except TypeError:
        continue
scene.cycles.samples = int(samples)
scene.cycles.use_denoising = True
scene.cycles.transmission_bounces = 16
scene.view_settings.view_transform = "Standard"
scene.render.resolution_x = scene.render.resolution_y = int(size)
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGB"
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
