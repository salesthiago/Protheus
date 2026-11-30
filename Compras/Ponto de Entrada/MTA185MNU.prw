#INCLUDE "PROTHEUS.CH"
#INCLUDE "TOTVS.CH"

/*/{Protheus.doc} MTA185MNU
Ponto de Entrada do menu funcional da MATA185 (Baixa de Pré-Requisições).

1) A TOTVS descontinuou o relatório padrão MATR107 (Termo de Retirada) - ele é
   bloqueado pela VldDescRel a partir da release 12.1.2510.
   A opção "Termo de Retirada" do menu passa a chamar a cópia customizada
   U_QMATR107, imprimindo o termo da S.A. posicionada no browse.

2) A pergunta para imprimir o termo ao final da baixa fica no PE MT241GRV
   (fonte MTA185PE.prw).

aRotina é Private, criada pela MenuDef da MATA185.

@type User Function
@author Thiago Sales - Quebec Ambiental
@since 2026-11-18
/*/
//=============================================================================================================================
User Function MTA185MNU()
    Local cAcao  := "U_QMATR107(SCP->CP_NUM)"
    Local nPos   := 0

    If Type("aRotina") <> "A"
        Return
    EndIf

    // Procura a opção padrão "Termo de Retirada" para substituir a ação.
    // Na release atual a ação padrão é "A185Termo" (que chama o MATR107); em releases antigas, "MATR107".
    nPos := aScan(aRotina, {|x| ValType(x[2]) == "C" .And. ;
        ("A185TERMO" $ Upper(x[2]) .Or. "MATR107" $ Upper(x[2]))})

    If nPos > 0
        aRotina[nPos][1] := "Imp Termo de Ret"
        aRotina[nPos][2] := cAcao
    Else
        aAdd(aRotina, {"Imp Termo de Ret", cAcao, 0, 2, 0, NIL})
    EndIf

Return
