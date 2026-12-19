`timescale 1ns/1ps
// Independent synthetic line beside the BBU fixture. A transition deliberately
// between capture points must resolve differently. This is not a measured bus.
module window_tb;
  parameter real HIGH_NS=3.858, LOW_NS=3.858, LAG=30;
  bbu_tb #(.HIGH_NS(HIGH_NS),.LOW_NS(LOW_NS),.LAG(LAG),.JITTER_NS(0.05),
           .ROM_NS(180),.OFF_NS(8),.SKEW(4),.D2(13),.D3(3),.D7(3),.D8(3)) t();
  reg line, held;
  integer a=0,b=0;
  always @(negedge t.as_n) line=1;
  always @(posedge t.pi) if(t.a[23:16]==8'h40 && t.cpu.state==5 && t.cpu.c7m_rising)
    #24 line=0;
  always @* if(t.rl) held=line;
  always @(posedge t.as_n) if(t.a[23:16]===8'h40 && t.busy) begin
    if(held!==!t.cpu.status[4]) $fatal(1,"synthetic late bit not discriminated");
    if(t.cpu.status[4])b=b+1;else a=a+1;
    if(a==2 && b==2)$display("PASS synthetic window A=1 B=0");
  end
endmodule
