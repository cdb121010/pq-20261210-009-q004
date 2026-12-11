
// 行段检测:按纸面列顺序消费已覆盖的列,左侧已经确定的范围即刻成段交付。
// 折返留下的空洞会让消费停在前沿 frontier 之前,空洞仍可被后续经过填补;
// 前沿处的未闭合片段保持可变,跨越多次经过。行收尾时未覆盖的列按背景处理,
// 未闭合的片段在行尾强制封口。已交付的段不会因重复经过而再次输出。
module row_segments #(
    parameter COLS=32,
    parameter XW=5,
    parameter YW=6
)(
    input wire clk,
    input wire rst,
    input wire cancel,
    input wire [XW:0] width,
    input wire [XW:0] min_ink,
    input wire [XW:0] join_gap,
    input wire [COLS-1:0] bits,
    input wire [XW:0] frontier,
    input wire [YW-1:0] cur_row,
    input wire fin_valid,
    output wire fin_ready,
    input wire [XW:0] fin_low_clip,
    input wire [XW:0] fin_high_clip,
    input wire [XW:0] fin_covered,
    input wire [7:0] fin_conflicts,
    input wire fin_last,
    output reg seg_valid,
    input wire seg_ready,
    output reg [XW-1:0] seg_left,
    output reg [XW-1:0] seg_right,
    output reg [YW-1:0] seg_row,
    output reg [XW:0] seg_ink,
    output reg row_done_valid,
    input wire row_done_ready,
    output reg [YW-1:0] done_row,
    output reg [XW:0] done_ink,
    output reg [XW:0] done_low_clip,
    output reg [XW:0] done_high_clip,
    output reg [XW:0] done_segments,
    output reg [XW:0] done_covered,
    output reg [7:0] done_conflicts,
    output reg done_last,
    output wire open_segment,
    output wire [XW-1:0] open_left,
    output wire busy
);
    reg [XW:0] cursor;
    reg in_segment;
    reg [XW-1:0] left, right;
    reg [XW:0] count_ink;
    reg [XW:0] gap;
    reg [XW:0] count_total;
    reg [XW:0] count_segments;
    wire [XW:0] limit = fin_valid ? width : frontier;
    wire current_bit = cursor < limit && bits[cursor[XW-1:0]];
    assign fin_ready = row_done_valid && row_done_ready;
    assign open_segment = in_segment;
    assign open_left = left;
    assign busy = in_segment || cursor != 0 || seg_valid || row_done_valid;

    task close_segment;
        begin
            if (in_segment && count_ink >= min_ink) begin
                seg_valid <= 1;
                seg_left <= left;
                seg_right <= right;
                seg_row <= cur_row;
                seg_ink <= count_ink;
                count_segments <= count_segments + 1'b1;
            end
            in_segment <= 0;
            count_ink <= 0;
            gap <= 0;
        end
    endtask

    always @(posedge clk) begin
        if (rst || cancel) begin
            cursor <= 0;
            in_segment <= 0;
            left <= 0;
            right <= 0;
            count_ink <= 0;
            gap <= 0;
            count_total <= 0;
            count_segments <= 0;
            seg_valid <= 0;
            seg_left <= 0;
            seg_right <= 0;
            seg_row <= 0;
            seg_ink <= 0;
            row_done_valid <= 0;
            done_row <= 0;
            done_ink <= 0;
            done_low_clip <= 0;
            done_high_clip <= 0;
            done_segments <= 0;
            done_covered <= 0;
            done_conflicts <= 0;
            done_last <= 0;
        end else begin
            if (seg_valid && seg_ready)
                seg_valid <= 0;
            if (row_done_valid) begin
                if (row_done_ready) begin
                    row_done_valid <= 0;
                    cursor <= 0;
                    in_segment <= 0;
                    left <= 0;
                    right <= 0;
                    count_ink <= 0;
                    gap <= 0;
                    count_total <= 0;
                    count_segments <= 0;
                end
            end else if (!seg_valid) begin
                if (fin_valid && cursor == width) begin
                    if (in_segment) begin
                        close_segment();
                    end else begin
                        row_done_valid <= 1;
                        done_row <= cur_row;
                        done_ink <= count_total;
                        done_low_clip <= fin_low_clip;
                        done_high_clip <= fin_high_clip;
                        done_segments <= count_segments;
                        done_covered <= fin_covered;
                        done_conflicts <= fin_conflicts;
                        done_last <= fin_last;
                    end
                end else if (cursor < limit) begin
                    if (current_bit) begin
                        count_total <= count_total + 1'b1;
                        if (!in_segment) begin
                            in_segment <= 1;
                            left <= cursor[XW-1:0];
                            count_ink <= 1;
                        end else begin
                            count_ink <= count_ink + 1'b1;
                        end
                        right <= cursor[XW-1:0];
                        gap <= 0;
                    end else if (in_segment) begin
                        if (gap == join_gap)
                            close_segment();
                        else
                            gap <= gap + 1'b1;
                    end
                    cursor <= cursor + 1'b1;
                end
            end
        end
    end
endmodule
