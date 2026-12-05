SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

AWS_ENDPOINT_URL ?= http://localhost:4566
AWS_REGION ?= us-east-1
AWS_ACCESS_KEY_ID ?= test
AWS_SECRET_ACCESS_KEY ?= test

export AWS_ENDPOINT_URL AWS_REGION AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
export AWS_DEFAULT_REGION := $(AWS_REGION)

.PHONY: help up down logs build test validate deploy destroy verify-e2e

help:
	@printf "Targets:\n"
	@printf "  up          Start LocalStack container and wait for healthcheck\n"
	@printf "  down        Stop LocalStack container and remove volumes\n"
	@printf "  logs        Follow LocalStack container logs\n"
	@printf "  build       Build shaded Java Lambda JAR with Maven\n"
	@printf "  test        Run Java unit tests with Maven\n"
	@printf "  validate    Check Terraform formatting and configuration validity\n"
	@printf "  deploy      Build Lambda JAR and apply Terraform to LocalStack\n"
	@printf "  destroy     Destroy Terraform-managed resources in LocalStack\n"
	@printf "  verify-e2e  Run full end-to-end verification against LocalStack\n"

up:
	docker compose up -d --wait

down:
	docker compose down -v --remove-orphans

logs:
	docker compose logs -f localstack

build:
	mvn -f backend/pom.xml -B clean package

test:
	mvn -f backend/pom.xml -B test

validate:
	terraform -chdir=infra fmt -check -recursive
	terraform -chdir=infra init -backend=false
	terraform -chdir=infra validate

deploy: build
	terraform -chdir=infra init -input=false
	TF_VAR_aws_endpoint_url=$(AWS_ENDPOINT_URL) TF_VAR_aws_region=$(AWS_REGION) terraform -chdir=infra apply -auto-approve -input=false

destroy:
	TF_VAR_aws_endpoint_url=$(AWS_ENDPOINT_URL) TF_VAR_aws_region=$(AWS_REGION) terraform -chdir=infra destroy -auto-approve -input=false

verify-e2e:
	bash scripts/verify_e2e.sh
