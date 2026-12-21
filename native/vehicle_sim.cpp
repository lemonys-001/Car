#include "vehicle.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <algorithm>
using namespace godot;

class FlexVehicle : public RefCounted {
    GDCLASS(FlexVehicle, RefCounted)
    flexdrive::VehiclePhysics physics;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("reset", "origin"), &FlexVehicle::reset);
        ClassDB::bind_method(D_METHOD("set_controls", "steering", "throttle", "brake"), &FlexVehicle::set_controls);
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
        ClassDB::bind_method(D_METHOD("deform_surface", "arrays", "offsets"), &FlexVehicle::deform_surface);
    }
public:
    // Trilinear free-form deformation of an imported surface. Offsets are
    // expressed in the vehicle frame in solver node order (rear/front,
    // left/right, bottom/top). The deformation Jacobian transforms normals
    // and tangents, preserving smooth source normals and normal-map space.
    Array deform_surface(const Array &source, const PackedVector3Array &offsets) const {
        if (source.size() < 13 || offsets.size() != 8) return source;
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
        for (int i=0;i<count;++i) {
            Vector3 p = vout[i];
            // Smooth trilinear weights, clamped outside the frame. End panels
            // follow the nearest front/rear cross-section, not a fake damage mesh.
            float u=std::clamp((p.x+0.72f)/1.44f,0.0f,1.0f);
            float v=std::clamp((p.y-0.72f)/0.65f,0.0f,1.0f);
            float w=std::clamp((p.z+1.45f)/2.90f,0.0f,1.0f);
            Vector3 displacement, dx, dy, dz;
            for (int layer=0;layer<2;++layer) for(int end=0;end<2;++end) for(int side=0;side<2;++side) {
                const Vector3 &d=o[layer*4+end*2+side];
                float a=side?u:1-u, b=layer?v:1-v, c=end?w:1-w;
                displacement += d*(a*b*c);
                dx += d*((side?1.0f:-1.0f)*b*c);
                dy += d*(a*(layer?1.0f:-1.0f)*c);
                dz += d*(a*b*(end?1.0f:-1.0f));
            }
            vout[i] = p+displacement;
            if (has_normals || has_tangents) {
                dx *= p.x > -0.72f && p.x < 0.72f ? 1.0f/1.44f : 0.0f;
                dy *= p.y > 0.72f && p.y < 1.37f ? 1.0f/0.65f : 0.0f;
                dz *= p.z > -1.45f && p.z < 1.45f ? 1.0f/2.90f : 0.0f;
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
    void set_variant(int value) { physics.set_variant(value); }
    void set_map(int value) { physics.set_map(value); }
    void set_quality(int q) { physics.set_quality(q); }
    void advance(double dt) { physics.advance(dt); }
    double speed() const { return physics.speed(); }
    double steering_angle(int wheel) const { return physics.steering_angle(wheel); }
    double rpm() const { return physics.rpm(); }
    int gear() const { return physics.gear(); }
    double damage() const { return physics.damage(); }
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
