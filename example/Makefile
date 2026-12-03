.PHONY: master
### Main rule
master: example.car.tar.zst example2.car.tar.zst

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

### Create the final package 1
example.car.tar.zst: bin/example stage/usr/bin
	cp bin/example stage/usr/bin/example
	tar -I zstd -cf example.car.tar.zst stage

### Create the final package 2
example2.car.tar.zst: bin/example stage/usr/bin
	mv stage/usr/bin/example stage/usr/bin/example2
	tar -I zstd -cf example2.car.tar.zst stage
