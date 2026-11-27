`timescale 1ns / 1ps

module riscv_core(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        cpu_stall, 
    
    // Instruction Memory Interface
    output logic [31:0] instrAddr,
    input  logic [31:0] instrData,
    
    // AXI4-Lite Data Memory Interface 
    output logic [31:0] axi_awaddr, axi_wdata,
    output logic [3:0]  axi_wstrb,
    output logic        axi_awvalid, axi_wvalid, axi_bready,
    input  logic        axi_awready, axi_wready, axi_bvalid,
    input  logic [1:0]  axi_bresp,
    output logic [31:0] axi_araddr,
    output logic        axi_arvalid, axi_rready,
    input  logic        axi_arready, axi_rvalid,
    input  logic [31:0] axi_rdata,
    input  logic [1:0]  axi_rresp
);

    // Hazard Wires
    logic stallF, stallD, stallE, flushD, flushE, flushM, stallM, stallW;
    logic stallF_m, stallD_m, stallE_m, stall_AXI;
    logic [1:0] forwardAE, forwardBE;

    // Stage 1 (Fetch) Wires
    logic [31:0] PCF, PCPlus4F, instrF;
    logic        boot_stall;

    // Stage 2 (Decode) Wires
    logic [31:0] instrD, PCD, PCPlus4D, immExtD, safe_rd1D, rd2D;
    logic [4:0]  rdD, safe_rs1D;
    logic [3:0]  aluControlD;
    logic [2:0]  funct3D;
    logic [2:0]  resultSrcD;
    logic        regWriteD, memWriteD, jumpD, branchD, jalrD, aluSrcAD, aluSrcBD;
    logic        is_mulD, is_mul_upperD, is_divD, is_remD, is_rs1_signedD, is_rs2_signedD;

    // Stage 3 (Execute) Wires
    logic [31:0] PCE, PCPlus4E, rd1E, rd2E, immExtE, aluResultE, writeDataE, PCTargetE;
    logic [4:0]  rdE, rs1E, rs2E;
    logic [3:0]  aluControlE;
    logic [2:0]  funct3E;
    logic [2:0]  resultSrcE;
    logic [1:0] PCSrcE, normalPCSrcE;
    logic [31:0] normalPCTargetE;
    logic        regWriteE, memWriteE, jumpE, branchE, jalrE, aluSrcAE, aluSrcBE;
    logic        is_mulE, is_mul_upperE, is_divE, is_remE, is_rs1_signedE, is_rs2_signedE;

    // Stage 4 (Memory) Wires
    logic [31:0] PCPlus4M, PCTargetM, aluResultM, writeDataM, formatted_readDataM;
    logic [4:0]  rdM;
    logic [2:0]  funct3M;
    logic [2:0]  resultSrcM;
    logic        regWriteM, memWriteM;

    // Stage 5 (Writeback) Wires
    logic [31:0] PCPlus4W, PCTargetW, aluResultW, readDataW, resultW;
    logic [4:0]  rdW;
    logic [2:0]  resultSrcW;
    logic        regWriteW;

    // CSR instructions drain older stages in Decode, then atomically read/write
    // in Execute. This simple ordering also makes counter reads precise.
    logic validD, validE, validM, validW;
    logic csr_enD, csr_enE;
    logic [1:0] csr_opD, csr_opE;
    logic [11:0] csr_addrD, csr_addrE;
    logic [31:0] instrE, csr_read_dataE, csr_write_dataE;
    logic csr_waitD, csr_reE, csr_write_intentE, csr_commitE, csr_invalidE;
    logic trapE, systemE, suppress_instretM, suppress_instretW;
    logic [31:0] trap_vector;

    assign csr_waitD = validD && instrD[6:0] == 7'b1110011
                      && (validE || validM || validW) && PCSrcE == 2'b00;
    assign systemE = validE && instrE[6:0] == 7'b1110011;
    assign csr_write_intentE = csr_enE &&
                             ((csr_opE == 2'b01) || instrE[19:15] != 0);
    assign csr_reE = validE && csr_enE && !stallE &&
                   !((csr_opE == 2'b01) && rdE == 0);
    assign trapE = systemE && !stallE && (!csr_enE || csr_invalidE);
    assign csr_commitE = validE && csr_enE && csr_write_intentE
                         && !stallE && !trapE;
    assign PCSrcE = trapE ? 2'b01 : normalPCSrcE;
    assign PCTargetE = trapE ? trap_vector : normalPCTargetE;

    csr_file csrs (
        .clk(clk), .rst_n(rst_n), .csr_addr(csr_addrE),
        .csr_re(csr_reE), .csr_write_intent(csr_write_intentE),
        .csr_we(csr_commitE), .csr_write_data(csr_write_dataE),
        .csr_read_data(csr_read_dataE), .csr_addr_invalid(csr_invalidE),
        // A serialized CSR completes here; suppress its later WB count.
        .instr_retired((validW && !stallW && !suppress_instretW) ||
                       (validE && csr_enE && !stallE && !trapE)),
        .trap_valid(trapE), .trap_pc(PCE), .trap_instruction(instrE),
        .trap_vector(trap_vector)
    );

    // -----------------------------------------------------------------------
    // STAGE INSTANTIATIONS
    // -----------------------------------------------------------------------

    rv32_stage1_fetch stage1 (
        .clk(clk), .rst_n(rst_n), .stallF(stallF),
        .PCSrcE(PCSrcE), .PCTargetE(PCTargetE), .aluResultE(aluResultE),
        .instrData(instrData), .instrAddr(instrAddr), .instrF(instrF),
        .PCF(PCF), .PCPlus4F(PCPlus4F), .boot_stall(boot_stall)
    );

    pipelineReg #(.WIDTH(97)) pipelineReg_F_D (
        .clk(clk), .rst_n(rst_n), .en(~stallD), .clr(flushD | boot_stall),
        .d({1'b1, (flushD ? 32'h00000013 : instrF), PCF, PCPlus4F}), 
        .q({validD, instrD, PCD, PCPlus4D}) 
    );

    rv32_stage2_decode stage2 (
        .clk(clk), .instrD(instrD),
        .regWriteW(regWriteW && validW && !stallW), .rdW(rdW), .resultW(resultW),
        .regWriteD(regWriteD), .resultSrcD(resultSrcD), .memWriteD(memWriteD),
        .jumpD(jumpD), .branchD(branchD), .jalrD(jalrD),
        .aluControlD(aluControlD), .aluSrcAD(aluSrcAD), .aluSrcBD(aluSrcBD),
        .safe_rd1D(safe_rd1D), .rd2D(rd2D), .immExtD(immExtD),
        .rdD(rdD), .safe_rs1D(safe_rs1D), .funct3D(funct3D),
        .is_mulD(is_mulD), .is_mul_upperD(is_mul_upperD), .is_divD(is_divD), 
        .is_remD(is_remD), .is_rs1_signedD(is_rs1_signedD), .is_rs2_signedD(is_rs2_signedD),
        .csr_enD(csr_enD), .csr_opD(csr_opD), .csr_addrD(csr_addrD)
    );

    pipelineReg #(.WIDTH(246)) pipelineReg_D_E (
        .clk(clk), .rst_n(rst_n), .en(~stallE), .clr(flushE),
        .d({validD, instrD, csr_enD, csr_opD, csr_addrD, (regWriteD & ~flushE), resultSrcD, (memWriteD & ~flushE), (jumpD & ~flushE), 
            (branchD & ~flushE), (jalrD & ~flushE), aluControlD, aluSrcAD, aluSrcBD, 
            safe_rd1D, rd2D, PCD, immExtD, PCPlus4D, rdD, funct3D, safe_rs1D, instrD[24:20], 
            is_mulD, is_mul_upperD, is_divD, is_remD, is_rs1_signedD, is_rs2_signedD}),
        .q({validE, instrE, csr_enE, csr_opE, csr_addrE, regWriteE, resultSrcE, memWriteE, jumpE, branchE, jalrE,
            aluControlE, aluSrcAE, aluSrcBE, rd1E, rd2E, PCE, immExtE, PCPlus4E, rdE, funct3E,
            rs1E, rs2E, is_mulE, is_mul_upperE, is_divE, is_remE, is_rs1_signedE, is_rs2_signedE})
    );

    rv32_stage3_execute stage3 (
        .clk(clk), .rst_n(rst_n), .pipeline_hold(stall_AXI | cpu_stall),
        .jumpE(jumpE), .branchE(branchE), .jalrE(jalrE), .aluSrcAE(aluSrcAE), .aluSrcBE(aluSrcBE),
        .aluControlE(aluControlE), .rd1E(rd1E), .rd2E(rd2E), .PCE(PCE), .immExtE(immExtE),
        .funct3E(funct3E), .forwardAE(forwardAE), .forwardBE(forwardBE),
        .resultW(resultW), .aluResultM(aluResultM),
        .is_mulE(is_mulE), .is_mul_upperE(is_mul_upperE), .is_divE(is_divE), .is_remE(is_remE), 
        .is_rs1_signedE(is_rs1_signedE), .is_rs2_signedE(is_rs2_signedE),
        .aluResultE(aluResultE), .writeDataE(writeDataE), .PCTargetE(normalPCTargetE),
        .csr_enE(csr_enE), .csr_opE(csr_opE), .csr_read_dataE(csr_read_dataE),
        .csr_write_dataE(csr_write_dataE),
        .PCSrcE(normalPCSrcE), .stallF_m(stallF_m), .stallD_m(stallD_m), .stallE_m(stallE_m)
    );

    hazardHandler hazardUnitInstance (
        .rs1E(rs1E), .rs2E(rs2E), .rs1D(safe_rs1D), .rs2D(csr_enD ? 5'b0 : instrD[24:20]),
        .rdM(rdM), .rdW(rdW), .rdE(rdE),
        .regWriteM(regWriteM), .regWriteW(regWriteW),
        .resultSrcE0(resultSrcE == 3'b001), .PCSrcE(PCSrcE != 2'b00),
        .forwardAE(forwardAE), .forwardBE(forwardBE),
        .stallF_m(stallF_m), .stallD_m(stallD_m), .stallE_m(stallE_m),
        .stallAXI(stall_AXI), .stall_cache(cpu_stall), .csr_waitD(csr_waitD),
        .flushE(flushE), .flushM(flushM), .flushD(flushD),
        .stallF(stallF), .stallD(stallD), .stallE(stallE), .stallM(stallM), .stallW(stallW) 
    );

    // =======================================================================
    // UNIVERSAL FORWARDING MULTIPLEXER
    // =======================================================================
    logic [31:0] trueResultE;
    always_comb begin
        case (resultSrcE)
            3'b000: trueResultE = aluResultE; // Normal ALU Operations
            3'b001: trueResultE = aluResultE; // Memory Load Addresses
            3'b010: trueResultE = PCPlus4E;   // JAL / JALR Return Addresses
            3'b011: trueResultE = PCTargetE;  // AUIPC Calculated Addresses
            3'b100: trueResultE = csr_read_dataE; // Old CSR value also forwards from M
            default: trueResultE = aluResultE;
        endcase
    end

    pipelineReg #(.WIDTH(143)) EX_MEM_Reg (
        .clk(clk), .rst_n(rst_n), .en(~stallM), .clr(flushM), 
        .d({(validE && !trapE), (validE && csr_enE && !trapE),
            (regWriteE & validE & ~flushM & ~trapE), resultSrcE, (memWriteE & validE & ~flushM & ~trapE), 
            trueResultE, writeDataE, rdE, PCPlus4E, funct3E, PCTargetE}), // <-- swapped here!
        .q({validM, suppress_instretM, regWriteM, resultSrcM, memWriteM, aluResultM, writeDataM, rdM, PCPlus4M, funct3M, PCTargetM}) 
    );

    rv32_stage4_memory stage4 (
        .clk(clk), .rst_n(rst_n),
        .resultSrcM(resultSrcM), .memWriteM(memWriteM), .aluResultM(aluResultM), 
        .writeDataM(writeDataM), .funct3M(funct3M),
        .formatted_readDataM(formatted_readDataM), .stall_AXI(stall_AXI),
        .axi_awaddr(axi_awaddr), .axi_wdata(axi_wdata), .axi_wstrb(axi_wstrb),
        .axi_awvalid(axi_awvalid), .axi_wvalid(axi_wvalid), .axi_bready(axi_bready),
        .axi_awready(axi_awready), .axi_wready(axi_wready), .axi_bvalid(axi_bvalid), .axi_bresp(axi_bresp),
        .axi_araddr(axi_araddr), .axi_arvalid(axi_arvalid), .axi_rready(axi_rready),
        .axi_arready(axi_arready), .axi_rvalid(axi_rvalid), .axi_rdata(axi_rdata), .axi_rresp(axi_rresp)
    );

    pipelineReg #(.WIDTH(139)) MEM_WB_Reg (
        .clk(clk), .rst_n(rst_n), .en(~stallW), .clr(1'b0), 
        .d({validM, suppress_instretM, regWriteM, resultSrcM, aluResultM, formatted_readDataM, rdM, PCPlus4M, PCTargetM}),
        .q({validW, suppress_instretW, regWriteW, resultSrcW, aluResultW, readDataW, rdW, PCPlus4W, PCTargetW})
    );

    rv32_stage5_writeback stage5 (
        .resultSrcW(resultSrcW), .aluResultW(aluResultW), .readDataW(readDataW), 
        .PCPlus4W(PCPlus4W), .PCTargetW(PCTargetW),
        .regWriteW(regWriteW), .rdW(rdW),
        .csr_read_dataW(aluResultW), .resultW(resultW)
    );

endmodule