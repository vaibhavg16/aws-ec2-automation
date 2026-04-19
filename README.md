# 🚀 AWS EC2 Automation

A shell script to automatically launch an AWS EC2 instance with validation, credential checks, and real-time status waiting.

## Features
- Auto-installs AWS CLI if missing
- Validates all inputs before running
- Verifies AWS credentials
- Waits for instance to be running with timeout
- Displays Instance ID, Public IP and SSH command

## Usage
```bash
./ec2_create.sh
```

## Override Variables
```bash
AMI_ID="ami-xxxx" INSTANCE_TYPE="t3.small" ./ec2_create.sh
```
