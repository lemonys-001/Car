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
    // Large strain breaks a beam and records the state at that exact
    // substep. Later steps do not duplicate the event.
    assert(plastic.take_fractures().empty());
    plastic.nodes[1].position.x = 3;
    plastic.nodes[0].velocity = {1, 2, 3};
    plastic.nodes[1].velocity = {4, 5, 6};
    const Vec3 position_a=plastic.nodes[0].position;
    plastic.step(0.001, {}, {0,0,0});
    assert(plastic.beams[0].broken);
    plastic.step(0.01, {}, {0,0,0});
    auto events=plastic.take_fractures();
    assert(events.size()==1 && events[0].beam==0 && events[0].a==0 && events[0].b==1);
    assert(length(events[0].position_a-position_a)<1e-12 && events[0].position_b.x==3);
    assert(events[0].velocity_a.x==1 && events[0].velocity_a.y==2 && events[0].velocity_a.z==3);
    assert(events[0].velocity_b.x==4 && events[0].velocity_b.y==5 && events[0].velocity_b.z==6);
    assert(events[0].strain>1 && plastic.take_fractures().empty());
    plastic.step(0.01, {}, {0,0,0});
    assert(plastic.take_fractures().empty());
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
