module controlDecoder(
  input  logic [6:0] opcode,
  input  logic [2:0] funct3,
  input  logic       funct7_0,        // M-extension
  output logic       branch,
  output logic [2:0] resultSrc, 
  output logic       memWrite,
  output logic [2:0] aluOp, 
  output logic       aluSrc,
  output logic [2:0] immSrc,    // 3 bits for U-Type
  output logic       regWrite,
  output logic       jump,      
  output logic       jalr,
  output logic       csr_en     // Flag for Zicsr instructions
);

  always_comb begin
    // Defaults
    branch    = 0;
    resultSrc = 3'b000;
    memWrite  = 0;
    aluOp     = 3'b000; 
    aluSrc    = 0;
    immSrc    = 3'b000;        
    regWrite  = 0;
    jump      = 0;
    jalr      = 0;
    csr_en    = 0; // Default off

    case(opcode)
      7'b0000011 : begin // lw
        resultSrc = 3'b001; 
        aluSrc    = 1;
        regWrite  = 1;
      end
      7'b0100011 : begin // sw
        resultSrc = 3'b000; 
        memWrite  = 1;
        aluSrc    = 1;
        immSrc    = 3'b001;      
      end
      7'b0110011 : begin // R-type and M-type
        resultSrc = 3'b000; 
        aluOp     = (funct7_0) ? 3'b100 : 3'b010; 
        regWrite  = 1;
      end
      7'b1100011 : begin // branches
        branch    = 1;
        resultSrc = 3'b000; 
        aluOp     = 3'b001; 
        immSrc    = 3'b010;      
      end
      7'b0010011 : begin // addi (I-Type ALU)
        resultSrc = 3'b000; 
        aluOp     = 3'b011; 
        aluSrc    = 1;      
        immSrc    = 3'b000;    
        regWrite  = 1;
      end
      7'b1101111 : begin // jal 
        jump      = 1;
        resultSrc = 3'b010; 
        immSrc    = 3'b011;      
        regWrite  = 1;
      end
      7'b1100111 : begin // jalr 
        jalr      = 1;      
        resultSrc = 3'b010; 
        aluSrc    = 1;      
        immSrc    = 3'b000;      
        regWrite  = 1;
        aluOp     = 3'b000; 
      end
      7'b0110111 : begin // lui
        resultSrc = 3'b000;      
        aluSrc    = 1;          
        immSrc    = 3'b100;      
        regWrite  = 1;
        aluOp     = 3'b000;      
      end
      7'b0010111 : begin // auipc
        regWrite  = 1;
        immSrc    = 3'b100; 
        resultSrc = 3'b011;  
        aluSrc    = 1;      
        aluOp     = 3'b000; 
      end
      7'b1110011 : begin // Zicsr SYSTEM instructions (csrrw, csrrs, csrrc, etc.)
        csr_en    = (funct3[1:0] != 2'b00);
        regWrite  = (funct3[1:0] != 2'b00);
        resultSrc = 3'b100; // Route CSR Read Data to the Writeback stage
        aluOp     = 3'b101; // Tell aluDecoder to decode CSR funct3
        aluSrc    = 0;
        immSrc    = 3'b000;
      end
      default: begin end
    endcase
  end
endmodule