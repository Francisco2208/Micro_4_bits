`default_nettype none
module tt_um_von_neumann_cpu4(
input wire [7:0] ui_in, // ROM_DATA[7:0]: Instruccion desde ROM externa
output wire [7:0] uo_out, // {RAM_WE_N, RAM_OE_N, MEM_ADDR[5:0]}
input wire [7:0] uio_in, // {GPIO_IN[3:0], RAM_DATA_IN[3:0]}
output wire [7:0] uio_out, // {GPIO_OUT[3:0], RAM_DATA_OUT[3:0]}
output wire [7:0] uio_oe, // {GPIO_DIR[3:0], RAM_DATA_OE[3:0]}
input wire ena, // Siempre 1 cuando el diseno esta activo
input wire clk, // Reloj del sistema
input wire rst_n // Reset activo en bajo
);
// Estados codificados en Gray para evitar glitches en RAM_WE_N
localparam [1:0] S_FETCH = 2'b00;
localparam [1:0] S_EXEC = 2'b01;
localparam [1:0] S_WR_PULSE = 2'b11;
localparam [1:0] S_WR_HOLD = 2'b10;
// Registros internos (Total: 36 Flip-Flops)
reg [1:0] state;
reg [5:0] pc;
reg [7:0] ir;
reg [3:0] acc;
reg [3:0] b_reg;
reg [1:0] mp; // Registro de pagina de memoria (4 paginas x 16 = 64)
reg z_flag;
reg c_flag;
reg [3:0] gpio_out;
reg [3:0] gpio_dir;
// Campos de la instruccion actual almacenada en IR
wire [3:0] opcode = ir[7:4];
wire [3:0] imm = ir[3:0];

// Decodificacion de accesos a RAM externa
wire is_ram_read = (opcode == 4'h6) || (opcode == 4'h8); // LDR o LDX
wire is_ram_write = (opcode == 4'h7) || (opcode == 4'h9); // STR o STX
wire use_idx_ptr = (opcode == 4'h8) || (opcode == 4'h9); // Modo indirecto [MP:B]
wire [5:0] ram_addr = {mp, (use_idx_ptr ? b_reg : imm)};
wire [5:0] mem_addr = (state == S_FETCH) ? pc : ram_addr;
// Control del bus externo hacia la SRAM
wire ram_oe_n = ~((state == S_EXEC) && is_ram_read);
wire ram_we_n = ~(state == S_WR_PULSE);
wire ram_drv = (state != S_FETCH) && is_ram_write;
// Sumador/Restador compartido de 4 bits + Carry/Borrow
wire sub_en = (opcode == 4'h3) && (imm[2:0] == 3'd1);
wire [3:0] add_op_b = (opcode == 4'h2) ? imm : b_reg;
wire [3:0] add_b_mod = sub_en ? ~add_op_b : add_op_b;
wire [4:0] add_res = {1'b0, acc} + {1'b0, add_b_mod} + {4'b0000, sub_en};
// Multiplexor de la ALU y camino de datos hacia ACC
reg [3:0] alu_out;
reg alu_c;
reg we_acc;
reg we_z;
reg we_c;
always @(*) begin
alu_out = acc;
alu_c = c_flag;
we_acc = 1'b0;
we_z = 1'b0;
we_c = 1'b0;
case (opcode)
4'h1: begin // LDI K

alu_out = imm;
we_acc = 1'b1;
we_z = 1'b1;
end
4'h2: begin // ADDI K
alu_out = add_res[3:0];
alu_c = add_res[4];
we_acc = 1'b1;
we_z = 1'b1;
we_c = 1'b1;
end
4'h3: begin // Operaciones ALU con registro B
we_acc = 1'b1;
we_z = 1'b1;
case (imm[2:0])
3'd0: begin // ADD B
alu_out = add_res[3:0];
alu_c = add_res[4];
we_c = 1'b1;
end
3'd1: begin // SUB B (C = 1 indica prestamo: ACC < B)
alu_out = add_res[3:0];
alu_c = ~add_res[4];
we_c = 1'b1;
end
3'd2: alu_out = acc & b_reg; // AND B
3'd3: alu_out = acc | b_reg; // OR B
3'd4: alu_out = acc ^ b_reg; // XOR B
3'd5: begin // SHL
alu_out = {acc[2:0], 1'b0};
alu_c = acc[3];
we_c = 1'b1;
end
3'd6: begin // SHR
alu_out = {1'b0, acc[3:1]};

alu_c = acc[0];
we_c = 1'b1;
end
3'd7: alu_out = ~acc; // NOT
endcase
end
4'h4: begin // Transferencias TBA / XAB
if (!imm[3] && (imm[1:0] == 2'd1 || imm[1:0] == 2'd2)) begin
alu_out = b_reg;
we_acc = 1'b1;
we_z = 1'b1;
end
end
4'h6, 4'h8: begin // LDR / LDX (lee dato desde bus RAM_DATA[3:0])
alu_out = uio_in[3:0];
we_acc = 1'b1;
we_z = 1'b1;
end
4'hA: begin // IN (lee pines GPIO[3:0])
alu_out = uio_in[7:4];
we_acc = 1'b1;
we_z = 1'b1;
end
default: begin
alu_out = acc;
end
endcase
end
// Maquina de estados secuencial y actualizacion de registros
always @(posedge clk or negedge rst_n) begin
if (!rst_n) begin
state <= S_FETCH;
pc <= 6'd0;
ir <= 8'd0;

acc <= 4'd0;
b_reg <= 4'd0;
mp <= 2'd0;
z_flag <= 1'b1;
c_flag <= 1'b0;
gpio_out <= 4'd0;
gpio_dir <= 4'd0;
end else begin
case (state)
S_FETCH: begin
ir <= ui_in; // Captura instruccion desde ROM externa
pc <= pc + 6'd1; // Avanza PC
state <= S_EXEC;
end
S_EXEC: begin
if (is_ram_write) begin
// En escritura a RAM externa, prepara direccion y dato antes de bajar WE_N
state <= S_WR_PULSE;
end else begin
state <= S_FETCH;
if (we_acc) acc <= alu_out;
if (we_z) z_flag <= (alu_out == 4'd0);
if (we_c) c_flag <= alu_c;
// Transferencias internas y registro de pagina MP
if (opcode == 4'h4) begin
if (imm[3]) begin
mp <= imm[1:0];
end else begin
if (imm[1:0] == 2'd0 || imm[1:0] == 2'd2) b_reg <= acc;
if (imm[1:0] == 2'd3) mp <= acc[1:0];
end
end

if (opcode == 4'h5) b_reg <= imm; // LDB K
if (opcode == 4'hB) gpio_out <= acc; // OUT
if (opcode == 4'hC) gpio_dir <= imm; // DIR K
// Saltos en ROM externa
if (opcode == 4'hD) pc <= {mp, imm}; // JMP
if ((opcode == 4'hE) && z_flag) pc <= {mp, imm}; // JZ
if ((opcode == 4'hF) && c_flag) pc <= {mp, imm}; // JC
end
end
S_WR_PULSE: begin
// Mantiene RAM_WE_N = 0 durante un ciclo completo
state <= S_WR_HOLD;
end
S_WR_HOLD: begin
// Sube RAM_WE_N = 1 manteniendo direccion y dato estables (hold time)
state <= S_FETCH;
end
endcase
end
end
// Conexion fisica a los 24 pines de Tiny Tapeout
assign uo_out = {ram_we_n, ram_oe_n, mem_addr};
assign uio_out = {gpio_out, acc};
assign uio_oe = {gpio_dir, {4{ram_drv}}};
wire _unused = &{ena, 1'b0};
endmodule
