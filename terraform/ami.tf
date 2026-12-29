# Latest Amazon Linux 2023 image published by AWS (x86_64, kernel 6.1).
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.1-x86_64"]
  }
}

locals {
  ami = var.ami_id != "" ? var.ami_id : data.aws_ami.al2023.id
}

resource "aws_key_pair" "lab" {
  key_name_prefix = "cloud-soc-lab-"
  public_key      = file(pathexpand(var.ssh_public_key_path))
}
