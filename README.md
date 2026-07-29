# Ansible 3-Node Lab on CentOS Using Docker

This project creates a portable 3-node Ansible lab environment on a CentOS/RHEL-compatible virtual machine running on VMware.

The VMware CentOS VM acts as the Ansible Control Node, while two CentOS Stream 9 Docker containers act as Ansible Managed Nodes.

The Linux user who runs the setup script is automatically used as the Ansible user on the control node and is also created inside both managed-node containers.

---

## Architecture

```text
                         VMware
                            |
                   +--------v---------+
                   |   CentOS VM      |
                   |                  |
                   |  <current user>  |
                   |                  |
                   | Ansible Control  |
                   |      Node        |
                   |                  |
                   |  Docker Engine   |
                   +--------+---------+
                            |
                      Docker Network
                      ansible-lab-net
                            |
                 +----------+----------+
                 |                     |
          +------v------+       +------v------+
          |   worker1   |       |   worker2   |
          |             |       |             |
          | CentOS      |       | CentOS      |
          | Stream 9    |       | Stream 9    |
          |             |       |             |
          | SSH Server  |       | SSH Server  |
          |             |       |             |
          | <same user> |       | <same user> |
          +-------------+       +-------------+
```

---

## Example

If the setup script is executed by:

```text
nawab
```

The resulting architecture is:

```text
VMware CentOS VM
|
└── nawab
    |
    ├── Ansible Control Node
    |
    ├── worker1
    |   └── nawab
    |
    └── worker2
        └── nawab
```

The same username is used throughout the lab.

The user's UID and GID are also preserved inside both Docker containers.

---

# Components

| Node             | Purpose              | Platform                         |
| ---------------- | -------------------- | -------------------------------- |
| VMware CentOS VM | Ansible Control Node | CentOS/RHEL-compatible           |
| worker1          | Ansible Managed Node | CentOS Stream 9 Docker Container |
| worker2          | Ansible Managed Node | CentOS Stream 9 Docker Container |

---

# Features

The setup script automatically:

* Detects the current Linux user.
* Detects the user's UID and GID.
* Detects the user's home directory.
* Uses the current user as the Ansible control-node user.
* Creates the same user inside both worker containers.
* Preserves the user's UID and GID inside the containers.
* Installs Docker if required.
* Enables and starts Docker.
* Adds the current user to the Docker group.
* Installs Ansible.
* Creates a dedicated Docker network.
* Builds a CentOS Stream 9 worker image.
* Creates two CentOS worker containers.
* Configures SSH on both worker containers.
* Generates an SSH key for Ansible.
* Configures SSH key-based authentication.
* Creates the Ansible inventory automatically.
* Creates the Ansible configuration automatically.
* Creates a test Ansible playbook.
* Tests connectivity using the Ansible `ping` module.
* Runs a test playbook automatically.

The setup does not depend on:

* A hard-coded username
* A hard-coded home directory
* The VMware VM IP address
* Docker container IP addresses

Docker container names are used for communication between the Ansible control node and managed nodes.

---

# Prerequisites

The following are required:

* VMware Workstation, VMware Fusion, or VMware ESXi
* CentOS Stream 9 or compatible RHEL 9-based VM
* Internet connectivity
* A Linux user with `sudo` privileges
* Minimum 2 GB RAM recommended
* Minimum 10 GB free disk space

The user running the script must have sudo privileges.

---

# Installation

Clone the repository:

```bash
git clone <YOUR_GITHUB_REPOSITORY_URL>
```

Change to the repository directory:

```bash
cd ansible-3-node-docker-lab
```

Make the setup script executable:

```bash
chmod +x setup-ansible-lab.sh
```

Run the setup script:

```bash
./setup-ansible-lab.sh
```

The script may request the user's sudo password during installation.

---

# What Happens During Setup

The script automatically detects the user running the setup.

For example:

```text
Current User: nawab
UID: 1000
GID: 1000
Home: /home/nawab
```

The lab directory is created at:

```text
/home/nawab/ansible-lab
```

The control node is the VMware CentOS VM.

The managed nodes are:

```text
worker1
worker2
```

The same user is created inside both worker containers.

---

# User Mapping

The setup uses the same username across the entire lab.

For example:

```text
Host:
  User = nawab
  UID  = 1000
  GID  = 1000

worker1:
  User = nawab
  UID  = 1000
  GID  = 1000

worker2:
  User = nawab
  UID  = 1000
  GID  = 1000
```

This means Ansible connects to the managed nodes as:

```text
nawab
```

Ansible does not use a hard-coded `ansible` user.

---

# SSH Authentication

The setup script automatically generates an Ed25519 SSH key:

```text
~/.ssh/ansible_lab_ed25519
```

The public key is installed into:

```text
/home/<current-user>/.ssh/authorized_keys
```

on both worker containers.

Ansible then connects using SSH key-based authentication.

Password-based SSH authentication is not required for Ansible operations.

---

# Resulting Lab Structure

After successful execution, the following structure is created:

```text
/home/<user>/
├── .ssh/
│   └── ansible_lab_ed25519
│
└── ansible-lab/
    ├── Dockerfile
    ├── ansible.cfg
    ├── inventory
    └── playbooks/
        └── test-lab.yml
```

---

# Verify Ansible Connectivity

Change to the lab directory:

```bash
cd ~/ansible-lab
```

Test connectivity:

```bash
ansible workers -m ping
```

Expected:

```text
worker1 | SUCCESS => {
    "changed": false,
    "ping": "pong"
}

worker2 | SUCCESS => {
    "changed": false,
    "ping": "pong"
}
```

---

# Check the Ansible User

Run:

```bash
ansible workers -a "whoami"
```

Expected:

```text
worker1 | CHANGED | rc=0 >>
nawab

worker2 | CHANGED | rc=0 >>
nawab
```

Replace `nawab` with the username that runs the setup script.

---

# Check User ID

Run:

```bash
ansible workers -a "id"
```

The UID and GID should match the user on the VMware host.

For example:

```text
uid=1000(nawab) gid=1000(nawab)
```

---

# Test Hostnames

Run:

```bash
ansible workers -a "hostname"
```

Expected:

```text
worker1 | CHANGED | rc=0 >>
worker1

worker2 | CHANGED | rc=0 >>
worker2
```

---

# Check Operating System

Run:

```bash
ansible workers -a "cat /etc/redhat-release"
```

This should return the CentOS Stream 9 version running inside each container.

---

# Run the Test Playbook

Run:

```bash
ansible-playbook playbooks/test-lab.yml
```

The playbook:

* Gathers system information.
* Displays the hostname.
* Displays the Ansible username.
* Displays the operating system.
* Displays the user's UID/GID.
* Creates a test file.
* Writes Ansible-generated information into the test file.

Check the file:

```bash
ansible workers -a "cat /tmp/ansible-lab-test.txt"
```

---

# Check Docker Containers

List running containers:

```bash
docker ps
```

Expected containers:

```text
worker1
worker2
```

Check all containers:

```bash
docker ps -a
```

Check the Docker network:

```bash
docker network inspect ansible-lab-net
```

---

# Useful Ansible Commands

Test all workers:

```bash
ansible workers -m ping
```

Check the current user:

```bash
ansible workers -a "whoami"
```

Check UID/GID:

```bash
ansible workers -a "id"
```

Check hostnames:

```bash
ansible workers -a "hostname"
```

Check OS:

```bash
ansible workers -a "cat /etc/redhat-release"
```

Check disk usage:

```bash
ansible workers -a "df -h"
```

Check memory:

```bash
ansible workers -a "free -m"
```

Gather Ansible facts:

```bash
ansible workers -m setup
```

Run a playbook:

```bash
ansible-playbook playbooks/test-lab.yml
```

---

# Lab Architecture Details

The Ansible control node runs directly on the VMware CentOS VM.

The managed nodes run as Docker containers on:

```text
ansible-lab-net
```

Ansible connects to the containers using their Docker DNS names:

```text
worker1
worker2
```

This avoids hard-coding Docker container IP addresses.

The containers have:

* SSH server
* Python 3
* Sudo
* Ansible-managed user
* SSH public key authentication

The dynamically detected host user is created inside both containers.

The same UID and GID are used to maintain consistency between the host and containers.

The user is also configured with passwordless sudo inside the containers for Ansible privilege escalation.

---

# Security Considerations

This project is intended for a local learning and testing environment.

The Docker containers should not be exposed directly to the public Internet.

The SSH private key generated by the script should never be committed to GitHub.

Never commit:

```text
~/.ssh/ansible_lab_ed25519
```

or:

```text
~/.ssh/ansible_lab_ed25519.pub
```

The `.gitignore` file included in this repository prevents accidental commits of these files.

---

# Troubleshooting

## Docker Permission Denied

If you see:

```text
permission denied while trying to connect to the Docker daemon
```

The setup script automatically adds your user to the Docker group.

Log out and log back in, or run:

```bash
newgrp docker
```

Then test:

```bash
docker ps
```

---

## Check Worker Containers

Run:

```bash
docker ps -a
```

Check worker1 logs:

```bash
docker logs worker1
```

Check worker2 logs:

```bash
docker logs worker2
```

---

## Test SSH Manually

Replace `<user>` with the user who executed the setup script.

```bash
ssh -i ~/.ssh/ansible_lab_ed25519 <user>@worker1
```

For worker2:

```bash
ssh -i ~/.ssh/ansible_lab_ed25519 <user>@worker2
```

---

## Check Ansible Configuration

Run:

```bash
ansible --version
```

Then:

```bash
ansible-inventory --graph
```

Expected:

```text
@all:
  |--@ungrouped:
  |--@workers:
  |  |--worker1
  |  |--worker2
```

---

# Future Improvements

Potential improvements include:

* Add a dedicated `cleanup.sh` script.
* Add multiple Ansible playbooks.
* Add Ansible roles.
* Add Ansible Vault.
* Add Docker Compose support.
* Add Molecule testing.
* Add GitHub Actions CI.
* Add additional CentOS/RHEL worker nodes.
* Add a private Docker registry.
* Add monitoring.
* Add Jenkins or GitLab CI.
* Add Kubernetes-related Ansible exercises.

---

# Author

Created as a local Ansible learning and practice lab.

## License

This project is provided for educational and lab purposes.

```
```
