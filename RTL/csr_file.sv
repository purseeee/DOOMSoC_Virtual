`timescale 1ns / 1ps
// Machine-only CSR bank. No external interrupt controller, S/U modes, or FPU.
module csr_file (
    input logic clk, rst_n,
    input logic [11:0] csr_addr,
    input logic [31:0] csr_write_data,
    input logic csr_re, csr_write_intent, csr_we,
    input logic instr_retired,
    input logic trap_valid,
    input logic [31:0] trap_pc, trap_instruction,
    output logic [31:0] csr_read_data, trap_vector,
    output logic csr_addr_invalid
);
    logic [31:0] mstatus, mtvec, mscratch, mepc, mcause, mtval;
    logic [63:0] mcycle, minstret;
    logic [2:0] mcountinhibit;
    logic [31:0] read_value;
    logic implemented;
    localparam logic [31:0] MISA_VALUE = 32'h40001100; // RV32, I and M

    assign trap_vector = {mtvec[31:2], 2'b00}; // Synchronous exceptions use BASE.
    assign csr_addr_invalid = !implemented ||
                              (csr_write_intent && csr_addr[11:10] == 2'b11);
    assign csr_read_data = csr_re ? read_value : 32'b0;

    always_comb begin
        read_value = 0;
        implemented = 1;
        case (csr_addr)
            12'hF11, 12'hF12, 12'hF13, 12'hF14: read_value = 0;
            12'h300: read_value = mstatus;
            12'h301: read_value = MISA_VALUE; // Legal WARL writes preserve supported ISA.
            12'h304, 12'h344: read_value = 0; // No implemented interrupt sources.
            12'h305: read_value = mtvec;
            12'h320: read_value = {29'b0, mcountinhibit};
            12'h340: read_value = mscratch;
            12'h341: read_value = mepc;
            12'h342: read_value = mcause;
            12'h343: read_value = mtval;
            12'hB00, 12'hC00: read_value = mcycle[31:0];
            12'hB80, 12'hC80: read_value = mcycle[63:32];
            12'hB02, 12'hC02: read_value = minstret[31:0];
            12'hB82, 12'hC82: read_value = minstret[63:32];
            default: implemented = 0;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mstatus <= 32'h00001800; // MPP=M; MIE/MPIE reset to zero.
            mtvec <= 0;
            mscratch <= 0;
            mepc <= 0;
            mcause <= 0;
            mtval <= 0;
            mcycle <= 0;
            minstret <= 0;
            mcountinhibit <= 0;
        end else begin
            if (!mcountinhibit[0]) mcycle <= mcycle + 64'd1;
            if (instr_retired && !mcountinhibit[2]) minstret <= minstret + 64'd1;
            if (csr_we && !csr_addr_invalid) begin
                case (csr_addr)
                    12'h300: mstatus <= (csr_write_data & 32'h00000088) | 32'h00001800;
                    12'h305: mtvec <= {csr_write_data[31:2], 1'b0,
                                      (csr_write_data[1:0] == 2'b01)};
                    12'h320: mcountinhibit <= csr_write_data[2:0] & 3'b101;
                    12'h340: mscratch <= csr_write_data;
                    12'h341: mepc <= {csr_write_data[31:2], 2'b00}; // IALIGN=32
                    12'h342: mcause <= csr_write_data;
                    12'h343: mtval <= csr_write_data;
                    // A write wins over the counter's implicit increment.
                    12'hB00: mcycle <= {mcycle[63:32], csr_write_data};
                    12'hB80: mcycle <= {csr_write_data, mcycle[31:0]};
                    12'hB02: minstret <= {minstret[63:32], csr_write_data};
                    12'hB82: minstret <= {csr_write_data, minstret[31:0]};
                    default: ;
                endcase
            end
            if (trap_valid) begin
                mepc <= {trap_pc[31:2], 2'b00};
                mcause <= 32'd2; // Illegal instruction (unsupported SYSTEM/CSR).
                mtval <= trap_instruction;
                mstatus <= 32'h00001800 | {24'b0, mstatus[3], 7'b0};
            end
        end
    end
endmodule
