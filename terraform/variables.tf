variable "aws_region" {
  description = "AWS region for deploying the infrastructure"
  type        = string
  default     = "eu-north-1"
}

variable "bastion_instance_type" {
  description = "EC2 instance type for the Bastion host"
  type        = string
  default     = "t3.micro"
}

variable "backend_instance_type" {
  description = "EC2 instance type for the Backend server"
  type        = string
  default     = "t3.micro"
}

variable "mongodb_instance_type" {
  description = "EC2 instance type for the MongoDB server"
  type        = string
  default     = "t3.micro"
}

variable "my_ip" {
  description = "Your public IP address allowed to SSH into the Bastion host"
  type        = string
  default     = "203.0.113.10/32" # placeholder - override in terraform.tfvars
}
