# pass extensions - Password Store Extensions (https://pass-extension.org)
# Copyright (C) 2017-2026 Alexandre Pujol <alexandre@pujol.io>
# SPDX-License-Identifier: GPL-3.0-or-later

# Usage: `just`

# Build settings

ext := "tomb"
destdir := "/"
prefix := "/usr"
libdir := prefix / "lib"
mandir := prefix / "share/man"
extdir := libdir / "password-store/extensions"
bashcompdir := prefix / "share/bash-completion/completions"
zshcompdir := prefix / "share/zsh/site-functions"
build := ".build"
pkgdest := `pwd` / ".pkg"
pkgname := "pass-" + ext
debname := "pass-extension-tomb"
gpgkey := "06A26D531D56C42D66805049C5469996F0DF68EC"
sign := "false"

# Debian builder settings

baseimage := "registry.gitlab.com/roddhjav/builders/debian"
ctname := "builder-debian-" + pkgname
buildir := "/home/build/" + debname

# Tests settings

coverage := "true"
tmp := "/tmp/tests/" + pkgname
testopts := "--verbose --immediate --chain-lint --root=/tmp/sharness"
shellfiles := ext + ".bash open.bash close.bash timer.bash tests/commons tests/extension tests/results tests/*.sh"

usage := "
Build variables available:
    destdir      " + BLUE + "# Installation destination (default: " + destdir + ")" + NORMAL + "
    prefix       " + BLUE + "# Installation prefix (default: " + prefix + ")" + NORMAL + "
    extdir       " + BLUE + "# Pass system extension directory (default: " + extdir + ")" + NORMAL + "
    pkgdest      " + BLUE + "# Package output directory (default: " + pkgdest + ")" + NORMAL + "

Tests variables available:
    coverage     " + BLUE + "# Run the tests under kcov (default: " + coverage + ")" + NORMAL + "
    tmp          " + BLUE + "# Coverage output directory (default: " + tmp + ")" + NORMAL + "
"

# Show this help message
help:
    @just --list --unsorted
    @printf "%s\n" "{{ usage }}"

# Install the man page and the shell completions
[group('install')]
install-share:
    @install -Dm0644 share/bash-completion/completions/{{ pkgname }} "{{ destdir }}/{{ bashcompdir }}/{{ pkgname }}"
    @install -Dm0644 -t "{{ destdir }}/{{ zshcompdir }}" \
    	share/zsh/site-functions/_{{ pkgname }} share/zsh/site-functions/_pass-close \
    	share/zsh/site-functions/_pass-open share/zsh/site-functions/_pass-timer
    @if [ -f share/man/man1/{{ pkgname }}.1 ]; then \
    	install -Dm0644 share/man/man1/{{ pkgname }}.1 "{{ destdir }}/{{ mandir }}/man1/{{ pkgname }}.1"; \
    fi

# Install pass-tomb
[group('install')]
install: install-share
    @install -Dm0755 -t "{{ destdir }}/{{ extdir }}" {{ ext }}.bash open.bash close.bash timer.bash
    @install -Dm0644 pass-close@.service "{{ destdir }}/{{ libdir }}/systemd/system/pass-close@.service"
    @echo "{{ pkgname }} is installed successfully"

# Uninstall pass-tomb
[group('install')]
uninstall:
    @rm -vrf \
    	"{{ destdir }}/{{ extdir }}/{{ ext }}.bash" \
    	"{{ destdir }}/{{ extdir }}/open.bash" \
    	"{{ destdir }}/{{ extdir }}/close.bash" \
    	"{{ destdir }}/{{ extdir }}/timer.bash" \
    	"{{ destdir }}/{{ libdir }}/systemd/system/pass-close@.service" \
    	"{{ destdir }}/{{ mandir }}/man1/{{ pkgname }}.1" \
    	"{{ destdir }}/{{ bashcompdir }}/{{ pkgname }}" \
    	"{{ destdir }}/{{ zshcompdir }}/_{{ pkgname }}" \
    	"{{ destdir }}/{{ zshcompdir }}/_pass-open" \
    	"{{ destdir }}/{{ zshcompdir }}/_pass-close" \
    	"{{ destdir }}/{{ zshcompdir }}/_pass-timer"

# Build the package on Debian, the same package works on Ubuntu
[group('packages')]
build-dpkg: _ensure_pkgdest
    @dpkg-buildpackage -b -d {{ if sign == "true" { "--sign-key=" + gpgkey } else { "--no-sign" } }}
    @lintian --color always --display-info --pedantic --tag-display-limit 0 || true
    @mv ../{{ debname }}_*.deb {{ pkgdest }}/

# Build & install pass-tomb on Debian based systems
[group('packages')]
dpkg: build-dpkg
    @sudo apt-get install -y {{ pkgdest }}/{{ debname }}_`just version`-*_all.deb

# Build the debian package in a clean OCI container
[group('packages')]
package:
    #!/usr/bin/env bash
    set -eu -o pipefail
    docker stop {{ ctname }} &> /dev/null || true
    docker pull {{ baseimage }}
    docker run --rm -tid --name {{ ctname }} --volume "$PWD:{{ buildir }}" \
    	--volume "$HOME/.gnupg:/home/build/.gnupg" {{ baseimage }} &> /dev/null || true
    docker exec --workdir={{ buildir }} {{ ctname }} \
    	dpkg-buildpackage -b -d -us -ui --sign-key={{ gpgkey }}
    docker exec --workdir={{ buildir }} {{ ctname }} lintian
    docker exec {{ ctname }} bash -c 'mv ~/{{ debname }}*.* ~/{{ debname }}'
    docker exec {{ ctname }} bash -c 'mv ~/{{ pkgname }}*.* ~/{{ debname }}'

# Run the tests, or only the given test files
[group('tests')]
tests *files:
    #!/usr/bin/env bash
    set -eu -o pipefail
    export COVERAGE="{{ coverage }}" TMP="{{ tmp }}"
    files=({{ files }})
    [[ ${#files[@]} -gt 0 ]] || files=(tests/*.sh)
    for file in "${files[@]}"; do
    	"$file" {{ testopts }}
    done
    tests/results

# Run the linters
[group('linter')]
lint:
    @shellcheck --shell=bash {{ shellfiles }}

# Check the formatting
[group('linter')]
fmt:
    @shfmt -ln bash -d {{ shellfiles }}
    @just --fmt --check

# Generate the man page
[group('docs')]
man:
    @pandoc -t man -s -o share/man/man1/{{ pkgname }}.1 share/man/man1/{{ pkgname }}.md

# Remove all build artifacts
clean:
    @rm -rf \
    	debian/.debhelper debian/debhelper* debian/{{ debname }}* debian/files \
    	{{ build }} {{ pkgdest }}/{{ pkgname }}* {{ pkgdest }}/{{ debname }}* {{ pkgdest }}/release \
    	tests/test-results/ tests/gnupg/random_seed *.deb *.buildinfo *.changes \
    	share/__pycache__ share/man/man1/{{ pkgname }}.1

# Get the current pass-tomb release version
[group('version')]
version:
    @sed -n 's/^readonly \(EXTENSION_\)\?VERSION="\(.*\)"$/\2/p' {{ ext }}.bash

# Create a new version number from the current release
[group('version')]
version-new:
    #!/usr/bin/env bash
    IFS="." read -r major minor <<< "$(just version)"
    echo "${major}.$(( minor + 1 ))"

# Create a new release
[group('release')]
release version="": clean tests lint (commit version) archive publish

# Write the new release version to the project files, commit and tag it
[group('release')]
commit version="":
    #!/usr/bin/env bash
    set -eu -o pipefail
    old=`just version`
    version="{{ version }}"
    [[ -n "$version" ]] || version=`just version-new`
    re="${old//./\\.}"
    readme="s/pass {{ ext }} $re/pass {{ ext }} $version/g;s/{{ pkgname }}-$re/{{ pkgname }}-$version/g;s/v$re/v$version/g"
    bash="s/^readonly \(EXTENSION_\)\?VERSION=.*/readonly \1VERSION=\"$version\"/"
    git restore debian/changelog
    cat > debian/changelog.tmp <<-EOF
    	{{ pkgname }} (${version}-1) stable; urgency=medium

    	  * Release {{ pkgname }} v${version}

    	 -- $(git config user.name) <$(git config user.email)>  $(date -R)

    EOF
    cat debian/changelog >> debian/changelog.tmp
    mv debian/changelog.tmp debian/changelog
    sed -i "$bash" {{ ext }}.bash
    sed -i "$readme" README.md
    # Stage only the version-bump line, rebuilt from HEAD, so any other
    # working-tree changes in these files never leak into the release commit.
    stage_bump() {
    	local file="$1" expr="$2" mode blob
    	mode=$(git ls-tree HEAD -- "$file" | awk '{print $1}')
    	blob=$(git cat-file -p "HEAD:$file" | sed "$expr" | git hash-object -w --stdin)
    	git update-index --cacheinfo "$mode,$blob,$file"
    }
    stage_bump {{ ext }}.bash "$bash"
    stage_bump README.md "$readme"
    git add debian/changelog
    git commit -S -m "Release {{ pkgname }} v$version"
    git tag -a "v$version" -m "{{ pkgname }} v$version" --local-user={{ gpgkey }}

# Create a release archive
[group('release')]
archive: man
    #!/usr/bin/env bash
    set -eu -o pipefail
    version=`just version`
    mkdir -p {{ pkgdest }}/release/
    git archive \
    	--format=tar.gz \
    	--prefix="{{ pkgname }}-$version/share/man/man1/" \
    	--add-file=share/man/man1/{{ pkgname }}.1 \
    	--prefix="{{ pkgname }}-$version/" \
    	--output="{{ pkgdest }}/release/{{ pkgname }}-$version.tar.gz" \
    	"v$version" ':!debian' ':!share/man/man1/*.md'
    gpg --armor --default-key {{ gpgkey }} --detach-sig {{ pkgdest }}/release/{{ pkgname }}-$version.tar.gz
    gpg --verify {{ pkgdest }}/release/{{ pkgname }}-$version.tar.gz.asc

# Publish the new release on Github
[group('release')]
publish:
    #!/usr/bin/env bash
    set -eu -o pipefail
    owner="pass-extension"
    version=`just version`
    git push origin main --tags
    gh release create "v$version" --notes-from-tag --repo $owner/{{ pkgname }}
    gh release upload "v$version" --repo $owner/{{ pkgname }} \
    	{{ pkgdest }}/release/{{ pkgname }}-$version.tar.gz \
    	{{ pkgdest }}/release/{{ pkgname }}-$version.tar.gz.asc

# Create & upload new release packages to the repositories
[group('release')]
repo path="../../../Packages":
    just --justfile {{ path }}/pkgbuilds/Justfile publish {{ pkgname }} `just version`
    just --justfile {{ path }}/repo.pujol.io/Justfile publish {{ pkgname }} `just version`

_ensure_pkgdest:
    @mkdir -p {{ pkgdest }}
