#!/usr/bin/env bash

################################################################################
# Production-Grade Dockerized Application Deployment Script
# Author: Automated Deployment System
# Description: Automates setup, deployment, and configuration of Dockerized
#              applications on remote Linux servers with full error handling
################################################################################

set -euo pipefail
IFS=$'\n\t'

# Global Variables
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${SCRIPT_DIR}/deploy_$(date +%Y%m%d_%H%M%S).log"
CLEANUP_MODE=false
TEMP_DIR=""
PROJECT_DIR=""

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

################################################################################
# Logging Functions
################################################################################

log() {
    local level="$1"
    shift
    local message="$*"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[${timestamp}] [${level}] ${message}" | tee -a "${LOG_FILE}"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*" | tee -a "${LOG_FILE}"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*" | tee -a "${LOG_FILE}"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $*" | tee -a "${LOG_FILE}"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" | tee -a "${LOG_FILE}"
}

################################################################################
# Error Handling
################################################################################

cleanup() {
    local exit_code=$?
    if [ $exit_code -ne 0 ]; then
        log_error "Script failed with exit code: ${exit_code}"
    fi
    
    # Cleanup temporary files
    if [ -n "${TEMP_DIR}" ] && [ -d "${TEMP_DIR}" ]; then
        log_info "Cleaning up temporary files..."
        rm -rf "${TEMP_DIR}"
    fi
    
    exit $exit_code
}

trap cleanup EXIT
trap 'log_error "Script interrupted by user"; exit 130' INT TERM

################################################################################
# Validation Functions
################################################################################

validate_url() {
    local url="$1"
    if [[ ! "$url" =~ ^https?:// ]]; then
        return 1
    fi
    return 0
}

validate_ip() {
    local ip="$1"
    if [[ ! "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        return 1
    fi
    return 0
}

validate_port() {
    local port="$1"
    if ! [[ "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
        return 1
    fi
    return 0
}

validate_file_exists() {
    local file="$1"
    if [ ! -f "$file" ]; then
        return 1
    fi
    return 0
}

################################################################################
# User Input Collection
################################################################################

collect_parameters() {
    log_info "=========================================="
    log_info "   Deployment Configuration Setup"
    log_info "=========================================="
    echo ""
    
    # Git Repository URL
    while true; do
        read -p "Enter Git Repository URL: " GIT_REPO_URL
        if validate_url "$GIT_REPO_URL"; then
            break
        else
            log_error "Invalid URL format. Please enter a valid HTTP/HTTPS URL."
        fi
    done
    
    # Personal Access Token
    while true; do
        read -sp "Enter Personal Access Token (PAT): " GIT_PAT
        echo ""
        if [ -n "$GIT_PAT" ]; then
            break
        else
            log_error "PAT cannot be empty."
        fi
    done
    
    # Branch name
    read -p "Enter branch name [default: main]: " GIT_BRANCH
    GIT_BRANCH=${GIT_BRANCH:-main}
    
    # SSH Username
    while true; do
        read -p "Enter remote server username: " SSH_USER
        if [ -n "$SSH_USER" ]; then
            break
        else
            log_error "Username cannot be empty."
        fi
    done
    
    # Server IP
    while true; do
        read -p "Enter remote server IP address: " SERVER_IP
        if validate_ip "$SERVER_IP"; then
            break
        else
            log_error "Invalid IP address format."
        fi
    done
    
    # SSH Key Path
    while true; do
        read -p "Enter SSH key path [default: ~/.ssh/id_rsa]: " SSH_KEY_PATH
        SSH_KEY_PATH=${SSH_KEY_PATH:-~/.ssh/id_rsa}
        SSH_KEY_PATH="${SSH_KEY_PATH/#\~/$HOME}"
        
        if validate_file_exists "$SSH_KEY_PATH"; then
            break
        else
            log_error "SSH key file not found: $SSH_KEY_PATH"
        fi
    done
    
    # Application Port
    while true; do
        read -p "Enter application internal port: " APP_PORT
        if validate_port "$APP_PORT"; then
            break
        else
            log_error "Invalid port number. Must be between 1-65535."
        fi
    done
    
    # Application Name (derived from repo)
    APP_NAME=$(basename "$GIT_REPO_URL" .git)
    APP_NAME=${APP_NAME// /_}
    
    log_success "Configuration collected successfully!"
    log_info "Repository: $GIT_REPO_URL"
    log_info "Branch: $GIT_BRANCH"
    log_info "Server: $SSH_USER@$SERVER_IP"
    log_info "Application: $APP_NAME on port $APP_PORT"
    echo ""
}

################################################################################
# Git Operations
################################################################################

clone_repository() {
    log_info "=========================================="
    log_info "   Cloning Repository"
    log_info "=========================================="
    
    # Create authenticated URL
    local auth_url=$(echo "$GIT_REPO_URL" | sed "s|https://|https://${GIT_PAT}@|")
    
    # Set project directory
    PROJECT_DIR="${SCRIPT_DIR}/${APP_NAME}"
    
    if [ -d "$PROJECT_DIR" ]; then
        log_warning "Directory already exists. Pulling latest changes..."
        cd "$PROJECT_DIR"
        
        if ! git pull origin "$GIT_BRANCH" >> "${LOG_FILE}" 2>&1; then
            log_error "Failed to pull latest changes"
            return 1
        fi
        
        log_success "Repository updated successfully"
    else
        log_info "Cloning repository..."
        
        if ! git clone --branch "$GIT_BRANCH" "$auth_url" "$PROJECT_DIR" >> "${LOG_FILE}" 2>&1; then
            log_error "Failed to clone repository"
            return 1
        fi
        
        cd "$PROJECT_DIR"
        log_success "Repository cloned successfully"
    fi
    
    # Verify Dockerfile or docker-compose.yml exists
    if [ -f "Dockerfile" ]; then
        log_success "Dockerfile found"
    elif [ -f "docker-compose.yml" ] || [ -f "docker-compose.yaml" ]; then
        log_success "docker-compose.yml found"
    else
        log_error "No Dockerfile or docker-compose.yml found in repository"
        return 1
    fi
    
    return 0
}

################################################################################
# SSH Operations
################################################################################

test_ssh_connection() {
    log_info "=========================================="
    log_info "   Testing SSH Connection"
    log_info "=========================================="
    
    if ! ssh -i "$SSH_KEY_PATH" -o ConnectTimeout=10 -o StrictHostKeyChecking=no \
         "${SSH_USER}@${SERVER_IP}" "echo 'SSH connection successful'" >> "${LOG_FILE}" 2>&1; then
        log_error "SSH connection failed"
        return 1
    fi
    
    log_success "SSH connection established successfully"
    return 0
}

execute_remote() {
    local command="$1"
    ssh -i "$SSH_KEY_PATH" -o StrictHostKeyChecking=no "${SSH_USER}@${SERVER_IP}" "$command"
}

################################################################################
# Remote Environment Setup
################################################################################

prepare_remote_environment() {
    log_info "=========================================="
    log_info "   Preparing Remote Environment"
    log_info "=========================================="
    
    log_info "Updating system packages..."
    execute_remote "sudo apt-get update -y" >> "${LOG_FILE}" 2>&1 || {
        log_error "Failed to update packages"
        return 1
    }
    
    log_info "Installing required packages..."
    execute_remote "sudo apt-get install -y apt-transport-https ca-certificates curl software-properties-common gnupg lsb-release" >> "${LOG_FILE}" 2>&1
    
    # Install Docker
    log_info "Installing Docker..."
    execute_remote "
        if ! command -v docker &> /dev/null; then
            curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
            echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu \$(lsb_release -cs) stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
            sudo apt-get update -y
            sudo apt-get install -y docker-ce docker-ce-cli containerd.io
            sudo systemctl enable docker
            sudo systemctl start docker
        fi
    " >> "${LOG_FILE}" 2>&1 || {
        log_error "Failed to install Docker"
        return 1
    }
    
    # Install Docker Compose
    log_info "Installing Docker Compose..."
    execute_remote "
        if ! command -v docker-compose &> /dev/null; then
            sudo curl -L \"https://github.com/docker/compose/releases/latest/download/docker-compose-\$(uname -s)-\$(uname -m)\" -o /usr/local/bin/docker-compose
            sudo chmod +x /usr/local/bin/docker-compose
        fi
    " >> "${LOG_FILE}" 2>&1
    
    # Add user to Docker group
    log_info "Configuring Docker permissions..."
    execute_remote "
        sudo usermod -aG docker ${SSH_USER}
        newgrp docker << END
exit
END
    " >> "${LOG_FILE}" 2>&1
    
    # Install Nginx
    log_info "Installing Nginx..."
    execute_remote "
        if ! command -v nginx &> /dev/null; then
            sudo apt-get install -y nginx
            sudo systemctl enable nginx
            sudo systemctl start nginx
        fi
    " >> "${LOG_FILE}" 2>&1 || {
        log_error "Failed to install Nginx"
        return 1
    }
    
    # Verify installations
    log_info "Verifying installations..."
    local docker_version=$(execute_remote "docker --version" 2>/dev/null || echo "not installed")
    local compose_version=$(execute_remote "docker-compose --version" 2>/dev/null || echo "not installed")
    local nginx_version=$(execute_remote "nginx -v 2>&1" || echo "not installed")
    
    log_info "Docker: $docker_version"
    log_info "Docker Compose: $compose_version"
    log_info "Nginx: $nginx_version"
    
    log_success "Remote environment prepared successfully"
    return 0
}

################################################################################
# Application Deployment
################################################################################

deploy_application() {
    log_info "=========================================="
    log_info "   Deploying Application"
    log_info "=========================================="
    
    local remote_dir="/home/${SSH_USER}/${APP_NAME}"
    
    # Create remote directory
    log_info "Creating remote directory..."
    execute_remote "mkdir -p ${remote_dir}" >> "${LOG_FILE}" 2>&1
    
    # Transfer files using rsync
    log_info "Transferring project files..."
    if ! rsync -avz --delete -e "ssh -i ${SSH_KEY_PATH} -o StrictHostKeyChecking=no" \
         "${PROJECT_DIR}/" "${SSH_USER}@${SERVER_IP}:${remote_dir}/" >> "${LOG_FILE}" 2>&1; then
        log_error "Failed to transfer files"
        return 1
    fi
    
    log_success "Files transferred successfully"
    
    # Stop and remove existing containers
    log_info "Stopping existing containers..."
    execute_remote "
        cd ${remote_dir}
        if docker ps -a | grep -q ${APP_NAME}; then
            docker stop ${APP_NAME} 2>/dev/null || true
            docker rm ${APP_NAME} 2>/dev/null || true
        fi
        
        if [ -f docker-compose.yml ] || [ -f docker-compose.yaml ]; then
            docker-compose down 2>/dev/null || true
        fi
    " >> "${LOG_FILE}" 2>&1
    
    # Build and deploy
    log_info "Building and starting containers..."
    if execute_remote "cd ${remote_dir} && [ -f docker-compose.yml ] || [ -f docker-compose.yaml ]" 2>/dev/null; then
        # Use docker-compose
        log_info "Deploying with docker-compose..."
        execute_remote "
            cd ${remote_dir}
            docker-compose build --no-cache
            docker-compose up -d
        " >> "${LOG_FILE}" 2>&1 || {
            log_error "Docker Compose deployment failed"
            return 1
        }
    else
        # Use docker build/run
        log_info "Deploying with Docker..."
        execute_remote "
            cd ${remote_dir}
            docker build -t ${APP_NAME}:latest .
            docker run -d --name ${APP_NAME} -p ${APP_PORT}:${APP_PORT} --restart unless-stopped ${APP_NAME}:latest
        " >> "${LOG_FILE}" 2>&1 || {
            log_error "Docker deployment failed"
            return 1
        }
    fi
    
    # Wait for container to be healthy
    log_info "Waiting for container to start..."
    sleep 5
    
    # Check container status
    local container_status=$(execute_remote "docker ps --filter name=${APP_NAME} --format '{{.Status}}'" 2>/dev/null || echo "not running")
    log_info "Container status: $container_status"
    
    if [[ "$container_status" == *"Up"* ]]; then
        log_success "Application deployed successfully"
        
        # Show logs
        log_info "Recent container logs:"
        execute_remote "docker logs --tail 20 ${APP_NAME}" 2>&1 | tee -a "${LOG_FILE}"
    else
        log_error "Container failed to start"
        execute_remote "docker logs ${APP_NAME}" 2>&1 | tee -a "${LOG_FILE}"
        return 1
    fi
    
    return 0
}

################################################################################
# Nginx Configuration
################################################################################

configure_nginx() {
    log_info "=========================================="
    log_info "   Configuring Nginx Reverse Proxy"
    log_info "=========================================="
    
    local nginx_config="/etc/nginx/sites-available/${APP_NAME}"
    local nginx_enabled="/etc/nginx/sites-enabled/${APP_NAME}"
    
    # Create Nginx configuration
    log_info "Creating Nginx configuration..."
    execute_remote "sudo tee ${nginx_config} > /dev/null << 'EOF'
server {
    listen 80;
    server_name ${SERVER_IP};
    
    client_max_body_size 100M;
    
    location / {
        proxy_pass http://localhost:${APP_PORT};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_cache_bypass \$http_upgrade;
        proxy_connect_timeout 300s;
        proxy_send_timeout 300s;
        proxy_read_timeout 300s;
    }
}
EOF
" >> "${LOG_FILE}" 2>&1 || {
        log_error "Failed to create Nginx configuration"
        return 1
    }
    
    # Enable site
    log_info "Enabling Nginx site..."
    execute_remote "
        sudo ln -sf ${nginx_config} ${nginx_enabled}
        sudo rm -f /etc/nginx/sites-enabled/default
    " >> "${LOG_FILE}" 2>&1
    
    # Test configuration
    log_info "Testing Nginx configuration..."
    if ! execute_remote "sudo nginx -t" >> "${LOG_FILE}" 2>&1; then
        log_error "Nginx configuration test failed"
        execute_remote "sudo nginx -t" 2>&1 | tee -a "${LOG_FILE}"
        return 1
    fi
    
    # Reload Nginx
    log_info "Reloading Nginx..."
    execute_remote "sudo systemctl reload nginx" >> "${LOG_FILE}" 2>&1 || {
        log_error "Failed to reload Nginx"
        return 1
    }
    
    log_success "Nginx configured successfully"
    log_info "Application accessible at: http://${SERVER_IP}"
    
    return 0
}

################################################################################
# Deployment Validation
################################################################################

validate_deployment() {
    log_info "=========================================="
    log_info "   Validating Deployment"
    log_info "=========================================="
    
    # Check Docker service
    log_info "Checking Docker service..."
    if ! execute_remote "sudo systemctl is-active --quiet docker"; then
        log_error "Docker service is not running"
        return 1
    fi
    log_success "Docker service is running"
    
    # Check container status
    log_info "Checking container status..."
    local container_running=$(execute_remote "docker ps --filter name=${APP_NAME} --format '{{.Names}}'" 2>/dev/null)
    if [ -z "$container_running" ]; then
        log_error "Container is not running"
        return 1
    fi
    log_success "Container is running: $container_running"
    
    # Check Nginx service
    log_info "Checking Nginx service..."
    if ! execute_remote "sudo systemctl is-active --quiet nginx"; then
        log_error "Nginx service is not running"
        return 1
    fi
    log_success "Nginx service is running"
    
    # Test application endpoint remotely
    log_info "Testing application endpoint..."
    local http_status=$(execute_remote "curl -s -o /dev/null -w '%{http_code}' http://localhost:${APP_PORT}" 2>/dev/null || echo "000")
    log_info "HTTP Status Code: $http_status"
    
    if [ "$http_status" = "000" ]; then
        log_warning "Could not reach application directly"
    elif [[ "$http_status" =~ ^[23] ]]; then
        log_success "Application is responding correctly"
    else
        log_warning "Application returned status code: $http_status"
    fi
    
    # Test Nginx proxy
    log_info "Testing Nginx reverse proxy..."
    local proxy_status=$(execute_remote "curl -s -o /dev/null -w '%{http_code}' http://localhost" 2>/dev/null || echo "000")
    log_info "Proxy HTTP Status Code: $proxy_status"
    
    if [[ "$proxy_status" =~ ^[23] ]]; then
        log_success "Nginx proxy is working correctly"
    else
        log_warning "Nginx proxy returned status code: $proxy_status"
    fi
    
    log_success "Deployment validation completed"
    return 0
}

################################################################################
# Cleanup Function
################################################################################

perform_cleanup() {
    log_info "=========================================="
    log_info "   Performing Cleanup"
    log_info "=========================================="
    
    log_warning "This will remove all deployed resources!"
    read -p "Are you sure you want to continue? (yes/no): " confirm
    
    if [ "$confirm" != "yes" ]; then
        log_info "Cleanup cancelled"
        return 0
    fi
    
    local remote_dir="/home/${SSH_USER}/${APP_NAME}"
    
    log_info "Stopping and removing containers..."
    execute_remote "
        if docker ps -a | grep -q ${APP_NAME}; then
            docker stop ${APP_NAME} 2>/dev/null || true
            docker rm ${APP_NAME} 2>/dev/null || true
        fi
        
        cd ${remote_dir} 2>/dev/null && docker-compose down 2>/dev/null || true
        
        docker rmi ${APP_NAME}:latest 2>/dev/null || true
    " >> "${LOG_FILE}" 2>&1
    
    log_info "Removing Nginx configuration..."
    execute_remote "
        sudo rm -f /etc/nginx/sites-available/${APP_NAME}
        sudo rm -f /etc/nginx/sites-enabled/${APP_NAME}
        sudo systemctl reload nginx
    " >> "${LOG_FILE}" 2>&1
    
    log_info "Removing remote files..."
    execute_remote "rm -rf ${remote_dir}" >> "${LOG_FILE}" 2>&1
    
    log_info "Removing local clone..."
    if [ -d "$PROJECT_DIR" ]; then
        rm -rf "$PROJECT_DIR"
    fi
    
    log_success "Cleanup completed successfully"
    return 0
}

################################################################################
# Main Function
################################################################################

main() {
    log_info "=========================================="
    log_info "   Deployment Script Started"
    log_info "   Log file: ${LOG_FILE}"
    log_info "=========================================="
    echo ""
    
    # Check for cleanup flag
    if [ "${1:-}" = "--cleanup" ]; then
        CLEANUP_MODE=true
    fi
    
    # Collect parameters
    collect_parameters
    
    # Handle cleanup mode
    if [ "$CLEANUP_MODE" = true ]; then
        perform_cleanup
        log_success "Script completed successfully"
        return 0
    fi
    
    # Execute deployment steps
    clone_repository || { log_error "Repository cloning failed"; exit 1; }
    test_ssh_connection || { log_error "SSH connection failed"; exit 2; }
    prepare_remote_environment || { log_error "Environment preparation failed"; exit 3; }
    deploy_application || { log_error "Application deployment failed"; exit 4; }
    configure_nginx || { log_error "Nginx configuration failed"; exit 5; }
    validate_deployment || { log_error "Deployment validation failed"; exit 6; }
    
    # Final summary
    echo ""
    log_success "=========================================="
    log_success "   Deployment Completed Successfully!"
    log_success "=========================================="
    log_info "Application URL: http://${SERVER_IP}"
    log_info "Application Port: ${APP_PORT}"
    log_info "Container Name: ${APP_NAME}"
    log_info "Log File: ${LOG_FILE}"
    echo ""
    log_info "To view container logs: ssh ${SSH_USER}@${SERVER_IP} 'docker logs ${APP_NAME}'"
    log_info "To cleanup deployment: ./deploy.sh --cleanup"
    echo ""
    
    return 0
}

# Script entry point
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
    main "$@"
fi
