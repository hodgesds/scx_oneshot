# Ultimate sched_ext Scheduler Generator

This project provides a system for generating high-performance sched_ext
schedulers using AI agents. It includes detailed prompts that incorporate all
major Linux kernel scheduler features and best practices from existing
sched_ext implementations.

## 📁 Project Structure

```
scx_oneshot/
├── README.md                  # This file
├── bootstrap.lol              # Bootstrap instructions for generating prompts
├── prompt.md                  # Master comprehensive scheduler implementation guide (4,705 lines)
├── prompt_{agent}.md          # Agent-specific prompts (generated from bootstrap.lol)
│   ├── prompt_claude.md       # For Claude AI
│   ├── prompt_gemini.md       # For Gemini AI
│   ├── prompt_codex.md        # For Codex AI
│   ├── prompt_chatgpt.md      # For ChatGPT
│   └── prompt_llama.md        # For LLaMA models
├── scripts/                   # Automation scripts
│   ├── scx-auto.sh            # Main automation (status, sync, build, watch)
│   ├── update-submodules.sh   # Git submodule management
│   ├── regenerate-scheduler.sh # Scheduler regeneration
│   └── watch-prompts.sh       # File watcher for auto-regeneration
├── benchmark.sh               # Single scheduler benchmark suite
├── compare_schedulers.sh      # Multi-scheduler comparison with statistics
├── deps/                      # Git submodules (shared across all schedulers)
│   ├── linux/                 # Linux kernel source (shallow clone for scheduler analysis)
│   ├── scx/                   # sched-ext/scx repository
│   └── scx_cake/              # RitzDaCat/scx_cake reference
├── scx_claude/                # Generated Claude scheduler implementation
│   ├── src/
│   │   ├── main.rs            # Userspace scheduler
│   │   ├── stats.rs           # Statistics module
│   │   ├── tui.rs             # Terminal UI
│   │   └── bpf/
│   │       ├── claude.bpf.c   # BPF scheduler core
│   │       └── intf.h         # Shared data structures
│   ├── Cargo.toml
│   └── build.rs
└── scx_{agent}/               # Other generated schedulers follow same structure
```

## 🔧 Prerequisites & Setup

### Git Submodules

The generated schedulers depend on sched_ext headers and reference implementations. Initialize submodules after cloning:

```bash
cd scx_oneshot

# Add required submodules (at top level, shared by all schedulers)
# Linux kernel (shallow clone for performance - ~200MB vs 5GB+)
git submodule add --depth 1 https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git deps/linux

# sched_ext reference implementations
git submodule add https://github.com/sched-ext/scx.git deps/scx
git submodule add https://github.com/RitzDaCat/scx_cake.git deps/scx_cake

# Initialize and update
git submodule update --init --recursive
```

**Note:** The Linux kernel submodule uses `--depth 1` for a shallow clone, reducing download size from ~5GB to ~200MB while still providing all scheduler source code for analysis.

### System Dependencies

```bash
# Debian/Ubuntu
sudo apt install clang llvm libbpf-dev libelf-dev

# Fedora
sudo dnf install clang llvm libbpf-devel elfutils-libelf-devel

# Arch
sudo pacman -S clang llvm libbpf
```

### Benchmarking Tools

For performance testing and scheduler comparison:

```bash
# Debian/Ubuntu
sudo apt install stress-ng bc linux-tools-common linux-tools-$(uname -r)

# Fedora
sudo dnf install stress-ng bc perf

# Arch
sudo pacman -S stress-ng bc perf

# Build schbench from source
git clone https://git.kernel.org/pub/scm/linux/kernel/git/mason/schbench.git
cd schbench
make
sudo cp schbench /usr/local/bin/
```

### Rust Toolchain

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup update
```

### Semcode (Semantic Code Search)

[Semcode](https://github.com/facebookexperimental/semcode) provides semantic code search for the Linux kernel, enabling powerful MCP-based queries for functions, commits, and LKML discussions.

#### Installation

```bash
# Clone and build semcode
git clone https://github.com/facebookexperimental/semcode.git
cd semcode
cargo install --path .

# This installs:
# - semcode        - CLI query tool
# - semcode-index  - Database indexer
# - semcode-mcp    - MCP server for Claude Code
# - semcode-lsp    - LSP server for editors
```

#### Index the Kernel

```bash
# Index the kernel source (takes ~5-10 minutes)
cd /path/to/scx_oneshot
semcode-index --database ./deps/linux

# Optional: Generate vector embeddings for semantic search
semcode-index --database ./deps/linux --vectors

# Optional: Index LKML for email search
semcode-index --database ./deps/linux --lore
```

#### MCP Server Configuration

The project includes `.claude/settings.json` with semcode MCP server pre-configured. When you open this project in Claude Code, the semcode MCP tools will be available automatically.

**Manual Configuration** (if needed):

Add to `~/.claude.json`:
```json
{
  "mcpServers": {
    "semcode": {
      "command": "/path/to/.cargo/bin/semcode-mcp",
      "args": [
        "--database", "/path/to/scx_oneshot/deps/linux",
        "--git-repo", "/path/to/scx_oneshot/deps/linux"
      ]
    }
  }
}
```

#### Available MCP Tools

Once configured, these tools are available in Claude Code:

| Tool | Description |
|------|-------------|
| `mcp__semcode__find_function` | Find function by exact name |
| `mcp__semcode__find_type` | Find struct/typedef by name |
| `mcp__semcode__find_callers` | Find all callers of a function |
| `mcp__semcode__find_calls` | Find all functions called by a function |
| `mcp__semcode__grep_functions` | Search function bodies with regex |
| `mcp__semcode__vgrep_functions` | Semantic search for similar functions |
| `mcp__semcode__find_commit` | Find commit metadata |
| `mcp__semcode__vcommit_similar_commits` | Find similar commits |
| `mcp__semcode__lore_search` | Search LKML archives |
| `mcp__semcode__dig` | Find LKML emails related to a commit |

#### Usage Examples

```bash
# Find a kernel function
# In Claude Code: "Find the scx_bpf_dispatch function"

# Search for BPF verifier code
# In Claude Code: "Search for functions containing 'invalid access' error"

# Find commits related to sched_ext
# In Claude Code: "Find commits that modified select_cpu"

# Search LKML for discussions
# In Claude Code: "Search LKML for sched_ext dispatch stall discussions"
```

#### CLI Usage (Codex, ChatGPT, and other models)

For AI models that don't support MCP (Codex, ChatGPT, Gemini, LLaMA), use the semcode CLI directly and paste results into your prompts:

**Function Search**
```bash
# Find a function by name
semcode -d ./deps/linux func find scx_bpf_dispatch

# Find a struct/type
semcode -d ./deps/linux type find task_struct

# Search function bodies with regex
semcode -d ./deps/linux func grep "dispatch stall"

# Find callers of a function
semcode -d ./deps/linux func callers scx_bpf_dispatch

# Find functions called by a function
semcode -d ./deps/linux func calls select_task_rq_scx

# Semantic search (requires --vectors indexing)
semcode -d ./deps/linux func vsearch "memory allocation for BPF maps"
```

**Commit Search**
```bash
# Find recent commits
semcode -d ./deps/linux commit find HEAD~10..HEAD

# Search commits by pattern
semcode -d ./deps/linux commit find -r "sched_ext" -r "dispatch"

# Find commits touching specific symbols
semcode -d ./deps/linux commit find -g "scx_bpf_dispatch"

# Semantic commit search (requires --vectors)
semcode -d ./deps/linux commit vsearch "fix dispatch stall timeout"
```

**LKML Search** (requires `--lore` indexing)
```bash
# Search by subject
semcode -d ./deps/linux lore -s "sched_ext"

# Search by author
semcode -d ./deps/linux lore -f "Tejun Heo"

# Search message body
semcode -d ./deps/linux lore -b "dispatch stall"

# Semantic email search
semcode -d ./deps/linux lore vsearch "BPF verifier rejection workaround"

# Find emails related to a commit
semcode -d ./deps/linux dig HEAD
```

**Workflow Example: Using with Codex/ChatGPT**
```bash
# 1. Query semcode for context
semcode -d ./deps/linux func find scx_bpf_dispatch > /tmp/context.txt
semcode -d ./deps/linux func callers scx_bpf_dispatch >> /tmp/context.txt

# 2. Include in your prompt
cat /tmp/context.txt
# Copy output and paste into Codex/ChatGPT with your question:
# "Given this kernel function and its callers, explain how dispatch works..."

# 3. Or pipe directly (for CLI-based AI tools)
echo "Explain this function:" && semcode -d ./deps/linux func find scx_bpf_dispatch
```

## 🎯 Overview

### What This Project Does

This project enables you to generate production-ready sched_ext schedulers using AI agents. The system:

1. **Analyzes** the Linux kernel scheduler (EEVDF, PELT, NUMA, topology)
2. **Extracts** best practices from 22+ existing sched_ext schedulers
3. **Generates** comprehensive implementation guides (prompts) for AI agents
4. **Creates** separate scheduler variants for different AI models

### Key Features

- ✅ **Complete kernel scheduler functionality** (EEVDF, PELT, NUMA, P/E cores)
- ✅ **All major optimizations** from scx_cake, scx_rusty, scx_lavd, scx_p2dq
- ✅ **Process/thread stickiness** for optimal cache locality (scx_layered approach)
- ✅ **Zero-cycle hot path** optimizations (target: 80-140 cycles, down from 470)
- ✅ **Full topology awareness** (LLC, NUMA, big.LITTLE, SMT)
- ❌ **No BPF arenas** (explicitly excluded)

## 🚀 Quick Start

### Step 1: Generate Agent-Specific Prompts

Use the `bootstrap.lol` file to generate customized prompts for specific AI agents:

```bash
# Using Claude Code or similar AI coding assistant
# Point the AI to bootstrap.lol and ask it to generate the prompt

# Example:
# "Read bootstrap.lol and generate prompt_claude.md following the instructions"
```

The bootstrap process will:
1. Analyze kernel scheduler code (`~/local/linux/kernel/sched/`)
2. Analyze existing sched_ext schedulers (`~/scx/` and `~/scx_cake/`)
3. Extract all optimizations and features
4. Generate a comprehensive `prompt_{agent}.md` file

### Step 2: Use the Generated Prompt

Once you have `prompt_claude.md` (or another variant), provide it to the corresponding AI agent:

```bash
# For Claude:
# Copy prompt_claude.md contents and provide to Claude with:
# "Implement the scheduler described in this prompt"

# For Gemini:
# Copy prompt_gemini.md contents and provide to Gemini

# etc.
```

### Step 3: Build and Test

The AI will generate a complete sched_ext scheduler implementation. Build it:

```bash
cd scx_claude  # or scx_gemini, etc.
cargo build --release
sudo ./target/release/scx_claude --verbose
```

## 🤖 Automation

The `scripts/` directory contains automation tools for managing submodules and scheduler regeneration.

### Quick Commands

```bash
# Check status of everything (submodules, prompts, schedulers)
./scripts/scx-auto.sh status

# Sync everything (update submodules + regenerate outdated schedulers)
./scripts/scx-auto.sh sync

# Update only git submodules
./scripts/scx-auto.sh submodules

# Regenerate a specific scheduler
./scripts/scx-auto.sh regenerate claude

# Regenerate all outdated schedulers
./scripts/scx-auto.sh regenerate-all

# Build a scheduler
./scripts/scx-auto.sh build claude

# Watch for prompt changes and auto-regenerate
./scripts/scx-auto.sh watch
```

### Install Git Hooks

Automatically update submodules on checkout/merge and warn about outdated schedulers:

```bash
./scripts/scx-auto.sh install-hooks
```

### How It Works

The automation tracks file hashes to detect when `bootstrap.lol` or `prompt_*.md` files change. When changes are detected:

1. The affected scheduler is marked as outdated
2. Running `sync` or `regenerate` invokes Claude Code with the prompt file path
3. Claude Code reads the prompt and generates the scheduler implementation
4. The hash is updated to mark the scheduler as current

### Scripts Reference

| Script | Purpose |
|--------|---------|
| `scx-auto.sh` | Main orchestration script (status, sync, build, watch) |
| `update-submodules.sh` | Update git submodules with shallow clone support |
| `regenerate-scheduler.sh` | Regenerate a single scheduler from its prompt |
| `watch-prompts.sh` | File watcher for auto-regeneration |

## 📖 Using bootstrap.lol

### What is bootstrap.lol?

`bootstrap.lol` is a meta-instruction file that tells an AI assistant how to:
1. Analyze the Linux kernel scheduler
2. Study existing sched_ext implementations
3. Generate comprehensive implementation prompts
4. Create agent-specific variants

### How to Use It

**Method 1: Direct AI Interaction**
```bash
# Using Claude Code, Cursor, or similar:
# 1. Open bootstrap.lol
# 2. Select all text
# 3. Provide to AI with: "Follow these instructions to generate prompt_claude.md"
```

**Method 2: Command Line (with AI CLI tool)**
```bash
# If using an AI CLI tool like Claude Code CLI:
cat bootstrap.lol | claude-code "Generate prompt_claude.md based on these instructions"
```

**Method 3: Programmatic**
```bash
# Use the AI's API to process bootstrap.lol
# Example with Claude API:
curl https://api.anthropic.com/v1/messages \
  -H "x-api-key: $ANTHROPIC_API_KEY" \
  -H "content-type: application/json" \
  -d @- <<EOF
{
  "model": "claude-sonnet-4",
  "messages": [{
    "role": "user",
    "content": "$(cat bootstrap.lol)\n\nGenerate prompt_claude.md"
  }],
  "max_tokens": 100000
}
EOF
```

### Bootstrap Instructions Summary

The bootstrap.lol file instructs the AI to:

1. **Analyze Kernel Scheduler** (`deps/linux/kernel/sched/`):
   - EEVDF algorithm (fair.c)
   - PELT load tracking (pelt.c)
   - NUMA balancing (fair.c, topology.c)
   - Topology detection (topology.c)
   - All scheduling classes (rt.c, deadline.c)

2. **Analyze sched_ext Schedulers** (`deps/scx/` and `deps/scx_cake/`):
   - 22+ existing schedulers in deps/scx/scheds/rust/
   - Extract best practices from scx_layered, scx_rusty, scx_lavd, scx_p2dq
   - Performance optimizations from deps/scx_cake/docs/
   - Note missing features and implementation gaps

3. **Generate Comprehensive Prompt**:
   - All callback implementations with cycle budgets
   - Complete topology awareness (LLC, NUMA, P/E cores, SMT)
   - Performance optimizations (target <150 cycles hot path)
   - Data structures and algorithms
   - Testing and validation framework

4. **Create Agent Variants**:
   - Same implementation with model-specific prompt styles
   - Different names only (scx_claude, scx_gemini, etc.)
   - Claude: verbose/educational, Codex: concise/spec-driven

## 📝 Prompt File Contents

Each `prompt_{agent}.md` file contains:

### 1. Complete Implementation Guide

- **25 major sections** covering all aspects
- **4,700+ lines** of detailed instructions
- **Code examples** in BPF C and Rust
- **Algorithm explanations** with kernel references

### 2. Detailed Sections

| Section | Description | Lines |
|---------|-------------|-------|
| Overview and Purpose | Goals, design philosophy, targets | 150 |
| Architecture Blueprint | Hybrid BPF+Rust design | 200 |
| Callback Implementation | All 20+ sched_ext callbacks | 800 |
| Topology Detection | LLC, NUMA, P/E cores, SMT | 400 |
| EEVDF Algorithm | Eligibility and deadline scheduling | 300 |
| PELT Load Tracking | Geometric decay metrics | 250 |
| NUMA Awareness | Cross-node migration policies | 200 |
| LLC-Aware Scheduling | Cache-conscious placement | 150 |
| P/E Core Support | Hybrid architecture handling | 200 |
| **Process Stickiness** | **Thread group cache locality** | **300** |
| Multi-Tier Priority | 7-tier classification system | 350 |
| Load Balancing | Pick-2, idle, periodic balancing | 400 |
| **Performance Optimizations** | **Zero-cycle hot path tricks** | **500** |
| Cgroup Control | Hierarchical resource management | 250 |
| Utilization Clamping | uclamp_min/max implementation | 150 |
| CPU Frequency Scaling | schedutil integration | 150 |
| Interactive Detection | Automatic task classification | 200 |
| Data Structures | Complete BPF map definitions | 200 |
| AI Model Variants | Naming conventions per agent | 100 |
| Testing & Validation | Functional tests, benchmarks | 300 |

### 3. Performance Optimizations Included

- ✅ O(1) idle CPU search (TZCNT/CTZ instruction)
- ✅ Pre-computed math on cold path
- ✅ Timestamp caching (scx_bpf_now)
- ✅ Cache-line alignment (64-byte)
- ✅ Branchless conditionals
- ✅ Division-free arithmetic
- ✅ Direct dispatch bypass
- ✅ Per-CPU statistics (no atomics)
- ✅ Lazy updates
- ✅ Bitfield packing

### 4. Complete Topology Support

- ✅ LLC (Last-Level Cache) domains
- ✅ NUMA node detection and balancing
- ✅ P/E core classification (big.LITTLE)
- ✅ SMT (hyperthreading) awareness
- ✅ **Thread group stickiness** (keep threads in same LLC)
- ✅ **Cache warmth tracking** (L1/L2/L3 decay times)
- ✅ **Migration cost awareness**

## 🔧 Agent-Specific Variants

### Why Multiple Agents?

Different AI agents can generate the same scheduler with different coding styles:
- **Claude**: Clean, well-documented code
- **Gemini**: Google-style conventions
- **Codex**: GitHub-style patterns
- **ChatGPT**: OpenAI best practices
- **LLaMA**: Open-source conventions

### Naming Convention

Each agent generates a scheduler with agent-specific naming:

**For Claude** (`scx_claude`):
```rust
// Rust structs
pub struct ClaudeScheduler { ... }
pub struct ClaudeConfig { ... }

// BPF structs
struct claude_task_ctx { ... }
struct claude_cpu_ctx { ... }

// BPF functions
s32 BPF_STRUCT_OPS(claude_select_cpu, ...) { ... }
void BPF_STRUCT_OPS(claude_enqueue, ...) { ... }

// Scheduler ops
struct sched_ext_ops claude_ops = {
    .name = "claude",
    // ...
};
```

**For Gemini** (`scx_gemini`):
```rust
// Same structure, different names
pub struct GeminiScheduler { ... }
struct gemini_task_ctx { ... }
s32 BPF_STRUCT_OPS(gemini_select_cpu, ...) { ... }

struct sched_ext_ops gemini_ops = {
    .name = "gemini",
    // ...
};
```

**Implementation is IDENTICAL** - only names differ!

## 📊 What Gets Generated

When an AI processes `prompt_{agent}.md`, it will create:

```
scx_claude/                      # (or scx_gemini, scx_codex, etc.)
├── Cargo.toml                   # Rust build configuration
├── README.md                    # Scheduler documentation
├── src/
│   ├── main.rs                  # Userspace component (Rust)
│   │   ├── Topology detection
│   │   ├── Domain management
│   │   ├── Load balancer (runs every 100ms-2s)
│   │   ├── Statistics aggregation
│   │   └── TUI (Terminal UI)
│   ├── stats.rs                 # Statistics utilities
│   ├── tui.rs                   # Real-time monitoring UI
│   └── bpf/
│       ├── claude.bpf.c         # BPF scheduler (kernel component)
│       │   ├── select_cpu()     # CPU selection (~20-40 cycles)
│       │   ├── enqueue()        # Task queueing (~5-10 cycles)
│       │   ├── dispatch()       # Task selection (~10-30 cycles)
│       │   ├── running()        # Task start tracking
│       │   ├── stopping()       # Task stop (COLD PATH - expensive OK)
│       │   └── 15+ other callbacks
│       └── intf.h               # Shared interface definitions
└── .gitignore
```

## 🎯 Expected Performance

Schedulers generated from these prompts should achieve:

| Metric | Target | Baseline | Best (scx_cake) |
|--------|--------|----------|-----------------|
| **Scheduler Latency** | < 150 cycles | ~470 cycles | ~80-140 cycles |
| **Direct Dispatch Rate** | > 85% | ~60% | ~91% |
| **Average Wait Time** | < 5µs | ~20µs | ~2µs |
| **Context Switch Overhead** | < 2µs | ~5µs | ~1.5µs |
| **Interactive FPS (1% low)** | > 90% avg | N/A | 233 FPS |
| **Throughput vs CFS** | Within 5% | N/A | ±3% |

## 🔬 Testing Your Generated Scheduler

### Basic Functionality

```bash
# Build
cd scx_claude
cargo build --release

# Load scheduler
sudo ./target/release/scx_claude --verbose

# Verify it's running
cat /sys/kernel/debug/sched/ext/root/ops
# Should show "claude"

# Run stress test
stress-ng --cpu 8 --timeout 60s

# Monitor performance
watch -n 1 './target/release/scx_claude --stats'
```

### Performance Benchmarks

```bash
# 1. Throughput test
sysbench cpu --threads=8 --time=60 run

# 2. Latency test (gaming)
mangohud glxgears

# 3. Load balancing
mpstat -P ALL 1 60

# 4. NUMA efficiency (if applicable)
numastat -p $(pgrep myapp)

# 5. Power consumption
sudo powertop
```

### Validation Checklist

- [ ] Scheduler loads without errors
- [ ] All CPUs are utilized
- [ ] Load balancing works (check with mpstat)
- [ ] Interactive tasks get low latency
- [ ] No kernel warnings in dmesg
- [ ] Performance within 5% of CFS
- [ ] NUMA tasks stay on local node
- [ ] P/E cores used appropriately
- [ ] Statistics show expected behavior

## 📊 Benchmarking

This project includes comprehensive benchmarking tools for evaluating and comparing scheduler performance.

### Quick Start

```bash
# Benchmark a single scheduler
sudo ./benchmark.sh ./scx_claude/target/release/scx_claude

# Compare multiple schedulers
sudo ./compare_schedulers.sh \
    ./scx_claude/target/release/scx_claude \
    ./scx_codex/target/release/scx_codex
```

### benchmark.sh - Single Scheduler Benchmarks

Runs a comprehensive benchmark suite for a single scheduler with `perf stat -ddd` for detailed hardware counters.

```bash
# Basic usage
sudo ./benchmark.sh <scheduler_binary> [output_dir]

# Example
sudo ./benchmark.sh ./scx_claude/target/release/scx_claude

# Custom durations
SCHBENCH_DURATION=60 STRESS_DURATION=60 sudo ./benchmark.sh ./scx_claude/target/release/scx_claude
```

**Benchmark Categories:**

| Category | Tests | What It Measures |
|----------|-------|------------------|
| **schbench** | basic, oversubscribed, light, messages | Scheduler latency under various loads |
| **CPU Throughput** | cpu-all, int64, double, matrixprod | Raw compute performance |
| **Cache** | cache, cacheline, stream, l1cache | Cache efficiency and memory bandwidth |
| **Context Switch** | context, yield, switch | Context switch overhead |
| **Load Balancing** | fork, clone, spawn, mixed | Task distribution and migration |
| **Affinity** | affinity, pinned, numa | CPU affinity handling |
| **Scheduling** | schedpolicy, nice, cyclic | Priority and policy handling |
| **IPC** | pipe, mq, sem, futex | Inter-process communication |
| **Real-world** | sock, bsearch, exec, timer | Simulated application patterns |

**Output Structure:**
```
benchmark_results/scx_claude_20240115_143022/
├── system_info.txt          # CPU, kernel, date
├── scheduler.log            # Scheduler stdout/stderr
├── summary.txt              # Human-readable summary
├── schbench/
│   ├── basic.out            # schbench output
│   ├── basic.perf           # perf stat counters
│   ├── oversubscribed.out
│   └── ...
└── stress-ng/
    ├── cpu/
    │   ├── cpu-all.out
    │   ├── cpu-all.perf
    │   └── ...
    ├── cache/
    ├── context/
    ├── loadbalance/
    ├── affinity/
    ├── sched/
    ├── ipc/
    └── realworld/
```

### compare_schedulers.sh - Multi-Scheduler Comparison

Runs benchmarks multiple times for each scheduler and provides statistical analysis.

```bash
# Basic comparison (3 runs each)
sudo ./compare_schedulers.sh \
    ./scx_claude/target/release/scx_claude \
    ./scx_codex/target/release/scx_codex

# 5 runs with baseline for relative comparison
sudo ./compare_schedulers.sh -n 5 -b scx_claude \
    ./scx_claude/target/release/scx_claude \
    ./scx_codex/target/release/scx_codex

# All options
sudo ./compare_schedulers.sh \
    -n 5 \                    # Number of runs per scheduler
    -o ./my_results \         # Output directory
    -b scx_claude \           # Baseline scheduler for relative %
    ./scx_*/target/release/*  # Schedulers to compare
```

**Options:**

| Option | Description |
|--------|-------------|
| `-n, --runs NUM` | Number of runs per scheduler (default: 3) |
| `-o, --output DIR` | Output directory |
| `-b, --baseline NAME` | Baseline scheduler for relative comparison |

**Output Files:**

```
comparison_results/20240115_143022/
├── config.txt               # Test configuration
├── comparison_report.txt    # Human-readable comparison
├── comparison.csv           # CSV for spreadsheets/analysis
├── scx_claude/
│   ├── aggregated.txt       # Statistical summary
│   ├── run_1/               # First run results
│   ├── run_2/               # Second run results
│   └── run_3/               # Third run results
└── scx_codex/
    ├── aggregated.txt
    └── ...
```

**Example Report Output:**

```
========================================
Scheduler Comparison Report
========================================

schbench 99th Percentile Latency (lower is better)
========================================
Scheduler                      basic   oversubscribed    light    messages
=================================================================================
scx_claude                     142.3          312.5     98.2       287.1
scx_codex                      156.8          298.3    112.4       301.2

stress-ng Throughput Comparison (higher is better)
========================================
Scheduler                    cpu-all   context    cache     fork   affinity
=================================================================================
scx_claude                   125432     89234    45123    12543      8934
scx_codex                    121098     92341    43982    11982      9123

Relative Performance vs scx_claude
========================================
--- scx_codex vs scx_claude ---

  schbench basic          : +10.2%   (worse latency)
  schbench oversubscribed : -4.5%    (better latency)
  stress-ng cpu-all       : -3.5%    (lower throughput)
  stress-ng context       : +3.5%    (higher throughput)
```

### Environment Variables

Both scripts support these environment variables:

| Variable | Default | Description |
|----------|---------|-------------|
| `SCHBENCH_DURATION` | 30 | Duration for schbench tests (seconds) |
| `STRESS_DURATION` | 30 | Duration for stress-ng tests (seconds) |
| `NUM_RUNS` | 3 | Number of runs for comparison script |

### Interpreting Results

**schbench Latency:**
- Lower is better
- 99th percentile most important for interactive workloads
- Target: <200µs for interactive, <500µs for throughput

**stress-ng Throughput:**
- Higher bogo ops/s is better
- Compare relative performance, not absolute numbers
- Context switch tests most relevant for scheduler overhead

**Perf Counters:**
- `context-switches`: Lower is better (less overhead)
- `cpu-migrations`: Lower is better (better affinity)
- `cache-misses`: Lower is better (better locality)
- `instructions/cycle`: Higher is better (CPU efficiency)

## 🐛 Troubleshooting

### Common Issues

**Issue 1: Scheduler won't load**
```bash
# Check kernel config
grep CONFIG_SCHED_CLASS_EXT /boot/config-$(uname -r)
# Should be =y

# Check BPF support
grep CONFIG_BPF /boot/config-$(uname -r)
# Should be =y
```

**Issue 2: Build fails**
```bash
# Install dependencies
sudo apt install clang llvm libbpf-dev

# Update Rust
rustup update

# Clean build
cargo clean && cargo build --release
```

**Issue 3: Poor performance**
```bash
# Check scheduler stats
./target/release/scx_claude --stats

# Look for:
# - High wait times (> 10µs)
# - Low direct dispatch rate (< 70%)
# - Excessive migrations
```

**Issue 4: High CPU overhead**
```bash
# Reduce stats interval
scx_claude --stats-interval 5000  # 5 seconds

# Disable verbose logging
scx_claude  # without --verbose

# Check for excessive BPF map operations
sudo bpftool map list
```

## 📚 Additional Resources

### Kernel Documentation
- `~/local/linux/Documentation/scheduler/`
- `~/local/linux/kernel/sched/fair.c` - EEVDF implementation
- `~/local/linux/kernel/sched/pelt.c` - PELT algorithm

### sched_ext Schedulers
- `~/scx/scheds/rust/scx_rusty/` - Multi-domain load balancing
- `~/scx/scheds/rust/scx_lavd/` - Latency-critical scheduling
- `~/scx/scheds/rust/scx_p2dq/` - Pick-2 with LLC/NUMA
- `~/scx_cake/` - Ultimate performance optimizations

### Reference Implementations

**Study these for examples**:
- **scx_cake**: Performance optimizations (zero-cycle hot path)
- **scx_rusty**: Load balancing and domain management
- **scx_lavd**: P/E core support and latency scoring
- **scx_p2dq**: LLC/NUMA awareness and Pick-2 algorithm
- **scx_layered**: Process/thread stickiness and layers
- **scx_bpfland**: Interactive task detection

## 🤝 Contributing

To improve the bootstrap system or prompts:

1. **Enhance bootstrap.lol**: Add more analysis requirements
2. **Update prompt.md**: Add new kernel features or optimizations
3. **Create new variants**: Add support for more AI agents
4. **Share results**: Report performance metrics from generated schedulers

## 📄 License

This project follows the same license as the Linux kernel and sched_ext:
- Kernel components: GPL-2.0
- Userspace components: GPL-2.0 or compatible

## 🎓 Learning Path

**Beginner**: Start with prompt.md
1. Read "Overview and Purpose"
2. Study "Scheduler Architecture Blueprint"
3. Understand "Complete Callback Implementation"

**Intermediate**: Dive into specifics
1. Study "EEVDF-Inspired Scheduling Algorithm"
2. Learn "PELT-Equivalent Load Tracking"
3. Understand "Performance Optimizations"

**Advanced**: Full implementation
1. Use full prompt with AI agent
2. Generate complete scheduler
3. Optimize and tune for your workload
4. Contribute improvements back

## ⚡ Quick Reference

### Generate Prompt for Claude
```bash
# Method 1: Generate from bootstrap
# Open bootstrap.lol in Claude Code and ask:
# "Generate prompt_claude.md following these instructions"
```

### Use Prompt with AI
```bash
# Copy prompt contents
cat prompt_claude.md

# Paste into AI chat with:
# "Implement the scheduler described in this prompt.
#  Create a complete sched_ext scheduler named scx_claude
#  following all specifications, optimizations, and best practices."
```

### Build Generated Scheduler
```bash
cd scx_claude
cargo build --release
sudo ./target/release/scx_claude
```

---

## 📞 Support

For issues with:
- **Bootstrap system**: Check bootstrap.lol syntax
- **Generated prompts**: Verify kernel source paths
- **Scheduler implementation**: Review AI output for completeness
- **Performance**: Compare against reference implementations

**Note**: This is a prompt generation system. The actual scheduler implementation comes from the AI agent processing the prompt!

---

**Happy Scheduling! 🚀**
