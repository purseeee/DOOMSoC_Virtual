.PHONY: all guest simulator test

# Override these for a portable binary: SIM_CFLAGS=-O3 SIM_LDFLAGS=-lSDL2
SIM_CFLAGS ?= -O3 -march=native -flto
SIM_LDFLAGS ?= -lSDL2 -flto
SIM_MDIR ?= obj_dir
all: guest simulator

guest:
	bash doomgeneric/doomgeneric/build.sh

simulator:
	verilator -Wall -Wno-fatal -O3 --cc RTL/topCPU.sv -I./RTL --exe "$(CURDIR)/main.cpp" -Mdir $(SIM_MDIR) \
		-CFLAGS "$(SIM_CFLAGS)" -LDFLAGS "$(SIM_LDFLAGS)" --build -j 4 -MAKEFLAGS "OBJCACHE= OPT_FAST=-O3"

test: simulator
	mkdir -p tests/build
	$(CXX) -std=c++17 -O2 -Wall -Wextra -Itests/axi -I. tests/axi.cpp -o tests/build/axi
	./tests/build/axi
	bash tests/runtime.sh
	verilator --binary --timing --assert -Wno-fatal --top-module math_tb \
		-Mdir tests/build/math_obj -MAKEFLAGS "OBJCACHE=" \
		tests/math_tb.sv RTL/fsm_m_extension.sv RTL/divider_33x33.sv
	./tests/build/math_obj/Vmath_tb

.PHONY: test-csr
test-csr:
	bash tests/csr/build_program.sh
	verilator --binary --timing --assert -Wno-fatal --top-module tb_csr -I./RTL \
		-Mdir tests/build/csr/obj -MAKEFLAGS "OBJCACHE=" tests/csr/tb_csr.sv RTL/topCPU.sv
	./tests/build/csr/obj/Vtb_csr
