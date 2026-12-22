#include "../src/vehicle.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
using namespace flexdrive;

int main() {
    // Expose actual front/rear attachment beam failures without inventing
    // detachment: low-speed impacts must leave both groups intact, while an
    // extreme directed impact breaks connections on the struck end only.
    for (int direction : {-1, 1}) for (double impact_speed : {2.0, 80.0}) {
        VehiclePhysics impact;
        impact.reset({0,0,direction > 0 ? 21.5 : 28.5});
        double mass=0;
        for (const auto &node : impact.nodes()) mass+=node.mass;
        impact.apply_impulse({0,0,mass*impact_speed*direction});
        for(int i=0;i<180;++i) impact.advance(1.0/60);
        auto rear=impact.attachment_group(0), front=impact.attachment_group(1);
        assert(rear[1]==12 && front[1]==12);
        if (impact_speed==2.0) assert(rear[0]==0 && front[0]==0);
        else if (direction>0) assert(front[0]>0 && rear[0]==0);
        else assert(rear[0]>0 && front[0]==0);
        const auto fractures=impact.take_fractures();
        assert(fractures.size()==static_cast<std::size_t>(impact.broken_beams()));
        for (const auto &event:fractures) {
            assert(event.a<20 && event.b<20 && event.beam<static_cast<std::size_t>(impact.beam_count()));
            assert(std::isfinite(event.strain) && length(event.position_b-event.position_a)>0);
        }
        assert(impact.take_fractures().empty());
        impact.reset({0,0,-8});
        assert(impact.take_fractures().empty());
        assert(impact.attachment_group(0)[0]==0 && impact.attachment_group(1)[0]==0);
    }
    // Reset also discards undrained pending events, not just drained ones.
    VehiclePhysics pending;
    pending.reset({0,0,21.5});
    double pending_mass=0;
    for (const auto &node:pending.nodes()) pending_mass+=node.mass;
    pending.apply_impulse({0,0,pending_mass*80});
    for(int i=0;i<180;++i) pending.advance(1.0/60);
    assert(pending.broken_beams()>0);
    pending.reset({0,0,-8});
    assert(pending.broken_beams()==0 && pending.take_fractures().empty());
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
    // Analog steering is rate limited, returns to centre and uses a smaller
    // road-wheel angle at speed. Ackermann gives the inside wheel more lock.
    VehiclePhysics steering;
    steering.reset({30,0,-40});
    steering.set_controls(0.5,0,0);
    steering.advance(1.0/60);
    assert(steering.steering_angle(2)>0 && steering.steering_angle(2)<0.06);
    for(int i=0;i<60;++i) steering.advance(1.0/60);
    double half_angle=steering.steering_angle(2);
    assert(half_angle>0.1 && half_angle<0.35);
    steering.set_controls(1,0,0);
    for(int i=0;i<60;++i) steering.advance(1.0/60);
    double full_angle=steering.steering_angle(2);
    assert(full_angle>half_angle && steering.steering_angle(3)<full_angle);
    assert(steering.steering_angle(3)<=0.60+1e-9);
    steering.set_controls(0,0,0);
    for(int i=0;i<60;++i) steering.advance(1.0/60);
    assert(std::abs(steering.steering_angle(2))<1e-6);
    VehiclePhysics fast;
    fast.reset({30,0,-40});
    fast.apply_impulse({0,0,820.0*25});
    fast.set_controls(1,0,0);
    for(int i=0;i<60;++i) fast.advance(1.0/60);
    assert(fast.steering_angle(2)<full_angle*0.8);
    for (double direction: {-1.0, 1.0}) for (double throttle: {-1.0,1.0}) {
        VehiclePhysics turning;
        turning.reset({30,0,-30});
        turning.set_controls(direction*0.7,throttle,0);
        for(int i=0;i<60;++i) turning.advance(1.0/60);
        auto n=turning.nodes();
        double yaw=(n[2].position.x+n[3].position.x)-(n[0].position.x+n[1].position.x);
        // Facing +Z, driver-right is -X. Reverse changes yaw direction.
        assert(yaw*throttle*direction < -0.05);
        assert(turning.steering_angle(2)*direction > 0.05);
        assert(turning.steering_angle(3)*direction > 0.05);
    }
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
    // Severe impact must remain damaged after the vehicle is no longer driven;
    // repair via reset is the only operation that clears plastic rest lengths.
    VehiclePhysics persistent;
    persistent.reset({0,0,21.5});
    persistent.apply_impulse({0,0,820.0*16});
    for (int i=0;i<180;++i) persistent.advance(1.0/60);
    const double impact_damage=persistent.damage();
    assert(impact_damage > 0.01);
    double damage_history=impact_damage;
    for (int i=0;i<180;++i) {
        persistent.advance(1.0/60);
        assert(persistent.damage() >= damage_history - 1e-10);
        damage_history=persistent.damage();
    }
    assert(persistent.damage() >= impact_damage - 1e-10);
    persistent.reset({0,0,-8});
    assert(persistent.damage() == 0 && persistent.broken_beams() == 0);
    // Targeted 20-second upright/ground/suspension regressions. The old
    // radial-only suspension allowed its chassis to swing below the wheels;
    // the old ramp exited onto a 2 m drop and could flip a braking vehicle.
    // Include a moderate collision and both steering and reverse directions.
    for (int scenario=0;scenario<9;++scenario) {
        VehiclePhysics check;
        const bool ramp = scenario==7, impact = scenario==8;
        check.reset(ramp ? Vec3{-6,0,-30} : (impact ? Vec3{0,0,21.5} : Vec3{30,0,-50}));
        if (impact) check.apply_impulse({0,0,820.0*8.0});
        double lowest_up=1.0, max_gap=0.0, min_clearance=1e9;
        for (int frame=0;frame<1200;++frame) {
            double steer=0, throttle=0, braking=0;
            if (scenario==1) throttle=frame<160 ? 1 : 0;
            if (scenario==2) { throttle=frame<120 ? 1 : 0; braking=frame>=120 ? 1 : 0; }
            if (scenario==3 || scenario==4) { throttle=frame<120 ? 0.6 : 0; steer=frame<120 ? (scenario==3 ? 0.5 : -0.5) : 0; }
            if (scenario==5) throttle=frame<140 ? -1 : 0;
            if (scenario==6) { throttle=frame<100 ? -0.7 : 0; steer=frame<100 ? 0.4 : 0; }
            if (ramp) { throttle=frame<120 ? 0.8 : 0; braking=frame>=180 ? 1 : 0; }
            check.set_controls(steer,throttle,braking);
            check.advance(1.0/60.0);
            const auto &nodes=check.nodes();
            Vec3 f=(nodes[2].position+nodes[3].position)-(nodes[0].position+nodes[1].position);
            Vec3 r=(nodes[1].position+nodes[3].position)-(nodes[0].position+nodes[2].position);
            Vec3 up{f.y*r.z-f.z*r.y, f.z*r.x-f.x*r.z, f.x*r.y-f.y*r.x};
            assert(length(up)>0.01);
            lowest_up=std::min(lowest_up,up.y/length(up));
            for (const auto &n:nodes) {
                assert(std::isfinite(n.position.x) && std::isfinite(n.position.y) && std::isfinite(n.position.z));
                assert(std::isfinite(n.velocity.x) && std::isfinite(n.velocity.y) && std::isfinite(n.velocity.z));
                assert(length(n.velocity)<60.0);
                min_clearance=std::min(min_clearance,n.position.y-n.radius);
            }
            for(int i=0;i<4;++i) max_gap=std::max(max_gap,length(nodes[i].position-nodes[8+i].position));
            if (!ramp && !impact && frame>180 && frame<500) {
                double chassis_y=0;
                for(int i=0;i<4;++i) chassis_y+=nodes[i].position.y*0.25;
                assert(chassis_y>0.50); // wheels must support the frame above ground
            }
        }
        std::cout << "Stability scenario " << scenario << " min up " << lowest_up
                  << " max wheel distance " << max_gap << " min ground clearance " << min_clearance << '\n';
        assert(lowest_up>0.90 && max_gap<0.85 && min_clearance>-0.001);
        if (impact) { check.reset({30,0,-30}); assert(check.damage()==0 && check.broken_beams()==0); }
    }
    // All quality/preset combinations must remain supported on the ramp.
    for (int kind=0;kind<3;++kind) for (int q=0;q<4;++q) {
        VehiclePhysics check;
        check.set_variant(kind); check.set_quality(q); check.reset({-6,0,-30});
        double lowest_up=1.0;
        for (int frame=0;frame<1200;++frame) {
            check.set_controls(0,frame<120 ? 0.8 : 0,frame>=180 ? 1 : 0);
            check.advance(1.0/60.0);
            const auto &n=check.nodes();
            Vec3 f=n[2].position+n[3].position-n[0].position-n[1].position;
            Vec3 r=n[1].position+n[3].position-n[0].position-n[2].position;
            Vec3 up{f.y*r.z-f.z*r.y,f.z*r.x-f.x*r.z,f.x*r.y-f.y*r.x};
            assert(length(up)>0.01);
            lowest_up=std::min(lowest_up,up.y/length(up));
            for(int i=0;i<4;++i) assert(length(n[i].position-n[8+i].position)<0.90);
        }
        assert(lowest_up>0.65);
    }
    // The front and rear tips are real, independently simulated nodes. A
    // wall impact must crush the struck end more than the opposite end.
    for (int direction: {-1,1}) {
        VehiclePhysics impact;
        impact.reset(direction>0 ? Vec3{0,0,20.5} : Vec3{0,0,28.5});
        for(int i=0;i<120;++i) impact.advance(1.0/60.0);
        double mass=0;
        for(const auto &node:impact.nodes()) mass+=node.mass;
        impact.apply_impulse({0,0,mass*16.0*direction});
        for(int i=0;i<180;++i) impact.advance(1.0/60.0);
        const auto &n=impact.nodes();
        const double initial_length=std::sqrt(0.57*0.57+0.12*0.12+0.1008*0.1008);
        double rear=0, front=0;
        for(int j=0;j<4;++j) {
            const int frame=4*(j/2)+(j%2);
            rear+=std::abs(length(n[12+j].position-n[frame].position)-initial_length);
            front+=std::abs(length(n[16+j].position-n[frame+2].position)-initial_length);
        }
        std::cout << "Impact direction " << direction << " front/rear tip change " << front << "/" << rear << '\n';
        assert((direction>0 ? front : rear)>0.25);
        assert((direction>0 ? front : rear)>3*(direction>0 ? rear : front));
        assert(impact.damage()>0.01);
        impact.reset({0,0,-8});
        assert(impact.damage()==0 && impact.broken_beams()==0);
    }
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
