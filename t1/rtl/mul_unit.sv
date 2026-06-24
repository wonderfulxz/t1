// mul_unit.sv — 定点乘法 wrapper（组合逻辑，Q12.4 × Q12.4 → Q12.4）
module mul_unit #(
    parameter int DATA_W   = 20,
    parameter int FRAC_BITS = 4
) (
    input  logic [DATA_W-1:0] a,
    input  logic [DATA_W-1:0] b,
    output logic [DATA_W-1:0] y
);
    logic [2*DATA_W-1:0] full_prod;
    assign full_prod = a * b;
    assign y = full_prod[DATA_W+FRAC_BITS-1:FRAC_BITS];  // 右移 FRAC_BITS 保持 Q12.4
endmodule
