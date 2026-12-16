# RV-RT — Real-Time RISC-V Processor Core

> Deterministic processing with predictable execution and bounded latency.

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
| Full Name | Real-Time |
| Architecture | RISC-V |
| Core Class | Real-Time |
| Primary Objective | Deterministic execution and predictable latency |
| Secondary Objectives | Responsiveness and timing analyzability |
| Target Market | Time-critical embedded systems |
| Development Status | TBD |
| Version | TBD |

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
- Support real-time operating system integration.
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

- Predictable in-order execution.
- Fixed or bounded pipeline behavior.
- Controlled instruction execution latency.
- Deterministic interrupt handling.
- Tightly coupled memory (TCM).
- Predictable local memory access.
- Configurable or lockable caches.
- Controlled branch handling.
- Bounded arbitration mechanisms.
- Efficient context switching.
- Hardware timers.
- Interrupt prioritization and nesting.
- Limited or controlled speculative execution.

## 6. Technical Specifications

| Parameter | Specification |
|---|---|
| Base ISA | TBD |
| XLEN | TBD |
| ISA Extensions | TBD |
| Privilege Modes | TBD |
| Pipeline Depth | TBD |
| Execution Model | TBD |
| Issue Width | TBD |
| Instruction Latency Model | TBD |
| Branch Handling | TBD |
| Instruction Cache | TBD |
| Data Cache | TBD |
| Cache Locking | TBD |
| Instruction TCM | TBD |
| Data TCM | TBD |
| Memory Protection | TBD |
| Interrupt Architecture | TBD |
| Interrupt Priority Levels | TBD |
| Interrupt Nesting | TBD |
| Maximum Interrupt Latency | TBD |
| Context-Switch Support | TBD |
| Timer Support | TBD |
| Debug and Trace | TBD |
| Bus Interface | TBD |
| RTL Language | TBD |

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
| Maximum Interrupt Entry Latency | cycles | TBD | Critical |
| Maximum Interrupt Return Latency | cycles | TBD | Critical |
| Interrupt Latency Jitter | cycles | TBD | Critical |
| Worst-Case Execution Time | cycles/µs | TBD | Critical |
| Maximum Instruction Latency | cycles | TBD | Critical |
| Local Memory Access Latency | cycles | TBD | Critical |
| Maximum Bus Access Latency | cycles | TBD | Critical |
| Context-Switch Latency | cycles | TBD | High |
| Branch Penalty | cycles | TBD | High |
| Execution-Time Variability | cycles | TBD | High |
| Maximum Frequency | MHz | TBD | High |
| Silicon Area | mm² | TBD | Medium |
| Active Power | mW | TBD | Medium |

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
    ├── docs/
    ├── rtl/
    ├── dv/
    ├── tb/
    ├── fw/# RV-RT — Real-Time RISC-V Processor Core

> Deterministic processing with predictable execution and bounded latency.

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
| Development Status | Specification (pre-RTL) |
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
- Limited or controlled speculative execution.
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
| Instruction Latency Model | TBD (multiplier/divider latency open) |
| Branch Handling | No prediction; sequential fetch, flush on taken branch/jump |
| Instruction Cache | 4–16 KB, for QSPI flash only |
| Data Cache | None |
| Cache Locking | TBD |
| Instruction TCM | 128 KB, single-cycle |
| Data TCM | 64 KB, single-cycle (ECC TBD) |
| Memory Protection | PMP, 8 regions |
| Interrupt Architecture | CLIC |
| Interrupt Priority Levels | TBD |
| Interrupt Nesting | TBD |
| Maximum Interrupt Latency | Target ≤ 1 µs (cycle count TBD) |
| Context-Switch Support | TBD |
| Timer Support | TBD (RISC-V mtime/mtimecmp planned) |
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
| Maximum Interrupt Entry Latency | cycles | TBD (≤ 1 µs) | Critical |
| Maximum Interrupt Return Latency | cycles | TBD | Critical |
| Interrupt Latency Jitter | cycles | TBD | Critical |
| Worst-Case Execution Time | cycles/µs | TBD | Critical |
| Maximum Instruction Latency | cycles | TBD | Critical |
| Local Memory Access Latency | cycles | 1 (TCM) | Critical |
| Maximum Bus Access Latency | cycles | TBD | Critical |
| Context-Switch Latency | cycles | TBD | High |
| Branch Penalty | cycles | 2 (if resolved in EX) | High |
| Execution-Time Variability | cycles | TBD | High |
| Maximum Frequency | MHz | 100 (200 stretch) | High |
| Silicon Area | mm² | TBD | Medium |
| Active Power | mW | TBD | Medium |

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
    ├── docs/
    ├── rtl/
    ├── dv/
    ├── tb/
    ├── fw/
    ├── scripts/
    ├── constraints/
    ├── benchmarks/
    └── reports/

## 13. Documentation

- [Engineering Documentation](./docs/README.md)
- [Requirements Specification](./docs/01-requirements/)
- [Architecture Decisions](./docs/02-architecture-decisions/)
- [Architecture Specification](./docs/03-top-level-architecture/)
- [Microarchitecture](./docs/04-microarchitecture-design/)
- [Verification Plan](./docs/05-verification-validation/)
- [Integration Guide](./docs/06-integration-bringup/)
- [Release Package](./docs/07-release-package/)

## 14. License

TBD.

    ├── scripts/
    ├── constraints/
    ├── benchmarks/
    └── reports/

## 13. Documentation

- [Engineering Documentation](./docs/README.md)
- [Requirements Specification](./docs/01-requirements/)
- [Architecture Decisions](./docs/02-architecture-decisions/)
- [Architecture Specification](./docs/03-top-level-architecture/)
- [Microarchitecture](./docs/04-microarchitecture-design/)
- [Verification Plan](./docs/05-verification-validation/)
- [Integration Guide](./docs/06-integration-bringup/)
- [Release Package](./docs/07-release-package/)

## 14. License

TBD.
