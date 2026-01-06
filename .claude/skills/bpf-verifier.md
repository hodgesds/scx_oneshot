---
name: bpf-verifier
description: Debug BPF verifier failures and explain verification requirements for sched_ext schedulers. Use when encountering BPF verification errors, understanding verifier constraints, or fixing rejected BPF code.
---

# BPF Verifier Debugging Skill

Debug BPF verifier failures and explain verification requirements for sched_ext scheduler development.

## Project Paths

- **Linux kernel source**: `./deps/linux`
- **sched_ext schedulers**: `./deps/scx`
- **Generated schedulers**: `./scx_claude/`, `./scx_codex/`
- **Verifier source**: `./deps/linux/kernel/bpf/verifier.c`
- **BTF validation**: `./deps/linux/kernel/bpf/btf.c`

## When to Use This Skill

Invoke when:
- BPF program fails to load with verifier errors
- Need to understand verifier constraints
- Fixing "invalid access", "unbounded memory", or pointer arithmetic errors
- Understanding BTF requirements
- Finding verifier-friendly code patterns

## Analysis Workflow

### Step 1: Parse the Error

Extract from verifier output:
- Error type (e.g., "invalid access to map value")
- Register states (R0-R10)
- Context (value_size, offset, size)
- Instruction number

Example error:
```
invalid access to map value, value_size=64 off=72 size=8
R1_w=map_value(id=0,off=0,ks=4,vs=64)
```

### Step 2: Find Context

1. Locate the BPF code causing the error
2. Check struct definitions in `intf.h`
3. Look for similar patterns in reference schedulers:
   - `./deps/scx/scheds/c/scx_simple.bpf.c`
   - `./deps/scx/scheds/rust/scx_rusty/src/bpf/main.bpf.c`

### Step 3: Trace Verifier Logic

If needed, check kernel verifier code:
```bash
grep -n "error message" ./deps/linux/kernel/bpf/verifier.c
```

Key verifier functions:
- `check_mem_access()` - Memory access validation
- `check_ptr_alignment()` - Alignment checking
- `check_helper_call()` - Helper function validation
- `check_map_access()` - Map access validation

## Common Errors and Solutions

### Error 1: "invalid access to map value"

**Cause**: Accessing beyond map value size

**Solution**:
```c
// Before (fails)
value = ctx->field[idx];

// After (add bounds check)
if (idx >= MAX_ENTRIES)
    return;
value = ctx->field[idx];
```

### Error 2: "unbounded memory access"

**Cause**: Verifier can't prove array access is within bounds

**Solutions**:
1. Add explicit bounds check: `if (idx >= MAX) return;`
2. Use `bpf_loop()` for bounded iteration
3. Use `#pragma unroll` for small fixed loops

### Error 3: "R1 pointer arithmetic prohibited"

**Cause**: Direct pointer arithmetic on restricted pointers

**Solution**:
```c
// Before (fails)
ptr = base + offset;

// After (use array indexing)
ptr = &base[offset];
```

### Error 4: "invalid func unknown"

**Cause**: Function not inlined or not available in BPF context

**Solution**:
```c
// Mark all helper functions
__always_inline static int helper_func(...) {
    // ...
}
```

### Error 5: "math between map_value pointer and register"

**Cause**: Verifier tracking lost during pointer math

**Solution**:
```c
// Read into stack variable first
u64 tmp = ctx->value;
tmp += offset;
ctx->value = tmp;
```

### Error 6: "infinite loop detected"

**Cause**: Verifier can't prove loop terminates

**Solutions**:
1. Use `bpf_loop()` helper
2. Use `#pragma unroll` for small loops
3. Add explicit loop bound checks

### Error 7: "the call stack of N frames is too deep"

**Cause**: Too many nested function calls

**Solution**:
1. Add `__always_inline` to more functions
2. Flatten call hierarchy
3. Move complex logic to userspace

## Key Patterns from Reference Schedulers

### Bounds Checking Pattern
From `./deps/scx/scheds/rust/scx_rusty/src/bpf/main.bpf.c`:
```c
struct task_ctx *ctx = bpf_map_lookup_elem(&task_data, &pid);
if (!ctx)
    return;

if (idx >= MAX_ENTRIES)
    return;

value = ctx->field[idx];
```

### Safe Map Access Pattern
```c
struct task_ctx *ctx = bpf_task_storage_get(&task_map, p, 0, 0);
if (!ctx)
    return SCX_TASK_NONE;
```

### Helper Function Pattern
```c
__always_inline static bool is_valid(u32 val) {
    return val < MAX_VAL;
}
```

## Debugging Commands

```bash
# Load with verbose verifier output
sudo ./target/release/scx_claude -v 2>&1 | tee verifier.log

# Check kernel log for errors
sudo dmesg | tail -100

# Use bpftool for detailed verification
sudo bpftool prog load obj.o /sys/fs/bpf/test 2>&1 | tee verifier.log
```

## Reference Files

**Scheduler Examples**:
- `./deps/scx/scheds/c/scx_simple.bpf.c` - Simplest patterns
- `./deps/scx/scheds/c/scx_qmap.bpf.c` - Queue map patterns
- `./deps/scx/scheds/rust/scx_rusty/src/bpf/main.bpf.c` - Complex patterns

**Kernel Verifier**:
- `./deps/linux/kernel/bpf/verifier.c` - Main implementation
- `./deps/linux/include/linux/bpf_verifier.h` - Data structures

**BPF Headers**:
- `./deps/scx/scheds/include/scx/common.bpf.h` - Common patterns
- `./deps/linux/include/linux/bpf.h` - BPF APIs

## Output Format

When analyzing verifier errors, provide:

```markdown
## BPF Verifier Error Analysis

### Error Summary
[One-line description]

### Full Error
[Paste complete verifier error]

### Problematic Code
**File**: `path/to/file.bpf.c:line`
[Show the failing code]

### Root Cause
[Explain why verifier rejected it]

### Solution
[Provide working code]

### Why This Works
[Explain how solution satisfies verifier]
```

## Important Guidelines

- Always provide file:line references
- Show working examples from reference schedulers
- Explain the "why" not just the fix
- Consider kernel version differences
- Check BTF requirements for many errors
- Never suggest disabling verifier checks
