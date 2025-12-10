# ========== Variables Definition ==========

variable "pve_api_url" {
  description = "API URL"
  type        = string
}

variable "pve_token_id" {
  description = "Token ID"
  type        = string
}

variable "pve_token" {
  description = "Token Secret"
  type        = string
  sensitive   = true
}

variable "pve_host" {
  description = "Proxmox VE Host IP"
  type        = string
}

variable "pve_node" {
  description = "Proxmox VE Node Name"
  type        = string
}

variable "vm_template" {
  description = "VM Template Name"
  type        = string
  default     = "template/proxmox"
}

variable "vm_storage" {
  description = "Storage for VM Disk"
  type        = string
  default     = "local"
}

variable "network_bridge" {
  description = "Network Bridge"
  type        = string
  default     = "vmbr0"
}

variable "ssh_public_key_path" {
  description = "Path to SSH Public Key"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "ci_user" {
  description = "Cloud-init User"
  type        = string
  default     = "root"
}

variable "ci_password" {
  description = "Cloud-init Password"
  type        = string
  sensitive   = true
}

# ========== VM Config Map ==========
variable "containers" {
  description = "Map of VMs to deploy. (Named 'containers' to keep consistency with tfvars structure, but represents VMs)"
  type = map(object({
    enabled   = bool
    hostname  = string
    memory    = number
    cores     = number
    disk_size = string
    packages  = string
  }))

  default = {
    socks2wgcf = {
      enabled   = true
      hostname  = "socks2wgcf"
      memory    = 2048
      cores     = 2
      disk_size = "10G"
      packages  = "openssh-server"
    }
  }
}
