#include 'protheus.ch'
#include 'restful.ch'

//-------------------------------------------------------------------
// Portal Quebec - API do Departamento Pessoal
//
// GET  /PortalDP/funcionarios     -> listagem paginada de funcionarios (SRA)
// GET  /PortalDP/tiposDocumento   -> tipos de documento ativos (ZDT)
// POST /PortalDP/documentos       -> upload de documento do funcionario (ZDP)
//
// Tabelas customizadas: ZDP (documentos), ZDT (tipos), ZDL (auditoria).
// Ver api-protheus/docs/DICIONARIO.md.
//
// Autenticacao em duas camadas:
//   1) Protheus: Basic Auth com o usuario tecnico (o mesmo do APIAterro).
//      Quem envia e o Nginx (proxy_set_header Authorization); o navegador
//      nunca conhece essa senha.
//   2) Portal: token do usuario do DP no header X-Portal-Token, validado
//      em xPDAuth(). O usuario gravado em ZDP/ZDL e o do portal, nunca o
//      usuario tecnico (RetCodUsr() devolve sempre o usuario tecnico).
//
// Parametros (SX6):
//   MV_XPDDEV  L  .T. libera a API sem token (SOMENTE desenvolvimento)
//   MV_XPDDIR  C  pasta raiz dos arquivos, relativa ao RootPath (\portaldp\)
//   MV_XPDTAM  N  tamanho maximo do arquivo em KB (10240)
//-------------------------------------------------------------------

#define PD_PAGESIZE_DEF		20
#define PD_PAGESIZE_MAX		100
#define PD_EXT_PADRAO		"pdf,jpg,jpeg,png"

WSRESTFUL PortalDP DESCRIPTION "Portal Quebec - Departamento Pessoal" FORMAT "application/json"
	WSDATA filial		as String Optional
	WSDATA busca		as String Optional
	WSDATA cpf			as String Optional
	WSDATA ccusto		as String Optional
	WSDATA funcao		as String Optional
	WSDATA situacao		as String Optional
	WSDATA page			as String Optional
	WSDATA pageSize		as String Optional

	WSMETHOD GET lstFuncionarios	DESCRIPTION 'Lista funcionarios (filtros: filial, busca, cpf, ccusto, funcao, situacao, page, pageSize)' ;
									WSSYNTAX '/PortalDP/funcionarios' ;
									PATH '/PortalDP/funcionarios' ;
									PRODUCES APPLICATION_JSON

	WSMETHOD GET lstTipos			DESCRIPTION 'Lista os tipos de documento ativos' ;
									WSSYNTAX '/PortalDP/tiposDocumento' ;
									PATH '/PortalDP/tiposDocumento' ;
									PRODUCES APPLICATION_JSON

	WSMETHOD POST incDocumento		DESCRIPTION 'Anexa um documento ao funcionario (arquivo em Base64)' ;
									WSSYNTAX '/PortalDP/documentos' ;
									PATH '/PortalDP/documentos' ;
									PRODUCES APPLICATION_JSON

END WSRESTFUL

//-------------------------------------------------------------------
// Listagem de funcionarios.
// Querystring (todos opcionais):
//   filial   -> uma ou varias separadas por virgula (0101,0102)
//   busca    -> parte do nome ou matricula exata
//   cpf      -> CPF (somente numeros ou com mascara)
//   ccusto   -> um ou varios centros de custo separados por virgula
//   funcao   -> uma ou varias funcoes separadas por virgula
//   situacao -> ATIVO (padrao), DEMITIDO, AFASTADO, FERIAS, TODOS
//   page     -> pagina, a partir de 1 (padrao 1)
//   pageSize -> itens por pagina (padrao 20, maximo 100)
// Ex.: GET /PortalDP/funcionarios?filial=0101&busca=SILVA&page=1&pageSize=20
//
// Retorno no padrao da PO UI: { items: [...], hasNext, total, page, pageSize }
// O CPF volta mascarado (LGPD).
//-------------------------------------------------------------------
WSMETHOD GET lstFuncionarios WSRECEIVE filial, busca, cpf, ccusto, funcao, situacao, page, pageSize WSSERVICE PortalDP
	Local oResponse	:= JsonObject():New()
	Local aItens	:= {}
	Local cAliasQ	:= GetNextAlias()
	Local cWhere	:= ""
	Local cUser		:= ""
	Local cBusca	:= Upper(StrTran(xQStr(Self:busca), "%", ""))
	Local cCpf		:= xSoDigito(xQStr(Self:cpf))
	Local cSit		:= Upper(xQStr(Self:situacao))
	Local nPage		:= Val(xQStr(Self:page))
	Local nSize		:= Val(xQStr(Self:pageSize))
	Local nIni		:= 0
	Local nFim		:= 0
	Local nTotal	:= 0

	::SetContentType('application/json')

	if !xPDAuth(Self, @cUser)
		Return .F.
	endif

	if nPage < 1
		nPage := 1
	endif
	if nSize < 1
		nSize := PD_PAGESIZE_DEF
	elseif nSize > PD_PAGESIZE_MAX
		nSize := PD_PAGESIZE_MAX
	endif
	nIni := ((nPage - 1) * nSize) + 1
	nFim := nPage * nSize

	cWhere += xInFiltro("SRA.RA_FILIAL" , xQStr(Self:filial))
	cWhere += xInFiltro("SRA.RA_CC"     , xQStr(Self:ccusto))
	cWhere += xInFiltro("SRA.RA_CODFUNC", xQStr(Self:funcao))

	if !Empty(cBusca)
		cWhere += " AND (SRA.RA_NOME LIKE '%" + cBusca + "%' OR SRA.RA_MAT = '" + cBusca + "')"
	endif

	if !Empty(cCpf)
		cWhere += " AND SRA.RA_CIC = '" + cCpf + "'"
	endif

	do case
		case Empty(cSit) .Or. cSit == "ATIVO"
			cWhere += " AND SRA.RA_SITFOLH <> 'D'"
		case cSit == "DEMITIDO"
			cWhere += " AND SRA.RA_SITFOLH = 'D'"
		case cSit == "AFASTADO"
			cWhere += " AND SRA.RA_SITFOLH = 'A'"
		case cSit == "FERIAS"
			cWhere += " AND SRA.RA_SITFOLH = 'F'"
		case cSit == "TODOS"
			// sem filtro
		otherwise
			SetRestFault(400, EncodeUTF8("situacao invalida. Use ATIVO, DEMITIDO, AFASTADO, FERIAS ou TODOS"))
			Return .F.
	endcase

	cWhere := "%" + cWhere + "%"

	// Busca so os RECNOs ordenados; os campos sao lidos apenas para os
	// registros da pagina pedida (o total sai da mesma leitura)
	BeginSql Alias cAliasQ
		SELECT SRA.R_E_C_N_O_ AS RECSRA
		  FROM %table:SRA% SRA
		 WHERE SRA.%notDel%
		   %exp:cWhere%
		 ORDER BY SRA.RA_NOME, SRA.RA_FILIAL, SRA.RA_MAT
	EndSql

	While (cAliasQ)->(!Eof())
		nTotal++
		if nTotal >= nIni .And. nTotal <= nFim
			SRA->(DbGoTo((cAliasQ)->RECSRA))
			aAdd(aItens, xJsonFunc())
		endif
		(cAliasQ)->(DbSkip())
	EndDo
	(cAliasQ)->(DbCloseArea())

	xGravaLog("LISTOU", "", "", "", cUser, xIpOrigem(Self), ;
		"filial=" + xQStr(Self:filial) + " busca=" + cBusca + " situacao=" + cSit + iif(Empty(cCpf), "", " cpf=informado"))

	oResponse['items']		:= aItens
	oResponse['hasNext']	:= nTotal > nFim
	oResponse['total']		:= nTotal
	oResponse['page']		:= nPage
	oResponse['pageSize']	:= nSize

	::SetResponse(oResponse:toJson())

Return .T.

//-------------------------------------------------------------------
// Tipos de documento ativos (ZDT), usados no combo do upload.
//-------------------------------------------------------------------
WSMETHOD GET lstTipos WSSERVICE PortalDP
	Local oResponse	:= JsonObject():New()
	Local aItens	:= {}
	Local oItem		:= Nil
	Local cUser		:= ""

	::SetContentType('application/json')

	if !xPDAuth(Self, @cUser)
		Return .F.
	endif

	ZDT->(DbSetOrder(1)) // ZDT_FILIAL + ZDT_COD
	ZDT->(DbSeek(xFilial("ZDT")))

	While ZDT->(!Eof()) .And. ZDT->ZDT_FILIAL == xFilial("ZDT")
		if ZDT->ZDT_ATIVO != "N"
			oItem := JsonObject():New()
			oItem['codigo']			:= AllTrim(ZDT->ZDT_COD)
			oItem['descricao']		:= EncodeUTF8(AllTrim(ZDT->ZDT_DESC))
			oItem['categoria']		:= EncodeUTF8(AllTrim(ZDT->ZDT_CATEG))
			oItem['exigeValidade']	:= ZDT->ZDT_EXIVAL == "S"
			oItem['sensivel']		:= ZDT->ZDT_SENSIV == "S"
			oItem['extensoes']		:= StrTokArr(xExtensoes(ZDT->ZDT_EXTENS), ",")
			aAdd(aItens, oItem)
		endif
		ZDT->(DbSkip())
	EndDo

	oResponse['items']		:= aItens
	oResponse['hasNext']	:= .F.

	::SetResponse(oResponse:toJson())

Return .T.

//-------------------------------------------------------------------
// Upload de documento do funcionario.
// Body (JSON):
// {
//   "filial": "0101",
//   "matricula": "000123",
//   "tipo": "CNH",
//   "descricao": "CNH renovada",           (opcional)
//   "dataDocumento": "2026-12-08",         (AAAA-MM-DD ou AAAAMMDD; padrao hoje)
//   "dataValidade": "2031-12-08",          (obrigatoria se o tipo exigir)
//   "nomeArquivo": "cnh.pdf",
//   "conteudo": "<base64>"                 (aceita prefixo data:...;base64,)
// }
// O arquivo e gravado em MV_XPDDIR\<empresa>\<filial>\<matricula>\<id>.<ext>
// com nome gerado pelo sistema. Retorna 200 com o id do documento.
//-------------------------------------------------------------------
WSMETHOD POST incDocumento WSSERVICE PortalDP
	Local cJson		:= ::getContent()
	Local oJson		:= JsonObject():New()
	Local oResponse	:= JsonObject():New()
	Local cErro		:= ""
	Local cUser		:= ""
	Local cFilFun	:= ""
	Local cMat		:= ""
	Local cTipo		:= ""
	Local cNomeArq	:= ""
	Local cExt		:= ""
	Local cB64		:= ""
	Local cBin		:= ""
	Local dDtDoc	:= CtoD("")
	Local dDtVal	:= CtoD("")
	Local nMaxKB	:= SuperGetMV("MV_XPDTAM", .F., 10240)
	Local nPos		:= 0
	Local cDir		:= ""
	Local cArq		:= ""
	Local cId		:= ""
	Local nHdl		:= 0
	Local cIp		:= xIpOrigem(Self)

	::SetContentType('application/json')

	if !xPDAuth(Self, @cUser)
		Return .F.
	endif

	cErro := oJson:FromJson(cJson)
	if ValType(cErro) == "C"
		SetRestFault(400, EncodeUTF8("JSON invalido"))
		Return .F.
	endif

	cFilFun		:= xJStr(oJson, 'filial')
	cMat		:= xJStr(oJson, 'matricula')
	cTipo		:= Upper(xJStr(oJson, 'tipo'))
	cNomeArq	:= xUtf(xJStr(oJson, 'nomeArquivo'))
	cB64		:= xJStr(oJson, 'conteudo')

	if Empty(cFilFun) .Or. Empty(cMat) .Or. Empty(cTipo) .Or. Empty(cNomeArq) .Or. Empty(cB64)
		SetRestFault(400, EncodeUTF8("Informe filial, matricula, tipo, nomeArquivo e conteudo"))
		Return .F.
	endif

	// --- Funcionario ---
	SRA->(DbSetOrder(1)) // RA_FILIAL + RA_MAT
	if !SRA->(DbSeek(PadR(cFilFun, TamSX3("RA_FILIAL")[1]) + PadR(cMat, TamSX3("RA_MAT")[1])))
		SetRestFault(404, EncodeUTF8("Funcionario nao encontrado: " + cFilFun + "/" + cMat))
		Return .F.
	endif

	// --- Tipo de documento ---
	ZDT->(DbSetOrder(1)) // ZDT_FILIAL + ZDT_COD
	if !ZDT->(DbSeek(xFilial("ZDT") + PadR(cTipo, TamSX3("ZDT_COD")[1]))) .Or. ZDT->ZDT_ATIVO == "N"
		SetRestFault(400, EncodeUTF8("Tipo de documento invalido ou inativo: " + cTipo))
		Return .F.
	endif

	// --- Datas ---
	dDtDoc := xJData(oJson, 'dataDocumento')
	dDtVal := xJData(oJson, 'dataValidade')
	if Empty(dDtDoc)
		dDtDoc := Date()
	endif
	if ZDT->ZDT_EXIVAL == "S" .And. Empty(dDtVal)
		SetRestFault(400, EncodeUTF8("O tipo " + AllTrim(ZDT->ZDT_DESC) + " exige a data de validade"))
		Return .F.
	endif
	if !Empty(dDtVal) .And. dDtVal < dDtDoc
		SetRestFault(400, EncodeUTF8("dataValidade menor que dataDocumento"))
		Return .F.
	endif

	// --- Extensao permitida para o tipo ---
	nPos := RAt(".", cNomeArq)
	cExt := iif(nPos > 0, Lower(AllTrim(SubStr(cNomeArq, nPos + 1))), "")
	if Empty(cExt) .Or. !("," + cExt + ",") $ ("," + xExtensoes(ZDT->ZDT_EXTENS) + ",")
		SetRestFault(415, EncodeUTF8("Extensao nao permitida para " + AllTrim(ZDT->ZDT_DESC) + ". Aceitas: " + xExtensoes(ZDT->ZDT_EXTENS)))
		Return .F.
	endif

	// --- Conteudo ---
	nPos := At("base64,", cB64)
	if nPos > 0
		cB64 := SubStr(cB64, nPos + Len("base64,"))
	endif

	// Base64 ocupa ~4/3 do binario: barra antes de decodificar
	if Len(cB64) > ((nMaxKB * 1024 * 4) / 3) + 4
		SetRestFault(413, EncodeUTF8("Arquivo maior que o limite de " + cValToChar(Int(nMaxKB / 1024)) + " MB"))
		Return .F.
	endif

	cBin := Decode64(cB64)
	cB64 := ""
	if Empty(cBin)
		SetRestFault(400, EncodeUTF8("Conteudo Base64 invalido ou arquivo vazio"))
		Return .F.
	endif
	if Len(cBin) > nMaxKB * 1024
		SetRestFault(413, EncodeUTF8("Arquivo maior que o limite de " + cValToChar(Int(nMaxKB / 1024)) + " MB"))
		Return .F.
	endif
	if !xConfereTipo(cExt, cBin)
		SetRestFault(415, EncodeUTF8("O conteudo do arquivo nao corresponde a extensao ." + cExt))
		Return .F.
	endif

	// --- Grava o arquivo ---
	cDir := xMontaDir(SRA->RA_FILIAL, SRA->RA_MAT)
	if Empty(cDir)
		SetRestFault(500, EncodeUTF8("Falha ao criar a pasta de documentos no servidor"))
		Return .F.
	endif

	cId  := GetSXENum("ZDP", "ZDP_ID")
	cArq := cDir + AllTrim(cId) + "." + cExt

	nHdl := FCreate(cArq)
	if nHdl == -1
		RollBackSX8()
		conout("PortalDP incDocumento - FCreate " + cArq + " ferror " + cValToChar(FError()))
		SetRestFault(500, EncodeUTF8("Falha ao criar o arquivo no servidor"))
		Return .F.
	endif
	if FWrite(nHdl, cBin, Len(cBin)) != Len(cBin)
		FClose(nHdl)
		FErase(cArq)
		RollBackSX8()
		SetRestFault(500, EncodeUTF8("Falha ao gravar o arquivo no servidor"))
		Return .F.
	endif
	FClose(nHdl)

	// --- Metadados + auditoria ---
	Begin Transaction

		RecLock("ZDP", .T.)
		ZDP->ZDP_FILIAL	:= xFilial("ZDP")
		ZDP->ZDP_ID		:= cId
		ZDP->ZDP_FILFUN	:= SRA->RA_FILIAL
		ZDP->ZDP_MAT	:= SRA->RA_MAT
		ZDP->ZDP_TIPO	:= ZDT->ZDT_COD
		ZDP->ZDP_DESCR	:= xUtf(xJStr(oJson, 'descricao'))
		ZDP->ZDP_DTDOC	:= dDtDoc
		ZDP->ZDP_DTVAL	:= dDtVal
		ZDP->ZDP_NOMARQ	:= cNomeArq
		ZDP->ZDP_ARQUIV	:= cArq
		ZDP->ZDP_EXT	:= cExt
		ZDP->ZDP_TAMANH	:= Max(1, Round(Len(cBin) / 1024, 0))
		ZDP->ZDP_HASH	:= SHA256(cBin)
		ZDP->ZDP_STATUS	:= "1"
		ZDP->ZDP_USRINC	:= cUser
		ZDP->ZDP_DTINC	:= Date()
		ZDP->ZDP_HRINC	:= Time()
		ZDP->(MsUnlock())

		xGravaLog("INCLUIU", SRA->RA_FILIAL, SRA->RA_MAT, cId, cUser, cIp, AllTrim(ZDT->ZDT_COD) + " " + cNomeArq)

	End Transaction

	ConfirmSX8()

	conout("PortalDP incDocumento --> " + AllTrim(SRA->RA_FILIAL) + "/" + AllTrim(SRA->RA_MAT) + " tipo " + AllTrim(ZDT->ZDT_COD) + " id " + cId + " (" + cValToChar(Len(cBin)) + " bytes) por " + cUser)

	oResponse['id']				:= AllTrim(cId)
	oResponse['filial']			:= AllTrim(SRA->RA_FILIAL)
	oResponse['matricula']		:= AllTrim(SRA->RA_MAT)
	oResponse['tipo']			:= AllTrim(ZDT->ZDT_COD)
	oResponse['nomeArquivo']	:= EncodeUTF8(cNomeArq)
	oResponse['tamanhoKB']		:= ZDP->ZDP_TAMANH
	oResponse['dataDocumento']	:= xIsoData(dDtDoc)
	oResponse['dataValidade']	:= xIsoData(dDtVal)
	oResponse['message']		:= EncodeUTF8("Documento anexado com sucesso")

	::SetResponse(oResponse:toJson())

Return .T.

//===================================================================
// Funcoes auxiliares
//===================================================================

//-------------------------------------------------------------------
// Autenticacao do portal.
// PENDENTE: validar o token do header X-Portal-Token (o Authorization
// ja e ocupado pelo Basic do usuario tecnico) na tabela de sessoes e as
// permissoes do perfil. Enquanto nao existir, a API so responde com
// MV_XPDDEV = .T. (ambiente de desenvolvimento). Em producao o
// parametro deve ficar .F. e a API responde 401.
//-------------------------------------------------------------------
Static Function xPDAuth(oWS, cUser)

	cUser := ""

	if SuperGetMV("MV_XPDDEV", .F., .F.)
		cUser := "DEV"
		Return .T.
	endif

	SetRestFault(401, EncodeUTF8("Acesso nao autorizado"))

Return .F.

//-------------------------------------------------------------------
// Monta o JSON de um funcionario a partir da SRA posicionada
//-------------------------------------------------------------------
Static Function xJsonFunc()
	Local oItem	:= JsonObject():New()
	Local cFil	:= SRA->RA_FILIAL

	oItem['filial']			:= AllTrim(cFil)
	oItem['nomeFilial']		:= EncodeUTF8(AllTrim(FWFilialName(cEmpAnt, cFil, 1)))
	oItem['matricula']		:= AllTrim(SRA->RA_MAT)
	oItem['nome']			:= EncodeUTF8(AllTrim(SRA->RA_NOME))
	oItem['cpf']			:= xMascCPF(SRA->RA_CIC)
	oItem['admissao']		:= xIsoData(SRA->RA_ADMISSA)
	oItem['demissao']		:= xIsoData(SRA->RA_DEMISSA)

	oItem['situacao']					:= JsonObject():New()
	oItem['situacao']['codigo']			:= AllTrim(SRA->RA_SITFOLH)
	oItem['situacao']['descricao']		:= xDescSit(SRA->RA_SITFOLH)

	oItem['centroCusto']				:= JsonObject():New()
	oItem['centroCusto']['codigo']		:= AllTrim(SRA->RA_CC)
	oItem['centroCusto']['descricao']	:= EncodeUTF8(AllTrim(Posicione("CTT", 1, xFilial("CTT", cFil) + SRA->RA_CC, "CTT_DESC01")))

	oItem['funcao']						:= JsonObject():New()
	oItem['funcao']['codigo']			:= AllTrim(SRA->RA_CODFUNC)
	oItem['funcao']['descricao']		:= EncodeUTF8(AllTrim(Posicione("SRJ", 1, xFilial("SRJ", cFil) + SRA->RA_CODFUNC, "RJ_DESC")))

	oItem['departamento']				:= JsonObject():New()
	oItem['departamento']['codigo']		:= AllTrim(SRA->RA_DEPTO)
	oItem['departamento']['descricao']	:= iif(Empty(SRA->RA_DEPTO), "", EncodeUTF8(AllTrim(Posicione("SQB", 1, xFilial("SQB", cFil) + SRA->RA_DEPTO, "QB_DESCRIC"))))

Return oItem

//-------------------------------------------------------------------
// Descricao da situacao na folha (RA_SITFOLH)
//-------------------------------------------------------------------
Static Function xDescSit(cSit)
	Local cDesc := ""

	do case
		case Empty(cSit)
			cDesc := "Ativo"
		case cSit == "A"
			cDesc := "Afastado"
		case cSit == "D"
			cDesc := "Demitido"
		case cSit == "F"
			cDesc := "Ferias"
		case cSit == "T"
			cDesc := "Transferido"
		otherwise
			cDesc := AllTrim(cSit)
	endcase

Return EncodeUTF8(cDesc)

//-------------------------------------------------------------------
// CPF mascarado para listagens: ***.456.789-**
//-------------------------------------------------------------------
Static Function xMascCPF(cCpf)

	cCpf := AllTrim(cCpf)
	if Len(cCpf) != 11
		Return ""
	endif

Return "***." + SubStr(cCpf, 4, 3) + "." + SubStr(cCpf, 7, 3) + "-**"

//-------------------------------------------------------------------
// Monta "AND CAMPO IN ('a','b')" a partir de lista separada por virgula
//-------------------------------------------------------------------
Static Function xInFiltro(cCampo, cLista)
	Local aVal	:= {}
	Local cIn	:= ""
	Local nI	:= 0

	if Empty(cLista)
		Return ""
	endif

	aVal := StrTokArr(cLista, ",")
	for nI := 1 to Len(aVal)
		if !Empty(AllTrim(aVal[nI]))
			cIn += iif(Empty(cIn), "", ",") + "'" + AllTrim(aVal[nI]) + "'"
		endif
	next nI

Return iif(Empty(cIn), "", " AND " + cCampo + " IN (" + cIn + ")")

//-------------------------------------------------------------------
// Cria (se preciso) e devolve a pasta do funcionario:
// MV_XPDDIR\<empresa>\<filial>\<matricula>\  -> vazio se falhar
//-------------------------------------------------------------------
Static Function xMontaDir(cFil, cMat)
	Local cDir		:= AllTrim(SuperGetMV("MV_XPDDIR", .F., "\portaldp\"))
	Local aNiveis	:= {}
	Local nI		:= 0

	if Right(cDir, 1) != "\"
		cDir += "\"
	endif

	aNiveis := {cDir, cEmpAnt + "\", AllTrim(cFil) + "\", AllTrim(cMat) + "\"}
	cDir := ""

	for nI := 1 to Len(aNiveis)
		cDir += aNiveis[nI]
		if !ExistDir(cDir) .And. MakeDir(cDir) != 0
			conout("PortalDP - falha ao criar pasta " + cDir + " ferror " + cValToChar(FError()))
			Return ""
		endif
	next nI

Return cDir

//-------------------------------------------------------------------
// Confere a assinatura do arquivo com a extensao informada
//-------------------------------------------------------------------
Static Function xConfereTipo(cExt, cBin)
	Local lOk := .F.

	do case
		case cExt == "pdf"
			lOk := Left(cBin, 4) == "%PDF"
		case cExt == "jpg" .Or. cExt == "jpeg"
			lOk := Left(cBin, 3) == Chr(255) + Chr(216) + Chr(255)
		case cExt == "png"
			lOk := Left(cBin, 8) == Chr(137) + "PNG" + Chr(13) + Chr(10) + Chr(26) + Chr(10)
	endcase

Return lOk

//-------------------------------------------------------------------
// Extensoes do tipo em minusculo e sem espacos (padrao se vazio)
//-------------------------------------------------------------------
Static Function xExtensoes(cExtTipo)
	Local cExt := Lower(StrTran(AllTrim(cExtTipo), " ", ""))

Return iif(Empty(cExt), PD_EXT_PADRAO, cExt)

//-------------------------------------------------------------------
// Grava o log de auditoria (ZDL)
//-------------------------------------------------------------------
Static Function xGravaLog(cAcao, cFilFun, cMat, cDocId, cUser, cIp, cObs)

	RecLock("ZDL", .T.)
	ZDL->ZDL_FILIAL	:= xFilial("ZDL")
	ZDL->ZDL_DATA	:= Date()
	ZDL->ZDL_HORA	:= Time()
	ZDL->ZDL_USER	:= cUser
	ZDL->ZDL_ACAO	:= cAcao
	ZDL->ZDL_FILFUN	:= cFilFun
	ZDL->ZDL_MAT	:= cMat
	ZDL->ZDL_DOCID	:= cDocId
	ZDL->ZDL_IP		:= cIp
	ZDL->ZDL_OBS	:= cObs
	ZDL->(MsUnlock())

Return

//-------------------------------------------------------------------
// IP de origem: o Nginx envia o IP real em X-Forwarded-For
// (configurar com $remote_addr, sem acumular o valor vindo do cliente)
//-------------------------------------------------------------------
Static Function xIpOrigem(oWS)
	Local cIp := ""

	cIp := oWS:GetHeader("X-Forwarded-For")
	if ValType(cIp) != "C"
		cIp := ""
	endif

	// "cliente, proxy1, proxy2" -> fica so o cliente
	if "," $ cIp
		cIp := Left(cIp, At(",", cIp) - 1)
	endif

Return AllTrim(cIp)

//-------------------------------------------------------------------
// Data no formato AAAA-MM-DD (vazio se data vazia)
//-------------------------------------------------------------------
Static Function xIsoData(dData)
	Local cData := DtoS(dData)

	if Empty(cData)
		Return ""
	endif

Return Left(cData, 4) + "-" + SubStr(cData, 5, 2) + "-" + Right(cData, 2)

//-------------------------------------------------------------------
// Le data do JSON em AAAA-MM-DD ou AAAAMMDD
//-------------------------------------------------------------------
Static Function xJData(oJson, cProp)

Return StoD(StrTran(Left(xJStr(oJson, cProp), 10), "-", ""))

//-------------------------------------------------------------------
// Le um parametro da querystring: vazio se nao vier, sem espacos e
// com aspas simples removidas (o valor e concatenado no SQL)
//-------------------------------------------------------------------
Static Function xQStr(xVal)

	if ValType(xVal) != "C"
		Return ""
	endif

Return StrTran(AllTrim(xVal), "'", "")

//-------------------------------------------------------------------
// Mantem so os digitos
//-------------------------------------------------------------------
Static Function xSoDigito(cTxt)
	Local cRet	:= ""
	Local nI	:= 0

	for nI := 1 to Len(cTxt)
		if IsDigit(SubStr(cTxt, nI, 1))
			cRet += SubStr(cTxt, nI, 1)
		endif
	next nI

Return cRet

//-------------------------------------------------------------------
// Le uma propriedade caractere do JSON (vazio se nao vier)
//-------------------------------------------------------------------
Static Function xJStr(oJson, cProp)
	Local xVal := oJson[cProp]

	if ValType(xVal) == "N"
		Return cValToChar(xVal)
	elseif ValType(xVal) != "C"
		Return ""
	endif

Return AllTrim(xVal)

//-------------------------------------------------------------------
// Converte texto UTF-8 vindo do front para o encoding do Protheus
//-------------------------------------------------------------------
Static Function xUtf(cTxt)
	Local cRet := DecodeUTF8(cTxt)

Return iif(ValType(cRet) == "C", cRet, cTxt)
