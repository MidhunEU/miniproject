# Lab 1 — The model and the vectors

**Time:** ~40 min. **Needs:** Python 3 only. **Produces:** the definition of
"correct" this whole project is measured against, and a 10-line NTT you wrote
yourself that agrees with it.

## Why this lab exists

Every other lab ends with "PASS", and a PASS only means something if something
independent defines the expected answer. That is `model/model.py`: plain Python,
plain `% 3329`, no hardware assumptions, no Montgomery domain. If the model and
the RTL disagree, the model wins until you can show the model is wrong.

The subtlety in this project is that an ML-KEM NTT is *negacyclic*: polynomials
are multiplied modulo `x^256 + 1`, so a wrap-around term comes back with a minus
sign. That is the one thing people get wrong when they check an NTT, so this lab
checks the NTT against a schoolbook negacyclic multiply, not against another NTT.

## Prediction

> **Before running anything, write down:**
>
> (a) For `all_max` (all 256 coefficients = 3328), how many of the 256 NTT
> outputs do you expect to be exactly 0? ____
>
> (b) The incomplete 7-layer NTT produces 128 degree-1 polynomials, not 256
> scalars. Given that, is `ntt(ntt(x))` a meaningful operation here? ____

You do not need to be right. You need an answer to compare against.

## Steps

### 1. Regenerate the vectors

```bash
cd <repo>
python3 model/gen_vectors.py
```

Expected (runs in well under a second):

```
vectors ok: 6/6 polymul agree with naive oracle
dir: <repo>/model/vectors
```

That line means: for all six cases, `invntt(ntt(a)) == a` **and**
`poly_mul_ntt(a, b) == poly_mul_naive(a, b)`, where the oracle is the
`256 x 256` schoolbook loop with the `x^256 = -1` wrap.

`git status` should be clean afterwards: the generator is seeded (`random.seed(42)`),
so it rewrites identical files. If you see modified vectors, stop — something
changed in the model.

### 2. Look at what a vector actually is

```bash
head -3 model/vectors/ntt_random_in.hex
head -3 model/vectors/ntt_random_exp.hex
cat model/vectors/manifest.json
```

Three hex digits per line, one coefficient, 256 lines, values `000`..`d00`
(0..3328). 26 `.hex` files: 6 cases x (forward in/exp, inverse in/exp) + the
second polynomial + the zeta table.

### 3. Check your prediction (a)

```bash
python3 - <<'PY'
from model.model import Q, N, ntt
a = [Q - 1] * N
e = ntt(a)
print("zeros:", sum(1 for c in e if c == 0), "of", len(e))
print("first four:", e[:4])
PY
```

The answer is **0** zeros: no output coefficient is exactly 0, and the first four
are 2913, 2913, 2959, 2959. If you predicted something else, the useful question
is which structural assumption misled you — the common one is treating this as a
full 256-point NTT of a constant polynomial, which would give 256 non-zero values
of a different shape. The 7-layer transform stops before that point.

### 4. Write the transform yourself, from the model's structure

Do not copy `model.py`. Type this, run it, and check it against `model.ntt`:

```bash
python3 - <<'PY'
from model.model import Q, ZETAS, ntt   # ntt() is only for the comparison at the end

def hand_ntt(x):
    r = list(x)
    k = 1
    length = 128
    while length >= 2:
        for start in range(0, 256, 2 * length):
            z = ZETAS[k]
            k += 1
            for j in range(start, start + length):
                t = (z * r[j + length]) % Q
                r[j + length] = (r[j] - t) % Q
                r[j] = (r[j] + t) % Q
        length //= 2
    return r

a = [(7 * i + 3) % Q for i in range(256)]
print("hand == model:", hand_ntt(a) == ntt(a))
print("first four:   ", hand_ntt(a)[:4])
```

Expected: `hand == model: True`.

If it is `False`, the usual causes are (1) incrementing `k` inside the `j` loop
instead of once per block — one zeta per block, not per butterfly; (2) `length`
halving at the wrong level; (3) forgetting that `start` steps by `2*length`.

Notice what you just wrote: 7 layers, 128 butterflies each, one twiddle per
block. That is the entire algorithm. Everything else in this repo is about doing
it in 925 clock cycles instead of 896 multiply-reduce operations of arbitrary
latency.

## If that did not happen

| Symptom | Cause | Fix |
|---|---|---|
| `ModuleNotFoundError: model` | run from the repo root, not from `model/` | `cd <repo>` first |
| `vectors ok: 0/6` | you edited `model.py` | `git checkout model/model.py` |
| hand NTT differs only at a few indices | zeta index advanced per butterfly | move `k += 1` out of the inner loop |
| `git status` shows modified vectors | generator changed | check `random.seed(42)` is still there |

## Sign-off

- [ ] `vectors ok: 6/6` observed: ______ (date)
- [ ] prediction (a): ____ , measured: ____
- [ ] `hand == model: True`

Next: [Lab 2 — Barrett reducer](02-barrett.md)
