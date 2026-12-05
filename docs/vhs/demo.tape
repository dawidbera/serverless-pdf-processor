Output docs/assets/demo.gif

Require aws
Require terraform
Require python3

Set Shell "bash"
Set FontSize 14
Set Width 1200
Set Height 720
Set Padding 20
Set TypingSpeed 35ms

Hide
Type `export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test`
Enter
Type `LS_PORT=$(docker inspect -f '{{(index (index .NetworkSettings.Ports "4566/tcp") 0).HostPort}}' serverless-pdf-localstack 2>/dev/null || echo 4566)`
Enter
Type `export AWS_ENDPOINT_URL="http://127.0.0.1:${LS_PORT}"`
Enter
Type `RESULTS_URL=$(terraform -chdir=infra output -raw results_queue_url)`
Enter
Type `aws --endpoint-url "$AWS_ENDPOINT_URL" sqs purge-queue --queue-url "$RESULTS_URL" >/dev/null 2>&1 || true`
Enter
Type `clear`
Enter
Sleep 1s
Show

Type `# 1. Inspect Terraform outputs for S3, Lambda, and SQS`
Enter
Type `terraform -chdir=infra output`
Enter
Sleep 2s

Type `# 2. Generate and upload a 2-page PDF to S3 (triggers Java Lambda)`
Enter
Type `python3 scripts/generate_demo_pdf.py /tmp/demo.pdf`
Enter
Sleep 1s
Type `aws --endpoint-url "$AWS_ENDPOINT_URL" s3 cp /tmp/demo.pdf s3://pdf-uploads/uploads/demo.pdf`
Enter
Sleep 4s

Type `# 3. Read the JSON metadata report from SQS Results queue`
Enter
Type `aws --endpoint-url "$AWS_ENDPOINT_URL" sqs receive-message --queue-url "$RESULTS_URL" --wait-time-seconds 5 --query 'Messages[0].Body' --output text | python3 -m json.tool`
Enter
Sleep 3s

Type `# 4. Verify async retry and DLQ failure destination config`
Enter
Type `aws --endpoint-url "$AWS_ENDPOINT_URL" lambda get-function-event-invoke-config --function-name pdf-processor`
Enter
Sleep 3s
