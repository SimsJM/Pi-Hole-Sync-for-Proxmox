#!/bin/bash

#############################################################################
# Pi-hole Sync for Proxmox - Installation Script
# Quick installation helper for pihole-sync
#############################################################################

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}╔════════════════════════════════════════╗${NC}"
echo -e "${BLUE}║  Pi-hole Sync for Proxmox - Installer ║${NC}"
echo -e "${BLUE}╚════════════════════════════════════════╝${NC}"
echo ""

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo -e "${RED}✗ Please run as root (use sudo)${NC}"
    exit 1
fi

echo -e "${GREEN}✓ Running as root${NC}"

# Check if we're on a Proxmox host
if ! command -v pct &> /dev/null; then
    echo -e "${YELLOW}⚠ Warning: 'pct' command not found. Are you on a Proxmox host?${NC}"
    read -p "Continue anyway? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        exit 1
    fi
fi

# Check if sqlite3 is installed
if ! command -v sqlite3 &> /dev/null; then
    echo -e "${YELLOW}⚠ sqlite3 not found. Installing...${NC}"
    apt update
    apt install -y sqlite3
    echo -e "${GREEN}✓ sqlite3 installed${NC}"
else
    echo -e "${GREEN}✓ sqlite3 is installed${NC}"
fi

# Install main script
echo ""
echo -e "${BLUE}Installing main script...${NC}"

if [ ! -f "pihole-sync.sh" ]; then
    echo -e "${RED}✗ pihole-sync.sh not found in current directory${NC}"
    exit 1
fi

cp pihole-sync.sh /usr/local/bin/pihole-sync.sh
chmod +x /usr/local/bin/pihole-sync.sh
echo -e "${GREEN}✓ Script installed to /usr/local/bin/pihole-sync.sh${NC}"

# Install example config
echo ""
echo -e "${BLUE}Installing example configuration...${NC}"

if [ ! -f "pihole-sync.conf.example" ]; then
    echo -e "${RED}✗ pihole-sync.conf.example not found in current directory${NC}"
    exit 1
fi

cp pihole-sync.conf.example /etc/pihole-sync.conf.example
echo -e "${GREEN}✓ Example config installed to /etc/pihole-sync.conf.example${NC}"

# Check if config already exists
if [ -f "/etc/pihole-sync.conf" ]; then
    echo -e "${YELLOW}⚠ /etc/pihole-sync.conf already exists (not overwriting)${NC}"
else
    echo ""
    read -p "Create /etc/pihole-sync.conf now? (y/N) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        cp /etc/pihole-sync.conf.example /etc/pihole-sync.conf
        echo -e "${GREEN}✓ Configuration file created${NC}"
        echo -e "${YELLOW}⚠ You must edit /etc/pihole-sync.conf before running the script${NC}"
    fi
fi

# Create log directory
echo ""
echo -e "${BLUE}Setting up logging...${NC}"
touch /var/log/pihole-sync.log
chmod 640 /var/log/pihole-sync.log
echo -e "${GREEN}✓ Log file created: /var/log/pihole-sync.log${NC}"

# Installation complete
echo ""
echo -e "${GREEN}╔════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║     Installation Complete!            ║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}Next steps:${NC}"
echo ""
echo "1. Edit the configuration file:"
echo -e "   ${YELLOW}sudo nano /etc/pihole-sync.conf${NC}"
echo ""
echo "2. Configure SSH key authentication (if needed):"
echo -e "   ${YELLOW}ssh-copy-id root@YOUR_BACKUP_HOST${NC}"
echo ""
echo "3. Test the sync (dry-run):"
echo -e "   ${YELLOW}sudo pihole-sync.sh --dry-run --verbose${NC}"
echo ""
echo "4. Run actual sync:"
echo -e "   ${YELLOW}sudo pihole-sync.sh --verbose${NC}"
echo ""
echo "5. (Optional) Set up automated syncing with cron:"
echo -e "   ${YELLOW}sudo crontab -e${NC}"
echo "   Add line: 0 2 * * * /usr/local/bin/pihole-sync.sh >> /var/log/pihole-sync.log 2>&1"
echo ""
echo -e "${BLUE}For help: pihole-sync.sh --help${NC}"
echo -e "${BLUE}Documentation: https://github.com/SimsJM/Pi-Hole-Sync-for-Proxmox${NC}"
echo ""
