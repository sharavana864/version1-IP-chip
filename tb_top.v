//==============================================================
// Integrated Testbench for Edge Analytics IP Core (No Avg Filter)
//==============================================================
`timescale 1ns/1ps

module tb_top;

    //----------------------------------------------------------
    // Parameters
    //----------------------------------------------------------
    localparam NUM_SENSORS     = 4;
    localparam SENSOR_WIDTH    = 16;
    localparam TIMESTAMP_WIDTH = 32;
    localparam FIFO_DEPTH      = 64;
    localparam OUTPUT_WIDTH    = 16;
    localparam ADDR_WIDTH      = 8;
    localparam CFG_DATA_WIDTH  = 32;

    //----------------------------------------------------------
    // DUT Signals
    //----------------------------------------------------------
    reg                         clk;
    reg                         rst_n;
    reg  [NUM_SENSORS*SENSOR_WIDTH-1:0] sensor_data_in;
    reg  [NUM_SENSORS-1:0]              sensor_valid;

    reg                         cfg_clk;
    reg                         cfg_rst_n;
    reg  [ADDR_WIDTH-1:0]       cfg_addr;
    reg  [CFG_DATA_WIDTH-1:0]   cfg_wdata;
    reg                         cfg_write;
    reg                         cfg_read;
    wire [CFG_DATA_WIDTH-1:0]   cfg_rdata;

    wire [OUTPUT_WIDTH-1:0]     processed_data_out;
    wire                        data_valid_out;
    wire                        irq_alert;

    //----------------------------------------------------------
    // DUT Instantiation
    //----------------------------------------------------------
    edge_analytics_ip_core #(
        .NUM_SENSORS(NUM_SENSORS),
        .SENSOR_WIDTH(SENSOR_WIDTH),
        .TIMESTAMP_WIDTH(TIMESTAMP_WIDTH),
        .FIFO_DEPTH(FIFO_DEPTH),
        .OUTPUT_WIDTH(OUTPUT_WIDTH),
        .ADDR_WIDTH(ADDR_WIDTH),
        .CFG_DATA_WIDTH(CFG_DATA_WIDTH)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .sensor_data_in(sensor_data_in),
        .sensor_valid(sensor_valid),
        .cfg_clk(cfg_clk),
        .cfg_rst_n(cfg_rst_n),
        .cfg_addr(cfg_addr),
        .cfg_wdata(cfg_wdata),
        .cfg_write(cfg_write),
        .cfg_read(cfg_read),
        .cfg_rdata(cfg_rdata),
        .processed_data_out(processed_data_out),
        .data_valid_out(data_valid_out),
        .irq_alert(irq_alert)
    );

    //----------------------------------------------------------
    // Clock Generation
    //----------------------------------------------------------
    initial begin
        clk = 0;
        forever #5 clk = ~clk; // 100 MHz
    end

    initial begin
        cfg_clk = 0;
        forever #10 cfg_clk = ~cfg_clk; // 50 MHz config bus
    end

    //----------------------------------------------------------
    // Reset
    //----------------------------------------------------------
    initial begin
        rst_n = 0; cfg_rst_n = 0;
        #50 rst_n = 1; cfg_rst_n = 1;
    end

    //----------------------------------------------------------
    // Stimulus Generator
    //----------------------------------------------------------
    integer i;
    initial begin
        sensor_data_in = 0;
        sensor_valid   = 0;
        cfg_addr  = 0; cfg_wdata = 0; cfg_write = 0; cfg_read = 0;

        // Configure threshold
        @(posedge cfg_clk);
        cfg_addr  = 8'h00; cfg_write = 1; #20 cfg_write = 0;cfg_wdata = 32'd100;


        // Apply random sensor values
        repeat (200) begin
            @(posedge clk);
            sensor_valid = 4'b0001; // sensor0 active
            sensor_data_in[15:0] = $unsigned($random % 200) & 16'hFFFF;
        end

        // Noise injection (spikes)
        repeat (20) begin
            @(posedge clk);
            sensor_valid = 4'b0001;
            sensor_data_in[15:0] = 16'd500;
        end

        // Corner case: max value
        @(posedge clk);
        sensor_valid = 4'b0001;
        sensor_data_in[15:0] = 16'hFFFF;

        // Corner case: min value
        @(posedge clk);
        sensor_valid = 4'b0001;
        sensor_data_in[15:0] = 16'h0000;

        // End simulation
        #1000 $finish;
    end

    //----------------------------------------------------------
    // Scoreboard & Assertions
    //----------------------------------------------------------
    reg [OUTPUT_WIDTH-1:0] last_value;

    always @(posedge clk) begin
        if (data_valid_out) begin
            // Check processed output range
            if (processed_data_out > 16'hFFFF) begin
                $display("ERROR: Output out of range at time %t", $time);
                $stop;
            end

            // Trend check
            if (processed_data_out > last_value)
                $display("Trend Rising at %t", $time);
            else if (processed_data_out < last_value)
                $display("Trend Falling at %t", $time);
            else
                $display("Trend Stable at %t", $time);

            last_value <= processed_data_out;
        end
    end

    //----------------------------------------------------------
    // Waveform Dump
    //----------------------------------------------------------
    initial begin
        $dumpfile("waveforms/top.vcd");
        $dumpvars(0, tb_top);
    end

endmodule
