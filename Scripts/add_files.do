# =============================================================================
# add_files.do
# -----------------------------------------------------------------------------
# Adds every file of Design/files.f and Verification/files.f to the open Questa project (GUI
# flow). Paths are resolved from this script's location.
#
# Usage (with the project open): do <repo>/Scripts/add_files.do
# =============================================================================

set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]

# Source lists: files.f of each folder (-F nests, +incdir lines are skipped)
proc filelist {f} {
    set dir [file dirname $f]
    set out {}
    set fh [open $f]
    set lines [split [read $fh] "\n"]
    close $fh
    foreach l $lines {
        set l [string trim $l]
        if {$l eq "" || [string match "#*" $l] || [string match "//*" $l] || [string match "+*" $l]} {continue}
        if {[string match "-F *" $l]} {
            lappend out {*}[filelist [file join $dir [string trim [string range $l 3 end]]]]
        } else {
            lappend out [file normalize [file join $dir $l]]
        }
    }
    return $out
}

echo "Adding design files..."
foreach f [filelist $ROOT/Design/files.f] {project addfile $f}

echo "Adding verification files..."
foreach f [filelist $ROOT/Verification/files.f] {project addfile $f}

echo "Adding complete!"
