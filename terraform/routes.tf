resource "aws_route" "soc_private_default" {
  route_table_id         = aws_route_table.soc_private.id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = aws_instance.fw_soc.primary_network_interface_id
}

resource "aws_route" "victim_private_default" {
  route_table_id         = aws_route_table.victim_private.id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = aws_instance.fw_victim.primary_network_interface_id
}
