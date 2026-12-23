HUGO ?= hugo

.PHONY: all
all: serve

.PHONY: build
build:
	@$(HUGO) build --cleanDestinationDir --gc --minify --panicOnWarning

.PHONY: clean
clean:
	@rm -rf public resources .hugo_build.lock

.PHONY: serve
serve:
	@$(HUGO) server --openBrowser
