// `Math.cos`, `Math.sin`, `Math.acos` and `Math.atan2` as the JavaScript engine of the tests
// computes them, to the last bit. No upstream file: see "How the port is written" in README.md.
//
// Odin's `core:math` gives other bits than the engine for about one argument in twenty. Most
// often the number that is written rounds the difference away, but not always: the layout of a
// venn diagram with four sets or more relaxes the circles for up to 300 rounds from a ring placed
// with `Math.cos` and `Math.sin`, so a difference of one bit in one of them can move a circle by a
// pixel. So the port calls these wherever the upstream calls `Math.cos`, `Math.sin`, `Math.acos`
// or `Math.atan2` (the shapes and the arcs of the edges here, and the types).
//
// The engine (V8, in Node) computes them with its copy of fdlibm (src/base/ieee754.cc), compiled
// with floating-point contraction: a product that a sum or a difference of the same C expression
// reads is a fused multiply-add. The port writes those as `fma`, in the places where the C
// compiler makes them, so that the bits are the same. js_math_test.odin compares the bits with
// Node's for the arguments of testdata/make_math.mjs.
//
// fdlibm: Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved. Developed at
// SunSoft, a Sun Microsystems, Inc. business. Permission to use, copy, modify, and distribute
// this software is freely granted, provided that this notice is preserved.
//
// The engine's changes to it: Copyright 2016 the V8 project authors. All rights reserved.
// Redistribution and use in source and binary forms, with or without modification, are
// permitted provided that the following conditions are met:
//   * Redistributions of source code must retain the above copyright notice, this list of
//     conditions and the following disclaimer.
//   * Redistributions in binary form must reproduce the above copyright notice, this list of
//     conditions and the following disclaimer in the documentation and/or other materials
//     provided with the distribution.
//   * Neither the name of Google Inc. nor the names of its contributors may be used to endorse
//     or promote products derived from this software without specific prior written permission.
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR
// IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY
// AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR
// CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
// CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
// SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
// THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR
// OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
// POSSIBILITY OF SUCH DAMAGE.
package diagram_shared

import "base:intrinsics"
import "core:fmt"
import "core:math"
import "core:strconv"

@(private = "file")
fma :: #force_inline proc "contextless" (a, b, c: f64) -> f64 {
	return intrinsics.fused_mul_add(a, b, c)
}

@(private = "file")
high :: #force_inline proc "contextless" (x: f64) -> i32 {
	return i32(transmute(u64)x >> 32)
}

@(private = "file")
low :: #force_inline proc "contextless" (x: f64) -> u32 {
	return u32(transmute(u64)x)
}

// fdlibm's acos.
js_acos :: proc "contextless" (x: f64) -> f64 {
	PI :: 0h400921FB54442D18
	PIO2_HI :: 0h3FF921FB54442D18
	PIO2_LO :: 0h3C91A62633145C07
	PS0 :: 0h3FC5555555555555
	PS1 :: 0hBFD4D61203EB6F7D
	PS2 :: 0h3FC9C1550E884455
	PS3 :: 0hBFA48228B5688F3B
	PS4 :: 0h3F49EFE07501B288
	PS5 :: 0h3F023DE10DFDF709
	QS1 :: 0hC0033A271C8A2D4B
	QS2 :: 0h40002AE59C598AC8
	QS3 :: 0hBFE6066C1B8D0159
	QS4 :: 0h3FB3B8C5B12E9282
	p :: #force_inline proc "contextless" (z: f64) -> f64 {
		return z * fma(z, fma(z, fma(z, fma(z, fma(z, PS5, PS4), PS3), PS2), PS1), PS0)
	}
	q :: #force_inline proc "contextless" (z: f64) -> f64 {
		return fma(z, fma(z, fma(z, fma(z, QS4, QS3), QS2), QS1), 1)
	}
	hx := high(x)
	ix := hx & 0x7fffffff
	if ix >= 0x3ff00000 {
		// |x| >= 1
		if (u32(ix - 0x3ff00000) | low(x)) == 0 {
			// acos(1) = 0, acos(-1) = pi
			return hx > 0 ? 0 : fma(2, PIO2_LO, PI)
		}
		// acos(|x|>1) is NaN
		return math.nan_f64()
	}
	if ix < 0x3fe00000 {
		// |x| < 0.5
		if ix <= 0x3c600000 {
			return PIO2_HI + PIO2_LO
		}
		z := x * x
		r := p(z) / q(z)
		return PIO2_HI - (x - fma(-x, r, PIO2_LO))
	} else if hx < 0 {
		// x < -0.5
		z := (1 + x) * 0.5
		s := math.sqrt(z)
		r := p(z) / q(z)
		w := fma(r, s, -PIO2_LO)
		return fma(-2, s + w, PI)
	}
	// x > 0.5
	z := (1 - x) * 0.5
	s := math.sqrt(z)
	df := transmute(f64)(transmute(u64)s & 0xffffffff_00000000)
	c := fma(-df, df, z) / (s + df)
	r := p(z) / q(z)
	w := fma(r, s, c)
	return 2.0 * (df + w)
}

// fdlibm's atan.
@(private = "file")
js_atan :: proc "contextless" (x_in: f64) -> f64 {
	ATANHI := [4]f64{0h3FDDAC670561BB4F, 0h3FE921FB54442D18, 0h3FEF730BD281F69B, 0h3FF921FB54442D18}
	ATANLO := [4]f64{0h3C7A2B7F222F65E2, 0h3C81A62633145C07, 0h3C7007887AF0CBBD, 0h3C91A62633145C07}
	AT := [11]f64 {
		0h3FD555555555550D,
		0hBFC999999998EBC4,
		0h3FC24924920083FF,
		0hBFBC71C6FE231671,
		0h3FB745CDC54C206E,
		0hBFB3B0F2AF749A6D,
		0h3FB10D66A0D03D51,
		0hBFADDE2D52DEFD9A,
		0h3FA97B4B24760DEB,
		0hBFA2B4442C6A6C2F,
		0h3F90AD3AE322DA11,
	}
	x := x_in
	hx := high(x)
	ix := hx & 0x7fffffff
	id: int
	if ix >= 0x44100000 {
		// |x| >= 2^66
		if ix > 0x7ff00000 || (ix == 0x7ff00000 && low(x) != 0) {
			return x + x
		}
		return hx > 0 ? ATANHI[3] + ATANLO[3] : -ATANHI[3] - ATANLO[3]
	}
	if ix < 0x3fdc0000 {
		// |x| < 0.4375
		if ix < 0x3e400000 {
			// |x| < 2^-27
			return x
		}
		id = -1
	} else {
		x = abs(x)
		if ix < 0x3ff30000 {
			if ix < 0x3fe60000 {
				id = 0
				x = fma(2.0, x, -1) / (2.0 + x)
			} else {
				id = 1
				x = (x - 1) / (x + 1)
			}
		} else {
			if ix < 0x40038000 {
				id = 2
				x = (x - 1.5) / fma(1.5, x, 1)
			} else {
				id = 3
				x = -1.0 / x
			}
		}
	}
	z := x * x
	w := z * z
	s1 := z * fma(w, fma(w, fma(w, fma(w, fma(w, AT[10], AT[8]), AT[6]), AT[4]), AT[2]), AT[0])
	s2 := w * fma(w, fma(w, fma(w, fma(w, AT[9], AT[7]), AT[5]), AT[3]), AT[1])
	if id < 0 {
		return fma(-x, s1 + s2, x)
	}
	z = ATANHI[id] - (fma(x, s1 + s2, -ATANLO[id]) - x)
	return hx < 0 ? -z : z
}

// fdlibm's atan2.
js_atan2 :: proc "contextless" (y, x: f64) -> f64 {
	TINY :: 1.0e-300
	PI_O_4 :: 0h3FE921FB54442D18
	PI_O_2 :: 0h3FF921FB54442D18
	PI :: 0h400921FB54442D18
	PI_LO :: 0h3CA1A62633145C07
	if x != x || y != y {
		return x + y
	}
	hx := high(x)
	lx := low(x)
	ix := hx & 0x7fffffff
	hy := high(y)
	ly := low(y)
	iy := hy & 0x7fffffff
	if (u32(hx - 0x3ff00000) | lx) == 0 {
		// x = 1.0
		return js_atan(y)
	}
	// 2*sign(x)+sign(y)
	m := ((hy >> 31) & 1) | ((hx >> 30) & 2)
	// when y = 0
	if (u32(iy) | ly) == 0 {
		switch m {
		case 0, 1:
			return y
		case 2:
			return PI + TINY
		case:
			return -PI - TINY
		}
	}
	// when x = 0
	if (u32(ix) | lx) == 0 {
		return hy < 0 ? -PI_O_2 - TINY : PI_O_2 + TINY
	}
	// when x is INF
	if ix == 0x7ff00000 {
		if iy == 0x7ff00000 {
			switch m {
			case 0:
				return PI_O_4 + TINY
			case 1:
				return -PI_O_4 - TINY
			case 2:
				return fma(3.0, PI_O_4, TINY)
			case:
				return fma(-3.0, PI_O_4, -TINY)
			}
		} else {
			switch m {
			case 0:
				return 0
			case 1:
				return -0.0
			case 2:
				return PI + TINY
			case:
				return -PI - TINY
			}
		}
	}
	// when y is INF
	if iy == 0x7ff00000 {
		return hy < 0 ? -PI_O_2 - TINY : PI_O_2 + TINY
	}
	// compute y/x
	k := (iy - ix) >> 20
	z: f64
	if k > 60 {
		// |y/x| > 2**60
		z = fma(0.5, PI_LO, PI_O_2)
		m &= 1
	} else if hx < 0 && k < -60 {
		// 0 > |y|/x > -2**-60
		z = 0.0
	} else {
		// safe to do y/x
		z = js_atan(abs(y / x))
	}
	switch m {
	case 0:
		return z
	case 1:
		return -z
	case 2:
		return PI - (z - PI_LO)
	}
	return (z - PI_LO) - PI
}

// fdlibm's __kernel_sin: sin(x + y) for |x| ~<= pi/4, where y is the tail of x (`iy` 0: none).
@(private = "file")
kernel_sin :: proc "contextless" (x, y: f64, iy: int) -> f64 {
	S1 :: -1.66666666666666324348e-01
	S2 :: 8.33333333332248946124e-03
	S3 :: -1.98412698298579493134e-04
	S4 :: 2.75573137070700676789e-06
	S5 :: -2.50507602534068634195e-08
	S6 :: 1.58969099521155010221e-10
	ix := high(x) & 0x7fffffff
	if ix < 0x3e400000 && int(x) == 0 {
		// |x| < 2**-27
		return x
	}
	z := x * x
	v := z * x
	r := fma(z, fma(z, fma(z, fma(z, S6, S5), S4), S3), S2)
	if iy == 0 {
		return fma(v, fma(z, r, S1), x)
	}
	return x - fma(-v, S1, fma(z, fma(0.5, y, -(v * r)), -y))
}

// fdlibm's __kernel_cos: cos(x + y) for |x| ~<= pi/4.
@(private = "file")
kernel_cos :: proc "contextless" (x, y: f64) -> f64 {
	C1 :: 4.16666666666666019037e-02
	C2 :: -1.38888888888741095749e-03
	C3 :: 2.48015872894767294178e-05
	C4 :: -2.75573143513906633035e-07
	C5 :: 2.08757232129817482790e-09
	C6 :: -1.13596475577881948265e-11
	ix := high(x) & 0x7fffffff
	if ix < 0x3e400000 && int(x) == 0 {
		// if x < 2**27
		return 1
	}
	z := x * x
	r := z * fma(z, fma(z, fma(z, fma(z, fma(z, C6, C5), C4), C3), C2), C1)
	if ix < 0x3fd33333 {
		// if |x| < 0.3
		return 1.0 - fma(0.5, z, -fma(z, r, -(x * y)))
	}
	qx: f64
	if ix > 0x3fe90000 {
		// x > 0.78125
		qx = 0.28125
	} else {
		// x/4
		qx = transmute(f64)(u64(u32(ix - 0x00200000)) << 32)
	}
	iz := fma(0.5, z, -qx)
	a := 1.0 - qx
	return a - (iz - fma(z, r, -(x * y)))
}

@(private = "file")
NPIO2_HW := [32]i32 {
	0x3FF921FB, 0x400921FB, 0x4012D97C, 0x401921FB, 0x401F6A7A, 0x4022D97C,
	0x4025FDBB, 0x402921FB, 0x402C463A, 0x402F6A7A, 0x4031475C, 0x4032D97C,
	0x40346B9C, 0x4035FDBB, 0x40378FDB, 0x403921FB, 0x403AB41B, 0x403C463A,
	0x403DD85A, 0x403F6A7A, 0x40407E4C, 0x4041475C, 0x4042106C, 0x4042D97C,
	0x4043A28C, 0x40446B9C, 0x404534AC, 0x4045FDBB, 0x4046C6CB, 0x40478FDB,
	0x404858EB, 0x404921FB,
}

// fdlibm's __ieee754_rem_pio2: x - n*pi/2 as y0 + y1, and n, for |x| ~<= 2^19*(pi/2). Over that,
// fdlibm reduces with __kernel_rem_pio2, which the port does not have: `ok` is false. No argument
// of a venn diagram comes near (the largest is twice the number of its sets).
@(private = "file")
rem_pio2 :: proc "contextless" (x: f64) -> (n: i32, y0: f64, y1: f64, ok: bool) {
	INVPIO2 :: 6.36619772367581382433e-01
	PIO2_1 :: 1.57079632673412561417e+00
	PIO2_1T :: 6.07710050650619224932e-11
	PIO2_2 :: 6.07710050630396597660e-11
	PIO2_2T :: 2.02226624879595063154e-21
	PIO2_3 :: 2.02226624871116645580e-21
	PIO2_3T :: 8.47842766036889956997e-32
	hx := high(x)
	ix := hx & 0x7fffffff
	if ix <= 0x3fe921fb {
		// |x| ~<= pi/4, no need for reduction
		return 0, x, 0, true
	}
	if ix < 0x4002d97c {
		// |x| < 3pi/4, special case with n=+-1
		if hx > 0 {
			z := x - PIO2_1
			if ix != 0x3ff921fb {
				// 33+53 bit pi is good enough
				y0 = z - PIO2_1T
				y1 = (z - y0) - PIO2_1T
			} else {
				// near pi/2, use 33+33+53 bit pi
				z -= PIO2_2
				y0 = z - PIO2_2T
				y1 = (z - y0) - PIO2_2T
			}
			return 1, y0, y1, true
		}
		z := x + PIO2_1
		if ix != 0x3ff921fb {
			y0 = z + PIO2_1T
			y1 = (z - y0) + PIO2_1T
		} else {
			z += PIO2_2
			y0 = z + PIO2_2T
			y1 = (z - y0) + PIO2_2T
		}
		return -1, y0, y1, true
	}
	if ix > 0x413921fb {
		return 0, 0, 0, false
	}
	// |x| ~<= 2^19*(pi/2), medium size
	t := abs(x)
	n = i32(fma(t, INVPIO2, 0.5))
	fn := f64(n)
	r := fma(-fn, PIO2_1, t)
	// 1st round good to 85 bit
	w := fn * PIO2_1T
	if n < 32 && ix != NPIO2_HW[n - 1] {
		// quick check no cancellation
		y0 = r - w
	} else {
		j := ix >> 20
		y0 = r - w
		i := j - ((high(y0) >> 20) & 0x7ff)
		if i > 16 {
			// 2nd iteration needed, good to 118
			t = r
			w = fn * PIO2_2
			r = t - w
			w = fma(fn, PIO2_2T, -((t - r) - w))
			y0 = r - w
			i = j - ((high(y0) >> 20) & 0x7ff)
			if i > 49 {
				// 3rd iteration need, 151 bits acc
				t = r
				w = fn * PIO2_3
				r = t - w
				w = fma(fn, PIO2_3T, -((t - r) - w))
				y0 = r - w
			}
		}
	}
	y1 = (r - y0) - w
	if hx < 0 {
		return -n, -y0, -y1, true
	}
	return n, y0, y1, true
}

// `Math.sin`.
js_sin :: proc "contextless" (x: f64) -> f64 {
	ix := high(x) & 0x7fffffff
	if ix <= 0x3fe921fb {
		return kernel_sin(x, 0, 0)
	}
	if ix >= 0x7ff00000 {
		// sin(Inf or NaN) is NaN
		return x - x
	}
	n, y0, y1, ok := rem_pio2(x)
	if !ok {
		return math.sin(x)
	}
	switch n & 3 {
	case 0:
		return kernel_sin(y0, y1, 1)
	case 1:
		return kernel_cos(y0, y1)
	case 2:
		return -kernel_sin(y0, y1, 1)
	}
	return -kernel_cos(y0, y1)
}

// `Math.cos`.
js_cos :: proc "contextless" (x: f64) -> f64 {
	ix := high(x) & 0x7fffffff
	if ix <= 0x3fe921fb {
		return kernel_cos(x, 0)
	}
	if ix >= 0x7ff00000 {
		// cos(Inf or NaN) is NaN
		return x - x
	}
	n, y0, y1, ok := rem_pio2(x)
	if !ok {
		return math.cos(x)
	}
	switch n & 3 {
	case 0:
		return kernel_cos(y0, y1)
	case 1:
		return -kernel_sin(y0, y1, 1)
	case 2:
		return -kernel_cos(y0, y1)
	}
	return kernel_sin(y0, y1, 1)
}

// fdlibm's asin.
js_asin :: proc "contextless" (x: f64) -> f64 {
	PIO2_HI :: 0h3FF921FB54442D18
	PIO2_LO :: 0h3C91A62633145C07
	PIO4_HI :: 0h3FE921FB54442D18
	PS0 :: 0h3FC5555555555555
	PS1 :: 0hBFD4D61203EB6F7D
	PS2 :: 0h3FC9C1550E884455
	PS3 :: 0hBFA48228B5688F3B
	PS4 :: 0h3F49EFE07501B288
	PS5 :: 0h3F023DE10DFDF709
	QS1 :: 0hC0033A271C8A2D4B
	QS2 :: 0h40002AE59C598AC8
	QS3 :: 0hBFE6066C1B8D0159
	QS4 :: 0h3FB3B8C5B12E9282
	p :: #force_inline proc "contextless" (z: f64) -> f64 {
		return z * fma(z, fma(z, fma(z, fma(z, fma(z, PS5, PS4), PS3), PS2), PS1), PS0)
	}
	q :: #force_inline proc "contextless" (z: f64) -> f64 {
		return fma(z, fma(z, fma(z, fma(z, QS4, QS3), QS2), QS1), 1)
	}
	hx := high(x)
	ix := hx & 0x7fffffff
	if ix >= 0x3ff00000 {
		// |x| >= 1
		if (u32(ix - 0x3ff00000) | low(x)) == 0 {
			// asin(1) = +-pi/2
			return fma(x, PIO2_HI, x * PIO2_LO)
		}
		// asin(|x|>1) is NaN
		return math.nan_f64()
	}
	if ix < 0x3fe00000 {
		// |x| < 0.5
		if ix < 0x3e400000 {
			// |x| < 2**-27
			return x
		}
		t := x * x
		w := p(t) / q(t)
		return fma(x, w, x)
	}
	// 1 > |x| >= 0.5
	w := 1 - abs(x)
	t := w * 0.5
	pt := p(t)
	qt := q(t)
	s := math.sqrt(t)
	if ix >= 0x3fef3333 {
		// |x| > 0.975
		w = pt / qt
		t = PIO2_HI - fma(2, fma(s, w, s), -PIO2_LO)
	} else {
		w = transmute(f64)(transmute(u64)s & 0xffffffff_00000000)
		c := fma(-w, w, t) / (s + w)
		r := pt / qt
		pp := fma(2 * s, r, -fma(-2, c, PIO2_LO))
		qq := fma(-2, w, PIO4_HI)
		t = PIO4_HI - (pp - qq)
	}
	return hx > 0 ? t : -t
}

@(private = "file")
LG1 :: 0h3FE5555555555593
@(private = "file")
LG2 :: 0h3FD999999997FA04
@(private = "file")
LG3 :: 0h3FD2492494229359
@(private = "file")
LG4 :: 0h3FCC71C51D8E78AF
@(private = "file")
LG5 :: 0h3FC7466496CB03DE
@(private = "file")
LG6 :: 0h3FC39A09D078C69F
@(private = "file")
LG7 :: 0h3FC2F112DF3E5244
@(private = "file")
TWO54 :: 0h4350000000000000

@(private = "file")
with_high :: #force_inline proc "contextless" (x: f64, hi: i32) -> f64 {
	return transmute(f64)(u64(u32(hi)) << 32 | u64(low(x)))
}

// fdlibm's log.
js_log :: proc "contextless" (x: f64) -> f64 {
	LN2_HI :: 0h3FE62E42FEE00000
	LN2_LO :: 0h3DEA39EF35793C76
	x := x
	hx := high(x)
	lx := low(x)
	k: i32 = 0
	if hx < 0x00100000 {
		// x < 2**-1022
		if (u32(hx & 0x7fffffff) | lx) == 0 {
			return math.inf_f64(-1)
		}
		if hx < 0 {
			return math.nan_f64()
		}
		k -= 54
		x *= TWO54
		hx = high(x)
	}
	if hx >= 0x7ff00000 {
		return x + x
	}
	k += (hx >> 20) - 1023
	hx &= 0x000fffff
	i := (hx + 0x95f64) & 0x100000
	x = with_high(x, hx | (i ~ 0x3ff00000))
	k += i >> 20
	f := x - 1.0
	if (0x000fffff & (2 + hx)) < 3 {
		// |f| < 2**-20
		if f == 0 {
			if k == 0 {
				return 0
			}
			dk := f64(k)
			return fma(dk, LN2_HI, dk * LN2_LO)
		}
		r := f * f * fma(-0.33333333333333333, f, 0.5)
		if k == 0 {
			return f - r
		}
		dk := f64(k)
		return fma(dk, LN2_HI, -(fma(-dk, LN2_LO, r) - f))
	}
	s := f / (2.0 + f)
	dk := f64(k)
	z := s * s
	i = hx - 0x6147a
	w := z * z
	j := 0x6b851 - hx
	t1 := w * fma(w, fma(w, LG6, LG4), LG2)
	t2 := z * fma(w, fma(w, fma(w, LG7, LG5), LG3), LG1)
	i |= j
	r := t2 + t1
	if i > 0 {
		hfsq := 0.5 * f * f
		if k == 0 {
			return f - fma(-s, hfsq + r, hfsq)
		}
		return fma(dk, LN2_HI, -((hfsq - fma(s, hfsq + r, dk * LN2_LO)) - f))
	}
	if k == 0 {
		return fma(-s, f - r, f)
	}
	return fma(dk, LN2_HI, -(fma(s, f - r, -dk * LN2_LO) - f))
}

// fdlibm's log10.
js_log10 :: proc "contextless" (x: f64) -> f64 {
	IVLN10 :: 0h3FDBCB7B1526E50E
	LOG10_2HI :: 0h3FD34413509F6000
	LOG10_2LO :: 0h3D59FEF311F12B36
	x := x
	hx := high(x)
	lx := low(x)
	k: i32 = 0
	if hx < 0x00100000 {
		if (u32(hx & 0x7fffffff) | lx) == 0 {
			return math.inf_f64(-1)
		}
		if hx < 0 {
			return math.nan_f64()
		}
		k -= 54
		x *= TWO54
		hx = high(x)
		lx = low(x)
	}
	if hx >= 0x7ff00000 {
		return x + x
	}
	if hx == 0x3ff00000 && lx == 0 {
		return 0
	}
	k += (hx >> 20) - 1023
	i := i32(u32(k) & 0x80000000 >> 31)
	hx = (hx & 0x000fffff) | ((0x3ff - i) << 20)
	y := f64(k + i)
	x = with_high(x, hx)
	z := fma(y, LOG10_2LO, IVLN10 * js_log(x))
	return fma(y, LOG10_2HI, z)
}

// FreeBSD's log2, as the engine has it.
js_log2 :: proc "contextless" (x: f64) -> f64 {
	IVLN2HI :: 0h3FF7154765200000
	IVLN2LO :: 0h3DE705FC2EEFA200
	x := x
	hx := high(x)
	lx := low(x)
	k: i32 = 0
	if hx < 0x00100000 {
		if (u32(hx & 0x7fffffff) | lx) == 0 {
			return math.inf_f64(-1)
		}
		if hx < 0 {
			return math.nan_f64()
		}
		k -= 54
		x *= TWO54
		hx = high(x)
	}
	if hx >= 0x7ff00000 {
		return x + x
	}
	if hx == 0x3ff00000 && lx == 0 {
		return 0
	}
	k += (hx >> 20) - 1023
	hx &= 0x000fffff
	i := (hx + 0x95f64) & 0x100000
	x = with_high(x, hx | (i ~ 0x3ff00000))
	k += i >> 20
	y := f64(k)
	f := x - 1.0
	hfsq := 0.5 * f * f
	// k_log1p
	s := f / (2.0 + f)
	z := s * s
	w := z * z
	t1 := w * fma(w, fma(w, LG6, LG4), LG2)
	t2 := z * fma(w, fma(w, fma(w, LG7, LG5), LG3), LG1)
	r := s * (hfsq + (t2 + t1))
	hi := f - hfsq
	hi = transmute(f64)(transmute(u64)hi & 0xffffffff_00000000)
	lo := (f - hi) - hfsq + r
	val_hi := hi * IVLN2HI
	val_lo := fma(lo + hi, IVLN2LO, lo * IVLN2HI)
	ww := y + val_hi
	val_lo += (y - ww) + val_hi
	val_hi = ww
	return val_lo + val_hi
}

power_of_ten :: proc(power: f64) -> f64 {
	if math.is_nan(power) || math.is_inf(power) {
		return math.pow(10, power)
	}
	buffer: [16]u8
	value, _ := strconv.parse_f64(fmt.bprintf(buffer[:], "1e%d", int(power)))
	return value
}
