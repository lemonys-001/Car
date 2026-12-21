#include "../src/vehicle.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
using namespace flexdrive;

int main() {
    VehiclePhysics v;
    assert(v.nodes().size() == 20);
    assert(v.beam_count() == 72 && v.broken_beams() == 0);
    assert(v.gear() == 1 && v.rpm() == 900);
    v.reset({20, 0, -30});
    double start = v.nodes()[0].position.z;
    v.set_controls(0, 1, 0);
    for (int i=0; i<240; ++i) v.advance(1.0/60);
    double end = v.nodes()[0].position.z, speed = v.speed();
    std::cout << "Drive: " << start << " -> " << end << ", speed " << speed << '\n';
    assert(end > start + 1);
    assert(v.gear() >= 2 && v.rpm() > 900);
    v.set_controls(0, 0, 1);
    for (int i=0; i<120; ++i) v.advance(1.0/60);
    std::cout << "Brake speed: " << v.speed() << '\n';
    assert(v.speed() < speed);
    VehiclePhysics low_impact, high_impact;
    low_impact.reset({0,0,21.5}); high_impact.reset({0,0,21.5});
    low_impact.apply_impulse({0,0,820.0*2});
    high_impact.apply_impulse({0,0,820.0*16});
    for (int i=0; i<180; ++i) { low_impact.advance(1.0/60); high_impact.advance(1.0/60); }
    std::cout << "Impact damage low/high: " << low_impact.damage() << "/" << high_impact.damage() << '\n';
    assert(high_impact.damage() > low_impact.damage()+0.01);
    v.reset({0, 0, -8});
    v.set_controls(0, 1, 0);
    for (int i=0; i<1200; ++i) v.advance(1.0/60);
    std::cout << "Crash damage: " << v.damage() << "\n";
    assert(v.damage() > .001);
    v.reset({0, 0, -8});
    assert(v.damage() == 0);
    v.reset({30, 0, -30});
    v.set_controls(0, -1, 0);
    start = v.nodes()[0].position.z;
    for(int i=0; i<300; ++i) v.advance(1.0/60);
    assert(v.nodes()[0].position.z < start - 0.5);
    assert(v.gear() == -1 && v.rpm() > 900);
    v.reset({30, 0, -30});
    v.set_controls(0.8, 1, 0);
    start = v.nodes()[0].position.x;
    for(int i=0; i<180; ++i) v.advance(1.0/60);
    std::cout << "Steering displacement: " << v.nodes()[0].position.x-start << '\n';
    assert(std::abs(v.nodes()[0].position.x-start) > 0.1);
    double distances[3]{};
    for (int kind=0; kind<3; ++kind) {
        v.set_variant(kind); v.reset({30,0,-30}); v.set_controls(0,1,0);
        double z0=v.nodes()[0].position.z;
        for (int i=0; i<120; ++i) v.advance(1.0/60);
        distances[kind]=v.nodes()[0].position.z-z0;
        assert(distances[kind]>1.0);
        assert(v.damage()<1e-8); // ordinary acceleration must not permanently bend the frame
    }
    std::cout << "Vehicle distances: " << distances[0] << ", " << distances[1] << ", " << distances[2] << '\n';
    assert(std::abs(distances[0]-distances[1])>0.1 && std::abs(distances[0]-distances[2])>0.1);
    v.set_variant(0);
    v.reset({-6,0,-21});
    v.set_controls(0,1,0);
    double peak=0, min_gap=10, max_gap=-10;
    for(int i=0; i<180; ++i) {
        v.advance(1.0/60);
        peak=std::max(peak, v.nodes()[0].position.y);
        double gap=v.nodes()[0].position.y-v.nodes()[8].position.y;
        min_gap=std::min(min_gap,gap); max_gap=std::max(max_gap,gap);
    }
    std::cout << "Ramp peak: " << peak << ", suspension travel: " << max_gap-min_gap << '\n';
    assert(peak > 1.0 && max_gap-min_gap > 0.05);
    v.set_map(1); v.reset({20,1,-30}); v.set_controls(0,1,0);
    start=v.nodes()[0].position.z;
    for(int i=0; i<180; ++i) v.advance(1.0/60);
    std::cout << "Offroad distance: " << v.nodes()[0].position.z-start << '\n';
    assert(v.nodes()[0].position.z>start+1 && v.nodes()[0].position.y>0.15);
    v.set_map(0);
    VehiclePhysics other;
    v.reset({0,0,0}); other.reset({0.05,0,0});
    double before=v.nodes()[0].position.x;
    v.collide(other);
    assert(std::abs(v.nodes()[0].position.x-before) > 0.001);
    for (int q=0; q<4; ++q) {
        v.set_quality(q); v.reset({20,0,-30});
        v.set_controls(0.5,1,0);
        for(int i=0; i<300; ++i) v.advance(1.0/60);
        for(const auto& n:v.nodes()) assert(std::isfinite(n.position.x) && std::isfinite(n.position.y) && std::isfinite(n.position.z));
    }
    // Measure structural strain under normal driving, rather than using the
    // absence of plastic damage as a proxy for a rigid chassis. Check all
    // quality levels because the coarsest integration is most error-prone.
    for (int kind=0; kind<3; ++kind) for (int q=0; q<4; ++q) {
        VehiclePhysics frame;
        frame.set_variant(kind); frame.set_quality(q); frame.reset({30,0,-30});
        double rest[8][8]{};
        for (int a=0;a<8;++a) for (int b=a+1;b<8;++b)
            rest[a][b]=length(frame.nodes()[a].position-frame.nodes()[b].position);
        double max_strain=0;
        frame.set_controls(0,1,0);
        for (int i=0;i<120;++i) {
            frame.advance(1.0/60);
            if (i>45) for (int mount=0;mount<4;++mount)
                assert(frame.nodes()[mount].position.y > 0.5); // body must not sag through the road
            for (int a=0;a<8;++a) for (int b=a+1;b<8;++b) {
                const double current=length(frame.nodes()[a].position-frame.nodes()[b].position);
                max_strain=std::max(max_strain,std::abs(current/rest[a][b]-1.0));
            }
        }
        std::cout << "Frame kind " << kind << " quality " << q << " max normal strain " << max_strain << '\n';
        assert(max_strain < 0.05);
        assert(frame.damage() < 1e-8);
        // Repeat a controlled 16 m/s wall impact at each integration quality.
        // Use actual node masses so this comparison is independent of variant.
        frame.reset({0,0,21.5});
        double mass=0;
        for (const auto& node: frame.nodes()) mass += node.mass;
        frame.set_controls(0,0,0);
        frame.apply_impulse({0,0,mass*16.0});
        for (int i=0;i<180;++i) frame.advance(1.0/60);
        for (const auto& node: frame.nodes())
            assert(std::isfinite(node.position.x) && std::isfinite(node.position.y) && std::isfinite(node.position.z));
        assert(frame.damage()>0.01 && frame.damage()<0.2);
    }
    // Controlled direction-specific impacts: front and rear crush nodes must
    // respond at the impacted end rather than uniformly shrinking the car.
    auto tip_distance = [](const VehiclePhysics &car, int end) {
        double sum=0;
        for (int layer=0;layer<2;++layer) for (int side=0;side<2;++side) {
            int frame=4*layer+2*end+side, tip=12+4*end+2*layer+side;
            sum+=length(car.nodes()[tip].position-car.nodes()[frame].position);
        }
        return sum/4;
    };
    for (int direction=0;direction<3;++direction) {
        VehiclePhysics impact;
        impact.reset(direction==0 ? Vec3{0,0,21} : direction==1 ? Vec3{0,0,-74.5} : Vec3{75.5,0,0});
        double mass=0;
        for (const auto &node: impact.nodes()) mass+=node.mass;
        impact.apply_impulse(direction==0 ? Vec3{0,0,mass*15} : direction==1 ? Vec3{0,0,-mass*15} : Vec3{mass*15,0,0});
        for (int i=0;i<120;++i) impact.advance(1.0/60);
        assert(impact.damage()>0.001);
        if (direction==0) assert(tip_distance(impact,1)+0.08<tip_distance(impact,0));
        if (direction==1) assert(tip_distance(impact,0)+0.08<tip_distance(impact,1));
        for (const auto &node: impact.nodes()) assert(std::isfinite(node.position.x) && std::isfinite(node.position.y) && std::isfinite(node.position.z));
    }
    // A very severe impact must be capable of actually breaking beams, and
    // reset must reconstruct them. This is intentionally much faster than a
    // normal road crash; it is a failure-mode test, not a realism calibration.
    VehiclePhysics fracture;
    fracture.reset({0,0,21});
    double fracture_mass=0;
    for (const auto &node: fracture.nodes()) fracture_mass+=node.mass;
    fracture.apply_impulse({0,0,fracture_mass*75.0});
    for (int i=0;i<120;++i) fracture.advance(1.0/60);
    assert(fracture.broken_beams()>0);
    fracture.reset({0,0,-8});
    assert(fracture.broken_beams()==0 && fracture.damage()==0);
    // Severe impact must remain damaged after the vehicle is no longer driven;
    // repair via reset is the only operation that clears plastic rest lengths.
    VehiclePhysics persistent;
    persistent.reset({0,0,21.5});
    persistent.apply_impulse({0,0,820.0*16});
    for (int i=0;i<180;++i) persistent.advance(1.0/60);
    const double impact_damage=persistent.damage();
    assert(impact_damage > 0.01);
    for (int i=0;i<180;++i) persistent.advance(1.0/60);
    assert(persistent.damage() >= impact_damage - 1e-10);
    persistent.reset({0,0,-8});
    assert(persistent.damage() == 0 && persistent.broken_beams() == 0);
    // Extended deterministic stability sweep across both surfaces and all vehicles.
    for (int map=0; map<2; ++map) for (int kind=0; kind<3; ++kind) {
        v.set_map(map); v.set_variant(kind); v.set_quality(2);
        v.reset({0, map == 1 ? 1.0 : 0.0, -8});
        for (int i=0; i<3600; ++i) {
            const double steering=0.65*std::sin(i*0.007);
            const double throttle=(i%1200<950)?1.0:-0.5;
            const double braking=(i%900>840)?0.8:0.0;
            v.set_controls(steering,throttle,braking);
            v.advance(1.0/60);
            for (const auto& n:v.nodes())
                assert(std::isfinite(n.position.x) && std::isfinite(n.position.y) && std::isfinite(n.position.z) &&
                       std::isfinite(n.velocity.x) && std::isfinite(n.velocity.y) && std::isfinite(n.velocity.z));
            assert(std::isfinite(v.damage()) && std::isfinite(v.rpm()));
        }
    }
    std::cout << "vehicle tests passed (6 x 60s stability sweep)\n";
}
