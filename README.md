# Pi-hole Sync for Proxmox

Automatically synchronize Pi-hole configurations between primary and backup instances running in Proxmox LXC containers.

## Features

- ✅ Syncs blocklists (adlists)
- ✅ Syncs whitelist/blacklist domains
- ✅ Syncs regex filters
- ✅ Syncs groups and group assignments
- ✅ Syncs client configurations
- ✅ Syncs custom DNS records
- ✅ Automatic gravity update on backup
- ✅ Dry-run mode for testing
- ✅ Comprehensive logging
- ✅ Automatic backup before sync
- ✅ Verification after sync

## Requirements

- **Proxmox VE** with LXC containers
- **Two Pi-hole instances** in LXC containers (primary and backup)
- **SSH access** between Proxmox hosts (if on different nodes)
- **SQLite3** installed on Proxmox host(s)
- **SSH key authentication** configured between hosts

## Architecture

The script runs on the Proxmox host containing the primary Pi-hole:

```
┌─────────────────────────────────┐       ┌─────────────────────────────────┐
│   Proxmox Host (Primary)        │       │   Proxmox Host (Backup)         │
│                                 │       │                                 │
│  ┌──────────────────────────┐   │       │  ┌──────────────────────────┐   │
│  │  LXC Container 100       │   │       │  │  LXC Container 101       │   │
│  │  ┌──────────────────┐    │   │       │  │  ┌──────────────────┐    │   │
│  │  │  Pi-hole         │    │   │  SSH  │  │  │  Pi-hole         │    │   │
│  │  │  (Primary)       │◄───┼───┼───────┼──┼──│  (Backup)        │    │   │
│  │  │                  │    │   │       │  │  │                  │    │   │
│  │  └──────────────────┘    │   │       │  │  └──────────────────┘    │   │
│  └──────────────────────────┘   │       │  └──────────────────────────┘   │
│          ▲                       │       │                                 │
│          │                       │       │                                 │
│  ┌───────┴──────────────────┐   │       │                                 │
│  │  pihole-sync.sh          │   │       │                                 │
│  │  (runs on host)          │   │       │                                 │
│  └──────────────────────────┘   │       │                                 │
└─────────────────────────────────┘       └─────────────────────────────────┘
```

This design ensures:
- **Self-contained operation**: Script runs on primary host only
- **Direct access**: Uses `pct` commands for local container access
- **Remote access**: Uses SSH + `pct` for backup container access
- **No container dependencies**: Containers don't need to communicate with each other

## Installation

### 1. Download the Script

```bash
# Clone the repository
git clone https://github.com/SimsJM/Pi-Hole-Sync-for-Proxmox.git
cd Pi-Hole-Sync-for-Proxmox

# Or download directly
wget https://raw.githubusercontent.com/SimsJM/Pi-Hole-Sync-for-Proxmox/main/pihole-sync.sh
wget https://raw.githubusercontent.com/SimsJM/Pi-Hole-Sync-for-Proxmox/main/pihole-sync.conf.example
```

### 2. Install the Script

```bash
# Copy script to system location
sudo cp pihole-sync.sh /usr/local/bin/pihole-sync.sh
sudo chmod +x /usr/local/bin/pihole-sync.sh

# Copy example config to /etc
sudo cp pihole-sync.conf.example /etc/pihole-sync.conf.example
```

### 3. Configure SSH Key Authentication

If your primary and backup Pi-holes are on different Proxmox hosts, configure SSH key authentication:

```bash
# Generate SSH key (if you don't have one)
ssh-keygen -t ed25519 -C "pihole-sync"

# Copy key to backup host
ssh-copy-id root@192.168.1.100  # Replace with your backup host IP

# Test connection
ssh root@192.168.1.100 "pct list"
```

### 4. Create Configuration File

```bash
# Copy example config
sudo cp /etc/pihole-sync.conf.example /etc/pihole-sync.conf

# Edit with your settings
sudo nano /etc/pihole-sync.conf
```

**Required settings:**
- `PRIMARY_CONTAINER`: Your primary Pi-hole container ID (find with `pct list`)
- `BACKUP_HOST`: IP address or hostname of backup Proxmox host
- `BACKUP_CONTAINER`: Your backup Pi-hole container ID

### 5. Test the Script

```bash
# Run in dry-run mode first
sudo pihole-sync.sh --dry-run --verbose

# If dry-run looks good, run actual sync
sudo pihole-sync.sh --verbose
```

## Configuration

### Configuration File (`/etc/pihole-sync.conf`)

The script uses a configuration file for persistent settings:

```bash
# Required settings
PRIMARY_CONTAINER="100"
BACKUP_HOST="192.168.1.100"
BACKUP_CONTAINER="101"

# Optional settings
BACKUP_SSH_USER="root"
LOG_FILE="/var/log/pihole-sync.log"
```

See `/etc/pihole-sync.conf.example` for a complete template with all options explained.

### Configuration Methods

The script supports three configuration methods (in order of precedence):

1. **Command-line arguments** (highest priority):
   ```bash
   pihole-sync.sh --primary-container=100 --backup-host=192.168.1.100 --backup-container=101
   ```

2. **Environment variables**:
   ```bash
   PRIMARY_CONTAINER=100 BACKUP_HOST=192.168.1.100 BACKUP_CONTAINER=101 pihole-sync.sh
   ```

3. **Config file** (default location: `/etc/pihole-sync.conf`):
   ```bash
   pihole-sync.sh  # Reads from /etc/pihole-sync.conf
   ```

### All Configuration Options

| Option | Environment Variable | Description | Default |
|--------|---------------------|-------------|---------|
| `--primary-container` | `PRIMARY_CONTAINER` | Primary Pi-hole container ID | (required) |
| `--backup-host` | `BACKUP_HOST` | Backup Proxmox host IP/hostname | (required) |
| `--backup-container` | `BACKUP_CONTAINER` | Backup Pi-hole container ID | (required) |
| `--config` | `CONFIG_FILE` | Config file path | `/etc/pihole-sync.conf` |
| N/A | `BACKUP_SSH_USER` | SSH user for remote host | `root` |
| N/A | `LOG_FILE` | Log file location | `/var/log/pihole-sync.log` |
| N/A | `TEMP_DIR` | Temporary directory | `/tmp/pihole-sync-$$` |

## Usage

### Basic Usage

```bash
# Run sync with config file
pihole-sync.sh

# Run sync with verbose output
pihole-sync.sh --verbose

# Test sync without making changes
pihole-sync.sh --dry-run --verbose

# Use custom config file
pihole-sync.sh --config=/path/to/custom.conf

# Override config with command-line arguments
pihole-sync.sh --primary-container=200 --backup-host=192.168.30.200 --backup-container=233
```

### Automated Syncing with Cron

For automatic daily syncing, add to crontab:

```bash
# Edit root's crontab
sudo crontab -e

# Add this line to sync at 2 AM daily
0 2 * * * /usr/local/bin/pihole-sync.sh >> /var/log/pihole-sync.log 2>&1

# Or sync every 6 hours
0 */6 * * * /usr/local/bin/pihole-sync.sh >> /var/log/pihole-sync.log 2>&1

# Or sync every hour (aggressive)
0 * * * * /usr/local/bin/pihole-sync.sh >> /var/log/pihole-sync.log 2>&1
```

### Command-Line Options

```
Usage: pihole-sync.sh [OPTIONS]

Options:
  --primary-container=ID    Primary Pi-hole container ID (required)
  --backup-host=HOST        Backup Proxmox host IP/hostname (required)
  --backup-container=ID     Backup Pi-hole container ID (required)
  --config=FILE             Config file path (default: /etc/pihole-sync.conf)
  --dry-run                 Show what would be synced without making changes
  --verbose                 Show detailed output
  --help                    Show this help message
```

## What Gets Synced?

The script synchronizes the following Pi-hole configurations:

### Database Tables (from `gravity.db`)
- **Adlists**: All blocklist URLs
- **Domainlist**: Whitelist and blacklist entries (exact and regex)
- **Groups**: Custom groups for organizing filters
- **Clients**: Client-specific configurations
- **Group Assignments**: Links between adlists/domains/clients and groups

### Files
- **Custom DNS records**: `/etc/pihole/custom.list`
- **Pi-hole settings**: `/etc/pihole/setupVars.conf` (optional)

### What Doesn't Get Synced?
- **Query history**: Statistics and logs are not synced
- **DHCP settings**: Not included (manage separately if needed)
- **Web interface password**: Set independently on each instance

## Logging

Logs are written to `/var/log/pihole-sync.log` by default:

```bash
# View recent logs
tail -f /var/log/pihole-sync.log

# View last sync
tail -n 50 /var/log/pihole-sync.log

# Search for errors
grep ERROR /var/log/pihole-sync.log
```

Log entries include:
- Timestamp
- Log level (INFO, SUCCESS, WARNING, ERROR)
- Detailed sync progress
- Verification results

## Troubleshooting

### Container Not Running

**Error**: `Primary container X is not running`

**Solution**:
```bash
# Check container status
pct status 100

# Start container if needed
pct start 100
```

### SSH Connection Failed

**Error**: `ssh: connect to host X.X.X.X port 22: Connection refused`

**Solutions**:
1. Verify SSH is running on backup host:
   ```bash
   ssh root@192.168.1.100 "systemctl status ssh"
   ```

2. Test SSH connection:
   ```bash
   ssh root@192.168.1.100 "echo 'Connection successful'"
   ```

3. Ensure SSH key authentication is configured:
   ```bash
   ssh-copy-id root@192.168.1.100
   ```

### SQLite3 Not Found

**Error**: `sqlite3: command not found`

**Solution**:
```bash
# Install SQLite3 on Proxmox host
apt update
apt install sqlite3
```

### Container Mount Failed

**Error**: `Failed to mount container`

**Solution**:
```bash
# Manually unmount and remount
pct unmount 100
pct mount 100

# If still failing, check if container is running
pct status 100
```

### Gravity Update Failed

**Error**: Gravity update produces errors or warnings

**Solution**:
- Check backup Pi-hole has internet connectivity
- Verify DNS resolution works inside backup container:
  ```bash
  pct exec 101 -- ping -c 4 8.8.8.8
  ```
- Review gravity output with `--verbose` flag

### Configuration Missing

**Error**: `ERROR: Missing required configuration!`

**Solution**:
1. Create config file:
   ```bash
   sudo cp /etc/pihole-sync.conf.example /etc/pihole-sync.conf
   sudo nano /etc/pihole-sync.conf
   ```

2. Or use command-line arguments:
   ```bash
   pihole-sync.sh --primary-container=100 --backup-host=192.168.1.100 --backup-container=101
   ```

### Sync Verification Failed

**Warning**: `Adlist counts differ: Primary=X, Backup=Y`

**Causes**:
- Normal during first sync
- May indicate sync issue if persists

**Solution**:
- Run sync again with `--verbose`
- Check logs for specific errors
- Manually verify database on backup:
  ```bash
  pct mount 101
  sqlite3 /var/lib/lxc/101/rootfs/etc/pihole/gravity.db "SELECT COUNT(*) FROM adlist;"
  ```

## Examples

### Example 1: First-Time Setup

```bash
# 1. Install script
sudo cp pihole-sync.sh /usr/local/bin/
sudo chmod +x /usr/local/bin/pihole-sync.sh

# 2. Create config
sudo cp /etc/pihole-sync.conf.example /etc/pihole-sync.conf
sudo nano /etc/pihole-sync.conf
# Edit: PRIMARY_CONTAINER="100"
#       BACKUP_HOST="192.168.1.50"
#       BACKUP_CONTAINER="101"

# 3. Test SSH
ssh root@192.168.1.50 "pct list"

# 4. Test sync (dry-run)
sudo pihole-sync.sh --dry-run --verbose

# 5. Run actual sync
sudo pihole-sync.sh --verbose
```

### Example 2: Multiple Backup Instances

You can sync to multiple backup instances using different config files:

```bash
# Create separate config files
sudo cp /etc/pihole-sync.conf.example /etc/pihole-sync-backup1.conf
sudo cp /etc/pihole-sync.conf.example /etc/pihole-sync-backup2.conf

# Edit each with different backup host/container
sudo nano /etc/pihole-sync-backup1.conf  # BACKUP_HOST="192.168.1.50"
sudo nano /etc/pihole-sync-backup2.conf  # BACKUP_HOST="192.168.1.51"

# Run syncs
pihole-sync.sh --config=/etc/pihole-sync-backup1.conf
pihole-sync.sh --config=/etc/pihole-sync-backup2.conf
```

### Example 3: Cron with Multiple Backups

```bash
# Add to crontab
sudo crontab -e

# Sync to backup1 at 2 AM
0 2 * * * /usr/local/bin/pihole-sync.sh --config=/etc/pihole-sync-backup1.conf >> /var/log/pihole-sync-backup1.log 2>&1

# Sync to backup2 at 3 AM
0 3 * * * /usr/local/bin/pihole-sync.sh --config=/etc/pihole-sync-backup2.conf >> /var/log/pihole-sync-backup2.log 2>&1
```

### Example 4: One-Time Sync Without Config File

```bash
# Quick sync without creating config file
pihole-sync.sh \
  --primary-container=100 \
  --backup-host=192.168.1.50 \
  --backup-container=101 \
  --verbose
```

## FAQ

### Q: Can I sync from backup to primary?

**A:** Not directly with this script. The script is designed for one-way sync (primary → backup). If you need bidirectional sync, you'd need to run the script in both directions with swapped primary/backup settings. However, this could lead to conflicts.

### Q: Will this work with Docker Pi-hole instances?

**A:** No, this script is specifically designed for Proxmox LXC containers. For Docker, you'd need a different approach (likely using Docker volumes or API).

### Q: Can primary and backup be on the same Proxmox host?

**A:** Yes! In that case:
- Set `BACKUP_HOST` to `localhost` or `127.0.0.1`
- No SSH setup required
- Both containers accessed via `pct` directly

### Q: What happens if sync fails mid-way?

**A:** The script creates automatic backups before syncing:
- Primary database: `gravity.db.backup-TIMESTAMP`
- Backup database: `gravity.db.pre-sync-TIMESTAMP`

You can restore from these if needed.

### Q: How long does a sync take?

**A:** Typically 1-3 minutes depending on:
- Number of adlists and domains
- Network speed between hosts
- Gravity update time (most of the duration)

### Q: Can I exclude certain tables from syncing?

**A:** Not with the default script, but you can modify it. Comment out the sections for tables you don't want to sync (around lines 164-190).

### Q: Does this sync Pi-hole settings like upstream DNS?

**A:** Partially. The `setupVars.conf` file is copied if present, which includes most settings. However, you should verify critical settings (like upstream DNS) are configured correctly on the backup instance.

## Contributing

Contributions are welcome! Here's how you can help:

1. **Report bugs**: Open an issue with details about the problem
2. **Suggest features**: Open an issue describing the enhancement
3. **Submit pull requests**: Fork the repo, make changes, and submit a PR

### Development Setup

```bash
# Clone repository
git clone https://github.com/SimsJM/Pi-Hole-Sync-for-Proxmox.git
cd Pi-Hole-Sync-for-Proxmox

# Make changes to pihole-sync.sh

# Test in dry-run mode
sudo ./pihole-sync.sh --dry-run --verbose \
  --primary-container=100 \
  --backup-host=192.168.1.100 \
  --backup-container=101
```

### Code Style

- Use bash best practices
- Include comments for complex logic
- Test with `shellcheck` before submitting
- Maintain backward compatibility

## License

MIT License

Copyright (c) 2026 SimsJM

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Acknowledgments

- [Pi-hole](https://pi-hole.net/) - Network-wide ad blocking
- [Proxmox VE](https://www.proxmox.com/) - Virtualization platform
- Thanks to all contributors and users of this script

## Support

- **Issues**: https://github.com/SimsJM/Pi-Hole-Sync-for-Proxmox/issues
- **Discussions**: https://github.com/SimsJM/Pi-Hole-Sync-for-Proxmox/discussions
- **Pi-hole Discourse**: https://discourse.pi-hole.net/

---


**Note**: This is an unofficial tool and is not affiliated with or endorsed by Pi-hole LLC or Proxmox Server Solutions GmbH.
