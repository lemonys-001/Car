#include "vehicle.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
using namespace godot;

class FlexVehicle : public RefCounted {
    GDCLASS(FlexVehicle, RefCounted)
    flexdrive::VehiclePhysics physics;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("reset", "origin"), &FlexVehicle::reset);
        ClassDB::bind_method(D_METHOD("set_controls", "steering", "throttle", "brake"), &FlexVehicle::set_controls);
        ClassDB::bind_method(D_METHOD("advance", "delta"), &FlexVehicle::advance);
        ClassDB::bind_method(D_METHOD("apply_impulse", "impulse"), &FlexVehicle::apply_impulse);
        ClassDB::bind_method(D_METHOD("mass"), &FlexVehicle::mass);
        ClassDB::bind_method(D_METHOD("positions"), &FlexVehicle::positions);
        ClassDB::bind_method(D_METHOD("velocities"), &FlexVehicle::velocities);
        ClassDB::bind_method(D_METHOD("speed"), &FlexVehicle::speed);
        ClassDB::bind_method(D_METHOD("rpm"), &FlexVehicle::rpm);
        ClassDB::bind_method(D_METHOD("gear"), &FlexVehicle::gear);
        ClassDB::bind_method(D_METHOD("damage"), &FlexVehicle::damage);
        ClassDB::bind_method(D_METHOD("broken_beams"), &FlexVehicle::broken_beams);
        ClassDB::bind_method(D_METHOD("beam_count"), &FlexVehicle::beam_count);
        ClassDB::bind_method(D_METHOD("collide", "other"), &FlexVehicle::collide);
        ClassDB::bind_method(D_METHOD("set_quality", "level"), &FlexVehicle::set_quality);
        ClassDB::bind_method(D_METHOD("set_variant", "kind"), &FlexVehicle::set_variant);
        ClassDB::bind_method(D_METHOD("set_map", "kind"), &FlexVehicle::set_map);
    }
public:
    void reset(Vector3 p) { physics.reset({p.x,p.y,p.z}); }
    void set_controls(double s, double t, double b) { physics.set_controls(s,t,b); }
    void set_variant(int value) { physics.set_variant(value); }
    void set_map(int value) { physics.set_map(value); }
    void set_quality(int q) { physics.set_quality(q); }
    void advance(double dt) { physics.advance(dt); }
    void apply_impulse(Vector3 impulse) { physics.apply_impulse({impulse.x, impulse.y, impulse.z}); }
    double mass() const { double result=0; for (const auto &node : physics.nodes()) result += node.mass; return result; }
    double speed() const { return physics.speed(); }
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
