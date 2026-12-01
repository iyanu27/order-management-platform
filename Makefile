SHELL := /bin/bash
.DEFAULT_GOAL := help
VERSION ?= v1.0.0
FAIL_MODE ?= none
NAMESPACE := shop

## ---- Local cluster ----
.PHONY: up cluster addons build deploy
up: cluster addons build deploy ## Create kind cluster, install add-ons, build and deploy v1.0.0

cluster: ## Create the kind cluster
	./scripts/cluster-up.sh

addons: ## Install Prometheus/Grafana, Envoy Gateway, Argo Rollouts (+ Gateway API plugin)
	./scripts/install-addons.sh

build: ## Build, scan and load images: make build VERSION=v1.0.0
	./scripts/build-images.sh $(VERSION)

deploy: ## First deploy of the storefront (secret + manifests)
	./scripts/deploy.sh

## ---- Progressive delivery ----
.PHONY: release rollback demo watch evidence
release: ## Canary release: make release VERSION=v2.0.0 [FAIL_MODE=partial]
	./scripts/release.sh $(VERSION) $(FAIL_MODE)

rollback: ## Return a degraded rollout to a good version: make rollback VERSION=v2.0.0
	./scripts/rollback.sh $(VERSION)

demo: ## Full demo: good canary, two failed canaries, evidence capture (~15 min)
	./scripts/demo.sh

watch: ## Live view of the rollout
	kubectl argo rollouts get rollout storefront-api -n $(NAMESPACE) --watch

evidence: ## Snapshot state: make evidence LABEL=my-check
	./scripts/capture-evidence.sh $(LABEL)

## ---- Dashboards ----
.PHONY: grafana prometheus rollouts-dashboard
grafana: ## Grafana on http://localhost:3001 (admin / storefront-admin)
	kubectl port-forward -n monitoring svc/monitoring-grafana 3001:80

prometheus: ## Prometheus on http://localhost:9090
	kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090

rollouts-dashboard: ## Argo Rollouts dashboard on http://localhost:3100
	kubectl port-forward -n argo-rollouts svc/argo-rollouts-dashboard 3100:3100

## ---- Quality gates (same as CI) ----
.PHONY: test lint-k8s scan
test: ## Backend tests + typechecks + frontend build
	cd backend && npm ci && npx prisma generate && npm run typecheck && npm test
	cd frontend && npm ci && npm run build

lint-k8s: ## Validate rendered manifests with kubeconform (incl. Argo/Prometheus CRDs)
	@for o in kind eks; do \
	  echo "--- k8s/overlays/$$o"; \
	  kubectl kustomize k8s/overlays/$$o | kubeconform -strict -summary \
	    -schema-location default \
	    -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' || exit 1; \
	done
	@echo "--- k8s/platform"
	@kubeconform -strict -summary \
	  -schema-location default \
	  -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
	  k8s/platform/gateway-*.yaml
	@kubectl kustomize k8s/platform | kubeconform -strict -summary

scan: ## Trivy scan the current VERSION images
	trivy image --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 storefront-api:$(VERSION)
	trivy image --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 storefront-web:$(VERSION)

## ---- Teardown ----
.PHONY: down
down: ## Delete the kind cluster
	./scripts/cluster-down.sh

.PHONY: help
help:
	@awk 'BEGIN {FS = ":.*##"} /^## ----/ {printf "\n\033[1m%s\033[0m\n", substr($$0, 4)} /^[a-z-]+:.*##/ {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)
