module rv32_stage5_writeback(
    input  logic [2:0]  resultSrcW,      // FIXED: Expanded to 3 bits
    input  logic [31:0] aluResultW,
    input  logic [31:0] readDataW,
    input  logic [31:0] PCPlus4W,
    input  logic [31:0] PCTargetW,   
    input  logic        regWriteW,
    input  logic [4:0]  rdW,
    
    // Zicsr Inputs/Outputs
    input  logic [31:0] csr_read_dataW,  // ADDED
    
    output logic [31:0] resultW
);

    always_comb begin
        case(resultSrcW)
            3'b000: resultW = aluResultW;      // Correct data for ALU
            3'b001: resultW = readDataW;       // Data from AXI Memory (LW)
            3'b010: resultW = PCPlus4W;        // JAL / JALR return address
            3'b011: resultW = PCTargetW;       // AUIPC routing (PC + Imm)
            3'b100: resultW = csr_read_dataW;  // Zicsr Read Data routing
            default: resultW = 32'h0;
        endcase
    end

    // CSR updates commit in Execute after older instructions have drained.

endmodule