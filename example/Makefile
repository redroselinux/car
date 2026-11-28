master: buildPackage

bin stage/usr/bin:
	rm -rf $@
	mkdir -p $@

bin/example: bin
	gcc -Os program/main.c -o $@

.PHONY: buildPackage
buildPackage: bin/example stage/usr/bin
	cp bin/example stage/usr/bin/example
	tar -I zstd -cf example.car.tar.zst stage
