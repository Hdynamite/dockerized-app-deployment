# Docker Application Deployment Script

A production-grade Bash script for automated setup, deployment, and configuration of Dockerized applications on remote Linux servers.

## 🚀 Features

- **Automated Environment Setup**: Installs Docker, Docker Compose, and Nginx automatically
- **Git Integration**: Clones repositories with PAT authentication and branch selection
- **Smart Deployment**: Supports both Dockerfile and docker-compose.yml configurations
- **Reverse Proxy**: Automatic Nginx configuration for HTTP traffic forwarding
- **Comprehensive Validation**: Multi-stage validation and health checks
- **Production-Ready**: Error handling, logging, and idempotent operations
- **Cleanup Support**: Optional cleanup flag to remove all deployed resources

## 📋 Prerequisites

### Local Machine
- Bash 4.0 or higher
- Git
- SSH client
- rsync

### Remote Server
- Ubuntu/Debian-based Linux distribution (tested on Ubuntu 20.04+)
- SSH access with sudo privileges
- Open ports: 22 (SSH), 80 (HTTP), and your application port

## 🔧 Installation

1. **Clone or download the script**:
```bash
wget https://raw.githubusercontent.com/yourusername/yourrepo/main/deploy.sh
# OR
curl -O https://raw.githubusercontent.com/yourusername/yourrepo/main/deploy.sh
```

2. **Make it executable**:
```bash
chmod +x deploy.sh
```

## 📖 Usage

### Basic Deployment

```bash
./deploy.sh
```

The script will interactively prompt you for:
- Git repository URL
- Personal Access Token (PAT)
- Branch name (default: main)
- SSH username
- Server IP address
- SSH key path (default: ~/.ssh/id_rsa)
- Application internal port

### Cleanup Mode

To remove all deployed resources:

```bash
./deploy.sh --cleanup
```

## 🔐 Setting Up Authentication

### Git Personal Access Token (PAT)

1. Go to your Git provider (GitHub, GitLab, etc.)
2. Navigate to Settings → Developer Settings → Personal Access Tokens
3. Generate a new token with `repo` permissions
4. Copy the token (you won't see it again!)
5. Use it when prompted by the script

### SSH Key Setup

If you don't have an SSH key:

```bash
ssh-keygen -t rsa -b 4096 -C "your_email@example.com"
```

Copy your public key to the remote server:

```bash
ssh-copy-id -i ~/.ssh/id_rsa.pub user@server_ip
```

## 📁 Project Structure Requirements

Your repository must contain either:
- `Dockerfile` (for simple Docker deployments)
- `docker-compose.yml` (for multi-container deployments)

### Example Dockerfile

```dockerfile
FROM node:18-alpine
WORKDIR /app
COPY package*.json ./
RUN npm install
COPY . .
EXPOSE 3000
CMD ["npm", "start"]
```

### Example docker-compose.yml

```yaml
version: '3.8'
services:
  app:
    build: .
    ports:
      - "3000:3000"
    restart: unless-stopped
    environment:
      - NODE_ENV=production
```

## 🔄 Deployment Process

The script executes the following stages:

1. **Parameter Collection**: Validates and collects deployment configuration
2. **Repository Cloning**: Authenticates and clones the Git repository
3. **SSH Connection**: Tests connectivity to the remote server
4. **Environment Setup**: Installs Docker, Docker Compose, and Nginx
5. **File Transfer**: Syncs project files to the remote server
6. **Container Deployment**: Builds and runs Docker containers
7. **Nginx Configuration**: Sets up reverse proxy for HTTP traffic
8. **Validation**: Verifies all services are running correctly

## 📊 Logging

All operations are logged to timestamped log files:
- Location: `./deploy_YYYYMMDD_HHMMSS.log`
- Format: `[timestamp] [level] message`
- Levels: INFO, SUCCESS, WARNING, ERROR

Example log output:
```
[2025-10-22 14:30:15] [INFO] Starting deployment process...
[2025-10-22 14:30:20] [SUCCESS] Parameters collected successfully
[2025-10-22 14:30:45] [SUCCESS] Repository cloned/updated successfully
```

## 🛡️ Error Handling

The script uses specific exit codes for different failure scenarios:

| Exit Code | Description |
|-----------|-------------|
| 0 | Success |
| 1 | Validation error |
| 2 | Git operation error |
| 3 | SSH connection error |
| 4 | Docker installation/operation error |
| 5 | Nginx configuration error |
| 6 | Deployment error |

## 🔍 Validation Checks

Post-deployment validation includes:
- ✅ Docker service status
- ✅ Container health and running state
- ✅ Nginx service status
- ✅ Application endpoint accessibility
- ✅ Proxy configuration correctness

## 🎯 Example Deployment

```bash
$ ./deploy.sh

╔══════════════════════════════════════════════════════════════╗
║     Docker Application Deployment Script v1.0.0              ║
║     Production-Grade Automated Deployment                    ║
╚══════════════════════════════════════════════════════════════╝

[INFO] Starting deployment process...
Enter Git Repository URL: https://github.com/username/myapp.git
Enter Personal Access Token (PAT): ****
Enter branch name (default: main): main
Enter SSH username: ubuntu
Enter server IP address: 192.168.1.100
Enter SSH key path (default: ~/.ssh/id_rsa): 
Enter application internal port: 3000

[SUCCESS] Parameters collected successfully
[INFO] Cloning repository: https://github.com/username/myapp.git
[SUCCESS] Repository cloned/updated successfully
[SUCCESS] Docker configuration files verified
[INFO] Testing SSH connection to ubuntu@192.168.1.100...
[SUCCESS] SSH connection established successfully
...
[SUCCESS] Deployment completed successfully!

╔══════════════════════════════════════════════════════════════╗
║                    DEPLOYMENT SUMMARY                        ║
╚══════════════════════════════════════════════════════════════╝

Application: myapp
Server: 192.168.1.100
Port: 3000
Branch: main

Access your application at:
  → http://192.168.1.100
```

## 🔄 Idempotency

The script is designed to be safely re-run multiple times:
- Existing containers are gracefully stopped before redeployment
- Old Nginx configurations are replaced, not duplicated
- Git repositories are updated (pulled) if they already exist
- Services are restarted only when necessary

## 🧹 Cleanup

To completely remove a deployed application:

```bash
./deploy.sh --cleanup
```

This will:
- Stop and remove containers
- Remove Docker images
- Delete Nginx configuration
- Remove project files from the server

## ⚠️ Troubleshooting

### SSH Connection Failed
- Verify SSH key permissions: `chmod 600 ~/.ssh/id_rsa`
- Test manual connection: `ssh -i ~/.ssh/id_rsa user@server_ip`
- Ensure port 22 is open on the server

### Docker Installation Failed
- Check sudo privileges: `sudo -v`
- Verify internet connectivity on the server
- Review logs in `/var/log/docker/`

### Container Not Starting
- Check container logs: `docker logs <container_name>`
- Verify port availability: `netstat -tuln | grep <port>`
- Review Dockerfile/docker-compose.yml syntax

### Nginx Configuration Failed
- Test config: `sudo nginx -t`
- Check Nginx error logs: `sudo tail -f /var/log/nginx/error.log`
- Verify port conflicts: `sudo lsof -i :80`

## 🔒 Security Considerations

- **PAT Security**: Never commit PAT tokens to version control
- **SSH Keys**: Use strong SSH keys (RSA 4096-bit or Ed25519)
- **Firewall**: Configure UFW to restrict access to necessary ports only
- **SSL/TLS**: Consider adding Let's Encrypt SSL certificates for production
- **User Permissions**: Script adds SSH user to docker group (requires re-login)

### Recommended Firewall Rules

```bash
sudo ufw allow 22/tcp    # SSH
sudo ufw allow 80/tcp    # HTTP
sudo ufw allow 443/tcp   # HTTPS (if using SSL)
sudo ufw enable
```

## 🚀 Advanced Usage

### Custom Nginx Configuration

Edit the `configure_nginx()` function to add:
- SSL/TLS certificates
- Custom headers
- Rate limiting
- Caching rules

### Environment Variables

Modify `deploy_application()` to pass environment variables:

```bash
docker run -d --name ${APP_NAME} \
    -e DATABASE_URL="postgres://..." \
    -e API_KEY="..." \
    -p ${APP_PORT}:${APP_PORT} \
    ${APP_NAME}:latest
```

### Multiple Environments

Create environment-specific configurations:
```bash
./deploy.sh --env production
./deploy.sh --env staging
```

## 📝 Contributing

Contributions are welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Make your changes with tests
4. Submit a pull request

## 📄 License

MIT License - feel free to use this script in your projects.

## 🆘 Support

For issues and questions:
- Check the troubleshooting section
- Review log files in `deploy_*.log`
- Open an issue on GitHub

## 🎓 Best Practices

1. **Test First**: Always test on a staging server before production
2. **Backup**: Backup your data before running deployments
3. **Monitor**: Set up monitoring for deployed applications
4. **Update**: Keep Docker and system packages updated
5. **Review Logs**: Regularly check deployment logs for issues

## 📚 Additional Resources

- [Docker Documentation](https://docs.docker.com/)
- [Docker Compose Documentation](https://docs.docker.com/compose/)
- [Nginx Documentation](https://nginx.org/en/docs/)
- [Bash Scripting Guide](https://www.gnu.org/software/bash/manual/)

---

**Version**: 1.0.0  
**Last Updated**: October 2025  
**Maintained By**: Your Team/Organization
