// div_unit.sv — 时序除法 wrapper
//
// 对接已有除法器 IP 的接口约定：
//   start  : 拉高 exactly 1 个 clk 周期 → 启动一次除法
//   done   : IP 计算完成时拉高（通常 1 周期）
//   被除数/除数在 start 那拍必须稳定
//
// 本模块职责：
//   1. 将单周期 start 脉冲传给 IP
//   2. 从 start 到 done 之间输出 busy=1（流水线据此 stall）
//   3. done 有效时锁存 quotient 供 WB 写回
module div_unit #(
    parameter int DATA_W    = 20,
    parameter int FRAC_BITS = 4
) (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               start,          // 来自 EX：1 周期脉冲
    input  logic [DATA_W-1:0]  dividend,      // rs1，Q12.4
    input  logic [DATA_W-1:0]  divisor,       // rs2，Q12.4
    output logic               busy,           // start 后直至 done 结束
    output logic               done,           // 直连 IP done（或占位模型）
    output logic [DATA_W-1:0]  quotient        // 商，Q12.4
);
    // =========================================================================
    // TODO: 替换下方占位逻辑为实际除法器 IP 例化，例如：
    //
    //   logic ip_done;
    //   logic [DATA_W-1:0] ip_quotient;
    //
    //   assign done     = ip_done;
    //   assign quotient = ip_quotient;
    //
    //   your_divider_ip u_ip (
    //       .clk       (clk),
    //       .rst_n     (rst_n),
    //       .start     (start),
    //       .dividend  (dividend << FRAC_BITS),
    //       .divisor   (divisor),
    //       .done      (ip_done),
    //       .quotient  (ip_quotient)
    //   );
    // =========================================================================

    localparam int DIV_LATENCY = 8;  // 占位：模拟 IP 延迟周期数

    logic                              running;
    logic [$clog2(DIV_LATENCY+1)-1:0]  cnt;
    logic [DATA_W-1:0]                 quot_hold;
    logic                              done_pl;

    assign busy = running;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            running   <= 1'b0;
            cnt       <= '0;
            quot_hold <= '0;
            done_pl   <= 1'b0;
        end else begin
            done_pl <= 1'b0;

            if (start && !running) begin
                running   <= 1'b1;
                cnt       <= '0;
                quot_hold <= (dividend << FRAC_BITS) /
                             ((divisor == '0) ? {{DATA_W-1{1'b0}}, 1'b1} : divisor);
            end else if (running) begin
                if (cnt >= DIV_LATENCY - 1) begin
                    running <= 1'b0;
                    done_pl <= 1'b1;
                end else begin
                    cnt <= cnt + 1'b1;
                end
            end
        end
    end

    assign done     = done_pl;
    assign quotient = quot_hold;

endmodule
