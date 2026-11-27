# glibc/ — runtime glibc para Alpine Linux

Árvore autocontida da GNU C Library (mais `libstdc++`, `libgcc_s`,
`libcrypt`, X11, áudio e fontes) usada pelo script **`../glibc-run`** para
executar binários compilados contra a glibc em sistemas Alpine (musl), sem
root e sem modificar o sistema.

## Origem e versões

Tudo extraído de pacotes oficiais do **Debian 13 (trixie)** com
`dpkg-deb -x`:

### Core

| Pacote            | Versão                        | O que trouxe                    |
|-------------------|-------------------------------|---------------------------------|
| `libc6`           | 2.41-12+deb13u5               | ld-linux, libc, libm, libdl, libpthread, librt, libresolv, libutil, libnss_*, gconv, … |
| `libstdc++6`      | 14.2.0-19 (gcc-14)            | `libstdc++.so.6`                |
| `libgcc-s1`       | 14.2.0-19 (gcc-14)            | `libgcc_s.so.1`                 |
| `libcrypt1`       | 1:4.4.38-1 (libxcrypt)        | `libcrypt.so.1`                 |
| `zlib1g`          | 1:1.3.dfsg+really1.3.1-1      | `libz.so.1` (ex.: `java`)       |

### GUI / X11

| Pacote         | Versão      | Pacote        | Versão         |
|----------------|-------------|---------------|----------------|
| `libx11-6`     | 1.8.12-1    | `libxext6`    | 1.3.4-1+b3     |
| `libx11-xcb1`  | 1.8.12-1    | `libxi6`      | 1.8.2-1        |
| `libxcb1`      | 1.17.0-2+b1 | `libxrender1` | 0.9.12-1       |
| `libxau6`      | 1.0.11-1    | `libxtst6`    | 1.2.5-1        |
| `libxdmcp6`    | 1.1.5-1     | `libx11-data` | 1.8.12-1 (dados) |

### Áudio

| Pacote          | Versão              | Pacote            | Versão             |
|-----------------|---------------------|-------------------|--------------------|
| `libasound2t64` | 1.2.14-1+deb13u1    | `libpulse0`       | 17.0+dfsg1-2+b1    |
| `libasound2-data` | 1.2.14-1+deb13u1  | `libsndfile1`     | 1.2.2-2+deb13u1    |
| `libflac14`     | 1.5.0+ds-2          | `libvorbis0a/enc` | 1.3.7-3            |
| `libogg0`       | 1.3.5-3+b2          | `libopus0`        | 1.5.2-2            |
| `libmpg123-0t64`| 1.32.10-1+deb13u1   | `libmp3lame0`     | 3.100-6+b3         |
| `libasyncns0`   | 0.8-6+b5            |                   |                    |

### Fontes

| Pacote           | Versão                    |
|------------------|---------------------------|
| `libfreetype6`   | 2.13.3+dfsg-1+deb13u2     |
| `libfontconfig1` | 2.15.0-2.3                |
| `fontconfig-config`, `fonts-dejavu-core/mono` | 2.15.0-2.3 / 2.37-8 |

### Transitivas / dados

`libdbus-1-3` 1.16.2-2, `libsystemd0` 257.13-1, `libcap2` 2.75-10,
`libexpat1` 2.9.0-1, `libbrotli1` 1.1.0-2, `libbz2-1.0` 1.0.8-6,
`libpng16-16t64` 1.6.48-1, `x11-common`, `lsb-base`, `debconf`,
`sysvinit-utils` (só arquivos de dados/scripts).

## Estrutura

```
glibc/
├── README.md          este arquivo
├── lib/               ← core do glibc (layout flat)
│   ├── ld-linux-x86-64.so.2   loader dinâmico (o "intérprete" dos binários)
│   ├── libc.so.6  libm.so.6  libdl.so.2  libpthread.so.0  librt.so.1
│   ├── libresolv.so.2  libutil.so.1  libnss_*.so.2  libanl  libmvec …
│   ├── libgcc_s.so.1  libstdc++.so.6 → libstdc++.so.6.0.33
│   ├── libcrypt.so.1 → libcrypt.so.1.1.0
│   └── gconv/                 módulos de conversão de charset (iconv)
├── lib64/
│   └── ld-linux-x86-64.so.2   symlink p/ ../lib/… (caminho canônico do INTERP)
├── usr/lib/x86_64-linux-gnu/  libs de .deb extraídos (71 libs: X11, áudio,
│   │                          fontes, zlib, … — o glibc-run varre este dir)
│   └── pulseaudio/            libpulsecommon-17.0.so (layout Debian)
└── usr/share/                 dados: alsa/, fonts/, X11/, fontconfig/, …
```

`glibc/etc/passwd` é gerado automaticamente pelo `glibc-run` no modo
namespace (corrigindo o `home` dentro do ns); pode ser ignorado.

## Uso

```sh
../glibc-run ./meu-programa --argumentos     # executa
../glibc-run --list  ./meu-programa          # mostra de onde vêm as libs
../glibc-run --check ./meu-programa          # audita: falta algo ou caiu em lib musl?
```

Detalhes e variáveis de ambiente (`GLIBC_DIR`, `GLIBC_RUN_MODE`):
`../glibc-run --help`.

## Adicionando bibliotecas

O caminho fácil (resolve o fecho de dependências sozinho):

```sh
../glibc-run --fetch libx11-6 libasound2t64   # + transitivas, via índice Debian
../glibc-run --check ./meu-programa           # confira se nada resolveu musl
```

Manualmente, qualquer `.deb` do Debian (amd64) pode ser extraído aqui — o
script varre a árvore inteira por diretórios com `.so` (qualquer layout):

```sh
curl -O https://deb.debian.org/debian/pool/main/<caminho>/<pacote>.deb
dpkg-deb -x <pacote>.deb glibc/
../glibc-run --check ./meu-programa   # confira se nada resolveu musl
```

> **Por que isso é necessário:** o loader do glibc procura bibliotecas
> ausentes também nos diretórios padrão do sistema (`/lib`, `/usr/lib`),
> onde no Alpine só existem versões **musl**. Carregar uma lib musl num
> processo glibc mistura duas libcs e o programa quebra de formas
> confusas (ou morre silenciosamente). O `--check` faz exatamente esse
> diagnóstico: qualquer `=> /usr/lib/…` ou `=> /lib/…` é sinal de que o
> `.deb` correspondente precisa ser extraído em `glibc/`.

## Modos de execução (`GLIBC_RUN_MODE`)

- **`ns`** (padrão quando disponível): cria um namespace de
  usuário+montagem com `unshare -Urm` e faz *bind-mount* do loader do
  glibc sobre `/lib64/ld-linux-x86-64.so.2` **dentro do namespace**.
  O kernel então executa o programa normalmente: `/proc/self/exe` fica
  correto (essencial para launchers do jpackage, Go, etc.),
  subprocessos herdam o namespace e nada é modificado no sistema
  (verificável: `grep ld-linux /proc/self/mountinfo` fica vazio).
  Dentro do ns o processo é uid 0 mapeado para o seu usuário real —
  arquivos criados continuam sendo seus; um `/etc/passwd` falso é
  montado para manter o `home` correto.
- **`manual`**: o loader é invocado explicitamente com `--library-path`.
  Não precisa de namespace, mas `/proc/self/exe` do programa passa a ser
  o `ld-linux` (programas que se introspecionam podem falhar) e
  subprocessos glibc não herdam o loader.

## Caso de estudo: AudioRelay 0.27.5

Validação de ponta a ponta (binário jpackage + JVM 17 + GUI + áudio):

```sh
../glibc-run ./AudioRelay/bin/AudioRelay
```

Funciona: janela, OpenGL, rede e áudio (Pulse **ou** ALSA). Histórico do
diagnóstico, caso algum dia regrida:

1. **`/proc/self/exe`** — o modo manual quebrava o launcher jpackage;
   resolvido pelo modo `ns` (bind-mount do loader no namespace).
2. **`libz.so.1` faltando** — o `java` precisava do `zlib1g` do Debian;
   extraído em `usr/lib/x86_64-linux-gnu`.
3. **Bug upstream no RtAudio** (não é do runner — acontece também em
   Arch/Ubuntu com PipeWire): o código do RtAudio faz
   `std::string(pa_proplist_gets(proplist, "device.description"))`
   **sem checagem de NULL**. Qualquer device PipeWire sem essa propriedade
   derruba o app com
   `std::logic_error: basic_string::_M_construct null not valid`.
   No nosso caso o gatilho era a source virtual `node-pipewire:…` criada
   por outros apps (ex.: stoat-desktop) — apps que criam sinks/sources
   custom sem `device.description` causam o mesmo efeito. Workarounds:
   - fechar o app criador da source (some sozinha quando `object.linger=false`), ou
   - forçar ALSA: `PULSE_SERVER=unix:/nao-existe ../glibc-run ./AudioRelay/bin/AudioRelay`
4. **Warnings inofensivos** ao abrir: `libasound_module_ctl_pipewire.so`
   ausente (é o plugin pipewire do Debian, não extraído) e
   `Invalid CTL pulse` — o RtAudio usa o backend Pulse diretamente e não
   precisa deles.

## Limitações conhecidas

- `LD_LIBRARY_PATH` precisa ser exportado para o programa (é assim que o
  loader descobre a árvore). Ferramentas **musl** executadas como
  filhos do programa herdam esse caminho e podem acabar carregando o
  `libz.so.1` glibc (mesmo soname) — se uma subprocesso musl quebrar,
  rode-a com `LD_LIBRARY_PATH=` limpo.
- Locale/`/etc/nsswitch.conf`/`zoneinfo` usam os arquivos do sistema
  Alpine (formato compatível).
- `--list`/`--check` de uma `.so` avulsa incluem o diretório do arquivo
  e seus subdiretórios de 1 nível no caminho de procura (para achar, por
  exemplo, `server/libjvm.so` ao auditar `libawt_xawt.so`); na execução
  real esse contexto vem do processo que carrega a lib.
