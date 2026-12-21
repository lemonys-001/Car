#include "../src/vehicle.hpp"
#include <chrono>
#include <iostream>
#include <vector>

int main() {
    using namespace flexdrive;
    for (int count : {1, 8}) {
        std::vector<VehiclePhysics> vehicles(count);
        for (int i=0; i<count; ++i) {
            vehicles[i].reset({double(i)*4.0, 0, -8});
            vehicles[i].set_controls(0.2, 1, 0);
        }
        auto start=std::chrono::steady_clock::now();
        constexpr int frames=600;
        for (int frame=0; frame<frames; ++frame) {
            for (auto &vehicle:vehicles) vehicle.advance(1.0/60.0);
            for (int a=0; a<count; ++a) for(int b=a+1; b<count; ++b)
                vehicles[a].collide(vehicles[b]);
        }
        double ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
        std::cout << count << " vehicles: " << ms/frames << " ms per simulated frame (C++ physics only)\n";
    }
}
