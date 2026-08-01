#!/usr/bin/env bash

# ============================================================
# 3-Node Ansible Lab
#
# Architecture:
#
#   VMware CentOS Stream 9 VM
#   │
#   └── Current Linux User
#       │
#       └── Ansible Control Node
#           │
#           └── Docker Network
#               ├── worker1 - CentOS Stream 9
#               └── worker2 - CentOS Stream 9
#
# Requirements:
#   - CentOS Stream 9 host
#   - User with sudo privileges
#   - Internet connectivity
#
# The current Linux user is automatically used as the
# Ansible user on both worker containers.
#
# ============================================================

set -Eeuo pipefail

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

ANSIBLE_USER="${USER}"
HOME_DIR="${HOME}"

LAB_DIR="${HOME_DIR}/ansible-lab"

WORKER1="worker1"
WORKER2="worker2"

DOCKER_NETWORK="ansible-lab-net"

CENTOS_IMAGE="quay.io/centos/centos:stream9"

SSH_DIR="${HOME_DIR}/.ssh"
SSH_PRIVATE_KEY="${SSH_DIR}/ansible_lab_ed25519"
SSH_PUBLIC_KEY="${SSH_PRIVATE_KEY}.pub"

INVENTORY_FILE="${LAB_DIR}/inventory"
TEST_PLAYBOOK="${LAB_DIR}/test-lab.yml"

SUDO="sudo"


# ------------------------------------------------------------
# Logging
# ------------------------------------------------------------

log() {
    echo "[INFO] $*"
}

warn() {
    echo "[WARNING] $*" >&2
}

error() {
    echo "[ERROR] $*" >&2
}


# ------------------------------------------------------------
# Error handling
# ------------------------------------------------------------

on_error() {
    error "Setup failed."
    echo
    echo "Check the error above and re-run the script."
}

trap on_error ERR


# ------------------------------------------------------------
# Banner
# ------------------------------------------------------------

echo
echo "============================================================"
echo "          3-NODE ANSIBLE LAB SETUP"
echo "============================================================"
echo
echo "Ansible User        : ${ANSIBLE_USER}"
echo "Home Directory      : ${HOME_DIR}"
echo "Lab Directory       : ${LAB_DIR}"
echo "Worker 1            : ${WORKER1}"
echo "Worker 2            : ${WORKER2}"
echo "Docker Network      : ${DOCKER_NETWORK}"
echo
echo "============================================================"
echo


# ------------------------------------------------------------
# Validate execution user
# ------------------------------------------------------------

if [[ "${ANSIBLE_USER}" == "root" ]]; then
    error "Do not run this script as root."
    error "Run it as a normal user with sudo privileges."
    exit 1
fi


# ------------------------------------------------------------
# Check sudo
# ------------------------------------------------------------

log "Checking sudo privileges..."

${SUDO} -v


# ------------------------------------------------------------
# Check OS
# ------------------------------------------------------------

log "Checking operating system..."

if [[ ! -f /etc/os-release ]]; then
    error "Cannot determine operating system."
    exit 1
fi

source /etc/os-release

echo "Detected OS: ${PRETTY_NAME}"


# ------------------------------------------------------------
# Install host dependencies
# ------------------------------------------------------------

log "Installing required host packages..."

${SUDO} dnf install -y \
    dnf-plugins-core \
    openssh-clients \
    openssh-server \
    python3 \
    python3-pip \
    git \
    wget \
    ca-certificates \
    curl


# ------------------------------------------------------------
# Install Ansible
# ------------------------------------------------------------

log "Checking Ansible installation..."

if ! command -v ansible >/dev/null 2>&1; then

    log "Installing Ansible..."

    ${SUDO} dnf install -y ansible-core

fi


if ! command -v ansible >/dev/null 2>&1; then
    error "Ansible installation failed."
    exit 1
fi

log "Ansible version:"
ansible --version | head -1


# ------------------------------------------------------------
# Docker / Podman detection
# ------------------------------------------------------------

log "Checking container runtime..."

#
# If podman-docker exists, /usr/bin/docker may point to Podman.
# This lab requires real Docker Engine because we depend on
# Docker networking and the Docker daemon.
#

if rpm -q podman-docker >/dev/null 2>&1; then

    if ! systemctl list-unit-files 2>/dev/null |
        grep -q '^docker.service'; then

        warn "podman-docker compatibility package detected."
        warn "Removing podman-docker before installing Docker Engine."

        ${SUDO} dnf remove -y podman-docker

    fi

fi


# ------------------------------------------------------------
# Install Docker Engine
# ------------------------------------------------------------

if ! systemctl list-unit-files 2>/dev/null |
    grep -q '^docker.service'; then

    log "Docker Engine not installed."

    log "Adding Docker CE repository..."

    ${SUDO} dnf config-manager \
        --add-repo \
        https://download.docker.com/linux/centos/docker-ce.repo

    log "Installing Docker Engine..."

    ${SUDO} dnf install -y \
        docker-ce \
        docker-ce-cli \
        containerd.io \
        docker-buildx-plugin \
        docker-compose-plugin

else

    log "Docker Engine already installed."

fi


# ------------------------------------------------------------
# Start Docker
# ------------------------------------------------------------

log "Starting Docker service..."

${SUDO} systemctl enable --now docker


if ! ${SUDO} systemctl is-active --quiet docker; then
    error "Docker service is not running."
    exit 1
fi

log "Docker service is running."


# ------------------------------------------------------------
# Configure Docker group
# ------------------------------------------------------------

log "Configuring Docker permissions..."

if ! getent group docker >/dev/null 2>&1; then
    ${SUDO} groupadd docker
fi

if ! id -nG "${ANSIBLE_USER}" | grep -qw docker; then

    ${SUDO} usermod -aG docker "${ANSIBLE_USER}"

    warn "${ANSIBLE_USER} was added to the docker group."
    warn "This script will continue using sudo docker commands."

fi


# ------------------------------------------------------------
# Verify Docker
# ------------------------------------------------------------

log "Testing Docker..."

${SUDO} docker version >/dev/null

log "Docker is working."


# ------------------------------------------------------------
# Create lab directories
# ------------------------------------------------------------

log "Creating lab directories..."

mkdir -p "${LAB_DIR}"

chown -R \
    "${ANSIBLE_USER}:${ANSIBLE_USER}" \
    "${LAB_DIR}"


# ------------------------------------------------------------
# Configure SSH key
# ------------------------------------------------------------

log "Configuring Ansible SSH key..."

mkdir -p "${SSH_DIR}"

chmod 700 "${SSH_DIR}"


if [[ ! -f "${SSH_PRIVATE_KEY}" ]]; then

    log "Generating dedicated Ansible lab SSH key..."

    ssh-keygen \
        -t ed25519 \
        -f "${SSH_PRIVATE_KEY}" \
        -N "" \
        -C "${ANSIBLE_USER}@ansible-lab"

else

    log "Ansible lab SSH key already exists."

fi


chmod 600 "${SSH_PRIVATE_KEY}"
chmod 644 "${SSH_PUBLIC_KEY}"


# ------------------------------------------------------------
# Create Docker network
# ------------------------------------------------------------

log "Checking Docker network..."

if ! ${SUDO} docker network inspect \
    "${DOCKER_NETWORK}" >/dev/null 2>&1; then

    log "Creating Docker network ${DOCKER_NETWORK}..."

    ${SUDO} docker network create \
        "${DOCKER_NETWORK}"

else

    log "Docker network already exists."

fi


# ------------------------------------------------------------
# Pull CentOS image
# ------------------------------------------------------------

log "Checking CentOS Stream 9 image..."

if ! ${SUDO} docker image inspect \
    "${CENTOS_IMAGE}" >/dev/null 2>&1; then

    log "Pulling ${CENTOS_IMAGE}..."

    ${SUDO} docker pull "${CENTOS_IMAGE}"

else

    log "CentOS Stream 9 image already exists."

fi


# ------------------------------------------------------------
# Create worker containers
# ------------------------------------------------------------

create_worker() {

    local WORKER="$1"

    if ${SUDO} docker container inspect \
        "${WORKER}" >/dev/null 2>&1; then

        log "${WORKER} already exists."

        if [[ "$(
            ${SUDO} docker inspect \
                -f '{{.State.Running}}' \
                "${WORKER}"
        )" != "true" ]]; then

            log "Starting ${WORKER}..."

            ${SUDO} docker start \
                "${WORKER}" >/dev/null

        fi

        return 0
    fi


    log "Creating ${WORKER}..."

    ${SUDO} docker run \
        -d \
        --name "${WORKER}" \
        --hostname "${WORKER}" \
        --network "${DOCKER_NETWORK}" \
        "${CENTOS_IMAGE}" \
        /bin/bash -c '
            while true; do
                sleep 3600
            done
        ' >/dev/null
}


create_worker "${WORKER1}"
create_worker "${WORKER2}"


# ------------------------------------------------------------
# Verify workers are running
# ------------------------------------------------------------

log "Checking worker containers..."

for WORKER in "${WORKER1}" "${WORKER2}"; do

    if [[ "$(
        ${SUDO} docker inspect \
            -f '{{.State.Running}}' \
            "${WORKER}"
    )" != "true" ]]; then

        error "${WORKER} is not running."
        exit 1

    fi

done


# ------------------------------------------------------------
# Install worker packages
# ------------------------------------------------------------

log "Installing packages inside worker containers..."

for WORKER in "${WORKER1}" "${WORKER2}"; do

    log "Configuring ${WORKER}..."

    ${SUDO} docker exec "${WORKER}" \
        dnf install -y \
        openssh-server \
        python3 \
        sudo \
        >/dev/null

    ${SUDO} docker exec "${WORKER}" \
        ssh-keygen -A

    ${SUDO} docker exec "${WORKER}" \
        mkdir -p /run/sshd

done


# ------------------------------------------------------------
# Create Ansible user
# ------------------------------------------------------------

log "Creating Ansible user inside workers..."

for WORKER in "${WORKER1}" "${WORKER2}"; do

    if ! ${SUDO} docker exec "${WORKER}" \
        id "${ANSIBLE_USER}" >/dev/null 2>&1; then

        log "Creating ${ANSIBLE_USER} on ${WORKER}..."

        ${SUDO} docker exec "${WORKER}" \
            useradd \
            -m \
            -s /bin/bash \
            "${ANSIBLE_USER}"

    fi


    ${SUDO} docker exec "${WORKER}" \
        sh -c \
        "echo '${ANSIBLE_USER} ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/${ANSIBLE_USER}"

    ${SUDO} docker exec "${WORKER}" \
        chmod 440 \
        "/etc/sudoers.d/${ANSIBLE_USER}"

done


# ------------------------------------------------------------
# Install SSH public key
# ------------------------------------------------------------

log "Installing SSH public key..."

PUBLIC_KEY="$(cat "${SSH_PUBLIC_KEY}")"

for WORKER in "${WORKER1}" "${WORKER2}"; do

    ${SUDO} docker exec "${WORKER}" \
        mkdir -p "/home/${ANSIBLE_USER}/.ssh"

    ${SUDO} docker exec "${WORKER}" \
        sh -c \
        "printf '%s\n' '${PUBLIC_KEY}' > /home/${ANSIBLE_USER}/.ssh/authorized_keys"

    ${SUDO} docker exec "${WORKER}" \
        chown -R \
        "${ANSIBLE_USER}:${ANSIBLE_USER}" \
        "/home/${ANSIBLE_USER}/.ssh"

    ${SUDO} docker exec "${WORKER}" \
        chmod 700 \
        "/home/${ANSIBLE_USER}/.ssh"

    ${SUDO} docker exec "${WORKER}" \
        chmod 600 \
        "/home/${ANSIBLE_USER}/.ssh/authorized_keys"

done


# ------------------------------------------------------------
# Configure SSH daemon
# ------------------------------------------------------------

log "Configuring SSH daemon..."

for WORKER in "${WORKER1}" "${WORKER2}"; do

    ${SUDO} docker exec "${WORKER}" \
        sh -c '
cat > /etc/ssh/sshd_config.d/ansible-lab.conf <<EOF
PubkeyAuthentication yes
PasswordAuthentication no
PermitRootLogin no
UsePAM yes
EOF
'

done


# ------------------------------------------------------------
# Validate and start SSH daemon
# ------------------------------------------------------------

log "Starting SSH services..."

for WORKER in "${WORKER1}" "${WORKER2}"; do

    log "Validating SSH configuration on ${WORKER}..."

    ${SUDO} docker exec \
        "${WORKER}" \
        /usr/sbin/sshd -t


    log "Starting SSH daemon on ${WORKER}..."

    ${SUDO} docker exec \
        "${WORKER}" \
        /usr/sbin/sshd

done


# ------------------------------------------------------------
# Discover worker IP addresses
# ------------------------------------------------------------

log "Discovering worker IP addresses..."

WORKER1_IP="$(
    ${SUDO} docker inspect \
        -f "{{(index .NetworkSettings.Networks \"${DOCKER_NETWORK}\").IPAddress}}" \
        "${WORKER1}"
)"

WORKER2_IP="$(
    ${SUDO} docker inspect \
        -f "{{(index .NetworkSettings.Networks \"${DOCKER_NETWORK}\").IPAddress}}" \
        "${WORKER2}"
)"


if [[ -z "${WORKER1_IP}" || -z "${WORKER2_IP}" ]]; then
    error "Unable to determine worker IP addresses."
    exit 1
fi


log "${WORKER1}: ${WORKER1_IP}"
log "${WORKER2}: ${WORKER2_IP}"


# ------------------------------------------------------------
# Generate Ansible inventory
# ------------------------------------------------------------

log "Generating Ansible inventory..."

cat > "${INVENTORY_FILE}" <<EOF
[workers]

${WORKER1} ansible_host=${WORKER1_IP}
${WORKER2} ansible_host=${WORKER2_IP}

[workers:vars]

ansible_user=${ANSIBLE_USER}
ansible_become=true
ansible_become_method=sudo
ansible_ssh_private_key_file=${SSH_PRIVATE_KEY}
ansible_ssh_common_args='-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null'
EOF


chmod 600 "${INVENTORY_FILE}"

chown \
    "${ANSIBLE_USER}:${ANSIBLE_USER}" \
    "${INVENTORY_FILE}"


# ------------------------------------------------------------
# Test SSH
#
# Do not use hostname, ps, pgrep, etc.
# Minimal CentOS images may not contain them.
# The "id" command is sufficient to verify authentication.
# ------------------------------------------------------------

log "Testing SSH connectivity..."

for WORKER_IP in "${WORKER1_IP}" "${WORKER2_IP}"; do

    log "Testing ${ANSIBLE_USER}@${WORKER_IP}..."

    ssh \
        -i "${SSH_PRIVATE_KEY}" \
        -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o ConnectTimeout=10 \
        "${ANSIBLE_USER}@${WORKER_IP}" \
        "id"

done


# ------------------------------------------------------------
# Test Ansible
# ------------------------------------------------------------

log "Testing Ansible connectivity..."

ansible \
    -i "${INVENTORY_FILE}" \
    workers \
    -m ping


# ------------------------------------------------------------
# Create test playbook
# ------------------------------------------------------------

log "Creating Ansible test playbook..."

cat > "${TEST_PLAYBOOK}" <<EOF
---
- name: Test Ansible 3-Node Lab
  hosts: workers
  become: true

  tasks:

    - name: Verify worker identity
      ansible.builtin.command:
        cmd: id
      register: identity_output
      changed_when: false

    - name: Display worker identity
      ansible.builtin.debug:
        msg: "{{ identity_output.stdout }}"

    - name: Verify Python
      ansible.builtin.command:
        cmd: python3 --version
      register: python_output
      changed_when: false

    - name: Display Python version
      ansible.builtin.debug:
        msg: "{{ python_output.stdout }}"
EOF


chown \
    "${ANSIBLE_USER}:${ANSIBLE_USER}" \
    "${TEST_PLAYBOOK}"


# ------------------------------------------------------------
# Run test playbook
# ------------------------------------------------------------

log "Running Ansible test playbook..."

ansible-playbook \
    -i "${INVENTORY_FILE}" \
    "${TEST_PLAYBOOK}"


# ------------------------------------------------------------
# Final summary
# ------------------------------------------------------------

trap - ERR

echo
echo "============================================================"
echo "       ANSIBLE LAB SETUP COMPLETED SUCCESSFULLY"
echo "============================================================"
echo
echo "CONTROL NODE"
echo "------------"
echo "User       : ${ANSIBLE_USER}"
echo "Home       : ${HOME_DIR}"
echo
echo "WORKERS"
echo "-------"
echo "${WORKER1} : ${WORKER1_IP}"
echo "${WORKER2} : ${WORKER2_IP}"
echo
echo "NETWORK"
echo "-------"
echo "${DOCKER_NETWORK}"
echo
echo "SSH KEY"
echo "-------"
echo "${SSH_PRIVATE_KEY}"
echo
echo "INVENTORY"
echo "---------"
echo "${INVENTORY_FILE}"
echo
echo "TEST PLAYBOOK"
echo "-------------"
echo "${TEST_PLAYBOOK}"
echo
echo "USEFUL COMMANDS"
echo "---------------"
echo
echo "ansible -i ${INVENTORY_FILE} workers -m ping"
echo
echo "ansible-playbook -i ${INVENTORY_FILE} ${TEST_PLAYBOOK}"
echo
echo "sudo docker ps"
echo
echo "============================================================"
echo

exit 0
```
