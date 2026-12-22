#include "vehicle.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <algorithm>
using namespace godot;

class FlexVehicle : public RefCounted {
    GDCLASS(FlexVehicle, RefCounted)
    flexdrive::VehiclePhysics physics;
    int visual_variant = 0;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("reset", "origin"), &FlexVehicle::reset);
        ClassDB::bind_method(D_METHOD("set_controls", "steering", "throttle", "brake"), &FlexVehicle::set_controls);
        ClassDB::bind_method(D_METHOD("apply_impulse", "impulse"), &FlexVehicle::apply_impulse);
        ClassDB::bind_method(D_METHOD("advance", "delta"), &FlexVehicle::advance);
        ClassDB::bind_method(D_METHOD("positions"), &FlexVehicle::positions);
        ClassDB::bind_method(D_METHOD("velocities"), &FlexVehicle::velocities);
        ClassDB::bind_method(D_METHOD("speed"), &FlexVehicle::speed);
        ClassDB::bind_method(D_METHOD("steering_angle", "wheel"), &FlexVehicle::steering_angle);
        ClassDB::bind_method(D_METHOD("rpm"), &FlexVehicle::rpm);
        ClassDB::bind_method(D_METHOD("gear"), &FlexVehicle::gear);
        ClassDB::bind_method(D_METHOD("damage"), &FlexVehicle::damage);
        ClassDB::bind_method(D_METHOD("broken_beams"), &FlexVehicle::broken_beams);
        ClassDB::bind_method(D_METHOD("beam_count"), &FlexVehicle::beam_count);
        ClassDB::bind_method(D_METHOD("collide", "other"), &FlexVehicle::collide);
        ClassDB::bind_method(D_METHOD("set_quality", "level"), &FlexVehicle::set_quality);
        ClassDB::bind_method(D_METHOD("set_variant", "kind"), &FlexVehicle::set_variant);
        ClassDB::bind_method(D_METHOD("set_map", "kind"), &FlexVehicle::set_map);
        ClassDB::bind_method(D_METHOD("set_handbrake", "amount"), &FlexVehicle::set_handbrake);
        ClassDB::bind_method(D_METHOD("set_abs_enabled", "enabled"), &FlexVehicle::set_abs_enabled);
        ClassDB::bind_method(D_METHOD("wheel_slip_ratio", "wheel"), &FlexVehicle::wheel_slip_ratio);
        ClassDB::bind_method(D_METHOD("wheel_slip_angle", "wheel"), &FlexVehicle::wheel_slip_angle);
        ClassDB::bind_method(D_METHOD("wheel_surface", "wheel"), &FlexVehicle::wheel_surface);
        ClassDB::bind_method(D_METHOD("attachment_group", "end"), &FlexVehicle::attachment_group);
        ClassDB::bind_method(D_METHOD("take_fractures"), &FlexVehicle::take_fractures);
        ClassDB::bind_method(D_METHOD("deform_surface", "arrays", "offsets"), &FlexVehicle::deform_surface);
    }
public:
    // Piecewise-trilinear free-form deformation of an imported surface. Offsets are
    // expressed in the vehicle frame in solver node order (rear/front,
    // left/right, bottom/top). The deformation Jacobian transforms normals
    // and tangents, preserving smooth source normals and normal-map space.
    Array deform_surface(const Array &source, const PackedVector3Array &offsets) const {
        if (source.size() < 13 || (offsets.size() != 8 && offsets.size() != 16)) return source;
        Array result = source.duplicate();
        if (source[0].get_type() != Variant::PACKED_VECTOR3_ARRAY) return source;
        PackedVector3Array vertices = source[0];
        PackedVector3Array normals;
        PackedFloat32Array tangents;
        if (source[1].get_type() == Variant::PACKED_VECTOR3_ARRAY) normals = source[1];
        if (source[2].get_type() == Variant::PACKED_FLOAT32_ARRAY) tangents = source[2];
        const int count = vertices.size();
        const bool has_normals = normals.size() == count;
        const bool has_tangents = tangents.size() == count * 4;
        auto *vout = vertices.ptrw();
        auto *nout = has_normals ? normals.ptrw() : nullptr;
        auto *tout = has_tangents ? tangents.ptrw() : nullptr;
        const auto *o = offsets.ptr();
        const float half_width = visual_variant == 1 ? 0.68f : (visual_variant == 2 ? 0.84f : 0.72f);
        const float half_length = visual_variant == 1 ? 1.35f : (visual_variant == 2 ? 1.65f : 1.45f);
        for (int i=0;i<count;++i) {
            Vector3 p = vout[i];
            // Smooth trilinear weights, clamped outside the frame. End panels
            // follow the nearest front/rear cross-section, not a fake damage mesh.
            float u=std::clamp((p.x+half_width)/(2.0f*half_width),0.0f,1.0f);
            float v=std::clamp((p.y-0.72f)/0.65f,0.0f,1.0f);
            // Interior interpolates between frame ends. Exterior nose and
            // tail instead interpolate to their own simulated crush nodes.
            float z0=-half_length, z1=half_length;
            int zone=0;
            if (offsets.size()==16 && p.z < -half_length) { z0=-half_length-0.57f; z1=-half_length; zone=-1; }
            if (offsets.size()==16 && p.z >  half_length) { z0= half_length; z1= half_length+0.57f; zone= 1; }
            const float w=std::clamp((p.z-z0)/(z1-z0),0.0f,1.0f);
            Vector3 displacement, dx, dy, dz;
            for (int layer=0;layer<2;++layer) for(int side=0;side<2;++side) {
                const int frame_rear=layer*4+side, frame_front=layer*4+2+side;
                const int first=zone==-1 ? 8+layer*2+side : (zone==1 ? frame_front : frame_rear);
                const int last=zone==-1 ? frame_rear : (zone==1 ? 12+layer*2+side : frame_front);
                Vector3 d=o[first]*(1-w)+o[last]*w;
                float a=side?u:1-u, b=layer?v:1-v;
                displacement += d*(a*b);
                dx += d*((side?1.0f:-1.0f)*b);
                dy += d*(a*(layer?1.0f:-1.0f));
                dz += (o[last]-o[first])*(a*b);
            }
            vout[i] = p+displacement;
            if (has_normals || has_tangents) {
                dx *= p.x > -half_width && p.x < half_width ? 1.0f/(2.0f*half_width) : 0.0f;
                dy *= p.y > 0.72f && p.y < 1.37f ? 1.0f/0.65f : 0.0f;
                dz *= p.z > z0 && p.z < z1 ? 1.0f/(z1-z0) : 0.0f;
                Basis jacobian;
                jacobian.set_column(0,Vector3(1,0,0)+dx);
                jacobian.set_column(1,Vector3(0,1,0)+dy);
                jacobian.set_column(2,Vector3(0,0,1)+dz);
                if (std::abs(jacobian.determinant()) > 1e-5) {
                    if (has_normals) nout[i] = jacobian.inverse().transposed().xform(nout[i]).normalized();
                    if (has_tangents) {
                        Vector3 t=jacobian.xform(Vector3(tout[i*4],tout[i*4+1],tout[i*4+2])).normalized();
                        tout[i*4]=t.x; tout[i*4+1]=t.y; tout[i*4+2]=t.z;
                    }
                }
            }
        }
        result[0] = vertices;
        if (has_normals) result[1] = normals;
        if (has_tangents) result[2] = tangents;
        return result;
    }
    void reset(Vector3 p) { physics.reset({p.x,p.y,p.z}); }
    void set_controls(double s, double t, double b) { physics.set_controls(s,t,b); }
    void apply_impulse(Vector3 impulse) { physics.apply_impulse({impulse.x,impulse.y,impulse.z}); }
    void set_variant(int value) { visual_variant = std::clamp(value, 0, 2); physics.set_variant(value); }
    void set_map(int value) { physics.set_map(value); }
    void set_handbrake(double value) { physics.set_handbrake(value); }
    void set_abs_enabled(bool value) { physics.set_abs_enabled(value); }
    double wheel_slip_ratio(int wheel) const { return physics.wheel_slip_ratio(wheel); }
    double wheel_slip_angle(int wheel) const { return physics.wheel_slip_angle(wheel); }
    int wheel_surface(int wheel) const {
        if (wheel < 0 || wheel > 3) return -1;
        const auto &p=physics.nodes()[8+wheel].position;
        return static_cast<int>(physics.surface_at(p.x,p.z));
    }
    Array attachment_group(int end) const {
        auto group=physics.attachment_group(end);
        Array result;
        result.push_back(group[0]); result.push_back(group[1]);
        return result;
    }
    void set_quality(int q) { physics.set_quality(q); }
    void advance(double dt) { physics.advance(dt); }
    double speed() const { return physics.speed(); }
    double steering_angle(int wheel) const { return physics.steering_angle(wheel); }
    double rpm() const { return physics.rpm(); }
    int gear() const { return physics.gear(); }
    double damage() const { return physics.damage(); }
    Array take_fractures() {
        Array result;
        for (const auto &event : physics.take_fractures()) {
            Dictionary item;
            item["beam"] = static_cast<int64_t>(event.beam);
            item["node_a"] = static_cast<int64_t>(event.a);
            item["node_b"] = static_cast<int64_t>(event.b);
            // These describe solver beam regions, not detachable mesh parts.
            const auto a=event.a, b=event.b;
            const bool frame_tip_rear=(a<8 && b>=12 && b<16) || (b<8 && a>=12 && a<16);
            const bool frame_tip_front=(a<8 && b>=16 && b<20) || (b<8 && a>=16 && a<20);
            const bool wheel=(a>=8 && a<12) || (b>=8 && b<12);
            item["region"] = frame_tip_front ? "front_attachment" : (frame_tip_rear ? "rear_attachment" : (wheel ? "suspension" : "structure"));
            item["position_a"] = Vector3(event.position_a.x,event.position_a.y,event.position_a.z);
            item["position_b"] = Vector3(event.position_b.x,event.position_b.y,event.position_b.z);
            item["velocity_a"] = Vector3(event.velocity_a.x,event.velocity_a.y,event.velocity_a.z);
            item["velocity_b"] = Vector3(event.velocity_b.x,event.velocity_b.y,event.velocity_b.z);
            item["strain"] = event.strain;
            result.push_back(item);
        }
        return result;
    }
    int broken_beams() const { return physics.broken_beams(); }
    int beam_count() const { return physics.beam_count(); }
    void collide(const Ref<FlexVehicle>& other) { if (other.is_valid()) physics.collide(other->physics); }
    PackedVector3Array velocities() const {
        PackedVector3Array result;
        for (const auto& node : physics.nodes()) result.push_back(Vector3(node.velocity.x,node.velocity.y,node.velocity.z));
        return result;
    }
    PackedVector3Array positions() const {
        PackedVector3Array result;
        for (const auto& node : physics.nodes()) result.push_back(Vector3(node.position.x,node.position.y,node.position.z));
        return result;
    }
};

void initialize_flex(ModuleInitializationLevel level) { if(level==MODULE_INITIALIZATION_LEVEL_SCENE) GDREGISTER_CLASS(FlexVehicle); }
void uninitialize_flex(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT flexdrive_init(GDExtensionInterfaceGetProcAddress get, GDExtensionClassLibraryPtr lib, GDExtensionInitialization *init) {
    GDExtensionBinding::InitObject obj(get,lib,init); obj.register_initializer(initialize_flex); obj.register_terminator(uninitialize_flex); obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE); return obj.init();
}
