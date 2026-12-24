.PHONY: check

# What CI runs.
check:
	stylua --check lua tests
	shellcheck install.sh tests/install_test.sh docs/assets/tapes/publish.sh
	@for t in tests/*_test.lua; do luajit $$t || exit 1; done
