provider "aws" {
  region = var.aws_region
}

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_sns_topic" "ops_alerts" {
  name = "cloudwatch-realtime-ops-alerts"
}

resource "aws_sns_topic_subscription" "email_sub" {
  topic_arn = aws_sns_topic.ops_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_sns_topic" "finops_trigger" {
  name = "cloudwatch-finops-remediation-topic"
}

resource "aws_iam_role" "ec2_cw_role" {
  name = "cw-deep-dive-ec2-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = join(".", ["ec2", "amazonaws", "com"]) }

    }]
  })
}

resource "aws_iam_role_policy_attachment" "cw_agent_attach" {
  role       = aws_iam_role.ec2_cw_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "cw-deep-dive-ec2-profile"
  role = aws_iam_role.ec2_cw_role.name
}

resource "aws_security_group" "app_sg" {
  name = "cw-realtime-app-sg"
  ingress {
    from_port   = 5000
    to_port     = 5000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "app_server" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = "t3.micro"
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name
  vpc_security_group_ids = [aws_security_group.app_sg.id]

  user_data = <<-EOF
              #!/bin/bash
              yum update -y
              yum install -y python3-pip amazon-cloudwatch-agent stress
              pip3 install flask psutil

              mkdir -p /opt/realtime-app
              cat << 'PYAPP' > /opt/realtime-app/app.py
              ${file("${path.module}/../app/app.py")}
              PYAPP

              cat << 'CWCFG' > /opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json
              ${file("${path.module}/../config/cw_agent_config.json")}
              CWCFG

              /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
                -a fetch-config -m ec2 -s \
                -c file:/opt/aws/amazon-cloudwatch-agent/etc/amazon-cloudwatch-agent.json

              nohup python3 /opt/realtime-app/app.py > /dev/null 2>&1 &
              EOF

  tags = {
    Name = "CW-DeepDive-AppServer"
  }
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda/cost_optimizer.py"
  output_path = "${path.module}/cost_optimizer.zip"
}

resource "aws_iam_role" "lambda_finops_role" {
  name = "cw-finops-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = join(".", ["lambda", "amazonaws", "com"]) }

    }]
  })
}

resource "aws_iam_role_policy" "lambda_finops_policy" {
  name = "cw-finops-permissions"
  role = aws_iam_role.lambda_finops_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:StopInstances", "ec2:DescribeInstances"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.ops_alerts.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "*"
      }
    ]
  })
}

resource "aws_lambda_function" "cost_optimizer" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "ec2-idle-cost-optimizer"
  role             = aws_iam_role.lambda_finops_role.arn
  handler          = "cost_optimizer.lambda_handler"
  runtime          = "python3.12"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  environment {
    variables = {
      SNS_TOPIC_ARN = aws_sns_topic.ops_alerts.arn
    }
  }
}

resource "aws_sns_topic_subscription" "lambda_sub" {
  topic_arn = aws_sns_topic.finops_trigger.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.cost_optimizer.arn
}

resource "aws_lambda_permission" "allow_sns" {
  statement_id  = "AllowExecutionFromSNS"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.cost_optimizer.function_name
  principal     = join(".", ["sns", "amazonaws", "com"])
  source_arn    = aws_sns_topic.finops_trigger.arn
}

resource "aws_cloudwatch_metric_alarm" "high_memory_alarm" {
  alarm_name          = "RealLife-High-EC2-Memory"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "mem_used_percent"
  namespace           = "RealTimeApp/EC2OSMetrics"
  period              = 60
  statistic           = "Average"
  threshold           = 75
  alarm_description   = "Fires when OS-level EC2 RAM exceeds 75%"
  dimensions          = { InstanceId = aws_instance.app_server.id }
  alarm_actions       = [aws_sns_topic.ops_alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "idle_ec2_cost_alarm" {
  alarm_name          = "FinOps-Idle-EC2-AutoStop"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 5
  alarm_description   = "Triggers Lambda to stop EC2 when CPU stays below 5% for 15 mins"
  dimensions          = { InstanceId = aws_instance.app_server.id }
  alarm_actions       = [aws_sns_topic.finops_trigger.arn]
}

resource "aws_cloudwatch_dashboard" "main_dashboard" {
  dashboard_name = "CloudWatch-DeepDive-Observability"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6,
        properties = {
          title   = "OOTB CPU vs. Real-Life Memory (%)"
          region  = var.aws_region
          stat    = "Average"
          period  = 60
          metrics = [
            ["AWS/EC2", "CPUUtilization", "InstanceId", aws_instance.app_server.id],
            ["RealTimeApp/EC2OSMetrics", "mem_used_percent", "InstanceId", aws_instance.app_server.id]
          ]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6,
        properties = {
          title   = "Custom App Metrics: API Latency (ms)"
          region  = var.aws_region
          stat    = "p95"
          period  = 60
          metrics = [
            ["RealTimeApp/CustomMetrics", "APILatency", "Service", "PaymentAPI", "Environment", "Production"]
          ]
        }
      }
    ]
  })
}

output "app_endpoint" {
  value = "http://${aws_instance.app_server.public_ip}:5000/process"
}
