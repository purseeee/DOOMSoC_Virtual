#pragma once
#include <vector>
#include <cstdint>
#include <iostream>
#include <fstream>
#include "VtopCPU.h"

class AXI4_Lite_Slave {
    public:
        VtopCPU &cpu;

        const uint32_t ROM_BASE  = 0x00000000; const uint32_t ROM_SIZE  = 16 * 1024 * 1024;
        const uint32_t RAM_BASE  = 0x10000000; const uint32_t RAM_SIZE  = 64 * 1024 * 1024;
        const uint32_t VRAM_BASE = 0x20000000; const uint32_t VRAM_SIZE = 1 * 1024 * 1024;
        const uint32_t MMIO_BASE = 0x30000000; const uint32_t MMIO_SIZE = 4096;

        std::vector<uint8_t> rom;
        std::vector<uint8_t> ram;
        std::vector<uint8_t> vram;

        // MMIO Registers
        uint32_t mmio_keyboard_state = 0;
        uint32_t mmio_timer_ticks = 0;
        bool mmio_swap_frame = false;
        uint32_t mmio_wad_size = 0;
        bool guest_exited = false;
        uint32_t guest_status = 0;
        bool bus_error = false;

    private:

        bool aw_latched = false;
        uint32_t latched_awaddr = 0;
        bool w_latched = false;
        uint32_t latched_wdata = 0;
        uint8_t  latched_wstrb = 0;

        // Decode ordinary memory once per word. Byte assembly remains portable
        // across host alignment and endianness; MMIO retains byte semantics.
        uint8_t *word_pointer(uint32_t addr, bool writable) {
            if (!writable && addr <= ROM_SIZE - 4) return rom.data() + addr;
            if (addr - RAM_BASE <= RAM_SIZE - 4) return ram.data() + (addr - RAM_BASE);
            if (addr - VRAM_BASE <= VRAM_SIZE - 4) return vram.data() + (addr - VRAM_BASE);
            return nullptr;
        }
        bool read_word(uint32_t addr, uint32_t &value) {
            if (const auto *p = word_pointer(addr, false)) {
                value = uint32_t(p[0]) | (uint32_t(p[1]) << 8)
                      | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
                return true;
            }
            bool ok = true;
            value = 0;
            for (unsigned i = 0; i < 4; ++i) {
                uint8_t byte = 0;
                ok &= read_byte(addr + i, byte);
                value |= uint32_t(byte) << (8*i);
            }
            return ok;
        }
        bool write_word(uint32_t addr, uint32_t value, uint8_t strobe) {
            if (auto *p = word_pointer(addr, true)) {
                for (unsigned i = 0; i < 4; ++i)
                    if (strobe & (1u << i)) p[i] = value >> (8*i);
                return true;
            }
            bool ok = true;
            for (unsigned i = 0; i < 4; ++i)
                if (strobe & (1u << i)) ok &= write_byte(addr + i, value >> (8*i));
            return ok;
        }

        // --- INTERNAL INTERCONNECT DECODER ---
        bool write_byte(uint32_t addr, uint8_t data) {
            if (addr >= RAM_BASE && addr < RAM_BASE + RAM_SIZE) {
                ram[addr - RAM_BASE] = data; return true;
            } else if (addr >= VRAM_BASE && addr < VRAM_BASE + VRAM_SIZE) {
                vram[addr - VRAM_BASE] = data; return true;
            } else if (addr >= MMIO_BASE && addr < MMIO_BASE + MMIO_SIZE) {
                uint32_t offset = addr - MMIO_BASE;
                if (offset >= 8 && offset < 12) {
                    mmio_swap_frame = true;
                }
                else if (offset >= 20 && offset < 24) {
                    guest_exited = true;
                    guest_status |= uint32_t(data) << (8 * (offset - 20));
                }
                else if (offset == 12) {
                    std::cout << (char)data;
                    std::cout.flush();
                }
                return true;
            }
            return false;
        }

        bool read_byte(uint32_t addr, uint8_t &data) {
            if (addr >= ROM_BASE && addr < ROM_BASE + ROM_SIZE) {
                data = rom[addr - ROM_BASE]; return true;
            } else if (addr >= RAM_BASE && addr < RAM_BASE + RAM_SIZE) {
                data = ram[addr - RAM_BASE]; return true;
            } else if (addr >= VRAM_BASE && addr < VRAM_BASE + VRAM_SIZE) {
                data = vram[addr - VRAM_BASE]; return true;
            } else if (addr >= MMIO_BASE && addr < MMIO_BASE + MMIO_SIZE) {
                uint32_t offset = addr - MMIO_BASE;
                if (offset < 4) {
                    data = (mmio_keyboard_state >> (8 * offset)) & 0xFF;
                } else if (offset >= 4 && offset < 8) {
                    data = (mmio_timer_ticks >> (8 * (offset - 4))) & 0xFF;
                } else if (offset >= 16 && offset < 20) {
                    data = (mmio_wad_size >> (8 * (offset - 16))) & 0xff;
                } else {
                    data = 0;
                }
                return true;
            }
            // Simply return false here. eval_axi() handles the hardware error.
            return false;
        }

    public:
        AXI4_Lite_Slave(VtopCPU &top_cpu) : cpu(top_cpu) {
            rom.resize(ROM_SIZE, 0);
            ram.resize(RAM_SIZE, 0);
            vram.resize(VRAM_SIZE, 0);
        }

        uint32_t fetch_instruction(uint32_t addr) {
            uint32_t value;
            return read_word(addr, value) ? value : 0x00000013;
        }

        bool load_binary(const std::string& filename, uint32_t base_address) {
            std::ifstream file(filename, std::ios::binary | std::ios::ate);
            if (!file) {
                std::cout << "[ERROR] Could not open " << filename << std::endl;
                return false;
            }
            std::streamsize size = file.tellg();
            file.seekg(0, std::ios::beg);

            if (size <= 0 || uint64_t(base_address) + size > uint64_t(RAM_BASE) + RAM_SIZE
                || (base_address < RAM_BASE && uint64_t(base_address) + size > ROM_SIZE)) return false;
            if (base_address == 0x13000000) mmio_wad_size = size;
            std::vector<uint8_t> buffer(size);
            if (file.read(reinterpret_cast<char*>(buffer.data()), size)) {
                for (size_t i = 0; i < static_cast<size_t>(size); i++) {
                    uint32_t addr = base_address + i;

                    // VIP Pass: Bypass the hardware write_byte restriction during boot loading
                    if (addr >= ROM_BASE && addr < ROM_BASE + ROM_SIZE) {
                        rom[addr - ROM_BASE] = buffer[i];
                    } else {
                        if (!write_byte(addr, buffer[i])) return false;
                    }
                }
                std::cout << "[LOADER] Loaded " << std::dec << size << " bytes from " << filename
                          << " at 0x" << std::hex << base_address << std::endl;
                return true;
            }
            return false;
        }

        struct Request {
            bool aw, w, ar, b, r;
            uint32_t awaddr, wdata, araddr;
            uint8_t wstrb;
        };
        Request sample_axi() const {
            return {bool(cpu.axi_awvalid && cpu.axi_awready),
                    bool(cpu.axi_wvalid && cpu.axi_wready),
                    bool(cpu.axi_arvalid && cpu.axi_arready),
                    bool(cpu.axi_bvalid && cpu.axi_bready),
                    bool(cpu.axi_rvalid && cpu.axi_rready),
                    cpu.axi_awaddr, cpu.axi_wdata, cpu.axi_araddr, cpu.axi_wstrb};
        }
        // Called after the edge, with requests sampled BEFORE the edge.
        void eval_axi(const Request &q) {
            if (!cpu.rst_n) {
                aw_latched = w_latched = false;
                cpu.axi_bvalid = cpu.axi_rvalid = 0;
                cpu.axi_awready = cpu.axi_wready = cpu.axi_arready = 1;
                return;
            }
            if (q.b) cpu.axi_bvalid = 0;
            if (q.r) cpu.axi_rvalid = 0;
            if (q.aw) { latched_awaddr = q.awaddr; aw_latched = true; }
            if (q.w) { latched_wdata = q.wdata; latched_wstrb = q.wstrb; w_latched = true; }
            if (aw_latched && w_latched && !cpu.axi_bvalid) {
                bool ok = write_word(latched_awaddr & ~3u, latched_wdata, latched_wstrb);
                cpu.axi_bresp = ok ? 0 : 2;
                cpu.axi_bvalid = 1;
                aw_latched = w_latched = false;
                if (!ok) { bus_error = true; std::cerr << "[BUS] Invalid write at 0x" << std::hex << latched_awaddr << '\n'; }
            }
            if (q.ar) {
                uint32_t value = 0;
                bool ok = read_word(q.araddr & ~3u, value);
                cpu.axi_rdata = value;
                cpu.axi_rresp = ok ? 0 : 2;
                cpu.axi_rvalid = 1;
                if (!ok) { bus_error = true; std::cerr << "[BUS] Invalid read at 0x" << std::hex << q.araddr << '\n'; }
            }
            cpu.axi_awready = !aw_latched && !cpu.axi_bvalid;
            cpu.axi_wready = !w_latched && !cpu.axi_bvalid;
            cpu.axi_arready = !cpu.axi_rvalid;
        }
};
