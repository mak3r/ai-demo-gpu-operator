# ai-demo-gpu-operator: the NVIDIA GPU Operator on SUSE RKE2 (AWS) or k3s (laptop).
#   make help
# Local platform development:  make all PLATFORM_DIR=../ai-demo-platform

SHELL := /bin/bash
PLATFORM_REF ?= v0.1.0
PLATFORM_DIR ?= .platform
export PLATFORM_DIR := $(abspath $(PLATFORM_DIR))
export DEMO_DIR := $(CURDIR)
P := $(PLATFORM_DIR)/lib/common.sh

.DEFAULT_GOAL := help
.PHONY: act1 act1-report act1-clean lesson help platform prereqs config platform-up install demo test uninstall down all clean status \
        timeslicing timeslicing-off grafana platform-update

help: ## Show targets
	@awk 'BEGIN{FS=":.*## "} /^[a-zA-Z0-9_-]+:.*## /{printf "  \033[36m%-18s\033[0m %s\n",$$1,$$2}' $(MAKEFILE_LIST)

$(P):
	git clone -q --depth 1 --branch $(PLATFORM_REF) https://github.com/mak3r/ai-demo-platform.git $(PLATFORM_DIR)

platform: $(P) ## Fetch ai-demo-platform at PLATFORM_REF into .platform/

platform-update: ## Re-fetch the platform (after changing PLATFORM_REF)
	rm -rf .platform && $(MAKE) platform

prereqs: $(P) ## Check prerequisites for TARGET
	@$(MAKE) -s -C $(PLATFORM_DIR) prereqs

config: $(P) ## Show effective configuration
	@$(MAKE) -s -C $(PLATFORM_DIR) config

platform-up: $(P) ## Create the cluster (TARGET=aws|laptop)
	@$(MAKE) -s -C $(PLATFORM_DIR) up

status: $(P) ## AWS instances, uptime, cost
	@$(MAKE) -s -C $(PLATFORM_DIR) status

install: $(P) ## Install monitoring + GPU Operator
	@scripts/install.sh

demo: $(P) ## Narrated walkthrough (DEMO_AUTO=1 for no pauses; STEP=n to jump)
	@scripts/demo.sh $(STEP)

lesson: $(P) ## Run one lesson's lab, e.g. make lesson L=3 (see docs/lessons/)
	@LESSON=$(L) scripts/demo.sh

test: $(P) ## Assert everything works (exit non-zero on failure)
	@scripts/test.sh

timeslicing: $(P) ## Enable GPU time-slicing (TIME_SLICING_REPLICAS)
	@scripts/timeslicing.sh on

timeslicing-off: $(P) ## Disable GPU time-slicing
	@scripts/timeslicing.sh off

grafana: $(P) ## Port-forward Grafana to localhost:3000
	@scripts/grafana.sh

act1: $(P) ## Act 1: 4 clients vs 1 time-sliced GPU, measured (lesson 6)
	@scripts/act1.sh run

act1-report: $(P) ## Re-print the Act 1 results table
	@scripts/act1.sh report

act1-clean: $(P) ## Remove Act 1 servers/clients, time-slicing off
	@scripts/act1.sh clean

uninstall: $(P) ## Remove GPU Operator + monitoring (cluster stays)
	@scripts/uninstall.sh

down: $(P) ## Destroy the cluster
	@$(MAKE) -s -C $(PLATFORM_DIR) down

all: prereqs platform-up install test ## platform-up + install + test

clean: uninstall down ## uninstall + destroy the cluster
