#!/bin/sh
# The acceptance test of the PukaraBSD alpha pass: boots the image under
# QEMU and runs the checks over its serial console. Builds nothing. The steps,
# the inputs and the exit status are described in boot-test.py.
#
#   boot-test.sh [--keep] [--only STEP[,STEP]] [--timeout-scale N]
#
# Copyright (c) 2026 Mosaic Software SpA
# SPDX-License-Identifier: ISC

exec python3 "$(dirname "$0")/boot-test.py" "$@"
