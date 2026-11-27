#pragma once
#include <cstdint>
struct VtopCPU {
    uint8_t rst_n = 0;
    uint8_t axi_awvalid = 0, axi_awready = 0, axi_wvalid = 0, axi_wready = 0;
    uint8_t axi_bvalid = 0, axi_bready = 0, axi_bresp = 0;
    uint8_t axi_arvalid = 0, axi_arready = 0, axi_rvalid = 0, axi_rready = 0, axi_rresp = 0;
    uint8_t axi_wstrb = 0;
    uint32_t axi_awaddr = 0, axi_araddr = 0, axi_wdata = 0, axi_rdata = 0;
};
