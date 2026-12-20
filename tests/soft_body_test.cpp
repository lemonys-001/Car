#include "../src/soft_body.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
#include <stdexcept>
using namespace flexdrive;

int main() {
    SoftBody b;
    b.add_node({0, 2, 0}, 1); b.add_node({1, 2, 0}, 1);
    b.add_beam(0, 1, 1000, 10, 0.1, 2.0);
    // Internal forces conserve momentum, and the spring pulls a stretched pair together.
    b.nodes[1].position.x = 1.05;
    b.step(0.01, {}, {0, 0, 0});
    assert(b.nodes[0].velocity.x > 0 && b.nodes[1].velocity.x < 0);
    assert(std::abs(b.nodes[0].velocity.x + b.nodes[1].velocity.x) < 1e-10);
    // Permanent strain changes rest length and is not reset by later steps.
    SoftBody plastic;
    plastic.add_node({0,0,0}, 1000); plastic.add_node({1,0,0}, 1000);
    plastic.add_beam(0, 1, 100, 0, 0.05, 1);
    plastic.nodes[1].position.x = 1.3;
    plastic.step(0.1, {}, {0,0,0});
    assert(plastic.beams[0].rest_length > 1.01);
    // Large strain breaks a beam.
    plastic.nodes[1].position.x = 3;
    plastic.step(0.001, {}, {0,0,0});
    assert(plastic.beams[0].broken);
    // A falling node is held above a floor and does not acquire downward speed.
    SoftBody falling; falling.add_node({0,1,0}, 1, 0.1);
    for (int i=0; i<200; ++i) falling.step(0.01, {{{0,1,0}, 0, 0, 0.5}});
    assert(falling.nodes[0].position.y >= 0.1 - 1e-9);
    assert(std::abs(falling.nodes[0].velocity.y) < 1e-9);
    bool threw = false;
    try { falling.step(0.1, {{{0,2,0}, 0}}); } catch (const std::invalid_argument&) { threw = true; }
    assert(threw);
    std::cout << "soft-body tests passed\n";
}
