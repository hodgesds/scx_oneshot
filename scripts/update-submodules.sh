#!/bin/bash
# update-submodules.sh - Update git submodules with optional shallow clone for linux kernel
#
# Usage: ./scripts/update-submodules.sh [--force] [--shallow] [--depth N]
#
# Options:
#   --force     Force update even if submodules appear up-to-date
#   --shallow   Use shallow clone for deps/linux (saves ~3GB)
#   --depth N   Shallow clone depth (default: 1)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default options
FORCE=false
SHALLOW=true
DEPTH=1

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --force) FORCE=true; shift ;;
        --shallow) SHALLOW=true; shift ;;
        --no-shallow) SHALLOW=false; shift ;;
        --depth)
            DEPTH="$2"
            shift 2
            ;;
        -h|--help)
            head -15 "$0" | tail -13
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

cd "$PROJECT_ROOT"

# State file for tracking submodule versions
STATE_FILE="$PROJECT_ROOT/.submodule-state"

# Get current commit hash for a submodule
get_submodule_commit() {
    local submodule="$1"
    if [[ -d "$submodule/.git" ]] || [[ -f "$submodule/.git" ]]; then
        git -C "$submodule" rev-parse HEAD 2>/dev/null || echo "not-initialized"
    else
        echo "not-initialized"
    fi
}

# Get remote HEAD for a submodule
get_remote_head() {
    local submodule="$1"
    if [[ -d "$submodule/.git" ]] || [[ -f "$submodule/.git" ]]; then
        git -C "$submodule" ls-remote origin HEAD 2>/dev/null | cut -f1 || echo "unknown"
    else
        echo "unknown"
    fi
}

# Check if submodule needs update
needs_update() {
    local submodule="$1"
    local current_commit
    current_commit=$(get_submodule_commit "$submodule")

    if [[ "$current_commit" == "not-initialized" ]]; then
        return 0  # Needs initialization
    fi

    if [[ "$FORCE" == "true" ]]; then
        return 0  # Force update requested
    fi

    # Check state file for last known good state
    if [[ -f "$STATE_FILE" ]]; then
        local saved_commit
        saved_commit=$(grep "^$submodule=" "$STATE_FILE" 2>/dev/null | cut -d= -f2 || echo "")
        if [[ "$saved_commit" != "$current_commit" ]]; then
            return 0  # State mismatch
        fi
    else
        return 0  # No state file, need to initialize
    fi

    return 1  # Up to date
}

# Update a single submodule
update_submodule() {
    local submodule="$1"
    local is_linux="${2:-false}"

    log_info "Updating $submodule..."

    if [[ ! -d "$submodule" ]]; then
        mkdir -p "$(dirname "$submodule")"
    fi

    # Check if submodule is initialized
    if [[ ! -d "$submodule/.git" ]] && [[ ! -f "$submodule/.git" ]]; then
        log_info "Initializing $submodule..."

        if [[ "$is_linux" == "true" ]] && [[ "$SHALLOW" == "true" ]]; then
            # Special handling for linux kernel (shallow clone)
            log_info "Using shallow clone for linux kernel (depth=$DEPTH)..."
            git submodule update --init --depth "$DEPTH" "$submodule"
        else
            git submodule update --init "$submodule"
        fi
    else
        # Update existing submodule
        if [[ "$is_linux" == "true" ]] && [[ "$SHALLOW" == "true" ]]; then
            # Shallow fetch for linux
            git -C "$submodule" fetch --depth "$DEPTH" origin
            git -C "$submodule" checkout FETCH_HEAD 2>/dev/null || true
        else
            git submodule update --remote "$submodule"
        fi
    fi

    # Save state
    local commit
    commit=$(get_submodule_commit "$submodule")

    # Update state file
    if [[ -f "$STATE_FILE" ]]; then
        # Remove old entry and add new one
        grep -v "^$submodule=" "$STATE_FILE" > "$STATE_FILE.tmp" 2>/dev/null || true
        mv "$STATE_FILE.tmp" "$STATE_FILE"
    fi
    echo "$submodule=$commit" >> "$STATE_FILE"

    log_success "$submodule updated to $commit"
}

# Main logic
log_info "Checking git submodules in $PROJECT_ROOT..."

# Ensure .gitmodules exists
if [[ ! -f ".gitmodules" ]]; then
    log_error "No .gitmodules file found. Is this the correct directory?"
    exit 1
fi

# Parse submodules from .gitmodules
SUBMODULES=()
while IFS= read -r line; do
    if [[ "$line" =~ path\ =\ (.+) ]]; then
        SUBMODULES+=("${BASH_REMATCH[1]}")
    fi
done < .gitmodules

if [[ ${#SUBMODULES[@]} -eq 0 ]]; then
    log_warn "No submodules found in .gitmodules"
    exit 0
fi

log_info "Found ${#SUBMODULES[@]} submodules: ${SUBMODULES[*]}"

UPDATED=0
for submodule in "${SUBMODULES[@]}"; do
    if needs_update "$submodule"; then
        is_linux="false"
        if [[ "$submodule" == *"linux"* ]]; then
            is_linux="true"
        fi
        update_submodule "$submodule" "$is_linux"
        ((UPDATED++))
    else
        log_success "$submodule is up to date"
    fi
done

if [[ $UPDATED -gt 0 ]]; then
    log_success "Updated $UPDATED submodule(s)"
else
    log_success "All submodules are up to date"
fi

# Output timestamp for Make dependency tracking
date +%s > "$PROJECT_ROOT/.submodule-timestamp"
