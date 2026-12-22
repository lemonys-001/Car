#pragma once
#include "soft_body.hpp"
#include "tire.hpp"
#include <algorithm>
#include <array>
#include <cmath>

namespace flexdrive {
class VehiclePhysics {
    SoftBody body;
    double steer = 0; // requested analog input
    double steering_center = 0; // actual road-wheel centre angle, radians
    double drive = 0;
    double brake = 0;
    double accumulator = 0;
    double damage_high_water = 0;
    double fixed_step = 1.0 / 500.0;
    int variant = 0;
    int map = 0;
    double wheel_spin[4]{};
    double wheel_slip_ratio_[4]{};
    double wheel_slip_angle_[4]{};
    double handbrake = 0;
    bool abs_enabled = true;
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
        // Driver-right for a +Z-facing vehicle is -X. Positive controls
        // always mean driver-right, independent of the camera orientation.
        Vec3 right{-forward.z,0,forward.x};
        // The diagonal suspension beams alone are radial springs: they allow
        // a wheel to swing past its attachment and let the chassis settle
        // underneath it. Guide each unsprung mass toward its local attachment
        // using an equal-and-opposite, damped suspension force. No rigid pose
        // or artificial upright rotation is imposed on the frame.
        Vec3 frame_forward=norm((body.nodes[2].position+body.nodes[3].position)-(body.nodes[0].position+body.nodes[1].position));
        Vec3 frame_side=norm((body.nodes[1].position+body.nodes[3].position)-(body.nodes[0].position+body.nodes[2].position));
        Vec3 frame_up=norm(Vec3{frame_forward.y*frame_side.z-frame_forward.z*frame_side.y,
                               frame_forward.z*frame_side.x-frame_forward.x*frame_side.z,
                               frame_forward.x*frame_side.y-frame_forward.y*frame_side.x});
        double normal_load[4]{};
        double total_mass=0;
        for (const auto &node : body.nodes) total_mass += node.mass;
        for (int i=0;i<4;++i) {
            Node &anchor=body.nodes[i], &wheel=body.nodes[8+i];
            Vec3 desired=anchor.position + frame_side*(i%2 ? 0.18 : -0.18) + frame_up*(-0.34)
                         + frame_forward*(i>=2 ? -0.35 : 0.35);
            Vec3 force=(desired-wheel.position)*18000.0 + (anchor.velocity-wheel.velocity)*1400.0;
            const double magnitude=length(force);
            if (magnitude>12000.0) force=force*(12000.0/magnitude);
            // The guide's vertical force provides a bounded load-transfer
            // estimate; structural springs share the static vehicle weight.
            const double static_load=total_mass*9.81/4.0;
            normal_load[i]=std::clamp(static_load + (-force.y - static_load*0.5)*0.5,
                                      static_load*0.15, static_load*2.0);
            wheel.velocity += force*(h/wheel.mass);
            anchor.velocity += force*(-h/anchor.mass);
        }
        // Dissipate pitch/roll angular energy without locking the chassis or
        // suppressing yaw. This acts on frame-node velocities as a balanced
        // moment, not an orientation correction or a hidden rigid body.
        Vec3 frame_center{}, frame_velocity{};
        for (int i=0;i<8;++i) { frame_center+=body.nodes[i].position; frame_velocity+=body.nodes[i].velocity; }
        frame_center=frame_center*(1.0/8.0); frame_velocity=frame_velocity*(1.0/8.0);
        double spin_x=0, spin_z=0, inertia_x=0, inertia_z=0;
        for (int i=0;i<8;++i) {
            Vec3 r=body.nodes[i].position-frame_center, v=body.nodes[i].velocity-frame_velocity;
            spin_x+=r.y*v.z-r.z*v.y; inertia_x+=r.y*r.y+r.z*r.z;
            spin_z+=r.x*v.y-r.y*v.x; inertia_z+=r.x*r.x+r.y*r.y;
        }
        const double wx=std::clamp(inertia_x>1e-8 ? spin_x/inertia_x : 0.0,-4.0,4.0);
        const double wz=std::clamp(inertia_z>1e-8 ? spin_z/inertia_z : 0.0,-4.0,4.0);
        for (int i=0;i<8;++i) {
            Vec3 r=body.nodes[i].position-frame_center;
            body.nodes[i].velocity += Vec3{-wz*r.y, wz*r.x-wx*r.z, wx*r.y}*(-5.0*h);
        }
        // Rate-limited steering with lower road-wheel angle at speed. A
        // speed-dependent limit is applied symmetrically in forward/reverse.
        const double limit = 0.55 / (1.0 + std::abs(forward_speed()) * 0.035);
        const double target = steer * limit;
        const double rate = std::abs(target) < std::abs(steering_center) ? 2.4 : 1.6;
        steering_center += std::clamp(target - steering_center, -rate*h, rate*h);
        for (int i=0;i<4;++i) {
            Node &wheel=body.nodes[8+i];
            // Tire traction only while in contact. Wheels are separate spring-supported masses.
            bool on_ground = wheel.position.y <= wheel.radius + 0.035;
            bool on_ramp = false;
            bool on_terrain = false;
            bool on_platform = false;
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
            if (map == 0 && wheel.position.x >= -10 && wheel.position.x <= -2 &&
                wheel.position.z > -10 && wheel.position.z <= -3) {
                on_platform = std::abs(wheel.position.y - 2.0 - wheel.radius) < 0.06;
            }
            // Engine and brakes act on a rotating wheel, not directly on the
            // car. Tire reaction torque feeds back into its angular speed.
            constexpr double inertia = 2.0;
            static constexpr double ratios[] = {1.0, 0.78, 0.60, 0.48, 0.38};
            const int selected = std::max(1, gear());
            const double motor_torque=drive*(variant == 1 ? 520.0 : (variant == 2 ? 330.0 : 440.0))*ratios[selected-1];
            wheel_spin[i] += motor_torque*h/inertia;
            wheel_slip_ratio_[i] = 0.0;
            wheel_slip_angle_[i] = 0.0;
            bool locked_under_braking = false;
            if (on_ground || on_ramp || on_platform || on_terrain) {
                const double angle = i>=2 ? steering_angle(i) : 0.0;
                Vec3 direction = i>=2 ? forward*std::cos(angle)+right*std::sin(angle) : forward;
                Vec3 normal = on_terrain ? ground_normal : (on_ramp && !on_ground ? ramp_normal : Vec3{0,1,0});
                direction = norm(direction - normal * dot(direction, normal));
                Vec3 lateral{direction.z*normal.y-direction.y*normal.z,
                             direction.x*normal.z-direction.z*normal.x,
                             direction.y*normal.x-direction.x*normal.y};
                const double side=dot(wheel.velocity,lateral);
                const double longitudinal=dot(wheel.velocity,direction);
                const double denom=std::max(2.0,std::abs(longitudinal));
                const double slip=std::clamp((wheel_spin[i]*wheel.radius-longitudinal)/denom,-3.0,3.0);
                const double slip_angle=std::atan2(side,denom);
                wheel_slip_ratio_[i]=slip;
                wheel_slip_angle_[i]=slip_angle;
                locked_under_braking = std::abs(longitudinal)>2.0 && slip*longitudinal < -0.25*std::abs(longitudinal);
                const auto forces=tire_forces(surface_at(wheel.position.x,wheel.position.z), normal_load[i], slip, slip_angle);
                wheel.velocity += (direction*forces.longitudinal+lateral*forces.lateral)*(h/wheel.mass);
                wheel_spin[i] -= forces.longitudinal*wheel.radius*h/inertia;
            }
            // Clamp angular braking impulse to zero so it never accelerates a
            // stopped wheel backwards. Optional ABS eases service braking on
            // a locked tire; the rear handbrake intentionally bypasses it.
            double service = brake;
            if (abs_enabled && locked_under_braking) service *= 0.35;
            const double braking_torque=650.0*service + (i<2 ? 1000.0*handbrake : 0.0);
            const double change=braking_torque*h/inertia;
            wheel_spin[i] -= std::clamp(wheel_spin[i], -change, change);
        }
        static const std::vector<flexdrive::Plane> bounds={{{0,1,0},0,0.02,0.08},{{1,0,0},-78,0.05,0.4},{{-1,0,0},-78,0.05,0.4},{{0,0,1},-78,0.05,0.4},{{0,0,-1},-78,0.05,0.4}};
        // The stiffer space frame needs smaller integration steps than the
        // contact/traction tick, even on the lowest quality setting.
        Vec3 previous[20];
        for (int i=0;i<20;++i) previous[i]=body.nodes[i].position;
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
        for (int i=0;i<20;++i) {
            auto &n=body.nodes[i];
            if (map != 0 || n.position.x < -10 || n.position.x > -2 || n.position.z < -20 || n.position.z > -10) continue;
            double height = (n.position.z + 20) * 0.2;
            double penetration = (height - n.position.y) * ramp_normal.y + n.radius;
            // A one-sided ramp surface must not pull nodes up from underneath
            // its upper edge. Only resolve crossings from above or a small
            // existing contact tolerance. Evaluate the previous position at
            // the nearest point of the finite ramp.
            const double previous_height=(std::clamp(previous[i].z,-20.0,-10.0)+20.0)*0.2;
            const double previous_clearance=(previous[i].y-previous_height)*ramp_normal.y-n.radius;
            if (penetration > 0 && previous_clearance > -0.06) {
                n.position += ramp_normal * penetration;
                double v = dot(n.velocity, ramp_normal);
                if (v < 0) n.velocity += ramp_normal * (-1.05 * v);
            }
        }
        // Flat landing at the ramp crest: a one-sided top with the same
        // previous-position guard as the ramp, so approaching its side from
        // below cannot teleport a vehicle onto the platform.
        if (map == 0) for (int i=0;i<20;++i) {
            auto &n=body.nodes[i];
            if (n.position.x < -10 || n.position.x > -2 || n.position.z <= -10 || n.position.z > -3) continue;
            const double penetration=2.0+n.radius-n.position.y;
            if (penetration>0 && previous[i].y-2.0-n.radius > -0.06) {
                n.position.y += penetration;
                if (n.velocity.y<0) n.velocity.y *= -0.02;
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
        // A damaged beam may plastically bend back under a later load. Keep
        // the reported damage history until repair rather than claiming the
        // vehicle healed merely because a rest length moved closer to its
        // original value. The geometry still follows the live solver nodes.
        damage_high_water=std::max(damage_high_water,current_damage());
    }
public:
    VehiclePhysics() { reset(Vec3{}); }
    void reset(Vec3 origin) {
        body=SoftBody{}; accumulator=0; damage_high_water=0;
        steer=0; steering_center=0; drive=0; brake=0; handbrake=0;
        for (int i=0;i<4;++i) { wheel_spin[i]=0; wheel_slip_ratio_[i]=0; wheel_slip_angle_[i]=0; }
        // Variants differ in dimensions, mass, spring tuning and motor force.
        const double half_width = variant == 1 ? 0.68 : (variant == 2 ? 0.84 : 0.72);
        const double half_length = variant == 1 ? 1.35 : (variant == 2 ? 1.65 : 1.45);
        const double mass = variant == 1 ? 60 : (variant == 2 ? 125 : 85);
        const double stiffness = variant == 1 ? 250000 : (variant == 2 ? 450000 : 270000);
        // Bottom and top corners: rear left/right, front left/right.
        for(int layer=0;layer<2;++layer) for(int end=0;end<2;++end) for(int side=0;side<2;++side)
            body.add_node({origin.x+(side?half_width:-half_width),origin.y+0.72+layer*0.65,origin.z+(end?half_length:-half_length)},mass,0.12);
        // Structural beams are much stiffer and more heavily damped than the
        // suspension. Yield remains below failure, so severe impacts can still
        // permanently change rest lengths instead of merely oscillating.
        for(int a=0;a<8;++a) for(int b=a+1;b<8;++b)
            body.add_beam(a,b,stiffness,2600,0.006,0.85);
        for(int i=0;i<4;++i) {
            auto p=body.nodes[i].position; p.x+=(i%2?0.18:-0.18); p.y=origin.y+0.38;
            p.z+=(i>=2?-0.35:0.35);
            body.add_node(p,variant == 2 ? 45 : 35,0.36);
            body.add_beam(i,8+i,22000,900,0.7,2.5);
            body.add_beam(4+i,8+i,10000,350,0.7,2.5);
            body.add_beam(i^1,8+i,7000,250,0.7,2.5);
        }
        // Independent front/rear crush-zone masses. They collide with the same
        // real geometry and yield before the passenger frame. The first 12
        // indices remain the chassis and suspension used by driving code.
        for (int end=0;end<2;++end) for (int layer=0;layer<2;++layer) for (int side=0;side<2;++side) {
            const int frame=4*layer+2*end+side;
            const Vec3 anchor=body.nodes[frame].position;
            const auto tip=body.add_node({origin.x+(side ? 0.86 : -0.86)*half_width,
                                          anchor.y+0.12,
                                          origin.z+(end ? 1 : -1)*(half_length+0.57)},12.0,0.08);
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
    // Ackermann geometry: the inside wheel turns farther than the outside.
    // Node 2 (-X) is driver-right for a +Z-facing car; node 3 is left.
    // Positive steering always denotes a driver-right turn.
    double steering_angle(int i) const {
        if (i < 2 || i > 3 || std::abs(steering_center) < 1e-8) return 0.0;
        const double half_width = variant == 1 ? 0.68 : (variant == 2 ? 0.84 : 0.72);
        const double half_length = variant == 1 ? 1.35 : (variant == 2 ? 1.65 : 1.45);
        const double radius = 2.0 * half_length / std::tan(std::abs(steering_center));
        const bool inside = steering_center > 0 ? i == 2 : i == 3;
        const double wheel_radius = std::max(0.1, radius + (inside ? -1.0 : 1.0) * (half_width + 0.18));
        return std::copysign(std::min(0.60, std::atan(2.0 * half_length / wheel_radius)), steering_center);
    }
    // Apply a world-space impulse to the whole vehicle without introducing
    // artificial torque. Contact impulses are handled independently per node.
    void apply_impulse(Vec3 impulse) {
        double total_mass=0;
        for (const auto& n: body.nodes) total_mass += n.mass;
        if (total_mass <= 0) return;
        for (auto& n: body.nodes) n.velocity += impulse*(1.0/total_mass);
    }
    // Surfaces match the visible prototype arena: crossed asphalt roads,
    // grass elsewhere, and a concrete ramp/platform. Off-road is grass.
    Surface surface_at(double x, double z) const {
        if (map == 1) return Surface::Grass;
        if (x >= -10 && x <= -2 && z >= -20 && z <= -3) return Surface::Concrete;
        if (std::abs(x) <= 7 || std::abs(z) <= 7) return Surface::DryAsphalt;
        return Surface::Grass;
    }
    double wheel_slip_ratio(int i) const { return i>=0 && i<4 ? wheel_slip_ratio_[i] : 0; }
    double wheel_slip_angle(int i) const { return i>=0 && i<4 ? wheel_slip_angle_[i] : 0; }
    void set_handbrake(double value) { handbrake=std::clamp(value,0.0,1.0); }
    void set_abs_enabled(bool value) { abs_enabled=value; }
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
    // Attachment groups are the real beams connecting each crush-zone node
    // to the passenger frame. This is diagnostic groundwork, not a claim
    // that rendered panels are already detachable.
    std::array<int,2> attachment_group(int end) const {
        if (end != 0 && end != 1) return {0,0};
        const std::size_t first = end == 0 ? 12 : 16;
        int broken=0, total=0;
        for (const auto &beam : body.beams) {
            const bool a_tip=beam.a>=first && beam.a<first+4;
            const bool b_tip=beam.b>=first && beam.b<first+4;
            if ((a_tip && beam.b<8) || (b_tip && beam.a<8)) {
                ++total;
                if (beam.broken) ++broken;
            }
        }
        return {broken,total};
    }
    std::vector<BeamFracture> take_fractures() { return body.take_fractures(); }
    int broken_beams() const {
        int count=0;
        for (const auto &beam : body.beams) if (beam.broken) ++count;
        return count;
    }
    int beam_count() const { return static_cast<int>(body.beams.size()); }
    double current_damage() const { double total=0; for(const auto &b:body.beams) total+=b.broken?1:std::min(1.0,std::abs(b.rest_length/b.original_length-1.0)*4); return body.beams.empty()?0:total/body.beams.size(); }
    double damage() const { return std::max(damage_high_water,current_damage()); }
};
} // namespace flexdrive
