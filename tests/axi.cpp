#include <cassert>
#include "AXI4_Lite_CPP_FSM.h"
int main() {
    VtopCPU cpu;
    AXI4_Lite_Slave bus(cpu);
    auto tick = [&] { bus.eval_axi(bus.sample_axi()); };
    tick(); cpu.rst_n = 1;
    // Independent address and data channels, byte strobes, held response.
    cpu.axi_awaddr = 0x10000000; cpu.axi_awvalid = 1; tick();
    assert(!cpu.axi_awready && !cpu.axi_bvalid);
    cpu.axi_awvalid = 0; cpu.axi_wvalid = 1;
    cpu.axi_wdata = 0xdeadbeef; cpu.axi_wstrb = 5; tick();
    cpu.axi_wvalid = 0;
    assert(bus.fetch_instruction(0x10000000) == 0x00ad00ef);
    assert(cpu.axi_bvalid && cpu.axi_bresp == 0);
    tick(); assert(cpu.axi_bvalid);
    cpu.axi_bready = 1; tick(); assert(!cpu.axi_bvalid);
    cpu.axi_bready = 0;
    // A read response must remain stable under backpressure.
    cpu.axi_araddr = 0x10000000; cpu.axi_arvalid = 1; tick();
    cpu.axi_arvalid = 0;
    assert(cpu.axi_rvalid && cpu.axi_rdata == 0x00ad00ef);
    cpu.axi_araddr = 0x13000000; tick();
    assert(cpu.axi_rvalid && cpu.axi_rdata == 0x00ad00ef);
    cpu.axi_rready = 1; tick(); assert(!cpu.axi_rvalid);
    // Data-before-address and reset with an incomplete transaction.
    cpu.axi_wvalid = 1; cpu.axi_wdata = 0x12345678; cpu.axi_wstrb = 15; tick();
    cpu.axi_wvalid = 0; assert(!cpu.axi_bvalid);
    cpu.rst_n = 0; tick(); cpu.rst_n = 1;
    cpu.axi_awvalid = 1; tick(); cpu.axi_awvalid = 0;
    assert(!cpu.axi_bvalid);
    cpu.axi_wvalid = 1; cpu.axi_wdata = 0x87654321; tick();
    assert(bus.fetch_instruction(0x10000000) == 0x87654321);
    // Loaded WAD length and timer are exposed without host pointers.
    bus.mmio_wad_size = 4196020; bus.mmio_timer_ticks = 0xfedcba98;
    assert(bus.fetch_instruction(0x30000010) == 4196020);
    assert(bus.fetch_instruction(0x30000004) == 0xfedcba98);
    // All byte-enable patterns on RAM/VRAM, including their final word.
    for (uint32_t base : {0x10000000u, 0x13fffffcu, 0x20000000u, 0x200ffffcu}) {
        for (unsigned mask = 0; mask < 16; ++mask) {
            cpu.rst_n = 0; tick(); cpu.rst_n = 1;
            cpu.axi_arvalid = cpu.axi_rready = cpu.axi_bready = 0;
            cpu.axi_awaddr = base;
            cpu.axi_awvalid = cpu.axi_wvalid = 1;
            cpu.axi_wstrb = 15; cpu.axi_wdata = 0x11223344; tick();
            cpu.axi_awvalid = cpu.axi_wvalid = 0;
            cpu.axi_bready = 1; tick(); cpu.axi_bready = 0;
            cpu.axi_awvalid = cpu.axi_wvalid = 1;
            cpu.axi_wstrb = mask; cpu.axi_wdata = 0xaabbccdd; tick();
            uint32_t expected = 0x11223344;
            for (unsigned i = 0; i < 4; ++i)
                if (mask & (1u << i))
                    expected = (expected & ~(0xffu << (8*i))) | (0xaabbccddu & (0xffu << (8*i)));
            assert(bus.fetch_instruction(base) == expected);
            cpu.axi_awvalid = cpu.axi_wvalid = 0;
            cpu.axi_araddr = base; cpu.axi_arvalid = 1; tick();
            assert(cpu.axi_rvalid && cpu.axi_rresp == 0 && cpu.axi_rdata == expected);
        }
    }
    bus.rom[0] = 0x12; bus.rom[1] = 0x34; bus.rom[2] = 0x56; bus.rom[3] = 0x78;
    bus.rom[4] = 0x9a;
    assert(bus.fetch_instruction(0) == 0x78563412);
    assert(bus.fetch_instruction(1) == 0x9a785634);
    assert(bus.fetch_instruction(0x01000000) == 0x13);
    assert(bus.fetch_instruction(0x13fffffe) == 0x13);
    cpu.rst_n = 0; tick(); cpu.rst_n = 1;
    cpu.axi_arvalid = 0;
    cpu.axi_awvalid = cpu.axi_wvalid = 1;
    cpu.axi_awaddr = 0; cpu.axi_wstrb = 15; tick();
    assert(cpu.axi_bresp == 2 && bus.bus_error);
    assert(bus.fetch_instruction(0) == 0x78563412); // ROM stays read-only.
    std::cout << "PASS: AXI channel ordering, backpressure, reset, strobes and MMIO\n";
}
