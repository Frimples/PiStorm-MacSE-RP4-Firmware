`timescale 1ns/1ps
// Shadow both possible U3 capture modes without driving any motherboard net.
module u3_tb;
  parameter real HIGH_NS=3.858, LOW_NS=3.858;
  parameter integer PHASE=0, LAG=30;
  bbu_tb #(.HIGH_NS(HIGH_NS),.LOW_NS(LOW_NS),.PHASE(PHASE),.LAG(LAG),
    .JITTER_NS(0.05),.D2(8.545),.D3(8.545),.D9(11.906)) t();
  realtime start, rise, fall;
  integer a=0,b=0;
  reg q374,q373;
  // Model a late transition relative to the opening edge, not ROM select:
  // the BBU's wait states vary independently of the selected mode.
  reg settled;
  always @(negedge t.as_n) settled=0;
  always @(posedge t.rl) #40 settled=1;
  integer ticks=0, opened=0, base=0;
  always @(posedge t.pi) begin
    ticks=ticks+1;
    if(t.cpu.state==4 && !t.cpu.LTCH_D_RD_L)opened=ticks;
    if(t.cpu.state==5 && t.cpu.c7m_rising)base=ticks;
  end
  always @(posedge t.cpu.LTCH_D_RD_L) if(ticks!=opened)$fatal(1,"unexpected opening edge");
  always @(negedge t.cpu.LTCH_D_RD_L) if(t.a[23:16]===8'h40 && t.busy)
    if(ticks-base!=3*t.cpu.status[4])$fatal(1,"unexpected closing edge");
  always @(negedge t.romen) start=$realtime;
  always @(posedge t.rl) begin rise=$realtime-start; q374=!settled; end
  always @* if(t.rl) q373=!settled;
  always @(negedge t.rl) fall=$realtime-start;
  always @(posedge t.as_n) if(t.a[23:16]===8'h40 && t.busy) begin
    $display("MODE=%b rise=%0.3f fall=%0.3f 374=%b 373=%b",t.cpu.status[4],rise,fall,q374,q373);
    if({q374,q373}!==2'b10 || fall-rise<=40)$fatal(1,"edge witness");
    if(t.cpu.status[4])b=b+1;else a=a+1;
    if(a==2 && b==2)$display("PASS U3 witness");
  end
endmodule
