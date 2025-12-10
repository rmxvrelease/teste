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
  input logic clk, we,
  // Source Register 1, 2, Debug Register, Write Register
  input logic [4:0] sr1, sr2, dr, wr,
  input logic [31:0] write_data,
  output logic [31:0] sr1_data, sr2_data, dr_data
);
  reg [31:0] regs [31:0];
  assign sr1_data = regs[sr1];
  assign sr2_data = regs[sr2];
  assign dr_data = regs[dr];
  always @(posedge clk) if (|wr & we) regs[wr] <= write_data;
endmodule


module instructions(
  input logic [31:0] add,
  output logic [31:0] instruction
);
  always_comb begin
    case (add[7:2])
        6'b000000: instruction <= 32'h100101b7;
        6'b000001: instruction <= 32'h100101b7;
        6'b000010: instruction <= 32'h00000013;
        6'b000011: instruction <= 32'h00000013;
        6'b000100: instruction <= 32'h00000013;
        6'b000101: instruction <= 32'h0001a303;
        6'b000110: instruction <= 32'h77700393;
        6'b000111: instruction <= 32'h00000013;
        6'b001000: instruction <= 32'h00000013;
        6'b001001: instruction <= 32'h00000013;
        6'b001010: instruction <= 32'h007372b3;
        6'b001011: instruction <= 32'h007362b3;
        6'b001100: instruction <= 32'h006382b3;
        6'b001101: instruction <= 32'h406382b3;
        6'b001110: instruction <= 32'h007322b3;
        6'b001111: instruction <= 32'h0063a2b3;
        6'b010000: instruction <= 32'h00000013;
        6'b010001: instruction <= 32'h00000013;
        6'b010010: instruction <= 32'h00000013;
        6'b010011: instruction <= 32'h00028663;
        6'b010100: instruction <= 32'heee00293;
        6'b010101: instruction <= 32'h00c0006f;
        6'b010110: instruction <= 32'h00c000ef;
        6'b010111: instruction <= 32'hccc00293;
        6'b011000: instruction <= 32'h0000006f;
        6'b011001: instruction <= 32'h07f00293;
        6'b011010: instruction <= 32'h00000013;
        6'b011011: instruction <= 32'h00000013;
        6'b011100: instruction <= 32'h00000013;
        6'b011101: instruction <= 32'h0051a223;
        6'b011110: instruction <= 32'h00000013;
        6'b011111: instruction <= 32'h00000013;
        6'b100000: instruction <= 32'h0001a283;
        6'b100001: instruction <= 32'h0041a283;
        6'b100010: instruction <= 32'h00008067;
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


module data_memory(
    input logic clk, write_enable,
    input logic [31:0] address, write_data,
    output logic [31:0] mem_out
);
    logic [31:0] stage1;
    reg [31:0] regs [31:0];
    initial regs[0] <= 32'hFFFFFF0F;
    always @(posedge clk) begin
        if (write_enable) regs[address[6:2]] <= write_data;
        mem_out = stage1;
        stage1 = regs[address[6:2]];
    end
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
  assign instruction = out_mem;

always @(posedge clk) begin
    pc = pc_manual ? custom_pc_address : pc + 4;
    cur_pc = pc;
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
  input logic clk, write_enable,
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
    .we(write_enable),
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
        if (~ignore_in) begin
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


module ex_mem_sep(
    input logic clk, ignore_in,
    input logic [31:0] instruction_in, pc_in, ula_res_in, sr2_in,
    output logic [31:0] instruction_out, pc_out, ula_res_out, sr2_out,
    output logic ignore_out
);
    always @(posedge clk) begin
        if (~ignore_in) begin
            instruction_out <= instruction_in;
            pc_out <= pc_in;
            ula_res_out <= ula_res_in;
            sr2_out <= sr2_in;
        end else begin
            instruction_out <= 0;
            pc_out <= 0;
            ula_res_out <= 0;
            sr2_out <= 0;
        end
        ignore_out <= ignore_in;
    end
endmodule


module mem_stage(
    input logic clk_fast,
    input logic [31:0] instruction, pc, sr2, ula_res,
    output logic [31:0] mem_out,
    output logic write_enable
);
    data_memory dmmem(
        .clk(clk_fast), .write_enable(write_enable),
        .address(ula_res), .write_data(sr2),
        .mem_out(mem_out)
    );
    assign write_enable = instruction[6:0] == SW_OPCODE;
endmodule


module mem_wr_sep(
    input logic clk, ignore_in,
    input logic [31:0] instruction_in, pc_in, ula_res_in, mem_res_in,
    output logic [31:0] instruction_out, pc_out, ula_res_out, mem_res_out,
    output logic ignore_out
);
    always @(posedge clk) begin
        if (~ignore_in) begin
            instruction_out <= instruction_in;
            pc_out <= pc_in;
            ula_res_out <= ula_res_in;
            mem_res_out <= mem_res_in;
        end else begin
            instruction_out <= 0;
            pc_out <= 0;
            ula_res_out <= 0;
            mem_res_out <= 0;
        end
        ignore_out <= ignore_in;
    end
endmodule

module wr_stage(
    input logic [31:0] instruction, pc, ula_res, mem_res,
    output logic [31:0] reg_write_data,
    output logic [4:0] reg_write_dest,
    output logic write_reg
);
    assign reg_write_dest = instruction[11:7];
    assign reg_write_data = (instruction[6:0] == LW_OPCODE) ? mem_res : ula_res;
    always @(*) begin
        case (instruction[6:0])
            LW_OPCODE, R_TYPE_OPCODE,
            LUI_OPCODE, ADDI_OPCODE,
            JALR_OPCODE, JAL_OPCODE: write_reg <= 1;
            default: write_reg <= 0;
        endcase
    end
endmodule


module main(
  input logic fast_clk,
  input logic [4:0] debug_register,
  output logic clk,
  output logic pc_manual, shall_branch, shall_jump,
  output logic [31:0] immediate, jump_addr,
  output logic [31:0] sr1_data, sr2_data, dr_data,
  output logic [31:0] if_pc, if_inst, id_inst, id_pc,
  output logic [31:0] ex_inst, ex_pc, ex_sr1, ex_sr2, ex_imd, ex_ula_res,
  output logic [31:0] mem_inst, mem_pc, mem_sr2, mem_ula_res,
  output logic [31:0] wr_inst, wr_pc, wr_ula_res, wr_mem_res,
  output logic mem_write_enable,
  output logic if_ignored, id_ignored, ex_ignored, mem_ignored,
  output logic [4:0] write_register,
  output logic [31:0] reg_write_data, mem_out,
  output logic reg_write_enable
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
        .clk(clk), .write_enable(reg_write_enable),
        .instruction(id_inst), .pc(id_pc),
        .reg_write_data(reg_write_data),
        .debug_register(debug_register), .write_register(write_register),
        .sr1_data(sr1_data), .sr2_data(sr2_data), .dr_data(dr_data),
        .immediate(immediate), .jump_addr(jump_addr),
        .shall_branch(shall_branch), .shall_jump(shall_jump)
    );

    id_ex_sep sep2_3(
        .clk(clk),
        .instruction_in(id_inst), .pc_in(id_pc), .ignore_in(if_ignored),
        .sr1_data_in(sr1_data), .sr2_data_in(sr2_data),
        .immediate_in(immediate),
        .instruction_out(ex_inst), .pc_out(ex_pc),
        .sr1_data_out(ex_sr1), .sr2_data_out(ex_sr2),
        .immediate_out(ex_imd), .ignore_out(id_ignored)
    );

    ex_stage ex(
        .sr1(ex_sr1), .sr2(ex_sr2), .instruction(ex_inst), .pc(ex_pc), .immediate(ex_imd),
        .ula_result(ex_ula_res)
    );

    ex_mem_sep sep3_4(
        .clk(clk),
        .instruction_in(ex_inst), .pc_in(ex_pc), .ula_res_in(ex_ula_res), .sr2_in(ex_sr2), .ignore_in(id_ignored),
        .instruction_out(mem_inst), .pc_out(mem_pc), .ula_res_out(mem_ula_res), .sr2_out(mem_sr2), .ignore_out(ex_ignored)
    );

    mem_stage mem(
        .clk_fast(fast_clk),
        .instruction(mem_inst), .pc(mem_pc), .sr2(mem_sr2), .ula_res(mem_ula_res),
        .mem_out(mem_out), .write_enable(mem_write_enable)
    );

    mem_wr_sep sep4_5(
        .clk(clk), .ignore_in(ex_ignored),
        .instruction_in(mem_inst), .pc_in(mem_pc), .ula_res_in(mem_ula_res), .mem_res_in(mem_out),
        .instruction_out(wr_inst), .pc_out(wr_pc), .ula_res_out(wr_ula_res), .mem_res_out(wr_mem_res),
        .ignore_out(mem_ignored)
    );

    wr_stage wr(
        .instruction(wr_inst), .pc(wr_pc), .ula_res(wr_ula_res), .mem_res(wr_mem_res),
        .reg_write_data(reg_write_data),
        .reg_write_dest(write_register),
        .write_reg(reg_write_enable)
    );
endmodule
