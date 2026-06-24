// hazard_unit.sv — 流水线冒险检测：load-use / div_busy / sram_wait
module hazard_unit import calc_pkg::*; (
    input  logic        id_ex_valid,
    input  decoded_inst_t id_ex_ctrl,
    input  logic [3:0]  if_id_rd,
    input  logic [3:0]  if_id_rs1,
    input  logic [3:0]  if_id_rs2,
    input  logic        div_busy,
    input  logic        sram_stall,
    output logic        stall_if,
    output logic        stall_id,
    output logic        flush_id,
    output logic        bubble_ex
);
    logic load_use_hazard;

    // LOAD / LOADR 后紧跟使用 rd 的指令 → 插入 1 个 bubble
    assign load_use_hazard =
        id_ex_valid &&
        id_ex_ctrl.mem_read &&
        ((id_ex_ctrl.rd == if_id_rs1 && if_id_rs1 != 4'h0) ||
         (id_ex_ctrl.rd == if_id_rs2 && if_id_rs2 != 4'h0));

    logic pipeline_stall;
    assign pipeline_stall = div_busy || sram_stall || load_use_hazard;

    assign stall_if  = pipeline_stall;
    assign stall_id  = pipeline_stall;
    assign flush_id  = 1'b0;
    assign bubble_ex = load_use_hazard && !div_busy && !sram_stall;
endmodule
