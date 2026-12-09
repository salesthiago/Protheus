# api-protheus — WSRESTFUL PortalDP

API REST em ADVPL que o front Angular do Portal Quebec consome.

| Fonte | Conteúdo |
|---|---|
| [src/PORTALDP.PRW](src/PORTALDP.PRW) | Serviço `PortalDP`: listagem de funcionários, tipos de documento e upload |
| [src/PDSEEDZDT.PRW](src/PDSEEDZDT.PRW) | `U_PDSEEDZDT`: carga inicial dos tipos de documento |
| [docs/DICIONARIO.md](docs/DICIONARIO.md) | Tabelas ZDP, ZDT e ZDL, mais os parâmetros |

## Antes de compilar
1. Criar as tabelas ZDT, ZDP e ZDL e os parâmetros MV_XPDDEV, MV_XPDDIR e MV_XPDTAM (ver o dicionário).
2. Compilar os dois fontes e rodar `U_PDSEEDZDT` uma vez.
3. No `appserver.ini` do REST do portal, aumentar o tamanho máximo de string. O upload trafega em Base64, e 10 MB viram cerca de 13,4 MB de texto:
   ```ini
   [GENERAL]
   MaxStringSize=50
   ```
4. **Autenticação ainda não implementada:** a API só responde com `MV_XPDDEV = .T.`. Com `.F.`, devolve 401. Ver `xPDAuth()` no fonte.

## Usuário técnico e autenticação

O Protheus é acessado com **o mesmo usuário técnico do `APIAterro`**: Basic Auth mais o header `tenantId`, como em `Aterro/sync_python/api_client.py`. Assim o portal não consome licenças novas além da que esse usuário já usa (confirmar com a TOTVS).

A autenticação acontece em duas camadas:

| Camada | Header | Quem envia | Quem valida |
|---|---|---|---|
| Protheus (usuário técnico) | `Authorization: Basic ...` + `tenantId` | **Nginx**. O Angular nunca conhece essa senha. | AppServer REST |
| Portal (usuário do DP) | `X-Portal-Token: ...` | Angular, depois do login no portal | `xPDAuth()` no fonte, contra a tabela de sessões |

Exemplo do bloco no Nginx. A senha fica em um arquivo fora do git:

```nginx
location /rest/PortalDP/ {
    proxy_pass         http://<ip-interno-protheus>:8086/rest/PortalDP/;
    include            /etc/nginx/secrets/protheus_auth.conf;  # proxy_set_header Authorization "Basic <base64 usuario:senha>";
    proxy_set_header   tenantId "01";
    proxy_set_header   X-Forwarded-For $remote_addr;           # IP real; não repassa o valor enviado pelo cliente
    client_max_body_size 15m;                                   # 10 MB em Base64 + JSON
}
```

Como o `proxy_set_header Authorization` sobrescreve o header, um usuário do portal não consegue mandar outra credencial do Protheus.

**Pontos de atenção:**
- No Protheus, o usuário técnico precisa ter acesso às empresas e filiais do DP (as 18), e não só às do Aterro.
- O REST de produção hoje responde em `http://...:8086` direto pela internet. Enquanto for assim, qualquer pessoa que tenha a senha do usuário técnico (ela está no `config.yaml` das balanças) consegue chamar `/PortalDP/*` sem passar pelo Nginx. Por isso:
  - **nunca ligue o `MV_XPDDEV` em produção**: use só no ambiente de teste;
  - o login do portal (`X-Portal-Token`) tem que estar pronto antes do go-live;
  - quando possível, feche a porta 8086 para a internet e libere só o Nginx e os IPs das balanças.

## Endpoints

### GET `/PortalDP/funcionarios`

| Parâmetro | Exemplo | Observação |
|---|---|---|
| filial | `0101,0102` | Uma ou várias filiais |
| busca | `SILVA` ou `000123` | Parte do nome ou matrícula exata |
| cpf | `123.456.789-00` | Aceita com ou sem máscara |
| ccusto | `1020` | Um ou vários |
| funcao | `0005` | Um ou vários |
| situacao | `ATIVO` | `ATIVO` (padrão), `DEMITIDO`, `AFASTADO`, `FERIAS`, `TODOS` |
| page / pageSize | `1` / `20` | O `pageSize` vai até 100 |

```bash
# teste direto no REST (sem Nginx), com o usuário técnico
curl -s -u "<usuario>:<senha>" -H "tenantId: 01" \
  "http://<servidor>:8086/rest/PortalDP/funcionarios?busca=SILVA&filial=0101&page=1&pageSize=20"
```

```json
{
  "items": [{
    "filial": "0101", "nomeFilial": "QUEBEC MATRIZ",
    "matricula": "000123", "nome": "JOAO DA SILVA",
    "cpf": "***.456.789-**",
    "admissao": "2021-03-10", "demissao": "",
    "situacao": { "codigo": "", "descricao": "Ativo" },
    "centroCusto": { "codigo": "1020", "descricao": "FROTAS" },
    "funcao": { "codigo": "0005", "descricao": "MOTORISTA" },
    "departamento": { "codigo": "", "descricao": "" }
  }],
  "hasNext": true, "total": 57, "page": 1, "pageSize": 20
}
```
O formato `items` + `hasNext` já é o que a `po-table` da PO UI espera.

### GET `/PortalDP/tiposDocumento`
Devolve os tipos ativos: `codigo`, `descricao`, `categoria`, `exigeValidade`, `sensivel` e `extensoes`.

### POST `/PortalDP/documentos`

```json
{
  "filial": "0101",
  "matricula": "000123",
  "tipo": "CNH",
  "descricao": "CNH renovada",
  "dataDocumento": "2026-12-08",
  "dataValidade": "2031-12-08",
  "nomeArquivo": "cnh.pdf",
  "conteudo": "JVBERi0xLjQK..."
}
```

```bash
B64=$(base64 -w0 cnh.pdf)
curl -s -X POST -u "<usuario>:<senha>" -H "tenantId: 01" "http://<servidor>:8086/rest/PortalDP/documentos" \
  -H "Content-Type: application/json" \
  -d "{\"filial\":\"0101\",\"matricula\":\"000123\",\"tipo\":\"CNH\",\"dataValidade\":\"2031-12-08\",\"nomeArquivo\":\"cnh.pdf\",\"conteudo\":\"$B64\"}"
```

**Validações do upload:**

| Situação | HTTP |
|---|---|
| Campo obrigatório faltando, JSON inválido, tipo inexistente ou inativo, validade faltando quando o tipo exige | 400 |
| Funcionário não encontrado | 404 |
| Arquivo acima de `MV_XPDTAM` | 413 |
| Extensão não aceita pelo tipo, ou conteúdo que não bate com a extensão (assinatura PDF/JPG/PNG) | 415 |
| Falha ao criar a pasta ou gravar o arquivo | 500 |

O arquivo é gravado em `MV_XPDDIR\<empresa>\<filial>\<matricula>\<ZDP_ID>.<ext>`. O nome é sempre gerado pelo sistema, nunca vem do usuário. A inclusão grava a ZDP e o log na ZDL na mesma transação.

## Diferença em relação ao escopo
O escopo previa rotas com parâmetros no caminho, como `/funcionarios/{filial}/{matricula}/documentos`. No WSRESTFUL clássico, que é o padrão já usado no projeto (ex.: `APIAterro`), elas ficaram assim:
- Filtros da listagem vão na querystring.
- Filial e matrícula do upload vão no corpo do JSON.

## Pendente (próximas entregas)
- Login, sessões e perfis (header `X-Portal-Token`), para substituir o `MV_XPDDEV` em `xPDAuth()`.
- Ficha do funcionário, listagem, visualização, download e exclusão de documentos.
- Restringir, por perfil, as filiais visíveis e os documentos sensíveis.
