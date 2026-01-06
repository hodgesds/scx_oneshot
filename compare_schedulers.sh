#!/bin/bash
#
# compare_schedulers.sh - Compare multiple schedulers with statistical analysis
#
# Usage: ./compare_schedulers.sh [options] <scheduler1> <scheduler2> [scheduler3...]
#
# Runs benchmark.sh multiple times for each scheduler and aggregates results
# with statistical analysis (mean, stddev, min, max).

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Default configuration
NUM_RUNS=${NUM_RUNS:-3}
SCHBENCH_DURATION=${SCHBENCH_DURATION:-30}
STRESS_DURATION=${STRESS_DURATION:-30}
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCHMARK_SCRIPT="$SCRIPT_DIR/benchmark.sh"

usage() {
    echo "Usage: $0 [options] <scheduler1> <scheduler2> [scheduler3...]"
    echo ""
    echo "Compare multiple sched_ext schedulers with statistical analysis."
    echo ""
    echo "Options:"
    echo "  -n, --runs NUM       Number of runs per scheduler (default: 3)"
    echo "  -o, --output DIR     Output directory (default: ./comparison_results/<timestamp>)"
    echo "  -b, --baseline NAME  Name of baseline scheduler for relative comparison"
    echo "  -h, --help           Show this help message"
    echo ""
    echo "Environment variables:"
    echo "  NUM_RUNS             Same as --runs"
    echo "  SCHBENCH_DURATION    Duration for schbench tests (default: 30s)"
    echo "  STRESS_DURATION      Duration for stress-ng tests (default: 30s)"
    echo ""
    echo "Examples:"
    echo "  sudo $0 ./scx_claude/target/release/scx_claude ./scx_codex/target/release/scx_codex"
    echo "  sudo $0 -n 5 -b scx_claude ./scx_*/target/release/scx_*"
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

log_header() {
    echo -e "${CYAN}============================================${NC}"
    echo -e "${CYAN}$1${NC}"
    echo -e "${CYAN}============================================${NC}"
}

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "This script must be run as root"
        exit 1
    fi
}

check_dependencies() {
    local missing=()

    for cmd in schbench stress-ng perf bc awk; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing required tools: ${missing[*]}"
        exit 1
    fi

    if [[ ! -x "$BENCHMARK_SCRIPT" ]]; then
        log_error "benchmark.sh not found or not executable: $BENCHMARK_SCRIPT"
        exit 1
    fi
}

# Calculate statistics from a list of numbers
# Usage: calc_stats num1 num2 num3 ...
# Returns: mean stddev min max
calc_stats() {
    local numbers=("$@")
    local n=${#numbers[@]}

    if [[ $n -eq 0 ]]; then
        echo "0 0 0 0"
        return
    fi

    # Calculate using awk for precision
    echo "${numbers[@]}" | tr ' ' '\n' | awk '
    BEGIN { min = 999999999; max = 0; sum = 0; n = 0 }
    {
        val = $1 + 0
        sum += val
        if (val < min) min = val
        if (val > max) max = val
        values[n++] = val
    }
    END {
        if (n == 0) { print "0 0 0 0"; exit }
        mean = sum / n

        # Calculate stddev
        sumsq = 0
        for (i = 0; i < n; i++) {
            sumsq += (values[i] - mean) ^ 2
        }
        if (n > 1) {
            stddev = sqrt(sumsq / (n - 1))
        } else {
            stddev = 0
        }

        printf "%.2f %.2f %.2f %.2f\n", mean, stddev, min, max
    }'
}

# Extract schbench latency percentile from output file
# Usage: extract_schbench_percentile <file> <percentile>
extract_schbench_percentile() {
    local file="$1"
    local percentile="$2"

    if [[ ! -f "$file" ]]; then
        echo "0"
        return
    fi

    grep -oP "${percentile}th percentile.*?:\s*\K[\d.]+" "$file" 2>/dev/null | head -1 || echo "0"
}

# Extract stress-ng bogo ops/s from output file
extract_bogo_ops() {
    local file="$1"

    if [[ ! -f "$file" ]]; then
        echo "0"
        return
    fi

    grep -oP 'bogo ops/s\s*:\s*\K[\d.]+' "$file" 2>/dev/null | head -1 || echo "0"
}

# Extract perf counter value
extract_perf_counter() {
    local file="$1"
    local counter="$2"

    if [[ ! -f "$file" ]]; then
        echo "0"
        return
    fi

    grep -E "^\s*[\d,]+\s+$counter" "$file" 2>/dev/null | awk '{gsub(/,/,""); print $1}' | head -1 || echo "0"
}

run_scheduler_benchmarks() {
    local scheduler="$1"
    local scheduler_name
    scheduler_name=$(basename "$scheduler")
    local scheduler_dir="$OUTPUT_DIR/$scheduler_name"
    mkdir -p "$scheduler_dir"

    log_header "Benchmarking: $scheduler_name"

    for run in $(seq 1 "$NUM_RUNS"); do
        log_info "Run $run of $NUM_RUNS for $scheduler_name"
        local run_dir="$scheduler_dir/run_$run"

        # Export durations for benchmark.sh
        export SCHBENCH_DURATION
        export STRESS_DURATION

        # Run benchmark
        if ! "$BENCHMARK_SCRIPT" "$scheduler" "$run_dir"; then
            log_warn "Run $run failed for $scheduler_name, continuing..."
        fi

        # Cool down between runs
        if [[ $run -lt $NUM_RUNS ]]; then
            log_info "Cooling down for 10 seconds..."
            sleep 10
        fi
    done

    log_success "Completed all runs for $scheduler_name"
}

aggregate_results() {
    local scheduler_name="$1"
    local scheduler_dir="$OUTPUT_DIR/$scheduler_name"
    local agg_file="$scheduler_dir/aggregated.txt"

    log_info "Aggregating results for $scheduler_name"

    {
        echo "========================================"
        echo "Aggregated Results: $scheduler_name"
        echo "========================================"
        echo "Runs: $NUM_RUNS"
        echo ""

        # Schbench latencies
        echo "--- schbench Latencies (microseconds) ---"
        echo ""

        for test in basic oversubscribed light messages; do
            echo "Test: $test"
            for pct in "50.0" "99.0" "99.9"; do
                local values=()
                for run in $(seq 1 "$NUM_RUNS"); do
                    local val
                    val=$(extract_schbench_percentile "$scheduler_dir/run_$run/schbench/$test.out" "$pct")
                    if [[ -n "$val" && "$val" != "0" ]]; then
                        values+=("$val")
                    fi
                done

                if [[ ${#values[@]} -gt 0 ]]; then
                    local stats
                    stats=$(calc_stats "${values[@]}")
                    read -r mean stddev min max <<< "$stats"
                    printf "  %6s pct: mean=%.2f stddev=%.2f min=%.2f max=%.2f\n" \
                        "${pct}th" "$mean" "$stddev" "$min" "$max"
                fi
            done
            echo ""
        done

        # Stress-ng throughput
        echo "--- stress-ng Throughput (bogo ops/s) ---"
        echo ""

        # Find all unique test paths
        local test_paths=()
        for run_dir in "$scheduler_dir"/run_*/stress-ng; do
            if [[ -d "$run_dir" ]]; then
                while IFS= read -r -d '' f; do
                    local rel_path
                    rel_path=$(echo "$f" | sed "s|$run_dir/||")
                    if [[ ! " ${test_paths[*]:-} " =~ " $rel_path " ]]; then
                        test_paths+=("$rel_path")
                    fi
                done < <(find "$run_dir" -name "*.out" -print0 2>/dev/null)
            fi
        done

        for test_path in "${test_paths[@]:-}"; do
            local values=()
            for run in $(seq 1 "$NUM_RUNS"); do
                local val
                val=$(extract_bogo_ops "$scheduler_dir/run_$run/stress-ng/$test_path")
                if [[ -n "$val" && "$val" != "0" ]]; then
                    values+=("$val")
                fi
            done

            if [[ ${#values[@]} -gt 0 ]]; then
                local test_name
                test_name=$(echo "$test_path" | sed 's|/|-|g' | sed 's|\.out$||')
                local stats
                stats=$(calc_stats "${values[@]}")
                read -r mean stddev min max <<< "$stats"
                printf "%-40s mean=%12.2f stddev=%10.2f min=%12.2f max=%12.2f\n" \
                    "$test_name:" "$mean" "$stddev" "$min" "$max"
            fi
        done

        echo ""
        echo "--- Perf Counters (from schbench-basic) ---"
        echo ""

        for counter in "context-switches" "cpu-migrations" "cache-misses" "branch-misses"; do
            local values=()
            for run in $(seq 1 "$NUM_RUNS"); do
                local val
                val=$(extract_perf_counter "$scheduler_dir/run_$run/schbench/basic.perf" "$counter")
                if [[ -n "$val" && "$val" != "0" ]]; then
                    values+=("$val")
                fi
            done

            if [[ ${#values[@]} -gt 0 ]]; then
                local stats
                stats=$(calc_stats "${values[@]}")
                read -r mean stddev min max <<< "$stats"
                printf "%-20s mean=%15.0f stddev=%12.0f min=%15.0f max=%15.0f\n" \
                    "$counter:" "$mean" "$stddev" "$min" "$max"
            fi
        done

    } > "$agg_file"

    log_success "Aggregated results written to: $agg_file"
}

generate_comparison_report() {
    local report_file="$OUTPUT_DIR/comparison_report.txt"
    local csv_file="$OUTPUT_DIR/comparison.csv"

    log_header "Generating Comparison Report"

    {
        echo "========================================"
        echo "Scheduler Comparison Report"
        echo "========================================"
        echo ""
        echo "Date: $(date)"
        echo "Kernel: $(uname -r)"
        echo "Runs per scheduler: $NUM_RUNS"
        echo "Schedulers tested: ${#SCHEDULERS[@]}"
        echo ""

        # List schedulers
        echo "Schedulers:"
        for sched in "${SCHEDULERS[@]}"; do
            echo "  - $(basename "$sched")"
        done
        echo ""

        if [[ -n "${BASELINE:-}" ]]; then
            echo "Baseline: $BASELINE"
            echo ""
        fi

        echo "========================================"
        echo "schbench 99th Percentile Latency (lower is better)"
        echo "========================================"
        echo ""

        printf "%-25s" "Scheduler"
        for test in basic oversubscribed light messages; do
            printf "%15s" "$test"
        done
        echo ""
        printf "%s\n" "$(printf '=%.0s' {1..85})"

        declare -A baseline_values

        for sched in "${SCHEDULERS[@]}"; do
            local name
            name=$(basename "$sched")
            printf "%-25s" "$name"

            for test in basic oversubscribed light messages; do
                local values=()
                for run in $(seq 1 "$NUM_RUNS"); do
                    local val
                    val=$(extract_schbench_percentile "$OUTPUT_DIR/$name/run_$run/schbench/$test.out" "99.0")
                    if [[ -n "$val" && "$val" != "0" ]]; then
                        values+=("$val")
                    fi
                done

                if [[ ${#values[@]} -gt 0 ]]; then
                    local stats
                    stats=$(calc_stats "${values[@]}")
                    read -r mean _ _ _ <<< "$stats"
                    printf "%15.1f" "$mean"

                    # Store baseline values
                    if [[ "$name" == "${BASELINE:-}" ]]; then
                        baseline_values["schbench_$test"]=$mean
                    fi
                else
                    printf "%15s" "N/A"
                fi
            done
            echo ""
        done

        echo ""
        echo "========================================"
        echo "stress-ng Throughput Comparison (higher is better)"
        echo "========================================"
        echo ""

        # Key stress-ng tests to compare
        local key_tests=(
            "cpu/cpu-all"
            "context/context"
            "cache/cache"
            "loadbalance/fork"
            "affinity/affinity"
        )

        printf "%-25s" "Scheduler"
        for test in "${key_tests[@]}"; do
            printf "%15s" "$(basename "$test")"
        done
        echo ""
        printf "%s\n" "$(printf '=%.0s' {1..100})"

        for sched in "${SCHEDULERS[@]}"; do
            local name
            name=$(basename "$sched")
            printf "%-25s" "$name"

            for test in "${key_tests[@]}"; do
                local values=()
                for run in $(seq 1 "$NUM_RUNS"); do
                    local val
                    val=$(extract_bogo_ops "$OUTPUT_DIR/$name/run_$run/stress-ng/$test.out")
                    if [[ -n "$val" && "$val" != "0" ]]; then
                        values+=("$val")
                    fi
                done

                if [[ ${#values[@]} -gt 0 ]]; then
                    local stats
                    stats=$(calc_stats "${values[@]}")
                    read -r mean _ _ _ <<< "$stats"
                    printf "%15.0f" "$mean"

                    if [[ "$name" == "${BASELINE:-}" ]]; then
                        baseline_values["stress_$(basename "$test")"]=$mean
                    fi
                else
                    printf "%15s" "N/A"
                fi
            done
            echo ""
        done

        # Relative comparison if baseline specified
        if [[ -n "${BASELINE:-}" && ${#baseline_values[@]} -gt 0 ]]; then
            echo ""
            echo "========================================"
            echo "Relative Performance vs $BASELINE"
            echo "========================================"
            echo "(For latency: negative is better, for throughput: positive is better)"
            echo ""

            for sched in "${SCHEDULERS[@]}"; do
                local name
                name=$(basename "$sched")
                if [[ "$name" == "$BASELINE" ]]; then
                    continue
                fi

                echo "--- $name vs $BASELINE ---"
                echo ""

                # Latency comparisons
                for test in basic oversubscribed light messages; do
                    local values=()
                    for run in $(seq 1 "$NUM_RUNS"); do
                        local val
                        val=$(extract_schbench_percentile "$OUTPUT_DIR/$name/run_$run/schbench/$test.out" "99.0")
                        if [[ -n "$val" && "$val" != "0" ]]; then
                            values+=("$val")
                        fi
                    done

                    if [[ ${#values[@]} -gt 0 ]]; then
                        local stats
                        stats=$(calc_stats "${values[@]}")
                        read -r mean _ _ _ <<< "$stats"
                        local baseline_val="${baseline_values["schbench_$test"]:-0}"
                        if [[ "$baseline_val" != "0" ]]; then
                            local pct_diff
                            pct_diff=$(echo "scale=2; (($mean - $baseline_val) / $baseline_val) * 100" | bc)
                            printf "  schbench %-15s: %+.1f%%\n" "$test" "$pct_diff"
                        fi
                    fi
                done

                # Throughput comparisons
                for test in "${key_tests[@]}"; do
                    local test_name
                    test_name=$(basename "$test")
                    local values=()
                    for run in $(seq 1 "$NUM_RUNS"); do
                        local val
                        val=$(extract_bogo_ops "$OUTPUT_DIR/$name/run_$run/stress-ng/$test.out")
                        if [[ -n "$val" && "$val" != "0" ]]; then
                            values+=("$val")
                        fi
                    done

                    if [[ ${#values[@]} -gt 0 ]]; then
                        local stats
                        stats=$(calc_stats "${values[@]}")
                        read -r mean _ _ _ <<< "$stats"
                        local baseline_val="${baseline_values["stress_$test_name"]:-0}"
                        if [[ "$baseline_val" != "0" ]]; then
                            local pct_diff
                            pct_diff=$(echo "scale=2; (($mean - $baseline_val) / $baseline_val) * 100" | bc)
                            printf "  stress-ng %-13s: %+.1f%%\n" "$test_name" "$pct_diff"
                        fi
                    fi
                done
                echo ""
            done
        fi

    } > "$report_file"

    # Generate CSV for easy import
    {
        echo "scheduler,test,metric,mean,stddev,min,max"

        for sched in "${SCHEDULERS[@]}"; do
            local name
            name=$(basename "$sched")

            # schbench results
            for test in basic oversubscribed light messages; do
                for pct in "50.0" "99.0" "99.9"; do
                    local values=()
                    for run in $(seq 1 "$NUM_RUNS"); do
                        local val
                        val=$(extract_schbench_percentile "$OUTPUT_DIR/$name/run_$run/schbench/$test.out" "$pct")
                        if [[ -n "$val" && "$val" != "0" ]]; then
                            values+=("$val")
                        fi
                    done

                    if [[ ${#values[@]} -gt 0 ]]; then
                        local stats
                        stats=$(calc_stats "${values[@]}")
                        read -r mean stddev min max <<< "$stats"
                        echo "$name,schbench-$test,p${pct}-latency,$mean,$stddev,$min,$max"
                    fi
                done
            done

            # stress-ng results
            for test_path in cpu/cpu-all context/context cache/cache loadbalance/fork affinity/affinity; do
                local values=()
                for run in $(seq 1 "$NUM_RUNS"); do
                    local val
                    val=$(extract_bogo_ops "$OUTPUT_DIR/$name/run_$run/stress-ng/$test_path.out")
                    if [[ -n "$val" && "$val" != "0" ]]; then
                        values+=("$val")
                    fi
                done

                if [[ ${#values[@]} -gt 0 ]]; then
                    local stats
                    stats=$(calc_stats "${values[@]}")
                    read -r mean stddev min max <<< "$stats"
                    local test_name
                    test_name=$(echo "$test_path" | sed 's|/|-|g')
                    echo "$name,stress-$test_name,bogo-ops,$mean,$stddev,$min,$max"
                fi
            done
        done
    } > "$csv_file"

    log_success "Comparison report written to: $report_file"
    log_success "CSV data written to: $csv_file"

    echo ""
    cat "$report_file"
}

# =============================================================================
# Main
# =============================================================================

main() {
    local OUTPUT_DIR=""
    local BASELINE=""
    local -a SCHEDULERS=()

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -n|--runs)
                NUM_RUNS="$2"
                shift 2
                ;;
            -o|--output)
                OUTPUT_DIR="$2"
                shift 2
                ;;
            -b|--baseline)
                BASELINE="$2"
                shift 2
                ;;
            -h|--help)
                usage
                ;;
            -*)
                log_error "Unknown option: $1"
                usage
                ;;
            *)
                SCHEDULERS+=("$1")
                shift
                ;;
        esac
    done

    if [[ ${#SCHEDULERS[@]} -lt 1 ]]; then
        log_error "At least one scheduler must be specified"
        usage
    fi

    # Validate schedulers
    for sched in "${SCHEDULERS[@]}"; do
        if [[ ! -x "$sched" ]]; then
            log_error "Scheduler not found or not executable: $sched"
            exit 1
        fi
    done

    # Setup output directory
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    OUTPUT_DIR="${OUTPUT_DIR:-./comparison_results/$TIMESTAMP}"
    mkdir -p "$OUTPUT_DIR"

    log_header "Scheduler Comparison Suite"
    log_info "Schedulers: ${#SCHEDULERS[@]}"
    log_info "Runs per scheduler: $NUM_RUNS"
    log_info "Output directory: $OUTPUT_DIR"
    if [[ -n "$BASELINE" ]]; then
        log_info "Baseline: $BASELINE"
    fi

    check_root
    check_dependencies

    # Save configuration
    {
        echo "Date: $(date)"
        echo "Kernel: $(uname -r)"
        echo "Runs: $NUM_RUNS"
        echo "schbench_duration: $SCHBENCH_DURATION"
        echo "stress_duration: $STRESS_DURATION"
        echo "Baseline: ${BASELINE:-none}"
        echo "Schedulers:"
        for sched in "${SCHEDULERS[@]}"; do
            echo "  - $sched"
        done
    } > "$OUTPUT_DIR/config.txt"

    # Run benchmarks for each scheduler
    for sched in "${SCHEDULERS[@]}"; do
        run_scheduler_benchmarks "$sched"

        # Cool down between schedulers
        log_info "Cooling down for 30 seconds between schedulers..."
        sleep 30
    done

    # Aggregate results for each scheduler
    for sched in "${SCHEDULERS[@]}"; do
        aggregate_results "$(basename "$sched")"
    done

    # Generate comparison report
    generate_comparison_report

    log_success "All comparisons complete!"
    log_info "Results stored in: $OUTPUT_DIR"
}

main "$@"
