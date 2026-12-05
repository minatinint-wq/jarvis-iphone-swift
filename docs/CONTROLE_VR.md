# Controle e mão no mesmo espaço

Padrão: direita para sinais; esquerda segura o controle. A escolha fica em
Cenário 3D → Ferramentas → Controle Bluetooth + sinais. Com um controle
reconhecido, o Vision usa a mão escolhida; sem controle, preserva o detector
anterior. Em Libras, os sinais não acionam os botões do painel pelo gesto.

Pareie em Ajustes → Bluetooth e volte ao Jarvis. O campo de status informa os
perfis que o iOS realmente expôs. Um controle que só envia volume/play não é
necessariamente mouse ou gamepad. O modelo do VR Box ainda não foi testado.

Revisão 52: o modo híbrido só liga com mouse ou gamepad. Um controle que o iOS
vê apenas como teclado (volume/play) não filtra a mão nem tira os gestos do
painel; o status avisa "Só teclado/mídia reconhecido". Se o controle mandar
setas, ligue "Teclado move o cursor" (padrão desligado, preferência salva).

| Entrada | Cursor | Selecionar | Menu | Rolagem | Teclado projetado |
|---|---|---|---|---|---|
| Mouse | Movimento | Soltar esquerdo | Soltar direito | Roda | Soltar botão central |
| Gamepad completo | Analógico esquerdo | Soltar A | Soltar B | Direcional cima/baixo ou ombros | Soltar Y |
| Microgamepad | Direcional | Soltar A | Soltar X | Conforme perfil disponível | Pelo painel |
| Teclado/controle que envia teclas | Setas | Soltar Enter | Soltar Esc | Page Up/Down | Soltar Espaço |

X no gamepad completo centraliza a janela do PC ou o painel. O cursor ciano é
um objeto da cena e aparece nos dois olhos. Clique e rolagem sobre o PC usam
a ponte existente. Esta versão não acrescenta arraste de arquivos do Windows
nem digitação alfanumérica pelo controle: use o teclado projetado. Os gestos
de arrastar janelas/objetos continuam disponíveis fora da lente de Libras.

Ao bloquear/sair, os handlers são removidos e botões/eixos zerados; não se
reproduzem cliques pendentes ao reconectar. Não há uma segunda câmera nem
processamento de Libras enviado ao PC.

Teste físico pendente: parear, conferir status, mover cursor, clicar/rolar no
PC, chamar Libras e sinalizar com a direita enquanto a esquerda segura o
controle; sair/reabrir sem clique inesperado. Conferir corpo/mão, cidade e
conforto com o quarto ativo. Nenhuma instalação está autorizada nesta entrega.

Referências: [GameController](https://developer.apple.com/documentation/gamecontroller),
[lateralidade Vision](https://developer.apple.com/documentation/vision/vnhumanhandposeobservation/chirality).
