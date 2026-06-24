// calc_pkg.sv — 计算调理核心：常量、指令编码、定点类型
package calc_pkg;

    localparam int DATA_W      = 20;   // Q12.4 中间变量 / GPR 位宽
    localparam int SRAM_ADDR_W = 8;    // 主 SRAM：256 字，8 bit 地址 (0x00~0xFF)
    localparam int INST_ADDR_W = 8;    // 指令 SRAM 地址（可与主 SRAM 独立扩展）
    localparam int INST_W      = 16;   // 指令位宽
    localparam int SRAM_DATA_W = 16;   // 主 SRAM 每字 16 bit
    localparam int GPR_NUM     = 16;   // R0..R15
    localparam int FRAC_BITS   = 4;    // 小数位

    // 兼容旧名
    localparam int ADDR_W = SRAM_ADDR_W;

    // -------------------------------------------------------------------------
    // 指令 opcode [15:12]
    // -------------------------------------------------------------------------
    typedef enum logic [3:0] {
        OP_NOP   = 4'h0,
        OP_LOAD  = 4'h1,   // I: rd, imm8           — MEM[imm8] → rd（8bit 地址覆盖 256 字）
        OP_LOADR = 4'h2,   // R: rd, rs1, imm4      — MEM[rs1+sext(imm4)] → rd
        OP_STORE = 4'h3,   // S: rs2, rs1, imm4     — rs2 → MEM[rs1+imm4]
        OP_ADD   = 4'h4,   // R: rd = rs1 + rs2
        OP_SUB   = 4'h5,   // R: rd = rs1 - rs2
        OP_MUL   = 4'h6,   // R: rd = (rs1*rs2)>>FRAC_BITS
        OP_DIV   = 4'h7,   // R: rd = (rs1<<FRAC_BITS)/rs2, 多周期
        OP_SHL   = 4'h8,   // R: rd = rs1 << rs2[3:0]
        OP_SHR   = 4'h9,   // R: rd = rs1 >> rs2[3:0]
        OP_MOV   = 4'hA,   // R: rd = rs1
        OP_LDI   = 4'hB,   // I: rd, imm8           — rd = sext(imm8)<<FRAC_BITS
        OP_MAC   = 4'hC,   // 保留：乘加宏
        OP_HALT  = 4'hD,
        OP_WAIT  = 4'hE,
        OP_RSVD  = 4'hF
    } opcode_e;

    // -------------------------------------------------------------------------
    // 译码后内部控制信号
    // -------------------------------------------------------------------------
    typedef struct packed {
        logic        valid;
        opcode_e     op;
        logic [3:0]  rd;
        logic [3:0]  rs1;
        logic [3:0]  rs2;
        logic [7:0]  imm8;
        logic [3:0]  imm4;
        logic        mem_read;     // LOAD / LOADR
        logic        mem_write;    // STORE
        logic        wb_en;        // 写回 GPR
        logic        is_div;       // 除法多周期
        logic        ext_signed;   // LOAD 符号扩展 (imm8[6] 或模式位)
    } decoded_inst_t;

    // -------------------------------------------------------------------------
    // 流水线寄存器 payload
    // -------------------------------------------------------------------------
    typedef struct packed {
        logic               valid;
        decoded_inst_t      ctrl;
        logic [DATA_W-1:0]  rs1_val;
        logic [DATA_W-1:0]  rs2_val;
        logic [ADDR_W-1:0]  pc;
    } if_id_t, id_ex_t, ex_mem_t, mem_wb_t;

    // -------------------------------------------------------------------------
    // 指令域提取
    // -------------------------------------------------------------------------
    function automatic logic [3:0] inst_opcode(input logic [INST_W-1:0] inst);
        return inst[15:12];
    endfunction

    function automatic logic [3:0] inst_rd(input logic [INST_W-1:0] inst);
        return inst[11:8];
    endfunction

    function automatic logic [3:0] inst_rs1(input logic [INST_W-1:0] inst);
        return inst[7:4];
    endfunction

    function automatic logic [3:0] inst_rs2(input logic [INST_W-1:0] inst);
        return inst[3:0];
    endfunction

    function automatic logic [7:0] inst_imm8(input logic [INST_W-1:0] inst);
        return inst[7:0];
    endfunction

    function automatic logic [3:0] inst_imm4(input logic [INST_W-1:0] inst);
        return inst[3:0];
    endfunction

    // 16 bit SRAM 数据 → Q12.4 (左移 4 bit)
    function automatic logic [DATA_W-1:0] sram_to_q124(
        input logic [15:0] raw,
        input logic        signed_ext
    );
        logic [DATA_W-1:0] ext;
        if (signed_ext)
            ext = {{4{raw[15]}}, raw};
        else
            ext = {4'b0, raw};
        return ext << FRAC_BITS;
    endfunction

endpackage
