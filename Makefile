.PHONY: cli app dmg test install clean

cli:            ## Build the sweep command-line tool
	swift build -c release --product sweep
	@echo "Built .build/release/sweep"

app:            ## Build and sign Sweep.app into ./build
	@Scripts/bundle.sh

dmg:            ## Build a distributable disk image into ./dist
	@Scripts/make-dmg.sh

test:
	swift test

install: cli    ## Put sweep on your PATH
	install -m 0755 .build/release/sweep /usr/local/bin/sweep
	@echo "Installed /usr/local/bin/sweep"

clean:
	rm -rf .build build
