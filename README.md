# RV-RT — Real-Time RISC-V Processor Core

> Deterministic processing with predictable execution and bounded latency.

**This repository has the complete core in SystemVerilog, with its tests, software and FPGA build.**

| Start here | What you find |
|---|---|
| [rtl/](./rtl/README.md) | The design: all modules, and in which order to read them |
| [tb/](./tb/README.md) | The tests of the core and of its blocks. One command runs all of them: `node tb/run.js` |
| [dv/](./dv/README.md) | The UVM environment. Its scoreboard is the HTML page, running live next to the RTL: `node dv/run.js` |
| [fw/](./fw/README.md) | Boot ROM, example programs, assembler |
| [reports/](./reports/README.md) | Results: tests, area, clock speed, and what is still open |
| [Integration guide](./docs/06-integration-bringup/README.md) | How to put the core into a chip |
| [Core explorer](./docs/04-microarchitecture-design/core-explorer/rv-rt-core-explorer.html) | The core as an interactive page. It is the golden model of the RTL. Download it and open it in a browser |

## 1. Overview

RV-RT is a real-time RISC-V processor core intended for
time-critical embedded applications where predictable execution
behavior and bounded response latency are essential.

The core prioritizes timing determinism, interrupt responsiveness,
and worst-case execution time analyzability over maximum average
computational throughput.

## 2. Core Identity

| Attribute | Description |
|---|---|
| Core Name | RV-RT |
| Full Name | RISC-V Real-Time Core |
| Architecture | RISC-V (RV32) |
| Core Class | Real-Time, MCU-class |
| Primary Objective | Deterministic execution and predictable latency |
| Secondary Objectives | Responsiveness and timing analyzability |
| Target Market | Automotive MCU-class ECUs (engine bay, AEC-Q100 Grade 1, 125 °C) and time-critical embedded systems |
| Development Status | RTL complete and tested in simulation, not yet tried on a board |
| Version | 0.1 |

## 3. Design Objectives

### Primary Objectives

- Provide predictable instruction execution behavior.
- Minimize worst-case interrupt response latency.
- Establish bounded execution latency.
- Minimize execution-time variability.
- Support worst-case execution time (WCET) analysis.
- Provide predictable memory access behavior.
- Support time-critical task execution.

### Secondary Objectives

- Maintain sufficient computational performance.
- Minimize context-switch overhead.
- Support efficient interrupt prioritization.
- Simplify timing verification.
- Support real-time operating system integration (FreeRTOS).
- Maintain reasonable power and area efficiency.

### Non-Goals

- Maximum average computational throughput.
- Aggressive speculation that prevents timing analysis.
- Uncontrolled execution-time variability.
- Performance optimizations with unbounded timing effects.
- Functional safety certification unless explicitly required
  and independently demonstrated.

## 4. Target Applications

- Industrial automation
- Motor control
- Robotics
- Automotive control systems
- Power electronics
- Real-time signal processing
- Embedded control systems
- Time-sensitive communication
- Programmable logic controllers
- Real-time monitoring systems

## 5. Architectural Direction

The following architectural characteristics are design candidates
and are subject to architecture evaluation and approval.

- Predictable in-order execution (5-stage, single issue).
- Fixed or bounded pipeline behavior.
- Controlled instruction execution latency.
- Deterministic interrupt handling (CLIC).
- Tightly coupled memory (TCM).
- Predictable local memory access.
- Configurable or lockable caches.
- Controlled branch handling (no branch prediction, no speculation).
- Bounded arbitration mechanisms.
- Efficient context switching.
- Hardware timers.
- Interrupt prioritization and nesting.
- Hardware safety island (watchdog, ECC/bus-error collection,
  fault FSM, safe-state pin) monitoring the core (SoC level).

## 6. Technical Specifications

| Parameter | Specification |
|---|---|
| Base ISA | RV32I |
| XLEN | 32 |
| ISA Extensions | M, A, C, Zfinx, Zicsr, Zifencei |
| Privilege Modes | Machine (M) + User (U) |
| Pipeline Depth | 5 stages (IF, ID, EX, MEM, WB) |
| Execution Model | In-order |
| Issue Width | Single issue |
| Instruction Latency Model | Multiply 1 cycle, divide 33 cycles (fixed), Zfinx 2 cycles (at most 19 for FDIV.S/FSQRT.S, to be confirmed after synthesis) |
| Branch Handling | No prediction; sequential fetch, flush on taken branch/jump |
| Instruction Cache | 4 KB, 2-way, for QSPI flash only |
| Data Cache | None |
| Cache Locking | TBD |
| Instruction TCM | 128 KB, single-cycle, SECDED ECC |
| Data TCM | 64 KB, single-cycle, SECDED ECC |
| Memory Protection | PMP, 8 regions |
| Interrupt Architecture | CLIC |
| Interrupt Priority Levels | 16 proposed (to confirm) |
| Interrupt Nesting | Yes, by priority level |
| Maximum Interrupt Latency | ≤ 100 cycles (1 µs at 100 MHz) |
| Context-Switch Support | TBD |
| Timer Support | RISC-V machine timer (64-bit mtime/mtimecmp) |
| Debug and Trace | TBD (RISC-V Debug over JTAG planned) |
| Bus Interface | AHB-Lite (system) + APB (peripherals) |
| RTL Language | SystemVerilog |

## 7. Real-Time Execution Strategy

Timing predictability is the primary architectural consideration
for RV-RT.

The following areas shall be evaluated:

### Execution Determinism

- Instruction execution latency.
- Pipeline stall behavior.
- Branch execution penalties.
- Multi-cycle instruction behavior.
- Dependency-related delays.
- Pipeline flush and recovery timing.

### Interrupt Responsiveness

- Interrupt recognition latency.
- Interrupt entry latency.
- Interrupt prioritization.
- Nested interrupt behavior.
- Interrupt return latency.
- Context-save and restore overhead.
- Interrupt masking behavior.

### Memory Determinism

- Local memory access latency.
- Tightly coupled memory behavior.
- Cache-related timing variability.
- Bus arbitration latency.
- Memory contention.
- Peripheral access latency.
- External memory response assumptions.

### Worst-Case Execution Time

The architecture shall support the development of a documented
timing model suitable for WCET analysis.

Timing bounds shall explicitly identify:

- Applicable core configuration.
- Instruction execution conditions.
- Memory system assumptions.
- Interrupt conditions.
- Resource contention assumptions.
- External interface response limits.
- Operating frequency.
- Applicable environmental conditions.

Core-level timing guarantees shall be distinguished from
system-level timing guarantees.

## 8. Key Performance Indicators

| Metric | Unit | Target | Priority |
|---|---|---|---|
| Maximum Interrupt Entry Latency | cycles | ≤ 100 (1 µs at 100 MHz) | Critical |
| Maximum Interrupt Return Latency | cycles | TBD | Critical |
| Interrupt Latency Jitter | cycles | TBD | Critical |
| Worst-Case Execution Time | cycles/µs | TBD | Critical |
| Maximum Instruction Latency | cycles | TBD | Critical |
| Local Memory Access Latency | cycles | 1 (TCM) | Critical |
| Maximum Bus Access Latency | cycles | TBD | Critical |
| Context-Switch Latency | cycles | TBD | High |
| Branch Penalty | cycles | 2 (3 for a 32-bit target that is not word-aligned) | High |
| Execution-Time Variability | cycles | TBD | High |
| Maximum Frequency | MHz | 100 (200 stretch) | High |
| Silicon Area | mm² | TBD | Medium |
| Active Power | mW | TBD | Medium |

The values measured so far are in [reports/](./reports/README.md).

All timing measurements and guarantees shall identify the
applicable configuration, execution conditions, memory subsystem,
and system integration assumptions.

Measured maximum latency shall not be treated as a proven
worst-case bound without supporting analysis.

## 9. Interfaces and Integration

The core shall define interfaces for:

- Instruction and data memory.
- Tightly coupled memory, if supported.
- Interrupts and exceptions.
- Hardware timers.
- Clock and reset.
- Debug and trace.
- Real-time system interconnect.
- Memory protection.
- System configuration.

System integration requirements shall document external
dependencies that may affect execution-time predictability.

Detailed interface definitions shall be maintained in the
Interface Control Document.

## 10. Verification Strategy

Verification shall address:

- RISC-V ISA compliance.
- Functional correctness.
- Instruction execution timing.
- Pipeline timing behavior.
- Interrupt response latency.
- Interrupt prioritization and nesting.
- Context-switch timing.
- Memory access predictability.
- Worst-case execution scenarios.
- Timing boundary conditions.
- Resource contention behavior.
- Exception handling latency.
- Timer correctness.
- Timing regression testing.

Where applicable, simulation shall be complemented by formal
analysis, static timing analysis, and WCET analysis.

## 11. Success Criteria

RV-RT shall be considered successful when it:

- Meets approved worst-case interrupt latency requirements.
- Meets execution-time predictability requirements.
- Demonstrates bounded behavior under specified conditions.
- Meets approved jitter limits.
- Provides a documented instruction timing model.
- Supports required real-time workloads.
- Passes the applicable ISA compliance tests.
- Satisfies functional and timing verification requirements.
- Documents all assumptions required for system-level timing
  guarantees.

## 12. Repository Structure

    rv-rt/
    ├── README.md
    ├── docs/           requirements, stage specs, core explorer
    ├── rtl/            the design
    ├── dv/             UVM environment, live view of the RTL in the browser
    ├── tb/             testbenches and golden models
    ├── fw/             boot ROM and programs
    ├── scripts/        FPGA build
    ├── constraints/    clock for the FPGA build
    ├── benchmarks/     (empty)
    └── reports/        results

## 13. Documentation

- [Engineering Documentation](./docs/README.md)
- [Requirements Specification](./docs/01-requirements/)
- [Architecture Decisions](./docs/02-architecture-decisions/)
- [Architecture Specification](./docs/03-top-level-architecture/)
- [Microarchitecture](./docs/04-microarchitecture-design/)
- [Verification Plan](./docs/05-verification-validation/)
- [Integration Guide](./docs/06-integration-bringup/README.md)
- [Release Package](./docs/07-release-package/)

## 14. License

TBD.
