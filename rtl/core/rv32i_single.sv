module rv32i_single (
  input  logic        clk,
  input  logic        reset,
  // ---- instruction memory port
  output logic [31:0] pc,          // address to fetch
  input  logic [31:0] instr,       // instruction fetched
  // ---- data memory port
  output logic        memwrite,    // 1 = store this cycle (MEM stage)
  output logic [2:0]  memfunct3,   // size/sign of the load or store (MEM stage)
  output logic [31:0] aluresult,   // memory address
  output logic [31:0] writedata,   // store data
  input  logic [31:0] readdata     // load data
);

  // Instruction currently in DECODE; the controller decodes this one.
  logic [31:0] instrD;

  // Wires carrying control signals from the controller to the datapath.
  logic       regwrite, alusrc, branch, jump, jalr;
  logic       memwriteD;           // memwrite before it is pipelined
  logic [2:0] immsrc, resultsrc;
  logic [3:0] alucontrol;

  controller u_controller (
    .op         (instrD[6:0]),     // opcode
    .funct3     (instrD[14:12]),
    .funct7b5   (instrD[30]),      // distinguishes add/sub and srl/sra
    .funct7b0   (instrD[25]),
    .regwrite   (regwrite),
    .immsrc     (immsrc),
    .alusrc     (alusrc),
    .memwrite   (memwriteD),       // into the datapath pipeline
    .resultsrc  (resultsrc),
    .branch     (branch),
    .jump       (jump),
    .jalr       (jalr),
    .alucontrol (alucontrol)
  );

  datapath u_datapath (
    .clk        (clk),
    .reset      (reset),
    .regwrite   (regwrite),
    .memwrite   (memwriteD),
    .immsrc     (immsrc),
    .alusrc     (alusrc),
    .resultsrc  (resultsrc),
    .branch     (branch),
    .jump       (jump),
    .jalr       (jalr),
    .alucontrol (alucontrol),
    .pc         (pc),
    .instr      (instr),
    .instrD     (instrD),
    .memwriteM  (memwrite),        // out to data memory
    .funct3M    (memfunct3),       // out to data memory
    .aluresult  (aluresult),
    .writedata  (writedata),
    .readdata   (readdata)
  );

endmodule
