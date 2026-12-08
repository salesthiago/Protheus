# Databricks notebook source
# MAGIC %md
# MAGIC # Usuarios e licencas - carga rapida (bronze + gold)
# MAGIC Notebook separado da carga geral: le so os endpoints de usuarios da API `APIBI` e recria as views de usuarios.
# MAGIC Pode rodar sozinho, quantas vezes quiser (ex.: job diario), sem esperar a carga pesada do Protheus.
# MAGIC
# MAGIC | Bronze (`<catalogo>.bronze`) | Endpoint | Origem no Protheus |
# MAGIC |---|---|---|
# MAGIC | `usr_colunas` | `/bi/usuarios/colunas` | colunas de SYS_USR, SYS_USR_MODULE e TOTVS_AUDIT (diagnostico) |
# MAGIC | `usr_usuarios` | `/bi/usuarios/cadastro` | SYS_USR + ultimo registro na TOTVS_AUDIT |
# MAGIC | `usr_modulos` | `/bi/usuarios/modulos` | SYS_USR_MODULE |
# MAGIC | `usr_acessos` | `/bi/usuarios/acessos` | TOTVS_AUDIT agregado por usuario, dia e hora |
# MAGIC
# MAGIC Gold (`<catalogo>.gold`): `vw_usr_modulos`, `vw_usr_acessos`, `vw_usr_usuarios` (usadas pelo Dashboard_Usuarios).
# MAGIC
# MAGIC Usa os mesmos secrets do `01_bronze_protheus` (scope `protheus`). Nao tem filial: usuario e licenca valem para o grupo todo.
# MAGIC **Acesso** = existir registro do usuario na TOTVS_AUDIT naquele dia/hora.
# MAGIC **Pico na mesma hora** = maximo de usuarios distintos com registro na mesma hora: aproxima o uso simultaneo
# MAGIC (o numero exato de conexoes simultaneas fica no License Server / monitor do AppServer).

# COMMAND ----------

import time
import requests
from datetime import datetime, timezone
from pyspark.sql import functions as F
from pyspark.sql.types import StructType, StructField, StringType

BASE_URL  = "http://177.136.201.210:8086/rest/APIBI"
USER      = dbutils.secrets.get("protheus", "api_user")
PASSWORD  = dbutils.secrets.get("protheus", "api_password")
PAGE_SIZE = 5000

CATALOGO = "quebec"
B = f"{CATALOGO}.bronze"
G = f"{CATALOGO}.gold"
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {B}")
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {G}")

# historico de acesso: a API usa 24 meses por padrao; para uma carga mais leve, informe AAAAMMDD (ex.: "20251101")
ACESSOS_DESDE = None

# COMMAND ----------

class ProtheusAPI:
    """Cliente da API BI: autenticacao Basic, nova tentativa em erro 5xx e paginacao."""

    def __init__(self, base_url, user, password):
        self.base = base_url.rstrip("/")
        self.s = requests.Session()
        self.s.auth = (user, password)
        self.s.headers.update({"Accept": "application/json"})

    def get(self, path, params=None, tentativas=5):
        for i in range(tentativas):
            r = self.s.get(f"{self.base}{path}", params=params, timeout=600)
            # 5xx e o 403 "Usuario sem acesso a empresa/filial" sao intermitentes no REST do Protheus
            transitorio = r.status_code >= 500 or (r.status_code == 403 and "empresa" in r.text.lower())
            if transitorio and i < tentativas - 1:
                time.sleep(5 * (i + 1))
                continue
            if not r.ok:
                raise RuntimeError(f"GET {path} -> {r.status_code}: {r.text[:500]}")
            return r.json()

    def get_all(self, path, params=None, page_size=PAGE_SIZE):
        params = dict(params or {})
        itens, page = [], 1
        while True:
            params.update({"page": page, "pageSize": page_size})
            resp = self.get(path, params)
            itens.extend(resp.get("items", []))
            if not resp.get("hasNext"):
                return itens
            page += 1


api = ProtheusAPI(BASE_URL, USER, PASSWORD)


def _txt(v):
    """Valor do JSON -> texto (numero inteiro sem '.0'); None continua None."""
    if v is None:
        return None
    if isinstance(v, float) and v.is_integer():
        return str(int(v))
    return str(v)


def _df_texto(itens):
    """Lista de dicts -> DataFrame com todas as colunas texto, sem pandas.
    As views do gold ja fazem trim/cast; texto evita erro de inferencia (coluna vazia, int x float)."""
    cols = list(dict.fromkeys(k for i in itens for k in i))
    esquema = StructType([StructField(c, StringType(), True) for c in cols])
    return spark.createDataFrame([tuple(_txt(i.get(c)) for c in cols) for i in itens], esquema)


def gravar_bronze(tabela, path, params=None):
    """Le o endpoint e grava (overwrite) em <bronze>.<tabela> com colunas de controle."""
    itens = api.get_all(path, params)
    if not itens:
        print(f"{tabela}: 0 linhas (nada gravado)")
        return 0
    df = _df_texto(itens)
    df = (df.withColumn("_endpoint", F.lit(path))
            .withColumn("_params", F.lit(str(params or {})))
            .withColumn("_ingestao", F.lit(datetime.now(timezone.utc))))
    (df.write.format("delta").mode("overwrite").option("overwriteSchema", "true").saveAsTable(f"{B}.{tabela}"))
    print(f"{tabela}: {len(itens)} linhas")
    return len(itens)

# COMMAND ----------

# MAGIC %md
# MAGIC ## Bronze

# COMMAND ----------

CARGAS = [
    ("usr_colunas",  "/bi/usuarios/colunas",  None),
    ("usr_usuarios", "/bi/usuarios/cadastro", None),
    ("usr_modulos",  "/bi/usuarios/modulos",  None),
    ("usr_acessos",  "/bi/usuarios/acessos",  {"desde": ACESSOS_DESDE} if ACESSOS_DESDE else None),
]

carga = []
for tabela, path, params in CARGAS:
    t0 = time.time()
    try:
        carga.append((tabela, gravar_bronze(tabela, path, params), round(time.time() - t0, 1), "ok"))
    except Exception as e:
        carga.append((tabela, 0, round(time.time() - t0, 1), str(e)[:300]))

display(spark.createDataFrame(carga, "tabela string, linhas long, segundos double, status string"))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Gold

# COMMAND ----------

# Numero do modulo (USR_MODULO) -> nome. Codigos padrao do Protheus; os que nao estao aqui aparecem como "Modulo NN".
MODULOS = {
    1: "SIGAATF - Ativo Fixo", 2: "SIGACOM - Compras", 3: "SIGACON - Contabilidade", 4: "SIGAEST - Estoque/Custos",
    5: "SIGAFAT - Faturamento", 6: "SIGAFIN - Financeiro", 7: "SIGAGPE - Gestão de Pessoal",
    8: "SIGAFAS - Faturamento de Serviços", 9: "SIGAFIS - Livros Fiscais", 10: "SIGAPCP - Planejamento da Produção",
    11: "SIGAVEI - Veículos", 12: "SIGALOJA - Controle de Lojas", 13: "SIGATMK - Call Center", 14: "SIGAOFI - Oficina",
    15: "SIGARPM - Gerador de Relatórios", 16: "SIGAPON - Ponto Eletrônico", 17: "SIGAEIC - Importação",
    18: "SIGATCF - Terminal do Funcionário", 19: "SIGAMNT - Manutenção de Ativos", 20: "SIGARSP - Recrutamento e Seleção",
    21: "SIGAQIE - Inspeção de Entradas", 22: "SIGAQMT - Metrologia", 23: "SIGAFRT - Front Loja",
    24: "SIGAQDO - Controle de Documentos", 25: "SIGAQIP - Inspeção de Processos", 26: "SIGATRM - Treinamento",
    28: "SIGATEC - Gestão de Serviços", 29: "SIGAEEC - Exportação", 33: "SIGAPLS - Planos de Saúde",
    34: "SIGACTB - Contabilidade Gerencial", 35: "SIGAMDT - Medicina e Segurança do Trabalho",
    36: "SIGAQNC - Não Conformidades", 39: "SIGAOMS - Gestão de Distribuição", 40: "SIGACSA - Cargos e Salários",
    42: "SIGAWMS - Gestão de Armazenagem", 43: "SIGATMS - Gestão de Transportes", 44: "SIGAPMS - Gestão de Projetos",
    46: "SIGAACD - Coleta de Dados", 53: "SIGAAPD - Avaliação de Desempenho", 56: "SIGASGA - Gestão Ambiental",
    57: "SIGAPCO - Planejamento Orçamentário", 69: "SIGAGCT - Gestão de Contratos", 76: "SIGAJURI - Jurídico",
    78: "SIGAGFE - Gestão de Frete Embarcador", 84: "SIGATAF - TOTVS Automação Fiscal", 97: "SIGAESP - Específicos",
    99: "SIGACFG - Configurador",
}


def MOD(c):
    """Codigo do modulo -> nome. Texto nao numerico (ex.: 'SIGAFIN') fica como veio; vazio vira NULL."""
    casos = " ".join(f"WHEN {k} THEN '{v}'" for k, v in MODULOS.items())
    return (f"CASE WHEN nullif(trim({c}), '') IS NULL THEN NULL "
            f"WHEN try_cast(trim({c}) AS INT) IS NULL THEN upper(trim({c})) "
            f"ELSE CASE try_cast(trim({c}) AS INT) {casos} "
            f"ELSE concat('Módulo ', lpad(trim({c}), 2, '0')) END END")


def TS(c):
    """ADT_DATA (AAAAMMDDHHMMSS, com ou sem separadores) -> TIMESTAMP."""
    return f"try_to_timestamp(left(regexp_replace({c}, '[^0-9]', ''), 14), 'yyyyMMddHHmmss')"


def COL(tabela, coluna, sem="CAST(NULL AS STRING)"):
    """A coluna, se ela existe na bronze; senao `sem` (o campo nao existe no ambiente e a API devolveu vazio)."""
    try:
        existe = coluna.upper() in (c.upper() for c in spark.table(f"{B}.{tabela}").columns)
    except Exception:
        existe = False
    return coluna if existe else sem


_mod_acesso = "a.MODULO" if COL("usr_acessos", "MODULO") == "MODULO" else "CAST(NULL AS STRING)"

VIEWS = {}

# liberado: a flag USR_ACESSO, quando existe; sem ela, toda linha da SYS_USR_MODULE conta como liberada
VIEWS["vw_usr_modulos"] = f"""
SELECT trim(ID) AS usuario_id, try_cast(trim(MODULO) AS INT) AS cod_modulo, {MOD('MODULO')} AS modulo,
       upper(coalesce(nullif(trim({COL('usr_modulos', 'ACESSO')}), ''), 'T')) NOT IN ('F', 'N', '0', '2') AS liberado,
       nullif(trim({COL('usr_modulos', 'NIVEL')}), '') AS nivel, nullif(trim({COL('usr_modulos', 'MENU')}), '') AS menu
FROM {B}.usr_modulos WHERE nullif(trim(MODULO), '') IS NOT NULL
"""

VIEWS["vw_usr_acessos"] = f"""
SELECT trim(a.ID) AS usuario_id, u.NOME AS nome, u.LOGIN AS login,
       to_date(a.DIA, 'yyyyMMdd') AS dia, date_trunc('MONTH', to_date(a.DIA, 'yyyyMMdd')) AS mes,
       try_cast(a.HORA AS INT) AS hora, {MOD(_mod_acesso)} AS modulo, CAST(a.N AS BIGINT) AS eventos,
       {TS('a.PRI')} AS primeiro_registro, {TS('a.ULT')} AS ultimo_registro
FROM {B}.usr_acessos a
LEFT JOIN {B}.usr_usuarios u ON trim(u.ID) = trim(a.ID)
WHERE to_date(a.DIA, 'yyyyMMdd') IS NOT NULL
"""

VIEWS["vw_usr_usuarios"] = f"""
WITH m AS (SELECT usuario_id, concat_ws(', ', array_sort(collect_set(modulo))) AS modulos_liberados,
                  count(DISTINCT modulo) AS qtd_modulos_liberados
           FROM {G}.vw_usr_modulos WHERE liberado GROUP BY 1),
a AS (SELECT usuario_id, count(DISTINCT dia) AS dias_acesso_90d,
             concat_ws(', ', array_sort(collect_set(modulo))) AS modulos_usados_90d
      FROM {G}.vw_usr_acessos WHERE dia >= date_sub(current_date(), 90) GROUP BY 1),
u AS (SELECT trim(ID) AS usuario_id, trim(LOGIN) AS login, trim(NOME) AS nome,
             nullif(trim({COL('usr_usuarios', 'EMAIL')}), '') AS email,
             coalesce(trim({COL('usr_usuarios', 'BLOQ')}) = '1', false) AS bloqueado,
             nullif(trim({COL('usr_usuarios', 'DEPTO')}), '') AS departamento,
             nullif(trim({COL('usr_usuarios', 'CARGO')}), '') AS cargo,
             {TS(COL('usr_usuarios', 'ULT'))} AS ultimo_acesso
      FROM {B}.usr_usuarios)
SELECT u.*, CASE WHEN u.bloqueado THEN 'Bloqueado' ELSE 'Ativo' END AS situacao,
       datediff(current_date(), CAST(u.ultimo_acesso AS DATE)) AS dias_sem_acesso,
       CASE WHEN u.bloqueado THEN '7. Bloqueado'
            WHEN u.ultimo_acesso IS NULL THEN '6. Nunca acessou'
            WHEN datediff(current_date(), CAST(u.ultimo_acesso AS DATE)) <= 7 THEN '1. Até 7 dias'
            WHEN datediff(current_date(), CAST(u.ultimo_acesso AS DATE)) <= 30 THEN '2. 8 a 30 dias'
            WHEN datediff(current_date(), CAST(u.ultimo_acesso AS DATE)) <= 60 THEN '3. 31 a 60 dias'
            WHEN datediff(current_date(), CAST(u.ultimo_acesso AS DATE)) <= 90 THEN '4. 61 a 90 dias'
            ELSE '5. Mais de 90 dias' END AS faixa_ultimo_acesso,
       NOT u.bloqueado AND (u.ultimo_acesso IS NULL
                            OR datediff(current_date(), CAST(u.ultimo_acesso AS DATE)) > 30) AS sem_acesso_30d,
       coalesce(m.modulos_liberados, 'Sem módulo na SYS_USR_MODULE') AS modulos_liberados,
       coalesce(m.qtd_modulos_liberados, 0) AS qtd_modulos_liberados,
       coalesce(a.dias_acesso_90d, 0) AS dias_acesso_90d, nullif(a.modulos_usados_90d, '') AS modulos_usados_90d
FROM u LEFT JOIN m ON m.usuario_id = u.usuario_id LEFT JOIN a ON a.usuario_id = u.usuario_id
"""

# a ordem importa: vw_usr_usuarios usa as outras duas
resultado = []
for nome, sql in VIEWS.items():
    try:
        spark.sql(f"CREATE OR REPLACE VIEW {G}.{nome} AS {sql}")
        resultado.append((nome, spark.sql(f"SELECT count(*) AS n FROM {G}.{nome}").first().n, "ok"))
    except Exception as e:
        resultado.append((nome, 0, str(e).split("\n")[0][:300]))

display(spark.createDataFrame(resultado, "view string, linhas long, status string"))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Conferencia
# MAGIC Falha aqui de proposito se alguma carga ou view deu erro, para o job ficar vermelho em vez de "passar" sem dados.

# COMMAND ----------

erros = [f"bronze {t}: {s}" for t, _, _, s in carga if s != "ok"] + [f"gold {v}: {s}" for v, _, s in resultado if s != "ok"]
if erros:
    raise RuntimeError("Usuarios com erro:\n" + "\n".join(erros))

display(spark.sql(f"""
SELECT situacao, faixa_ultimo_acesso, count(*) AS usuarios
FROM {G}.vw_usr_usuarios GROUP BY 1, 2 ORDER BY 2
"""))
display(spark.sql(f"""
SELECT hora, count(DISTINCT usuario_id) AS usuarios, sum(eventos) AS registros
FROM {G}.vw_usr_acessos GROUP BY 1 ORDER BY 1
"""))
