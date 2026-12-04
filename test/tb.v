`timescale 1ns / 1ps

module tb_tt_um_von_neumann_cpu4;

    // Entradas hacia el CPU
    reg  [7:0] ui_in;
    reg  [7:0] uio_in;
    reg        ena;
    reg        clk;
    reg        rst_n;

    // Salidas desde el CPU
    wire [7:0] uo_out;
    wire [7:0] uio_out;
    wire [7:0] uio_oe;

    // Decodificación de señales de bus (uo_out)
    wire       rw_n     = uo_out[7]; // 1 = Read, 0 = Write
    wire       ram_cs_n = uo_out[6]; // Activo en bajo (0x80..0xFF)
    wire       rom_cs_n = uo_out[5]; // Activo en bajo (0x00..0x7F)
    wire       ale      = uo_out[4]; // Latch Enable para 74HC373
    wire [3:0] addr_mux = uo_out[3:0];

    // Decodificación de GPIO y bus de datos (uio)
    wire [3:0] gpio_out = uio_out[7:4];
    wire [3:0] data_out = uio_out[3:0];
    wire [3:0] data_oe  = uio_oe[3:0];

    // Instancia del microprocesador
    tt_um_von_neumann_cpu4 uut (
        .ui_in   (ui_in),
        .uo_out  (uo_out),
        .uio_in  (uio_in),
        .uio_out (uio_out),
        .uio_oe  (uio_oe),
        .ena     (ena),
        .clk     (clk),
        .rst_n   (rst_n)
    );

    // =========================================================================
    // Emulación de Hardware Externo: Latch 74HC373 + EEPROM (128x4) + SRAM (128x4)
    // =========================================================================
    reg [3:0] latch_74hc373;
    reg [3:0] eeprom [0:127];
    reg [3:0] sram   [0:127];

    // Latch transparente 74HC373: mientras ALE=1 deja pasar addr_mux, en 0 retiene
    always @(*) begin
        if (ale) begin
            latch_74hc373 = addr_mux;
        end
    end

    // Dirección completa reconstruida de 8 bits
    wire [7:0] full_addr = {latch_74hc373, addr_mux};

    // Lectura asíncrona de EEPROM / SRAM hacia uio_in[3:0]
    reg [3:0] mem_data_rd;
    always @(*) begin
        if (!rom_cs_n && rw_n) begin
            mem_data_rd = eeprom[full_addr[6:0]];
        end else if (!ram_cs_n && rw_n) begin
            mem_data_rd = sram[full_addr[6:0]];
        end else begin
            mem_data_rd = 4'h0;
        end
        
        // GPIO_IN en 0000, DATA_IN conectado a la memoria cuando el CPU no escribe
        uio_in = {4'b0000, (data_oe == 4'b0000) ? mem_data_rd : data_out};
    end

    // Escritura en SRAM / EEPROM controlada por flanco de subida de /CS con R/W#=0
    // (Tal como indica el comentario de S6_WR_PULSE en tu RTL)
    always @(posedge ram_cs_n) begin
        if (!rw_n) begin
            sram[full_addr[6:0]] <= data_out;
        end
    end

    always @(posedge rom_cs_n) begin
        if (!rw_n) begin
            eeprom[full_addr[6:0]] <= data_out;
        end
    end

    // Generador de reloj: 10 ns de periodo (100 MHz)
    always #5 clk = ~clk;

    // =========================================================================
    // Carga del Programa (5 + 3 = 8) y Secuencia de Prueba
    // =========================================================================
    integer k;
    initial begin
        for (k = 0; k < 128; k = k + 1) begin
            eeprom[k] = 4'h0;
            sram[k]   = 4'h0;
        end

        // Programa en nibbles (EEPROM 0x00 .. 0x0F):
        // 1) Configurar GPIO como salidas (DDR = 0xF)
        eeprom[8'h00] = 4'hA; // OP_LDI
        eeprom[8'h01] = 4'hF; // #15 (4'b1111)
        eeprom[8'h02] = 4'h9; // OP_OUT_STX
        eeprom[8'h03] = 4'h1; // Sub-op OUT 1: gpio_ddr <= A (salidas habilitadas)

        // 2) Cargar 5 en el registro B
        eeprom[8'h04] = 4'hA; // OP_LDI
        eeprom[8'h05] = 4'h5; // #5  -> A = 5
        eeprom[8'h06] = 4'h6; // OP_MAB -> B = A (B = 5)

        // 3) Cargar 3 en el registro A y sumar (A = A + B = 3 + 5 = 8)
        eeprom[8'h07] = 4'hA; // OP_LDI
        eeprom[8'h08] = 4'h3; // #3  -> A = 3
        eeprom[8'h09] = 4'h0; // OP_ADD -> A = 3 + 5 = 8

        // 4) Sacar el resultado (8) por GPIO_OUT y guardarlo en SRAM[0x80]
        eeprom[8'h0A] = 4'h9; // OP_OUT_STX
        eeprom[8'h0B] = 4'h0; // Sub-op OUT 0: gpio_out <= 8

        eeprom[8'h0C] = 4'hC; // OP_STA (3 nibbles)
        eeprom[8'h0D] = 4'h8; // ADDR_HI = 0x8 (apunta a SRAM)
        eeprom[8'h0E] = 4'h0; // ADDR_LO = 0x0 (dirección 0x80)

        // 5) Bucle infinito al final (JMP 0x0F)
        eeprom[8'h0F] = 4'hD; // OP_JMP
        eeprom[8'h10] = 4'h0; // ADDR_HI = 0x0
        eeprom[8'h11] = 4'hF; // ADDR_LO = 0xF

        // Condiciones iniciales
        clk   = 1'b0;
        ena   = 1'b1;
        ui_in = 8'h00; // WAIT = 0, puertos de entrada en 0
        rst_n = 1'b0;  // Reset síncrono activo en bajo

        $display("Tiempo | PC   | Estado | A | B | GPIO_OUT | SRAM[0x80]");
        $display("-------------------------------------------------------");
        $monitor("%4t   | 0x%02h |   %d    | %d | %d |    %2d    |     %2d",
                 $time, uut.pc, uut.state, uut.reg_a, uut.reg_b, gpio_out, sram[0]);

        // Mantener reset durante 2 flancos de reloj (es síncrono)
        #20;
        rst_n = 1'b1;

        // Dejar correr suficientes ciclos (incluyendo los ciclos automáticos de ALE y STA)
        #600;

        $display("-------------------------------------------------------");
        $display("Resultado final Suma (5 + 3): A = %d | GPIO_OUT = %d | SRAM[0x80] = %d",
                 uut.reg_a, gpio_out, sram[0]);
        $finish;
    end

endmodule
