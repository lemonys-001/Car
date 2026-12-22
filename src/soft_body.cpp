#include "soft_body.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace flexdrive {
namespace {
bool finite(Vec3 v) { return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z); }
}
double dot(Vec3 a, Vec3 b) { return a.x*b.x + a.y*b.y + a.z*b.z; }
double length(Vec3 v) { return std::sqrt(dot(v, v)); }

std::size_t SoftBody::add_node(Vec3 p, double mass, double radius) {
    if (!finite(p) || !std::isfinite(mass) || mass <= 0 || !std::isfinite(radius) || radius < 0)
        throw std::invalid_argument("invalid node");
    nodes.push_back({p, {}, mass, radius});
    return nodes.size() - 1;
}
void SoftBody::add_beam(std::size_t a, std::size_t b, double stiffness, double damping,
                        double yield_strain, double break_strain) {
    if (a >= nodes.size() || b >= nodes.size() || a == b || !std::isfinite(stiffness) || stiffness < 0 ||
        !std::isfinite(damping) || damping < 0 || !std::isfinite(yield_strain) || yield_strain < 0 || yield_strain >= 1 ||
        !std::isfinite(break_strain) || break_strain <= yield_strain)
        throw std::invalid_argument("invalid beam");
    const double len = length(nodes[b].position - nodes[a].position);
    if (len < 1e-9) throw std::invalid_argument("zero-length beam");
    beams.push_back({a, b, len, stiffness, damping, yield_strain, break_strain, len, false});
}
std::vector<BeamFracture> SoftBody::take_fractures() {
    std::vector<BeamFracture> result;
    result.swap(fractures_);
    return result;
}
void SoftBody::step(double dt, const std::vector<Plane>& planes, Vec3 gravity, double max_substep) {
    if (!std::isfinite(dt) || dt < 0 || dt > 1 || !finite(gravity) ||
        !std::isfinite(max_substep) || max_substep < 1e-6 || max_substep > 1)
        throw std::invalid_argument("invalid timestep");
    for (const auto& p : planes) {
        if (!finite(p.normal) || std::abs(length(p.normal)-1) > 1e-6 || !std::isfinite(p.offset) ||
            !std::isfinite(p.restitution) || p.restitution < 0 || p.restitution > 1 ||
            !std::isfinite(p.friction) || p.friction < 0 || p.friction > 1)
            throw std::invalid_argument("invalid collision plane");
    }
    if (dt == 0) return;
    const int count = static_cast<int>(std::ceil(dt / max_substep));
    const double h = dt / count;
    force_scratch_.resize(nodes.size());
    auto& forces = force_scratch_;
    for (int s = 0; s < count; ++s) {
        for (std::size_t i = 0; i < nodes.size(); ++i) forces[i] = gravity * nodes[i].mass;
        for (std::size_t beam_index=0; beam_index<beams.size(); ++beam_index) {
            auto& beam=beams[beam_index];
            if (beam.broken) continue;
            auto& a = nodes[beam.a]; auto& b = nodes[beam.b];
            const Vec3 delta = b.position - a.position;
            const double len = length(delta);
            if (len < 1e-9) continue;
            const double original_strain=(len - beam.original_length) / beam.original_length;
            if (std::abs(original_strain) > beam.break_strain) {
                beam.broken = true;
                fractures_.push_back({beam_index, beam.a, beam.b, a.position, b.position,
                                      a.velocity, b.velocity, original_strain});
                continue;
            }
            const double strain = (len - beam.rest_length) / beam.rest_length;
            if (std::abs(strain) > beam.yield_strain) {
                // Relax rest length toward the yield boundary, preserving plastic deformation.
                const double target = len / (1.0 + std::copysign(beam.yield_strain, strain));
                beam.rest_length += (target - beam.rest_length) * std::min(1.0, h * 20.0);
            }
            const Vec3 axis = delta * (1.0 / len);
            const double speed = dot(b.velocity - a.velocity, axis);
            const Vec3 force = axis * (beam.stiffness * (len - beam.rest_length) + beam.damping * speed);
            forces[beam.a] += force;
            forces[beam.b] += force * -1.0;
        }
        for (std::size_t i = 0; i < nodes.size(); ++i) {
            auto& n = nodes[i];
            n.velocity += forces[i] * (h / n.mass);
            n.position += n.velocity * h;
            for (const auto& p : planes) {
                const double penetration = p.offset + n.radius - dot(p.normal, n.position);
                if (penetration <= 0) continue;
                n.position += p.normal * penetration;
                const double normal_speed = dot(n.velocity, p.normal);
                if (normal_speed < 0) {
                    const Vec3 tangent = n.velocity - p.normal * normal_speed;
                    // Coulomb impulse, clamped so friction never reverses the tangent.
                    const double tangent_speed = length(tangent);
                    const double normal_delta = -(1 + p.restitution) * normal_speed;
                    const double scale = tangent_speed > 1e-12
                        ? std::max(0.0, 1.0 - p.friction * normal_delta / tangent_speed) : 0.0;
                    n.velocity = tangent * scale + p.normal * (-p.restitution * normal_speed);
                }
            }
        }
    }
}
} // namespace flexdrive
