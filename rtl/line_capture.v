
// 行采集:同一纸面行的正扫与横向折返逐列合并。
// 每个样本自带纸面列号,一行之内列可以任意顺序到达、可以重复经过。
// 首次覆盖的列写入位图并保存原始灰度;重复经过且读数一致只计重复,
// 不会再次消费;读数冲突时保留原覆盖,登记冲突记录(原灰度与新灰度)
// 供操作者核对,不在已采样数据上虚构共识。行结束标志冻结本行并请求收尾,
// 收尾确认前待发送的冲突与行记录通过反压限流,存储始终有界。
module line_capture #(
    parameter COLS=32,
    parameter XW=5,
    parameter YW=6
)(
    input wire clk,
    input wire rst,
    input wire start,
    input wire cancel,
    input wire [XW:0] width,
    input wire [YW:0] height,
    input wire [7:0] threshold,
    input wire pixel_valid,
    output wire pixel_ready,
    input wire [7:0] pixel,
    input wire [XW-1:0] pixel_col,
    input wire pixel_line_end,
    input wire pixel_page_end,
    output wire [XW-1:0] cal_col,
    input wire [7:0] cal_dark,
    input wire [7:0] cal_white,
    output wire [COLS-1:0] row_bits,
    output wire [XW:0] frontier,
    output wire [YW-1:0] cur_row,
    output wire fin_valid,
    input wire fin_ready,
    output wire [XW:0] fin_low_clip,
    output wire [XW:0] fin_high_clip,
    output wire [XW:0] fin_covered,
    output wire [7:0] fin_conflicts,
    output reg fin_last,
    output reg conflict_valid,
    input wire conflict_ready,
    output reg [XW-1:0] conflict_col,
    output reg [7:0] conflict_old,
    output reg [7:0] conflict_new,
    output reg error_valid,
    output reg [3:0] error_code,
    output reg [XW-1:0] error_col,
    output reg [YW-1:0] error_row,
    output reg active,
    output reg exhausted,
    output wire [XW:0] covered_count,
    output wire [7:0] dup_count,
    output wire [7:0] conflict_count,
    output reg [27:0] last_conflict
);
    reg [COLS-1:0] covered;
    reg [COLS-1:0] bits;
    reg [7:0] shades [0:COLS-1];
    reg [XW:0] low_clip;
    reg [XW:0] high_clip;
    reg [XW:0] covered_cnt;
    reg [7:0] dup_cnt;
    reg [7:0] conf_cnt;
    reg [YW-1:0] y;
    reg [XW:0] active_width;
    reg [YW:0] active_height;
    reg [7:0] active_threshold;
    reg fin_pending;
    wire ink;
    wire clipped_low;
    wire clipped_high;
    wire [7:0] relative;
    wire last_line = {1'b0,y} + 1'b1 == active_height;
    integer fi;
    reg [XW:0] lowest_open;

    classifier normalize(
        .raw(pixel), .dark(cal_dark), .white(cal_white),
        .threshold(active_threshold), .ink(ink),
        .clipped_low(clipped_low), .clipped_high(clipped_high),
        .relative(relative)
    );

    assign cal_col = pixel_col;
    assign pixel_ready = active && !fin_pending && !conflict_valid && !cancel;
    assign row_bits = bits;
    assign cur_row = y;
    assign fin_valid = fin_pending;
    assign fin_low_clip = low_clip;
    assign fin_high_clip = high_clip;
    assign fin_covered = covered_cnt;
    assign fin_conflicts = conf_cnt;
    assign covered_count = covered_cnt;
    assign dup_count = dup_cnt;
    assign conflict_count = conf_cnt;

    always @* begin
        lowest_open = active_width;
        for (fi = COLS-1; fi >= 0; fi = fi - 1)
            if (!covered[fi])
                lowest_open = fi[XW:0];
    end
    assign frontier = lowest_open;

    always @(posedge clk) begin
        if (rst) begin
            active <= 0;
            exhausted <= 0;
            covered <= 0;
            bits <= 0;
            low_clip <= 0;
            high_clip <= 0;
            covered_cnt <= 0;
            dup_cnt <= 0;
            conf_cnt <= 0;
            y <= 0;
            active_width <= 0;
            active_height <= 0;
            active_threshold <= 0;
            fin_pending <= 0;
            fin_last <= 0;
            conflict_valid <= 0;
            conflict_col <= 0;
            conflict_old <= 0;
            conflict_new <= 0;
            error_valid <= 0;
            error_code <= 0;
            error_col <= 0;
            error_row <= 0;
            last_conflict <= 0;
        end else begin
            error_valid <= 0;
            exhausted <= 0;
            if (conflict_valid && conflict_ready)
                conflict_valid <= 0;
            if (cancel) begin
                active <= 0;
                covered <= 0;
                bits <= 0;
                low_clip <= 0;
                high_clip <= 0;
                covered_cnt <= 0;
                dup_cnt <= 0;
                conf_cnt <= 0;
                fin_pending <= 0;
                fin_last <= 0;
                conflict_valid <= 0;
            end else if (start) begin
                active <= 1;
                covered <= 0;
                bits <= 0;
                low_clip <= 0;
                high_clip <= 0;
                covered_cnt <= 0;
                dup_cnt <= 0;
                conf_cnt <= 0;
                y <= 0;
                active_width <= width;
                active_height <= height;
                active_threshold <= threshold;
                fin_pending <= 0;
                fin_last <= 0;
                conflict_valid <= 0;
            end else if (fin_pending && fin_ready) begin
                covered <= 0;
                bits <= 0;
                low_clip <= 0;
                high_clip <= 0;
                covered_cnt <= 0;
                dup_cnt <= 0;
                conf_cnt <= 0;
                fin_pending <= 0;
                fin_last <= 0;
                if (fin_last) begin
                    active <= 0;
                    exhausted <= 1;
                end else begin
                    y <= y + 1'b1;
                end
            end else if (pixel_valid && pixel_ready) begin
                if ({1'b0,pixel_col} >= active_width) begin
                    active <= 0;
                    error_valid <= 1;
                    error_code <= 4'd4;
                    error_col <= pixel_col;
                    error_row <= y;
                end else if (pixel_page_end && !pixel_line_end) begin
                    active <= 0;
                    error_valid <= 1;
                    error_code <= 4'd1;
                    error_col <= pixel_col;
                    error_row <= y;
                end else if (pixel_line_end && pixel_page_end != last_line) begin
                    active <= 0;
                    error_valid <= 1;
                    error_code <= 4'd2;
                    error_col <= pixel_col;
                    error_row <= y;
                end else begin
                    if (covered[pixel_col]) begin
                        if (ink != bits[pixel_col]) begin
                            conflict_valid <= 1;
                            conflict_col <= pixel_col;
                            conflict_old <= shades[pixel_col];
                            conflict_new <= pixel;
                            conf_cnt <= &conf_cnt ? conf_cnt : conf_cnt + 1'b1;
                            last_conflict <= {1'b1,y,pixel_col,shades[pixel_col],pixel};
                        end else begin
                            dup_cnt <= &dup_cnt ? dup_cnt : dup_cnt + 1'b1;
                        end
                    end else begin
                        covered[pixel_col] <= 1'b1;
                        bits[pixel_col] <= ink;
                        shades[pixel_col] <= pixel;
                        covered_cnt <= covered_cnt + 1'b1;
                        low_clip <= low_clip + clipped_low;
                        high_clip <= high_clip + clipped_high;
                    end
                    if (pixel_line_end) begin
                        fin_pending <= 1;
                        fin_last <= pixel_page_end;
                    end
                end
            end
        end
    end
endmodule
