# 数字计算调理模块 — 架构设计

## 1. 设计目标

基于已有底层 **乘法器 / 除法器 / 加法器** 与 **主 SRAM 仲裁器接口**，实现一个带简单指令集与五级流水线的 **计算调理核心 (Calc Engine)**，完成：

1. 一元二次方程求值（4 次，系数各异，从主 SRAM 读取）
2. 方程 1 输出 → 方程 2 输入（顺序依赖）
3. 方程 3 独立求值
4. 方程 2 输出 ÷ 方程 3 输出 → 最终结果

中间变量与通用寄存器均为 **20 bit**（相对 16 bit 参数多 4 bit 小数位，定点格式 **Q12.4**）。

**方程语义**：多项式求值 `y = a·x² + b·x + c`（不是求根）。

**主 SRAM**：256 字 × 16 bit，**8 bit 地址**（0x00～0xFF），LOAD 的 imm8 可直接寻址全空间。

---

## 2. 系统框图

```
                    ┌─────────────────────────────────────────────────────────┐
  inst_sram ───────►│  IF          ID          EX          MEM         WB     │
  (专用, 无等待)     │  取指        译码        执行        访存        写回     │
                    │   │           │           │           │           │      │
                    │   └───────────┴───────────┴───────────┴───────────┘      │
                    │                       │                                   │
                    │              ┌────────▼────────┐                          │
                    │              │  Hazard / Stall   │◄── div_busy             │
                    │              │  控制器           │◄── sram_wait             │
                    │              └────────┬────────┘◄── load_use_stall         │
                    │                       │                                   │
                    │   ┌───────────────────┼───────────────────┐               │
                    │   │                   │                   │               │
                    │   ▼                   ▼                   ▼               │
                    │ RegFile(16×20)    Exec Unit           Mem Access Unit       │
                    │                   ├ ALU(add/sub/shift)                     │
                    │                   ├ Multiplier (组合, 1cyc)                │
                    │                   └ Divider FSM (时序, N cyc)              │
                    └───────────────────────────┬───────────────────────────────┘
                                                │
                                    sram_arbiter_if (主 SRAM, 可等待, +1cyc 延迟)
```

---

## 3. 数据通路规格

| 项目 | 位宽 / 行为 |
|------|-------------|
| 指令 | 16 bit，来自专用 inst_sram，每周期可取，无仲裁等待 |
| 主 SRAM 容量 | **256 字**，地址 **8 bit** |
| SRAM 读数据 | 16 bit，请求后 **下一周期** 有效 |
| 通用寄存器 GPR | 16 个 × 20 bit，Q12.4 |
| 运算单元输出 | 20 bit |
| LOAD 扩展 | 16 bit SRAM 数据符号扩展或零扩展至 20 bit（由指令位控制） |
| 乘法器 | 组合逻辑，EX 阶段单周期出结果 |
| 加法器 / 移位 ALU | 组合逻辑，EX 阶段单周期 |
| 除法器 | 时序逻辑：**start 拉高 1 周期**启动，**done** 完成；期间 busy，全线 stall |

---

## 4. 指令集 (16 bit ISA)

### 4.1 编码格式

采用 **4 bit 操作码 + 两种操作数格式**：

**R 型**（双寄存器操作）  
`[15:12] opcode | [11:8] rd | [7:4] rs1 | [3:0] rs2`

**I 型**（立即数 / 访存偏移）  
`[15:12] opcode | [11:8] rd | [7:0] imm8`

**S 型**（STORE 专用，rs2 与 imm 复用字段）  
`[15:12] opcode | [11:8] rs2 | [7:4] rs1 | [3:0] imm4`

### 4.2 指令表

| opcode | 助记符 | 格式 | 功能 |
|--------|--------|------|------|
| 0000 | NOP | — | 空操作 |
| 0001 | LOAD | I | `rd = sext/zext(MEM[imm8])`，发起 SRAM 读，MEM 阶段收数 |
| 0010 | LOADR | R | `rd = sext/zext(MEM[rs1 + sext(imm4)])`，基址+偏移 |
| 0011 | STORE | S | `MEM[rs1 + imm4] = rs2[19:4]` 或截断写 16 bit |
| 0100 | ADD | R | `rd = rs1 + rs2` |
| 0101 | SUB | R | `rd = rs1 - rs2` |
| 0110 | MUL | R | `rd = (rs1 * rs2) >> 4` 保持 Q12.4 定点 |
| 0111 | DIV | R | 启动除法 `rd = (rs1 << 4) / rs2`，多周期完成 |
| 1000 | SHL | R | `rd = rs1 << rs2[3:0]` 算术左移 |
| 1001 | SHR | R | `rd = rs1 >> rs2[3:0]` 算术右移 |
| 1010 | MOV | R | `rd = rs1` |
| 1011 | LDI | I | `rd = sext(imm8) << 4` 加载 16 bit 立即数到 Q12.4 |
| 1100 | MAC | R | `rd = rs1 + ((rs2 * rt) >> 4)`，需扩展为 3 寄存器或宏序列 |
| 1101 | HALT | — | 停止取指，拉高 done |
| 1110 | WAIT | — | 显式等待 SRAM 仲裁就绪（通常由硬件自动 stall） |
| 1111 | RESERVED | — | 保留 |

> **注**：MAC 在初版可用 `MUL + ADD` 两条指令替代；1100 保留作后续融合乘加优化。

### 4.3 LOAD 符号扩展控制

在 I 型 LOAD 的 `imm8[7]` 或独立模式寄存器中约定：  
- 系数 a, b, c 通常为有符号 → 符号扩展  
- 地址偏移 → 零扩展  

初版可在 `imm8[6]` 置 `ext_sel`：`0=sext, 1=zext`。

---

## 5. 流水线阶段行为

| 阶段 | 动作 |
|------|------|
| **IF** | `pc++`，从 inst_sram 读 16 bit 指令（无等待） |
| **ID** | 译码；读 GPR rs1/rs2；检测 load-use 冒险 |
| **EX** | ALU / MUL 组合运算；DIV 在此发起并锁存操作数 |
| **MEM** | LOAD/STORE 与仲裁器交互；读数据延迟 1 周期在 MEM 末 / WB 初写入 |
| **WB** | 写回 GPR；DIV 完成时写回 rd |

### 5.1 Stall 条件

1. **SRAM 仲裁未授权** → MEM 阶段 stall，IF/ID 随之冻结（flush 不前进）
2. **LOAD-use 冒险** → LOAD 后一条指令若使用 rd，ID/EX 间插入 1 bubble
3. **DIV 忙** → 从 DIV 发起到 `div_done`，全线 stall（除法器独占 EX）
4. **SRAM 读延迟** → LOAD 在 MEM 发出 req，WB 写回（或 MEM/WB 间再插 1 级，见实现选项）

推荐 **LOAD 结果在 WB 写回**（2 周期访存延迟：EX 发地址 → MEM 收数据 → WB 写入）。

### 5.2 定点格式 Q12.4

- 16 bit SRAM 参数视为 Q12.4 或 Q15.0 整数，LOAD 时左移 4 bit 对齐：`rd = sext(data) << 4`
- MUL：`result = (a * b) >> 4`
- DIV：`result = (a << 4) / b` 保持商为 Q12.4

---

## 6. 子模块划分

```
calc_engine/
├── calc_engine_top.sv      # 顶层，例化各子模块与流水线寄存器
├── calc_pkg.sv             # 常量、opcode、状态枚举
├── if_stage.sv             # PC + inst_sram 接口
├── id_stage.sv             # 译码 + 寄存器堆读端口
├── ex_stage.sv             # ALU / MUL / DIV 启动
├── mem_stage.sv            # SRAM 仲裁读写 + 等待逻辑
├── wb_stage.sv             # 写回 mux
├── reg_file.sv             # 16×20 双读单写
├── hazard_unit.sv          # stall / bubble 生成
├── alu.sv                    # 加、减、移位
├── mul_unit.sv               # 封装已有乘法器
├── div_unit.sv               # 封装已有时序除法器 + busy/done
└── sram_arbiter_if.sv        # 与现有仲裁器对接的握手信号
```

### 6.1 外部接口（顶层）

```systemverilog
// 指令 SRAM — 专用，无仲裁
input  logic        inst_rd_valid;
output logic [15:0] inst_addr;
input  logic [15:0] inst_data;

// 主 SRAM — 经仲裁器
output logic        sram_req;
output logic        sram_we;
output logic [15:0] sram_addr;
output logic [15:0] sram_wdata;
input  logic        sram_grant;      // 仲裁授权，0 = 需等待
input  logic [15:0] sram_rdata;      // grant 后下一周期有效
input  logic        sram_rdata_valid;

// 状态
output logic        calc_busy;
output logic        calc_done;
output logic [19:0] calc_result;     // 最终 Q12.4 结果
```

---

## 7. 四方程运算流程

### 7.1 一元二次方程求值

对 `f(x) = a·x² + b·x + c`（系数 a,b,c 从 SRAM 读取，x 来自寄存器或上一步结果）：

```
t0 = x * x           // MUL
t1 = a * t0          // MUL  → a·x²
t2 = b * x           // MUL  → b·x
t3 = t1 + t2         // ADD
y  = t3 + c          // ADD  → 结果写入 rd
```

共 **4 条算术指令 + 3 次 LOAD 系数**（若 a,b,c 地址连续可优化）。

### 7.2 整体数据流

```
SRAM ──► [a1,b1,c1] ──► QUAD(x0) ──► y1 ──► QUAD(y1 as x) ──► y2 ──┐
                                                                      ├──► DIV ──► result
SRAM ──► [a3,b3,c3] ──► QUAD(x0') ──► y3 ────────────────────────────┘
```

- **方程 1**：x = 外部输入 `x0`（可从 SRAM 或 R0 初始值）
- **方程 2**：x = y1
- **方程 3**：x = x0'（可与 x0 相同或独立，系数 a3,b3,c3 不同）
- **最终**：`result = y2 / y3`

### 7.3 示例汇编程序（伪代码）

| PC | 指令 | 说明 |
|----|------|------|
| 0x00 | LDI R0, x0_addr | 加载初始 x（或 LOAD from SRAM） |
| 0x01 | LOAD R1, a1 | 方程1 系数 a |
| 0x02 | LOAD R2, b1 | 方程1 系数 b |
| 0x03 | LOAD R3, c1 | 方程1 系数 c |
| 0x04 | MUL R4, R0, R0 | x² |
| 0x05 | MUL R5, R1, R4 | a·x² |
| 0x06 | MUL R6, R2, R0 | b·x |
| 0x07 | ADD R7, R5, R6 | a·x²+b·x |
| 0x08 | ADD R8, R7, R3 | **y1** |
| 0x09 | LOAD R1, a2 | 方程2 系数 |
| 0x0A | LOAD R2, b2 | |
| 0x0B | LOAD R3, c2 | |
| 0x0C | MUL R4, R8, R8 | y1² |
| 0x0D | MUL R5, R1, R4 | |
| 0x0E | MUL R6, R2, R8 | |
| 0x0F | ADD R7, R5, R6 | |
| 0x10 | ADD R9, R7, R3 | **y2** |
| 0x11 | LOAD R1, a3 | 方程3 |
| ... | ... | 同上方 QUAD 序列，输入 R0，结果 **y3→R10** |
| 0x18 | DIV R11, R9, R10 | **result = y2/y3** |
| 0x19 | STORE R11, out_addr | 可选写回 SRAM |
| 0x1A | HALT | |

完整机器码见 `programs/quad_chain.asm`。

---

## 8. 冒险与精度要点

| 场景 | 处理方式 |
|------|----------|
| y1 后立即用于方程2 | MUL/ADD 结果在 WB 写回；下条指令读 R8 时若在同一条指令 EX 需 R8，插入 1 stall 或前递 WB→EX |
| DIV 后 STORE | DIV 多周期，done 前全线 stall；完成后正常 WB |
| SRAM 被占用 | mem_stage 保持 req 直到 grant；流水线冻结 |
| 20 bit 溢出 | MUL 内部 40 bit 中间积，右移 4 bit 后饱和或截断（可在 mul_unit 参数化） |

### 前递路径（建议初版实现）

- EX/MEM → EX：ALU/MUL 结果
- MEM/WB → EX：LOAD 结果、DIV 结果

---

## 9. 后续扩展

1. **宏指令 QUAD**：单条指令触发 micro-sequencer 自动完成 4 步 QUAD，减少 inst_sram 用量  
2. **双缓冲 SRAM 预取**：在仲裁等待期间预取下一系数地址  
3. **FPU 接口**：若需更高精度，扩展至 32 bit 浮点协处理器  
4. **中断 / 调试**：HALT 改为可恢复 WAIT，暴露 PC 与 GPR 快照  

---

## 10. 文件索引

| 文件 | 内容 |
|------|------|
| `rtl/calc_pkg.sv` | ISA 常量与类型 |
| `rtl/calc_engine_top.sv` | 顶层连线 |
| `rtl/*_stage.sv` | 流水线各级 |
| `programs/quad_chain.asm` | 四方程示例程序 |
| `docs/ARCHITECTURE.md` | 工程师简明架构 |
| `docs/BEGINNER_GUIDE.md` | 零基础详细讲解（流水线、指令、背景知识） |
