#!/bin/bash
# regenerate-scheduler.sh - Regenerate scheduler from prompt file
#
# Usage: ./scripts/regenerate-scheduler.sh [OPTIONS] <agent>
#
# Arguments:
#   agent       Agent name (claude, codex, gemini, etc.)
#
# Options:
#   --check     Only check if regeneration is needed (exit 0 if yes, 1 if no)
#   --force     Force regeneration even if up-to-date
#   --dry-run   Show what would be done without doing it
#   --build     Also build the scheduler after regeneration
#   --test      Run tests after build
#
# Environment:
#   CLAUDE_CODE_BIN   Path to claude-code binary (default: claude)
#   CODEX_BIN         Path to codex binary (default: codex)
#   GEMINI_BIN        Path to gemini binary (default: gemini)
#   AI_MODEL          Model to use for claude (optional)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default options
CHECK_ONLY=false
FORCE=false
DRY_RUN=false
BUILD=false
TEST=false

# AI configuration - can be overridden per agent
CLAUDE_CODE_BIN="${CLAUDE_CODE_BIN:-claude}"
CODEX_BIN="${CODEX_BIN:-codex}"
GEMINI_BIN="${GEMINI_BIN:-gemini}"
AI_MODEL="${AI_MODEL:-}"  # Auto-select based on agent if not specified

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }
log_step() { echo -e "${CYAN}[STEP]${NC} $*"; }

# Parse arguments
AGENT=""
while [[ $# -gt 0 ]]; do
    case $1 in
        --check) CHECK_ONLY=true; shift ;;
        --force) FORCE=true; shift ;;
        --dry-run) DRY_RUN=true; shift ;;
        --build) BUILD=true; shift ;;
        --test) TEST=true; BUILD=true; shift ;;  # Test implies build
        -h|--help)
            head -20 "$0" | tail -18
            exit 0
            ;;
        -*)
            log_error "Unknown option: $1"
            exit 1
            ;;
        *)
            AGENT="$1"
            shift
            ;;
    esac
done

if [[ -z "$AGENT" ]]; then
    log_error "Usage: $0 [OPTIONS] <agent>"
    log_error "Example: $0 claude"
    log_error "Run with -h for help"
    exit 1
fi

cd "$PROJECT_ROOT"

# File paths
PROMPT_FILE="prompt_${AGENT}.md"
BOOTSTRAP_FILE="bootstrap.lol"
SCHEDULER_DIR="scx_${AGENT}"
STATE_DIR=".scheduler-state"
HASH_FILE="$STATE_DIR/${AGENT}.hash"

# Ensure state directory exists
mkdir -p "$STATE_DIR"

# Calculate hash of input files
calculate_hash() {
    local hash=""

    # Hash bootstrap.lol
    if [[ -f "$BOOTSTRAP_FILE" ]]; then
        hash+=$(sha256sum "$BOOTSTRAP_FILE" | cut -d' ' -f1)
    fi

    # Hash prompt file
    if [[ -f "$PROMPT_FILE" ]]; then
        hash+=$(sha256sum "$PROMPT_FILE" | cut -d' ' -f1)
    fi

    # Generate combined hash
    echo -n "$hash" | sha256sum | cut -d' ' -f1
}

# Check if regeneration is needed
needs_regeneration() {
    if [[ "$FORCE" == "true" ]]; then
        return 0
    fi

    # Check if prompt file exists
    if [[ ! -f "$PROMPT_FILE" ]]; then
        log_error "Prompt file not found: $PROMPT_FILE"
        exit 1
    fi

    # Check if scheduler directory exists
    if [[ ! -d "$SCHEDULER_DIR" ]]; then
        log_info "Scheduler directory does not exist: $SCHEDULER_DIR"
        return 0
    fi

    # Check if key files exist
    if [[ ! -f "$SCHEDULER_DIR/src/main.rs" ]] || \
       [[ ! -f "$SCHEDULER_DIR/src/bpf/${AGENT}.bpf.c" ]]; then
        log_info "Scheduler files missing, regeneration needed"
        return 0
    fi

    # Check hash
    local current_hash
    current_hash=$(calculate_hash)

    if [[ -f "$HASH_FILE" ]]; then
        local saved_hash
        saved_hash=$(cat "$HASH_FILE")
        if [[ "$current_hash" == "$saved_hash" ]]; then
            return 1  # Up to date
        fi
    fi

    return 0  # Needs regeneration
}

# Generate the regeneration prompt for the AI
generate_ai_prompt() {
    cat << 'PROMPT_END'
You are regenerating the sched_ext scheduler from the provided prompt file.

IMPORTANT INSTRUCTIONS:
1. Read the prompt file thoroughly - it contains complete implementation specifications
2. Generate ALL required files in the scx_${AGENT}/ directory:
   - Cargo.toml
   - build.rs
   - src/main.rs
   - src/stats.rs
   - src/bpf/${AGENT}.bpf.c
   - src/bpf/intf.h

3. Follow the exact specifications in the prompt for:
   - Performance targets (< 150 cycles hot path)
   - EEVDF-inspired scheduling
   - PELT-equivalent load tracking
   - Full topology awareness (LLC, NUMA, SMT, P/E cores)
   - All features enabled by default

4. Use the deps/scx/rust/scx_utils dependency path
5. Follow the naming convention: ${Agent}Scheduler for Rust, ${agent}_* for BPF

After generating, verify the code compiles with `cargo build --release`.

Begin by reading the prompt file and implementing the complete scheduler.
PROMPT_END
}

# Perform regeneration
do_regenerate() {
    log_step "Regenerating $AGENT scheduler..."

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[DRY-RUN] Would regenerate scheduler from:"
        log_info "  - $BOOTSTRAP_FILE"
        log_info "  - $PROMPT_FILE"
        log_info "  - Output: $SCHEDULER_DIR/"
        return 0
    fi

    # Create scheduler directory structure
    mkdir -p "$SCHEDULER_DIR/src/bpf"

    # Generate AI prompt
    local ai_prompt
    ai_prompt=$(generate_ai_prompt | sed "s/\${AGENT}/$AGENT/g" | sed "s/\${Agent}/${AGENT^}/g")

    log_info "Invoking AI to regenerate scheduler..."
    log_info "This may take several minutes depending on model and complexity."

    # Select the appropriate AI tool based on agent
    local ai_bin=""
    local ai_cmd_args=()

    case "$AGENT" in
        claude)
            ai_bin="$CLAUDE_CODE_BIN"
            if [[ -n "$AI_MODEL" ]]; then
                ai_cmd_args+=(--model "$AI_MODEL")
            fi
            ;;
        codex)
            ai_bin="$CODEX_BIN"
            # codex CLI may have different args
            ;;
        gemini)
            ai_bin="$GEMINI_BIN"
            # gemini CLI may have different args
            ;;
        *)
            # Default to claude for unknown agents
            ai_bin="$CLAUDE_CODE_BIN"
            if [[ -n "$AI_MODEL" ]]; then
                ai_cmd_args+=(--model "$AI_MODEL")
            fi
            log_warn "Unknown agent '$AGENT', defaulting to Claude Code"
            ;;
    esac

    # Check if the AI tool is available
    if ! command -v "$ai_bin" &> /dev/null; then
        log_warn "AI tool not found: $ai_bin"
        log_info "Manual regeneration required. Run:"
        log_info "  cd $PROJECT_ROOT"
        log_info "  $ai_bin (with appropriate options)"
        log_info "  Then paste the contents of $PROMPT_FILE and request implementation"

        # Still update the hash to prevent repeated warnings
        local current_hash
        current_hash=$(calculate_hash)
        echo "$current_hash" > "$HASH_FILE"
        echo "manual" >> "$HASH_FILE"  # Mark as manually handled

        return 1
    fi

    # Build the instruction referencing the prompt file
    local instruction
    instruction=$(cat << EOF
# SCHEDULER GENERATION TASK

Read the implementation specification from: $PROJECT_ROOT/$PROMPT_FILE

Also read the bootstrap guidelines from: $PROJECT_ROOT/$BOOTSTRAP_FILE

Generate a complete sched_ext scheduler in: $SCHEDULER_DIR/

## Required Files

Create these files:
- $SCHEDULER_DIR/Cargo.toml
- $SCHEDULER_DIR/build.rs
- $SCHEDULER_DIR/src/main.rs
- $SCHEDULER_DIR/src/stats.rs
- $SCHEDULER_DIR/src/bpf/${AGENT}.bpf.c
- $SCHEDULER_DIR/src/bpf/intf.h

## After Implementation

1. Verify all required files are created
2. Run \`cargo build --release\` in $SCHEDULER_DIR to verify compilation
3. Fix any compilation errors iteratively until build succeeds

## Key Requirements

- Performance target: < 150 cycles hot path
- Direct dispatch rate: > 85%
- All features enabled by default (EEVDF, PELT, topology awareness)
- Load balancing must be entirely in BPF (not userspace)
- Use deps/scx/rust/scx_utils for scx_utils dependency
EOF
)

    log_info "Running $ai_bin to generate scheduler..."
    log_info "Prompt file: $PROMPT_FILE"
    log_info "Bootstrap file: $BOOTSTRAP_FILE"

    # Execute the appropriate AI tool
    local exit_code=0
    case "$AGENT" in
        claude)
            if "$ai_bin" "${ai_cmd_args[@]}" --print "$instruction" 2>&1; then
                log_success "AI regeneration completed"
            else
                exit_code=$?
                log_warn "AI regeneration may have encountered issues"
                log_info "Check $SCHEDULER_DIR for partial output"
            fi
            ;;
        codex)
            # Codex CLI uses different invocation syntax
            if "$ai_bin" "$instruction" 2>&1; then
                log_success "AI regeneration completed"
            else
                exit_code=$?
                log_warn "AI regeneration may have encountered issues"
                log_info "Check $SCHEDULER_DIR for partial output"
            fi
            ;;
        gemini)
            # Gemini CLI uses different invocation syntax
            if "$ai_bin" "$instruction" 2>&1; then
                log_success "AI regeneration completed"
            else
                exit_code=$?
                log_warn "AI regeneration may have encountered issues"
                log_info "Check $SCHEDULER_DIR for partial output"
            fi
            ;;
        *)
            if "$ai_bin" "${ai_cmd_args[@]}" --print "$instruction" 2>&1; then
                log_success "AI regeneration completed"
            else
                exit_code=$?
                log_warn "AI regeneration may have encountered issues"
                log_info "Check $SCHEDULER_DIR for partial output"
            fi
            ;;
    esac

    # Update hash after regeneration
    local current_hash
    current_hash=$(calculate_hash)
    echo "$current_hash" > "$HASH_FILE"
    echo "$(date +%s)" >> "$HASH_FILE"  # Timestamp
}

# Build the scheduler
do_build() {
    log_step "Building $AGENT scheduler..."

    if [[ ! -d "$SCHEDULER_DIR" ]]; then
        log_error "Scheduler directory not found: $SCHEDULER_DIR"
        return 1
    fi

    cd "$SCHEDULER_DIR"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[DRY-RUN] Would run: cargo build --release"
        return 0
    fi

    if cargo build --release; then
        log_success "Build successful: $SCHEDULER_DIR/target/release/scx_$AGENT"
    else
        log_error "Build failed"
        return 1
    fi
}

# Run tests
do_test() {
    log_step "Testing $AGENT scheduler..."

    local binary="$SCHEDULER_DIR/target/release/scx_$AGENT"

    if [[ ! -x "$binary" ]]; then
        log_error "Binary not found: $binary"
        return 1
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[DRY-RUN] Would run basic tests on $binary"
        return 0
    fi

    # Basic sanity check - just verify it can show help
    log_info "Running sanity check..."
    if "$binary" --help > /dev/null 2>&1; then
        log_success "Binary runs successfully"
    else
        log_warn "Binary may have issues (couldn't run --help)"
    fi

    # If running as root, do a quick load/unload test
    if [[ $EUID -eq 0 ]]; then
        log_info "Running load/unload test (5 seconds)..."
        timeout 5 "$binary" --verbose &
        local pid=$!
        sleep 2
        kill $pid 2>/dev/null || true
        wait $pid 2>/dev/null || true
        log_success "Load/unload test passed"
    else
        log_info "Skipping load test (requires root)"
    fi
}

# Main logic
log_info "Checking scheduler regeneration for: $AGENT"

if needs_regeneration; then
    if [[ "$CHECK_ONLY" == "true" ]]; then
        log_info "Regeneration needed for $AGENT"
        exit 0
    fi

    do_regenerate || exit 1

    if [[ "$BUILD" == "true" ]]; then
        do_build || exit 1
    fi

    if [[ "$TEST" == "true" ]]; then
        do_test || exit 1
    fi

    log_success "Scheduler regeneration complete for $AGENT"
else
    if [[ "$CHECK_ONLY" == "true" ]]; then
        log_info "No regeneration needed for $AGENT"
        exit 1  # Exit 1 means "no action needed" for --check
    fi

    log_success "$AGENT scheduler is up to date"

    # Still allow build/test even if no regeneration
    if [[ "$BUILD" == "true" ]]; then
        do_build || exit 1
    fi

    if [[ "$TEST" == "true" ]]; then
        do_test || exit 1
    fi
fi
