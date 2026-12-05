"""Generate a reproducible memory image and independent cross-correlation oracle."""
from pathlib import Path
from random import Random
import sys

out = Path("build")
out.mkdir(exist_ok=True)
rng = Random(int(sys.argv[1]) if len(sys.argv) > 1 else 429)
kernel = [rng.randrange(-128, 128) for _ in range(9)]
memory = bytearray(4 * 4096)
memory[:9] = bytes(k % 256 for k in kernel)
expected = []
for f in range(3):
    image = [rng.randrange(-128, 128) for _ in range(64)]
    base = (1 + f) * 4096
    memory[base:base + 64] = bytes(p % 256 for p in image)
    for y in range(6):
        for x in range(6):
            value = sum(image[(y + ky) * 8 + x + kx] * kernel[ky * 3 + kx]
                        for ky in range(3) for kx in range(3))
            expected.append(value & 0xffffffff)
(out / "input.hex").write_text("".join(f"{int.from_bytes(memory[i:i+8], 'little'):016x}\n"
                                       for i in range(0, len(memory), 8)))
(out / "expected.hex").write_text("".join(f"{v:08x}\n" for v in expected))
