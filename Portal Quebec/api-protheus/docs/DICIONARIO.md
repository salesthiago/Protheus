# Dicionário de dados — Portal Quebec (DP)

Crie as tabelas pelo **Configurador (SIGACFG) → Base de Dados → Dicionário**, em cada empresa que usar o portal.

As três tabelas são **compartilhadas**: o `X2_MODO`, o `X2_MODOUN` e o `X2_MODOEMP` ficam com "C", e a filial fica em branco. Isso permite consultar os documentos de todas as 18 filiais sem depender do `cFilAnt` do REST. O funcionário é identificado por `ZDP_FILFUN` + `ZDP_MAT`.

> **Alias:** `ZDP`, `ZDT` e `ZDL` não aparecem em nenhum fonte do repositório, mas **confira na SX2** antes de criar.
> Atenção para as próximas fases: **`ZDG` e `ZDR` já são usados** em `SGTTEC/Outros/CKList02.prw`. Para perfis e regras de obrigatoriedade, use outros alias (ex.: `ZDA` e `ZDO`, que estão livres nos fontes).

---

## ZDT — Tipos de documento

| Campo | Tipo | Tam | Descrição |
|---|---|---|---|
| ZDT_FILIAL | C | (filial) | Filial (em branco) |
| ZDT_COD | C | 6 | Código do tipo (ex.: `CNH`, `ASOPER`) |
| ZDT_DESC | C | 40 | Descrição |
| ZDT_CATEG | C | 20 | Grupo na tela: `IDENTIFICACAO`, `CONTRATOS`, `SAUDE`, `SEGURANCA`, `DISCIPLINAR`, `OUTROS` |
| ZDT_EXIVAL | C | 1 | Exige data de validade (S/N) |
| ZDT_SENSIV | C | 1 | Documento sensível, LGPD (S/N) |
| ZDT_EXTENS | C | 40 | Extensões aceitas, separadas por vírgula. Vazio = `pdf,jpg,jpeg,png` |
| ZDT_ATIVO | C | 1 | Ativo (S/N) |

**Índice 1:** `ZDT_FILIAL+ZDT_COD`

**Carga inicial:** rodar `U_PDSEEDZDT` (fonte [PDSEEDZDT.PRW](../src/PDSEEDZDT.PRW)), que inclui 23 tipos sugeridos.

---

## ZDP — Documentos do funcionário

| Campo | Tipo | Tam | Descrição |
|---|---|---|---|
| ZDP_FILIAL | C | (filial) | Filial (em branco) |
| ZDP_ID | C | 10 | ID do documento. **Inicializador:** `GetSXENum("ZDP","ZDP_ID")` |
| ZDP_FILFUN | C | (= RA_FILIAL) | Filial do funcionário |
| ZDP_MAT | C | (= RA_MAT) | Matrícula |
| ZDP_TIPO | C | 6 | Tipo (ZDT_COD) |
| ZDP_DESCR | C | 100 | Descrição livre |
| ZDP_DTDOC | D | 8 | Data do documento |
| ZDP_DTVAL | D | 8 | Data de validade |
| ZDP_NOMARQ | C | 150 | Nome original do arquivo enviado |
| ZDP_ARQUIV | C | 200 | Caminho no servidor (relativo ao RootPath) |
| ZDP_EXT | C | 5 | Extensão |
| ZDP_TAMANH | N | 10,0 | Tamanho em KB |
| ZDP_HASH | C | 64 | SHA-256 do arquivo (integridade e detecção de duplicados) |
| ZDP_STATUS | C | 1 | 1 = Ativo, 2 = Excluído |
| ZDP_USRINC | C | 25 | Usuário do portal que incluiu |
| ZDP_DTINC | D | 8 | Data da inclusão |
| ZDP_HRINC | C | 8 | Hora da inclusão |
| ZDP_USREXC | C | 25 | Usuário que excluiu |
| ZDP_DTEXC | D | 8 | Data da exclusão |
| ZDP_MOTEXC | C | 150 | Motivo da exclusão |

**Índices:**
1. `ZDP_FILIAL+ZDP_ID`
2. `ZDP_FILIAL+ZDP_FILFUN+ZDP_MAT+ZDP_TIPO+DTOS(ZDP_DTDOC)`

---

## ZDL — Log de auditoria

| Campo | Tipo | Tam | Descrição |
|---|---|---|---|
| ZDL_FILIAL | C | (filial) | Filial (em branco) |
| ZDL_DATA | D | 8 | Data |
| ZDL_HORA | C | 8 | Hora |
| ZDL_USER | C | 25 | Usuário do portal |
| ZDL_ACAO | C | 10 | `LISTOU`, `CONSULTOU`, `INCLUIU`, `VISUALIZ`, `BAIXOU`, `EXCLUIU`, `LOGIN` |
| ZDL_FILFUN | C | (= RA_FILIAL) | Filial do funcionário |
| ZDL_MAT | C | (= RA_MAT) | Matrícula |
| ZDL_DOCID | C | 10 | ID do documento (ZDP_ID) |
| ZDL_IP | C | 45 | IP de origem (comporta IPv6) |
| ZDL_OBS | C | 200 | Detalhe (filtros usados, nome do arquivo) |

**Índices:**
1. `ZDL_FILIAL+DTOS(ZDL_DATA)+ZDL_HORA`
2. `ZDL_FILIAL+ZDL_FILFUN+ZDL_MAT+DTOS(ZDL_DATA)`

---

## Parâmetros (SX6)

| Parâmetro | Tipo | Padrão | Descrição |
|---|---|---|---|
| MV_XPDDEV | L | `.F.` | `.T.` libera a API **sem autenticação**. Use só no ambiente de desenvolvimento. |
| MV_XPDDIR | C | `\portaldp\` | Pasta raiz dos documentos, relativa ao RootPath do AppServer |
| MV_XPDTAM | N | `10240` | Tamanho máximo por arquivo, em KB |
