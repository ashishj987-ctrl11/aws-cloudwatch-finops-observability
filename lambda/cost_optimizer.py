import json
import os
import boto3

ec2 = boto3.client("ec2")
sns = boto3.client("sns")

def lambda_handler(event, context):
    sns_topic_arn = os.environ["SNS_TOPIC_ARN"]
    
    sns_message = json.loads(event["Records"][0]["Sns"]["Message"])
    alarm_name = sns_message["AlarmName"]
    dimensions = sns_message["Trigger"]["Dimensions"]
    
    instance_id = next(
        (d["value"] for d in dimensions if d["name"] == "InstanceId"), None
    )

    if not instance_id:
        return {"status": "No InstanceId found in alarm dimensions"}

    ec2.stop_instances(InstanceIds=[instance_id])

    report = (
        f"FINOPS AUTO-REMEDIATION TRIGGERED\n"
        f"Alarm: {alarm_name}\n"
        f"Action: Stopped idle EC2 instance ({instance_id}) to prevent wasted spend.\n"
        f"Reason: Sustained low CPU utilization detected by CloudWatch."
    )

    sns.publish(
        TopicArn=sns_topic_arn,
        Subject=f"[FinOps Savings] Stopped Idle EC2 {instance_id}",
        Message=report
    )

    return {"status": "SUCCESS", "stopped_instance": instance_id}
