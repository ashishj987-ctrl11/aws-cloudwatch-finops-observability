# AWS CloudWatch Deep Dive: Real-Time Observability & FinOps Auto-Remediation

An end-to-end, production-grade AWS CloudWatch reference architecture covering **Out-of-the-Box (OOTB) AWS infrastructure monitoring**, **OS/Application-level custom telemetry**, **CloudWatch Logs Insights**, and **automated Lambda-driven cost optimization**.

## Whiteboard Concepts Covered

| Concept | Problem Solved | Implementation in This Repo |
| :--- | :--- | :--- |
| **OOTB vs. Real-Life Metrics** | AWS hypervisors only see CPU and Network—they cannot see inside the OS for **RAM/Memory** usage. | Installs the **Unified CloudWatch Agent** on EC2 to collect `mem_used_percent` and `disk_used_percent`. |
| **Custom Application Metrics** | Infrastructure metrics don't tell you if your API is failing or slowing down. | A Python Flask API (`app/app.py`) pushes custom latency and error metrics via **Embedded Metric Format (EMF)**. |
| **CloudWatch Logs Insights** | Searching raw log files across servers is slow during an outage. | Streams structured JSON application logs to CloudWatch Logs for real-time querying. |
| **Real-Time SNS Alerting** | Teams need immediate alerts when real-life thresholds breach. | CloudWatch Alarms trigger **Amazon SNS** email alerts on high Memory saturation. |
| **FinOps Cost Optimization (Lambda)** | Paying 24/7 for idle EC2 instances wastes cloud budget. | When CloudWatch detects sustained low CPU (`< 5%`), an alarm triggers an **AWS Lambda** function that stops the idle EC2 instance. |

## Quick Start Deployment

1. Deploy the infrastructure:
   ```bash
   cd terraform
   terraform init
   terraform apply -var="alert_email=your-email@example.com"

Confirm the AWS SNS subscription email sent to your inbox.

Generate live API traffic:
curl http://<EC2_PUBLIC_IP>:5000/process

Tear down all resources when finished:
terraform destroy -var="alert_email=your-email@example.com"

## Live Proof of Work (AWS Console)

### 1. Real-Time CloudWatch Logs Insights Query
![CloudWatch Logs Insights](images/logs-insights.png)

### 2. Unified CloudWatch Executive Dashboard
![CloudWatch Dashboard](images/dashboard.png)
