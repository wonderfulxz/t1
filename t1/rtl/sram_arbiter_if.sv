// sram_arbiter_if.sv — 与芯片主 SRAM 仲裁器的接口定义（供 calc_engine 对接）
interface sram_arbiter_if #(
    parameter int ADDR_W = 8,    // 主 SRAM 256 字
    parameter int DATA_W = 16
);
    logic              req;
    logic              we;
    logic [ADDR_W-1:0] addr;
    logic [DATA_W-1:0] wdata;
    logic              grant;         // 1 = 本主设备获授权，可发起传输
    logic [DATA_W-1:0] rdata;
    logic              rdata_valid;   // grant 后下一周期拉高

    modport master (
        output req, we, addr, wdata,
        input  grant, rdata, rdata_valid
    );

    modport slave (
        input  req, we, addr, wdata,
        output grant, rdata, rdata_valid
    );
endinterface
