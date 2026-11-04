"""Generate .hex test vectors from model.py - Step 2 output.
6 cases x (ntt, invntt, polymul) + zeta_rom.hex. Small on purpose (BTech).
"""
import os, json, random
from model import Q, N, ZETAS, ntt, invntt, poly_mul_ntt, poly_mul_naive

HERE = os.path.dirname(os.path.abspath(__file__))
VDIR = os.path.join(HERE, "vectors")
os.makedirs(VDIR, exist_ok=True)

random.seed(42)
CASES = {
    "random":     [random.randrange(Q) for _ in range(N)],
    "all_max":    [Q - 1] * N,
    "impulse_0":  [1] + [0] * (N - 1),
    "impulse_128":[0] * 128 + [1] + [0] * 127,
    "ramp":       [i % Q for i in range(N)],
    "sparse_alt": [Q - 1 if i % 2 else 1 for i in range(N)],
}
B_FIXED = [(3 * i + 7) % Q for i in range(N)]  # second poly for polymul

def w(name, vals):
    with open(os.path.join(VDIR, name), "w") as f:
        for v in vals:
            f.write(f"{v:03x}\n")

manifest = {"q": Q, "n": N, "cases": []}
checks = 0
for cname, a in CASES.items():
    # NTT
    e = ntt(a)
    w(f"ntt_{cname}_in.hex", a); w(f"ntt_{cname}_exp.hex", e)
    assert invntt(e) == a, f"roundtrip fail {cname}"
    # INTT (feed NTT output back)
    w(f"invntt_{cname}_in.hex", e); w(f"invntt_{cname}_exp.hex", a)
    # POLYMUL vs naive oracle
    exp = poly_mul_naive(a, B_FIXED)
    got = poly_mul_ntt(a, B_FIXED)
    assert exp == got, f"polymul mismatch {cname}"
    checks += 1
    manifest["cases"].append(cname)

w("poly_b_fixed.hex", B_FIXED)
w("zeta_rom.hex", ZETAS)
manifest["checks_passed"] = checks
manifest["zeta_depth"] = len(ZETAS)
with open(os.path.join(VDIR, "manifest.json"), "w") as f:
    json.dump(manifest, f, indent=2)
print(f"vectors ok: {checks}/{len(CASES)} polymul agree with naive oracle")
print("dir:", VDIR)
