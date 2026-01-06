# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This is a **sched_ext scheduler generator** project that uses AI agents to create high-performance Linux kernel schedulers. The project contains:

- **Prompt files** (`prompt_*.md`, `bootstrap.lol`) - Instructions for AI agents to generate schedulers
- **Generated schedulers** (`scx_claude/`, `scx_codex/`) - Complete sched_ext scheduler implementations
- **Reference materials** (`deps/`) - Git submodules with kernel source and existing schedulers

## Build Commands

### Building a Generated Scheduler

```bash
# For scx_claude
cd scx_claude
cargo build --release

# For scx_codex
cd scx_codex
cargo build --release
```

### Running a Scheduler

```bash
# Requires root privileges and sched_ext-enabled kernel (>=6.12)
sudo ./target/release/scx_claude --verbose
sudo ./target/release/scx_codex --config configs/default.toml

# Verify scheduler is running
cat /sys/kernel/debug/sched/ext/root/ops
```

### Testing

```bash
# Stress test
stress-ng --cpu 8 --timeout 60s

# Latency test
schbench

# Context switch test
hackbench
```

## Architecture

### Hybrid BPF + Rust Design

Each generated scheduler follows a hybrid architecture:

- **BPF component** (`src/bpf/*.bpf.c`) - Hot path callbacks running in kernel space
  - `select_cpu` - CPU selection (target: 20-40 cycles)
  - `enqueue` - Task queueing (target: 5-10 cycles)
  - `dispatch` - Task selection (target: 10-30 cycles)
  - `running/stopping` - Task lifecycle tracking
  - **Load balancing** - All load balancing logic must be in BPF (not userspace)

- **Rust userspace** (`src/main.rs`) - Cold path logic
  - Topology discovery (LLC/NUMA/SMT/P-E cores)
  - Configuration parsing
  - Statistics and telemetry

### Key Dependencies

All schedulers depend on `scx_utils` from the sched-ext/scx repository:
- Path: `deps/scx/rust/scx_utils/`
- Provides: topology detection, BPF loading, common utilities

### Data Structures (in `src/bpf/intf.h`)

- `task_ctx` - Per-task state: vruntime, deadline, tier, PELT metrics
- `cpu_ctx` - Per-CPU state: LLC/NUMA IDs, capacity, idle status
- Shared constants: tier multipliers, wait budgets, topology limits

## Key Design Constraints

1. **No BPF arenas** - Explicitly forbidden due to stability issues
2. **No ATQs** - Skip ATQ (Asynchronous Task Queue) implementation for now
3. **All load balancing in BPF** - Load balancing must be implemented entirely in BPF, not in Rust userspace. This ensures low-latency decisions and avoids BPF↔userspace communication overhead.
4. **Performance targets**:
   - Hot path: <150 cycles total (80-140 achievable)
   - Direct dispatch rate: >85%
   - Context switch latency: <2us
5. **Full topology awareness**: LLC, NUMA, SMT, P/E cores
6. **EEVDF-inspired scheduling**: vruntime, vlag, deadline-based selection
7. **PELT-equivalent load tracking**: 32ms halflife exponential decay

## Reference Materials

Located in `deps/` (git submodules):

- `deps/linux/kernel/sched/` - Kernel scheduler source (EEVDF, PELT)
- `deps/scx/scheds/rust/` - Reference schedulers:
  - `scx_layered` - Process/thread stickiness, layers
  - `scx_rusty` - Multi-domain load balancing
  - `scx_lavd` - P/E core support, latency scoring
  - `scx_p2dq` - LLC/NUMA awareness, pick-2 algorithm
- `deps/scx_cake/docs/` - Performance optimization techniques

## Workflow for Generating New Schedulers

1. Read `bootstrap.lol` for meta-instructions on prompt generation
2. Agent-specific prompts are in `prompt_*.md` (Claude, Codex, Gemini, etc.)
3. Each prompt specifies identical implementation with agent-tailored style
4. Generated schedulers go in `scx_{agent}/` directories

## Automation Scripts

The `scripts/` directory contains automation for submodule and scheduler management:

```bash
# Check status of all components
./scripts/scx-auto.sh status

# Update submodules and regenerate outdated schedulers
./scripts/scx-auto.sh sync

# Regenerate a specific scheduler
./scripts/scx-auto.sh regenerate claude

# Watch for prompt changes and auto-regenerate
./scripts/scx-auto.sh watch

# Install git hooks for auto-updates
./scripts/scx-auto.sh install-hooks
```

## Naming Convention

Each agent generates identically-functioning schedulers with different names:
- Rust: `{Agent}Scheduler`, `{Agent}Config`
- BPF: `{agent}_task_ctx`, `{agent}_cpu_ctx`
- Ops: `{agent}_select_cpu`, `{agent}_enqueue`
