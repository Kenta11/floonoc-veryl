// SPDX-License-Identifier: SHL-0.51

module tb_axi_router;
    logic clk = 0;
    logic rst_n = 0;
    always #1 clk = ~clk;
    int    cycles;
    int    fd;
    string trace_path;

    floonoc_floo_synth_axi_pkg::floo_req_t [4:0] floo_req_i, floo_req_o;
    floonoc_floo_synth_axi_pkg::floo_rsp_t [4:0] floo_rsp_i, floo_rsp_o;

    floonoc_floo_axi_router_traffic #(.SEED(`SEED)) traffic (
        .clk_i     (clk),
        .rst_ni    (rst_n),
        .floo_req_o(floo_req_o),
        .floo_rsp_o(floo_rsp_o),
        .floo_req_i(floo_req_i),
        .floo_rsp_i(floo_rsp_i)
    );

    floo_synth_axi_router dut (
        .clk_i         (clk),
        .rst_ni        (rst_n),
        .test_enable_i (1'b0),
        .id_i          (5'b01_01_0),
        .id_route_map_i(1'b0),
        .floo_req_i    (floo_req_i),
        .floo_rsp_i    (floo_rsp_i),
        .floo_req_o    (floo_req_o),
        .floo_rsp_o    (floo_rsp_o)
    );

    initial begin
        if (!$value$plusargs("cycles=%d", cycles)) cycles = 1000;
        if (!$value$plusargs("trace=%s", trace_path)) trace_path = "verify/vectors/trace.hex";
        fd = $fopen(trace_path, "w");
        $display("BITS req=%0d rsp=%0d", $bits(floonoc_floo_synth_axi_pkg::floo_req_t), $bits(floonoc_floo_synth_axi_pkg::floo_rsp_t));
        $display("ORIG BITS req=%0d rsp=%0d", $bits(floo_synth_axi_pkg::floo_req_t), $bits(floo_synth_axi_pkg::floo_rsp_t));
        repeat (3) @(negedge clk);
        rst_n = 1;
        for (int i = 0; i < cycles; i++) begin
            @(posedge clk);
            @(negedge clk);
            $fwrite(fd, "%h\n", {floo_req_o, floo_rsp_o});
        end
        $fclose(fd);
        $finish;
    end
endmodule
