# Renders a ready-to-use Ansible inventory on every apply, so Ansible always
# targets the current bastion / web / RDS addresses without manual editing.
resource "local_file" "ansible_inventory" {
  content = templatefile("${path.module}/templates/inventory.tpl", {
    bastion_public_ip = aws_instance.bastion.public_ip
    web_private_ips   = join("\n", aws_instance.web[*].private_ip)
    private_key_path  = var.private_key_path
    db_host           = aws_db_instance.main.address
    db_name           = var.db_name
    db_user           = var.db_username
  })

  filename        = "${path.module}/../ansible/inventory/hosts.ini"
  file_permission = "0644"
}
