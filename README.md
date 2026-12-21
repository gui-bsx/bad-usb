<div align="center">

# Compartilhar SMB no Windows

**Compartilhe a pasta Documentos ou o disco local inteiro pela rede local com uma conta dedicada, permissões controladas e firewall restrito à LAN.**

![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011%20%7C%20Server%202016%2B-0078D4?style=for-the-badge&logo=windows&logoColor=white)
![SMB](https://img.shields.io/badge/Protocolo-SMB-2ea44f?style=for-the-badge)
![Acesso](https://img.shields.io/badge/Acesso-somente%20leitura%20por%20padr%C3%A3o-6e7781?style=for-the-badge)

</div>

> [!WARNING]
> **A senha da conta SMB é fixa e fraca por padrão: `3545`.** Os scripts foram pensados para uso doméstico em rede local confiável. Qualquer dispositivo na mesma rede que descubra a conta pode tentar adivinhá-la. Se puder, troque a senha (veja [Alterar a senha](#alterar-a-senha)) e nunca exponha a porta 445 na internet.

## Índice

- [O que tem aqui](#o-que-tem-aqui)
- [Requisitos](#requisitos)
- [Instalação rápida](#instalação-rápida)
- [Executar pelo Win+R (como Administrador)](#executar-pelo-winr-como-administrador)
- [DuckyScripts (Bruce / Cardputer ADV)](#duckyscripts-bruce--cardputer-adv)
- [Como funciona](#como-funciona)
- [Parâmetros](#parâmetros)
- [Acessar do celular](#acessar-do-celular)
- [Segurança](#segurança)
- [Limpeza / desfazer](#limpeza--desfazer)
- [Solução de problemas](#solução-de-problemas)
- [Compatibilidade](#compatibilidade)
- [Estrutura do repositório](#estrutura-do-repositório)

## O que tem aqui

| Pasta | Script PowerShell | DuckyScripts e launcher | O que compartilha | Share |
|---|---|---|---|---|
| [`SMB/Documentos/`](SMB/Documentos/) | `Compartilhar-Documentos.ps1` | `duckyscript-remoto.txt`, `duckyscript-launcher.txt`, `smb-doc.cmd` | A pasta **Documentos** do perfil (inclui OneDrive redirecionado) | `Documentos` |
| [`SMB/DiscoLocal/`](SMB/DiscoLocal/) | `Compartilhar-DiscoLocal.ps1` | `duckyscript-remoto.txt`, `duckyscript-launcher.txt`, `smb-disco.cmd` | A **raiz do disco do sistema** (`$env:SystemDrive\`, normalmente `C:\`) | `DiscoLocal` |

Tudo o que é script fica dentro da pasta [`SMB/`](SMB/); apenas o `README.md` permanece na raiz para aparecer na página inicial do GitHub. Cada subpasta contém o `.ps1` correspondente e os DuckyScripts prontos para o Bruce (BadUSB) no Cardputer ADV:

- **`duckyscript-remoto.txt`** — baixa e executa o `.ps1` direto do GitHub (digita símbolos; exige layout do Bruce igual ao do Windows).
- **`duckyscript-launcher.txt`** — digita apenas o nome de um `.cmd` no PATH (funciona com Bruce em English no Windows pt-BR ABNT2).
- **`smb-doc.cmd` / `smb-disco.cmd`** — launchers que chamam o `.ps1` da mesma pasta via `%~dp0`; o próprio `.ps1` pede elevação.

Os dois scripts PowerShell:

- criam ou atualizam a conta local dedicada `smbuser` (senha fixa `3545`, sem privilégios de administrador);
- compartilham via SMB com **somente leitura** por padrão;
- criam a regra de firewall `SMB Compartilhado - LAN` (TCP 445, somente perfis **Privado** e **Domínio**, origem `LocalSubnet`);
- **se auto-elevam via UAC** quando executados sem privilégio de administrador;
- são idempotentes: podem ser executados várias vezes; a conta e o share são atualizados, não duplicados;
- reconhecem a conta `smbuser` criada pelo outro script, então dá para alternar entre eles sem `-ReuseExisting`;
- **não** criam pastas novas nem alteram a conta do usuário que executa o script.

## Requisitos

- Windows 10 ou 11 (Home, Pro, Enterprise ou Education) ou Windows Server 2016+
- Windows PowerShell 5.1
- Uma conta com permissão de administrador para aprovar o UAC
- Rede local configurada como **Privada** ou **Domínio** (o script não altera rede Pública)
- Sistema de arquivos NTFS
- Política de senha que aceite `3545` (mínimo de 4 caracteres)
- Porta TCP 445 livre e serviço `LanmanServer` ativo

> [!NOTE]
> PCs gerenciados por GPO/EDR podem bloquear criação de conta local, compartilhamento SMB ou regras de firewall. Nesses casos o script exibirá o erro da política — confirme com o administrador da rede.

## Instalação rápida

```powershell
git clone https://github.com/gui-bsx/ps1-scripts.git
```

Os scripts ficam dentro de `SMB/`, em subpastas separadas (`SMB/Documentos/` e `SMB/DiscoLocal/`). Copie os dois `.ps1` para uma pasta **sem espaços** e de caminho curto, por exemplo `C:\SMB` (é o caminho usado nos comandos do Win+R abaixo). Rode os comandos a partir da raiz do repositório clonado:

```powershell
New-Item -ItemType Directory -Path C:\SMB -Force
Copy-Item .\SMB\Documentos\Compartilhar-Documentos.ps1 C:\SMB\
Copy-Item .\SMB\DiscoLocal\Compartilhar-DiscoLocal.ps1 C:\SMB\
```

> [!TIP]
> Se salvar em outra pasta, troque `C:\SMB` pelo caminho correto nos comandos. Evite caminhos com espaços para não precisar escapar aspas no Win+R.

## Executar pelo Win+R (como Administrador)

O **Win+R** abre a caixa Executar. Ele não inicia o PowerShell como administrador diretamente, mas os scripts detectam que não estão elevados, **pedem o UAC e se reabrem como Administrador** automaticamente (com `-NoExit`, para a janela continuar aberta e você ver o resultado).

1. Pressione **Win+R**.
2. Cole um dos comandos abaixo e pressione **Enter**.
3. Quando o Windows pedir permissão de Administrador, clique em **Sim**.
4. A janela elevada executa o script e mostra a conta, a senha e o endereço `smb://`.

### Opção 1 — Compartilhar apenas Documentos

```
powershell -NoProfile -ExecutionPolicy Bypass -File C:\SMB\Compartilhar-Documentos.ps1
```

### Opção 2 — Compartilhar o disco inteiro, incluindo seus arquivos

```
powershell -NoProfile -ExecutionPolicy Bypass -File C:\SMB\Compartilhar-DiscoLocal.ps1 -GrantUserProfiles
```

Sem `-GrantUserProfiles`, o Windows bloqueia `C:\Users\<seu-usuário>` pelo NTFS e seus arquivos pessoais não aparecem no celular. Veja [Como funciona](#como-funciona).

### Opção 3 — Compartilhar o disco inteiro, sem liberar os perfis de usuário

```
powershell -NoProfile -ExecutionPolicy Bypass -File C:\SMB\Compartilhar-DiscoLocal.ps1
```

### Opção 4 — Simular sem alterar nada (`-Check`)

O `-Check` não precisa de administrador e apenas mostra o que seria feito:

```
powershell -NoProfile -ExecutionPolicy Bypass -File C:\SMB\Compartilhar-Documentos.ps1 -Check
```

### Alternativa: PowerShell já elevado

Se preferir abrir o **PowerShell como Administrador** manualmente:

```powershell
Set-Location C:\SMB
.\Compartilhar-Documentos.ps1
# ou
.\Compartilhar-DiscoLocal.ps1 -GrantUserProfiles
```

> [!IMPORTANT]
> Se o UAC pedir as credenciais de **outro** administrador, o script de Documentos usará o perfil desse outro admin. Nesse caso, informe o usuário desejado com `-TargetUser usuario` (ou use o de disco com `-GrantUserProfiles`).

## DuckyScripts (Bruce / Cardputer ADV)

Cada subpasta de `SMB/` traz dois DuckyScripts em `.txt` (formato aceito pelo BadUSB do Bruce) mais o launcher `.cmd` correspondente:

| Pasta | Remoto (baixa do GitHub) | Launcher (sem símbolos) | Launcher `.cmd` |
|---|---|---|---|
| `SMB/Documentos/` | [`duckyscript-remoto.txt`](SMB/Documentos/duckyscript-remoto.txt) | [`duckyscript-launcher.txt`](SMB/Documentos/duckyscript-launcher.txt) | `smb-doc.cmd` |
| `SMB/DiscoLocal/` | [`duckyscript-remoto.txt`](SMB/DiscoLocal/duckyscript-remoto.txt) | [`duckyscript-launcher.txt`](SMB/DiscoLocal/duckyscript-launcher.txt) | `smb-disco.cmd` |

### Regra de teclado (importante)

O teclado HID envia **posições de tecla**; o layout configurado no Bruce precisa ser igual ao layout ativo do Windows no momento em que o texto é digitado:

| Bruce (Config → BadUSB/BLE → Keyboard Layout) | Windows ativo | Resultado |
|---|---|---|
| `Portuguese (Brazil)` | pt-BR ABNT2 | Símbolos e comandos completos funcionam |
| `English (US)` | English (US) | Símbolos e comandos completos funcionam |
| `English (US)` | pt-BR ABNT2 | Só o DuckyScript de **launcher** (letras, hífen e ponto) funciona |
| `Portuguese (Brazil)` | English (US) | Símbolos saem errados |

- Se o seu firmware Bruce só oferece **English** no Cardputer ADV, use o `duckyscript-launcher.txt` (ele digita apenas `smb-doc.cmd` ou `smb-disco.cmd`) **ou** adicione o layout English (US) no Windows e alterne com `Win+Space` antes de rodar o `duckyscript-remoto.txt`.
- O **UAC** depende do idioma da interface do Windows: em pt-BR o botão é **Sim** (`ALT s`); em inglês é **Yes** (`ALT y`).
- Os DuckyScripts remotos usam `-NoExit` e URLs curtas de `github.com/.../raw/main/...`; os comandos têm **251** e **232** caracteres (abaixo do limite de ~259 do Win+R).

### Variante launcher (recomendada para Bruce em English + Windows pt-BR)

O launcher `.cmd` e o `.ps1` precisam ficar **na mesma pasta**, e o `.cmd` precisa estar acessível pelo PATH. Duas formas:

1. Copie o `.cmd` e o `.ps1` da pasta para `%LOCALAPPDATA%\Microsoft\WindowsApps` (que já está no PATH), ou
2. Coloque os dois arquivos numa pasta (ex.: `C:\SMB\DiscoLocal`) e adicione essa pasta ao PATH do usuário. O `.cmd` usa `%~dp0`, então encontra o `.ps1` ao lado.

Conteúdo do DuckyScript de launcher do disco:

```
DELAY 1000
GUI r
DELAY 600
STRING smb-disco.cmd
ENTER
DELAY 2500
ALT s
```

Para Documentos, use `STRING smb-doc.cmd`. O launcher chama o `.ps1` (com `-GrantUserProfiles` no caso do disco) e o próprio script pede a elevação via UAC.

### Variante remota (baixa o `.ps1` do GitHub)

Use quando o layout do Bruce estiver alinhado ao Windows (por exemplo, `Portuguese (Brazil)` no Bruce atualizado + Windows pt-BR, ou `English (US)` nos dois). Exemplo do disco:

```
DELAY 1000
GUI r
DELAY 600
STRING powershell -w hidden -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoExit -NoP -ep Bypass & ([scriptblock]::Create((irm https://github.com/gui-bsx/ps1-scripts/raw/main/SMB/DiscoLocal/Compartilhar-DiscoLocal.ps1))) -GrantUserProfiles'"
ENTER
DELAY 2500
ALT s
```

URLs usadas (redirecionam para o raw do branch `main`):

- `https://github.com/gui-bsx/ps1-scripts/raw/main/SMB/DiscoLocal/Compartilhar-DiscoLocal.ps1`
- `https://github.com/gui-bsx/ps1-scripts/raw/main/SMB/Documentos/Compartilhar-Documentos.ps1`

> [!WARNING]
> `irm ... | iex`/scriptblock executado como administrador é execução remota de código. Como o repositório é público, qualquer alteração futura em `main` será executada elevada em quem rodar o DuckyScript remoto. Use somente em máquinas suas/autorizadas; para fixar uma versão, troque `main` pelo hash do commit na URL.

## Como funciona

1. **Auto-elevação** — se o processo não estiver como Administrador e não for `-Check`, o script chama `Start-Process powershell.exe -Verb RunAs` repassando apenas os parâmetros usados, e sai. A janela elevada é aberta com `-NoExit`.
2. **Alvo** — `Compartilhar-Documentos.ps1` descobre a pasta Documentos via `[Environment]::GetFolderPath('MyDocuments')` (respeita OneDrive e o idioma do Windows). Para outros perfis, lê o valor `Personal` do registro do usuário (carregando o hive temporariamente se necessário), com fallback para `Documents`/`Documentos`. `Compartilhar-DiscoLocal.ps1` usa a raiz de `$env:SystemDrive`.
3. **Conta local** — cria ou atualiza a conta **local** `smbuser` (não é conta Microsoft), com a senha fixa definida em `$script:SmbPassword = '3545'`, sem expiração, no grupo `Usuários` e sem privilégios de administrador.
4. **Compartilhamento SMB** — cria ou atualiza o share com acesso `Read` (ou `Change` com `-ReadWrite`) para `COMPUTADOR\smbuser`.
5. **NTFS** — concede leitura herdada ao `smbuser` no alvo:
   - no script de Documentos: na pasta Documentos;
   - no script de disco: somente se `-GrantUserProfiles` for usado, nos perfis de `C:\Users` (sem isso, os perfis ficam bloqueados pelo NTFS).
   - Em perfis grandes, a propagação da permissão herdada pode levar **vários minutos** (o Windows atualiza o ACL de cada arquivo, incluindo AppData). O script imprime `Aplicando permissao NTFS nos perfis...` e `Perfil: ... (aguarde...)`; a janela fica sem saída durante essa etapa — é normal.
6. **Firewall** — cria a regra de entrada `SMB Compartilhado - LAN` para TCP 445, perfis `Private,Domain`, endereço remoto `LocalSubnet`.
7. **Resultado** — imprime conta, senha, share e URLs `smb://<IP>/<Share>` para os IPs das rotas padrão.

> [!NOTE]
> O `smbuser` é um usuário padrão. Permissão de share e permissão NTFS precisam permitir o acesso. Por isso o share da raiz `C:\` sozinho não mostra `C:\Users\<você>`; use `-GrantUserProfiles` se quiser incluir os perfis.

## Parâmetros

| Parâmetro | Scripts | Descrição |
|---|---|---|
| `-Check` | ambos | Simula e mostra o que seria feito; não altera nada e não pede elevação |
| `-AccountName <nome>` | ambos | Nome da conta local dedicada (padrão: `smbuser`) |
| `-ShareName <nome>` | ambos | Nome do compartilhamento (padrão: `Documentos` / `DiscoLocal`; com `-AllUserProfiles` vira `Documentos-<perfil>`) |
| `-ReadWrite` | ambos | Permite leitura e escrita (padrão: somente leitura). No disco inteiro é perigoso |
| `-ReuseExisting` | ambos | Permite reutilizar uma conta local existente com o nome informado, redefinindo a senha para `3545` |
| `-TargetUser <usuário>` | Documentos | Compartilha os Documentos de outro perfil (ex.: `COMPUTADOR\usuario` ou `DOMINIO\usuario`) |
| `-AllUserProfiles` | Documentos | Compartilha os Documentos de todos os perfis em `C:\Users`, um share por perfil |
| `-GrantUserProfiles` | DiscoLocal | Concede permissão NTFS nos perfis de `C:\Users` (leitura; vira modificação com `-ReadWrite`) |

> [!NOTE]
> Não existe mais parâmetro `-Password` nem geração de senha aleatória. A senha é sempre `3545`, definida na variável `$script:SmbPassword` de cada script.

Exemplos:

```powershell
# Simular o compartilhamento de todos os perfis de Documentos
.\Compartilhar-Documentos.ps1 -AllUserProfiles -Check

# Compartilhar Documentos de outro usuário
.\Compartilhar-Documentos.ps1 -TargetUser usuario

# Documentos com leitura e escrita
.\Compartilhar-Documentos.ps1 -ReadWrite

# Disco inteiro com perfis liberados e escrita (use com cuidado)
.\Compartilhar-DiscoLocal.ps1 -GrantUserProfiles -ReadWrite
```

## Acessar do celular

O celular precisa estar na **mesma rede local** do PC e a rede não pode ter isolamento de clientes (comum em Wi-Fi de convidados). A tela final do script mostra o IP e a URL; os valores padrão são:

| Campo | Valor |
|---|---|
| Protocolo | SMB |
| Host | `IP-DO-PC` (confira na saída do script) |
| Porta | `445` |
| Share | `Documentos` ou `DiscoLocal` |
| Usuário | `COMPUTADOR\smbuser` (substitua `COMPUTADOR` pelo nome do PC) |
| Senha | `3545` |

Apps que funcionam como clientes SMB no Android: **Haven**, **Material Files**, **Cx File Explorer**, **Solid Explorer** e **X-plore**. No iPhone, o app nativo **Arquivos** aceita `smb://` (Navegar → `…` → Conectar ao Servidor).

URLs de exemplo:

```
smb://IP-DO-PC/Documentos
smb://IP-DO-PC/DiscoLocal
```

### Teste rápido no PC

```powershell
net use \\IP-DO-PC\Documentos /user:COMPUTADOR\smbuser *
# digite 3545 quando pedir a senha
dir \\IP-DO-PC\Documentos
net use \\IP-DO-PC\Documentos /delete
```

Se o teste local funcionar mas o celular não conectar, verifique o perfil de rede do PC (precisa ser Privado/Domínio), o isolamento de clientes do Wi-Fi e firewalls de terceiros.

## Segurança

- **Senha fixa e curta (`3545`)** — fácil de adivinhar por qualquer dispositivo na mesma LAN. O script limita o SMB à rede local e o acesso é somente leitura por padrão, mas o ideal é usar uma senha mais forte.
- **Nunca faça port forwarding da porta 445** no roteador. Para acesso fora de casa, use uma VPN (WireGuard, Tailscale etc.).
- **`-GrantUserProfiles`** libera leitura de **todos os perfis** de `C:\Users` (Documentos, Downloads, AppData, histórico de navegador etc.) para o `smbuser`. Use apenas se precisar e em PC pessoal.
- **`-ReadWrite` no disco inteiro** permite alterar arquivos do Windows e de todos os usuários. Evite; se precisar, use somente em rede confiável e por tempo limitado.
- **Rede Pública** — o script avisa e não cria liberação para perfil Público. Mantenha redes desconhecidas como Públicas.
- **PCs corporativos/domínio** — confirme com o TI antes de criar contas locais ou compartilhar pastas.
- Use somente em computadores próprios ou para os quais você tem autorização explícita.

### Alterar a senha

Edite a linha abaixo **nos dois scripts** (o valor é lido a cada execução) e rode novamente:

```powershell
$script:SmbPassword = '3545'
```

Se o Windows recusar a senha por política (mínimo de caracteres ou complexidade), use uma senha que atenda à política local; o erro virá do `New-LocalUser`/`Set-LocalUser`.

## Limpeza / desfazer

Em um PowerShell como Administrador:

```powershell
# Remover os compartilhamentos (ignore o que nao existir)
Remove-SmbShare -Name Documentos -Force -ErrorAction SilentlyContinue
Remove-SmbShare -Name DiscoLocal -Force -ErrorAction SilentlyContinue
# Se usou -AllUserProfiles, remova tambem os shares Documentos-<perfil>

# Remover a conta local
Remove-LocalUser -Name smbuser

# Remover a regra de firewall
Remove-NetFirewallRule -DisplayName 'SMB Compartilhado - LAN' -ErrorAction SilentlyContinue
```

Opcionalmente, remova as permissões NTFS concedidas ao `smbuser` (exemplo para Documentos):

```powershell
icacls "$env:USERPROFILE\Documents" /remove:g "COMPUTADOR\smbuser"
```

(Substitua `COMPUTADOR` pelo nome do PC; para perfis do disco, rode o mesmo com o caminho de cada perfil.)

## Solução de problemas

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `Não é possível localizar um parâmetro posicional que aceite o argumento 'True'` | Versão antiga do script com `-AccountNeverExpires $true` | Atualize para a versão atual deste repositório |
| Janela elevada fica azul/vazia por vários minutos | `-GrantUserProfiles` propagando ACL herdada no perfil inteiro (milhares de arquivos) | Aguarde o término; não feche no meio. Se não precisar do perfil inteiro, use o share `Documentos` ou rode o script de disco sem `-GrantUserProfiles` |
| DuckyScript digita `^`, `~`, `;` no lugar de `"`, `'`, `:` | Layout do Bruce diferente do layout ativo do Windows | Use `Portuguese (Brazil)` no Bruce + Windows ABNT2, ou `English (US)` nos dois; no Bruce só English, use o `duckyscript-launcher.txt` |
| Celular não encontra o PC | Redes diferentes, rede de convidados com isolamento ou firewall de terceiros | Use o mesmo Wi-Fi/LAN; desative isolamento de clientes; libere TCP 445 no firewall de terceiros |
| Aviso de que a rede está como Pública | Perfil de rede `Public` | Em rede confiável: `Set-NetConnectionProfile -InterfaceAlias 'Wi-Fi' -NetworkCategory Private` |
| Acesso negado ao conectar | Usuário/senha incorretos ou falta NTFS | Use `COMPUTADOR\smbuser` e `3545`; para disco, use `-GrantUserProfiles` |
| `Erro 1219` no `net use` | Já existe conexão com o mesmo servidor | `net use \\IP-DO-PC\Documentos /delete` e tente de novo |
| Senha recusada ao criar/atualizar a conta | Política de senha local/domínio | Troque `$script:SmbPassword` por uma senha que cumpra a política |
| Script não eleva | UAC cancelado ou conta sem permissão de administrador | Rode novamente e clique em Sim; use uma conta admin |
| Windows 7/8/8.1 ou S Mode | Cmdlets `LocalAccounts` indisponíveis / restrições | Não suportado |

Para diagnosticar:

```powershell
Get-LocalUser -Name smbuser
Get-SmbShare
Get-SmbShareAccess -Name Documentos
Get-NetFirewallRule -DisplayName 'SMB Compartilhado - LAN'
Test-NetConnection IP-DO-PC -Port 445
```

## Compatibilidade

| Cenário | Funciona? | Observação |
|---|---|---|
| Windows 10/11 Home, Pro, Enterprise, Education | Sim | SMB, contas locais, firewall e PowerShell 5.1 presentes |
| Windows Server 2016+ | Sim | No Server Core, rode em um PowerShell já elevado; o auto-UAC não é interativo |
| Windows 7 / 8 / 8.1 | Não | Faltam `Get-LocalUser`/`New-LocalUser`; sistemas fora de suporte |
| Windows 10/11 em S Mode | Não | Restrições de execução de scripts e binários fora da Store |
| PC com GPO/EDR restritivo | Pode falhar | Políticas podem bloquear conta local, share, firewall ou senha de 4 caracteres |
| Firewall de terceiros | Parcial | A regra do Windows Firewall é criada, mas o firewall de terceiros pode bloquear a 445 |
| Rede Pública | Não (por design) | A regra cobre apenas perfis Privado e Domínio |

## Estrutura do repositório

```text
ps1-scripts/
├── README.md
└── SMB/
    ├── DiscoLocal/
    │   ├── Compartilhar-DiscoLocal.ps1   # compartilha a raiz do disco do sistema
    │   ├── duckyscript-remoto.txt        # Bruce/Cardputer ADV: baixa o .ps1 do GitHub
    │   ├── duckyscript-launcher.txt      # Bruce/Cardputer ADV: digita so "smb-disco.cmd"
    │   └── smb-disco.cmd                 # launcher que chama o .ps1 da mesma pasta
    └── Documentos/
        ├── Compartilhar-Documentos.ps1   # compartilha a pasta Documentos
        ├── duckyscript-remoto.txt        # Bruce/Cardputer ADV: baixa o .ps1 do GitHub
        ├── duckyscript-launcher.txt      # Bruce/Cardputer ADV: digita so "smb-doc.cmd"
        └── smb-doc.cmd                   # launcher que chama o .ps1 da mesma pasta
```

---

<div align="center">
<sub>Feito para uso pessoal em rede local. Use com responsabilidade e apenas em máquinas que você administra.</sub>
</div>
