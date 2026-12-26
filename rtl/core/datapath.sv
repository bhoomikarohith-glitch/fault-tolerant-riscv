// 5-stage pipelined datapath: F | D | E | M | W
// Step 1: pipeline registers + flush on taken branch/jump.
// No stalls or EX forwarding yet.

module datapath (
  input  logic        clk,
  input  logic        reset,
  // ---- control signals, decoded from instrD (D stage)
  input  logic        regwrite,
  input  logic        memwrite,     // NEW: must travel down the pipe
  input  logic [2:0]  immsrc,
  input  logic        alusrc,
  input  logic [2:0]  resultsrc,
  input  logic        branch,
  input  logic        jump,
  input  logic        jalr,
  input  logic [3:0]  alucontrol,
  // ---- instruction memory port (F stage)
  output logic [31:0] pc,
  input  logic [31:0] instr,
  output logic [31:0] instrD,       // NEW: connect this to the controller
  // ---- data memory port (M stage)
  output logic        memwriteM,    // NEW: connect to data memory
  output logic [2:0]  funct3M,      // NEW: load/store size for data memory
  output logic [31:0] aluresult,
  output logic [31:0] writedata,
  input  logic [31:0] readdata
);

  localparam logic [31:0] NOP = 32'h0000_0013;   // addi x0, x0, 0

  // F
  logic [31:0] pcnext, pcplus4F;
  // D
  logic [31:0] pcD, rf_rd1, rf_rd2, rd1D, rd2D, immextD;
  // E
  logic        regwriteE, memwriteE, alusrcE, branchE, jumpE, jalrE;
  logic [2:0]  resultsrcE, funct3E;
  logic [3:0]  alucontrolE;
  logic [4:0]  rdE;
  logic [31:0] pcE, rd1E, rd2E, immextE, srcbE, aluresultE;
  logic [31:0] pcplus4E, pctargetE, pcnextE;
  logic        branchtakenE, redirectE;
  // M
  logic        regwriteM;
  logic [2:0]  resultsrcM;
  logic [4:0]  rdM;
  logic [31:0] pcplus4M, pctargetM, immextM;
  // W
  logic        regwriteW;
  logic [2:0]  resultsrcW;
  logic [4:0]  rdW;
  logic [31:0] aluresultW, readdataW, pcplus4W, pctargetW, immextW, resultW;

  // ================================================================== FETCH
  assign pcplus4F = pc + 32'd4;
  assign pcnext   = redirectE ? pcnextE : pcplus4F;

  pc_reg u_pc_reg (
    .clk    (clk),
    .reset  (reset),
    .en     (1'b1),          // step 2: becomes ~stallF
    .pcnext (pcnext),
    .pc     (pc)
  );

  // ----------------------------------------------------------------- IF/ID
  always_ff @(posedge clk) begin
    if (reset || redirectE) begin     // flush wrong-path instruction
      instrD <= NOP;
      pcD    <= 32'd0;
    end else begin                    // step 2: hold when stallD
      instrD <= instr;
      pcD    <= pc;
    end
  end

  // ================================================================= DECODE
  register_file u_register_file (
    .clk        (clk),
    .rst        (reset),
    .reg_write  (regwriteW),
    .rs1        (instrD[19:15]),
    .rs2        (instrD[24:20]),
    .rd         (rdW),
    .write_data (resultW),
    .rd1        (rf_rd1),
    .rd2        (rf_rd2)
  );

  // W -> D bypass: read the value being written in this same cycle.
  assign rd1D = (regwriteW && rdW != 5'd0 && rdW == instrD[19:15]) ? resultW : rf_rd1;
  assign rd2D = (regwriteW && rdW != 5'd0 && rdW == instrD[24:20]) ? resultW : rf_rd2;

  extend u_extend (
    .instr  (instrD),
    .immsrc (immsrc),
    .immext (immextD)
  );

  // ----------------------------------------------------------------- ID/EX
  always_ff @(posedge clk) begin
    if (reset || redirectE) begin     // bubble (step 2: also on load-use)
      {regwriteE, memwriteE, alusrcE, branchE, jumpE, jalrE} <= '0;
      resultsrcE  <= '0;
      alucontrolE <= '0;
      funct3E     <= '0;
      rdE         <= '0;
      pcE         <= '0;
      rd1E        <= '0;
      rd2E        <= '0;
      immextE     <= '0;
    end else begin
      regwriteE   <= regwrite;
      memwriteE   <= memwrite;
      alusrcE     <= alusrc;
      branchE     <= branch;
      jumpE       <= jump;
      jalrE       <= jalr;
      resultsrcE  <= resultsrc;
      alucontrolE <= alucontrol;
      funct3E     <= instrD[14:12];
      rdE         <= instrD[11:7];
      pcE         <= pcD;
      rd1E        <= rd1D;
      rd2E        <= rd2D;
      immextE     <= immextD;
    end
  end

  // ================================================================ EXECUTE
  mux2 #(.WIDTH(32)) u_srcb_mux (
    .d0  (rd2E),
    .d1  (immextE),
    .sel (alusrcE),
    .y   (srcbE)
  );

  alu u_alu (
    .a          (rd1E),
    .b          (srcbE),
    .alucontrol (alucontrolE),
    .result     (aluresultE)
  );

  branch_comp u_branch_comp (
    .rd1         (rd1E),
    .rd2         (rd2E),
    .funct3      (funct3E),
    .branchtaken (branchtakenE)
  );

  // next_pc now works on the instruction in E.
  next_pc u_next_pc (
    .pc          (pcE),
    .immext      (immextE),
    .aluresult   (aluresultE),
    .branch      (branchE),
    .jump        (jumpE),
    .jalr        (jalrE),
    .branchtaken (branchtakenE),
    .pcnext      (pcnextE),
    .pcplus4     (pcplus4E),
    .pctarget    (pctargetE)
  );

  assign redirectE = jumpE | jalrE | (branchE & branchtakenE);

  // ----------------------------------------------------------------- EX/MEM
  always_ff @(posedge clk) begin
    if (reset) begin
      regwriteM  <= 1'b0;
      memwriteM  <= 1'b0;
      resultsrcM <= '0;
      funct3M    <= '0;
      rdM        <= '0;
      aluresult  <= '0;
      writedata  <= '0;
      pcplus4M   <= '0;
      pctargetM  <= '0;
      immextM    <= '0;
    end else begin
      regwriteM  <= regwriteE;
      memwriteM  <= memwriteE;
      resultsrcM <= resultsrcE;
      funct3M    <= funct3E;
      rdM        <= rdE;
      aluresult  <= aluresultE;
      writedata  <= rd2E;
      pcplus4M   <= pcplus4E;
      pctargetM  <= pctargetE;
      immextM    <= immextE;
    end
  end

  // ----------------------------------------------------------------- MEM/WB
  always_ff @(posedge clk) begin
    if (reset) begin
      regwriteW  <= 1'b0;
      resultsrcW <= '0;
      rdW        <= '0;
      aluresultW <= '0;
      readdataW  <= '0;
      pcplus4W   <= '0;
      pctargetW  <= '0;
      immextW    <= '0;
    end else begin
      regwriteW  <= regwriteM;
      resultsrcW <= resultsrcM;
      rdW        <= rdM;
      aluresultW <= aluresult;
      readdataW  <= readdata;
      pcplus4W   <= pcplus4M;
      pctargetW  <= pctargetM;
      immextW    <= immextM;
    end
  end

  // ============================================================= WRITE-BACK
  result_mux u_result_mux (
    .resultsrc (resultsrcW),
    .aluresult (aluresultW),
    .readdata  (readdataW),
    .pcplus4   (pcplus4W),
    .immext    (immextW),
    .pctarget  (pctargetW),
    .result    (resultW)
  );

endmodule
