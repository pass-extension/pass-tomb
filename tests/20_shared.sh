#!/usr/bin/env bash
# shellcheck disable=SC1091,SC2016,SC2164

export test_description="pass tomb: shared"
cd tests
source ./commons

test_export shared
test_expect_success 'Testing a shared password tomb' '
    _pass tomb $KEY1 $KEY2 $KEY3 --verbose --unsafe &&
    _pass_populate &&
    _pass close
    '

test_done
