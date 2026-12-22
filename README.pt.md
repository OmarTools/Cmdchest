<p align="center">
  <img src="assets/cmdchest.png" alt="Cmdchest logo" width="160" height="160">
</p>

<h1 align="center">Cmdchest</h1>

<p align="center"><strong>Um clique. 297 ferramentas do Windows. 12 idiomas.</strong><br>
Uma caixa de ferramentas nativa do Windows que repara, limpa, protege e ajusta seu PC — sem instalações, sem telemetria, sem suposições.</p>

<p align="center">
  <a href="README.ar.md">العربية</a> ·
  <a href="README.es.md">Español</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.zh.md">简体中文</a> ·
  <a href="README.hi.md">हिन्दी</a> ·
  <a href="README.pt.md">Português</a> ·
  <a href="README.ru.md">Русский</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?style=flat-square">
  <img alt="Built with" src="https://img.shields.io/badge/built%20with-PowerShell%20%2B%20WPF-2B59E0?style=flat-square">
  <img alt="Tools" src="https://img.shields.io/badge/tools-297-16A394?style=flat-square">
  <img alt="Languages" src="https://img.shields.io/badge/languages-12-7B5CE0?style=flat-square">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-2A9D6B?style=flat-square">
</p>

<p align="center">
  <img src="assets/screenshot.png" alt="Janela principal do Cmdchest: lista de categorias à esquerda, cartões de ferramentas no centro e o console de saída ao vivo na parte inferior" width="860">
</p>

---

## O que é Cmdchest?

Cmdchest é um único aplicativo de desktop do Windows que coloca **297 ferramentas de manutenção cuidadosamente escolhidas** em uma janela limpa e pesquisável. Em vez de procurar nas páginas do Painel de Controle, caminhos de registro e comandos longos encontrados em fóruns aleatórios, você escolhe um cartão, pressiona **Executar** e assiste ao resultado ao vivo.

Cada ferramenta é escrita como um comando real e transparente. Você pode lê-lo no cartão, copiá-lo ou exportá-lo como um arquivo `.bat`. Nada está escondido.

## Por que se destaca

- **297 ferramentas em 18 categorias** — reparo, discos, rede, limpeza, segurança, depuração, ajustes, aplicativos, arquivos, backups, produtividade, energia e muito mais.
- **Modelo de segurança integrado** — cada ferramenta é rotulada como Segura, Cuidado ou Risco. Ferramentas arriscadas pedem confirmação, mostram notas e muitas vezes fornecem uma ferramenta de desfazer. Os pontos de restauração opcionais protegem antes das alterações.
- **Tratamento administrativo real** — Cmdchest solicita direitos de administrador quando é iniciado e volta para um modo somente leitura com um botão de reinicialização de um clique se você recusar.
- **Console de saída ao vivo** — ferramentas de longa duração transmitem sua saída em tempo real, com cronômetro decorrido, barra de progresso, botão parar, copiar, limpar e exportar log.
- **Favoritos e comandos personalizados** — fixe as ferramentas que você usa, adicione seus próprios comandos e exporte seus favoritos como um menu `.bat` portátil.
- **12 idiomas, suporte total da direita para a esquerda** — inglês, árabe, espanhol, francês, alemão, chinês, hindi, português, russo, japonês, indonésio e turco.
- **Zero dependências, zero telemetria** — um pequeno executável, off-line por design, nada liga para casa.
- **Ajustes da comunidade, claramente marcados** — ajustes opcionais de terceiros são rotulados com sua fonte e podem ser completamente ocultados.

## Tour de recursos

| Categoria | O que isso te dá |
| --- | --- |
| Correções rápidas | Os problemas mais comuns do Windows, a um clique de distância |
| Reparação de janelas | DISM, SFC, pontos de restauração, impressoras, áudio, configuração de inicialização |
| Discos e armazenamento | Integridade da unidade, verificações de erros, TRIM/desfragmentação, análise de espaço |
| Rede e internet | DNS, Winsock, redefinição de proxy, ping, rastreamento de rota, senhas de Wi-Fi |
| Limpeza e velocidade | Arquivos temporários, aplicativos de inicialização, consumo de memória/CPU, planos de energia |
| Segurança e privacidade | Defender, firewall, BitLocker, portas, contas, bloqueio de hosts |
| Debloat e privacidade | Remova aplicativos pré-instalados, desative telemetria, anúncios, Recall, Copilot |
| Ajustes do Windows | Explorer, barra de tarefas, ajustes de desempenho – cada um com desfazer |
| Informações e integridade do sistema | Resumo de hardware, relatórios de bateria/energia, registros de confiabilidade |
| Aplicativos (winget) | Atualize, pesquise, instale e exporte sua lista de aplicativos |
| Arquivos e pastas | Classificar, arquivar, desduplicar, renomear em massa, compactar, backups agendados |
| Ferramentas e configurações do Windows | Atalhos diretos para todos os consoles de administração e páginas de configurações |
| Produtividade e potência | Notas, temporizadores, iniciador do espaço de trabalho, desligamento, suspensão, bloqueio |

## Comece

1. Baixe **`Cmdchest.exe`** deste repositório.
2. Clique duas vezes nele e aceite o prompt do administrador.
3. Encontre uma ferramenta, pressione **Executar** e leia o resultado ao vivo.

O Windows SmartScreen pode alertar sobre um executável novo e não assinado. Escolha **Mais informações → Executar mesmo assim**.

Prefere o roteiro? Execute `Launch_Cmdchest.bat` ou:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -File .\Cmdchest.ps1
```

## Como é construído

```
Cmdchest.exe (C# launcher, embedded icon + version info)
   └─ extracts payload once to %LOCALAPPDATA%\Cmdchest\app
        ├─ Cmdchest.ps1        PowerShell + WPF application (UI, catalog, runner)
        ├─ locales/*.json      Translation packs (10 machine-assisted locales)
        ├─ cmdchest.ico        Application icon
        └─ cmdchest-transparent.png
```

- **IU:** WPF com layout XAML personalizado, catálogo baseado em cartão, barra lateral escura, sistema de cores de risco, alternância RTL.
- **Mecanismo:** PowerShell 5.1 — `System.Diagnostics.Process` com filas de saída assíncronas, transmissão ao vivo, parada de árvore de processos.
- **Localização:** Inglês e árabe integrados; outras linguagens são pacotes JSON baseados em dados carregados em tempo de execução, com fallback por string para o inglês.
- **Catálogo:** um auxiliar `T` compacto específico do domínio registra cada ferramenta com nome, descrição, comando, modo de execução, risco, tempo, notas, prompts e desfazer.
- **Exportar:** as ferramentas podem ser emitidas como arquivos `.bat` independentes (incluindo empacotamento `-EncodedCommand` do PowerShell para scripts longos).
- **Ativos:** logotipo processado em uma marca transparente no aplicativo e um `.ico` de vários tamanhos.

### Construir a partir da fonte

```powershell
# 1. Rebuild the executable (uses the .NET Framework C# compiler)
python build\build_exe.py

# 2. Optional: regenerate locale packs
$env:CMDOUT_STRINGS="$PWD\build\strings.json"
powershell -NoProfile -ExecutionPolicy Bypass -File Cmdchest.ps1 -NoElevate -DumpStrings
python build\translate.py
```

## Para recrutadores e gerentes de contratação

Cmdchest é uma vitrine compacta de engenharia de produtos de ponta a ponta:

- **Pensamento sistêmico** — orquestração de processos, elevação, fallback de UAC, encerramento seguro da árvore de processos, manipulação de stdout/stderr.
- **Mentalidade de segurança** — níveis de risco explícitos, portas de confirmação, pontos de restauração, caminhos de desfazer, sem chamadas de rede ou telemetria, comandos transparentes.
- **Produto e criação de UX** — 297 ferramentas organizadas em 18 categorias, console ao vivo, pesquisa, favoritos, comandos personalizados, legenda de risco acessível.
- **Internacionalização** — 12 idiomas, incluindo layout RTL, pacotes de localidade baseados em dados, substituto elegante.
- **Embalagem e entrega** — um iniciador nativo que incorpora a carga útil e o ícone, extrai sob demanda e é enviado como um único executável.

## Licença

MIT — veja [LICENSE](LICENSE).
