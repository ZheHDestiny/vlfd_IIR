`timescale 1ns/1ps

module tb_hp_filter;

    reg clk;
    reg rst;
    reg sample_en;
    reg signed [15:0] audio_in;
    wire [15:0] audio_out;

    integer n;
    integer in_fd;
    integer in_ret;
    integer in_raw;
    integer feed_count;
    integer sim_sample_idx;
    integer linear_sample_i;
    integer sample_i;
    real t_sec;
    real f_now;
    real phi;
    real sweep;

    // align debug storage to current biquad widths
    reg signed [71:0] prev_acc_sec1;
    reg signed [71:0] prev_ywide_sec1;
    reg signed [47:0] prev_ynext_sec1;
    reg signed [15:0] prev_ysat_sec1;

    localparam integer CLK_PERIOD_NS = 20;
    localparam real FS = 44100.0;
    localparam integer STEP_LEVEL = 12000;
    localparam integer SWEEP_AMP = 32767;
    localparam integer SWEEP_SAMPLES = 4096;
    localparam real F_START = 20.0;
    localparam real F_END = 18000.0;
    localparam real PI = 3.141592653589793;
    localparam integer LINEAR_BASE = 1;
    localparam integer LINEAR_COUNT = 4;
    localparam integer MAX_TRACE_SAMPLES = 1200;

    top dut (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .audio_in(audio_in),
        .audio_out(audio_out)
    );

    // module-scope helper task to run each test and write CSV
    task automatic run_test(string name, int num_samples, int first_val, int repeat_val);
        int out_fd;
        int i;
        int impulse_pos;
        begin
            $display("[TB] Starting test %s, samples=%0d", name, num_samples);
            $dumpfile({"tb_hp_filter_", name, ".vcd"});
            $dumpvars(0, tb_hp_filter);

            out_fd = $fopen({"trace_", name, ".csv"}, "w");
            $fwrite(out_fd, "idx,in,out\n");

            // For impulse test, produce the impulse at sample index 64 (one-sample wide)
            impulse_pos = (name == "impulse") ? 64 : 0;
            for (i = 0; i < num_samples; i = i + 1) begin
                if (i == impulse_pos)
                    push_sample(first_val[15:0]);
                else
                    push_sample(repeat_val[15:0]);

                $fwrite(out_fd, "%0d,%0d,%0d\n", i, $signed(audio_in), $signed(audio_out));
            end

            $fclose(out_fd);
            $display("[TB] Finished test %s, CSV: trace_%s.csv", name, name);
        end
    endtask

    task automatic push_sample(input signed [15:0] s);
        begin
            // use blocking assignments so stimulus is applied immediately
            audio_in = s;
            sample_en = 1'b1;
            @(posedge clk);
            sample_en = 1'b0;
            @(posedge clk);
        end
    endtask

    task automatic print_section_diag();
        begin
            $display("[SEC1_DIAG] t=%0t ns in=%0d out=%0d",
                     $time,
                     $signed(audio_in),
                     $signed(audio_out));
        end
    endtask

    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD_NS/2) clk = ~clk;
    end

    // New test harness: supports TESTMODE via plusarg.
    // TESTMODE values: impulse | step | constant | trace | all
    initial begin
        string testmode_str;

        // initialize
        rst = 1'b0;
        sample_en = 1'b0;
        audio_in = 16'sd0;
        prev_acc_sec1 = 71'sd0;
        prev_ywide_sec1 = 71'sd0;
        prev_ynext_sec1 = 47'sd0;
        prev_ysat_sec1 = 16'sd0;
        sim_sample_idx = 0;
        repeat (8) @(posedge clk);
        rst = 1'b1;
        repeat (8) @(posedge clk);

        testmode_str = "";
        // read plusarg only (SystemVerilog string supported)
        if ($value$plusargs("TESTMODE=%s", testmode_str) == 0) begin
            testmode_str = "all";
        end

        $display("[TB] TESTMODE=%s", testmode_str);

        // (run_test moved to module scope to satisfy Vivado analyzer)

        // run selected tests in order: zeros -> impulse -> step
        if (testmode_str == "all") begin
            // 1) All-zeros sequence
            run_test("zeros", 1024, 16'sd0, 16'sd0);
            // 2) Unit impulse (first sample = 1, then zeros)
            run_test("impulse", 1024, 16'sd10000, 16'sd0);
            // 3) Unit step (all ones)
            run_test("step", 1024, 16'sd10000, 16'sd10000);
        end else begin
            if (testmode_str == "zeros") run_test("zeros", 1024, 16'sd0, 16'sd0);
            if (testmode_str == "impulse") run_test("impulse", 1024, 16'sd10000, 16'sd0);
            if (testmode_str == "step") run_test("step", 1024, 16'sd10000, 16'sd10000);
        end

        if (testmode_str == "trace") begin
            // replay existing tb_driver_input.txt for compatibility
            in_fd = $fopen("tb_driver_input.txt", "r");
            if (in_fd == 0) begin
                $display("[TB] ERROR: cannot open tb_driver_input.txt");
            end else begin
                feed_count = 0;
                while (!$feof(in_fd) && feed_count < MAX_TRACE_SAMPLES) begin
                    in_ret = $fscanf(in_fd, "%d\n", in_raw);
                    if (in_ret == 1) begin
                        if (in_raw > 32767)
                            in_raw = 32767;
                        else if (in_raw < -32768)
                            in_raw = -32768;
                        push_sample(in_raw[15:0]);
                        feed_count = feed_count + 1;
                    end
                end
                $fclose(in_fd);
                $display("[TB] Replayed %0d samples from tb_driver_input.txt", feed_count);
                for (n = 0; n < 256; n = n + 1) begin
                    push_sample(16'sd0);
                end
            end
        end

        $display("[TB] All requested tests complete. Finishing simulation.");
        $finish;
    end

    // Log the exact cycle where acc flips sign, and print key contributors.
    always @(posedge clk) begin
        if (rst && sample_en) begin
            sim_sample_idx <= sim_sample_idx + 1;

            // Content-style per-cycle dump for root-cause tracing (avoid internal hierarchical refs)
            $display("[CYCLE] idx=%0d t=%0t in=%0d out=%0d",
                     sim_sample_idx,
                     $time,
                     $signed(audio_in),
                     $signed(audio_out));

            // keep previous values (placeholders) for single-section build
            prev_acc_sec1 <= prev_acc_sec1;
            prev_ywide_sec1 <= prev_ywide_sec1;
            prev_ynext_sec1 <= prev_ynext_sec1;
            prev_ysat_sec1 <= prev_ysat_sec1;
        end
    end

endmodule
