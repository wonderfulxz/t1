// mem_stage.sv — 主 SRAM 访存：仲裁等待 + 1 周期读延迟
module mem_stage import calc_pkg::*; #(
    parameter int DATA_W = 20,
    parameter int ADDR_W = 8
) (
    input  logic               clk,
    input  logic               rst_n,
    // 来自 EX 段
    input  logic               valid,
    input  decoded_inst_t      ctrl,
    input  logic [DATA_W-1:0]  rs1_val,
    input  logic [DATA_W-1:0]  rs2_val,
    // SRAM 仲裁接口
    output logic               sram_req,
    output logic               sram_we,
    output logic [ADDR_W-1:0]  sram_addr,
    output logic [15:0]        sram_wdata,
    input  logic               sram_grant,
    input  logic [15:0]        sram_rdata,
    input  logic               sram_rdata_valid,
    // 输出到 WB
    output logic               stall,          // 未获授权时 stall 全流水线
    output logic [DATA_W-1:0]  load_data,      // LOAD 结果（Q12.4）
    output logic               mem_wb_valid
);
    typedef enum logic [1:0] {
        MEM_IDLE,
        MEM_WAIT_GRANT,
        MEM_WAIT_DATA
    } mem_state_e;

    mem_state_e state;
    logic [ADDR_W-1:0] pending_addr;
    logic              ext_signed_r;

    assign sram_wdata = rs2_val[15:0];  // STORE 截断至 16 bit

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= MEM_IDLE;
            pending_addr <= '0;
            ext_signed_r <= 1'b1;
        end else begin
            unique case (state)
                MEM_IDLE: begin
                    if (valid && (ctrl.mem_read || ctrl.mem_write)) begin
                        if (sram_grant) begin
                            if (ctrl.mem_read)
                                state <= MEM_WAIT_DATA;
                        end else begin
                            state <= MEM_WAIT_GRANT;
                        end
                        pending_addr <= calc_load_addr(ctrl, rs1_val);
                        ext_signed_r <= ctrl.ext_signed;
                    end
                end
                MEM_WAIT_GRANT: begin
                    if (sram_grant) begin
                        state <= ctrl.mem_read ? MEM_WAIT_DATA : MEM_IDLE;
                    end
                end
                MEM_WAIT_DATA: begin
                    if (sram_rdata_valid)
                        state <= MEM_IDLE;
                end
                default: state <= MEM_IDLE;
            endcase
        end
    end

    function automatic logic [ADDR_W-1:0] calc_load_addr(
        input decoded_inst_t c,
        input logic [DATA_W-1:0] base
    );
        if (c.op == OP_LOAD)
            return c.imm8;                              // imm8 即完整 8 bit 地址
        else
            return base[ADDR_W-1:0] + {{4{c.imm4[3]}}, c.imm4};
    endfunction

    assign sram_req  = (state == MEM_IDLE && valid && (ctrl.mem_read || ctrl.mem_write)) ||
                       (state == MEM_WAIT_GRANT);
    assign sram_we   = valid && ctrl.mem_write && (state == MEM_IDLE) && sram_grant;
    assign sram_addr = (state == MEM_IDLE) ? calc_load_addr(ctrl, rs1_val) : pending_addr;

    assign stall = (state == MEM_WAIT_GRANT) ||
                   (state == MEM_WAIT_DATA && !sram_rdata_valid);

    assign load_data = sram_to_q124(sram_rdata, ext_signed_r);
    assign mem_wb_valid = valid && ctrl.mem_read && (state == MEM_WAIT_DATA) && sram_rdata_valid;

endmodule
