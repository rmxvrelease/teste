parameter BEQ_OPCODE = 7'b1100011;
parameter JAL_OPCODE = 7'b1101111;
parameter JALR_OPCODE = 7'b1100111;
parameter SW_OPCODE = 7'b0100011;
parameter LW_OPCODE = 7'b0000011;
parameter LUI_OPCODE = 7'b0110111;
parameter ADDI_OPCODE = 7'b0010011;
parameter R_TYPE_OPCODE = 7'b0110011;


module reg32(
  input logic clk,
  input logic [31:0] in,
  output logic [31:0] out
);
  reg [31:0] val;
  assign out = val;
  always @(posedge clk) val <= in;
endmodule


module register_file(
  input logic clk,
  // Source Register 1, 2, Debug Register, Write Register
  input logic [4:0] sr1, sr2, dr, wr,
  input logic [31:0] write_data,
  output logic [31:0] sr1_data, sr2_data, dr_data
);
  reg [31:0] regs [31:0];
  assign sr1_data = regs[sr1];
  assign sr2_data = regs[sr2];
  assign dr_data = regs[dr];
  always @(posedge clk) if (|wr) regs[wr] <= write_data;
endmodule


module instructions(
  input logic [31:0] add,
  output logic [31:0] instruction
);
  always_comb begin
    case (add[31:2])
      31'b000: instruction <= 31'h00328293;
      31'b001: instruction <= 31'h00428293;
      31'b010: instruction <= 31'h00628463;
      31'b011: instruction <= 31'h00528463;
      31'b100: instruction <= 31'h000002ef;
      31'b101: instruction <= 31'h000002ef;
      default: instruction <= 31'b0;
    endcase
  end
endmodule


module instruction_memory(
  input logic clk,
  input logic [31:0] address,
  output logic [31:0] instruction
);
  wire [31:0] m_out;
  reg [31:0] stage1, stage2;
  instructions imod(
    .add(address),
    .instruction(m_out)
  );

  always @(posedge clk) begin
    stage2 = stage1;
    stage1 = m_out;
  end

  assign instruction = stage2;
endmodule


module immediate_generator(
  input logic [31:0] instruction,
  output logic [31:0] immediate
);

  always @ (*)
    case (instruction[6:0])
        LW_OPCODE,
        ADDI_OPCODE,
        JALR_OPCODE:
            immediate <= {{20{instruction[31]}}, instruction[31:20]};
        SW_OPCODE:
            immediate <= {{20{instruction[31]}}, instruction[31:25], instruction[11:7]};
        BEQ_OPCODE:
            immediate <= {{20{instruction[31]}}, instruction[7], instruction[30:25], instruction[11:8], 1'b0};
        JAL_OPCODE:
            immediate <= {{12{instruction[31]}}, instruction[19:12], instruction[20], instruction[30:21], 1'b0};
        default:
            immediate <= 32'b0;
    endcase
endmodule


module if_stage(
  input logic clk,
  input logic fast_clk,
  input logic pc_manual,
  input logic [31:0] custom_pc_address,
  output logic [31:0] cur_pc,
  output logic [31:0] instruction
);
  reg [31:0] pc, in_mem, out_mem;
  instruction_memory im(.clk(fast_clk), .address(in_mem), .instruction(out_mem));
  always @(posedge clk) begin
    instruction <= out_mem;
    cur_pc = pc;
    pc = pc_manual ? custom_pc_address : pc + 4;
    in_mem = pc;
  end
endmodule


module if_id_sep(
  input wire [31:0] inst_in, inst_pc_in,
  output reg [31:0] inst_out, inst_pc_out,
  input wire ignore_in, clk,
  output reg ignore_out
);
  always @(posedge clk) begin
    if (~ignore_in) begin
      inst_out <= inst_in;
      inst_pc_out <= inst_pc_in;
      ignore_out <= 0;
    end else begin
      inst_out <= 31'b0;
      inst_pc_out <= 31'b0;
      ignore_out <= 1;
    end
  end
endmodule


module id_stage(
  input logic clk,
  input logic [31:0] instruction, pc,
  input logic [31:0] reg_write_data,
  input logic [4:0] debug_register, write_register,
  output logic [31:0] sr1_data, sr2_data, dr_data,
  output logic [31:0] immediate, jump_addr,
  output logic shall_branch, shall_jump
);
  register_file registers(
    .clk(~clk),
    .sr1(instruction[19:15]),
    .sr2(instruction[24:20]),
    .dr(debug_register),
    .wr(write_register),
    .write_data(reg_write_data),
    .sr1_data(sr1_data), .sr2_data(sr2_data), .dr_data(dr_data)
  );
  immediate_generator imd_gen(
    .instruction(instruction),
    .immediate(immediate)
  );
  assign shall_branch = ((sr1_data == sr2_data) & (instruction[6:0] == BEQ_OPCODE));
  assign shall_jump = (instruction[6:0] == JAL_OPCODE);
  assign jump_addr = pc + immediate;
endmodule


module id_ex_sep(
  input logic clk, ignore_in,

  input logic [31:0] instruction_in, pc_in,
  input logic [31:0] sr1_data_in, sr2_data_in,
  input logic [31:0] immediate_in,

  output logic [31:0] instruction_out, pc_out,
  output logic [31:0] sr1_data_out, sr2_data_out,
  output logic [31:0] immediate_out,
  output logic ignore_out
);
    always @(posedge clk) begin
        if (ignore_in) begin
            instruction_out <= instruction_in;
            pc_out <= pc_in;
            sr1_data_out <= sr1_data_in;
            sr2_data_out <= sr2_data_in;
            immediate_out <= immediate_in;
        end else begin
            instruction_out <= 0;
            pc_out <= 0;
            sr1_data_out <= 0;
            sr2_data_out <= 0;
            immediate_out <= 0;
        end
        ignore_out <= ignore_in;
    end
endmodule


module ex_stage(
    input logic [31:0] sr1, sr2, instruction, pc, immediate,
    output logic [31:0] ula_result
);
    wire [6:0] opcode;
    wire [2:0] funct3;
    assign opcode = instruction[6:0];
    assign funct3 = instruction[14:12];
    always @(*) begin
        case (opcode)
            R_TYPE_OPCODE: begin
                case (funct3)
                    3'b000: ula_result <= instruction[30] ? (sr1 - sr2) : (sr1 + sr2);
                    3'b010: ula_result <= (sr1 - sr2) >> 31;
                    3'b110: ula_result <= sr1 | sr2;
                    3'b111: ula_result <= sr1 & sr2;
                    default: ula_result <= -1;
                endcase
            end
            JALR_OPCODE, ADDI_OPCODE,
            SW_OPCODE, LW_OPCODE,
            JAL_OPCODE, LUI_OPCODE: ula_result <= sr1 + immediate;
            default: ula_result <= -1;
        endcase
    end
endmodule



module main(
  input logic fast_clk,
  input logic [4:0] debug_register, write_register,
  input logic [31:0] reg_write_data,
  output logic clk,
  output logic pc_manual, shall_branch, shall_jump,
  output logic [31:0] immediate, jump_addr,
  output logic [31:0] sr1_data, sr2_data, dr_data,
  output logic [31:0] if_pc, if_inst, id_inst, id_pc,
  output logic [31:0] ex_inst, ex_pc, ex_sr1, ex_sr2, ex_imd, ex_ula_res,
  output logic if_ignored
);
    assign pc_manual = shall_branch || shall_jump;
    initial clk = 0;
    always @(negedge fast_clk) clk <= ~clk;

    if_stage ifs(
        .clk(clk),
        .fast_clk(fast_clk),
        .pc_manual(pc_manual),
        .custom_pc_address(jump_addr),
        .cur_pc(if_pc),
        .instruction(if_inst)
    );

    if_id_sep sep1_2(
        .inst_in(if_inst), .inst_pc_in(if_pc),
        .inst_out(id_inst), .inst_pc_out(id_pc),
        .ignore_in(shall_branch || shall_jump), .clk(clk),
        .ignore_out(if_ignored)
    );

    id_stage id(
        .clk(clk),
        .instruction(id_inst), .pc(id_pc),
        .reg_write_data(reg_write_data),
        .debug_register(debug_register), .write_register(write_register),
        .sr1_data(sr1_data), .sr2_data(sr2_data), .dr_data(dr_data),
        .immediate(immediate), .jump_addr(jump_addr),
        .shall_branch(shall_branch), .shall_jump(shall_jump)
    );

    id_ex_sep sep2_3(
        .clk(clk),
        .instruction_in(id_inst), .pc_in(id_pc),
        .sr1_data_in(sr1_data), .sr2_data_in(sr2_data),
        .immediate_in(immediate),
        .instruction_out(ex_inst), .pc_out(ex_pc),
        .sr1_data_out(ex_sr1), .sr2_data_out(ex_sr2),
        .immediate_out(ex_imd)
    );

    ex_stage ex(
        .sr1(ex_sr1), .sr2(ex_sr2), .instruction(ex_inst), .pc(ex_pc), .immediate(ex_imd),
        .ula_result(ex_ula_res)
    );
endmodule
