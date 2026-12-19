#!/bin/sh
# Minimal Gradle wrapper launcher for Windows.
set -e
if [ -n "$GRADLE_HOME" ]; then
  exec "$GRADLE_HOME/bin/gradle" %*
fi
if command -v gradle >/dev/null 2>&1; then
  exec gradle %*
fi
echo "gradle not found. Install Gradle or set GRADLE_HOME." >&2
exit 1
