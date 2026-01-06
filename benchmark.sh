#!/bin/bash
#
# benchmark.sh - Comprehensive scheduler benchmark suite
#
# Usage: ./benchmark.sh <scheduler_binary> [output_dir]
#
# Runs schbench and stress-ng benchmarks with perf stat metrics
# to evaluate scheduler performance characteristics.

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Default configuration
SCHBENCH_DURATION=${SCHBENCH_DURATION:-30}
STRESS_DURATION=${STRESS_DURATION:-30}
NUM_CPUS=$(nproc)
HALF_CPUS=$((NUM_CPUS / 2))

usage() {
    echo "Usage: $0 <scheduler_binary> [output_dir]"
    echo ""
    echo "Arguments:"
    echo "  scheduler_binary  Path to the scheduler binary (e.g., ./target/release/scx_claude)"
    echo "  output_dir        Directory to store results (default: ./benchmark_results/<timestamp>)"
    echo ""
    echo "Environment variables:"
    echo "  SCHBENCH_DURATION  Duration for schbench tests in seconds (default: 30)"
    echo "  STRESS_DURATION    Duration for stress-ng tests in seconds (default: 30)"
    echo ""
    echo "Example:"
    echo "  sudo ./benchmark.sh ./scx_claude/target/release/scx_claude"
    exit 1
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "This script must be run as root (scheduler requires root privileges)"
        exit 1
    fi
}

check_dependencies() {
    local missing=()

    for cmd in schbench stress-ng perf; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing required tools: ${missing[*]}"
        echo "Install with:"
        echo "  schbench: https://git.kernel.org/pub/scm/linux/kernel/git/mason/schbench.git"
        echo "  stress-ng: apt install stress-ng / dnf install stress-ng"
        echo "  perf: apt install linux-tools-common / dnf install perf"
        exit 1
    fi
}

start_scheduler() {
    local binary="$1"
    log_info "Starting scheduler: $binary"

    # Start scheduler in background
    "$binary" &> "$OUTPUT_DIR/scheduler.log" &
    SCHEDULER_PID=$!

    # Wait for scheduler to initialize
    sleep 2

    # Verify scheduler is running
    if ! kill -0 "$SCHEDULER_PID" 2>/dev/null; then
        log_error "Scheduler failed to start. Check $OUTPUT_DIR/scheduler.log"
        exit 1
    fi

    # Verify sched_ext is active
    if [[ -f /sys/kernel/debug/sched/ext/root/ops ]]; then
        local active_sched
        active_sched=$(cat /sys/kernel/debug/sched/ext/root/ops 2>/dev/null || echo "unknown")
        log_success "Scheduler active: $active_sched"
    else
        log_warn "Cannot verify sched_ext status (debugfs not mounted or not available)"
    fi
}

stop_scheduler() {
    if [[ -n "${SCHEDULER_PID:-}" ]]; then
        log_info "Stopping scheduler (PID: $SCHEDULER_PID)"
        kill "$SCHEDULER_PID" 2>/dev/null || true
        wait "$SCHEDULER_PID" 2>/dev/null || true
        unset SCHEDULER_PID
    fi
}

cleanup() {
    stop_scheduler
    log_info "Cleanup complete"
}

trap cleanup EXIT

run_with_perf() {
    local name="$1"
    local output_file="$2"
    shift 2
    local cmd=("$@")

    log_info "Running: $name"

    # Run with perf stat -ddd for maximum detail
    perf stat -ddd -o "$output_file.perf" -- "${cmd[@]}" > "$output_file.out" 2>&1 || true

    log_success "Completed: $name"
}

# =============================================================================
# Schbench Benchmarks
# =============================================================================

run_schbench_tests() {
    log_info "=== Running schbench benchmarks ==="
    local schbench_dir="$OUTPUT_DIR/schbench"
    mkdir -p "$schbench_dir"

    # Test 1: Basic latency test (1 thread per CPU)
    run_with_perf "schbench-basic" "$schbench_dir/basic" \
        schbench -m 1 -t "$NUM_CPUS" -r "$SCHBENCH_DURATION"

    # Test 2: Oversubscribed (2x threads vs CPUs)
    run_with_perf "schbench-oversubscribed" "$schbench_dir/oversubscribed" \
        schbench -m 2 -t "$NUM_CPUS" -r "$SCHBENCH_DURATION"

    # Test 3: Light load (half CPUs)
    run_with_perf "schbench-light" "$schbench_dir/light" \
        schbench -m 1 -t "$HALF_CPUS" -r "$SCHBENCH_DURATION"

    # Test 4: Heavy message passing (multiple message threads)
    run_with_perf "schbench-messages" "$schbench_dir/messages" \
        schbench -m 4 -t "$HALF_CPUS" -r "$SCHBENCH_DURATION"

    log_success "=== schbench benchmarks complete ==="
}

# =============================================================================
# stress-ng Benchmarks
# =============================================================================

run_stress_cpu_throughput() {
    log_info "--- CPU Throughput Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/cpu"
    mkdir -p "$stress_dir"

    # Pure CPU compute (all methods)
    run_with_perf "stress-cpu-all" "$stress_dir/cpu-all" \
        stress-ng --cpu "$NUM_CPUS" --cpu-method all --timeout "${STRESS_DURATION}s" --metrics-brief

    # Integer arithmetic
    run_with_perf "stress-cpu-int" "$stress_dir/cpu-int" \
        stress-ng --cpu "$NUM_CPUS" --cpu-method int64 --timeout "${STRESS_DURATION}s" --metrics-brief

    # Floating point
    run_with_perf "stress-cpu-fp" "$stress_dir/cpu-fp" \
        stress-ng --cpu "$NUM_CPUS" --cpu-method double --timeout "${STRESS_DURATION}s" --metrics-brief

    # Matrix operations (cache-heavy)
    run_with_perf "stress-cpu-matrix" "$stress_dir/cpu-matrix" \
        stress-ng --cpu "$NUM_CPUS" --cpu-method matrixprod --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_stress_cache() {
    log_info "--- Cache Performance Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/cache"
    mkdir -p "$stress_dir"

    # L1/L2/L3 cache stress
    run_with_perf "stress-cache" "$stress_dir/cache" \
        stress-ng --cache "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Cache line contention
    run_with_perf "stress-cache-line" "$stress_dir/cache-line" \
        stress-ng --cacheline "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Memory bandwidth (impacts cache)
    run_with_perf "stress-stream" "$stress_dir/stream" \
        stress-ng --stream "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # LLC stress specifically
    run_with_perf "stress-l1cache" "$stress_dir/l1cache" \
        stress-ng --l1cache "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_stress_context_switch() {
    log_info "--- Context Switch Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/context"
    mkdir -p "$stress_dir"

    # Context switching stress
    run_with_perf "stress-context" "$stress_dir/context" \
        stress-ng --context "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Yield stress (voluntary context switches)
    run_with_perf "stress-yield" "$stress_dir/yield" \
        stress-ng --yield "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Switch stress (process switching)
    run_with_perf "stress-switch" "$stress_dir/switch" \
        stress-ng --switch "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_stress_load_balancing() {
    log_info "--- Load Balancing Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/loadbalance"
    mkdir -p "$stress_dir"

    # Fork/exec stress (new task creation/placement)
    run_with_perf "stress-fork" "$stress_dir/fork" \
        stress-ng --fork "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Clone stress (thread creation)
    run_with_perf "stress-clone" "$stress_dir/clone" \
        stress-ng --clone "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Spawn stress (combined fork+exec)
    run_with_perf "stress-spawn" "$stress_dir/spawn" \
        stress-ng --spawn "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Mixed workload (tests load balancing across different task types)
    run_with_perf "stress-mixed" "$stress_dir/mixed" \
        stress-ng --cpu "$HALF_CPUS" --io "$HALF_CPUS" --vm 2 --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_stress_affinity() {
    log_info "--- Affinity Change Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/affinity"
    mkdir -p "$stress_dir"

    # CPU affinity changes
    run_with_perf "stress-affinity" "$stress_dir/affinity" \
        stress-ng --affinity "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # CPU pinning stress
    run_with_perf "stress-cpu-pinned" "$stress_dir/cpu-pinned" \
        stress-ng --taskset 0 --cpu 1 --timeout "${STRESS_DURATION}s" --metrics-brief

    # NUMA stress (if available)
    if [[ -d /sys/devices/system/node/node1 ]]; then
        run_with_perf "stress-numa" "$stress_dir/numa" \
            stress-ng --numa "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief
    else
        log_warn "Skipping NUMA test (single node system)"
    fi
}

run_stress_scheduling_classes() {
    log_info "--- Scheduling Class Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/sched"
    mkdir -p "$stress_dir"

    # Scheduler policy stress
    run_with_perf "stress-schedpolicy" "$stress_dir/schedpolicy" \
        stress-ng --schedpolicy "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Priority changes
    run_with_perf "stress-nice" "$stress_dir/nice" \
        stress-ng --nice "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Deadline simulation (periodic tasks)
    run_with_perf "stress-cyclic" "$stress_dir/cyclic" \
        stress-ng --cyclic "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_stress_ipc() {
    log_info "--- IPC/Communication Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/ipc"
    mkdir -p "$stress_dir"

    # Pipe communication (producer-consumer)
    run_with_perf "stress-pipe" "$stress_dir/pipe" \
        stress-ng --pipe "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Message queue stress
    run_with_perf "stress-mq" "$stress_dir/mq" \
        stress-ng --mq "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Semaphore contention
    run_with_perf "stress-sem" "$stress_dir/sem" \
        stress-ng --sem "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Futex stress (userspace locking)
    run_with_perf "stress-futex" "$stress_dir/futex" \
        stress-ng --futex "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_stress_realworld() {
    log_info "--- Real-world Simulation Tests ---"
    local stress_dir="$OUTPUT_DIR/stress-ng/realworld"
    mkdir -p "$stress_dir"

    # Web server simulation (mixed I/O + CPU)
    run_with_perf "stress-sock" "$stress_dir/sock" \
        stress-ng --sock "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Database-like workload (random access + compute)
    run_with_perf "stress-bsearch" "$stress_dir/bsearch" \
        stress-ng --bsearch "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Compiler-like workload (fork + exec + CPU)
    run_with_perf "stress-exec" "$stress_dir/exec" \
        stress-ng --exec "$HALF_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief

    # Timer-heavy workload (periodic wakeups)
    run_with_perf "stress-timer" "$stress_dir/timer" \
        stress-ng --timer "$NUM_CPUS" --timeout "${STRESS_DURATION}s" --metrics-brief
}

run_all_stress_tests() {
    log_info "=== Running stress-ng benchmarks ==="

    run_stress_cpu_throughput
    run_stress_cache
    run_stress_context_switch
    run_stress_load_balancing
    run_stress_affinity
    run_stress_scheduling_classes
    run_stress_ipc
    run_stress_realworld

    log_success "=== stress-ng benchmarks complete ==="
}

# =============================================================================
# Results Summary
# =============================================================================

generate_summary() {
    log_info "=== Generating Summary ==="
    local summary_file="$OUTPUT_DIR/summary.txt"

    {
        echo "========================================"
        echo "Benchmark Summary"
        echo "========================================"
        echo ""
        echo "Scheduler: $SCHEDULER_BINARY"
        echo "Date: $(date)"
        echo "Kernel: $(uname -r)"
        echo "CPUs: $NUM_CPUS"
        echo "Duration: schbench=${SCHBENCH_DURATION}s, stress-ng=${STRESS_DURATION}s"
        echo ""
        echo "========================================"
        echo "schbench Results"
        echo "========================================"

        for f in "$OUTPUT_DIR"/schbench/*.out; do
            if [[ -f "$f" ]]; then
                echo ""
                echo "--- $(basename "$f" .out) ---"
                # Extract latency percentiles from schbench output
                grep -E "(Latency|50\.0th|75\.0th|90\.0th|99\.0th|99\.9th|max)" "$f" 2>/dev/null || echo "No latency data"
            fi
        done

        echo ""
        echo "========================================"
        echo "stress-ng Metrics Summary"
        echo "========================================"

        # Find all stress-ng output files and extract bogo ops
        find "$OUTPUT_DIR/stress-ng" -name "*.out" -type f | sort | while read -r f; do
            local testname
            testname=$(echo "$f" | sed "s|$OUTPUT_DIR/stress-ng/||" | sed 's|/|-|g' | sed 's|\.out$||')
            local bogo
            bogo=$(grep -oP 'bogo ops/s\s*:\s*\K[\d.]+' "$f" 2>/dev/null | head -1 || echo "N/A")
            printf "%-40s %s bogo ops/s\n" "$testname" "$bogo"
        done

        echo ""
        echo "========================================"
        echo "Perf Counter Highlights"
        echo "========================================"

        # Extract key perf metrics from a few tests
        for f in "$OUTPUT_DIR"/schbench/basic.perf "$OUTPUT_DIR"/stress-ng/context/context.perf; do
            if [[ -f "$f" ]]; then
                echo ""
                echo "--- $(basename "$f" .perf) ---"
                grep -E "(context-switches|cpu-migrations|page-faults|cycles|instructions|cache-misses|branch-misses)" "$f" 2>/dev/null | head -20 || true
            fi
        done

    } > "$summary_file"

    log_success "Summary written to: $summary_file"
    cat "$summary_file"
}

# =============================================================================
# Main
# =============================================================================

main() {
    if [[ $# -lt 1 ]]; then
        usage
    fi

    SCHEDULER_BINARY="$1"

    if [[ ! -x "$SCHEDULER_BINARY" ]]; then
        log_error "Scheduler binary not found or not executable: $SCHEDULER_BINARY"
        exit 1
    fi

    # Setup output directory
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    SCHEDULER_NAME=$(basename "$SCHEDULER_BINARY")
    OUTPUT_DIR="${2:-./benchmark_results/${SCHEDULER_NAME}_${TIMESTAMP}}"
    mkdir -p "$OUTPUT_DIR"

    log_info "Benchmark Configuration:"
    log_info "  Scheduler: $SCHEDULER_BINARY"
    log_info "  Output: $OUTPUT_DIR"
    log_info "  CPUs: $NUM_CPUS"
    log_info "  schbench duration: ${SCHBENCH_DURATION}s"
    log_info "  stress-ng duration: ${STRESS_DURATION}s"

    check_root
    check_dependencies

    # Save system info
    {
        echo "Kernel: $(uname -r)"
        echo "CPUs: $NUM_CPUS"
        echo "Date: $(date)"
        echo "Scheduler: $SCHEDULER_BINARY"
        lscpu
    } > "$OUTPUT_DIR/system_info.txt"

    start_scheduler "$SCHEDULER_BINARY"

    run_schbench_tests
    run_all_stress_tests

    stop_scheduler

    generate_summary

    log_success "All benchmarks complete!"
    log_info "Results stored in: $OUTPUT_DIR"
}

main "$@"
