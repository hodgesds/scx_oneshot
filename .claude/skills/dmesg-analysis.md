---
name: dmesg-analysis
description: Analyze kernel dmesg messages for scheduler crashes, BPF verifier issues, and sched_ext problems. Use when diagnosing kernel errors, scheduler failures, or system issues.
---

# Dmesg Analysis Skill

Analyze kernel dmesg output to diagnose scheduler crashes, BPF issues, and kernel-level failures.

## Project Paths

- **Linux kernel source**: `./deps/linux`
- **sched_ext implementation**: `./deps/linux/kernel/sched/ext.c`
- **BPF verifier**: `./deps/linux/kernel/bpf/verifier.c`
- **Reference schedulers**: `./deps/scx/scheds/`
- **Generated schedulers**: `./scx_claude/`, `./scx_codex/`

## When to Use This Skill

Invoke when:
- Scheduler crashes or fails to load
- BPF program verification fails
- Kernel panics or oops occur
- RCU stalls or hung tasks appear
- Memory issues (OOM) affect schedulers
- Need to trace errors to kernel source

## Capture Commands

```bash
# Local dmesg with timestamps
dmesg -T > /tmp/dmesg.log

# Errors and warnings only
dmesg -T -l err,warn > /tmp/dmesg_errors.log

# Recent messages
dmesg -T | tail -500 > /tmp/dmesg_recent.log

# Watch in real-time
dmesg -w

# Journal kernel messages
journalctl -k -n 500
journalctl -k --since "1 hour ago"
```

## Problem Indicators

### Critical Issues
- `panic`, `Oops`, `BUG:`, `kernel BUG at`
- `general protection fault`, `segmentation fault`
- `unable to handle kernel`, `kernel NULL pointer dereference`
- `Call Trace:`, `RIP:`, `Code:`

### BPF Issues
- `bpf`, `verifier`, `BPF program`
- `invalid`, `verification`, `rejected`
- `R0`, `R1`, ... `R10` (BPF registers)

### sched_ext Issues
- `sched_ext`, `scx_`, `BPF scheduler`
- `dispatch stall`, `errored, disabling`
- `ops.enqueue`, `ops.dispatch`, `ops.select_cpu`

### Memory Issues
- `Out of memory`, `OOM`, `oom-kill`
- `page allocation failure`

### Deadlocks/Hangs
- `hung task`, `blocked for more than`
- `rcu_sched`, `RCU stall`
- `soft lockup`, `hard lockup`

## Analysis Patterns

### Pattern 1: sched_ext Scheduler Crash

**Dmesg indicators**:
```
sched_ext: BPF scheduler "scx_claude" errored, disabling
sched_ext: runtime error (dispatch stall)
```

**Analysis**:
1. Find scheduler name in error
2. Check dispatch/enqueue logic in BPF code
3. Look in `./deps/linux/kernel/sched/ext.c` for error handling
4. Common causes:
   - Dispatch queue not drained
   - Missing `scx_bpf_dispatch()` call
   - Infinite loop in BPF code

### Pattern 2: BPF Verifier Failure

**Dmesg indicators**:
```
bpf: Failed to load program
invalid access to map value, value_size=64 off=72 size=8
```

**Analysis**:
1. Extract register states and error
2. Find failing instruction in BPF code
3. Check verifier code in `./deps/linux/kernel/bpf/verifier.c`
4. Use bpf-verifier skill for detailed analysis

### Pattern 3: Kernel Panic/Oops

**Dmesg indicators**:
```
kernel BUG at kernel/sched/ext.c:1234!
RIP: 0010:scx_function+0x123/0x456
Call Trace:
 <TASK>
 another_function+0x78/0x90
```

**Analysis**:
1. Extract RIP (instruction pointer)
2. Extract full call trace
3. Find code at file:line indicated
4. Trace back through call stack
5. Check `./deps/linux/kernel/sched/ext.c` for the function

### Pattern 4: RCU Stall

**Dmesg indicators**:
```
rcu: INFO: rcu_sched self-detected stall on CPU
```

**Analysis**:
1. Check for tight loops in BPF code
2. Look for missing `cond_resched()` calls
3. Check if interrupts disabled too long

### Pattern 5: OOM Kill

**Dmesg indicators**:
```
Out of memory: Killed process 1234 (scx_claude)
```

**Analysis**:
1. Check for memory leaks in userspace
2. Verify BPF maps have size limits
3. Check task context allocation/deallocation

## Tracing to Source

```bash
# Find function definitions
grep -rn "^function_name" ./deps/linux/kernel/

# Find error messages
grep -r "exact error message" ./deps/linux/

# Find in sched_ext
grep -n "pattern" ./deps/linux/kernel/sched/ext.c

# Find in BPF verifier
grep -n "pattern" ./deps/linux/kernel/bpf/verifier.c
```

## Report Format

```markdown
# Kernel dmesg Analysis Report

## Executive Summary
- **Issues Found**: [count]
- **Severity**: Critical/High/Medium/Low
- **Affected Subsystems**: [list]

## Issue 1: [Brief Description]

### Severity: [Critical/High/Medium/Low]

### Dmesg Evidence
```
[relevant log excerpt]
```

### Stack Trace (if applicable)
```
[call trace from dmesg]
```

### Kernel Code Location
- **Primary**: `./deps/linux/kernel/sched/ext.c:1234` in `function_name()`

### Root Cause Analysis
[What happened and why]

### Recommendations
1. [Action to take]
```

## Key Files

**Kernel Source**:
- `./deps/linux/kernel/sched/ext.c` - sched_ext implementation
- `./deps/linux/kernel/sched/core.c` - Core scheduler
- `./deps/linux/kernel/bpf/verifier.c` - BPF verifier
- `./deps/linux/kernel/bpf/helpers.c` - BPF helpers

**Headers**:
- `./deps/linux/include/linux/sched/ext.h` - sched_ext APIs
- `./deps/linux/include/linux/bpf.h` - BPF APIs

**Reference Schedulers**:
- `./deps/scx/scheds/c/` - C schedulers
- `./deps/scx/scheds/rust/` - Rust schedulers

## Important Guidelines

- Always get full context (20 lines before/after)
- Check timestamps to understand event sequence
- Extract stack traces - they show exact code paths
- Search kernel source for error origins
- Look for patterns (single vs recurring errors)
- Correlate subsystems (BPF + sched_ext + scheduler)
- Provide file:line references for all findings
- Consider what system was doing when it failed
