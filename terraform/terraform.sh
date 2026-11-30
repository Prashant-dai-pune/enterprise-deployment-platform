#!/bin/bash

set -e

ACTION=$1
ENV=$2

########################################
# Validate Inputs
########################################

if [[ ! "$ACTION" =~ ^(init|plan|apply|destroy)$ ]]; then
    echo "Usage: $0 {init|plan|apply|destroy} {dev|stg|prd}"
    exit 1
fi

if [[ ! "$ENV" =~ ^(dev|stg|prd)$ ]]; then
    echo "Usage: $0 {init|plan|apply|destroy} {dev|stg|prd}"
    exit 1
fi

########################################
# Common Variables
########################################

BACKEND_CONFIG="environments/${ENV}/backend.hcl"
TFVARS="environments/${ENV}/terraform.tfvars"
PLAN_FILE="tfplan"

########################################
# Banner
########################################

echo "============================================================"
echo "Terraform Action : $ACTION"
echo "Environment      : $ENV"
echo "============================================================"

########################################
# Execute Action
########################################

case "$ACTION" in

init)

    terraform fmt -recursive

    terraform init \
        -input=false \
        -backend-config="$BACKEND_CONFIG"

    terraform validate

    ;;

plan)

    terraform fmt -check -recursive

    terraform init \
        -input=false \
        -backend-config="$BACKEND_CONFIG"

    terraform validate

    terraform plan \
        -input=false \
        -var-file="$TFVARS" \
        -out="$PLAN_FILE"

    terraform show -no-color "$PLAN_FILE" > "${PLAN_FILE}.txt"

    echo "Saved binary plan : $PLAN_FILE"
    echo "Readable plan     : ${PLAN_FILE}.txt"

    ;;

apply)

    terraform init \
        -input=false \
        -backend-config="$BACKEND_CONFIG"

    terraform validate

    terraform apply \
        -input=false \
        -var-file="$TFVARS"

    ;;

destroy)

    terraform init \
        -input=false \
        -backend-config="$BACKEND_CONFIG"

    terraform destroy \
        -input=false \
        -var-file="$TFVARS"

    ;;

esac

echo
echo "============================================================"
echo "Completed : $ACTION"
echo "============================================================"
