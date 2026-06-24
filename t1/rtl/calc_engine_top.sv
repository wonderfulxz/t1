// calc_engine_top.sv — 计算调理核心顶层（五级流水线骨架）
module calc_engine_top import calc_pkg::*; (
    input  logic        clk,
    input  logic        rst_n,

    // 专用指令 SRAM（无仲裁等待）
    output logic [ADDR_W-1:0] inst_addr,
    input  logic [INST_W-1:0] inst_data,

    // 主 SRAM 经仲裁器
    output logic              sram_req,
    output logic              sram_we,
    output logic [ADDR_W-1:0] sram_addr,
    output logic [15:0]       sram_wdata,
    input  logic              sram_grant,
    input  logic [15:0]       sram_rdata,
    input  logic              sram_rdata_valid,

    // 控制 / 状态
    input  logic              start,
    output logic              calc_busy,
    output logic              calc_done,
    output logic [DATA_W-1:0] calc_result     // 最终 Q12.4，通常 R11
);
    // =========================================================================
    // PC / IF
    // =========================================================================
    logic [ADDR_W-1:0] pc, pc_next;
    logic              halt_flag;

    assign inst_addr = pc;
    assign pc_next   = pc + {{(INST_ADDR_W-1){1'b0}}, 1'b1};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc <= '0;
        else if (start && pc == '0)
            pc <= '0;
        else if (!stall_if && !halt_flag)
            pc <= pc_next;
    end

    // =========================================================================
    // 流水线寄存器
    // =========================================================================
    if_id_t  if_id,  if_id_next;
    id_ex_t  id_ex,  id_ex_next;
    ex_mem_t ex_mem, ex_mem_next;
    mem_wb_t mem_wb, mem_wb_next;

    // IF/ID
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            if_id <= '0;
        else if (!stall_if)
            if_id <= if_id_next;
    end

    assign if_id_next.valid = !halt_flag;
    assign if_id_next.ctrl  = '0;  // 由 id_stage 组合译码在 ID 级使用 inst
    assign if_id_next.pc    = pc;

    // =========================================================================
    // ID — 译码 + RegFile
    // =========================================================================
    decoded_inst_t id_ctrl;
    logic [3:0]    rs1_addr, rs2_addr;
    logic [DATA_W-1:0] rs1_val, rs2_val;

    id_stage u_id (
        .inst     (inst_data),
        .ctrl     (id_ctrl),
        .rs1_addr (rs1_addr),
        .rs2_addr (rs2_addr)
    );

    logic        rf_we;
    logic [3:0]  rf_waddr;
    logic [DATA_W-1:0] rf_wdata;

    reg_file u_rf (
        .clk     (clk),
        .rst_n   (rst_n),
        .raddr_a (rs1_addr),
        .raddr_b (rs2_addr),
        .rdata_a (rs1_val),
        .rdata_b (rs2_val),
        .we      (rf_we),
        .waddr   (rf_waddr),
        .wdata   (rf_wdata)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            id_ex <= '0;
        else if (!stall_id)
            id_ex <= bubble_ex ? '0 : id_ex_next;
    end

    assign id_ex_next.valid   = if_id.valid;
    assign id_ex_next.ctrl    = id_ctrl;
    assign id_ex_next.rs1_val = rs1_val;
    assign id_ex_next.rs2_val = rs2_val;
    assign id_ex_next.pc      = if_id.pc;

    // =========================================================================
    // EX — ALU / MUL / DIV
    // =========================================================================
    logic [DATA_W-1:0] alu_y, mul_y, ex_result;
    logic [2:0]        alu_op;
    logic              div_start, div_done, div_busy;
    logic [DATA_W-1:0] div_quotient;

    always_comb begin
        alu_op = 3'b000;
        unique case (id_ex.ctrl.op)
            OP_ADD: alu_op = 3'b000;
            OP_SUB: alu_op = 3'b001;
            OP_SHL: alu_op = 3'b010;
            OP_SHR: alu_op = 3'b011;
            default: alu_op = 3'b000;
        endcase
    end

    alu u_alu (
        .op    (alu_op),
        .a     (id_ex.rs1_val),
        .b     (id_ex.rs2_val),
        .shamt (id_ex.rs2_val[3:0]),
        .y     (alu_y)
    );

    mul_unit u_mul (
        .a (id_ex.rs1_val),
        .b (id_ex.rs2_val),
        .y (mul_y)
    );

    // DIV 在 EX 段产生 exactly 1 周期的 start 脉冲（div_busy 时不再重复触发）
    assign div_start = id_ex.valid && id_ex.ctrl.is_div && !div_busy;

    div_unit u_div (
        .clk       (clk),
        .rst_n     (rst_n),
        .start     (div_start),
        .dividend  (id_ex.rs1_val),
        .divisor   (id_ex.rs2_val),
        .busy      (div_busy),
        .done      (div_done),
        .quotient  (div_quotient)
    );

    always_comb begin
        unique case (id_ex.ctrl.op)
            OP_MUL:  ex_result = mul_y;
            OP_DIV:  ex_result = div_quotient;
            OP_MOV:  ex_result = id_ex.rs1_val;
            OP_LDI:  ex_result = sram_to_q124({8'b0, id_ex.ctrl.imm8}, 1'b1);
            default: ex_result = alu_y;
        endcase
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            ex_mem <= '0;
        else if (!div_busy || div_done)
            ex_mem <= ex_mem_next;
    end

    assign ex_mem_next.valid   = id_ex.valid && !id_ex.ctrl.mem_read && !id_ex.ctrl.mem_write;
    assign ex_mem_next.ctrl    = id_ex.ctrl;
    assign ex_mem_next.rs1_val = ex_result;
    assign ex_mem_next.rs2_val = id_ex.rs2_val;
    assign ex_mem_next.pc      = id_ex.pc;

    // =========================================================================
    // MEM — SRAM 仲裁
    // =========================================================================
    logic [DATA_W-1:0] load_data;
    logic              sram_stall, mem_wb_valid;

    mem_stage u_mem (
        .clk              (clk),
        .rst_n            (rst_n),
        .valid            (id_ex.valid && (id_ex.ctrl.mem_read || id_ex.ctrl.mem_write)),
        .ctrl             (id_ex.ctrl),
        .rs1_val          (id_ex.rs1_val),
        .rs2_val          (id_ex.rs2_val),
        .sram_req         (sram_req),
        .sram_we          (sram_we),
        .sram_addr        (sram_addr),
        .sram_wdata       (sram_wdata),
        .sram_grant       (sram_grant),
        .sram_rdata       (sram_rdata),
        .sram_rdata_valid (sram_rdata_valid),
        .stall            (sram_stall),
        .load_data        (load_data),
        .mem_wb_valid     (mem_wb_valid)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            mem_wb <= '0;
        else
            mem_wb <= mem_wb_next;
    end

    assign mem_wb_next.valid   = ex_mem.valid || mem_wb_valid;
    assign mem_wb_next.ctrl    = id_ex.ctrl.mem_read ? id_ex.ctrl : ex_mem.ctrl;
    assign mem_wb_next.rs1_val = id_ex.ctrl.mem_read ? load_data : ex_mem.rs1_val;
    assign mem_wb_next.pc      = id_ex.pc;

    // =========================================================================
    // WB + Hazard
    // =========================================================================
    logic stall_if, stall_id, flush_id, bubble_ex;

    hazard_unit u_hazard (
        .id_ex_valid  (id_ex.valid),
        .id_ex_ctrl   (id_ex.ctrl),
        .if_id_rd     (id_ctrl.rd),
        .if_id_rs1    (rs1_addr),
        .if_id_rs2    (rs2_addr),
        .div_busy     (div_busy),
        .sram_stall   (sram_stall),
        .stall_if     (stall_if),
        .stall_id     (stall_id),
        .flush_id     (flush_id),
        .bubble_ex    (bubble_ex)
    );

    // DIV 结果：done 那拍写回 rd；其他指令 WB 正常写回
    assign rf_we    = mem_wb.valid && mem_wb.ctrl.wb_en &&
                      (!mem_wb.ctrl.is_div || div_done);
    assign rf_waddr = mem_wb.ctrl.rd;
    assign rf_wdata = mem_wb.rs1_val;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            halt_flag <= 1'b0;
        else if (id_ctrl.op == OP_HALT && if_id.valid)
            halt_flag <= 1'b1;
    end

    assign calc_busy   = !halt_flag && (pc != '0 || start);
    assign calc_done   = halt_flag;
    assign calc_result = mem_wb.ctrl.rd == 4'hB ? mem_wb.rs1_val : rf_wdata;  // R11 或最后写回

endmodule
