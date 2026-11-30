#INCLUDE "PROTHEUS.CH"
#INCLUDE "TOTVS.CH"

/*
Termo de Retirada ao final da baixa de pré-requisição (MATA185).

Na baixa, a MATA185 gera as requisições pela tela de Movimentos Internos
(MATA241 - "Baixa Pre-Requisiçoes - BAIXAR"). Ao Salvar essa tela, a MATA241
grava a SD3 e executa o PE MT241GRV. Ele é usado aqui:
  - só quando a chamada vem da MATA185 (IsInCallStack);
  - lê na SD3 os itens do documento gravado que vieram de S.A.
    (D3_NUMSA / D3_ITEMSA) e soma a quantidade por S.A./item;
  - pergunta se deseja imprimir o termo e chama o U_QMATR107 com esses
    itens pré-marcados, com a quantidade baixada; um termo por S.A.

@author Thiago Sales - Quebec Ambiental
@since 2026-11-30
*/

/*/{Protheus.doc} MT241GRV
Ponto de entrada da MATA241 após a gravação dos movimentos internos.
@type User Function
/*/
//=============================================================================================================================
User Function MT241GRV()
    Local aArea  := GetArea()
    Local cDoc   := ""
    Local aSAs   := {}
    Local nX     := 0

    // Só na baixa de pré-requisição, com tela
    If IsBlind() .Or. !IsInCallStack("MATA185")
        Return NIL
    EndIf

    // Documento gravado: ParamIXB[1] quando informado; senão a SD3 posicionada
    If Type("ParamIXB") == "A" .And. Len(ParamIXB) > 0 .And. ValType(ParamIXB[1]) == "C" .And. !Empty(ParamIXB[1])
        cDoc := ParamIXB[1]
    ElseIf Type("cDocumento") == "C" .And. !Empty(cDocumento)
        cDoc := cDocumento
    Else
        cDoc := SD3->D3_DOC
    EndIf

    If !Empty(cDoc)
        aSAs := QItensDoc(cDoc)
    EndIf

    If !Empty(aSAs) .And. MsgYesNo("Deseja imprimir o Termo de Retirada dos itens baixados?", "Termo de Retirada")
        For nX := 1 To Len(aSAs)
            U_QMATR107(aSAs[nX][1], aSAs[nX][2])
        Next nX
    EndIf

    RestArea(aArea)
Return NIL

/*/{Protheus.doc} QItensDoc
Itens de S.A. baixados no documento da SD3, agrupados por S.A.
@return array, {{cNumSA, {{cItem, nQtd}, ...}}, ...}
/*/
//-------------------------------------------------------------------
Static Function QItensDoc(cDoc)
    Local aSAs   := {}
    Local cAlias := GetNextAlias()
    Local nPos   := 0

    BeginSql Alias cAlias
        SELECT SD3.D3_NUMSA, SD3.D3_ITEMSA, SUM(SD3.D3_QUANT) QTD
          FROM %Table:SD3% SD3
         WHERE SD3.%NotDel%
           AND SD3.D3_FILIAL  = %xFilial:SD3%
           AND SD3.D3_DOC     = %Exp:cDoc%
           AND SD3.D3_ESTORNO <> 'S'
           AND SD3.D3_NUMSA   <> ' '
         GROUP BY SD3.D3_NUMSA, SD3.D3_ITEMSA
         ORDER BY SD3.D3_NUMSA, SD3.D3_ITEMSA
    EndSql

    While !(cAlias)->(EOF())
        nPos := aScan(aSAs, {|x| x[1] == (cAlias)->D3_NUMSA})
        If nPos == 0
            aAdd(aSAs, {(cAlias)->D3_NUMSA, {}})
            nPos := Len(aSAs)
        EndIf
        aAdd(aSAs[nPos][2], {(cAlias)->D3_ITEMSA, (cAlias)->QTD})
        (cAlias)->(DbSkip())
    EndDo

    (cAlias)->(DbCloseArea())
Return aSAs
