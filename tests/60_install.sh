#!/usr/bin/env bash
# shellcheck disable=SC1091,SC2016,SC2164

export test_description="pass tomb: install"
cd tests
source ./commons

if test_have_prereq GITHUB_ACTIONS; then
	test_expect_success 'Testing install.' '
        sudo just --justfile=$PROJECT_HOME/Justfile install
        '

	export PASSWORD_STORE_ENABLE_EXTENSIONS=''
	export PASSWORD_STORE_EXTENSIONS_DIR=''
	test_export .password # Using already generated tomb
	test_expect_success 'Testing installated extension.' '
        _pass open &&
        _pass close
        '

	test_expect_success 'Testing uninstall.' '
        sudo just --justfile=$PROJECT_HOME/Justfile uninstall
        '
fi

test_done
