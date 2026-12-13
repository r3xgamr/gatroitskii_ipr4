variable "cloud_id" {
  description = "Yandex Cloud ID."
  type        = string
}

variable "folder_id" {
  description = "Folder ID where HW4 resources will be created."
  type        = string
}

variable "ssh_public_key_path" {
  description = "Path to an existing SSH public key (for example ~/.ssh/id_ed25519.pub)."
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "Your public IP in CIDR notation, e.g. 203.0.113.10/32. Do not use 0.0.0.0/0."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.allowed_ssh_cidr)) && var.allowed_ssh_cidr != "0.0.0.0/0"
    error_message = "Set your own public IP as a /32 CIDR. SSH must not be open to the whole internet."
  }
}

variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
  default     = "hw4"
}
