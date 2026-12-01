// Expected values come from the upstream TypeScript (src/text/*.ts, src/util/unicode.ts, src/svg/builder.ts), run with Node on the
// same inputs. Generated; to add a case, run the upstream function on it and copy the result.
package diagram_shared

import "core:math"
import "core:strings"
import "core:testing"
import "core:time"

@(private = "file")
WIDTH_CASES := [?]struct {
	text: string,
	size: f64,
	style: u8,
	expected: string,
} {
	{"", 16, 0, "0"},
	{"", 16, 1, "0"},
	{"", 13, 2, "0"},
	{"", 14, 4, "0"},
	{"", 16, 8, "0"},
	{"", 12, 16, "0"},
	{"", 20, 5, "0"},
	{"", 11.5, 25, "0"},
	{"Hello world", 16, 0, "79.12"},
	{"Hello world", 16, 1, "86.24"},
	{"Hello world", 13, 2, "64.285"},
	{"Hello world", 14, 4, "92.4"},
	{"Hello world", 16, 8, "65.93333333333334"},
	{"Hello world", 12, 16, "49.45"},
	{"Hello world", 20, 5, "132"},
	{"Hello world", 11.5, 25, "51.65416666666667"},
	{"Hello \U0001f600", 16, 0, "56.896"},
	{"Hello \U0001f600", 16, 1, "59.568"},
	{"Hello \U0001f600", 13, 2, "46.228"},
	{"Hello \U0001f600", 14, 4, "67.2"},
	{"Hello \U0001f600", 16, 8, "47.413333333333334"},
	{"Hello \U0001f600", 12, 16, "35.56"},
	{"Hello \U0001f600", 20, 5, "96"},
	{"Hello \U0001f600", 11.5, 25, "35.67875"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 16, 0, "89.28"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 16, 1, "89.28"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 13, 2, "72.54"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 14, 4, "92.4"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 16, 8, "74.4"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 12, 16, "55.8"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 20, 5, "132"},
	{"\u00e9\u4e2d\u6587\ud55c\uad6d\uc5b4", 11.5, 25, "53.475"},
	{"\u0301\u200b\u00ad\ufe0f", 16, 0, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 16, 1, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 13, 2, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 14, 4, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 16, 8, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 12, 16, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 20, 5, "0"},
	{"\u0301\u200b\u00ad\ufe0f", 11.5, 25, "0"},
	{"tab\there", 16, 0, "54.256"},
	{"tab\there", 16, 1, "57.792"},
	{"tab\there", 13, 2, "44.083"},
	{"tab\there", 14, 4, "58.8"},
	{"tab\there", 16, 8, "45.21333333333334"},
	{"tab\there", 12, 16, "33.91"},
	{"tab\there", 20, 5, "84"},
	{"tab\there", 11.5, 25, "34.615"},
	{"\uff57\uff49\uff44\uff45", 16, 0, "64"},
	{"\uff57\uff49\uff44\uff45", 16, 1, "64"},
	{"\uff57\uff49\uff44\uff45", 13, 2, "52"},
	{"\uff57\uff49\uff44\uff45", 14, 4, "67.2"},
	{"\uff57\uff49\uff44\uff45", 16, 8, "53.333333333333336"},
	{"\uff57\uff49\uff44\uff45", 12, 16, "40"},
	{"\uff57\uff49\uff44\uff45", 20, 5, "96"},
	{"\uff57\uff49\uff44\uff45", 11.5, 25, "38.333333333333336"},
	{"~!@#$%^&*()_+{}|:\"<>?", 16, 0, "167.904"},
	{"~!@#$%^&*()_+{}|:\"<>?", 16, 1, "176.608"},
	{"~!@#$%^&*()_+{}|:\"<>?", 13, 2, "136.422"},
	{"~!@#$%^&*()_+{}|:\"<>?", 14, 4, "176.4"},
	{"~!@#$%^&*()_+{}|:\"<>?", 16, 8, "139.92"},
	{"~!@#$%^&*()_+{}|:\"<>?", 12, 16, "104.94"},
	{"~!@#$%^&*()_+{}|:\"<>?", 20, 5, "252"},
	{"~!@#$%^&*()_+{}|:\"<>?", 11.5, 25, "105.78083333333335"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 16, 0, "46.4"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 16, 1, "46.4"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 13, 2, "37.7"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 14, 4, "42"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 16, 8, "38.66666666666667"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 12, 16, "29"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 20, 5, "60"},
	{"\u03a9\u2248\u00e7\u221a\u222b", 11.5, 25, "27.791666666666668"},
	{"\u2e80\ua4cf\ua4d0", 16, 0, "41.28"},
	{"\u2e80\ua4cf\ua4d0", 16, 1, "41.28"},
	{"\u2e80\ua4cf\ua4d0", 13, 2, "33.54"},
	{"\u2e80\ua4cf\ua4d0", 14, 4, "42"},
	{"\u2e80\ua4cf\ua4d0", 16, 8, "34.4"},
	{"\u2e80\ua4cf\ua4d0", 12, 16, "25.8"},
	{"\u2e80\ua4cf\ua4d0", 20, 5, "60"},
	{"\u2e80\ua4cf\ua4d0", 11.5, 25, "24.725"},
}

@(private = "file")
LETTER_EDGES := [?]int{170, 171, 181, 182, 186, 187, 192, 215, 216, 247, 248, 706, 710, 722, 736, 741, 748, 749, 750, 751, 880, 885, 886, 888, 890, 894, 902, 903, 904, 907, 908, 909, 910, 930, 931, 1014, 1015, 1154, 1162, 1320, 1329, 1367, 1369, 1370, 1377, 1416, 1488, 1515, 1520, 1523, 1568, 1611, 1646, 1648, 1649, 1748, 1749, 1750, 1765, 1767, 1774, 1776, 1786, 1789, 1791, 1792, 1808, 1809, 1810, 1840, 1869, 1958, 1969, 1970, 1994, 2027, 2036, 2038, 2042, 2043, 2048, 2070, 2074, 2075, 2084, 2085, 2088, 2089, 2112, 2137, 2208, 2209, 2210, 2221, 2308, 2362, 2365, 2366, 2384, 2385, 2392, 2402, 2417, 2424, 2425, 2432, 2437, 2445, 2447, 2449, 2451, 2473, 2474, 2481, 2482, 2483, 2486, 2490, 2493, 2494, 2510, 2511, 2524, 2526, 2527, 2530, 2544, 2546, 2565, 2571, 2575, 2577, 2579, 2601, 2602, 2609, 2610, 2612, 2613, 2615, 2616, 2618, 2649, 2653, 2654, 2655, 2674, 2677, 2693, 2702, 2703, 2706, 2707, 2729, 2730, 2737, 2738, 2740, 2741, 2746, 2749, 2750, 2768, 2769, 2784, 2786, 2821, 2829, 2831, 2833, 2835, 2857, 2858, 2865, 2866, 2868, 2869, 2874, 2877, 2878, 2908, 2910, 2911, 2914, 2929, 2930, 2947, 2948, 2949, 2955, 2958, 2961, 2962, 2966, 2969, 2971, 2972, 2973, 2974, 2976, 2979, 2981, 2984, 2987, 2990, 3002, 3024, 3025, 3077, 3085, 3086, 3089, 3090, 3113, 3114, 3124, 3125, 3130, 3133, 3134, 3160, 3162, 3168, 3170, 3205, 3213, 3214, 3217, 3218, 3241, 3242, 3252, 3253, 3258, 3261, 3262, 3294, 3295, 3296, 3298, 3313, 3315, 3333, 3341, 3342, 3345, 3346, 3387, 3389, 3390, 3406, 3407, 3424, 3426, 3450, 3456, 3461, 3479, 3482, 3506, 3507, 3516, 3517, 3518, 3520, 3527, 3585, 3633, 3634, 3636, 3648, 3655, 3713, 3715, 3716, 3717, 3719, 3721, 3722, 3723, 3725, 3726, 3732, 3736, 3737, 3744, 3745, 3748, 3749, 3750, 3751, 3752, 3754, 3756, 3757, 3761, 3762, 3764, 3773, 3774, 3776, 3781, 3782, 3783, 3804, 3808, 3840, 3841, 3904, 3912, 3913, 3949, 3976, 3981, 4096, 4139, 4159, 4160, 4176, 4182, 4186, 4190, 4193, 4194, 4197, 4199, 4206, 4209, 4213, 4226, 4238, 4239, 4256, 4294, 4295, 4296, 4301, 4302, 4304, 4347, 4348, 4681, 4682, 4686, 4688, 4695, 4696, 4697, 4698, 4702, 4704, 4745, 4746, 4750, 4752, 4785, 4786, 4790, 4792, 4799, 4800, 4801, 4802, 4806, 4808, 4823, 4824, 4881, 4882, 4886, 4888, 4955, 4992, 5008, 5024, 5109, 5121, 5741, 5743, 5760, 5761, 5787, 5792, 5867, 5888, 5901, 5902, 5906, 5920, 5938, 5952, 5970, 5984, 5997, 5998, 6001, 6016, 6068, 6103, 6104, 6108, 6109, 6176, 6264, 6272, 6313, 6314, 6315, 6320, 6390, 6400, 6429, 6480, 6510, 6512, 6517, 6528, 6572, 6593, 6600, 6656, 6679, 6688, 6741, 6823, 6824, 6917, 6964, 6981, 6988, 7043, 7073, 7086, 7088, 7098, 7142, 7168, 7204, 7245, 7248, 7258, 7294, 7401, 7405, 7406, 7410, 7413, 7415, 7424, 7616, 7680, 7958, 7960, 7966, 7968, 8006, 8008, 8014, 8016, 8024, 8025, 8026, 8027, 8028, 8029, 8030, 8031, 8062, 8064, 8117, 8118, 8125, 8126, 8127, 8130, 8133, 8134, 8141, 8144, 8148, 8150, 8156, 8160, 8173, 8178, 8181, 8182, 8189, 8305, 8306, 8319, 8320, 8336, 8349, 8450, 8451, 8455, 8456, 8458, 8468, 8469, 8470, 8473, 8478, 8484, 8485, 8486, 8487, 8488, 8489, 8490, 8494, 8495, 8506, 8508, 8512, 8517, 8522, 8526, 8527, 8579, 8581, 11264, 11311, 11312, 11359, 11360, 11493, 11499, 11503, 11506, 11508, 11520, 11558, 11559, 11560, 11565, 11566, 11568, 11624, 11631, 11632, 11648, 11671, 11680, 11687, 11688, 11695, 11696, 11703, 11704, 11711, 11712, 11719, 11720, 11727, 11728, 11735, 11736, 11743, 11823, 11824, 12293, 12295, 12337, 12342, 12347, 12349, 12353, 12439, 12445, 12448, 12449, 12539, 12540, 12544, 12549, 12590, 12593, 12687, 12704, 12731, 12784, 12800, 13312, 19894, 19968, 40909, 40960, 42125, 42192, 42238, 42240, 42509, 42512, 42528, 42538, 42540, 42560, 42607, 42623, 42648, 42656, 42726, 42775, 42784, 42786, 42889, 42891, 42895, 42896, 42900, 42912, 42923, 43000, 43010, 43011, 43014, 43015, 43019, 43020, 43043, 43072, 43124, 43138, 43188, 43250, 43256, 43259, 43260, 43274, 43302, 43312, 43335, 43360, 43389, 43396, 43443, 43471, 43472, 43520, 43561, 43584, 43587, 43588, 43596, 43616, 43639, 43642, 43643, 43648, 43696, 43697, 43698, 43701, 43703, 43705, 43710, 43712, 43713, 43714, 43715, 43739, 43742, 43744, 43755, 43762, 43765, 43777, 43783, 43785, 43791, 43793, 43799, 43808, 43815, 43816, 43823, 43968, 44003, 44032, 55204, 55216, 55239, 55243, 55292, 63744, 64110, 64112, 64218, 64256, 64263, 64275, 64280, 64285, 64286, 64287, 64297, 64298, 64311, 64312, 64317, 64318, 64319, 64320, 64322, 64323, 64325, 64326, 64434, 64467, 64830, 64848, 64912, 64914, 64968, 65008, 65020, 65136, 65141, 65142, 65277, 65313, 65339, 65345, 65371, 65382, 65471, 65474, 65480, 65482, 65488, 65490, 65496, 65498, 65501}

@(test)
test_metrics_measurer :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in WIDTH_CASES {
		got := js_number(measure(METRICS_MEASURER, c.text, c.size, transmute(Style)c.style), context.temp_allocator)
		testing.expectf(t, got == c.expected, "%q %v %v: got %s, want %s", c.text, c.size, c.style, got, c.expected)
	}
	m := default_measurer()
	testing.expect(t, m.width == METRICS_MEASURER.width)
	free_all(context.temp_allocator)
}

@(test)
test_unicode_letter :: proc(t: ^testing.T) {
	// The edges where isUnicodeLetter changes, over the BMP.
	inside := false
	edge := 0
	for c in 0 ..< 0x10000 {
		if edge < len(LETTER_EDGES) && LETTER_EDGES[edge] == c {
			inside = !inside
			edge += 1
		}
		if is_unicode_letter(rune(c)) != inside {
			testing.expectf(t, false, "U+%04X: got %v", c, !inside)
			return
		}
	}
	testing.expect(t, !is_unicode_letter(0x10000))
}

@(private = "file")
ENTITY_CASES := [?]struct {
	text: string,
	decoded: string,
	written: string,
} {
	{"a &amp; b &lt;c&gt; &quot;&apos;", "a & b <c> \"'", "a &amp; b &lt;c&gt; &quot;&apos;"},
	{"&#35; &#x41; &#X1F600; &#0; &#1114112; &#55357; &#xD83D;", "# A \U0001f600 &#0; &#1114112; &#55357; &#xD83D;", "&#35; &#x41; &#X1F600; &#0; &#1114112; &#55357; &#xD83D;"},
	{"&nope; &amp &#; &#x; &AMP; &lsqb;&VerticalLine;", "&nope; &amp &#; &#x; & [|", "&nope; &amp &#; &#x; &AMP; &lsqb;&VerticalLine;"},
	{"\ufb02\u00b0\u00b035\u00b6\u00df \ufb02\u00b0quot\u00b6\u00df \ufb02\u00b0\u00b0\u00b6\u00df \ufb02\u00b0x \u00b6\u00df \ufb02\u00b0\u00b6x", "# \" &#; &x ; \ufb02\u00b0\u00b6x", "#35; #quot; \ufb02\u00b0\u00b0\u00b6\u00df \ufb02\u00b0x \u00b6\u00df \ufb02\u00b0\u00b6x"},
	{"\ufb02\u00b0amp\u00b6\u00df;", "&;", "#amp;;"},
	{"&#99999999999999999999;", "&#99999999999999999999;", "&#99999999999999999999;"},
	{"&alpha;&Omega;&hellip;&check;&shy;", "\u03b1\u03a9\u2026\u2713\u00ad", "&alpha;&Omega;&hellip;&check;&shy;"},
	{"no entities", "no entities", "no entities"},
	{"&#0065;&#x00041;", "AA", "&#0065;&#x00041;"},
}

@(private = "file")
NUM_CASES := [?]struct {
	value: f64,
	expected: string,
} {
	{0, "0"},
	{-0.0, "0"},
	{0.004, "0"},
	{0.005, "0.01"},
	{-0.005, "0"},
	{1.005, "1"},
	{2.675, "2.68"},
	{1.5, "1.5"},
	{-1.5, "-1.5"},
	{10.1, "10.1"},
	{0.30000000000000004, "0.3"},
	{123456.789, "123456.79"},
	{-123456.785, "-123456.78"},
	{99999999.995, "100000000"},
	{999999999.99, "999999999.99"},
	{1000000000, "1000000000"},
	{1000000000.5, "1000000000.5"},
	{-1000000000, "-1000000000"},
	{1000000000000, "1000000000000"},
	{-1000000000000, "-1000000000000"},
	{1.23e-7, "0"},
	{math.nan_f64(), "NaN"},
	{math.inf_f64(1), "Infinity"},
	{math.inf_f64(-1), "-Infinity"},
	{0.3, "0.3"},
	{0.07, "0.07"},
	{100, "100"},
	{12.3456, "12.35"},
	{-0.004, "0"},
	{-0.0051, "-0.01"},
}

@(private = "file")
ESC_CASES := [?]struct {
	text: string,
	esc: string,
	esc_text: string,
} {
	{"plain", "plain", "plain"},
	{"a & b < c > \"d\" 'e'", "a &amp; b &lt; c &gt; &quot;d&quot; 'e'", "a &amp; b &lt; c &gt; &quot;d&quot; 'e'"},
	{"ctl\x00\x01\x08\t\n\x0b\x0c\r\x0e\x1f\x7f end", "ctl\t\n\r end", "ctl\t\n\r end"},
	{"\ufffe\uffff\ufffd\u65e5\u672c", "\ufffd\u65e5\u672c", "\ufffd\u65e5\u672c"},
	{"&amp; #35;", "&amp;amp; #35;", "&amp; #35;"},
}

@(private = "file")
STYLE_CASES := [?]struct {
	style: u8,
	span: string,
	text: string,
	given: string,
} {
	{0, "", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{1, " font-weight=\"var(--_w)\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{2, " font-style=\"italic\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{3, " font-weight=\"var(--_w)\" font-style=\"italic\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{4, " font-family=\"var(--_fm)\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{5, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{6, " font-style=\"italic\" font-family=\"var(--_fm)\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{7, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{8, " baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{9, " font-weight=\"var(--_w)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{10, " font-style=\"italic\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{11, " font-weight=\"var(--_w)\" font-style=\"italic\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{12, " font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{13, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{14, " font-style=\"italic\" font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{15, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{16, " baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{17, " font-weight=\"var(--_w)\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{18, " font-style=\"italic\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{19, " font-weight=\"var(--_w)\" font-style=\"italic\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{20, " font-family=\"var(--_fm)\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{21, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{22, " font-style=\"italic\" font-family=\"var(--_fm)\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{23, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{24, " baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{25, " font-weight=\"var(--_w)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{26, " font-style=\"italic\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{27, " font-weight=\"var(--_w)\" font-style=\"italic\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{28, " font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{29, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{30, " font-style=\"italic\" font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{31, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{32, " text-decoration=\"underline\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{33, " font-weight=\"var(--_w)\" text-decoration=\"underline\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{34, " font-style=\"italic\" text-decoration=\"underline\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{35, " font-weight=\"var(--_w)\" font-style=\"italic\" text-decoration=\"underline\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{36, " font-family=\"var(--_fm)\" text-decoration=\"underline\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{37, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" text-decoration=\"underline\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{38, " font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{39, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{40, " text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{41, " font-weight=\"var(--_w)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{42, " font-style=\"italic\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{43, " font-weight=\"var(--_w)\" font-style=\"italic\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{44, " font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{45, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{46, " font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{47, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{48, " text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{49, " font-weight=\"var(--_w)\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{50, " font-style=\"italic\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{51, " font-weight=\"var(--_w)\" font-style=\"italic\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{52, " font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{53, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{54, " font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{55, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"super\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{56, " text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{57, " font-weight=\"var(--_w)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{58, " font-style=\"italic\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{59, " font-weight=\"var(--_w)\" font-style=\"italic\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{60, " font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{61, " font-weight=\"var(--_w)\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{62, " font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
	{63, " font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\" text-decoration=\"underline\" baseline-shift=\"sub\" font-size=\"smaller\"", " fill=\"x\" font-weight=\"var(--_w)\" font-style=\"italic\" font-family=\"var(--_fm)\"", " font-weight=\"1\" font-style=\"2\" font-family=\"3\""},
}

@(test)
test_entities :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in ENTITY_CASES {
		got := decode_entities(c.text)
		testing.expectf(t, got == c.decoded, "%q: got %q, want %q", c.text, got, c.decoded)
		got = written_codes(c.text)
		testing.expectf(t, got == c.written, "%q: written %q, want %q", c.text, got, c.written)
	}
	free_all(context.temp_allocator)
}

@(test)
test_builder :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in NUM_CASES {
		got := num(c.value)
		testing.expectf(t, got == c.expected, "num(%v): got %s, want %s", c.value, got, c.expected)
	}
	for c in ESC_CASES {
		testing.expect_value(t, esc(c.text), c.esc)
		testing.expect_value(t, esc_text(c.text), c.esc_text)
	}
	for c in STYLE_CASES {
		style := transmute(Style)c.style
		testing.expect_value(t, span_style(style), c.span)
		testing.expect_value(t, text_style(` fill="x"`, style), c.text)
		testing.expect_value(t, text_style(` font-weight="1" font-style="2" font-family="3"`, style), c.given)
	}
	free_all(context.temp_allocator)
}

@(private = "file")
LABEL_CASES := [?]struct {
	raw: string,
	markdown: bool,
	size: f64,
	max_width: f64,
	base: u8,
	math: bool,
	attrs: string,
	label: string,
	svg: string,
	bare: string,
	line: string,
	middle: string,
	shared: string,
	heights: string,
} {
	{"Hello", false, 16, 200, 0, false, " class=\"x\"", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]]],\"widths\":[\"36.448\"],\"width\":\"36.448\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text class=\"x\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">Hello</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">Hello</text>", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]]],\"widths\":[\"36.448\"],\"width\":\"36.448\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]]],\"widths\":[\"36.448\"],\"width\":\"36.448\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"Hello world and more text here", false, 16, 60, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]],[[\"world\",0,null,null,\"38.224\"]],[[\"and\",0,null,null,\"26.688\"]],[[\"more\",0,null,null,\"36.448\"]],[[\"text\",0,null,null,\"25.792\"]],[[\"here\",0,null,null,\"32.016\"]]],\"widths\":[\"36.448\",\"38.224\",\"26.688\",\"36.448\",\"25.792\",\"32.016\"],\"width\":\"38.224\",\"height\":\"126\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-26.4\">Hello</tspan><tspan x=\"50\" y=\"-5.4\">world</tspan><tspan x=\"50\" y=\"15.6\">and</tspan><tspan x=\"50\" y=\"36.6\">more</tspan><tspan x=\"50\" y=\"57.6\">text</tspan><tspan x=\"50\" y=\"78.6\">here</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-46.9\">Hello</tspan><tspan x=\"0\" y=\"-25.9\">world</tspan><tspan x=\"0\" y=\"-4.9\">and</tspan><tspan x=\"0\" y=\"16.1\">more</tspan><tspan x=\"0\" y=\"37.1\">text</tspan><tspan x=\"0\" y=\"58.1\">here</tspan></text>", "{\"lines\":[[[\"here\",0,null,null,\"32.016\"]]],\"widths\":[\"32.016\"],\"width\":\"32.016\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "115.5", "0", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]],[[\"world\",0,null,null,\"38.224\"]],[[\"and\",0,null,null,\"26.688\"]],[[\"more\",0,null,null,\"36.448\"]],[[\"text\",0,null,null,\"25.792\"]],[[\"here\",0,null,null,\"32.016\"]]],\"widths\":[\"36.448\",\"38.224\",\"26.688\",\"36.448\",\"25.792\",\"32.016\"],\"width\":\"38.224\",\"height\":\"126\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"Hello <b>world</b> and more text here", false, 16, 60, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]],[[\"world\",1,null,null,\"42.672\"]],[[\"and\",0,null,null,\"26.688\"]],[[\"more\",0,null,null,\"36.448\"]],[[\"text\",0,null,null,\"25.792\"]],[[\"here\",0,null,null,\"32.016\"]]],\"widths\":[\"36.448\",\"42.672\",\"26.688\",\"36.448\",\"25.792\",\"32.016\"],\"width\":\"42.672\",\"height\":\"126\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-26.4\">Hello</tspan><tspan x=\"50\" y=\"-5.4\" font-weight=\"var(--_w)\">world</tspan><tspan x=\"50\" y=\"15.6\">and</tspan><tspan x=\"50\" y=\"36.6\">more</tspan><tspan x=\"50\" y=\"57.6\">text</tspan><tspan x=\"50\" y=\"78.6\">here</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-46.9\">Hello</tspan><tspan x=\"0\" y=\"-25.9\" font-weight=\"var(--_w)\">world</tspan><tspan x=\"0\" y=\"-4.9\">and</tspan><tspan x=\"0\" y=\"16.1\">more</tspan><tspan x=\"0\" y=\"37.1\">text</tspan><tspan x=\"0\" y=\"58.1\">here</tspan></text>", "{\"lines\":[[[\"here\",0,null,null,\"32.016\"]]],\"widths\":[\"32.016\"],\"width\":\"32.016\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "115.5", "0", "{\"lines\":[[[\"Hello\",0,null,null,\"36.448\"]],[[\"world\",1,null,null,\"42.672\"]],[[\"and\",0,null,null,\"26.688\"]],[[\"more\",0,null,null,\"36.448\"]],[[\"text\",0,null,null,\"25.792\"]],[[\"here\",0,null,null,\"32.016\"]]],\"widths\":[\"36.448\",\"42.672\",\"26.688\",\"36.448\",\"25.792\",\"32.016\"],\"width\":\"42.672\",\"height\":\"126\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"  spaced   words  here  ", false, 14, 40, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"spaced\",0,null,null,\"45.136\"]],[[\"words\",0,null,null,\"37.338\"]],[[\"here\",0,null,null,\"28.014\"]]],\"widths\":[\"45.136\",\"37.338\",\"28.014\"],\"width\":\"45.136\",\"height\":\"54\",\"size\":\"14\",\"lineHeight\":\"18\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"7.4\">spaced</tspan><tspan x=\"50\" y=\"25.4\">words</tspan><tspan x=\"50\" y=\"43.4\">here</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-13.1\">spaced</tspan><tspan x=\"0\" y=\"4.9\">words</tspan><tspan x=\"0\" y=\"22.9\">here</tspan></text>", "{\"lines\":[[[\"here\",0,null,null,\"28.014\"]]],\"widths\":[\"28.014\"],\"width\":\"28.014\",\"height\":\"18\",\"size\":\"14\",\"lineHeight\":\"18\",\"heights\":null}", "45", "0", "{\"lines\":[[[\"spaced\",0,null,null,\"45.136\"]],[[\"words\",0,null,null,\"37.338\"]],[[\"here\",0,null,null,\"28.014\"]]],\"widths\":[\"45.136\",\"37.338\",\"28.014\"],\"width\":\"45.136\",\"height\":\"54\",\"size\":\"14\",\"lineHeight\":\"18\",\"heights\":null}"},
	{"Supercalifragilisticexpialidocious", false, 16, 50, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"Supercalifragilisticexpialidocious\",0,null,null,\"229.392\"]]],\"widths\":[\"229.392\"],\"width\":\"229.392\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text font-weight=\"bold\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">Supercalifragilisticexpialidocious</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">Supercalifragilisticexpialidocious</text>", "{\"lines\":[[[\"Supercalifragilisticexpialidocious\",0,null,null,\"229.392\"]]],\"widths\":[\"229.392\"],\"width\":\"229.392\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"Supercalifragilisticexpialidocious\",0,null,null,\"229.392\"]]],\"widths\":[\"229.392\"],\"width\":\"229.392\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"\u5728\u5eab\u5f15\u5f53\u306e\u7d50\u679c\u3092\u57fa\u5e79\u30b7\u30b9\u30c6\u30e0\u3078\u9023\u643a\u3057\u3001\u51fa\u8377\u6307\u793a\u3092\u5009\u5eab\u7ba1\u7406\u30b7\u30b9\u30c6\u30e0\u306b\u9001\u4fe1\u3057\u3066\u5b8c\u4e86\u3092\u78ba\u8a8d\u3059\u308b", false, 16, 120, 0, false, " class=\"x\"", "{\"lines\":[[[\"\u5728\u5eab\u5f15\u5f53\u306e\u7d50\u679c\",0,null,null,\"112\"]],[[\"\u3092\u57fa\u5e79\u30b7\u30b9\u30c6\u30e0\",0,null,null,\"112\"]],[[\"\u3078\u9023\u643a\u3057\u3001\u51fa\u8377\",0,null,null,\"112\"]],[[\"\u6307\u793a\u3092\u5009\u5eab\u7ba1\u7406\",0,null,null,\"112\"]],[[\"\u30b7\u30b9\u30c6\u30e0\u306b\u9001\u4fe1\",0,null,null,\"112\"]],[[\"\u3057\u3066\u5b8c\u4e86\u3092\u78ba\u8a8d\",0,null,null,\"112\"]],[[\"\u3059\u308b\",0,null,null,\"32\"]]],\"widths\":[\"112\",\"112\",\"112\",\"112\",\"112\",\"112\",\"32\"],\"width\":\"112\",\"height\":\"147\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-36.9\">\u5728\u5eab\u5f15\u5f53\u306e\u7d50\u679c</tspan><tspan x=\"50\" y=\"-15.9\">\u3092\u57fa\u5e79\u30b7\u30b9\u30c6\u30e0</tspan><tspan x=\"50\" y=\"5.1\">\u3078\u9023\u643a\u3057\u3001\u51fa\u8377</tspan><tspan x=\"50\" y=\"26.1\">\u6307\u793a\u3092\u5009\u5eab\u7ba1\u7406</tspan><tspan x=\"50\" y=\"47.1\">\u30b7\u30b9\u30c6\u30e0\u306b\u9001\u4fe1</tspan><tspan x=\"50\" y=\"68.1\">\u3057\u3066\u5b8c\u4e86\u3092\u78ba\u8a8d</tspan><tspan x=\"50\" y=\"89.1\">\u3059\u308b</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-57.4\">\u5728\u5eab\u5f15\u5f53\u306e\u7d50\u679c</tspan><tspan x=\"0\" y=\"-36.4\">\u3092\u57fa\u5e79\u30b7\u30b9\u30c6\u30e0</tspan><tspan x=\"0\" y=\"-15.4\">\u3078\u9023\u643a\u3057\u3001\u51fa\u8377</tspan><tspan x=\"0\" y=\"5.6\">\u6307\u793a\u3092\u5009\u5eab\u7ba1\u7406</tspan><tspan x=\"0\" y=\"26.6\">\u30b7\u30b9\u30c6\u30e0\u306b\u9001\u4fe1</tspan><tspan x=\"0\" y=\"47.6\">\u3057\u3066\u5b8c\u4e86\u3092\u78ba\u8a8d</tspan><tspan x=\"0\" y=\"68.6\">\u3059\u308b</tspan></text>", "{\"lines\":[[[\"\u3059\u308b\",0,null,null,\"32\"]]],\"widths\":[\"32\"],\"width\":\"32\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "136.5", "0", "{\"lines\":[[[\"\u5728\u5eab\u5f15\u5f53\u306e\u7d50\u679c\",0,null,null,\"112\"]],[[\"\u3092\u57fa\u5e79\u30b7\u30b9\u30c6\u30e0\",0,null,null,\"112\"]],[[\"\u3078\u9023\u643a\u3057\u3001\u51fa\u8377\",0,null,null,\"112\"]],[[\"\u6307\u793a\u3092\u5009\u5eab\u7ba1\u7406\",0,null,null,\"112\"]],[[\"\u30b7\u30b9\u30c6\u30e0\u306b\u9001\u4fe1\",0,null,null,\"112\"]],[[\"\u3057\u3066\u5b8c\u4e86\u3092\u78ba\u8a8d\",0,null,null,\"112\"]],[[\"\u3059\u308b\",0,null,null,\"32\"]]],\"widths\":[\"112\",\"112\",\"112\",\"112\",\"112\",\"112\",\"32\"],\"width\":\"112\",\"height\":\"147\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"AWS Lambda \u304b\u3089\u547c\u3073\u51fa\u3055\u308c\u308b\u30d0\u30c3\u30c1\u51e6\u7406\u306e\u5b8c\u4e86\u901a\u77e5\u3092\u9001\u4fe1\u3059\u308b", false, 16, 100, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"AWS Lambda\",0,null,null,\"98.704\"]],[[\"\u304b\u3089\u547c\u3073\u51fa\u3055\",0,null,null,\"96\"]],[[\"\u308c\u308b\u30d0\u30c3\u30c1\u51e6\",0,null,null,\"96\"]],[[\"\u7406\u306e\u5b8c\u4e86\u901a\u77e5\",0,null,null,\"96\"]],[[\"\u3092\u9001\u4fe1\u3059\u308b\",0,null,null,\"80\"]]],\"widths\":[\"98.704\",\"96\",\"96\",\"96\",\"80\"],\"width\":\"98.704\",\"height\":\"105\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-15.9\">AWS Lambda</tspan><tspan x=\"50\" y=\"5.1\">\u304b\u3089\u547c\u3073\u51fa\u3055</tspan><tspan x=\"50\" y=\"26.1\">\u308c\u308b\u30d0\u30c3\u30c1\u51e6</tspan><tspan x=\"50\" y=\"47.1\">\u7406\u306e\u5b8c\u4e86\u901a\u77e5</tspan><tspan x=\"50\" y=\"68.1\">\u3092\u9001\u4fe1\u3059\u308b</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-36.4\">AWS Lambda</tspan><tspan x=\"0\" y=\"-15.4\">\u304b\u3089\u547c\u3073\u51fa\u3055</tspan><tspan x=\"0\" y=\"5.6\">\u308c\u308b\u30d0\u30c3\u30c1\u51e6</tspan><tspan x=\"0\" y=\"26.6\">\u7406\u306e\u5b8c\u4e86\u901a\u77e5</tspan><tspan x=\"0\" y=\"47.6\">\u3092\u9001\u4fe1\u3059\u308b</tspan></text>", "{\"lines\":[[[\"\u3092\u9001\u4fe1\u3059\u308b\",0,null,null,\"80\"]]],\"widths\":[\"80\"],\"width\":\"80\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "94.5", "0", "{\"lines\":[[[\"AWS Lambda\",0,null,null,\"98.704\"]],[[\"\u304b\u3089\u547c\u3073\u51fa\u3055\",0,null,null,\"96\"]],[[\"\u308c\u308b\u30d0\u30c3\u30c1\u51e6\",0,null,null,\"96\"]],[[\"\u7406\u306e\u5b8c\u4e86\u901a\u77e5\",0,null,null,\"96\"]],[[\"\u3092\u9001\u4fe1\u3059\u308b\",0,null,null,\"80\"]]],\"widths\":[\"98.704\",\"96\",\"96\",\"96\",\"80\"],\"width\":\"98.704\",\"height\":\"105\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"AWSLambda\u304b\u3089\u547c\u3073\u51fa\u3055\u308c\u308b\u30d0\u30c3\u30c1\u51e6\u7406\uff08\u5b8c\u4e86\uff09\u300c\u901a\u77e5\u300d\u3092\u9001\u4fe1\u3059\u308b\u3002", false, 16, 90, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"AWSLambda\",0,null,null,\"94.256\"]],[[\"\u304b\u3089\u547c\u3073\u51fa\",0,null,null,\"80\"]],[[\"\u3055\u308c\u308b\u30d0\u30c3\",0,null,null,\"80\"]],[[\"\u30c1\u51e6\u7406\uff08\u5b8c\",0,null,null,\"80\"]],[[\"\u4e86\uff09\u300c\u901a\",0,null,null,\"64\"]],[[\"\u77e5\u300d\u3092\u9001\u4fe1\",0,null,null,\"80\"]],[[\"\u3059\u308b\u3002\",0,null,null,\"48\"]]],\"widths\":[\"94.256\",\"80\",\"80\",\"80\",\"64\",\"80\",\"48\"],\"width\":\"94.256\",\"height\":\"147\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-36.9\">AWSLambda</tspan><tspan x=\"50\" y=\"-15.9\">\u304b\u3089\u547c\u3073\u51fa</tspan><tspan x=\"50\" y=\"5.1\">\u3055\u308c\u308b\u30d0\u30c3</tspan><tspan x=\"50\" y=\"26.1\">\u30c1\u51e6\u7406\uff08\u5b8c</tspan><tspan x=\"50\" y=\"47.1\">\u4e86\uff09\u300c\u901a</tspan><tspan x=\"50\" y=\"68.1\">\u77e5\u300d\u3092\u9001\u4fe1</tspan><tspan x=\"50\" y=\"89.1\">\u3059\u308b\u3002</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-57.4\">AWSLambda</tspan><tspan x=\"0\" y=\"-36.4\">\u304b\u3089\u547c\u3073\u51fa</tspan><tspan x=\"0\" y=\"-15.4\">\u3055\u308c\u308b\u30d0\u30c3</tspan><tspan x=\"0\" y=\"5.6\">\u30c1\u51e6\u7406\uff08\u5b8c</tspan><tspan x=\"0\" y=\"26.6\">\u4e86\uff09\u300c\u901a</tspan><tspan x=\"0\" y=\"47.6\">\u77e5\u300d\u3092\u9001\u4fe1</tspan><tspan x=\"0\" y=\"68.6\">\u3059\u308b\u3002</tspan></text>", "{\"lines\":[[[\"\u3059\u308b\u3002\",0,null,null,\"48\"]]],\"widths\":[\"48\"],\"width\":\"48\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "136.5", "0", "{\"lines\":[[[\"AWSLambda\",0,null,null,\"94.256\"]],[[\"\u304b\u3089\u547c\u3073\u51fa\",0,null,null,\"80\"]],[[\"\u3055\u308c\u308b\u30d0\u30c3\",0,null,null,\"80\"]],[[\"\u30c1\u51e6\u7406\uff08\u5b8c\",0,null,null,\"80\"]],[[\"\u4e86\uff09\u300c\u901a\",0,null,null,\"64\"]],[[\"\u77e5\u300d\u3092\u9001\u4fe1\",0,null,null,\"80\"]],[[\"\u3059\u308b\u3002\",0,null,null,\"48\"]]],\"widths\":[\"94.256\",\"80\",\"80\",\"80\",\"64\",\"80\",\"48\"],\"width\":\"94.256\",\"height\":\"147\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"\uc548\ub155\ud558\uc138\uc694 \ubc18\uac11\uc2b5\ub2c8\ub2e4 \uc5ec\ub7ec\ubd84 \ubaa8\ub450", false, 16, 80, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"\uc548\ub155\ud558\uc138\uc694\",0,null,null,\"80\"]],[[\"\ubc18\uac11\uc2b5\ub2c8\ub2e4\",0,null,null,\"80\"]],[[\"\uc5ec\ub7ec\ubd84\",0,null,null,\"48\"]],[[\"\ubaa8\ub450\",0,null,null,\"32\"]]],\"widths\":[\"80\",\"80\",\"48\",\"32\"],\"width\":\"80\",\"height\":\"84\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-5.4\">\uc548\ub155\ud558\uc138\uc694</tspan><tspan x=\"50\" y=\"15.6\">\ubc18\uac11\uc2b5\ub2c8\ub2e4</tspan><tspan x=\"50\" y=\"36.6\">\uc5ec\ub7ec\ubd84</tspan><tspan x=\"50\" y=\"57.6\">\ubaa8\ub450</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-25.9\">\uc548\ub155\ud558\uc138\uc694</tspan><tspan x=\"0\" y=\"-4.9\">\ubc18\uac11\uc2b5\ub2c8\ub2e4</tspan><tspan x=\"0\" y=\"16.1\">\uc5ec\ub7ec\ubd84</tspan><tspan x=\"0\" y=\"37.1\">\ubaa8\ub450</tspan></text>", "{\"lines\":[[[\"\ubaa8\ub450\",0,null,null,\"32\"]]],\"widths\":[\"32\"],\"width\":\"32\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "73.5", "0", "{\"lines\":[[[\"\uc548\ub155\ud558\uc138\uc694\",0,null,null,\"80\"]],[[\"\ubc18\uac11\uc2b5\ub2c8\ub2e4\",0,null,null,\"80\"]],[[\"\uc5ec\ub7ec\ubd84\",0,null,null,\"48\"]],[[\"\ubaa8\ub450\",0,null,null,\"32\"]]],\"widths\":[\"80\",\"80\",\"48\",\"32\"],\"width\":\"80\",\"height\":\"84\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"RRCConnection\u200bReconfiguration\u200bComplete", false, 16, 140, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"RRCConnection\u200b\",0,null,null,\"115.584\"]],[[\"Reconfiguration\u200b\",0,null,null,\"112.048\"]],[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"115.584\",\"112.048\",\"68.464\"],\"width\":\"115.584\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">RRCConnection\u200b</tspan><tspan x=\"50\" y=\"26.1\">Reconfiguration\u200b</tspan><tspan x=\"50\" y=\"47.1\">Complete</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">RRCConnection\u200b</tspan><tspan x=\"0\" y=\"5.6\">Reconfiguration\u200b</tspan><tspan x=\"0\" y=\"26.6\">Complete</tspan></text>", "{\"lines\":[[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"68.464\"],\"width\":\"68.464\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"RRCConnection\u200b\",0,null,null,\"115.584\"]],[[\"Reconfiguration\u200b\",0,null,null,\"112.048\"]],[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"115.584\",\"112.048\",\"68.464\"],\"width\":\"115.584\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"RRCConnection\u00adReconfiguration\u00adComplete", false, 16, 140, 0, false, " class=\"x\"", "{\"lines\":[[[\"RRCConnection-\",0,null,null,\"120.912\"]],[[\"Reconfiguration-\",0,null,null,\"117.376\"]],[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"120.912\",\"117.376\",\"68.464\"],\"width\":\"120.912\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">RRCConnection-</tspan><tspan x=\"50\" y=\"26.1\">Reconfiguration-</tspan><tspan x=\"50\" y=\"47.1\">Complete</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">RRCConnection-</tspan><tspan x=\"0\" y=\"5.6\">Reconfiguration-</tspan><tspan x=\"0\" y=\"26.6\">Complete</tspan></text>", "{\"lines\":[[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"68.464\"],\"width\":\"68.464\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"RRCConnection-\",0,null,null,\"120.912\"]],[[\"Reconfiguration-\",0,null,null,\"117.376\"]],[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"120.912\",\"117.376\",\"68.464\"],\"width\":\"120.912\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"Re\u00adcon\u00adfig", false, 16, 200, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"Re\u00adcon\u00adfig\",0,null,null,\"63.136\"]]],\"widths\":[\"63.136\"],\"width\":\"63.136\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">Re\u00adcon\u00adfig</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">Re\u00adcon\u00adfig</text>", "{\"lines\":[[[\"Re\u00adcon\u00adfig\",0,null,null,\"63.136\"]]],\"widths\":[\"63.136\"],\"width\":\"63.136\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"Re\u00adcon\u00adfig\",0,null,null,\"63.136\"]]],\"widths\":[\"63.136\"],\"width\":\"63.136\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"a uni\u00adt test", false, 16, 39.2, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"a uni\u00adt\",0,null,null,\"39.136\"]],[[\"test\",0,null,null,\"25.792\"]]],\"widths\":[\"39.136\",\"25.792\"],\"width\":\"39.136\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\">a uni\u00adt</tspan><tspan x=\"50\" y=\"36.6\">test</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\">a uni\u00adt</tspan><tspan x=\"0\" y=\"16.1\">test</tspan></text>", "{\"lines\":[[[\"test\",0,null,null,\"25.792\"]]],\"widths\":[\"25.792\"],\"width\":\"25.792\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"a uni\u00adt\",0,null,null,\"39.136\"]],[[\"test\",0,null,null,\"25.792\"]]],\"widths\":[\"39.136\",\"25.792\"],\"width\":\"39.136\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"a uni\u00adt\u00aded", false, 16, 39.2, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]],[[\"uni\u00adt-\",0,null,null,\"31.12\"]],[[\"ed\",0,null,null,\"17.792\"]]],\"widths\":[\"8.896\",\"31.12\",\"17.792\"],\"width\":\"31.12\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">a</tspan><tspan x=\"50\" y=\"26.1\">uni\u00adt-</tspan><tspan x=\"50\" y=\"47.1\">ed</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">a</tspan><tspan x=\"0\" y=\"5.6\">uni\u00adt-</tspan><tspan x=\"0\" y=\"26.6\">ed</tspan></text>", "{\"lines\":[[[\"ed\",0,null,null,\"17.792\"]]],\"widths\":[\"17.792\"],\"width\":\"17.792\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]],[[\"uni\u00adt-\",0,null,null,\"31.12\"]],[[\"ed\",0,null,null,\"17.792\"]]],\"widths\":[\"8.896\",\"31.12\",\"17.792\"],\"width\":\"31.12\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"a uni\u00ad<b>t</b> test", false, 16, 39.2, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]],[[\"uni\u00ad\",0,null,null,\"21.344\"],[\"t\",1,null,null,\"5.328\"]],[[\"test\",0,null,null,\"25.792\"]]],\"widths\":[\"8.896\",\"26.672\",\"25.792\"],\"width\":\"26.672\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">a</tspan><tspan x=\"50\" y=\"26.1\">uni\u00ad</tspan><tspan font-weight=\"var(--_w)\">t</tspan><tspan x=\"50\" y=\"47.1\">test</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">a</tspan><tspan x=\"0\" y=\"5.6\">uni\u00ad</tspan><tspan font-weight=\"var(--_w)\">t</tspan><tspan x=\"0\" y=\"26.6\">test</tspan></text>", "{\"lines\":[[[\"test\",0,null,null,\"25.792\"]]],\"widths\":[\"25.792\"],\"width\":\"25.792\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]],[[\"uni\u00ad\",0,null,null,\"21.344\"],[\"t\",1,null,null,\"5.328\"]],[[\"test\",0,null,null,\"25.792\"]]],\"widths\":[\"8.896\",\"26.672\",\"25.792\"],\"width\":\"26.672\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"a uni\u00ad t test", false, 16, 39.2, 0, false, " class=\"x\"", "{\"lines\":[[[\"a uni\u00ad\",0,null,null,\"34.688\"]],[[\"t test\",0,null,null,\"34.688\"]]],\"widths\":[\"34.688\",\"34.688\"],\"width\":\"34.688\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\">a uni\u00ad</tspan><tspan x=\"50\" y=\"36.6\">t test</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\">a uni\u00ad</tspan><tspan x=\"0\" y=\"16.1\">t test</tspan></text>", "{\"lines\":[[[\"t test\",0,null,null,\"34.688\"]]],\"widths\":[\"34.688\"],\"width\":\"34.688\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"a uni\u00ad\",0,null,null,\"34.688\"]],[[\"t test\",0,null,null,\"34.688\"]]],\"widths\":[\"34.688\",\"34.688\"],\"width\":\"34.688\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"ab\u00ad<i> cd</i>", false, 16, 25, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"ab\u00ad\",0,null,null,\"17.792\"]],[[\"cd\",2,null,null,\"16.896\"]]],\"widths\":[\"17.792\",\"16.896\"],\"width\":\"17.792\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\">ab\u00ad</tspan><tspan x=\"50\" y=\"36.6\" font-style=\"italic\">cd</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\">ab\u00ad</tspan><tspan x=\"0\" y=\"16.1\" font-style=\"italic\">cd</tspan></text>", "{\"lines\":[[[\"cd\",2,null,null,\"16.896\"]]],\"widths\":[\"16.896\"],\"width\":\"16.896\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"ab\u00ad\",0,null,null,\"17.792\"]],[[\"cd\",2,null,null,\"16.896\"]]],\"widths\":[\"17.792\",\"16.896\"],\"width\":\"17.792\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"RRCConnection&shy;Reconfiguration&shy;Complete", false, 16, 140, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"RRCConnection-\",0,null,null,\"120.912\"]],[[\"Reconfiguration-\",0,null,null,\"117.376\"]],[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"120.912\",\"117.376\",\"68.464\"],\"width\":\"120.912\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">RRCConnection-</tspan><tspan x=\"50\" y=\"26.1\">Reconfiguration-</tspan><tspan x=\"50\" y=\"47.1\">Complete</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">RRCConnection-</tspan><tspan x=\"0\" y=\"5.6\">Reconfiguration-</tspan><tspan x=\"0\" y=\"26.6\">Complete</tspan></text>", "{\"lines\":[[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"68.464\"],\"width\":\"68.464\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"RRCConnection-\",0,null,null,\"120.912\"]],[[\"Reconfiguration-\",0,null,null,\"117.376\"]],[[\"Complete\",0,null,null,\"68.464\"]]],\"widths\":[\"120.912\",\"117.376\",\"68.464\"],\"width\":\"120.912\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"line one<br>line two<BR/>three<br  />four\\nfive\nsix", false, 16, 300, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"line one\",0,null,null,\"56.032\"]],[[\"line two\",0,null,null,\"54.24\"]],[[\"three\",0,null,null,\"36.464\"]],[[\"four\",0,null,null,\"27.568\"]],[[\"five\",0,null,null,\"24.896\"]],[[\"six\",0,null,null,\"19.552\"]]],\"widths\":[\"56.032\",\"54.24\",\"36.464\",\"27.568\",\"24.896\",\"19.552\"],\"width\":\"56.032\",\"height\":\"126\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-26.4\">line one</tspan><tspan x=\"50\" y=\"-5.4\">line two</tspan><tspan x=\"50\" y=\"15.6\">three</tspan><tspan x=\"50\" y=\"36.6\">four</tspan><tspan x=\"50\" y=\"57.6\">five</tspan><tspan x=\"50\" y=\"78.6\">six</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-46.9\">line one</tspan><tspan x=\"0\" y=\"-25.9\">line two</tspan><tspan x=\"0\" y=\"-4.9\">three</tspan><tspan x=\"0\" y=\"16.1\">four</tspan><tspan x=\"0\" y=\"37.1\">five</tspan><tspan x=\"0\" y=\"58.1\">six</tspan></text>", "{\"lines\":[[[\"six\",0,null,null,\"19.552\"]]],\"widths\":[\"19.552\"],\"width\":\"19.552\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "115.5", "0", "{\"lines\":[[[\"line one\",0,null,null,\"56.032\"]],[[\"line two\",0,null,null,\"54.24\"]],[[\"three\",0,null,null,\"36.464\"]],[[\"four\",0,null,null,\"27.568\"]],[[\"five\",0,null,null,\"24.896\"]],[[\"six\",0,null,null,\"19.552\"]]],\"widths\":[\"56.032\",\"54.24\",\"36.464\",\"27.568\",\"24.896\",\"19.552\"],\"width\":\"56.032\",\"height\":\"126\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"<b>bold <i>both</i></b> plain <code>mono</code> <u>under</u> <ins>ins</ins>", false, 16, 400, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"bold \",1,null,null,\"38.224\"],[\"both\",3,null,null,\"34.656\"],[\" plain \",0,null,null,\"42.688\"],[\"mono\",4,null,null,\"38.4\"],[\" \",0,null,null,\"4.448\"],[\"under\",32,null,null,\"40.912\"],[\" \",0,null,null,\"4.448\"],[\"ins\",32,null,null,\"20.448\"]]],\"widths\":[\"224.22400000000002\"],\"width\":\"224.22400000000002\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\" font-weight=\"var(--_w)\">bold </tspan><tspan font-weight=\"var(--_w)\" font-style=\"italic\">both</tspan><tspan> plain </tspan><tspan font-family=\"var(--_fm)\">mono</tspan><tspan> </tspan><tspan text-decoration=\"underline\">under</tspan><tspan> </tspan><tspan text-decoration=\"underline\">ins</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\" font-weight=\"var(--_w)\">bold </tspan><tspan font-weight=\"var(--_w)\" font-style=\"italic\">both</tspan><tspan> plain </tspan><tspan font-family=\"var(--_fm)\">mono</tspan><tspan> </tspan><tspan text-decoration=\"underline\">under</tspan><tspan> </tspan><tspan text-decoration=\"underline\">ins</tspan></text>", "{\"lines\":[[[\"bold \",1,null,null,\"38.224\"],[\"both\",3,null,null,\"34.656\"],[\" plain \",0,null,null,\"42.688\"],[\"mono\",4,null,null,\"38.4\"],[\" \",0,null,null,\"4.448\"],[\"under\",32,null,null,\"40.912\"],[\" \",0,null,null,\"4.448\"],[\"ins\",32,null,null,\"20.448\"]]],\"widths\":[\"224.22400000000002\"],\"width\":\"224.22400000000002\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"bold \",1,null,null,\"38.224\"],[\"both\",3,null,null,\"34.656\"],[\" plain \",0,null,null,\"42.688\"],[\"mono\",4,null,null,\"38.4\"],[\" \",0,null,null,\"4.448\"],[\"under\",32,null,null,\"40.912\"],[\" \",0,null,null,\"4.448\"],[\"ins\",32,null,null,\"20.448\"]]],\"widths\":[\"224.22400000000002\"],\"width\":\"224.22400000000002\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"H<sub>2</sub>O and x<sup>2<sub>i</sub></sup> end</sup>", false, 16, 400, 0, false, " class=\"x\"", "{\"lines\":[[[\"H\",0,null,null,\"11.552\"],[\"2\",8,null,null,\"7.413333333333334\"],[\"O and x\",0,null,null,\"56.032\"],[\"2\",16,null,null,\"7.413333333333334\"],[\"i\",8,null,null,\"2.96\"],[\" end\",0,null,null,\"31.136\"]]],\"widths\":[\"116.50666666666665\"],\"width\":\"116.50666666666665\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\">H</tspan><tspan baseline-shift=\"sub\" font-size=\"smaller\">2</tspan><tspan>O and x</tspan><tspan baseline-shift=\"super\" font-size=\"smaller\">2</tspan><tspan baseline-shift=\"sub\" font-size=\"smaller\">i</tspan><tspan> end</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\">H</tspan><tspan baseline-shift=\"sub\" font-size=\"smaller\">2</tspan><tspan>O and x</tspan><tspan baseline-shift=\"super\" font-size=\"smaller\">2</tspan><tspan baseline-shift=\"sub\" font-size=\"smaller\">i</tspan><tspan> end</tspan></text>", "{\"lines\":[[[\"H\",0,null,null,\"11.552\"],[\"2\",8,null,null,\"7.413333333333334\"],[\"O and x\",0,null,null,\"56.032\"],[\"2\",16,null,null,\"7.413333333333334\"],[\"i\",8,null,null,\"2.96\"],[\" end\",0,null,null,\"31.136\"]]],\"widths\":[\"116.50666666666665\"],\"width\":\"116.50666666666665\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"H\",0,null,null,\"11.552\"],[\"2\",8,null,null,\"7.413333333333334\"],[\"O and x\",0,null,null,\"56.032\"],[\"2\",16,null,null,\"7.413333333333334\"],[\"i\",8,null,null,\"2.96\"],[\" end\",0,null,null,\"31.136\"]]],\"widths\":[\"116.50666666666665\"],\"width\":\"116.50666666666665\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"List<T> and Map<K, V> <unknown>tag</unknown> <span class=\"c\">kept</span>", false, 16, 400, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"List<T> and Map<K, V> <unknown>tag</unknown>\",0,null,null,\"365.568\"]],[[\"kept\",0,null,null,\"30.24\"]]],\"widths\":[\"365.568\",\"30.24\"],\"width\":\"365.568\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\">List&lt;T&gt; and Map&lt;K, V&gt; &lt;unknown&gt;tag&lt;/unknown&gt;</tspan><tspan x=\"50\" y=\"36.6\">kept</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\">List&lt;T&gt; and Map&lt;K, V&gt; &lt;unknown&gt;tag&lt;/unknown&gt;</tspan><tspan x=\"0\" y=\"16.1\">kept</tspan></text>", "{\"lines\":[[[\"kept\",0,null,null,\"30.24\"]]],\"widths\":[\"30.24\"],\"width\":\"30.24\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"List<T> and Map<K, V> <unknown>tag</unknown>\",0,null,null,\"365.568\"]],[[\"kept\",0,null,null,\"30.24\"]]],\"widths\":[\"365.568\",\"30.24\"],\"width\":\"365.568\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"<b>across<br>lines</b> after", false, 16, 400, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"across\",1,null,null,\"51.584\"]],[[\"lines\",1,null,null,\"36.464\"],[\" after\",0,null,null,\"36.464\"]]],\"widths\":[\"51.584\",\"72.928\"],\"width\":\"72.928\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\" font-weight=\"var(--_w)\">across</tspan><tspan x=\"50\" y=\"36.6\" font-weight=\"var(--_w)\">lines</tspan><tspan> after</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\" font-weight=\"var(--_w)\">across</tspan><tspan x=\"0\" y=\"16.1\" font-weight=\"var(--_w)\">lines</tspan><tspan> after</tspan></text>", "{\"lines\":[[[\"lines\",1,null,null,\"36.464\"],[\" after\",0,null,null,\"36.464\"]]],\"widths\":[\"72.928\"],\"width\":\"72.928\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"across\",1,null,null,\"51.584\"]],[[\"lines\",1,null,null,\"36.464\"],[\" after\",0,null,null,\"36.464\"]]],\"widths\":[\"51.584\",\"72.928\"],\"width\":\"72.928\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"**bold** and *italic* and __under__ and _em_ snake_case_word", true, 16, 400, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"bold\",1,null,null,\"33.776\"],[\" and \",0,null,null,\"35.584\"],[\"italic\",2,null,null,\"32\"],[\" and \",0,null,null,\"35.584\"],[\"under\",1,null,null,\"44.448\"],[\" and \",0,null,null,\"35.584\"],[\"em\",2,null,null,\"22.224\"],[\" snake_case_word\",0,null,null,\"133.392\"]]],\"widths\":[\"372.592\"],\"width\":\"372.592\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\" font-weight=\"var(--_w)\">bold</tspan><tspan> and </tspan><tspan font-style=\"italic\">italic</tspan><tspan> and </tspan><tspan font-weight=\"var(--_w)\">under</tspan><tspan> and </tspan><tspan font-style=\"italic\">em</tspan><tspan> snake_case_word</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\" font-weight=\"var(--_w)\">bold</tspan><tspan> and </tspan><tspan font-style=\"italic\">italic</tspan><tspan> and </tspan><tspan font-weight=\"var(--_w)\">under</tspan><tspan> and </tspan><tspan font-style=\"italic\">em</tspan><tspan> snake_case_word</tspan></text>", "{\"lines\":[[[\"bold\",1,null,null,\"33.776\"],[\" and \",0,null,null,\"35.584\"],[\"italic\",2,null,null,\"32\"],[\" and \",0,null,null,\"35.584\"],[\"under\",1,null,null,\"44.448\"],[\" and \",0,null,null,\"35.584\"],[\"em\",2,null,null,\"22.224\"],[\" snake_case_word\",0,null,null,\"133.392\"]]],\"widths\":[\"372.592\"],\"width\":\"372.592\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"bold\",1,null,null,\"33.776\"],[\" and \",0,null,null,\"35.584\"],[\"italic\",2,null,null,\"32\"],[\" and \",0,null,null,\"35.584\"],[\"under\",1,null,null,\"44.448\"],[\" and \",0,null,null,\"35.584\"],[\"em\",2,null,null,\"22.224\"],[\" snake_case_word\",0,null,null,\"133.392\"]]],\"widths\":[\"372.592\"],\"width\":\"372.592\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"**not closed and * spaced * a*b*c", true, 16, 400, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"*\",0,null,null,\"6.224\"],[\"not closed and * spaced * a\",2,null,null,\"194.784\"],[\"b*c\",0,null,null,\"23.12\"]]],\"widths\":[\"224.128\"],\"width\":\"224.128\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\">*</tspan><tspan font-style=\"italic\">not closed and * spaced * a</tspan><tspan>b*c</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\">*</tspan><tspan font-style=\"italic\">not closed and * spaced * a</tspan><tspan>b*c</tspan></text>", "{\"lines\":[[[\"*\",0,null,null,\"6.224\"],[\"not closed and * spaced * a\",2,null,null,\"194.784\"],[\"b*c\",0,null,null,\"23.12\"]]],\"widths\":[\"224.128\"],\"width\":\"224.128\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"*\",0,null,null,\"6.224\"],[\"not closed and * spaced * a\",2,null,null,\"194.784\"],[\"b*c\",0,null,null,\"23.12\"]]],\"widths\":[\"224.128\"],\"width\":\"224.128\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"    indented\n      more\n    back", true, 16, 400, 0, false, " class=\"x\"", "{\"lines\":[[[\"indented\",0,null,null,\"61.376\"]],[[\"more\",0,null,null,\"36.448\"]],[[\"back\",0,null,null,\"33.792\"]]],\"widths\":[\"61.376\",\"36.448\",\"33.792\"],\"width\":\"61.376\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">indented</tspan><tspan x=\"50\" y=\"26.1\">more</tspan><tspan x=\"50\" y=\"47.1\">back</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">indented</tspan><tspan x=\"0\" y=\"5.6\">more</tspan><tspan x=\"0\" y=\"26.6\">back</tspan></text>", "{\"lines\":[[[\"back\",0,null,null,\"33.792\"]]],\"widths\":[\"33.792\"],\"width\":\"33.792\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"indented\",0,null,null,\"61.376\"]],[[\"more\",0,null,null,\"36.448\"]],[[\"back\",0,null,null,\"33.792\"]]],\"widths\":[\"61.376\",\"36.448\",\"33.792\"],\"width\":\"61.376\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"**bold across\nlines** x", true, 16, 400, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"**bold across\",0,null,null,\"94.256\"]],[[\"lines** x\",0,null,null,\"57.792\"]]],\"widths\":[\"94.256\",\"57.792\"],\"width\":\"94.256\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\">**bold across</tspan><tspan x=\"50\" y=\"36.6\">lines** x</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\">**bold across</tspan><tspan x=\"0\" y=\"16.1\">lines** x</tspan></text>", "{\"lines\":[[[\"lines** x\",0,null,null,\"57.792\"]]],\"widths\":[\"57.792\"],\"width\":\"57.792\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"**bold across\",0,null,null,\"94.256\"]],[[\"lines** x\",0,null,null,\"57.792\"]]],\"widths\":[\"94.256\",\"57.792\"],\"width\":\"94.256\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"Base bold <b>more</b> text", false, 16, 400, 1, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"Base bold more text\",1,null,null,\"152.928\"]]],\"widths\":[\"152.928\"],\"width\":\"152.928\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" font-weight=\"var(--_w)\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\">Base bold more text</tspan></text>", "<text font-weight=\"var(--_w)\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\">Base bold more text</tspan></text>", "{\"lines\":[[[\"Base bold more text\",1,null,null,\"152.928\"]]],\"widths\":[\"152.928\"],\"width\":\"152.928\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "1", "{\"lines\":[[[\"Base bold more text\",1,null,null,\"152.928\"]]],\"widths\":[\"152.928\"],\"width\":\"152.928\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"Base italic <i>x</i></i> y", false, 16, 400, 2, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"Base italic x y\",2,null,null,\"97.808\"]]],\"widths\":[\"97.808\"],\"width\":\"97.808\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" font-style=\"italic\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\">Base italic x y</tspan></text>", "<text font-style=\"italic\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\">Base italic x y</tspan></text>", "{\"lines\":[[[\"Base italic x y\",2,null,null,\"97.808\"]]],\"widths\":[\"97.808\"],\"width\":\"97.808\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "2", "{\"lines\":[[[\"Base italic x y\",2,null,null,\"97.808\"]]],\"widths\":[\"97.808\"],\"width\":\"97.808\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"fa:fa-user Name", false, 16, 400, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"\",0,\"fa:fa-user\",null,\"20\"],[\" Name\",0,null,null,\"47.12\"]]],\"widths\":[\"67.12\"],\"width\":\"67.12\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"36.44\" y=\"26.1\" text-anchor=\"start\"> Name</tspan></text><svg class=\"diagram-icon\" data-icon=\"fa:fa-user\" x=\"16.44\" y=\"11.7\" width=\"17.6\" height=\"17.6\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"u\"/></svg>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-13.56\" y=\"5.6\" text-anchor=\"start\"> Name</tspan></text><svg class=\"diagram-icon\" data-icon=\"fa:fa-user\" x=\"-33.56\" y=\"-8.8\" width=\"17.6\" height=\"17.6\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></svg>", "{\"lines\":[[[\"\",0,\"fa:fa-user\",null,\"20\"],[\" Name\",0,null,null,\"47.12\"]]],\"widths\":[\"67.12\"],\"width\":\"67.12\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"\",0,\"fa:fa-user\",null,\"20\"],[\" Name\",0,null,null,\"47.12\"]]],\"widths\":[\"67.12\"],\"width\":\"67.12\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"fa:fa-missing Name", false, 16, 400, 0, false, " class=\"x\"", "{\"lines\":[[[\"Name\",0,null,null,\"42.672\"]]],\"widths\":[\"42.672\"],\"width\":\"42.672\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text class=\"x\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">Name</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">Name</text>", "{\"lines\":[[[\"Name\",0,null,null,\"42.672\"]]],\"widths\":[\"42.672\"],\"width\":\"42.672\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"Name\",0,null,null,\"42.672\"]]],\"widths\":[\"42.672\"],\"width\":\"42.672\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"Name fa:fa-missing", false, 16, 400, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"Name\",0,null,null,\"42.672\"]]],\"widths\":[\"42.672\"],\"width\":\"42.672\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">Name</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">Name</text>", "{\"lines\":[[[\"Name\",0,null,null,\"42.672\"]]],\"widths\":[\"42.672\"],\"width\":\"42.672\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"Name\",0,null,null,\"42.672\"]]],\"widths\":[\"42.672\"],\"width\":\"42.672\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"A fab:fa-github B fa:fa-user", false, 16, 50, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"A \",0,null,null,\"15.12\"],[\"\",0,\"fab:fa-github\",null,\"20\"]],[[\"B \",0,null,null,\"15.12\"],[\"\",0,\"fa:fa-user\",null,\"20\"]]],\"widths\":[\"35.12\",\"35.12\"],\"width\":\"35.12\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"32.44\" y=\"15.6\" text-anchor=\"start\">A </tspan><tspan x=\"32.44\" y=\"36.6\" text-anchor=\"start\">B </tspan></text><svg class=\"diagram-icon\" data-icon=\"fab:fa-github\" x=\"47.56\" y=\"1.2\" width=\"17.6\" height=\"17.6\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><g id=\"gh\"/></svg><svg class=\"diagram-icon\" data-icon=\"fa:fa-user\" x=\"47.56\" y=\"22.2\" width=\"17.6\" height=\"17.6\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"u\"/></svg>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-17.56\" y=\"-4.9\" text-anchor=\"start\">A </tspan><tspan x=\"-17.56\" y=\"16.1\" text-anchor=\"start\">B </tspan></text><svg class=\"diagram-icon\" data-icon=\"fab:fa-github\" x=\"-2.44\" y=\"-19.3\" width=\"17.6\" height=\"17.6\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></svg><svg class=\"diagram-icon\" data-icon=\"fa:fa-user\" x=\"-2.44\" y=\"1.7\" width=\"17.6\" height=\"17.6\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></svg>", "{\"lines\":[[[\"B \",0,null,null,\"15.12\"],[\"\",0,\"fa:fa-user\",null,\"20\"]]],\"widths\":[\"35.12\"],\"width\":\"35.12\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"A \",0,null,null,\"15.12\"],[\"\",0,\"fab:fa-github\",null,\"20\"]],[[\"B \",0,null,null,\"15.12\"],[\"\",0,\"fa:fa-user\",null,\"20\"]]],\"widths\":[\"35.12\",\"35.12\"],\"width\":\"35.12\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"fabx:fa-x fa:fa- fak:fa-user", false, 16, 400, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"fabx:fa-x fa:fa-\",0,null,null,\"102.272\"]]],\"widths\":[\"102.272\"],\"width\":\"102.272\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" x=\"50\" y=\"26.1\" text-anchor=\"middle\">fabx:fa-x fa:fa-</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">fabx:fa-x fa:fa-</text>", "{\"lines\":[[[\"fabx:fa-x fa:fa-\",0,null,null,\"102.272\"]]],\"widths\":[\"102.272\"],\"width\":\"102.272\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"fabx:fa-x fa:fa-\",0,null,null,\"102.272\"]]],\"widths\":[\"102.272\"],\"width\":\"102.272\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"a &amp; b &lt;tag&gt; #35; \ufb02\u00b0\u00b035\u00b6\u00df", false, 16, 400, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"a & b <tag> #35; #\",0,null,null,\"131.664\"]]],\"widths\":[\"131.664\"],\"width\":\"131.664\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text font-weight=\"bold\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">a &amp; b &lt;tag&gt; #35; #</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">a &amp; b &lt;tag&gt; #35; #</text>", "{\"lines\":[[[\"a & b <tag> #35; #\",0,null,null,\"131.664\"]]],\"widths\":[\"131.664\"],\"width\":\"131.664\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"a & b <tag> #35; #\",0,null,null,\"131.664\"]]],\"widths\":[\"131.664\"],\"width\":\"131.664\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"Math $$x^2$$ inline", false, 16, 400, 0, true, " class=\"x\"", "{\"lines\":[[[\"Math \",0,null,null,\"40.016\"],[\"\",0,null,\"s:<g>x^2</g>\",\"22.5\"],[\" inline\",0,null,null,\"41.792\"]]],\"widths\":[\"104.30799999999999\"],\"width\":\"104.30799999999999\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-2.15\" y=\"26.1\" text-anchor=\"start\">Math </tspan><tspan x=\"60.36\" y=\"26.1\" text-anchor=\"start\"> inline</tspan></text><svg class=\"diagram-math\" x=\"37.86\" y=\"10.9\" width=\"22.5\" height=\"19.2\" overflow=\"visible\"><g>x^2</g></svg>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-52.15\" y=\"5.6\" text-anchor=\"start\">Math </tspan><tspan x=\"10.36\" y=\"5.6\" text-anchor=\"start\"> inline</tspan></text><svg class=\"diagram-math\" x=\"-12.14\" y=\"-9.6\" width=\"22.5\" height=\"19.2\" overflow=\"visible\"><g>x^2</g></svg>", "{\"lines\":[[[\"Math \",0,null,null,\"40.016\"],[\"\",0,null,\"s:<g>x^2</g>\",\"22.5\"],[\" inline\",0,null,null,\"41.792\"]]],\"widths\":[\"104.30799999999999\"],\"width\":\"104.30799999999999\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"Math \",0,null,null,\"40.016\"],[\"\",0,null,\"s:<g>x^2</g>\",\"22.5\"],[\" inline\",0,null,null,\"41.792\"]]],\"widths\":[\"104.30799999999999\"],\"width\":\"104.30799999999999\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"$$bad$$ and $$html$$ and $$zero$$", false, 16, 400, 0, true, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"$$bad$$ and \",0,null,null,\"97.856\"],[\"\",0,null,\"h:<i>h</i>\",\"20\"],[\" and $$zero$$\",0,null,null,\"102.288\"]]],\"widths\":[\"220.144\"],\"width\":\"220.144\",\"height\":\"34\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":[\"34\"]}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-60.07\" y=\"26.1\" text-anchor=\"start\">$$bad$$ and </tspan><tspan x=\"57.78\" y=\"26.1\" text-anchor=\"start\"> and $$zero$$</tspan></text><foreignObject class=\"diagram-math\" x=\"37.78\" y=\"5.5\" width=\"20\" height=\"30\" overflow=\"visible\" color=\"blue\" opacity=\"0.5\"><div xmlns=\"http://www.w3.org/1999/xhtml\" style=\"display:flex;align-items:center;justify-content:center;width:100%;height:100%;font-size:16px;line-height:normal;white-space:nowrap\"><i>h</i></div></foreignObject>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-110.07\" y=\"5.6\" text-anchor=\"start\">$$bad$$ and </tspan><tspan x=\"7.78\" y=\"5.6\" text-anchor=\"start\"> and $$zero$$</tspan></text><foreignObject class=\"diagram-math\" x=\"-12.22\" y=\"-15\" width=\"20\" height=\"30\" overflow=\"visible\"><div xmlns=\"http://www.w3.org/1999/xhtml\" style=\"display:flex;align-items:center;justify-content:center;width:100%;height:100%;font-size:16px;line-height:normal;white-space:nowrap\"><i>h</i></div></foreignObject>", "{\"lines\":[[[\"$$bad$$ and \",0,null,null,\"97.856\"],[\"\",0,null,\"h:<i>h</i>\",\"20\"],[\" and $$zero$$\",0,null,null,\"102.288\"]]],\"widths\":[\"220.144\"],\"width\":\"220.144\",\"height\":\"34\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":[\"34\"]}", "17", "0", "{\"lines\":[[[\"$$bad$$ and \",0,null,null,\"97.856\"],[\"\",0,null,\"h:<i>h</i>\",\"20\"],[\" and $$zero$$\",0,null,null,\"102.288\"]]],\"widths\":[\"220.144\"],\"width\":\"220.144\",\"height\":\"34\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":[\"34\"]}"},
	{"$$a$$$$b$$ $$ $$ $$no end", false, 16, 400, 0, true, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"\",0,null,\"s:<g>a</g>\",\"7.5\"],[\"\",0,null,\"s:<g>b</g>\",\"7.5\"],[\" \",0,null,null,\"4.448\"],[\"\",0,null,\"s:<g> </g>\",\"7.5\"],[\" $$no end\",0,null,null,\"71.168\"]]],\"widths\":[\"98.11600000000001\"],\"width\":\"98.11600000000001\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"15.94\" y=\"26.1\" text-anchor=\"start\"> </tspan><tspan x=\"27.89\" y=\"26.1\" text-anchor=\"start\"> $$no end</tspan></text><rect x=\"0.94\" y=\"10.9\" width=\"7.5\" height=\"19.2\" rx=\"2\" fill=\"#333\"/><rect x=\"8.44\" y=\"10.9\" width=\"7.5\" height=\"19.2\" rx=\"2\" fill=\"#333\"/><rect x=\"20.39\" y=\"10.9\" width=\"7.5\" height=\"19.2\" rx=\"2\" fill=\"#333\"/>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-34.06\" y=\"5.6\" text-anchor=\"start\"> </tspan><tspan x=\"-22.11\" y=\"5.6\" text-anchor=\"start\"> $$no end</tspan></text><svg class=\"diagram-math\" x=\"-49.06\" y=\"-9.6\" width=\"7.5\" height=\"19.2\" overflow=\"visible\"><g>a</g></svg><svg class=\"diagram-math\" x=\"-41.56\" y=\"-9.6\" width=\"7.5\" height=\"19.2\" overflow=\"visible\"><g>b</g></svg><svg class=\"diagram-math\" x=\"-29.61\" y=\"-9.6\" width=\"7.5\" height=\"19.2\" overflow=\"visible\"><g> </g></svg>", "{\"lines\":[[[\"\",0,null,\"s:<g>a</g>\",\"7.5\"],[\"\",0,null,\"s:<g>b</g>\",\"7.5\"],[\" \",0,null,null,\"4.448\"],[\"\",0,null,\"s:<g> </g>\",\"7.5\"],[\" $$no end\",0,null,null,\"71.168\"]]],\"widths\":[\"98.11600000000001\"],\"width\":\"98.11600000000001\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"\",0,null,\"s:<g>a</g>\",\"7.5\"],[\"\",0,null,\"s:<g>b</g>\",\"7.5\"],[\" \",0,null,null,\"4.448\"],[\"\",0,null,\"s:<g> </g>\",\"7.5\"],[\" $$no end\",0,null,null,\"71.168\"]]],\"widths\":[\"98.11600000000001\"],\"width\":\"98.11600000000001\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"tall $$long$$<br>next", false, 16, 400, 0, true, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"tall \",0,null,null,\"24.896\"],[\"\",0,null,\"s:<g>long</g>\",\"30\"]],[[\"next\",0,null,null,\"30.24\"]]],\"widths\":[\"54.896\",\"30.24\"],\"width\":\"54.896\",\"height\":\"65\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":[\"44\",\"21\"]}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"22.55\" y=\"15.6\" text-anchor=\"start\">tall </tspan><tspan x=\"50\" y=\"48.1\">next</tspan></text><svg class=\"diagram-math\" x=\"47.45\" y=\"-9.6\" width=\"30\" height=\"39.2\" overflow=\"visible\" color=\"green\" opacity=\"0.3\"><g>long</g></svg>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-27.45\" y=\"-4.9\" text-anchor=\"start\">tall </tspan><tspan x=\"0\" y=\"27.6\">next</tspan></text><svg class=\"diagram-math\" x=\"-2.55\" y=\"-30.1\" width=\"30\" height=\"39.2\" overflow=\"visible\"><g>long</g></svg>", "{\"lines\":[[[\"next\",0,null,null,\"30.24\"]]],\"widths\":[\"30.24\"],\"width\":\"30.24\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "54.5", "0", "{\"lines\":[[[\"tall \",0,null,null,\"24.896\"],[\"\",0,null,\"s:<g>long</g>\",\"30\"]],[[\"next\",0,null,null,\"30.24\"]]],\"widths\":[\"54.896\",\"30.24\"],\"width\":\"54.896\",\"height\":\"65\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":[\"44\",\"21\"]}"},
	{"<b>$$x$$ bold</b> wrap me please now", false, 16, 60, 0, true, " font-weight=\"bold\"", "{\"lines\":[[[\"\",1,null,\"s:<g>x</g>\",\"7.5\"],[\" bold\",1,null,null,\"38.224\"]],[[\"wrap\",0,null,null,\"34.672\"]],[[\"me\",0,null,null,\"22.224\"]],[[\"please\",0,null,null,\"47.136\"]],[[\"now\",0,null,null,\"29.344\"]]],\"widths\":[\"45.724\",\"34.672\",\"22.224\",\"47.136\",\"29.344\"],\"width\":\"47.136\",\"height\":\"108\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":[\"24\",\"21\",\"21\",\"21\",\"21\"]}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"34.64\" y=\"-15.9\" text-anchor=\"start\" font-weight=\"var(--_w)\"> bold</tspan><tspan x=\"50\" y=\"6.6\">wrap</tspan><tspan x=\"50\" y=\"27.6\">me</tspan><tspan x=\"50\" y=\"48.6\">please</tspan><tspan x=\"50\" y=\"69.6\">now</tspan></text><svg class=\"diagram-math\" x=\"27.14\" y=\"-31.1\" width=\"7.5\" height=\"19.2\" overflow=\"visible\"><g>x</g></svg>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"-15.36\" y=\"-36.4\" text-anchor=\"start\" font-weight=\"var(--_w)\"> bold</tspan><tspan x=\"0\" y=\"-13.9\">wrap</tspan><tspan x=\"0\" y=\"7.1\">me</tspan><tspan x=\"0\" y=\"28.1\">please</tspan><tspan x=\"0\" y=\"49.1\">now</tspan></text><svg class=\"diagram-math\" x=\"-22.86\" y=\"-51.6\" width=\"7.5\" height=\"19.2\" overflow=\"visible\"><g>x</g></svg>", "{\"lines\":[[[\"now\",0,null,null,\"29.344\"]]],\"widths\":[\"29.344\"],\"width\":\"29.344\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "97.5", "0", "{\"lines\":[[[\"\",1,null,\"s:<g>x</g>\",\"7.5\"],[\" bold\",1,null,null,\"38.224\"]],[[\"wrap\",0,null,null,\"34.672\"]],[[\"me\",0,null,null,\"22.224\"]],[[\"please\",0,null,null,\"47.136\"]],[[\"now\",0,null,null,\"29.344\"]]],\"widths\":[\"45.724\",\"34.672\",\"22.224\",\"47.136\",\"29.344\"],\"width\":\"47.136\",\"height\":\"108\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":[\"24\",\"21\",\"21\",\"21\",\"21\"]}"},
	{"$$x$$ no math active", false, 16, 400, 0, false, " class=\"x\"", "{\"lines\":[[[\"$$x$$ no math active\",0,null,null,\"152.08\"]]],\"widths\":[\"152.08\"],\"width\":\"152.08\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text class=\"x\" x=\"50\" y=\"26.1\" text-anchor=\"middle\">$$x$$ no math active</text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\">$$x$$ no math active</text>", "{\"lines\":[[[\"$$x$$ no math active\",0,null,null,\"152.08\"]]],\"widths\":[\"152.08\"],\"width\":\"152.08\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"$$x$$ no math active\",0,null,null,\"152.08\"]]],\"widths\":[\"152.08\"],\"width\":\"152.08\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"\U0001f600 emoji \U0001f600\U0001f600 wide", false, 16, 40, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"\U0001f600\",0,null,null,\"16\"]],[[\"emoji\",0,null,null,\"38.224\"]],[[\"\U0001f600\U0001f600\",0,null,null,\"32\"]],[[\"wide\",0,null,null,\"32.896\"]]],\"widths\":[\"16\",\"38.224\",\"32\",\"32.896\"],\"width\":\"38.224\",\"height\":\"84\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-5.4\">\U0001f600</tspan><tspan x=\"50\" y=\"15.6\">emoji</tspan><tspan x=\"50\" y=\"36.6\">\U0001f600\U0001f600</tspan><tspan x=\"50\" y=\"57.6\">wide</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-25.9\">\U0001f600</tspan><tspan x=\"0\" y=\"-4.9\">emoji</tspan><tspan x=\"0\" y=\"16.1\">\U0001f600\U0001f600</tspan><tspan x=\"0\" y=\"37.1\">wide</tspan></text>", "{\"lines\":[[[\"wide\",0,null,null,\"32.896\"]]],\"widths\":[\"32.896\"],\"width\":\"32.896\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "73.5", "0", "{\"lines\":[[[\"\U0001f600\",0,null,null,\"16\"]],[[\"emoji\",0,null,null,\"38.224\"]],[[\"\U0001f600\U0001f600\",0,null,null,\"32\"]],[[\"wide\",0,null,null,\"32.896\"]]],\"widths\":[\"16\",\"38.224\",\"32\",\"32.896\"],\"width\":\"38.224\",\"height\":\"84\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"", false, 16, 100, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[],\"widths\":[],\"width\":\"0\",\"height\":\"0\",\"size\":\"0\",\"lineHeight\":\"0\",\"heights\":null}", "", "", "", "", "", ""},
	{"   ", false, 16, 100, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"\",0,null,null,\"0\"]]],\"widths\":[\"0\"],\"width\":\"0\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" x=\"50\" y=\"26.1\" text-anchor=\"middle\"></text>", "<text x=\"0\" y=\"5.6\" text-anchor=\"middle\"></text>", "{\"lines\":[[[\"\",0,null,null,\"0\"]]],\"widths\":[\"0\"],\"width\":\"0\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"\",0,null,null,\"0\"]]],\"widths\":[\"0\"],\"width\":\"0\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"<b></b>", false, 16, 100, 0, false, " font-weight=\"bold\"", "{\"lines\":[[]],\"widths\":[\"0\"],\"width\":\"0\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\"> </tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\"> </tspan></text>", "{\"lines\":[[]],\"widths\":[\"0\"],\"width\":\"0\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[]],\"widths\":[\"0\"],\"width\":\"0\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
	{"a<br><br>b", false, 16, 100, 0, false, " class=\"x\"", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]],[],[[\"b\",0,null,null,\"8.896\"]]],\"widths\":[\"8.896\",\"0\",\"8.896\"],\"width\":\"8.896\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text class=\"x\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">a</tspan><tspan x=\"50\" y=\"26.1\"> </tspan><tspan x=\"50\" y=\"47.1\">b</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">a</tspan><tspan x=\"0\" y=\"5.6\"> </tspan><tspan x=\"0\" y=\"26.6\">b</tspan></text>", "{\"lines\":[[[\"b\",0,null,null,\"8.896\"]]],\"widths\":[\"8.896\"],\"width\":\"8.896\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]],[],[[\"b\",0,null,null,\"8.896\"]]],\"widths\":[\"8.896\",\"0\",\"8.896\"],\"width\":\"8.896\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"x\u0300\u200by z", false, 16, 10, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"x\u0300\u200b\",0,null,null,\"8\"]],[[\"y\",0,null,null,\"8\"]],[[\"z\",0,null,null,\"8\"]]],\"widths\":[\"8\",\"8\",\"8\"],\"width\":\"8\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">x\u0300\u200b</tspan><tspan x=\"50\" y=\"26.1\">y</tspan><tspan x=\"50\" y=\"47.1\">z</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">x\u0300\u200b</tspan><tspan x=\"0\" y=\"5.6\">y</tspan><tspan x=\"0\" y=\"26.6\">z</tspan></text>", "{\"lines\":[[[\"z\",0,null,null,\"8\"]]],\"widths\":[\"8\"],\"width\":\"8\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"x\u0300\u200b\",0,null,null,\"8\"]],[[\"y\",0,null,null,\"8\"]],[[\"z\",0,null,null,\"8\"]]],\"widths\":[\"8\",\"8\",\"8\"],\"width\":\"8\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"(\u4e2d\u6587) [\u30c6\u30b9\u30c8] \u300c\u5f15\u7528\u300d\u3067\u3059\u3002", false, 16, 30, 0, false, " style=\"fill:none\" stroke=\"#333\"", "{\"lines\":[[[\"(\u4e2d\",0,null,null,\"21.328\"]],[[\"\u6587)\",0,null,null,\"21.328\"]],[[\"[\u30c6\",0,null,null,\"20.448\"]],[[\"\u30b9\",0,null,null,\"16\"]],[[\"\u30c8]\",0,null,null,\"20.448\"]],[[\"\u300c\u5f15\",0,null,null,\"32\"]],[[\"\u7528\u300d\",0,null,null,\"32\"]],[[\"\u3067\",0,null,null,\"16\"]],[[\"\u3059\u3002\",0,null,null,\"32\"]]],\"widths\":[\"21.328\",\"21.328\",\"20.448\",\"16\",\"20.448\",\"32\",\"32\",\"16\",\"32\"],\"width\":\"32\",\"height\":\"189\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\"fill:none\" stroke=\"#333\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-57.9\">(\u4e2d</tspan><tspan x=\"50\" y=\"-36.9\">\u6587)</tspan><tspan x=\"50\" y=\"-15.9\">[\u30c6</tspan><tspan x=\"50\" y=\"5.1\">\u30b9</tspan><tspan x=\"50\" y=\"26.1\">\u30c8]</tspan><tspan x=\"50\" y=\"47.1\">\u300c\u5f15</tspan><tspan x=\"50\" y=\"68.1\">\u7528\u300d</tspan><tspan x=\"50\" y=\"89.1\">\u3067</tspan><tspan x=\"50\" y=\"110.1\">\u3059\u3002</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-78.4\">(\u4e2d</tspan><tspan x=\"0\" y=\"-57.4\">\u6587)</tspan><tspan x=\"0\" y=\"-36.4\">[\u30c6</tspan><tspan x=\"0\" y=\"-15.4\">\u30b9</tspan><tspan x=\"0\" y=\"5.6\">\u30c8]</tspan><tspan x=\"0\" y=\"26.6\">\u300c\u5f15</tspan><tspan x=\"0\" y=\"47.6\">\u7528\u300d</tspan><tspan x=\"0\" y=\"68.6\">\u3067</tspan><tspan x=\"0\" y=\"89.6\">\u3059\u3002</tspan></text>", "{\"lines\":[[[\"\u3059\u3002\",0,null,null,\"32\"]]],\"widths\":[\"32\"],\"width\":\"32\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "178.5", "0", "{\"lines\":[[[\"(\u4e2d\",0,null,null,\"21.328\"]],[[\"\u6587)\",0,null,null,\"21.328\"]],[[\"[\u30c6\",0,null,null,\"20.448\"]],[[\"\u30b9\",0,null,null,\"16\"]],[[\"\u30c8]\",0,null,null,\"20.448\"]],[[\"\u300c\u5f15\",0,null,null,\"32\"]],[[\"\u7528\u300d\",0,null,null,\"32\"]],[[\"\u3067\",0,null,null,\"16\"]],[[\"\u3059\u3002\",0,null,null,\"32\"]]],\"widths\":[\"21.328\",\"21.328\",\"20.448\",\"16\",\"20.448\",\"32\",\"32\",\"16\",\"32\"],\"width\":\"32\",\"height\":\"189\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"\u300ca", false, 16, 5, 0, false, " style=\" opacity: 0.3 ;fill: green \"", "{\"lines\":[[[\"\u300c\",0,null,null,\"16\"]],[[\"a\",0,null,null,\"8.896\"]]],\"widths\":[\"16\",\"8.896\"],\"width\":\"16\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text style=\" opacity: 0.3 ;fill: green \" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"15.6\">\u300c</tspan><tspan x=\"50\" y=\"36.6\">a</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-4.9\">\u300c</tspan><tspan x=\"0\" y=\"16.1\">a</tspan></text>", "{\"lines\":[[[\"a\",0,null,null,\"8.896\"]]],\"widths\":[\"8.896\"],\"width\":\"8.896\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "31.5", "0", "{\"lines\":[[[\"\u300c\",0,null,null,\"16\"]],[[\"a\",0,null,null,\"8.896\"]]],\"widths\":[\"16\",\"8.896\"],\"width\":\"16\",\"height\":\"42\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"word\u3000word word", false, 16, 30, 0, false, " font-weight=\"bold\"", "{\"lines\":[[[\"word\",0,null,null,\"34.672\"]],[[\"word\",0,null,null,\"34.672\"]],[[\"word\",0,null,null,\"34.672\"]]],\"widths\":[\"34.672\",\"34.672\",\"34.672\"],\"width\":\"34.672\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "<text font-weight=\"bold\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"5.1\">word</tspan><tspan x=\"50\" y=\"26.1\">word</tspan><tspan x=\"50\" y=\"47.1\">word</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-15.4\">word</tspan><tspan x=\"0\" y=\"5.6\">word</tspan><tspan x=\"0\" y=\"26.6\">word</tspan></text>", "{\"lines\":[[[\"word\",0,null,null,\"34.672\"]]],\"widths\":[\"34.672\"],\"width\":\"34.672\",\"height\":\"21\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}", "52.5", "0", "{\"lines\":[[[\"word\",0,null,null,\"34.672\"]],[[\"word\",0,null,null,\"34.672\"]],[[\"word\",0,null,null,\"34.672\"]]],\"widths\":[\"34.672\",\"34.672\",\"34.672\"],\"width\":\"34.672\",\"height\":\"63\",\"size\":\"16\",\"lineHeight\":\"21\",\"heights\":null}"},
	{"<em>Italic text that wraps</em> and <strong>bold that wraps too</strong>", false, 12, 50, 4, false, " class=\"x\"", "{\"lines\":[[[\"Italic\",6,null,null,\"43.2\"]],[[\"text\",6,null,null,\"28.8\"]],[[\"that\",6,null,null,\"28.8\"]],[[\"wraps\",6,null,null,\"36\"]],[[\"and\",4,null,null,\"21.6\"]],[[\"bold\",5,null,null,\"28.8\"]],[[\"that\",5,null,null,\"28.8\"]],[[\"wraps\",5,null,null,\"36\"]],[[\"too\",5,null,null,\"21.6\"]]],\"widths\":[\"43.2\",\"28.8\",\"28.8\",\"36\",\"21.6\",\"28.8\",\"28.8\",\"36\",\"21.6\"],\"width\":\"43.2\",\"height\":\"144\",\"size\":\"12\",\"lineHeight\":\"16\",\"heights\":null}", "<text class=\"x\" font-family=\"var(--_fm)\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"-39.3\" font-style=\"italic\">Italic</tspan><tspan x=\"50\" y=\"-23.3\" font-style=\"italic\">text</tspan><tspan x=\"50\" y=\"-7.3\" font-style=\"italic\">that</tspan><tspan x=\"50\" y=\"8.7\" font-style=\"italic\">wraps</tspan><tspan x=\"50\" y=\"24.7\">and</tspan><tspan x=\"50\" y=\"40.7\" font-weight=\"var(--_w)\">bold</tspan><tspan x=\"50\" y=\"56.7\" font-weight=\"var(--_w)\">that</tspan><tspan x=\"50\" y=\"72.7\" font-weight=\"var(--_w)\">wraps</tspan><tspan x=\"50\" y=\"88.7\" font-weight=\"var(--_w)\">too</tspan></text>", "<text font-family=\"var(--_fm)\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"-59.8\" font-style=\"italic\">Italic</tspan><tspan x=\"0\" y=\"-43.8\" font-style=\"italic\">text</tspan><tspan x=\"0\" y=\"-27.8\" font-style=\"italic\">that</tspan><tspan x=\"0\" y=\"-11.8\" font-style=\"italic\">wraps</tspan><tspan x=\"0\" y=\"4.2\">and</tspan><tspan x=\"0\" y=\"20.2\" font-weight=\"var(--_w)\">bold</tspan><tspan x=\"0\" y=\"36.2\" font-weight=\"var(--_w)\">that</tspan><tspan x=\"0\" y=\"52.2\" font-weight=\"var(--_w)\">wraps</tspan><tspan x=\"0\" y=\"68.2\" font-weight=\"var(--_w)\">too</tspan></text>", "{\"lines\":[[[\"too\",5,null,null,\"21.6\"]]],\"widths\":[\"21.6\"],\"width\":\"21.6\",\"height\":\"16\",\"size\":\"12\",\"lineHeight\":\"16\",\"heights\":null}", "136", "4", "{\"lines\":[[[\"Italic\",6,null,null,\"43.2\"]],[[\"text\",6,null,null,\"28.8\"]],[[\"that\",6,null,null,\"28.8\"]],[[\"wraps\",6,null,null,\"36\"]],[[\"and\",4,null,null,\"21.6\"]],[[\"bold\",5,null,null,\"28.8\"]],[[\"that\",5,null,null,\"28.8\"]],[[\"wraps\",5,null,null,\"36\"]],[[\"too\",5,null,null,\"21.6\"]]],\"widths\":[\"43.2\",\"28.8\",\"28.8\",\"36\",\"21.6\",\"28.8\",\"28.8\",\"36\",\"21.6\"],\"width\":\"43.2\",\"height\":\"144\",\"size\":\"12\",\"lineHeight\":\"16\",\"heights\":null}"},
	{"tab\there <b>x</b>", false, 16, 400, 0, false, " fill=\"red\" style=\"fill:blue;opacity:0.5\"", "{\"lines\":[[[\"tab\\there \",0,null,null,\"58.704\"],[\"x\",1,null,null,\"8.896\"]]],\"widths\":[\"67.6\"],\"width\":\"67.6\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "<text fill=\"red\" style=\"fill:blue;opacity:0.5\" text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"50\" y=\"26.1\">tab\there </tspan><tspan font-weight=\"var(--_w)\">x</tspan></text>", "<text text-anchor=\"middle\" xml:space=\"preserve\"><tspan x=\"0\" y=\"5.6\">tab\there </tspan><tspan font-weight=\"var(--_w)\">x</tspan></text>", "{\"lines\":[[[\"tab\\there \",0,null,null,\"58.704\"],[\"x\",1,null,null,\"8.896\"]]],\"widths\":[\"67.6\"],\"width\":\"67.6\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}", "12", "0", "{\"lines\":[[[\"tab\\there \",0,null,null,\"58.704\"],[\"x\",1,null,null,\"8.896\"]]],\"widths\":[\"67.6\"],\"width\":\"67.6\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}"},
}

@(private = "file")
test_icons :: proc(data: rawptr, name: string) -> (string, bool) {
	switch name {
	case "fa:fa-user":
		return `<path d="u"/>`, true
	case "fab:fa-github":
		return `<g id="gh"/>`, true
	}
	return "", false
}

@(private = "file")
test_math :: proc(data: rawptr, tex: string, size: f64) -> (Math_Markup, bool) {
	switch tex {
	case "bad":
		return {}, false
	case "html":
		return {markup = "<i>h</i>", html = true, width = 20, height = 30}, true
	case "zero":
		return {markup = "<g/>", width = 0, height = 5}, true
	}
	n := f64(utf16_len(tex))
	return {markup = strings.concatenate({"<g>", tex, "</g>"}), width = n * 7.5, height = size * 1.2 + (n > 3 ? 20 : 0)}, true
}

@(private = "file")
dump_label :: proc(l: Label) -> string {
	b := strings.builder_make()
	strings.write_string(&b, `{"lines":[`)
	for line, i in l.lines {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, '[')
		for s, k in line {
			if k > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_byte(&b, '[')
			strings.write_string(&b, json_quote(s.text))
			strings.write_byte(&b, ',')
			strings.write_int(&b, int(transmute(u8)s.style))
			strings.write_byte(&b, ',')
			if icon, ok := s.icon.?; ok {
				strings.write_string(&b, json_quote(icon))
			} else {
				strings.write_string(&b, "null")
			}
			strings.write_byte(&b, ',')
			if m, ok := s.math.?; ok {
				strings.write_string(&b, json_quote(strings.concatenate({m.html ? "h:" : "s:", m.markup})))
			} else {
				strings.write_string(&b, "null")
			}
			strings.write_byte(&b, ',')
			strings.write_string(&b, json_quote(js_number(s.width)))
			strings.write_byte(&b, ']')
		}
		strings.write_byte(&b, ']')
	}
	strings.write_string(&b, `],"widths":[`)
	for w, i in l.widths {
		if i > 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_string(&b, json_quote(js_number(w)))
	}
	strings.write_string(&b, `],"width":`)
	strings.write_string(&b, json_quote(js_number(l.width)))
	strings.write_string(&b, `,"height":`)
	strings.write_string(&b, json_quote(js_number(l.height)))
	strings.write_string(&b, `,"size":`)
	strings.write_string(&b, json_quote(js_number(l.size)))
	strings.write_string(&b, `,"lineHeight":`)
	strings.write_string(&b, json_quote(js_number(l.line_height)))
	strings.write_string(&b, `,"heights":`)
	if len(l.heights) == 0 {
		strings.write_string(&b, "null")
	} else {
		strings.write_byte(&b, '[')
		for h, i in l.heights {
			if i > 0 {
				strings.write_byte(&b, ',')
			}
			strings.write_string(&b, json_quote(js_number(h)))
		}
		strings.write_byte(&b, ']')
	}
	strings.write_byte(&b, '}')
	return strings.to_string(b)
}

@(private = "file")
run_label_case :: proc(t: ^testing.T, c: $T) {
	icons := Icon_Resolver{resolve = test_icons}
	with_icons(icons)
	label := layout_label(c.raw, c.markdown, METRICS_MEASURER, c.size, c.max_width, transmute(Style)c.base)
	got := dump_label(label)
	testing.expectf(t, got == c.label, "%q\n  got  %s\n  want %s", c.raw, got, c.label)
	svg := label_svg(label, 50, 20.5, c.attrs, icons)
	testing.expectf(t, svg == c.svg, "%q svg\n  got  %s\n  want %s", c.raw, svg, c.svg)
	testing.expect_value(t, label_svg(label, 0, 0, ""), c.bare)
	if len(label.lines) > 0 {
		last := len(label.lines) - 1
		testing.expect_value(t, dump_label(label_line(label, last)), c.line)
		testing.expect_value(t, js_number(line_middle(label, last)), c.middle)
		testing.expect_value(t, js_number(f64(transmute(u8)shared_style(label))), c.shared)
		testing.expect_value(t, dump_label(with_heights(label)), c.heights)
	}
}

@(test)
test_layout_label :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	for c in LABEL_CASES {
		if c.math {
			with_math(Math_Resolver{typeset = test_math})
			run_label_case(t, c)
		} else {
			run_label_case(t, c)
		}
	}
	// Titles stay plain text while math is on, and math is on again after the title.
	with_math(Math_Resolver{typeset = test_math})
	got := dump_label(title_label("$$x$$ title", METRICS_MEASURER, 16, 200))
	testing.expect_value(t, got, "{\"lines\":[[[\"$$x$$ title\",1,null,null,\"77.376\"]]],\"widths\":[\"77.376\"],\"width\":\"77.376\",\"height\":\"24\",\"size\":\"16\",\"lineHeight\":\"24\",\"heights\":null}")
	testing.expect(t, math_active())
	free_all(context.temp_allocator)
}

@(test)
test_label_linear_time :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	// Many pieces without width wrap in linear time (the upstream test allows a second).
	for hint in ([]string{"\u00ad", "\u200b"}) {
		text := strings.concatenate({strings.repeat("a", 22), strings.repeat(strings.concatenate({"\u0300", hint}), 24000), "i xx"})
		start := time.tick_now()
		layout_label(text, false, METRICS_MEASURER, 16, 200)
		testing.expect(t, time.tick_since(start) < time.Second)
	}
	free_all(context.temp_allocator)
}

// The table of named entities is sorted, so that its binary search finds each name.
@(test)
test_named_entities :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator
	testing.expect_value(t, decode_entities("&amp;&AMP;&omega;&Omega;&VerticalLine;&sigmaf;&nope;"), "&&ωΩ|ς&nope;")
}
