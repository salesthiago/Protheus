# Portal Quebec — Estudo de Viabilidade

**Módulo:** Departamento Pessoal — Dossiê Digital do Funcionário
**Versão:** 1.0
**Data:** 08/12/2026
**Responsável técnico:** Thiago Sales (desenvolvimento)
**Validação:** Renata
**Aprovação:** Marielma
**Prazo pedido:** 16/12/2026

---

## 1. Resumo executivo

**Parecer: o projeto é VIÁVEL, desde que a entrega de 16/12/2026 seja um MVP com escopo fechado.** As melhorias listadas na seção 7.3 ficam para uma segunda etapa.

| Dimensão | Parecer | Observação principal |
|---|---|---|
| Técnica | ✅ Viável | O REST do Protheus 12.1.2510 já está ativo. A arquitetura proposta não usa licença por usuário do portal (seção 3.3). |
| Operacional | ✅ Viável | São 10 usuários, todos do DP. O motivo de hoje não se guardar no Protheus é a dificuldade de uso, e o portal resolve isso com uma tela simples. |
| Legal (LGPD e trabalhista) | ✅ Viável, com controles | Perfis de acesso, log de auditoria e HTTPS ficam no MVP. A política de retenção precisa ser definida pelo Jurídico. |
| Prazo | ⚠️ Viável com corte de escopo | São 7 dias úteis com um único desenvolvedor. Não há folga para mudanças de escopo. |
| Financeira | ✅ Viável | O custo de infraestrutura é baixo, porque aproveita a AWS que já existe. O ganho principal é reduzir o risco trabalhista. |

**O que o projeto resolve:** a empresa **já teve problemas trabalhistas por falta de documentação**. O portal reúne os documentos de cada funcionário das 18 filiais em um só lugar. Ele também **mostra automaticamente quem está com documento faltando ou vencido**, e esse controle hoje não existe.

---

## 2. Cenário levantado

| Item | Situação |
|---|---|
| Usuários | Cerca de 10, todos do Departamento Pessoal |
| Filiais | 18 |
| ERP | Protheus 12.1.2510 com SQL Server, em servidor na AWS, com API REST já configurada |
| Acesso | Por qualquer lugar, pela internet, **sem VPN** |
| Armazenamento atual | Fora do Protheus, porque os usuários têm dificuldade de usar as telas do ERP |
| Documentos | Fotos, CNH, CPF, PIS, ASO, CAT e todos os demais do dossiê |
| Requisito de licença | Não aumentar o número de licenças do Protheus |
| Requisito de segurança | Controle de acesso por perfis, preparado para a LGPD e para crescer junto com o projeto |
| Dor principal | Processos trabalhistas por falta de documento |
| Equipe | 1 desenvolvedor (Thiago) |

---

## 3. Viabilidade técnica

### 3.1 Arquitetura revisada (acesso pela internet, sem VPN)

O Protheus **não deve ficar exposto diretamente na internet**. A proposta coloca uma camada de proteção na frente e cria um serviço REST **exclusivo do portal**.

```mermaid
flowchart LR
    U[Usuário DP<br/>navegador / celular] -- HTTPS 443 --> P

    subgraph AWS["AWS"]
        subgraph PUB["Sub-rede pública"]
            P[Nginx<br/>certificado TLS<br/>serve o Angular<br/>proxy só de /PortalDP/*<br/>limite de requisições]
        end
        subgraph PRIV["Sub-rede privada"]
            R[AppServer REST dedicado<br/>ao Portal<br/>porta interna]
            A[AppServer Protheus<br/>usuários do ERP]
            DB[(SQL Server)]
            FS[[Disco de documentos<br/>EBS + snapshot]]
        end
    end

    P -- só a porta REST do portal --> R
    R --> DB
    R --> FS
    A --> DB
```

**Regras de segurança da rede:**
- Só o Nginx recebe tráfego da internet, e apenas na porta 443.
- O AppServer REST do portal só aceita conexões do Nginx (*Security Group* da AWS).
- O Nginx encaminha **somente** as rotas `/PortalDP/*`. As outras APIs (Aterro, BI, Estoque) continuam fora da internet.
- O Nginx limita a quantidade de requisições por IP, o que protege contra tentativas de descobrir senhas.

### 3.2 Autenticação própria do portal

Os usuários do portal **não são usuários do Protheus**. O portal tem um cadastro próprio, guardado em tabelas customizadas:

1. O usuário entra com login e senha do portal. A senha é guardada com *hash* SHA-256 e *salt*, nunca em texto puro.
2. A API gera um *token* aleatório que expira (por exemplo, 8 horas) e o grava na tabela de sessões.
3. O token vai em todas as chamadas. **Cada método da API confere o token e a permissão do perfil antes de executar.**
4. A conta é bloqueada após 5 tentativas erradas, e a troca de senha é obrigatória no primeiro acesso.
5. Na fase 2 entra a confirmação em duas etapas por e-mail, recomendada por o acesso ser feito pela internet.

### 3.3 Licenças do Protheus

**Proposta:** o AppServer REST do portal roda com **um único usuário técnico de integração**. Os 10 usuários do DP não precisam de licença do Protheus, porque se autenticam no próprio portal.

| Cenário | Licenças consumidas |
|---|---|
| Cada usuário do DP entra no Protheus (SmartClient ou REST com usuário próprio) | Até 10 licenças nomeadas |
| **Portal com autenticação própria e usuário técnico** | **Só a do usuário técnico** (verificar o tipo com a TOTVS) |

> ⚠️ **Ação obrigatória:** antes de entrar em produção, **confirmar com o executivo de contas ou o canal TOTVS** se o contrato permite esse modelo e qual licença o usuário técnico consome. A TOTVS tem regras próprias para acesso de terceiros e integrações, e o modelo de licença varia por contrato. Este estudo não garante a interpretação contratual.

### 3.4 Armazenamento dos arquivos

| Opção | MVP (16/12) | Futuro |
|---|---|---|
| **Disco do servidor (EBS), pasta própria do portal, com metadados na tabela ZDP** | ✅ **Recomendada**. É a implementação mais rápida em ADVPL e o backup sai por *snapshot* do EBS. | Pode continuar |
| Banco de Conhecimento (ACB/AC9) | Opcional. Gravar também o vínculo com a SRA para o documento aparecer no Protheus. | Avaliar se o DP vai querer ver os documentos pelo ERP |
| Amazon S3 | ❌ Não cabe no prazo, porque a assinatura de requisições S3 em ADVPL é trabalhosa. | ✅ Recomendada na fase 2: mais barato, versionamento e criptografia nativos |

**Estimativa de volume (premissa a confirmar):** se forem cerca de 1.000 funcionários, com 20 documentos e 500 KB em média por documento (depois da compressão), o total fica em torno de **10 GB**, e o crescimento anual é pequeno. Isso não tem impacto relevante no disco nem no custo.

**Cuidados técnicos com o upload:**
- O Angular **reduz e comprime fotos** antes de enviar. Uma foto de celular com 4 a 8 MB cai para cerca de 300 KB.
- O limite por arquivo será de 10 MB, e o `MaxStringSize` do `appserver.ini` do REST do portal precisa ser ajustado.
- O arquivo é enviado em Base64 dentro do JSON, o mesmo padrão já usado nas APIs internas.
- O nome físico do arquivo é gerado pelo sistema (ID único), nunca vem do usuário. Isso evita sobrescrever arquivos e acessar pastas indevidas.
- A API confere a extensão e o tipo real do arquivo e aceita só PDF, JPG, PNG e HEIC (convertido no front).

### 3.5 Stack

| Camada | Tecnologia |
|---|---|
| Front-end | Angular (versão mais recente suportada pela **PO UI**), responsivo. No celular, permite **fotografar o documento direto pela câmera**. |
| API | `WSRESTFUL PortalDP` em ADVPL/TLPP, no mesmo padrão de `Aterro/api/APATERRO.PRW` |
| Proxy e TLS | Nginx com certificado gratuito (Let's Encrypt) ou certificado da empresa |
| Banco | SQL Server do Protheus, com tabelas customizadas criadas pelo dicionário (SX) |

---

## 4. Viabilidade operacional

- **Adoção:** o motivo de não se usar o Protheus hoje é a **dificuldade**. A meta do portal é anexar um documento em **3 cliques**: abrir o funcionário, arrastar o arquivo (ou fotografar) e escolher o tipo.
- **Público pequeno (10 usuários):** o treinamento cabe em 1 hora, com um manual de uma página.
- **Acervo em papel:** a digitalização do que já existe **não faz parte do MVP**. Recomenda-se uma força-tarefa depois do go-live, começando pelos funcionários que o painel de pendências mostrar como críticos (seção 6).
- **Mudança de processo:** o DP passa a ter uma regra: **nenhuma admissão é concluída sem os documentos obrigatórios anexados no portal.**

---

## 5. Viabilidade legal — LGPD e trabalhista

### 5.1 Dados tratados
Os documentos têm **dados pessoais** (CPF, PIS, CNH, endereço, foto) e **dados pessoais sensíveis** (ASO, atestados, CAT, que são dados de saúde). A base legal principal é o cumprimento de obrigação legal ou regulatória pelo empregador. O Jurídico ou o DPO deve validar esse enquadramento.

### 5.2 Controle de acesso por perfis, já no MVP

O modelo fica pronto para crescer: um perfil tem várias permissões, e cada permissão pode ser restrita por **tipo de documento** e por **filial**.

| Perfil | Ver funcionários | Ver documentos comuns | Ver documentos sensíveis (saúde, advertências) | Anexar | Excluir | Painel de pendências | Administrar usuários |
|---|---|---|---|---|---|---|---|
| Administrador do Portal | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| DP Gestor | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| DP Operador | ✅ | ✅ | ❌ (configurável) | ✅ | ❌ | ✅ | ❌ |
| Consulta / Auditoria | ✅ | ✅ | ❌ | ❌ | ❌ | ✅ | ❌ |

Cada usuário recebe também a **lista de filiais** que pode acessar, entre as 18.

### 5.3 Controles previstos
- HTTPS em todo o tráfego e Protheus fora do acesso direto pela internet.
- **Log de auditoria** de login, consulta da ficha, visualização, download, upload e exclusão, com usuário, data, hora e IP.
- CPF mascarado nas listas.
- Exclusão sempre lógica e com motivo. O arquivo é preservado.
- **Retenção:** documentos trabalhistas podem ser exigidos anos depois do desligamento, e documentos de saúde ocupacional têm prazos maiores. **O Jurídico deve definir a tabela de retenção por tipo de documento**, e o sistema já guarda o tipo e as datas necessárias para aplicá-la.

---

## 6. Estratégia de monitoramento de funcionários sem documentação

É o ponto mais importante para evitar novos problemas trabalhistas. O portal deixa de ser só um arquivo e passa a **cobrar ativamente os documentos que faltam**.

### 6.1 Matriz de documentos obrigatórios

Uma tabela de regras (ZDR) diz **quais documentos cada funcionário precisa ter**. As regras podem valer para todos os funcionários ou só para uma função, um centro de custo ou uma filial.

| Tipo de documento | Quem precisa | Validade |
|---|---|---|
| Foto 3x4 | Todos | — |
| RG / CNH (identificação) | Todos | — |
| CPF | Todos | — |
| PIS/NIS | Todos | — |
| CTPS digital (comprovante) | Todos | — |
| Comprovante de residência | Todos | Atualizar a cada 12 meses (opcional) |
| Contrato de trabalho e de experiência | Todos | — |
| Ficha de registro | Todos | — |
| ASO admissional | Todos | — |
| ASO periódico | Todos | Conforme o PCMSO (ex.: 12 meses) |
| Ficha de entrega de EPI | Funções operacionais | — |
| CNH | Motoristas e operadores | Data de vencimento da CNH |
| Exame toxicológico | Motoristas profissionais (CNH C, D, E) | Conforme a legislação |
| Certificados de NR (NR-11, NR-35 etc.) | Conforme a função | Conforme a NR |
| CAT | **Eventual**: só quando há acidente, não entra na pendência fixa | — |
| Advertências e suspensões | **Eventual** | — |

> Lista sugerida. **A Renata deve validar** quais documentos são obrigatórios e para quais funções. O cadastro é feito pelo próprio portal, sem precisar de programação.

### 6.2 Situação de cada funcionário

O sistema cruza a matriz com os documentos anexados e dá a cada funcionário ativo uma situação:

| Situação | Regra |
|---|---|
| 🟢 **Completo** | Tem todos os documentos obrigatórios, dentro da validade |
| 🟡 **A vencer** | Algum documento vence nos próximos 30 dias |
| 🔴 **Pendente** | Falta pelo menos um documento obrigatório |
| ⚫ **Vencido** | Algum documento obrigatório já venceu (ex.: ASO, CNH) |
| 🔵 **Em admissão** | Admitido há menos de X dias (prazo de tolerância, ex.: 15 dias) |

### 6.3 Como o DP acompanha

1. **Painel de conformidade**, na tela inicial do portal:
   - Percentual de funcionários completos, no geral e **por filial**.
   - Ranking das filiais com mais pendências.
   - Documentos que mais faltam (ex.: "ASO periódico: 87 pendentes").
2. **Lista de pendências** com filtros por filial, situação e tipo de documento. Um clique abre a ficha do funcionário já na área de anexar.
3. **Selo na ficha:** cada funcionário mostra a própria situação e a lista do que falta.
4. **Exportar para Excel**, para cobrar os gestores das filiais.
5. **Fase 2:** um e-mail automático semanal para o DP, com as pendências e os vencimentos dos próximos 30 dias (*job* agendado no Protheus).
6. **Indicador de acompanhamento:** a meta sugerida é de 95% dos ativos completos em 90 dias depois do go-live, medida pelo próprio painel.

### 6.4 Prioridade de regularização
1. Funcionários com **documentos vencidos** (ASO, CNH), que têm risco imediato.
2. Funcionários admitidos nos **últimos 12 meses**.
3. Funções de risco: motoristas, operação de aterro, trabalho em altura.
4. Restante dos ativos.
5. Desligados recentemente, que ainda podem gerar ação trabalhista: tratar com o Jurídico.

---

## 7. Viabilidade de prazo

### 7.1 Calendário disponível
De **terça 08/12 a quarta 16/12/2026** são **7 dias úteis**, com 1 desenvolvedor.

### 7.2 Cronograma do MVP

| Dia | Entrega |
|---|---|
| **Ter 08/12** | Escopo e viabilidade validados pela Renata. Criação das tabelas customizadas. Projeto Angular iniciado. |
| **Qua 09/12** | API: login, sessões, perfis e usuários. Busca e ficha do funcionário (SRA, CTT, SRJ). |
| **Qui 10/12** | API: upload, listagem, visualização e download de documentos. Teste de arquivos grandes (`MaxStringSize`). |
| **Sex 11/12** | Front: login, busca, ficha e tela de documentos com arrastar arquivo e câmera do celular. |
| **Seg 14/12** | Matriz de obrigatórios, cálculo das pendências, painel de conformidade e exportação para Excel. |
| **Ter 15/12** | Infra AWS: AppServer REST dedicado, Nginx, HTTPS e Security Groups. **Homologação com a Renata.** |
| **Qua 16/12** | Correções da homologação, **aprovação da Marielma**, go-live e treinamento de 1 hora do DP. |

### 7.3 Escopo do MVP (16/12) e fase 2

| Item | MVP 16/12 | Fase 2 |
|---|---|---|
| Login próprio, perfis, filiais por usuário | ✅ | |
| Busca e ficha do funcionário | ✅ | |
| Anexar (arrastar arquivo ou câmera), listar, visualizar, baixar | ✅ | |
| Exclusão lógica com motivo | ✅ | |
| Log de auditoria | ✅ (gravação) | Tela de consulta do log |
| Matriz de obrigatórios e painel de pendências | ✅ | |
| Exportação para Excel das pendências | ✅ | |
| Cadastro de usuários e perfis pela tela | ✅ (básico) | Tela completa de permissões |
| E-mail semanal de pendências e vencimentos | | ✅ |
| Confirmação em duas etapas | | ✅ |
| Migração dos arquivos para S3 | | ✅ |
| Vínculo com o Banco de Conhecimento do Protheus | | ✅ (se o DP quiser) |
| Digitalização do acervo em papel | | Força-tarefa do DP |

### 7.4 Condições para cumprir o prazo
- A Renata precisa estar disponível para validar a matriz de documentos até **10/12** e para homologar em **15/12**.
- O acesso à AWS (criar instância ou porta, Security Group, DNS e certificado) precisa estar liberado até **14/12**.
- **Escopo congelado:** qualquer pedido novo vai para a fase 2.

---

## 8. Custos de infraestrutura (sem o custo de desenvolvimento)

| Item | Estimativa |
|---|---|
| AppServer REST dedicado | Sem custo de software. Roda no servidor atual ou em uma instância pequena. |
| Nginx (proxy + Angular) | Uma instância EC2 pequena, ou o mesmo servidor com Security Group ajustado. Custo baixo. |
| Certificado TLS | Gratuito (Let's Encrypt) ou o certificado que a empresa já tem |
| Disco para documentos | Cerca de 10 GB no início, com custo irrelevante. Mais os *snapshots* de backup. |
| Licença TOTVS do usuário técnico | **A confirmar com a TOTVS** (seção 3.3) |
| Domínio / DNS | Subdomínio da empresa (ex.: `portal.<dominio>`) |

Os valores exatos devem ser simulados na Calculadora de Preços da AWS com o tipo de instância escolhido.

---

## 9. Matriz de riscos

| # | Risco | Prob. | Impacto | Mitigação |
|---|---|---|---|---|
| R1 | Prazo de 7 dias com um só desenvolvedor | Alta | Alto | Escopo congelado, cortes já definidos (7.3), homologação no dia 15 |
| R2 | Modelo de licença com usuário técnico não aceito pelo contrato TOTVS | Média | Alto | Consultar a TOTVS esta semana. Plano B: licenças nomeadas só para quem anexa. |
| R3 | Exposição na internet e ataque ao login | Média | Alto | Nginx com limite de requisições, bloqueio por tentativas, REST isolado, HTTPS, 2FA na fase 2 |
| R4 | Arquivos grandes travando o REST | Média | Médio | Compressão no front, limite de 10 MB, `MaxStringSize`, teste no dia 10/12 |
| R5 | Matriz de obrigatórios não validada a tempo | Média | Médio | Subir com a lista sugerida (6.1) e ajustar pela tela depois |
| R6 | Baixa adesão do DP | Baixa | Alto | Tela simples, câmera do celular, regra de processo na admissão |
| R7 | Perda de arquivos | Baixa | Alto | *Snapshot* diário do EBS. S3 com versionamento na fase 2. |
| R8 | Vazamento de dados sensíveis | Baixa | Alto | Perfis por tipo de documento, log de auditoria, CPF mascarado |

---

## 10. Recomendação e decisões pendentes

**Recomendação:** aprovar o projeto com o **escopo do MVP da seção 7.3** e go-live em **16/12/2026**. A fase 2 seria planejada para janeiro de 2027.

**Decisões necessárias:**

| # | Decisão | Responsável | Até |
|---|---|---|---|
| D1 | Aprovar o escopo do MVP e o congelamento | Marielma | 08/12 |
| D2 | Validar a matriz de documentos obrigatórios por função | Renata | 10/12 |
| D3 | Definir o prazo de tolerância para novos admitidos (ex.: 15 dias) | Renata | 10/12 |
| D4 | Confirmar com a TOTVS o modelo de licença do usuário técnico | Thiago / TI | 11/12 |
| D5 | Liberar na AWS a instância ou porta, o DNS e o certificado | TI / infraestrutura | 14/12 |
| D6 | Definir a política de retenção de documentos | Jurídico / DPO | Fase 2 |
| D7 | Definir quem recebe o perfil de documentos sensíveis | Renata / Marielma | 14/12 |

---

**Aprovação**

| Papel | Nome | Data | Assinatura |
|---|---|---|---|
| Desenvolvedor | Thiago Sales | | |
| Validação | Renata | | |
| Aprovação | Marielma | | |
