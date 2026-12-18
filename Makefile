CACHE_DIR := $(or $(TMPDIR),/tmp)/luciole-swift-cache

.PHONY: test build bundle install uninstall clean

test:
	mkdir -p $(CACHE_DIR)
	CLANG_MODULE_CACHE_PATH=$(CACHE_DIR) swift test -Xswiftc -module-cache-path -Xswiftc $(CACHE_DIR)

build:
	mkdir -p $(CACHE_DIR)
	CLANG_MODULE_CACHE_PATH=$(CACHE_DIR) swift build -c release -Xswiftc -module-cache-path -Xswiftc $(CACHE_DIR)

bundle:
	./Scripts/bundle.sh

install: bundle
	./Scripts/install.sh

uninstall:
	./Scripts/uninstall.sh

clean:
	rm -rf .build build
