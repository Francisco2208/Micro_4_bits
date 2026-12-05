`default_nettype none
module tt_um_mcu4bit (
input wire [7:0] ui_in, // INSTR[7:0]: Bus de instrucción desde ROM externa
output wire [7:0] uo_out, // {C_FLAG, Z_FLAG, PC[5:0]}
input wire [7:0] uio_in, // [7:4] PORT_IN dedicado, [3:0] GPIO_A entrada
output wire [7:0] uio_out, // [7:4] espejo de ACC, [3:0] GPIO_A salida
output wire [7:0] uio_oe, // [7:4] 0000 (entradas), [3:0] GPIO_DIR
input wire ena, // Siempre 1 cuando el diseño está seleccionado
input wire clk, // Reloj del sistema
input wire rst_n // Reset asíncrono/síncrono activo en bajo
);
// Decodificación de la instrucción de 8 bits
wire [3:0] opcode = ui_in[7:4];
wire [3:0] imm = ui_in[3:0];
wire [1:0] reg_id = ui_in[1:0];
// Registros arquitecturales del microcontrolador (Total: 36 Flip-Flops)
reg [5:0] pc;
reg [3:0] acc;
reg z_flag;
reg c_flag;
reg [3:0] gpio_out;
reg [3:0] gpio_dir;
reg [3:0] regs [0:3]; // Banco de 4 registros de 4 bits (R0, R1, R2, R3)
// Lectura del banco de registros
wire [3:0] reg_val = regs[reg_id];
// Señales combinacionales de la ALU
reg [4:0] alu_res;
reg update_acc;
reg update_z;
reg update_c;

always @(*) begin
alu_res = {1'b0, acc};
update_acc = 1'b0;
update_z = 1'b0;
update_c = 1'b0;
case (opcode)
4'h1: begin // LDI K
alu_res = {1'b0, imm};
update_acc = 1'b1;
update_z = 1'b1;
end
4'h2: begin // ADD R
alu_res = {1'b0, acc} + {1'b0, reg_val};
update_acc = 1'b1;
update_z = 1'b1;
update_c = 1'b1;
end
4'h3: begin // SUB R
alu_res = {1'b0, acc} - {1'b0, reg_val};
update_acc = 1'b1;
update_z = 1'b1;
update_c = 1'b1;
end
4'h4: begin // AND R
alu_res = {1'b0, acc & reg_val};
update_acc = 1'b1;
update_z = 1'b1;
end
4'h5: begin // XOR R
alu_res = {1'b0, acc ^ reg_val};
update_acc = 1'b1;
update_z = 1'b1;
end

4'h6: begin // ADDI K
alu_res = {1'b0, acc} + {1'b0, imm};
update_acc = 1'b1;
update_z = 1'b1;
update_c = 1'b1;
end
4'h7: begin // SHL / SHR
if (imm[0] == 1'b0)
alu_res = {acc[3], acc[2:0], 1'b0}; // SHL
else
alu_res = {acc[0], 1'b0, acc[3:1]}; // SHR
update_acc = 1'b1;
update_z = 1'b1;
update_c = 1'b1;
end
4'h9: begin // MOV A, R
alu_res = {1'b0, reg_val};
update_acc = 1'b1;
update_z = 1'b1;
end
4'hA: begin // IN
alu_res = {1'b0, imm[0] ? uio_in[7:4] : uio_in[3:0]};
update_acc = 1'b1;
update_z = 1'b1;
end
default: begin
alu_res = {1'b0, acc};
end
endcase
end
// Lógica de siguiente dirección de programa (PC)
reg [5:0] next_pc;
always @(*) begin
next_pc = pc + 6'd1;

case (opcode)
4'hC: next_pc = {pc[5:4], imm}; // JMP corto
4'hD: if (z_flag) next_pc = {pc[5:4], imm}; // JZ
4'hE: if (c_flag) next_pc = {pc[5:4], imm}; // JC
4'hF: next_pc = {imm[1:0], acc}; // JMP_FAR
default: next_pc = pc + 6'd1;
endcase
end
// Proceso secuencial principal (Ejecución en 1 ciclo de reloj por instrucción)
integer i;
always @(posedge clk or negedge rst_n) begin
if (!rst_n) begin
pc <= 6'd0;
acc <= 4'd0;
z_flag <= 1'b1;
c_flag <= 1'b0;
gpio_out <= 4'd0;
gpio_dir <= 4'd0; // Por seguridad, inicia como entradas
for (i = 0; i < 4; i = i + 1) begin
regs[i] <= 4'd0;
end
end else begin
pc <= next_pc;
if (update_acc) begin
acc <= alu_res[3:0];
end
if (update_z) begin
z_flag <= (alu_res[3:0] == 4'd0);
end
if (update_c) begin
c_flag <= alu_res[4];
end

// Escritura en Banco de Registros (MOV R, A)
if (opcode == 4'h8) begin
regs[reg_id] <= acc;
end
// Escritura en Puerto GPIO o configuración de dirección (OUT)
if (opcode == 4'hB) begin
if (imm[0] == 1'b0)
gpio_out <= acc;
else
gpio_dir <= acc;
end
end
end
// Asignación de pines físicos de salida y bidireccionales
assign uo_out = {c_flag, z_flag, pc};
assign uio_out = {4'b0000, gpio_out};
assign uio_oe = {4'b0000, gpio_dir}; // [7:4] siempre entradas, [3:0] según GPIO_DIR
// Evitar warnings de Verilator Linter
wire _unused = &{ena, 1'b0};
endmodule
