#pragma once
#include <algorithm>
#include <cmath>

namespace flexdrive {
// Coefficients are initial tuning values, not measurements of a specific tire.
enum class Surface { DryAsphalt, WetAsphalt, Dirt, Gravel, Grass, Sand, Concrete, Ice };
inline double surface_grip(Surface surface) {
    switch (surface) {
    case Surface::DryAsphalt: return 1.0;
    case Surface::WetAsphalt: return 0.68;
    case Surface::Dirt: return 0.60;
    case Surface::Gravel: return 0.48;
    case Surface::Grass: return 0.40;
    case Surface::Sand: return 0.28;
    case Surface::Concrete: return 0.95;
    case Surface::Ice: return 0.09;
    }
    return 0.0;
}
struct TireForces { double longitudinal, lateral; };
// Smooth elastic response near zero slip; beyond the static limit, the
// combined demand is projected onto a kinetic Coulomb friction circle.
inline TireForces tire_forces(Surface surface, double load, double slip_ratio, double slip_angle) {
    if (!(load > 0.0)) return {0, 0};
    double longitudinal = 4500.0 * slip_ratio;
    double lateral = -3500.0 * std::tan(std::clamp(slip_angle, -1.2, 1.2));
    const double limit = surface_grip(surface) * load;
    const double demand = std::hypot(longitudinal, lateral);
    if (demand > limit && demand > 0.0) {
        const double scale = 0.88 * limit / demand;
        longitudinal *= scale;
        lateral *= scale;
    }
    return {longitudinal, lateral};
}
}
