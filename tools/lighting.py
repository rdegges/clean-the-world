"""Build a game-local Godot 4.8 Linux runtime with specialized lighting shaders.

Godot's glsl_builders.py embeds shader sources as a DEFLATE resource.
Only replace known source resources, preserving both sizes and the trailing NUL.
Never overwrite the supplied engine. Unknown versions fail closed.
"""
import hashlib
import re
import sys
import zlib
from pathlib import Path

# Prefix of the compressed resource, SHA-256 of the original GLSL including NUL.
SHADERS = {
    "Forward+": ("78daecbdfb731b37b2307a7fa5fe8ad9", "dc5c1f9aff341a2302233787478a6f1f9eaed51f8f1696bdcda84742f6a3dc6c"),
    "SSAO": ("78dacd3bfd53e33896f72bf92bbc3575", "ff99c3d21e1f835f40eb58af4824524fa28605f7666472fb17b0bf83c85687b3"),
    "SSIL": ("78dacd3b6973dbc8b1ef2bf92b26b5f5", "91e5c9905f77145aa49e48584a59288107973d1225ec1c72f8f25c14c4a2a2ee"),
}


def uses_probes(game):
    """Retain the generic path for unknown projects and opaque scene formats."""
    if not (game / "project.godot").is_file():
        return True
    for path in game.rglob("*"):
        if ".godot" in path.parts:
            continue
        if path.suffix in {".res", ".scn", ".cs", ".gdextension"}:
            return True
        if path.suffix in {".gd", ".tscn", ".tres"}:
            source = path.read_text()
            if "ReflectionProbe" in source or "reflection_probe_create" in source:
                return True
    return False


def forward(source, game):
    if uses_probes(game):
        return source
    # The vertex and fragment stages share one resource. Keep the fragment
    # offset fixed. Specialize only the local reflection-probe traversal.
    vertex, fragment = source.split("\0")
    start = fragment.index("cluster_get_item_range(cluster_reflection_offset")
    end = fragment.index("item_to = subgroupBroadcastFirst(subgroupMax(item_to));", start)
    end = fragment.index(";", end) + 1
    # A constant empty range eliminates the buffer read and subgroup reductions.
    # Sky reflections, screen-space reflections, decals and lights stay live.
    fragment = fragment[:start] + "item_min = item_max = item_from = item_to = 0u;" + fragment[end:]
    return vertex + "\0" + re.sub(r"(?m)^\t+", "", fragment)


def specialize(source, effect):
    if effect == "Forward+":
        return forward(source, Path(__file__).resolve().parents[1] / "game")
    # Godot maps the project quality to max(0, quality - 1). Preserve the
    # general and adaptive paths for every other runtime configuration.
    quality = 0 if effect == "SSAO" else 1
    call = next(line.strip() for line in source.splitlines() if "params.quality, false);" in line)
    fast = call.replace("params.quality", str(quality))
    source = source.replace(call, f"if (params.quality == {quality}) {{ {fast} }} else {{ {call} }}")

    # Literal indices expose the sample offsets and weights to constant folding.
    # Keep the mirrored reads, sample order and running sum exactly as authored.
    loop = "if ((p_quality_level != 3) || p_adaptive_base) {"
    tap = next(line.strip() for line in source.splitlines() if effect + "Tap(" in line and ", i, " in line)
    taps = "\n".join(tap.replace(", i, ", f", {i}, ") for i in range((3, 5)[quality]))
    source = source.replace(loop, f"if (!p_adaptive_base && p_quality_level == {quality}) {{\n{taps}\n}} else {loop}")
    if effect == "SSAO":
        # Level zero has no edge filtering. A fully faded sample has unit visibility.
        mark = "pix_center_pos *= 0.99;"
        source = source.replace(mark, mark + """
        if (!p_adaptive_base && p_quality_level == 0 &&
                pix_center_pos.z * params.fade_out_mul + params.fade_out_add <= 0.0) {
            r_shadow_term = 1.0;
            r_edges = vec4(1.0);
            r_weight = 0.0;
            return;
        }""")
    # Compact local names only. Keep descriptor and push constant names intact.
    names = sorted(set(re.findall(r"\b[pr]_[a-zA-Z0-9_]+", source)))
    for i, name in enumerate(names):
        source = re.sub(r"\b" + name + r"\b", f"ctw{i}", source)
    return "\n".join(line.strip() for line in source.splitlines() if line.strip()) + "\n"


def build(engine, output):
    data = bytearray(engine.read_bytes())
    for effect, (prefix, digest) in SHADERS.items():
        marker = bytes.fromhex(prefix)
        if data.count(marker) != 1:
            raise ValueError(f"Expected a single Godot 4.8 {effect} resource in {engine}")
        start = data.index(marker)
        blob = data[start:start + 65536]
        decoder = zlib.decompressobj()
        raw = decoder.decompress(blob)
        if not decoder.eof or hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"Unexpected {effect} source")
        size = len(blob) - len(decoder.unused_data)
        code = specialize(raw[:-1].decode(), effect).encode()
        padded = code.ljust(len(raw) - 1) + b"\0"
        packed = zlib.compress(padded, 9)
        if len(padded) != len(raw) or len(packed) > size:
            raise ValueError(f"{effect} exceeds resource capacity: {len(packed)}/{size}, {len(padded)}/{len(raw)}")
        data[start:start + size] = packed.ljust(size, b"\0")
        if zlib.decompress(data[start:start + size]) != padded:
            raise ValueError(f"{effect} verification failed")
    with output.open("xb") as stream:
        stream.write(data)
    output.chmod(0o755)


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(sys.argv[2]))
