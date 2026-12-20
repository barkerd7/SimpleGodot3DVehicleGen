// VGNative: native (C++) kernels for the vehicle generator, as a GDExtension.
//
// Written directly against Godot's C interface (gdextension_interface.h,
// dumped from the engine with --dump-gdextension-interface), so it needs no
// third-party bindings: build it with native/build.bat (MSVC).
//
// Exposed to scripts as static methods of the class VGNative. GDScript calls
// them through ClassDB.class_call_static() so that the project still runs
// (with the GDScript fallback) where the library is not built.
//
//   VGNative.section_core(params: PackedFloat64Array) -> PackedVector2Array
//       The curve part of VGBodyShape._compute_section(): lower side
//       (superellipse flank, arch cut, feature-line resampling), upper side
//       (Hermite + shoulder superellipse) and crown (monotone Hermite), plus
//       the hood-crease row snap. Mirrors the GDScript arithmetic, including
//       where Godot rounds to 32-bit (Vector2, PackedFloat32Array), so both
//       paths give the same rows. Layout of params: see VGBodyShape.

#include "gdextension_interface.h"

#include <cmath>
#include <cstdint>
#include <vector>

namespace {

GDExtensionInterfaceStringNameNewWithLatin1Chars sn_new = nullptr;
GDExtensionInterfaceStringNewWithLatin1Chars str_new = nullptr;
GDExtensionInterfaceClassdbRegisterExtensionClass6 reg_class = nullptr;
GDExtensionInterfaceClassdbRegisterExtensionClassMethod reg_method = nullptr;
GDExtensionInterfaceClassdbUnregisterExtensionClass unreg_class = nullptr;
GDExtensionTypeFromVariantConstructorFunc f64_from_variant = nullptr;
GDExtensionVariantFromTypeConstructorFunc variant_from_v2 = nullptr;
GDExtensionPtrConstructor v2_ctor = nullptr;
GDExtensionPtrDestructor v2_dtor = nullptr;
GDExtensionPtrDestructor f64_dtor = nullptr;
GDExtensionPtrBuiltInMethod f64_size = nullptr;
GDExtensionPtrBuiltInMethod v2_resize = nullptr;
GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst f64_at = nullptr;
GDExtensionInterfacePackedVector2ArrayOperatorIndex v2_at = nullptr;
GDExtensionClassLibraryPtr library = nullptr;

// Opaque storage for Godot builtins (sizes from extension_api.json, float_64).
struct StringNameBox { alignas(8) uint8_t data[8]; };
struct PackedBox { alignas(8) uint8_t data[16]; };

StringNameBox make_sn(const char *s) {
	StringNameBox b{};
	sn_new(&b, s, 1);
	return b;
}

StringNameBox sn_class, sn_parent, sn_section_core, sn_params;
StringNameBox sn_empty;
StringNameBox str_empty; // a String (8 bytes, like StringName)

// ------------------------------------------------------------ maths
// Godot's Vector2 is 32-bit (real_t = float); GDScript scalars are 64-bit.

struct V2 { float x, y; };

inline V2 v2(double x, double y) { return V2{ (float)x, (float)y }; }
inline V2 lerp2(V2 a, V2 b, double w) {
	float t = (float)w;
	return V2{ a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t };
}
inline float dist2(V2 a, V2 b) {
	float dx = a.x - b.x, dy = a.y - b.y;
	return std::sqrt(dx * dx + dy * dy);
}
inline V2 norm2(V2 a) {
	float l = a.x * a.x + a.y * a.y;
	if (l != 0.0f) {
		l = std::sqrt(l);
		a.x /= l;
		a.y /= l;
	}
	return a;
}
inline V2 mul2(V2 a, double s) { float f = (float)s; return V2{ a.x * f, a.y * f }; }
inline V2 add2(V2 a, V2 b) { return V2{ a.x + b.x, a.y + b.y }; }
inline V2 sub2(V2 a, V2 b) { return V2{ a.x - b.x, a.y - b.y }; }
inline double clampd(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline double lerpd(double a, double b, double t) { return a + (b - a) * t; }
inline bool equal_approx(double a, double b) {
	if (a == b) {
		return true;
	}
	double tol = 0.00001 * std::fabs(a);
	if (tol < 0.00001) {
		tol = 0.00001;
	}
	return std::fabs(a - b) < tol;
}
// Godot's smoothstep, including its equal-edges case.
inline double smoothstepd(double from, double to, double s) {
	if (equal_approx(from, to)) {
		if (from <= to) {
			return s <= from ? 0.0 : 1.0;
		}
		return s <= to ? 1.0 : 0.0;
	}
	double t = clampd((s - from) / (to - from), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

double poly_len(const std::vector<V2> &p) {
	double l = 0.0;
	for (size_t k = 1; k < p.size(); k++) {
		l += (double)dist2(p[k], p[k - 1]);
	}
	return l;
}

V2 at_length(const std::vector<V2> &p, double d) {
	double acc = 0.0;
	for (size_t k = 1; k < p.size(); k++) {
		double seg = (double)dist2(p[k], p[k - 1]);
		if (acc + seg >= d) {
			double t = (d - acc) / (seg > 1e-9 ? seg : 1e-9);
			return lerp2(p[k - 1], p[k], clampd(t, 0.0, 1.0));
		}
		acc += seg;
	}
	return p.back();
}

std::vector<V2> hermite(V2 p0, V2 t0, V2 p1, V2 t1, int n) {
	std::vector<V2> o;
	o.reserve(n + 1);
	for (int k = 0; k <= n; k++) {
		double t = (double)k / (double)n;
		double tt2 = t * t, tt3 = tt2 * t;
		double h00 = 2.0 * tt3 - 3.0 * tt2 + 1.0;
		double h10 = tt3 - 2.0 * tt2 + t;
		double h01 = -2.0 * tt3 + 3.0 * tt2;
		double h11 = tt3 - tt2;
		o.push_back(add2(add2(add2(mul2(p0, h00), mul2(t0, h10)), mul2(p1, h01)), mul2(t1, h11)));
	}
	return o;
}

std::vector<V2> cut_from_z(const std::vector<V2> &p, double z) {
	for (size_t k = 1; k < p.size(); k++) {
		if ((double)p[k].y >= z) {
			V2 a = p[k - 1], b = p[k];
			double den = (double)b.y - (double)a.y;
			double t = clampd((z - (double)a.y) / (den > 1e-9 ? den : 1e-9), 0.0, 1.0);
			std::vector<V2> o;
			o.reserve(p.size() - k + 1);
			o.push_back(lerp2(a, b, t));
			for (size_t m = k; m < p.size(); m++) {
				o.push_back(p[m]);
			}
			return o;
		}
	}
	return p;
}

struct Line { double z, w, width, sharpness, kind, depth; }; // kind: 0 ridge, 1 shoulder, 2 scallop

void resample_lines(const std::vector<V2> &p, int count, const std::vector<Line> &lines, std::vector<V2> &out) {
	if (lines.empty()) {
		double total = poly_len(p);
		for (int k = 0; k < count; k++) {
			out.push_back(at_length(p, total * (double)k / (double)(count - 1)));
		}
		return;
	}
	std::vector<float> cum; // PackedFloat32Array in GDScript
	cum.reserve(p.size());
	cum.push_back(0.0f);
	for (size_t k = 1; k < p.size(); k++) {
		double zm = ((double)p[k].y + (double)p[k - 1].y) * 0.5;
		double dens = 1.0;
		for (const Line &e : lines) {
			double u = (zm - e.z) / (e.width * 0.8);
			dens += e.w * (0.6 + 2.4 * e.sharpness) * std::exp(-u * u);
		}
		cum.push_back((float)((double)cum[k - 1] + (double)dist2(p[k], p[k - 1]) * dens));
	}
	double total = (double)cum.back();
	size_t seg = 1;
	for (int k2 = 0; k2 < count; k2++) {
		double target = total * (double)k2 / (double)(count - 1);
		while (seg < p.size() - 1 && (double)cum[seg] < target) {
			seg++;
		}
		double den = (double)cum[seg] - (double)cum[seg - 1];
		double t = clampd((target - (double)cum[seg - 1]) / (den > 1e-9 ? den : 1e-9), 0.0, 1.0);
		out.push_back(lerp2(p[seg - 1], p[seg], t));
	}
}

double crown_z_at(const std::vector<V2> &c, double x) {
	for (size_t k = 1; k < c.size(); k++) {
		if ((double)c[k].x <= x) {
			V2 a = c[k - 1], b = c[k];
			double den = (double)a.x - (double)b.x;
			double t = clampd(((double)a.x - x) / (den > 1e-6 ? den : 1e-6), 0.0, 1.0);
			return lerpd((double)a.y, (double)b.y, t);
		}
	}
	return (double)c.back().y;
}

double line_offset(const std::vector<Line> &lines, double z, bool lower, double up_w) {
	double off = 0.0;
	for (const Line &e : lines) {
		double u = (z - e.z) / e.width;
		double lw = e.w;
		double sh = e.sharpness;
		int kind = (int)e.kind;
		if (kind == 0) {
			if (lower) {
				off += e.depth * lw * lerpd(std::exp(-u * u), std::exp(-2.2 * std::fabs(u)), sh);
			}
		} else if (kind == 1) {
			double k = lerpd(1.5, 7.0, sh);
			double step = 0.5 + 0.5 * std::tanh(u * k);
			double ridge = lower ? lerpd(std::exp(-u * u), std::exp(-2.2 * std::fabs(u)), sh) * 0.35 : 0.0;
			off += e.depth * lw * (ridge - step * (lower ? 1.0 : up_w));
		} else if (kind == 2) {
			if (lower) {
				double hu = u > 0.0 ? std::exp(-std::pow(u * lerpd(1.5, 6.0, sh), 2.0)) : std::exp(-std::pow(u / 2.5, 2.0));
				off -= e.depth * lw * hu;
			}
		}
	}
	return off;
}

struct Arch { double s, z, r, rz, n; };

double arch_distance(const Arch &a, double s, double z) {
	double rx = a.r;
	double u = std::fabs(s - a.s) / rx;
	double dz = z - a.z;
	if (dz <= 0.0) {
		return (u - 1.0) * rx;
	}
	double v = dz / a.rz;
	return (std::pow(std::pow(u, a.n) + std::pow(v, a.n), 1.0 / a.n) - 1.0) * rx;
}

double arch_flare_at(const std::vector<Arch> &arches, double amt, double zone, double s, double z) {
	if (amt <= 0.0) {
		return 0.0;
	}
	double best = 0.0;
	for (const Arch &a : arches) {
		double d = arch_distance(a, s, z);
		if (d > -0.01 && d < zone) {
			double f = 1.0 - smoothstepd(0.0, zone, d);
			best = best > f ? best : f;
		}
	}
	return best * amt;
}

const double PI_D = 3.14159265358979323846;

std::vector<V2> section_core(const double *P, int64_t n) {
	std::vector<V2> out;
	if (n < 22) {
		return out;
	}
	const double flat = P[0], w_lo = P[1], w_max = P[2], w_belt = P[3], z_lo = P[4], z_bulge = P[5], z_belt = P[6];
	const double za = P[7], w_g = P[8], z_gs = P[9], z_top = P[10];
	double sharp = P[11];
	const double hw = P[12];
	const bool crease_on = P[13] > 0.5;
	const double glass_frame = P[14], crease_pos = P[15], crease_sharp = P[16];
	const int N_LOWER = (int)P[17], ROWS = (int)P[18], N_CROWN_INNER = (int)P[19], ROW_CROWN_GLASS_LO = (int)P[20];
	const int n_lines = (int)P[21];
	const int64_t post = 22 + (int64_t)n_lines * 6;
	if (n < post + 19) {
		return out;
	}
	std::vector<Line> lines;
	for (int i = 0; i < n_lines; i++) {
		const double *L = P + 22 + i * 6;
		lines.push_back(Line{ L[0], L[1], L[2], L[3], L[4], L[5] });
	}
	out.reserve(ROWS);

	// Lower curve P0 -> P1 -> P2.
	std::vector<V2> dense;
	const int nd = 32;
	dense.reserve(nd * 2 + 1);
	const double n_lo = lerpd(2.0, 5.0, flat);
	const double p_up = lerpd(2.0, 4.5, flat);
	for (int k = 0; k <= nd; k++) {
		double t = (double)k / (double)nd;
		double a = t * PI_D * 0.5;
		double cx = std::pow(std::sin(a), 2.0 / n_lo);
		double cz = 1.0 - std::pow(std::cos(a), 2.0 / n_lo);
		dense.push_back(v2(w_lo + (w_max - w_lo) * cx, z_lo + (z_bulge - z_lo) * cz));
	}
	for (int k = 1; k <= nd; k++) {
		double t = (double)k / (double)nd;
		dense.push_back(v2(w_max - (w_max - w_belt) * std::pow(t, p_up), z_bulge + (z_belt - z_bulge) * t));
	}
	if (za > z_lo) {
		double z_start = za < z_belt - 0.06 ? za : z_belt - 0.06;
		dense = cut_from_z(dense, z_start);
	}
	resample_lines(dense, N_LOWER + 1, lines, out);

	// Upper side P2 -> P3.
	V2 p2 = v2(w_belt, z_belt);
	V2 p3 = v2(w_g, z_gs);
	double g = smoothstepd(0.06, 0.20, z_gs - z_belt);
	V2 chord = sub2(p3, p2);
	double k_len = (double)std::sqrt(chord.x * chord.x + chord.y * chord.y);
	V2 t2 = mul2(norm2(lerp2(V2{ 0.0f, 1.0f }, norm2(chord), g)), k_len);
	V2 t3 = mul2(norm2(lerp2(V2{ -1.0f, 0.0f }, norm2(chord), g)), k_len);
	std::vector<V2> upper = hermite(p2, t2, p3, t3, 24);
	sharp *= 1.0 - g;
	if (sharp > 0.001) {
		double n_se = lerpd(2.0, 7.0, sharp);
		double w = sharp * 1.5 < 1.0 ? sharp * 1.5 : 1.0;
		for (size_t k = 0; k < upper.size(); k++) {
			double a2 = (double)k / (double)(upper.size() - 1) * PI_D * 0.5;
			V2 se = v2((double)p3.x + ((double)p2.x - (double)p3.x) * std::pow(std::cos(a2), 2.0 / n_se),
					(double)p2.y + ((double)p3.y - (double)p2.y) * std::pow(std::sin(a2), 2.0 / n_se));
			upper[k] = lerp2(upper[k], se, w);
		}
	}
	double up_len = poly_len(upper);
	double band = 0.025 < up_len * 0.12 ? 0.025 : up_len * 0.12;
	double frame = glass_frame < up_len * 0.12 ? glass_frame : up_len * 0.12;
	float ud[8];
	ud[0] = (float)band;
	ud[1] = (float)(band + frame);
	double g0 = band + frame, g1 = up_len - frame;
	for (int k = 1; k < 5; k++) {
		ud[1 + k] = (float)lerpd(g0, g1, (double)k / 5.0);
	}
	ud[6] = (float)g1;
	ud[7] = (float)up_len;
	for (int k = 0; k < 8; k++) {
		out.push_back(at_length(upper, (double)ud[k]));
	}

	// Crown P3 -> P4.
	V2 p4 = v2(0.0, z_top);
	V2 crown_dir = norm2(lerp2(V2{ -1.0f, 0.0f }, norm2(chord), g * 0.45));
	double cr_len_est = (double)dist2(p3, p4);
	std::vector<V2> crown = hermite(p3, mul2(mul2(crown_dir, cr_len_est), 0.9), p4, mul2(mul2(V2{ -1.0f, 0.0f }, cr_len_est), 0.9), 32);
	double zmax = (double)crown[0].y;
	double xmin = (double)crown[0].x;
	const double z0 = (double)crown[0].y;
	for (size_t k = 0; k < crown.size(); k++) {
		V2 q = crown[k];
		zmax = clampd(zmax > (double)q.y ? zmax : (double)q.y, z0, z_top);
		xmin = xmin < (double)q.x ? xmin : (double)q.x;
		crown[k] = v2(xmin, zmax);
	}
	double cl = poly_len(crown);
	double cframe = glass_frame * 1.2 < cl * 0.1 ? glass_frame * 1.2 : cl * 0.1;
	out.push_back(at_length(crown, cframe));
	for (int k = 1; k <= N_CROWN_INNER; k++) {
		double t = (double)k / (double)N_CROWN_INNER;
		double tt = 1.0 - std::pow(1.0 - t, 1.35);
		out.push_back(at_length(crown, lerpd(cframe, cl, tt)));
	}
	if ((int)out.size() != ROWS) {
		return std::vector<V2>(); // layout mismatch: caller falls back to GDScript
	}
	out[ROWS - 1] = V2{ 0.0f, out[ROWS - 1].y };
	if (crease_on) {
		double yc = crease_pos * w_g;
		double half_gap = lerpd(0.05, 0.012, crease_sharp);
		int r_in = -1;
		double best = INFINITY;
		for (int r = ROW_CROWN_GLASS_LO; r < ROWS - 2; r++) {
			double dd = std::fabs((double)out[r].x - yc);
			if (dd < best) {
				best = dd;
				r_in = r;
			}
		}
		if (r_in > 0) {
			double xa = lerpd((double)out[r_in].x, yc + half_gap, hw);
			double xb = lerpd((double)out[r_in + 1].x, yc - half_gap, hw);
			if (xa < (double)out[r_in - 1].x && xb > (double)out[r_in + 2].x && xb < xa) {
				out[r_in] = v2(xa, crown_z_at(crown, xa));
				out[r_in + 1] = v2(xb, crown_z_at(crown, xb));
			}
		}
	}

	// Hood bulge and crease, plan-view rounding, feature lines, swell bulge,
	// bumper band, fender flares and the rolled arch lip.
	const double *Q = P + post;
	const bool do_hood = Q[0] > 0.5;
	const double lw_h = Q[1], sw = Q[2], hood_bulge = Q[3], crease_depth = Q[4];
	const double pf = Q[5], bump = Q[6], z_bump_top = Q[7], z_sw = Q[8], bulge = Q[9], bumper_protrusion = Q[10];
	const double flare_amt = Q[11], flare_zone = Q[12], s = Q[13], arch_lip = Q[14], arch0_z = Q[15];
	const int ROW_P3 = (int)Q[16], ROW_BELT = (int)Q[17], n_arches = (int)Q[18];
	if (n < post + 19 + (int64_t)n_arches * 5) {
		return std::vector<V2>();
	}
	std::vector<Arch> arches;
	for (int i = 0; i < n_arches; i++) {
		const double *A = Q + 19 + i * 5;
		arches.push_back(Arch{ A[0], A[1], A[2], A[3], A[4] });
	}
	if (do_hood) {
		double wg = w_g > 0.05 ? w_g : 0.05;
		for (int r = ROW_P3 + 1; r < ROWS; r++) {
			V2 q2 = out[r];
			double u = clampd((double)q2.x / wg, 0.0, 1.0);
			double dz = hood_bulge * std::pow(1.0 - u * u, 2.0) * lw_h;
			if (crease_on) {
				dz += crease_depth * (1.0 - smoothstepd(crease_pos - sw, crease_pos + sw, u));
			}
			out[r] = v2((double)q2.x, (double)q2.y + dz * hw);
		}
	}
	for (int r = 0; r < ROWS; r++) {
		V2 q = out[r];
		q.x = (float)((double)q.x * pf);
		if (r <= ROW_P3) {
			double up_w = r <= ROW_BELT ? 1.0 : 1.0 - (double)(r - ROW_BELT) / (double)(ROW_P3 - ROW_BELT);
			q.x = (float)((double)q.x + line_offset(lines, (double)q.y, r <= ROW_BELT, up_w));
		}
		if (r <= ROW_BELT) {
			if (bulge > 0.0) {
				double qy = (double)q.y;
				double v = qy > z_sw ? 1.0 - smoothstepd(z_sw, z_belt, qy) : lerpd(0.6, 1.0, smoothstepd(z_lo, z_sw, qy));
				q.x = (float)((double)q.x + bulge * v);
			}
			if (bump > 0.0) {
				q.x = (float)((double)q.x + bumper_protrusion * bump * (1.0 - smoothstepd(z_bump_top - 0.03, z_bump_top + 0.01, (double)q.y)));
			}
			q.x = (float)((double)q.x + arch_flare_at(arches, flare_amt, flare_zone, s, (double)q.y));
			if (za > z_lo && r <= 1 && arch_lip > 0.0) {
				q.x = (float)((double)q.x - arch_lip * (r == 0 ? 1.0 : 0.3) * smoothstepd(arch0_z, arch0_z + 0.08, za));
			}
		}
		out[r] = q;
	}
	return out;
}

// ------------------------------------------------------------ binding glue

void write_v2_array(GDExtensionTypePtr arr, const std::vector<V2> &rows) {
	int64_t n = (int64_t)rows.size();
	const GDExtensionConstTypePtr args[1] = { &n };
	int64_t ret = 0;
	v2_resize(arr, args, &ret, 1);
	for (int64_t i = 0; i < n; i++) {
		float *dst = (float *)v2_at(arr, i);
		dst[0] = rows[(size_t)i].x;
		dst[1] = rows[(size_t)i].y;
	}
}

std::vector<V2> run_section_core(GDExtensionConstTypePtr f64_array) {
	int64_t n = 0;
	f64_size((GDExtensionTypePtr)f64_array, nullptr, &n, 0);
	if (n <= 0) {
		return std::vector<V2>();
	}
	return section_core(f64_at(f64_array, 0), n);
}

void section_core_call(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *p_args, GDExtensionInt p_argc, GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
	if (p_argc < 1) {
		r_error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		r_error->expected = 1;
		return;
	}
	PackedBox params;
	f64_from_variant(&params, (GDExtensionVariantPtr)p_args[0]);
	std::vector<V2> rows = run_section_core(&params);
	f64_dtor(&params);
	PackedBox result;
	v2_ctor(&result, nullptr);
	write_v2_array(&result, rows);
	variant_from_v2(r_return, &result);
	v2_dtor(&result);
	r_error->error = GDEXTENSION_CALL_OK;
}

void section_core_ptrcall(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *p_args, GDExtensionTypePtr r_ret) {
	write_v2_array(r_ret, run_section_core(p_args[0]));
}

void free_instance(void *, GDExtensionClassInstancePtr) {}

void initialize(void *, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	sn_class = make_sn("VGNative");
	sn_parent = make_sn("Object");
	sn_section_core = make_sn("section_core");
	sn_params = make_sn("params");

	GDExtensionClassCreationInfo6 info = {};
	info.is_abstract = 1;
	info.is_exposed = 1;
	info.free_instance_func = free_instance;
	reg_class(library, &sn_class, &sn_parent, &info);

	sn_empty = make_sn("");
	str_new(&str_empty, "");
	GDExtensionPropertyInfo ret_info = {};
	ret_info.type = GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY;
	ret_info.name = &sn_empty;
	ret_info.class_name = &sn_empty;
	ret_info.hint = 0;
	ret_info.hint_string = &str_empty;
	ret_info.usage = 6; // PROPERTY_USAGE_DEFAULT
	GDExtensionPropertyInfo arg_info = {};
	arg_info.type = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
	arg_info.name = &sn_params;
	arg_info.class_name = &sn_empty;
	arg_info.hint_string = &str_empty;
	arg_info.usage = 6;
	GDExtensionClassMethodArgumentMetadata arg_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;

	GDExtensionClassMethodInfo m = {};
	m.name = &sn_section_core;
	m.call_func = section_core_call;
	m.ptrcall_func = section_core_ptrcall;
	m.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_STATIC;
	m.has_return_value = 1;
	m.return_value_info = &ret_info;
	m.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	m.argument_count = 1;
	m.arguments_info = &arg_info;
	m.arguments_metadata = &arg_meta;
	reg_method(library, &sn_class, &m);
}

void deinitialize(void *, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE && unreg_class != nullptr) {
		unreg_class(library, &sn_class);
	}
}

} // namespace

extern "C" __declspec(dllexport) GDExtensionBool vg_native_init(GDExtensionInterfaceGetProcAddress gp, GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_init) {
	library = p_library;
	sn_new = (GDExtensionInterfaceStringNameNewWithLatin1Chars)gp("string_name_new_with_latin1_chars");
	str_new = (GDExtensionInterfaceStringNewWithLatin1Chars)gp("string_new_with_latin1_chars");
	reg_class = (GDExtensionInterfaceClassdbRegisterExtensionClass6)gp("classdb_register_extension_class6");
	reg_method = (GDExtensionInterfaceClassdbRegisterExtensionClassMethod)gp("classdb_register_extension_class_method");
	unreg_class = (GDExtensionInterfaceClassdbUnregisterExtensionClass)gp("classdb_unregister_extension_class");
	auto to_type = (GDExtensionInterfaceGetVariantToTypeConstructor)gp("get_variant_to_type_constructor");
	auto from_type = (GDExtensionInterfaceGetVariantFromTypeConstructor)gp("get_variant_from_type_constructor");
	auto get_ctor = (GDExtensionInterfaceVariantGetPtrConstructor)gp("variant_get_ptr_constructor");
	auto get_dtor = (GDExtensionInterfaceVariantGetPtrDestructor)gp("variant_get_ptr_destructor");
	auto get_method = (GDExtensionInterfaceVariantGetPtrBuiltinMethod)gp("variant_get_ptr_builtin_method");
	f64_at = (GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst)gp("packed_float64_array_operator_index_const");
	v2_at = (GDExtensionInterfacePackedVector2ArrayOperatorIndex)gp("packed_vector2_array_operator_index");
	if (!sn_new || !str_new || !reg_class || !reg_method || !to_type || !from_type || !get_ctor || !get_dtor || !get_method || !f64_at || !v2_at) {
		return 0;
	}
	f64_from_variant = to_type(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY);
	variant_from_v2 = from_type(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY);
	v2_ctor = get_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY, 0);
	v2_dtor = get_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY);
	f64_dtor = get_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY);
	StringNameBox sn_size = make_sn("size");
	StringNameBox sn_resize = make_sn("resize");
	f64_size = get_method(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY, &sn_size, 3173160232LL);
	v2_resize = get_method(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY, &sn_resize, 848867239LL);
	if (!f64_from_variant || !variant_from_v2 || !v2_ctor || !v2_dtor || !f64_dtor || !f64_size || !v2_resize) {
		return 0;
	}
	r_init->initialize = initialize;
	r_init->deinitialize = deinitialize;
	r_init->userdata = nullptr;
	r_init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	return 1;
}
