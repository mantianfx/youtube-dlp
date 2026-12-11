.PHONY: install test release clean

install:
	./install.sh

test:
	./scripts/test.sh

release:
	./scripts/build-release.sh

clean:
	rm -rf build
