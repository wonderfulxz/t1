// reg_file.sv — 16 × 20 bit 通用寄存器堆，双读单写
module reg_file #(
    parameter int DATA_W  = 20,
    parameter int GPR_NUM = 16
) (
    input  logic                  clk,
    input  logic                  rst_n,
    // 读端口 A / B
    input  logic [$clog2(GPR_NUM)-1:0] raddr_a,
    input  logic [$clog2(GPR_NUM)-1:0] raddr_b,
    output logic [DATA_W-1:0]          rdata_a,
    output logic [DATA_W-1:0]          rdata_b,
    // 写端口
    input  logic                  we,
    input  logic [$clog2(GPR_NUM)-1:0] waddr,
    input  logic [DATA_W-1:0]          wdata
);
    logic [DATA_W-1:0] regs [GPR_NUM];

    assign rdata_a = (raddr_a == waddr && we) ? wdata : regs[raddr_a];
    assign rdata_b = (raddr_b == waddr && we) ? wdata : regs[raddr_b];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < GPR_NUM; i++)
                regs[i] <= '0;
        end else if (we && waddr != '0) begin  // R0 恒为 0（可选约定）
            regs[waddr] <= wdata;
        end
    end
endmodule
