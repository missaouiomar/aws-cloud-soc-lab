# lab.sh writes the values specific to each user in terraform.tfvars.

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "zone" {
  type        = string
  description = "Availability zone. Empty: AWS chooses."
  default     = null
}

variable "ami_id" {
  type        = string
  description = "Image to use. Empty: latest Amazon Linux 2023 image."
  default     = ""
}

variable "admin_cidr" {
  type        = string
  description = "Public IP address allowed for SSH, in the form x.x.x.x/32"

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be an address in the form x.x.x.x/32, and not 0.0.0.0/0."
  }
}

variable "ssh_public_key_path" {
  type        = string
  description = "SSH public key installed on the machines"
}

variable "instance_type" {
  type        = string
  default     = "t2.micro"
  description = "Type of the firewalls, the victim and the attacker"
}

variable "soc_instance_type" {
  type        = string
  default     = "t2.medium"
  description = "Type of the Shuffle machine"
}

variable "wazuh_instance_type" {
  type        = string
  default     = "t2.medium"
  description = "Type of the Wazuh machine"
}

variable "wazuh_disk_size" {
  type        = number
  default     = 35
  description = "Disk of the Wazuh machine, in GB. From 40 up, vulnerability detection is on."
}
