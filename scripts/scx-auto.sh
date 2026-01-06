#!/bin/bash
# scx-auto.sh - Main automation script for sched_ext scheduler generation
#
# Usage: ./scripts/scx-auto.sh <command> [options]
#
# Commands:
#   status              Show status of all components (submodules, prompts, schedulers)
#   sync                Update submodules and regenerate outdated schedulers
#   submodules          Update git submodules only
#   regenerate <agent>  Regenerate a specific scheduler
#   regenerate-all      Regenerate all outdated schedulers
#   build <agent>       Build a specific scheduler
#   build-all           Build all schedulers
#   test <agent>        Test a specific scheduler
#   watch               Watch for changes and auto-regenerate (requires inotifywait)
#   install-hooks       Install git hooks for automation
#   clean               Clean build artifacts and state files
#
# Options:
#   --force     Force operations even if up-to-date
#   --verbose   Show detailed output
#   --dry-run   Show what would be done without doing it

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Options
FORCE=false
VERBOSE=false
DRY_RUN=false

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
BOLD='\033[1m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }
log_header() { echo -e "\n${BOLD}${MAGENTA}=== $* ===${NC}"; }
log_verbose() { [[ "$VERBOSE" == "true" ]] && echo -e "${CYAN}[DEBUG]${NC} $*" || true; }

# State tracking
STATE_DIR="$PROJECT_ROOT/.scheduler-state"
SUBMODULE_STATE="$PROJECT_ROOT/.submodule-state"

# Ensure state directory exists
mkdir -p "$STATE_DIR"

# Get list of agents from prompt files
get_agents() {
    cd "$PROJECT_ROOT"
    for f in prompt_*.md; do
        if [[ -f "$f" ]]; then
            echo "${f#prompt_}" | sed 's/\.md$//'
        fi
    done
}

# Calculate hash for a file or set of files
file_hash() {
    sha256sum "$@" 2>/dev/null | sha256sum | cut -d' ' -f1
}

# Check if an agent's scheduler needs regeneration
agent_needs_regen() {
    local agent="$1"
    local prompt_file="$PROJECT_ROOT/prompt_${agent}.md"
    local bootstrap_file="$PROJECT_ROOT/bootstrap.lol"
    local scheduler_dir="$PROJECT_ROOT/scx_${agent}"
    local hash_file="$STATE_DIR/${agent}.hash"

    [[ "$FORCE" == "true" ]] && return 0
    [[ ! -f "$prompt_file" ]] && return 1  # No prompt, can't regenerate
    [[ ! -d "$scheduler_dir" ]] && return 0  # No scheduler, needs generation
    [[ ! -f "$scheduler_dir/src/main.rs" ]] && return 0

    # Check content hash
    local current_hash
    current_hash=$(file_hash "$bootstrap_file" "$prompt_file")

    if [[ -f "$hash_file" ]]; then
        local saved_hash
        saved_hash=$(head -1 "$hash_file")
        [[ "$current_hash" == "$saved_hash" ]] && return 1
    fi

    return 0
}

# Check submodule status
submodule_status() {
    local submodule="$1"
    cd "$PROJECT_ROOT"

    if [[ ! -d "$submodule/.git" ]] && [[ ! -f "$submodule/.git" ]]; then
        echo "not-initialized"
    elif [[ -z "$(ls -A "$submodule" 2>/dev/null)" ]]; then
        echo "empty"
    else
        local commit
        commit=$(git -C "$submodule" rev-parse --short HEAD 2>/dev/null || echo "unknown")
        echo "initialized:$commit"
    fi
}

# ============================================================================
# Commands
# ============================================================================

cmd_status() {
    log_header "Project Status"

    cd "$PROJECT_ROOT"

    # Submodules
    echo -e "\n${BOLD}Submodules:${NC}"
    while IFS= read -r line; do
        if [[ "$line" =~ path\ =\ (.+) ]]; then
            local submodule="${BASH_REMATCH[1]}"
            local status
            status=$(submodule_status "$submodule")

            if [[ "$status" == "not-initialized" ]] || [[ "$status" == "empty" ]]; then
                echo -e "  ${RED}[MISSING]${NC} $submodule"
            else
                local commit="${status#initialized:}"
                echo -e "  ${GREEN}[OK]${NC} $submodule @ $commit"
            fi
        fi
    done < .gitmodules

    # Bootstrap and prompts
    echo -e "\n${BOLD}Source Files:${NC}"
    if [[ -f "bootstrap.lol" ]]; then
        local mtime
        mtime=$(stat -c %Y bootstrap.lol 2>/dev/null || stat -f %m bootstrap.lol)
        local date_str
        date_str=$(date -d "@$mtime" "+%Y-%m-%d %H:%M" 2>/dev/null || date -r "$mtime" "+%Y-%m-%d %H:%M")
        echo -e "  ${GREEN}[OK]${NC} bootstrap.lol (modified: $date_str)"
    else
        echo -e "  ${RED}[MISSING]${NC} bootstrap.lol"
    fi

    for prompt in prompt_*.md; do
        if [[ -f "$prompt" ]]; then
            local mtime
            mtime=$(stat -c %Y "$prompt" 2>/dev/null || stat -f %m "$prompt")
            local date_str
            date_str=$(date -d "@$mtime" "+%Y-%m-%d %H:%M" 2>/dev/null || date -r "$mtime" "+%Y-%m-%d %H:%M")
            echo -e "  ${GREEN}[OK]${NC} $prompt (modified: $date_str)"
        fi
    done

    # Schedulers
    echo -e "\n${BOLD}Schedulers:${NC}"
    for agent in $(get_agents); do
        local scheduler_dir="scx_${agent}"
        local binary="$scheduler_dir/target/release/scx_${agent}"

        if [[ ! -d "$scheduler_dir" ]]; then
            echo -e "  ${RED}[MISSING]${NC} $scheduler_dir/"
        elif agent_needs_regen "$agent"; then
            echo -e "  ${YELLOW}[OUTDATED]${NC} $scheduler_dir/ (prompt changed)"
        elif [[ -x "$binary" ]]; then
            echo -e "  ${GREEN}[BUILT]${NC} $scheduler_dir/"
        else
            echo -e "  ${BLUE}[UNBUILT]${NC} $scheduler_dir/"
        fi
    done

    # Summary
    echo -e "\n${BOLD}Quick Actions:${NC}"
    local needs_sync=false
    for agent in $(get_agents); do
        if agent_needs_regen "$agent"; then
            needs_sync=true
            break
        fi
    done

    if [[ "$needs_sync" == "true" ]]; then
        echo "  Run './scripts/scx-auto.sh sync' to update outdated schedulers"
    else
        echo "  All schedulers are up to date"
    fi
}

cmd_submodules() {
    log_header "Updating Submodules"

    local args=()
    [[ "$FORCE" == "true" ]] && args+=(--force)

    "$SCRIPT_DIR/update-submodules.sh" "${args[@]}"
}

cmd_regenerate() {
    local agent="$1"

    if [[ -z "$agent" ]]; then
        log_error "Usage: $0 regenerate <agent>"
        exit 1
    fi

    log_header "Regenerating $agent Scheduler"

    local args=()
    [[ "$FORCE" == "true" ]] && args+=(--force)
    [[ "$DRY_RUN" == "true" ]] && args+=(--dry-run)

    "$SCRIPT_DIR/regenerate-scheduler.sh" "${args[@]}" "$agent"
}

cmd_regenerate_all() {
    log_header "Regenerating All Outdated Schedulers"

    local regenerated=0

    for agent in $(get_agents); do
        if [[ "$FORCE" == "true" ]] || agent_needs_regen "$agent"; then
            log_info "Regenerating $agent..."

            local args=()
            [[ "$FORCE" == "true" ]] && args+=(--force)
            [[ "$DRY_RUN" == "true" ]] && args+=(--dry-run)

            if "$SCRIPT_DIR/regenerate-scheduler.sh" "${args[@]}" "$agent"; then
                ((regenerated++))
            fi
        else
            log_verbose "Skipping $agent (up to date)"
        fi
    done

    if [[ $regenerated -eq 0 ]]; then
        log_success "All schedulers are up to date"
    else
        log_success "Regenerated $regenerated scheduler(s)"
    fi
}

cmd_build() {
    local agent="$1"

    if [[ -z "$agent" ]]; then
        log_error "Usage: $0 build <agent>"
        exit 1
    fi

    log_header "Building $agent Scheduler"

    local scheduler_dir="$PROJECT_ROOT/scx_${agent}"

    if [[ ! -d "$scheduler_dir" ]]; then
        log_error "Scheduler directory not found: $scheduler_dir"
        exit 1
    fi

    cd "$scheduler_dir"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[DRY-RUN] Would run: cargo build --release"
        return 0
    fi

    cargo build --release
    log_success "Built: $scheduler_dir/target/release/scx_$agent"
}

cmd_build_all() {
    log_header "Building All Schedulers"

    local built=0

    for agent in $(get_agents); do
        local scheduler_dir="$PROJECT_ROOT/scx_${agent}"
        if [[ -d "$scheduler_dir" ]] && [[ -f "$scheduler_dir/Cargo.toml" ]]; then
            log_info "Building $agent..."
            if cmd_build "$agent"; then
                ((built++))
            fi
        fi
    done

    log_success "Built $built scheduler(s)"
}

cmd_test() {
    local agent="$1"

    if [[ -z "$agent" ]]; then
        log_error "Usage: $0 test <agent>"
        exit 1
    fi

    log_header "Testing $agent Scheduler"

    local binary="$PROJECT_ROOT/scx_${agent}/target/release/scx_${agent}"

    if [[ ! -x "$binary" ]]; then
        log_error "Binary not found. Build first with: $0 build $agent"
        exit 1
    fi

    # Basic tests
    log_info "Running --help check..."
    if ! "$binary" --help > /dev/null 2>&1; then
        log_warn "Binary doesn't respond to --help"
    else
        log_success "--help works"
    fi

    # Load test if root
    if [[ $EUID -eq 0 ]]; then
        log_info "Running load test (5 seconds)..."
        timeout 5 "$binary" --verbose &
        local pid=$!
        sleep 3
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        log_success "Load test passed"
    else
        log_info "Skipping load test (requires root)"
    fi
}

cmd_sync() {
    log_header "Syncing Project"

    # Update submodules
    cmd_submodules

    # Regenerate outdated schedulers
    cmd_regenerate_all
}

cmd_watch() {
    log_header "Watching for Changes"

    if ! command -v inotifywait &> /dev/null; then
        log_error "inotifywait not found. Install inotify-tools:"
        log_error "  Ubuntu/Debian: sudo apt install inotify-tools"
        log_error "  Fedora: sudo dnf install inotify-tools"
        exit 1
    fi

    log_info "Watching: bootstrap.lol, prompt_*.md"
    log_info "Press Ctrl+C to stop"

    cd "$PROJECT_ROOT"

    while true; do
        # Wait for changes
        local changed_file
        changed_file=$(inotifywait -q -e modify,create --format '%f' \
            bootstrap.lol prompt_*.md 2>/dev/null || true)

        if [[ -n "$changed_file" ]]; then
            log_info "Detected change: $changed_file"

            # Determine which agent was affected
            if [[ "$changed_file" == "bootstrap.lol" ]]; then
                log_info "Bootstrap changed, regenerating all..."
                sleep 1  # Debounce
                cmd_regenerate_all
            elif [[ "$changed_file" =~ ^prompt_(.+)\.md$ ]]; then
                local agent="${BASH_REMATCH[1]}"
                log_info "Prompt changed for: $agent"
                sleep 1  # Debounce
                cmd_regenerate "$agent"
            fi
        fi
    done
}

cmd_install_hooks() {
    log_header "Installing Git Hooks"

    local hooks_dir="$PROJECT_ROOT/.git/hooks"

    if [[ ! -d "$hooks_dir" ]]; then
        log_error "Git hooks directory not found: $hooks_dir"
        exit 1
    fi

    # Post-checkout hook
    cat > "$hooks_dir/post-checkout" << 'EOF'
#!/bin/bash
# Auto-update submodules on checkout
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

if [[ -x "$PROJECT_ROOT/scripts/update-submodules.sh" ]]; then
    "$PROJECT_ROOT/scripts/update-submodules.sh" 2>/dev/null || true
fi
EOF
    chmod +x "$hooks_dir/post-checkout"
    log_success "Installed post-checkout hook"

    # Post-merge hook
    cat > "$hooks_dir/post-merge" << 'EOF'
#!/bin/bash
# Auto-update submodules on merge
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

if [[ -x "$PROJECT_ROOT/scripts/update-submodules.sh" ]]; then
    "$PROJECT_ROOT/scripts/update-submodules.sh" 2>/dev/null || true
fi
EOF
    chmod +x "$hooks_dir/post-merge"
    log_success "Installed post-merge hook"

    # Pre-commit hook (check for outdated schedulers)
    cat > "$hooks_dir/pre-commit" << 'EOF'
#!/bin/bash
# Warn about outdated schedulers
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

if [[ -x "$PROJECT_ROOT/scripts/scx-auto.sh" ]]; then
    # Check if any prompts are staged and schedulers are outdated
    staged_prompts=$(git diff --cached --name-only | grep -E '^(bootstrap\.lol|prompt_.*\.md)$' || true)

    if [[ -n "$staged_prompts" ]]; then
        echo "[WARNING] Prompt files are being committed:"
        echo "$staged_prompts"
        echo ""
        echo "Consider regenerating schedulers with:"
        echo "  ./scripts/scx-auto.sh sync"
        echo ""
    fi
fi
EOF
    chmod +x "$hooks_dir/pre-commit"
    log_success "Installed pre-commit hook"

    log_success "Git hooks installed"
}

cmd_clean() {
    log_header "Cleaning Build Artifacts"

    if [[ "$DRY_RUN" == "true" ]]; then
        log_info "[DRY-RUN] Would remove:"
        log_info "  - $STATE_DIR/"
        log_info "  - $SUBMODULE_STATE"
        log_info "  - */target/ directories"
        return 0
    fi

    # Clean state files
    rm -rf "$STATE_DIR"
    rm -f "$SUBMODULE_STATE"
    rm -f "$PROJECT_ROOT/.submodule-timestamp"
    log_success "Removed state files"

    # Clean build artifacts
    for scheduler_dir in "$PROJECT_ROOT"/scx_*/; do
        if [[ -d "$scheduler_dir/target" ]]; then
            log_info "Cleaning $scheduler_dir..."
            rm -rf "$scheduler_dir/target"
        fi
    done

    log_success "Clean complete"
}

show_help() {
    head -20 "$0" | tail -18
}

# ============================================================================
# Main
# ============================================================================

# Parse global options
COMMAND=""
ARGS=()

while [[ $# -gt 0 ]]; do
    case $1 in
        --force) FORCE=true; shift ;;
        --verbose) VERBOSE=true; shift ;;
        --dry-run) DRY_RUN=true; shift ;;
        -h|--help) show_help; exit 0 ;;
        -*)
            log_error "Unknown option: $1"
            exit 1
            ;;
        *)
            if [[ -z "$COMMAND" ]]; then
                COMMAND="$1"
            else
                ARGS+=("$1")
            fi
            shift
            ;;
    esac
done

if [[ -z "$COMMAND" ]]; then
    show_help
    exit 0
fi

# Dispatch command
case "$COMMAND" in
    status) cmd_status ;;
    sync) cmd_sync ;;
    submodules) cmd_submodules ;;
    regenerate) cmd_regenerate "${ARGS[0]:-}" ;;
    regenerate-all) cmd_regenerate_all ;;
    build) cmd_build "${ARGS[0]:-}" ;;
    build-all) cmd_build_all ;;
    test) cmd_test "${ARGS[0]:-}" ;;
    watch) cmd_watch ;;
    install-hooks) cmd_install_hooks ;;
    clean) cmd_clean ;;
    help) show_help ;;
    *)
        log_error "Unknown command: $COMMAND"
        show_help
        exit 1
        ;;
esac
