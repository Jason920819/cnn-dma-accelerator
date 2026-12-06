"""Bit-exact oracle and original four-direction line classification demo."""
import argparse
from pathlib import Path
from random import Random


def convolution(inputs, weights):
    outputs = []
    for out_ch in range(4):
        plane = []
        for y in range(8):
            for x in range(8):
                acc = 0
                for ch, image in enumerate(inputs):
                    start = (out_ch * len(inputs) + ch) * 9
                    for dy in range(3):
                        for dx in range(3):
                            iy, ix = y + dy - 1, x + dx - 1
                            if 0 <= iy < 8 and 0 <= ix < 8:
                                acc += image[8*iy + ix] * weights[start + 3*dy + dx]
                plane.append(acc // 8)
        outputs.append(plane)
    return outputs


def relu(value):
    return max(0, min(127, value))


def infer(image, weights):
    stem = [[relu(x) for x in row] for row in convolution([image], weights[:36])]
    hidden = [[relu(x) for x in row] for row in convolution(stem, weights[36:180])]
    branch = convolution(hidden, weights[180:324])
    added = [[relu(a+b) for a, b in zip(left, right)] for left, right in zip(branch, stem)]
    pooled = [[max(row[top+dy*8+dx] for dy in range(2) for dx in range(2))
               for top in range(64) if top//8%2 == 0 and top%2 == 0] for row in added]
    averages = [sum(row)//16 for row in pooled]
    scores = [sum(a*w for a,w in zip(averages, weights[324+4*c:328+4*c])) for c in range(4)]
    trace = [v for stage in (stem, hidden, branch, added, pooled) for row in stage for v in row]
    return scores, trace + averages


def demo_weights():
    # Matched filters for horizontal, vertical, falling and rising strokes.
    supports = [{3,4,5}, {1,4,7}, {0,4,8}, {2,4,6}]
    stem = [2 if i in line else -1 for line in supports for i in range(9)]
    diagonal = [8 if i == o and k == 4 else 0 for o in range(4) for i in range(4) for k in range(9)]
    head = [1 if i == o else 0 for o in range(4) for i in range(4)]
    return stem + diagonal + diagonal + head


def stroke(label, rng):
    offset = rng.randint(-1, 1)
    level = rng.randint(62, 100)
    image = []
    for y in range(8):
        for x in range(8):
            line = (y-3, x-3, y-x, x+y-7)[label] == offset
            image.append((level if line else 0) + rng.randint(-4, 4))
    return image


def write_hex(path, values, digits):
    mask = (1 << (4*digits))-1
    path.write_text(''.join(f'{v & mask:0{digits}x}\n' for v in values))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--case', choices=['demo','random','zero','extreme'], default='demo')
    parser.add_argument('--seed', type=int, default=429)
    args = parser.parse_args()
    rng = Random(args.seed)
    weights = demo_weights()
    images = [stroke(c,rng) for c in (0,2,3)]
    if args.case != 'demo':
        weights = [rng.randint(-10,10) for _ in weights]
        images = [[rng.randint(-128,127) for _ in range(64)] for _ in range(3)]
        if args.case == 'zero':
            weights[180:324] = [0]*144
        elif args.case == 'extreme':
            weights = [rng.choice([-128,127]) for _ in weights]
    memory = bytearray(4*4096)
    memory[:340] = bytes(w % 256 for w in weights)
    scores, trace = [], []
    for i,image in enumerate(images):
        base = (i+1)*4096
        memory[base:base+64] = bytes(v % 256 for v in image)
        output, layers = infer(image,weights)
        if args.case == 'zero':
            assert layers[:256] == layers[768:1024]
        if args.case == 'demo':
            assert output.index(max(output)) == (0,2,3)[i]
        scores.extend(output)
        trace.extend(layers)
    out = Path('build')
    out.mkdir(exist_ok=True)
    write_hex(out/'input.hex',(int.from_bytes(memory[i:i+8],'little') for i in range(0,len(memory),8)),16)
    write_hex(out/'expected.hex',scores,8)
    write_hex(out/'layers.hex',trace,8)
    if args.case == 'demo':
        model = demo_weights()
        correct = 0
        for i in range(64):
            label = i%4
            prediction, _ = infer(stroke(label,rng), model)
            correct += prediction.index(max(prediction)) == label
        print(f'Synthetic orientation demo: {correct}/64 correct (Python, seed {args.seed})')


if __name__ == '__main__':
    main()
