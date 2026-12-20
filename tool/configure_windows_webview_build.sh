#!/usr/bin/env bash
set -euo pipefail

CMAKE_FILE="windows/CMakeLists.txt"
DEFINITION='add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)'

if [[ ! -f "$CMAKE_FILE" ]]; then
  echo "Windows platform scaffold not found; run flutter create --platforms=windows first" >&2
  exit 1
fi

if ! grep -Fq "$DEFINITION" "$CMAKE_FILE"; then
  if ! grep -Fq 'project(' "$CMAKE_FILE"; then
    echo "Could not find the CMake project declaration in $CMAKE_FILE" >&2
    exit 1
  fi
  sed -i '/project(/a add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)' "$CMAKE_FILE"
fi

echo "Configured current MSVC coroutine compatibility for flutter_inappwebview Windows plugin"
