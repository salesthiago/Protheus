#INCLUDE "PROTHEUS.CH"
#INCLUDE "TOPCONN.CH"
#INCLUDE "TBICONN.CH"
#INCLUDE 'PROTHEUS.CH'

//------------------------------------------------------------
/*/{Protheus.doc} CN121PED
Ponto de Entrada CN121PED
O ponto de entrada poderï¿½ ser utilizado para tratamentos especï¿½ficos 
antes da geraï¿½ï¿½o do pedido de compra/titulo, podendo manipular o cabeï¿½alho, 
itens e rateio se necessï¿½rio.
https://tdn.totvs.com/pages/releaseview.action?pageId=271385565

@author Adriano COsta

@history
23/08/2020 - Programaï¿½ï¿½o inicial

/*/
//------------------------------------------------------------

/*
{Protheus.doc} CN121PED()
Atualização de campos de Armazem e Observações
@author fernando.valadares
@since 23/08/2021
@version 1.0
@type class
*/

User Function CN121PED()

	Local nPosAux, nX
	Local aCab 		:= PARAMIXB[1]
	Local aItens 	:= PARAMIXB[2]
	Local cLocal
	Local cOBSM
	Local oModel    := Nil
	Local cContra   := ""
	Local cRevisa   := ""
	Local cNumMed   := ""

//cLocal 	:= CND->CND_XLOCAL
//cOBSM	:= CND->CND_OBS

//tratamento para pedido de compra
	if !empty(aCab) .AND. SubStr(aCab[1][1],1,2)=="C7"
		oModel := FwModelActive()//Modelo do CNTA121

		// CND_XLOCAL/CND_OBS protegidos com Begin Sequence: em ambientes onde o campo
		// customizado CND_XLOCAL nao existe no CNDMASTER, GetValue() lanca erro fatal
		// ("id de formulario nao e valido") e derrubava todo o encerramento da medicao.
		Begin Sequence
			cLocal := oModel:GetValue("CNDMASTER", "CND_XLOCAL")
		Recover
			cLocal := ""
		End Sequence

		Begin Sequence
			cOBSM := oModel:GetValue("CNDMASTER", "CND_OBS")
		Recover
			cOBSM := ""
		End Sequence

		// Registra na timeline do contrato (ZLG) que um pedido de compra esta sendo
		// gerado para esta medicao. Aqui e ANTES da geracao (o numero do pedido C7
		// ainda nao existe nesse ponto), por isso a acao nao traz o numero do pedido.
		cContra := AllTrim(oModel:GetValue("CNDMASTER", "CND_CONTRA"))
		cRevisa := AllTrim(oModel:GetValue("CNDMASTER", "CND_REVISA"))
		cNumMed := AllTrim(oModel:GetValue("CNDMASTER", "CND_NUMMED"))
		If !Empty(cContra)
			U_SCTGrvZLG(cContra, cRevisa, "", cNumMed, "PEDIDO_COMPRA_GERADO", "CN121PED", "", "",;
				"Pedido de compra em geracao para a medicao " + cNumMed)
		EndIf

		if !empty(cLocal)
			for nX := 1 to len(aItens)
				nPosAux := aScan(aItens[nX], {|x| x[1] == 'C7_LOCAL' })
				if nPosAux == 0
					aadd(aItens[nX], {'C7_LOCAL', cLocal, Nil} )
				else
					aItens[nX][nPosAux][2] := cLocal
				endif
			next nX
		endif

		if !empty(cOBSM)
			for nX := 1 to len(aItens)
				nPosAux := aScan(aItens[nX], {|x| x[1] == 'C7_OBS' })
				if nPosAux == 0
					aadd(aItens[nX], {'C7_OBS', cOBSM, Nil} )
				else
					aItens[nX][nPosAux][2] := cOBSM
				endif
			next nX
		endif

	//tratamento para pedido de venda: garante que o total do pedido seja igual ao da medicao
	elseif !empty(aCab) .AND. aScan(aCab, {|x| SubStr(AllTrim(x[1]),1,3) == "C5_" }) > 0
		aItens := AjustaPV(aItens)
	endif

Return {aCab,aItens}

/*/{Protheus.doc} AjustaPV
Evita diferenca de arredondamento entre os itens da medicao (CNE) e os itens
do pedido de venda (SC6) gerado no encerramento.

Motivo: na CNE, quantidade e unitario tem 6 decimais e CNE_VLTOT e arredondado
em 2 casas. O MATA410 recalcula C6_VALOR = C6_QTDVEN x C6_PRCVEN com os
decimais do SX3 da SC6 e, com MV_ARREFAT = N, TRUNCA o resultado. Por isso
cada item pode perder centavos e a soma do pedido fica diferente da medicao.

Para cada item, procura o C6_PRCVEN (na precisao do campo) cujo produto pela
quantidade, aplicando a mesma regra do MATA410 (A410Arred), reproduz
exatamente o valor do item da medicao. Itens que nao tem solucao (precisao do
C6_PRCVEN insuficiente) sao registrados na timeline do contrato (ZLG).

@type Static Function
@param aItens, array, itens do pedido de venda montados pelo padrao
@return array, itens ajustados
/*/
Static Function AjustaPV(aItens)

	Local nDecQ   := TamSX3("C6_QTDVEN")[2]
	Local nDecP   := TamSX3("C6_PRCVEN")[2]
	Local nDecV   := TamSX3("C6_VALOR")[2]
	Local nPasso  := 1 / (10 ^ nDecP)
	Local aDesl   := {0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5}
	Local cFalha  := ""
	Local oModel  := Nil
	Local nX, nK
	Local nPQtd, nPPrc, nPVal, nPUni
	Local nQtd, nPrc, nAlvo, nBase, nTeste, nNovo

	For nX := 1 To Len(aItens)

		nPQtd := aScan(aItens[nX], {|x| AllTrim(x[1]) == "C6_QTDVEN" })
		nPPrc := aScan(aItens[nX], {|x| AllTrim(x[1]) == "C6_PRCVEN" })
		nPVal := aScan(aItens[nX], {|x| AllTrim(x[1]) == "C6_VALOR"  })
		nPUni := aScan(aItens[nX], {|x| AllTrim(x[1]) == "C6_PRUNIT" })

		If nPQtd == 0 .Or. nPPrc == 0
			Loop
		EndIf

		// quantidade na precisao que o MATA410 vai gravar
		nQtd := Round(aItens[nX][nPQtd][2], nDecQ)
		nPrc := aItens[nX][nPPrc][2]
		If nQtd <= 0
			Loop
		EndIf

		// valor alvo = valor do item da medicao (CNE_VLTOT)
		If nPVal > 0 .And. aItens[nX][nPVal][2] > 0
			nAlvo := aItens[nX][nPVal][2]
		Else
			nAlvo := Round(aItens[nX][nPQtd][2] * nPrc, nDecV)
		EndIf

		// procura o preco (na precisao do C6_PRCVEN) que reproduz o valor alvo
		nNovo := -1
		If A410Arred(nQtd * Round(nPrc, nDecP), "C6_VALOR") == nAlvo
			nNovo := Round(nPrc, nDecP)
		Else
			nBase := Round(nAlvo / nQtd, nDecP)
			For nK := 1 To Len(aDesl)
				nTeste := Round(nBase + (aDesl[nK] * nPasso), nDecP)
				If nTeste > 0 .And. A410Arred(nQtd * nTeste, "C6_VALOR") == nAlvo
					nNovo := nTeste
					Exit
				EndIf
			Next nK
		EndIf

		If nNovo < 0
			cFalha += IIf(Empty(cFalha), "", ", ") + cValToChar(nX)
			Loop
		EndIf

		// preco unitario de tabela acompanha o preco de venda quando nao ha desconto
		If nPUni > 0 .And. Round(aItens[nX][nPUni][2], nDecP) == Round(nPrc, nDecP)
			aItens[nX][nPUni][2] := nNovo
		EndIf

		aItens[nX][nPQtd][2] := nQtd
		aItens[nX][nPPrc][2] := nNovo
		If nPVal > 0
			aItens[nX][nPVal][2] := nAlvo
		Else
			aAdd(aItens[nX], {"C6_VALOR", nAlvo, Nil})
		EndIf

	Next nX

	// registra na timeline do contrato os itens que nao puderam ser igualados
	If !Empty(cFalha)
		oModel := FwModelActive()
		If oModel <> Nil
			U_SCTGrvZLG(AllTrim(oModel:GetValue("CNDMASTER", "CND_CONTRA")), AllTrim(oModel:GetValue("CNDMASTER", "CND_REVISA")), "",;
				AllTrim(oModel:GetValue("CNDMASTER", "CND_NUMMED")), "PEDIDO_VENDA_DIFERENCA", "CN121PED", "", "",;
				"Item(ns) " + cFalha + " do pedido de venda com diferenca de arredondamento: precisao do C6_PRCVEN insuficiente")
		EndIf
	EndIf

Return aItens
