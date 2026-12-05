#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${TMP_DIR}"
  if [[ "${CLEANUP_ON_EXIT:-0}" == "1" ]]; then
    docker compose -f "${ROOT_DIR}/docker-compose.yml" down -v --remove-orphans >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

export AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_DEFAULT_REGION="${AWS_REGION}"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}"
export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"

port_in_use() {
  python3 - "$1" <<'PY'
import socket, sys
port = int(sys.argv[1])
with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
    sock.settimeout(0.5)
    sys.exit(0 if sock.connect_ex(("127.0.0.1", port)) == 0 else 1)
PY
}

detect_localstack_port() {
  if [[ -n "${LOCALSTACK_PORT:-}" ]]; then
    echo "${LOCALSTACK_PORT}"
    return
  fi

  local running_port
  running_port="$(docker inspect -f '{{(index (index .NetworkSettings.Ports "4566/tcp") 0).HostPort}}' serverless-pdf-localstack 2>/dev/null || true)"
  if [[ -n "${running_port}" ]]; then
    echo "${running_port}"
    return
  fi

  if port_in_use 4566; then
    echo "14566"
    return
  fi

  echo "4566"
}

LOCALSTACK_PORT="$(detect_localstack_port)"
export LOCALSTACK_PORT
export AWS_ENDPOINT_URL="${AWS_ENDPOINT_URL:-http://127.0.0.1:${LOCALSTACK_PORT}}"

echo "==> [1/6] Starting LocalStack on ${AWS_ENDPOINT_URL}..."
docker compose -f "${ROOT_DIR}/docker-compose.yml" up -d --wait

echo "==> Waiting for LocalStack services (s3, lambda, sqs, iam, logs, sts)..."
for _ in $(seq 1 30); do
  if curl -fsS --noproxy '*' "${AWS_ENDPOINT_URL}/_localstack/health" | python3 -c '
import json, sys
data = json.load(sys.stdin)
services = data.get("services", {})
required = ["s3", "lambda", "sqs", "iam", "logs", "sts"]
ok = all(services.get(s) in ("available", "running") for s in required)
sys.exit(0 if ok else 1)
'; then
    break
  fi
  sleep 2
done

echo "==> [2/6] Building Lambda shaded JAR and running unit tests..."
mvn -f "${ROOT_DIR}/backend/pom.xml" -B test package

echo "==> [3/6] Applying Terraform infrastructure..."
terraform -chdir="${ROOT_DIR}/infra" init -input=false
TF_VAR_aws_endpoint_url="${AWS_ENDPOINT_URL}" \
TF_VAR_aws_region="${AWS_REGION}" \
  terraform -chdir="${ROOT_DIR}/infra" apply -auto-approve -input=false

UPLOADS_BUCKET="$(terraform -chdir="${ROOT_DIR}/infra" output -raw uploads_bucket_name)"
RESULTS_QUEUE_URL="$(terraform -chdir="${ROOT_DIR}/infra" output -raw results_queue_url)"
DLQ_URL="$(terraform -chdir="${ROOT_DIR}/infra" output -raw dlq_url)"

aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs purge-queue --queue-url "${RESULTS_QUEUE_URL}" >/dev/null 2>&1 || true
aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs purge-queue --queue-url "${DLQ_URL}" >/dev/null 2>&1 || true

echo "==> [4/6] Generating and uploading valid 2-page PDF to s3://${UPLOADS_BUCKET}/uploads/sample.pdf..."
python3 - "${TMP_DIR}/sample.pdf" <<'PY'
import sys

out_path = sys.argv[1]
objects = [
    b"1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
    b"2 0 obj\n<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>\nendobj\n",
    b"3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>\nendobj\n",
    b"4 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>\nendobj\n",
    b"5 0 obj\n<< /Title (E2E Sample PDF) /Author (Verify Script) >>\nendobj\n",
]

buf = bytearray(b"%PDF-1.4\n")
offsets = [0]
for obj in objects:
    offsets.append(len(buf))
    buf.extend(obj)

xref_pos = len(buf)
buf.extend(f"xref\n0 {len(objects) + 1}\n".encode("ascii"))
buf.extend(b"0000000000 65535 f \n")
for off in offsets[1:]:
    buf.extend(f"{off:010d} 00000 n \n".encode("ascii"))

buf.extend(
    f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R /Info 5 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii")
)
with open(out_path, "wb") as f:
    f.write(buf)
PY

aws --endpoint-url "${AWS_ENDPOINT_URL}" s3 cp "${TMP_DIR}/sample.pdf" "s3://${UPLOADS_BUCKET}/uploads/sample.pdf"

echo "==> [5/6] Polling Results SQS queue (${RESULTS_QUEUE_URL})..."
RESULTS_VERIFIED=0
for _ in $(seq 1 60); do
  RESULTS_MSG="$(aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs receive-message \
    --queue-url "${RESULTS_QUEUE_URL}" \
    --max-number-of-messages 1 \
    --wait-time-seconds 2 \
    --output json)"
  if [[ -z "${RESULTS_MSG}" ]]; then
    continue
  fi
  if python3 - "${RESULTS_MSG}" "${UPLOADS_BUCKET}" <<'PY'
import json, sys
payload = json.loads(sys.argv[1])
bucket = sys.argv[2]
messages = payload.get("Messages", [])
if not messages:
    sys.exit(1)
body = json.loads(messages[0]["Body"])
assert body["bucket"] == bucket, f"unexpected bucket: {body}"
assert body["key"] == "uploads/sample.pdf", f"unexpected key: {body}"
assert body["pageCount"] == 2, f"unexpected pageCount: {body}"
assert body["title"] == "E2E Sample PDF", f"unexpected title: {body}"
assert body["author"] == "Verify Script", f"unexpected author: {body}"
assert body["status"] == "PROCESSED", f"unexpected status: {body}"
assert body["sizeBytes"] > 0, f"unexpected sizeBytes: {body}"
assert body["processedAt"], f"missing processedAt: {body}"
print("PASS: Valid PDF report verified ->", json.dumps(body))
PY
  then
    RECEIPT_HANDLE="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["Messages"][0]["ReceiptHandle"])' "${RESULTS_MSG}")"
    aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs delete-message --queue-url "${RESULTS_QUEUE_URL}" --receipt-handle "${RECEIPT_HANDLE}"
    RESULTS_VERIFIED=1
    break
  fi
done

if [[ "${RESULTS_VERIFIED}" != "1" ]]; then
  echo "FAIL: Timed out waiting for valid PDF report in Results SQS queue" >&2
  exit 1
fi

echo "==> [6/6] Uploading corrupted PDF to s3://${UPLOADS_BUCKET}/uploads/corrupted.pdf..."
echo "==> Waiting for async Lambda retries (maximum_retry_attempts=2, ~3 min backoff) and DLQ delivery..."
printf "not-a-pdf" > "${TMP_DIR}/corrupted.pdf"
aws --endpoint-url "${AWS_ENDPOINT_URL}" s3 cp "${TMP_DIR}/corrupted.pdf" "s3://${UPLOADS_BUCKET}/uploads/corrupted.pdf"

DLQ_VERIFIED=0
for _ in $(seq 1 130); do
  DLQ_MSG="$(aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs receive-message \
    --queue-url "${DLQ_URL}" \
    --max-number-of-messages 1 \
    --wait-time-seconds 2 \
    --output json)"
  if [[ -z "${DLQ_MSG}" ]]; then
    continue
  fi
  if python3 - "${DLQ_MSG}" <<'PY'
import json, sys
payload = json.loads(sys.argv[1])
messages = payload.get("Messages", [])
if not messages:
    sys.exit(1)
body = json.loads(messages[0]["Body"])
req_ctx = body.get("requestContext", {})
resp_payload = body.get("responsePayload", {})
raw_body = json.dumps(body)
assert "corrupted.pdf" in raw_body, f"DLQ message did not reference corrupted.pdf: {raw_body}"
assert req_ctx.get("condition") == "RetriesExhausted", f"Unexpected condition: {req_ctx}"
assert req_ctx.get("approximateInvokeCount") == 3, f"Unexpected invoke count: {req_ctx}"
assert resp_payload.get("errorType") == "com.serverless.pdf.PdfExtractionException", f"Unexpected errorType: {resp_payload}"
print("PASS: Corrupted PDF routed to DLQ after 3 attempts ->", json.dumps({
    "condition": req_ctx.get("condition"),
    "approximateInvokeCount": req_ctx.get("approximateInvokeCount"),
    "errorType": resp_payload.get("errorType"),
    "errorMessage": resp_payload.get("errorMessage"),
}))
PY
  then
    DLQ_RECEIPT="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["Messages"][0]["ReceiptHandle"])' "${DLQ_MSG}")"
    aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs delete-message --queue-url "${DLQ_URL}" --receipt-handle "${DLQ_RECEIPT}"
    DLQ_VERIFIED=1
    break
  fi
done

if [[ "${DLQ_VERIFIED}" != "1" ]]; then
  echo "FAIL: Timed out waiting for corrupted PDF message in DLQ" >&2
  exit 1
fi

STRAY_RESULTS="$(aws --endpoint-url "${AWS_ENDPOINT_URL}" sqs receive-message \
  --queue-url "${RESULTS_QUEUE_URL}" \
  --max-number-of-messages 5 \
  --wait-time-seconds 2 \
  --output json)"
if [[ -n "${STRAY_RESULTS}" ]]; then
  python3 - "${STRAY_RESULTS}" <<'PY'
import json, sys
payload = json.loads(sys.argv[1])
messages = payload.get("Messages", [])
assert len(messages) == 0, f"Expected no Results queue messages for corrupted PDF, found: {messages}"
PY
fi
echo "PASS: Results queue remained empty for corrupted PDF"
echo "==> All end-to-end checks passed!"
