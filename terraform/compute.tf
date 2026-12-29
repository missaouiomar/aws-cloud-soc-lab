# Amazon Linux 2023 image (see ami.tf). SSH user: ec2-user

# ---------- Firewalls / VPN ----------

resource "aws_instance" "fw_soc" {
  ami                    = local.ami
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.soc_public.id
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.fw_soc.id]
  source_dest_check      = false

  root_block_device {
    volume_type = "gp2"
    volume_size = 8
  }

  tags = {
    Name = "fw-soc"
  }

  # A newer image must not recreate the machine.
  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_eip" "fw_soc" {
  domain   = "vpc"
  instance = aws_instance.fw_soc.id

  depends_on = [aws_internet_gateway.soc]

  tags = {
    Name = "eip-fw-soc"
  }
}

resource "aws_instance" "fw_victim" {
  ami                    = local.ami
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.victim_public.id
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.fw_victim.id]
  source_dest_check      = false

  root_block_device {
    volume_type = "gp2"
    volume_size = 8
  }

  tags = {
    Name = "fw-victim"
  }

  # A newer image must not recreate the machine.
  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_eip" "fw_victim" {
  domain   = "vpc"
  instance = aws_instance.fw_victim.id

  depends_on = [aws_internet_gateway.victim]

  tags = {
    Name = "eip-fw-victim"
  }
}

# ---------- SOC site: Wazuh + Shuffle ----------

resource "aws_instance" "wazuh" {
  ami                    = local.ami
  instance_type          = var.wazuh_instance_type
  subnet_id              = aws_subnet.soc_private.id
  private_ip             = "10.1.2.10"
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.soc_internal.id]

  root_block_device {
    volume_type = "gp2"
    volume_size = var.wazuh_disk_size
  }

  tags = {
    Name = "wazuh"
  }

  # A newer image must not recreate the machine.
  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_instance" "shuffle" {
  ami                    = local.ami
  instance_type          = var.soc_instance_type
  subnet_id              = aws_subnet.soc_private.id
  private_ip             = "10.1.2.20"
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.soc_internal.id]

  root_block_device {
    volume_type = "gp2"
    volume_size = 20
  }

  tags = {
    Name = "shuffle"
  }

  # A newer image must not recreate the machine.
  lifecycle {
    ignore_changes = [ami]
  }
}

# ---------- Victim site ----------

resource "aws_instance" "victim" {
  ami                    = local.ami
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.victim_private.id
  private_ip             = "10.2.2.10"
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.victim_internal.id]

  root_block_device {
    volume_type = "gp2"
    volume_size = 8
  }

  tags = {
    Name = "victim"
  }

  # A newer image must not recreate the machine.
  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_instance" "attacker" {
  ami                    = local.ami
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.victim_public.id
  key_name               = aws_key_pair.lab.key_name
  vpc_security_group_ids = [aws_security_group.attacker.id]

  root_block_device {
    volume_type = "gp2"
    volume_size = 16
  }

  tags = {
    Name = "attacker"
  }

  # A newer image must not recreate the machine.
  lifecycle {
    ignore_changes = [ami]
  }
}

resource "aws_eip" "attacker" {
  domain   = "vpc"
  instance = aws_instance.attacker.id

  depends_on = [aws_internet_gateway.victim]

  tags = {
    Name = "eip-attacker"
  }
}
