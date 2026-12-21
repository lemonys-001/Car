#pragma once
#include "soft_body.hpp"
#include <algorithm>
#include <cmath>

namespace flexdrive {
class VehiclePhysics {
    SoftBody body;
    double steer = 0;
    double drive = 0;
    double brake = 0;
    double accumulator = 0;
    double fixed_step = 1.0 / 500.0;
    int variant = 0;
    int map = 0;
    static double terrain_height(double x, double z) {
        return 0.6 + 0.45 * std::sin(x * 0.12) * std::cos(z * 0.13);
    }
    static Vec3 terrain_normal(double x, double z) {
        const double dx = 0.054 * std::cos(x * 0.12) * std::cos(z * 0.13);
        const double dz = -0.0585 * std::sin(x * 0.12) * std::sin(z * 0.13);
        return norm(Vec3{-dx, 1, -dz});
    }
    // Approximate automatic transmission: gear selection follows longitudinal
    // wheel speed, and the selected ratio changes the tractive force.
    double forward_speed() const {
        Vec3 f = norm((body.nodes[2].position + body.nodes[3].position) -
                      (body.nodes[0].position + body.nodes[1].position));
        f.y = 0; f = norm(f);
        Vec3 velocity{};
        for (int i=0; i<4; ++i) velocity += body.nodes[8+i].velocity;
        return dot(velocity * 0.25, f);
    }
    static Vec3 norm(Vec3 a) { double l=length(a); return l>1e-8 ? a*(1/l) : Vec3{0,0,1}; }
    void tick(double h) {
        // Axes derived from the deformable frame, not an independent rigid transform.
        Vec3 forward=norm((body.nodes[2].position+body.nodes[3].position)-(body.nodes[0].position+body.nodes[1].position));
        forward.y=0; forward=norm(forward);
        Vec3 right{forward.z,0,-forward.x};
        const double c=std::cos(steer*0.55), s=std::sin(steer*0.55);
        Vec3 chassis_up=norm((body.nodes[4].position+body.nodes[5].position+body.nodes[6].position+body.nodes[7].position)-
                            (body.nodes[0].position+body.nodes[1].position+body.nodes[2].position+body.nodes[3].position));
        for (int i=0;i<4;++i) {
            Node &wheel=body.nodes[8+i];
            Node &mount=body.nodes[i];
            // Suspension strut and locating arms: equal and opposite forces
            // act on each wheel and its frame mount, with separate vertical
            // compliance and lateral/longitudinal locating stiffness.
            const Vec3 desired=right*(i%2 ? -0.006 : 0.006)-chassis_up*0.41 + forward*(i>=2 ? -0.20 : 0.20);
            const Vec3 error=(wheel.position-mount.position)-desired;
            const Vec3 relative=wheel.velocity-mount.velocity;
            const Vec3 suspension_force =
                chassis_up*(-90000*dot(error,chassis_up)-2500*dot(relative,chassis_up)) +
                right*(-50000*dot(error,right)-1500*dot(relative,right)) +
                forward*(-35000*dot(error,forward)-1400*dot(relative,forward));
            wheel.velocity += suspension_force*(h/wheel.mass);
            mount.velocity += suspension_force*(-h/mount.mass);
            // Tire traction only while in contact. Wheels are separate spring-supported masses.
            bool on_ground = wheel.position.y <= wheel.radius + 0.035;
            bool on_ramp = false;
            bool on_terrain = false;
            Vec3 ground_normal{0, 1, 0};
            if (map == 1) {
                ground_normal = terrain_normal(wheel.position.x, wheel.position.z);
                const double ground = terrain_height(wheel.position.x, wheel.position.z);
                on_terrain = std::abs((wheel.position.y - ground) * ground_normal.y - wheel.radius) < 0.06;
            }
            const Vec3 ramp_normal{0, 0.9805806756909202, -0.19611613513818404};
            if (map == 0 && wheel.position.x >= -10 && wheel.position.x <= -2 &&
                wheel.position.z >= -20 && wheel.position.z <= -10) {
                double ramp_height = (wheel.position.z + 20) * 0.2;
                on_ramp = std::abs((wheel.position.y - ramp_height) * ramp_normal.y - wheel.radius) < 0.06;
            }
            if (on_ground || on_ramp || on_terrain) {
                Vec3 direction = i>=2 ? forward*c+right*s : forward;
                if (on_terrain) direction = norm(direction - ground_normal * dot(direction, ground_normal));
                else if (on_ramp && !on_ground) direction = norm(direction - ramp_normal * dot(direction, ramp_normal));
                Vec3 lateral{direction.z,0,-direction.x};
                double side=dot(wheel.velocity,lateral);
                double longitudinal=dot(wheel.velocity,direction);
                double grip=std::clamp(-side*7.0,-9.0,9.0) * (on_terrain ? 0.7 : 1.0);
                static constexpr double ratios[] = {1.0, 0.78, 0.60, 0.48, 0.38};
                const int selected = std::max(1, gear());
                const double motor=drive*(variant == 1 ? 42.0 : (variant == 2 ? 45.0 : 35.0))*ratios[selected-1] * (on_terrain ? 0.8 : 1.0);
                double braking=std::clamp(-longitudinal*brake*9.0,-12.0,12.0);
                wheel.velocity += (direction*(motor+braking)+lateral*grip)*h;
            }
        }
        static const std::vector<flexdrive::Plane> bounds={{{0,1,0},0,0.02,0.08},{{1,0,0},-78,0.05,0.4},{{-1,0,0},-78,0.05,0.4},{{0,0,1},-78,0.05,0.4},{{0,0,-1},-78,0.05,0.4}};
        // The stiffer space frame needs smaller integration steps than the
        // contact/traction tick, even on the lowest quality setting.
        body.step(h,bounds,{0,-9.81,0},std::min(h, 1.0/1000.0));
        // Resolve against the off-road height field using its analytic normal.
        if (map == 1) for (auto &n : body.nodes) {
            const Vec3 normal=terrain_normal(n.position.x, n.position.z);
            const double height=terrain_height(n.position.x, n.position.z);
            const double penetration=(height-n.position.y)*normal.y+n.radius;
            if (penetration > 0) {
                n.position += normal*penetration;
                const double v=dot(n.velocity, normal);
                if (v < 0) n.velocity += normal*(-1.02*v);
            }
        }
        // A 10 m ramp rises 2 m toward +Z; resolve against its finite inclined plane.
        const Vec3 ramp_normal{0, 0.9805806756909202, -0.19611613513818404};
        for (auto &n : body.nodes) {
            if (map != 0 || n.position.x < -10 || n.position.x > -2 || n.position.z < -20 || n.position.z > -10) continue;
            double height = (n.position.z + 20) * 0.2;
            double penetration = (height - n.position.y) * ramp_normal.y + n.radius;
            if (penetration > 0 && n.position.y > height - 1) {
                n.position += ramp_normal * penetration;
                double v = dot(n.velocity, ramp_normal);
                if (v < 0) n.velocity += ramp_normal * (-1.05 * v);
            }
        }
        // Finite collision boxes in the test arena. Resolve node contact against nearest face.
        const Vec3 boxes[][2]={{{-4,0,24},{4,4,25}},{{-16,0,7},{-14,3,13}},{{13,0,-10},{15,3,-4}}};
        if (map == 0) for (auto &n:body.nodes) for (const auto &box:boxes) {
            Vec3 lo=box[0]-Vec3{n.radius,n.radius,n.radius}, hi=box[1]+Vec3{n.radius,n.radius,n.radius};
            if(n.position.x<=lo.x||n.position.x>=hi.x||n.position.y<=lo.y||n.position.y>=hi.y||n.position.z<=lo.z||n.position.z>=hi.z) continue;
            double d[]={n.position.x-lo.x,hi.x-n.position.x,n.position.y-lo.y,hi.y-n.position.y,n.position.z-lo.z,hi.z-n.position.z};
            int face=int(std::min_element(d,d+6)-d); Vec3 normal{};
            if(face==0) normal.x=-1;
            if(face==1) normal.x=1;
            if(face==2) normal.y=-1;
            if(face==3) normal.y=1;
            if(face==4) normal.z=-1;
            if(face==5) normal.z=1;
            n.position += normal*d[face]; double v=dot(n.velocity,normal);
            if(v<0) n.velocity += normal*(-1.05*v);
        }
    }
public:
    VehiclePhysics() { reset(Vec3{}); }
    void reset(Vec3 origin) {
        body=SoftBody{}; accumulator=0;
        // Variants differ in dimensions, mass, spring tuning and motor force.
        const double half_width = variant == 1 ? 0.68 : (variant == 2 ? 0.84 : 0.72);
        const double half_length = variant == 1 ? 1.35 : (variant == 2 ? 1.65 : 1.45);
        const double mass = variant == 1 ? 60 : (variant == 2 ? 125 : 85);
        const double stiffness = variant == 1 ? 510000 : (variant == 2 ? 1200000 : 570000);
        // Bottom and top corners: rear left/right, front left/right.
        for(int layer=0;layer<2;++layer) for(int end=0;end<2;++end) for(int side=0;side<2;++side)
            body.add_node({origin.x+(side?half_width:-half_width),origin.y+0.72+layer*0.65,origin.z+(end?half_length:-half_length)},mass,0.12);
        // Structural beams are much stiffer and more heavily damped than the
        // suspension. Yield remains below failure, so severe impacts can still
        // permanently change rest lengths instead of merely oscillating.
        for(int a=0;a<8;++a) for(int b=a+1;b<8;++b)
            body.add_beam(a,b,stiffness,2600,0.07,0.85);
        for(int i=0;i<4;++i) {
            auto p=body.nodes[i].position;
            p.x+=(i%2?-0.006:0.006); p.z+=(i>=2?-0.20:0.20); p.y=origin.y+0.31;
            body.add_node(p,variant == 2 ? 45 : 35,0.31);
            body.add_beam(i,8+i,22000,900,0.7,2.5);
            body.add_beam(4+i,8+i,10000,350,0.7,2.5);
            body.add_beam(i^1,8+i,7000,250,0.7,2.5);
        }
        // Front and rear crush structures are independently simulated masses.
        // Keep the original frame and wheel indices stable for controls/LAN.
        // These eight end nodes carry the bumper and hood/trunk extremities;
        // their weaker beams yield before the reinforced passenger cell.
        for (int end=0; end<2; ++end) for (int layer=0; layer<2; ++layer) for (int side=0; side<2; ++side) {
            const int frame = 4*layer + 2*end + side;
            const Vec3 anchor=body.nodes[frame].position;
            const auto tip=body.add_node({origin.x+(side ? 0.86 : -0.86)*half_width,
                                          anchor.y+0.12,
                                          origin.z+(end ? 1 : -1)*(half_length+0.57)}, 12.0, 0.08);
            body.add_beam(frame,tip,85000,1200,0.045,0.65);
            body.add_beam(frame^1,tip,50000,800,0.06,0.75);
            body.add_beam(frame^4,tip,50000,800,0.06,0.75);
        }
        for (int end=0;end<2;++end) {
            const int base=12+4*end;
            body.add_beam(base,base+1,80000,1000,0.08,0.8);
            body.add_beam(base+2,base+3,80000,1000,0.08,0.8);
            body.add_beam(base,base+2,80000,1000,0.08,0.8);
            body.add_beam(base+1,base+3,80000,1000,0.08,0.8);
        }
    }
    // Apply a world-space impulse to the whole vehicle without introducing
    // artificial torque. Contact impulses are handled independently per node.
    void apply_impulse(Vec3 impulse) {
        double total_mass=0;
        for (const auto& n: body.nodes) total_mass += n.mass;
        if (total_mass <= 0) return;
        for (auto& n: body.nodes) n.velocity += impulse*(1.0/total_mass);
    }
    void set_map(int value) { map=std::clamp(value,0,1); }
    void set_variant(int value) { variant=std::clamp(value,0,2); }
    void set_controls(double s,double t,double b) { steer=std::clamp(s,-1.0,1.0); drive=std::clamp(t,-1.0,1.0); brake=std::clamp(b,0.0,1.0); }
    void set_quality(int level) { static const double rates[]={250,400,500,750}; fixed_step=1.0/rates[std::clamp(level,0,3)]; accumulator=0; }
    void advance(double dt) { accumulator += std::clamp(dt,0.0,0.05); while(accumulator>=fixed_step){ tick(fixed_step); accumulator-=fixed_step; } }
    const std::vector<Node>& nodes() const { return body.nodes; }
    int gear() const {
        const double v=forward_speed();
        if (drive < -0.05 || (v < -0.8 && drive < 0.05)) return -1;
        const double s=std::abs(v);
        return s < 10 ? 1 : (s < 20 ? 2 : (s < 30 ? 3 : (s < 42 ? 4 : 5)));
    }
    double rpm() const {
        static constexpr double ratios[] = {2.7, 1.8, 1.25, 0.95, 0.75};
        int g=gear();
        return std::clamp(900.0 + std::abs(forward_speed()) * ratios[std::max(1,g)-1] * 185.0 +
                          std::abs(drive) * 300.0, 900.0, 7200.0);
    }
    double speed() const { Vec3 v{}; for(int i=0;i<8;++i) v+=body.nodes[i].velocity; return length(v*(1.0/8.0)); }
    void collide(VehiclePhysics &other) {
        if (&other == this) return;
        // Node-sphere contacts transfer impulses between the two simulated frames.
        for (auto &a : body.nodes) for (auto &b : other.body.nodes) {
            Vec3 separation = b.position - a.position;
            double distance = length(separation), radius = a.radius + b.radius;
            if (distance >= radius) continue;
            Vec3 normal = distance > 1e-8 ? separation * (1.0 / distance) : Vec3{1,0,0};
            double ia=1.0/a.mass, ib=1.0/b.mass, inv=1.0/(ia+ib);
            double correction=(radius-distance)*0.8*inv;
            a.position += normal*(-correction*ia);
            b.position += normal*(correction*ib);
            double closing=dot(b.velocity-a.velocity,normal);
            if (closing < 0) {
                double impulse=-(1.05)*closing*inv;
                a.velocity += normal*(-impulse*ia);
                b.velocity += normal*(impulse*ib);
            }
        }
    }
    int broken_beams() const {
        int count=0;
        for (const auto &beam : body.beams) if (beam.broken) ++count;
        return count;
    }
    int beam_count() const { return static_cast<int>(body.beams.size()); }
    double damage() const { double total=0; for(auto &b:body.beams) total+=b.broken?1:std::min(1.0,std::abs(b.rest_length/b.original_length-1.0)*4); return body.beams.empty()?0:total/body.beams.size(); }
};
} // namespace flexdrive
