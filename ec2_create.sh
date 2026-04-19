#!/bin/bash
# ==============================================================================
# create_ec2.sh — Automated EC2 Instance Launcher
# Author  : Vaibhav
# Usage   : ./create_ec2.sh [--config config.env]
# ==============================================================================

set -euo pipefail

# ─────────────────────────────────────────────
# CONFIGURATION — Edit these or pass via env
# ─────────────────────────────────────────────
AMI_ID="${AMI_ID:-ami-07062e2a343acc423}"
INSTANCE_TYPE="${INSTANCE_TYPE:-t2.micro}"
KEY_NAME="${KEY_NAME:-shell-scripting}"
SUBNET_ID="${SUBNET_ID:-subnet-07a5fb54a7e6f83cc}"
SECURITY_GROUP_IDS="${SECURITY_GROUP_IDS:-sg-074785dc280cf7671}"
INSTANCE_NAME="${INSTANCE_NAME:-Shell-Script-EC2-New}"
AWS_REGION="${AWS_REGION:-us-east-2}"
MAX_WAIT_SECONDS="${MAX_WAIT_SECONDS:-300}"   # 5-minute timeout for instance readiness

# ─────────────────────────────────────────────
# COLORS for pretty output
# ─────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# ─────────────────────────────────────────────
# FUNCTION: Check if AWS CLI is installed
# ─────────────────────────────────────────────
check_awscli() {
    if command -v aws &>/dev/null; then
        log_success "AWS CLI already installed: $(aws --version 2>&1)"
        return 0
    else
        return 1
    fi
}

# ─────────────────────────────────────────────
# FUNCTION: Install AWS CLI v2 (Linux only)
# ─────────────────────────────────────────────
install_awscli() {
    log_info "Installing AWS CLI v2..."

    local tmp_dir
    tmp_dir=$(mktemp -d)   # Safe temp directory — auto-cleaned on exit
    trap 'rm -rf "$tmp_dir"' EXIT

    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" \
        -o "$tmp_dir/awscliv2.zip"

    sudo apt-get install -y unzip &>/dev/null

    unzip -q "$tmp_dir/awscliv2.zip" -d "$tmp_dir"

    # Update if already exists, else fresh install
    if [[ -d /usr/local/aws-cli/v2 ]]; then
        sudo "$tmp_dir/aws/install" --update
    else
        sudo "$tmp_dir/aws/install"
    fi

    log_success "AWS CLI installed: $(aws --version 2>&1)"
}

# ─────────────────────────────────────────────
# FUNCTION: Validate required parameters
# ─────────────────────────────────────────────
validate_inputs() {
    local errors=0

    [[ -z "$AMI_ID" ]]              && { log_error "AMI_ID is not set.";              ((errors++)); }
    [[ -z "$INSTANCE_TYPE" ]]       && { log_error "INSTANCE_TYPE is not set.";       ((errors++)); }
    [[ -z "$KEY_NAME" ]]            && { log_error "KEY_NAME is not set.";            ((errors++)); }
    [[ -z "$SUBNET_ID" ]]           && { log_error "SUBNET_ID is not set.";           ((errors++)); }
    [[ -z "$SECURITY_GROUP_IDS" ]]  && { log_error "SECURITY_GROUP_IDS is not set.";  ((errors++)); }
    [[ -z "$INSTANCE_NAME" ]]       && { log_error "INSTANCE_NAME is not set.";       ((errors++)); }

    if (( errors > 0 )); then
        log_error "$errors validation error(s) found. Aborting."
        exit 1
    fi

    log_success "All input parameters validated."
}

# ─────────────────────────────────────────────
# FUNCTION: Verify AWS credentials are working
# ─────────────────────────────────────────────
check_aws_credentials() {
    log_info "Verifying AWS credentials..."
    if ! aws sts get-caller-identity --region "$AWS_REGION" &>/dev/null; then
        log_error "AWS credentials are invalid or not configured."
        log_error "Run 'aws configure' and try again."
        exit 1
    fi
    log_success "AWS credentials OK."
}

# ─────────────────────────────────────────────
# FUNCTION: Wait for instance to reach 'running'
#           with a configurable timeout
# ─────────────────────────────────────────────
wait_for_instance() {
    local instance_id="$1"
    local elapsed=0
    local interval=10

    log_info "Waiting for $instance_id to reach 'running' state (timeout: ${MAX_WAIT_SECONDS}s)..."

    while true; do
        local state
        state=$(aws ec2 describe-instances \
            --instance-ids "$instance_id" \
            --region "$AWS_REGION" \
            --query 'Reservations[0].Instances[0].State.Name' \
            --output text 2>/dev/null)

        case "$state" in
            running)
                log_success "Instance $instance_id is now running."
                return 0
                ;;
            terminated|shutting-down)
                log_error "Instance $instance_id entered unexpected state: $state"
                exit 1
                ;;
            *)
                log_info "Current state: '$state' — retrying in ${interval}s... (${elapsed}s elapsed)"
                ;;
        esac

        if (( elapsed >= MAX_WAIT_SECONDS )); then
            log_error "Timeout! Instance $instance_id did not reach 'running' within ${MAX_WAIT_SECONDS}s."
            exit 1
        fi

        sleep "$interval"
        (( elapsed += interval ))
    done
}

# ─────────────────────────────────────────────
# FUNCTION: Create the EC2 instance
# ─────────────────────────────────────────────
create_ec2_instance() {
    log_info "Launching EC2 instance..."
    log_info "  AMI           : $AMI_ID"
    log_info "  Instance Type : $INSTANCE_TYPE"
    log_info "  Key Pair      : $KEY_NAME"
    log_info "  Subnet        : $SUBNET_ID"
    log_info "  Security Group: $SECURITY_GROUP_IDS"
    log_info "  Name          : $INSTANCE_NAME"
    log_info "  Region        : $AWS_REGION"

    # Split SECURITY_GROUP_IDS by space to support multiple SGs correctly
    read -ra sg_array <<< "$SECURITY_GROUP_IDS"

    local instance_id
    instance_id=$(aws ec2 run-instances \
        --image-id "$AMI_ID" \
        --instance-type "$INSTANCE_TYPE" \
        --key-name "$KEY_NAME" \
        --subnet-id "$SUBNET_ID" \
        --security-group-ids "${sg_array[@]}" \
        --region "$AWS_REGION" \
        --tag-specifications \
            "ResourceType=instance,Tags=[{Key=Name,Value=$INSTANCE_NAME},{Key=CreatedBy,Value=create_ec2.sh}]" \
        --query 'Instances[0].InstanceId' \
        --output text
    )

    if [[ -z "$instance_id" || "$instance_id" == "None" ]]; then
        log_error "Failed to retrieve instance ID. Check your parameters."
        exit 1
    fi

    log_success "Instance $instance_id created successfully."

    # Fetch and show public IP after it's running
    wait_for_instance "$instance_id"

    local public_ip
    public_ip=$(aws ec2 describe-instances \
        --instance-ids "$instance_id" \
        --region "$AWS_REGION" \
        --query 'Reservations[0].Instances[0].PublicIpAddress' \
        --output text 2>/dev/null || echo "N/A")

    echo ""
    echo -e "${GREEN}══════════════════════════════════════════${NC}"
    echo -e "${GREEN}  ✅ EC2 Instance Ready!${NC}"
    echo -e "${GREEN}══════════════════════════════════════════${NC}"
    echo -e "  Instance ID : ${YELLOW}$instance_id${NC}"
    echo -e "  Public IP   : ${YELLOW}$public_ip${NC}"
    echo -e "  Region      : ${YELLOW}$AWS_REGION${NC}"
    echo -e "  SSH Command : ${BLUE}ssh -i ~/.ssh/$KEY_NAME.pem ec2-user@$public_ip${NC}"
    echo -e "${GREEN}══════════════════════════════════════════${NC}"
}

# ─────────────────────────────────────────────
# MAIN ENTRY POINT
# ─────────────────────────────────────────────
main() {
    echo -e "${BLUE}"
    echo "╔══════════════════════════════════════════╗"
    echo "║        AWS EC2 Instance Launcher         ║"
    echo "╚══════════════════════════════════════════╝"
    echo -e "${NC}"

    # Step 1: Ensure AWS CLI is installed (only installs if missing)
    if ! check_awscli; then
        install_awscli
    fi

    # Step 2: Validate all inputs before doing anything
    validate_inputs

    # Step 3: Confirm credentials work
    check_aws_credentials

    # Step 4: Launch the instance
    create_ec2_instance
}

main "$@"
