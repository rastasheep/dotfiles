#!/usr/bin/env bash
#
# macOS Defaults Apply Script
# Applies system defaults configuration with proper error handling
#
# Environment variables:
#   DRY_RUN=1     - Show what would be done without making changes
#   VERBOSE=1     - Show detailed output for each setting

set -euo pipefail

readonly SCRIPT_NAME=$(basename "$0")
readonly DRY_RUN=${DRY_RUN:-0}
readonly VERBOSE=${VERBOSE:-0}

if [[ -t 1 ]]; then
    readonly RED='\033[0;31m'
    readonly GREEN='\033[0;32m'
    readonly YELLOW='\033[1;33m'
    readonly BLUE='\033[0;34m'
    readonly NC='\033[0m'  # No Color
else
    readonly RED=''
    readonly GREEN=''
    readonly YELLOW=''
    readonly BLUE=''
    readonly NC=''
fi

declare -i SUCCESS_COUNT=0
declare -i FAIL_COUNT=0
declare -i TOTAL_COUNT=0
declare -i CHANGED_COUNT=0
# Space-separated domains whose values actually changed (macOS ships bash
# 3.2, which has no associative arrays).
CHANGED_DOMAINS=" "

log_info() {
    echo -e "${GREEN}[INFO]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" >&2
}

log_verbose() {
    if [[ $VERBOSE -eq 1 ]]; then
        echo -e "${BLUE}[DEBUG]${NC} $*"
    fi
}

validate_platform() {
    if [[ "$(uname)" != "Darwin" ]]; then
        log_error "This script only runs on macOS"
        exit 1
    fi
    log_verbose "Platform check: macOS ✓"
}

check_dependencies() {
    if ! command -v defaults &> /dev/null; then
        log_error "defaults command not found"
        exit 1
    fi
    log_verbose "Dependencies check: defaults command ✓"
}

# Apply a single setting with error handling
# Args: $1=domain $2=key $3=type_flag $4=value
apply_setting() {
    local domain=$1
    local key=$2
    local type_flag=$3
    shift 3
    # Remaining args ($@) are passed through as-is (not rejoined into one
    # string) so multi-value types (e.g. -array with one argument per
    # element, or zero arguments for an empty array) stay correctly split.

    TOTAL_COUNT=$((TOTAL_COUNT + 1))

    log_verbose "Setting ${domain} ${key} ${type_flag} $*"

    if [[ $DRY_RUN -eq 1 ]]; then
        echo "  Would run: defaults write ${domain} ${key} ${type_flag} $*"
        SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
        return 0
    fi

    # Compare `defaults read` before and after the write (same formatting on
    # both sides) so services are only restarted when something changed.
    local before after write_error
    before=$(defaults read "${domain}" "${key}" 2>/dev/null) || before="<unset>"

    if write_error=$(defaults write "${domain}" "${key}" "${type_flag}" "$@" 2>&1); then
        SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
        after=$(defaults read "${domain}" "${key}" 2>/dev/null) || after="<unset>"
        if [[ "$before" != "$after" ]]; then
            log_verbose "Changed ${domain}.${key}"
            CHANGED_COUNT=$((CHANGED_COUNT + 1))
            [[ "$CHANGED_DOMAINS" == *" ${domain} "* ]] || CHANGED_DOMAINS+="${domain} "
        fi
        return 0
    else
        log_warn "Failed to set ${domain}.${key}: ${write_error}"
        FAIL_COUNT=$((FAIL_COUNT + 1))
        return 1
    fi
}

restart_services() {
    if [[ $DRY_RUN -eq 1 ]]; then
        log_info "Would restart system services (Dock, Finder, SystemUIServer)"
        return 0
    fi

    if [[ $CHANGED_COUNT -eq 0 ]]; then
        log_info "No settings changed; not restarting any services"
        return 0
    fi

    # Map changed domains to the processes that cache them. Mouse, trackpad
    # and Time Machine settings are read live and need no restart.
    local services=() domain
    for domain in $CHANGED_DOMAINS; do
        case "$domain" in
            com.apple.dock) services+=("Dock") ;;
            com.apple.finder|com.apple.desktopservices) services+=("Finder") ;;
            com.apple.menuextra.*) services+=("SystemUIServer") ;;
            NSGlobalDomain) services+=("Dock" "Finder" "SystemUIServer") ;;
        esac
    done

    if [[ ${#services[@]} -eq 0 ]]; then
        log_info "${CHANGED_COUNT} setting(s) changed; none need a service restart"
        return 0
    fi

    # De-duplicate (bash 3.2 friendly)
    services=($(printf '%s\n' "${services[@]}" | sort -u))

    log_info "${CHANGED_COUNT} setting(s) changed; restarting ${services[*]}..."

    local restarted=0

    for service in "${services[@]}"; do
        if killall "${service}" 2>/dev/null; then
            log_verbose "Restarted ${service}"
            restarted=$((restarted + 1))
        else
            log_verbose "${service} not running or could not be restarted"
        fi
    done

    if [[ $restarted -eq 0 ]]; then
        log_warn "No services could be restarted"
    else
        log_verbose "Restarted ${restarted}/${#services[@]} services"
    fi
}

print_summary() {
    local failed=$1

    echo ""
    echo "================================================================"
    if [[ $DRY_RUN -eq 1 ]]; then
        log_info "DRY RUN: Would apply ${TOTAL_COUNT} settings"
    else
        log_info "Applied ${SUCCESS_COUNT}/${TOTAL_COUNT} settings successfully"

        if [[ $failed -gt 0 ]]; then
            log_warn "${failed} setting(s) failed to apply"
        fi
    fi
    echo "================================================================"
}

main() {
    if [[ $DRY_RUN -eq 1 ]]; then
        log_info "Running in DRY RUN mode (no changes will be made)"
    fi

    if [[ $VERBOSE -eq 1 ]]; then
        log_info "Verbose mode enabled"
    fi

    log_verbose "Running pre-flight checks..."
    validate_platform
    check_dependencies

    log_info "Applying macOS defaults..."
    echo ""

    # === Commands will be injected here by Nix ===
    @COMMANDS@
    # === End of injected commands ===

    echo ""

    restart_services

    print_summary $FAIL_COUNT

    if [[ $DRY_RUN -eq 0 ]]; then
        log_info "Done! Some changes may require logout/login to take full effect."
    fi

    if [[ $FAIL_COUNT -gt 0 ]]; then
        exit 1
    fi
}

main "$@"
