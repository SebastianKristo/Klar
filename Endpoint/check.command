#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p .checks
rustc --edition 2021 --test Endpoint/verdict.rs -o .checks/verdict-test
.checks/verdict-test
rustc -O --edition 2021 --crate-type staticlib Endpoint/verdict.rs -o .checks/libverdict.a
clang -Wall -Werror -fblocks Endpoint/endpoint.c Endpoint/check.c .checks/libverdict.a -lEndpointSecurity -o .checks/endpoint-check
.checks/endpoint-check
