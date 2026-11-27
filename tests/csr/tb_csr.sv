`timescale 1ns/1ps
module tb_csr;
    logic clk=0, rst_n=0;
    always #5 clk=~clk;
    logic [31:0] instrAddr, instrData=32'h13;
    logic [31:0] axi_awaddr,axi_wdata,axi_araddr,axi_rdata=0;
    logic [3:0] axi_wstrb;
    logic axi_awvalid,axi_wvalid,axi_bready,axi_arvalid,axi_rready;
    logic axi_awready=0,axi_wready=0,axi_bvalid=0,axi_arready=0,axi_rvalid=0;
    logic [1:0] axi_bresp=0,axi_rresp=0;
    topCPU dut(.*);
    logic [31:0] imem [0:131071];
    logic [7:0] ram [0:65535];
    logic [7:0] forms_seen=0;
    logic [31:0] immediates_seen=0;
    integer cycles=0, traps=0, writes=0, retirements=0;
    integer rd_delay=-1, wr_delay=-1;
    logic aw_saved=0,w_saved=0;
    logic [31:0] wa,wd,ra;
    logic [3:0] ws;
    string hexfile;
    initial begin
        for(integer i=0;i<131072;i++) imem[i]=32'h13;
        for(integer i=0;i<65536;i++) ram[i]=0;
        if (!$value$plusargs("HEX=%s",hexfile)) hexfile="tests/build/csr/program.hex";
        $readmemh(hexfile,imem);
        repeat(5) @(negedge clk);
        rst_n=1;
    end
    always @(posedge clk) begin
        instrData <= imem[instrAddr[18:2]];
        cycles <= cycles+1;
        if (cycles>1000000) $fatal(1,"Timeout PC=%h",instrAddr);
        if (dut.core_inst.trapE) begin
            traps <= traps+1;
            $display("TRAP pc=%h instruction=%h",dut.core_inst.PCE,dut.core_inst.instrE);
        end
        if (dut.core_inst.validW && !dut.core_inst.stallW) retirements <= retirements+1;
        if (dut.core_inst.validE && dut.core_inst.csr_enE && !dut.core_inst.stallE && !dut.core_inst.trapE) begin
            forms_seen[dut.core_inst.funct3E] <= 1;
            if(dut.core_inst.funct3E[2]) immediates_seen[dut.core_inst.instrE[19:15]] <= 1;
            assert(dut.core_inst.csr_reE == !(dut.core_inst.csr_opE==1 && dut.core_inst.rdE==0))
                else $fatal(1,"Incorrect CSR read suppression");
        end
        if (dut.core_inst.csr_commitE) begin
            writes <= writes+1;
            assert(!dut.core_inst.stallE && dut.core_inst.validE)
              else $fatal(1,"CSR write during stall/bubble");
            assert(dut.core_inst.csr_opE==1 || dut.core_inst.instrE[19:15]!=0)
              else $fatal(1,"Zero-mask CSR unexpectedly wrote");
        end
        if (!rst_n) begin
            axi_awready<=0; axi_wready<=0; axi_arready<=0;
            axi_bvalid<=0; axi_rvalid<=0; aw_saved<=0; w_saved<=0;
            rd_delay<=-1;wr_delay<=-1;
        end else begin
            // Independent channel acceptance and response delays exercise stalls.
            axi_awready <= !aw_saved && !axi_bvalid && wr_delay<0 && cycles%3!=0;
            axi_wready <= !w_saved && !axi_bvalid && wr_delay<0 && cycles%4!=0;
            axi_arready <= !axi_rvalid && rd_delay<0 && cycles%5!=0;
            if (axi_awvalid && axi_awready) begin aw_saved<=1;wa<=axi_awaddr;axi_awready<=0;end
            if (axi_wvalid && axi_wready) begin w_saved<=1;wd<=axi_wdata;ws<=axi_wstrb;axi_wready<=0;end
            if (aw_saved && w_saved && wr_delay<0 && !axi_bvalid) begin
                aw_saved<=0;w_saved<=0;wr_delay<=cycles%7+1;
                if(wa==32'h30000014) begin
                    if(wd!=0) $display("REGS s9=%h s11=%h t4=%h s10=%h",dut.core_inst.stage2.regFileInstance.rf[25],dut.core_inst.stage2.regFileInstance.rf[27],dut.core_inst.stage2.regFileInstance.rf[29],dut.core_inst.stage2.regFileInstance.rf[26]);
                    if(wd!=0) $fatal(1,"Program FAIL check=%0d PC=%h traps=%0d mepc=%h mtval=%h",wd,instrAddr,traps,dut.core_inst.csrs.mepc,dut.core_inst.csrs.mtval);
                    if(traps!=10) $fatal(1,"Wrong trap count %0d",traps);
                    assert(forms_seen==8'b11101110 && immediates_seen==32'hffffffff)
                        else $fatal(1,"Incomplete form/immediate coverage");
                    $display("PASS Zicsr: 494 checks, 240 mixed CSR operations, 10 traps; cycles=%0d CSR writes=%0d retired=%0d",cycles,writes,retirements);
                    $finish;
                end else if(wa>=32'h10000000 && wa<32'h10010000) begin
                    for(integer i=0;i<4;i++) if(ws[i]) ram[{wa[15:2],2'b0}+i] <= wd[8*i+:8];
                end else $fatal(1,"Bad write %h",wa);
            end
            if(wr_delay>0) wr_delay<=wr_delay-1;
            if(wr_delay==0) begin axi_bvalid<=1;wr_delay<=-1;end
            if(axi_bvalid && axi_bready) axi_bvalid<=0;
            if(axi_arvalid && axi_arready) begin ra<=axi_araddr;rd_delay<=cycles%9+1;axi_arready<=0;end
            if(rd_delay>0) rd_delay<=rd_delay-1;
            if(rd_delay==0) begin
                if(ra<32'h10000000 || ra>=32'h10010000) $fatal(1,"Bad read %h",ra);
                for(integer i=0;i<4;i++) axi_rdata[8*i+:8] <= ram[{ra[15:2],2'b0}+i];
                axi_rvalid<=1;rd_delay<=-1;
            end
            if(axi_rvalid && axi_rready) axi_rvalid<=0;
        end
    end
endmodule
