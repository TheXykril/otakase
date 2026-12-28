#!/usr/bin/env python3
"""Makes an app's own shaders work on Samsung TVs.

flutter-tizen's engine brings its vertex shaders only as GLSL ES 1.00, but
picks the 3.00 version of an app's fragment shader on any graphics driver
that knows it. The two don't link, and what the shader paints is missing.
This puts the 1.00 version in the 3.00 one's place. tizen/Runner.csproj runs
it on every build.

    tizen-shaders.py <flutter_assets/shaders>
"""
import pathlib
import struct
import sys

# Fields of the table RuntimeStages in the engine's runtime_stage.fbs.
OPENGLES, OPENGLES3 = 2, 3


def use_gles2(path):
    data = bytearray(path.read_bytes())
    if data[4:8] != b'IPLR':
        sys.exit(f'{path} is no compiled shader')
    root, = struct.unpack_from('<I', data, 0)
    vtable = root - struct.unpack_from('<i', data, root)[0]

    def field(index):
        offset, = struct.unpack_from('<H', data, vtable + 4 + 2 * index)
        if offset == 0:
            sys.exit(f'{path} lacks an OpenGL ES version')
        return root + offset

    old, new = field(OPENGLES), field(OPENGLES3)
    stage = old + struct.unpack_from('<I', data, old)[0]
    struct.pack_into('<I', data, new, stage - new)
    path.write_bytes(data)


for shader in pathlib.Path(sys.argv[1]).glob('*.frag'):
    use_gles2(shader)
