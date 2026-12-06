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
                                          # (e imprime o --fetch sugerido p/ cada problema)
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

> **Atenção:** `make install` / `./install.sh install` fazem *troca
> limpa* — a árvore instalada é substituída pela do repositório, então
> pacotes extras que você baixou com `--fetch` são perdidos (o
> instalador avisa quando isso vai acontecer). Depois de reinstalar,
> rode o `--fetch` de novo: os `.deb` continuam no cache, é só extrair.

### De onde vêm os nomes dos pacotes

O `--check` não baixa nada sozinho — ele só **sugere**, ao lado de cada
problema, o comando `--fetch` correspondente; você decide se roda:

```
$ glibc-run --check ./meu-app
	libX11.so.6 => not found
	...
glibc-run: ✗ bibliotecas não encontradas na árvore:
glibc-run:   libX11.so.6 → glibc-run --fetch libx11-6
glibc-run: tudo de uma vez:
glibc-run:   glibc-run --fetch libx11-6 libpulse0
```

O nome do pacote vem de três camadas, da mais exata pra mais
aproximada: o índice de arquivos (se existir), uma heurística da
convenção de nomes do dpkg confirmada contra o índice de pacotes já
baixado, ou a heurística pura (marcada com `(aproximado)`). Quando nem
a heurística bate com um pacote real do índice, ele **não** sugere um
`--fetch` que vai falhar com "pacote não encontrado": avisa que o
sonome é `sem pacote Debian equivalente — lib do próprio app ou do
sistema`. Idem para libs do musl do sistema (`libc.musl-x86_64.so.1`),
que não se resolvem com `--fetch`. Pra nomes exatos, rode uma vez:

```sh
glibc-run --index    # baixa o Contents do Debian (~13 MB, 1x a cada 7 dias)
```

Sempre dá pra fazer o caminho manual também:

```sh
dpkg-deb -x pacote.deb glibc/
glibc-run --check ./novo-app    # confira que nada caiu em lib musl
```

## Como funciona

1. **Classificação** — o `PT_INTERP` do ELF decide o caminho: dinâmico
   glibc → nosso loader; musl → execução direta (nativo, ambiente
   intacto); **estático e script** → também entram no namespace (em
   `auto`), porque os *filhos* deles podem precisar do loader glibc.
2. **Modo `ns`** (padrão) — cria um namespace de usuário+montagem com
   `unshare -Urm` e faz *bind-mount* do loader glibc sobre
   `/lib64/ld-linux-x86-64.so.2` **só dentro do namespace**. O kernel
   executa o programa normalmente: `/proc/self/exe` fica correto
   (essencial para launchers jpackage, Go etc.) e **nada muda no
   sistema** (verifique: `grep ld-linux /proc/self/mountinfo` = vazio).
3. **Modo `manual`** — fallback sem namespace: o loader é invocado com
   `--library-path`. Funciona, mas `/proc/self/exe` passa a ser o
   ld-linux e quebra programas que se introspecionam.
4. **Auditoria + sugestão** — `--check` lista as dependências, aponta
   qualquer biblioteca que resolveu para o musl do sistema (mistura de
   duas libcs = corrupção silenciosa) ou que não foi encontrada, e
   imprime ao lado de cada problema o `--fetch` sugerido com o nome do
   pacote Debian — nada é baixado sem você rodar o comando.

### AppImage

AppImage é um caso previsto: a **casca** é um ELF estático (não usa
libc nenhuma) que monta um squashfs via FUSE e faz `exec` do payload —
que é um binário glibc dinâmico. Como a casca estática entra no
namespace, o `exec` do payload herda o bind-mount do loader e roda
certo, sem FUSE (se não houver `fusermount`, o runtime extrai para
`/tmp` e segue):

```sh
glibc-run ./MeuApp.AppImage              # direto, como qualquer binário
glibc-run ./MeuApp.AppImage --check      # audita o payload
glibc-run ./MeuApp.AppImage --appimage-extract   # só extrair
```

`--list` e `--check` **extraindo o payload**: a casca não tem
dependências dinâmicas nenhuma (é ELF estático sem `PT_INTERP`), então
auditar ela seria inútil — e era pior: o loader reclamava do próprio
arquivo e o `--check` acabava sugerindo um `--fetch` com o *nome do
`.AppImage`*. Agora o script detecta o squashfs (`hsqs`), extrai para um
tmp, acha o binário dinâmico de dentro (segue o `exec` do `AppRun` e, se
não houver, o maior executável de `usr/bin`) e audita **esse**. O tmp é
removido no fim.

Se a extração falhar (runtime sem `--appimage-extract`, sem espaço,
arquivo que só tem a assinatura), o `--check` diz `binário estático —
sem dependências dinâmicas` e sai com rc=0, sem inventar sugestão.

```sh
glibc-run ./MeuApp.AppImage --check
# glibc-run: AppImage detectado — extraindo o payload pra auditar...
# glibc-run: auditando o payload: /tmp/glibc-run-appimage.XXXX/squashfs-root/usr/bin/meu-app
#     libGL.so.1 => /usr/lib/libGL.so.1 ...
# glibc-run: ⚠ resolvidas em libs musl do sistema (mistura de duas libcs):
# glibc-run:   libGL.so.1 → glibc-run --fetch libgl1
```

Sugestões que não dá pra resolver com `--fetch` também dizem isso em
vez de mandar você rodar um comando que vai falhar: libs do musl do
sistema (`libc.musl-x86_64.so.1`) e sonomes que não existem no Debian
(fora do índice) aparecem como `não se resolve com --fetch` /
`sem pacote Debian equivalente`.

Se o AppImage vier com um `AppRun` em shell, ele é script: em `auto`
roda nativo, então use `GLIBC_RUN_MODE=ns` pra que o payload dentro
dele também caia no namespace.

## Estrutura do projeto

```
glibc-run/
├── glibc-run            o comando (sh portável)
├── glibc/               árvore glibc (Debian 13) — veja glibc/README.md
│   └── .packages        manifesto do que foi extraído (alimenta o --fetch)
├── install.sh           instalador/desinstalador (fonte única)
├── Makefile             atalhos: install, uninstall, test, test-net, dist
├── tests/
│   ├── run-tests.sh     bateria offline (make test — 36 + 2 de AppImage)
│   ├── run-net-tests.sh testes de rede com apps reais (make test-net)
│   └── fixtures/        binário glibc de teste + fonte
├── .gitignore
└── README.md            este arquivo
```

## Desenvolvimento

```sh
make test          # 38 testes offline (classificação, ns/manual, check, sugestões, AppImage, instalação)
make test-net      # 28 testes de rede: --fetch, --index e execução de jq/nano/curl reais
make dist          # gera glibc-run-<versão>.tar.gz para distribuir
make status        # mostra o que está instalado e onde
```

O `--check` é o melhor amigo ao adicionar software: ele diz exatamente
qual `.deb` do Debian falta — e já imprime o `--fetch` sugerido. O
ciclo completo é só:

```sh
glibc-run --check ./novo-app     # audita e sugere o pacote certo
glibc-run --fetch <pacote>       # você decide: instala + dependências
```

## Limitações

- Ferramentas musl executadas como filhos do programa glibc herdam o
  `LD_LIBRARY_PATH` e podem carregar o `libz.so.1` da árvore (mesmo
  soname) — se uma subprocesso musl quebrar, rode-a com `LD_LIBRARY_PATH=`
  limpo.
- Caso de estudo completo (AudioRelay 0.27.5, bug do RtAudio com
  devices PipeWire sem `device.description`, workaround ALSA):
  [`glibc/README.md`](glibc/README.md).

## Licença

[GPL-3.0](LICENSE) — vale para o `glibc-run`, o `install.sh`, o `Makefile`
e os testes.

As bibliotecas em `glibc/` não fazem parte dessa licença: são binários
extraídos **sem modificação** de pacotes oficiais do Debian 13 e seguem
as licenças originais de cada pacote (a maioria é GPL com exceção de
biblioteca — LGPL/GPL com exceção, MIT, BSD etc.). O `glibc/README.md`
lista o que foi extraído.
