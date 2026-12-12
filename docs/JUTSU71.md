# Jutsu 71 — lançar os mesmos poderes da revisão 70 com duas mãos

Os efeitos, nomes e sons dos 14 poderes continuam os da 70. O modo Jutsu acrescenta o acionamento por sequências de selos, inspirado em Naruto. São seis adaptações para a câmera; não é uma reprodução de todos os selos originais do anime.

## Entrar sem falar

No menu projetado existente, selecione **Mega Kit → Modo Jutsu · duas mãos** com o indicador parado por dois segundos. **Combinações dos 14 jutsus** abre a lista e permite escolher um treino. **Como fazer os seis selos** explica as posturas no mesmo catálogo. Nenhum desses passos exige tocar no celular nem falar. Quem preferir ainda pode dizer “Jarvis, abrir modo jutsu”.

Mantenha cada selo brevemente (cerca de 0,3 segundo). O HUD confirma a ordem e mostra 1/3, 2/3 e o poder preparado. Depois dos três selos, mostre **as duas palmas abertas por cerca de 0,4 segundo** para executar. Manter uma postura só não repete os passos nem dispara várias vezes.

O aviso no HUD é compacto e aparece nas duas vistas do VR: **Selo: Tigre**, por exemplo, acompanhado de **1/3** e da sequência já confirmada. Ao completar a combinação, mostra **Poder reconhecido: Fogo na mão** e pede para abrir as duas palmas. Após executar, muda para **Conjurado: Fogo na mão**. Somente selos confirmados atualizam o aviso; palpites de um quadro não aparecem. Interrupção, saída, troca de poder e sequência incompatível limpam o poder reconhecido. Não há novo menu, fala automática, câmera extra ou atualização do HUD a cada quadro.

As imagens do guia visual com os dedos entrelaçados são uma proposta posterior: este código continua reconhecendo as seis adaptações descritas abaixo. O aviso de reconhecimento não acrescenta suporte aos selos entrelaçados.

## Os seis selos adaptados

| Selo | Postura nas DUAS mãos |
|---|---|
| Tigre | Indicador e médio estendidos; anelar e mínimo dobrados. |
| Carneiro | Somente o indicador estendido. |
| Dragão | Pinça/OK com polegar e indicador; outros três dedos estendidos. |
| Cavalo | Dois punhos próximos, lado a lado. |
| Pássaro | Duas palmas abertas, afastadas. |
| Serpente | Duas palmas abertas, próximas, com um pequeno espaço entre elas. |

Mostre ambas à câmera. Evite entrelaçar os dedos ou esconder uma mão atrás da outra. O tamanho aparente da palma serve de referência: perto/longe não exige centímetros exatos. Para sair, mantenha **os dois punhos afastados por 1,4 segundo**. “Mão livre” também continua disponível.

## Combinações

| Poder da 70 | Sequência |
|---|---|
| Repulsor | Tigre → Carneiro → Dragão |
| Raios | Serpente → Carneiro → Dragão |
| Bola de energia | Carneiro → Tigre → Pássaro |
| Escudo mágico | Pássaro → Serpente → Carneiro |
| Telecinese | Dragão → Carneiro → Serpente |
| Chicote de energia | Serpente → Dragão → Tigre |
| Congelar superfície | Pássaro → Carneiro → Tigre |
| Onda de choque | Cavalo → Tigre → Carneiro |
| Fogo na mão | Cavalo → Serpente → Tigre |
| Fenda dimensional | Dragão → Serpente → Pássaro |
| Enxame de drones | Pássaro → Tigre → Dragão |
| Arco de energia | Carneiro → Dragão → Tigre |
| Construção instantânea | Cavalo → Carneiro → Serpente |
| Transformar superfície | Serpente → Cavalo → Dragão |

A telecinese prepara a interação existente de pegar/soltar; o escudo é sustentado pela palma. Os demais executam o efeito original. Piso/parede e espaço livre continuam necessários para construção, gelo, transformação e fenda. Se a superfície não estiver confirmada, o app informa isso.

## Juntas e fluidez

- A mesma requisição Vision acompanha até duas mãos, com 21 articulações reais por mão. O modo Jutsu suspende temporariamente a preferência por uma só mão do controle híbrido; ao sair, a preferência anterior continua valendo.
- O esqueleto usa suavização adaptativa e associação entre quadros. Marcadores intermediários no desenho dos ossos são interpolados; não são novas articulações medidas e não entram no reconhecimento.
- Pontos ausentes continuam ausentes. Uma articulação distal observada pode comprovar dedo dobrado quando a ponta está escondida; ponta ausente não confirma dedo estendido nem uma pinça inventada.
- Cadência adaptativa, até 15 análises/s no modo Jutsu quando o processamento permite; sem segunda câmera, detector concorrente ou fila de frames. A cadência e latência reais dependem do iPhone, iluminação e temperatura.
- Gestos sobre painéis/PC têm prioridade. Perda de mãos, resultados atrasados, retomada do app e instabilidade cancelam a preparação, sem transformar ausência de mão em disparo.

Testes sintéticos verificam geometria, ordem, oclusão e suavização. Não constituem treino em mãos humanas nem medição de conforto no VR Box; esses testes físicos continuam necessários.

Referência: [Apple — Detect Body and Hand Pose with Vision](https://developer.apple.com/videos/play/wwdc2020/10653/).
