"""Export the original Puffer source GLB as a RealityKit-ready USDZ.

Run from macOS Blender in background mode.
blender -b --python-exit-code 1 --python scripts/export-puffer-source.py -- model/Puffer.glb model/PufferRuntime.usdz
"""

import argparse
import ctypes
import json
from pathlib import Path
from struct import unpack
import sys
from tempfile import TemporaryDirectory

import bpy
import numpy as np
from pxr import Sdf, Usd, UsdGeom, UsdShade, Vt


TARGET_TRIANGLES = 120_000
TEXTURE_SIZE = 2048
# meshoptimizer option and per-vertex flags used by simplifyWithAttributes.
SIMPLIFY_PERMISSIVE = 1 << 5
SIMPLIFY_VERTEX_PROTECT = 1 << 1
BASE_COLOR_NAME = "PufferColorSource.jpg"


def read_source(source):
    with source.open("rb") as file:
        magic, version, _ = unpack("<4sII", file.read(12))
        json_bytes, json_type = unpack("<I4s", file.read(8))
        if (magic, version, json_type) != (b"glTF", 2, b"JSON"):
            raise ValueError("Expected the original glTF 2.0 binary asset")
        metadata = json.loads(file.read(json_bytes))
        binary_bytes, binary_type = unpack("<I4s", file.read(8))
        if binary_type != b"BIN\x00":
            raise ValueError("The source GLB has no embedded binary data")
        binary_offset = file.tell()
    binary = np.memmap(source, mode="r", dtype=np.uint8, offset=binary_offset, shape=(binary_bytes,))

    scene = metadata["scenes"][metadata["scene"]]
    node_id, = scene["nodes"]
    node = metadata["nodes"][node_id]
    if {"matrix", "translation", "rotation", "scale", "children"} & node.keys():
        raise ValueError("The source mesh must use the original untransformed coordinate frame")
    primitive, = metadata["meshes"][node["mesh"]]["primitives"]
    if primitive.get("mode", 4) != 4:
        raise ValueError("The source mesh must contain indexed triangles")
    material = metadata["materials"][primitive["material"]]
    surface = material["pbrMetallicRoughness"]
    texture = metadata["textures"][surface["baseColorTexture"]["index"]]
    image = metadata["images"][texture["source"]]
    if image["mimeType"] != "image/jpeg":
        raise ValueError("Expected the original embedded JPEG texture")
    image_view = metadata["bufferViews"][image["bufferView"]]
    start = image_view.get("byteOffset", 0)
    jpeg = binary[start:start + image_view["byteLength"]]

    def accessor(index, columns, dtype, component_type):
        access = metadata["accessors"][index]
        storage = metadata["bufferViews"][access["bufferView"]]
        if access["componentType"] != component_type or "byteStride" in storage or "sparse" in access:
            raise ValueError("Unexpected vertex or index buffer storage")
        offset = storage.get("byteOffset", 0) + access.get("byteOffset", 0)
        return np.frombuffer(
            binary, dtype=dtype, count=access["count"] * columns, offset=offset
        ).reshape(-1, columns)

    attributes = primitive["attributes"]
    points = accessor(attributes["POSITION"], 3, "<f4", 5126)
    normals = accessor(attributes["NORMAL"], 3, "<f4", 5126)
    uv = accessor(attributes["TEXCOORD_0"], 2, "<f4", 5126)
    triangles = accessor(primitive["indices"], 1, "<u4", 5125).reshape(-1, 3)
    return points, normals, uv, triangles, jpeg, material


def simplify(points, normals, uv, triangles):
    blender = Path(bpy.app.binary_path).resolve()
    library = blender.parent.parent / "Resources" / "lib" / "libmeshoptimizer.dylib"
    meshopt = ctypes.CDLL(str(library)).meshopt_simplifyWithAttributes
    pointer = ctypes.c_void_p
    size = ctypes.c_size_t
    meshopt.restype = size
    meshopt.argtypes = [
        pointer, pointer, size,  # destination, indices, index count
        pointer, size, size,  # positions, vertex count, position stride
        pointer, size, pointer, size,  # attributes, stride, weights, attribute count
        pointer, size, ctypes.c_float, ctypes.c_uint, ctypes.POINTER(ctypes.c_float),
    ]

    # Many coincident source vertices differ only in their normals. Let those
    # seams simplify, but protect every wedge of a true texture-coordinate seam.
    keys = np.ascontiguousarray(points).view(np.dtype((np.void, 3 * points.dtype.itemsize))).ravel()
    _, first, group = np.unique(keys, return_index=True, return_inverse=True)
    different_uv = np.any(uv != uv[first[group]], axis=1)
    seam_flags = np.zeros(len(first), dtype=np.uint8)
    seam_flags[group[different_uv]] = SIMPLIFY_VERTEX_PROTECT
    vertex_flags = seam_flags[group]
    attributes = np.column_stack((normals, uv))
    weights = np.array([0.10, 0.10, 0.10, 0.07, 0.07], dtype=np.float32)
    indices = np.empty_like(triangles)
    error = ctypes.c_float()
    index_count = meshopt(
        indices.ctypes.data, triangles.ctypes.data, triangles.size,
        points.ctypes.data, len(points), points.strides[0],
        attributes.ctypes.data, attributes.strides[0], weights.ctypes.data, attributes.shape[1],
        vertex_flags.ctypes.data, min(TARGET_TRIANGLES * 3, triangles.size),
        0.009, SIMPLIFY_PERMISSIVE, ctypes.byref(error),
    )
    if not index_count or index_count % 3:
        raise RuntimeError("Could not simplify the Puffer source triangles")
    print(
        f"Simplified {len(triangles):,} → {index_count // 3:,} triangles "
        f"with measured normalized error {error.value:.7g}.",
        flush=True,
    )
    return indices[:index_count // 3]


def classify_belly(points, triangles):
    # Keep the partition outside the pressure ellipse and below the mouth
    # movement in PufferSurfacePose, so shared vertices receive zero offsets.
    belly = np.empty(len(triangles), dtype=bool)
    batch_size = 200_000
    for start in range(0, len(triangles), batch_size):
        batch = slice(start, start + batch_size)
        vertices = points[triangles[batch]]
        x, y, z = vertices.mean(axis=1).T
        belly[batch] = (
            (vertices[:, :, 1].max(axis=1) <= -0.108)
            & (x > 0.18)
            & ((z / 0.295) ** 2 + ((y + 0.229) / 0.119) ** 2 < 1)
        )
    return belly


def author_material(stage, root, original_material):
    data = original_material["pbrMetallicRoughness"]
    material = UsdShade.Material.Define(stage, root.AppendChild("SourceMaterial"))
    preview = UsdShade.Shader.Define(stage, material.GetPath().AppendChild("Surface"))
    preview.CreateIdAttr("UsdPreviewSurface")
    preview.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(data["metallicFactor"])
    preview.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(data["roughnessFactor"])

    texture = UsdShade.Shader.Define(stage, material.GetPath().AppendChild("Texture"))
    texture.CreateIdAttr("UsdUVTexture")
    for name, value in (("sourceColorSpace", "sRGB"), ("wrapS", "repeat"), ("wrapT", "repeat")):
        texture.CreateInput(name, Sdf.ValueTypeNames.Token).Set(value)
    texture.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(Sdf.AssetPath(BASE_COLOR_NAME))

    uv = UsdShade.Shader.Define(stage, material.GetPath().AppendChild("UV"))
    uv.CreateIdAttr("UsdPrimvarReader_float2")
    uv.CreateInput("varname", Sdf.ValueTypeNames.String).Set("st")

    texture.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(
        uv.CreateOutput("result", Sdf.ValueTypeNames.Float2)
    )
    preview.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(
        texture.CreateOutput("rgb", Sdf.ValueTypeNames.Float3)
    )
    material.CreateSurfaceOutput().ConnectToSource(preview.CreateOutput("surface", Sdf.ValueTypeNames.Token))
    return material


def author_mesh(stage, root, name, material, vertex_channels, triangles, double_sided):
    points, normals, uv = vertex_channels
    included = np.zeros(len(points), dtype=bool)
    included[triangles] = True
    remap = np.empty(len(points), dtype=np.int32)
    remap[included] = np.arange(included.sum(), dtype=np.int32)

    mesh = UsdGeom.Mesh.Define(stage, root.AppendChild(name))
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    mesh.CreateDoubleSidedAttr(double_sided)
    UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(material)

    local_points = points[included]
    mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(local_points))
    extent = np.stack((local_points.min(axis=0), local_points.max(axis=0)))
    mesh.CreateExtentAttr(Vt.Vec3fArray.FromNumpy(extent))
    mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(normals[included]))
    mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
    mesh.CreateFaceVertexCountsAttr(Vt.IntArray.FromNumpy(np.full(len(triangles), 3, dtype=np.int32)))
    mesh.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(remap[triangles].ravel()))

    st = UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex)
    local_uv = uv[included]
    local_uv[:, 1] = 1 - local_uv[:, 1]
    st.Set(Vt.Vec2fArray.FromNumpy(local_uv))
    print(f"{name}: {len(triangles):,} triangles and {len(local_points):,} vertices", flush=True)


def export(source, destination):
    points, normals, uv, triangles, jpeg, original_material = read_source(source)
    triangles = simplify(points, normals, uv, triangles)
    belly = classify_belly(points, triangles)
    double_sided = original_material.get("doubleSided", False)
    destination.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="puffer-export-", dir=destination.parent) as scratch:
        work = Path(scratch)
        original = work / "original.jpg"
        original.write_bytes(jpeg)
        image = bpy.data.images.load(str(original), check_existing=False)
        try:
            if tuple(image.size) != (8192, 8192):
                raise ValueError("Expected the square 8K source color atlas")
            image.scale(TEXTURE_SIZE, TEXTURE_SIZE)
            image.save(filepath=str(work / BASE_COLOR_NAME), quality=94)
        finally:
            bpy.data.images.remove(image)
        layer = work / "PufferSource.usdc"
        stage = Usd.Stage.CreateNew(str(layer))
        root = UsdGeom.Xform.Define(stage, "/Puffer")
        stage.SetDefaultPrim(root.GetPrim())
        Usd.ModelAPI(root).SetKind("component")
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1)
        shader = author_material(stage, root.GetPath(), original_material)
        for name, mask in (("Body", ~belly), ("Belly", belly)):
            author_mesh(stage, root.GetPath(), name, shader, (points, normals, uv), triangles[mask], double_sided)
        stage.GetRootLayer().Save()
        package = work / destination.name
        # Both dependencies are authored here with relative paths. Add the root
        # layer first and let USD align the uncompressed ZIP members for ARKit.
        writer = Sdf.ZipFileWriter.CreateNew(str(package))
        for resource in (layer, work / BASE_COLOR_NAME):
            if not writer.AddFile(str(resource), resource.name):
                raise RuntimeError(f"Could not package {resource.name}")
        if not writer.Save():
            raise RuntimeError("Could not save the USDZ package")
        package.replace(destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    if args.destination.suffix != ".usdz":
        parser.error("destination must end in .usdz")
    export(args.source.resolve(), args.destination.resolve())


if __name__ == "__main__":
    main()
