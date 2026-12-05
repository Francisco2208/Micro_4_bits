# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge


def safe_int(sig):
    try:
        return int(sig.value)
    except ValueError:
        return 0


@cocotb.test()
async def test_project(dut):
    dut._log.info("Start")

    clock = Clock(dut.clk, 10, unit="us")
    cocotb.start_soon(clock.start())

    # ROM externa de 64 instrucciones para tt_um_mcu4bit: suma 5 + 3 = 8 y saca por GPIO_A
    rom = [0x00] * 64
    program = [
        0x1F,  # 0x00: LDI 0xF        -> ACC = 0xF
        0xB1,  # 0x01: OUT GPIO_DIR   -> GPIO_DIR = 0xF (salidas habilitadas)
        0x15,  # 0x02: LDI 5          -> ACC = 5
        0x80,  # 0x03: MOV R0, A      -> R0 = 5
        0x13,  # 0x04: LDI 3          -> ACC = 3
        0x20,  # 0x05: ADD R0         -> ACC = 3 + 5 = 8
        0xB0,  # 0x06: OUT GPIO_A     -> GPIO_OUT = 8
        0xC7,  # 0x07: JMP 0x07       -> Bucle infinito al terminar
    ]
    for idx, instr in enumerate(program):
        rom[idx] = instr

    # Reset
    dut.ena.value = 1
    dut.ui_in.value = rom[0]
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    dut.rst_n.value = 1

    # Alimentar la instrucción desde la ROM según PC = uo_out[5:0]
    for _ in range(25):
        await FallingEdge(dut.clk)
        pc = safe_int(dut.uo_out) & 0x3F
        dut.ui_in.value = rom[pc]

    gpio_out = safe_int(dut.uio_out) & 0xF
    gpio_dir = safe_int(dut.uio_oe) & 0xF

    dut._log.info(f"Resultado tt_um_mcu4bit: GPIO_OUT={gpio_out}, GPIO_DIR={gpio_dir:#x}")
    assert gpio_dir == 0xF, f"Se esperaba GPIO_DIR=0xF, se obtuvo {gpio_dir:#x}"
    assert gpio_out == 8, f"Se esperaba GPIO_OUT=8 (5+3), se obtuvo {gpio_out}"
