# Thin mount point for the parent repository's justfile. All recipes and
# modules live under module/ (the publishable root that travels with the
# CUE package checkout); nothing is defined here on purpose. The import makes
# every module recipe resolve relative to module/ in both mount chains:
# this file via the root justfile, and module/mxc.just via mxc/Justfile.
import 'module/mxc.just'
