# Portal Quebec — Escopo do Projeto

**Módulo inicial:** Departamento Pessoal — Consulta de Funcionários e Gestão de Documentos
**Versão do documento:** 0.2
**Data:** 08/12/2026
**Status:** Aguardando validação (Renata) e aprovação (Marielma)
**Prazo do MVP:** 16/12/2026
**Estudo de viabilidade:** [VIABILIDADE.md](VIABILIDADE.md)

| Papel | Nome |
|---|---|
| Desenvolvimento | Thiago Sales |
| Validação | Renata |
| Aprovação | Marielma |
| Usuários | Departamento Pessoal (cerca de 10 pessoas), 18 filiais |

---

## 1. Visão geral

O **Portal Quebec** é uma aplicação web corporativa, construída em **Angular**, que consome as **APIs REST do Protheus** (TOTVS). O objetivo é oferecer às áreas da empresa telas simples e rápidas sobre os dados do ERP, sem que o usuário precise entrar no SmartClient.

O **primeiro módulo** atende o **Departamento Pessoal (DP)**: consultar funcionários e anexar, de forma simples, os documentos ligados a cada um (contratos, advertências, fotos, atestados, etc.).

### 1.1 Problema atual (a validar)
- Hoje os documentos dos funcionários ficam espalhados (papel, pastas na rede, e-mail).
- Encontrar o histórico de um colaborador (contrato, advertências, foto) leva tempo.
- Não há trilha de quem anexou, alterou ou consultou cada documento.

### 1.2 Objetivos
1. Localizar qualquer funcionário em poucos segundos (nome, matrícula, CPF, filial, centro de custo, situação).
2. Ver os dados cadastrais principais em uma ficha única.
3. Anexar documentos arrastando o arquivo, escolhendo o tipo e, se for o caso, a data de validade.
4. Consultar, baixar e visualizar os documentos já anexados, organizados por tipo.
5. Guardar quem fez cada ação, e quando (auditoria), atendendo à LGPD.
6. **Mostrar automaticamente os funcionários com documento obrigatório faltando ou vencido**, porque já houve problemas trabalhistas por falta de documentação.
7. Não consumir licenças do Protheus por usuário do portal.

---

## 2. Escopo

### 2.1 Dentro do escopo (MVP — Fase 1)

| # | Funcionalidade | Descrição |
|---|---|---|
| F01 | Login | Autenticação **própria do portal**, sem usuário do Protheus: senha com hash, token com expiração, bloqueio após tentativas erradas. |
| F02 | Busca de funcionários | Filtros: nome, matrícula, CPF, filial, centro de custo, função, situação (ativo, afastado, demitido). Lista paginada. |
| F03 | Ficha do funcionário | Dados da SRA: foto, matrícula, nome, CPF, admissão, função, centro de custo, departamento, situação, contatos. Somente leitura. |
| F04 | Anexar documentos | Upload com *drag & drop*, um ou vários arquivos, tipo obrigatório, descrição, data do documento e validade (opcional). |
| F05 | Listar documentos | Documentos agrupados por tipo (Contratos, Advertências, Fotos, Atestados, ASO, Outros), com data, autor e tamanho. |
| F06 | Visualizar e baixar | Pré-visualização de PDF e imagens no navegador; download dos demais formatos. |
| F07 | Excluir documento | Exclusão lógica (o arquivo continua guardado), com motivo obrigatório. Apenas perfis autorizados. |
| F08 | Foto do funcionário | Definir uma foto anexada como foto principal da ficha. |
| F09 | Perfis de acesso | Administrador, DP Gestor, DP Operador, Consulta. Permissão por ação, por tipo de documento (sensível ou comum) e por filial. Pronto para a LGPD. |
| F10 | Auditoria | Log de login, consulta, upload, download, visualização e exclusão. |
| F11 | Matriz de obrigatórios | Cadastro de quais documentos cada funcionário precisa ter (todos, por função, por centro de custo ou por filial) e da validade. |
| F12 | Painel de pendências | Situação de cada funcionário (completo, a vencer, pendente, vencido, em admissão), conformidade por filial e exportação para Excel. |
| F13 | Câmera do celular | Fotografar o documento direto pelo celular, com compressão automática. |

### 2.2 Fora do escopo (Fase 1)
- Alterar dados cadastrais do funcionário (o cadastro continua no Protheus/SIGAGPE).
- Folha de pagamento, ponto, férias, holerites.
- Assinatura eletrônica de documentos.
- Portal de autoatendimento para o próprio funcionário.
- App mobile nativo (o portal será responsivo).
- Leitura automática de conteúdo dos documentos (OCR).

### 2.3 Próximas fases possíveis
- **Fase 2:** e-mail semanal de pendências e vencimentos, confirmação em duas etapas, migração dos arquivos para S3, tela de consulta do log de auditoria.
- **Fase 3:** assinatura eletrônica, autoatendimento do colaborador, integração com outros módulos do portal (Frotas, Aterro, Compras).

---

## 3. Desenho do sistema

> **Revisão 0.2:** o portal será acessado pela internet, sem VPN, e com autenticação própria. A arquitetura definitiva (Nginx na frente, AppServer REST dedicado ao portal, usuário técnico de integração) e a decisão de armazenamento estão nas seções 3.1 a 3.4 do [estudo de viabilidade](VIABILIDADE.md). Os desenhos abaixo continuam valendo para o fluxo lógico.

### 3.1 Arquitetura

```mermaid
flowchart LR
    subgraph Usuario["Usuário (DP)"]
        B[Navegador]
    end

    subgraph Portal["Portal Quebec — Angular"]
        UI[Telas<br/>PO UI / Angular Material]
        SVC[Services HTTP<br/>+ Interceptor de token]
    end

    subgraph Protheus["Protheus — AppServer REST"]
        AUTH["/api/oauth2/v1/token"]
        API["WSRESTFUL PortalDP<br/>(ADVPL/TLPP)"]
        DB[(Banco Protheus<br/>SRA, CTT, SRJ, SQB...)]
        BC[(Banco de Conhecimento<br/>ACB / AC9)]
        FS[[Pasta de arquivos<br/>dirdoc]]
    end

    B --> UI --> SVC
    SVC -- HTTPS / JSON --> AUTH
    SVC -- HTTPS / JSON + Bearer --> API
    API --> DB
    API --> BC
    BC --> FS
```

### 3.2 Componentes

| Camada | Tecnologia | Responsabilidade |
|---|---|---|
| Front-end | Angular (versão LTS mais recente) + **PO UI** (biblioteca da TOTVS, já usada em projetos internos — pasta `POUI/`) | Telas, validações, upload, visualização. |
| Hospedagem do front | Servidor web (Nginx/IIS) ou o próprio HTTP do AppServer | Servir os arquivos estáticos do Angular. |
| API | **WSRESTFUL em ADVPL/TLPP** no Protheus (mesmo padrão de `Aterro/api/APATERRO.PRW`) | Consultar funcionários, receber e entregar arquivos, gravar auditoria. |
| Autenticação | OAuth2 nativo do REST Protheus (token *Bearer*) | Login e controle de sessão. |
| Armazenamento dos arquivos | **Banco de Conhecimento do Protheus** (recomendado) ou armazenamento externo | Guardar os arquivos ligados à entidade SRA. |

### 3.3 Onde guardar os documentos — opções

| Opção | Como funciona | Vantagens | Desvantagens |
|---|---|---|---|
| **A. Banco de Conhecimento (ACB/AC9)** — *recomendada* | Arquivo gravado na pasta `dirdoc` do Protheus; ACB registra o objeto e AC9 liga o objeto à entidade `SRA` (filial + matrícula). | Nativo; o documento também aparece dentro do Protheus; sem infraestrutura nova. | Depende do espaço em disco do servidor Protheus; metadados extras (tipo, validade) pedem campos customizados ou tabela auxiliar. |
| B. Tabela customizada + pasta em servidor de arquivos | Tabela `Z??` com os metadados; arquivo em pasta de rede. | Liberdade total no modelo de dados. | Não aparece nas rotinas padrão; mais código para manter. |
| C. Armazenamento em nuvem (S3, Azure Blob) | Protheus guarda só os metadados e o link. | Escala e custo baixo de disco. | Nova infraestrutura, custo mensal, dados pessoais fora do ambiente atual (ponto de atenção LGPD). |

**Decisão revisada (v0.2):** no MVP, os arquivos ficam em uma pasta própria do portal no disco do servidor (EBS), com metadados na ZDP. O Banco de Conhecimento e o S3 ficam para a fase 2 (ver a viabilidade, seção 3.4).

~~Proposta original:~~ opção **A**, com uma tabela auxiliar customizada (ex.: `ZDP – Documentos do funcionário`) para tipo, validade, status e auditoria.

### 3.4 Modelo de dados (proposta)

**Tabelas padrão consultadas (leitura):**

| Tabela | Conteúdo |
|---|---|
| SRA | Cadastro de funcionários |
| CTT | Centros de custo |
| SRJ | Funções |
| SQB | Departamentos |
| SR8 | Afastamentos (para mostrar a situação) |
| ACB / AC9 | Banco de Conhecimento (objetos e vínculo com a entidade) |

**Tabelas customizadas (a criar):**

`ZDP — Documentos do funcionário`

| Campo | Tipo | Descrição |
|---|---|---|
| ZDP_FILIAL | C | Filial |
| ZDP_ID | C | Código sequencial |
| ZDP_MAT | C | Matrícula (SRA) |
| ZDP_TIPO | C | Tipo do documento (ligado à ZDT) |
| ZDP_DESCR | C | Descrição livre |
| ZDP_DTDOC | D | Data do documento |
| ZDP_DTVAL | D | Data de validade (opcional) |
| ZDP_CODOBJ | C | Código do objeto no Banco de Conhecimento (ACB) |
| ZDP_NOMARQ | C | Nome original do arquivo |
| ZDP_TAMANH | N | Tamanho em KB |
| ZDP_STATUS | C | 1 = Ativo, 2 = Excluído |
| ZDP_USRINC / ZDP_DTINC / ZDP_HRINC | | Quem incluiu e quando |
| ZDP_USREXC / ZDP_DTEXC / ZDP_MOTEXC | | Quem excluiu, quando e por quê |

`ZDT — Tipos de documento`: código, descrição, exige validade (S/N), é confidencial (S/N), extensões permitidas.

`ZDU — Usuários do portal`: login, nome, e-mail, hash e salt da senha, perfil, filiais permitidas, ativo, tentativas erradas, último acesso.

`ZDG / ZDH — Perfis e permissões`: perfil, recurso, ação, acesso a documentos sensíveis.

`ZDS — Sessões`: token, usuário, expiração, IP.

`ZDR — Regras de documentos obrigatórios`: tipo de documento, abrangência (todos, função, centro de custo ou filial), validade em meses e prazo de tolerância na admissão.

`ZDL — Log de auditoria`: data/hora, usuário, ação (VISUALIZOU, BAIXOU, INCLUIU, EXCLUIU), matrícula, ID do documento, IP.

### 3.5 Endpoints da API (proposta)

Serviço: `WSRESTFUL PortalDP`

| Método | Rota | Descrição |
|---|---|---|
| POST | `/PortalDP/auth/login` | Login próprio do portal, que devolve o token. |
| POST | `/PortalDP/auth/logout` | Encerra a sessão. |
| GET | `/PortalDP/pendencias` | Situação documental por funcionário e resumo por filial (filtros: `filial`, `situacao`, `tipo`). |
| GET/POST | `/PortalDP/regras` | Matriz de documentos obrigatórios. |
| GET/POST | `/PortalDP/usuarios` | Administração de usuários e perfis. |
| GET | `/PortalDP/funcionarios` | Lista paginada com filtros (`nome`, `matricula`, `cpf`, `filial`, `ccusto`, `situacao`, `page`, `pageSize`). |
| GET | `/PortalDP/funcionarios/{filial}/{matricula}` | Ficha completa do funcionário. |
| GET | `/PortalDP/funcionarios/{filial}/{matricula}/foto` | Foto principal. |
| GET | `/PortalDP/funcionarios/{filial}/{matricula}/documentos` | Lista de documentos (filtro por tipo). |
| POST | `/PortalDP/funcionarios/{filial}/{matricula}/documentos` | Upload (Base64 no JSON ou *multipart* — validar na versão do Protheus). |
| GET | `/PortalDP/documentos/{id}/arquivo` | Download ou visualização do arquivo. |
| DELETE | `/PortalDP/documentos/{id}` | Exclusão lógica com motivo. |
| GET | `/PortalDP/tipos-documento` | Tipos cadastrados na ZDT. |
| GET | `/PortalDP/filtros` | Listas para os filtros (filiais, centros de custo, funções). |

### 3.6 Telas (fluxo)

```mermaid
flowchart TD
    L[Login] --> H[Busca de funcionários]
    H -->|clica no funcionário| F[Ficha do funcionário]
    F --> D[Aba Documentos]
    D -->|Anexar| U[Modal de upload<br/>arrastar arquivo + tipo + datas]
    U --> D
    D -->|clica no documento| V[Visualizador PDF/imagem]
    D -->|Excluir| E[Confirmação + motivo]
    E --> D
```

**Esboço da ficha do funcionário:**

```
┌────────────────────────────────────────────────────────────────────┐
│ ← Voltar                                          Portal Quebec  👤 │
├────────────────────────────────────────────────────────────────────┤
│  ┌──────┐  JOÃO DA SILVA                     ● ATIVO                │
│  │ FOTO │  Matrícula 000123 · Filial 01 · CPF ***.456.789-**        │
│  └──────┘  Motorista · CC 1020 Frotas · Admissão 10/03/2021         │
├────────────────────────────────────────────────────────────────────┤
│ [ Dados ]  [ Documentos (12) ]                                      │
├────────────────────────────────────────────────────────────────────┤
│  ┌ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─┐  │
│    Arraste arquivos aqui ou  [ Selecionar arquivos ]              │
│  └ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─┘  │
│                                                                    │
│  ▸ Contratos (2)                                                   │
│     Contrato de experiência.pdf   10/03/2021   maria.dp    👁 ⬇ 🗑  │
│     Contrato definitivo.pdf       08/06/2021   maria.dp    👁 ⬇ 🗑  │
│  ▸ Advertências (1)                                                │
│  ▸ Fotos (3)                                                       │
│  ▸ ASO / Atestados (5)            ⚠ 1 vence em 15 dias             │
│  ▸ Outros (1)                                                      │
└────────────────────────────────────────────────────────────────────┘
```

---

## 4. Requisitos não funcionais

| Tema | Requisito |
|---|---|
| Segurança | HTTPS obrigatório; token com expiração; perfis por filial; documentos confidenciais (ex.: advertências) visíveis só a perfis autorizados. |
| LGPD | Dados pessoais e sensíveis (fotos, atestados médicos). CPF mascarado na lista; log de acesso; política de retenção a definir com o Jurídico. |
| Desempenho | Busca com resposta em até 2 s para até 5 mil funcionários; upload de até 10 MB por arquivo (a confirmar). |
| Formatos aceitos | PDF, JPG, PNG, DOCX (a confirmar). |
| Compatibilidade | Chrome e Edge atuais; layout responsivo (tablet). |
| Disponibilidade | Mesmo horário do Protheus; backup dos arquivos junto com o backup do servidor. |

---

## 5. Premissas
1. O Protheus tem o serviço REST ativo e acessível pela rede interna (já existe para Aterro, BI e Estoque).
2. O cadastro de funcionários (SRA) está atualizado no SIGAGPE.
3. A equipe interna mantém o código ADVPL/TLPP e o Angular.
4. O portal será acessado pela internet, sem VPN, através de proxy HTTPS. O Protheus não fica exposto diretamente.
5. O modelo de licença com usuário técnico de integração precisa ser confirmado com a TOTVS.

## 6. Riscos iniciais

| Risco | Impacto | Mitigação |
|---|---|---|
| Limite de tamanho de requisição no REST Protheus para upload | Alto | Testar cedo (prova de conceito); upload em partes se preciso. |
| Espaço em disco no servidor Protheus | Médio | Medir volume previsto; política de compressão de imagens. |
| Exposição de dados sensíveis | Alto | Perfis, mascaramento, log de auditoria, HTTPS. |
| Licenciamento TOTVS para acesso via REST | Médio | Confirmar com a TOTVS/canal se o acesso REST consome licença. |
| Digitalização do acervo em papel | Médio | Tratar como projeto paralelo; definir se entra no MVP. |

## 7. Entregáveis
1. Documento de escopo (este) e estudo de viabilidade.
2. Protótipo navegável das telas.
3. API `PortalDP` em ADVPL/TLPP + tabelas ZDP, ZDT, ZDL.
4. Front-end Angular do módulo DP.
5. Manual rápido do usuário.
6. Treinamento da equipe do DP.

## 8. Estrutura da pasta do projeto

```
Portal Quebec/
├── docs/            → escopo, viabilidade, atas, protótipos
├── frontend/        → aplicação Angular
└── api-protheus/    → fontes ADVPL/TLPP (WSRESTFUL PortalDP, tabelas, PEs)
```

## 9. Pontos em aberto
Ver lista de perguntas enviada junto com este escopo. As respostas vão alimentar o **Estudo de Viabilidade** (técnica, operacional, financeira, legal e de prazo).
