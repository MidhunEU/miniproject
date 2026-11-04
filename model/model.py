"""Golden model for ML-KEM NTT - Step 2 MODEL.
Plain-arithmetic version (% 3329) of FIPS 203 Algs 8/9/10 + pq-crystals ntt.c.
No Montgomery domain: functionally identical polynomial product, readable for BTech.
Zeta table = reference signed table converted via % Q (values match ref C).
"""
Q = 3329
N = 256
INV128 = 3303  # pow(128, -1, Q)

ZETAS_SIGNED = None  # not used here; reference stores Montgomery form (zeta*R).
# Plain twiddles derived exactly like pq-crystals ntt.c init_ntt(), minus Montgomery factor:
#   zeta_plain[i] = 17^tree[i] mod q, tree = 7-bit bit-reversal order from ntt.c.
_TREE = [
  0,64,32,96,16,80,48,112,8,72,40,104,24,88,56,120,
  4,68,36,100,20,84,52,116,12,76,44,108,28,92,60,124,
  2,66,34,98,18,82,50,114,10,74,42,106,26,90,58,122,
  6,70,38,102,22,86,54,118,14,78,46,110,30,94,62,126,
  1,65,33,97,17,81,49,113,9,73,41,105,25,89,57,121,
  5,69,37,101,21,85,53,117,13,77,45,109,29,93,61,125,
  3,67,35,99,19,83,51,115,11,75,43,107,27,91,59,123,
  7,71,39,103,23,87,55,119,15,79,47,111,31,95,63,127,
]
assert len(_TREE) == 128
ZETAS = [pow(17, t, Q) for t in _TREE]  # unsigned 0..3328 for ROM / RTL


def fqmul(a, b):
    return (a * b) % Q


def ct(a, b, z):
    t = fqmul(b, z)
    return (a + t) % Q, (a - t) % Q


def gs(a, b, z):
    u, v = a, b
    return (u + v) % Q, fqmul((v - u) % Q, z)  # ref invntt: b2=(b-a)*z


def ntt(r):
    r = list(r)
    k = 1
    length = 128
    while length >= 2:
        start = 0
        while start < 256:
            zeta = ZETAS[k]
            k += 1
            for j in range(start, start + length):
                t = fqmul(zeta, r[j + length])
                r[j + length] = (r[j] - t) % Q
                r[j] = (r[j] + t) % Q
            start = start + 2 * length
        length //= 2
    return r


def invntt(r):
    r = list(r)
    k = 127
    length = 2
    while length <= 128:
        start = 0
        while start < 256:
            zeta = ZETAS[k]
            k -= 1
            for j in range(start, start + length):
                t = r[j]
                r[j] = (t + r[j + length]) % Q
                r[j + length] = (r[j + length] - t) % Q
                r[j + length] = fqmul(zeta, r[j + length])
            start = start + 2 * length
        length *= 2
    return [(c * INV128) % Q for c in r]


def basemul(a, b):
    """a,b = NTT-domain polys (bit-reversed). Returns poly product in NTT domain."""
    r = [0] * 256
    for i in range(0, 256, 4):
        zeta = ZETAS[64 + i // 4]
        # pair 0
        r[i] = (fqmul(a[i+1], b[i+1]) * zeta + fqmul(a[i], b[i])) % Q
        r[i+1] = (fqmul(a[i], b[i+1]) + fqmul(a[i+1], b[i])) % Q
        # pair 1 (zeta negated per ref: uses -zeta for odd index)
        zeta2 = (-zeta) % Q
        r[i+2] = (fqmul(a[i+3], b[i+3]) * zeta2 + fqmul(a[i+2], b[i+2])) % Q
        r[i+3] = (fqmul(a[i+2], b[i+3]) + fqmul(a[i+3], b[i+2])) % Q
    return r


def poly_mul_ntt(a, b):
    return invntt(basemul(ntt(a), ntt(b)))


def poly_mul_naive(a, b):
    """Schoolbook negacyclic mod (x^256+1, q). Ground-truth oracle."""
    c = [0] * 256
    for i in range(256):
        for j in range(256):
            k = i + j
            if k < 256:
                c[k] = (c[k] + a[i] * b[j]) % Q
            else:
                c[k - 256] = (c[k - 256] - a[i] * b[j]) % Q
    return c
