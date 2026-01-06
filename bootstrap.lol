# Bootstrap Prompt Generator for sched_ext Schedulers
#
# This file instructs an AI to generate a comprehensive prompt file (prompt_{agent}.md)
# for creating an "ultimate" sched_ext scheduler. The generated prompt should enable
# any AI agent to implement a production-quality scheduler with full kernel feature parity.

================================================================================
GOAL
================================================================================

Generate a prompt_{agent}.md file that instructs an AI to build a sched_ext scheduler
that unifies all major Linux kernel scheduler capabilities with the best optimizations
from existing sched_ext implementations. The result must deliver:

- CFS/EEVDF feature parity (vruntime, vlag, deadlines, fairness)
- PELT-equivalent load tracking (32ms halflife, exponential decay)
- Full topology awareness (LLC, NUMA, SMT, P/E cores)
- scx_layered-level process/thread stickiness for cache locality
- scx_p2dq-level load balancing (pick-2, domain-based)
- scx_cake-level hot-path efficiency (target: <150 cycles, baseline 80-140)

================================================================================
SOURCE MATERIAL (deps/ directory)
================================================================================

All reference material is in the deps/ directory. Analyze these thoroughly:

1. deps/linux/ - Linux Kernel Source (shallow clone)
   Repository: https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git

   Scheduler Core Files:
   - kernel/sched/fair.c      : EEVDF algorithm, pick_eevdf(), place_entity(), vruntime
   - kernel/sched/pelt.c      : PELT load tracking, exponential decay, util_avg/load_avg
   - kernel/sched/pelt.h      : PELT helpers, decay constants, PELT_MIN_DIVIDER
   - kernel/sched/topology.c  : CPU topology detection, domain construction
   - kernel/sched/core.c      : Core scheduler infrastructure, context switching
   - kernel/sched/sched.h     : Internal headers, struct definitions
   - kernel/sched/features.h  : Scheduler feature flags

   Documentation:
   - Documentation/scheduler/sched-eevdf.rst       : EEVDF algorithm explanation
   - Documentation/scheduler/sched-util-clamp.rst  : uclamp_min/max semantics
   - Documentation/scheduler/sched-design-CFS.rst  : CFS design philosophy
   - Documentation/scheduler/sched-energy.rst      : Energy-aware scheduling
   - Documentation/admin-guide/pm/cpufreq.rst      : CPU frequency scaling

2. deps/scx/ - sched-ext/scx Reference Schedulers
   Repository: https://github.com/sched-ext/scx.git

   Key schedulers to analyze in scheds/rust/:
   - scx_layered  : Process/thread stickiness, LLC affinity, layer-based policies
   - scx_rusty    : Multi-domain load balancing, domain construction
   - scx_lavd     : P/E core support, latency scoring, LAVD algorithm
   - scx_p2dq     : LLC/NUMA awareness, pick-2 algorithm, domain-based DSQs
   - scx_bpfland  : Interactive task detection, latency-sensitive scheduling
   - scx_beerland : Advanced scheduling heuristics, performance tuning
   - scx_cosmos   : Comprehensive scheduling approach, multi-policy support
   - scx_rlfifo   : Basic FIFO example (good for understanding callbacks)
   - scx_rustland : Rust-userspace patterns, BPF↔Rust communication
   - scx_flash    : Flash-based scheduling approach
   - scx_tickless : Tickless operation patterns

   Also review:
   - Root README.md and developer documentation
   - scheds/include/ for shared headers
   - rust/scx_utils/ for Rust utilities

3. deps/scx_cake/ - Performance Optimization Reference
   Repository: https://github.com/RitzDaCat/scx_cake.git

   Key documentation:
   - README.md              : Overview and design goals
   - docs/Optimizations.md  : Zero-cycle hot path techniques
   - docs/cycles.md         : Cycle count analysis and optimization
   - docs/opus_optimization.md : Additional optimization strategies

   Focus: How scx_cake achieves 80-140 cycle hot path (vs 470 baseline)

================================================================================
PERFORMANCE TARGETS
================================================================================

The generated prompt must specify these concrete performance requirements:

Hot Path Performance (select_cpu → enqueue → dispatch):
- Target: <150 cycles total
- Baseline comparison: CFS ~470 cycles
- Best achievable: scx_cake 80-140 cycles
- Breakdown targets:
  - select_cpu: 20-40 cycles
  - enqueue: 5-10 cycles
  - dispatch: 10-30 cycles

Success Metrics:
- Direct dispatch success rate: >85% (bypass DSQ when idle CPU available)
- Scheduler overhead: <1% of single CPU core
- Context switch latency: <2µs
- Average wait time: <5µs
- Throughput vs CFS: Within 5% under saturation
- Interactive latency (1% low FPS): Maintain >90% of average

================================================================================
ARCHITECTURE REQUIREMENTS
================================================================================

Specify a hybrid BPF + Rust architecture:

BPF Component (hot path - cycle-critical):
- All sched_ext callbacks: select_cpu, enqueue, dispatch, running, stopping, tick
- Cgroup hooks: cgroup_init, cgroup_exit, cgroup_move
- CPU lifecycle: cpu_online, cpu_offline
- **ALL load balancing logic** - Load balancing MUST be in BPF, not userspace
- Data structures: task_ctx, cpu_ctx, domain tables, idle masks
- Target: O(1) operations, no loops, branchless where possible

Rust Userspace Component (cold path - can be expensive):
- Topology discovery and domain construction
- Configuration parsing (TOML/YAML)
- Statistics aggregation and telemetry
- Power-management integration
- CLI interface (no TUI - keep it simple)
- **NO load balancing** - All load balancing must be in BPF
- **NO TUI** - Do not generate a Terminal User Interface

Communication:
- BPF maps (hash, array, per-CPU arrays)
- Perf ring buffers for telemetry
- **NO BPF arenas** (explicitly forbidden - causes stability issues)

================================================================================
REQUIRED PROMPT SECTIONS
================================================================================

Each prompt_{agent}.md must include these sections (adapt depth per model):

1. GOAL AND PERFORMANCE TARGETS
   - Clear objective statement
   - Specific cycle counts and metrics (from above)
   - Baseline comparisons

2. SOURCE MATERIAL REFERENCES
   - Complete deps/ paths
   - Which files to study and why
   - Key functions to understand

3. ARCHITECTURE BLUEPRINT
   - BPF vs Rust responsibility split
   - Hot path boundaries (cycle budgets per callback)
   - Data structure specifications (64-byte aligned)
   - Communication patterns

4. COMPLETE CALLBACK IMPLEMENTATION
   - All 20+ sched_ext callbacks with behavior specs
   - Cycle budget per callback
   - EEVDF algorithm details (vruntime, vlag, deadline formulas)
   - PELT implementation (decay math, util_est, load tracking)

5. TOPOLOGY INTEGRATION
   - LLC/NUMA/SMT/P-E core detection
   - Domain construction algorithm
   - Per-domain DSQ setup
   - Bitmask management
   - **Cache size and latency awareness** (see below)

   CACHE ARCHITECTURE AWARENESS:
   Different CPUs have vastly different cache characteristics that affect
   optimal scheduling decisions. The scheduler should detect and adapt to:

   Cache Size Variations:
   - Standard desktop: 32MB L3 (Intel 12th-14th gen, AMD Zen 3/4)
   - AMD X3D (3D V-Cache): 96-128MB L3 (5800X3D, 7800X3D, 9800X3D, 9950X3D)
   - Server/HEDT: 64-256MB L3 (Threadripper, EPYC, Xeon)
   - Mobile/embedded: 8-16MB L3

   Cache Latency Characteristics:
   - L1: ~4 cycles (~1ns)
   - L2: ~12-14 cycles (~4ns)
   - L3: ~40-80 cycles (~12-25ns) - varies significantly by arch
   - AMD X3D L3: Higher latency (~15-20% slower) but much larger
   - Cross-CCD L3: Additional ~10-20ns on AMD chiplet designs
   - RAM: ~80-120ns

   Detection Methods (from sysfs):
   - /sys/devices/system/cpu/cpu*/cache/index*/size
   - /sys/devices/system/cpu/cpu*/cache/index*/level
   - /sys/devices/system/cpu/cpu*/cache/index*/shared_cpu_list
   - CPUID for detailed cache characteristics

   Scheduling Implications:
   - Larger L3 → longer cache warmth thresholds (tasks stay "hot" longer)
   - AMD X3D: Extend hot threshold from 5ms to 15-20ms due to 3x cache
   - Cross-CCD migrations more expensive on AMD chiplet designs
   - Intel monolithic vs AMD chiplet: different migration costs

   LLC DSQ SHARDING FOR LARGE SYSTEMS:
   On systems with many cores per LLC (e.g., 16+ cores sharing L3), a single
   DSQ per LLC can become a lock contention bottleneck. Consider sharding:

   When to Shard:
   - Systems with >12-16 cores per LLC
   - High-throughput workloads with frequent enqueue/dispatch
   - Server CPUs (EPYC, Xeon) with large core counts per LLC
   - Observed symptoms: high dispatch latency, spinlock contention in perf

   Sharding Strategies:
   - 2-4 DSQs per LLC (shard by cpu_id % num_shards)
   - Power-of-2 sharding for fast modulo (use bitwise AND)
   - Each shard handles a subset of CPUs within the LLC
   - Dispatch checks local shard first, then steals from sibling shards

   Implementation:
   ```c
   // Instead of: dsq_id = llc_id
   // Use: dsq_id = (llc_id * NUM_SHARDS) + (cpu_id % NUM_SHARDS)
   #define LLC_SHARDS 4  // Adjust based on cores-per-LLC
   #define DSQ_ID(llc, cpu) ((llc) * LLC_SHARDS + ((cpu) & (LLC_SHARDS - 1)))
   ```

   Configuration:
   - LLC shard count MUST be configurable via CLI flag (e.g., --llc-shards=N)
   - Default: auto-detect based on cores-per-LLC (1 if ≤12, 2 if ≤24, 4 if >24)
   - Allow --llc-shards=1 to disable sharding entirely
   - Include in TOML config: `llc_shards = 4`

   Trade-offs:
   - More shards = less contention but more stealing overhead
   - Fewer shards = simpler but may bottleneck on large systems
   - Start with 2-4 shards, profile to tune

6. PROCESS/THREAD STICKINESS
   - Cache locality heuristics (adaptive thresholds based on cache size)
   - TGID-based LLC affinity
   - Migration cost awareness
   - Wait budget tracking

   ADAPTIVE CACHE WARMTH THRESHOLDS:
   Instead of fixed thresholds, adapt based on detected cache size:

   Standard L3 (≤32MB):
   - Hot: 5ms (task likely still in L1/L2)
   - Warm: 20ms (task likely still in L3)
   - Cold: >20ms (task evicted, migration is cheap)

   Large L3 / AMD X3D (64-128MB):
   - Hot: 15ms (3x cache = 3x longer residency)
   - Warm: 50ms (much larger working sets fit)
   - Cold: >50ms (still may have partial cache residency)

   Server/HEDT (>128MB):
   - Hot: 20ms
   - Warm: 100ms
   - Cold: >100ms

   Cross-CCD/Cross-Die Considerations (AMD chiplet, Intel mesh):
   - Additional 2-3x penalty for cross-CCD migrations
   - Prefer same-CCD scheduling even if slightly imbalanced
   - Track per-task CCD affinity separately from LLC affinity

7. LOAD BALANCING ALGORITHMS
   - Pick-2 random sampling
   - Domain-based hierarchical balancing
   - Idle balancing with TZCNT
   - Migration cost model

8. PERFORMANCE OPTIMIZATIONS
   Require these specific optimizations:
   - O(1) idle CPU search (TZCNT/CTZ instruction)
   - Precomputed math on cold path (stopping callback)
   - Timestamp caching (scx_bpf_now())
   - Cache-line alignment (64-byte structs)
   - Branchless conditionals where possible
   - Division-free arithmetic (multiply by reciprocal)
   - Direct dispatch bypass
   - Per-CPU statistics (no atomics on hot path)
   - Lazy updates (batch in stopping)
   - Bitfield packing for flags

9. CGROUP AND UCLAMP
   - CPU bandwidth throttling (cpu.cfs_quota_us semantics)
   - Hierarchical resource control
   - uclamp_min/max propagation
   - Per-cgroup accounting

10. CONFIGURATION SCHEMA
    - TOML or YAML format
    - Tunable parameters with defaults
    - Layer definitions (like scx_layered)
    - Performance tuning knobs

11. TESTING AND VALIDATION
    Workloads:
    - schbench: Latency under load
    - hackbench: Context switch performance
    - stress-ng --class sched: Saturation behavior
    - sysbench cpu: Throughput comparison
    - cyclictest: Real-time latency

    Metrics to collect:
    - Scheduler overhead (perf counters)
    - Direct dispatch rate
    - Context switch latency
    - LLC miss rate
    - Migration frequency

    Success criteria:
    - No kernel warnings in dmesg
    - Performance within 5% of CFS
    - All topology features working

12. DELIVERABLES STRUCTURE
    ```
    scx_{agent}/
    ├── Cargo.toml
    ├── README.md
    ├── build.rs
    ├── src/
    │   ├── main.rs      # Userspace controller (CLI only, no TUI)
    │   ├── stats.rs     # Statistics module
    │   └── bpf/
    │       ├── {agent}.bpf.c  # BPF scheduler
    │       └── intf.h         # Shared interface
    └── configs/
        └── default.toml
    ```

================================================================================
FEATURE REQUIREMENTS MATRIX
================================================================================

**CRITICAL: ALL FEATURES ENABLED BY DEFAULT**

The generated scheduler MUST have all features enabled by default with no
configuration required. Users should be able to run the scheduler immediately
without any flags or config files. The scheduler should:

- Auto-detect topology (LLC, NUMA, SMT, P/E cores) and configure appropriately
- Enable all scheduling features by default (EEVDF, PELT, stickiness, etc.)
- Use sensible defaults for all tuning parameters
- Work out-of-the-box on any sched_ext-enabled kernel

Optional CLI flags may be provided to DISABLE features or tune parameters,
but the default behavior must be "all features on, fully automatic."

REQUIRED (Must Implement - ALL ENABLED BY DEFAULT):
- EEVDF scheduling (vruntime, vlag, deadlines, eligibility)
- PELT load tracking (32ms halflife, decay, util_est)
- LLC-aware scheduling with domain construction
- NUMA awareness and locality preference
- P/E core support (big.LITTLE, Intel hybrid)
- Process/thread stickiness (cache locality via TGID)
- **Cache size detection and adaptive thresholds** (AMD X3D, etc.)
- Direct dispatch optimization (bypass DSQ when possible)
- Cgroup CPU bandwidth control
- Utilization clamping (uclamp_min/max)
- CPU hotplug handling (online/offline)
- SMT awareness (avoid stacking latency tasks on siblings)
- CCD/chiplet awareness for AMD multi-die CPUs
- Interactive task detection heuristics
- Power-aware scheduling (energy efficiency)

OPTIONAL (Nice to Have):
- CPU frequency scaling integration (schedutil hints)
- Multi-tier priority system (minimum 7 tiers like scx_cake)

EXCLUDED (Do Not Implement):
- BPF arenas (explicitly forbidden - stability issues)
- ATQs (Asynchronous Task Queues) - Skip entirely for now
- Features requiring kernel source modifications
- Userspace load balancing (all load balancing MUST be in BPF)
- TUI (Terminal User Interface) - CLI only, keep it simple
- Real-time task integration
- Core scheduling cookie support
- Complex configuration requirements - must work out-of-the-box

================================================================================
MODEL-SPECIFIC CUSTOMIZATION
================================================================================

Tailor prompt style per AI model while keeping implementation identical:

For each model consider the following:
- Verbose explanations with educational depth
- Extensive BPF and Rust code examples with comments
- Algorithm walkthroughs from first principles
- Consider adaptive/ML-inspired heuristics (deterministic on hot path)
- Mathematical derivations for EEVDF/PELT
- Emphasis on verification and testing
- Length: 4,000-15,000 lines


================================================================================
NAMING CONVENTIONS
================================================================================

Each agent generates a scheduler with agent-specific naming:

For Claude (scx_claude):
- Rust: ClaudeScheduler, ClaudeConfig, ClaudeStats
- BPF: struct claude_task_ctx, struct claude_cpu_ctx
- Ops: claude_select_cpu, claude_enqueue, claude_dispatch
- Name: .name = "claude"

For Codex (scx_codex):
- Rust: CodexScheduler, CodexConfig, CodexStats
- BPF: struct codex_task_ctx, struct codex_cpu_ctx
- Ops: codex_select_cpu, codex_enqueue, codex_dispatch
- Name: .name = "codex"

(Same pattern for gemini, chatgpt, llama, etc.)

Implementation is IDENTICAL - only names differ!

================================================================================
CODE EXAMPLE REQUIREMENTS
================================================================================

The generated prompt should include extensive code examples:

1. Complete data structure definitions with all fields
2. Full callback implementations (not just signatures)
3. EEVDF math with actual formulas and code
4. PELT update functions with decay calculation
5. Topology detection code from sysfs
6. Load balancing algorithm implementation
7. Performance optimization patterns (branchless, TZCNT, etc.)
8. Example configuration file
9. Build commands and integration steps

Reference deps/scx_cake/docs/ for optimization code patterns.

================================================================================
ITERATIVE DEVELOPMENT AND BENCHMARKING
================================================================================

The AI MUST follow an iterative build-test-fix workflow when generating the
scheduler. Do not generate all code at once and hope it works. Instead:

BUILD → TEST → FIX ITERATION LOOP:

1. INITIAL BUILD
   After generating the initial scheduler code:
   ```bash
   cd scx_{agent}
   cargo build --release 2>&1 | head -100
   ```

   Common build issues to watch for:
   - Missing BPF helper declarations (check deps/scx/rust/scx_utils/)
   - Undefined struct fields (ensure intf.h matches BPF code)
   - Rust-BPF interface mismatches (skel bindings)
   - libbpf-cargo version incompatibilities

2. CODE QUALITY CHECKS
   After initial build succeeds, run formatting and linting:
   ```bash
   # Format all Rust code
   cargo fmt

   # Run clippy for lints and warnings
   cargo clippy --release -- -D warnings
   ```

   Fix any clippy warnings before proceeding. Common issues:
   - Unused imports or variables
   - Redundant clones or borrows
   - Non-idiomatic patterns (use `if let` instead of match, etc.)
   - Missing documentation on public items

3. FIX BUILD ERRORS ITERATIVELY
   - Address ONE category of errors at a time
   - Re-run `cargo build --release` after each fix
   - Run `cargo fmt` and `cargo clippy` after fixes
   - Continue until clean build with no warnings
   - Check for BPF verifier compatibility (no unbounded loops, etc.)

4. BASIC FUNCTIONALITY TEST
   Once it builds, verify basic operation:
   ```bash
   # Load the scheduler (requires root and sched_ext kernel >=6.12)
   sudo ./target/release/scx_{agent} --verbose &
   SCHED_PID=$!

   # Verify it loaded
   cat /sys/kernel/sched_ext/root/ops  # Should show "{agent}"

   # Quick sanity test - system should remain responsive
   ls /tmp
   echo "System responsive"

   # Check for kernel warnings
   dmesg | tail -20 | grep -i -E "(warn|error|bug|panic)"

   # Stop the scheduler
   sudo kill $SCHED_PID
   ```

5. BENCHMARK SUITE
   Run the full benchmark suite after basic functionality works:

   **Quick Benchmarks (run during development iteration):**
   ```bash
   # Context switch latency - primary metric
   hackbench -g 4 -l 1000

   # Scheduler latency under load
   schbench -m 2 -t 4 -r 30

   # Basic CPU stress
   stress-ng --cpu 4 --timeout 10s --metrics-brief
   ```

   **Full Benchmarks (run before declaring success):**
   ```bash
   # Comprehensive scheduler stress
   stress-ng --class sched --timeout 60s --metrics-brief

   # Extended latency test
   schbench -m 4 -t 8 -r 60

   # Heavy context switching
   hackbench -g 8 -l 5000

   # Mixed CPU workload
   sysbench cpu --threads=8 --time=30 run

   # Real-time latency (if cyclictest available)
   sudo cyclictest -p 80 -t 4 -n -l 10000
   ```

6. PERFORMANCE PROFILING
   If benchmarks show poor performance, profile the hot path:
   ```bash
   # Count scheduler cycles
   sudo perf stat -e cycles,instructions,cache-misses \
     -p $(pgrep scx_{agent}) -- sleep 5

   # BPF program statistics
   sudo bpftool prog show | grep {agent}

   # Trace scheduler callbacks
   sudo bpftrace -e 'kprobe:scx_bpf_dispatch { @dispatch = count(); }'
   ```

7. COMPARE AGAINST BASELINE
   Always compare against the default kernel scheduler:
   ```bash
   # Run benchmark WITHOUT custom scheduler (CFS baseline)
   hackbench -g 4 -l 1000
   schbench -m 2 -t 4 -r 30

   # Then WITH custom scheduler
   sudo ./target/release/scx_{agent} &
   hackbench -g 4 -l 1000
   schbench -m 2 -t 4 -r 30
   sudo kill $(pgrep scx_{agent})
   ```

   Target: Within 5% of CFS throughput, improved latency consistency.

8. DEBUGGING FAILURES
   If the scheduler crashes or causes system instability:
   ```bash
   # Check kernel messages
   dmesg | tail -50

   # Look for BPF verifier errors
   dmesg | grep -i bpf

   # Check scheduler exit reason
   cat /sys/kernel/sched_ext/root/enable  # 0 if crashed

   # Verbose mode for detailed logging
   sudo ./target/release/scx_{agent} --verbose 2>&1 | tee debug.log
   ```

9. ITERATION CHECKLIST
   Before considering the scheduler complete, verify:

   [ ] Clean build with `cargo build --release` (no warnings)
   [ ] Code formatted with `cargo fmt` (no changes needed)
   [ ] No clippy warnings with `cargo clippy --release -- -D warnings`
   [ ] Scheduler loads successfully (`cat /sys/kernel/sched_ext/root/ops`)
   [ ] System remains responsive under load
   [ ] No kernel warnings in dmesg
   [ ] hackbench completes successfully
   [ ] schbench shows stable latencies
   [ ] stress-ng --class sched passes
   [ ] Performance within 5% of CFS baseline
   [ ] Scheduler can be cleanly unloaded (Ctrl+C or kill)
   [ ] Multiple load/unload cycles work without issues

COMMON ISSUES AND FIXES:

BPF Verifier Rejects Program:
- Check for unbounded loops (use bounded iteration or bpf_loop)
- Ensure all map accesses are bounds-checked
- Verify pointer arithmetic is safe
- Check stack usage (<512 bytes)

Scheduler Crashes on Load:
- Verify all required callbacks are implemented
- Check init() callback returns 0 on success
- Ensure map sizes match expected CPU/task counts

Poor Performance:
- Check direct dispatch rate (should be >85%)
- Profile hot path for expensive operations
- Verify O(1) idle CPU lookup (TZCNT)
- Check for unnecessary memory barriers

System Becomes Unresponsive:
- Check for deadlocks in dispatch logic
- Verify tasks are not starving
- Ensure idle CPUs are always found when available

================================================================================
OUTPUT INSTRUCTIONS
================================================================================

1. Thoroughly analyze all source material in deps/
2. Extract best practices from each scheduler
3. Synthesize into a unified design
4. Generate prompt_{agent}.md following the structure above
5. Adapt depth and style for the specific AI model
6. Ensure all performance targets and requirements are included
7. Include extensive code examples as specified

The generated prompt should be self-contained - an AI reading only that prompt
should be able to implement a complete, production-ready scheduler.
