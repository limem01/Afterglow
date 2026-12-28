"""Reads a full-screen recording and checks that the glow and the cover really move, smoothly. Usage: screen.py screen.mov"""
import subprocess, sys
W, H, F = 192, 124, 60
raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", "0.5", "-i", sys.argv[1], "-vf", f"fps={F},scale={W}:{H}:flags=area", "-pix_fmt", "gray", "-f", "rawvideo", "-"], capture_output=True).stdout
n = len(raw) // (W * H); f = [raw[i * W * H:(i + 1) * W * H] for i in range(n)]
edge = [x for x in range(W)] + [y * W for y in range(H)] + [y * W + W - 1 for y in range(H)] + [(H - 1) * W + x for x in range(W)]
side = [y * W + x for y in range(20, 104) for x in list(range(12, 40)) + list(range(152, 180))]     # beside the cover, away from lyrics
bad = 0
light = sum(sum(x) for x in f[::10]) / (len(f[::10]) * W * H * 255)
print(f"average screen brightness {light * 100:.1f}%")
for name, px, least in (("edge glow", edge, 0.15), ("cover and colours", side, 0.01)):
    d = [sum(abs(b[i] - a[i]) for i in px) / len(px) for a, b in zip(f, f[1:])]
    s = sorted(d); mean = sum(d) / len(d); still = run = 0
    for v in d: run = run + 1 if v < least * 0.05 else 0; still = max(still, run)
    ok = mean > least and still <= 12
    bad += not ok
    print("ok  " if ok else "FAIL", f"{name}: mean change {mean:.3f}, 99th {s[int(len(s) * .99)]:.3f}, largest {s[-1]:.3f}, longest freeze {still} frames of {n}")
sys.exit(bad > 0)
