# 3-Node Ansible Lab with Docker

A portable Ansible practice environment that creates a 3-node lab on a single CentOS Stream 9 virtual machine.

The lab is designed to run on a VMware-based CentOS VM and does not depend on a specific laptop, hostname, username, or IP address.

## Architecture

```text
                    VMware
                      │
                      ▼
             ┌─────────────────┐
             │ CentOS Stream 9 │
             │   Control Node  │
             │                 │
             │ Ansible         │
             │ Docker Engine   │
             └────────┬────────┘
                      │
              Docker Network
             ansible-lab-net
                 │       │
          ┌──────┘       └──────┐
          ▼                     ▼
   ┌─────────────┐       ┌─────────────┐
   │   worker1   │       │   worker2   │
   │ CentOS 9    │       │ CentOS 9    │
   │ SSH         │       │ SSH         │
   │ Python      │       │ Python      │
   └─────────────┘       └─────────────┘
```

## Features

* Uses the current Linux user automatically.
* Requires only sudo privileges.
* Installs Ansible automatically.
* Installs Docker Engine when required.
* Creates a dedicated Docker network.
* Creates two CentOS Stream 9 worker containers.
* Creates the current user inside both workers.
* Configures passwordless sudo for the Ansible user.
* Generates a dedicated Ed25519 SSH key.
* Configures SSH public-key authentication.
* Dynamically discovers worker IP addresses.
* Generates the Ansible inventory automatically.
* Tests SSH connectivity.
* Tests Ansible connectivity.
* Creates and runs an Ansible test playbook.
* Can safely be run again after the initial setup.

## Requirements

The host machine should have:

* CentOS Stream 9
* sudo privileges
* Internet connectivity
* VMware or another virtualization platform

The script should be run as a normal user with sudo access.

Do **not** run the script as root.

## Installation

Clone the repository:

```bash
git clone <YOUR_GITHUB_REPOSITORY_URL>
cd ansible-3-node-docker-lab
```

Make the script executable:

```bash
chmod +x setup-ansible-lab.sh
```

Validate the Bash syntax:

```bash
bash -n setup-ansible-lab.sh
```

No output means the syntax check passed.

Run the setup:

```bash
./setup-ansible-lab.sh
```

The script automatically uses the currently logged-in user as the Ansible user.

For example, if the current user is:

```text
devops
```

then `devops` will be configured as the Ansible user on both worker containers.

## Verify the Lab

Check the containers:

```bash
sudo docker ps
```

You should see:

```text
worker1
worker2
```

Check the Docker network:

```bash
sudo docker network inspect ansible-lab-net
```

Check the generated inventory:

```bash
cat ~/ansible-lab/inventory
```

## Test Ansible

Run the Ansible ping module:

```bash
ansible -i ~/ansible-lab/inventory workers -m ping
```

Expected result:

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

Run the test playbook:

```bash
ansible-playbook \
    -i ~/ansible-lab/inventory \
    ~/ansible-lab/test-lab.yml
```

## SSH Key

The script creates a dedicated SSH key:

```text
~/.ssh/ansible_lab_ed25519
~/.ssh/ansible_lab_ed25519.pub
```

These files are intentionally excluded from Git using `.gitignore`.

Never commit your private SSH key to GitHub.

## Generated Files

The script creates the following directory:

```text
~/ansible-lab/
├── inventory
├── test-lab.yml
```

This directory is generated automatically and is excluded from Git.

## Repository Structure

The GitHub repository contains only the files required to reproduce the lab:

```text
ansible-3-node-docker-lab/
├── setup-ansible-lab.sh
├── README.md
└── .gitignore
```

Generated files and credentials are intentionally excluded.

## Re-running the Script

The script is designed to be re-runnable.

Simply execute:

```bash
./setup-ansible-lab.sh
```

Existing Docker containers, the Docker network, and the SSH key are reused where possible.

## Cleanup

To remove the lab containers:

```bash
sudo docker rm -f worker1 worker2
```

Remove the Docker network:

```bash
sudo docker network rm ansible-lab-net
```

Remove the generated Ansible lab:

```bash
rm -rf ~/ansible-lab
```

The dedicated SSH key can also be removed if required:

```bash
rm -f ~/.ssh/ansible_lab_ed25519
rm -f ~/.ssh/ansible_lab_ed25519.pub
```

## Learning Objectives

This lab can be used to practice:

* Ansible inventory management
* SSH-based Ansible connectivity
* Ansible ad-hoc commands
* Ansible modules
* Ansible playbooks
* Privilege escalation with `become`
* Variables
* Handlers
* Templates
* Roles
* Package management
* Service management
* Linux configuration management
* Docker networking
* Container-based infrastructure labs

## Security Notes

This is a local learning environment.

The lab uses:

```text
NOPASSWD sudo
```

for the Ansible user inside the disposable worker containers.

SSH host-key checking is disabled for the lab because the worker IP addresses are dynamically assigned and the containers are disposable.

Do not copy these security settings directly into production environments without evaluating the security implications.

## License

This project is intended for learning, experimentation, and Ansible practice.

```
```
