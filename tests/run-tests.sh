#!/bin/sh
# ---------------------------------------------------------------------------
# glibc-run — bateria de testes (roda com `make test`)
# Cobre: execução (ns/manual), classificação ELF, --list/--check (positivo
# e negativo), resolução via PATH, e a instalação via install.sh.
# Testes que dependem de software externo (AudioRelay) são pulados se não
# encontrado — defina AUDIORELAY_DIR para incluí-los.
# ---------------------------------------------------------------------------
set -u

ROOT=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
GLIBC_RUN=$ROOT/glibc-run
FIX=$ROOT/tests/fixtures
WORK=$(mktemp -d /tmp/glibc-run-tests.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

PASS=0; FAIL=0; SKIP=0

t() { # t "descrição" <comando...>
	desc=$1; shift
	if "$@" >/dev/null 2>&1; then
		echo "  ✓ $desc"; PASS=$((PASS + 1))
	else
		echo "  ✗ $desc"; FAIL=$((FAIL + 1))
	fi
}
skip() { echo "  - $desc (pulado: $1)"; SKIP=$((SKIP + 1)); }

# ---- artefatos de teste (gerados na hora) --------------------------------
printf 'int main(void){return 42;}\n' > "$WORK/st.c"
if command -v gcc >/dev/null 2>&1; then
	gcc -o "$WORK/static-test" "$WORK/st.c" -static 2>/dev/null || rm -f "$WORK/static-test"
fi
printf '#!/bin/sh\necho script-ok "$1"\n' > "$WORK/teste.sh"
chmod +x "$WORK/teste.sh"

echo "== 1. classificação e execução =="
t "help sai com 0"                 "$GLIBC_RUN" --help
t "version"                        sh -c '"$0" --version | grep -q glibc-run' "$GLIBC_RUN"
t "hello glibc (modo auto)"        sh -c '"$0" "$1" | grep -q "Hello, world!"' "$GLIBC_RUN" "$FIX/hello-glibc"
t "hello via PATH"                 sh -c 'PATH="$1:$PATH" "$2" hello-glibc | grep -q Hello' x "$FIX" "$GLIBC_RUN"
t "modo manual"                    sh -c 'GLIBC_RUN_MODE=manual "$0" "$1" | grep -q Hello' "$GLIBC_RUN" "$FIX/hello-glibc"
if [ -x "$WORK/static-test" ]; then
	t "binário estático (rc=42)"    sh -c '"$0" "$1"; [ $? -eq 42 ]' "$GLIBC_RUN" "$WORK/static-test"
else
	skip "sem gcc para gerar o teste estático"
fi
t "binário musl roda nativo"       sh -c '"$0" /bin/busybox echo ok | grep -q ok' "$GLIBC_RUN"
t "script shell"                   sh -c '"$0" "$1" arg | grep -q script-ok' "$GLIBC_RUN" "$WORK/teste.sh"
t "programa inexistente => 127"    sh -c '"$0" /nao/existe; [ $? -eq 127 ]' "$GLIBC_RUN"

# casca estática (o padrão AppImage): o alvo não usa loader, mas o filho
# glibc precisa dele — o namespace faz o filho herdar
t "launchers estáticos: filho glibc herda o loader" \
	sh -c '"$0" "$1" "$2" | grep -q Hello' "$GLIBC_RUN" "$FIX/static-launcher" "$FIX/hello-glibc"
t "script com GLIBC_RUN_MODE=ns: filho herda o loader" \
	sh -c 'GLIBC_RUN_MODE=ns "$0" "$1" | grep -q Hello' "$GLIBC_RUN" "$FIX/launcher.sh"
t "script em auto: roda nativo (sem env da árvore)" \
	sh -c '! "$0" "$1" 2>&1 | grep -q Hello' "$GLIBC_RUN" "$FIX/launcher.sh"
t "GLIBC_RUN_MODE inválido => 2" \
	sh -c 'GLIBC_RUN_MODE=bode "$0" /bin/true >/dev/null 2>&1; [ $? -eq 2 ]' "$GLIBC_RUN"

# regressão: a árvore com libcrypto (fetch de curl/openssl) — o modo ns
# gerava o etc/passwd DEPOIS de exportar o LD_LIBRARY_PATH da árvore e o
# mkdir (coreutils, musl) achava o libcrypto glibc e morria com
# "Error relocating", abortando o script (set -eu)
TREE_C=$WORK/tree-crypto
cp -a "$ROOT/glibc" "$TREE_C"
cp "$FIX/hello-glibc" "$TREE_C/lib/libcrypto.so.3"
t "ns com libcrypto na árvore (passwd antes do export)" \
	sh -c 'GLIBC_DIR=$1 GLIBC_RUN_MODE=ns "$0" "$2" | grep -q Hello' \
	"$GLIBC_RUN" "$TREE_C" "$FIX/hello-glibc"

echo "== 2. --list / --check =="
t "--list hello"                   "$GLIBC_RUN" --list "$FIX/hello-glibc"
t "--check hello => 0"             "$GLIBC_RUN" --check "$FIX/hello-glibc"
t "--list musl"                    "$GLIBC_RUN" --list /bin/busybox
t "--list em .so"                  "$GLIBC_RUN" --list "$ROOT/glibc/lib/libstdc++.so.6"

# ELF estático sem interpretador (casca de AppImage, binário -static): o
# --list do loader reclamava do próprio arquivo ("ELF file ABI version
# invalid") e o parser extraía o NOME DO PROGRAMA como se fosse uma lib
# faltando — daí o --fetch absurdo sugerindo o .AppImage pra instalar
t "--check estático => 0"          sh -c '"$1" --check "$2" >/dev/null 2>&1; [ $? -eq 0 ]' x "$GLIBC_RUN" "$FIX/static-launcher"
t "--check estático avisa estático" sh -c '"$1" --check "$2" 2>&1 | grep -q "binário estático"' x "$GLIBC_RUN" "$FIX/static-launcher"
t "--check estático não sugere --fetch" \
	sh -c '! "$1" --check "$2" 2>&1 | grep -q -- "--fetch"' x "$GLIBC_RUN" "$FIX/static-launcher"
t "--list estático => 0"           sh -c '"$1" --list "$2" >/dev/null 2>&1; [ $? -eq 0 ]' x "$GLIBC_RUN" "$FIX/static-launcher"

# AppImage real (casca estática + payload dinâmico no squashfs): o --check
# tem que extrair e auditar o PAYLOAD — jamais sugerir um --fetch com o
# nome do próprio .AppImage
APPIMAGE=${APPIMAGE:-}
if [ -z "$APPIMAGE" ]; then
	for c in "$HOME/Programs/"*.AppImage /home/ilx/Programs/*.AppImage; do
		[ -x "$c" ] && APPIMAGE=$c && break
	done
fi
if [ -n "$APPIMAGE" ] && [ -x "$APPIMAGE" ]; then
	t "--check AppImage audita o payload" \
		sh -c '"$1" --check "$2" 2>&1 | grep -q "auditando o payload"' x "$GLIBC_RUN" "$APPIMAGE"
	t "--check AppImage não sugere fetch do próprio arquivo" \
		sh -c '! "$1" --check "$2" 2>&1 | grep -qi -- "--fetch.*appimage"' x "$GLIBC_RUN" "$APPIMAGE"
else
	desc="AppImage de teste"
	skip "AppImage não encontrado (defina APPIMAGE)"
fi

# caso negativo: árvore mínima (só loader+libc) audita uma CÓPIA da lib
# lá de fora — sem as vizinhas do repositório no caminho, o --check tem
# que acusar rc=1 e sugerir o --fetch de cada problema
mkdir -p "$WORK/min/lib"
cp -a "$ROOT/glibc/lib/ld-linux-x86-64.so.2" "$WORK/min/lib/" 2>/dev/null
cp -a "$ROOT/glibc/lib/libc.so.6" "$WORK/min/lib/" 2>/dev/null
cp -L "$ROOT/glibc/lib/libstdc++.so.6" "$WORK/min/lib/" 2>/dev/null
if [ -e "$WORK/min/lib/ld-linux-x86-64.so.2" ] && [ -e "$WORK/min/lib/libstdc++.so.6" ]; then
	t "--check negativo => 1 (lib faltando)" \
		sh -c 'GLIBC_DIR="$1" "$2" --check "$3" >/dev/null 2>&1; [ $? -eq 1 ]' \
		x "$WORK/min" "$GLIBC_RUN" "$WORK/min/lib/libstdc++.so.6"
	t "--check negativo sugere --fetch" \
		sh -c 'GLIBC_DIR="$1" "$2" --check "$3" 2>&1 | grep -q -- "--fetch"' \
		x "$WORK/min" "$GLIBC_RUN" "$WORK/min/lib/libstdc++.so.6"
	# índice de arquivos isolado: com o sonome no mapa, a sugestão vem
	# exata (linha terminando no nome do pacote, sem "(aproximado)")
	mkdir -p "$WORK/cache/glibc-run"
	printf 'libm.so.6\tlibc6-EXATO\n' > "$WORK/cache/glibc-run/so-index-trixie.tsv"
	t "--check usa o índice p/ nome exato" \
		sh -c 'XDG_CACHE_HOME=$1 GLIBC_DIR=$2 "$3" --check "$4" 2>&1 | grep -q -- "--fetch libc6-EXATO$"' \
		x "$WORK/cache" "$WORK/min" "$GLIBC_RUN" "$WORK/min/lib/libstdc++.so.6"
else
	skip "não conseguiu montar a árvore mínima"
fi
t "--index com argumento => 2" \
	sh -c '"$1" --index foo >/dev/null 2>&1; [ $? -eq 2 ]' x "$GLIBC_RUN"
t "GLIBC_DIR inválido => 1"        sh -c 'GLIBC_DIR=/nao/existe "$0" /bin/true; [ $? -eq 1 ]' "$GLIBC_RUN"

echo "== 3. instalação (install.sh) =="
if [ -x "$ROOT/install.sh" ]; then
	PREFIX=$WORK/prefix "$ROOT/install.sh" install >/dev/null 2>&1
	t "instala comando"              test -x "$WORK/prefix/bin/glibc-run"
	t "instala árvore"               test -e "$WORK/prefix/lib/glibc-run/glibc/lib/ld-linux-x86-64.so.2"
	t "instalado roda hello"         sh -c '"$1" "$2" | grep -q Hello' x "$WORK/prefix/bin/glibc-run" "$FIX/hello-glibc"
	t "status"                       sh -c 'PREFIX=$1 "$2" status | grep -q "^instalado"' x "$WORK/prefix" "$ROOT/install.sh"
	PREFIX=$WORK/prefix "$ROOT/install.sh" uninstall >/dev/null 2>&1
	t "uninstall remove tudo"        sh -c '[ ! -e "$1/bin/glibc-run" ] && [ ! -e "$1/lib/glibc-run" ]' x "$WORK/prefix"
else
	skip "install.sh ausente"
fi

echo "== 4. AudioRelay (opcional) =="
AR=${AUDIORELAY_DIR:-}
if [ -z "$AR" ]; then
	for c in "$HOME/Programs/AudioRelay" /home/ilx/Programs/AudioRelay; do
		[ -x "$c/bin/AudioRelay" ] && AR=$c && break
	done
fi
if [ -n "$AR" ] && [ -x "$AR/bin/AudioRelay" ]; then
	t "--check java do AudioRelay"   "$GLIBC_RUN" --check "$AR/lib/runtime/bin/java"
	t "java -version"                sh -c '"$0" "$1" -version 2>&1 | grep -qE "[0-9]+\.[0-9]+\.[0-9]+"' "$GLIBC_RUN" "$AR/lib/runtime/bin/java"
	t "--check libawt_xawt (libjvm)" "$GLIBC_RUN" --check "$AR/lib/runtime/lib/libawt_xawt.so"
	t "--check libnative-rtaudio"    "$GLIBC_RUN" --check "$AR/lib/runtime/lib/libnative-rtaudio.so"
else
	skip "AudioRelay não encontrado (defina AUDIORELAY_DIR)"
fi

echo
echo "passou=$PASS falhou=$FAIL pulados=$SKIP"
[ "$FAIL" -eq 0 ]
