# VPC ID
output "vpc_id" {
  description = "The ID of the StartupTech VPC"
  value       = aws_vpc.startuptech_vpc.id
}

# ALB DNS Name
output "alb_dns_name" {
  description = "The DNS name of the Application Load Balancer"
  value       = aws_lb.app_alb.dns_name
}

# Bastion Public IP
output "bastion_public_ip" {
  description = "The public IP address of the Bastion Host"
  value       = aws_eip.bastion_eip.public_ip
}

# Backend Private IP
output "backend_private_ip" {
  description = "The private IP address of the Backend Server"
  value       = aws_instance.backend.private_ip
}
