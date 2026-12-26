#pragma once
// Laser-style cursor artwork. Pure maths (no Win32 types) so the cursor bitmaps
// used by the app and the preview sheet are produced by the exact same code.
#include <algorithm>
#include <cmath>
#include <cstdint>

namespace cursors {

enum Shape { DOT = 0, IBEAM, SIZEWE, SIZENS, SIZENWSE, SIZENESW, SIZEALL, CROSS, NO, HAND, SHAPE_COUNT };

inline double clamp01(double v) { return v < 0 ? 0 : v > 1 ? 1 : v; }

// Distance from a point to a segment.
inline double sdSegment(double px, double py, double ax, double ay, double bx, double by) {
    double vx = bx - ax, vy = by - ay;
    double wx = px - ax, wy = py - ay;
    double t = (vx * wx + vy * wy) / (vx * vx + vy * vy + 1e-12);
    t = t < 0 ? 0 : t > 1 ? 1 : t;
    double dx = wx - t * vx, dy = wy - t * vy;
    return std::sqrt(dx * dx + dy * dy);
}

// Signed distance to a triangle (negative inside).
inline double sdTriangle(double px, double py, double ax, double ay, double bx, double by, double cx, double cy) {
    double e0x = bx - ax, e0y = by - ay, e1x = cx - bx, e1y = cy - by, e2x = ax - cx, e2y = ay - cy;
    double v0x = px - ax, v0y = py - ay, v1x = px - bx, v1y = py - by, v2x = px - cx, v2y = py - cy;
    auto pq = [](double vx, double vy, double ex, double ey, double& qx, double& qy) {
        double t = (vx * ex + vy * ey) / (ex * ex + ey * ey + 1e-12);
        t = t < 0 ? 0 : t > 1 ? 1 : t;
        qx = vx - ex * t;
        qy = vy - ey * t;
    };
    double q0x, q0y, q1x, q1y, q2x, q2y;
    pq(v0x, v0y, e0x, e0y, q0x, q0y);
    pq(v1x, v1y, e1x, e1y, q1x, q1y);
    pq(v2x, v2y, e2x, e2y, q2x, q2y);
    double s = e0x * e2y - e0y * e2x >= 0 ? 1.0 : -1.0;
    double d0 = q0x * q0x + q0y * q0y, s0 = s * (v0x * e0y - v0y * e0x);
    double d1 = q1x * q1x + q1y * q1y, s1 = s * (v1x * e1y - v1y * e1x);
    double d2 = q2x * q2x + q2y * q2y, s2 = s * (v2x * e2y - v2y * e2x);
    // Component-wise min as in the original formula: the smallest distance and the
    // smallest side sign decide inside/outside near corners.
    double d = std::min(d0, std::min(d1, d2));
    double sg = std::min(s0, std::min(s1, s2));
    return -std::sqrt(d) * (sg < 0 ? -1.0 : 1.0);
}

// Body and white-hot centre-line signed distances for one shape, in a 32-unit grid
// centred on the hotspot (x right, y down).
inline void shapeSdf(Shape shape, double x, double y, double& body, double& core) {
    body = 1e9;
    core = 1e9;
    auto B = [&](double d) { if (d < body) body = d; };
    auto C = [&](double d) { if (d < core) core = d; };
    auto cap = [&](double ax, double ay, double bx, double by, double r, double cr) {
        double d = sdSegment(x, y, ax, ay, bx, by);
        B(d - r);
        C(d - cr);
    };
    auto tri = [&](double ax, double ay, double bx, double by, double cx, double cy) {
        B(sdTriangle(x, y, ax, ay, bx, by, cx, cy));
    };
    auto axisArrow = [&](double ux, double uy) {
        auto rx = [&](double a, double b) { return a * ux - b * uy; };
        auto ry = [&](double a, double b) { return a * uy + b * ux; };
        cap(rx(-7.2, 0), ry(-7.2, 0), rx(7.2, 0), ry(7.2, 0), 1.15, 0.5);
        for (double sgn : {1.0, -1.0}) {
            double tx = rx(sgn * 12, 0), ty = ry(sgn * 12, 0);
            double b1x = rx(sgn * 6, -4.4), b1y = ry(sgn * 6, -4.4);
            double b2x = rx(sgn * 6, 4.4), b2y = ry(sgn * 6, 4.4);
            tri(tx, ty, b1x, b1y, b2x, b2y);
            cap(rx(sgn * 11.3, 0), ry(sgn * 11.3, 0), rx(sgn * 7.4, 0), ry(sgn * 7.4, 0), 0.55, 0.55);
        }
    };
    switch (shape) {
    case IBEAM:
        cap(0, -10.5, 0, 10.5, 1.3, 0.55);
        cap(-5.2, -10.5, 5.2, -10.5, 1.3, 0.55);
        cap(-5.2, 10.5, 5.2, 10.5, 1.3, 0.55);
        break;
    case SIZEWE: axisArrow(1, 0); break;
    case SIZENS: axisArrow(0, 1); break;
    case SIZENWSE: axisArrow(0.70710678, 0.70710678); break;
    case SIZENESW: axisArrow(0.70710678, -0.70710678); break;
    case SIZEALL:
        cap(-7, 0, 7, 0, 1.1, 0.45);
        cap(0, -7, 0, 7, 1.1, 0.45);
        for (int k = 0; k < 4; ++k) {
            double ux = k == 0 ? 1 : k == 1 ? -1 : 0;
            double uy = k == 2 ? 1 : k == 3 ? -1 : 0;
            double vx = -uy, vy = ux;
            tri(ux * 12, uy * 12, ux * 6 + vx * 3.8, uy * 6 + vy * 3.8, ux * 6 - vx * 3.8, uy * 6 - vy * 3.8);
            cap(ux * 11.3, uy * 11.3, ux * 7.4, uy * 7.4, 0.55, 0.55);
        }
        break;
    case CROSS:
        cap(-11, 0, 11, 0, 1.0, 0.42);
        cap(0, -11, 0, 11, 1.0, 0.42);
        break;
    case NO: {
        double r = std::hypot(x, y);
        B(std::fabs(r - 9.0) - 1.65);
        C(std::fabs(r - 9.0) - 0.5);
        cap(-5.9, -5.9, 5.9, 5.9, 1.55, 0.5);
        break;
    }
    case HAND: {
        // Simple side-view mouse (link select): oval body, two round ears, pointed snout, thin curled tail.
        double d = sdSegment(x, y, -5.0, 2.6, 2.4, 1.8);
        B(d - 4.2);
        d = sdSegment(x, y, 6.6, 1.4, 6.6, 1.4);
        B(d - 3.5);
        d = sdSegment(x, y, 8.2, 2.0, 11.0, 2.6);
        B(d - 1.7);
        d = sdSegment(x, y, 5.8, -3.4, 5.8, -3.4);
        B(d - 2.6);
        d = sdSegment(x, y, 1.6, -4.0, 1.6, -4.0);
        B(d - 2.5);
        // inner ears
        C(std::fabs(std::hypot(x - 5.8, y + 3.4) - 1.15) - 0.35);
        C(std::fabs(std::hypot(x - 1.6, y + 4.0) - 1.05) - 0.32);
        // tail
        d = sdSegment(x, y, -8.4, 4.0, -11.4, 2.6);
        B(d - 0.95); C(d - 0.42);
        d = sdSegment(x, y, -11.4, 2.6, -12.4, -0.4);
        B(d - 0.95); C(d - 0.42);
        d = sdSegment(x, y, -12.4, -0.4, -11.2, -3.4);
        B(d - 0.95); C(d - 0.42);
        // white-hot spine from back through head to snout
        C(sdSegment(x, y, -5.6, 2.9, 3.6, 2.0) - 0.5);
        C(sdSegment(x, y, 3.6, 2.0, 10.8, 2.7) - 0.45);
        break;
    }
    default: break;
    }
}

// Writes n*n premultiplied BGRA pixels (same layout as the original dot bitmap).
inline void rasterize(Shape shape, int n, uint32_t* out) {
    if (shape == DOT) {
        // Pixel-identical to the original red dot.
        for (int y = 0; y < n; ++y)
            for (int x = 0; x < n; ++x) {
                double r = std::hypot(x - n / 2.0, y - n / 2.0) * 32.0 / n;
                int a = r <= 5 ? 255 : int(std::max(0.0, 12 - r) * 17);
                int w = (r < 1.1 || (r > 3.5 && r <= 5)) ? a : 0;
                out[y * n + x] = (uint32_t(a) << 24) | (uint32_t(a) << 16) | (uint32_t(w) << 8) | uint32_t(w);
            }
        return;
    }
    double px = 32.0 / n;  // one pixel in logical units
    for (int y = 0; y < n; ++y)
        for (int x = 0; x < n; ++x) {
            double lx = (x + 0.5 - n / 2.0) * px, ly = (y + 0.5 - n / 2.0) * px;
            double body, core;
            shapeSdf(shape, lx, ly, body, core);
            double covBody = clamp01(0.5 - body / px);
            double covCore = clamp01(0.5 - core / px);
            double glow = clamp01(1.0 - std::max(body, 0.0) / 7.0) * 0.47;
            double A = std::max(covBody, glow);
            double W = std::min(covCore, A);
            int a = int(std::lround(A * 255)), w = int(std::lround(W * 255));
            out[y * n + x] = (uint32_t(a) << 24) | (uint32_t(a) << 16) | (uint32_t(w) << 8) | uint32_t(w);
        }
}

}  // namespace cursors