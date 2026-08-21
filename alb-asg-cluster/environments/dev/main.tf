# ──────────────────────────────────────────────
# 数据源：获取最新的 Amazon Linux 2 AMI
# ──────────────────────────────────────────────
data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ──────────────────────────────────────────────
# 模块：网络层（VPC, 子网, IGW, 路由表）
# ──────────────────────────────────────────────
module "networking" {
  source = "../../modules/networking"

  project_name  = var.project_name
  vpc_cidr      = var.vpc_cidr
  subnet_a_cidr = var.subnet_a_cidr
  subnet_c_cidr = var.subnet_c_cidr
  az_a          = "${var.aws_region}a"
  az_c          = "${var.aws_region}c"
}

# ──────────────────────────────────────────────
# 模块：安全组（ALB SG + EC2 SG）
# ──────────────────────────────────────────────
module "security" {
  source = "../../modules/security"

  project_name = var.project_name
  vpc_id       = module.networking.vpc_id
}

# ──────────────────────────────────────────────
# 模块：负载均衡（ALB, 目标组, 监听器）
# ──────────────────────────────────────────────
module "loadbalancing" {
  source = "../../modules/loadbalancing"

  project_name = var.project_name
  vpc_id       = module.networking.vpc_id
  subnet_ids   = module.networking.subnet_ids
  alb_sg_id    = module.security.alb_sg_id
}

# ──────────────────────────────────────────────
# 模块：弹性伸缩（启动模板, ASG）
# ──────────────────────────────────────────────
module "autoscaling" {
  source = "../../modules/autoscaling"

  project_name     = var.project_name
  ami_id           = data.aws_ami.amazon_linux_2.id
  instance_type    = var.instance_type
  ec2_sg_id        = module.security.ec2_sg_id
  subnet_ids       = module.networking.subnet_ids
  target_group_arn = module.loadbalancing.target_group_arn
  listener_arn     = module.loadbalancing.listener_arn
  min_size         = var.min_size
  max_size         = var.max_size
  desired_capacity = var.desired_capacity
}
