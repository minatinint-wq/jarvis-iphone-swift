# Vida Real

## Céu, plantas e veículos na revisão 60

“Jarvis, ir para Avenida Paulista, São Paulo” calcula uma rota a pé da sua posição atual até o destino encontrado pelo Mapas da Apple. O cartão mostra o nome escolhido, a direção do caminho e a distância até a próxima manobra. As instruções usam a voz do Jarvis no iPhone. Por exemplo, ele diz “Em 100 metros, vire à esquerda” e avisa ao chegar à curva. O GPS determina a distância. A mesma manobra recebe um aviso antecipado e um de execução. O modo mudo também silencia a navegação.

Todas as falas de navegação estão pré-gravadas no iPhone na voz do Jarvis. Os avisos incluem curvas, bifurcações, retornos, rotatórias, travessias, escadas, recálculo, chegada e cancelamento. Em trechos longos, o Jarvis pode dizer “Em 300 metros, vire à direita. Antes que você invente um atalho.” Há no máximo uma brincadeira por curva, com pelo menos três minutos entre elas. O aviso na hora de virar é curto. Para uma manobra fora do vocabulário gravado, ele pede para conferir o visor, que exibe a instrução original do MapKit.

“Jarvis, cancelar a rota” encerra o GPS de navegação. A busca de destino e o cálculo ou recálculo da rota usam internet. Tocar os avisos funciona offline, sem GPT, síntese de voz ou conexão com o PC. As setas aparecem por cima da câmera que já está aberta, inclusive nas duas vistas do VR.

“Jarvis, mostrar a ISS” destaca a Estação Espacial. Acima do horizonte, uma seta na borda orienta o olhar até o alvo entrar no quadro. Abaixo, o cartão mostra a próxima passagem geométrica prevista. A órbita vem da CelesTrak e é calculada localmente com SGP4. Elementos recentes ficam em cache. A visibilidade a olho nu depende também da luz e das nuvens. [CelesTrak](https://celestrak.org/NORAD/documentation/gp-data-formats.php)

Com o Espaço AR aberto e a localização autorizada, apontar o iPhone para cima ativa o céu nas duas vistas do VR Box. “Jarvis, mostrar aviões” também ativa o céu perto do horizonte. “Jarvis, fechar céu” oculta a camada. O marcador de cada avião mostra o indicativo disponível, a distância estimada e quantos segundos se passaram desde a posição transmitida. O app descarta posições com mais de 35 segundos. Uma leitura LiDAR confiável de um obstáculo próximo pode esconder o marcador naquela direção.

Os voos vêm da rede de receptores da adsb.lol. A consulta envia uma região arredondada. O cálculo com sua posição precisa acontece no iPhone. Uma área sem retornos pode ter cobertura insuficiente. Os astros são calculados localmente a partir da posição e da hora. [API da adsb.lol](https://www.adsb.lol/docs/open-data/api) · [Licença ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)

Para identificar uma árvore, enquadre uma folha e parte do ramo. Um botão ou um fruto também pode ajudar. O Jarvis procura plantas automaticamente e aceita “Jarvis, que árvore é essa?”. Quando os quadros sustentam apenas o gênero, ele apresenta o gênero como hipótese. O catálogo inclui 7.806 táxons e foi treinado com flora predominantemente europeia. A cobertura da flora brasileira é parcial. [Modelo botânico do Pl@ntNet](https://huggingface.co/PlantNet/mobilenetv4-conv-s-plantclef2024)

A câmera também analisa carros parados. Enquadre o veículo inteiro e aguarde a indicação de modelo no cartão. O comando “Jarvis, qual ano?” continua separado da identificação visual.

## Direção da entrega

A especificação importada descrevia uma revisão antiga. A revisão 46 já tinha
voz, ARKit, óculos com duas vistas, ponte e instrumentos. Esses caminhos foram
preservados. Vida Real mantém `studioMode=wallAR` como host compatível: trocar a
lente não cria outra câmera nem reinicia o ARWorldMap. O início continua neutro,
sem abrir bosque por preferências legadas. A partir da revisão 48, uma seleção
espacial explícita passa a lembrar ambiente, objetos e painéis junto do mapa.
Um arquivo antigo sem essa marca ainda abre neutro. Alternar lentes não desmonta
a cena; a cena já localizada permanece carregada durante oscilações de tracking.

O Cyberpunk repete leituras de 8 segundos, com uma pausa de 2 segundos entre
tentativas, acumulando geometria até confirmar um encaixe único. Trocar para
outro módulo, desligar o ambiente ou sair do app cancela a captura. O detector
e OCR cedem prioridade durante leitura/encaixe; voltam nas pausas e ao terminar.
OCR só roda no tradutor ou no scanner de placas, não junto do detector genérico.
Uma cena confirmada não sofre reset automático do mapa por perda de tracking.
Um mapa inicial ainda não localizado pode dar lugar a uma sessão de recuperação,
preservando o arquivo salvo; não se projeta uma posição física inventada.

O indicador parcialmente enquadrado pode manter o cursor quando três pontos
reais forem detectados. Mão incompleta não ativa pinça, clique ou letra Libras.
A profundidade normal da sessão é usada quando a suavizada não está disponível.

| Lente | Execução no iPhone | Limite desta revisão |
|---|---|---|
| AR | ARSession existente, SceneKit/Metal, detector Core ML | Ancoragem física depende do mapa e teste no aparelho |
| Carros | YOLO Tiny local, rastreamento por caixa, OCR Vision, votação e cor | AutoVision Core ML local; catálogo limitado e resultados incertos ficam sem nome |
| Cordas | Mão Vision existente, pinça com histerese, AVAudioEngine/Sampler | Latência acústica precisa de medição no aparelho |
| Desenho | Indicador e traços locais sobre a câmera | Captura exportada borra todo o fundo |
| Traduzir | OCR Vision e Translation da Apple | iOS 18+; idiomas precisam de download inicial autorizado |
| Libras | Classificador pequeno de pontos da mão | Datilologia de 15 letras, não Libras completa |
| Câmera | Quadro da mesma ARSession, exportação protegida | Gravação de vídeo ainda não integrada |

O classificador de datilologia suporta A B C D E I L M N O R S U V W.
As letras dinâmicas, palavras e gramática de Libras não estão implementadas.
A mão 3D usa poses de amostras públicas reais para soletrar as letras suportadas;
não apresenta uma sequência de letras como se fosse tradução de frases.
O modelo rejeita amostras incompletas, fora da distribuição e sem confiança.
As métricas do conjunto de desenvolvimento não são precisão no iPhone nem
validação independente por sinalizante.

## Voz

Entrar em Vida Real solicita/inicia a escuta local, respeitando permissões e
interrupções. Enquanto o host está em primeiro plano, a janela não expira por
silêncio. Comandos locais conhecidos não exigem repetir Jarvis; perguntas livres
continuam exigindo chamar Jarvis. “Jarvis, muta” prevalece: corta a resposta e
aguarda uma nova chamada. Sair do host restaura a política normal de conversa.
Não foi criada uma ativação de sistema que substitua Siri na tela bloqueada.

Exemplos: “Jarvis, abrir modo visão”, “modo Libras”, “modo desenho”,
“modo cordas no ar”, “modo traduzir”, “modo scanner de carros”,
“desfazer desenho”, “soletrar ABC”, “Jarvis, muta”, “fechar modo visão”.

“Jarvis, identifica”, “Jarvis, o que é isso?”, “qual é esse bicho?” e
“qual esse carro?” consultam o detector local. Animais e objetos usam as 80
classes COCO suportadas, com nomes em português e confiança na caixa; não
identificam qualquer espécie, raça ou modelo específico. O resumo aparece em
cada vista do VR e é falado sob pedido. A consulta “como tá o tempo hoje?” segue
a previsão Open-Meteo/localização existente e também aparece no HUD; não usa a
imagem para inventar o clima. Consultar a previsão requer conexão.

## Arquitetura e privacidade

`WallARController` continua sendo o dono da ARSession. `RealLifeEngine` recebe
seus frames, usa uma fila de inferência de um quadro por vez e outra fila pequena
para Libras. `SpatialHands` entrega os mesmos 21 pontos ao HUD/gestos e ao
classificador, sem iniciar outro detector ou outra câmera.

A revisão 53 acrescenta AutoVision local para marca/modelo por aparência; veja CARROS_VISUAIS.md. O detector genérico oficial da Apple pesa 8.913.366 bytes e reconhece classes
COCO; não é um classificador de marca/modelo de carro. A placa só é confirmada
após 3 quadros distintos concordantes com formato brasileiro válido. A cor é
estimativa visual, não informação cadastral. Não há consulta de dono, RENAVAM,
multas ou situação de roubo. Rastreamento por caixa pode perder identidade em
oclusões/cruzamentos; não é prova de identidade do veículo.

Frames, OCR, placas e sinais ficam na memória do módulo. O pipeline novo não os
envia à ponte, à nuvem, a Obsidian nem ao histórico. Sob pedido explícito, somente
nomes genéricos de objetos/animais reconhecidos seguem a voz Jarvis já conectada
à ponte e aparecem na conversa; nenhuma imagem ou placa acompanha esse resumo.
Perguntas normais endereçadas
ao assistente seguem a integração já existente. A captura exportada borra todo o
fundo antes de disponibilizar o arquivo, inclusive regiões sem OCR confirmado;
o overlay exportado inclui apenas traços, sem etiquetas de placas.

## Atalhos e compatibilidade

- `jarvisiphone://command?action=modo_vida_real`
- `jarvisiphone://command?action=scanner_carros`
- `jarvisiphone://vida-real?modo=libras` (também vision/cars/strings/sketch/translate/camera)

As ações antigas, `CameraCapture`, comandos de brilho/lanterna, geração de
imagem, campo de pedido e atalhos pessoais continuam disponíveis. As entradas
antigas de estúdio passam a selecionar uma lente no mesmo host. Nenhum arquivo
antigo foi apagado.

## Teste físico por lente

1. Abra Vida Real: câmera neutra, pedido de permissão se necessário, leitura de
   superfícies; não deve abrir bosque. Aguarde 90 segundos sem falar e diga
   “modo Libras”: a escuta deve continuar. Faça uma pergunta precedida de Jarvis.
2. Libras: mostre uma mão inteira com A/B/L/V, estabilize por pelo menos 200 ms.
   A câmera não deve travar; letras fora da tabela devem resultar em desconhecido.
   Faça A/S sem abrir o catálogo. Diga “soletrar ABC”: confira a mão 3D, inclusive
   no modo óculos. Precisão entre pessoas/iluminações ainda requer validação.
3. Cordas: una indicador/polegar, abra, mova a altura. Deve soar uma nota local,
   mostrar seu nome e partículas; afastar a mão deve soltar a nota. A voz deve
   continuar funcionando com o sampler ativo. Importe o JSON de notas e compare
   as etiquetas com os sons.
4. Desenho: estenda o indicador, saia do quadro e volte em outro ponto. Não deve
   criar uma linha atravessando a imagem. Teste desfazer e limpar.
5. Tradução: aponte para texto grande e iluminado, selecione destino; autorize
   baixar o idioma se solicitado. Compare o texto completo tocando na etiqueta.
   Simulator não executa a tradução Apple; no iOS 17 a limitação deve ser visível.
6. Carros: use um veículo próximo, parado e bem iluminado. Confira caixa, cor e
   placa antes/depois de três leituras. Modelos fora do catálogo ou com baixa confiança devem continuar não
   identificado.
7. Câmera: capture uma imagem; o arquivo compartilhável deve ter o fundo
   borrado, sem placa/rosto/texto legível. Tentativas repetidas não podem criar
   exportações concorrentes ilimitadas.
8. Troque lentes várias vezes; o mapa, objetos e sessão AR devem continuar no
   mesmo referencial. Feche o módulo: a lista transitória de carros é descartada.

## O que ainda não consegui garantir que funciona

- Precisão/frequência real das letras para outros sinalizantes, luz ruim e
  diferenças entre pontos Vision e os dados MediaPipe de treinamento.
- Meta de 300–500 ms medida de gesto físico a texto no iPhone; a confirmação
  temporal e a inferência são locais, mas o teste completo precisa do aparelho.
- Latência acústica, conforto/performance em VR e alinhamento físico do quarto.
- Reconhecimento de Libras completa, sinais cotidianos e tradução gramatical.
- O backbone Mangaba não foi incluído; a classificação visual agora usa AutoVision, com sua própria taxonomia e licença não comercial.
- OCR de placa suja, distante ou à noite; cor precisa sob reflexos/sombras.
- Tradução em iOS 17 e sem os idiomas Apple instalados; vídeo ainda não integrado.

As evidências de compilação e XCTest são registradas no pacote de entrega;
esta documentação não substitui o resultado dos testes nem a validação física.


## Revisão 49 — palavras curtas e gestos convencionais

Diga **Jarvis, modo Libras** para letras e gestos automáticos, ou
**Jarvis, modo gestos** / **modo palavras** para priorizar o catálogo.
**Modo letras** preserva a datilologia; **letras e gestos** volta ao automático.
O seletor local também permite trocar sem voz. O reconhecimento é local,
na mesma câmera do AR, sem enviar os pontos ou o histórico para a ponte.

| Gesto | Resultado | Como mostrar |
|---|---|---|
| 🤟 | Eu te amo | Indicador, mínimo e polegar abertos; médio e anelar dobrados. |
| 🤘 | Rock | Indicador e mínimo abertos; polegar recolhido. |
| 👍 | Positivo | Quatro dedos dobrados e polegar para cima. |
| 👎 | Negativo | Quatro dedos dobrados e polegar para baixo. |
| ✌️ | Paz | Indicador e médio estendidos e separados. |
| 👌 | OK | Indicador toca o polegar; outros três dedos abertos. |
| ✋ | Pare | Palma com os cinco dedos abertos. |
| 🤙 | Hang loose | Polegar e mínimo abertos, outros três dobrados. |

São necessárias três observações concordantes por pelo menos 200 ms, após os
21 pontos ficarem legíveis. O tempo da câmera é adicional; não é garantia de
latência total. O gesto contínuo só é acrescentado uma vez ao histórico local
(até oito resultados). Solte e refaça para repeti-lo. Em Automático, as formas
ambíguas V/Paz ou B/Pare priorizam uma letra elegível; use Gestos para ler o gesto.
Uma mão parcial serve para apontar no AR, mas não para inventar um sinal.

O ILY (🤟) é uma expressão da ASL, distinta de rock (🤘):
https://www.lifeprint.com/asl101/topics/sign-language.htm
Os demais rótulos são sentidos convencionais do catálogo do Jarvis.
Não são oito palavras novas de um modelo lexical de Libras. A leitura de sinais
que dependem de movimento, corpo, rosto ou duas mãos continua fora deste catálogo.
Não existe neste pacote um tradutor completo de Libras. As 15 letras e seus
pesos anteriores continuam inalterados.

Teste no iPhone: modo gestos → mostre cada pose e depois tire a mão → repita;
confira ILY/rock, positivo/negativo, com ambas as mãos individualmente. Depois
modo letras → V, L, A → modo AR → teste clique, pinça e portal: o catálogo só
interpreta significado em Libras/Gestos, sem executar comandos de ambiente.
