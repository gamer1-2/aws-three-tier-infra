# Highly Available Three-Tier AWS Infrastructure — Terraform + Ansible

End-to-end DevOps project that provisions a **highly available three-tier architecture** on AWS with **Terraform** (Infrastructure as Code) and then configures the servers with **Ansible** (Configuration Management): Nginx installation, sample web app deployment, and MySQL client setup with a live connectivity check against Amazon RDS.

- **Presentation tier** — Application Load Balancer in two public subnets
- **Application tier** — Nginx web servers on EC2 in two private subnets (one per AZ; count set by `web_instance_count` — free-plan accounts fit one, see Challenges #8)
- **Data tier** — Amazon RDS MySQL 8.0 in two isolated private DB subnets

A bastion host in a public subnet is the only SSH entry point; Ansible reaches the private web servers through it automatically via SSH ProxyCommand.

---

## 🌐 Live Application

**Application is live and accessible:**

🔗 **http://three-tier-alb-892791865.ap-south-1.elb.amazonaws.com**

The application is served through the Application Load Balancer, which routes traffic to the Nginx web server running on a private EC2 instance in Mumbai (ap-south-1). The web server is configured and deployed entirely via Ansible.

---

## Architecture

![Architecture](images/architecture.png)

```text
                                ┌──────────────┐
                                │   Internet   │
                                └──────┬───────┘
                                       │
                              ┌────────▼────────┐
                              │ Internet Gateway│
        VPC 10.0.0.0/16       └────────┬────────┘
 ┌─────────────────────────────────────┼──────────────────────────────────┐
 │                                     ▼                                  │
 │  PUBLIC TIER (spans 2 Availability Zones)                              │
 │  ┌────────────────────────────────────────────────────────────────┐    │
 │  │           Application Load Balancer (both AZs)                 │    │
 │  │                                                                │    │
 │  │   Public Subnet A (10.0.1.0/24)    Public Subnet B (10.0.2.0/24)    │
 │  │   [ Bastion Host ]  [ NAT GW A ]   [ NAT GW B ]                │    │
 │  └───────────────┬───────────────────────────────┬────────────────┘    │
 │        SSH (22)  │             HTTP (80)         │                     │
 │  APP TIER        ▼                               ▼                     │
 │  ┌────────────────────────────────────────────────────────────────┐    │
 │  │   Private App Subnet A             Private App Subnet B        │    │
 │  │   (10.0.11.0/24, AZ-a)             (10.0.12.0/24, AZ-b)        │    │
 │  │   [ Web Server 1 — Nginx ]         (reserved for scaling)      │    │
 │  └───────────────────────────────┬────────────────────────────────┘    │
 │                     MySQL (3306) │                                     │
 │  DATA TIER                       ▼                                     │
 │  ┌────────────────────────────────────────────────────────────────┐    │
 │  │   Private DB Subnet A              Private DB Subnet B         │    │
 │  │   (10.0.21.0/24, AZ-a)             (10.0.22.0/24, AZ-b)        │    │
 │  │            [ Amazon RDS MySQL 8.0 — DB subnet group ]          │    │
 │  └────────────────────────────────────────────────────────────────┘    │
 └────────────────────────────────────────────────────────────────────────┘
```

**Traffic flow**

1. Users reach the app via the ALB (`Internet → ALB :80`).
2. The ALB forwards to the Nginx web servers in the private app subnets (`ALB → Web :80`).
3. The web servers talk to RDS MySQL (`Web → RDS :3306`).
4. Admin access: `Your IP → Bastion :22 → Web :22`.
5. The web servers reach the internet for package installs through the NAT Gateway in their own AZ (one NAT per AZ for high availability); the DB subnets have **no internet route at all**.

---

## AWS Services Used

| Service | Purpose |
| --- | --- |
| **VPC** | Custom network `10.0.0.0/16` with DNS support enabled |
| **Subnets** | 6 subnets across 2 AZs: 2 public, 2 private app, 2 private DB |
| **Internet Gateway** | Inbound/outbound internet for the public subnets |
| **NAT Gateways + Elastic IPs** | One per AZ — highly available outbound-only internet for the private app subnets |
| **Route Tables** | Public (→ IGW), per-AZ private-app (→ that AZ's NAT), private-db (local only) |
| **EC2** | 1 bastion host (public) + Ubuntu 22.04 web server(s) in the private app subnets (`web_instance_count`, deployed with 1 — see Challenges #8) |
| **Application Load Balancer** | Distributes HTTP across the web servers in both AZs |
| **Target Group** | HTTP health checks on `/` against the web servers |
| **Amazon RDS (MySQL 8.0)** | Managed database in the isolated DB subnets |
| **Security Groups** | Least-privilege rules between every tier (see below) |
| **EC2 Key Pair** | SSH key uploaded from your local public key |

**Security group rules (least privilege)**

| Security group | Inbound | From |
| --- | --- | --- |
| `alb-sg` | 80 | `0.0.0.0/0` (internet) |
| `bastion-sg` | 22 | your IP (`allowed_ssh_cidr`) |
| `web-sg` | 80 / 22 | `alb-sg` / `bastion-sg` only |
| `rds-sg` | 3306 | `web-sg` only |

---

## Folder Structure

```text
aws-three-tier-infra/
├── README.md
├── .gitignore
├── terraform/
│   ├── versions.tf                 # Terraform + provider requirements, AWS provider config
│   ├── variables.tf                # All input variables (with validation)
│   ├── data.tf                     # AZ list + latest Ubuntu 22.04 AMI lookups
│   ├── vpc.tf                      # VPC, subnets, IGW, NAT, route tables + associations
│   ├── security_groups.tf          # ALB / bastion / web / RDS security groups
│   ├── compute.tf                  # Key pair, bastion host, web servers
│   ├── alb.tf                      # ALB, target group, attachments, listener
│   ├── rds.tf                      # DB subnet group + RDS MySQL instance
│   ├── inventory.tf                # Generates the Ansible inventory from live outputs
│   ├── outputs.tf                  # ALB URL, IPs, RDS endpoint, ready-made SSH commands
│   ├── templates/
│   │   └── inventory.tpl           # Template for ansible/inventory/hosts.ini
│   └── terraform.tfvars.example    # Copy to terraform.tfvars and fill in
├── ansible/
│   ├── ansible.cfg                 # Inventory path, SSH behaviour
│   ├── site.yml                    # Main playbook (nginx + mysql_client roles)
│   ├── inventory/
│   │   ├── hosts.ini               # GENERATED by terraform apply
│   │   └── hosts.ini.example       # Reference copy of the format
│   └── roles/
│       ├── nginx/                  # Install + configure Nginx, deploy the app
│       │   ├── tasks/main.yml
│       │   ├── handlers/main.yml
│       │   └── templates/
│       │       ├── index.html.j2   # Sample app (shows which server responded)
│       │       └── app.conf.j2     # Nginx server block
│       └── mysql_client/           # MySQL client + RDS connectivity check
│           └── tasks/main.yml
├── images/                         # architecture.png goes here
└── screenshots/                    # Deployment evidence (embedded in the Screenshots section below)
```

---

## Terraform Files

The complete contents of every Terraform file in this project. Click any file to expand it.

<details>
<summary><b>terraform/versions.tf</b> — Terraform and provider version constraints, plus the AWS provider with default tags applied to every resource</summary>

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
    }
  }
}
```

</details>

<details>
<summary><b>terraform/variables.tf</b> — All input variables, including validation on the database password</summary>

```hcl
variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name prefix applied to all resources"
  type        = string
  default     = "three-tier"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for the public subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_app_subnet_cidrs" {
  description = "CIDR blocks for the private application subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]
}

variable "private_db_subnet_cidrs" {
  description = "CIDR blocks for the private database subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.21.0/24", "10.0.22.0/24"]
}

variable "instance_type" {
  description = "EC2 instance type for the bastion and web servers"
  type        = string
  default     = "t3.micro"
}

variable "web_instance_count" {
  description = "Number of web server instances, spread across the private app subnets"
  type        = number
  default     = 2
}

variable "public_key_path" {
  description = "Path to the SSH public key uploaded to AWS as a key pair"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "private_key_path" {
  description = "Path to the matching SSH private key, written into the generated Ansible inventory"
  type        = string
  default     = "~/.ssh/id_rsa"
}

variable "allowed_ssh_cidr" {
  description = "CIDR allowed to SSH into the bastion host. Restrict to <your-public-ip>/32."
  type        = string
  default     = "0.0.0.0/0"
}

variable "db_name" {
  description = "Initial database created on the RDS instance"
  type        = string
  default     = "appdb"
}

variable "db_username" {
  description = "Master username for the RDS MySQL instance"
  type        = string
  default     = "admin"
}

variable "db_password" {
  description = "Master password for the RDS MySQL instance (set in terraform.tfvars, never commit it)"
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.db_password) >= 8
    error_message = "db_password must be at least 8 characters (RDS requirement)."
  }
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "db_multi_az" {
  description = "Enable a Multi-AZ standby replica for RDS (roughly doubles RDS cost)"
  type        = bool
  default     = false
}
```

</details>

<details>
<summary><b>terraform/data.tf</b> — Availability zone lookup and the latest Ubuntu 22.04 LTS AMI</summary>

```hcl
data "aws_availability_zones" "available" {
  state = "available"
}

# Latest Ubuntu 22.04 LTS AMI published by Canonical
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}
```

</details>

<details>
<summary><b>terraform/vpc.tf</b> — VPC, six subnets across two AZs, Internet Gateway, per-AZ NAT Gateways, route tables and their subnet associations</summary>

```hcl
locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

# ---------------------------------------------------------------------------
# VPC
# ---------------------------------------------------------------------------
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

# ---------------------------------------------------------------------------
# Internet Gateway
# ---------------------------------------------------------------------------
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-igw"
  }
}

# ---------------------------------------------------------------------------
# Subnets: public (ALB, bastion, NAT), private app (web), private db (RDS)
# ---------------------------------------------------------------------------
resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.project_name}-public-${local.azs[count.index]}"
    Tier = "public"
  }
}

resource "aws_subnet" "private_app" {
  count = length(var.private_app_subnet_cidrs)

  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_app_subnet_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = {
    Name = "${var.project_name}-private-app-${local.azs[count.index]}"
    Tier = "app"
  }
}

resource "aws_subnet" "private_db" {
  count = length(var.private_db_subnet_cidrs)

  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_db_subnet_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = {
    Name = "${var.project_name}-private-db-${local.azs[count.index]}"
    Tier = "db"
  }
}

# ---------------------------------------------------------------------------
# NAT Gateways — one per AZ, so each AZ has its own highly available egress
# ---------------------------------------------------------------------------
resource "aws_eip" "nat" {
  count = length(var.public_subnet_cidrs)

  domain = "vpc"

  tags = {
    Name = "${var.project_name}-nat-eip-${local.azs[count.index]}"
  }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_nat_gateway" "main" {
  count = length(var.public_subnet_cidrs)

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = {
    Name = "${var.project_name}-nat-${local.azs[count.index]}"
  }

  depends_on = [aws_internet_gateway.main]
}

# ---------------------------------------------------------------------------
# Route tables
# ---------------------------------------------------------------------------
# Public: default route to the Internet Gateway
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = {
    Name = "${var.project_name}-public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Private app: each AZ routes out through its own NAT Gateway (apt, updates)
resource "aws_route_table" "private_app" {
  count = length(var.private_app_subnet_cidrs)

  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[count.index].id
  }

  tags = {
    Name = "${var.project_name}-private-app-rt-${local.azs[count.index]}"
  }
}

resource "aws_route_table_association" "private_app" {
  count = length(aws_subnet.private_app)

  subnet_id      = aws_subnet.private_app[count.index].id
  route_table_id = aws_route_table.private_app[count.index].id
}

# Private db: no internet route at all — VPC-local traffic only
resource "aws_route_table" "private_db" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-private-db-rt"
  }
}

resource "aws_route_table_association" "private_db" {
  count = length(aws_subnet.private_db)

  subnet_id      = aws_subnet.private_db[count.index].id
  route_table_id = aws_route_table.private_db.id
}
```

</details>

<details>
<summary><b>terraform/security_groups.tf</b> — Least-privilege security groups for the ALB, bastion, web and RDS tiers</summary>

```hcl
# Traffic rules between the tiers:
#   Internet --80--> ALB --80--> Web servers --3306--> RDS
#   Your IP --22--> Bastion --22--> Web servers

resource "aws_security_group" "alb" {
  name        = "${var.project_name}-alb-sg"
  description = "Allow HTTP from the internet to the ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP from anywhere"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-alb-sg"
  }
}

resource "aws_security_group" "bastion" {
  name        = "${var.project_name}-bastion-sg"
  description = "Allow SSH to the bastion host from the allowed CIDR"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH from allowed CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-bastion-sg"
  }
}

resource "aws_security_group" "web" {
  name        = "${var.project_name}-web-sg"
  description = "Web servers: HTTP from the ALB only, SSH from the bastion only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "HTTP from the ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  ingress {
    description     = "SSH from the bastion"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  egress {
    description = "All outbound (apt via NAT, MySQL to RDS)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-web-sg"
  }
}

resource "aws_security_group" "rds" {
  name        = "${var.project_name}-rds-sg"
  description = "MySQL from the web servers only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "MySQL from the web servers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }

  tags = {
    Name = "${var.project_name}-rds-sg"
  }
}
```

</details>

<details>
<summary><b>terraform/compute.tf</b> — EC2 key pair, bastion host in a public subnet, web servers in the private app subnets</summary>

```hcl
resource "aws_key_pair" "main" {
  key_name   = "${var.project_name}-key"
  public_key = file(pathexpand(var.public_key_path))
}

# ---------------------------------------------------------------------------
# Bastion host — the only SSH entry point, in a public subnet
# ---------------------------------------------------------------------------
resource "aws_instance" "bastion" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.bastion.id]
  key_name                    = aws_key_pair.main.key_name
  associate_public_ip_address = true

  tags = {
    Name = "${var.project_name}-bastion"
  }
}

# ---------------------------------------------------------------------------
# Web servers — private app subnets, one per AZ, configured later by Ansible
# ---------------------------------------------------------------------------
resource "aws_instance" "web" {
  count = var.web_instance_count

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.private_app[count.index % length(aws_subnet.private_app)].id
  vpc_security_group_ids = [aws_security_group.web.id]
  key_name               = aws_key_pair.main.key_name

  tags = {
    Name = "${var.project_name}-web-${count.index + 1}"
  }
}
```

</details>

<details>
<summary><b>terraform/alb.tf</b> — Application Load Balancer, target group, target attachments and HTTP listener</summary>

```hcl
resource "aws_lb" "main" {
  name               = "${var.project_name}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  tags = {
    Name = "${var.project_name}-alb"
  }
}

resource "aws_lb_target_group" "web" {
  name     = "${var.project_name}-web-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = {
    Name = "${var.project_name}-web-tg"
  }
}

resource "aws_lb_target_group_attachment" "web" {
  count = var.web_instance_count

  target_group_arn = aws_lb_target_group.web.arn
  target_id        = aws_instance.web[count.index].id
  port             = 80
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}
```

</details>

<details>
<summary><b>terraform/rds.tf</b> — DB subnet group and the Amazon RDS MySQL 8.0 instance</summary>

```hcl
resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-db-subnet-group"
  subnet_ids = aws_subnet.private_db[*].id

  tags = {
    Name = "${var.project_name}-db-subnet-group"
  }
}

resource "aws_db_instance" "main" {
  identifier        = "${var.project_name}-mysql"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = var.db_instance_class
  allocated_storage = 20
  storage_type      = "gp3"

  db_name  = var.db_name
  username = var.db_username
  password = var.db_password

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  multi_az               = var.db_multi_az
  publicly_accessible    = false

  # Lab settings — allow clean teardown with `terraform destroy`
  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name = "${var.project_name}-mysql"
  }
}
```

</details>

<details>
<summary><b>terraform/inventory.tf</b> — Renders the Ansible inventory from live infrastructure outputs on every apply</summary>

```hcl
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
```

</details>

<details>
<summary><b>terraform/outputs.tf</b> — ALB URL, bastion IP, web private IPs, RDS endpoint and ready-made SSH commands</summary>

```hcl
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
```

</details>

<details>
<summary><b>terraform/templates/inventory.tpl</b> — Template used to generate ansible/inventory/hosts.ini</summary>

```ini
# ---------------------------------------------------------------------------
# Ansible inventory — GENERATED BY TERRAFORM on every apply. Do not edit.
# Web servers are reached through the bastion via SSH ProxyCommand.
# ---------------------------------------------------------------------------

[bastion]
${bastion_public_ip}

[webservers]
${web_private_ips}

[all:vars]
ansible_user=ubuntu
ansible_ssh_private_key_file=${private_key_path}

[webservers:vars]
ansible_ssh_common_args='-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ProxyCommand="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i ${private_key_path} -W %h:%p -q ubuntu@${bastion_public_ip}"'

# Database connection details (the password is passed at runtime with -e)
db_host=${db_host}
db_name=${db_name}
db_user=${db_user}
```

</details>

<details>
<summary><b>terraform/terraform.tfvars.example</b> — Template to copy to terraform.tfvars (the real file is git-ignored so secrets never reach GitHub)</summary>

```hcl
# Copy this file to terraform.tfvars and fill in your values.
# terraform.tfvars is git-ignored so your secrets never reach GitHub.

aws_region   = "ap-south-1"
project_name = "three-tier"

# Restrict SSH to your own IP — find it with: curl https://checkip.amazonaws.com
# e.g. "203.0.113.10/32". Leaving 0.0.0.0/0 opens the bastion to the world.
allowed_ssh_cidr = "0.0.0.0/0"

# AWS "free plan" accounts only allow free-tier-eligible instance types
# (t3.micro) and cap EC2 at 4 vCPUs — that fits bastion + 1 web server.
# On a paid plan with a raised vCPU quota, set web_instance_count = 2 (or more).
instance_type      = "t3.micro"
web_instance_count = 1

# SSH key pair used for all EC2 instances (create with: ssh-keygen -t rsa -b 4096)
public_key_path  = "~/.ssh/id_rsa.pub"
private_key_path = "~/.ssh/id_rsa"

# Database settings — pick a strong password, minimum 8 characters
db_name     = "appdb"
db_username = "admin"
db_password = "CHANGE-ME-Str0ngPassw0rd"
```

</details>

---
## Prerequisites

- **AWS account** and an IAM user with programmatic access (access key + secret). For this lab, `AdministratorAccess` is simplest.
- **Terraform ≥ 1.5**, **Ansible ≥ 2.14**, **AWS CLI v2**
- A **Linux/macOS shell or WSL** — Ansible cannot run natively on Windows.
- Configure credentials: `aws configure` (this project was deployed to `ap-south-1`)
- Generate an SSH key pair if you don't have one:

  ```bash
  ssh-keygen -t rsa -b 4096
  ```

> **Windows / WSL note:** run the whole project (Terraform *and* Ansible) inside WSL, and keep the project folder in the WSL filesystem (e.g. `~/aws-three-tier-infra`), **not** under `/mnt/c/...`. Ansible refuses to load `ansible.cfg` from world-writable directories, and every `/mnt/c` path counts as one.

---

## Deployment — Part 1: Terraform (infrastructure)

```bash
cd terraform

# 1. Set your variables (db_password is required)
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars

# 2. Initialise providers
terraform init

# 3. Sanity checks
terraform fmt -check
terraform validate

# 4. Review the execution plan (~28 resources to add)
terraform plan

# 5. Build everything — takes 10–15 minutes (RDS is the slow part)
terraform apply

# 6. Note the outputs (ALB URL, bastion IP, RDS endpoint, SSH commands)
terraform output
```

`terraform apply` also **writes `ansible/inventory/hosts.ini` automatically**, filling in the bastion IP, the web servers' private IPs, and the RDS endpoint.

## Deployment — Part 2: Ansible (configuration)

Give the instances ~1 minute after `apply` to finish booting, then:

```bash
cd ../ansible

# 1. Check the generated inventory
cat inventory/hosts.ini

# 2. Test connectivity (tunnels through the bastion automatically)
ansible webservers -m ping

# 3. Configure everything — use the same password as in terraform.tfvars
ansible-playbook site.yml -e "db_password=YOUR_RDS_PASSWORD"
```

The playbook:

- **nginx role** — installs Nginx, deploys the templated sample app to `/var/www/app`, installs a custom server block, disables the default site, and starts + enables the service (a handler reloads Nginx on config changes).
- **mysql_client role** — installs the MySQL client and runs `SELECT VERSION()` against the RDS endpoint to prove web-tier → data-tier connectivity. The password travels via the `MYSQL_PWD` environment variable with `no_log` enabled, so it never appears in output.

---

## Verification

1. **App through the ALB** — open `terraform output -raw application_url` in a browser. This deployment runs `web_instance_count = 1` (see Challenges #8), so the *Server* badge shows a single server name. Raising the count to 2 makes refreshing alternate the badge between `three-tier-web-1` and `three-tier-web-2`, demonstrating load balancing across both AZs.
2. **Bastion access** —

   ```bash
   ssh -i ~/.ssh/id_rsa ubuntu@$(terraform output -raw bastion_public_ip)
   ```

3. **Private web server through the bastion** — copy the ready-made command:

   ```bash
   terraform output -raw ssh_to_web_via_bastion   # then run the printed command
   ```

   On the web server: `systemctl status nginx` and `curl -s localhost | head`.
4. **Database connectivity** — from the web server:

   ```bash
   mysql -h <rds_endpoint> -u admin -p -e "SELECT VERSION();"
   ```

   (endpoint: `terraform output -raw rds_endpoint`; this also already ran automatically in the playbook.)
5. **Target group health** — AWS Console → EC2 → Target Groups → `three-tier-web-tg` → Targets: every registered instance shows **healthy**.

---

## Screenshots — Deployment Evidence

All screenshots below were captured from the live deployment in `ap-south-1` (Mumbai).

### 1. Terraform Apply Output

`Apply complete!` together with the ALB URL, bastion IP and RDS endpoint outputs.

![Terraform apply output](screenshots/01-terraform-apply.png)

### 2. VPC

The custom VPC `three-tier-vpc` (`10.0.0.0/16`) with DNS support enabled.

![VPC](screenshots/02-vpc.png)

### 3. Subnets

All six subnets across two Availability Zones — 2 public, 2 private app, 2 private DB.

![Subnets](screenshots/03-subnets.png)

### 4. Route Tables

Public route table (`0.0.0.0/0` → IGW), private-app route table (`0.0.0.0/0` → NAT Gateway in the same AZ), and private-db route table (local routes only, no internet path).

![Route tables](screenshots/04-route-tables.png)

### 5. Internet Gateway

The IGW attached to the VPC, providing internet access for the public subnets.

![Internet Gateway](screenshots/05-internet-gateway.png)

### 6. NAT Gateway

NAT Gateway with its Elastic IP, giving the private app subnet outbound-only internet access for package installs.

![NAT Gateway](screenshots/06-nat-gateway.png)

### 7. Security Groups

The four least-privilege security groups — `alb-sg`, `bastion-sg`, `web-sg`, `rds-sg` — enforcing the tier-to-tier traffic rules.

![Security groups](screenshots/07-security-groups.png)

### 8. EC2 Instances

The bastion host in the public subnet and the Nginx web server in the private app subnet, both running.

![EC2 instances](screenshots/08-ec2-instances.png)

### 9. Bastion Host Login

SSH session into the bastion host from the allowed IP address.

![Bastion host login](screenshots/09-bastion-login.png)

### 10. Application Load Balancer

The internet-facing ALB in state **Active**, spanning both public subnets.

![Application Load Balancer](screenshots/10-alb.png)

### 11. Target Group Health Check

Target group `three-tier-web-tg` reporting the web server as **healthy** on the HTTP `/` health check.

![Target group health check](screenshots/11-target-group-healthy.png)

### 12. Amazon RDS MySQL Instance

RDS MySQL 8.0 in the private DB subnet group, status **Available** and not publicly accessible.

![Amazon RDS MySQL instance](screenshots/12-rds-instance.png)

### 13. Successful Ansible Playbook Execution

`PLAY RECAP` with `failed=0`. This run includes the successful `SELECT VERSION()` query against the RDS endpoint, which proves web tier → data tier connectivity.

![Ansible playbook execution](screenshots/13-ansible-play-recap.png)

### 14. Nginx Running on the Web Server

`systemctl status nginx` on the private web server, reached through the bastion host — the service is active and enabled on boot.

![Nginx running on the web server](screenshots/14-nginx-status.png)

### 15. Web Application Accessible Through the Load Balancer

The Ansible-deployed application served through the ALB DNS name, showing which web server handled the request.

![Web application via the load balancer](screenshots/15-app-via-alb.png)

---

## Cleanup — important for your AWS bill

The two NAT Gateways (~$0.09/h), ALB (~$0.023/h), RDS, and EC2 instances bill **hourly, even when idle** — roughly **$4+/day** all together. Destroy everything when you're done:

```bash
cd terraform
terraform destroy
```

---

## Challenges Encountered

1. **Ansible doesn't run on native Windows** — the control node must be Linux; solved by running the whole workflow inside WSL Ubuntu.
2. **Reaching instances that have no public IP** — the web servers live in private subnets, so Ansible tunnels through the bastion using an SSH `ProxyCommand` baked into the inventory. Terraform generates that inventory on every apply, so no IPs are ever copied by hand.
3. **`ansible.cfg` silently ignored under `/mnt/c`** — Ansible refuses config files in world-writable directories, and all Windows-mounted paths in WSL are world-writable. Fixed by keeping the project in the WSL home directory.
4. **Ordering between provisioning and configuration** — the web servers can only install packages once the NAT Gateway and private routes exist, and Ansible can only run after `terraform apply` finishes and the instances pass boot. Terraform's dependency graph handles the former; a short wait handles the latter.
5. **Secrets hygiene** — the DB password lives only in `terraform.tfvars` (git-ignored) and is handed to Ansible at runtime with `-e`; it is never rendered into the generated inventory, and the connectivity check masks it with `MYSQL_PWD` + `no_log`.
6. **Slow RDS lifecycle** — the MySQL instance takes ~10 minutes to create and destroy, which makes iteration slow; plan/validate locally before applying.
7. **New-account EC2 verification (`PendingVerification`)** — on a brand-new AWS account the very first `RunInstances` call was rejected while AWS validated the account ("normally resolved within minutes, up to 4 hours"). Everything else (VPC, ALB, RDS) created fine; re-running `terraform apply` after the validation email finished the job, since Terraform only creates what is missing.
8. **Free-plan account restrictions** — AWS "free plan" accounts cap EC2 at **4 vCPUs**, only allow **free-tier-eligible instance types** (t2.micro was rejected with `InvalidParameterCombination`; only t3.micro at 2 vCPU worked), and block in-place resizing (`FreeTierRestrictionError` on `ModifyInstanceAttribute`). With every usable type costing 2 vCPUs, the maximum is two instances — so this deployment runs `web_instance_count = 1` (bastion + one web server). The code supports any count: on a paid plan with a raised vCPU quota, set `web_instance_count = 2` and re-apply to get the full multi-instance setup.
