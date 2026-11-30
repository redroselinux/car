.PHONY: master
### Main rule; calling make buildPackage does the same as this.
master: buildPackage

### Create the output directories.
bin stage/usr/bin:
	rm -rf $@
	mkdir -p $@

### Compile the program at program/main.c.
###
### Notes:
###   -Os is used so the package is as light as possible
###   Saves a few miliseconds in the dev process
bin/example: bin
	gcc -Os program/main.c -o $@

.PHONY: buildPackage
### Create the final package and write it to example.car.tar.zst
buildPackage: bin/example stage/usr/bin
	cp bin/example stage/usr/bin/example
	tar -I zstd -cf example.car.tar.zst stage
