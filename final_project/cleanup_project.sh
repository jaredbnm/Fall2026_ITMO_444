#!/bin/bash
set -euo pipefail
export AWS_PAGER=""
cd "$(dirname "$0")"
export $(grep -v '^#' .env | xargs)

read -r -p "Permanently delete the SNS topic and Gemini parameter? (yes/no) " ANSWER
[ "$ANSWER" = "yes" ] || exit 1

echo "== Deleting SNS topic =="
aws sns delete-topic --topic-arn "$SNS_TOPIC_ARN" --region "$AWS_REGION"

echo "== Deleting SSM parameter =="
aws ssm delete-parameter --name "$GEMINI_KEY_PARAM" --region "$AWS_REGION"

echo "Done."