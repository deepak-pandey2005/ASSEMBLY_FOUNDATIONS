# Project 04: 3D Sphere Raytracer (Pure x86-64 Assembly)

A 3D mathematical raytracer written entirely in x86-64 assembly that casts primary rays from a virtual camera, tests ray-sphere intersection quadratic equations, and applies Lambertian diffuse surface shading with light vectors.

---

## 🎨 Graphics & Math Architecture
- **Camera Model**:
  - Virtual pinhole camera at $(0, 0, -2)$ looking along $+Z$.
  - Viewplane mapping pixel coordinates $(X, Y)$ into normalized world ray directions $(R_x, R_y, R_z)$.
- **Ray-Sphere Intersection**:
  - Solves the quadratic equation:
    $$\| \mathbf{P} - \mathbf{C} \|^2 = r^2$$
    $$\mathbf{D} \cdot \mathbf{D} \, t^2 + 2 (\mathbf{O} - \mathbf{C}) \cdot \mathbf{D} \, t + (\mathbf{O} - \mathbf{C}) \cdot (\mathbf{O} - \mathbf{C}) - r^2 = 0$$
- **Lambertian Diffuse Shading**:
  - Computes the surface normal vector $\mathbf{N} = \frac{\mathbf{P} - \mathbf{C}}{\|\mathbf{P} - \mathbf{C}\|}$.
  - Shading brightness is proportional to the dot product of normal and light direction:
    $$I = \max(0, \, \mathbf{N} \cdot \mathbf{L})$$
- **Output Format**:
  - Uncompressed 24-bit RGB Portable Pixmap (`render.ppm`).

---

## 🛠️ Build and Run

```bash
# Build raytracer
make

# Render image
make run

# Clean output
make clean
```


---

## 🔬 Byte-by-Byte Diagrams & Optimization Variants

### 1. Output PPM (P6) Binary File Layout (`307,215` bytes)
```text
Offset   0..14 (15 B)              Offset 15..307214 (307,200 B = 320 * 320 * 3)
+---------------------------------+----+----+----+----+----+----+-----+
| "P6\n320 320\n255\n"            | R0 | G0 | B0 | R1 | G1 | B1 | ... |
+---------------------------------+----+----+----+----+----+----+-----+
                                    ^    ^    ^
                                    |    |    +-- Blue  (0..255)
                                    |    +------- Green (0..255)
                                    +------------ Red   (0..255)
```

### 2. AVX2 256-Bit `YMM` 8-Pixel SIMD Lane Map (`raytrace_opt.asm`)
```text
Bit   0..31    32..63   64..95   96..127  128..159 160..191 192..223 224..255
     +--------+--------+--------+--------+--------+--------+--------+--------+
YMM  | Lane 0 | Lane 1 | Lane 2 | Lane 3 | Lane 4 | Lane 5 | Lane 6 | Lane 7 |
     |  x+0   |  x+1   |  x+2   |  x+3   |  x+4   |  x+5   |  x+6   |  x+7   |
     +--------+--------+--------+--------+--------+--------+--------+--------+
```

### 3. Side-by-Side Files
- `raytrace_unopt.asm`: Scalar pixel-by-pixel baseline (`imul` + conditional branches + 2 `sys_write` calls).
- `raytrace_opt.asm`: AVX2 8-pixel-wide vectorized math (`vpmulld`, `vpcmpgtd`, `vpmaxsd`/`vpminsd`), fast 24-byte background fill, single contiguous `sys_write`.
- `raytrace_ref.c`: Side-by-side C reference compiled with `gcc -O3 -march=native`.
- Run `make test` to verify **bit-exact** output across all three, and `make bench` to benchmark.
