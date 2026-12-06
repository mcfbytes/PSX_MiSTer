// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/psx_sdram.sh's SDRAM chip: one clock, ideal phase. Deterministic contents (a hash of the address, overwritten by writes).
`timescale 1ns/1ps
module psx_sdram_model(input clk, input ncs, input nras, input ncas, input nwe, input [12:0] a, input [1:0] ba,
                 inout [15:0] dq);
reg [2:0] cl = 3'd2;
reg [12:0] row [0:7];
reg [15:0] mem [0:(1<<18)-1];
reg        mv  [0:(1<<18)-1];
reg [15:0] pd [0:4]; reg pv [0:4];
integer i;
reg [15:0] old;
initial begin for (i = 0; i < (1<<18); i = i + 1) mv[i] = 0; for (i = 0; i < 5; i = i + 1) pv[i] = 0; end
function [17:0] key(input c, input [1:0] b, input [12:0] r, input [8:0] col);
	reg [24:0] k; begin k = {c, b, r, col}; key = k[17:0] ^ {k[24:18], 11'd0} ^ {7'd0, k[24:14]}; end
endfunction
function [15:0] rdw(input c, input [1:0] b, input [12:0] r, input [8:0] col);
	reg [17:0] k; begin k = key(c,b,r,col); rdw = mv[k] ? mem[k] : ({k[7:0], k[15:8]} ^ 16'h5AC3); end
endfunction
wire [2:0] cmd = {nras, ncas, nwe};
assign dq = pv[0] ? pd[0] : 16'bz;
always @(posedge clk) begin
	for (i = 0; i < 4; i = i + 1) begin pd[i] <= pd[i+1]; pv[i] <= pv[i+1]; end
	pv[4] <= 0;
	case (cmd)
		3'b000: cl <= a[6:4];
		3'b011: row[{ncs, ba}] <= a;
		3'b101: begin   // READ, burst 2: first word sampled by the controller cl edges after this one
			pd[cl-1] <= rdw(ncs, ba, row[{ncs, ba}], a[8:0]);        pv[cl-1] <= 1;
			pd[cl]   <= rdw(ncs, ba, row[{ncs, ba}], a[8:0] + 9'd1); pv[cl]   <= 1;
		end
		3'b100: begin   // WRITE, single; A[12:11] are the byte masks
			old = rdw(ncs, ba, row[{ncs, ba}], a[8:0]);
			mv[key(ncs, ba, row[{ncs, ba}], a[8:0])] <= 1;
			mem[key(ncs, ba, row[{ncs, ba}], a[8:0])] <= {a[12] ? old[15:8] : dq[15:8], a[11] ? old[7:0] : dq[7:0]};
		end
		default: ;
	endcase
end
endmodule
module altddio_out #(parameter extend_oe_disable="", intended_device_family="", invert_output="", lpm_hint="", lpm_type="",
                     oe_reg="", power_up_high="", width=1)
	(input datain_h, input datain_l, input outclock, output dataout, input aclr, input aset, input oe, input outclocken, input sclr, input sset);
assign dataout = ~outclock;
endmodule
module de25_sdram_clk(input clk, output SDRAM_CLK); assign SDRAM_CLK = clk; endmodule
