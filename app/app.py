import json
import os
import random
import time
import uuid
import psutil
from flask import Flask, jsonify

app = Flask(__name__)
LOG_FILE = "/var/log/payment_api.log"

def write_telemetry(payload):
    with open(LOG_FILE, "a") as f:
        f.write(json.dumps(payload) + "\n")

def emit_custom_metric(metric_name, value, unit):
    emf_record = {
        "_aws": {
            "Timestamp": int(time.time() * 1000),
            "CloudWatchMetrics": [
                {
                    "Namespace": "RealTimeApp/CustomMetrics",
                    "Dimensions": [["Service", "Environment"]],
                    "Metrics": [{"Name": metric_name, "Unit": unit}]
                }
            ]
        },
        "Service": "PaymentAPI",
        "Environment": "Production",
        metric_name: value
    }
    write_telemetry(emf_record)

@app.route("/process", methods=["GET"])
def process_request():
    start = time.time()
    request_id = str(uuid.uuid4())[:8]
    
    time.sleep(random.uniform(0.05, 0.35))
    is_error = random.random() < 0.15
    status = "ERROR" if is_error else "SUCCESS"
    
    latency_ms = round((time.time() - start) * 1000, 2)
    mem_used_mb = round(psutil.virtual_memory().used / (1024 * 1024), 2)

    write_telemetry({
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "request_id": request_id,
        "endpoint": "/process",
        "status": status,
        "latency_ms": latency_ms,
        "memory_mb": mem_used_mb
    })

    emit_custom_metric("APILatency", latency_ms, "Milliseconds")
    if is_error:
        emit_custom_metric("APIErrors", 1, "Count")

    return jsonify({
        "request_id": request_id,
        "status": status,
        "latency_ms": latency_ms,
        "ec2_memory_mb": mem_used_mb
    }), (500 if is_error else 200)

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
