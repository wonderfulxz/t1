// id_stage.sv — 译码：16 bit 指令 → 控制信号 + 寄存器读
module id_stage import calc_pkg::*; (
    input  logic [INST_W-1:0] inst,
    output decoded_inst_t       ctrl,
    output logic [3:0]          rs1_addr,
    output logic [3:0]          rs2_addr
);
    logic [3:0] op;
    assign op = inst_opcode(inst);

    always_comb begin
        ctrl        = '0;
        ctrl.valid  = (inst != 16'h0000);
        ctrl.op     = opcode_e'(op);
        ctrl.rd     = inst_rd(inst);
        ctrl.rs1    = inst_rs1(inst);
        ctrl.rs2    = inst_rs2(inst);
        ctrl.imm8   = inst_imm8(inst);
        ctrl.imm4   = inst_imm4(inst);
        ctrl.ext_signed = inst_imm8(inst)[6];  // bit6: 1=有符号扩展

        unique case (op)
            OP_LOAD, OP_LOADR: begin
                ctrl.mem_read = 1'b1;
                ctrl.wb_en    = 1'b1;
            end
            OP_STORE: begin
                ctrl.mem_write = 1'b1;
            end
            OP_ADD, OP_SUB, OP_MUL, OP_SHL, OP_SHR, OP_MOV, OP_LDI: begin
                ctrl.wb_en = 1'b1;
            end
            OP_DIV: begin
                ctrl.wb_en = 1'b1;
                ctrl.is_div = 1'b1;
            end
            OP_HALT: begin
                ctrl.valid = 1'b0;
            end
            default: ;
        endcase
    end

    assign rs1_addr = inst_rs1(inst);
    assign rs2_addr = (op == OP_STORE) ? inst_rd(inst) : inst_rs2(inst);  // STORE: rd 域作 rs2
endmodule
