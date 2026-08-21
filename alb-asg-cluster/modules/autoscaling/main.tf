# ──────────────────────────────────────────────
# 启动模板
# ──────────────────────────────────────────────
resource "aws_launch_template" "web" {
  name_prefix   = "${var.project_name}-template-"
  image_id      = var.ami_id
  instance_type = var.instance_type

  vpc_security_group_ids = [var.ec2_sg_id]

  user_data = base64encode(<<-EOF
    #!/bin/bash
    # 等待网络就绪
    for i in {1..12}; do
      if curl -s --max-time 5 http://169.254.169.254/latest/meta-data/ > /dev/null 2>&1; then
        echo "Network is ready"
        break
      fi
      echo "Waiting for network... attempt $i"
      sleep 5
    done

    # Amazon Linux 2 用 yum！
    yum install -y httpd

    mkdir -p /var/www/html
    echo "<h1>Hello from $(hostname -f)</h1>" > /var/www/html/index.html

    systemctl enable httpd
    systemctl start httpd
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.project_name}-asg-instance"
    }
  }
}

# ──────────────────────────────────────────────
# Auto Scaling Group
# ──────────────────────────────────────────────
resource "aws_autoscaling_group" "web" {
  name                = "${var.project_name}-asg"
  vpc_zone_identifier = var.subnet_ids
  target_group_arns   = [var.target_group_arn]

  min_size         = var.min_size
  max_size         = var.max_size
  desired_capacity = var.desired_capacity

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest"
  }

  health_check_type         = "ELB"
  health_check_grace_period = 300

  tag {
    key                 = "Name"
    value               = "${var.project_name}-asg-instance"
    propagate_at_launch = true
  }

  # 确保 ALB 监听器创建完成后再启动 ASG
  depends_on = [var.listener_arn]
}
