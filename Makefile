#!/usr/bin/make -f
# pass extensions - Password Store Extensions (https://pass-extension.org)
# Copyright (C) 2017-2026 Alexandre Pujol <alexandre@pujol.io>
# SPDX-License-Identifier: GPL-3.0-or-later

# Usage: `make help`

SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.ONESHELL:

# Build settings
EXT ?= tomb
PREFIX ?= /usr
DESTDIR ?=
LIBDIR ?= $(PREFIX)/lib
MANDIR ?= $(PREFIX)/share/man
SYSTEM_EXTENSION_DIR ?= $(LIBDIR)/password-store/extensions
BASHCOMPDIR ?= $(PREFIX)/share/bash-completion/completions
ZSHCOMPDIR ?= $(PREFIX)/share/zsh/site-functions
PKGDEST ?= $(CURDIR)/.pkg
PKGNAME := pass-$(EXT)
DEBNAME := pass-extension-$(EXT)
GPGKEY ?= 06A26D531D56C42D66805049C5469996F0DF68EC
SIGN ?= false

# Debian builder settings
BASEIMAGE := registry.gitlab.com/roddhjav/builders/debian
CTNAME := builder-debian-$(PKGNAME)
BUILDIR := /home/build/$(DEBNAME)

# Tests settings
COVERAGE ?= true
TMP ?= /tmp/tests/$(PKGNAME)
PASS_TEST_OPTS ?= --verbose --immediate --chain-lint --root=/tmp/sharness
SHELLFILES := $(EXT).bash open.bash close.bash timer.bash tests/commons tests/extension tests/results tests/*.sh
T = $(sort $(wildcard tests/*.sh))
export COVERAGE TMP

# Release settings
VERSION ?=
GET_VERSION = sed -n 's/^readonly \(EXTENSION_\)\?VERSION="\(.*\)"$$/\2/p' $(EXT).bash

all: help

help: ## Show this help message
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "    %-14s # %s\n", $$1, $$2}'
	echo "
	Build variables: DESTDIR, PREFIX, SYSTEM_EXTENSION_DIR, PKGDEST, SIGN
	Tests variables: COVERAGE, TMP, PASS_TEST_OPTS
	Release variables: VERSION"

install-share: ## Install the man page and the shell completions
	@install -Dm0644 share/bash-completion/completions/$(PKGNAME) "$(DESTDIR)$(BASHCOMPDIR)/$(PKGNAME)"
	install -Dm0644 -t "$(DESTDIR)$(ZSHCOMPDIR)" \
		share/zsh/site-functions/_$(PKGNAME) share/zsh/site-functions/_pass-close \
		share/zsh/site-functions/_pass-open share/zsh/site-functions/_pass-timer
	if [ -f share/man/man1/$(PKGNAME).1 ]; then
		install -Dm0644 share/man/man1/$(PKGNAME).1 "$(DESTDIR)$(MANDIR)/man1/$(PKGNAME).1"
	fi

install: install-share ## Install pass-tomb
	@install -Dm0755 -t "$(DESTDIR)$(SYSTEM_EXTENSION_DIR)" $(EXT).bash open.bash close.bash timer.bash
	install -Dm0644 pass-close@.service "$(DESTDIR)$(LIBDIR)/systemd/system/pass-close@.service"
	echo "$(PKGNAME) is installed successfully"

uninstall: ## Uninstall pass-tomb
	@rm -vrf \
		"$(DESTDIR)$(SYSTEM_EXTENSION_DIR)/$(EXT).bash" \
		"$(DESTDIR)$(SYSTEM_EXTENSION_DIR)/open.bash" \
		"$(DESTDIR)$(SYSTEM_EXTENSION_DIR)/close.bash" \
		"$(DESTDIR)$(SYSTEM_EXTENSION_DIR)/timer.bash" \
		"$(DESTDIR)$(LIBDIR)/systemd/system/pass-close@.service" \
		"$(DESTDIR)$(MANDIR)/man1/$(PKGNAME).1" \
		"$(DESTDIR)$(BASHCOMPDIR)/$(PKGNAME)" \
		"$(DESTDIR)$(ZSHCOMPDIR)/_$(PKGNAME)" \
		"$(DESTDIR)$(ZSHCOMPDIR)/_pass-open" \
		"$(DESTDIR)$(ZSHCOMPDIR)/_pass-close" \
		"$(DESTDIR)$(ZSHCOMPDIR)/_pass-timer"

build-dpkg: ## Build the package on Debian, the same package works on Ubuntu
	@mkdir -p $(PKGDEST)
	dpkg-buildpackage -b -d $(if $(filter true,$(SIGN)),--sign-key=$(GPGKEY),--no-sign)
	lintian --color always --display-info --pedantic --tag-display-limit 0 || true
	mv ../$(DEBNAME)_*.deb $(PKGDEST)/

dpkg: build-dpkg ## Build & install pass-tomb on Debian based systems
	@sudo apt-get install -y $(PKGDEST)/$(DEBNAME)_$$($(GET_VERSION))-*_all.deb

package: ## Build the debian package in a clean OCI container
	@docker stop $(CTNAME) &> /dev/null || true
	docker pull $(BASEIMAGE)
	docker run --rm -tid --name $(CTNAME) --volume "$(CURDIR):$(BUILDIR)" \
		--volume "$$HOME/.gnupg:/home/build/.gnupg" $(BASEIMAGE) &> /dev/null || true
	docker exec --workdir=$(BUILDIR) $(CTNAME) \
		dpkg-buildpackage -b -d -us -ui --sign-key=$(GPGKEY)
	docker exec --workdir=$(BUILDIR) $(CTNAME) lintian
	docker exec $(CTNAME) bash -c 'mv ~/$(DEBNAME)*.* ~/$(DEBNAME)'
	docker exec $(CTNAME) bash -c 'mv ~/$(PKGNAME)*.* ~/$(DEBNAME)'

tests: $(T) ## Run the tests (or a single one: make tests/10_noinit.sh)
	@tests/results

$(T):
	@$@ $(PASS_TEST_OPTS)

lint: ## Run the linters
	@shellcheck --shell=bash $(SHELLFILES)

fmt: ## Check the formatting
	@shfmt -ln bash -d $(SHELLFILES)

man: ## Generate the man page
	@pandoc -t man -s -o share/man/man1/$(PKGNAME).1 share/man/man1/$(PKGNAME).md

clean: ## Remove all build artifacts
	@rm -rf \
		debian/.debhelper debian/debhelper* debian/$(DEBNAME)* debian/files \
		.build $(PKGDEST)/$(PKGNAME)* $(PKGDEST)/$(DEBNAME)* $(PKGDEST)/release \
		tests/test-results/ tests/gnupg/random_seed *.deb *.buildinfo *.changes \
		share/__pycache__ share/man/man1/$(PKGNAME).1

version: ## Get the current pass-tomb release version
	@$(GET_VERSION)

version-new: ## Create a new version number from the current release
	@IFS="." read -r major minor <<< "$$($(GET_VERSION))"
	echo "$${major}.$$(( minor + 1 ))"

release: clean tests lint commit archive publish ## Create a new release (VERSION=x.y)

commit: ## Write the new release version to the project files, commit and tag it
	@old=$$($(GET_VERSION))
	version="$(VERSION)"
	# ponytail: never call make recursively in .ONESHELL recipes, `make -n` would run them for real
	[[ -n "$$version" ]] || version="$${old%.*}.$$(( $${old##*.} + 1 ))"
	re="$${old//./\\.}"
	readme="s/pass $(EXT) $$re/pass $(EXT) $$version/g;s/$(PKGNAME)-$$re/$(PKGNAME)-$$version/g;s/v$$re/v$$version/g"
	bash="s/^readonly \(EXTENSION_\)\?VERSION=.*/readonly \1VERSION=\"$$version\"/"
	git restore debian/changelog
	printf '%s (%s-1) stable; urgency=medium\n\n  * Release %s v%s\n\n -- %s <%s>  %s\n\n' \
		"$(PKGNAME)" "$$version" "$(PKGNAME)" "$$version" \
		"$$(git config user.name)" "$$(git config user.email)" "$$(date -R)" \
		| cat - debian/changelog > debian/changelog.tmp
	mv debian/changelog.tmp debian/changelog
	sed -i "$$bash" $(EXT).bash
	sed -i "$$readme" README.md
	# Stage only the version-bump line, rebuilt from HEAD, so any other
	# working-tree changes in these files never leak into the release commit.
	stage_bump() {
		local file="$$1" expr="$$2" mode blob
		mode=$$(git ls-tree HEAD -- "$$file" | awk '{print $$1}')
		blob=$$(git cat-file -p "HEAD:$$file" | sed "$$expr" | git hash-object -w --stdin)
		git update-index --cacheinfo "$$mode,$$blob,$$file"
	}
	stage_bump $(EXT).bash "$$bash"
	stage_bump README.md "$$readme"
	git add debian/changelog
	git commit -S -m "Release $(PKGNAME) v$$version"
	git tag -a "v$$version" -m "$(PKGNAME) v$$version" --local-user=$(GPGKEY)

archive: man ## Create a release archive
	@version=$$($(GET_VERSION))
	mkdir -p $(PKGDEST)/release/
	git archive \
		--format=tar.gz \
		--prefix="$(PKGNAME)-$$version/share/man/man1/" \
		--add-file=share/man/man1/$(PKGNAME).1 \
		--prefix="$(PKGNAME)-$$version/" \
		--output="$(PKGDEST)/release/$(PKGNAME)-$$version.tar.gz" \
		"v$$version" ':!debian' ':!share/man/man1/*.md'
	gpg --armor --default-key $(GPGKEY) --detach-sig $(PKGDEST)/release/$(PKGNAME)-$$version.tar.gz
	gpg --verify $(PKGDEST)/release/$(PKGNAME)-$$version.tar.gz.asc

publish: ## Publish the new release on Github
	@owner="pass-extension"
	version=$$($(GET_VERSION))
	git push origin main --tags
	gh release create "v$$version" --notes-from-tag --repo $$owner/$(PKGNAME)
	gh release upload "v$$version" --repo $$owner/$(PKGNAME) \
		$(PKGDEST)/release/$(PKGNAME)-$$version.tar.gz \
		$(PKGDEST)/release/$(PKGNAME)-$$version.tar.gz.asc

REPO ?= ../../../Packages
repo: ## Create & upload new release packages to the repositories (REPO=path)
	@version=$$($(GET_VERSION))
	just --justfile $(REPO)/pkgbuilds/Justfile publish $(PKGNAME) $$version
	just --justfile $(REPO)/repo.pujol.io/Justfile publish $(PKGNAME) $$version

# Previous target names
install_share: install-share
docs: man
debian: package

.PHONY: all help install-share install uninstall build-dpkg dpkg package tests $(T) \
	lint fmt man clean version version-new release commit archive publish repo \
	install_share docs debian
