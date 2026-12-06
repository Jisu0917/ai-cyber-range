# Windows Server 2008 R2 SP1 Enterprise -> Vagrant box (vmware_desktop) for scenario B.
# Build:  ..\..\scripts\build-win2008r2.ps1   (sets PACKER_* paths and runs packer init/build)
#
# No VMware Tools: the SP1 base image lacks the SHA-2 update that current Tools need.
# Packer/Vagrant find the guest IP through the VMware DHCP leases instead.

packer {
  required_plugins {
    vmware = {
      source  = "github.com/hashicorp/vmware"
      # 2.x needs WS 17.6+, 1.2.0 needs WS 17.5+; 1.0.11 works with WS 17.0.0 (TS-W01)
      version = "= 1.0.11"
    }
    vagrant = {
      source  = "github.com/hashicorp/vagrant"
      version = "~> 1"
    }
  }
}

variable "iso_path" {
  type    = string
  # Machine-specific: scripts/build-win2008r2.ps1 passes the real path from RANGE_ISO (env.ps1).
  # This placeholder is only used if you run `packer build` by hand without that script.
  default = "./iso/win2008r2.iso"
}
variable "iso_sha256" {
  type    = string
  default = "de0fbb5d07e71940b7fe3d38a0a9e61e12b326f148ffeb0c01f4a7d2e7dec328"
}
variable "output_dir" {
  type    = string
  # Machine-specific: build-win2008r2.ps1 passes RANGE_VM_DIR\packer-win2008r2 (env.ps1).
  default = "./output-win2008r2"
}
variable "box_path" {
  type    = string
  # Machine-specific: build-win2008r2.ps1 passes _cache\boxes\win2008r2-vmware.box.
  default = "./win2008r2-vmware.box"
}

source "vmware-iso" "win2008r2" {
  iso_url      = var.iso_path
  # "none" skips verification (a student building from their own 2008 R2 ISO, whose hash differs
  # from the instructor's pinned value). build-win2008r2.ps1 passes iso_sha256=none in that case.
  iso_checksum = var.iso_sha256 == "none" ? "none" : "sha256:${var.iso_sha256}"

  vm_name              = "range-win2008r2"
  guest_os_type        = "windows7srv-64"
  version              = "19"           # vmware plugin 2.x minimum; WS 17.0 max is 20
  cpus                 = 2
  memory               = 1536           # build only; Vagrantfile sets runtime RAM
  disk_size            = 40960
  disk_type_id         = "0"            # growable single file
  disk_adapter_type    = "lsisas1068"   # driver built into 2008 R2
  network              = "nat"
  network_adapter_type = "e1000"        # driver built into 2008 R2
  headless             = true           # no window; progress via WinRM/logs
  disable_vnc          = true           # Workstation 16+ has no VNC server; no boot_command needed
  output_directory     = var.output_dir

  floppy_files = [
    "${path.root}/answer/Autounattend.xml",
    "${path.root}/scripts/enable-winrm.ps1",
  ]

  communicator   = "winrm"
  winrm_username = "vagrant"
  winrm_password = "vagrant"
  winrm_timeout  = "2h"

  shutdown_command = "shutdown /s /t 10 /f /d p:4:1 /c \"Packer Shutdown\""
  shutdown_timeout = "15m"
}

build {
  sources = ["source.vmware-iso.win2008r2"]

  provisioner "powershell" {
    inline = [
      "Write-Output ('OS: ' + (Get-WmiObject Win32_OperatingSystem).Caption + ' SP' + (Get-WmiObject Win32_OperatingSystem).ServicePackMajorVersion)",
      "Write-Output ('PowerShell: ' + $PSVersionTable.PSVersion)",
      "powercfg -h off",
    ]
  }

  post-processor "vagrant" {
    output            = var.box_path
    compression_level = 1
  }
}
