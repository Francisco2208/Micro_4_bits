<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

Compact Architecture (36 Flip-Flops): Integrates a 6-bit Program Counter (PC addressing 64 instructions), a 4-bit Accumulator (ACC), four 4-bit general-purpose registers (R0–R3), status flags (Z_FLAG and C_FLAG), and 4-bit GPIO output/direction registers.

Single-Cycle Execution: Fetches an 8-bit instruction ([7:4] opcode, [3:0] immediate/register ID) directly from an external ROM via ui_in[7:0] and executes it in a single clock cycle, outputting {C_FLAG, Z_FLAG, PC[5:0]} on uo_out[7:0].

16-Opcode ISA: Supports immediate loads (LDI), arithmetic/logic operations (ADD, SUB, AND, XOR, ADDI, SHL/SHR), register transfers (MOV), port I/O (IN, OUT), paged conditional/unconditional branches (JMP, JZ, JC), and full 6-bit far jumps (JMP_FAR).

Dedicated Input & Configurable GPIO: Provides a dedicated 4-bit input port on uio_in[7:4] (PORT_IN) and a bidirectional 4-bit port on uio[3:0] (GPIO_A) with per-pin direction control (GPIO_DIR), initializing safely as high-impedance inputs on reset.

## How to test
Connect external program ROM: Wire uo_out[5:0] (PC[5:0]) to the address inputs of a 64×8 external parallel ROM (or microcontroller emulator) and connect its 8-bit data output to ui_in[7:0] (INSTR[7:0]).

Load instructions: Store 8-bit instructions ({opcode[3:0], imm[3:0]}) starting at address 0x00:

0x1K (LDI K), 0x2R (ADD R), 0x3R (SUB R), 0x4R (AND R), 0x5R (XOR R), 0x6K (ADDI K), 0x70/0x71 (SHL/SHR), 0x8R (MOV R, A), 0x9R (MOV A, R), 0xA0/0xA1 (IN GPIO_A / IN PORT_IN), 0xB0/0xB1 (OUT GPIO_A / OUT GPIO_DIR), 0xCK (JMP), 0xDK (JZ), 0xEK (JC), 0xFP (JMP_FAR).

Boot the MCU: Set ena = 1, hold rst_n = 0 to reset PC to 0 and set GPIO_A as inputs, then drive rst_n = 1 while supplying clk.

Use I/O: Read external signals on uio_in[7:4] (IN 1) or uio_in[3:0] (IN 0). To drive outputs on uio[3:0], load a direction mask into ACC (LDI) and execute 0xB1 (OUT GPIO_DIR), then write data using 0xB0 (OUT GPIO_A).

## External hardware
64×8 Parallel ROM / EEPROM (or RP2040 ROM emulator): Addressed by uo_out[5:0] (PC[5:0]) and driving 8-bit instructions into ui_in[7:0] (INSTR[7:0]).

Optional I/O Peripherals: Switches or digital sensors on uio[7:4] (PORT_IN[3:0]), LEDs or bidirectional peripherals on uio[3:0] (GPIO_A[3:0]), and optional status LEDs on uo_out[7:6] (C_FLAG, Z_FLAG).
