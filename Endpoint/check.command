#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p .checks
rustc --edition 2021 --test Endpoint/verdict.rs -o .checks/verdict-test
.checks/verdict-test
rustc --cfg klar_endpoint_bridge -O --edition 2021 --crate-type staticlib Endpoint/verdict.rs -o .checks/libverdict.a
clang -Wall -Werror -fblocks Endpoint/endpoint.c Endpoint/rights.c Endpoint/check.c .checks/libverdict.a -lEndpointSecurity -o .checks/endpoint-check
.checks/endpoint-check
clang -Wall -Werror -c Endpoint/rights.c -o .checks/rights.o
rustc --edition 2021 --cfg klar_descriptor_worker --cfg klar_archive_test Core/av_worker.rs -C link-arg=.checks/rights.o -o .checks/fdworker
rustc --edition 2021 Endpoint/ipc_probe.rs -C link-arg=.checks/rights.o -o .checks/fdprobe
