# Manages all servers in servers/. README.md shows every step without make, too.
#
#   make image                       build the image for GTA V Legacy
#   make image EDITION=enhanced      build the image for GTA V Enhanced
#   make platform                    install or update the shared database
#   make up      [NAME=test-01]      install or update all servers, or one
#   make restart NAME=test-01        restart one server
#   make update  NAME=test-01        update the framework of one server, with a backup
#   make down    [NAME=test-01]      remove all servers, or one. The volumes stay.
#   make logs    NAME=test-01
#   make list
#   make lint                        check all files without a cluster
#   make template [NAME=test-01]     print the Kubernetes objects

NAMESPACE ?= fivem
HELM      ?= helm
KUBECTL   ?= kubectl
DOCKER    ?= docker

EDITION   ?= legacy
BUILD     ?= recommended
IMAGE     ?= fivem-fxserver:$(EDITION)
SOURCE    ?= https://github.com/cRiZZlyy-CR/fivem-docker.git\#main:docker

CHART     := chart/fivem-server
ALL       := $(patsubst servers/%.yaml,%,$(filter-out %.local.yaml,$(wildcard servers/*.yaml)))
SERVERS   := $(or $(NAME),$(ALL))
IN        := -n $(NAMESPACE)

# servers/<name>.yaml, and servers/<name>.local.yaml if it exists
values = -f servers/$(1).yaml $(addprefix -f ,$(wildcard servers/$(1).local.yaml))

.PHONY: image platform up restart update down logs list lint template need-name

image:
	$(DOCKER) build --platform linux/amd64 -t $(IMAGE) \
	  --build-arg GAME_EDITION=$(EDITION) --build-arg FXSERVER_BUILD=$(BUILD) "$(SOURCE)"

platform:
	$(HELM) upgrade --install platform chart/fivem-platform $(IN) --create-namespace \
	  $(addprefix -f ,$(wildcard platform.local.yaml))

up: $(addprefix up-,$(SERVERS))
up-%:
	$(HELM) upgrade --install $* $(CHART) $(IN) --create-namespace $(call values,$*)

restart: need-name
	$(KUBECTL) $(IN) rollout restart statefulset/$(NAME)

update: need-name
	$(KUBECTL) $(IN) exec $(NAME)-0 -- node /app/src/main.ts update
	$(KUBECTL) $(IN) rollout restart statefulset/$(NAME)

down: $(addprefix down-,$(SERVERS))
down-%:
	$(HELM) uninstall $* $(IN) --ignore-not-found

logs: need-name
	$(KUBECTL) $(IN) logs -f $(NAME)-0

list:
	$(HELM) list $(IN)
	$(KUBECTL) $(IN) get pods,services,pvc

lint:
	$(HELM) lint chart/fivem-platform
	@set -e; $(foreach s,$(SERVERS),$(HELM) lint $(CHART) $(call values,$(s));)

template:
	@set -e; $(foreach s,$(SERVERS),$(HELM) template $(s) $(CHART) $(IN) $(call values,$(s));)

need-name:
	@test -n "$(NAME)" || { echo "Which server? For example: NAME=test-01"; exit 1; }
