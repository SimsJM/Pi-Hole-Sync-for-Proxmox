#!/bin/bash

#############################################################################
# Pi-hole Sync Script (Proxmox Host Version)
# Synchronizes Pi-hole configuration from primary to backup instance
#
# Configuration: /etc/pihole-sync.conf (copy from .example file)
# Usage: See --help for options
#############################################################################

set -euo pipefail

# Default configuration
CONFIG_FILE="${CONFIG_FILE:-/etc/pihole-sync.conf}"
PRIMARY_CONTAINER="${PRIMARY_CONTAINER:-}"
BACKUP_HOST="${BACKUP_HOST:-}"
BACKUP_CONTAINER="${BACKUP_CONTAINER:-}"
BACKUP_SSH_USER="${BACKUP_SSH_USER:-root}"
TEMP_DIR="${TEMP_DIR:-/tmp/pihole-sync-$$}"
LOG_FILE="${LOG_FILE:-/var/log/pihole-sync.log}"

# Load config file if it exists
if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Options
DRY_RUN=false
VERBOSE=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --primary-container=*)
            PRIMARY_CONTAINER="${1#*=}"
            shift
            ;;
        --backup-host=*)
            BACKUP_HOST="${1#*=}"
            shift
            ;;
        --backup-container=*)
            BACKUP_CONTAINER="${1#*=}"
            shift
            ;;
        --config=*)
            CONFIG_FILE="${1#*=}"
            if [ -f "$CONFIG_FILE" ]; then
                source "$CONFIG_FILE"
            fi
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --verbose)
            VERBOSE=true
            shift
            ;;
        --help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --primary-container=ID    Primary Pi-hole container ID (required)"
            echo "  --backup-host=HOST        Backup Proxmox host IP/hostname (required)"
            echo "  --backup-container=ID     Backup Pi-hole container ID (required)"
            echo "  --config=FILE             Config file path (default: /etc/pihole-sync.conf)"
            echo "  --dry-run                 Show what would be synced without making changes"
            echo "  --verbose                 Show detailed output"
            echo "  --help                    Show this help message"
            echo ""
            echo "Configuration:"
            echo "  Settings can be provided via config file, environment variables, or arguments."
            echo "  See /etc/pihole-sync.conf.example for configuration template."
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Validate required configuration
if [ -z "$PRIMARY_CONTAINER" ] || [ -z "$BACKUP_HOST" ] || [ -z "$BACKUP_CONTAINER" ]; then
    echo "ERROR: Missing required configuration!"
    echo ""
    echo "Required settings:"
    echo "  PRIMARY_CONTAINER  - Primary Pi-hole container ID"
    echo "  BACKUP_HOST        - Backup Proxmox host IP/hostname"
    echo "  BACKUP_CONTAINER   - Backup Pi-hole container ID"
    echo ""
    echo "Configuration methods (in order of precedence):"
    echo "  1. Command-line arguments:"
    echo "     $0 --primary-container=100 --backup-host=192.168.1.100 --backup-container=101"
    echo "  2. Environment variables:"
    echo "     PRIMARY_CONTAINER=100 BACKUP_HOST=192.168.1.100 BACKUP_CONTAINER=101 $0"
    echo "  3. Config file (default: /etc/pihole-sync.conf):"
    echo "     See /etc/pihole-sync.conf.example for template"
    echo ""
    echo "Quick setup:"
    echo "  sudo cp /etc/pihole-sync.conf.example /etc/pihole-sync.conf"
    echo "  sudo nano /etc/pihole-sync.conf"
    exit 1
fi

# Logging function
log() {
    local level=$1
    shift
    local message="$@"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')

    echo "[$timestamp] [$level] $message" | tee -a "$LOG_FILE"

    case $level in
        ERROR)
            echo -e "${RED}✗ $message${NC}" >&2
            ;;
        SUCCESS)
            echo -e "${GREEN}✓ $message${NC}"
            ;;
        WARNING)
            echo -e "${YELLOW}⚠ $message${NC}"
            ;;
        INFO)
            echo -e "${BLUE}ℹ $message${NC}"
            ;;
    esac
}

# Verbose logging
vlog() {
    if [ "$VERBOSE" = true ]; then
        log "DEBUG" "$@"
    fi
}

# Error handler
error_exit() {
    log "ERROR" "$1"
    cleanup
    exit 1
}

# Cleanup function
cleanup() {
    vlog "Cleaning up temporary files..."
    rm -rf "$TEMP_DIR"

    # Unmount containers if they're mounted
    pct unmount $PRIMARY_CONTAINER 2>/dev/null || true
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct unmount $BACKUP_CONTAINER 2>/dev/null" || true
}

# Trap errors and interrupts
trap cleanup EXIT INT TERM

# Create temp directory
mkdir -p "$TEMP_DIR"

log "INFO" "========================================="
log "INFO" "Pi-hole Sync Started"
log "INFO" "========================================="
log "INFO" "Primary:  Container $PRIMARY_CONTAINER on local host"
log "INFO" "Backup:   Container $BACKUP_CONTAINER on $BACKUP_HOST"
if [ "$DRY_RUN" = true ]; then
    log "WARNING" "DRY RUN MODE - No changes will be made"
fi
log "INFO" "========================================="

# Step 1: Verify containers are running
log "INFO" "Verifying containers are running..."

PRIMARY_STATUS=$(pct status $PRIMARY_CONTAINER | awk '{print $2}')
BACKUP_STATUS=$(ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct status $BACKUP_CONTAINER" | awk '{print $2}')

if [ "$PRIMARY_STATUS" != "running" ]; then
    error_exit "Primary container $PRIMARY_CONTAINER is not running (status: $PRIMARY_STATUS)"
fi

if [ "$BACKUP_STATUS" != "running" ]; then
    error_exit "Backup container $BACKUP_CONTAINER is not running (status: $BACKUP_STATUS)"
fi

log "SUCCESS" "Both containers are running"

# Step 2: Mount containers
log "INFO" "Mounting containers..."

pct mount $PRIMARY_CONTAINER >/dev/null || log "WARNING" "Primary container already mounted"
ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct mount $BACKUP_CONTAINER" >/dev/null || log "WARNING" "Backup container already mounted"

log "SUCCESS" "Containers mounted"

# Step 3: Create backup of primary gravity.db
log "INFO" "Creating backup of primary Pi-hole database..."

PRIMARY_DB_SIZE=$(stat -c%s /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db 2>/dev/null || echo 0)
vlog "Primary database size: $(numfmt --to=iec $PRIMARY_DB_SIZE 2>/dev/null || echo $PRIMARY_DB_SIZE bytes)"

if [ "$DRY_RUN" = false ]; then
    cp /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db.backup-$(date +%Y%m%d-%H%M%S)
fi

log "SUCCESS" "Backup created"

# Step 4: Export configurations from primary
log "INFO" "Exporting configurations from primary..."

# Export adlist
vlog "Exporting adlist table..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert adlist' 'SELECT * FROM adlist' > "$TEMP_DIR/adlist.sql"

# Export domainlist (whitelist/blacklist)
vlog "Exporting domainlist (whitelist/blacklist)..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert domainlist' 'SELECT * FROM domainlist' > "$TEMP_DIR/domainlist.sql"

# Export adlist_by_group
vlog "Exporting adlist groups..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert adlist_by_group' 'SELECT * FROM adlist_by_group' > "$TEMP_DIR/adlist_by_group.sql"

# Export domainlist_by_group
vlog "Exporting domainlist groups..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert domainlist_by_group' 'SELECT * FROM domainlist_by_group' > "$TEMP_DIR/domainlist_by_group.sql"

# Export groups
vlog "Exporting groups..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert "group"' 'SELECT * FROM "group"' > "$TEMP_DIR/group.sql"

# Export client
vlog "Exporting client configurations..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert client' 'SELECT * FROM client' > "$TEMP_DIR/client.sql"

# Export client_by_group
vlog "Exporting client groups..."
sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db '.mode insert client_by_group' 'SELECT * FROM client_by_group' > "$TEMP_DIR/client_by_group.sql"

# Count entries
ADLIST_COUNT=$(grep -c "INSERT" "$TEMP_DIR/adlist.sql" || echo 0)
DOMAINLIST_COUNT=$(grep -c "INSERT" "$TEMP_DIR/domainlist.sql" || echo 0)
CLIENT_COUNT=$(grep -c "INSERT" "$TEMP_DIR/client.sql" || echo 0)
GROUP_COUNT=$(grep -c "INSERT" "$TEMP_DIR/group.sql" || echo 0)

log "SUCCESS" "Exported configurations:"
log "INFO" "  - Adlists: $ADLIST_COUNT"
log "INFO" "  - Domain filters: $DOMAINLIST_COUNT"
log "INFO" "  - Clients: $CLIENT_COUNT"
log "INFO" "  - Groups: $GROUP_COUNT"

# Step 5: Copy custom DNS records (if they exist)
log "INFO" "Checking for custom DNS records..."

if [ -f /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/custom.list ]; then
    vlog "Copying custom DNS records..."
    cat /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/custom.list > "$TEMP_DIR/custom.list"
    CUSTOM_DNS_COUNT=$(wc -l < "$TEMP_DIR/custom.list")
    log "SUCCESS" "Found $CUSTOM_DNS_COUNT custom DNS entries"
else
    vlog "No custom DNS records found"
    touch "$TEMP_DIR/custom.list"
fi

# Step 6: Copy Pi-hole configuration (setupVars.conf) - optional
log "INFO" "Checking for Pi-hole configuration file..."

if [ -f /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/setupVars.conf ]; then
    cat /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/setupVars.conf > "$TEMP_DIR/setupVars.conf"
    log "SUCCESS" "Configuration file copied"
else
    vlog "setupVars.conf not found (container may not be mounted or file doesn't exist)"
    touch "$TEMP_DIR/setupVars.conf"
fi

# Step 7: Apply configurations to backup (if not dry-run)
if [ "$DRY_RUN" = false ]; then
    log "INFO" "Applying configurations to backup..."

    # Backup the backup's database first
    vlog "Creating safety backup of backup container's database..."
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "cp /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db.pre-sync-\$(date +%Y%m%d-%H%M%S)"

    # Clear existing tables
    vlog "Clearing existing tables in backup..."
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM adlist'"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM domainlist'"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM adlist_by_group'"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM domainlist_by_group'"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM \"group\"'"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM client'"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'DELETE FROM client_by_group'"

    # Import new data (using INSERT OR REPLACE to handle conflicts)
    vlog "Importing adlist..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/adlist.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    vlog "Importing domainlist..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/domainlist.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    vlog "Importing groups..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/group.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    vlog "Importing adlist groups..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/adlist_by_group.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    vlog "Importing domainlist groups..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/domainlist_by_group.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    vlog "Importing clients..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/client.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    vlog "Importing client groups..."
    sed 's/INSERT INTO/INSERT OR REPLACE INTO/g' "$TEMP_DIR/client_by_group.sql" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat | sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db"

    # Copy custom DNS records
    if [ -s "$TEMP_DIR/custom.list" ]; then
        vlog "Copying custom DNS records..."
        cat "$TEMP_DIR/custom.list" | ssh $BACKUP_SSH_USER@$BACKUP_HOST "cat > /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/custom.list"
    fi

    log "SUCCESS" "Configurations applied to backup"

    # Step 8: Unmount containers
    log "INFO" "Unmounting containers..."
    pct unmount $PRIMARY_CONTAINER || log "WARNING" "Failed to unmount primary"
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct unmount $BACKUP_CONTAINER" || log "WARNING" "Failed to unmount backup"

    # Step 9: Run gravity update on backup
    log "INFO" "Running gravity update on backup (this may take a few minutes)..."

    GRAVITY_OUTPUT=$(ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct exec $BACKUP_CONTAINER -- bash -c '/usr/local/bin/pihole -g 2>&1'")

    # Extract domain count from output
    UNIQUE_DOMAINS=$(echo "$GRAVITY_OUTPUT" | grep "Number of gravity domains:" | sed -n 's/.*(\([0-9]*\) unique domains).*/\1/p')

    if [ -n "$UNIQUE_DOMAINS" ]; then
        log "SUCCESS" "Gravity update completed: $UNIQUE_DOMAINS unique domains"
    else
        log "WARNING" "Gravity update completed but couldn't extract domain count"
        if [ "$VERBOSE" = true ]; then
            echo "$GRAVITY_OUTPUT"
        fi
    fi

    # Step 10: Verify sync
    log "INFO" "Verifying synchronization..."

    # Mount containers for verification
    pct mount $PRIMARY_CONTAINER 2>/dev/null || true
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct mount $BACKUP_CONTAINER 2>/dev/null" || true

    PRIMARY_ADLIST_COUNT=$(sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db 'SELECT COUNT(*) FROM adlist')
    BACKUP_ADLIST_COUNT=$(ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'SELECT COUNT(*) FROM adlist'")

    if [ "$PRIMARY_ADLIST_COUNT" -eq "$BACKUP_ADLIST_COUNT" ]; then
        log "SUCCESS" "Adlist counts match: $PRIMARY_ADLIST_COUNT"
    else
        log "WARNING" "Adlist counts differ: Primary=$PRIMARY_ADLIST_COUNT, Backup=$BACKUP_ADLIST_COUNT"
    fi

    PRIMARY_DOMAINLIST_COUNT=$(sqlite3 /var/lib/lxc/$PRIMARY_CONTAINER/rootfs/etc/pihole/gravity.db 'SELECT COUNT(*) FROM domainlist')
    BACKUP_DOMAINLIST_COUNT=$(ssh $BACKUP_SSH_USER@$BACKUP_HOST "sqlite3 /var/lib/lxc/$BACKUP_CONTAINER/rootfs/etc/pihole/gravity.db 'SELECT COUNT(*) FROM domainlist'")

    if [ "$PRIMARY_DOMAINLIST_COUNT" -eq "$BACKUP_DOMAINLIST_COUNT" ]; then
        log "SUCCESS" "Domainlist counts match: $PRIMARY_DOMAINLIST_COUNT"
    else
        log "WARNING" "Domainlist counts differ: Primary=$PRIMARY_DOMAINLIST_COUNT, Backup=$BACKUP_DOMAINLIST_COUNT"
    fi

    # Unmount after verification
    pct unmount $PRIMARY_CONTAINER 2>/dev/null || true
    ssh $BACKUP_SSH_USER@$BACKUP_HOST "pct unmount $BACKUP_CONTAINER 2>/dev/null" || true

    log "INFO" "========================================="
    log "SUCCESS" "Sync completed successfully!"
    log "INFO" "========================================="
    log "INFO" "Summary:"
    log "INFO" "  - Adlists: $ADLIST_COUNT"
    log "INFO" "  - Domain filters: $DOMAINLIST_COUNT"
    log "INFO" "  - Clients: $CLIENT_COUNT"
    log "INFO" "  - Groups: $GROUP_COUNT"
    log "INFO" "  - Blocked domains: $UNIQUE_DOMAINS"
    log "INFO" "========================================="

else
    log "INFO" "DRY RUN - Would have synced:"
    log "INFO" "  - Adlists: $ADLIST_COUNT"
    log "INFO" "  - Domain filters: $DOMAINLIST_COUNT"
    log "INFO" "  - Clients: $CLIENT_COUNT"
    log "INFO" "  - Groups: $GROUP_COUNT"
    log "INFO" "  - Custom DNS entries: $(wc -l < "$TEMP_DIR/custom.list")"
fi

exit 0
