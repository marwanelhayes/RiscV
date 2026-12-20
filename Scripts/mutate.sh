#!/usr/bin/env bash
# Usage: Scripts/mutate.sh [--in-diff <diff>] [--survivors <file>] <module|auto|all> [configs]
# Purpose: run the mutation gate of this repo with the general tool and Scripts/mutation.conf.
# Environment: MUTATION_TOOL (tool directory, default the rtl-iron-rain skill).
set -euo pipefail
export MUT_REPO=$(cd "$(dirname "$0")/.." && pwd)
exec "${MUTATION_TOOL:-$HOME/.claude/skills/rtl-iron-rain/scripts/mutation}/mutate.sh" --conf "$MUT_REPO/Scripts/mutation.conf" "$@"
