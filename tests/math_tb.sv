`timescale 1ns/1ps
module math_tb;
    logic clk = 0, rst_n = 0, hold_pipeline = 0;
    logic is_div = 0, ce_mul, ce_div, dv, nv, done;
    logic sf, sd, se, start;
    logic [39:0] numerator = 0, denominator = 0;
    logic [79:0] result;
    fsm_m_extension controller(
        .clk(clk), .rst_n(rst_n), .pipeline_hold(hold_pipeline),
        .is_mul(1'b0), .is_div(is_div), .ce_mul(ce_mul), .ce_div(ce_div),
        .dout_tvalid(done), .divisor_tvalid(dv), .dividend_tvalid(nv),
        .stallF(sf), .stallD(sd), .stallE(se), .math_start(start)
    );
    divider_33x33 divider(
        .aclk(clk), .aresetn(rst_n), .aclken(ce_div),
        .s_axis_divisor_tvalid(dv), .s_axis_divisor_tdata(denominator),
        .s_axis_dividend_tvalid(nv), .s_axis_dividend_tdata(numerator),
        .m_axis_dout_tvalid(done), .m_axis_dout_tdata(result)
    );
    task automatic tick;
        #5; clk = 1; #5; clk = 0; #1;
    endtask
    task automatic run_div(input logic [31:0] a, b, q, r, input bit signed_op);
        integer cycles;
        numerator = {7'b0, (signed_op & a[31]), a};
        denominator = {7'b0, (signed_op & b[31]), b};
        is_div = 1;
        hold_pipeline = 1;
        #1;
        repeat (3) begin
            assert (!start && !dv && !nv && !ce_div) else $fatal(1, "Started while held");
            tick();
        end
        hold_pipeline = 0; #1;
        assert (start && se) else $fatal(1, "Missing start");
        tick();
        cycles = 0;
        while (se && cycles < 60) begin
            if (cycles == 7) begin
                hold_pipeline = 1; #1;
                repeat (5) begin
                    assert (!ce_div && se) else $fatal(1, "Lost in-flight hold");
                    tick();
                end
                hold_pipeline = 0; #1;
            end
            tick();
            cycles++;
        end
        assert (cycles < 60) else $fatal(1, "Division timeout");
        assert (result[71:40] == q && result[31:0] == r)
            else $fatal(1, "Wrong result %h / %h: got %h expected %h,%h", a,b,result,q,r);
        // An older stall arriving at completion must not consume the result.
        hold_pipeline = 1; #1;
        repeat (3) begin
            tick();
            assert (!se && !start && result[71:40] == q && result[31:0] == r)
                else $fatal(1, "Completed result not retained");
        end
        hold_pipeline = 0; #1;
        tick(); // Single release edge.
        // Keep is_div asserted: the immediately following operation must start.
        assert (se && start) else $fatal(1, "Next divide skipped");
        is_div = 0; #1;
    endtask
    initial begin
        tick(); rst_n = 1; #1;
        run_div(100, 7, 14, 2, 0);
        run_div(-100, 7, -14, -2, 1);
        run_div(100, -7, -14, 2, 1);
        run_div(32'h80000000, 32'hffffffff, 32'h80000000, 0, 1);
        run_div(32'hffffffff, 0, 32'hffffffff, 32'hffffffff, 1);
        run_div(32'hffffffff, 2, 32'h7fffffff, 1, 0);
        // Abort a partially calculated result, then accept a fresh operation.
        numerator = 99; denominator = 7; is_div = 1; #1;
        repeat (8) tick();
        rst_n = 0; is_div = 0; #1;
        assert (!done && result == 0) else $fatal(1, "Reset did not abort divider");
        tick(); rst_n = 1; #1;
        run_div(123, 10, 12, 3, 0);
        $display("PASS: divider/FSM pause, completion, back-to-back issue, signed edge cases and mid-operation reset");
        $finish;
    end
endmodule
