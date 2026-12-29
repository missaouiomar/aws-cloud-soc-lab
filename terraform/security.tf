# ==========================================================
# SECURITY GROUPS - SOC LAB
# ==========================================================

# ---------- SOC firewall ----------

resource "aws_security_group" "fw_soc" {
  name        = "fw-soc-sg"
  description = "SOC firewall"
  vpc_id      = aws_vpc.soc.id

  tags = {
    Name = "sg-fw-soc"
  }
}

resource "aws_vpc_security_group_ingress_rule" "fw_soc_ssh" {
  security_group_id = aws_security_group.fw_soc.id
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH from admin IP"
}

resource "aws_vpc_security_group_ingress_rule" "fw_soc_ike" {
  security_group_id = aws_security_group.fw_soc.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "udp"
  from_port         = 500
  to_port           = 500
  description       = "IPsec IKE"
}

resource "aws_vpc_security_group_ingress_rule" "fw_soc_nat_t" {
  security_group_id = aws_security_group.fw_soc.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "udp"
  from_port         = 4500
  to_port           = 4500
  description       = "IPsec NAT Traversal"
}

resource "aws_vpc_security_group_ingress_rule" "fw_soc_internal" {
  security_group_id = aws_security_group.fw_soc.id
  cidr_ipv4         = "10.1.0.0/16"
  ip_protocol       = "-1"
  description       = "SOC internal traffic"
}

resource "aws_vpc_security_group_ingress_rule" "fw_soc_from_victim" {
  security_group_id = aws_security_group.fw_soc.id
  cidr_ipv4         = "10.2.0.0/16"
  ip_protocol       = "-1"
  description       = "VPN traffic from the victim site"
}

resource "aws_vpc_security_group_egress_rule" "fw_soc_all" {
  security_group_id = aws_security_group.fw_soc.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Allow outbound traffic"
}

# ---------- SOC internal network ----------

resource "aws_security_group" "soc_internal" {
  name        = "soc-internal-sg"
  description = "SOC machines"
  vpc_id      = aws_vpc.soc.id

  tags = {
    Name = "sg-soc-internal"
  }
}

resource "aws_vpc_security_group_ingress_rule" "soc_internal_from_vpc" {
  security_group_id = aws_security_group.soc_internal.id
  cidr_ipv4         = "10.1.0.0/16"
  ip_protocol       = "-1"
  description       = "SOC internal traffic"
}

resource "aws_vpc_security_group_ingress_rule" "soc_internal_from_victim" {
  security_group_id = aws_security_group.soc_internal.id
  cidr_ipv4         = "10.2.0.0/16"
  ip_protocol       = "-1"
  description       = "Traffic from the victim site through the VPN"
}

resource "aws_vpc_security_group_egress_rule" "soc_internal_all" {
  security_group_id = aws_security_group.soc_internal.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "SOC outbound traffic"
}

# ---------- Victim firewall ----------

resource "aws_security_group" "fw_victim" {
  name        = "fw-victim-sg"
  description = "Victim firewall"
  vpc_id      = aws_vpc.victim.id

  tags = {
    Name = "sg-fw-victim"
  }
}

resource "aws_vpc_security_group_ingress_rule" "fw_victim_ssh" {
  security_group_id = aws_security_group.fw_victim.id
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH from admin IP"
}

resource "aws_vpc_security_group_ingress_rule" "fw_victim_ike" {
  security_group_id = aws_security_group.fw_victim.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "udp"
  from_port         = 500
  to_port           = 500
  description       = "IPsec IKE"
}

resource "aws_vpc_security_group_ingress_rule" "fw_victim_nat_t" {
  security_group_id = aws_security_group.fw_victim.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "udp"
  from_port         = 4500
  to_port           = 4500
  description       = "IPsec NAT Traversal"
}

resource "aws_vpc_security_group_ingress_rule" "fw_victim_internal" {
  security_group_id = aws_security_group.fw_victim.id
  cidr_ipv4         = "10.2.0.0/16"
  ip_protocol       = "-1"
  description       = "Victim internal traffic"
}

resource "aws_vpc_security_group_ingress_rule" "fw_victim_from_soc" {
  security_group_id = aws_security_group.fw_victim.id
  cidr_ipv4         = "10.1.0.0/16"
  ip_protocol       = "-1"
  description       = "VPN traffic from the SOC site"
}

resource "aws_vpc_security_group_egress_rule" "fw_victim_all" {
  security_group_id = aws_security_group.fw_victim.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Allow outbound traffic"
}

# ---------- Victim internal network ----------

resource "aws_security_group" "victim_internal" {
  name        = "victim-internal-sg"
  description = "Victim site machines"
  vpc_id      = aws_vpc.victim.id

  tags = {
    Name = "sg-victim-internal"
  }
}

resource "aws_vpc_security_group_ingress_rule" "victim_internal_from_vpc" {
  security_group_id = aws_security_group.victim_internal.id
  cidr_ipv4         = "10.2.0.0/16"
  ip_protocol       = "-1"
  description       = "Victim internal traffic"
}

resource "aws_vpc_security_group_ingress_rule" "victim_internal_from_soc" {
  security_group_id = aws_security_group.victim_internal.id
  cidr_ipv4         = "10.1.0.0/16"
  ip_protocol       = "-1"
  description       = "Traffic from the SOC site through the VPN"
}

resource "aws_vpc_security_group_egress_rule" "victim_internal_all" {
  security_group_id = aws_security_group.victim_internal.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Victim outbound traffic"
}

# ---------- Attacker ----------

resource "aws_security_group" "attacker" {
  name        = "attacker-sg"
  description = "Attacker machine"
  vpc_id      = aws_vpc.victim.id

  tags = {
    Name = "sg-attacker"
  }
}

resource "aws_vpc_security_group_ingress_rule" "attacker_ssh" {
  security_group_id = aws_security_group.attacker.id
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH from admin IP"
}

resource "aws_vpc_security_group_egress_rule" "attacker_all" {
  security_group_id = aws_security_group.attacker.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Attacker outbound traffic"
}
