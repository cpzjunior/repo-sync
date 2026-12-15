| 🇺🇸 [en](README.md) | 🇧🇷 [pt-BR](README.pt-BR.md) |
|---|---|

# Repo Sync

Um módulo PowerShell para gerenciar vários repositórios Git de uma vez: visão geral do status, pull em lote seguro e detecção de arquivos que não foram commitados nem ignorados.

O módulo localiza os repositórios Git em uma ou mais pastas e executa as operações Git correspondentes em cada um deles, em paralelo. Todos os comandos retornam objetos do PowerShell, que podem ser filtrados, ordenados, exportados ou encaminhados a outros comandos por meio do pipeline.

O módulo não possui dependências além do Git e é executado no Windows PowerShell 5.1 e no PowerShell 7, no Windows, Linux e macOS.

## Requisitos

- Windows PowerShell 5.1 ou PowerShell 7+.
- [Git](https://git-scm.com) 2.11 ou superior, disponível no `PATH`.

## Instalação

O módulo pode ser instalado pelo PowerShell Gallery, por um release do GitHub ou a partir do código-fonte. Quando instalado pelo PowerShell Gallery ou por um release, o módulo é carregado automaticamente no primeiro uso de qualquer um de seus comandos ou aliases, sem `Import-Module`.

### PowerShell Gallery

```powershell
Install-Module RepoSync -Scope CurrentUser
```

Versões posteriores são instaladas com `Update-Module RepoSync`.

### Release do GitHub

Cada [release](https://github.com/cpzjunior/repo-sync/releases) inclui um arquivo `RepoSync-v<versão>.zip` contendo o módulo. O arquivo deve ser extraído em uma pasta `RepoSync/<versão>` dentro da pasta de módulos do usuário, em que `<versão>` corresponde à versão do release sem o prefixo `v`:

```powershell
$zip = "$HOME\Downloads\RepoSync-v1.0.0.zip"
Unblock-File $zip   # somente Windows: remove a marcação de arquivos baixados da internet
$modules = ($env:PSModulePath -split [System.IO.Path]::PathSeparator)[0]
Expand-Archive $zip -DestinationPath (Join-Path $modules 'RepoSync/1.0.0')
```

A primeira entrada da `PSModulePath` é a pasta de módulos do usuário da edição do PowerShell em execução. O Windows PowerShell 5.1 e o PowerShell 7 utilizam pastas diferentes, portanto a instalação deve ser repetida em cada edição utilizada.

### Código-Fonte

```powershell
git clone https://github.com/cpzjunior/repo-sync.git
Import-Module ./repo-sync/src/RepoSync
```

Nesse modo, o módulo deve ser importado em cada sessão.

### Política de Execução

No Windows, a política de execução padrão pode impedir o carregamento do módulo. A política `RemoteSigned` permite scripts locais e módulos instalados pelo PowerShell Gallery ou desbloqueados com `Unblock-File`:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

### Desinstalação

- **PowerShell Gallery:** `Uninstall-Module RepoSync`.
- **Release do GitHub:** remoção da pasta `RepoSync` da pasta de módulos do usuário:

```powershell
$modules = ($env:PSModulePath -split [System.IO.Path]::PathSeparator)[0]
Remove-Item -Recurse (Join-Path $modules 'RepoSync')
```

## Localização dos Repositórios

Todos os comandos seguem as mesmas regras de localização:

- Uma pasta que já é um repositório Git é processada diretamente.
- Caso contrário, suas subpastas são pesquisadas até a profundidade definida por `-Depth`.
- A pesquisa não percorre o interior dos repositórios, portanto repositórios aninhados e submódulos não são processados separadamente.

Quando `-Path` é omitido, o módulo utiliza as pastas definidas na variável de ambiente `REPOSYNC_PATH` ou, caso ela não esteja definida, a pasta atual. Múltiplas pastas são separadas por `;` no Windows e por `:` no Linux e macOS.

Exemplo de configuração no perfil do PowerShell (`$PROFILE`):

```powershell
$env:REPOSYNC_PATH = "$HOME\source\repos"
```

### Parâmetros Comuns

| Parâmetro | Descrição | Padrão |
|---|---|---|
| `-Path` | Pastas a pesquisar, ou os próprios repositórios. Aceita entrada pelo pipeline. | `REPOSYNC_PATH` ou a pasta atual |
| `-Depth` | Quantidade de níveis de pastas pesquisados abaixo de `-Path`. | `1` |
| `-Include` | Padrões curinga; somente os repositórios cujo nome corresponde são processados. | nenhum |
| `-Exclude` | Padrões curinga; os repositórios cujo nome corresponde são ignorados. | nenhum |
| `-ThrottleLimit` | Quantidade de repositórios processados simultaneamente. | `8` |

### Aliases

Todos os comandos possuem um alias curto, e os parâmetros mais frequentes possuem aliases de uma letra:

| Alias | Comando |
|---|---|
| `rs` | `Get-RepoStatus` |
| `rsp` | `Sync-Repo` |
| `rsc` | `Get-RepoChanges` |

| Alias | Parâmetro | Comandos |
|---|---|---|
| `-d` | `-Depth` | todos |
| `-f` | `-Fetch` | `Get-RepoStatus` |
| `-s` / `-m` / `-u` / `-c` | `-Staged` / `-Modified` / `-Untracked` / `-Conflicts` | `Get-RepoChanges` |
| `-e` | `-ExpandDirectories` | `Get-RepoChanges` |
| `-i` | `-SuggestIgnore` | `Get-RepoChanges` |

Em conjunto com a `REPOSYNC_PATH`, os comandos do dia a dia ficam reduzidos a:

```powershell
rs -f        # Get-RepoStatus -Fetch
rsp          # Sync-Repo
rsc -u       # Get-RepoChanges -Untracked
rsc -i       # Get-RepoChanges -SuggestIgnore
```

## Comandos

### `Get-RepoStatus`

Obtém o estado de cada repositório sem alterá-lo.

- **Parâmetros adicionais:** `-Fetch` executa `git fetch --prune` antes da leitura do status, para que `Behind` reflita o estado atual do remoto. `-TimeoutSeconds` limita a duração do fetch (padrão `120`).
- **Saída:** objetos `RepoSync.Status` contendo `Repo`, `Branch`, `Upstream`, `Ahead`, `Behind`, `Staged`, `Modified`, `Untracked`, `Conflicts`, `Clean`, `LastCommit`, `Error` e `Path`.

```
PS> Get-RepoStatus -Fetch

Repo          Branch   Ahead Behind Staged Modified Untracked LastCommit       Notes
----          ------   ----- ------ ------ -------- --------- ----------       -----
api-pedidos   main         0      2      0        1         3 2026-12-11 17:42
site-loja     develop      1      0      2        0         0 2026-12-14 09:10
utils         main         -      -      0        0        12 2026-10-02 11:05 no upstream
```

`Ahead` e `Behind` ficam vazios quando a branch não possui upstream. `Untracked` conta as entradas conforme reportadas pelo `git status`: uma pasta não rastreada conta como uma única entrada.

Exemplos de uso:

```powershell
Get-RepoStatus | Where-Object Behind -gt 0          # repositórios com commits novos no remoto
Get-RepoStatus | Where-Object { -not $_.Clean }     # repositórios com qualquer alteração local
Get-RepoStatus | Export-Csv status.csv              # relatório de status
```

### `Sync-Repo`

Executa `git pull --ff-only` em cada repositório.

Somente atualizações fast-forward são realizadas. Um repositório cuja branch local divergiu do remoto é reportado como `Failed` e permanece inalterado, portanto nenhum commit de merge é criado automaticamente.

Os seguintes repositórios são ignorados e reportados como `Skipped`:

- Repositórios em estado de detached HEAD.
- Repositórios sem commits.
- Branches sem upstream.
- Repositórios com arquivos staged, modificados ou em conflito, quando `-SkipDirty` é informado.

- **Parâmetros adicionais:** `-SkipDirty`, `-AllowMerge` (executa um `git pull` comum, que pode realizar merge ou rebase conforme a configuração do Git), `-TimeoutSeconds` (padrão `300`), `-PassThru` (retorna os objetos de resultado), `-Quiet` (suprime a saída no console) e `-WhatIf`/`-Confirm`.
- **Saída:** uma linha por repositório e um resumo no console. Com `-PassThru`, objetos `RepoSync.SyncResult` contendo `Repo`, `Branch`, `Status` (`Updated`, `UpToDate`, `Skipped` ou `Failed`), `Commits`, `Message`, `Output` e `Path`.

```
UPDATED  api-pedidos  main                 2 new commit(s)
OK       site-loja    develop              up to date
SKIPPED  utils        main                 no upstream branch
FAILED   app-legado   master               fatal: Not possible to fast-forward, aborting.

4 repositories: 1 updated, 1 up to date, 1 skipped, 1 failed
```

Exemplos de uso:

```powershell
Sync-Repo -WhatIf                                                # lista os repositórios que seriam atualizados
Sync-Repo -Exclude 'legado-*' -SkipDirty
Get-RepoStatus -Fetch | Where-Object Behind -gt 0 | Sync-Repo    # atualiza somente os repositórios desatualizados
```

### `Get-RepoChanges`

Lista os arquivos não commitados de cada repositório, agrupados por repositório.

- **Parâmetros adicionais:** `-Staged`, `-Modified`, `-Untracked` e `-Conflicts` filtram por estado e podem ser combinados; sem eles, todos os estados são listados. `-ExpandDirectories` lista os arquivos dentro das pastas não rastreadas em vez da própria pasta.
- **Saída:** objetos `RepoSync.Change` contendo `Repo`, `State`, `Change`, `File`, `OriginalFile` e `Path`. Um arquivo staged e modificado novamente em seguida é listado uma vez para cada estado.

```
PS> Get-RepoChanges -Untracked

   Repo: utils

State     Change      File
-----     ------      ----
Untracked New         bin/
Untracked New         scripts/backup.ps1
Untracked New         utils.csproj.user
```

#### Sugestões de Ignore

Com `-SuggestIgnore`, os arquivos não rastreados são classificados em dois grupos:

- **Ignore:** arquivos que correspondem a padrões comuns de artefatos de build, caches, estado de IDE e configuração local, como `bin/`, `obj/`, `.vs/`, `node_modules/`, `*.user` e `.env`. O padrão sugerido para o `.gitignore` é retornado com cada grupo.
- **Review:** os demais arquivos, que provavelmente não foram incluídos em um commit.

```
PS> Get-RepoChanges -SuggestIgnore

   Repo: utils

Suggestion Pattern          Files
---------- -------          -----
Ignore     bin/             bin/
Ignore     *.user           utils.csproj.user
Review                      scripts/backup.ps1
```

A saída é composta por objetos `RepoSync.IgnoreSuggestion` contendo `Repo`, `Suggestion`, `Pattern`, `Count`, `Files` e `Path`. As sugestões não são aplicadas automaticamente. Exemplo de inclusão no `.gitignore` de cada repositório:

```powershell
Get-RepoChanges -SuggestIgnore | Where-Object Suggestion -eq Ignore |
    ForEach-Object { Add-Content -Path (Join-Path $_.Path '.gitignore') -Value $_.Pattern }
```

## Comportamento de Execução

- **Paralelismo:** os repositórios são processados em um pool de runspaces, com o mesmo comportamento no Windows PowerShell 5.1 e no PowerShell 7. Os resultados são retornados em ordem alfabética.
- **Credenciais:** o Git é executado sem solicitações interativas. Repositórios que exigem credenciais falham em vez de bloquear a execução.
- **Timeouts:** operações de rede (`fetch` e `pull`) são encerradas após o tempo definido por `-TimeoutSeconds`.

A documentação completa de cada comando está disponível por meio de `Get-Help <comando> -Full`.

## Plugin para o Claude Code

O repositório também é um marketplace de plugins do [Claude Code](https://code.claude.com). O plugin `reposync` ensina o Claude a usar o módulo: ele lê o status de todos os repositórios, executa o pull com as mesmas regras de fast-forward, explica os pulls que falharam antes de alterar qualquer coisa e analisa os arquivos não rastreados para sugerir entradas no `.gitignore`. O módulo deve estar instalado conforme descrito acima.

Em uma sessão do Claude Code:

```
/plugin marketplace add cpzjunior/repo-sync
/plugin install reposync@cpzjunior
```

A partir daí, pedidos como "quais repositórios estão desatualizados?", "atualiza todos os meus repositórios" ou "o que eu esqueci de commitar?" utilizam o módulo. A skill também pode ser chamada diretamente com `/reposync:repos`.

O Claude pede confirmação antes de fazer merge ou rebase, alterar um `.gitignore`, criar commits ou executar push. Em máquinas sem chave SSH do GitHub, defina `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1` antes de adicionar o marketplace. As atualizações são recebidas com `/plugin marketplace update cpzjunior`, ou automaticamente quando a atualização automática é ativada para o marketplace em **Marketplaces**, no `/plugin`.

## Executando os Testes

Execute a análise estática (PSScriptAnalyzer) e os testes (Pester) a partir da raiz do repositório:

```powershell
./build/test.ps1
```

## Publicação de Versões

As versões são publicadas por meio da criação de uma tag correspondente ao campo `ModuleVersion` de `src/RepoSync/RepoSync.psd1`:

```bash
git tag v1.0.0
git push origin v1.0.0
```

O workflow de release executa os testes, publica o módulo no PowerShell Gallery e cria o release correspondente no GitHub. A publicação no PowerShell Gallery requer o secret `PSGALLERY_API_KEY` no repositório.

## Roadmap

- `Invoke-RepoCommand`: execução de comandos Git arbitrários em todos os repositórios.
- `Switch-RepoBranch`: troca de todos os repositórios para a branch padrão.
- `Remove-MergedBranches`: remoção de branches locais já mergeadas.
- `Export-RepoManifest` / `Import-RepoManifest`: exportação da lista de repositórios e clonagem de todos eles em outra máquina.

## Contribuindo

Contribuições são bem-vindas!

Para contribuir com este projeto:

1. Faça um fork do repositório.
2. Crie uma branch para suas alterações.
3. Implemente suas alterações e certifique-se de que a análise estática não reporte erros.
4. Execute os testes existentes e adicione novos testes quando aplicável.
5. Envie um Pull Request descrevendo suas alterações.

Para reportar bugs, solicitar funcionalidades ou esclarecer dúvidas, abra uma issue. Consulte o [CONTRIBUTING.pt-BR.md](CONTRIBUTING.pt-BR.md) para mais detalhes.

Ao contribuir, você concorda que suas contribuições serão licenciadas sob a mesma licença deste projeto.

## Licença

Este projeto está licenciado sob a licença MIT.
