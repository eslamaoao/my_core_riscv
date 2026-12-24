// -----------------------------------------------------------------------------
// File   : fpu_ref.js
// Owner  : Eslam Ashraf
// Brief  : Exact reference for the floating-point unit
// -----------------------------------------------------------------------------
// It calculates with whole numbers of any size (BigInt), so every sum, product,
// quotient and root is exact until the one rounding step at the end. It shares
// nothing with the RTL: no window, no normalizer, no bit-by-bit division.
//
//   node tb/ex/fpu_ref.js build/ex/fpu.txt 100000 7      100,000 tests, seed 7
//
// One line per test:  operation  rounding mode  a  b  c  result  flags   (hex)
// -----------------------------------------------------------------------------

const OPS = ['add', 'sub', 'mul', 'div', 'sqrt', 'sgnj', 'sgnjn', 'sgnjx', 'min', 'max',
             'to_w', 'to_wu', 'from_w', 'from_wu', 'eq', 'lt', 'le', 'class',
             'madd', 'msub', 'nmsub', 'nmadd'];                 // in the order of fp_op

const NAN = 0x7FC00000, INF = 0x7F800000;
const NV = 16, DZ = 8, OF = 4, UF = 2, NX = 1;
const RNE = 0, RTZ = 1, RDN = 2, RUP = 3, RMM = 4;

const bits = n => n.toString(2).length;                         // length of a BigInt > 0

// Float to its parts. A finite number is exactly  sign * m * 2^e.
function parts(u) {
  const s = u >>> 31, f = (u >>> 23) & 255, m = u & 0x7FFFFF;
  return {
    s, nan: f === 255 && m !== 0, snan: f === 255 && m !== 0 && !(m & 0x400000),
    inf: f === 255 && m === 0, zero: f === 0 && m === 0,
    m: BigInt(f ? m | 0x800000 : m), e: f ? f - 150 : -149 };
}

// Rounds m * 2^e to a multiple of 2^q. "more" = the exact value is a bit larger.
function toMultiple(s, m, e, more, q, rm) {
  if (q <= e) return { k: m << BigInt(e - q), exact: !more };   // callers keep enough bits
  const d = BigInt(q - e), k = m >> d, rest = m - (k << d), half = 1n << (d - 1n);
  const exact = rest === 0n && !more;
  const above = rest > half || (rest === half && more), tie = rest === half && !more;
  const up = rm === RNE ? above || (tie && (k & 1n)) : rm === RMM ? above || tie :
             rm === RDN ? s && !exact : rm === RUP ? !s && !exact : false;
  return { k: up ? k + 1n : k, exact };
}

// Exact value (m > 0) to float and flags
function round(s, m, e, more, rm) {
  while (bits(m) < 40) { if (more) throw 'not enough bits'; m <<= 8n; e -= 8; }
  const top = bits(m) - 1 + e;                                  // 2^top <= value < 2^(top+1)
  const free = toMultiple(s, m, e, more, top - 23, rm);         // as if exponents had no limit
  const tiny = bits(free.k) - 1 + top - 23 < -126;
  const q = Math.max(top - 23, -149);
  const r = toMultiple(s, m, e, more, q, rm);
  let k = r.k, x = q;
  if (bits(k) > 24 && k) { k >>= 1n; x++; }
  let fl = r.exact ? 0 : NX;
  if (k && bits(k) - 1 + x > 127) {
    const inf = rm === RNE || rm === RMM || (rm === RUP && !s) || (rm === RDN && s);
    return { v: ((s << 31) | (inf ? INF : INF - 1)) >>> 0, fl: OF | NX };
  }
  if (tiny && !r.exact) fl |= UF;
  const n = Number(k);
  return { v: ((s << 31) | (n < 0x800000 ? n : ((x + 150) << 23) | (n & 0x7FFFFF))) >>> 0, fl };
}

// a * b + c
function fused(a, b, c, rm) {
  const x = parts(a), y = parts(b), z = parts(c), s = x.s ^ y.s;
  let fl = x.snan || y.snan || z.snan ? NV : 0;
  if ((x.inf && y.zero) || (x.zero && y.inf)) return { v: NAN, fl: NV };
  if (x.nan || y.nan || z.nan) return { v: NAN, fl };
  if (x.inf || y.inf) return z.inf && z.s !== s ? { v: NAN, fl: NV } : { v: ((s << 31) | INF) >>> 0, fl };
  if (z.inf) return { v: c, fl };
  const e = Math.min(x.e + y.e, z.e);
  const p = (x.m * y.m) << BigInt(x.e + y.e - e), q = z.m << BigInt(z.e - e);
  const sum = (s ? -p : p) + (z.s ? -q : q);
  if (sum === 0n) {
    const sign = s === z.s ? s : rm === RDN ? 1 : 0;
    return { v: (sign << 31) >>> 0, fl };
  }
  const r = round(sum < 0n ? 1 : 0, sum < 0n ? -sum : sum, e, false, rm);
  return { v: r.v, fl: r.fl | fl };
}

function root(n) {                                              // whole part of the square root
  if (n < 2n) return n;
  let x = 1n << BigInt((bits(n) + 1) >> 1);
  for (;;) { const y = (x + n / x) >> 1n; if (y >= x) return x; x = y; }
}

function toInt(u, rm, unsigned) {
  const x = parts(u), lo = unsigned ? 0n : -(1n << 31n), hi = unsigned ? (1n << 32n) - 1n : (1n << 31n) - 1n;
  const out = (n, fl) => ({ v: Number(BigInt.asUintN(32, n)), fl });
  if (x.nan) return out(hi, NV);
  if (x.inf) return out(x.s ? lo : hi, NV);
  if (x.zero) return out(0n, 0);
  const r = x.e >= 0 ? { k: x.m << BigInt(x.e), exact: true } : toMultiple(x.s, x.m, x.e, false, 0, rm);
  const n = x.s ? -r.k : r.k;
  return n < lo ? out(lo, NV) : n > hi ? out(hi, NV) : out(n, r.exact ? 0 : NX);
}

const flip = u => (u ^ 0x80000000) >>> 0;
const order = u => (u >>> 31 ? -(u & 0x7FFFFFFF) - 1 : u & 0x7FFFFFFF);     // -0 just below +0

function fpu(op, rm, a, b, c) {
  const x = parts(a), y = parts(b), s = x.s ^ y.s, nv = x.snan || y.snan ? NV : 0;
  switch (OPS[op]) {
    case 'add':   return fused(a, 0x3F800000, b, rm);
    case 'sub':   return fused(a, 0x3F800000, flip(b), rm);
    case 'mul':   return fused(a, b, (s << 31) >>> 0, rm);
    case 'madd':  return fused(a, b, c, rm);
    case 'msub':  return fused(a, b, flip(c), rm);
    case 'nmsub': return fused(flip(a), b, c, rm);
    case 'nmadd': return fused(flip(a), b, flip(c), rm);
    case 'div': {
      if (x.nan || y.nan) return { v: NAN, fl: nv };
      if ((x.zero && y.zero) || (x.inf && y.inf)) return { v: NAN, fl: NV };
      if (x.inf) return { v: ((s << 31) | INF) >>> 0, fl: 0 };
      if (y.zero) return { v: ((s << 31) | INF) >>> 0, fl: DZ };
      if (x.zero || y.inf) return { v: (s << 31) >>> 0, fl: 0 };
      const n = x.m << 90n;
      return round(s, n / y.m, x.e - 90 - y.e, n % y.m !== 0n, rm);
    }
    case 'sqrt': {
      if (x.nan) return { v: NAN, fl: x.snan ? NV : 0 };
      if (x.zero) return { v: a, fl: 0 };
      if (x.s) return { v: NAN, fl: NV };
      if (x.inf) return { v: a, fl: 0 };
      const odd = x.e & 1, n = x.m << BigInt(100 + odd), r = root(n);
      return round(0, r, (x.e - odd - 100) / 2, r * r !== n, rm);
    }
    case 'sgnj':  return { v: ((a & 0x7FFFFFFF) | (b & 0x80000000)) >>> 0, fl: 0 };
    case 'sgnjn': return { v: ((a & 0x7FFFFFFF) | (~b & 0x80000000)) >>> 0, fl: 0 };
    case 'sgnjx': return { v: (a ^ (b & 0x80000000)) >>> 0, fl: 0 };
    case 'min': case 'max':
      if (x.nan && y.nan) return { v: NAN, fl: nv };
      if (x.nan || y.nan) return { v: x.nan ? b : a, fl: nv };
      return { v: (order(a) <= order(b)) === (OPS[op] === 'min') ? a : b, fl: nv };
    case 'eq': return { v: !x.nan && !y.nan && (a === b || (x.zero && y.zero)) ? 1 : 0, fl: nv };
    case 'lt': case 'le': {
      if (x.nan || y.nan) return { v: 0, fl: NV };
      const same = a === b || (x.zero && y.zero);
      return { v: same ? (OPS[op] === 'le' ? 1 : 0) : order(a) < order(b) ? 1 : 0, fl: 0 };
    }
    case 'class': {
      const k = x.nan ? (x.snan ? 8 : 9) : x.inf ? (x.s ? 0 : 7) : x.zero ? (x.s ? 3 : 4) :
                x.m < 0x800000n ? (x.s ? 2 : 5) : x.s ? 1 : 6;
      return { v: 1 << k, fl: 0 };
    }
    case 'to_w':  return toInt(a, rm, false);
    case 'to_wu': return toInt(a, rm, true);
    case 'from_w': case 'from_wu': {
      const n = OPS[op] === 'from_w' ? a | 0 : a >>> 0;
      return n === 0 ? { v: 0, fl: 0 } : round(n < 0 ? 1 : 0, BigInt(Math.abs(n)), 0, false, rm);
    }
  }
}

// -----------------------------------------------------------------------------
// Operands: special values, neighbours of powers of two, and random numbers
// whose exponents are close together, because that is where the hard cases are.
// Some products are almost exactly the smallest normal number: rounding decides there
// if it is an underflow.
// -----------------------------------------------------------------------------

let seed = 1;
const rnd = () => { seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5; return seed >>> 0; };
const pick = list => list[rnd() % list.length];

const SPECIAL = [0, 1, 2, 0x007FFFFF, 0x007FFFFE, 0x00800000, 0x00800001, 0x00400000, 0x3F800000, 0x3F800001,
  0x3F7FFFFF, 0x40000000, 0x40400000, 0x3F000000, 0x7F7FFFFF, 0x7F7FFFFE, 0x7F000000, 0x7F800000, 0x7FC00000,
  0x7F800001, 0x7FFFFFFF, 0x4B000000, 0x4B7FFFFF, 0x4B800000, 0x4EFFFFFF, 0x4F000000, 0x4F000001, 0x4F7FFFFF,
  0x4F800000, 0x33800000, 0x33000000, 0x00000010, 0x0B800000, 0x7E800000, 0x34000000];

function operand(near) {
  const s = (rnd() & 1) * 0x80000000;
  switch (rnd() % 8) {
    case 0: return (s + pick(SPECIAL)) >>> 0;
    case 1: return rnd();
    case 2: return (s + (((rnd() % 255) << 23) | pick([0, 1, 2, 0x7FFFFF, 0x7FFFFE, 0x400000, 0x3FFFFF]))) >>> 0;
    case 3: return (s + (rnd() & 0x7FFFFF)) >>> 0;                              // subnormal
    default: {
      const e = Math.max(0, Math.min(254, near + (rnd() % 57) - 28));
      return (s + ((e << 23) | (rnd() & (rnd() & 1 ? 0x7FFFFF : 0x7FF000)))) >>> 0;
    }
  }
}

// Two factors with a product very close to 2^-126
function nearSmallestNormal() {
  const m = 1 + (rnd() & 0x7FFFFF) / 0x800000, view = new DataView(new ArrayBuffer(4));
  view.setFloat32(0, 2 / m);                                    // in (1, 2], so m * it is almost 2
  const b = view.getUint32(0) + (rnd() % 3) - 1;
  return [(64 << 23) | Math.round((m - 1) * 0x800000), (b - (64 << 23)) >>> 0];   // m * 2^-63, b * 2^-64
}

function vector(op) {
  const near = pick([127, 127, 127, 1 + (rnd() % 254), 24, 230]);
  let a = operand(near), b = operand(near), c = operand(near);
  if (op >= 18 && rnd() % 2) {                                  // c close to a * b, or its opposite
    const p = fused(a, b, 0, RNE).v;
    c = ((p ^ (rnd() & 1 ? 0x80000000 : 0)) + (rnd() % 5) - 2) >>> 0;
  }
  if ((op === 2 || op >= 18) && rnd() % 12 === 0) {
    [a, b] = nearSmallestNormal();
    c = pick([0, 0x80000000, 1, 0x80000001]);
  }
  if (OPS[op].startsWith('from')) a = pick([rnd(), rnd() >>> (rnd() % 32), -(rnd() >>> (rnd() % 32)) >>> 0, 0x80000000, 0x7FFFFFFF, 0xFFFFFFFF, 0x01000001, 0x01000003]);
  if (OPS[op].startsWith('to') && rnd() % 2) a = (((rnd() & 1) << 31) | ((120 + (rnd() % 42)) << 23) | (rnd() & 0x7FFFFF)) >>> 0;
  return [a, b, c];
}

if (require.main === module) {
  const fs = require('fs'), path = require('path');
  const [, , file, count = '100000', first = '1'] = process.argv, hex = (n, w) => (n >>> 0).toString(16).padStart(w, '0');
  const lines = [];
  seed = (+first * 2654435761) >>> 0 || 1;
  for (let i = 0; i < +count; i++) {
    const op = i % OPS.length, rm = rnd() % 5, [a, b, c] = vector(op), r = fpu(op, rm, a, b, c);
    lines.push(`${hex(op, 2)} ${rm} ${hex(a, 8)} ${hex(b, 8)} ${hex(c, 8)} ${hex(r.v, 8)} ${hex(r.fl, 2)}`);
  }
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, lines.join('\n') + '\n');
  console.log(`fpu_ref.js: ${lines.length} tests of ${OPS.length} instructions`);
}

module.exports = { fpu, OPS, vector };
