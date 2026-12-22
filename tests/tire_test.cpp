#include "../src/vehicle.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
using namespace flexdrive;

static double avg_z(const VehiclePhysics& v) {
    double z=0;
    for (int i=0;i<8;++i) z+=v.nodes()[i].position.z;
    return z/8;
}
int main() {
    assert(surface_grip(Surface::DryAsphalt)>surface_grip(Surface::WetAsphalt));
    assert(surface_grip(Surface::WetAsphalt)>surface_grip(Surface::Gravel));
    assert(surface_grip(Surface::Gravel)>surface_grip(Surface::Grass));
    assert(surface_grip(Surface::Grass)>surface_grip(Surface::Ice)*3);
    for (Surface surface : {Surface::DryAsphalt, Surface::WetAsphalt, Surface::Dirt,
                            Surface::Gravel, Surface::Grass, Surface::Sand, Surface::Concrete, Surface::Ice}) {
        for (double slip : {-3., -0.2, 0., 0.2, 3.}) for (double angle : {-0.8, 0., 0.8}) {
            auto f=tire_forces(surface, 2000, slip, angle);
            assert(std::isfinite(f.longitudinal) && std::isfinite(f.lateral));
            assert(std::hypot(f.longitudinal, f.lateral)<=surface_grip(surface)*2000+1e-8);
            assert(f.longitudinal*slip>=0 && f.lateral*angle<=0);
        }
    }
    auto unloaded=tire_forces(Surface::DryAsphalt, 0, 1, 1);
    assert(unloaded.longitudinal==0 && unloaded.lateral==0);
    VehiclePhysics car;
    assert(car.surface_at(0,-30)==Surface::DryAsphalt);
    assert(car.surface_at(30,-30)==Surface::Grass);
    assert(car.surface_at(-6,-15)==Surface::Concrete);
    car.set_map(1);
    assert(car.surface_at(0,0)==Surface::Grass);
    car.set_map(0);
    car.reset({0,0,-60});
    for (int i=0;i<120;++i) car.advance(1./60);
    const double start=avg_z(car);
    car.set_controls(0,1,0);
    for (int i=0;i<180;++i) car.advance(1./60);
    const double driven=avg_z(car)-start, speed=car.speed();
    car.set_controls(0,0,1);
    const double brake_start=avg_z(car);
    for (int i=0;i<180;++i) car.advance(1./60);
    const double stop=avg_z(car)-brake_start;
    std::cout << "asphalt acceleration distance " << driven << ", speed " << speed
              << ", braking distance " << stop << ", final speed " << car.speed() << '\n';
    assert(driven>5 && speed>3 && car.speed()<speed*0.6 && stop>0);
    for (int i=0;i<4;++i) assert(std::isfinite(car.wheel_slip_ratio(i)) && std::isfinite(car.wheel_slip_angle(i)));
    // Same start and throttle on the visible grass yields less traction.
    VehiclePhysics grass;
    grass.reset({30,0,-60});
    for (int i=0;i<120;++i) grass.advance(1./60);
    const double grass_start=avg_z(grass);
    grass.set_controls(0,1,0);
    for (int i=0;i<180;++i) grass.advance(1./60);
    const double grass_distance=avg_z(grass)-grass_start;
    std::cout << "grass acceleration distance " << grass_distance << '\n';
    assert(grass_distance>1 && grass_distance<driven*0.9);
    // A controlled steering manoeuvre at the same speed, with and without
    // the rear handbrake, must produce measurably different rear slip.
    double mean_rear_slip[2]{};
    for (int hand=0;hand<2;++hand) {
        VehiclePhysics corner;
        corner.reset({0,0,-60});
        for(int i=0;i<120;++i) corner.advance(1./60);
        corner.set_controls(0,1,0);
        for(int i=0;i<120;++i) corner.advance(1./60);
        corner.set_controls(0.5,0,0);
        corner.set_handbrake(hand);
        for(int i=0;i<100;++i) {
            corner.advance(1./60);
            mean_rear_slip[hand] += std::abs(corner.wheel_slip_ratio(0))/100.0;
        }
        for (const auto &node:corner.nodes()) assert(std::isfinite(node.position.x) && std::isfinite(node.position.z));
    }
    std::cout << "rear slip normal/handbrake " << mean_rear_slip[0] << "/" << mean_rear_slip[1] << '\n';
    assert(mean_rear_slip[1]>mean_rear_slip[0]+0.1);
    std::cout << "tire tests passed\n";
}
