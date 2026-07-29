```bash
#!/usr/bin/env bash

set -Eeuo pipefail

# ============================================================
# 3-Node Ansible Lab
#
# Architecture:
#
#   VMware CentOS VM
#   └── Current Linux User
#       └── Ansible Control Node
#
#       Docker Network
#       ├── worker1 (CentOS Stream 9)
#       └── worker2 (CentOS Stream 9)
#
# IMPORTANT:
#   The user running this script is automatically created
#   inside both worker containers.
#
# Example:
#
#   Host user: nawab
#
#   VMware VM
#   └── nawab
#       ├── Ansible Control Node
#       ├── worker1 -> nawab
#       └── worker2 -> nawab
#
# Run:
#   ./setup-ansible-lab.sh
#
# Requirements:
#   - CentOS Stream 9 / RHEL 9 compatible host
#   - User must have sudo privileges
#   - Internet connectivity
#
# No hard-coded:
#   - Username
#   - Home directory
#   - Host IP
#   - Container IP
# ============================================================


# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

LAB_NAME="ansible-lab"

NETWORK_NAME="ansible-lab-net"

WORKER1="worker1"
WORKER2="worker2"

IMAGE_NAME="ansible-centos-worker:latest"

ANSIBLE_USER=""

ANSIBLE_HOME=""

ANSIBLE_UID=""

ANSIBLE_GID=""

LAB_DIR=""

SSH_DIR=""

SSH_KEY=""


# ------------------------------------------------------------
# Colors
# ------------------------------------------------------------

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'


# ------------------------------------------------------------
# Functions
# ------------------------------------------------------------

log() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

cleanup_on_error() {

    error "Setup failed."

    echo
    echo "Check the error above and re-run the script."
    echo

}

trap cleanup_on_error ERR


# ------------------------------------------------------------
# Detect current user
# ------------------------------------------------------------

if [[ -n "${SUDO_USER:-}" ]]; then

    ANSIBLE_USER="${SUDO_USER}"

else

    ANSIBLE_USER="$(id -un)"

fi


# ------------------------------------------------------------
# Validate username
# ------------------------------------------------------------

if [[ -z "${ANSIBLE_USER}" ]]; then

    error "Unable to determine the current user."

    exit 1

fi


# ------------------------------------------------------------
# Detect user information
# ------------------------------------------------------------

ANSIBLE_HOME="$(getent passwd "${ANSIBLE_USER}" | cut -d: -f6)"

ANSIBLE_UID="$(id -u "${ANSIBLE_USER}")"

ANSIBLE_GID="$(id -g "${ANSIBLE_USER}")"


if [[ -z "${ANSIBLE_HOME}" ]]; then

    error "Unable to determine home directory for user: ${ANSIBLE_USER}"

    exit 1

fi


# ------------------------------------------------------------
# Lab paths
# ------------------------------------------------------------

LAB_DIR="${ANSIBLE_HOME}/${LAB_NAME}"

SSH_DIR="${ANSIBLE_HOME}/.ssh"

SSH_KEY="${SSH_DIR}/ansible_lab_ed25519"


# ------------------------------------------------------------
# Sudo configuration
# ------------------------------------------------------------

if [[ "${EUID}" -eq 0 ]]; then

    SUDO=""

else

    SUDO="sudo"

fi


# ------------------------------------------------------------
# Header
# ------------------------------------------------------------

echo
echo "============================================================"
echo "       3-Node Ansible Lab Setup"
echo "============================================================"
echo
echo "Ansible User        : ${ANSIBLE_USER}"
echo "User UID            : ${ANSIBLE_UID}"
echo "User GID            : ${ANSIBLE_GID}"
echo "Home Directory      : ${ANSIBLE_HOME}"
echo "Lab Directory       : ${LAB_DIR}"
echo "Worker 1            : ${WORKER1}"
echo "Worker 2            : ${WORKER2}"
echo "Docker Network      : ${NETWORK_NAME}"
echo
echo "============================================================"
echo


# ------------------------------------------------------------
# Verify sudo access
# ------------------------------------------------------------

log "Checking sudo privileges..."

if [[ -n "${SUDO}" ]]; then

    if ! sudo -n true 2>/dev/null; then

        echo
        warn "This script requires sudo privileges."
        echo "You may be prompted for your sudo password."
        echo

        sudo -v

    fi

fi


# ------------------------------------------------------------
# Verify operating system
# ------------------------------------------------------------

log "Checking operating system..."

if [[ ! -f /etc/os-release ]]; then

    error "/etc/os-release not found."

    exit 1

fi

source /etc/os-release

echo "Detected OS: ${PRETTY_NAME}"

echo


# ------------------------------------------------------------
# Install required packages
# ------------------------------------------------------------

log "Installing required packages..."

${SUDO} dnf install -y \
    dnf-plugins-core \
    openssh-clients \
    openssh-server \
    python3 \
    python3-pip \
    git \
    curl \
    wget \
    ca-certificates


# ------------------------------------------------------------
# Install Docker
# ------------------------------------------------------------

log "Checking Docker installation..."

if ! command -v docker >/dev/null 2>&1; then

    log "Docker not found. Installing Docker..."

    ${SUDO} dnf config-manager \
        --add-repo \
        https://download.docker.com/linux/centos/docker-ce.repo

    ${SUDO} dnf install -y \
        docker-ce \
        docker-ce-cli \
        containerd.io \
        docker-buildx-plugin \
        docker-compose-plugin

else

    log "Docker is already installed."

fi


# ------------------------------------------------------------
# Enable Docker
# ------------------------------------------------------------

log "Starting Docker service..."

${SUDO} systemctl enable --now docker


# ------------------------------------------------------------
# Add current user to Docker group
# ------------------------------------------------------------

log "Configuring Docker permissions..."

if ! id -nG "${ANSIBLE_USER}" | grep -qw docker; then

    ${SUDO} usermod -aG docker "${ANSIBLE_USER}"

    warn "User ${ANSIBLE_USER} was added to the docker group."

    warn "The current shell may not have the new group membership."

fi


# ------------------------------------------------------------
# Select Docker command
# ------------------------------------------------------------

if docker info >/dev/null 2>&1; then

    DOCKER="docker"

else

    DOCKER="${SUDO} docker"

    log "Using sudo for Docker commands."

fi


# ------------------------------------------------------------
# Install Ansible
# ------------------------------------------------------------

log "Checking Ansible installation..."

if ! command -v ansible >/dev/null 2>&1; then

    log "Installing Ansible..."

    ${SUDO} dnf install -y ansible-core

else

    log "Ansible is already installed."

fi


# ------------------------------------------------------------
# Display versions
# ------------------------------------------------------------

echo

log "Installed versions:"

${DOCKER} --version

ansible --version | head -n 1

python3 --version

echo


# ------------------------------------------------------------
# Create lab directory
# ------------------------------------------------------------

log "Creating lab directory..."

mkdir -p "${LAB_DIR}"

mkdir -p "${LAB_DIR}/playbooks"

mkdir -p "${SSH_DIR}"

chmod 700 "${SSH_DIR}"


# ------------------------------------------------------------
# Generate Ansible SSH key
# ------------------------------------------------------------

log "Checking Ansible SSH key..."

if [[ ! -f "${SSH_KEY}" ]]; then

    log "Generating SSH key..."

    ssh-keygen \
        -t ed25519 \
        -f "${SSH_KEY}" \
        -N "" \
        -C "${ANSIBLE_USER}@ansible-lab"

else

    log "Ansible SSH key already exists."

fi


# ------------------------------------------------------------
# Create Docker network
# ------------------------------------------------------------

log "Creating Docker network..."

if ! ${DOCKER} network inspect "${NETWORK_NAME}" >/dev/null 2>&1; then

    ${DOCKER} network create \
        "${NETWORK_NAME}"

else

    log "Docker network already exists."

fi


# ------------------------------------------------------------
# Create Dockerfile
# ------------------------------------------------------------

log "Creating CentOS worker Dockerfile..."

cat > "${LAB_DIR}/Dockerfile" <<'EOF'

FROM quay.io/centos/centos:stream9

ENV container=docker

RUN dnf -y update && \
    dnf -y install \
        openssh-server \
        openssh-clients \
        sudo \
        python3 \
        python3-pip \
        procps-ng \
        iproute \
        hostname \
        passwd \
        vim-minimal \
        which && \
    dnf clean all && \
    rm -rf /var/cache/dnf

RUN mkdir -p /run/sshd

RUN ssh-keygen -A

RUN sed -i \
    's/^#PasswordAuthentication yes/PasswordAuthentication yes/' \
    /etc/ssh/sshd_config

RUN sed -i \
    's/^PasswordAuthentication no/PasswordAuthentication yes/' \
    /etc/ssh/sshd_config

RUN sed -i \
    's/^#PermitRootLogin prohibit-password/PermitRootLogin no/' \
    /etc/ssh/sshd_config

EXPOSE 22

CMD ["/usr/sbin/sshd", "-D", "-e"]

EOF


# ------------------------------------------------------------
# Build worker image
# ------------------------------------------------------------

log "Building CentOS worker image..."

${DOCKER} build \
    -t "${IMAGE_NAME}" \
    "${LAB_DIR}"


# ------------------------------------------------------------
# Remove existing containers
# ------------------------------------------------------------

log "Removing old containers..."

${DOCKER} rm -f \
    "${WORKER1}" \
    "${WORKER2}" \
    >/dev/null 2>&1 || true


# ------------------------------------------------------------
# Start Worker 1
# ------------------------------------------------------------

log "Creating ${WORKER1}..."

${DOCKER} run \
    -d \
    --name "${WORKER1}" \
    --hostname "${WORKER1}" \
    --network "${NETWORK_NAME}" \
    --restart unless-stopped \
    "${IMAGE_NAME}"


# ------------------------------------------------------------
# Start Worker 2
# ------------------------------------------------------------

log "Creating ${WORKER2}..."

${DOCKER} run \
    -d \
    --name "${WORKER2}" \
    --hostname "${WORKER2}" \
    --network "${NETWORK_NAME}" \
    --restart unless-stopped \
    "${IMAGE_NAME}"


# ------------------------------------------------------------
# Wait for containers
# ------------------------------------------------------------

log "Waiting for worker containers..."

sleep 5


# ------------------------------------------------------------
# Create same user inside containers
# ------------------------------------------------------------

log "Creating Ansible user '${ANSIBLE_USER}' inside worker containers..."

for WORKER in "${WORKER1}" "${WORKER2}"; do

    log "Configuring user '${ANSIBLE_USER}' on ${WORKER}..."

    # Create group with same GID
    ${DOCKER} exec \
        "${WORKER}" \
        bash -c "
            if ! getent group '${ANSIBLE_USER}' >/dev/null 2>&1; then
                groupadd -g '${ANSIBLE_GID}' '${ANSIBLE_USER}'
            fi
        "


    # Create user with same UID/GID
    ${DOCKER} exec \
        "${WORKER}" \
        bash -c "
            if ! id '${ANSIBLE_USER}' >/dev/null 2>&1; then
                useradd \
                    -u '${ANSIBLE_UID}' \
                    -g '${ANSIBLE_GID}' \
                    -m \
                    -s /bin/bash \
                    '${ANSIBLE_USER}'
            fi
        "


    # Configure passwordless sudo
    ${DOCKER} exec \
        "${WORKER}" \
        bash -c "
            echo '${ANSIBLE_USER} ALL=(ALL) NOPASSWD: ALL' \
                > /etc/sudoers.d/${ANSIBLE_USER}

            chmod 440 /etc/sudoers.d/${ANSIBLE_USER}
        "


    # Create SSH directory
    ${DOCKER} exec \
        "${WORKER}" \
        bash -c "
            mkdir -p /home/${ANSIBLE_USER}/.ssh

            chown \
                '${ANSIBLE_UID}:${ANSIBLE_GID}' \
                /home/${ANSIBLE_USER}/.ssh

            chmod 700 \
                /home/${ANSIBLE_USER}/.ssh
        "

done


# ------------------------------------------------------------
# Configure SSH authorized_keys
# ------------------------------------------------------------

log "Configuring SSH key authentication..."

PUBLIC_KEY="$(cat "${SSH_KEY}.pub")"


for WORKER in "${WORKER1}" "${WORKER2}"; do

    log "Installing SSH key on ${WORKER}..."

    ${DOCKER} exec \
        "${WORKER}" \
        bash -c \
        "echo '${PUBLIC_KEY}' \
        > /home/${ANSIBLE_USER}/.ssh/authorized_keys"


    ${DOCKER} exec \
        "${WORKER}" \
        bash -c \
        "chown \
        '${ANSIBLE_UID}:${ANSIBLE_GID}' \
        /home/${ANSIBLE_USER}/.ssh/authorized_keys"


    ${DOCKER} exec \
        "${WORKER}" \
        chmod 600 \
        "/home/${ANSIBLE_USER}/.ssh/authorized_keys"

done


# ------------------------------------------------------------
# Create Ansible configuration
# ------------------------------------------------------------

log "Creating Ansible configuration..."

cat > "${LAB_DIR}/ansible.cfg" <<EOF

[defaults]

inventory = ${LAB_DIR}/inventory

remote_user = ${ANSIBLE_USER}

private_key_file = ${SSH_KEY}

host_key_checking = False

retry_files_enabled = False

interpreter_python = auto_silent

deprecation_warnings = False

[ssh_connection]

pipelining = True

EOF


# ------------------------------------------------------------
# Create inventory
# ------------------------------------------------------------

log "Creating Ansible inventory..."

cat > "${LAB_DIR}/inventory" <<EOF

[workers]

worker1 ansible_host=${WORKER1}

worker2 ansible_host=${WORKER2}


[workers:vars]

ansible_user=${ANSIBLE_USER}

ansible_become=true

ansible_become_method=sudo

EOF


# ------------------------------------------------------------
# Create test playbook
# ------------------------------------------------------------

log "Creating test playbook..."

cat > "${LAB_DIR}/playbooks/test-lab.yml" <<EOF

---
- name: Test Ansible Lab
  hosts: workers
  become: true

  tasks:

    - name: Gather system information
      ansible.builtin.setup:

    - name: Display hostname
      ansible.builtin.debug:
        msg: "Hostname: {{ ansible_hostname }}"

    - name: Display Ansible user
      ansible.builtin.debug:
        msg: "Ansible User: ${ANSIBLE_USER}"

    - name: Display operating system
      ansible.builtin.debug:
        msg: "Operating System: {{ ansible_distribution }} {{ ansible_distribution_version }}"

    - name: Display user ID
      ansible.builtin.command:
        cmd: id ${ANSIBLE_USER}
      register: user_info
      changed_when: false

    - name: Show user information
      ansible.builtin.debug:
        var: user_info.stdout

    - name: Create Ansible lab test file
      ansible.builtin.file:
        path: /tmp/ansible-lab-test.txt
        state: touch
        mode: '0644'

    - name: Write test message
      ansible.builtin.copy:
        content: |
          This file was created by Ansible.

          Managed node: {{ ansible_hostname }}

          Ansible User: ${ANSIBLE_USER}

          Distribution: {{ ansible_distribution }}

          Version: {{ ansible_distribution_version }}
        dest: /tmp/ansible-lab-test.txt
        mode: '0644'

EOF


# ------------------------------------------------------------
# Set ownership
# ------------------------------------------------------------

log "Setting lab directory ownership..."

${SUDO} chown \
    -R "${ANSIBLE_USER}:${ANSIBLE_USER}" \
    "${LAB_DIR}"


# ------------------------------------------------------------
# Test Ansible connectivity
# ------------------------------------------------------------

echo

log "Testing Ansible connectivity..."

cd "${LAB_DIR}"

ansible workers -m ping


# ------------------------------------------------------------
# Run test playbook
# ------------------------------------------------------------

echo

log "Running test playbook..."

ansible-playbook \
    "${LAB_DIR}/playbooks/test-lab.yml"


# ------------------------------------------------------------
# Final output
# ------------------------------------------------------------

echo

echo "============================================================"
echo -e "${GREEN}      ANSIBLE LAB SETUP COMPLETED SUCCESSFULLY${NC}"
echo "============================================================"
echo

echo "Control Node:"
echo "  VMware CentOS VM"

echo

echo "Ansible User:"
echo "  ${ANSIBLE_USER}"

echo

echo "User UID:"
echo "  ${ANSIBLE_UID}"

echo

echo "User GID:"
echo "  ${ANSIBLE_GID}"

echo

echo "Lab Directory:"
echo "  ${LAB_DIR}"

echo

echo "Worker Nodes:"
echo "  ${WORKER1}"
echo "  ${WORKER2}"

echo

echo "Docker Network:"
echo "  ${NETWORK_NAME}"

echo

echo "SSH Key:"
echo "  ${SSH_KEY}"

echo

echo "Ansible Inventory:"
echo "  ${LAB_DIR}/inventory"

echo

echo "Ansible Configuration:"
echo "  ${LAB_DIR}/ansible.cfg"

echo

echo "Test Playbook:"
echo "  ${LAB_DIR}/playbooks/test-lab.yml"

echo

echo "============================================================"
echo "Useful Commands"
echo "============================================================"

echo

echo "cd ${LAB_DIR}"

echo

echo "Test connectivity:"
echo "ansible workers -m ping"

echo

echo "Check hostnames:"
echo "ansible workers -a 'hostname'"

echo

echo "Check current Ansible user:"
echo "ansible workers -a 'whoami'"

echo

echo "Check user ID:"
echo "ansible workers -a 'id ${ANSIBLE_USER}'"

echo

echo "Check OS:"
echo "ansible workers -a 'cat /etc/redhat-release'"

echo

echo "Run playbook:"
echo "ansible-playbook playbooks/test-lab.yml"

echo

echo "List containers:"
echo "${DOCKER} ps"

echo

echo "============================================================"
```
