#include 'protheus.ch'
#include 'Restful.ch'
#include "TBICONN.CH"

WSRESTFUL APIAterro DESCRIPTION "API GRAVAR PESAGENS ATERRO" FORMAT "application/json,text/html"
	WSDATA cFilUsr 	as String Optional
	WSDATA cClvl		as String Optional
	WSDATA cDataDe		as String Optional
	WSDATA cDataAte	as String Optional
	WSDATA cCliente	as String Optional
	WSDATA cStatus		as String Optional

	WSMETHOD POST recMovNJH 			DESCRIPTION 'Recebe Movimento NJH dos Projetos'	;
										WSSYNTAX '/APIAterro/recMovNJH' ;
										PATH '/APIAterro/recMovNJH' ;
										PRODUCES APPLICATION_JSON

	WSMETHOD POST updMovNJH 			DESCRIPTION 'Atualiza Movimento NJH ja sincronizado (inclui se nao existir)'	;
										WSSYNTAX '/APIAterro/updMovNJH' ;
										PATH '/APIAterro/updMovNJH' ;
										PRODUCES APPLICATION_JSON

	WSMETHOD GET lstMovNJH 			DESCRIPTION 'Lista Movimentos NJH (filtros: cClvl, cDataDe, cDataAte, cCliente, cStatus)'	;
										WSSYNTAX '/APIAterro/lstMovNJH' ;
										PATH '/APIAterro/lstMovNJH' ;
										PRODUCES APPLICATION_JSON

	//WSMETHOD POST recDA3Cad 			DESCRIPTION 'Cadastro de Veículos'	;
	//									WSSYNTAX '/APIAterro/recCadDA3';
	//									PATH '/APIAterro/recCadDA3';
	//									PRODUCES APPLICATION_JSON

	//WSMETHOD POST recNJ0Cad 			DESCRIPTION 'Consulta de Fornecedores/Entidade'	;
	//									WSSYNTAX '/APIAterro/recCADNJ0';
	//									PATH '/APIAterro/recCADNJ0';
	//									PRODUCES APPLICATION_JSON

END WSRESTFUL

//-------------------------------------------------------------------
// Inclusao de Movimento NJH (pesagem) vindo das balancas locais
//-------------------------------------------------------------------
WSMETHOD POST recMovNJH WSRECEIVE WSSERVICE APIAterro
	Local lRet 		:= .T.
	Local cJson		:= ::getContent()
	Local oResponse, oJson
	Local cErro		:= ""

	xFilRefNJH()

	::SetContentType('application/json')

	oResponse	:= JsonObject():New()
	oJson		:= JsonObject():New()

	cErro := oJson:FromJson(cJson)
	if ValType(cErro) == "C" .Or. Empty(xJStr(oJson, 'NJH_CODPAV'))
		SetRestFault(400, EncodeUTF8("JSON invalido ou NJH_CODPAV nao informado"))
		Return .F.
	endif

	conout("Gravando Movimento dos Projetos APIAterro - recMovNJH --> "+xJStr(oJson, 'NJH_XCLVL')+" / "+xJStr(oJson, 'NJH_CODPAV'))

	if !xSeekNJH(oJson)

		xGravaNJH(oJson, .T.)

		oResponse['status'] 		:= 200
		oResponse['message']		:= EncodeUTF8("Ticket Gravado com Sucesso")

		::SetResponse(oResponse:toJson())
		lRet := .T.

	else
		lRet := .F.
		SetRestFault(400, EncodeUTF8("Ticket já Gravado"))
	endif

Return lRet

//-------------------------------------------------------------------
// Atualizacao de Movimento NJH ja sincronizado.
// Usado quando a pesagem muda na balanca local depois do primeiro
// envio (2a pesagem, finalizacao, cancelamento, correcao de peso/obs)
// ou quando o sincronizador forca o reenvio de um periodo.
// Se o ticket ainda nao existir em producao, ele e incluido (upsert).
//-------------------------------------------------------------------
WSMETHOD POST updMovNJH WSRECEIVE WSSERVICE APIAterro
	Local cJson		:= ::getContent()
	Local oResponse, oJson
	Local cErro		:= ""
	Local lExiste	:= .F.

	xFilRefNJH()

	::SetContentType('application/json')

	oResponse	:= JsonObject():New()
	oJson		:= JsonObject():New()

	cErro := oJson:FromJson(cJson)
	if ValType(cErro) == "C" .Or. Empty(xJStr(oJson, 'NJH_CODPAV'))
		SetRestFault(400, EncodeUTF8("JSON invalido ou NJH_CODPAV nao informado"))
		Return .F.
	endif

	conout("Atualizando Movimento dos Projetos APIAterro - updMovNJH --> "+xJStr(oJson, 'NJH_XCLVL')+" / "+xJStr(oJson, 'NJH_CODPAV')+" status "+xJStr(oJson, 'NJH_STATUS'))

	lExiste := xSeekNJH(oJson)

	// lExiste = .T. -> NJH posicionada, altera o registro
	// lExiste = .F. -> inclui novo registro
	xGravaNJH(oJson, !lExiste)

	oResponse['status'] 		:= 200
	oResponse['acao']			:= iif(lExiste, "alterado", "incluido")
	oResponse['message']		:= EncodeUTF8(iif(lExiste, "Ticket Atualizado com Sucesso", "Ticket nao existia - Incluido com Sucesso"))

	::SetResponse(oResponse:toJson())

Return .T.

//-------------------------------------------------------------------
// Listagem de Movimentos NJH (pesagens).
// Filtros opcionais por querystring:
//   cClvl    -> NJH_XCLVL  (igualdade)
//   cDataDe  -> NJH_DATA >= (AAAAMMDD)
//   cDataAte -> NJH_DATA <= (AAAAMMDD)
//   cCliente -> NJH_XCLIEN (igualdade)
//   cStatus  -> NJH_STATUS (um ou varios separados por virgula: 1,2)
// Ex.: GET /APIAterro/lstMovNJH?cClvl=0102&cDataDe=20261201&cDataAte=20261207&cStatus=1,2
// Os campos sao lidos da tabela posicionada pelo RECNO (evita problema
// com campo memo na query) e devolvidos com os mesmos nomes usados no
// recMovNJH/updMovNJH (datas no formato AAAAMMDD).
//-------------------------------------------------------------------
WSMETHOD GET lstMovNJH WSRECEIVE cClvl, cDataDe, cDataAte, cCliente, cStatus WSSERVICE APIAterro
	Local oResponse	:= JsonObject():New()
	Local aItens	:= {}
	Local oItem		:= Nil
	Local cAliasQ	:= GetNextAlias()
	Local cWhere	:= ""
	Local cClvlF	:= xQStr(Self:cClvl)
	Local cDataDe	:= xQStr(Self:cDataDe)
	Local cDataAte	:= xQStr(Self:cDataAte)
	Local cCliF		:= xQStr(Self:cCliente)
	Local cStatF	:= xQStr(Self:cStatus)
	Local cIn		:= ""
	Local aStatus	:= {}
	Local nI		:= 0

	xFilRefNJH()

	::SetContentType('application/json')

	// Validacao das datas (AAAAMMDD)
	if (!Empty(cDataDe) .And. Empty(StoD(cDataDe))) .Or. (!Empty(cDataAte) .And. Empty(StoD(cDataAte)))
		SetRestFault(400, EncodeUTF8("Data invalida. Informe cDataDe/cDataAte no formato AAAAMMDD"))
		Return .F.
	endif

	if !Empty(cDataDe) .And. !Empty(cDataAte) .And. cDataDe > cDataAte
		SetRestFault(400, EncodeUTF8("cDataDe maior que cDataAte"))
		Return .F.
	endif

	if !Empty(cClvlF)
		cWhere += " AND NJH.NJH_XCLVL = '" + cClvlF + "'"
	endif
	if !Empty(cDataDe)
		cWhere += " AND NJH.NJH_DATA >= '" + cDataDe + "'"
	endif
	if !Empty(cDataAte)
		cWhere += " AND NJH.NJH_DATA <= '" + cDataAte + "'"
	endif
	if !Empty(cCliF)
		cWhere += " AND NJH.NJH_XCLIEN = '" + cCliF + "'"
	endif
	if !Empty(cStatF)
		aStatus := StrTokArr(cStatF, ",")
		for nI := 1 to Len(aStatus)
			if !Empty(AllTrim(aStatus[nI]))
				cIn += iif(Empty(cIn), "", ",") + "'" + AllTrim(aStatus[nI]) + "'"
			endif
		next nI
		if !Empty(cIn)
			cWhere += " AND NJH.NJH_STATUS IN (" + cIn + ")"
		endif
	endif
	cWhere := "%" + cWhere + "%"

	conout("Listando Movimentos APIAterro - lstMovNJH --> clvl "+cClvlF+" de "+cDataDe+" ate "+cDataAte+" cliente "+cCliF+" status "+cStatF)

	BeginSql Alias cAliasQ
		SELECT NJH.R_E_C_N_O_ AS RECNJH
		  FROM %table:NJH% NJH
		 WHERE NJH.%notDel%
		   AND NJH.NJH_FILIAL = %xfilial:NJH%
		   %exp:cWhere%
		 ORDER BY NJH.NJH_DATA, NJH.NJH_XCLVL, NJH.NJH_CODPAV
	EndSql

	While (cAliasQ)->(!Eof())
		NJH->(DbGoTo((cAliasQ)->RECNJH))

		oItem := JsonObject():New()
		oItem['RECNO']		:= (cAliasQ)->RECNJH
		oItem['NJH_FILIAL']	:= AllTrim(NJH->NJH_FILIAL)
		oItem['NJH_XCLVL']	:= AllTrim(NJH->NJH_XCLVL)
		oItem['NJH_CODPAV']	:= AllTrim(NJH->NJH_CODPAV)
		oItem['NJH_DATA']	:= DtoS(NJH->NJH_DATA)
		oItem['NJH_CODENT']	:= AllTrim(NJH->NJH_CODENT)
		oItem['NJH_LOJENT']	:= AllTrim(NJH->NJH_LOJENT)
		oItem['NJH_NOMENT']	:= EncodeUTF8(AllTrim(NJH->NJH_NOMENT))
		oItem['NJH_NLJENT']	:= EncodeUTF8(AllTrim(NJH->NJH_NLJENT))
		oItem['NJH_CODPRO']	:= AllTrim(NJH->NJH_CODPRO)
		oItem['NJH_DESPRO']	:= EncodeUTF8(AllTrim(NJH->NJH_DESPRO))
		oItem['NJH_UM1PRO']	:= AllTrim(NJH->NJH_UM1PRO)
		oItem['NJH_PLACA']	:= AllTrim(NJH->NJH_PLACA)
		oItem['NJH_NOMMOT']	:= EncodeUTF8(AllTrim(NJH->NJH_NOMMOT))
		oItem['NJH_DATPS1']	:= DtoS(NJH->NJH_DATPS1)
		oItem['NJH_HORPS1']	:= AllTrim(NJH->NJH_HORPS1)
		oItem['NJH_PESO1']	:= NJH->NJH_PESO1
		oItem['NJH_MODPS1']	:= AllTrim(NJH->NJH_MODPS1)
		oItem['NJH_DATPS2']	:= DtoS(NJH->NJH_DATPS2)
		oItem['NJH_HORPS2']	:= AllTrim(NJH->NJH_HORPS2)
		oItem['NJH_PESO2']	:= NJH->NJH_PESO2
		oItem['NJH_MODPS2']	:= AllTrim(NJH->NJH_MODPS2)
		oItem['NJH_PSSUBT']	:= NJH->NJH_PSSUBT
		oItem['NJH_OBS']	:= EncodeUTF8(AllTrim(NJH->NJH_OBS))
		oItem['NJH_STATUS']	:= AllTrim(NJH->NJH_STATUS)
		oItem['NJH_XROTA']	:= AllTrim(NJH->NJH_XROTA)
		oItem['NJH_XCLIEN']	:= AllTrim(NJH->NJH_XCLIEN)
		oItem['NJH_XDTSIN']	:= DtoS(NJH->NJH_XDTSIN)
		oItem['NJH_XSINC']	:= AllTrim(NJH->NJH_XSINC)

		aAdd(aItens, oItem)
		(cAliasQ)->(DbSkip())
	EndDo
	(cAliasQ)->(DbCloseArea())

	oResponse['status']		:= 200
	oResponse['total']		:= Len(aItens)
	oResponse['items']		:= aItens

	::SetResponse(oResponse:toJson())

Return .T.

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
// Define a filial de referencia da empresa logada
//-------------------------------------------------------------------
Static Function xFilRefNJH()

	if cEmpAnt = "02"
		cFilAnt := "0201"
	else
		cFilAnt := "0101"
	endif

Return

//-------------------------------------------------------------------
// Posiciona a NJH pelo indice 3 (FILIAL + XCLVL + CODPAV).
// As chaves sao completadas com espacos ate o tamanho do campo, senao
// o DbSeek nao encontra o registro quando o valor do JSON vem sem os
// espacos a direita (ex.: XCLVL "0102" em campo de tamanho maior).
//-------------------------------------------------------------------
Static Function xSeekNJH(oJson)
	Local cChave := ""

	cChave := xFilial("NJH")
	cChave += PadR(xJStr(oJson, 'NJH_XCLVL') , TamSX3("NJH_XCLVL")[1])
	cChave += PadR(xJStr(oJson, 'NJH_CODPAV'), TamSX3("NJH_CODPAV")[1])

	NJH->(DbSetOrder(3))

Return NJH->(DbSeek(cChave))

//-------------------------------------------------------------------
// Grava os campos da NJH a partir do JSON recebido.
// lInclui = .T. inclui registro novo; .F. altera o registro posicionado
// (as chaves FILIAL/XCLVL/CODPAV nao sao alteradas).
//-------------------------------------------------------------------
Static Function xGravaNJH(oJson, lInclui)

	NJH->(RecLock("NJH", lInclui))

	if lInclui
		NJH->NJH_FILIAL := xFilial("NJH")
		NJH->NJH_CODPAV	:= xJStr(oJson, 'NJH_CODPAV')
		NJH->NJH_XCLVL 	:= xJStr(oJson, 'NJH_XCLVL')
	endif

	NJH->NJH_DATA  	:= StoD(xJStr(oJson, 'NJH_DATA'))
	NJH->NJH_CODENT := xJStr(oJson, 'NJH_CODENT')
	NJH->NJH_LOJENT := xJStr(oJson, 'NJH_LOJENT')
	NJH->NJH_NOMENT	:= xJStr(oJson, 'NJH_NOMENT')
	NJH->NJH_NLJENT	:= xJStr(oJson, 'NJH_NLJENT')
	NJH->NJH_CODPRO	:= xJStr(oJson, 'NJH_CODPRO')
	NJH->NJH_DESPRO	:= xJStr(oJson, 'NJH_DESPRO')
	NJH->NJH_UM1PRO	:= xJStr(oJson, 'NJH_UM1PRO')
	NJH->NJH_PLACA 	:= xJStr(oJson, 'NJH_PLACA')
	NJH->NJH_NOMMOT	:= xJStr(oJson, 'NJH_NOMMOT')
	NJH->NJH_DATPS1	:= StoD(xJStr(oJson, 'NJH_DATPS1'))
	NJH->NJH_HORPS1	:= xJStr(oJson, 'NJH_HORPS1')
	NJH->NJH_PESO1 	:= xJNum(oJson, 'NJH_PESO1')
	NJH->NJH_MODPS1	:= xJStr(oJson, 'NJH_MODPS1')
	NJH->NJH_DATPS2	:= StoD(xJStr(oJson, 'NJH_DATPS2'))
	NJH->NJH_HORPS2	:= xJStr(oJson, 'NJH_HORPS2')
	NJH->NJH_PESO2 	:= xJNum(oJson, 'NJH_PESO2')
	NJH->NJH_MODPS2	:= xJStr(oJson, 'NJH_MODPS2')
	NJH->NJH_PSSUBT	:= xJNum(oJson, 'NJH_PSSUBT')
	NJH->NJH_OBS   	:= xJStr(oJson, 'NJH_OBS')
	NJH->NJH_STATUS	:= xJStr(oJson, 'NJH_STATUS')
	NJH->NJH_XROTA 	:= xJStr(oJson, 'NJH_XROTA')
	NJH->NJH_XCLIEN	:= xJStr(oJson, 'NJH_XCLIEN')
	NJH->NJH_XDTSIN	:= dDatabase
	NJH->NJH_XSINC  := "S"

	NJH->(MsUnlock())

Return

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

Return xVal

//-------------------------------------------------------------------
// Le uma propriedade numerica do JSON (zero se nao vier)
//-------------------------------------------------------------------
Static Function xJNum(oJson, cProp)
	Local xVal := oJson[cProp]

	if ValType(xVal) == "C"
		Return Val(StrTran(xVal, ",", "."))
	elseif ValType(xVal) != "N"
		Return 0
	endif

Return xVal
