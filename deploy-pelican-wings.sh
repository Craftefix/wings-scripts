#!/bin/bash

# Pelican Wings Docker Deployment Script
# This script automates the deployment of pelican-dev/wings Docker container
# Author: Automated deployment script
# Version: 1.0

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration variables
WINGS_IMAGE="ghcr.io/pelican-dev/wings:latest"
WINGS_CONTAINER_NAME="pelican-wings"
WINGS_NETWORK_NAME="wings0"
PANEL_URL="https://panel.craftefix.dev"
CONFIG_DIR="/etc/pelican"
DATA_DIR="/var/lib/pelican"
LOG_DIR="/var/log/pelican"
TMP_DIR="/tmp/pelican"

# Function to print colored output
print_status() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Function to check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to check if running as root
check_root() {
    if [ "$EUID" -ne 0 ]; then
        print_error "This script must be run as root"
        exit 1
    fi
}

# Function to install Docker if not present
install_docker() {
    if ! command_exists docker; then
        print_status "Docker not found. Installing Docker..."
        curl -fsSL https://get.docker.com | sh
        systemctl enable docker
        systemctl start docker
        print_success "Docker installed successfully"
    else
        print_success "Docker is already installed"
    fi
}

# Function to install Docker Compose if not present
install_docker_compose() {
    if ! command_exists docker-compose && ! docker compose version >/dev/null 2>&1; then
        print_status "Docker Compose not found. Installing Docker Compose..."
        # Install docker-compose-plugin
        apt-get update
        apt-get install -y docker-compose-plugin
        print_success "Docker Compose installed successfully"
    else
        print_success "Docker Compose is already available"
    fi
}

# Function to create necessary directories
create_directories() {
    print_status "Creating necessary directories..."
    
    directories=("$CONFIG_DIR" "$DATA_DIR" "$LOG_DIR" "$TMP_DIR" "$DATA_DIR/volumes" "$DATA_DIR/archives" "$DATA_DIR/backups")
    
    for dir in "${directories[@]}"; do
        if [ ! -d "$dir" ]; then
            mkdir -p "$dir"
            print_status "Created directory: $dir"
        fi
    done
    
    # Set proper permissions
    chown -R 988:988 "$DATA_DIR" "$LOG_DIR" "$TMP_DIR"
    chmod -R 755 "$DATA_DIR" "$LOG_DIR" "$TMP_DIR"
    
    print_success "Directories created and permissions set"
}

# Function to create Docker network
create_docker_network() {
    print_status "Creating Docker network..."
    
    if ! docker network ls | grep -q "$WINGS_NETWORK_NAME"; then
        docker network create \
            --driver bridge \
            --subnet="172.21.0.0/16" \
            --opt com.docker.network.bridge.name="$WINGS_NETWORK_NAME" \
            "$WINGS_NETWORK_NAME"
        print_success "Docker network '$WINGS_NETWORK_NAME' created"
    else
        print_success "Docker network '$WINGS_NETWORK_NAME' already exists"
    fi
}

# Function to create docker-compose.yml
create_docker_compose() {
    print_status "Creating docker-compose.yml..."
    
    cat > docker-compose.yml << 'COMPOSE_EOF'
version: '3.8'

services:
  wings:
    image: ghcr.io/pelican-dev/wings:latest
    container_name: pelican-wings
    restart: unless-stopped
    networks:
      - wings0
    ports:
      - "8080:8080"   # Wings API
      - "2022:2022"   # SFTP
    tty: true
    environment:
      TZ: "UTC"
      WINGS_UID: 988
      WINGS_GID: 988
      WINGS_USERNAME: pelican
    volumes:
      - "/var/run/docker.sock:/var/run/docker.sock"
      - "/var/lib/docker/containers/:/var/lib/docker/containers/"
      - "/etc/pelican/:/etc/pelican/"
      - "/var/lib/pelican/:/var/lib/pelican/"
      - "/var/log/pelican/:/var/log/pelican/"
      - "/tmp/pelican/:/tmp/pelican/"
      - "/etc/ssl/certs:/etc/ssl/certs:ro"
    depends_on:
      - setup-permissions
    command: ["/usr/bin/wings", "--config", "/etc/pelican/config.yml"]

  # Helper container to set up permissions
  setup-permissions:
    image: alpine:latest
    volumes:
      - "/var/lib/pelican/:/var/lib/pelican/"
      - "/var/log/pelican/:/var/log/pelican/"
      - "/tmp/pelican/:/tmp/pelican/"
    command: >
      sh -c "
        chown -R 988:988 /var/lib/pelican /var/log/pelican /tmp/pelican &&
        chmod -R 755 /var/lib/pelican /var/log/pelican /tmp/pelican &&
        echo 'Permissions set successfully'
      "

networks:
  wings0:
    name: wings0
    driver: bridge
    ipam:
      config:
        - subnet: "172.21.0.0/16"
    driver_opts:
      com.docker.network.bridge.name: wings0
COMPOSE_EOF

    print_success "docker-compose.yml created"
}

# Function to prompt for Wings configuration
configure_wings() {
    print_status "Wings configuration setup"
    echo
    print_warning "IMPORTANT: You need to create a node in your Pelican Panel first!"
    echo
    echo "Please follow these steps:"
    echo "1. Go to ${PANEL_URL}/admin/nodes"
    echo "2. Click 'Create New' to create a new node"
    echo "3. Fill in the node details:"
    echo "   - Name: $(hostname)-wings"
    echo "   - FQDN: $(curl -s https://ipinfo.io/ip || hostname -I | awk '{print $1}')"
    echo "   - Behind Proxy: No (unless you have a reverse proxy)"
    echo "   - Daemon Port: 8080"
    echo "   - SFTP Port: 2022"
    echo "   - SSL: Disable (unless you have SSL certificates)"
    echo "4. After creating the node, go to the Configuration tab"
    echo "5. Copy the entire configuration YAML content"
    echo
    read -p "Press Enter when you have copied the configuration from the panel..."
    echo
    
    print_status "Please paste the Wings configuration from your panel below."
    print_status "Paste the complete YAML configuration and press Ctrl+D when done:"
    echo
    
    # Read the configuration from user input
    config_content=""
    while IFS= read -r line; do
        config_content+="$line"$'\n'
    done
    
    # Save configuration to file
    echo "$config_content" > "$CONFIG_DIR/config.yml"
    
    # Validate the configuration
    if [ -s "$CONFIG_DIR/config.yml" ]; then
        print_success "Configuration saved to $CONFIG_DIR/config.yml"
        
        # Show some basic validation
        if grep -q "uuid:" "$CONFIG_DIR/config.yml" && grep -q "token:" "$CONFIG_DIR/config.yml"; then
            print_success "Configuration appears to be valid (contains required uuid and token)"
        else
            print_warning "Configuration might be incomplete - please verify it contains uuid and token"
        fi
    else
        print_error "Configuration file is empty or invalid"
        exit 1
    fi
}

# Function to deploy Wings container
deploy_wings() {
    print_status "Deploying Wings container..."
    
    # Pull the latest image
    print_status "Pulling Wings Docker image..."
    docker pull "$WINGS_IMAGE"
    
    # Stop existing container if running
    if docker ps -a --format 'table {{.Names}}' | grep -q "$WINGS_CONTAINER_NAME"; then
        print_status "Stopping existing Wings container..."
        docker-compose down
    fi
    
    # Start the container
    print_status "Starting Wings container..."
    docker-compose up -d
    
    print_success "Wings container deployed successfully"
}

# Function to show deployment status
show_status() {
    print_status "Deployment Status:"
    echo
    
    # Check if container is running
    if docker ps --format 'table {{.Names}}\t{{.Status}}' | grep -q "$WINGS_CONTAINER_NAME"; then
        print_success "Wings container is running"
        
        # Show container status
        echo
        print_status "Container Details:"
        docker ps --filter "name=$WINGS_CONTAINER_NAME" --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
        
        # Show logs (last 20 lines)
        echo
        print_status "Recent logs (last 20 lines):"
        docker-compose logs --tail=20 wings
        
    else
        print_error "Wings container is not running"
        echo
        print_status "Container logs:"
        docker-compose logs wings
        return 1
    fi
    
    echo
    print_status "Service Information:"
    echo "  - Wings API: http://$(curl -s https://ipinfo.io/ip || hostname -I | awk '{print $1}'):8080"
    echo "  - SFTP: $(curl -s https://ipinfo.io/ip || hostname -I | awk '{print $1}'):2022"
    echo "  - Panel URL: $PANEL_URL"
    echo "  - Config file: $CONFIG_DIR/config.yml"
    echo "  - Data directory: $DATA_DIR"
    echo "  - Logs directory: $LOG_DIR"
    
    echo
    print_status "Management Commands:"
    echo "  - View logs: docker-compose logs -f wings"
    echo "  - Restart: docker-compose restart wings"
    echo "  - Stop: docker-compose down"
    echo "  - Update: docker-compose pull && docker-compose up -d"
}

# Function to create systemd service for auto-start
create_systemd_service() {
    print_status "Creating systemd service for auto-start..."
    
    cat > /etc/systemd/system/pelican-wings.service << 'SERVICE_EOF'
[Unit]
Description=Pelican Wings Docker Container
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/root
ExecStart=/usr/bin/docker-compose up -d
ExecStop=/usr/bin/docker-compose down
TimeoutStartSec=0

[Install]
WantedBy=multi-user.target
SERVICE_EOF

    systemctl daemon-reload
    systemctl enable pelican-wings.service
    
    print_success "Systemd service created and enabled"
}

# Main deployment function
main() {
    clear
    echo "=============================================="
    echo "  Pelican Wings Docker Deployment Script"
    echo "=============================================="
    echo
    
    print_status "Starting deployment process..."
    
    # Pre-flight checks
    check_root
    
    # Install dependencies
    install_docker
    install_docker_compose
    
    # Setup environment
    create_directories
    create_docker_network
    create_docker_compose
    
    # Configure Wings
    configure_wings
    
    # Deploy
    deploy_wings
    
    # Create systemd service
    create_systemd_service
    
    # Show status
    echo
    echo "=============================================="
    print_success "Deployment completed!"
    echo "=============================================="
    echo
    show_status
    
    echo
    print_status "Next steps:"
    echo "1. Verify that Wings is connecting to your panel"
    echo "2. Check the panel admin interface to confirm the node is online"
    echo "3. Test server creation and management"
    echo
    print_success "Wings deployment script completed successfully!"
}

# Script usage information
usage() {
    echo "Usage: $0 [OPTIONS]"
    echo
    echo "Options:"
    echo "  -h, --help     Show this help message"
    echo "  --status       Show current deployment status"
    echo "  --logs         Show Wings container logs"
    echo "  --restart      Restart Wings container"
    echo "  --update       Update Wings to latest version"
    echo "  --uninstall    Remove Wings deployment"
    echo
}

# Handle command line arguments
case "${1:-}" in
    -h|--help)
        usage
        exit 0
        ;;
    --status)
        show_status
        exit 0
        ;;
    --logs)
        if [ -f docker-compose.yml ]; then
            docker-compose logs -f wings
        else
            print_error "Wings is not deployed. Run the script without arguments to deploy."
            exit 1
        fi
        ;;
    --restart)
        if [ -f docker-compose.yml ]; then
            print_status "Restarting Wings..."
            docker-compose restart wings
            print_success "Wings restarted"
            show_status
        else
            print_error "Wings is not deployed. Run the script without arguments to deploy."
            exit 1
        fi
        ;;
    --update)
        if [ -f docker-compose.yml ]; then
            print_status "Updating Wings..."
            docker-compose pull wings
            docker-compose up -d wings
            print_success "Wings updated"
            show_status
        else
            print_error "Wings is not deployed. Run the script without arguments to deploy."
            exit 1
        fi
        ;;
    --uninstall)
        print_warning "This will remove the Wings deployment. Are you sure? (y/N)"
        read -r confirm
        if [[ $confirm =~ ^[Yy]$ ]]; then
            print_status "Removing Wings deployment..."
            docker-compose down
            docker network rm "$WINGS_NETWORK_NAME" 2>/dev/null || true
            systemctl disable pelican-wings.service 2>/dev/null || true
            rm -f /etc/systemd/system/pelican-wings.service
            systemctl daemon-reload
            rm -f docker-compose.yml
            print_success "Wings deployment removed"
        else
            print_status "Uninstall cancelled"
        fi
        ;;
    "")
        main
        ;;
    *)
        print_error "Unknown option: $1"
        usage
        exit 1
        ;;
esac
