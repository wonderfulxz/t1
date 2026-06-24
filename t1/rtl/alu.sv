// alu.sv — 加减与算术移位（组合逻辑）
module alu #(
    parameter int DATA_W = 20
) (
    input  logic [2:0]         op,       // 000=ADD 001=SUB 010=SHL 011=SHR
    input  logic [DATA_W-1:0]  a,
    input  logic [DATA_W-1:0]  b,
    input  logic [3:0]         shamt,
    output logic [DATA_W-1:0]  y
);
    always_comb begin
        unique case (op)
            3'b000: y = a + b;
            3'b001: y = a - b;
            3'b010: y = a << shamt;
            3'b011: y = a >>> shamt;  // 算术右移
            default: y = a;
        endcase
    end
endmodule
