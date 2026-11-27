#!/bin/sh
# ---------------------------------------------------------------------------
# glibc-run — instalador / desinstalador (sh puro, sem dependências)
#
#   ./install.sh                  instala em $PREFIX (padrão: ~/.local)
#   PREFIX=/usr/local ./install.sh install
#   ./install.sh uninstall        remove a instalação em $PREFIX
#   ./install.sh status           mostra onde está / estaria instalado
#
# Layout instalado:
#   $PREFIX/bin/glibc-run                o comando
#   $PREFIX/lib/glibc-run/glibc/         a árvore de bibliotecas
#
# Com ~/.local, nenhum sudo é necessário. Se ~/.local/bin não estiver no
# PATH, o instalador avisa no final.
# ---------------------------------------------------------------------------
set -eu

PREFIX=${PREFIX:-$HOME/.local}
BIN=$PREFIX/bin/glibc-run
TREE=$PREFIX/lib/glibc-run/glibc

# diretório deste script (resolve symlinks)
SELF=$0
case $SELF in */*) ;; *) SELF=$(command -v "$SELF" 2>/dev/null || printf '%s' "$SELF") ;; esac
SRC=$(CDPATH= cd "$(dirname "$SELF")" && pwd)

cmd=${1:-install}

# o que instalar (árvore e script devem estar no fonte)
if [ ! -x "$SRC/glibc-run" ] || [ ! -d "$SRC/glibc" ]; then
	echo "install.sh: fontes incompletos em $SRC (esperado: glibc-run + glibc/)" >&2
	exit 1
fi
# sanity: a árvore precisa ter o loader
if [ ! -e "$SRC/glibc/lib/ld-linux-x86-64.so.2" ] \
&& [ ! -e "$SRC/glibc/lib64/ld-linux-x86-64.so.2" ]; then
	echo "install.sh: árvore glibc sem ld-linux — incompleta" >&2
	exit 1
fi

case $cmd in
install)
	mkdir -p "$PREFIX/bin" "$PREFIX/lib/glibc-run"
	# troca limpa: remove a árvore anterior pra não deixar resquício de
	# versões antigas de libs
	rm -rf "$TREE"
	cp -a "$SRC/glibc" "$TREE"          # -a preserva symlinks (libstdc++ etc.)
	cp -f "$SRC/glibc-run" "$BIN"
	chmod 0755 "$BIN"
	# passwd é gerado em runtime pelo modo namespace — não instalar
	rm -f "$TREE/etc/passwd"

	echo "instalado:"
	echo "  comando: $BIN"
	echo "  árvore:  $TREE"
	# o script acha a árvore via bin/../lib/glibc-run/glibc ✓
	case ":$PATH:" in
		*":$PREFIX/bin:"*) echo "  PATH:    $PREFIX/bin ✓" ;;
		*)
			echo "  PATH:    $PREFIX/bin NÃO está no PATH — adicione ao seu shell:"
			echo "           export PATH=\"$PREFIX/bin:\$PATH\""
			;;
	esac
	;;

uninstall)
	rm -f "$BIN"
	rm -rf "$PREFIX/lib/glibc-run"
	echo "removido de $PREFIX (bin + lib/glibc-run)"
	;;

status)
	if [ -x "$BIN" ]; then
		echo "instalado: $BIN ($("$BIN" --version 2>/dev/null || echo '?'))"
		if [ -d "$TREE" ]; then
			echo "árvore:    $TREE ($(find "$TREE" -name '*.so*' | wc -l) libs)"
		else
			echo "árvore:    AUSENTE em $TREE — reinstale com ./install.sh install"
		fi
	else
		echo "não instalado (esperado em $BIN)"
	fi
	;;

*)
	echo "uso: ./install.sh [install|uninstall|status]" >&2
	exit 2
	;;
esac
