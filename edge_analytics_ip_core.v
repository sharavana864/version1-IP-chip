//==============================================================
// Edge Analytics IP Core - Top Module
// Target: Sky130 PDK, OpenLane flow
//==============================================================

`timescale 1ns/1ps

module edge_analytics_ip_core #(
    parameter NUM_SENSORS      = 4,
    parameter SENSOR_WIDTH     = 16,
    parameter TIMESTAMP_WIDTH  = 32,
    parameter FIFO_DEPTH       = 64,
    parameter OUTPUT_WIDTH     = 16,
    parameter ADDR_WIDTH       = 8,
    parameter CFG_DATA_WIDTH   = 32
)(
    // Clock & Reset
    input  wire                        clk,
    input  wire                        rst_n,

    // Sensor Inputs
    input  wire [NUM_SENSORS*SENSOR_WIDTH-1:0] sensor_data_in,
    input  wire [NUM_SENSORS-1:0]              sensor_valid,

    // Config Interface
    input  wire                        cfg_clk,
    input  wire                        cfg_rst_n,
    input  wire [ADDR_WIDTH-1:0]       cfg_addr,
    input  wire [CFG_DATA_WIDTH-1:0]   cfg_wdata,
    input  wire                        cfg_write,
    input  wire                        cfg_read,
    output wire [CFG_DATA_WIDTH-1:0]   cfg_rdata,

    // Output Interface
    output wire [OUTPUT_WIDTH-1:0]     processed_data_out,
    output wire                        data_valid_out,

    // Interrupts
    output wire                        irq_alert
);

    //----------------------------------------------------------
    // Internal Wires
    //----------------------------------------------------------
    wire [SENSOR_WIDTH-1:0] sensor_data;
    wire sensor_data_valid;

    wire [SENSOR_WIDTH-1:0] fifo_out;
    wire fifo_empty;

    wire [TIMESTAMP_WIDTH-1:0] timestamp;

    wire [SENSOR_WIDTH-1:0] min_val, max_val;
    wire threshold_cross;
    wire [1:0] trend;

    wire [CFG_DATA_WIDTH-1:0] threshold_cfg, window_cfg, sensor_enable;

    // Submodule outputs for status flags
    wire peak_detected;
    wire [31:0] sample_count;

    // Status flags register
    reg [CFG_DATA_WIDTH-1:0] status_flags;

    //----------------------------------------------------------
    // Sensor Interface
    //----------------------------------------------------------
    sensor_interface #(
        .NUM_SENSORS(NUM_SENSORS),
        .SENSOR_WIDTH(SENSOR_WIDTH)
    ) u_sensor_interface (
        .clk(clk),
        .rst_n(rst_n),
        .sensor_data_in(sensor_data_in),
        .sensor_valid(sensor_valid),
        .sensor_data_out(sensor_data),
        .data_valid_out(sensor_data_valid)
    );

    //----------------------------------------------------------
    // Input Buffer (FIFO)
    //----------------------------------------------------------
    input_buffer #(
        .DATA_WIDTH(SENSOR_WIDTH),
        .DEPTH(FIFO_DEPTH)
    ) u_input_buffer (
        .clk(clk),
        .rst_n(rst_n),
        .wr_en(sensor_data_valid),
        .data_in(sensor_data),
        .rd_en(!fifo_empty),
        .data_out(fifo_out),
        .full(),              // left unconnected if unused
        .empty(fifo_empty)
    );

    //----------------------------------------------------------
    // Timestamp Generator
    //----------------------------------------------------------
    timestamp_gen #(
        .WIDTH(TIMESTAMP_WIDTH)
    ) u_timestamp_gen (
        .clk(clk),
        .rst_n(rst_n),
        .sample_valid(sensor_data_valid),
        .timestamp(timestamp)
    );

    //----------------------------------------------------------
    // Analytics Engine
    //----------------------------------------------------------
    analytics_engine u_analytics_engine (
        .clk(clk),
        .rst_n(rst_n),
        .data_valid(sensor_data_valid),
        .data_in(fifo_out),
        .threshold(threshold_cfg[SENSOR_WIDTH-1:0]),
        .min_val(min_val),
        .max_val(max_val),
        .threshold_cross(threshold_cross),
        .trend(trend)
    );

    //----------------------------------------------------------
    // Output Formatter
    //----------------------------------------------------------
    output_formatter #(
        .DATA_WIDTH(SENSOR_WIDTH)
    ) u_output_formatter (
        .clk(clk),
        .rst_n(rst_n),
        .data_valid(sensor_data_valid),
        .processed_data(fifo_out),
        .data_out(processed_data_out),
        .valid_out(data_valid_out)
    );

    //----------------------------------------------------------
    // Register Bank
    //----------------------------------------------------------
    register_bank #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(CFG_DATA_WIDTH)
    ) u_register_bank (
        .clk(cfg_clk),
        .rst_n(cfg_rst_n),
        .addr(cfg_addr),
        .wdata(cfg_wdata),
        .write_en(cfg_write),
        .read_en(cfg_read),
        .rdata(cfg_rdata),
        .threshold_cfg(threshold_cfg),
        .window_cfg(window_cfg),
        .sensor_enable(sensor_enable),
        .status_flags(status_flags)
    );

    //----------------------------------------------------------
    // Interrupt Logic
    //----------------------------------------------------------
    interrupt_logic u_interrupt_logic (
        .clk(clk),
        .rst_n(rst_n),
        .threshold_cross(threshold_cross),
        .alert_event(data_valid_out),
        .irq(irq_alert)
    );

    //----------------------------------------------------------
    // Sample Counter
    //----------------------------------------------------------
    sample_counter #(
        .WIDTH(32)
    ) u_sample_counter (
        .clk(clk),
        .rst_n(rst_n),
        .sample_valid(sensor_data_valid),
        .sample_count(sample_count)
    );

    //----------------------------------------------------------
    // Min/Max Detector
    //----------------------------------------------------------
    minmax_detector #(
        .DATA_WIDTH(SENSOR_WIDTH)
    ) u_minmax_detector (
        .clk(clk),
        .rst_n(rst_n),
        .data_valid(sensor_data_valid),
        .data_in(fifo_out),
        .min_val(min_val),
        .max_val(max_val)
    );

    //----------------------------------------------------------
    // Peak Detector
    //----------------------------------------------------------
    peak_detector #(
        .DATA_WIDTH(SENSOR_WIDTH)
    ) u_peak_detector (
        .clk(clk),
        .rst_n(rst_n),
        .data_valid(sensor_data_valid),
        .data_in(fifo_out),
        .peak_detected(peak_detected)
    );

    //----------------------------------------------------------
    // Threshold Detector
    //----------------------------------------------------------
    threshold_detector #(
        .DATA_WIDTH(SENSOR_WIDTH)
    ) u_threshold_detector (
        .clk(clk),
        .rst_n(rst_n),
        .data_valid(sensor_data_valid),
        .data_in(fifo_out),
        .threshold(threshold_cfg[SENSOR_WIDTH-1:0]),
        .threshold_cross(threshold_cross)
    );

    //----------------------------------------------------------
    // Trend Detector
    //----------------------------------------------------------
    trend_detector #(
        .DATA_WIDTH(SENSOR_WIDTH)
    ) u_trend_detector (
        .clk(clk),
        .rst_n(rst_n),
        .data_valid(sensor_data_valid),
        .data_in(fifo_out),
        .trend(trend)
    );

    //----------------------------------------------------------
    // Status Flags Update
    //----------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            status_flags <= {CFG_DATA_WIDTH{1'b0}};
        end else begin
            status_flags[30]   <= peak_detected;
            status_flags[29]   <= threshold_cross;
            status_flags[15:0] <= sample_count[15:0];
        end
    end

endmodule
