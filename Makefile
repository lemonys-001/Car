CXX ?= c++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra -Wpedantic
.PHONY: test bench clean
test: build/soft_body_test build/vehicle_test
	./build/soft_body_test
	./build/vehicle_test
build/soft_body_test: src/soft_body.cpp src/soft_body.hpp tests/soft_body_test.cpp
	mkdir -p build
	$(CXX) $(CXXFLAGS) src/soft_body.cpp tests/soft_body_test.cpp -o $@
build/vehicle_test: src/soft_body.cpp src/soft_body.hpp src/vehicle.hpp tests/vehicle_test.cpp
	mkdir -p build
	$(CXX) $(CXXFLAGS) src/soft_body.cpp tests/vehicle_test.cpp -o $@
bench: build/benchmark
	./build/benchmark
build/benchmark: src/soft_body.cpp src/soft_body.hpp src/vehicle.hpp tests/benchmark.cpp
	mkdir -p build
	$(CXX) $(CXXFLAGS) src/soft_body.cpp tests/benchmark.cpp -o $@
clean:
	rm -rf build
