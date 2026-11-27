#!/bin/sh
# ---------------------------------------------------------------------------
# glibc-run — testes de REDE (roda com `make test-net`)
# Valora o --fetch de ponta a ponta com apps glibc reais do Debian:
# baixa o fecho completo (jq, nano, curl) numa cópia da árvore e executa
# cada um via glibc-run. Requer internet + curl/xz/dpkg-deb.
# ---------------------------------------------------------------------------
set -u

ROOT=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
GLIBC_RUN=$ROOT/glibc-run
FIX=$ROOT/tests/fixtures
WORK=$(mktemp -d /tmp/glibc-run-net.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

PASS=0; FAIL=0

t() { # t "descrição" <comando...>
	desc=$1; shift
	if "$@" >/dev/null 2>&1; then
		echo "  ✓ $desc"; PASS=$((PASS + 1))
	else
		echo "  ✗ $desc"; FAIL=$((FAIL + 1))
	fi
}

TREE=$WORK/tree
echo "== 0. cópia de trabalho da árvore =="
if ! cp -a "$ROOT/glibc" "$TREE"; then
	echo "  ✗ não consegui copiar glibc/"; exit 1
fi
echo "  ✓ cópia pronta ($(du -sh "$TREE" | cut -f1))"

# TODOS os testes usam a árvore com os pacotes fetchados — sem isso, o
# loader cairia nas libs musl do sistema (jq/curl do Alpine!) e os
# testes "passariam" por mistura de duas libcs
export GLIBC_DIR=$TREE

echo "== 1. --fetch com apps reais (jq nano curl) =="
t "fetch rc=0" \
	sh -c 'GLIBC_DIR="$1" "$2" --fetch jq nano curl' x "$TREE" "$GLIBC_RUN"
t "binário jq instalado"     test -x "$TREE/usr/bin/jq"
t "binário nano instalado"   test -x "$TREE/usr/bin/nano"
t "binário curl instalado"   test -x "$TREE/usr/bin/curl"
t "manifesto registrou jq"   sh -c 'grep -q "^jq	" "$1/.packages"' x "$TREE"
t "manifesto registrou curl" sh -c 'grep -q "^curl	" "$1/.packages"' x "$TREE"

echo "== 2. execução real dos apps =="
t "jq processa JSON" \
	sh -c '"$1" "$2" -n "[1,2,3]|add" | grep -qx 6' x "$GLIBC_RUN" "$TREE/usr/bin/jq"
t "nano --version" \
	sh -c '"$1" "$2" --version' x "$GLIBC_RUN" "$TREE/usr/bin/nano"
t "curl --version" \
	sh -c '"$1" "$2" --version' x "$GLIBC_RUN" "$TREE/usr/bin/curl"
t "--check do jq (nada musl/faltando)" \
	sh -c 'GLIBC_DIR="$1" "$2" --check "$1/usr/bin/jq"' x "$TREE" "$GLIBC_RUN"

echo "== 3. idempotência e erros =="
t "re-fetch é no-op (rc=0)" \
	sh -c 'GLIBC_DIR="$1" "$2" --fetch jq' x "$TREE" "$GLIBC_RUN"
t "pacote inexistente => rc=1" \
	sh -c 'GLIBC_DIR="$1" "$2" --fetch pacotefalso123 >/dev/null 2>&1; [ $? -eq 1 ]' x "$TREE" "$GLIBC_RUN"
t "fetch sem args => rc=2" \
	sh -c 'GLIBC_DIR="$1" "$2" --fetch >/dev/null 2>&1; [ $? -eq 2 ]' x "$TREE" "$GLIBC_RUN"

echo "== 4. higiene da árvore =="
t "manifesto sem duplicatas" \
	sh -c '! cut -f1 "$1/.packages" | sort | uniq -d | grep -q .' x "$TREE"
t "hello continua funcionando" \
	sh -c 'GLIBC_DIR="$1" "$2" "$3" | grep -q Hello' x "$TREE" "$GLIBC_RUN" "$FIX/hello-glibc"

echo "== 5. sugestão de pacotes (--check → --fetch) =="
SO_INDEX=${XDG_CACHE_HOME:-$HOME/.cache}/glibc-run/so-index-trixie.tsv
t "--index gera o mapa arquivo→pacote" \
	sh -c '"$1" --index >/dev/null 2>&1 && test -s "$2"' x "$GLIBC_RUN" "$SO_INDEX"
t "mapa: libncursesw.so.6 → libncursesw6" \
	sh -c 'grep -q "^libncursesw.so.6	" "$1"' x "$SO_INDEX"
# ranking do caminho: sem ele o "primeiro caminho vence" escolhia
# usr/lib/x86_64-linux-gnu/gl4es/libGL.so.1 (libgl4es0) e
# usr/lib/llvm-22/lib/libLLVM.so.22.1 (llvm-22-dev) — caminhos de fora do
# diretório padrão do linker
t "mapa: libGL.so.1 → libgl1 (não gl4es)" \
	sh -c 'grep -q "^libGL.so.1	libgl1$" "$1"' x "$SO_INDEX"
t "mapa: libLLVM.so.22.1 → libllvm22 (não llvm-22-dev)" \
	sh -c 'grep -q "^libLLVM.so.22.1	libllvm22$" "$1"' x "$SO_INDEX"
# fluxo iterativo com o binário nano: árvore limpa (cópia do repo, sem
# ncurses/tinfo) — cada check acusa o que falta e a sugestão, aplicada,
# deixa o próximo check mais limpo até rc=0
TREE2=$WORK/tree2
cp -a "$ROOT/glibc" "$TREE2"
mkdir -p "$WORK/nano"
cp "$TREE/usr/bin/nano" "$WORK/nano/nano"
t "check 1: acusa lib ausente (rc=1)" \
	sh -c 'GLIBC_DIR=$1 "$2" --check "$3" >/dev/null 2>&1; [ $? -eq 1 ]' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"
t "check 1: sugere libtinfo6 (exata)" \
	sh -c 'GLIBC_DIR=$1 "$2" --check "$3" 2>&1 | grep -q -- "--fetch libtinfo6$"' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"
t "seguindo a sugestão: --fetch libtinfo6" \
	sh -c 'GLIBC_DIR=$1 "$2" --fetch libtinfo6' x "$TREE2" "$GLIBC_RUN"
t "check 2: acusa o mix do libncursesw (musl)" \
	sh -c 'GLIBC_DIR=$1 "$2" --check "$3" 2>&1 | grep -q -- "mistura de duas libcs"' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"
t "check 2: sugere libncursesw6 (exata)" \
	sh -c 'GLIBC_DIR=$1 "$2" --check "$3" 2>&1 | grep -q -- "--fetch libncursesw6$"' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"
t "check 2: libc.musl do sistema não vira --fetch" \
	sh -c 'GLIBC_DIR=$1 "$2" --check "$3" 2>&1 | grep -q "não se resolve com --fetch"' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"
t "seguindo a sugestão: --fetch libncursesw6" \
	sh -c 'GLIBC_DIR=$1 "$2" --fetch libncursesw6' x "$TREE2" "$GLIBC_RUN"
t "check 3: limpo (rc=0)" \
	sh -c 'GLIBC_DIR=$1 "$2" --check "$3"' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"
t "nano roda com as sugestões aplicadas" \
	sh -c 'GLIBC_DIR=$1 "$2" "$3" --version' \
	x "$TREE2" "$GLIBC_RUN" "$WORK/nano/nano"

echo
echo "passou=$PASS falhou=$FAIL (testes de rede)"
[ "$FAIL" -eq 0 ]
