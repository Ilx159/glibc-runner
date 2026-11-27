#!/bin/sh
# script launcher: com GLIBC_RUN_MODE=ns o filho glibc herda o loader
exec "$(dirname "$0")/hello-glibc"
