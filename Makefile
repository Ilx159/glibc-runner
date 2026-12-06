# ---------------------------------------------------------------------------
# glibc-run — alvos de conveniência; o trabalho real é ./install.sh
#
#   make install              instala em ~/.local (sem sudo)
#   make install PREFIX=/usr/local   instala global (precisa de sudo)
#   make uninstall            remove
#   make test                 roda a bateria de testes
#   make dist                 gera o tarball de distribuição
#   make status               mostra o que está instalado
# ---------------------------------------------------------------------------
PREFIX ?= $(HOME)/.local
VERSION := 1.3
DIST    := glibc-run-$(VERSION).tar.gz

.PHONY: help install uninstall test test-net dist status

help:
	@echo "alvos: install | uninstall | test | test-net | dist | status"
	@echo "PREFIX atual: $(PREFIX)"

install:
	PREFIX="$(PREFIX)" ./install.sh install

uninstall:
	PREFIX="$(PREFIX)" ./install.sh uninstall

status:
	PREFIX="$(PREFIX)" ./install.sh status

test:
	./tests/run-tests.sh

test-net:
	./tests/run-net-tests.sh

dist:
	rm -f "$(DIST)"
	tar czf "$(DIST)" \
		--transform 's,^,glibc-run-$(VERSION)/,' \
		glibc-run install.sh Makefile README.md LICENSE \
		glibc tests
	@echo "gerado: $(DIST) ($$(du -h "$(DIST)" | cut -f1))"
