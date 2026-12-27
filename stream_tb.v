`timescale 1ns/1ps
// Direct socket, no onboard CPU. Device data are fixtures, not Mac ROM contents.
module bbu_tb;
  parameter integer LAG=10, PHASE=0, CFG=3, PAD=9, INPUT_NS=4, LATCH=5;
  parameter real HALF=5.0;
  parameter real HIGH_NS=HALF, LOW_NS=HALF, JITTER_NS=0.0;
  reg [7:0] testbyte; reg pi=0, crystal=0, wr=0, rd=0, drq=0;
  always #31.914 crystal=~crystal;
  // Alternate short/long cycles with bounded deterministic modulation.
  initial begin
    #(PHASE);
    forever begin
      #(LOW_NS-JITTER_NS) pi=1; #(HIGH_NS-JITTER_NS) pi=0;
      #(LOW_NS+JITTER_NS) pi=1; #(HIGH_NS+JITTER_NS) pi=0;
    end
  end
  wire c8, socket_clk;
  assign #(LAG+INPUT_NS) socket_clk=c8;
  tri1 reset_n,halt_n,berr;
  reg ext_reset=0;
  assign reset_n=ext_reset ? 1'b0 : 1'bz;
  wire busy,as_n,uds,lds,rw,ao,wo,ru,rl,ro,e,vma,ack,vpa;
  wire [10:0] pins;
  // Independent delays: a transition on one pin must not cancel an
  // unrelated pending event when the Pi period is shorter than PAD.
  wire [10:0] delayed;
  parameter real D0=PAD,D1=PAD,D2=PAD,D3=PAD,D4=PAD,D5=PAD,
                 D6=PAD,D7=PAD,D8=PAD,D9=PAD,D10=PAD;
  for (genvar pin=0;pin<11;pin=pin+1) begin : pin_delay
    localparam real delay_ns=pin==0?D0:pin==1?D1:pin==2?D2:pin==3?D3:
        pin==4?D4:pin==5?D5:pin==6?D6:pin==7?D7:pin==8?D8:pin==9?D9:D10;
    assign #(delay_ns) delayed[pin]=pins[pin];
  end
  assign {busy,as_n,uds,lds,rw,ao,wo,ru,rl,e,vma}=delayed;
  wire iow,sccen,cas1l,cas1h;
  wire a0,a8,a16,wu,wl,romen,casl,cash,en245,ramrw,via,scc,scsi,dack;
  reg [1:0] sel=3;
  reg [15:0] host=0,write_q,read_q,ram;
  reg [23:0] addr_q;
  wire [23:0] a;
  assign #(LATCH) a=ao ? 24'hffffff : addr_q;
  // The Pi drives setup and hold on both sides of its write strobe.
  reg drive=0;
  wire [15:0] gpio=drive ? host : 16'bz;
  assign gpio=ro ? 16'bz : read_q;
  pistorm cpu(.PI_CLK(pi),.PI_A(sel),.PI_D(gpio),.PI_RD(rd),.PI_WR(wr),
    .M68K_CLK(socket_clk),.CLK_SEL(1'b1),.M68K_C1(1'b0),.M68K_C3(1'b0),
    .M68K_RESET_n(reset_n),.M68K_HALT_n(halt_n),.M68K_E(pins[1]),
    .M68K_BR_n(1'b1),.M68K_BGACK_n(1'b1),.M68K_DTACK_n(ack),
    .M68K_BERR_n(berr),.M68K_VPA_n(vpa),.M68K_IPL_n(3'b111),
    .PI_TXN_IN_PROGRESS(pins[10]),.M68K_AS_n(pins[9]),.M68K_RW(pins[6]),
    .M68K_UDS_n(pins[8]),.M68K_LDS_n(pins[7]),.M68K_VMA_n(pins[0]),
    .LTCH_A_0(a0),.LTCH_A_8(a8),.LTCH_A_16(a16),.LTCH_D_RD_OE_n(ro),
    .LTCH_D_WR_U(wu),.LTCH_D_WR_L(wl),.LTCH_A_OE_n(pins[5]),.LTCH_D_WR_OE_n(pins[4]),
    .LTCH_D_RD_U(pins[3]),.LTCH_D_RD_L(pins[2]));
  BBU board(.C16M(crystal),.C8M(c8),.A23(a[23]),.A22(a[22]),.A21(a[21]),.A20(a[20]),
    .A19(a[19]),.A17(a[17]),.A9(a[9]),.AS_n(as_n),.RW(rw),.UDS_n(uds),.LDS_n(lds),
    .RESET_n(reset_n),.ROW2(CFG[1]),.MBRAM(CFG[0]),.SCSI_DRQ(drq),.IPL1_n(1'b1),
    .VIA_IRQ_n(1'b1),.EXT_DTK_n(1'b1),.VID_PG2_n(1'b1),.SNDRES(1'b1),.RDQ(ram),
    .DTACK_n(ack),.VPA_n(vpa),.BERR_n(berr),.ROMEN_n(romen),.CAS0L_n(casl),
    .CAS0H_n(cash),.EN245_n(en245),.RAMRW(ramrw),.VIA_CS1(via),.SCCRD_n(scc),
    .CAS1L_n(cas1l),.CAS1H_n(cas1h),.IOW_n(iow),.SCCEN_n(sccen),.SCSI_n(scsi),.DACK_n(dack));
  // One word per row. Select data using BBU CAS, not expected CPU address.
  reg [15:0] bank1;
  localparam [23:0] SECOND = CFG[0] ? 24'h200000 : 24'h080000;
  wire [15:0] d;
  assign #(LATCH) d=wo ? 16'bz : write_q;
  always @* begin
    if(a0) addr_q[7:0]=gpio[7:0];
    if(a8) addr_q[15:8]=gpio[15:8];
    if(a16) addr_q[23:16]=gpio[7:0];
    if(wu) write_q[15:8]=gpio[15:8];
    if(wl) write_q[7:0]=gpio[7:0];
    if(ru) read_q[15:8]=d[15:8];
    if(rl) read_q[7:0]=d[7:0];
  end
  always @(negedge cash) if(!ramrw && !en245) ram[15:8]<=d[15:8];
  always @(negedge casl) if(!ramrw && !en245) ram[7:0]<=d[7:0];
  always @(negedge cas1h) if(!ramrw && !en245) bank1[15:8]<=d[15:8];
  always @(negedge cas1l) if(!ramrw && !en245) bank1[7:0]<=d[7:0];
  wire hi1,lo1;
  assign #(55,0) hi1=!cas1h && !en245 && rw;
  assign #(55,0) lo1=!cas1l && !en245 && rw;
  assign d[15:8]=hi1 ? bank1[15:8] : 8'bz;
  assign d[7:0]=lo1 ? bank1[7:0] : 8'bz;
  wire ram_hi,ram_lo,via_data,scc_data,scsi_data,dma_data;
  assign #(55,0) ram_hi=!cash && !en245 && rw;
  assign #(55,0) ram_lo=!casl && !en245 && rw;
  // Synthetic per-line access and turn-off skew, not device specifications.
  parameter integer ROM_NS=120, SKEW=2, OFF_NS=0;
  reg [15:0] fixture=16'hcafe;
  wire [15:0] valid;
  for(genvar bitno=0;bitno<16;bitno=bitno+1) begin : rom_path
    localparam integer skew=(bitno==1 ? 15 : bitno==15 ? 1 : bitno)*SKEW;
    assign #(ROM_NS+skew,OFF_NS+bitno%4) valid[bitno]=!romen;
    assign d[bitno]=valid[bitno] ? fixture[bitno] : 1'bz;
  end
  realtime ready_at, closed_at, setup_min=1000, hold_min=1000;
  always @(posedge valid[1]) ready_at=$realtime;
  always @(negedge rl or negedge ru) if(a[23:16]===8'h40 && rw && busy) begin
    if({as_n,uds,lds,ack,romen}!==5'b0 || valid!==16'hffff || d!==fixture)
      $fatal(1,"capture outside ROM data window %h",d);
    if($realtime-ready_at<setup_min)setup_min=$realtime-ready_at;
    closed_at=$realtime;
  end
  always @(posedge as_n or posedge uds or posedge lds or posedge romen)
    if(a[23:16]===8'h40 && rw && busy && $time>100 && !ao) begin
      if(rl || ru || $realtime-closed_at<15)$fatal(1,"ROM hold");
      if($realtime-closed_at<hold_min)hold_min=$realtime-closed_at;
    end
  reg [7:0] via_q=8'hac, scc_q=8'h5c, scsi_q=8'h81;
  always @(negedge e) if (via && !vma && !rw && !uds) via_q<=d[15:8];
  always @(negedge iow) begin
    if (!sccen && !rw && !lds) scc_q<=d[7:0];
  end
  // The BBU starts SCSI IOW before write data is valid; sample at release.
  always @(posedge iow) if (!scsi && !rw && !uds) scsi_q<=d[15:8];
  assign #(220,0) via_data=via && !vma && e && rw;
  assign #(80,0) scc_data=!scc;
  assign #(80,0) scsi_data=!scsi && rw;
  assign #(75,0) dma_data=!dack && rw;
  assign d[15:8]=ram_hi ? ram[15:8] : 8'bz;
  assign d[7:0]=ram_lo ? ram[7:0] : 8'bz;

  assign d=via_data ? {via_q,8'bz} : 16'bz;
  assign d=scc_data ? {scc_q,8'bz} : 16'bz;
  assign d=scsi_data ? {scsi_q,8'bz} : 16'bz;
  assign d=dma_data ? {testbyte,8'h00} : 16'bz;
  task put(input [1:0] portno,input [15:0] v);
    begin sel=portno; host=v; drive=1; #20 wr=1; #50 wr=0; #20 drive=0; end
  endtask
  task expect_port(input [1:0] portno,input [15:0] value,input [15:0] mask);
    begin sel=portno; #20 rd=1; #60;
      if(portno==3 && !value) value=16'h17a0;
      if((gpio & mask)!==(value & mask)) $fatal(1,"addr=%h port=%d got=%h expected=%h",addr_q,portno,gpio,value);
      rd=0; #20;
    end
  endtask
  realtime enabled, last_rise, ended, margin=1000;
  always @(posedge c8) last_rise=$realtime;
  always @(posedge as_n) ended=$realtime;
  always @(posedge ao or posedge wo) if ($time>100 && ($realtime-ended<30 || as_n!==1)) $fatal(1,"early latch release");
  initial if ($test$plusargs("trace"))
    $monitor("%t %h AS=%b rw=%b CAS=%b%b en=%b ack=%b RAM=%h D=%h latch=%b q=%h",$time,a,as_n,rw,cash,casl,en245,ack,ram,d,ru,read_q);
  always @(a) enabled=$realtime;
  always @(negedge as_n) if ($time>100) begin
    if (ao!==0 || $realtime-enabled<15) $fatal(1,"address not established before AS");
    if (63.828-($realtime-last_rise)<margin) margin=63.828-($realtime-last_rise);
    if (c8!==1) $fatal(1,"AS outside BBU high phase, margin=%0.3f ns",margin);
  end
  task access(input [23:0] addr,input reading,input byte_op,input [15:0] value);
    begin
      if(!reading) put(0,value);
      put(1,addr[15:0]); put(2,{6'b0,reading,byte_op,addr[23:16]});
      if(busy!==1) $fatal(1,"missing busy");
      wait(as_n===0); #1; if(a!==addr) $fatal(1,"address latch %h expected %h",a,addr);
      wait(busy===0); #1;
      if({as_n,ao,wo,uds,lds,vma}!==6'h3f) $fatal(1,"bus not free");
      if(reading) expect_port(0,value,byte_op ? (addr[0] ? 16'h00ff : 16'hff00) : 16'hffff);
    end
  endtask
  integer video_hits=0, sound_hits=0, i;
  reg [31:0] rng=32'hbeef0107;
  reg [15:0] expected[0:1];
  reg bank;
  task random_ram;
    begin
      expected[0]=16'h6677; expected[1]=16'h9abc;
      for(i=0;i<2048;i=i+1) begin
        rng=rng^(rng<<13); rng=rng^(rng>>17); rng=rng^(rng<<5);
        bank=CFG[1] && rng[16];
        #(rng[31:26]);
        case(rng[18:17])
          0: expected[bank]=rng[15:0];
          1: expected[bank][15:8]=rng[15:8];
          2: expected[bank][7:0]=rng[7:0];
          3: ; // read without an intervening write
        endcase
        if(rng[18:17]!=3)
          access((bank ? SECOND : 0)+(rng[18:17]==2),0,rng[18:17]!=0,rng[15:0]);
        access(bank ? SECOND : 0,1,0,expected[bank]);
      end
      expect_port(3,0,16'hffff);
      $display("PASS random cfg=%0d reads=%0d seed=beef0107",CFG,i);
    end
  endtask
  task random_io;
    reg [7:0] value;
    integer counts[0:2];
    begin
      counts[0]=0; counts[1]=0; counts[2]=0;
      for(i=0;i<512;i=i+1) begin
        rng=rng^(rng<<13); rng=rng^(rng>>17); rng=rng^(rng<<5);
        value=rng[15:8]; #(rng[7:0]);
        counts[rng%3]=counts[rng%3]+1;
        case(rng%3)
          0: begin access('hefe1fe,0,1,{value,8'h00}); access('hefe1fe,1,1,{value,8'h00}); end
          1: begin access('hbffff9,0,1,{8'h00,value}); access('h9ffff8,1,1,{value,8'h00}); end
          2: begin access('h580000,0,1,{value,8'h00}); access('h580000,1,1,{value,8'h00}); end
        endcase
      end
      expect_port(3,0,16'hffff);
      $display("PASS peripheral VIA=%0d SCC=%0d SCSI=%0d",counts[0],counts[1],counts[2]);
    end
  endtask
  task reset_dma;
    begin
      // Hold DRQ off and interrupt a real BBU wait. Reset restores the overlay.
      put(1,16'h0200); put(2,16'h0258); wait(as_n===0); #1317;
      if (busy!==1 || ack!==1) $fatal(1,"DMA not waiting before reset");
      ext_reset=1; #1200;
      if ({busy,as_n,ao,wo,vma}!==5'b01111) $fatal(1,"reset did not free bus");
      expect_port(3,11,16'hffff); expect_port(0,16'hffff,16'hffff);
      ext_reset=0; #1300; put(3,3);
      access(0,1,0,16'hcafe); access('h400000,1,0,16'hcafe);
      access(0,1,0,16'h6677); expect_port(3,0,16'hffff);
      $display("PASS reset DMA, overlay, RAM");
    end
  endtask
  always @(negedge crystal) if (!as_n && !a[23] && board.vbusy_d && !board.cpu_half && board.vcas_t) begin
    if (en245!==1) $fatal(1,"RAM transceiver active during fetch");
    if(board.snd_pos) sound_hits=sound_hits+1;
    else if(board.vid_win) video_hits=video_hits+1;
  end

  parameter integer NEW=1, COUNT=128;
  integer n09,shorts,cas09,observing;
  realtime t0;
  reg [15:0] pix,lo;
  always @(negedge cas1h) if(observing && !ramrw && !en245) begin
    if(a[23:16]!==8'h3f || a[15:0]!==lo || d!==pix || rw!==0 || lds!==0 || uds!==0)
      $fatal(1,"corrupt word %h expected %h at %h vs %h",d,pix,a,lo);
    cas09=cas09+1;
  end
  integer dn=0, wn=0, mode, nt, gap, extra, targetgap, chunk, offset, rx=0;
  reg auto_drq=0;
  always @(posedge dack) if(auto_drq)begin
      drq=0; #(targetgap);drq=1;
  end
  always @(negedge dack) if(auto_drq) begin
    if(drq!==1 || as_n!==0 || a!==(rw?24'h5ff260:24'h5ff201))$fatal(1,"DACK %h",a);
    if(rw && (uds!==0 || lds!==1)) $fatal(1,"bad lane");
    dn=dn+1;
  end
  wire ww=!dack && !iow && !rw && !lds && uds;
  always @(posedge ww) if(auto_drq) begin
    #10; if(!ww || d!=={testbyte,testbyte})$fatal(1,"write %h expected %h",d,testbyte);
    wn=wn+1;
  end
  task run_stream(input integer writing,input integer n,input integer host,input integer tg,input integer window);
    integer j,wi,finalbyte;
    begin
      nt=dn;wi=wn;targetgap=tg;
      wait(drq===1);t0=$realtime;
      for(j=0;j<n;j=j+1)begin
        testbyte=(j*17)^(j>>3);
        finalbyte=(j==n-1 || ((j+1)%window)==0);
        if(j%window==0)begin
          if(writing)put(0,{testbyte,testbyte});
          put(1,writing?16'hf201:16'hf260);
          put(2,writing?16'hb15f:16'hb35f);
        end else if(writing)put(0,{testbyte,testbyte});
        #25;
        if(busy!==1)$fatal(1,"busy not asserted j=%d pdin=%b out=%b",j,cpu.pd_in,cpu.pd_out);
        wait(busy===0);#1;
        #15;
        if(!cpu.stream_pin || cpu.PI_IPL_ZERO!==((j%window)%2==0))$fatal(1,"bad persistent ACK %d",j);
        if(dn!=nt+j+1 || dack!==1 || berr!==1 || {as_n,ao,wo,uds,lds,vma}!==6'h3f)
          $fatal(1,"bad cycle");
        #(host);
        if(!writing)expect_port(finalbyte?0:1,{testbyte,8'h00},16'hff00);
        if(finalbyte)begin
          if(busy!==0)$fatal(1,"overrun");
          put(3,2);expect_port(3,0,16'h1fff);
          if(cpu.pd_in || cpu.pd_out || cpu.stream_pin || cpu.PI_IPL_ZERO!==(cpu.ipl==0))$fatal(1,"exit");
        end
      end
      if(wn!=wi+writing*n)$fatal(1,"missed write");
      $display("RATE %0d %0d %0d %0d %0d %0d %.3f %.2f",PHASE,writing,n,host,tg,window,($realtime-t0)/n,n*1000000.0/($realtime-t0));
    end
  endtask
  initial begin
    #3000; put(3,1); put(3,2); #3000;
    access('h000000,1,0,'hcafe); access('h400000,1,0,'hcafe);
    put(3,16'h5502);expect_port(3,16'h17c0,16'h1fff);
    put(3,16'h6702);expect_port(3,16'h17e0,16'h1fff);put(3,2);
    drq=1;auto_drq=1;
    run_stream(0,7,150,700,3);
    run_stream(1,9,200,400,4);
    auto_drq=0;#900;
    // Valid address without the tag must never cause automatic strobes.
    access(24'h5ff260,1,1,{testbyte,8'h00});
    if(cpu.pd_in || cpu.pd_out)$fatal(1,"plain read armed");
    put(1,16'hf000);put(2,16'hb35f);wait(!busy);#200;
    if(cpu.pd_in || cpu.pd_out)$fatal(1,"bad low armed");
    put(1,16'hf260);put(2,16'hb35f);wait(!busy);#200;
    if(!cpu.pd_in)$fatal(1,"missing prime");
    expect_port(0,{testbyte,8'h00},16'hff00);#500;
    if(busy || !as_n)$fatal(1,"extra after final");
    put(3,2);
    drq=0;put(1,16'hf260);put(2,16'hb35f);
    wait(!as_n);#2500;
    if(!busy || !ack || !dack)$fatal(1,"early completion");
    drq=1;wait(!busy);#10;
    expect_port(1,{testbyte,8'h00},16'hff00);
    drq=0;wait(!as_n);#2000;
    if(!busy || !ack || !dack)$fatal(1,"early continuation");
    ext_reset=1;#1400;
    if(busy || cpu.pd_in || cpu.pd_out || !as_n || !ao || !wo || !dack)$fatal(1,"reset failed");
    ext_reset=0;#1500;put(3,3);put(3,2);#500;
    access(24'h400000,1,0,16'hcafe);
    drq=1; put(0,16'h5858);put(1,16'hf201);put(2,16'hb15f);wait(!busy);#25;
    if(!cpu.pd_out)$fatal(1,"missing write prime");
    drq=0;put(0,16'h1212);wait(!as_n);#1400;
    if(!busy || !ack || !dack)$fatal(1,"write early");
    force berr=0;wait(as_n);#100;release berr;
    wait(!busy);#250;
    if(cpu.pd_out || !cpu.write_error || !cpu.error_pending)$fatal(1,"lost error");
    put(0,16'h3434);#1200;
    if(busy || !as_n || !wo || !dack)$fatal(1,"replay");
    put(3,3);put(3,2);#500;
    access(24'h400000,1,0,16'hcafe);
    $display("PASS tails, untagged, address, no overread, delayed DRQ, reset, BERR, no write replay, recovery");
    $finish;
  end
  initial begin #1000000;$fatal(1,"timeout");end
endmodule
