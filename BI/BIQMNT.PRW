#include 'protheus.ch'

/*/{Protheus.doc} BIQMNT
Consultas do BI - 8. Manutencao de frota / SIGAMNT (MNT).
Bens, OS, insumos, combustivel, hodometro, pecas, precos, abastecimentos por bem,
solicitacoes de servico (TQB) e compras das pecas das OS (SC1 -> SC7 -> SD1).
Chamado por APIBI.PRW. Retorna {cSql, cOrdem} ou uma string com a mensagem de erro.

@author Thiago Sales - Quebec Ambiental
@since 2026-11-11
/*/

// Codigos do ambiente de origem - conferir nesta empresa antes de usar
#define BI_CC_FROTA  "'3001', '3002', '1010', '3'"   // centros de custo da frota (MNT04)
#define BI_GRP_COMB  "'4009'"                         // grupo de produto do combustivel
#define BI_GRP_PECA  "'40%'"                          // grupos de pecas (MNT09), exceto combustivel

User Function BIQMNT(cId, oPar)

	Do Case
	Case cId == "MNT01" ; Return qMNT01(oPar)
	Case cId == "MNT02" ; Return qMNT02(oPar)
	Case cId == "MNT03" ; Return qMNT03(oPar)
	Case cId == "MNT04" ; Return qMNT04(oPar)
	Case cId == "MNT05" ; Return qMNT05(oPar)
	Case cId == "MNT06" ; Return qMNT06(oPar)
	Case cId == "MNT07" ; Return qMNT07(oPar)
	Case cId == "MNT08" ; Return qMNT08(oPar)
	Case cId == "MNT09" ; Return qMNT09(oPar)
	Case cId == "MNT10" ; Return qMNT10(oPar)
	Case cId == "MNT11" ; Return qMNT11(oPar)
	Case cId == "MNT12" ; Return qMNT12(oPar)
	EndCase

Return Nil

Static Function xT(cAlias)
Return RetSqlName(cAlias)

Static Function xQ(cVal)
Return "'" + cVal + "'"

// MNT01 - bens / veiculos (ST9), com modelo (TQR), fabricante (ST7), ano e dados de compra (para TCO)
Static Function qMNT01(oPar)
	Local cQ   := ""
	Local cMod := "CAST(NULL AS VARCHAR(40))"
	Local cFab := "CAST(NULL AS VARCHAR(40))"

	If U_BIHASCOL(xT("TQR"), "TQR_DESMOD") .And. U_BIHASCOL(xT("ST9"), "T9_TIPMOD")
		cMod := "(SELECT MAX(TRIM(M.TQR_DESMOD)) FROM " + xT("TQR") + " M WHERE M.D_E_L_E_T_ = ' ' AND M.TQR_TIPMOD = B.T9_TIPMOD)"
	EndIf
	If U_BIHASCOL(xT("ST7"), "T7_NOME") .And. U_BIHASCOL(xT("ST9"), "T9_FABRICA")
		cFab := "(SELECT MAX(TRIM(X.T7_NOME)) FROM " + xT("ST7") + " X WHERE X.D_E_L_E_T_ = ' ' AND X.T7_FABRICA = B.T9_FABRICA)"
	EndIf

	cQ += "SELECT TRIM(B.T9_CODBEM) COD, TRIM(B.T9_NOME) NOME, TRIM(B.T9_PLACA) PLACA, TRIM(B.T9_CODFAMI) FAM, "
	cQ += "(SELECT MAX(TRIM(F.T6_NOME)) FROM " + xT("ST6") + " F WHERE F.D_E_L_E_T_ = ' ' AND F.T6_CODFAMI = B.T9_CODFAMI) FAMD, "
	cQ += "TRIM(B.T9_CCUSTO) CC, TRIM(B.T9_SITBEM) SIT, "
	cQ += U_BICOL("ST9", "T9_TIPMOD", "TRIM(B.T9_TIPMOD)") + " MODELO, " + cMod + " MODD, "
	cQ += U_BICOL("ST9", "T9_FABRICA", "TRIM(B.T9_FABRICA)") + " FABR, " + cFab + " FABRD, "
	cQ += U_BICOL("ST9", "T9_ANOFAB", "CAST(B.T9_ANOFAB AS VARCHAR(10))") + " ANOFAB, "
	cQ += U_BICOL("ST9", "T9_DTCOMPR", "TRIM(B.T9_DTCOMPR)") + " DTCOMPRA, "
	cQ += U_BICOL("ST9", "T9_VALCPA", "B.T9_VALCPA") + " VALCOMPRA "
	cQ += "FROM " + xT("ST9") + " B WHERE B.D_E_L_E_T_ = ' '"

Return {cQ, "B.T9_CODBEM, B.R_E_C_N_O_"}

// MNT02 - ordens de servico (STJ) com custo de pecas, terceiros, mao de obra propria e horas
// Custos so dos insumos REALIZADOS (TL_SEQRELA <> '0'); os previstos ficam de fora para nao contar duas vezes.
// PLANO '000000' = OS corretiva (sem plano de manutencao); demais = preventiva.
// Datas/horas: abertura (DTORIGI/HRDIGIT), manutencao real (DTMRINI/HOMRINI -> DTMRFIM/HOMRFIM)
// e parada real do bem (DTPRINI/HOPRINI -> DTPRFIM/HOPRFIM, gravada pelo PE MNTA4204).
Static Function qMNT02(oPar)
	Local cQ    := ""
	Local cTMan := "CAST(NULL AS VARCHAR(40))"

	// nome do tipo de manutencao (STE), se a tabela existir no ambiente
	If U_BIHASCOL(xT("STE"), "TE_NOME")
		cTMan := "(SELECT MAX(TRIM(E.TE_NOME)) FROM " + xT("STE") + " E WHERE E.D_E_L_E_T_ = ' ' AND E.TE_TIPOMAN = S.T4_TIPOMAN)"
	EndIf

	cQ += "SELECT TRIM(J.TJ_FILIAL) FIL, TRIM(J.TJ_ORDEM) OS, TRIM(J.TJ_CODBEM) BEM, TRIM(J.TJ_SERVICO) SERV, TRIM(S.T4_NOME) SERVD, TRIM(S.T4_TIPOMAN) TMAN, "
	cQ += cTMan + " TMAND, TRIM(J.TJ_PLANO) PLANO, TRIM(J.TJ_SITUACA) SITUACA, "
	cQ += "TRIM(J.TJ_DTORIGI) ABE, " + U_BICOL("STJ", "TJ_HRDIGIT", "TRIM(J.TJ_HRDIGIT)") + " HABE, "
	cQ += "TRIM(J.TJ_DTMRINI) INI, " + U_BICOL("STJ", "TJ_HOMRINI", "TRIM(J.TJ_HOMRINI)") + " HINI, "
	cQ += "TRIM(J.TJ_DTMRFIM) FIM, " + U_BICOL("STJ", "TJ_HOMRFIM", "TRIM(J.TJ_HOMRFIM)") + " HFIM, "
	cQ += U_BICOL("STJ", "TJ_DTPRINI", "TRIM(J.TJ_DTPRINI)") + " PINI, " + U_BICOL("STJ", "TJ_HOPRINI", "TRIM(J.TJ_HOPRINI)") + " HPINI, "
	cQ += U_BICOL("STJ", "TJ_DTPRFIM", "TRIM(J.TJ_DTPRFIM)") + " PFIM, " + U_BICOL("STJ", "TJ_HOPRFIM", "TRIM(J.TJ_HOPRFIM)") + " HPFIM, "
	cQ += "TRIM(J.TJ_TERMINO) TERM, TRIM(J.TJ_CCUSTO) CC, "
	cQ += "ISNULL(L.P, 0) P, ISNULL(L.TR, 0) TR, ISNULL(L.MO, 0) MO, ISNULL(L.H, 0) H, CAST(CAST(J.TJ_OBSERVA AS VARBINARY(200)) AS VARCHAR(200)) OBS "
	cQ += "FROM " + xT("STJ") + " J "
	cQ += "LEFT JOIN " + xT("ST4") + " S ON S.D_E_L_E_T_ = ' ' AND S.T4_SERVICO = J.TJ_SERVICO "
	cQ += "LEFT JOIN (SELECT TL_FILIAL, TL_ORDEM, "
	cQ += "                  SUM(CASE WHEN TRIM(TL_TIPOREG) = 'P' THEN TL_CUSTO ELSE 0 END) P, "
	cQ += "                  SUM(CASE WHEN TRIM(TL_TIPOREG) = 'T' THEN TL_CUSTO ELSE 0 END) TR, "
	cQ += "                  SUM(CASE WHEN TRIM(TL_TIPOREG) IN ('M', 'E') THEN TL_CUSTO ELSE 0 END) MO, "
	cQ += "                  SUM(CASE WHEN TRIM(TL_TIPOREG) = 'M' AND TRIM(TL_UNIDADE) = 'H' THEN TL_QUANTID ELSE 0 END) H "
	cQ += "             FROM " + xT("STL") + " WHERE D_E_L_E_T_ = ' ' AND TL_SEQRELA <> '0' GROUP BY TL_FILIAL, TL_ORDEM) L "
	cQ += "  ON L.TL_FILIAL = J.TJ_FILIAL AND L.TL_ORDEM = J.TJ_ORDEM "
	cQ += "WHERE J.D_E_L_E_T_ = ' ' AND (J.TJ_DTORIGI >= " + xQ(oPar["desde"]) + " OR J.TJ_TERMINO <> 'S') "
	cQ += "AND J.TJ_DTORIGI <= CONVERT(VARCHAR(8), GETDATE(), 112)"

Return {cQ, "J.TJ_FILIAL, J.TJ_ORDEM, J.R_E_C_N_O_"}

// MNT03 - insumos das OS por grupo de produto
Static Function qMNT03(oPar)
	Local cQ := ""

	cQ += "SELECT TRIM(L.TL_FILIAL) FIL, TRIM(L.TL_ORDEM) OS, TRIM(P.B1_GRUPO) GRP, MAX(TRIM(G.BM_DESC)) GRPD, SUM(L.TL_CUSTO) V, SUM(L.TL_QUANTID) Q "
	cQ += "FROM " + xT("STL") + " L "
	cQ += "JOIN " + xT("STJ") + " J ON J.D_E_L_E_T_ = ' ' AND J.TJ_FILIAL = L.TL_FILIAL AND J.TJ_ORDEM = L.TL_ORDEM "
	cQ += "LEFT JOIN " + xT("SB1") + " P ON P.D_E_L_E_T_ = ' ' AND P.B1_COD = L.TL_CODIGO "
	cQ += "LEFT JOIN " + xT("SBM") + " G ON G.D_E_L_E_T_ = ' ' AND G.BM_GRUPO = P.B1_GRUPO "
	cQ += "WHERE L.D_E_L_E_T_ = ' ' AND TRIM(L.TL_TIPOREG) = 'P' AND L.TL_SEQRELA <> '0' AND J.TJ_DTORIGI >= " + xQ(oPar["desde"]) + " "
	cQ += "GROUP BY TRIM(L.TL_FILIAL), TRIM(L.TL_ORDEM), TRIM(P.B1_GRUPO)"

Return {cQ, "1, 2, 3"}

// MNT04 - compras dos CC de frota
Static Function qMNT04(oPar)
	Local cQ := ""

	cQ += "SELECT SUBSTRING(D.D1_DTDIGIT, 1, 6) YM, TRIM(D.D1_CC) CC, TRIM(P.B1_GRUPO) GRP, MAX(TRIM(G.BM_DESC)) GRPD, TRIM(D.D1_FORNECE) FORN, "
	cQ += "MAX(TRIM(A.A2_NOME)) FORND, SUM(D.D1_TOTAL) V, COUNT(*) N, SUM(CASE WHEN TRIM(D.D1_ORDEM) <> '' THEN D.D1_TOTAL ELSE 0 END) VO "
	cQ += "FROM " + xT("SD1") + " D "
	cQ += "LEFT JOIN " + xT("SB1") + " P ON P.D_E_L_E_T_ = ' ' AND P.B1_COD = D.D1_COD "
	cQ += "LEFT JOIN " + xT("SBM") + " G ON G.D_E_L_E_T_ = ' ' AND G.BM_GRUPO = P.B1_GRUPO "
	cQ += "LEFT JOIN " + xT("SA2") + " A ON A.D_E_L_E_T_ = ' ' AND A.A2_COD = D.D1_FORNECE AND A.A2_LOJA = D.D1_LOJA "
	cQ += "WHERE D.D_E_L_E_T_ = ' ' AND D.D1_TIPO = 'N' AND D.D1_DTDIGIT >= " + xQ(oPar["desde"]) + " "
	cQ += "AND TRIM(D.D1_CC) IN (" + BI_CC_FROTA + ") "
	cQ += "GROUP BY SUBSTRING(D.D1_DTDIGIT, 1, 6), TRIM(D.D1_CC), TRIM(P.B1_GRUPO), TRIM(D.D1_FORNECE)"

Return {cQ, "1, 2, 3, 5"}

// MNT05 - combustivel comprado (SD1, unidade litro)
Static Function qMNT05(oPar)
	Local cQ := ""

	cQ += "SELECT SUBSTRING(D.D1_DTDIGIT, 1, 6) YM, TRIM(D.D1_CC) CC, TRIM(P.B1_DESC) PROD, SUM(D.D1_QUANT) L, SUM(D.D1_TOTAL) V "
	cQ += "FROM " + xT("SD1") + " D JOIN " + xT("SB1") + " P ON P.D_E_L_E_T_ = ' ' AND P.B1_COD = D.D1_COD "
	cQ += "WHERE D.D_E_L_E_T_ = ' ' AND D.D1_TIPO = 'N' AND D.D1_DTDIGIT >= " + xQ(oPar["desde"]) + " "
	cQ += "AND TRIM(P.B1_GRUPO) IN (" + BI_GRP_COMB + ") AND TRIM(D.D1_UM) = 'L' "
	cQ += "GROUP BY SUBSTRING(D.D1_DTDIGIT, 1, 6), TRIM(D.D1_CC), TRIM(P.B1_DESC)"

Return {cQ, "1, 2, 3"}

// MNT06 - combustivel requisitado do estoque (SD3)
Static Function qMNT06(oPar)
	Local cQ := ""

	cQ += "SELECT SUBSTRING(D.D3_EMISSAO, 1, 6) YM, TRIM(D.D3_CC) CC, TRIM(P.B1_DESC) PROD, "
	cQ += "SUM(CASE WHEN D.D3_TM > '500' THEN D.D3_QUANT ELSE -D.D3_QUANT END) L, "
	cQ += "SUM(CASE WHEN D.D3_TM > '500' THEN D.D3_CUSTO1 ELSE -D.D3_CUSTO1 END) V "
	cQ += "FROM " + xT("SD3") + " D JOIN " + xT("SB1") + " P ON P.D_E_L_E_T_ = ' ' AND P.B1_COD = D.D3_COD "
	cQ += "WHERE D.D_E_L_E_T_ = ' ' AND D.D3_EMISSAO >= " + xQ(oPar["desde"]) + " "
	cQ += "AND TRIM(P.B1_GRUPO) IN (" + BI_GRP_COMB + ") AND D.D3_ESTORNO <> 'S' AND TRIM(D.D3_CC) <> '' "
	cQ += "GROUP BY SUBSTRING(D.D3_EMISSAO, 1, 6), TRIM(D.D3_CC), TRIM(P.B1_DESC)"

Return {cQ, "1, 2, 3"}

// MNT07 - hodometro por bem/mes
// KM = soma das diferencas entre leituras consecutivas do bem (inclusive a que cruza a virada do mes),
// ignorando diferencas negativas (troca/virada de contador). MX/MN mantidos por compatibilidade.
Static Function qMNT07(oPar)
	Local cQ := ""

	cQ += "SELECT FILIAL, BEM, YM, MAX(POS) MX, MIN(POS) MN, COUNT(*) N, "
	cQ += "SUM(CASE WHEN DIF > 0 THEN DIF ELSE 0 END) KM "
	cQ += "FROM (SELECT TRIM(TP_FILIAL) FILIAL, TRIM(TP_CODBEM) BEM, SUBSTRING(TP_DTLEITU, 1, 6) YM, TP_POSCONT POS, "
	cQ += "             TP_POSCONT - LAG(TP_POSCONT) OVER (PARTITION BY TRIM(TP_CODBEM) "
	cQ += "                                             ORDER BY TP_DTLEITU, TP_HORA, R_E_C_N_O_) DIF "
	cQ += "        FROM " + xT("STP") + " WHERE D_E_L_E_T_ = ' ' AND TP_DTLEITU >= " + xQ(oPar["desde"]) + " AND TP_POSCONT > 0) T "
	cQ += "GROUP BY FILIAL, BEM, YM"

Return {cQ, "1, 2, 3"}

// MNT08 - pecas aplicadas nas OS
Static Function qMNT08(oPar)
	Local cQ := ""

	cQ += "SELECT TRIM(L.TL_FILIAL) FIL, TRIM(L.TL_ORDEM) OS, TRIM(L.TL_CODIGO) PROD, MAX(TRIM(P.B1_DESC)) DESCR, MAX(TRIM(P.B1_GRUPO)) GRP, MAX(TRIM(G.BM_DESC)) GRPD, "
	cQ += "SUM(L.TL_QUANTID) Q, SUM(L.TL_CUSTO) V "
	cQ += "FROM " + xT("STL") + " L "
	cQ += "JOIN " + xT("STJ") + " J ON J.D_E_L_E_T_ = ' ' AND J.TJ_FILIAL = L.TL_FILIAL AND J.TJ_ORDEM = L.TL_ORDEM "
	cQ += "LEFT JOIN " + xT("SB1") + " P ON P.D_E_L_E_T_ = ' ' AND P.B1_COD = L.TL_CODIGO "
	cQ += "LEFT JOIN " + xT("SBM") + " G ON G.D_E_L_E_T_ = ' ' AND G.BM_GRUPO = P.B1_GRUPO "
	cQ += "WHERE L.D_E_L_E_T_ = ' ' AND TRIM(L.TL_TIPOREG) = 'P' AND L.TL_SEQRELA <> '0' AND J.TJ_DTORIGI >= " + xQ(oPar["desde"]) + " "
	cQ += "GROUP BY TRIM(L.TL_FILIAL), TRIM(L.TL_ORDEM), TRIM(L.TL_CODIGO)"

Return {cQ, "1, 2, 3"}

// MNT09 - precos de referencia de pecas
Static Function qMNT09(oPar)
	Local cQ := ""

	cQ += "SELECT SUBSTRING(D.D1_DTDIGIT, 1, 6) YM, TRIM(D.D1_COD) PROD, MAX(TRIM(P.B1_DESC)) DESCR, MAX(TRIM(P.B1_GRUPO)) GRP, MAX(TRIM(G.BM_DESC)) GRPD, MAX(TRIM(D.D1_UM)) UM, "
	cQ += "TRIM(D.D1_FORNECE) FORN, MAX(TRIM(A.A2_NOME)) FORND, SUM(D.D1_QUANT) Q, SUM(D.D1_TOTAL) V, COUNT(*) N "
	cQ += "FROM " + xT("SD1") + " D "
	cQ += "JOIN " + xT("SB1") + " P ON P.D_E_L_E_T_ = ' ' AND P.B1_COD = D.D1_COD "
	cQ += "LEFT JOIN " + xT("SBM") + " G ON G.D_E_L_E_T_ = ' ' AND G.BM_GRUPO = P.B1_GRUPO "
	cQ += "LEFT JOIN " + xT("SA2") + " A ON A.D_E_L_E_T_ = ' ' AND A.A2_COD = D.D1_FORNECE AND A.A2_LOJA = D.D1_LOJA "
	cQ += "WHERE D.D_E_L_E_T_ = ' ' AND D.D1_TIPO = 'N' AND D.D1_DTDIGIT >= " + xQ(oPar["desde"]) + " "
	cQ += "AND TRIM(P.B1_GRUPO) LIKE " + BI_GRP_PECA + " AND TRIM(P.B1_GRUPO) NOT IN (" + BI_GRP_COMB + ") AND D.D1_QUANT > 0 "
	cQ += "GROUP BY SUBSTRING(D.D1_DTDIGIT, 1, 6), TRIM(D.D1_COD), TRIM(D.D1_FORNECE)"

Return {cQ, "1, 2, 7"}

// MNT10 - abastecimentos por bem (TQN), para o custo de combustivel de cada bem
// Valor: TQN_VALTOT; se vier zerado, quantidade x preco unitario.
Static Function qMNT10(oPar)
	Local cQ := ""

	cQ += "SELECT TRIM(A.TQN_FILIAL) FIL, TRIM(A.TQN_FROTA) BEM, TRIM(A.TQN_DTABAS) DT, TRIM(A.TQN_CCUSTO) CC, "
	cQ += "TRIM(A.TQN_CODCOM) COMB, MAX(TRIM(C.TQM_NOMCOM)) COMBD, COUNT(*) N, SUM(A.TQN_QUANT) L, "
	cQ += "SUM(CASE WHEN A.TQN_VALTOT > 0 THEN A.TQN_VALTOT ELSE A.TQN_QUANT * A.TQN_VALUNI END) V "
	cQ += "FROM " + xT("TQN") + " A "
	cQ += "LEFT JOIN " + xT("TQM") + " C ON C.D_E_L_E_T_ = ' ' AND C.TQM_CODCOM = A.TQN_CODCOM "
	cQ += "WHERE A.D_E_L_E_T_ = ' ' AND A.TQN_DTABAS >= " + xQ(oPar["desde"]) + " "
	cQ += "GROUP BY TRIM(A.TQN_FILIAL), TRIM(A.TQN_FROTA), TRIM(A.TQN_DTABAS), TRIM(A.TQN_CCUSTO), TRIM(A.TQN_CODCOM)"

Return {cQ, "1, 2, 3, 4, 5"}

// MNT11 - solicitacoes de servico (TQB), com o tipo de servico (TQ3) e o inicio da descricao (SYP)
// Status (TQB_SOLUCA): A=Aguardando analise, D=Liberada, T=Tratando, P=Programado, E=Encerrada, C=Cancelada.
// Origem RPC / usuario eopera-app = SS aberta pelo checklist do eOpera (CKList02.prw).
// Traz as abertas desde "desde" e todas as que continuam pendentes.
Static Function qMNT11(oPar)
	Local cQ   := ""
	Local cSrv := "CAST(NULL AS VARCHAR(40))"

	If U_BIHASCOL(xT("TQ3"), "TQ3_NMSERV")
		cSrv := "(SELECT MAX(TRIM(S.TQ3_NMSERV)) FROM " + xT("TQ3") + " S WHERE S.D_E_L_E_T_ = ' ' AND S.TQ3_CDSERV = Q.TQB_CDSERV)"
	EndIf

	cQ += "SELECT TRIM(Q.TQB_FILIAL) FIL, TRIM(Q.TQB_SOLICI) SS, TRIM(Q.TQB_TIPOSS) TIPOSS, TRIM(Q.TQB_CODBEM) BEM, "
	cQ += "TRIM(Q.TQB_CCUSTO) CC, TRIM(Q.TQB_CDSERV) SERV, " + cSrv + " SERVD, TRIM(Q.TQB_PRIORI) PRIORI, "
	cQ += "TRIM(Q.TQB_SOLUCA) STATUS, TRIM(Q.TQB_ORDEM) OS, "
	cQ += "TRIM(Q.TQB_DTABER) ABE, TRIM(Q.TQB_HOABER) HABE, TRIM(Q.TQB_DTFECH) FECH, TRIM(Q.TQB_HOFECH) HFECH, "
	cQ += "TRIM(Q.TQB_USUARI) USUARIO, TRIM(Q.TQB_CDEXEC) EXEC, "
	cQ += U_BICOL("TQB", "TQB_ORIGEM", "TRIM(Q.TQB_ORIGEM)") + " ORIGEM, "
	cQ += U_BICOL("TQB", "TQB_XPLACA", "TRIM(Q.TQB_XPLACA)") + " PLACA, "
	cQ += U_BICOL("TQB", "TQB_XCPF", "TRIM(Q.TQB_XCPF)") + " CPF, "
	cQ += U_BICOL("TQB", "TQB_POSCON", "Q.TQB_POSCON") + " POSCON, "
	// linha do tempo (campos customizados, nao obrigatorios): liberacao, tratamento e programacao
	cQ += U_BICOL("TQB", "TQB_XDTLIB", "TRIM(Q.TQB_XDTLIB)") + " DTLIB, " + U_BICOL("TQB", "TQB_XHRLIB", "TRIM(Q.TQB_XHRLIB)") + " HRLIB, "
	cQ += U_BICOL("TQB", "TQB_XDTTRA", "TRIM(Q.TQB_XDTTRA)") + " DTTRA, " + U_BICOL("TQB", "TQB_XHRTRA", "TRIM(Q.TQB_XHRTRA)") + " HRTRA, "
	cQ += U_BICOL("TQB", "TQB_XDTPRO", "TRIM(Q.TQB_XDTPRO)") + " DTPRO, " + U_BICOL("TQB", "TQB_XHRPRO", "TRIM(Q.TQB_XHRPRO)") + " HRPRO, "
	cQ += U_BICOL("TQB", "TQB_XNOMLI", "TRIM(Q.TQB_XNOMLI)") + " NOMLIB, "
	cQ += "LEFT(REPLACE(ISNULL((SELECT STRING_AGG(CAST(RTRIM(Y.YP_TEXTO) AS VARCHAR(MAX)), '') WITHIN GROUP (ORDER BY Y.YP_SEQ) "
	cQ += "  FROM " + xT("SYP") + " Y WHERE Y.D_E_L_E_T_ = ' ' AND Y.YP_CHAVE = Q.TQB_CODMSS AND Q.TQB_CODMSS <> ' '), ''), "
	cQ += "  '\13\10', ' '), 250) DESCR "
	cQ += "FROM " + xT("TQB") + " Q "
	cQ += "WHERE Q.D_E_L_E_T_ = ' ' AND (Q.TQB_DTABER >= " + xQ(oPar["desde"]) + " OR Q.TQB_SOLUCA IN ('A', 'D', 'T', 'P'))"

Return {cQ, "Q.TQB_FILIAL, Q.TQB_SOLICI, Q.R_E_C_N_O_"}

// MNT12 - compras das pecas das OS: item da SC gerada pela OS (C1_OP = ordem + 'OS001', ver MNTA420A)
// -> pedido (SC7, por C7_NUMSC/C7_ITEMSC) -> entrada da NF (SD1, por D1_PEDIDO/D1_ITEMPC).
// Uma linha por item da SC. Traz as SC emitidas desde "desde" e todas ainda pendentes.
Static Function qMNT12(oPar)
	Local cQ := ""

	cQ += "SELECT TRIM(C1.C1_FILIAL) FIL, LEFT(C1.C1_OP, 6) OS, TRIM(C1.C1_NUM) SC, TRIM(C1.C1_ITEM) ITEM, "
	cQ += "TRIM(C1.C1_PRODUTO) PROD, TRIM(C1.C1_DESCRI) DESCR, TRIM(C1.C1_UM) UM, C1.C1_QUANT QUANT, C1.C1_QUJE QUJE, "
	cQ += "TRIM(C1.C1_EMISSAO) EMISSAO, TRIM(C1.C1_DATPRF) NECESS, TRIM(C1.C1_APROV) APROV, TRIM(C1.C1_RESIDUO) RESIDUO, "
	cQ += "P.PC, P.PEMI, P.PPRV, P.PQ, P.PQJE, P.PBLOQ, P.PRES, P.FORN, P.VALOR, "
	cQ += "N.NFPRI, N.NFULT, N.NFQ "
	cQ += "FROM " + xT("SC1") + " C1 "
	cQ += "OUTER APPLY (SELECT MIN(TRIM(C7.C7_NUM)) PC, MIN(TRIM(C7.C7_EMISSAO)) PEMI, MAX(TRIM(C7.C7_DATPRF)) PPRV, "
	cQ += "                    SUM(C7.C7_QUANT) PQ, SUM(C7.C7_QUJE) PQJE, "
	cQ += "                    MAX(CASE WHEN C7.C7_CONAPRO = 'B' THEN 1 ELSE 0 END) PBLOQ, "
	cQ += "                    MIN(CASE WHEN TRIM(C7.C7_RESIDUO) = 'S' THEN 1 ELSE 0 END) PRES, "
	cQ += "                    MAX(TRIM(A2.A2_NOME)) FORN, SUM(C7.C7_TOTAL) VALOR "
	cQ += "               FROM " + xT("SC7") + " C7 "
	cQ += "               LEFT JOIN " + xT("SA2") + " A2 ON A2.D_E_L_E_T_ = ' ' AND A2.A2_COD = C7.C7_FORNECE AND A2.A2_LOJA = C7.C7_LOJA "
	cQ += "              WHERE C7.D_E_L_E_T_ = ' ' AND C7.C7_FILIAL = C1.C1_FILIAL AND C7.C7_NUMSC = C1.C1_NUM AND C7.C7_ITEMSC = C1.C1_ITEM) P "
	cQ += "OUTER APPLY (SELECT MIN(TRIM(D1.D1_DTDIGIT)) NFPRI, MAX(TRIM(D1.D1_DTDIGIT)) NFULT, SUM(D1.D1_QUANT) NFQ "
	cQ += "               FROM " + xT("SC7") + " C7 "
	cQ += "               JOIN " + xT("SD1") + " D1 ON D1.D_E_L_E_T_ = ' ' AND D1.D1_PEDIDO = C7.C7_NUM AND D1.D1_ITEMPC = C7.C7_ITEM "
	cQ += "                AND D1.D1_FILIAL IN (C7.C7_FILIAL, C7.C7_FILENT) AND D1.D1_FORNECE = C7.C7_FORNECE "
	cQ += "              WHERE C7.D_E_L_E_T_ = ' ' AND C7.C7_FILIAL = C1.C1_FILIAL AND C7.C7_NUMSC = C1.C1_NUM AND C7.C7_ITEMSC = C1.C1_ITEM) N "
	cQ += "WHERE C1.D_E_L_E_T_ = ' ' AND SUBSTRING(C1.C1_OP, 7, 5) = 'OS001' "
	cQ += "AND (C1.C1_EMISSAO >= " + xQ(oPar["desde"]) + " OR (C1.C1_QUJE < C1.C1_QUANT AND TRIM(C1.C1_RESIDUO) = ''))"

Return {cQ, "C1.C1_FILIAL, C1.C1_NUM, C1.C1_ITEM, C1.R_E_C_N_O_"}
