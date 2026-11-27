# glibc-run

Executa binários dinâmicos compilados contra a **glibc** em sistemas
**Alpine Linux** (musl) — sem root, sem Docker, sem modificar o sistema.

O Alpine usa musl como libc; binários de Debian/Ubuntu (e a maioria dos
pré-compilados) esperam a glibc e simplesmente não rodam (ou morrem de
forms confusas com o shim `gcompat`). O `glibc-run` resolve isso com uma
árvore autocontida de bibliotecas glibc (extraídas de pacotes oficiais do
Debian 13) e um mecanismo de execução que mantém o programa "acreditando"
que está num sistema glibc de verdade.

## Instalação

```sh
./install.sh                     # instala em ~/.local (sem sudo)
make install PREFIX=/usr/local   # alternativa global (com sudo)
```

Depois garanta que `~/.local/bin` esteja no PATH:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

Verifique:

```sh
glibc-run --version
glibc-run --help
```

## Uso

```sh
glibc-run ./meu-programa --argumentos     # executa com a glibc da árvore
glibc-run --list  ./meu-programa          # de onde vêm as bibliotecas
glibc-run --check ./meu-programa          # audita: falta algo? caiu em lib musl?
```

Exemplos reais validados:

```sh
glibc-run ./AudioRelay/bin/AudioRelay      # app jpackage + JVM 17 + GUI + áudio
glibc-run /opt/app/bin/ferramenta-debian
```

Variáveis de ambiente:

| Variável            | Efeito                                             |
|---------------------|----------------------------------------------------|
| `GLIBC_DIR`         | aponta para outra árvore glibc (senão, procura automaticamente) |
| `GLIBC_RUN_MODE`    | `auto` (padrão) \| `ns` \| `manual`                |
| `GLIBC_DEBIAN_SUITE`| suíte do índice usado por `--fetch` (padrão: `trixie`) |
| `LD_LIBRARY_PATH`   | caminhos extras, procurados após os da árvore      |

## Instalar mais software na árvore

```sh
glibc-run --fetch jq nano        # baixa os pacotes + fecho de dependências
glibc-run --fetch curl           # e extrai tudo em glibc/
glibc-run glibc/usr/bin/jq ...   # os binários também ficam utilizáveis
```

O `--fetch` consulta o índice oficial do Debian (cacheado por 7 dias em
`~/.cache/glibc-run/`), resolve o fecho completo de `Depends` (incluindo
pacotes virtuais via `Provides`), baixa os `.deb` e extrai em `glibc/`.
O que já está é pulado — rodar de novo é no-op. Cada extração é registrada
no manifesto `glibc/.packages`.

Sempre dá pra fazer o caminho manual também:

```sh
dpkg-deb -x pacote.deb glibc/
glibc-run --check ./novo-app    # confira que nada caiu em lib musl
```

## Como funciona

1. **Classificação** — o `PT_INTERP` do ELF decide o caminho: dinâmico
   glibc → nosso loader; musl/estático/script → execução direta (nativo).
2. **Modo `ns`** (padrão) — cria um namespace de usuário+montagem com
   `unshare -Urm` e faz *bind-mount* do loader glibc sobre
   `/lib64/ld-linux-x86-64.so.2` **só dentro do namespace**. O kernel
   executa o programa normalmente: `/proc/self/exe` fica correto
   (essencial para launchers jpackage, Go etc.) e **nada muda no
   sistema** (verifique: `grep ld-linux /proc/self/mountinfo` = vazio).
3. **Modo `manual`** — fallback sem namespace: o loader é invocado com
   `--library-path`. Funciona, mas `/proc/self/exe` passa a ser o
   ld-linux e quebra programas que se introspecionam.
4. **Auditoria** — `--check` lista as dependências e aponta qualquer
   biblioteca que resolveu para o musl do sistema (mistura de duas
   libcs = corrupção silenciosa) ou que não foi encontrada.

## Estrutura do projeto

```
glibc-run/
├── glibc-run            o comando (sh portável)
├── glibc/               árvore glibc (Debian 13) — veja glibc/README.md
│   └── .packages        manifesto do que foi extraído (alimenta o --fetch)
├── install.sh           instalador/desinstalador (fonte única)
├── Makefile             atalhos: install, uninstall, test, test-net, dist
├── tests/
│   ├── run-tests.sh     bateria offline (make test — 24 testes)
│   ├── run-net-tests.sh testes de rede com apps reais (make test-net)
│   └── fixtures/        binário glibc de teste + fonte
├── .gitignore
└── README.md            este arquivo
```

## Desenvolvimento

```sh
make test          # 24 testes offline (classificação, ns/manual, check, instalação)
make test-net      # 15 testes de rede: --fetch + execução de jq/nano/curl reais
make dist          # gera glibc-run-<versão>.tar.gz para distribuir
make status        # mostra o que está instalado e onde
```

O `--check` é o melhor amigo ao adicionar software: ele diz exatamente
qual `.deb` do Debian falta extrair em `glibc/` — ou use `--fetch` e
deixe o resolvedor fazer isso:

```sh
glibc-run --fetch <pacote>       # fecho automático via índice Debian
glibc-run --check ./novo-app     # ou manual: dpkg-deb -x + auditoria
```

## Limitações

- Ferramentas musl executadas como filhos do programa glibc herdam o
  `LD_LIBRARY_PATH` e podem carregar o `libz.so.1` da árvore (mesmo
  soname) — se uma subprocesso musl quebrar, rode-a com `LD_LIBRARY_PATH=`
  limpo.
- Caso de estudo completo (AudioRelay 0.27.5, bug do RtAudio com
  devices PipeWire sem `device.description`, workaround ALSA):
  [`glibc/README.md`](glibc/README.md).
