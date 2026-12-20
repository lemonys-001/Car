#pragma once

#include <cstddef>
#include <vector>

namespace flexdrive {

struct Vec3 {
    double x = 0, y = 0, z = 0;
    Vec3 operator+(Vec3 v) const { return {x + v.x, y + v.y, z + v.z}; }
    Vec3 operator-(Vec3 v) const { return {x - v.x, y - v.y, z - v.z}; }
    Vec3 operator*(double s) const { return {x * s, y * s, z * s}; }
    Vec3& operator+=(Vec3 v) { x += v.x; y += v.y; z += v.z; return *this; }
};
double dot(Vec3 a, Vec3 b);
double length(Vec3 v);

struct Node {
    Vec3 position;
    Vec3 velocity;
    double mass = 1.0;
    double radius = 0.1;
};

struct Beam {
    std::size_t a, b;
    double rest_length;
    double stiffness;
    double damping;
    // Strain, relative to the current rest length, at which permanent deformation begins.
    double yield_strain;
    // Strain, relative to the original length, at which the beam fails.
    double break_strain;
    double original_length;
    bool broken = false;
};

// Plane equation dot(normal, position) >= offset. Normal must be unit length.
struct Plane {
    Vec3 normal;
    double offset;
    double restitution = 0.05;
    double friction = 0.5;
};

class SoftBody {
    std::vector<Vec3> force_scratch_;
public:
    std::vector<Node> nodes;
    std::vector<Beam> beams;
    std::size_t add_node(Vec3 position, double mass, double radius = 0.1);
    void add_beam(std::size_t a, std::size_t b, double stiffness, double damping,
                  double yield_strain, double break_strain);
    // Semi-implicit Euler with bounded fixed substeps. Throws for invalid input.
    void step(double dt, const std::vector<Plane>& planes,
              Vec3 gravity = {0, -9.81, 0}, double max_substep = 1.0 / 1000.0);
};

} // namespace flexdrive
