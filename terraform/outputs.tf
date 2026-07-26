output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "application_url" {
  description = "URL of the deployed web application"
  value       = "http://${aws_lb.main.dns_name}"
}

output "bastion_public_ip" {
  description = "Public IP of the bastion host"
  value       = aws_instance.bastion.public_ip
}

output "web_private_ips" {
  description = "Private IPs of the web servers"
  value       = aws_instance.web[*].private_ip
}

output "rds_endpoint" {
  description = "Hostname of the RDS MySQL instance"
  value       = aws_db_instance.main.address
}

output "ssh_to_bastion" {
  description = "Command to SSH into the bastion host"
  value       = "ssh -i ${var.private_key_path} ubuntu@${aws_instance.bastion.public_ip}"
}

output "ssh_to_web_via_bastion" {
  description = "Command to SSH into the first web server through the bastion"
  value       = "ssh -i ${var.private_key_path} -J ubuntu@${aws_instance.bastion.public_ip} ubuntu@${aws_instance.web[0].private_ip}"
}
