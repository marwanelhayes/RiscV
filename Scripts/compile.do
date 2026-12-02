# =============================================================================
# compile.do
# -----------------------------------------------------------------------------
# Compiles every design and verification file (Design/files.f, Verification/files.f) into the library "work" of the
# current directory. Paths are resolved from this script's location, so it
# runs from any directory.
#
# Usage:
#   do <repo>/Scripts/compile.do                     (XLEN 32)
#   set XLEN 64; do <repo>/Scripts/compile.do      (RV64 core)
# =============================================================================

set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
if {![info exists XLEN]} {set XLEN 32}

# Fresh work library every compile: no stale design units from an earlier run
catch {vdel -lib work -all}

# Design, then verification. Source lists and their order live in the files.f
# of each folder (read with -F, paths relative to the list); every file is its
# own compilation unit, as with one vlog call per file.
echo "Compiling design..."
vlog -work work +define+XLEN=$XLEN -vopt -stats=none -F $ROOT/Design/files.f

echo "Compiling verification..."
vlog -work work +define+XLEN=$XLEN -vopt -stats=none -F $ROOT/Verification/files.f

echo "Compiling complete!"
