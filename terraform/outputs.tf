output "fw_soc_public_ip" {
  value = aws_eip.fw_soc.public_ip
}

output "fw_victim_public_ip" {
  value = aws_eip.fw_victim.public_ip
}

output "attacker_public_ip" {
  value = aws_eip.attacker.public_ip
}

output "wazuh_private_ip" {
  value = aws_instance.wazuh.private_ip
}

output "shuffle_private_ip" {
  value = aws_instance.shuffle.private_ip
}

output "victim_private_ip" {
  value = aws_instance.victim.private_ip
}
