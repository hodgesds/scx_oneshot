# Ultimate High-Performance sched_ext Scheduler Implementation Guide

## Table of Contents

1. [Overview and Purpose](#overview-and-purpose)
2. [Scheduler Architecture Blueprint](#scheduler-architecture-blueprint)
3. [Complete Callback Implementation Guide](#complete-callback-implementation-guide)
4. [Topology Detection and Management](#topology-detection-and-management)
5. [EEVDF-Inspired Scheduling Algorithm](#eevdf-inspired-scheduling-algorithm)
6. [PELT-Equivalent Load Tracking](#pelt-equivalent-load-tracking)
7. [NUMA Awareness Implementation](#numa-awareness-implementation)
8. [LLC-Aware Scheduling](#llc-aware-scheduling)
   - [LLC DSQ Sharding for Large Systems](#llc-dsq-sharding-for-large-systems)
9. [Big/Little (P/E Core) Support](#biglittle-pe-core-support)
10. [Process/Thread Stickiness and Cache Locality](#processthread-stickiness-and-cache-locality)
11. [Multi-Tier Priority System](#multi-tier-priority-system)
12. [Load Balancing Algorithms](#load-balancing-algorithms)
13. [Performance Optimizations - Zero Cycle Hot Path](#performance-optimizations---zero-cycle-hot-path)
14. [Cgroup CPU Control](#cgroup-cpu-control)
15. [Utilization Clamping (uclamp)](#utilization-clamping-uclamp)
16. [CPU Frequency Scaling Integration](#cpu-frequency-scaling-integration)
17. [Interactive Task Detection](#interactive-task-detection)
18. [Wake-up Optimizations](#wake-up-optimizations)
19. [Data Structures and Maps](#data-structures-and-maps)
20. [Statistics and Debugging](#statistics-and-debugging)
21. [Configuration Parameters](#configuration-parameters)
22. [Testing and Validation](#testing-and-validation)
    - [Iterative Development Workflow](#iterative-development-workflow)
23. [AI Model Variants](#ai-model-variants)
24. [Performance Optimization Checklist](#performance-optimization-checklist)
25. [Reference Files](#reference-files)

---

## Overview and Purpose

### Goal

Create the **ultimate high-performance sched_ext scheduler** that incorporates:
- **ALL major Linux kernel scheduler functionality** (EEVDF, PELT, NUMA, topology awareness, etc.)
- **Best performance optimizations** from existing sched_ext schedulers (scx_cake, scx_rusty, scx_lavd, scx_p2dq, scx_bpfland, scx_layered)
- **Full topology awareness**: LLC, NUMA, P/E cores (big.LITTLE), SMT
- **Process/thread stickiness** for optimal cache locality (inspired by scx_layered)
- **Zero-cycle hot path** optimizations (target: 80-140 CPU cycles per task, down from 470)
- **Production-ready** performance matching or exceeding CFS/EEVDF

### Design Philosophy

**All Features Enabled by Default**: The scheduler MUST work out-of-the-box with no configuration required. Auto-detect topology, enable all scheduling features, and use sensible defaults. Users should be able to run it immediately without flags or config files.

**Latency AND Throughput**: Balance low-latency interactive response with high-throughput batch processing.

**Topology-First**: Respect cache hierarchies (L1/L2/L3), NUMA boundaries, and heterogeneous cores.

**Work Conservation**: Never leave a CPU idle if there's work to do.

**Cache Warmth**: Keep processes/threads on the same CPUs and cache domains for maximum performance.

**Zero Overhead**: Scheduler overhead should be < 1% of total CPU time.

### Performance Targets

| Metric | Target | Baseline (Naive) | Best (scx_cake) |
|--------|--------|------------------|-----------------|
| **Scheduler Latency** | < 150 cycles | ~470 cycles | ~80-140 cycles |
| **Direct Dispatch Rate** | > 85% | ~60% | ~91% |
| **Average Wait Time** | < 5µs | ~20µs | ~2µs |
| **Context Switch Overhead** | < 2µs | ~5µs | ~1.5µs |
| **Load Balance Interval** | 100ms max | N/A | 2-100ms adaptive |

### Key Kernel Features to Implement

#### Core Scheduling (Required)
- ✅ EEVDF-style eligibility and deadline scheduling
- ✅ Virtual runtime (vruntime) tracking with weighted averaging
- ✅ Task priority and nice value handling
- ✅ Preemption mechanisms
- ✅ All sched_ext callbacks (20+ callbacks)

#### Topology Awareness (Required)
- ✅ LLC (Last Level Cache) topology detection and scheduling
- ✅ NUMA node awareness and balancing
- ✅ P/E core (big.LITTLE) detection and task placement
- ✅ SMT (hyperthreading) sibling awareness
- ✅ **Process/thread stickiness for cache locality**

#### Load Tracking (Required)
- ✅ PELT-equivalent geometric decay tracking
- ✅ Per-task and per-CPU utilization
- ✅ Load averaging and decay
- ✅ Utilization estimation (util_est)

#### Load Balancing (Required)
- ✅ Domain-based hierarchical balancing
- ✅ Idle balancing with direct dispatch
- ✅ Active balancing for misfit tasks
- ✅ Pick-2 random domain selection
- ✅ Migration cost awareness

#### Advanced Features (Required)
- ✅ Cgroup CPU control with bandwidth throttling
- ✅ Utilization clamping (uclamp_min/uclamp_max)
- ✅ CPU frequency scaling hints (schedutil integration)
- ✅ Interactive task detection and boosting
- ✅ Multi-tier priority queues

#### Features NOT Implemented (Per bootstrap.lol Requirements)
- ❌ **BPF arenas** (explicitly forbidden - stability issues)
- ❌ **ATQs** (Asynchronous Task Queues) - skip for now per bootstrap.lol
- ❌ **Userspace load balancing** - ALL load balancing MUST be in BPF
- ❌ **TUI** (Terminal User Interface) - CLI only, keep it simple
- ❌ Full energy-aware scheduling (EAS) - too complex for BPF
- ❌ DL servers for CFS tasks - requires kernel integration
- ❌ Core scheduling with cookies - partial support only
- ⚠️ Complete schedstats infrastructure - simplified version

### Architecture Overview

**Hybrid BPF + Rust Design** (best practice from scx_rusty, scx_lavd):

```
┌─────────────────────────────────────────────────────┐
│                  User Space (Rust)                   │
│  - Topology detection (LLC, NUMA, P/E cores)        │
│  - Domain management and load balancing             │
│  - Configuration and tuning                          │
│  - Statistics aggregation (CLI only, no TUI)        │
│  - Long-running balancer (runs every 100ms-2s)      │
└─────────────────┬───────────────────────────────────┘
                  │ BPF Maps
                  │ (bidirectional communication)
┌─────────────────▼───────────────────────────────────┐
│              Kernel Space (BPF/C)                    │
│  - Fast path: select_cpu(), enqueue(), dispatch()   │
│  - Vruntime/deadline tracking                       │
│  - Direct dispatch optimization                      │
│  - Per-task and per-CPU state management            │
│  - Hot path < 150 cycles per task                   │
└─────────────────────────────────────────────────────┘
```

**Data Flow**:
1. **Topology Detection** (userspace) → BPF maps → kernel
2. **Task Wake** → `select_cpu()` → find best CPU considering locality
3. **Task Enqueue** → `enqueue()` → assign to tier/queue
4. **Task Dispatch** → `dispatch()` → EEVDF selection
5. **Task Running** → `running()` → update stats
6. **Task Stopping** → `stopping()` → compute vruntime, update metrics
7. **Load Balancer** (userspace) → analyze domains → trigger migrations

---

## Scheduler Architecture Blueprint

### Hybrid Architecture: BPF + Rust

**Why Hybrid?**
- **BPF**: Fast hot path (wakeup, enqueue, dispatch) - runs in kernel context
- **Rust**: Complex algorithms (topology, balancing, tuning) - full language features
- **Best of Both**: Low latency + sophisticated policy

**Reference Implementations**:
- `scx_rusty`: Multi-domain load balancing in userspace
- `scx_lavd`: LAVD algorithm in BPF, topology in Rust
- `scx_p2dq`: Pick-2 balancing, comprehensive topology
- `scx_layered`: Layer configuration and migration in userspace

### Core Data Structures

#### Per-Task Context (BPF)

```c
struct task_ctx {
    // Scheduling metadata
    u64 vruntime;              // Virtual runtime (EEVDF)
    u64 deadline;              // Task deadline (EEVDF)
    u64 slice;                 // Allocated time slice
    s64 vlag;                  // Lag value (V - v_i)

    // Load tracking (PELT-equivalent)
    u64 sum_exec_runtime;      // Total execution time
    u64 last_update_time;      // Last PELT update timestamp
    u32 load_sum;              // Accumulated load
    u32 util_sum;              // Accumulated utilization
    u32 load_avg;              // Average load
    u32 util_avg;              // Average utilization
    u32 util_est;              // Estimated utilization

    // Tier/priority classification
    u8 tier;                   // Current tier (0-6)
    u8 next_tier;              // Pre-computed next tier
    u8 interactive;            // Interactive task flag
    u8 latency_critical;       // Latency-critical flag

    // Topology affinity
    s32 preferred_cpu;         // Last CPU (for stickiness)
    s32 preferred_llc;         // Preferred LLC domain
    s32 preferred_numa;        // Preferred NUMA node
    u32 cache_hot_ts;          // Timestamp for cache warmth

    // Thread group tracking (for stickiness)
    u32 tgid;                  // Thread group ID
    u32 thread_siblings;       // Count of siblings in same LLC

    // Interactive detection
    u32 voluntary_switches;    // Voluntary context switches
    u32 involuntary_switches;  // Involuntary context switches
    u64 avg_runtime_us;        // Average runtime per execution
    u16 sparse_score;          // Sparse flow score (0-100)

    // Frequency/performance hints
    u16 cpu_perf_target;       // CPU performance target (0-1024)

    // Utilization clamping
    u16 uclamp_min;            // Minimum utilization clamp
    u16 uclamp_max;            // Maximum utilization clamp

    // Starvation tracking
    u64 last_run_time;         // Last time task ran
    u32 wait_budget_violations; // Count of wait budget violations

    // Statistics
    u64 nr_migrations;         // Migration count
    u64 total_wait_time;       // Total wait time
    u64 total_run_time;        // Total run time
} __attribute__((aligned(64)));  // Cache-line aligned
```

#### Per-CPU Context (BPF)

```c
struct cpu_ctx {
    // Current state
    u32 cpu_id;
    u8 current_tier;           // Tier of currently running task
    u8 is_idle;                // CPU idle state
    u8 is_smt_sibling_busy;    // SMT sibling busy flag

    // Topology membership
    s32 llc_id;                // LLC domain ID
    s32 numa_id;               // NUMA node ID
    u8 core_type;              // 0=E-core, 1=P-core, 2=unknown
    u32 cpu_capacity;          // CPU capacity (1024 = full)

    // Load tracking
    u32 util_avg;              // CPU utilization average
    u32 load_avg;              // CPU load average
    u32 nr_running;            // Number of tasks running

    // PELT clock
    u64 clock_pelt;            // PELT clock for this CPU
    u64 clock_task;            // Task clock

    // Statistics
    u64 nr_dispatched;         // Total dispatches
    u64 nr_direct_dispatched;  // Direct dispatches
    u64 nr_migrations_in;      // Migrations to this CPU
    u64 nr_migrations_out;     // Migrations from this CPU
    u64 idle_time;             // Total idle time
} __attribute__((aligned(64)));
```

#### Domain Context (Userspace, shared via BPF maps)

```c
struct domain_ctx {
    u32 domain_id;
    u8 domain_type;            // LLC, NUMA, P-core, E-core

    // CPU membership
    u64 cpu_mask[MAX_CPUS/64]; // Bitmask of CPUs in domain
    u32 nr_cpus;               // Number of CPUs

    // Load metrics
    u64 total_load;            // Total domain load
    u64 total_util;            // Total domain utilization
    u32 nr_tasks;              // Tasks in domain
    u32 nr_running;            // Currently running tasks

    // Balancing state
    u64 last_balance_time;     // Last load balance timestamp
    u32 greedy_threshold;      // Cross-domain steal threshold
    u32 imbalance_count;       // Consecutive imbalance count

    // Migration tracking
    u64 nr_migrations_in;
    u64 nr_migrations_out;
    u64 nr_steals;             // Cross-domain task steals
};
```

### Hot Path vs Cold Path Design

**Hot Path** (must be < 150 cycles):
- `select_cpu()` - CPU selection (~20-40 cycles)
- `enqueue()` - Queue task (~5-10 cycles with pre-computed tier)
- `dispatch()` - Pick next task (~10-30 cycles with EEVDF)
- Direct dispatch optimization (~5 cycles bypass)

**Cold Path** (can be expensive):
- `stopping()` - Compute next tier, update vruntime (~100+ cycles OK)
- `tick()` - Periodic updates (~50-100 cycles OK, runs infrequently)
- Userspace load balancer - Complex analysis (runs every 100ms-2s)

**Strategy**: Move ALL expensive computation to cold path:
1. Calculate tier in `stopping()`, use in `enqueue()`
2. Pre-compute slice/deadline in `stopping()`, apply in `enqueue()`
3. Topology detection entirely in userspace
4. Load balancing decisions in userspace, execution in BPF

---

## Complete Callback Implementation Guide

### Overview of sched_ext Callbacks

sched_ext provides 20+ callback hooks for scheduler customization.

> **Cycle Budget Guide** (from `scx_cake` analysis - target 80-140 cycles total hot path):

| Callback | When Called | Purpose | Hot Path? | Cycle Budget |
|----------|-------------|---------|-----------|--------------|
| `select_cpu()` | Task wakes up | Choose CPU for task | ✅ HOT | **20-40 cycles** |
| `enqueue()` | Task becomes runnable | Add to runqueue | ✅ HOT | **5-10 cycles** |
| `dispatch()` | Need to pick next task | Select task to run | ✅ HOT | **10-30 cycles** |
| `running()` | Task starts execution | Track task start | ⚠️ WARM | **50 cycles** |
| `stopping()` | Task stops execution | Update stats, vruntime, **PRE-COMPUTE** | ❌ COLD | **100+ cycles OK** |
| `quiescent()` | CPU quiescent | Cleanup operations | ❌ COLD | No limit |
| `yield()` | Task yields CPU | Handle yield | ⚠️ WARM | 20 cycles |
| `set_weight()` | Task priority changes | Update weight | ❌ COLD | No limit |
| `set_cpumask()` | CPU affinity changes | Update affinity | ❌ COLD | No limit |
| `enable()` | Task enabled for sched_ext | Initialize task | ❌ COLD | No limit |
| `disable()` | Task disabled | Cleanup task | ❌ COLD | No limit |
| `cpu_online()` | CPU comes online | Initialize CPU | ❌ COLD | No limit |
| `cpu_offline()` | CPU goes offline | Cleanup CPU | ❌ COLD | No limit |
| `cpu_release()` | CPU preempted | Handle preemption | ⚠️ WARM | 30 cycles |
| `cpu_acquire()` | CPU resume from preempt | Resume CPU | ⚠️ WARM | 30 cycles |
| `init()` | Scheduler loads | Initialize scheduler | ❌ COLD | No limit |
| `exit()` | Scheduler unloads | Cleanup scheduler | ❌ COLD | No limit |
| `cgroup_init()` | Cgroup created | Initialize cgroup | ❌ COLD | No limit |
| `cgroup_exit()` | Cgroup destroyed | Cleanup cgroup | ❌ COLD | No limit |
| `cgroup_move()` | Task moves cgroup | Handle move | ❌ COLD | No limit |
| `prep_enable()` | Sleepable task prep | Allocate resources | ❌ COLD | No limit |
| `tick()` | Scheduler tick | Periodic updates | ⚠️ WARM | 50-100 cycles |

**Hot Path Total**: `select_cpu` (30) + `enqueue` (8) + `dispatch` (20) = **~58 cycles** (target <80)

**Full Lifecycle**: Hot path + `running` (50) + `stopping` (55) = **~163 cycles** (scx_cake achieves 80-140)

### 1. select_cpu() - CPU Selection with Full Topology Awareness

**Cycle Budget**: 20-40 cycles (HOT PATH)

**Purpose**: Choose the best CPU for a waking task, considering:
- **Cache locality** (prefer previous CPU if cache-hot)
- **Thread group stickiness** (keep threads together in same LLC)
- **LLC boundaries** (avoid cross-LLC placement)
- **NUMA boundaries** (avoid cross-NUMA unless necessary)
- **P/E core suitability** (match task characteristics to core type)
- **Idle CPUs** (prefer idle over busy)

**Reference Implementations**:
- `scx_layered`: Strong process/thread stickiness per layer
- `scx_lavd`: Per-core-type selection for P/E cores
- `scx_p2dq`: LLC and NUMA-aware with idle search
- `scx_cake`: Previous CPU preference with O(1) idle search
- Kernel `fair.c:select_task_rq_fair()`: Wake affine algorithm

**Algorithm** (target: 20-40 cycles):

```c
s32 BPF_STRUCT_OPS(sched_select_cpu, struct task_struct *p,
                    s32 prev_cpu, u64 wake_flags)
{
    struct task_ctx *tctx;
    struct cpu_ctx *prev_ctx, *cpu_ctx;
    s32 cpu, best_cpu = -1;
    u32 prev_llc, prev_numa;
    bool sync_wake = wake_flags & SCX_WAKE_SYNC;
    bool cache_hot = false;
    u64 now = scx_bpf_now();  // Use cached timestamp!

    // Get task context
    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx)
        return prev_cpu;  // Fallback

    // Cache warmth check (within 5ms = cache likely still warm)
    cache_hot = (now - tctx->cache_hot_ts) < 5000000ULL;  // 5ms

    // STEP 1: Check previous CPU (cache locality)
    if (cache_hot && bpf_cpumask_test_cpu(prev_cpu, p->cpus_ptr)) {
        if (scx_bpf_test_and_clear_cpu_idle(prev_cpu)) {
            // Previous CPU is idle AND cache-hot - perfect!
            tctx->preferred_cpu = prev_cpu;
            return prev_cpu;
        }

        // Previous CPU busy but cache-hot - might still be best
        // Check if it's lightly loaded
        prev_ctx = bpf_map_lookup_elem(&cpu_data, &prev_cpu);
        if (prev_ctx && prev_ctx->nr_running <= 1) {
            // Lightly loaded, stay for cache warmth
            tctx->preferred_cpu = prev_cpu;
            return prev_cpu;
        }
    }

    // STEP 2: Thread group stickiness - search same LLC for siblings
    // Try to keep threads of same process together for cache sharing
    prev_ctx = bpf_map_lookup_elem(&cpu_data, &prev_cpu);
    if (!prev_ctx)
        goto find_any_idle;

    prev_llc = prev_ctx->llc_id;
    prev_numa = prev_ctx->numa_id;

    // Search for idle CPU in same LLC (best cache locality)
    bpf_for(cpu, 0, MAX_CPUS) {
        if (!bpf_cpumask_test_cpu(cpu, p->cpus_ptr))
            continue;

        cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
        if (!cpu_ctx)
            continue;

        // Same LLC? (L3 cache shared)
        if (cpu_ctx->llc_id == prev_llc) {
            if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
                tctx->preferred_cpu = cpu;
                tctx->preferred_llc = prev_llc;
                return cpu;
            }
        }
    }

    // STEP 3: No idle in same LLC - try same NUMA node
    bpf_for(cpu, 0, MAX_CPUS) {
        if (!bpf_cpumask_test_cpu(cpu, p->cpus_ptr))
            continue;

        cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
        if (!cpu_ctx)
            continue;

        // Same NUMA? (avoid cross-node latency)
        if (cpu_ctx->numa_id == prev_numa) {
            if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
                tctx->preferred_cpu = cpu;
                tctx->preferred_numa = prev_numa;
                return cpu;
            }
        }
    }

    // STEP 4: P/E core selection - match task to core type
    // Latency-critical or interactive → P-cores
    // Throughput or batch → E-cores
    if (tctx->latency_critical || tctx->interactive) {
        // Prefer P-cores (high capacity)
        bpf_for(cpu, 0, MAX_CPUS) {
            if (!bpf_cpumask_test_cpu(cpu, p->cpus_ptr))
                continue;

            cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
            if (!cpu_ctx || cpu_ctx->core_type != 1)  // Not P-core
                continue;

            if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
                tctx->preferred_cpu = cpu;
                return cpu;
            }
        }
    } else {
        // Prefer E-cores (energy efficient) for batch work
        bpf_for(cpu, 0, MAX_CPUS) {
            if (!bpf_cpumask_test_cpu(cpu, p->cpus_ptr))
                continue;

            cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
            if (!cpu_ctx || cpu_ctx->core_type != 0)  // Not E-core
                continue;

            if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
                tctx->preferred_cpu = cpu;
                return cpu;
            }
        }
    }

find_any_idle:
    // STEP 5: Find ANY idle CPU (better than queuing)
    // Use global idle mask for O(1) search (scx_cake optimization)
    u64 idle_mask = *bpf_map_lookup_elem(&global_idle_mask, &zero);
    if (idle_mask) {
        // TZCNT: count trailing zeros = find first set bit = O(1)!
        cpu = __builtin_ctzll(idle_mask);
        if (cpu < MAX_CPUS && bpf_cpumask_test_cpu(cpu, p->cpus_ptr)) {
            if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
                tctx->preferred_cpu = cpu;
                return cpu;
            }
        }
    }

    // STEP 6: Synchronous wake - current CPU if it's going idle
    if (sync_wake) {
        cpu = bpf_get_smp_processor_id();
        if (bpf_cpumask_test_cpu(cpu, p->cpus_ptr)) {
            tctx->preferred_cpu = cpu;
            return cpu;
        }
    }

    // STEP 7: Fallback - previous CPU or let kernel decide
    tctx->preferred_cpu = prev_cpu;
    return prev_cpu;
}
```

**Key Optimizations**:
1. **Cache-hot timestamp check** (~3 cycles)
2. **O(1) idle mask search** via `__builtin_ctzll()` (~5 cycles)
3. **Early returns** when ideal CPU found
4. **LLC/NUMA locality** prioritized over absolute idleness
5. **Thread group awareness** for process stickiness

**Cache Warmth Constants**:
```c
#define CACHE_HOT_THRESHOLD_NS  5000000ULL   // 5ms - L3 likely still warm
#define CACHE_WARM_THRESHOLD_NS 20000000ULL  // 20ms - might be warm
#define MIGRATION_COST_NS       500000ULL    // 500µs - kernel default
```

### 2. enqueue() - Task Queueing with Pre-computed Tier

**Purpose**: Add a runnable task to the appropriate dispatch queue based on its pre-computed tier and priority.

**Reference Implementations**:
- `scx_cake`: Pre-computed tier in `stopping()`, simple lookup in `enqueue()`
- `scx_layered`: Layer-based queueing
- `scx_p2dq`: Per-LLC and per-CPU queues
- Kernel `fair.c:enqueue_entity()`: RB-tree insertion

**Algorithm** (target: 5-10 cycles):

```c
void BPF_STRUCT_OPS(sched_enqueue, struct task_struct *p, u64 enq_flags)
{
    struct task_ctx *tctx;
    u64 dsq_id;
    u64 slice;
    u8 tier;

    // Get pre-computed task context (calculated in stopping())
    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx) {
        // Fallback: global queue with default slice
        scx_bpf_dispatch(p, SCX_DSQ_GLOBAL, SCX_SLICE_DFL, enq_flags);
        return;
    }

    // Use PRE-COMPUTED tier (hot path optimization!)
    tier = tctx->next_tier;
    slice = tctx->slice;

    // Update cache hot timestamp
    tctx->cache_hot_ts = scx_bpf_now();

    // Try direct dispatch first (scx_cake optimization)
    // If task's preferred CPU is idle, dispatch directly there
    if (tctx->preferred_cpu >= 0 && tctx->preferred_cpu < MAX_CPUS) {
        if (scx_bpf_test_and_clear_cpu_idle(tctx->preferred_cpu)) {
            scx_bpf_dispatch(p, SCX_DSQ_LOCAL_ON | tctx->preferred_cpu,
                             slice, enq_flags);
            __sync_fetch_and_add(&stats->nr_direct_dispatched, 1);
            return;
        }
    }

    // Map tier to dispatch queue ID
    // Tier 0 (critical) -> DSQ 0, Tier 1 (realtime) -> DSQ 1, etc.
    dsq_id = tier;

    // Dispatch to tier-specific queue
    scx_bpf_dispatch(p, dsq_id, slice, enq_flags);

    // Update per-tier statistics
    __sync_fetch_and_add(&per_tier_stats[tier].nr_queued, 1);
}
```

**Key Optimizations**:
1. **Pre-computed tier** - no calculation in hot path
2. **Direct dispatch** - bypass queue if preferred CPU idle (~91% success rate)
3. **Simple tier-to-DSQ mapping** - no complex logic
4. **Cached timestamp** - use `scx_bpf_now()` instead of `bpf_ktime_get_ns()`

**Direct Dispatch Benefits**:
- Saves ~50 cycles per task (no queue insertion/removal)
- Reduces cache pollution
- Improves latency for interactive tasks

### 3. dispatch() - EEVDF Task Selection

**Purpose**: Select the next task to run using EEVDF algorithm (eligibility + earliest deadline).

**Reference Implementations**:
- Kernel `fair.c:pick_eevdf()`: Full EEVDF implementation
- `scx_lavd`: Virtual deadline scheduling
- `scx_flash`: Dynamic EDF
- `scx_cake`: Tier-based FIFO (simpler but less fair)

**Algorithm** (target: 10-30 cycles):

```c
void BPF_STRUCT_OPS(sched_dispatch, s32 cpu, struct task_struct *prev)
{
    struct task_ctx *best_tctx = NULL;
    struct task_struct *p;
    u64 now = scx_bpf_now();
    u64 avg_vruntime;
    u8 tier;
    bool found = false;

    // Try dispatch from each tier in priority order (0 = highest)
    bpf_for(tier, 0, NUM_TIERS) {
        u64 dsq_id = tier;

        // Consume tasks from this tier's DSQ
        scx_bpf_consume(dsq_id);

        if (found)
            break;
    }

    // If no task found in tier queues, try global queue
    if (!found) {
        scx_bpf_consume(SCX_DSQ_GLOBAL);
    }
}
```

**EEVDF Selection Within Tier** (more sophisticated version):

For a more kernel-like EEVDF implementation, maintain deadline ordering within each DSQ:

```c
// This requires custom task ordering - simplified for BPF constraints
// Full EEVDF in BPF is complex; tier-based approximation is practical

void BPF_STRUCT_OPS(sched_dispatch, s32 cpu, struct task_struct *prev)
{
    struct cpu_ctx *cctx;
    u8 tier;
    u64 now = scx_bpf_now();

    cctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cctx)
        goto consume_global;

    // Starvation prevention: occasionally service lower tiers
    // Use probabilistic sampling (scx_cake technique)
    if ((now & 0xF) == 0) {  // ~1/16 dispatches
        // Try lower-priority tiers first
        bpf_for_each(tier, 3, NUM_TIERS) {
            scx_bpf_consume(tier);
        }
    }

    // Normal priority-based dispatch
    bpf_for(tier, 0, NUM_TIERS) {
        scx_bpf_consume(tier);
    }

consume_global:
    scx_bpf_consume(SCX_DSQ_GLOBAL);
}
```

**Tier Priority Order**:
- Tier 0: Critical latency (input handlers, audio)
- Tier 1: Realtime (time-critical tasks)
- Tier 2: Interactive (UI, games)
- Tier 3: Normal (default)
- Tier 4: Batch (background compilation)
- Tier 5: Idle (lowest priority)

### 4. running() - Task Start Tracking

**Purpose**: Called when a task starts running on a CPU. Update statistics and track task start time.

```c
void BPF_STRUCT_OPS(sched_running, struct task_struct *p)
{
    struct task_ctx *tctx;
    struct cpu_ctx *cctx;
    u64 now = scx_bpf_now();
    s32 cpu = bpf_get_smp_processor_id();

    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx)
        return;

    cctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cctx)
        return;

    // Mark last run time (for starvation detection)
    tctx->last_run_time = now;

    // Update per-CPU current tier
    cctx->current_tier = tctx->tier;

    // Remove from idle mask (CPU no longer idle)
    u64 *idle_mask = bpf_map_lookup_elem(&global_idle_mask, &zero);
    if (idle_mask)
        *idle_mask &= ~(1ULL << cpu);

    // Add to victim mask if preemptible tier
    if (tctx->tier >= 3) {  // Tiers 3+ can be preempted
        u64 *victim_mask = bpf_map_lookup_elem(&global_victim_mask, &zero);
        if (victim_mask)
            *victim_mask |= (1ULL << cpu);
    }

    // Update CPU perf target based on task needs
    if (tctx->latency_critical) {
        scx_bpf_cpuperf_set(cpu, SCX_CPUPERF_ONE);  // Max frequency
    } else if (tctx->cpu_perf_target > 0) {
        scx_bpf_cpuperf_set(cpu, tctx->cpu_perf_target);
    }
}
```

### 5. stopping() - Task Stop Tracking (COLD PATH - Expensive OK)

**Purpose**: Called when a task stops running. This is the COLD PATH where we can do expensive computation to prepare for the next hot path.

**Key Operations**:
1. Update vruntime and deadline (EEVDF)
2. Update PELT load tracking
3. **Pre-compute next tier** (used in `enqueue()`)
4. **Pre-compute next slice** (used in `enqueue()`)
5. Update interactive classification
6. Update statistics

```c
void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    struct task_ctx *tctx;
    struct cpu_ctx *cctx;
    u64 now = scx_bpf_now();
    u64 delta_exec;
    s32 cpu = bpf_get_smp_processor_id();

    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx)
        return;

    cctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cctx)
        return;

    // Calculate execution time delta
    delta_exec = now - tctx->last_run_time;
    tctx->sum_exec_runtime += delta_exec;
    tctx->total_run_time += delta_exec;

    // === EEVDF: Update vruntime ===
    u64 delta_vruntime = calc_delta_fair(delta_exec, p->scx.weight);
    tctx->vruntime += delta_vruntime;

    // === PELT: Update load tracking ===
    update_task_pelt(tctx, delta_exec, now);

    // === Interactive Detection ===
    // Track voluntary vs involuntary context switches
    if (runnable) {
        tctx->involuntary_switches++;
    } else {
        tctx->voluntary_switches++;
    }

    // Calculate sparse score (short bursts = high score)
    u32 avg_runtime_us = delta_exec / 1000;
    if (avg_runtime_us > 0) {
        // EMA: avg = avg + (delta >> 3)
        s32 diff = (s32)avg_runtime_us - (s32)tctx->avg_runtime_us;
        tctx->avg_runtime_us = (u16)((s32)tctx->avg_runtime_us + (diff >> 3));
    }

    // Sparse score: 100 - (avg_runtime / threshold)
    u16 sparse_threshold = 125;  // 125µs
    if (tctx->avg_runtime_us < sparse_threshold) {
        tctx->sparse_score = 100 - ((tctx->avg_runtime_us * 100) / sparse_threshold);
    } else {
        tctx->sparse_score = 0;
    }

    // === PRE-COMPUTE NEXT TIER (Hot path optimization!) ===
    u8 next_tier = compute_task_tier(tctx, p);
    tctx->next_tier = next_tier;

    // === PRE-COMPUTE NEXT SLICE ===
    u64 base_slice = BASE_SLICE_NS;  // e.g., 2ms
    u64 tier_multiplier[NUM_TIERS] = {
        70,   // Tier 0: 0.70x (1.4ms) - critical latency
        80,   // Tier 1: 0.80x (1.6ms) - realtime
        90,   // Tier 2: 0.90x (1.8ms) - interactive+
        100,  // Tier 3: 1.00x (2.0ms) - interactive (default)
        110,  // Tier 4: 1.10x (2.2ms) - batch
        120,  // Tier 5: 1.20x (2.4ms) - idle
    };
    tctx->slice = (base_slice * tier_multiplier[next_tier]) / 100;

    // === Update EEVDF deadline ===
    tctx->deadline = tctx->vruntime + tctx->slice;

    // === Update lag (for EEVDF eligibility) ===
    // lag = avg_vruntime - task_vruntime
    u64 avg_vruntime = read_avg_vruntime(cctx);
    tctx->vlag = (s64)(avg_vruntime - tctx->vruntime);

    // === Mark CPU as idle if stopping ===
    if (!runnable) {
        cctx->is_idle = 1;
        u64 *idle_mask = bpf_map_lookup_elem(&global_idle_mask, &zero);
        if (idle_mask)
            *idle_mask |= (1ULL << cpu);

        // Remove from victim mask
        u64 *victim_mask = bpf_map_lookup_elem(&global_victim_mask, &zero);
        if (victim_mask)
            *victim_mask &= ~(1ULL << cpu);
    }

    // === Statistics ===
    __sync_fetch_and_add(&per_tier_stats[tctx->tier].total_runtime, delta_exec);
}

// Helper: Compute task tier based on behavior
static u8 compute_task_tier(struct task_ctx *tctx, struct task_struct *p)
{
    // Ultra-short bursts with high score
    if (tctx->sparse_score >= 100 && tctx->avg_runtime_us < 250) {
        return 0;  // Tier 0: Critical latency
    }

    // Realtime (high sparse score, longer than tier 0)
    if (tctx->sparse_score >= 100 && tctx->avg_runtime_us >= 250) {
        return 1;  // Tier 1: Realtime
    }

    // High sparse score
    if (tctx->sparse_score >= 90) {
        return 2;  // Tier 2: Interactive+
    }

    // Interactive (default for most tasks)
    if (tctx->sparse_score >= 50) {
        return 3;  // Tier 3: Interactive
    }

    // Batch work
    if (tctx->sparse_score >= 20) {
        return 4;  // Tier 4: Batch
    }

    // Background/idle
    return 5;  // Tier 5: Idle
}

// Helper: Calculate fair delta (weighted vruntime)
static u64 calc_delta_fair(u64 delta, u32 weight)
{
    // delta_vruntime = delta_exec * NICE_0_LOAD / weight
    // Use multiply-shift to avoid division

    if (weight == NICE_0_LOAD)
        return delta;  // Fast path for nice 0

    // weight = NICE_0_LOAD = 1024 for nice 0
    // For nice +10: weight = 110 (approx)
    // For nice -10: weight = 9548 (approx)

    // delta_vruntime = (delta * 1024) / weight
    u64 weighted_delta = (delta * 1024) / weight;
    return weighted_delta;
}

// Helper: Update PELT metrics
static void update_task_pelt(struct task_ctx *tctx, u64 delta, u64 now)
{
    u64 period_contrib = tctx->period_contrib;
    u64 delta_sum = delta + period_contrib;
    u32 periods = delta_sum / PELT_PERIOD_NS;  // 1024µs periods

    // Decay old values if we crossed period boundaries
    if (periods > 0) {
        // y^32 = 0.5 (decay factor)
        // Simplified: load_sum *= 0.5 for each period
        for (u32 i = 0; i < periods && i < 32; i++) {
            tctx->load_sum = (tctx->load_sum >> 1);
            tctx->util_sum = (tctx->util_sum >> 1);
        }
        period_contrib = delta_sum % PELT_PERIOD_NS;
    } else {
        period_contrib = delta_sum;
    }

    // Add new contribution
    u32 contrib = (delta / 1000);  // Convert to µs contribution
    tctx->util_sum += contrib;
    tctx->load_sum += contrib;

    // Calculate averages (sum / time_window)
    // Simplified: avg = sum >> shift
    tctx->util_avg = tctx->util_sum >> PELT_AVG_SHIFT;
    tctx->load_avg = tctx->load_sum >> PELT_AVG_SHIFT;

    tctx->period_contrib = period_contrib;
    tctx->last_update_time = now;
}
```

**PELT Constants**:
```c
#define PELT_PERIOD_NS      1024000ULL  // 1024µs = 1.024ms
#define PELT_AVG_SHIFT      10          // Average over 1024 periods
#define NICE_0_LOAD         1024        // Nice 0 weight
```

### 6. enable() - Task Initialization

**Purpose**: Initialize task context when it first becomes managed by sched_ext.

```c
void BPF_STRUCT_OPS(sched_enable, struct task_struct *p)
{
    struct task_ctx *tctx;

    // Allocate per-task storage
    tctx = bpf_task_storage_get(&task_data, p, 0,
                                 BPF_LOCAL_STORAGE_GET_F_CREATE);
    if (!tctx)
        return;

    // Initialize with defaults
    tctx->vruntime = 0;
    tctx->deadline = 0;
    tctx->slice = BASE_SLICE_NS;
    tctx->vlag = 0;

    // Initialize PELT
    tctx->sum_exec_runtime = 0;
    tctx->last_update_time = scx_bpf_now();
    tctx->load_sum = 0;
    tctx->util_sum = 0;
    tctx->load_avg = 0;
    tctx->util_avg = 0;
    tctx->period_contrib = 0;

    // Default tier = interactive
    tctx->tier = 3;
    tctx->next_tier = 3;
    tctx->interactive = 0;
    tctx->latency_critical = 0;

    // Topology affinity = -1 (unset)
    tctx->preferred_cpu = -1;
    tctx->preferred_llc = -1;
    tctx->preferred_numa = -1;
    tctx->cache_hot_ts = 0;

    // Thread group tracking
    tctx->tgid = p->tgid;
    tctx->thread_siblings = 0;

    // Interactive detection
    tctx->voluntary_switches = 0;
    tctx->involuntary_switches = 0;
    tctx->avg_runtime_us = 0;
    tctx->sparse_score = 50;  // Default medium sparseness

    // CPU performance default
    tctx->cpu_perf_target = 512;  // 50% of max

    // Utilization clamping (inherit from task if available)
    tctx->uclamp_min = 0;
    tctx->uclamp_max = 1024;

    // Statistics
    tctx->nr_migrations = 0;
    tctx->total_wait_time = 0;
    tctx->total_run_time = 0;
    tctx->last_run_time = 0;
    tctx->wait_budget_violations = 0;
}
```

### 7. disable() - Task Cleanup

```c
void BPF_STRUCT_OPS(sched_disable, struct task_struct *p)
{
    struct task_ctx *tctx;

    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx)
        return;

    // Update final statistics
    __sync_fetch_and_add(&global_stats.total_tasks_disabled, 1);

    // Storage will be automatically freed by BPF
}
```

### 8. Additional Callbacks (Brief Implementations)

**tick()** - Periodic scheduler tick:
```c
void BPF_STRUCT_OPS(sched_tick, struct task_struct *p)
{
    struct task_ctx *tctx;
    u64 now = scx_bpf_now();

    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx)
        return;

    // Check for starvation (task hasn't run recently)
    u64 wait_time = now - tctx->last_run_time;
    if (wait_time > STARVATION_THRESHOLD_NS) {
        // Boost tier temporarily
        if (tctx->tier < NUM_TIERS - 1) {
            tctx->next_tier = max(0, tctx->tier - 1);
        }
    }

    // Periodic PELT updates
    update_task_pelt(tctx, 0, now);
}
```

**yield()** - Task voluntarily yields:
```c
bool BPF_STRUCT_OPS(sched_yield, struct task_struct *from, struct task_struct *to)
{
    struct task_ctx *tctx;

    tctx = bpf_task_storage_get(&task_data, from, 0, 0);
    if (tctx) {
        tctx->voluntary_switches++;
        // Update interactive classification
        tctx->interactive = 1;
    }

    return false;  // Proceed with yield
}
```

**set_weight()** - Task priority changes:
```c
void BPF_STRUCT_OPS(sched_set_weight, struct task_struct *p, u32 weight)
{
    struct task_ctx *tctx;

    tctx = bpf_task_storage_get(&task_data, p, 0, 0);
    if (!tctx)
        return;

    // Weight change affects vruntime calculation
    // Recalculate next slice based on new weight
    u64 base_slice = BASE_SLICE_NS;

    // Higher weight (lower nice) = shorter slice for fairness
    // Lower weight (higher nice) = longer slice but runs less often
    if (weight > NICE_0_LOAD) {
        tctx->slice = base_slice * NICE_0_LOAD / weight;
    } else if (weight < NICE_0_LOAD) {
        tctx->slice = base_slice * weight / NICE_0_LOAD;
    } else {
        tctx->slice = base_slice;
    }
}
```

**cpu_online() / cpu_offline()** - CPU hotplug:

```c
void BPF_STRUCT_OPS(sched_cpu_online, s32 cpu)
{
    struct cpu_ctx *cctx;

    // Initialize or reinitialize CPU context
    cctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cctx)
        return;

    cctx->cpu_id = cpu;
    cctx->is_idle = 1;
    cctx->is_smt_sibling_busy = 0;
    cctx->current_tier = 0;
    cctx->util_avg = 0;
    cctx->load_avg = 0;
    cctx->nr_running = 0;

    // Mark as idle in global mask
    u64 *idle_mask = bpf_map_lookup_elem(&global_idle_mask, &zero);
    if (idle_mask)
        *idle_mask |= (1ULL << cpu);

    // Remove from victim mask
    u64 *victim_mask = bpf_map_lookup_elem(&global_victim_mask, &zero);
    if (victim_mask)
        *victim_mask &= ~(1ULL << cpu);

    // Topology will be set by userspace
}

void BPF_STRUCT_OPS(sched_cpu_offline, s32 cpu)
{
    struct cpu_ctx *cctx;

    cctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cctx)
        return;

    // Remove from idle mask
    u64 *idle_mask = bpf_map_lookup_elem(&global_idle_mask, &zero);
    if (idle_mask)
        *idle_mask &= ~(1ULL << cpu);

    // Remove from victim mask
    u64 *victim_mask = bpf_map_lookup_elem(&global_victim_mask, &zero);
    if (victim_mask)
        *victim_mask &= ~(1ULL << cpu);
}
```

**cgroup callbacks**:
```c
s32 BPF_STRUCT_OPS(sched_cgroup_init, struct cgroup *cgrp,
                   struct scx_cgroup_init_args *args)
{
    struct cgroup_ctx *cgctx;

    // Allocate cgroup storage
    cgctx = bpf_cgrp_storage_get(&cgroup_data, cgrp, 0,
                                  BPF_LOCAL_STORAGE_GET_F_CREATE);
    if (!cgctx)
        return -ENOMEM;

    // Initialize cgroup context
    cgctx->weight = args->weight;  // Cgroup CPU shares
    cgctx->nr_tasks = 0;
    cgctx->total_runtime = 0;

    return 0;
}

void BPF_STRUCT_OPS(sched_cgroup_exit, struct cgroup *cgrp)
{
    // Storage automatically freed
}

void BPF_STRUCT_OPS(sched_cgroup_move, struct task_struct *p,
                    struct cgroup *from, struct cgroup *to)
{
    struct cgroup_ctx *from_ctx, *to_ctx;

    from_ctx = bpf_cgrp_storage_get(&cgroup_data, from, 0, 0);
    if (from_ctx && from_ctx->nr_tasks > 0)
        from_ctx->nr_tasks--;

    to_ctx = bpf_cgrp_storage_get(&cgroup_data, to, 0, 0);
    if (to_ctx)
        to_ctx->nr_tasks++;
}
```

---

## Topology Detection and Management

### Overview

Topology awareness is **critical** for high performance. The scheduler must understand:
- **LLC (L3 cache) domains** - CPUs sharing last-level cache (~20-50ns access)
- **NUMA nodes** - Memory locality domains (~100-300ns cross-node latency)
- **P/E cores** - Performance vs Efficiency cores in hybrid architectures
- **SMT siblings** - Hyperthreads sharing execution resources

**Impact**: Poor topology awareness can cause 2-10x performance degradation.

### Topology Detection (Userspace - Rust)

**Reference**: `scx_rusty`, `scx_lavd`, `scx_p2dq`

**File locations**:
- `/sys/devices/system/cpu/cpu*/topology/` - CPU topology information
- `/sys/devices/system/cpu/cpu*/cache/` - Cache hierarchy
- `/sys/devices/system/node/node*/` - NUMA topology

**Detection Algorithm**:

```rust
use std::collections::{HashMap, HashSet};
use std::fs;

#[derive(Debug, Clone)]
struct CpuTopology {
    cpu_id: u32,
    llc_id: u32,           // Last-level cache ID
    numa_id: u32,          // NUMA node ID
    core_id: u32,          // Physical core ID
    package_id: u32,       // CPU package/socket ID
    smt_siblings: Vec<u32>, // Sibling hyperthreads
    core_type: CoreType,   // P-core, E-core, or Unknown
    capacity: u32,         // CPU capacity (0-1024)
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum CoreType {
    Performance = 1,  // P-core (big)
    Efficiency = 0,   // E-core (little)
    Unknown = 2,
}

fn detect_cpu_topology() -> Result<Vec<CpuTopology>> {
    let mut cpus = Vec::new();
    let cpu_base = "/sys/devices/system/cpu";

    // Iterate over all CPUs
    for cpu_id in 0..nr_possible_cpus() {
        let cpu_path = format!("{}/cpu{}", cpu_base, cpu_id);
        if !Path::new(&cpu_path).exists() {
            continue;
        }

        // Read LLC ID (last-level cache, typically L3)
        let llc_id = read_cache_id(&cpu_path, 3)?;  // Level 3 cache

        // Read NUMA node ID
        let numa_id = read_numa_node(&cpu_path)?;

        // Read core and package IDs
        let core_id = read_topology_value(&cpu_path, "core_id")?;
        let package_id = read_topology_value(&cpu_path, "physical_package_id")?;

        // Read SMT siblings
        let smt_siblings = read_thread_siblings(&cpu_path)?;

        // Detect core type (P/E) via CPU capacity
        let capacity = read_cpu_capacity(&cpu_path)?;
        let core_type = classify_core_type(capacity)?;

        cpus.push(CpuTopology {
            cpu_id,
            llc_id,
            numa_id,
            core_id,
            package_id,
            smt_siblings,
            core_type,
            capacity,
        });
    }

    Ok(cpus)
}

fn read_cache_id(cpu_path: &str, level: u32) -> Result<u32> {
    // Look for cache of specified level
    for idx in 0..10 {
        let cache_path = format!("{}/cache/index{}", cpu_path, idx);
        let level_path = format!("{}/level", cache_path);

        if !Path::new(&level_path).exists() {
            continue;
        }

        let cache_level: u32 = fs::read_to_string(&level_path)?
            .trim()
            .parse()?;

        if cache_level == level {
            // Read cache ID (shared_cpu_map identifies sharing)
            let id_path = format!("{}/id", cache_path);
            if Path::new(&id_path).exists() {
                return Ok(fs::read_to_string(&id_path)?.trim().parse()?);
            }

            // Fallback: use first CPU in shared_cpu_list as ID
            let shared_path = format!("{}/shared_cpu_list", cache_path);
            let shared = fs::read_to_string(&shared_path)?;
            let first_cpu = shared.split(',').next().unwrap().parse()?;
            return Ok(first_cpu);
        }
    }

    // Fallback: use core ID
    read_topology_value(cpu_path, "core_id")
}

fn read_numa_node(cpu_path: &str) -> Result<u32> {
    // Try multiple methods
    // Method 1: Direct node link
    let node_link = format!("{}/node", cpu_path);
    if let Ok(link) = fs::read_link(&node_link) {
        if let Some(node_str) = link.file_name() {
            if let Some(node_str) = node_str.to_str() {
                if let Some(num) = node_str.strip_prefix("node") {
                    if let Ok(node_id) = num.parse::<u32>() {
                        return Ok(node_id);
                    }
                }
            }
        }
    }

    // Method 2: Check /sys/devices/system/node/
    for node_id in 0..64 {
        let node_cpus = format!("/sys/devices/system/node/node{}/cpulist", node_id);
        if let Ok(cpulist) = fs::read_to_string(&node_cpus) {
            if cpulist_contains(&cpulist, cpu_id) {
                return Ok(node_id);
            }
        }
    }

    // Default: node 0
    Ok(0)
}

fn read_topology_value(cpu_path: &str, name: &str) -> Result<u32> {
    let path = format!("{}/topology/{}", cpu_path, name);
    fs::read_to_string(&path)?
        .trim()
        .parse()
        .map_err(|e| anyhow!("Failed to parse {}: {}", path, e))
}

fn read_thread_siblings(cpu_path: &str) -> Result<Vec<u32>> {
    let path = format!("{}/topology/thread_siblings_list", cpu_path);
    let siblings_str = fs::read_to_string(&path)?;
    parse_cpulist(&siblings_str)
}

fn read_cpu_capacity(cpu_path: &str) -> Result<u32> {
    // Method 1: Direct capacity file
    let cap_path = format!("{}/cpu_capacity", cpu_path);
    if let Ok(cap_str) = fs::read_to_string(&cap_path) {
        if let Ok(cap) = cap_str.trim().parse::<u32>() {
            return Ok(cap);
        }
    }

    // Method 2: Read from cpufreq max frequency
    let freq_path = format!("{}/cpufreq/cpuinfo_max_freq", cpu_path);
    if let Ok(freq_str) = fs::read_to_string(&freq_path) {
        if let Ok(freq_khz) = freq_str.trim().parse::<u32>() {
            // Normalize to 0-1024 scale (assume max reasonable freq = 5GHz)
            let capacity = (freq_khz / 5000).min(1024);
            return Ok(capacity);
        }
    }

    // Default: full capacity
    Ok(1024)
}

fn classify_core_type(capacity: u32) -> Result<CoreType> {
    // Heuristic: P-cores typically have 1.5-2x capacity of E-cores
    // On hybrid systems, find capacity threshold

    // If capacity > 900, likely P-core
    // If capacity < 600, likely E-core
    if capacity >= 900 {
        Ok(CoreType::Performance)
    } else if capacity <= 600 {
        Ok(CoreType::Efficiency)
    } else {
        Ok(CoreType::Unknown)
    }
}

// Helper: Parse CPU list (e.g., "0-3,8-11")
fn parse_cpulist(cpulist: &str) -> Result<Vec<u32>> {
    let mut cpus = Vec::new();
    for range in cpulist.trim().split(',') {
        if range.contains('-') {
            let parts: Vec<&str> = range.split('-').collect();
            let start: u32 = parts[0].parse()?;
            let end: u32 = parts[1].parse()?;
            for cpu in start..=end {
                cpus.push(cpu);
            }
        } else {
            cpus.push(range.parse()?);
        }
    }
    Ok(cpus)
}
```

### Domain Construction

After detecting topology, construct scheduling domains:

```rust
#[derive(Debug, Clone)]
struct Domain {
    domain_id: u32,
    domain_type: DomainType,
    cpus: Vec<u32>,
    cpu_mask: Vec<u64>,  // Bitmask for fast membership check
    nr_cpus: u32,
    
    // Load metrics (updated by BPF)
    total_load: u64,
    total_util: u64,
    nr_tasks: u32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum DomainType {
    LLC,          // Last-level cache domain
    NUMA,         // NUMA node domain
    PCore,        // P-core domain
    ECore,        // E-core domain
}

fn construct_domains(cpus: &[CpuTopology]) -> HashMap<DomainType, Vec<Domain>> {
    let mut domains = HashMap::new();

    // 1. LLC Domains (group by LLC ID)
    let llc_domains = group_by_llc(cpus);
    domains.insert(DomainType::LLC, llc_domains);

    // 2. NUMA Domains (group by NUMA node)
    let numa_domains = group_by_numa(cpus);
    domains.insert(DomainType::NUMA, numa_domains);

    // 3. P-core Domain (all P-cores)
    let p_cores: Vec<u32> = cpus.iter()
        .filter(|cpu| cpu.core_type == CoreType::Performance)
        .map(|cpu| cpu.cpu_id)
        .collect();

    if !p_cores.is_empty() {
        domains.insert(DomainType::PCore, vec![Domain {
            domain_id: 0,
            domain_type: DomainType::PCore,
            cpus: p_cores.clone(),
            cpu_mask: cpus_to_bitmask(&p_cores),
            nr_cpus: p_cores.len() as u32,
            total_load: 0,
            total_util: 0,
            nr_tasks: 0,
        }]);
    }

    // 4. E-core Domain (all E-cores)
    let e_cores: Vec<u32> = cpus.iter()
        .filter(|cpu| cpu.core_type == CoreType::Efficiency)
        .map(|cpu| cpu.cpu_id)
        .collect();

    if !e_cores.is_empty() {
        domains.insert(DomainType::ECore, vec![Domain {
            domain_id: 0,
            domain_type: DomainType::ECore,
            cpus: e_cores.clone(),
            cpu_mask: cpus_to_bitmask(&e_cores),
            nr_cpus: e_cores.len() as u32,
            total_load: 0,
            total_util: 0,
            nr_tasks: 0,
        }]);
    }

    domains
}

fn group_by_llc(cpus: &[CpuTopology]) -> Vec<Domain> {
    let mut llc_map: HashMap<u32, Vec<u32>> = HashMap::new();

    for cpu in cpus {
        llc_map.entry(cpu.llc_id)
            .or_insert_with(Vec::new)
            .push(cpu.cpu_id);
    }

    llc_map.into_iter()
        .enumerate()
        .map(|(idx, (llc_id, cpus))| Domain {
            domain_id: llc_id,
            domain_type: DomainType::LLC,
            cpus: cpus.clone(),
            cpu_mask: cpus_to_bitmask(&cpus),
            nr_cpus: cpus.len() as u32,
            total_load: 0,
            total_util: 0,
            nr_tasks: 0,
        })
        .collect()
}

fn group_by_numa(cpus: &[CpuTopology]) -> Vec<Domain> {
    let mut numa_map: HashMap<u32, Vec<u32>> = HashMap::new();

    for cpu in cpus {
        numa_map.entry(cpu.numa_id)
            .or_insert_with(Vec::new)
            .push(cpu.cpu_id);
    }

    numa_map.into_iter()
        .map(|(numa_id, cpus)| Domain {
            domain_id: numa_id,
            domain_type: DomainType::NUMA,
            cpus: cpus.clone(),
            cpu_mask: cpus_to_bitmask(&cpus),
            nr_cpus: cpus.len() as u32,
            total_load: 0,
            total_util: 0,
            nr_tasks: 0,
        })
        .collect()
}

fn cpus_to_bitmask(cpus: &[u32]) -> Vec<u64> {
    let max_cpu = cpus.iter().max().copied().unwrap_or(0);
    let nr_words = (max_cpu as usize / 64) + 1;
    let mut mask = vec![0u64; nr_words];

    for &cpu in cpus {
        let word_idx = cpu as usize / 64;
        let bit_idx = cpu % 64;
        mask[word_idx] |= 1u64 << bit_idx;
    }

    mask
}
```

### Sharing Topology with BPF

```rust
// Write topology to BPF maps
fn share_topology_with_bpf(
    cpus: &[CpuTopology],
    domains: &HashMap<DomainType, Vec<Domain>>,
    skel: &mut SchedulerSkel,
) -> Result<()> {
    // 1. Write per-CPU topology
    for cpu in cpus {
        let mut cpu_ctx = CpuCtx {
            cpu_id: cpu.cpu_id,
            llc_id: cpu.llc_id,
            numa_id: cpu.numa_id,
            core_type: cpu.core_type as u8,
            cpu_capacity: cpu.capacity,
            // ... other fields initialized by BPF
        };

        skel.maps.cpu_data.update(
            &cpu.cpu_id.to_ne_bytes(),
            &cpu_ctx.as_bytes(),
            libbpf_rs::MapFlags::ANY,
        )?;
    }

    // 2. Write domain metadata
    for (domain_type, domain_list) in domains {
        for domain in domain_list {
            let domain_key = (*domain_type as u32) << 16 | domain.domain_id;
            skel.maps.domain_data.update(
                &domain_key.to_ne_bytes(),
                &domain.as_bytes(),
                libbpf_rs::MapFlags::ANY,
            )?;
        }
    }

    Ok(())
}
```

---

## EEVDF-Inspired Scheduling Algorithm

### Overview

**EEVDF** (Earliest Eligible Virtual Deadline First) is the kernel's current CFS algorithm (as of Linux 6.6+). It improves upon traditional vruntime-based CFS by adding:
1. **Eligibility** - tasks must be "eligible" (not ahead of their fair share)
2. **Deadlines** - among eligible tasks, pick earliest deadline

**Benefits**:
- Better interactive latency
- Improved fairness
- Deadline-aware scheduling

**Kernel Reference Files**:
- `deps/linux/kernel/sched/fair.c:918-992` - `pick_eevdf()` implementation
- `deps/linux/kernel/sched/fair.c:738-741` - `entity_eligible()` eligibility check
- `deps/linux/kernel/sched/fair.c:654-675` - `avg_vruntime()` weighted average
- `deps/linux/kernel/sched/fair.c:693-703` - `update_entity_lag()` lag calculation
- `deps/linux/kernel/sched/fair.c:5102-5208` - `place_entity()` task placement
- `deps/linux/kernel/sched/fair.c:1025-1047` - deadline update formula

### Core Concepts

#### Virtual Runtime (vruntime)

Tracks how much CPU time a task has consumed, weighted by priority.

**Kernel Formula** (from `fair.c:260-296`, `calc_delta_fair()`):
```c
// Delta execution time scaled by weight
vruntime += calc_delta_fair(delta_exec, curr);

// calc_delta_fair computes: delta * NICE_0_LOAD / se->load.weight
// Where NICE_0_LOAD = 1024 (weight for nice=0)
//
// Full formula with fixed-point math:
// vruntime += delta_exec * NICE_0_LOAD / task_weight
//
// Using inverse weight for efficiency:
// result = mul_u64_u32_shr(delta_exec, fact * inv_weight, shift)
```

- Higher priority tasks (lower nice) → higher weight → slower vruntime growth
- Lower priority tasks (higher nice) → lower weight → faster vruntime growth

#### Weighted Average Virtual Runtime

The system maintains a weighted average of all tasks' vruntimes.

**Kernel Formula** (from `fair.c:654-675`, `avg_vruntime()`):
```c
u64 avg_vruntime(struct cfs_rq *cfs_rq)
{
    struct sched_entity *curr = cfs_rq->curr;
    s64 avg = cfs_rq->avg_vruntime;
    long load = cfs_rq->avg_load;

    if (curr && curr->on_rq) {
        unsigned long weight = scale_load_down(curr->load.weight);
        avg += entity_key(cfs_rq, curr) * weight;
        load += weight;
    }

    if (load) {
        if (avg < 0)
            avg -= (load - 1);  // Left bias for fairness
        avg = div_s64(avg, load);
    }

    return cfs_rq->zero_vruntime + avg;

    // Mathematical form:
    //   V = (Σ v_i * w_i) / (Σ w_i)
    //   (weighted average of all entity vruntimes)
}
```

Where:
- `v_i` = task i's vruntime
- `w_i` = task i's weight
- `V` = weighted average vruntime

#### Lag

Lag measures how far behind (negative lag) or ahead (positive lag) a task is relative to its fair share.

**Kernel Formula** (from `fair.c:693-703`, `update_entity_lag()`):
```c
void update_entity_lag(struct cfs_rq *cfs_rq, struct sched_entity *se)
{
    s64 vlag, limit;

    // vlag = V - v_i (average minus this entity's vruntime)
    vlag = avg_vruntime(cfs_rq) - se->vruntime;

    // Clamp lag to prevent pathological cases
    // limit = 2 * slice_length, minimum TICK_NSEC
    // EEVDF guarantee: -r_max < lag < max(r_max, q)
    limit = calc_delta_fair(max_t(u64, 2*se->slice, TICK_NSEC), se);

    se->vlag = clamp(vlag, -limit, limit);
}

// Mathematical form:
//   lag_i = w_i * (V - v_i)
// Simplified (weight factored into vlag calculation):
//   vlag_i = V - v_i
```

- `lag < 0` / `vlag < 0`: Task has received less CPU than fair share (eligible)
- `lag > 0` / `vlag > 0`: Task has received more CPU than fair share (not eligible)

#### Eligibility

A task is **eligible** when its virtual runtime is at or behind the average.

**Kernel Formula** (from `fair.c:738-741`, `entity_eligible()`):
```c
int entity_eligible(struct cfs_rq *cfs_rq, struct sched_entity *se)
{
    // lag_i >= 0 <=> V >= v_i (entity has accumulated less service than owed)
    return vruntime_eligible(cfs_rq, se->vruntime);
}

// A task is eligible when: vlag >= 0 (equivalently: V >= v_i)
// This means the task deserves CPU time.
```

#### Deadline

Each task has a deadline computed from its vruntime and allocated slice.

**Kernel Formula** (from `fair.c:1025-1047`):
```c
// EEVDF Deadline Formula:
//   deadline = vruntime + calc_delta_fair(slice, se)
//
// Mathematical form:
//   vd_i = v_i + r_i / w_i
//
// Where:
//   vd_i = virtual deadline
//   v_i = virtual runtime
//   r_i = request time (se->slice, default 700µs)
//   w_i = weight (task weight based on nice value)

se->deadline = se->vruntime + calc_delta_fair(se->slice, se);

// Default slice: sysctl_sched_base_slice = 700000ULL (700 microseconds)
```

### EEVDF Selection Algorithm

**Kernel Implementation** (from `fair.c:918-992`, `__pick_eevdf()`):

The kernel uses an O(log n) augmented RB-tree that maintains `min_vruntime` at each node for efficient pruning:

```c
static struct sched_entity *__pick_eevdf(struct cfs_rq *cfs_rq, bool protect)
{
    // Algorithm:
    // 1. Check leftmost entity (earliest deadline in tree)
    // 2. If eligible (lag >= 0), return it immediately
    // 3. Otherwise traverse tree searching for eligible entity
    // 4. Among eligible entities, pick earliest deadline
    // 5. Compare with current task for fairness (protection slice)
    //
    // Tree property: min_vruntime = min(se->vruntime, left->min, right->min)
    // This enables tree pruning through eligibility checks
}
```

**Simplified for sched_ext** (BPF can't use RB-trees, use DSQ vtime ordering):

```c
// Conceptual EEVDF selection within a tier/queue
struct task_struct *select_eevdf_task(u64 dsq_id)
{
    struct task_struct *best = NULL;
    struct task_struct *p;
    u64 best_deadline = U64_MAX;
    u64 avg_vruntime = compute_avg_vruntime(dsq_id);

    // Iterate over tasks in DSQ (simplified; real kernel uses RB-tree)
    bpf_for_each_task_in_dsq(dsq_id, p) {
        struct task_ctx *tctx = get_task_ctx(p);
        if (!tctx)
            continue;

        // Check eligibility: lag = V - v_i
        s64 lag = (s64)(avg_vruntime - tctx->vruntime);

        if (lag >= 0) {
            // Task is eligible
            if (tctx->deadline < best_deadline) {
                best = p;
                best_deadline = tctx->deadline;
            }
        }
    }

    // If no eligible task, pick task with earliest deadline anyway
    if (!best) {
        bpf_for_each_task_in_dsq(dsq_id, p) {
            struct task_ctx *tctx = get_task_ctx(p);
            if (!tctx)
                continue;

            if (tctx->deadline < best_deadline) {
                best = p;
                best_deadline = tctx->deadline;
            }
        }
    }

    return best;
}

// Compute weighted average vruntime for DSQ
static u64 compute_avg_vruntime(u64 dsq_id)
{
    u64 sum_weighted_vruntime = 0;
    u64 sum_weight = 0;
    struct task_struct *p;

    bpf_for_each_task_in_dsq(dsq_id, p) {
        struct task_ctx *tctx = get_task_ctx(p);
        if (!tctx)
            continue;

        u32 weight = p->scx.weight;
        sum_weighted_vruntime += tctx->vruntime * weight;
        sum_weight += weight;
    }

    if (sum_weight == 0)
        return 0;

    return sum_weighted_vruntime / sum_weight;
}
```

### BPF Implementation Challenges

**Challenge**: Full EEVDF requires augmented RB-trees (min_vruntime, min_deadline tracking), which are complex in BPF.

**Solution**: Use tier-based approximation:
1. **Tier queues** approximate priority classes
2. Within each tier, use **FIFO** or **simple vruntime ordering**
3. **Eligibility check** at tier level (boost starved tasks)

**Practical Implementation**:

```c
// Store per-tier average vruntime in BPF map
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, NUM_TIERS);
    __type(key, u32);
    __type(value, u64);  // avg_vruntime for this tier
} tier_avg_vruntime SEC(".maps");

// Update avg_vruntime when task stops
void update_tier_avg_vruntime(u8 tier, u64 task_vruntime, u32 weight)
{
    u64 *avg = bpf_map_lookup_elem(&tier_avg_vruntime, &tier);
    if (!avg)
        return;

    // Simple EMA: avg = 0.9 * avg + 0.1 * task_vruntime
    *avg = (*avg * 9 + task_vruntime) / 10;
}

// Check eligibility in stopping()
bool is_task_eligible(struct task_ctx *tctx)
{
    u64 *avg = bpf_map_lookup_elem(&tier_avg_vruntime, &tctx->tier);
    if (!avg)
        return true;  // Default: eligible

    s64 lag = (s64)(*avg - tctx->vruntime);
    return lag >= 0;  // Eligible if lag >= 0
}
```

---

## PELT-Equivalent Load Tracking

### Overview

**PELT** (Per-Entity Load Tracking) is the kernel's mechanism for tracking task and CPU utilization with geometric decay.

**Key Idea**: Recent activity matters more than distant past. Use exponential decay: `y^32 = 0.5` (half-life of 32ms).

**Kernel Reference Files**:
- `deps/linux/kernel/sched/pelt.c:32-56` - `decay_load()` decay function
- `deps/linux/kernel/sched/pelt.c:58-79` - `__accumulate_pelt_segments()` geometric series
- `deps/linux/kernel/sched/pelt.c:102-150` - `accumulate_sum()` main update function
- `deps/linux/kernel/sched/pelt.h:1-16` - PELT constants and precomputed tables
- `deps/linux/kernel/sched/sched-pelt.h:1-16` - Decay factor tables

**Kernel PELT Constants**:
```c
// From sched-pelt.h
#define LOAD_AVG_PERIOD 32           // 32ms period for 50% decay halflife
#define LOAD_AVG_MAX 47742           // Maximum load value (~2^16)
#define PELT_MIN_DIVIDER 46718       // = LOAD_AVG_MAX - 1024

// Period is 1024µs (~1ms), halflife is 32 periods (32ms)
// y^32 ≈ 0.5, where y ≈ 0.978520621

// Precomputed decay factors: y^n for n < 32
// These are inverse factors for fast multiplication:
static const u32 runnable_avg_yN_inv[] = {
    0xffffffff, 0xfa83b2da, 0xf5257d14, 0xefe4b99a, 0xeac0c6e6,
    0xe5b906e6, 0xe0ccdefb, 0xdbf9d9c8, 0xd73f5a9e, 0xd29cbbf4,
    0xce0c1b33, 0xc98c7fbb, 0xc51d08e0, 0xc0bcc7b9, 0xbc6ae8b1,
    0xb8273045, 0xb3f0a8e4, 0xafc6a2e4, 0xaba847b6, 0xa794d8be,
    0xa38c92e3, 0x9f8eb5c2, 0x9b9a7f3e, 0x97aee7c7, 0x93cc340e,
    0x8ff1b29f, 0x8c1ebd7b, 0x88534ee7, 0x848f8f16, 0x80d3920c,
    0x7d1ed34d, 0x797153cd
};

// Enables: result = mul_u64_u32_shr(val, runnable_avg_yN_inv[n], 32)
```

**Formula**:
```
load_avg(t) = Σ w_i * y^(t - t_i)
```

Where:
- `w_i` = weight at time `t_i`
- `y` = decay factor (~0.978520621, so y^32 ≈ 0.5)
- `t - t_i` = time since contribution (in 1024µs periods)

### Kernel PELT Implementation

**Decay Function** (from `pelt.c:32-56`, `decay_load()`):
```c
// Computes: val * y^n, where y^32 ~= 0.5
// Using formula: y^n = 1/2^(n/PERIOD) * y^(n%PERIOD)
static u64 decay_load(u64 val, u64 n)
{
    if (unlikely(n > LOAD_AVG_PERIOD * 63))
        return 0;  // Decayed to zero

    u64 local_n = n;

    // Fast decay by full periods (shift by 1 = divide by 2)
    if (unlikely(local_n >= LOAD_AVG_PERIOD)) {
        val >>= local_n / LOAD_AVG_PERIOD;  // y^32 = 0.5 = >>1
        local_n %= LOAD_AVG_PERIOD;
    }

    // Fractional period decay with precomputed table
    // val = val * y^local_n
    val = mul_u64_u32_shr(val, runnable_avg_yN_inv[local_n], 32);
    return val;
}
```

**Accumulation Function** (from `pelt.c:102-150`, `accumulate_sum()`):
```c
// Accumulates three parts of time evolution:
//   d1 = remainder of last (incomplete) period
//   d2 = span of full periods (geometric series)
//   d3 = remainder of (incomplete) current period
//
// Formula:
//   u' = (u + d1)*y^p + 1024*Σ_{n=1}^{p-1} y^n + d3*y^0
//      = d1*y^p + 1024*(Σ_{n=0}^{p} y^n - 1 - y^p) + d3

static __always_inline u32 accumulate_sum(u64 delta, struct sched_avg *sa,
       unsigned long load, unsigned long runnable, int running)
{
    u32 contrib = (u32)delta;  // p == 0 (< 1024us)
    u64 periods;

    delta += sa->period_contrib;
    periods = delta / 1024;  // A period is 1024us (~1ms)

    // Step 1: Decay old sums if we crossed period boundaries
    if (periods) {
        sa->load_sum = decay_load(sa->load_sum, periods);
        sa->runnable_sum = decay_load(sa->runnable_sum, periods);
        sa->util_sum = decay_load((u64)(sa->util_sum), periods);

        // Step 2: Accumulate contribution for new periods
        delta %= 1024;
        if (load) {
            contrib = __accumulate_pelt_segments(periods,
                1024 - sa->period_contrib, delta);
        }
    }
    sa->period_contrib = delta;

    // Accumulate weighted contributions
    if (load)
        sa->load_sum += load * contrib;
    if (runnable)
        sa->runnable_sum += runnable * contrib << SCHED_CAPACITY_SHIFT;
    if (running)
        sa->util_sum += contrib << SCHED_CAPACITY_SHIFT;

    return periods;
}
```

**Computing Averages** (from `pelt.h:45-50`):
```c
// Divider ensures smooth transitions at period boundaries
// Divider ranges from 46718 to 47742 (LOAD_AVG_MAX)
static inline u32 get_pelt_divider(struct sched_avg *avg)
{
    return PELT_MIN_DIVIDER + avg->period_contrib;
}

// Average computation:
//   util_avg = util_sum / divider
//   load_avg = load_sum / divider
//   runnable_avg = runnable_sum / divider
```

### PELT Algorithm (Simplified for BPF)

BPF can't use floating point or complex table lookups. Here's a practical approximation:

```c
#define PELT_PERIOD_NS      1024000ULL   // 1024µs = 1.024ms period
#define PELT_HALF_LIFE      32           // 32 periods = 32ms half-life
#define PELT_DECAY_SHIFT    10           // 2^10 = 1024

// Per-task PELT tracking (in task_ctx)
struct pelt_metrics {
    u64 last_update_time;    // Last PELT update timestamp
    u64 period_contrib;      // Contribution within current period
    u32 load_sum;            // Accumulated load (with decay)
    u32 util_sum;            // Accumulated utilization (with decay)
    u32 load_avg;            // Average load
    u32 util_avg;            // Average utilization
};

// Update PELT metrics when task runs
static void update_pelt(struct pelt_metrics *pelt, u64 delta_ns, u64 now,
                        u32 weight, bool running)
{
    u64 delta_sum = delta_ns + pelt->period_contrib;
    u32 periods = delta_sum / PELT_PERIOD_NS;

    // Apply decay for each completed period
    if (periods > 0) {
        // Decay factor: y^periods ≈ (1/2)^(periods/32)
        // Simplified: multiply by 0.5 every 32 periods
        // For practical BPF: decay = 1 - (periods / 64)

        // More accurate: use shift-based decay
        for (u32 i = 0; i < periods && i < 64; i++) {
            // y ≈ 0.978, so y^1 ≈ (1024 - 22) / 1024
            pelt->load_sum = (pelt->load_sum * 1002) >> 10;  // *0.978
            pelt->util_sum = (pelt->util_sum * 1002) >> 10;
        }

        pelt->period_contrib = delta_sum % PELT_PERIOD_NS;
    } else {
        pelt->period_contrib = delta_sum;
    }

    // Add new contribution
    if (running) {
        u32 contrib = (delta_ns * weight) / PELT_PERIOD_NS;
        pelt->load_sum += contrib;
        pelt->util_sum += (delta_ns << PELT_DECAY_SHIFT) / PELT_PERIOD_NS;
    }

    // Compute averages
    // load_avg = load_sum / (time_window in periods)
    // Simplified: use fixed window
    pelt->load_avg = pelt->load_sum >> 10;  // Divide by 1024
    pelt->util_avg = pelt->util_sum >> 10;

    pelt->last_update_time = now;
}

// Integration in stopping()
void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    struct task_ctx *tctx = get_task_ctx(p);
    u64 now = scx_bpf_now();
    u64 delta = now - tctx->last_run_time;

    // Update PELT
    update_pelt(&tctx->pelt, delta, now, p->scx.weight, true);

    // ... rest of stopping() logic
}
```

### Frequency and Capacity Invariance

PELT should be scaled for CPU frequency and capacity:

```c
// Scale delta for CPU frequency and capacity
static u64 scale_delta_for_cpu(u64 delta, s32 cpu)
{
    struct cpu_ctx *cctx = get_cpu_ctx(cpu);
    if (!cctx)
        return delta;

    // Scale for capacity: delta = delta * 1024 / capacity
    delta = (delta * 1024) / cctx->cpu_capacity;

    // Scale for frequency: assume current_freq / max_freq
    // (In practice, read from cpufreq or use fixed scale)
    u32 freq_scale = cctx->freq_scale;  // 0-1024
    delta = (delta * freq_scale) / 1024;

    return delta;
}
```

---

## NUMA Awareness Implementation

### Overview

**NUMA** (Non-Uniform Memory Access): Memory access latency depends on which NUMA node the memory resides on.

- **Local access**: ~50-100ns
- **Cross-node access**: ~100-300ns (2-3x slower)

**Goal**: Keep tasks on the NUMA node where their memory resides.

**Reference**: Kernel `fair.c:task_numa_placement()`, `fair.c:task_numa_migrate()`

### NUMA Fault Tracking (Kernel Approach)

The kernel tracks NUMA faults (page accesses) to determine where a task's memory resides.

**Simplified for sched_ext**:
1. **Approximate via task placement history** - if a task ran on node X for a long time, assume its memory is on node X
2. **Explicit hints from userspace** - read `/proc/<pid>/numa_maps`
3. **Default to current NUMA node**

### NUMA-Aware CPU Selection

Already partially implemented in `select_cpu()` - prefer same NUMA node:

```c
// In select_cpu():
// STEP 3: Try same NUMA node
bpf_for(cpu, 0, MAX_CPUS) {
    cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cpu_ctx)
        continue;

    // Same NUMA node?
    if (cpu_ctx->numa_id == prev_numa) {
        if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
            return cpu;
        }
    }
}
```

### NUMA Load Balancing (Userspace)

```rust
// NUMA-aware load balancing (runs periodically in userspace)
fn numa_balance(domains: &HashMap<DomainType, Vec<Domain>>) {
    let numa_domains = domains.get(&DomainType::NUMA).unwrap();

    for numa_domain in numa_domains {
        let load = numa_domain.total_load;
        let capacity = numa_domain.nr_cpus * 1024;  // Total capacity

        // Check if overloaded (load > 120% capacity)
        if load > capacity * 12 / 10 {
            // Find lightest NUMA node
            let lightest = find_lightest_numa_node(numa_domains, numa_domain.domain_id);

            // Only migrate if difference > 20%
            if lightest.total_load < load * 8 / 10 {
                migrate_tasks_across_numa(numa_domain, lightest);
            }
        }
    }
}

fn migrate_tasks_across_numa(from: &Domain, to: &Domain) {
    // Migration strategy:
    // 1. Select tasks with low NUMA affinity (recently started)
    // 2. Avoid migrating tasks with heavy memory footprint on source node
    // 3. Limit migration rate (max 1% of tasks per interval)

    let max_migrations = (from.nr_tasks / 100).max(1);

    // Trigger migration via BPF map or direct scx_bpf calls
    // (Implementation depends on scheduler design)
}
```

### NUMA Migration Cost

**Kernel constant**: `sysctl_sched_migration_cost = 500µs`

Only migrate if task has been running < 500µs (cache not warm) or load imbalance is severe.

```c
// In select_cpu():
bool allow_numa_migration = false;

if (cache_hot) {
    // Don't migrate across NUMA if cache hot
    allow_numa_migration = false;
} else if (severe_imbalance) {
    // Allow migration if severe imbalance
    allow_numa_migration = true;
} else {
    // Allow migration for new/short-running tasks
    u64 runtime = tctx->sum_exec_runtime;
    allow_numa_migration = runtime < MIGRATION_COST_NS;
}
```

---

## LLC-Aware Scheduling

### Overview

**LLC** (Last-Level Cache, typically L3) is shared among CPUs in a domain (typically a chiplet or CCX).

- **LLC size**: 32-128MB (varies by CPU)
- **LLC access**: ~20-50ns
- **Cross-LLC access**: ~100-200ns (via inter-chip link)

**Goal**: Keep related tasks (threads of same process) in same LLC domain for cache sharing.

### LLC Domain Utilization

Track per-LLC load to make placement decisions:

```c
// Per-LLC domain tracking
struct llc_domain {
    u32 llc_id;
    u32 nr_cpus;
    u64 cpu_mask[MAX_CPUS/64];
    
    // Load metrics
    u32 nr_running_tasks;
    u64 total_util;
    u64 total_load;
    
    // Statistics
    u64 nr_enqueues;
    u64 nr_migrations_in;
    u64 nr_migrations_out;
};

// Map: llc_id -> llc_domain
struct {
    __uint(type, BPF_MAP_TYPE_HASH);
    __uint(max_entries, 64);  // Max 64 LLC domains
    __type(key, u32);
    __type(value, struct llc_domain);
} llc_domains SEC(".maps");
```

### LLC-Aware select_cpu()

**Already implemented in earlier select_cpu()** - searches same LLC first:

```c
// STEP 2: Search same LLC for idle CPU
bpf_for(cpu, 0, MAX_CPUS) {
    cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cpu_ctx)
        continue;

    // Same LLC?
    if (cpu_ctx->llc_id == prev_llc) {
        if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
            return cpu;
        }
    }
}
```

### LLC Load Balancing

Only migrate across LLC boundaries if:
1. Source LLC is heavily loaded (> 130% capacity)
2. Destination LLC is lightly loaded (< 70% capacity)
3. Task is not cache-hot

```rust
// LLC load balancing (userspace)
fn llc_balance(domains: &Vec<Domain>) {
    // Find most loaded and least loaded LLC domains
    let mut sorted = domains.clone();
    sorted.sort_by_key(|d| d.total_util);

    let lightest = &sorted[0];
    let heaviest = &sorted[sorted.len() - 1];

    // Check threshold
    let heavy_util = (heaviest.total_util * 100) / (heaviest.nr_cpus as u64 * 1024);
    let light_util = (lightest.total_util * 100) / (lightest.nr_cpus as u64 * 1024);

    if heavy_util > 130 && light_util < 70 {
        // Trigger migration
        migrate_across_llc(heaviest, lightest);
    }
}
```

### LLC DSQ Sharding for Large Systems

On systems with many cores per LLC (e.g., 16+ cores sharing L3), a single DSQ per LLC can become a lock contention bottleneck. Consider sharding the DSQ.

**When to Shard**:
- Systems with >12-16 cores per LLC
- High-throughput workloads with frequent enqueue/dispatch
- Server CPUs (EPYC, Xeon) with large core counts per LLC
- Observed symptoms: high dispatch latency, spinlock contention in perf

**Sharding Strategies**:
- 2-4 DSQs per LLC (shard by cpu_id % num_shards)
- Power-of-2 sharding for fast modulo (use bitwise AND)
- Each shard handles a subset of CPUs within the LLC
- Dispatch checks local shard first, then steals from sibling shards

**Implementation**:

```c
// Instead of: dsq_id = llc_id
// Use: dsq_id = (llc_id * NUM_SHARDS) + (cpu_id % NUM_SHARDS)

// Configurable via userspace - passed to BPF via rodata or map
const volatile u32 llc_shard_count = 4;  // Default, overridden by CLI

#define DSQ_ID(llc, cpu) ((llc) * llc_shard_count + ((cpu) & (llc_shard_count - 1)))

// In dispatch - check local shard first, then steal from siblings
s32 BPF_STRUCT_OPS(codex_dispatch, s32 cpu, struct task_struct *prev)
{
    struct cpu_ctx *cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
    if (!cpu_ctx)
        return 0;

    u32 llc_id = cpu_ctx->llc_id;
    u32 local_shard = DSQ_ID(llc_id, cpu);

    // Try local shard first
    if (scx_bpf_dsq_nr_queued(local_shard) > 0) {
        scx_bpf_consume(local_shard);
        return 0;
    }

    // Steal from sibling shards in same LLC
    bpf_for(i, 0, llc_shard_count) {
        u32 shard = (llc_id * llc_shard_count) + i;
        if (shard != local_shard && scx_bpf_dsq_nr_queued(shard) > 0) {
            scx_bpf_consume(shard);
            return 0;
        }
    }

    // Fall back to global DSQ
    scx_bpf_consume(GLOBAL_DSQ);
    return 0;
}
```

**Configuration** (MUST be configurable):

```rust
// CLI argument
#[arg(long, default_value = "0")]
llc_shards: u32,  // 0 = auto-detect

// Auto-detection logic
fn determine_llc_shards(cores_per_llc: u32) -> u32 {
    match cores_per_llc {
        0..=12 => 1,   // No sharding needed
        13..=24 => 2,  // Light sharding
        25..=48 => 4,  // Moderate sharding
        _ => 8,        // Heavy sharding for large server CPUs
    }
}
```

**TOML config**:
```toml
[topology]
# LLC DSQ shard count (0 = auto-detect based on cores-per-LLC)
llc_shards = 0
```

**Trade-offs**:
- More shards = less contention but more stealing overhead
- Fewer shards = simpler but may bottleneck on large systems
- Start with auto-detection, profile to tune

---

## Big/Little (P/E Core) Support

### Overview

**Hybrid architectures** (Intel Alder Lake+, ARM big.LITTLE) have:
- **P-cores** (Performance): High frequency, high power, high capacity
- **E-cores** (Efficiency): Lower frequency, lower power, lower capacity

**Capacity ratio**: P-cores typically 1.5-2x capacity of E-cores.

**Goal**: Match task requirements to core type:
- **Latency-critical, interactive** → P-cores
- **Throughput, batch** → E-cores

**Reference**: `scx_lavd`, Kernel `fair.c:asym_cap_list`

### Core Type Detection

Already covered in topology detection - classify by CPU capacity:

```rust
fn classify_core_type(capacity: u32) -> CoreType {
    if capacity >= 900 {
        CoreType::Performance  // P-core
    } else if capacity <= 600 {
        CoreType::Efficiency   // E-core
    } else {
        CoreType::Unknown
    }
}
```

### Task-to-Core-Type Mapping

**Heuristics**:
1. **Latency-critical tasks** → P-cores
   - Input handlers, audio, video decode, UI rendering
   - Detected by: sparse score >= 90, short runtime (< 500µs)

2. **Interactive tasks** → P-cores (if available)
   - Games, browsers, IDEs
   - Detected by: voluntary context switches, moderate runtime

3. **Throughput tasks** → E-cores (if available)
   - Compilation, encoding, batch processing
   - Detected by: long runtime (> 5ms), low voluntary switches

4. **Background tasks** → E-cores
   - Background services, daemons
   - Detected by: nice > 0, low priority tier

**Implementation in select_cpu()**:

```c
// STEP 4: P/E core selection
if (tctx->latency_critical || tctx->interactive) {
    // Prefer P-cores
    bpf_for(cpu, 0, MAX_CPUS) {
        cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
        if (!cpu_ctx || cpu_ctx->core_type != 1)  // Not P-core
            continue;

        if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
            return cpu;
        }
    }
} else {
    // Prefer E-cores for batch work
    bpf_for(cpu, 0, MAX_CPUS) {
        cpu_ctx = bpf_map_lookup_elem(&cpu_data, &cpu);
        if (!cpu_ctx || cpu_ctx->core_type != 0)  // Not E-core
            continue;

        if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
            return cpu;
        }
    }
}
```

### Misfit Task Detection

A task is **misfit** when:
- It's running on an E-core but needs more compute (high utilization, long runtime)
- It should be migrated to a P-core

```c
// In stopping() or tick():
void detect_misfit_task(struct task_ctx *tctx, s32 cpu)
{
    struct cpu_ctx *cctx = get_cpu_ctx(cpu);
    if (!cctx)
        return;

    // Task on E-core?
    if (cctx->core_type == 0) {  // E-core
        // Check if task is compute-intensive
        if (tctx->util_avg > 800 && tctx->avg_runtime_us > 2000) {
            // Misfit! Mark for migration to P-core
            tctx->misfit = 1;
            tctx->preferred_core_type = 1;  // Prefer P-core
        }
    }

    // Task on P-core?
    if (cctx->core_type == 1) {  // P-core
        // Check if task is light (could run on E-core)
        if (tctx->util_avg < 200 && tctx->avg_runtime_us < 500) {
            // Could move to E-core to save power
            tctx->preferred_core_type = 0;  // Prefer E-core
        }
    }
}
```

---

## Process/Thread Stickiness and Cache Locality

**THIS IS CRITICAL FOR PERFORMANCE!**

### Overview

**Problem**: Context switches and migrations destroy CPU cache:
- **L1 cache**: 32-64KB, ~4 cycles access, **destroyed on migration**
- **L2 cache**: 256KB-1MB, ~12 cycles access, **destroyed on migration**
- **L3/LLC cache**: 8-128MB, ~40 cycles access, **partially destroyed on cross-LLC migration**

**Cost of cold cache**: 10-100x slower memory access (4ns → 100ns)

**Solution**: Keep processes/threads "sticky" to CPUs and cache domains.

**Reference**: `scx_layered` (strong per-layer stickiness), `scx_prev`, kernel `select_task_rq_fair()`

### Stickiness Strategies

#### 1. Per-Task CPU Affinity (Preferred CPU)

Track the last CPU where a task ran and prefer it for future wakeups.

**Already implemented in select_cpu()**:

```c
// STEP 1: Check previous CPU (cache locality)
if (cache_hot && bpf_cpumask_test_cpu(prev_cpu, p->cpus_ptr)) {
    if (scx_bpf_test_and_clear_cpu_idle(prev_cpu)) {
        // Previous CPU is idle AND cache-hot!
        tctx->preferred_cpu = prev_cpu;
        return prev_cpu;
    }

    // Previous CPU busy but cache-hot
    if (prev_ctx->nr_running <= 1) {
        // Lightly loaded, stay for cache warmth
        return prev_cpu;
    }
}
```

**Key fields in task_ctx**:
```c
s32 preferred_cpu;      // Last CPU task ran on
u32 cache_hot_ts;       // Timestamp when task last ran
s32 preferred_llc;      // Preferred LLC domain
s32 preferred_numa;     // Preferred NUMA node
```

#### 2. Thread Group Stickiness (scx_layered approach)

Keep all threads of a process (same TGID) in the **same LLC domain** for maximum cache sharing.

**Benefits**:
- Threads share data via L3 cache (~40ns access)
- Avoid cross-LLC communication (~200ns latency)
- Better for multi-threaded workloads (games, databases, browsers)

**Implementation**:

```c
// Track thread group LLC affinity
struct tgid_llc_affinity {
    u32 tgid;
    s32 preferred_llc;      // LLC where most threads run
    u32 thread_count;       // Threads in this LLC
    u64 last_update_time;
};

struct {
    __uint(type, BPF_MAP_TYPE_HASH);
    __uint(max_entries, 16384);
    __type(key, u32);  // tgid
    __type(value, struct tgid_llc_affinity);
} tgid_llc_map SEC(".maps");

// Update thread group affinity when task runs
void update_tgid_llc_affinity(struct task_struct *p, s32 cpu)
{
    struct cpu_ctx *cctx = get_cpu_ctx(cpu);
    if (!cctx)
        return;

    u32 tgid = p->tgid;
    struct tgid_llc_affinity *aff = bpf_map_lookup_elem(&tgid_llc_map, &tgid);

    if (!aff) {
        // Create new affinity entry
        struct tgid_llc_affinity new_aff = {
            .tgid = tgid,
            .preferred_llc = cctx->llc_id,
            .thread_count = 1,
            .last_update_time = scx_bpf_now(),
        };
        bpf_map_update_elem(&tgid_llc_map, &tgid, &new_aff, BPF_NOEXIST);
    } else {
        // Update affinity
        if (aff->preferred_llc == cctx->llc_id) {
            // Same LLC - reinforce affinity
            aff->thread_count++;
        } else {
            // Different LLC - decay old affinity
            if (aff->thread_count > 0)
                aff->thread_count--;

            // Switch affinity if threshold crossed
            if (aff->thread_count == 0) {
                aff->preferred_llc = cctx->llc_id;
                aff->thread_count = 1;
            }
        }
        aff->last_update_time = scx_bpf_now();
    }
}

// Use thread group affinity in select_cpu()
s32 select_cpu_with_tgid_affinity(struct task_struct *p, s32 prev_cpu)
{
    struct tgid_llc_affinity *aff = bpf_map_lookup_elem(&tgid_llc_map, &p->tgid);
    if (!aff)
        return -1;  // No affinity

    s32 preferred_llc = aff->preferred_llc;

    // Search for idle CPU in preferred LLC
    bpf_for(cpu, 0, MAX_CPUS) {
        struct cpu_ctx *cctx = get_cpu_ctx(cpu);
        if (!cctx || cctx->llc_id != preferred_llc)
            continue;

        if (!bpf_cpumask_test_cpu(cpu, p->cpus_ptr))
            continue;

        if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
            return cpu;
        }
    }

    return -1;  // No idle CPU in preferred LLC
}
```

**Integration into select_cpu()**:

```c
s32 BPF_STRUCT_OPS(sched_select_cpu, struct task_struct *p,
                    s32 prev_cpu, u64 wake_flags)
{
    // ... existing cache-hot check ...

    // STEP 2.5: Thread group stickiness (NEW!)
    s32 tgid_cpu = select_cpu_with_tgid_affinity(p, prev_cpu);
    if (tgid_cpu >= 0)
        return tgid_cpu;

    // ... rest of select_cpu() ...
}
```

#### 3. Layer-Based Stickiness (scx_layered approach)

**Concept**: Assign tasks to "layers" (groups) and keep each layer confined to specific CPUs/LLC domains.

**Example layers**:
- **Layer 0 (Interactive)**: Browsers, games → CPUs 0-7 (LLC 0)
- **Layer 1 (Development)**: IDEs, compilers → CPUs 8-15 (LLC 1)
- **Layer 2 (Background)**: Services → CPUs 16-19

**Benefits**:
- Isolate workloads to prevent cache pollution
- Dedicated resources per workload type
- Predictable performance

**Simplified Implementation**:

```c
#define MAX_LAYERS 8

struct layer_config {
    u32 layer_id;
    char name[32];
    u64 cpu_mask[MAX_CPUS/64];  // CPUs allowed for this layer
    u32 nr_cpus;
    
    // Classification rules
    bool match_tgid[256];   // Specific process groups
    bool match_comm[256];   // Process names
    s32 nice_min, nice_max; // Nice value range
};

struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, MAX_LAYERS);
    __type(key, u32);
    __type(value, struct layer_config);
} layer_configs SEC(".maps");

// Classify task into layer
u32 classify_task_layer(struct task_struct *p)
{
    // Check each layer's classification rules
    bpf_for(layer_id, 0, MAX_LAYERS) {
        struct layer_config *cfg = bpf_map_lookup_elem(&layer_configs, &layer_id);
        if (!cfg)
            continue;

        // Match by TGID
        if (cfg->match_tgid[p->tgid % 256])
            return layer_id;

        // Match by comm (process name)
        // (Simplified - real implementation parses p->comm)

        // Match by nice value
        if (p->static_prio >= cfg->nice_min && p->static_prio <= cfg->nice_max)
            return layer_id;
    }

    return 0;  // Default layer
}

// select_cpu() restricted to layer CPUs
s32 select_cpu_in_layer(struct task_struct *p, u32 layer_id)
{
    struct layer_config *cfg = bpf_map_lookup_elem(&layer_configs, &layer_id);
    if (!cfg)
        return -1;

    // Search for idle CPU within layer's CPU mask
    bpf_for(cpu, 0, MAX_CPUS) {
        // Check if CPU is in layer's mask
        u32 word_idx = cpu / 64;
        u32 bit_idx = cpu % 64;
        if (!(cfg->cpu_mask[word_idx] & (1ULL << bit_idx)))
            continue;

        if (!bpf_cpumask_test_cpu(cpu, p->cpus_ptr))
            continue;

        if (scx_bpf_test_and_clear_cpu_idle(cpu)) {
            return cpu;
        }
    }

    return -1;
}
```

#### 4. Cache Warmth Duration

**How long is cache "warm"?**

Cache warmth duration depends heavily on **cache size**. Different CPU architectures have vastly different L3 cache sizes:

| CPU Type | L3 Cache Size | Hot Threshold | Warm Threshold | Cold Threshold |
|----------|---------------|---------------|----------------|----------------|
| **Standard Desktop** (Intel 12-14th gen, AMD Zen 3/4) | 24-32MB | 5ms | 20ms | 50ms |
| **AMD X3D (3D V-Cache)** (5800X3D, 7800X3D, 9800X3D) | 96-128MB | **15ms** | **50ms** | **100ms** |
| **Server/HEDT** (Threadripper, EPYC, Xeon) | 64-256MB | 20ms | 100ms | 200ms |
| **Mobile/Embedded** | 8-16MB | 3ms | 10ms | 30ms |

**AMD X3D Cache Insight**: The 3x larger cache (96-128MB vs 32MB) means data stays resident ~3x longer. Tasks that were "cold" on a standard CPU may still be "warm" on X3D!

| Cache Level | Size | Decay Time | Default Threshold |
|-------------|------|------------|-------------------|
| L1 | 32-64KB | ~100µs | Don't track (too short) |
| L2 | 256KB-1MB | ~1-2ms | 2ms threshold |
| L3/LLC | 8-128MB | ~5-100ms | **Adaptive** (see below) |

**Cache Size Detection** (from sysfs):
```c
// Userspace: Read cache size from sysfs
// /sys/devices/system/cpu/cpu0/cache/index3/size → "32768K" or "98304K"
// /sys/devices/system/cpu/cpu0/cache/index3/level → "3" (L3)
// /sys/devices/system/cpu/cpu0/cache/index3/shared_cpu_list → "0-7"

u64 detect_l3_cache_size_kb(void) {
    // Parse /sys/devices/system/cpu/cpu0/cache/index*/size for level 3
    // Return size in KB
}

// Calculate adaptive thresholds based on cache size
void calculate_cache_thresholds(u64 l3_cache_kb, struct cache_thresholds *out) {
    if (l3_cache_kb >= 96 * 1024) {
        // AMD X3D: 96-128MB L3 - 3x cache = 3x residency
        out->hot_ns = 15000000ULL;   // 15ms
        out->warm_ns = 50000000ULL;  // 50ms
        out->cold_ns = 100000000ULL; // 100ms
    } else if (l3_cache_kb >= 64 * 1024) {
        // Large cache: Server/HEDT
        out->hot_ns = 20000000ULL;   // 20ms
        out->warm_ns = 100000000ULL; // 100ms
        out->cold_ns = 200000000ULL; // 200ms
    } else if (l3_cache_kb >= 24 * 1024) {
        // Standard desktop: 24-32MB
        out->hot_ns = 5000000ULL;    // 5ms
        out->warm_ns = 20000000ULL;  // 20ms
        out->cold_ns = 50000000ULL;  // 50ms
    } else {
        // Small cache: Mobile/embedded
        out->hot_ns = 3000000ULL;    // 3ms
        out->warm_ns = 10000000ULL;  // 10ms
        out->cold_ns = 30000000ULL;  // 30ms
    }
}
```

**BPF Implementation** (thresholds loaded from userspace via BPF maps):

```c
// Thresholds set by userspace based on detected cache size
const volatile u64 cache_hot_threshold_ns = 5000000ULL;   // Default: 5ms
const volatile u64 cache_warm_threshold_ns = 20000000ULL; // Default: 20ms
const volatile u64 cache_cold_threshold_ns = 50000000ULL; // Default: 50ms

bool is_cache_hot(struct task_ctx *tctx, u64 now)
{
    u64 delta = now - tctx->cache_hot_ts;
    return delta < cache_hot_threshold_ns;
}

bool is_cache_warm(struct task_ctx *tctx, u64 now)
{
    u64 delta = now - tctx->cache_hot_ts;
    return delta < cache_warm_threshold_ns;
}

bool is_cache_cold(struct task_ctx *tctx, u64 now)
{
    u64 delta = now - tctx->cache_hot_ts;
    return delta >= cache_cold_threshold_ns;
}
```

**Cross-CCD/Chiplet Considerations** (AMD Zen multi-die):

AMD chiplet designs (Zen 2+) have additional latency when accessing data across CCDs (Core Complex Dies). Even within the same NUMA node, cross-CCD migrations are more expensive.

```c
// Cross-CCD migration penalty (AMD chiplet designs)
// Same CCD: L3 access ~40 cycles (~12ns)
// Cross-CCD: L3 access + IF hop ~80-100 cycles (~25-30ns)
//
// Track per-task CCD affinity separately from LLC affinity:
struct task_ctx {
    // ...
    s32 preferred_ccd;     // Preferred CCD (AMD chiplet)
    u8 ccd_migrations;     // Count of cross-CCD migrations
    // ...
};

// Prefer same-CCD scheduling even if slightly imbalanced
bool should_prefer_same_ccd(struct task_ctx *tctx, s32 target_cpu) {
    if (tctx->preferred_ccd < 0)
        return false;  // No CCD preference yet

    s32 target_ccd = cpu_to_ccd_id(target_cpu);
    if (target_ccd == tctx->preferred_ccd)
        return true;   // Same CCD - prefer this

    // Allow cross-CCD only if cache is cold or load imbalance severe
    return false;
}
```

#### 5. Migration Cost Awareness

**Kernel migration cost**: 500µs default

Only allow migration if:
1. Task hasn't run recently (cache already cold)
2. Load imbalance is severe (> 30% difference)
3. Task explicitly requests different CPU (affinity change)

```c
bool should_allow_migration(struct task_ctx *tctx, s32 from_cpu, s32 to_cpu)
{
    u64 now = scx_bpf_now();

    // Cache cold? Migration is cheap
    if (is_cache_cold(tctx, now))
        return true;

    // Severe load imbalance?
    struct cpu_ctx *from_ctx = get_cpu_ctx(from_cpu);
    struct cpu_ctx *to_ctx = get_cpu_ctx(to_cpu);

    if (from_ctx && to_ctx) {
        u32 from_load = from_ctx->nr_running;
        u32 to_load = to_ctx->nr_running;

        // Allow if from_cpu has 2+ more tasks than to_cpu
        if (from_load >= to_load + 2)
            return true;
    }

    // Same LLC? Migration is acceptable
    if (from_ctx && to_ctx && from_ctx->llc_id == to_ctx->llc_id)
        return true;

    // Default: don't migrate if cache hot
    return false;
}
```

### Summary: Stickiness Hierarchy

**Priority order** (highest to lowest):
1. **Preferred CPU** (if idle and cache hot) - 0 cycle migration cost
2. **Same LLC** (any idle CPU) - low migration cost (~10-50 cycles)
3. **Same NUMA node** (any idle CPU) - medium migration cost (~100-200 cycles)
4. **Thread group preferred LLC** - medium cost
5. **Layer-restricted CPUs** - variable cost
6. **P/E core preference** - variable cost
7. **Any idle CPU** - highest migration cost

---

## Multi-Tier Priority System

### Overview

A multi-tier system classifies tasks into priority levels based on their behavior and requirements. This provides:
- **Better latency for interactive tasks**
- **Fair throughput for batch tasks**
- **Simplified scheduling** (vs full EEVDF complexity)

**Reference**: `scx_cake` (7-tier system), `scx_layered` (configurable layers), kernel `fair.c` (scheduling classes)

### Tier Design (7-Tier System)

Based on `scx_cake`'s proven design:

| Tier | Name | Target Workload | Slice | Characteristics |
|------|------|-----------------|-------|-----------------|
| **0** | Critical Latency | Input handlers, audio | 1.4ms (0.70x) | Ultra-short bursts (<250µs), score=100 |
| **1** | Realtime | Time-critical services | 1.6ms (0.80x) | Short bursts (>250µs), score=100 |
| **2** | Interactive+ | Games, video decode | 1.8ms (0.90x) | Sparse, score 90-99 |
| **3** | Interactive | UI, browsers | 2.0ms (1.00x) | Medium sparse, score 50-89 (DEFAULT) |
| **4** | Batch | Compilation | 2.2ms (1.10x) | Lower sparse, score 20-49 |
| **5** | Background | Services, daemons | 2.4ms (1.20x) | Low sparse, score 0-19 |
| **6** | Idle | Nice > 10 | 3.0ms (1.50x) | Explicit low priority |

### Tier Classification Algorithm

**Key metric**: **Sparse score** (0-100) - measures task burstiness.

```c
// Compute sparse score (in stopping())
u16 compute_sparse_score(struct task_ctx *tctx, u64 delta_exec)
{
    // Update average runtime using EMA
    u32 runtime_us = delta_exec / 1000;
    s32 diff = (s32)runtime_us - (s32)tctx->avg_runtime_us;
    tctx->avg_runtime_us = (u16)((s32)tctx->avg_runtime_us + (diff >> 3));  // α=1/8

    // Sparse threshold: 125µs (tunable)
    u16 sparse_threshold = 125;

    // Score = 100 - (avg_runtime / threshold)
    u16 score;
    if (tctx->avg_runtime_us < sparse_threshold) {
        score = 100 - ((tctx->avg_runtime_us * 100) / sparse_threshold);
    } else {
        score = 0;  // Not sparse at all
    }

    // Adjust for voluntary context switches (interactive behavior)
    u32 total_switches = tctx->voluntary_switches + tctx->involuntary_switches;
    if (total_switches > 0) {
        u32 voluntary_ratio = (tctx->voluntary_switches * 100) / total_switches;
        if (voluntary_ratio > 50) {
            // Mostly voluntary - boost score
            score = min(100, score + 10);
        }
    }

    return score;
}

// Classify task into tier
u8 compute_task_tier(struct task_ctx *tctx, struct task_struct *p)
{
    u16 score = tctx->sparse_score;
    u16 runtime_us = tctx->avg_runtime_us;

    // Explicit nice-based classification
    if (p->static_prio > 130) {  // Nice > 10
        return 6;  // Tier 6: Idle
    }

    if (p->static_prio < 110) {  // Nice < -10
        return min(2, score / 50);  // Boost to tier 0-2
    }

    // Behavior-based classification
    if (score >= 100 && runtime_us < 250) {
        return 0;  // Tier 0: Critical Latency
    }

    if (score >= 100 && runtime_us >= 250) {
        return 1;  // Tier 1: Realtime
    }

    if (score >= 90) {
        return 2;  // Tier 2: Interactive+
    }

    if (score >= 50) {
        return 3;  // Tier 3: Interactive (DEFAULT)
    }

    if (score >= 20) {
        return 4;  // Tier 4: Batch
    }

    return 5;  // Tier 5: Background
}
```

### Per-Tier Dispatch Queues

Each tier has its own DSQ (Dispatch Queue):

```c
// Create tier DSQs in init()
s32 BPF_STRUCT_OPS(sched_init)
{
    // Create one DSQ per tier
    bpf_for(tier, 0, NUM_TIERS) {
        s32 ret = scx_bpf_create_dsq(tier, -1);  // -1 = no specific node
        if (ret < 0)
            return ret;
    }

    return 0;
}

// Enqueue to tier-specific DSQ
void BPF_STRUCT_OPS(sched_enqueue, struct task_struct *p, u64 enq_flags)
{
    struct task_ctx *tctx = get_task_ctx(p);
    if (!tctx) {
        scx_bpf_dispatch(p, SCX_DSQ_GLOBAL, SCX_SLICE_DFL, enq_flags);
        return;
    }

    // Use pre-computed tier
    u8 tier = tctx->next_tier;
    u64 slice = tctx->slice;

    // Dispatch to tier queue
    scx_bpf_dispatch(p, tier, slice, enq_flags);
}

// Dispatch from tiers in priority order
void BPF_STRUCT_OPS(sched_dispatch, s32 cpu, struct task_struct *prev)
{
    // Priority order: 0 (highest) to NUM_TIERS-1 (lowest)
    bpf_for(tier, 0, NUM_TIERS) {
        scx_bpf_consume(tier);
    }

    // Fallback to global
    scx_bpf_consume(SCX_DSQ_GLOBAL);
}
```

### Starvation Prevention

**Problem**: Lower tiers may never run if higher tiers always have work.

**Solutions**:

1. **Probabilistic Sampling** (scx_cake approach):
```c
void BPF_STRUCT_OPS(sched_dispatch, s32 cpu, struct task_struct *prev)
{
    u64 now = scx_bpf_now();

    // Every ~16 dispatches, try lower tiers first
    if ((now & 0xF) == 0) {
        // Reverse order for fairness
        bpf_for_reverse(tier, NUM_TIERS-1, 0) {
            scx_bpf_consume(tier);
        }
        return;
    }

    // Normal priority order
    bpf_for(tier, 0, NUM_TIERS) {
        scx_bpf_consume(tier);
    }
}
```

2. **Per-Tier Starvation Tracking**:
```c
struct tier_stats {
    u64 last_dispatch_time;
    u64 total_starvation_time;
    u32 starvation_count;
};

struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, NUM_TIERS);
    __type(key, u32);
    __type(value, struct tier_stats);
} tier_starvation SEC(".maps");

// Check for starved tiers
void BPF_STRUCT_OPS(sched_dispatch, s32 cpu, struct task_struct *prev)
{
    u64 now = scx_bpf_now();

    // Check each tier for starvation
    bpf_for(tier, 0, NUM_TIERS) {
        struct tier_stats *stats = bpf_map_lookup_elem(&tier_starvation, &tier);
        if (!stats)
            continue;

        u64 starvation_time = now - stats->last_dispatch_time;

        // Define per-tier starvation thresholds
        u64 threshold_ns;
        switch (tier) {
            case 0: case 1: threshold_ns = 5000000ULL; break;    // 5ms
            case 2: case 3: threshold_ns = 10000000ULL; break;   // 10ms
            case 4:         threshold_ns = 50000000ULL; break;   // 50ms
            case 5:         threshold_ns = 100000000ULL; break;  // 100ms
            default:        threshold_ns = 200000000ULL; break;  // 200ms
        }

        // If starved, dispatch from this tier immediately
        if (starvation_time > threshold_ns) {
            scx_bpf_consume(tier);
            stats->last_dispatch_time = now;
            stats->starvation_count++;
            return;
        }
    }

    // Normal dispatch
    bpf_for(tier, 0, NUM_TIERS) {
        if (scx_bpf_consume(tier)) {
            struct tier_stats *stats = bpf_map_lookup_elem(&tier_starvation, &tier);
            if (stats)
                stats->last_dispatch_time = now;
            return;
        }
    }
}
```

### Wait Budget (AQM-style)

Track how long tasks wait in queue. Demote tasks that consistently violate wait budgets.

```c
#define WAIT_BUDGET_TIER0     100000ULL    // 100µs
#define WAIT_BUDGET_TIER1     750000ULL    // 750µs
#define WAIT_BUDGET_TIER2    2000000ULL    // 2ms
#define WAIT_BUDGET_TIER3    4000000ULL    // 4ms
#define WAIT_BUDGET_TIER4    8000000ULL    // 8ms
#define WAIT_BUDGET_TIER5   20000000ULL    // 20ms

// Check wait budget in running()
void BPF_STRUCT_OPS(sched_running, struct task_struct *p)
{
    struct task_ctx *tctx = get_task_ctx(p);
    u64 now = scx_bpf_now();

    if (!tctx)
        return;

    // Calculate wait time
    u64 wait_time = now - tctx->last_enqueue_time;

    // Get wait budget for tier
    u64 budget;
    switch (tctx->tier) {
        case 0: budget = WAIT_BUDGET_TIER0; break;
        case 1: budget = WAIT_BUDGET_TIER1; break;
        case 2: budget = WAIT_BUDGET_TIER2; break;
        case 3: budget = WAIT_BUDGET_TIER3; break;
        case 4: budget = WAIT_BUDGET_TIER4; break;
        case 5: budget = WAIT_BUDGET_TIER5; break;
        default: budget = U64_MAX; break;  // No limit
    }

    // Check violation
    if (wait_time > budget) {
        tctx->wait_budget_violations++;

        // After 3 violations, demote tier
        if (tctx->wait_budget_violations >= 3) {
            if (tctx->next_tier < NUM_TIERS - 1) {
                tctx->next_tier++;
                tctx->sparse_score = max(0, tctx->sparse_score - 10);
            }
            tctx->wait_budget_violations = 0;
        }
    } else {
        // Reset violation counter on success
        tctx->wait_budget_violations = 0;
    }
}
```

---

## Load Balancing Algorithms

### Overview

Load balancing ensures CPUs are evenly utilized. Without it:
- Some CPUs idle while others overloaded
- Poor throughput and latency
- Wasted resources

> **⚠️ CRITICAL REQUIREMENT**: Per the `bootstrap.lol` specification, **ALL load balancing logic MUST be implemented in BPF**, not in Rust userspace. This ensures low-latency decisions and avoids BPF↔userspace communication overhead. The only role for userspace is initial topology discovery and configuration.

**Goals**:
1. **Idle balancing**: Fill idle CPUs immediately (in BPF `dispatch()`)
2. **Periodic balancing**: Not needed - handled in BPF hot path
3. **Active balancing**: Move tasks from overloaded CPUs (in BPF `tick()` or `enqueue()`)
4. **NUMA/LLC awareness**: Prefer local migrations (in BPF `select_cpu()`)

**Reference**: `scx_rusty` (for patterns, but adapt to BPF-only), `scx_p2dq`, kernel `fair.c:load_balance()`

### Load Metrics (BPF Implementation)

```c
// Per-domain load tracking (in BPF maps)
struct domain_load {
    u32 nr_running;      // Tasks currently running
    u32 nr_queued;       // Tasks waiting in queues
    u64 total_util;      // Sum of task utilizations
    u64 total_load;      // Sum of task loads
    u64 capacity;        // Total CPU capacity (nr_cpus * 1024)
} __attribute__((aligned(64)));

// BPF map for domain loads
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __type(key, u32);
    __type(value, struct domain_load);
    __uint(max_entries, MAX_DOMAINS);
} domain_loads SEC(".maps");

static __always_inline u32 domain_utilization_pct(struct domain_load *dl)
{
    if (dl->capacity == 0)
        return 0;
    return (u32)((dl->total_util * 100) / dl->capacity);
}

static __always_inline bool is_overloaded(struct domain_load *dl)
{
    return domain_utilization_pct(dl) > 120;  // >120% utilized
}

static __always_inline bool is_underloaded(struct domain_load *dl)
{
    return domain_utilization_pct(dl) < 70;   // <70% utilized
}
```

### Idle Balancing (in BPF dispatch)

When a CPU goes idle, immediately pull work from busiest domain. This happens in the BPF `dispatch()` callback:

```c
// Called when a CPU needs work
void BPF_STRUCT_OPS(codex_dispatch, s32 cpu, struct task_struct *prev)
{
    u32 my_dom = cpu_to_domain_id(cpu);
    struct domain_load *my_load, *other_load;
    u32 busiest_dom = my_dom;
    u64 busiest_util = 0;

    my_load = bpf_map_lookup_elem(&domain_loads, &my_dom);
    if (!my_load)
        goto consume_local;

    u32 my_util_pct = domain_utilization_pct(my_load);

    // Find busiest domain using O(n) scan (n is small, ~8-16 domains)
    bpf_for(dom, 0, nr_domains) {
        if (dom == my_dom)
            continue;

        other_load = bpf_map_lookup_elem(&domain_loads, &dom);
        if (!other_load)
            continue;

        u64 util = other_load->total_util;
        if (util > busiest_util) {
            busiest_util = util;
            busiest_dom = dom;
        }
    }

    // Only steal if significant imbalance (>30% difference)
    other_load = bpf_map_lookup_elem(&domain_loads, &busiest_dom);
    if (other_load) {
        u32 other_util_pct = domain_utilization_pct(other_load);
        if (other_util_pct > my_util_pct + 30) {
            // Consume from busiest domain's DSQ
            if (scx_bpf_dsq_move_to_local(busiest_dom))
                return;
        }
    }

consume_local:
    // Consume from local domain first
    scx_bpf_dsq_move_to_local(my_dom);
}
```

### Pick-2 Load Balancing (scx_p2dq approach)

**Algorithm**:
1. Randomly select 2 domains
2. Find which is busier
3. Steal work from busier to local domain

**Benefits**:
- Simple and fast
- Good average-case performance
- Scales well with domain count

```rust
fn pick2_balance(my_domain_id: u32, domains: &[Domain]) -> Option<TaskMigration> {
    if domains.len() < 2 {
        return None;
    }

    // Randomly select 2 other domains
    let mut rng = thread_rng();
    let candidate1 = rng.gen_range(0..domains.len());
    let candidate2 = rng.gen_range(0..domains.len());

    if candidate1 == candidate2 {
        return None;
    }

    let domain1 = &domains[candidate1];
    let domain2 = &domains[candidate2];

    // Pick busier one
    let busier = if domain1.total_util > domain2.total_util {
        domain1
    } else {
        domain2
    };

    // Only migrate if significantly busier
    let my_domain = domains.iter().find(|d| d.domain_id == my_domain_id)?;

    if busier.utilization_pct() > my_domain.utilization_pct() + 20 {
        select_migration_task(busier, my_domain)
    } else {
        None
    }
}
```

### Periodic Load Balancing (Userspace)

Run every 100ms-2s to redistribute load across all domains:

```rust
fn periodic_load_balance(domains: &mut Vec<Domain>, topology: &Topology) {
    // 1. Update domain loads from BPF
    update_domain_loads_from_bpf(domains);

    // 2. Find imbalanced domain pairs
    let mut migrations = Vec::new();

    for (heavy_idx, heavy) in domains.iter().enumerate() {
        if !heavy.is_overloaded() {
            continue;
        }

        // Find lightest domain (prefer same NUMA)
        let light = find_lightest_domain(domains, heavy, topology);

        if let Some(light_domain) = light {
            if heavy.utilization_pct() > light_domain.utilization_pct() + 30 {
                // Compute how many tasks to migrate
                let imbalance = (heavy.total_util - light_domain.total_util) / 2;
                let tasks = select_tasks_for_migration(heavy, imbalance);

                migrations.push(DomainMigration {
                    from: heavy.domain_id,
                    to: light_domain.domain_id,
                    tasks,
                });
            }
        }
    }

    // 3. Execute migrations via BPF
    for mig in migrations {
        execute_migration(mig);
    }
}

fn find_lightest_domain(
    domains: &[Domain],
    heavy: &Domain,
    topology: &Topology,
) -> Option<&Domain> {
    let mut candidates: Vec<&Domain> = domains.iter()
        .filter(|d| d.domain_id != heavy.domain_id)
        .collect();

    // Sort by:
    // 1. Same NUMA node (preferred)
    // 2. Lowest utilization
    candidates.sort_by_key(|d| {
        let same_numa = topology.same_numa(heavy.domain_id, d.domain_id);
        let util = d.utilization_pct();

        // Priority: same NUMA gets -1000 penalty to sort first
        if same_numa {
            util as i32 - 1000
        } else {
            util as i32
        }
    });

    candidates.first().copied()
}

fn select_tasks_for_migration(domain: &Domain, target_util: u64) -> Vec<TaskId> {
    // Select tasks to migrate (prefer cache-cold tasks)
    let mut tasks = Vec::new();
    let mut migrated_util = 0u64;

    for task in domain.tasks.iter() {
        if migrated_util >= target_util {
            break;
        }

        // Prefer cache-cold tasks
        if task.is_cache_cold() {
            tasks.push(task.task_id);
            migrated_util += task.util_avg;
        }
    }

    // If not enough cache-cold tasks, add cache-warm ones
    if migrated_util < target_util {
        for task in domain.tasks.iter() {
            if migrated_util >= target_util {
                break;
            }

            if !tasks.contains(&task.task_id) {
                tasks.push(task.task_id);
                migrated_util += task.util_avg;
            }
        }
    }

    tasks
}
```

### Migration Execution

```rust
// Execute task migration via BPF
fn execute_migration(migration: DomainMigration) {
    for task_id in migration.tasks {
        // Set task's preferred domain/CPU
        let _ = update_task_preferred_domain(task_id, migration.to);

        // If task is currently queued, move it
        let _ = move_task_between_dsqs(task_id, migration.from, migration.to);
    }
}

// BPF helper to move task between DSQs
fn move_task_between_dsqs(task_pid: u32, from_dsq: u64, to_dsq: u64) {
    // This would be implemented via BPF kfuncs:
    // scx_bpf_dsq_move_to_local() or custom migration logic
}
```

### Load Balance Interval

Adaptive interval based on system load:

```rust
fn compute_balance_interval(avg_util_pct: u32) -> Duration {
    if avg_util_pct > 90 {
        // High load: balance frequently
        Duration::from_millis(100)
    } else if avg_util_pct > 60 {
        // Medium load: balance moderately
        Duration::from_millis(500)
    } else {
        // Low load: balance infrequently
        Duration::from_secs(2)
    }
}
```

---

## Performance Optimizations - Zero Cycle Hot Path

### Overview

**Goal**: Reduce scheduler overhead to < 150 CPU cycles per task (target: 80-140 cycles).

**Baseline**: Naive scheduler ~470 cycles/task

**Best**: `scx_cake` ~80-140 cycles/task

**Key Insight**: Move ALL expensive computation to **cold path** (stopping, tick), keep hot path (select_cpu, enqueue, dispatch) minimal.

**Reference**: `scx_cake` README, `scx_cake/src/bpf/cake.bpf.c`

### 1. Pre-Computed Math (Cold Path)

**Expensive in hot path**: Tier calculation, slice calculation, deadline calculation

**Solution**: Compute in `stopping()`, use in `enqueue()`:

```c
// COLD PATH (stopping) - ~100+ cycles OK
void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    struct task_ctx *tctx = get_task_ctx(p);
    // ... runtime tracking ...

    // === PRE-COMPUTE TIER (100+ cycles) ===
    u8 next_tier = compute_task_tier(tctx, p);  // Complex logic
    tctx->next_tier = next_tier;

    // === PRE-COMPUTE SLICE (20 cycles) ===
    u64 base_slice = BASE_SLICE_NS;
    tctx->slice = (base_slice * tier_multiplier[next_tier]) / 100;

    // === PRE-COMPUTE DEADLINE (10 cycles) ===
    tctx->deadline = tctx->vruntime + tctx->slice;
}

// HOT PATH (enqueue) - ~5-10 cycles
void BPF_STRUCT_OPS(sched_enqueue, struct task_struct *p, u64 enq_flags)
{
    struct task_ctx *tctx = get_task_ctx(p);

    // Just LOAD pre-computed values (~2 cycles)
    u8 tier = tctx->next_tier;
    u64 slice = tctx->slice;

    // Dispatch (~5 cycles)
    scx_bpf_dispatch(p, tier, slice, enq_flags);
}
```

**Savings**: ~100 cycles per enqueue

### 2. O(1) Idle CPU Search (TZCNT)

**Naive approach**: Loop through all CPUs to find idle (~300 cycles)

**Optimized approach**: Global bitmask + TZCNT instruction (~5 cycles)

```c
// Global idle mask (cache-line aligned!)
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, 1);
    __type(key, u32);
    __type(value, u64);  // Bitmask of idle CPUs
} global_idle_mask SEC(".maps");

// Update idle mask when CPU goes idle/busy
void update_idle_mask(s32 cpu, bool idle)
{
    u32 zero = 0;
    u64 *mask = bpf_map_lookup_elem(&global_idle_mask, &zero);
    if (!mask)
        return;

    if (idle) {
        *mask |= (1ULL << cpu);   // Set bit
    } else {
        *mask &= ~(1ULL << cpu);  // Clear bit
    }
}

// Find idle CPU in O(1)
s32 find_idle_cpu_fast(void)
{
    u32 zero = 0;
    u64 *mask = bpf_map_lookup_elem(&global_idle_mask, &zero);
    if (!mask || *mask == 0)
        return -1;

    // TZCNT: Count Trailing Zeros = find first set bit
    // Maps to x86 TZCNT/BSF instruction - single cycle!
    s32 cpu = __builtin_ctzll(*mask);

    if (cpu >= MAX_CPUS)
        return -1;

    return cpu;
}
```

**x86 assembly**:
```asm
; Load mask
mov rax, qword ptr [mask]

; TZCNT: find first 1 bit (O(1) hardware instruction)
tzcnt rax, rax

; Result in rax (CPU ID)
```

**Savings**: 300 cycles → 5 cycles (60x faster!)

### 3. Timestamp Caching (scx_bpf_now)

**Naive**: Call `bpf_ktime_get_ns()` every time (~15-25 cycles)

**Optimized**: Use `scx_bpf_now()` which reads cached `rq->clock` (~3-5 cycles)

```c
// BAD: ~20-25 cycles per call
u64 now = bpf_ktime_get_ns();

// GOOD: ~3-5 cycles per call (4x faster!)
u64 now = scx_bpf_now();
```

**Note**: `scx_bpf_now()` is updated at scheduler entry points, accurate enough for scheduling decisions.

**Call sites**: select_cpu, enqueue, dispatch, running, stopping, tick

**Savings**: ~40-80 cycles per task lifecycle (4 calls × 15 cycles)

### 4. Cache-Line Alignment

**Problem**: False sharing - multiple CPUs writing to same cache line causes thrashing (50-100 cycles per atomic)

**Solution**: Align hot data structures to 64-byte boundaries

```c
// BAD: Packed together, share cache lines
u64 idle_mask;
u64 victim_mask;

// GOOD: Each on separate cache line
u64 idle_mask __attribute__((aligned(64)));
u64 __pad1[7];  // 56-byte padding
u64 victim_mask __attribute__((aligned(64)));
u64 __pad2[7];
```

**Per-task context**:
```c
struct task_ctx {
    // ... fields ...
} __attribute__((aligned(64)));  // Start on cache line boundary
```

**Savings**: Eliminates false sharing penalty (~50-100 cycles per atomic operation)

### 5. Branchless Programming

**Problem**: Branch mispredictions cost 15-20 cycles

**Solution**: Use arithmetic masks instead of conditionals

```c
// BAD: Branch misprediction risk
s32 value;
if (condition) {
    value = a;
} else {
    value = b;
}

// GOOD: Branchless (signed mask trick)
s32 mask = -(s32)condition;  // 0x00000000 or 0xFFFFFFFF
s32 value = (a & mask) | (b & ~mask);
```

**Example - Min/Max without branches**:
```c
// Branchless min
static inline u32 min_branchless(u32 a, u32 b)
{
    u32 diff = a - b;
    u32 sign = diff >> 31;  // 1 if a < b, 0 otherwise
    return b + (diff & -(s32)sign);
}

// Branchless max
static inline u32 max_branchless(u32 a, u32 b)
{
    u32 diff = a - b;
    u32 sign = diff >> 31;
    return a - (diff & -(s32)sign);
}
```

**Savings**: ~5-15 cycles per avoided branch

### 6. Division-Free Arithmetic

**Problem**: Integer division is SLOW (~20-80 cycles depending on operands)

**Solution**: Use multiply-shift approximation

```c
// Divide by 20: x / 20 ≈ (x * 3277) >> 16
u32 divide_by_20(u32 x)
{
    return (x * 3277) >> 16;
    // Error: < 0.1%
    // Cost: 1 multiply + 1 shift = ~3 cycles
}

// Divide by 1000: x / 1000 ≈ (x * 1049) >> 20
u32 divide_by_1000(u32 x)
{
    return (x * 1049) >> 20;
}

// General formula: x / D ≈ (x * M) >> S
// Where M = ceil(2^S / D)
// Choose S large enough for accuracy (typically 16-20)
```

**Common divisors**:
| Divisor | Magic | Shift | Formula |
|---------|-------|-------|---------|
| 10 | 6554 | 16 | `(x * 6554) >> 16` |
| 20 | 3277 | 16 | `(x * 3277) >> 16` |
| 100 | 655 | 16 | `(x * 655) >> 16` |
| 1000 | 1049 | 20 | `(x * 1049) >> 20` |
| 1024 | - | 10 | `x >> 10` (exact) |

**Savings**: ~20-80 cycles → ~3 cycles (6-25x faster!)

### 7. Lazy Updates

Only update values when they actually change:

```c
// BAD: Always update
cpu_ctx->current_tier = task_tier;  // ~5 cycles every time

// GOOD: Update only if changed
if (cpu_ctx->current_tier != task_tier) {
    cpu_ctx->current_tier = task_tier;  // ~5 cycles only on change
}
```

**Benefit**: With 100k context switches/sec, saves millions of cycles

### 8. Direct Dispatch Bypass

**Optimization**: If task's preferred CPU is idle, dispatch directly there - skip queue entirely

```c
// In enqueue():
if (tctx->preferred_cpu >= 0) {
    if (scx_bpf_test_and_clear_cpu_idle(tctx->preferred_cpu)) {
        // Direct dispatch! Skip queue (~50 cycle savings)
        scx_bpf_dispatch(p, SCX_DSQ_LOCAL_ON | tctx->preferred_cpu,
                         slice, enq_flags);
        return;
    }
}

// Fallback: queue as normal
scx_bpf_dispatch(p, tier, slice, enq_flags);
```

**Success rate**: ~85-91% with good CPU selection

**Savings**: ~50 cycles per successful direct dispatch

### 9. Per-CPU Statistics (Avoid Atomics)

**Problem**: Atomic operations on global counters are expensive (~50-100 cycles with contention)

**Solution**: Per-CPU counters, aggregate in userspace

```c
// BAD: Global atomic counter
__sync_fetch_and_add(&global_stats.nr_dispatched, 1);  // ~50-100 cycles

// GOOD: Per-CPU array (no atomics!)
struct {
    __uint(type, BPF_MAP_TYPE_PERCPU_ARRAY);
    __uint(max_entries, 1);
    __type(value, struct stats);
} per_cpu_stats SEC(".maps");

// Update (no atomic needed - each CPU has own copy)
u32 zero = 0;
struct stats *s = bpf_map_lookup_elem(&per_cpu_stats, &zero);
if (s)
    s->nr_dispatched++;  // ~2-5 cycles
```

**Userspace aggregation**:
```rust
// Sum across all CPUs
let total: u64 = per_cpu_stats.iter()
    .map(|cpu_stats| cpu_stats.nr_dispatched)
    .sum();
```

**Savings**: ~50-100 cycles → ~2-5 cycles (10-50x faster!)

### 10. Bitfield Packing

Pack multiple small fields into single word:

```c
// BAD: Each field = 4-8 bytes (cache inefficient)
struct task_ctx {
    u8 tier;           // 1 byte
    u8 next_tier;      // 1 byte
    u8 interactive;    // 1 byte
    u8 latency_critical; // 1 byte
    u16 sparse_score;  // 2 bytes
    // = 6 bytes, but aligned to 8 bytes
};

// GOOD: Pack into single u32
struct task_ctx {
    u32 packed_flags;  // Bit layout:
                       // [31:24] = tier (8 bits)
                       // [23:16] = next_tier (8 bits)
                       // [15:8]  = spare_score (8 bits)
                       // [7]     = interactive (1 bit)
                       // [6]     = latency_critical (1 bit)
                       // [5:0]   = reserved
};

// Access macros
#define GET_TIER(ctx)       ((ctx->packed_flags >> 24) & 0xFF)
#define SET_TIER(ctx, val)  (ctx->packed_flags = (ctx->packed_flags & 0x00FFFFFF) | ((val) << 24))
```

**Benefit**: Better cache density (fit more in L1)

### Summary: Cycle Budget

**Typical task lifecycle**:

| Operation | Naive | Optimized | Optimization |
|-----------|-------|-----------|--------------|
| `select_cpu()` | 300-400 | 20-40 | O(1) idle search, cache-hot check |
| `enqueue()` | 100-150 | 5-10 | Pre-computed tier, direct dispatch |
| `dispatch()` | 50-100 | 10-30 | Simple tier iteration |
| `running()` | 30-50 | 10-20 | Minimal tracking |
| `stopping()` | 50-100 | 100-200 | **Intentionally expensive** (cold path) |
| **Total (hot path)** | **470-700** | **80-140** | **5-8x improvement!** |

---

## Cgroup CPU Control

### Overview

**Cgroups** (Control Groups) allow hierarchical resource management. CPU control includes:
- **CPU shares** (weight-based proportional allocation)
- **CPU quota/period** (hard bandwidth limits)
- **CPU max** (maximum CPU percentage)

**Reference**: `scx_flatcg`, kernel `fair.c:task_group`

### Cgroup Hierarchy Example

```
/sys/fs/cgroup/
├── system.slice/           (weight=1024)
│   ├── sshd.service       
│   └── systemd.service    
├── user.slice/             (weight=1024)
│   ├── user-1000.slice/   (weight=1024)
│   │   ├── session-3.scope
│   │   └── browser.service (quota=500ms, period=1000ms)
│   └── user-1001.slice/
└── machine.slice/          (weight=512)
```

### Per-Cgroup Context (BPF)

```c
struct cgroup_ctx {
    u64 cgroup_id;

    // Weight (shares)
    u32 weight;             // Cgroup weight (100-10000, default 1024)

    // Bandwidth control (quota/period)
    u64 quota_ns;           // CPU quota in nanoseconds
    u64 period_ns;          // Period duration
    u64 runtime_ns;         // Runtime consumed in current period
    u64 period_start_ns;    // When current period started
    bool throttled;         // Currently throttled?

    // Statistics
    u32 nr_tasks;           // Number of tasks in cgroup
    u64 total_runtime;      // Total CPU time consumed
    u64 throttled_time;     // Total time spent throttled
    u32 nr_throttled;       // Number of throttling events
};

struct {
    __uint(type, BPF_MAP_TYPE_CGRP_STORAGE);
    __uint(map_flags, BPF_F_NO_PREALLOC);
    __type(key, int);
    __type(value, struct cgroup_ctx);
} cgroup_data SEC(".maps");
```

### Hierarchical Weight Calculation

**Kernel approach**: Compound weights across hierarchy levels.

```c
// Calculate effective weight considering hierarchy
u32 calc_effective_weight(struct cgroup *cgrp)
{
    u32 weight = 1024;  // Default

    // Walk up hierarchy, multiplying weights
    while (cgrp) {
        struct cgroup_ctx *ctx = bpf_cgrp_storage_get(&cgroup_data, cgrp, 0, 0);
        if (ctx && ctx->weight > 0) {
            // Compound: effective_weight = parent_weight * (child_weight / 1024)
            weight = (weight * ctx->weight) / 1024;
        }

        // Move to parent
        cgrp = cgrp->parent;  // (Simplified - real kernel has proper hierarchy walking)
    }

    return weight;
}

// Use in vruntime calculation
void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    struct cgroup *cgrp = p->cgroups;  // Get task's cgroup
    u32 eff_weight = calc_effective_weight(cgrp);

    // Calculate vruntime with effective weight
    u64 delta_vruntime = (delta_exec * 1024) / eff_weight;
    tctx->vruntime += delta_vruntime;
}
```

### Bandwidth Throttling (Quota/Period)

**Concept**: Limit cgroup to `quota` nanoseconds per `period`.

Example: `quota=500ms, period=1000ms` = max 50% CPU

```c
// Check and enforce quota in running()
bool BPF_STRUCT_OPS(sched_running, struct task_struct *p)
{
    struct cgroup *cgrp = p->cgroups;
    struct cgroup_ctx *cgctx = bpf_cgrp_storage_get(&cgroup_data, cgrp, 0, 0);

    if (!cgctx || cgctx->quota_ns == 0)
        return true;  // No quota set

    u64 now = scx_bpf_now();

    // Check if period expired
    if (now - cgctx->period_start_ns >= cgctx->period_ns) {
        // New period: reset runtime
        cgctx->runtime_ns = 0;
        cgctx->period_start_ns = now;
        cgctx->throttled = false;
    }

    // Check if quota exceeded
    if (cgctx->runtime_ns >= cgctx->quota_ns) {
        // Throttle!
        cgctx->throttled = true;
        cgctx->nr_throttled++;
        return false;  // Don't allow task to run
    }

    return true;  // OK to run
}

// Track runtime in stopping()
void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    struct cgroup *cgrp = p->cgroups;
    struct cgroup_ctx *cgctx = bpf_cgrp_storage_get(&cgroup_data, cgrp, 0, 0);

    if (!cgctx)
        return;

    u64 now = scx_bpf_now();
    u64 delta = now - tctx->last_run_time;

    // Add to cgroup runtime
    cgctx->runtime_ns += delta;
    cgctx->total_runtime += delta;
}
```

### Unthrottling (Timer-based)

When a period expires, un-throttle all tasks in cgroup:

```rust
// Userspace: monitor throttled cgroups, unthrottle when period expires
fn unthrottle_cgroups(cgroups: &mut Vec<CgroupCtx>) {
    let now = get_time_ns();

    for cg in cgroups.iter_mut() {
        if !cg.throttled {
            continue;
        }

        // Check if period expired
        if now - cg.period_start_ns >= cg.period_ns {
            cg.throttled = false;
            cg.runtime_ns = 0;
            cg.period_start_ns = now;

            // Wake up throttled tasks
            wakeup_cgroup_tasks(cg.cgroup_id);
        }
    }
}
```

---

## Utilization Clamping (uclamp)

### Overview

**uclamp** (Utilization Clamping) allows setting min/max utilization bounds for tasks:
- **uclamp_min**: Boost task to minimum utilization (performance)
- **uclamp_max**: Cap task to maximum utilization (power saving)

**Use cases**:
- **Boost latency-critical tasks**: `uclamp_min=80%` ensures high CPU frequency
- **Cap background tasks**: `uclamp_max=30%` limits power consumption

**Reference**: Kernel `sched.h:uclamp_se`, `fair.c:uclamp_rq_get()`

### Per-Task uclamp

```c
struct task_ctx {
    // ... other fields ...

    // Utilization clamping (0-1024 scale)
    u16 uclamp_min;  // Minimum utilization (boost)
    u16 uclamp_max;  // Maximum utilization (cap)
};

// Set uclamp values (inherited from task or cgroup)
void set_task_uclamp(struct task_ctx *tctx, struct task_struct *p)
{
    // Try to read from task's uclamp settings
    // (In real kernel, p->uclamp[UCLAMP_MIN].value, p->uclamp[UCLAMP_MAX].value)

    // Default values
    tctx->uclamp_min = 0;      // No minimum
    tctx->uclamp_max = 1024;   // No maximum

    // Override for latency-critical tasks
    if (tctx->latency_critical) {
        tctx->uclamp_min = 800;  // Boost to 80%
    }

    // Override for background tasks
    if (tctx->tier >= 5) {
        tctx->uclamp_max = 300;  // Cap at 30%
    }
}
```

### Per-CPU uclamp Aggregation

Each CPU maintains the **maximum** uclamp_min and **minimum** uclamp_max across all tasks:

```c
struct cpu_uclamp {
    u16 uclamp_min;  // Max of all tasks' uclamp_min
    u16 uclamp_max;  // Min of all tasks' uclamp_max
};

// Update when task starts running
void BPF_STRUCT_OPS(sched_running, struct task_struct *p)
{
    s32 cpu = bpf_get_smp_processor_id();
    struct cpu_ctx *cctx = get_cpu_ctx(cpu);
    struct task_ctx *tctx = get_task_ctx(p);

    if (!cctx || !tctx)
        return;

    // Update CPU's aggregated uclamp
    cctx->uclamp_min = max(cctx->uclamp_min, tctx->uclamp_min);
    cctx->uclamp_max = min(cctx->uclamp_max, tctx->uclamp_max);

    // Set CPU performance based on uclamp_min
    // (Higher uclamp_min = need higher frequency)
    u32 perf_target = (cctx->uclamp_min * SCX_CPUPERF_ONE) / 1024;
    scx_bpf_cpuperf_set(cpu, perf_target);
}
```

### Integration with CPU Frequency Scaling

```c
// Effective utilization for frequency selection
u32 calc_effective_cpu_util(struct cpu_ctx *cctx)
{
    u32 util = cctx->util_avg;  // Base utilization

    // Clamp to [uclamp_min, uclamp_max]
    if (util < cctx->uclamp_min)
        util = cctx->uclamp_min;

    if (util > cctx->uclamp_max)
        util = cctx->uclamp_max;

    return util;
}

// Set frequency based on effective utilization
void update_cpu_frequency(s32 cpu)
{
    struct cpu_ctx *cctx = get_cpu_ctx(cpu);
    if (!cctx)
        return;

    u32 eff_util = calc_effective_cpu_util(cctx);

    // Convert utilization (0-1024) to cpuperf (0-SCX_CPUPERF_ONE)
    u32 cpuperf = (eff_util * SCX_CPUPERF_ONE) / 1024;

    scx_bpf_cpuperf_set(cpu, cpuperf);
}
```

---

## CPU Frequency Scaling Integration

### Overview

Modern CPUs support **dynamic frequency scaling** (DVFS) to balance performance and power:
- **Higher frequency**: Better performance, more power
- **Lower frequency**: Worse performance, less power

**Scheduler's role**: Provide frequency hints based on workload demand.

**Reference**: `scx_p2dq`, kernel `cpufreq_schedutil.c`

### CPU Performance Hints

sched_ext provides `scx_bpf_cpuperf_set()` to hint desired CPU frequency:

```c
// Set CPU performance level
scx_bpf_cpuperf_set(cpu, cpuperf);

// cpuperf values:
// 0              = lowest frequency (idle)
// SCX_CPUPERF_ONE = maximum frequency
// Intermediate values = proportional frequency
```

### Frequency Selection Algorithm

```c
void update_cpu_perf_target(s32 cpu)
{
    struct cpu_ctx *cctx = get_cpu_ctx(cpu);
    if (!cctx)
        return;

    u32 util = cctx->util_avg;      // CPU utilization (0-1024)
    u16 uclamp_min = cctx->uclamp_min;
    u16 uclamp_max = cctx->uclamp_max;

    // Apply uclamp bounds
    if (util < uclamp_min)
        util = uclamp_min;
    if (util > uclamp_max)
        util = uclamp_max;

    // Headroom: Add 20% to handle bursts
    util = min(1024, util * 120 / 100);

    // Convert to cpuperf (0-1024)
    u32 cpuperf = (util * SCX_CPUPERF_ONE) / 1024;

    // Apply policy-specific adjustments
    if (cctx->current_tier <= 2) {
        // Latency-critical tier: boost to max
        cpuperf = SCX_CPUPERF_ONE;
    } else if (cctx->is_idle) {
        // Idle: drop to minimum
        cpuperf = 0;
    }

    // Set target
    scx_bpf_cpuperf_set(cpu, cpuperf);
}

// Call in running() and stopping()
void BPF_STRUCT_OPS(sched_running, struct task_struct *p)
{
    s32 cpu = bpf_get_smp_processor_id();
    // ... other logic ...

    update_cpu_perf_target(cpu);
}

void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    s32 cpu = bpf_get_smp_processor_id();
    // ... other logic ...

    if (!runnable) {
        // Task going to sleep, CPU might become idle
        update_cpu_perf_target(cpu);
    }
}
```

### Policy Modes

**Performance mode**: Always max frequency
```c
scx_bpf_cpuperf_set(cpu, SCX_CPUPERF_ONE);
```

**Power-save mode**: Minimal frequency
```c
u32 cpuperf = (util * SCX_CPUPERF_ONE) / 2048;  // Half of proportional
scx_bpf_cpuperf_set(cpu, cpuperf);
```

**Balanced mode** (default): Proportional with headroom
```c
u32 cpuperf = min(SCX_CPUPERF_ONE, (util * 120) / 100);
scx_bpf_cpuperf_set(cpu, cpuperf);
```

---

## Interactive Task Detection

### Overview

**Interactive tasks** require low latency and fast response:
- UI applications, games, browsers
- Short CPU bursts with frequent I/O waits
- High voluntary context switch rate

**Goal**: Detect and prioritize interactive tasks automatically.

**Reference**: `scx_bpfland`, `scx_lavd`, `scx_cake`

### Detection Heuristics

#### 1. Voluntary Context Switch Rate

Tasks that frequently yield the CPU (I/O, sleep) are likely interactive:

```c
// Track voluntary vs involuntary switches
void BPF_STRUCT_OPS(sched_stopping, struct task_struct *p, bool runnable)
{
    struct task_ctx *tctx = get_task_ctx(p);

    if (runnable) {
        tctx->involuntary_switches++;  // Preempted
    } else {
        tctx->voluntary_switches++;     // Voluntarily yielded
    }

    // Calculate voluntary ratio
    u32 total = tctx->voluntary_switches + tctx->involuntary_switches;
    if (total > 100) {  // Enough samples
        u32 vol_ratio = (tctx->voluntary_switches * 100) / total;

        // >60% voluntary = likely interactive
        if (vol_ratio > 60) {
            tctx->interactive = 1;
        } else {
            tctx->interactive = 0;
        }

        // Decay counters periodically
        if (total > 1000) {
            tctx->voluntary_switches >>= 1;
            tctx->involuntary_switches >>= 1;
        }
    }
}
```

#### 2. Sparse Score (Short CPU Bursts)

Already implemented - tasks with short average runtime get high sparse scores:

```c
// sparse_score = 100 - (avg_runtime_us / threshold)
// High score (90-100) = interactive
```

#### 3. Wake Frequency

Interactive tasks wake frequently:

```c
// Track wake-ups per second
struct task_ctx {
    u32 wakeup_count;
    u64 wakeup_window_start;
};

void BPF_STRUCT_OPS(sched_enqueue, struct task_struct *p, u64 enq_flags)
{
    struct task_ctx *tctx = get_task_ctx(p);
    u64 now = scx_bpf_now();

    tctx->wakeup_count++;

    // Calculate wakeups per second
    u64 window_duration = now - tctx->wakeup_window_start;
    if (window_duration > 1000000000ULL) {  // 1 second
        u32 wakeups_per_sec = tctx->wakeup_count;

        // >30 wakeups/sec = likely interactive
        if (wakeups_per_sec > 30) {
            tctx->interactive = 1;
        }

        // Reset window
        tctx->wakeup_count = 0;
        tctx->wakeup_window_start = now;
    }
}
```

#### 4. Latency-Critical Pattern (scx_lavd approach)

Measure "latency criticality" - combination of wake frequency and runtime:

```c
u32 calc_latency_criticality(struct task_ctx *tctx)
{
    // Score = (wakeup_frequency * 100) / avg_runtime_us
    // High score = high wake frequency + short runtime = latency-critical

    u32 wakeup_freq_hz = tctx->wakeup_count;  // Approximate from 1sec window
    u32 avg_runtime_us = tctx->avg_runtime_us;

    if (avg_runtime_us == 0)
        return 0;

    u32 score = (wakeup_freq_hz * 1000) / avg_runtime_us;

    // Score > 100 = latency-critical
    if (score > 100) {
        tctx->latency_critical = 1;
    } else {
        tctx->latency_critical = 0;
    }

    return score;
}
```

### Interactive Boost

Once detected as interactive, boost priority:

```c
u8 compute_task_tier_with_boost(struct task_ctx *tctx)
{
    u8 base_tier = compute_task_tier(tctx, p);

    // Boost interactive tasks by 1-2 tiers
    if (tctx->interactive) {
        return max(0, base_tier - 1);
    }

    // Boost latency-critical tasks to tier 0-1
    if (tctx->latency_critical) {
        return min(1, base_tier);
    }

    return base_tier;
}
```

---

## Data Structures and Maps

### Overview

sched_ext uses **BPF maps** for data sharing between kernel and userspace:
- **Per-task storage**: Task context (vruntime, tier, etc.)
- **Per-CPU storage**: CPU state (load, idle, etc.)
- **Per-cgroup storage**: Cgroup context (weight, quota, etc.)
- **Global maps**: Idle masks, domain metadata, statistics

### BPF Map Types

| Map Type | Purpose | Key | Value | Example |
|----------|---------|-----|-------|---------|
| `BPF_MAP_TYPE_TASK_STORAGE` | Per-task data | task_struct* | task_ctx | Task context |
| `BPF_MAP_TYPE_PERCPU_ARRAY` | Per-CPU stats | cpu_id | stats | CPU statistics |
| `BPF_MAP_TYPE_CGRP_STORAGE` | Per-cgroup data | cgroup* | cgroup_ctx | Cgroup context |
| `BPF_MAP_TYPE_ARRAY` | Global data | index | value | Idle mask, config |
| `BPF_MAP_TYPE_HASH` | Dynamic lookup | key | value | Domain metadata |

### Complete Map Definitions

```c
// 1. Per-Task Storage
struct {
    __uint(type, BPF_MAP_TYPE_TASK_STORAGE);
    __uint(map_flags, BPF_F_NO_PREALLOC);
    __type(key, int);
    __type(value, struct task_ctx);
} task_data SEC(".maps");

// 2. Per-CPU Context
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, MAX_CPUS);
    __type(key, u32);  // CPU ID
    __type(value, struct cpu_ctx);
} cpu_data SEC(".maps");

// 3. Per-CPU Statistics (lock-free!)
struct {
    __uint(type, BPF_MAP_TYPE_PERCPU_ARRAY);
    __uint(max_entries, 1);
    __type(key, u32);
    __type(value, struct cpu_stats);
} per_cpu_stats SEC(".maps");

// 4. Per-Cgroup Storage
struct {
    __uint(type, BPF_MAP_TYPE_CGRP_STORAGE);
    __uint(map_flags, BPF_F_NO_PREALLOC);
    __type(key, int);
    __type(value, struct cgroup_ctx);
} cgroup_data SEC(".maps");

// 5. Global Idle Mask (cache-line aligned!)
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, 1);
    __type(key, u32);
    __type(value, u64);  // Bitmask of idle CPUs (up to 64)
} global_idle_mask SEC(".maps");

// For >64 CPUs, use array of masks:
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, MAX_CPUS / 64);  // e.g., 256 CPUs = 4 entries
    __type(key, u32);
    __type(value, u64);
} global_idle_mask_array SEC(".maps");

// 6. Victim Mask (for preemption)
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, 1);
    __type(key, u32);
    __type(value, u64);
} global_victim_mask SEC(".maps");

// 7. Per-Tier Statistics
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, NUM_TIERS);
    __type(key, u32);  // Tier ID
    __type(value, struct tier_stats);
} tier_stats SEC(".maps");

// 8. Domain Metadata (from userspace)
struct {
    __uint(type, BPF_MAP_TYPE_HASH);
    __uint(max_entries, 256);  // Max 256 domains
    __type(key, u32);  // domain_id
    __type(value, struct domain_ctx);
} domain_metadata SEC(".maps");

// 9. Thread Group LLC Affinity
struct {
    __uint(type, BPF_MAP_TYPE_HASH);
    __uint(max_entries, 16384);
    __type(key, u32);  // tgid
    __type(value, struct tgid_llc_affinity);
} tgid_llc_map SEC(".maps");

// 10. Configuration (from userspace)
struct sched_config {
    u64 base_slice_ns;
    u16 sparse_threshold;
    u64 starvation_threshold_ns;
    u8  num_tiers;
    bool enable_uclamp;
    bool enable_frequency_scaling;
};

struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, 1);
    __type(key, u32);
    __type(value, struct sched_config);
} config_map SEC(".maps");
```

### Userspace Access (Rust)

```rust
use libbpf_rs::MapFlags;

// Read configuration
let config_map = skel.maps().config_map();
let key = 0u32.to_ne_bytes();
let mut config = SchedConfig::default();
config_map.lookup(&key, MapFlags::ANY)?;

// Write topology to cpu_data map
for cpu in cpus {
    let key = cpu.cpu_id.to_ne_bytes();
    let value = cpu.as_bytes();
    skel.maps().cpu_data().update(&key, value, MapFlags::ANY)?;
}

// Read per-CPU statistics
let stats_map = skel.maps().per_cpu_stats();
let key = 0u32.to_ne_bytes();
let per_cpu_values = stats_map.lookup_percpu(&key, MapFlags::ANY)?;

let total_dispatched: u64 = per_cpu_values.iter()
    .map(|v| v.nr_dispatched)
    .sum();
```

---

## AI Model Variants

### Purpose

Generate **separate but identical schedulers** for different AI models, differing only in naming.

**Schedulers to generate**:
1. `scx_codex` - For Codex AI
2. `scx_gemini` - For Gemini AI
3. `scx_codex` - For Codex AI
4. `scx_chatgpt` - For ChatGPT
5. `scx_llama` - For LLaMA models

### Implementation Approach

**All schedulers have IDENTICAL**:
- Algorithm and logic
- Data structures
- Performance optimizations
- Configuration parameters

**Only difference**: Names (structs, functions, files)

### Naming Conventions

#### For `scx_codex`:

**File structure**:
```
scx_codex/
├── src/
│   ├── main.rs                  # Userspace component (CLI only, no TUI)
│   ├── stats.rs                 # Statistics module
│   └── bpf/
│       ├── codex.bpf.c         # BPF scheduler
│       └── intf.h               # Interface definitions
├── Cargo.toml
└── README.md
```

**Struct/function prefixes**:
```c
// BPF code (codex.bpf.c)
struct codex_task_ctx { ... };
struct codex_cpu_ctx { ... };

static u8 codex_compute_task_tier(...) { ... }
static void codex_update_pelt(...) { ... }

s32 BPF_STRUCT_OPS(codex_select_cpu, ...) { ... }
void BPF_STRUCT_OPS(codex_enqueue, ...) { ... }
void BPF_STRUCT_OPS(codex_dispatch, ...) { ... }

SEC(".struct_ops.link")
struct sched_ext_ops codex_ops = {
    .select_cpu = (void *)codex_select_cpu,
    .enqueue = (void *)codex_enqueue,
    .dispatch = (void *)codex_dispatch,
    .running = (void *)codex_running,
    .stopping = (void *)codex_stopping,
    // ... all callbacks ...
    .name = "codex",
};
```

**Rust code** (main.rs):
```rust
mod codex {
    pub struct CodexScheduler { ... }
    pub struct CodexConfig { ... }
    pub struct CodexStats { ... }

    impl CodexScheduler {
        pub fn new() -> Self { ... }
        pub fn run(&mut self) -> Result<()> { ... }
    }
}
```

#### For `scx_gemini`:

Identical structure, but replace `codex` → `gemini` everywhere:

```c
// BPF code (gemini.bpf.c)
struct gemini_task_ctx { ... };
s32 BPF_STRUCT_OPS(gemini_select_cpu, ...) { ... }

SEC(".struct_ops.link")
struct sched_ext_ops gemini_ops = {
    .name = "gemini",
    // ...
};
```

#### For `scx_codex`, `scx_chatgpt`, `scx_llama`:

Same pattern - replace names only.

### Build Configuration

**Cargo.toml** (scx_codex):
```toml
[package]
name = "scx_codex"
version = "0.1.0"
edition = "2021"

[[bin]]
name = "scx_codex"
path = "src/main.rs"

[dependencies]
libbpf-rs = "0.23"
anyhow = "1.0"
clap = { version = "4.0", features = ["derive"] }
# ... other deps ...
```

**Cargo.toml** (scx_gemini):
```toml
[package]
name = "scx_gemini"
# ... identical, but name = "scx_gemini"
```

### Usage Examples

```bash
# Codex scheduler
sudo scx_codex --quantum 2000 --sparse-threshold 125

# Gemini scheduler (identical flags)
sudo scx_gemini --quantum 2000 --sparse-threshold 125

# Different AI, same implementation!
```

---

## Performance Optimization Checklist

Use this checklist to verify all optimizations are implemented:

### Hot Path Optimizations
- [ ] Pre-computed tier in `stopping()`, used in `enqueue()`
- [ ] Pre-computed slice in `stopping()`, used in `enqueue()`
- [ ] Pre-computed deadline in `stopping()`, used in dispatch
- [ ] O(1) idle CPU search using bitmask + TZCNT
- [ ] Timestamp caching with `scx_bpf_now()` (not `bpf_ktime_get_ns()`)
- [ ] Direct dispatch bypass (prefer `SCX_DSQ_LOCAL_ON` when possible)
- [ ] Early returns in `select_cpu()` (cache-hot path)
- [ ] Branchless conditionals where possible
- [ ] Division-free arithmetic (multiply-shift approximation)

### Data Structure Optimizations
- [ ] Cache-line alignment (64-byte) for shared data
- [ ] Per-CPU statistics (avoid global atomics)
- [ ] Bitfield packing for small flags
- [ ] Lazy updates (only when values change)

### Topology Optimizations
- [ ] LLC-aware CPU selection
- [ ] NUMA-aware load balancing
- [ ] P/E core classification and placement
- [ ] SMT sibling detection
- [ ] Thread group stickiness (same LLC)

### Load Tracking
- [ ] PELT-equivalent geometric decay
- [ ] Frequency and capacity invariance
- [ ] Utilization estimation (util_est)

### Starvation Prevention
- [ ] Per-tier starvation thresholds
- [ ] Probabilistic sampling (every ~16 dispatches)
- [ ] Wait budget tracking and demotion

### Interactive Detection
- [ ] Voluntary context switch rate tracking
- [ ] Sparse score calculation
- [ ] Wake frequency measurement
- [ ] Latency-criticality scoring

### Advanced Features
- [ ] Cgroup weight and bandwidth control
- [ ] Utilization clamping (uclamp_min/max)
- [ ] CPU frequency scaling hints
- [ ] Process/thread stickiness

### Statistics
- [ ] Per-tier statistics
- [ ] Per-CPU statistics
- [ ] Per-domain statistics
- [ ] Migration counters
- [ ] Direct dispatch success rate

---

## Reference Files

### Kernel Sources ($HOME/local/linux/)

**Core Scheduler**:
- `kernel/sched/core.c` - Main scheduler, context switching
- `kernel/sched/sched.h` - Internal data structures

**Fair Scheduler (CFS/EEVDF)**:
- `kernel/sched/fair.c` - Lines 1-15000+
  - `pick_eevdf()` - Line 907-980 (EEVDF selection)
  - `entity_eligible()` - Line 721-740 (Eligibility check)
  - `update_curr()` - Vruntime updates
  - `select_task_rq_fair()` - Line 8561-8650 (CPU selection)
  - `load_balance()` - Line 9159+ (Load balancing)
  - `task_numa_placement()` - Line 2903-3100 (NUMA balancing)

**PELT**:
- `kernel/sched/pelt.c` - PELT algorithms
  - `___update_load_sum()` - Line 101-149 (Accumulation)
  - `___update_load_avg()` - Average calculation
- `kernel/sched/pelt.h` - PELT interfaces

**Topology**:
- `kernel/sched/topology.c` - Scheduling domain construction
  - `asym_cpu_capacity_update_data()` - Line 1391-1420 (P/E cores)
  - Energy model integration - Line 209-400

**RT and Deadline**:
- `kernel/sched/rt.c` - SCHED_FIFO, SCHED_RR
- `kernel/sched/deadline.c` - SCHED_DEADLINE (EDF+CBS)

**Headers**:
- `include/linux/sched.h` - task_struct definition
- `include/linux/sched/topology.h` - sched_domain structures

### sched_ext Schedulers ($HOME/scx/)

**C/BPF Examples**:
- `scheds/c/scx_simple.bpf.c` - Basic vtime scheduler
- `scheds/c/scx_flatcg.bpf.c` - Cgroup scheduler
- `scheds/c/scx_nest.bpf.c` - Nest algorithm
- `scheds/c/scx_prev.bpf.c` - Previous CPU affinity

**Rust/BPF Production**:
- `scheds/rust/scx_rusty/` - Multi-domain load balancing
  - `src/main.rs` - Userspace logic
  - `src/bpf/main.bpf.c` - BPF hot path
- `scheds/rust/scx_lavd/` - Latency-critical scheduler
  - Per-core-type domains (P/E cores)
  - LAVD algorithm implementation
- `scheds/rust/scx_p2dq/` - Pick-2 with LLC/NUMA
  - Pick-2 balancing
  - Arena Task Queue usage
  - Big/Little support
- `scheds/rust/scx_bpfland/` - Interactive detection
  - Voluntary context switch tracking
  - Full-BPF implementation
- `scheds/rust/scx_layered/` - Layer-based isolation
  - Strong process/thread stickiness
  - Per-layer CPU allocation
- `scheds/rust/scx_cake/` - (Note: Actually in ~/scx_cake)

### scx_cake ($HOME/scx_cake/)

**Critical files**:
- `src/bpf/cake.bpf.c` - Zero-cycle hot path implementation
  - O(1) idle search (TZCNT)
  - Pre-computed tier system
  - Direct dispatch optimization
  - All performance tricks documented
- `src/bpf/intf.h` - Interface definitions
- `README.md` - Comprehensive performance analysis
  - Cycle-by-cycle breakdown
  - Benchmark results
  - Optimization explanations

### Documentation

**Kernel Documentation**:
- `Documentation/scheduler/sched-design-CFS.rst`
- `Documentation/scheduler/sched-eevdf.rst`
- `Documentation/scheduler/sched-capacity.rst`
- `Documentation/scheduler/sched-domains.rst`
- `Documentation/scheduler/sched-numa.rst`

**sched_ext Documentation**:
- `tools/sched_ext/README.md`
- Individual scheduler READMEs

---

## Configuration Parameters

### Tunable Parameters

```rust
pub struct SchedulerConfig {
    // === Core Scheduling ===
    pub base_slice_ns: u64,          // Default: 2_000_000 (2ms)
    pub new_flow_bonus_ns: u64,      // Default: 8_000_000 (8ms)
    pub sparse_threshold_us: u16,    // Default: 125 (125µs)

    // === Tier System ===
    pub num_tiers: u8,                // Default: 6
    pub tier_multipliers: [u8; 6],    // Default: [70, 80, 90, 100, 110, 120]

    // === Starvation Prevention ===
    pub starvation_threshold_ns: u64, // Default: 100_000_000 (100ms)
    pub probabilistic_sample_rate: u8, // Default: 16 (1/16)

    // === Load Balancing ===
    pub load_balance_interval_ms: u64, // Default: 100-2000 (adaptive)
    pub imbalance_threshold_pct: u8,   // Default: 30 (30% difference)
    pub migration_cost_ns: u64,        // Default: 500_000 (500µs)

    // === NUMA ===
    pub numa_migration_threshold_pct: u8, // Default: 20
    pub numa_scan_period_ms: u64,         // Default: 1000

    // === Frequency Scaling ===
    pub enable_freq_scaling: bool,     // Default: true
    pub freq_headroom_pct: u8,         // Default: 20 (20% headroom)

    // === Interactive Detection ===
    pub voluntary_switch_threshold: u8, // Default: 60 (60%)
    pub wakeup_freq_threshold_hz: u32,  // Default: 30

    // === Debug ===
    pub verbose: bool,                 // Default: false
    pub stats_interval_ms: u64,        // Default: 1000
}

impl Default for SchedulerConfig {
    fn default() -> Self {
        Self {
            base_slice_ns: 2_000_000,
            new_flow_bonus_ns: 8_000_000,
            sparse_threshold_us: 125,
            num_tiers: 6,
            tier_multipliers: [70, 80, 90, 100, 110, 120],
            starvation_threshold_ns: 100_000_000,
            probabilistic_sample_rate: 16,
            load_balance_interval_ms: 100,
            imbalance_threshold_pct: 30,
            migration_cost_ns: 500_000,
            numa_migration_threshold_pct: 20,
            numa_scan_period_ms: 1000,
            enable_freq_scaling: true,
            freq_headroom_pct: 20,
            voluntary_switch_threshold: 60,
            wakeup_freq_threshold_hz: 30,
            verbose: false,
            stats_interval_ms: 1000,
        }
    }
}
```

### Workload Profiles

**Gaming Profile** (low latency):
```rust
SchedulerConfig {
    base_slice_ns: 2_000_000,       // 2ms
    sparse_threshold_us: 50,         // Aggressive interactive detection
    freq_headroom_pct: 25,           // Extra headroom for bursts
    ..Default::default()
}
```

**Server Profile** (throughput):
```rust
SchedulerConfig {
    base_slice_ns: 4_000_000,       // 4ms (longer slices)
    sparse_threshold_us: 200,        // Less aggressive
    freq_headroom_pct: 10,           // Less headroom
    load_balance_interval_ms: 500,   // More frequent balancing
    ..Default::default()
}
```

**Power-Save Profile**:
```rust
SchedulerConfig {
    base_slice_ns: 5_000_000,       // 5ms
    freq_headroom_pct: 5,            // Minimal headroom
    enable_freq_scaling: true,       // Aggressive frequency scaling
    ..Default::default()
}
```

---

## Testing and Validation

### Iterative Development Workflow

**CRITICAL**: Follow an iterative build-test-fix workflow. Do NOT generate all code at once and hope it works. Instead, build incrementally and test frequently.

#### Build → Test → Fix Iteration Loop

**Step 1: Initial Build**

After generating the initial scheduler code:
```bash
cd scx_codex
cargo build --release 2>&1 | head -100
```

Common build issues to watch for:
- Missing BPF helper declarations (check `deps/scx/rust/scx_utils/`)
- Undefined struct fields (ensure `intf.h` matches BPF code)
- Rust-BPF interface mismatches (skel bindings)
- libbpf-cargo version incompatibilities

**Step 2: Fix Build Errors Iteratively**
- Address ONE category of errors at a time
- Re-run `cargo build --release` after each fix
- Continue until clean build with no warnings
- Check for BPF verifier compatibility (no unbounded loops, etc.)

**Step 3: Basic Functionality Test**

Once it builds, verify basic operation:
```bash
# Load the scheduler (requires root and sched_ext kernel >=6.12)
sudo ./target/release/scx_codex --verbose &
SCHED_PID=$!

# Verify it loaded
cat /sys/kernel/sched_ext/root/ops  # Should show "codex"

# Quick sanity test - system should remain responsive
ls /tmp
echo "System responsive"

# Check for kernel warnings
dmesg | tail -20 | grep -i -E "(warn|error|bug|panic)"

# Stop the scheduler
sudo kill $SCHED_PID
```

**Step 4: Quick Benchmarks (run during development iteration)**
```bash
# Context switch latency - primary metric
hackbench -g 4 -l 1000

# Scheduler latency under load
schbench -m 2 -t 4 -r 30

# Basic CPU stress
stress-ng --cpu 4 --timeout 10s --metrics-brief
```

**Step 5: Full Benchmarks (run before declaring success)**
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

**Step 6: Performance Profiling**

If benchmarks show poor performance, profile the hot path:
```bash
# Count scheduler cycles
sudo perf stat -e cycles,instructions,cache-misses \
  -p $(pgrep scx_codex) -- sleep 5

# BPF program statistics
sudo bpftool prog show | grep codex

# Trace scheduler callbacks
sudo bpftrace -e 'kprobe:scx_bpf_dispatch { @dispatch = count(); }'
```

**Step 7: Compare Against Baseline**

Always compare against the default kernel scheduler:
```bash
# Run benchmark WITHOUT custom scheduler (CFS baseline)
hackbench -g 4 -l 1000
schbench -m 2 -t 4 -r 30

# Then WITH custom scheduler
sudo ./target/release/scx_codex &
hackbench -g 4 -l 1000
schbench -m 2 -t 4 -r 30
sudo kill $(pgrep scx_codex)
```

Target: Within 5% of CFS throughput, improved latency consistency.

**Step 8: Debugging Failures**

If the scheduler crashes or causes system instability:
```bash
# Check kernel messages
dmesg | tail -50

# Look for BPF verifier errors
dmesg | grep -i bpf

# Check scheduler exit reason
cat /sys/kernel/sched_ext/root/enable  # 0 if crashed

# Verbose mode for detailed logging
sudo ./target/release/scx_codex --verbose 2>&1 | tee debug.log
```

#### Iteration Checklist

Before considering the scheduler complete, verify:

- [ ] Clean build with `cargo build --release` (no warnings)
- [ ] Scheduler loads successfully (`cat /sys/kernel/sched_ext/root/ops`)
- [ ] System remains responsive under load
- [ ] No kernel warnings in dmesg
- [ ] hackbench completes successfully
- [ ] schbench shows stable latencies
- [ ] stress-ng --class sched passes
- [ ] Performance within 5% of CFS baseline
- [ ] Scheduler can be cleanly unloaded (Ctrl+C or kill)
- [ ] Multiple load/unload cycles work without issues

#### Common Issues and Fixes

**BPF Verifier Rejects Program**:
- Check for unbounded loops (use bounded iteration or `bpf_loop`)
- Ensure all map accesses are bounds-checked
- Verify pointer arithmetic is safe
- Check stack usage (<512 bytes)

**Scheduler Crashes on Load**:
- Verify all required callbacks are implemented
- Check `init()` callback returns 0 on success
- Ensure map sizes match expected CPU/task counts

**Poor Performance**:
- Check direct dispatch rate (should be >85%)
- Profile hot path for expensive operations
- Verify O(1) idle CPU lookup (TZCNT)
- Check for unnecessary memory barriers

**System Becomes Unresponsive**:
- Check for deadlocks in dispatch logic
- Verify tasks are not starving
- Ensure idle CPUs are always found when available

---

### Kernel Requirements

```bash
# Kernel config requirements
CONFIG_SCHED_CLASS_EXT=y
CONFIG_BPF=y
CONFIG_BPF_SYSCALL=y
CONFIG_DEBUG_INFO_BTF=y
CONFIG_CGROUPS=y
CONFIG_CPUSETS=y
CONFIG_NUMA=y  # If testing NUMA
```

### Build Process

```bash
# Install dependencies
sudo apt install clang llvm libbpf-dev

# Clone repository
git clone <scheduler-repo>
cd scx_codex  # or scx_gemini, etc.

# Build with scx_cargo
cargo build --release

# Load scheduler
sudo ./target/release/scx_codex --verbose
```

### Functional Tests

**Test 1: Basic Operation**
```bash
# Start scheduler
sudo scx_codex &

# Run workload
stress-ng --cpu 4 --timeout 60s

# Check scheduler is handling tasks
ps aux | grep scx_codex
cat /sys/kernel/debug/sched/ext/root/ops  # Should show "codex"
```

**Test 2: Interactive Detection**
```bash
# Start scheduler with stats
sudo scx_codex --verbose --interval 1

# Run interactive workload (e.g., browser, game)
# Check stats - should see tasks in Tier 0-2 (interactive)
```

**Test 3: Load Balancing**
```bash
# Stress test with imbalanced load
taskset -c 0-3 stress-ng --cpu 4 &
taskset -c 4-7 stress-ng --cpu 1 &

# Watch load distribution
watch -n 1 'mpstat -P ALL 1 1'

# Should see load redistributed across CPUs
```

**Test 4: NUMA Awareness**
```bash
# Only on NUMA systems
numactl --cpunodebind=0 stress-ng --cpu 8 &
numactl --cpunodebind=1 stress-ng --cpu 8 &

# Check tasks stay on correct NUMA node
watch -n 1 'numastat -p $(pgrep stress-ng)'
```

**Test 5: P/E Core Placement**
```bash
# Only on hybrid systems (Intel 12th gen+)
# Interactive workload should go to P-cores
# Batch workload should go to E-cores
```

### Performance Benchmarks

**Scheduler Overhead**:
```bash
# Measure scheduling latency
sudo perf record -e sched:sched_switch -a sleep 10
sudo perf report --stdio

# Goal: < 5µs average latency
```

**Throughput**:
```bash
# Sysbench CPU test
sysbench cpu --threads=8 --time=60 run

# Goal: Within 5% of CFS
```

**Latency (Gaming)**:
```bash
# Frame time distribution
mangohud --dlsym glxgears

# Goal: 1% low > 90% of average FPS
```

**Power Consumption**:
```bash
# Measure power (Linux PowerTOP)
sudo powertop

# Goal: Comparable to CFS in balanced mode
```

### Stress Tests

```bash
# 1. Fork bomb (stress task creation)
:(){ :|:& };:  # WARNING: Use in VM only!

# 2. High context switch rate
stress-ng --switch 256 --timeout 60s

# 3. Memory pressure
stress-ng --vm 4 --vm-bytes 80% --timeout 60s

# 4. I/O intensive
fio --name=randread --rw=randread --bs=4k --numjobs=4 --runtime=60

# 5. Mixed workload
stress-ng --cpu 4 --io 2 --vm 2 --timeout 300s
```

### Success Criteria

| Metric | Target | How to Measure |
|--------|--------|----------------|
| **Scheduler Latency** | < 150 cycles | perf stat, custom BPF tracing |
| **Direct Dispatch Rate** | > 85% | Scheduler statistics |
| **Load Balance Latency** | < 100ms | mpstat, sar |
| **Interactive FPS (1% low)** | > 90% of avg | MangoHud, FRAPS |
| **Throughput vs CFS** | Within 5% | sysbench, kernel compilation |
| **NUMA Efficiency** | < 10% cross-node | numastat |
| **Power Consumption** | ≤ CFS | powertop, Intel RAPL |

---

**END OF PROMPT**

This comprehensive guide provides all necessary information to implement the ultimate high-performance sched_ext scheduler. Follow the algorithms, optimizations, and best practices documented here to create a production-ready scheduler that matches or exceeds kernel CFS/EEVDF performance.
