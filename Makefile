# Laravel Foundry · portable GNU Make entry point for native PowerShell / POSIX shells
ifeq ($(OS),Windows_NT)
SETUP_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/setup.ps1
BACKUP_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/backup.ps1
BACKUP_VERIFY_SCRIPT = powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/backup-verify.ps1 $(if $(FILE),-Path "$(FILE)")
RESET_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/reset-project.ps1
HTTPS_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/https-setup.ps1
STATUS_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/status.ps1
PREFLIGHT_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/preflight.ps1
HOST_PREPARE := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/environment.ps1 -Mode Apply
HOST_DOCTOR := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/environment.ps1 -Mode Doctor
HTTP_CHECK := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/check-http.ps1
ACCOUNTS_NETWORK := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/accounts-network.ps1
NAS_DISCOVER := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/nas-discover.ps1
NAS_APPLY := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/nas-apply.ps1
NAS_BACKUP := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/nas-backup.ps1
NAS_BACKUP_SCHEDULE = powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/nas-backup-schedule.ps1 -Time "$(or $(TIME),03:30)" $(if $(filter 1,$(YES)),-Yes) -Action
else
SHELL := /bin/sh
SETUP_SCRIPT := sh scripts/setup.sh
BACKUP_SCRIPT := sh scripts/backup.sh
BACKUP_VERIFY_SCRIPT = sh scripts/backup-verify.sh $(FILE)
RESET_SCRIPT := sh scripts/reset-project.sh
HTTPS_SCRIPT := sh scripts/https-setup.sh
STATUS_SCRIPT := sh scripts/status.sh
PREFLIGHT_SCRIPT := sh scripts/preflight.sh
HOST_PREPARE := sh scripts/environment.sh apply
HOST_DOCTOR := sh scripts/environment.sh doctor
HTTP_CHECK := sh scripts/check-http.sh
ACCOUNTS_NETWORK := sh scripts/accounts-network.sh
NAS_DISCOVER := sh scripts/nas-discover.sh
NAS_APPLY := TARGETS="$(TARGETS)" UPLOAD="$(UPLOAD)" YES="$(YES)" sh scripts/nas-apply.sh
NAS_BACKUP := FILES="$(FILES)" TARGET="$(TARGET)" SNAPSHOT="$(SNAPSHOT)" sh scripts/nas-backup.sh
NAS_BACKUP_SCHEDULE = TIME="$(or $(TIME),03:30)" YES="$(YES)" sh scripts/nas-backup-schedule.sh
endif

.DEFAULT_GOAL := help
DC := docker compose
# A configured music.env opts the independent stack into local lifecycle commands.
# Override with MUSIC_AUTO=0 for Laravel-only operation.
MUSIC_AUTO ?= $(if $(wildcard music.env),1,0)
MUSIC_DC := docker compose --env-file music.env -f compose.music.yaml
# A configured reading.env does the same for Lectura (Kavita); READING_AUTO=0 skips it.
READING_AUTO ?= 0
READING_DC := docker compose --env-file reading.env -f compose.reading.yaml
# Any integrated service attaches the portal to the shared accounts network.
# Real disks prepared by `make nas-apply` (compose.nas.yaml, local) replace the
# development NAS volume (deploy/compose.nas-dev.yaml). NAS_DEV=0 also opts out.
NAS_REAL := $(wildcard compose.nas.yaml)
# Production mode (docs/ENVIRONMENTS.md § Producción): production.env opts this server in. The portal runs from
# images built by `make prod-build`; the development NAS, bootstrap and tools stay off.
PRODUCTION := $(if $(wildcard production.env),1,0)
ifeq ($(PRODUCTION),1)
-include production.env
export MULTISUITE_RELEASE MULTISUITE_APP_ENV_FILE
NAS_DEV := 0
endif
NAS_DEV ?= $(if $(NAS_REAL),0,1)
# Local administrator pilot. Production opts in after configuring its own mounts.
KOMGA_AUTO ?= $(NAS_DEV)
KOMGA_DC := docker compose -f compose.komga.yaml
# Vídeo (Jellyfin): a video.env (created by `make video-detect`) opts in; VIDEO_AUTO=0 skips it.
# Its KEY=VALUE lines are valid Make assignments: the detected GPU selects the device override.
VIDEO_AUTO ?= $(if $(wildcard video.env),1,0)
-include video.env
VIDEO_HARDWARE ?= none
export VIDEO_HARDWARE PORTAL_VIDEO_URL
VIDEO_DC := docker compose --env-file video.env -f compose.video.yaml
ifneq ($(filter intel amd nvidia,$(VIDEO_HARDWARE)),)
VIDEO_DC += -f deploy/compose.video-$(VIDEO_HARDWARE).yaml
endif
ifeq ($(OS),Windows_NT)
VIDEO_DETECT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/video-detect.ps1
else
VIDEO_DETECT := HW="$(HW)" sh scripts/video-detect.sh
endif
# Descargas (MeTube, docs/DOWNLOADS.md): a downloads.env opts in; DOWNLOADS_AUTO=0 skips it.
DOWNLOADS_AUTO ?= $(if $(wildcard downloads.env),1,0)
DOWNLOADS_DC := docker compose --env-file downloads.env -f compose.downloads.yaml
# Red privada (Headscale, docs/VPN.md): a vpn.env opts in to `make vpn-*` only; `make up` never
# starts it. scripts/vpn.{sh,ps1} alone choose the stack's Compose files (HTTPS override included).
ifeq ($(OS),Windows_NT)
VPN_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/vpn.ps1
else
VPN_SCRIPT := sh scripts/vpn.sh
endif
SERVICES_AUTO := $(if $(filter 1,$(MUSIC_AUTO) $(READING_AUTO) $(KOMGA_AUTO) $(VIDEO_AUTO) $(DOWNLOADS_AUTO)),1,0)
# compose.yaml and the host override are added by scripts/compose-host.{sh,ps1} when each command
# runs (the override may be generated during this very `make up`); DC_FILES holds the rest.
DC_FILES := $(if $(filter 1,$(PRODUCTION)),-f deploy/compose.production.yaml)
ifeq ($(SERVICES_AUTO),1)
# Keep host-generated overrides; append service connectivity without rewriting them.
DC_FILES += -f deploy/compose.portal-accounts.example.yaml
endif
ifeq ($(MUSIC_AUTO),1)
MUSIC_DC += -f deploy/compose.music-accounts.example.yaml
endif
ifeq ($(READING_AUTO),1)
DC_FILES += -f deploy/compose.portal-reading.example.yaml
READING_DC += -f deploy/compose.reading-accounts.example.yaml
endif
ifeq ($(KOMGA_AUTO),1)
DC_FILES += -f deploy/compose.portal-komga.example.yaml
endif
ifeq ($(VIDEO_AUTO),1)
DC_FILES += -f deploy/compose.portal-video.example.yaml
endif
ifeq ($(DOWNLOADS_AUTO),1)
DC_FILES += -f deploy/compose.portal-downloads.example.yaml
endif
ifeq ($(READING_AUTO),0)
DC_FILES += -f deploy/compose.portal-kavita-disabled.yaml
endif
ifeq ($(NAS_DEV),1)
DC_FILES += -f deploy/compose.nas-dev.yaml
# Services read the people's connected folders from the same development volume.
MUSIC_DC += -f deploy/compose.music-media.dev.yaml
READING_DC += -f deploy/compose.reading-media.dev.yaml
VIDEO_DC += -f deploy/compose.video-media.dev.yaml
endif
ifneq ($(NAS_REAL),)
DC_FILES += -f compose.nas.yaml
# Services read the connected folders from the upload disk (generated by make nas-apply).
MUSIC_DC += $(if $(wildcard compose.media.music.yaml),-f compose.media.music.yaml)
READING_DC += $(if $(wildcard compose.media.reading.yaml),-f compose.media.reading.yaml)
VIDEO_DC += $(if $(wildcard compose.media.video.yaml),-f compose.media.video.yaml)
KOMGA_DC += $(if $(wildcard compose.media.komga.yaml),-f compose.media.komga.yaml)
endif
ifeq ($(OS),Windows_NT)
DC := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/compose-host.ps1 $(DC_FILES)
else
DC := sh scripts/compose-host.sh $(DC_FILES)
endif
# After start: wait for the DB, migrate and fill unset storage limits. Independent of
# NAS_DEV; never overwrites GUI choices; no-op in production. DEV_BOOTSTRAP=0 opts out
# (an empty recipe line is skipped by Make on every shell, including Windows).
DEV_BOOTSTRAP ?= 1
BOOTSTRAP_STEP := $(if $(filter 1,$(DEV_BOOTSTRAP)),$(DC) exec -T app php artisan portal:dev-bootstrap)
ifeq ($(PRODUCTION),1)
# Production: forward migrations, OAuth keys once (kept in the storage volume), cached config.
BOOTSTRAP_STEP := $(DC) exec -T app sh -c "php artisan migrate --force && { test -f storage/oauth-private.key || php artisan passport:keys; } && php artisan optimize"
endif
ifeq ($(OS),Windows_NT)
PRODUCTION_SCRIPT := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/production.ps1
else
PRODUCTION_SCRIPT := sh scripts/production.sh
endif
STARTER ?=
.PHONY: nas-discover nas-apply nas-backup nas-backup-verify nas-backup-schedule nas-backup-unschedule nas-backup-restore nas-backup-snapshots music-up music-stop music-status music-logs music-config reading-up reading-stop reading-status reading-logs reading-config help check status doctor host-config setup reconfigure up up-detached up-wait up-logs start stop restart down build images rebuild ps logs shell artisan composer npm migrate test lint backup backup-verify prod-init prod-build env-sync https-setup reset-project worker scheduler redis config

help:
	@echo "Laravel Foundry - self-hosted Laravel environments with Docker Compose"
	@echo ""
	@echo "Setup:       make setup [STARTER=laravel|svelte|vue|react|livewire]"
	@echo "Lifecycle:   make up | up-wait | up-logs | start | stop | restart | down"
	@echo "Environment: make build | rebuild | doctor | host-config"
	@echo "Images only: make images"
	@echo "Diagnostics: make check | status | ps | logs | config | shell"
	@echo "Laravel:     make artisan CMD='route:list' | migrate | test | lint"
	@echo "Tooling:     make composer CMD='install' | npm CMD='run build'"
	@echo "Optional:    make worker | scheduler | redis"
	@echo "Music:       make music-up | music-stop | music-status | music-logs"
	@echo "Video:       make video-detect [HW=intel|amd|nvidia|none] | video-up | video-stop | video-status | video-logs"
	@echo "Descargas:   make downloads-up | downloads-stop | downloads-status | downloads-logs (con downloads.env)"
	@echo "VPN:         make vpn-up | vpn-join | vpn-person NAME= | vpn-approve NAME= CODE= | vpn-key NAME= | vpn-devices | vpn-remove ID= | vpn-urls | vpn-status | vpn-logs | vpn-stop"
	@echo "Auto music:  music.env enables Navidrome; use MUSIC_AUTO=0 to skip"
	@echo "Reading:     make reading-up | reading-stop | reading-status | reading-logs"
	@echo "Auto read:   reading.env enables Kavita; use READING_AUTO=0 to skip"
	@echo "Dev NAS:     private storage volume; use NAS_DEV=0 with real disks"
	@echo "Real disks:  make nas-discover | nas-apply TARGETS='/mnt/disk1' (Linux server)"
	@echo "NAS backup:  make nas-backup | nas-backup-verify | nas-backup-snapshots | nas-backup-restore TARGET=/empty/dir"
	@echo "             make nas-backup-schedule [TIME=03:30] [YES=1] | nas-backup-unschedule"
	@echo "Bootstrap:   migrations + unset limits after up/start; DEV_BOOTSTRAP=0 skips"
	@echo "Operations:  make env-list | env-sync | backup | backup-verify | https-setup | reset-project"
	@echo "Production:  make prod-init | prod-build, then make up (docs/ENVIRONMENTS.md § Producción)"
	@echo ""
	@echo "WARNING: reset-project removes generated app files and Docker volumes."

setup: accounts-network
	@$(HOST_PREPARE)
	@$(SETUP_SCRIPT) $(if $(strip $(STARTER)),$(if $(filter Windows_NT,$(OS)),-Starter "$(STARTER)","$(STARTER)"),)

reconfigure:
	@$(HOST_PREPARE)
ifeq ($(OS),Windows_NT)
	@$(SETUP_SCRIPT) -Reconfigure
else
	FOUNDRY_WIZARD_MODE=--reconfigure $(SETUP_SCRIPT)
endif

# Detached startup is the default. Readiness is optional and explicit.
up: accounts-network
	@$(HOST_PREPARE)
	@$(PREFLIGHT_SCRIPT)
	@$(DC) up -d
ifeq ($(MUSIC_AUTO),1)
	@$(MUSIC_DC) up -d
endif
ifeq ($(READING_AUTO),1)
	@$(READING_DC) up -d
endif
ifeq ($(KOMGA_AUTO),1)
	@$(KOMGA_DC) up -d
endif
ifeq ($(VIDEO_AUTO),1)
	@$(VIDEO_DC) up -d
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@$(DOWNLOADS_DC) up -d
endif
ifeq ($(READING_AUTO),0)
ifneq ($(wildcard reading.env),)
	@docker compose --env-file reading.env -f compose.reading.yaml -f deploy/compose.reading-accounts.example.yaml stop
endif
endif
	-@$(BOOTSTRAP_STEP)
	-@$(STATUS_SCRIPT)

up-detached: up

up-wait: accounts-network
	@$(HOST_PREPARE)
	@$(PREFLIGHT_SCRIPT)
	@$(DC) up -d --wait --wait-timeout 120
ifeq ($(MUSIC_AUTO),1)
	@$(MUSIC_DC) up -d --wait --wait-timeout 120
endif
ifeq ($(READING_AUTO),1)
	@$(READING_DC) up -d --wait --wait-timeout 120
endif
ifeq ($(KOMGA_AUTO),1)
	@$(KOMGA_DC) up -d --wait --wait-timeout 180
endif
ifeq ($(VIDEO_AUTO),1)
	@$(VIDEO_DC) up -d --wait --wait-timeout 180
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@$(DOWNLOADS_DC) up -d --wait --wait-timeout 180
endif
ifeq ($(READING_AUTO),0)
ifneq ($(wildcard reading.env),)
	@docker compose --env-file reading.env -f compose.reading.yaml -f deploy/compose.reading-accounts.example.yaml stop
endif
endif
	-@$(BOOTSTRAP_STEP)
	-$(HTTP_CHECK)
	-@$(STATUS_SCRIPT)

up-logs: accounts-network
	@$(HOST_PREPARE)
	@$(DC) up -d
ifeq ($(MUSIC_AUTO),1)
	@$(MUSIC_DC) up -d
endif
ifeq ($(READING_AUTO),1)
	@$(READING_DC) up -d
endif
ifeq ($(KOMGA_AUTO),1)
	@$(KOMGA_DC) up -d
endif
ifeq ($(VIDEO_AUTO),1)
	@$(VIDEO_DC) up -d
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@$(DOWNLOADS_DC) up -d
endif
ifeq ($(READING_AUTO),0)
ifneq ($(wildcard reading.env),)
	@docker compose --env-file reading.env -f compose.reading.yaml -f deploy/compose.reading-accounts.example.yaml stop
endif
endif
	@$(DC) up

# Retain containers/networks for fast daily resume; no destructive operations.
start: accounts-network
	@$(HOST_PREPARE)
	@$(PREFLIGHT_SCRIPT)
ifeq ($(SERVICES_AUTO),1)
	@$(DC) up -d
else
	@$(DC) start
endif
ifeq ($(MUSIC_AUTO),1)
	@$(MUSIC_DC) up -d
endif
ifeq ($(READING_AUTO),1)
	@$(READING_DC) up -d
endif
ifeq ($(KOMGA_AUTO),1)
	@$(KOMGA_DC) up -d
endif
ifeq ($(VIDEO_AUTO),1)
	@$(VIDEO_DC) up -d
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@$(DOWNLOADS_DC) up -d
endif
ifeq ($(READING_AUTO),0)
ifneq ($(wildcard reading.env),)
	@docker compose --env-file reading.env -f compose.reading.yaml -f deploy/compose.reading-accounts.example.yaml stop
endif
endif
	-@$(BOOTSTRAP_STEP)
	-@$(STATUS_SCRIPT)

stop:
ifeq ($(VIDEO_AUTO),1)
	@$(VIDEO_DC) stop
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@$(DOWNLOADS_DC) stop
endif
ifeq ($(KOMGA_AUTO),1)
	@$(KOMGA_DC) stop
endif
ifeq ($(MUSIC_AUTO),1)
	@$(MUSIC_DC) stop
endif
ifeq ($(READING_AUTO),1)
	@$(READING_DC) stop
endif
	@$(DC) stop

restart: stop start

# Every profile ("*"), so containers started through a profile missing from .env are removed too
# (also in the music and reading stacks). Set through the environment: no shell quoting or
# globbing differences between sh and cmd. Same rule as Laravel Foundry.
down: export COMPOSE_PROFILES := *
down:
ifeq ($(VIDEO_AUTO),1)
	@$(VIDEO_DC) down
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@$(DOWNLOADS_DC) down
endif
ifeq ($(KOMGA_AUTO),1)
	@$(KOMGA_DC) down
endif
ifeq ($(MUSIC_AUTO),1)
	@$(MUSIC_DC) down
endif
ifeq ($(READING_AUTO),1)
	@$(READING_DC) down
endif
	@$(DC) down --remove-orphans

# Build explicit image targets; do not force Vite/HMR when HTTPS was selected.
ifeq ($(PRODUCTION),1)
build:
	@echo "Modo producción: usa make prod-build (imágenes de release) y make up."
else
build: setup
endif

# Production mode (docs/ENVIRONMENTS.md § Producción): prepare the files once, then build each release.
prod-init:
	@$(PRODUCTION_SCRIPT) init

prod-build:
	@$(PRODUCTION_SCRIPT) build

images:
	@$(HOST_PREPARE)
	@$(DC) build app composer node

rebuild: build accounts-network
	@$(DC) up -d --wait --wait-timeout 120 --force-recreate
	-@$(BOOTSTRAP_STEP)

doctor:
	@$(HOST_DOCTOR)

host-config:
	@$(HOST_PREPARE)

check:
	@$(PREFLIGHT_SCRIPT)

status:
	@$(STATUS_SCRIPT)

ps:
	@$(DC) ps

logs:
	@$(DC) logs -f --tail=100

config:
	@$(DC) config -q

shell:
	@$(DC) exec app sh

artisan:
	@$(DC) exec app php artisan $(CMD)

composer:
	@$(DC) run --rm --no-deps composer composer $(CMD)

npm:
	@$(DC) --profile dev run --rm --no-deps --entrypoint npm node $(CMD)

migrate:
	@$(DC) exec app php artisan migrate

test:
	@$(DC) exec -e APP_ENV=testing -e APP_CONFIG_CACHE=cache/config.testing.php app php artisan test $(CMD)

# Composer lives in the toolbox, not in PHP-FPM. Check availability of
# lint:check for the selected Laravel starter before invoking this target.
lint:
	@$(DC) run --rm --no-deps composer composer run lint:check

worker:
	@$(DC) --profile workers up -d worker

scheduler:
	@$(DC) --profile scheduler up -d scheduler

redis:
	@$(DC) --profile redis up -d redis

backup:
	$(BACKUP_SCRIPT)

# Restore rehearsal of a local dump in a throwaway PostgreSQL (docs/STORAGE.md):
# make backup-verify [FILE=backups/postgres-DATE.dump]. NAS copies: make nas-backup-verify.
backup-verify:
	@$(BACKUP_VERIFY_SCRIPT)

env-sync:
	@$(DC) run --rm --no-deps composer php /opt/letsgo/env-sync.php --root-only

https-setup:
	$(HTTPS_SCRIPT)

reset-project:
	$(RESET_SCRIPT)


# Read-only disk inventory, then preparation of chosen mount points (Linux server).
nas-discover:
	@$(NAS_DISCOVER)

nas-apply:
	@$(NAS_APPLY)

# Encrypted backup to an external destination (backup.env); scheduled by the operator.
nas-backup:
	@$(NAS_BACKUP) run

nas-backup-verify:
	@$(NAS_BACKUP) verify

# Daily copy and weekly rehearsal in the crontab (Linux) or Task Scheduler (Windows) of this user:
# make nas-backup-schedule [TIME=HH:MM] [YES=1] | nas-backup-unschedule [YES=1]
nas-backup-schedule:
	@$(NAS_BACKUP_SCHEDULE) install

nas-backup-unschedule:
	@$(NAS_BACKUP_SCHEDULE) remove

nas-backup-restore:
	@$(NAS_BACKUP) restore

nas-backup-snapshots:
	@$(NAS_BACKUP) snapshots

# Independent commands deliberately fail if music.env is absent or invalid.
music-up: accounts-network
	@$(MUSIC_DC) up -d

music-stop:
	@$(MUSIC_DC) stop

music-status:
	@$(MUSIC_DC) ps

music-logs:
	@$(MUSIC_DC) logs -f --tail=100 navidrome

music-config:
	@$(MUSIC_DC) config --quiet

# Lectura (Kavita): independent commands fail if reading.env is absent or invalid.
reading-up: accounts-network
	@$(READING_DC) up -d

reading-stop:
	@$(READING_DC) stop

reading-status:
	@$(READING_DC) ps

reading-logs:
	@$(READING_DC) logs -f --tail=100 kavita

reading-config:
	@$(READING_DC) config --quiet

# Shared external network survives either stack's down/recreation.
.PHONY: accounts-network
accounts-network:
ifeq ($(SERVICES_AUTO),1)
	@$(ACCOUNTS_NETWORK)
	@docker volume create multisuite-music-identity
endif
ifeq ($(DOWNLOADS_AUTO),1)
	@docker volume create multisuite-downloads
endif

.PHONY: video-detect video-up video-stop video-status video-logs video-config
# Detects the GPU and writes video.env; run again after changing the graphics card.
video-detect:
	@$(VIDEO_DETECT)
video-up: accounts-network
	@$(VIDEO_DC) up -d
video-stop:
	@$(VIDEO_DC) stop
video-status:
	@$(VIDEO_DC) ps
video-logs:
	@$(VIDEO_DC) logs -f --tail=100 jellyfin
video-config:
	@$(VIDEO_DC) config --quiet

ifeq ($(OS),Windows_NT)
ENV_LIST := powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/env-list.ps1
else
ENV_LIST := sh scripts/env-list.sh
endif
.PHONY: env-list
# Index of environment files: what each one is for and whether it exists (values never shown).
env-list:
	@$(ENV_LIST)

.PHONY: downloads-up downloads-stop downloads-status downloads-logs downloads-config
downloads-up: accounts-network
	@$(DOWNLOADS_DC) up -d
downloads-stop:
	@$(DOWNLOADS_DC) stop
downloads-status:
	@$(DOWNLOADS_DC) ps
downloads-logs:
	@$(DOWNLOADS_DC) logs -f --tail=100 metube downloads-gateway
downloads-config:
	@$(DOWNLOADS_DC) config --quiet

.PHONY: vpn-up vpn-stop vpn-restart vpn-status vpn-logs vpn-config vpn-join vpn-person vpn-approve vpn-key vpn-devices vpn-remove vpn-urls
# Independent commands deliberately fail if vpn.env is absent or invalid (docs/VPN.md).
vpn-up:
	@$(ACCOUNTS_NETWORK)
	@$(VPN_SCRIPT) compose up --detach
vpn-stop:
	@$(VPN_SCRIPT) compose stop
vpn-restart:
	@$(VPN_SCRIPT) compose restart headscale vpn-entry
vpn-status:
	@$(VPN_SCRIPT) compose ps
vpn-logs:
	@$(VPN_SCRIPT) compose logs --follow --tail=100 headscale vpn-node vpn-entry
vpn-config:
	@$(VPN_SCRIPT) compose config --quiet
vpn-join:
	@$(VPN_SCRIPT) join
vpn-person:
	@$(VPN_SCRIPT) person "$(NAME)"
vpn-approve:
	@$(VPN_SCRIPT) approve "$(NAME)" "$(CODE)"
vpn-key:
	@$(VPN_SCRIPT) key "$(NAME)"
vpn-devices:
	@$(VPN_SCRIPT) devices
vpn-remove:
	@$(VPN_SCRIPT) remove "$(ID)"
vpn-urls:
	@$(VPN_SCRIPT) urls

.PHONY: komga-up komga-stop komga-status komga-logs
komga-up: up
komga-stop:
	@$(KOMGA_DC) stop
komga-status:
	@$(KOMGA_DC) ps
komga-logs:
	@$(KOMGA_DC) logs --tail=100
