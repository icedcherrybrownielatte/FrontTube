#!/bin/bash
# make_index.sh <folder> <label> <description>: the index files of a flat Cydia/apt repo for the packages in the folder.
set -e
cd "$1"
dpkg-scanpackages -m . /dev/null > Packages 2>/dev/null
gzip -9 -n -k -f Packages
bzip2 -9 -k -f Packages
{
	echo "Origin: $2"; echo "Label: $2"; echo "Suite: stable"; echo "Version: 1.0"; echo "Codename: ./"
	echo "Date: $(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S UTC')"
	echo "Architectures: iphoneos-arm"; echo "Components: ."; echo "Description: $3"
	for h in MD5Sum:md5sum SHA1:sha1sum SHA256:sha256sum; do
		echo "${h%%:*}:"
		for f in Packages Packages.gz Packages.bz2; do echo " $(${h##*:} $f | cut -d' ' -f1) $(stat -c %s $f) $f"; done
	done
} > Release
