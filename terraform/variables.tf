variable "aws_region" {
  description = "AWS deployment region"
  type        = string
  default     = "us-east-1"
}

variable "alert_email" {
  description = "Email address for SNS operational and FinOps alerts"
  type        = string
}
