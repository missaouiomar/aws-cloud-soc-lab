# ---------- Site 1: SOC (Wazuh + Shuffle) ----------
resource "aws_vpc" "soc" {
  cidr_block           = "10.1.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = "vpc-soc" }
}

resource "aws_subnet" "soc_public" {
  vpc_id                  = aws_vpc.soc.id
  availability_zone       = var.zone
  cidr_block              = "10.1.1.0/24"
  map_public_ip_on_launch = true
  tags                    = { Name = "subnet-soc-public" }
}

resource "aws_subnet" "soc_private" {
  vpc_id            = aws_vpc.soc.id
  availability_zone = var.zone
  cidr_block        = "10.1.2.0/24"
  tags              = { Name = "subnet-soc-private" }
}

resource "aws_internet_gateway" "soc" {
  vpc_id = aws_vpc.soc.id
  tags   = { Name = "igw-soc" }
}

resource "aws_route_table" "soc_public" {
  vpc_id = aws_vpc.soc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.soc.id
  }
  tags = { Name = "rt-soc-public" }
}

resource "aws_route_table_association" "soc_public" {
  subnet_id      = aws_subnet.soc_public.id
  route_table_id = aws_route_table.soc_public.id
}

resource "aws_route_table" "soc_private" {
  vpc_id = aws_vpc.soc.id
  tags   = { Name = "rt-soc-private" }
}

resource "aws_route_table_association" "soc_private" {
  subnet_id      = aws_subnet.soc_private.id
  route_table_id = aws_route_table.soc_private.id
}

# ---------- Site 2: Victim ----------
resource "aws_vpc" "victim" {
  cidr_block           = "10.2.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = "vpc-victim" }
}

resource "aws_subnet" "victim_public" {
  vpc_id                  = aws_vpc.victim.id
  availability_zone       = var.zone
  cidr_block              = "10.2.1.0/24"
  map_public_ip_on_launch = true
  tags                    = { Name = "subnet-victim-public" }
}

resource "aws_subnet" "victim_private" {
  vpc_id            = aws_vpc.victim.id
  availability_zone = var.zone
  cidr_block        = "10.2.2.0/24"
  tags              = { Name = "subnet-victim-private" }
}

resource "aws_internet_gateway" "victim" {
  vpc_id = aws_vpc.victim.id
  tags   = { Name = "igw-victim" }
}

resource "aws_route_table" "victim_public" {
  vpc_id = aws_vpc.victim.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.victim.id
  }
  tags = { Name = "rt-victim-public" }
}

resource "aws_route_table_association" "victim_public" {
  subnet_id      = aws_subnet.victim_public.id
  route_table_id = aws_route_table.victim_public.id
}

resource "aws_route_table" "victim_private" {
  vpc_id = aws_vpc.victim.id
  tags   = { Name = "rt-victim-private" }
}

resource "aws_route_table_association" "victim_private" {
  subnet_id      = aws_subnet.victim_private.id
  route_table_id = aws_route_table.victim_private.id
}
