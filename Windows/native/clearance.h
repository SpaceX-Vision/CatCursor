#pragma once
// Pointer-clearance constraint for the Windows overlay sprite:
//  * the sprite silhouette (alpha >= 16 pixels) stays at least `radius` px away
//    from the pointer hotspot (Euclidean distance), and
//  * the silhouette top stays at or below `minTop` (screen-space horizontal line).
// A constraint-satisfying anchor is returned unchanged, so the function is
// idempotent and safe to call again on the displayed position.
#include <cmath>
#include <cstddef>

struct ClearPoint {
    float x, y;  // silhouette boundary pixel centre relative to the sprite anchor
};

inline void constrainAnchor(double pointerX, double pointerY, double& ax, double& ay,
                            const ClearPoint* edge, std::size_t count, double top, double radius,
                            double minTop) {
    double dx = ax - pointerX, dy = ay - pointerY;
    double len = std::hypot(dx, dy);
    double ux = 0, uy = 1;
    if (len > 1e-6) {
        ux = dx / len;
        uy = dy / len;
    }
    // Push out along the current pointer->anchor direction until every silhouette
    // point is outside the circle of `radius` around the pointer.
    double lam = len;
    const double r2 = radius * radius;
    for (std::size_t i = 0; i < count; ++i) {
        double qx = edge[i].x, qy = edge[i].y;
        double b = ux * qx + uy * qy;
        double perp2 = qx * qx + qy * qy - b * b;
        if (perp2 >= r2) continue;
        double root = -b + std::sqrt(r2 - perp2);
        if (root > lam) lam = root;
    }
    ax = pointerX + ux * lam;
    ay = pointerY + uy * lam;

    // Keep the sprite below the screen-top strip. If moving straight down is not
    // enough to clear the circle, slide sideways on the side the sprite is on.
    if (ay + top < minTop) {
        ay = minTop - top;
        double sy = ay - pointerY;
        double side = ax - pointerX >= 0 ? 1.0 : -1.0;
        double need = std::fabs(ax - pointerX);
        for (std::size_t i = 0; i < count; ++i) {
            double qx = edge[i].x, qy = edge[i].y;
            double yy = sy + qy;
            double rem = r2 - yy * yy;
            if (rem <= 0) continue;
            double r = std::sqrt(rem);
            double req = side > 0 ? -qx + r : qx + r;
            if (req > need) need = req;
        }
        ax = pointerX + side * need;
    }
}