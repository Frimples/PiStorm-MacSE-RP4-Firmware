`timescale 1ns/1ps
module socket_tb;
  parameter real HALF=2.5;
  parameter integer PHASE=0;
  reg pi=0, clk=0, wr=0, ack=1, vpa=1;
  reg [1:0] sel=3;
  reg [15:0] data=0;
  reg rd=0, berr=1;
  wire read_oe;
  wire [15:0] bus=wr ? data : 16'bz;
  assign bus=read_oe ? 16'bz : 16'h1234;
  tri1 reset_n, halt_n;
  reg external_reset=0;
  assign reset_n=external_reset ? 1'b0 : 1'bz;
  wire e, busy, as_n, uds, lds, rw, ao, wo, ru, rl, vma;
  always #(HALF) pi=~pi;
  initial begin #(PHASE); forever #63.828 clk=~clk; end
  pistorm dut(.PI_CLK(pi),.PI_A(sel),.PI_D(bus),.PI_RD(rd),.PI_WR(wr),.LTCH_D_RD_OE_n(read_oe),
    .M68K_CLK(clk),.CLK_SEL(PHASE[0]),.M68K_C1(1'b0),.M68K_C3(1'b0),
    .M68K_RESET_n(reset_n),.M68K_HALT_n(halt_n),.M68K_E(e),
    .M68K_BR_n(1'b1),.M68K_BGACK_n(1'b1),.M68K_DTACK_n(ack),
    .M68K_BERR_n(berr),.M68K_VPA_n(vpa),.M68K_IPL_n(3'b111),
    .PI_TXN_IN_PROGRESS(busy),.M68K_AS_n(as_n),.M68K_RW(rw),
    .M68K_UDS_n(uds),.M68K_LDS_n(lds),.M68K_VMA_n(vma),
    .LTCH_A_OE_n(ao),.LTCH_D_WR_OE_n(wo),.LTCH_D_RD_U(ru),.LTCH_D_RD_L(rl));
  task put(input [1:0] s,input [15:0] d);
    begin sel=s; data=d; #15 wr=1; #45 wr=0; #15; end
  endtask
  realtime ended, start_e;
  task check_port(input [1:0] portno,input [15:0] want);
    begin
      sel=portno; #15 rd=1; #60;
      if(portno==3) want=want | 16'h17a0;
      if(bus!==want) $fatal(1,"port %d got %h expected %h",portno,bus,want);
      rd=0; #20;
    end
  endtask
  integer ticks=0, s5_end=0, captures=0, shift=0;
  always @(posedge pi) begin
    ticks=ticks+1;
    if(dut.state==5 && dut.c7m_rising) s5_end=ticks;
  end
  always @(negedge rl) if($time>100) begin
    if(ticks-s5_end!=shift || as_n!==0 || rw!==1 || (uds && lds))
      $fatal(1,"capture shift %0d expected %0d",ticks-s5_end,shift);
    captures=captures+1;
  end
  task fault(input reading,input via_access);
    begin
      put(1,0); put(2,{6'b0,reading,9'b0}); wait(as_n===0); #200;
      if(via_access) begin vpa=0; @(negedge vma); end
      berr=0;
      fork
        begin @(posedge as_n); ended=$realtime; end
        begin #2000; $fatal(1,"BERR did not end the cycle"); end
      join_any
      disable fork;
      berr=1; vpa=1; #30;
      if ({ao,wo,rw,busy}!=={1'b0,reading,reading,1'b1}) $fatal(1,"fault hold");
      wait(busy===0); #1;
      if ({ao,wo,uds,lds,vma}!==5'b11111) $fatal(1,"fault release");
      check_port(3,reading ? 16'h0003 : 16'h0007); check_port(0,16'hffff);
    end
  endtask
  task cycle(input [15:0] hi,input odd,input peripheral);
    begin
      if (!hi[9]) put(0,16'h55aa);
      put(1,{15'd0,odd});
      if (busy!==1) $fatal(1,"request not accepted");
      put(2,hi);
      wait(as_n===0); #110;
      if ({rw,uds,lds,ao,wo} !== {hi[9],hi[8]&odd,hi[8]&!odd,1'b0,hi[9]}) $fatal(1,"incorrect bus controls");
      if (peripheral) begin vpa=0; @(negedge vma); if(e!==0) $fatal(1,"VMA during E high"); @(posedge e); @(negedge e); end
      else ack=0;
      @(posedge as_n); ended=$realtime; ack=1; vpa=1;
      #30; if (ao!==0 || wo!==hi[9] || rw!==hi[9]) $fatal(1,"short hold");
      wait(busy===0); #1;
      if ({ao,wo,ru,rl,uds,lds,vma}!==7'b1100111) $fatal(1,"latches not free");
    end
  endtask
  always @(negedge busy) if ($time>100 && (as_n!==1 || $realtime-ended<30)) $fatal(1,"early completion");
  always @(negedge e) if (vma===0 && as_n!==0) $fatal(1,"VIA lost AS at E fall");
  task reset_before_strobe;
    begin
      put(0,16'h5566); put(1,0);
      fork
        put(2,0);
        begin
          @(negedge ao); #1 external_reset=1;
          #40 external_reset=0; wait(busy===0);
        end
      join
      #300; if (ao!==1 || as_n!==1) $fatal(1,"aborted write replayed");
      check_port(3,15); put(3,3);
    end
  endtask
  always @(negedge uds or negedge lds) if (external_reset && !rw) $fatal(1,"write during reset");
  always @(negedge ao) if (!busy) $fatal(1,"bus enabled without request");
  task reset_recovery;
    begin
      put(1,0); put(2,16'h258); wait(as_n===0); #213;
      external_reset=1;
      fork
        begin @(posedge as_n); ended=$realtime; wait(busy===0); end
        begin #1000; $fatal(1,"reset left a waiting transfer active"); end
      join_any
      disable fork;
      check_port(0,16'hffff); check_port(3,11);
      put(1,0); put(2,16'h200); #250;
      if ({busy,ao,wo,as_n,uds,lds,vma}!==7'b0111111) $fatal(1,"request during reset");
      external_reset=0; #300; check_port(3,11); put(3,3); cycle('h200,0,0); check_port(3,0);
      put(1,0); #13 external_reset=1; #200 external_reset=0; #200;
      put(2,16'h200); #300;
      if (busy!==0 || as_n!==1 || ao!==1) $fatal(1,"orphan upper address replayed");
      put(3,3); cycle('h200,0,0); check_port(3,0);
    end
  endtask
  initial begin
    #50; if ({reset_n,halt_n,as_n,uds,lds,ao,wo,ru,rl}!==9'b001111100) $fatal(1,"unsafe startup");
    check_port(3,0);
    if ({reset_n,halt_n,as_n,busy}!==4'b0010) $fatal(1,"signature disturbed startup");
    put(3,1); put(3,0); put(3,2);
    if ({reset_n,halt_n}!==2'b11) $fatal(1,"reset release");
    @(posedge e); start_e=$realtime; @(posedge e);
    if ($realtime-start_e<1260 || $realtime-start_e>1290) $fatal(1,"E period");
    cycle('h240,0,0); put(3,18); check_port(3,16); shift=3; cycle('h240,0,0);
    shift=0; cycle('h200,0,0); cycle('h040,0,0);
    if(captures!=3)$fatal(1,"capture count");
    put(3,2); cycle('h240,0,0);
    cycle('h200,0,0); cycle(0,0,0); cycle('h100,1,0); cycle('h300,0,0);
    cycle('h3ef,0,1); cycle('h1ef,0,1);
    check_port(3,0); fault(1,0); cycle('h200,0,0);
    check_port(0,16'h1234); check_port(3,1);
    put(3,3); check_port(3,0); fault(0,0);
    cycle('h200,0,0); check_port(3,5); put(3,3); check_port(3,0);
    fault(1,1);
    cycle('h200,0,0); check_port(0,16'h1234);
    reset_before_strobe(); reset_recovery();
    // An external pulse between host polls must remain visible. A reset
    // deliberately driven by the host must not generate the same alert.
    #17 external_reset=1; #103 external_reset=0; #100;
    check_port(3,8); cycle('h200,0,0); check_port(3,8);
    put(3,3); check_port(3,0); put(3,0); put(3,2); #100; check_port(3,0);
    $display("PASS half=%0.2f phase=%0d",HALF,PHASE); $finish;
  end
  initial #45000 $fatal(1,"timeout");
endmodule
