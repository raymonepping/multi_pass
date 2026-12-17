SHELL := /bin/bash

.PHONY: check state-secret-check ansible-deps ansible-ssh-prepare ansible-ssh ansible-inventory ansible-check \
	infra-plan infra deployment-plan deployment rhel-prepare rhel-unregister infra-validate \
	ansible-plan ansible-converge ansible-validate tls install license configure bootstrap \
	validate platform-plan platform platform-validate lab failover-help destroy \
	help up down status trust untrust trust-status

.DEFAULT_GOAL := help

help: ## Show targets
	@grep -E '^[a-z][a-z-]*:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-20s %s\n", $$1, $$2}'

up: ## Start vault-1..3, wait for the guests, converge (unseal) and validate; safe to rerun
	./scripts/vms.sh up

down: ## Stop vault-1..3 (never delete)
	./scripts/vms.sh down

status: ## VM state and Vault seal/HA state per node
	./scripts/vms.sh status

trust: ## Trust the lab CA in the macOS System keychain (sudo)
	./scripts/trust.sh trust

untrust: ## Remove the lab CA from the System keychain (sudo)
	./scripts/trust.sh untrust

trust-status: ## Is the lab CA trusted, and does macOS accept each node's certificate?
	./scripts/trust.sh status

check: ## Static prerequisites and formatting
	./scripts/check.sh

state-secret-check: ## Verify known secrets are absent from Terraform state
	./scripts/check-state-secrets.sh

ansible-deps: ## Install the pinned Ansible collections
	./scripts/ansible-deps.sh

ansible-ssh-prepare: ## Create the dedicated controller SSH key
	./scripts/ansible-ssh.sh prepare

ansible-ssh: ## Authorize/verify the dedicated key and host trust
	./scripts/ansible-ssh.sh all

ansible-inventory: ansible-deps ## Show the inventory read from Terraform
	./scripts/ansible-inventory.sh

ansible-check: ansible-deps ## Syntax and read-only Terraform-to-Ansible ping proof
	./scripts/ansible-check.sh

infra-plan: ansible-ssh-prepare check ## Preview VM deployment changes
	terraform -chdir=terraform/infra init
	terraform -chdir=terraform/infra validate
	terraform -chdir=terraform/infra plan

infra: ansible-ssh-prepare check ## Apply VM deployment only
	terraform -chdir=terraform/infra init
	terraform -chdir=terraform/infra validate
	terraform -chdir=terraform/infra apply

deployment-plan: infra-plan ## Alias of infra-plan

deployment: infra ## Alias of infra

rhel-prepare: ## Shell path: RHEL registration, DNS repair, firewalld
	./scripts/rhel-prepare.sh

rhel-unregister: ## Separately confirmed RHSM unregistration
	./scripts/rhel-unregister.sh

infra-validate: ## Read-only checks of the Terraform-managed VMs
	./scripts/infra-validate.sh

ansible-plan: ansible-deps ## Preview the orchestration resource
	./scripts/ansible-run.sh plan

ansible-converge: ansible-deps ansible-check ## Force a fresh provider-launched idempotent convergence
	./scripts/ansible-run.sh apply

ansible-validate: ## Require a clean orchestration plan
	./scripts/ansible-run.sh validate

tls: infra-validate ## Shell path: lab CA and node certificates
	./scripts/tls.sh

install: infra-validate ## Shell path: install the Vault binary
	./scripts/install.sh

license: infra-validate ## Shell path: install the Vault licence
	./scripts/license.sh

configure: infra-validate ## Shell path: render vault.hcl and start Vault
	./scripts/configure.sh

bootstrap: ## Shell path: init once, unseal, join, platform token
	./scripts/bootstrap.sh

validate: ## Read-only live Vault cluster validation
	./scripts/validate.sh

platform-plan: validate ## Preview Vault platform resources
	./scripts/platform.sh plan

platform: validate ## Apply Vault platform resources
	./scripts/platform.sh apply

platform-validate: validate ## Require an empty platform plan
	./scripts/platform.sh validate

lab: ## The whole lab, from nothing or as a full reconciliation
	./scripts/lab.sh

failover-help: ## Print the manual failover acceptance test
	@sed -n '/^## Manual failover acceptance test/,$$p' docs/operations.md

destroy: ## Interactively destroy only Terraform-managed VMs (ask first)
	@echo "Terraform will propose destruction only for the vault-1..3 resources in terraform/infra."
	terraform -chdir=terraform/infra destroy
