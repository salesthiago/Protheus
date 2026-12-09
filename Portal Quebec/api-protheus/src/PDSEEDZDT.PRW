#include 'protheus.ch'

//-------------------------------------------------------------------
// Portal Quebec - Carga inicial dos tipos de documento (ZDT)
//
// Executar uma vez por empresa, depois de criar a ZDT no Configurador:
//   SmartClient -> programa inicial U_PDSEEDZDT
// Tipos que ja existem nao sao alterados (pode rodar de novo).
// A lista e uma sugestao: o DP (Renata) valida o que e obrigatorio.
//
// Colunas: codigo, descricao, categoria, exige validade, sensivel, extensoes
//-------------------------------------------------------------------
User Function PDSEEDZDT()
	Local aTipos	:= {}
	Local nI		:= 0
	Local nInc		:= 0
	Local cImg		:= "jpg,jpeg,png"
	Local cDoc		:= "pdf,jpg,jpeg,png"

	//              Codigo    Descricao                              Categoria        Val  Sens Extensoes
	aAdd(aTipos, {"FOTO"  , "Foto 3x4"                           , "IDENTIFICACAO", "N", "N", cImg})
	aAdd(aTipos, {"RG"    , "RG"                                 , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"CPF"   , "CPF"                                , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"PIS"   , "PIS / NIS"                          , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"CNH"   , "CNH"                                , "IDENTIFICACAO", "S", "N", cDoc})
	aAdd(aTipos, {"CTPS"  , "CTPS digital"                       , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"TITELE", "Titulo de eleitor"                  , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"RESID" , "Comprovante de residencia"          , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"CERTCV", "Certidao de nascimento / casamento" , "IDENTIFICACAO", "N", "N", cDoc})
	aAdd(aTipos, {"CONTEX", "Contrato de experiencia"            , "CONTRATOS"    , "N", "N", cDoc})
	aAdd(aTipos, {"CONTRT", "Contrato de trabalho"               , "CONTRATOS"    , "N", "N", cDoc})
	aAdd(aTipos, {"FICREG", "Ficha de registro"                  , "CONTRATOS"    , "N", "N", cDoc})
	aAdd(aTipos, {"ASOADM", "ASO admissional"                    , "SAUDE"        , "N", "S", cDoc})
	aAdd(aTipos, {"ASOPER", "ASO periodico"                      , "SAUDE"        , "S", "S", cDoc})
	aAdd(aTipos, {"ASODEM", "ASO demissional"                    , "SAUDE"        , "N", "S", cDoc})
	aAdd(aTipos, {"ATEST" , "Atestado medico"                    , "SAUDE"        , "N", "S", cDoc})
	aAdd(aTipos, {"CAT"   , "CAT - Comunicacao de acidente"      , "SAUDE"        , "N", "S", cDoc})
	aAdd(aTipos, {"TOXIC" , "Exame toxicologico"                 , "SAUDE"        , "S", "S", cDoc})
	aAdd(aTipos, {"EPI"   , "Ficha de entrega de EPI"            , "SEGURANCA"    , "N", "N", cDoc})
	aAdd(aTipos, {"NR"    , "Certificado de NR"                  , "SEGURANCA"    , "S", "N", cDoc})
	aAdd(aTipos, {"ADVERT", "Advertencia"                        , "DISCIPLINAR"  , "N", "S", cDoc})
	aAdd(aTipos, {"SUSPEN", "Suspensao"                          , "DISCIPLINAR"  , "N", "S", cDoc})
	aAdd(aTipos, {"OUTROS", "Outros"                             , "OUTROS"       , "N", "N", cDoc})

	DbSelectArea("ZDT")
	ZDT->(DbSetOrder(1)) // ZDT_FILIAL + ZDT_COD

	for nI := 1 to Len(aTipos)
		if !ZDT->(DbSeek(xFilial("ZDT") + PadR(aTipos[nI][1], TamSX3("ZDT_COD")[1])))
			RecLock("ZDT", .T.)
			ZDT->ZDT_FILIAL	:= xFilial("ZDT")
			ZDT->ZDT_COD	:= aTipos[nI][1]
			ZDT->ZDT_DESC	:= aTipos[nI][2]
			ZDT->ZDT_CATEG	:= aTipos[nI][3]
			ZDT->ZDT_EXIVAL	:= aTipos[nI][4]
			ZDT->ZDT_SENSIV	:= aTipos[nI][5]
			ZDT->ZDT_EXTENS	:= aTipos[nI][6]
			ZDT->ZDT_ATIVO	:= "S"
			ZDT->(MsUnlock())
			nInc++
		endif
	next nI

	MsgInfo("Tipos de documento incluidos: " + cValToChar(nInc) + " de " + cValToChar(Len(aTipos)), "Portal Quebec")

Return
