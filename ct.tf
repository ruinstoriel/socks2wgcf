# ========== VM Resources (QEMU) ==========

locals {
  # Filter enabled VMs
  enabled_vms = {
    for name, config in var.containers : name => config
    if config.enabled
  }
  # Template details
  template_name = "template-ubuntu-24-04"
  template_id   = 9000
  img_path      = "/var/lib/vz/template/iso/ubuntu-24.04-server-cloudimg-amd64.img"
}

# ========== Template Auto-Creation ==========
# Because the provider requires a template to clone from, we create one from the .img file if missing.
resource "null_resource" "ensure_template" {
  connection {
    type        = "ssh"
    user        = "root"
    host        = var.pve_host
    private_key = file(replace(var.ssh_public_key_path, ".pub", ""))
  }
  provisioner "file" {
    source      = "${path.module}/vendor_data_agent.yaml"
    destination = "/var/lib/vz/snippets/vendor_data_agent.yaml"
  }
  provisioner "remote-exec" {
    inline = [
      # Check if template exists by name or ID
      "if qm list | grep -q '${local.template_name}'; then",
      "  echo 'Template ${local.template_name} already exists. Skipping creation.'",
      "else",
      "  echo 'Creating template ${local.template_name} from ${local.img_path} ...'",
      "  qm create ${local.template_id} --name ${local.template_name} --memory 2048 --core 2 --net0 virtio,bridge=${var.network_bridge}",
      "  qm importdisk ${local.template_id} ${local.img_path} ${var.vm_storage} --format qcow2",
      "  qm set ${local.template_id} --scsihw virtio-scsi-pci --scsi0 ${var.vm_storage}:${local.template_id}/vm-${local.template_id}-disk-0.qcow2",
      "  qm set ${local.template_id} --ide2 ${var.vm_storage}:cloudinit",
      "  qm set ${local.template_id} --boot c --bootdisk scsi0",
      "  qm set ${local.template_id} --serial0 socket --vga std",
      "  qm set ${local.template_id} --agent enabled=1",
      "  qm template ${local.template_id}",
      "  echo 'Template created successfully.'",
      "  exit 0",
      "fi",
      "exit 0"
    ]
  }
}

resource "proxmox_vm_qemu" "vm" {
  for_each = local.enabled_vms

  depends_on = [null_resource.ensure_template]

  name        = each.value.hostname
  target_node = var.pve_node
  clone       = local.template_name

  # Override display to Standard VGA to ensure Console works
  vga {
    type = "std"
  }

  # Agent setting (enabled = 1 means Qemu Guest Agent is installed in template)
  agent         = 1
  agent_timeout = 150

  cpu {
    cores   = each.value.cores
    sockets = 1
  }

  serial {
    id   = 0
    type = "socket"
  }
  # cpu     = "host" # Invalid argument in this provider version
  memory = each.value.memory
  # Disk
  scsihw = "virtio-scsi-single"


  # Network
  network {
    id     = 0
    model  = "virtio"
    bridge = var.network_bridge
  }

  # Cloud-init
  os_type    = "cloud-init"
  ciuser     = var.ci_user
  ciupgrade  = true
  cipassword = var.ci_password
  sshkeys    = file(var.ssh_public_key_path)
  ipconfig0  = "ip=dhcp"
  # /var/lib/vz/snippets
  cicustom = "vendor=local:snippets/vendor_data_agent.yaml"


  disks {
    scsi {
      scsi0 {
        # We have to specify the disk from our template, else Terraform will think it's not supposed to be there
        disk {
          storage = var.vm_storage
          # The size of the disk should be at least as big as the disk in the template. If it's smaller, the disk will be recreated
          size = each.value.disk_size
        }
      }
    }
    ide {
      # Some images require a cloud-init disk on the IDE controller, others on the SCSI or SATA controller
      ide1 {
        cloudinit {
          storage = var.vm_storage
        }
      }
    }
  }

  # Force lifecycle to avoid destruction on minor changes if needed
  lifecycle {
    ignore_changes = [
      network,
    ]
  }
}

# ========== Package Installation (via SSH) ==========
# Using remote-exec on the VM itself, requires the VM to be reachable.
resource "null_resource" "install_packages" {
  for_each = local.enabled_vms

  depends_on = [proxmox_vm_qemu.vm]

  triggers = {
    vm_id    = proxmox_vm_qemu.vm[each.key].id
    packages = each.value.packages
  }

  connection {
    type        = "ssh"
    user        = var.ci_user
    password    = var.ci_password
    private_key = file(replace(var.ssh_public_key_path, ".pub", "")) # Assuming private key is without .pub
    host        = proxmox_vm_qemu.vm[each.key].default_ipv4_address  # Requires agent
    timeout     = "5m"
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for cloud-init to finish...'",
      "cloud-init status --wait",
      "echo 'Installing packages: ${each.value.packages}'",
      # Detect OS and install (assuming Alpine/Debian from context, but template/proxmox might be Debian)
      # User had 'apk' in previous code, suggesting Alpine. But template/proxmox is ambiguous.
      # Safest is to check or try both or assume standard apt for generic templates, or apk for alpine.
      # User used Alpine specific commands (apk, rc-update) previously.
      # I'll stick to apk if the user was using Alpine LXC, but "template/proxmox" implies a VM template.
      # If it's a generic Cloud Image, usually Debian/Ubuntu.
      # I will guess apt-get for now as it's more common for "template/proxmox", OR just use the user's previous apk commands IF the template is Alpine.
      # User didn't specify OS of the template.
      # Let's try to detect or just run 'apk' and fallback to 'apt-get'?
      "if command -v apk > /dev/null; then sudo apk update && sudo apk add ${each.value.packages}; elif command -v apt-get > /dev/null; then sudo apt-get update && sudo apt-get install -y ${each.value.packages}; else echo 'Unknown package manager'; fi"
    ]
  }

}

# ========== Dante Configuration ==========
resource "null_resource" "configure_socks" {
  for_each = local.enabled_vms

  # Ensure packages are installed first
  depends_on = [null_resource.install_packages]

  triggers = {
    vm_id       = proxmox_vm_qemu.vm[each.key].id
    config_hash = filemd5("${path.module}/danted.conf")
  }

  connection {
    type        = "ssh"
    user        = var.ci_user
    password    = var.ci_password
    private_key = file(replace(var.ssh_public_key_path, ".pub", ""))
    host        = proxmox_vm_qemu.vm[each.key].default_ipv4_address
    timeout     = "5m"
  }

  # Upload configuration
  provisioner "file" {
    source      = "${path.module}/danted.conf"
    destination = "/etc/danted.conf"
  }

  # Restart service
  provisioner "remote-exec" {
    inline = [
      "echo 'Restarting Dante server...'",
      "sudo systemctl restart danted",
      "sudo systemctl status danted --no-pager"
    ]
  }
}

# ========== WireGuard Configuration ==========
resource "null_resource" "configure_wireguard" {
  for_each = local.enabled_vms

  # Ensure packages are installed first
  depends_on = [null_resource.install_packages]

  triggers = {
    vm_id       = proxmox_vm_qemu.vm[each.key].id
    config_hash = filemd5("${path.module}/wgcf.conf")
  }

  connection {
    type        = "ssh"
    user        = var.ci_user
    password    = var.ci_password
    private_key = file(replace(var.ssh_public_key_path, ".pub", ""))
    host        = proxmox_vm_qemu.vm[each.key].default_ipv4_address
    timeout     = "5m"
  }

  # Upload configuration
  provisioner "file" {
    source      = "${path.module}/wgcf.conf"
    destination = "/etc/wireguard/wgcf.conf"
  }

  # Restart service
  provisioner "remote-exec" {
    inline = [
      "echo 'Restarting WireGuard server...'",
      "sudo systemctl restart wg-quick@wgcf",
      "sudo systemctl status wg-quick@wgcf --no-pager"
    ]
  }
}

# ========== Nftables Configuration ==========
resource "null_resource" "configure_nftables" {
  for_each = local.enabled_vms

  # Ensure packages are installed first
  depends_on = [null_resource.install_packages]

  triggers = {
    vm_id       = proxmox_vm_qemu.vm[each.key].id
    config_hash = filemd5("${path.module}/demo.nft")
  }

  connection {
    type        = "ssh"
    user        = var.ci_user
    password    = var.ci_password
    private_key = file(replace(var.ssh_public_key_path, ".pub", ""))
    host        = proxmox_vm_qemu.vm[each.key].default_ipv4_address
    timeout     = "5m"
  }

  # Upload configuration
  provisioner "file" {
    source      = "${path.module}/demo.nft"
    destination = "/etc/nftables.conf"
  }

  # Restart service
  provisioner "remote-exec" {
    inline = [
      "echo 'Restarting nftables...'",
      "sudo systemctl restart nftables",
      "sudo systemctl status nftables --no-pager"
    ]
  }
}

# ========== Outputs ==========
output "vms" {
  description = "Deployed VMs Information"
  value = {
    for name, vm in proxmox_vm_qemu.vm : name => {
      id       = vm.id
      hostname = vm.name
      ip       = vm.default_ipv4_address
    }
  }
}
