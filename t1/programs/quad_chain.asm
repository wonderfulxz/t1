; quad_chain.asm — 四方程串联示例程序
; 方程形式: y = a·x² + b·x + c  （多项式求值，非求根）
; 定点: Q12.4，GPR 20 bit，SRAM 256×16bit，地址 8 bit
;
; 数据流:
;   QUAD1(x;  a1,b1,c1) -> y1 -> R8
;   QUAD2(y1; a2,b2,c2) -> y2 -> R9
;   QUAD3(x;  a3,b3,c3) -> y3 -> R10
;   result = y2 / y3 -> R11
;
; SRAM 地址映射
;   0x00: x     0x01: a1  0x02: b1  0x03: c1
;   0x10: a2    0x11: b2  0x12: c2
;   0x20: a3    0x21: b3  0x22: c3
;   0xFF: result 输出

; ---- 方程 1 ----
; LOAD R0, #0x00        ; x
; LOAD R1, #0x01        ; a1
; LOAD R2, #0x02        ; b1
; LOAD R3, #0x03        ; c1
; MUL  R4, R0, R0       ; x²
; MUL  R5, R1, R4       ; a·x²
; MUL  R6, R2, R0       ; b·x
; ADD  R7, R5, R6
; ADD  R8, R7, R3       ; y1

; ---- 方程 2 (x=y1=R8) ----
; LOAD R1, #0x10
; LOAD R2, #0x11
; LOAD R3, #0x12
; MUL  R4, R8, R8
; MUL  R5, R1, R4
; MUL  R6, R2, R8
; ADD  R7, R5, R6
; ADD  R9, R7, R3       ; y2

; ---- 方程 3 (x=R0) ----
; LOAD R0, #0x00
; LOAD R1, #0x20
; LOAD R2, #0x21
; LOAD R3, #0x22
; MUL  R4, R0, R0
; MUL  R5, R1, R4
; MUL  R6, R2, R0
; ADD  R7, R5, R6
; ADD  R10,R7, R3       ; y3

; ---- 除法 ----
; DIV  R11, R9, R10     ; start 脉冲 1 周期，等待 done
; STORE via S-type to 0xFF
; HALT

; 机器码 (hex): [15:12]op [11:8]rd [7:4]rs1 [3:0]rs2
; PC  Inst    汇编
; 00  1100    LOAD R0, #0x00
; 01  1101    LOAD R1, #0x01
; 02  1202    LOAD R2, #0x02
; 03  1303    LOAD R3, #0x03
; 04  6400    MUL  R4, R0, R0
; 05  6514    MUL  R5, R1, R4
; 06  6620    MUL  R6, R2, R0
; 07  7656    ADD  R7, R5, R6
; 08  8873    ADD  R8, R7, R3
; 09  1110    LOAD R1, #0x10
; 0A  1211    LOAD R2, #0x11
; 0B  1312    LOAD R3, #0x12
; 0C  6488    MUL  R4, R8, R8
; 0D  6514    MUL  R5, R1, R4
; 0E  6628    MUL  R6, R2, R8
; 0F  7656    ADD  R7, R5, R6
; 10  8973    ADD  R9, R7, R3
; 11  1100    LOAD R0, #0x00
; 12  1120    LOAD R1, #0x20
; 13  1221    LOAD R2, #0x21
; 14  1322    LOAD R3, #0x22
; 15  6400    MUL  R4, R0, R0
; 16  6514    MUL  R5, R1, R4
; 17  6620    MUL  R6, R2, R0
; 18  7656    ADD  R7, R5, R6
; 19  8A73    ADD  R10,R7, R3
; 1A  7B9A    DIV  R11, R9, R10
; 1B  3BFF    STORE R11 to [R0+#0xFF]  (需先 MOV 基址或专用 STORE 编码)
; 1C  D000    HALT
