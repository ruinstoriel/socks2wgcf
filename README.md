# socks2wgcf

**socks2wgcf** is a Terraform project that automates the deployment of a proxy server on Proxmox VE. It sets up a **Dante SOCKS5 server** and routes its traffic through a **WireGuard** tunnel.

This is useful for creating a dedicated proxy gateway that tunnels specific traffic through a VPN, managed entirely as code.

## Features

- **Automated Deployment**: Uses Terraform and Cloud-init to provision the VM from scratch on Proxmox.
- **SOCKS5 Proxy**: Pre-configured Dante server listening on port 1080.
- **WireGuard Integration**: Pre-configured WireGuard interface (`wgcf`) for secure tunneling.
- **Customizable**: Easy-to-adjust resource allocation (CPU/RAM) and network settings.

## Prerequisites

- **Proxmox VE**: A running Proxmox cluster or single node.
- **Terraform**: Installed on your local machine.
- **Cloud-init Image**: A standard cloud-init enabled Ubuntu/Debian image imported into Proxmox.

## Setup & Usage

1.  **Clone the Repository**
    ```bash
    git clone https://github.com/ruinstoriel/socks2wgcf.git
    cd socks2wgcf
    ```

2.  **Configure Credentials**
    Copy the example configuration file and edit it with your Proxmox credentials and environment details.
    ```bash
    cp terraform.tfvars.example terraform.tfvars
    ```
    > **Note**: `terraform.tfvars` is git-ignored to keep your secrets safe.

3.  **Customize Configurations** (Optional)
    - **WireGuard**: Edit `wgcf.conf` with your specific WireGuard client config (Peer, PrivateKey, Endpoint).
    - **Dante**: Edit `danted.conf` if you need to change port or authentication methods.

4.  **Deploy**
    Initialize and apply the Terraform configuration.
    ```bash
    terraform init
    terraform apply
    ```

## Configuration Files

- **`variables.tf`**: Defines the input variables. Defaults for sensitive values have been removed for security.
- **`ct.tf`**: The main Terraform configuration. It:
    - Creates a Proxmox VM.
    - Configures Cloud-init.
    - Installs packages (`dante-server`, `wireguard`, `nftables`, etc.).
    - Uploads `danted.conf` and `wgcf.conf`.
    - Restarts services.
- **`danted.conf`**: Configuration for the SOCKS server.
- **`wgcf.conf`**: Configuration for the WireGuard interface.

## Security

Running a public or unauthenticated SOCKS proxy can be dangerous.
- The default `danted.conf` in this repo uses `socksmethod: none` (no authentication). **Ensure this VM is only accessible from your trusted local network.**
- Use Proxmox firewalls or `nftables` to restrict access to port 1080.
