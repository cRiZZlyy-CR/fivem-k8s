# ───────────────────────────────────────────────────────────────────────────
# FiveM fleet manager. One Helm release per game server (servers/*.yaml).
#
#   make platform        # namespace + shared PostgreSQL
#   make up              # deploy/upgrade EVERY server in servers/
#   make up NAME=test-01   # deploy/upgrade just one
#   make down            # uninstall every server
#   make down NAME=test-02 # uninstall one
#   make list            # releases + pods + services
#   make logs NAME=test-01
#   make status NAME=test-01
# ───────────────────────────────────────────────────────────────────────────
NAMESPACE ?= fivem
CHART     := chart/fivem-server
HELM      ?= helm
KUBECTL   ?= kubectl
SERVERS   := $(patsubst servers/%.yaml,%,$(wildcard servers/*.yaml))

.PHONY: platform namespace postgres up down list logs status lint template fleet

namespace:
	$(KUBECTL) apply -f platform/namespace.yaml

postgres: namespace
	$(KUBECTL) apply -f platform/postgres.yaml

platform: postgres ## Create namespace + shared PostgreSQL
	@echo ">> Platform ready in namespace '$(NAMESPACE)'."

## Deploy/upgrade all servers, or one with NAME=<release>
up: namespace
ifeq ($(NAME),)
	@for s in $(SERVERS); do \
	  echo ">> helm upgrade --install $$s"; \
	  $(HELM) upgrade --install $$s $(CHART) -n $(NAMESPACE) -f servers/$$s.yaml || exit 1; \
	done
else
	$(HELM) upgrade --install $(NAME) $(CHART) -n $(NAMESPACE) -f servers/$(NAME).yaml
endif

## Uninstall all servers, or one with NAME=<release>
down:
ifeq ($(NAME),)
	@for s in $(SERVERS); do echo ">> helm uninstall $$s"; $(HELM) uninstall $$s -n $(NAMESPACE) || true; done
else
	$(HELM) uninstall $(NAME) -n $(NAMESPACE)
endif

list: ## Show fleet releases, pods and services
	@$(HELM) list -n $(NAMESPACE)
	@echo
	@$(KUBECTL) get pods,svc -n $(NAMESPACE) -o wide

status: ## kubectl describe + recent events for NAME
	$(KUBECTL) -n $(NAMESPACE) get pods -l app.kubernetes.io/instance=$(NAME) -o wide
	$(KUBECTL) -n $(NAMESPACE) rollout status statefulset/$(NAME) --timeout=5s || true

logs: ## Tail logs for NAME=<release>
	$(KUBECTL) -n $(NAMESPACE) logs -f statefulset/$(NAME)

lint: ## helm lint + render every server (no cluster needed)
	@for s in $(SERVERS); do echo ">> lint $$s"; $(HELM) lint $(CHART) -f servers/$$s.yaml || exit 1; done

template: ## Render manifests for NAME=<release> (or all) to stdout
ifeq ($(NAME),)
	@for s in $(SERVERS); do echo "### $$s"; $(HELM) template $$s $(CHART) -n $(NAMESPACE) -f servers/$$s.yaml; done
else
	$(HELM) template $(NAME) $(CHART) -n $(NAMESPACE) -f servers/$(NAME).yaml
endif

fleet: ## List the servers defined in servers/
	@echo "Fleet ($(words $(SERVERS)) servers): $(SERVERS)"
