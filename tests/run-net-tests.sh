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

echo
echo "passou=$PASS falhou=$FAIL (testes de rede)"
[ "$FAIL" -eq 0 ]
