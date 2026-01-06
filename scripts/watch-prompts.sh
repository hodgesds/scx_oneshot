#!/bin/bash
# watch-prompts.sh - Watch for prompt changes and auto-regenerate schedulers
#
# Usage: ./scripts/watch-prompts.sh [OPTIONS]
#
# Options:
#   --build       Also build after regeneration
#   --test        Also test after build (implies --build)
#   --debounce N  Wait N seconds after change before regenerating (default: 2)
#   --once        Run once (check and regenerate if needed) then exit
#
# Requirements:
#   - inotifywait (from inotify-tools package)
#
# This script watches bootstrap.lol and prompt_*.md files for changes.
# When a change is detected, it automatically regenerates the affected scheduler.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Options
BUILD=false
TEST=false
DEBOUNCE=2
ONCE=false

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[WATCH]${NC} $*"; }
log_success() { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }
log_event() { echo -e "${CYAN}[EVENT]${NC} $*"; }

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --build) BUILD=true; shift ;;
        --test) TEST=true; BUILD=true; shift ;;
        --debounce)
            DEBOUNCE="$2"
            shift 2
            ;;
        --once) ONCE=true; shift ;;
        -h|--help)
            head -18 "$0" | tail -16
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

cd "$PROJECT_ROOT"

# Check for inotifywait (not needed for --once mode)
if [[ "$ONCE" != "true" ]] && ! command -v inotifywait &> /dev/null; then
    log_error "inotifywait not found. Install inotify-tools:"
    log_error "  Ubuntu/Debian: sudo apt install inotify-tools"
    log_error "  Fedora/RHEL:   sudo dnf install inotify-tools"
    log_error "  Arch:          sudo pacman -S inotify-tools"
    exit 1
fi

# Get list of agents from prompt files
get_agents() {
    for f in prompt_*.md; do
        if [[ -f "$f" ]]; then
            echo "${f#prompt_}" | sed 's/\.md$//'
        fi
    done
}

# Check if agent needs regeneration (by comparing hashes)
agent_needs_regen() {
    local agent="$1"
    "$SCRIPT_DIR/regenerate-scheduler.sh" --check "$agent" > /dev/null 2>&1
}

# Regenerate a single agent
regenerate_agent() {
    local agent="$1"

    log_info "Regenerating $agent scheduler..."

    local args=()
    [[ "$BUILD" == "true" ]] && args+=(--build)
    [[ "$TEST" == "true" ]] && args+=(--test)

    if "$SCRIPT_DIR/regenerate-scheduler.sh" "${args[@]}" "$agent"; then
        log_success "Regeneration complete for $agent"
        return 0
    else
        log_warn "Regeneration had issues for $agent"
        return 1
    fi
}

# Handle a file change event
handle_change() {
    local changed_file="$1"

    log_event "File changed: $changed_file"

    # Debounce - wait for additional changes to settle
    sleep "$DEBOUNCE"

    if [[ "$changed_file" == "bootstrap.lol" ]]; then
        log_info "Bootstrap changed - all schedulers may need regeneration"

        for agent in $(get_agents); do
            if agent_needs_regen "$agent"; then
                regenerate_agent "$agent"
            fi
        done
    elif [[ "$changed_file" =~ ^prompt_(.+)\.md$ ]]; then
        local agent="${BASH_REMATCH[1]}"
        log_info "Prompt changed for agent: $agent"

        if agent_needs_regen "$agent"; then
            regenerate_agent "$agent"
        else
            log_info "$agent scheduler is already up to date"
        fi
    fi
}

# One-shot mode: check and regenerate all outdated schedulers
run_once() {
    log_info "Checking for outdated schedulers..."

    local regenerated=0

    for agent in $(get_agents); do
        if agent_needs_regen "$agent"; then
            regenerate_agent "$agent"
            ((regenerated++))
        else
            log_info "$agent is up to date"
        fi
    done

    if [[ $regenerated -eq 0 ]]; then
        log_success "All schedulers are up to date"
    else
        log_success "Regenerated $regenerated scheduler(s)"
    fi
}

# Watch mode: continuously monitor for changes
run_watch() {
    log_info "Starting file watcher..."
    log_info "Watching: bootstrap.lol, prompt_*.md"
    log_info "Debounce: ${DEBOUNCE}s"
    [[ "$BUILD" == "true" ]] && log_info "Auto-build: enabled"
    [[ "$TEST" == "true" ]] && log_info "Auto-test: enabled"
    log_info "Press Ctrl+C to stop"
    echo ""

    # First, do an initial check
    run_once
    echo ""

    # Build the list of files to watch
    local watch_files=()
    [[ -f "bootstrap.lol" ]] && watch_files+=("bootstrap.lol")
    for f in prompt_*.md; do
        [[ -f "$f" ]] && watch_files+=("$f")
    done

    if [[ ${#watch_files[@]} -eq 0 ]]; then
        log_error "No files to watch"
        exit 1
    fi

    log_info "Watching ${#watch_files[@]} file(s)..."

    # Main watch loop
    while true; do
        # Use inotifywait to block until a file changes
        # Watch for modify, create, and close_write events
        local changed_file
        changed_file=$(inotifywait -q -e modify,close_write --format '%f' \
            "${watch_files[@]}" 2>/dev/null) || continue

        if [[ -n "$changed_file" ]]; then
            handle_change "$changed_file"
            echo ""
        fi
    done
}

# Main
if [[ "$ONCE" == "true" ]]; then
    run_once
else
    run_watch
fi
