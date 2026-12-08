#!/bin/sh

# Used to convert the old packages.
# Useless after 4.0 comes out since the changes will be pushed

rm -rf car4-pkgs
git clone https://github.com/redroselinux/car3-pkgs --depth 1 car4-pkgs
cd repo_conversion
sh full.sh ../car4-pkgs ../../car https://raw.githubusercontent.com/redroselinux/car3-pkgs/refs/heads/main/4.0-packages/
cp ../car4-pkgs/*.car.tar.zst ../car4-pkgs/4.0-packages/
rm -- ../car4-pkgs/*.tar.zst
cd ..
