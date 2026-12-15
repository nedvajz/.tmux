.PHONY: init test

init:
	git submodule update --init --recursive
	ln -sf $(CURDIR)/tmux.conf $(HOME)/.tmux.conf

test:
	/opt/homebrew/bin/bash tests/tab-rows.test.sh
